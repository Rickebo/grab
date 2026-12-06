#include "window_portal.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusReply>
#include <QDBusUnixFileDescriptor>
#include <QDBusVariant>
#include <QSocketNotifier>
#include <QUuid>

#include <fcntl.h>
#include <unistd.h>
#include <pipewire/pipewire.h>
#include <spa/param/video/format-utils.h>
#include <spa/param/buffers.h>
#include <spa/pod/builder.h>

namespace grab {
namespace {

const auto portal = QStringLiteral("org.freedesktop.portal.Desktop");
const auto desktopPath = QStringLiteral("/org/freedesktop/portal/desktop");
const auto screenCast = QStringLiteral("org.freedesktop.portal.ScreenCast");
const auto requestInterface = QStringLiteral("org.freedesktop.portal.Request");
const auto sessionInterface = QStringLiteral("org.freedesktop.portal.Session");
constexpr uint windowSource = 2;

QString requestToken()
{
    return QStringLiteral("grab") + QUuid::createUuid().toString(QUuid::Id128);
}

}

class PipeWireFrame : public QObject
{
    Q_OBJECT

public:
    ~PipeWireFrame() override
    {
        if (notifier_) {
            notifier_->setEnabled(false);
            pw_loop_leave(pw_main_loop_get_loop(loop_));
        }
        if (stream_) {
            pw_stream_destroy(stream_);
        }
        if (core_) {
            pw_core_disconnect(core_);
        }
        if (context_) {
            pw_context_destroy(context_);
        }
        if (loop_) {
            pw_main_loop_destroy(loop_);
        }
    }

    bool start(const QDBusUnixFileDescriptor &remote, uint node, const QString &serial)
    {
        static const bool initialized = [] { pw_init(nullptr, nullptr); return true; }();
        (void)initialized;
        loop_ = pw_main_loop_new(nullptr);
        if (!loop_) {
            return false;
        }
        auto *loop = pw_main_loop_get_loop(loop_);
        context_ = pw_context_new(loop, nullptr, 0);
        if (!context_) {
            return false;
        }
        const int fd = fcntl(remote.fileDescriptor(), F_DUPFD_CLOEXEC, 0);
        if (fd < 0) {
            return false;
        }
        core_ = pw_context_connect_fd(context_, fd, nullptr, 0);
        if (!core_) {
            return false;
        }
        auto *props = pw_properties_new(PW_KEY_MEDIA_TYPE, "Video", PW_KEY_MEDIA_CATEGORY, "Capture",
                                        PW_KEY_MEDIA_ROLE, "Screen", nullptr);
        if (!props) {
            return false;
        }
        if (!serial.isEmpty()) {
            pw_properties_set(props, PW_KEY_TARGET_OBJECT, serial.toUtf8().constData());
            node = PW_ID_ANY;
        }
        stream_ = pw_stream_new(core_, "grab-window", props);
        if (!stream_) {
            return false;
        }
        static const pw_stream_events events = {
            .version = PW_VERSION_STREAM_EVENTS,
            .state_changed = &PipeWireFrame::stateChanged,
            .param_changed = &PipeWireFrame::formatChanged,
            .process = &PipeWireFrame::process,
        };
        pw_stream_add_listener(stream_, &listener_, &events, this);

        alignas(8) uint8_t bytes[512];
        spa_pod_builder builder = SPA_POD_BUILDER_INIT(bytes, sizeof(bytes));
        const auto *format = static_cast<spa_pod *>(spa_pod_builder_add_object(&builder,
            SPA_TYPE_OBJECT_Format, SPA_PARAM_EnumFormat,
            SPA_FORMAT_mediaType, SPA_POD_Id(SPA_MEDIA_TYPE_video),
            SPA_FORMAT_mediaSubtype, SPA_POD_Id(SPA_MEDIA_SUBTYPE_raw),
            SPA_FORMAT_VIDEO_format, SPA_POD_CHOICE_ENUM_Id(5, SPA_VIDEO_FORMAT_BGRx,
                SPA_VIDEO_FORMAT_BGRx, SPA_VIDEO_FORMAT_RGBx, SPA_VIDEO_FORMAT_BGRA, SPA_VIDEO_FORMAT_RGBA)));
        if (pw_stream_connect(stream_, PW_DIRECTION_INPUT, node,
                pw_stream_flags(PW_STREAM_FLAG_AUTOCONNECT | PW_STREAM_FLAG_MAP_BUFFERS), &format, 1) < 0) {
            return false;
        }
        pw_loop_enter(loop);
        notifier_ = new QSocketNotifier(pw_loop_get_fd(loop), QSocketNotifier::Read, this);
        connect(notifier_, &QSocketNotifier::activated, this, [this, loop] {
            if (pw_loop_iterate(loop, 0) < 0) {
                notifier_->setEnabled(false);
                emit failed();
            }
        });
        return true;
    }

signals:
    void captured(const QImage &image);
    void failed();

private:
    static void stateChanged(void *data, pw_stream_state, pw_stream_state state, const char *)
    {
        if (state == PW_STREAM_STATE_ERROR) {
            emit static_cast<PipeWireFrame *>(data)->failed();
        }
    }

    static void formatChanged(void *data, uint32_t id, const spa_pod *parameter)
    {
        auto *self = static_cast<PipeWireFrame *>(data);
        if (id != SPA_PARAM_Format || !parameter) {
            return;
        }
        if (spa_format_video_raw_parse(parameter, &self->raw_) < 0) {
            emit self->failed();
            return;
        }
        alignas(8) uint8_t bytes[256];
        spa_pod_builder builder = SPA_POD_BUILDER_INIT(bytes, sizeof(bytes));
        const auto *parameters = static_cast<spa_pod *>(spa_pod_builder_add_object(&builder,
            SPA_TYPE_OBJECT_ParamBuffers, SPA_PARAM_Buffers,
            SPA_PARAM_BUFFERS_dataType, SPA_POD_CHOICE_FLAGS_Int((1 << SPA_DATA_MemFd) | (1 << SPA_DATA_MemPtr))));
        if (pw_stream_update_params(self->stream_, &parameters, 1) < 0) {
            emit self->failed();
        }
    }

    static void process(void *pointer)
    {
        auto *self = static_cast<PipeWireFrame *>(pointer);
        auto *buffer = pw_stream_dequeue_buffer(self->stream_);
        if (!buffer) {
            return;
        }
        QImage image;
        if (!self->done_ && buffer->buffer->n_datas != 0) {
            image = self->readFrame(buffer->buffer->datas[0]);
        }
        pw_stream_queue_buffer(self->stream_, buffer);
        if (!image.isNull()) {
            self->done_ = true;
            emit self->captured(image);
        }
    }

    QImage readFrame(const spa_data &plane) const
    {
        if (!plane.data || !plane.chunk || (plane.chunk->flags & SPA_CHUNK_FLAG_CORRUPTED)
            || plane.maxsize == 0) {
            return {};
        }
        const auto [width, height] = raw_.size;
        const auto offset = plane.chunk->offset % plane.maxsize;
        const auto stride = plane.chunk->stride;
        const auto row = quint64(width) * 4;
        const auto expected = height > 0 && stride >= 0 ? quint64(stride) * (height - 1) + row : 0;
        if (width == 0 || height == 0 || quint64(stride) < row || expected == 0 || expected > (128ULL << 20)
            || expected > plane.chunk->size || expected > plane.maxsize - offset) {
            return {};
        }

        const auto *data = static_cast<const uchar *>(plane.data) + offset;
        if (raw_.format == SPA_VIDEO_FORMAT_RGBx || raw_.format == SPA_VIDEO_FORMAT_RGBA) {
            const auto format = raw_.format == SPA_VIDEO_FORMAT_RGBx ? QImage::Format_RGBX8888 : QImage::Format_RGBA8888;
            return QImage(data, width, height, stride, format).copy();
        }
        if (raw_.format == SPA_VIDEO_FORMAT_BGRx || raw_.format == SPA_VIDEO_FORMAT_BGRA) {
#if Q_BYTE_ORDER == Q_LITTLE_ENDIAN
            const auto format = raw_.format == SPA_VIDEO_FORMAT_BGRx ? QImage::Format_RGB32 : QImage::Format_ARGB32;
            return QImage(data, width, height, stride, format).copy();
#else
            return QImage(data, width, height, stride, QImage::Format_RGBA8888).rgbSwapped();
#endif
        }
        return {};
    }

    pw_main_loop *loop_ = nullptr;
    pw_context *context_ = nullptr;
    pw_core *core_ = nullptr;
    pw_stream *stream_ = nullptr;
    spa_hook listener_ {};
    spa_video_info_raw raw_ {};
    QSocketNotifier *notifier_ = nullptr;
    bool done_ = false;
};

bool portalWindowCaptureAvailable()
{
    auto bus = QDBusConnection::sessionBus();
    auto request = QDBusMessage::createMethodCall(portal, desktopPath, QStringLiteral("org.freedesktop.DBus.Properties"),
                                                  QStringLiteral("Get"));
    request << screenCast << QStringLiteral("AvailableSourceTypes");
    const QDBusReply<QDBusVariant> reply(bus.call(request, QDBus::Block, 250));
    return reply.isValid() && (reply.value().variant().toUInt() & windowSource) != 0;
}

WindowPortal::WindowPortal(QObject *parent) : QObject(parent)
{
    timeout_.setSingleShot(true);
    connect(&timeout_, &QTimer::timeout, this, [this] {
        fail(QStringLiteral("The desktop portal did not return a window image."));
    });
}

WindowPortal::~WindowPortal()
{
    frame_.reset();
    closeRequest();
    if (!session_.isEmpty()) {
        auto bus = QDBusConnection::sessionBus();
        bus.asyncCall(QDBusMessage::createMethodCall(portal, session_, sessionInterface, QStringLiteral("Close")));
    }
}

void WindowPortal::start()
{
    timeout_.start(120000);
    call(Step::Create, QStringLiteral("CreateSession"), {},
        {{QStringLiteral("session_handle_token"), requestToken()}});
}

void WindowPortal::call(Step step, const QString &method, QVariantList args, QVariantMap options)
{
    auto bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        fail(QStringLiteral("Could not connect to the desktop session bus."));
        return;
    }
    step_ = step;
    const auto token = requestToken();
    options.insert(QStringLiteral("handle_token"), token);
    auto sender = bus.baseService().mid(1);
    sender.replace(QLatin1Char('.'), QLatin1Char('_'));
    request_ = desktopPath + QStringLiteral("/request/") + sender + QLatin1Char('/') + token;
    if (!bus.connect(portal, request_, requestInterface, QStringLiteral("Response"),
                     this, SLOT(response(uint,QVariantMap)))) {
        fail(QStringLiteral("Could not subscribe to the window capture portal."));
        return;
    }

    auto message = QDBusMessage::createMethodCall(portal, desktopPath, screenCast, method);
    args.append(options);
    message.setArguments(args);
    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(message), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, bus, step](QDBusPendingCallWatcher *finished) mutable {
        const QDBusPendingReply<QDBusObjectPath> reply = *finished;
        finished->deleteLater();
        if (step_ != step || request_.isEmpty()) {
            return;
        }
        if (reply.isError()) {
            fail(QStringLiteral("The window capture portal could not start: %1").arg(reply.error().message()));
        } else if (reply.value().path() != request_) {
            bus.disconnect(portal, request_, requestInterface, QStringLiteral("Response"),
                           this, SLOT(response(uint,QVariantMap)));
            request_ = reply.value().path();
            bus.connect(portal, request_, requestInterface, QStringLiteral("Response"),
                        this, SLOT(response(uint,QVariantMap)));
        }
    });
}

void WindowPortal::response(uint code, const QVariantMap &results)
{
    if (request_.isEmpty()) {
        return;
    }
    auto bus = QDBusConnection::sessionBus();
    bus.disconnect(portal, request_, requestInterface, QStringLiteral("Response"), this, SLOT(response(uint,QVariantMap)));
    request_.clear();
    if (code == 1) {
        timeout_.stop();
        emit cancelled();
        return;
    }
    if (code != 0) {
        fail(QStringLiteral("The window capture request was rejected."));
        return;
    }
    if (step_ == Step::Create) {
        const auto handle = results.value(QStringLiteral("session_handle"));
        const auto path = handle.canConvert<QDBusObjectPath>() ? handle.value<QDBusObjectPath>().path() : handle.toString();
        if (!path.startsWith(desktopPath + QStringLiteral("/session/"))) {
            fail(QStringLiteral("The window capture portal returned an invalid session."));
            return;
        }
        session_ = path;
        call(Step::Select, QStringLiteral("SelectSources"), {QVariant::fromValue(QDBusObjectPath(session_))},
             {{QStringLiteral("types"), windowSource}});
        return;
    }
    if (step_ == Step::Select) {
        call(Step::Start, QStringLiteral("Start"), {QVariant::fromValue(QDBusObjectPath(session_)), QString()});
        return;
    }

    const auto streams = results.value(QStringLiteral("streams"));
    if (!streams.canConvert<QDBusArgument>()) {
        fail(QStringLiteral("The desktop portal did not return a window stream."));
        return;
    }
    const auto array = streams.value<QDBusArgument>();
    array.beginArray();
    uint node = PW_ID_ANY;
    QVariantMap properties;
    if (!array.atEnd()) {
        array.beginStructure();
        array >> node >> properties;
        array.endStructure();
    }
    array.endArray();
    const auto serial = properties.value(QStringLiteral("pipewire-serial")).toString();
    if (node == PW_ID_ANY && serial.isEmpty()) {
        fail(QStringLiteral("The desktop portal returned an empty window stream."));
    } else {
        openRemote(node, serial);
    }
}

void WindowPortal::openRemote(uint node, const QString &serial)
{
    auto message = QDBusMessage::createMethodCall(portal, desktopPath, screenCast, QStringLiteral("OpenPipeWireRemote"));
    message << QVariant::fromValue(QDBusObjectPath(session_)) << QVariantMap();
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(message), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, node, serial](QDBusPendingCallWatcher *finished) {
        const QDBusPendingReply<QDBusUnixFileDescriptor> reply = *finished;
        finished->deleteLater();
        if (reply.isError() || !reply.value().isValid()) {
            fail(QStringLiteral("Could not open the window's PipeWire stream."));
            return;
        }

        frame_ = std::make_unique<PipeWireFrame>();
        connect(frame_.get(), &PipeWireFrame::failed, this, [this] {
            if (frame_) {
                fail(QStringLiteral("PipeWire could not read the selected window."));
            }
        }, Qt::QueuedConnection);
        connect(frame_.get(), &PipeWireFrame::captured, this, [this](const QImage &image) {
            if (frame_) {
                frame_.reset();
                timeout_.stop();
                emit captured(image);
            }
        }, Qt::QueuedConnection);
        if (!frame_->start(reply.value(), node, serial)) {
            fail(QStringLiteral("Could not start the window's PipeWire stream."));
            return;
        }
        timeout_.start(15000);
    });
}

void WindowPortal::closeRequest()
{
    if (!request_.isEmpty()) {
        auto bus = QDBusConnection::sessionBus();
        bus.disconnect(portal, request_, requestInterface, QStringLiteral("Response"),
                       this, SLOT(response(uint,QVariantMap)));
        bus.asyncCall(QDBusMessage::createMethodCall(portal, request_, requestInterface, QStringLiteral("Close")));
        request_.clear();
    }
}

void WindowPortal::fail(const QString &message)
{
    frame_.reset();
    closeRequest();
    timeout_.stop();
    emit failed(message);
}

}

#include "window_portal.moc"

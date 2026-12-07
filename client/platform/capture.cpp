#include "capture.h"

#ifdef Q_OS_MACOS
#include <CoreGraphics/CoreGraphics.h>
#endif

#include <QCursor>
#include <QGuiApplication>
#include <QImageReader>
#include <QPixmap>
#include <QScreen>
#include <QTimer>
#include <QUrl>
#include <cmath>

#ifdef Q_OS_LINUX
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusReply>
#include <QUuid>
#endif

namespace grab {
namespace {

bool coversWorkspace(const QImage &frame, const QRect &workspace)
{
    if (workspace.isEmpty()) {
        return false;
    }
    const qreal scaleX = qreal(frame.width()) / workspace.width();
    const qreal scaleY = qreal(frame.height()) / workspace.height();
    return scaleX >= 0.99 && scaleY >= 0.99 && std::abs(scaleX - scaleY) <= 0.015;
}

QList<QScreen *> displayOrder(QList<QScreen *> displays, QScreen *preferred)
{
    // Present the launch display last so it receives the initial keyboard focus.
    if (displays.removeOne(preferred)) {
        displays.append(preferred);
    }
    return displays;
}

}

QScreen *captureScreen()
{
#ifdef Q_OS_LINUX
    const auto screens = QGuiApplication::screens();
    if (screens.size() > 1 && QGuiApplication::platformName().startsWith(QLatin1String("wayland"))) {
        // Qt has no global cursor position when a Wayland client starts.
        const auto request = QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"),
            QStringLiteral("/KWin"), QStringLiteral("org.kde.KWin"), QStringLiteral("activeOutputName"));
        const QDBusReply<QString> active(QDBusConnection::sessionBus().call(request, QDBus::Block, 250));
        if (active.isValid()) {
            for (QScreen *screen : screens) {
                if (screen->name() == active.value()) {
                    return screen;
                }
            }
        }
    }
#endif
    QScreen *screen = QGuiApplication::screenAt(QCursor::pos());
    return screen ? screen : QGuiApplication::primaryScreen();
}

QImage frameForDisplay(const QImage &frame, const QRect &workspace, const QRect &display)
{
    if (display.isEmpty() || !coversWorkspace(frame, workspace)) {
        return frame;
    }
    const QRect geometry = display.translated(-workspace.topLeft());
    const qreal scaleX = qreal(frame.width()) / workspace.width();
    const qreal scaleY = qreal(frame.height()) / workspace.height();
    const int left = qRound(geometry.x() * scaleX);
    const int top = qRound(geometry.y() * scaleY);
    const int right = qRound((geometry.x() + geometry.width()) * scaleX);
    const int bottom = qRound((geometry.y() + geometry.height()) * scaleY);
    const QRect pixels = QRect(left, top, right - left, bottom - top).intersected(frame.rect());
    return pixels.isEmpty() ? frame : frame.copy(pixels);
}

CaptureRequest::CaptureRequest(QScreen *screen)
    : screen_(screen)
{
}

void CaptureRequest::start()
{
#ifdef Q_OS_MACOS
    if (!CGPreflightScreenCaptureAccess() && !CGRequestScreenCaptureAccess()) {
        emit failed(QStringLiteral("Allow Grab to record the screen in System Settings, then try again."));
        return;
    }
#endif
#ifdef Q_OS_LINUX
    if (QGuiApplication::platformName() != QStringLiteral("xcb")
        || qEnvironmentVariableIsSet("WAYLAND_DISPLAY")) {
        startPortal();
        return;
    }
#endif

    QList<DisplayFrame> frames;
    for (QScreen *display : displayOrder(QGuiApplication::screens(), screen_)) {
        QImage image = display->grabWindow(0).toImage();
        if (!image.isNull()) {
            frames.append({display, std::move(image)});
        }
    }
    if (frames.isEmpty()) {
        emit failed(QStringLiteral("Could not capture the display. Check your screen recording permissions."));
    } else {
        emit captured(frames);
    }
}

#ifdef Q_OS_LINUX
void CaptureRequest::startPortal()
{
    auto bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        emit failed(QStringLiteral("Could not connect to the desktop session bus."));
        return;
    }
    const QString service = QStringLiteral("org.freedesktop.portal.Desktop");
    const QString root = QStringLiteral("/org/freedesktop/portal/desktop");
    const QString requestInterface = QStringLiteral("org.freedesktop.portal.Request");
    const QString token = QStringLiteral("grab_") + QUuid::createUuid().toString(QUuid::Id128);
    QString sender = bus.baseService().mid(1);
    sender.replace(QLatin1Char('.'), QLatin1Char('_'));
    const QString path = root + QStringLiteral("/request/") + sender + QLatin1Char('/') + token;
    const auto responseSlot = SLOT(receiveResponse(uint,QVariantMap));
    if (!bus.connect(service, path, requestInterface, QStringLiteral("Response"), this, responseSlot)) {
        emit failed(QStringLiteral("Could not watch for a response from the screenshot portal."));
        return;
    }

    auto request = QDBusMessage::createMethodCall(service, root,
        QStringLiteral("org.freedesktop.portal.Screenshot"), QStringLiteral("Screenshot"));
    const QVariantMap options {
        { QStringLiteral("handle_token"), token },
        { QStringLiteral("interactive"), false },
    };
    request << QString() << options;
    auto *pending = new QDBusPendingCallWatcher(bus.asyncCall(request), this);
    connect(pending, &QDBusPendingCallWatcher::finished, this,
            [this, bus, service, path, requestInterface, responseSlot](QDBusPendingCallWatcher *watcher) mutable {
        const QDBusPendingReply<QDBusObjectPath> reply = *watcher;
        watcher->deleteLater();
        if (finished_) {
            return;
        }
        if (reply.isError()) {
            finished_ = true;
            emit failed(QStringLiteral("The screenshot portal could not start: %1").arg(reply.error().message()));
            return;
        }
        const QString actual = reply.value().path();
        if (actual != path) {
            bus.connect(service, actual, requestInterface, QStringLiteral("Response"), this, responseSlot);
        }
        QTimer::singleShot(120000, this, [this, bus, service, requestInterface, actual]() mutable {
            if (finished_) {
                return;
            }
            finished_ = true;
            const auto close = QDBusMessage::createMethodCall(service, actual, requestInterface, QStringLiteral("Close"));
            bus.asyncCall(close);
            emit failed(QStringLiteral("The screenshot portal did not respond."));
        });
    });
}
#endif

void CaptureRequest::receiveResponse(uint response, const QVariantMap &results)
{
    if (finished_) {
        return;
    }
    finished_ = true;
    if (response == 1) {
        emit cancelled();
        return;
    }
    if (response != 0) {
        emit failed(QStringLiteral("The screenshot portal could not capture the screen."));
        return;
    }
    const QUrl location(results.value(QStringLiteral("uri")).toString());
    if (!location.isLocalFile()) {
        emit failed(QStringLiteral("The screenshot portal did not return a local image."));
        return;
    }
    QImageReader reader(location.toLocalFile());
    const QImage frame = reader.read();
    if (frame.isNull()) {
        emit failed(QStringLiteral("Could not read the desktop screenshot: %1").arg(reader.errorString()));
        return;
    }
    if (!screen_) {
        screen_ = QGuiApplication::primaryScreen();
    }
    const auto displays = screen_ ? screen_->virtualSiblings() : QList<QScreen *>();
    if (displays.size() < 2 || !coversWorkspace(frame, screen_->virtualGeometry())) {
        emit captured({{screen_, frame}});
        return;
    }
    QList<DisplayFrame> frames;
    const QRect workspace = screen_->virtualGeometry();
    for (QScreen *display : displayOrder(displays, screen_)) {
        frames.append({display, frameForDisplay(frame, workspace, display->geometry())});
    }
    emit captured(frames);
}

}

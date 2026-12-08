#include "controllers.h"
#include "frame_provider.h"
#include "history.h"

#include <QDesktopServices>
#include <QEventLoop>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQmlEngine>
#include <QTimer>
#include <QtQuickTest/quicktest.h>

class DesktopIntegration : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString url READ url CONSTANT)
    Q_PROPERTY(QString token READ token CONSTANT)

public:
    DesktopIntegration() : frame_(640, 480, QImage::Format_RGB32)
    {
        for (int y = 0; y < frame_.height(); ++y) {
            auto *row = reinterpret_cast<QRgb *>(frame_.scanLine(y));
            for (int x = 0; x < frame_.width(); ++x) {
                row[x] = qRgb(x % 256, y % 256, (x + y) % 256);
            }
        }
    }

    QString url() const { return qEnvironmentVariable("GRAB_TEST_URL"); }
    QString token() const { return qEnvironmentVariable("GRAB_TEST_TOKEN"); }

    Q_INVOKABLE QObject *openSettings(QObject *scope)
    {
        return new grab::SettingsController(scope);
    }

    Q_INVOKABLE QObject *openHistory(QObject *scope)
    {
        return new grab::HistoryController(scope);
    }

    Q_INVOKABLE QObject *openSnip(QObject *scope)
    {
        QString error;
        auto config = grab::readConfig(&error);
        if (!error.isEmpty()) {
            qWarning().noquote() << error;
            return nullptr;
        }
        return new grab::SnipController(frame_, std::move(config), scope);
    }

    Q_INVOKABLE QObject *openPreview(QObject *scope, const QUrl &component, const QColor &color)
    {
        QImage frame(frame_.size(), frame_.format());
        frame.fill(color);
        auto *engine = new QQmlApplicationEngine(scope);
        auto *controller = new grab::SnipController(frame, grab::Config{}, engine);
        engine->addImageProvider(QStringLiteral("frame"), new grab::FrameProvider(frame));
        engine->setInitialProperties({{ QStringLiteral("controller"), QVariant::fromValue(controller) },
                                      { QStringLiteral("width"), frame.width() },
                                      { QStringLiteral("height"), frame.height() }});
        engine->load(component);
        return engine->rootObjects().value(0);
    }

    Q_INVOKABLE QString checkShare(const QUrl &link, const QRect &expected)
    {
        if (!link.toString().startsWith(url() + QStringLiteral("/s/"))) {
            return QStringLiteral("Unexpected share URL: ") + link.toString();
        }
        QEventLoop wait;
        QNetworkAccessManager network;
        QNetworkRequest request(link);
        request.setTransferTimeout(5000);
        auto *reply = network.get(request);
        connect(reply, &QNetworkReply::finished, &wait, &QEventLoop::quit);
        QTimer::singleShot(6000, &wait, &QEventLoop::quit);
        if (!reply->isFinished()) {
            wait.exec();
        }
        if (!reply->isFinished() || reply->error() != QNetworkReply::NoError) {
            return QStringLiteral("Could not download share: ") + reply->errorString();
        }
        if (reply->header(QNetworkRequest::ContentTypeHeader).toString() != QStringLiteral("image/png")) {
            return QStringLiteral("Share did not return image/png");
        }
        const QImage downloaded = QImage::fromData(reply->readAll(), "PNG");
        if (downloaded.convertToFormat(frame_.format()) != frame_.copy(expected)) {
            return QStringLiteral("Served PNG did not match the selected source pixels");
        }
        return {};
    }

public slots:
    void browse(const QUrl &url)
    {
        QNetworkRequest request(url);
        request.setTransferTimeout(10000);
        auto *reply = browser_.get(request);
        connect(reply, &QNetworkReply::finished, reply, &QObject::deleteLater);
    }

    void qmlEngineAvailable(QQmlEngine *engine)
    {
        if (token().isEmpty()) {
            QDesktopServices::setUrlHandler(QStringLiteral("http"), this, "browse");
        }
        engine->rootContext()->setContextProperty(QStringLiteral("integration"), this);
        engine->addImageProvider(QStringLiteral("frame"), new grab::FrameProvider(frame_));
    }

private:
    QImage frame_;
    QNetworkAccessManager browser_;
};

QUICK_TEST_MAIN_WITH_SETUP(grab_desktop_integration, DesktopIntegration)
#include "desktop_integration.moc"

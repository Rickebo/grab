#include "capture.h"
#include "config.h"
#include "controllers.h"
#include "desktop_services.h"

#include <QCursor>
#include <QGuiApplication>
#include <QPointer>
#include <QQmlApplicationEngine>
#include <QQuickImageProvider>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QScreen>
#include <QTextStream>
#include <QTimer>

namespace {

class FrameProvider final : public QQuickImageProvider
{
public:
    explicit FrameProvider(QImage image)
        : QQuickImageProvider(QQuickImageProvider::Image), image_(std::move(image))
    {
    }

    QImage requestImage(const QString &, QSize *size, const QSize &) override
    {
        if (size) {
            *size = image_.size();
        }
        return image_;
    }

private:
    QImage image_;
};

void reportError(const QString &error)
{
    QTextStream(stderr) << QStringLiteral("grab: ") << error << Qt::endl;
    grab::showNotification(error);
}

QQuickWindow *openWindow(QQmlApplicationEngine &engine, const QString &type, QObject &controller)
{
    engine.setInitialProperties({{ QStringLiteral("controller"), QVariant::fromValue(&controller) }});
    engine.loadFromModule(QStringLiteral("Grab"), type);
    if (engine.rootObjects().isEmpty()) {
        return nullptr;
    }
    return qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
}

}

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    QGuiApplication::setApplicationName(QStringLiteral("grab"));
    QQuickStyle::setStyle(QStringLiteral("Basic"));

    QQmlApplicationEngine engine;
    if (app.arguments().value(1) == QStringLiteral("settings")) {
        grab::SettingsController controller;
        auto *window = openWindow(engine, QStringLiteral("SettingsWindow"), controller);
        if (!window) {
            return 1;
        }
        window->show();
        return app.exec();
    }

    QString error;
    const auto config = grab::withEnvironmentOverrides(grab::readConfig(&error));
    if (error.isEmpty()) {
        error = grab::validateConfig(config);
    }
    if (!error.isEmpty()) {
        reportError(error + QStringLiteral(" Open grab settings to configure uploads."));
        return 1;
    }

    QPointer<QScreen> screen = QGuiApplication::screenAt(QCursor::pos());
    if (!screen) {
        screen = QGuiApplication::primaryScreen();
    }
    grab::CaptureRequest capture;
    QObject::connect(&capture, &grab::CaptureRequest::captured, &app, [&](const QImage &image) {
        const QImage frame = screen && screen->virtualSiblings().size() > 1
            ? grab::frameForDisplay(image, screen->virtualGeometry(), screen->geometry())
            : image;
        auto *controller = new grab::SnipController(frame, config, &engine);
        engine.addImageProvider(QStringLiteral("frame"), new FrameProvider(frame));
        auto *window = openWindow(engine, QStringLiteral("SnipWindow"), *controller);
        if (!window) {
            app.exit(1);
            return;
        }
        QObject::connect(controller, &grab::SnipController::closed, &app, &QCoreApplication::quit);
        window->setScreen(screen);
        window->showFullScreen();
    });
    QObject::connect(&capture, &grab::CaptureRequest::failed, &app, [&](const QString &message) {
        reportError(message);
        app.exit(1);
    });
    QObject::connect(&capture, &grab::CaptureRequest::cancelled, &app, &QCoreApplication::quit);
    QTimer::singleShot(0, &capture, &grab::CaptureRequest::start);
    return app.exec();
}

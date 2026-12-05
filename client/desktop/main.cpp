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
#include <cmath>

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

QImage frameOnScreen(const QImage &frame, QScreen *screen)
{
    if (!screen || screen->virtualSiblings().size() < 2) {
        return frame;
    }
    const QRect workspace = screen->virtualGeometry();
    if (workspace.isEmpty()) {
        return frame;
    }
    const QRect geometry = screen->geometry().translated(-workspace.topLeft());
    const qreal scaleX = qreal(frame.width()) / workspace.width();
    const qreal scaleY = qreal(frame.height()) / workspace.height();
    if (scaleX < 0.99 || scaleY < 0.99 || std::abs(scaleX - scaleY) > 0.015) {
        return frame;
    }
    const QRect pixels(
        QPoint(qRound(geometry.x() * scaleX), qRound(geometry.y() * scaleY)),
        QSize(qRound(geometry.width() * scaleX), qRound(geometry.height() * scaleY)));
    const QSize native = screen->size() * screen->devicePixelRatio();
    const auto region = frame.copy(pixels.intersected(frame.rect()));
    return region.scaled(native, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
}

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
        const QImage frame = frameOnScreen(image, screen);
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

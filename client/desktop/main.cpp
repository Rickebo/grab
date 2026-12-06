#include "capture.h"
#include "config.h"
#include "controllers.h"
#include "desktop_services.h"
#include "frame_provider.h"

#ifdef Q_OS_LINUX
#include "window_portal.h"
#endif

#include <QGuiApplication>
#include <QPointer>
#include <QQmlApplicationEngine>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QScreen>
#include <QTextStream>
#include <QTimer>
#include <functional>
#include <memory>

namespace {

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

    bool canCaptureWindow = false;
#ifdef Q_OS_LINUX
    canCaptureWindow = grab::portalWindowCaptureAvailable();
#endif
    const auto command = app.arguments().value(1);
    if (command == QStringLiteral("settings")) {
        QQmlApplicationEngine engine;
        grab::SettingsController controller(nullptr, canCaptureWindow);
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

    app.setQuitOnLastWindowClosed(false);
    QPointer<QScreen> screen = grab::captureScreen();
    QPointer<QQuickWindow> window;
    std::unique_ptr<QQmlApplicationEngine> preview;
    std::function<void()> chooseWindow;
    const auto showFrame = [&](const QImage &frame, bool windowSource) {
        preview = std::make_unique<QQmlApplicationEngine>();
        auto *controller = new grab::SnipController(frame, config, preview.get());
        controller->setWindowOptions(canCaptureWindow, windowSource);
        preview->addImageProvider(QStringLiteral("frame"), new grab::FrameProvider(frame));
        window = openWindow(*preview, QStringLiteral("SnipWindow"), *controller);
        if (!window) {
            app.exit(1);
            return;
        }
        QObject::connect(controller, &grab::SnipController::closed, &app, &QCoreApplication::quit);
        QObject::connect(controller, &grab::SnipController::windowRequested, &app, [&] {
            if (chooseWindow) {
                chooseWindow();
            }
        });
        if (screen) {
            window->setScreen(screen);
        }
        window->showFullScreen();
    };

#ifdef Q_OS_LINUX
    if (canCaptureWindow) {
        chooseWindow = [&] {
            if (window) {
                window->hide();
            }
            auto *picker = new grab::WindowPortal(&app);
            QObject::connect(picker, &grab::WindowPortal::captured, &app, [&, picker](const QImage &image) {
                picker->deleteLater();
                showFrame(image, true);
            });
            QObject::connect(picker, &grab::WindowPortal::failed, &app, [&, picker](const QString &message) {
                picker->deleteLater();
                reportError(message);
                if (window) {
                    window->showFullScreen();
                } else {
                    app.exit(1);
                }
            });
            QObject::connect(picker, &grab::WindowPortal::cancelled, &app, [&, picker] {
                picker->deleteLater();
                if (window) {
                    window->showFullScreen();
                } else {
                    app.quit();
                }
            });
            // Let the overlay's surface unmap before the desktop lists windows.
            QTimer::singleShot(0, picker, &grab::WindowPortal::start);
        };
    }
#endif

    if (command == QStringLiteral("window") || (chooseWindow && config.captureMode == QStringLiteral("window"))) {
        if (!chooseWindow) {
            reportError(QStringLiteral("Window capture is unavailable on this desktop."));
            return 1;
        }
        QTimer::singleShot(0, &app, chooseWindow);
        return app.exec();
    }

    grab::CaptureRequest capture(screen);
    QObject::connect(&capture, &grab::CaptureRequest::captured, &app, [&](const QImage &frame) {
        showFrame(frame, false);
    });
    QObject::connect(&capture, &grab::CaptureRequest::failed, &app, [&](const QString &message) {
        reportError(message);
        app.exit(1);
    });
    QObject::connect(&capture, &grab::CaptureRequest::cancelled, &app, &QCoreApplication::quit);
    QTimer::singleShot(0, &capture, &grab::CaptureRequest::start);
    return app.exec();
}

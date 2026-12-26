#include "capture.h"
#include "config.h"
#include "controllers.h"
#include "desktop_services.h"
#include "frame_provider.h"
#include "history.h"

#ifdef Q_OS_LINUX
#include "window_portal.h"
#elif defined(Q_OS_MACOS)
#include "finder_service.h"
#endif

#include <QApplication>
#include <QPointer>
#include <QQmlApplicationEngine>
#include <QQmlComponent>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QScreen>
#include <QTextStream>
#include <QTimer>
#include <functional>
#include <memory>
#include <vector>

namespace grab {
int uploadFromDesktop(QApplication &app, const QStringList &paths);
}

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

#ifdef Q_OS_LINUX
void prepareKdeOverlay(QQmlApplicationEngine &engine, QQuickWindow *window)
{
    if (!QGuiApplication::platformName().startsWith(QStringLiteral("wayland"))
        || !qEnvironmentVariable("XDG_CURRENT_DESKTOP").split(QLatin1Char(':')).contains(QStringLiteral("KDE"))) {
        return;
    }
    // Load the optional module before showing the window so KDE assigns its surface role up front.
    QQmlComponent layer(&engine, QUrl(QStringLiteral("qrc:/grab/KdeOverlay.qml")));
    if (layer.isReady()) {
        delete layer.createWithInitialProperties({{ QStringLiteral("overlay"), QVariant::fromValue(window) }});
    }
}
#endif

}

int main(int argc, char **argv)
{
    QApplication app(argc, argv);
    QGuiApplication::setApplicationName(QStringLiteral("grab"));
    if (app.arguments().value(1) == QStringLiteral("upload")) {
        const auto paths = app.arguments().mid(3);
        if (app.arguments().value(2) != QStringLiteral("--") || paths.isEmpty()) {
            return 2;
        }
        return grab::uploadFromDesktop(app, paths);
    }
    QQuickStyle::setStyle(QStringLiteral("Basic"));

    bool canCaptureWindow = false;
#ifdef Q_OS_LINUX
    canCaptureWindow = grab::portalWindowCaptureAvailable();
#endif
    const auto command = app.arguments().value(1, QStringLiteral("history"));
    if (command == QStringLiteral("settings") || command == QStringLiteral("history")) {
#ifdef Q_OS_MACOS
        grab::registerFinderService();
#endif
        grab::SettingsController settings(nullptr, canCaptureWindow);
        grab::HistoryController history;
        QQmlApplicationEngine settingsEngine;
        QQmlApplicationEngine historyEngine;
        QQuickWindow *settingsWindow = nullptr;
        QQuickWindow *historyWindow = nullptr;
        const auto showSettings = [&] {
            if (!settingsWindow) {
                settingsWindow = openWindow(settingsEngine, QStringLiteral("SettingsWindow"), settings);
            }
            if (!settingsWindow) {
                return false;
            }
            settingsWindow->show();
            settingsWindow->raise();
            settingsWindow->requestActivate();
            return true;
        };
        const auto showHistory = [&] {
            if (!historyWindow) {
                historyWindow = openWindow(historyEngine, QStringLiteral("HistoryWindow"), history);
            }
            if (!historyWindow) {
                return false;
            }
            historyWindow->show();
            historyWindow->raise();
            historyWindow->requestActivate();
            history.refresh();
            return true;
        };
        QObject::connect(&settings, &grab::SettingsController::uploadsRequested, &app, showHistory);
        QObject::connect(&history, &grab::HistoryController::settingsRequested, &app, showSettings);
        const bool opened = command == QStringLiteral("settings") ? showSettings() : showHistory();
        return opened ? app.exec() : 1;
    }

    QString error;
    const auto config = grab::withEnvironmentOverrides(grab::readConfig(&error));
    app.setQuitOnLastWindowClosed(false);
    QPointer<QScreen> screen = grab::captureScreen();
    std::vector<std::unique_ptr<QQmlApplicationEngine>> previews;
    QList<QPointer<QQuickWindow>> windows;
    QList<QPointer<QQuickWindow>> suspended;
    std::function<void()> chooseWindow;
    const auto showFrames = [&](const QList<grab::DisplayFrame> &frames, bool windowSource) {
        windows.clear();
        previews.clear();
        for (const auto &frame : frames) {
            auto preview = std::make_unique<QQmlApplicationEngine>();
            auto *controller = new grab::SnipController(frame.image, config, preview.get());
            controller->setConfigError(error);
            controller->setWindowOptions(canCaptureWindow, windowSource);
            preview->addImageProvider(QStringLiteral("frame"), new grab::FrameProvider(frame.image));
            auto *window = openWindow(*preview, QStringLiteral("SnipWindow"), *controller);
            if (!window) {
                app.exit(1);
                return;
            }
            QObject::connect(controller, &grab::SnipController::closed, &app, &QCoreApplication::quit);
            QObject::connect(controller, &grab::SnipController::windowRequested, &app, [&, window] {
                if (chooseWindow) {
                    screen = window->screen();
                    chooseWindow();
                }
            });
            QObject::connect(controller, &grab::SnipController::changed, &app, [&, window, controller] {
                if (controller->busy()) {
                    for (const auto &other : windows) {
                        if (other && other != window) {
                            other->hide();
                        }
                    }
                }
            });
            if (frame.screen) {
                window->setScreen(frame.screen);
                window->setGeometry(frame.screen->geometry());
            }
#ifdef Q_OS_LINUX
            prepareKdeOverlay(*preview, window);
#endif
            windows.append(window);
            previews.push_back(std::move(preview));
        }
        for (const auto &window : windows) {
            window->showFullScreen();
        }
        if (!windows.isEmpty()) {
            windows.constLast()->requestActivate();
        }
    };

#ifdef Q_OS_LINUX
    if (canCaptureWindow) {
        chooseWindow = [&] {
            suspended.clear();
            for (const auto &window : windows) {
                if (window && window->isVisible()) {
                    suspended.append(window);
                    window->hide();
                }
            }
            auto *picker = new grab::WindowPortal(&app);
            QObject::connect(picker, &grab::WindowPortal::captured, &app, [&, picker](const QImage &image) {
                picker->deleteLater();
                suspended.clear();
                showFrames({{screen, image}}, true);
            });
            const auto restore = [&] {
                for (const auto &window : suspended) {
                    if (window) {
                        window->showFullScreen();
                    }
                }
                suspended.clear();
            };
            QObject::connect(picker, &grab::WindowPortal::failed, &app, [&, picker, restore](const QString &message) {
                picker->deleteLater();
                reportError(message);
                if (suspended.isEmpty()) {
                    app.exit(1);
                } else {
                    restore();
                }
            });
            QObject::connect(picker, &grab::WindowPortal::cancelled, &app, [&, picker, restore] {
                picker->deleteLater();
                if (suspended.isEmpty()) {
                    app.quit();
                } else {
                    restore();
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
    QObject::connect(&capture, &grab::CaptureRequest::captured, &app, [&](const QList<grab::DisplayFrame> &frames) {
        showFrames(frames, false);
    });
    QObject::connect(&capture, &grab::CaptureRequest::failed, &app, [&](const QString &message) {
        reportError(message);
        app.exit(1);
    });
    QObject::connect(&capture, &grab::CaptureRequest::cancelled, &app, &QCoreApplication::quit);
    QTimer::singleShot(0, &capture, &grab::CaptureRequest::start);
    return app.exec();
}

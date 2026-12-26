#include "controllers.h"

#include "desktop_services.h"
#include "remote_upload.h"
#include "upload.h"

#include <QBuffer>
#include <QClipboard>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QNetworkReply>
#include <QTextStream>
#include <QTimer>
#include <QUuid>
#include <QtMath>
#include <cmath>
#include <memory>
#include <utility>

namespace grab {

SettingsController::SettingsController(QObject *parent, bool windowCapture)
    : QObject(parent), windowCapture_(windowCapture)
{
    QString error;
    const auto saved = readConfig(&error);
    serverUrl = saved.serverUrl;
    socks5Proxy = saved.socks5Proxy;
    token = saved.token;
    provider = saved.provider;
    remote = {
        { QStringLiteral("remoteUrl"), saved.remoteUrl },
        { QStringLiteral("shareBaseUrl"), saved.shareBaseUrl },
        { QStringLiteral("username"), saved.username },
        { QStringLiteral("secret"), saved.secret },
        { QStringLiteral("region"), saved.region },
        { QStringLiteral("sessionToken"), saved.sessionToken },
        { QStringLiteral("privateKey"), saved.privateKey },
        { QStringLiteral("knownHosts"), saved.knownHosts },
    };
    archiveFormat = saved.archiveFormat;
    retentionDays = saved.retentionDays;
    captureMode = saved.captureMode;
    doubleClickConfirms = saved.doubleClickConfirms;
    showMagnifier = saved.showMagnifier;
    if (!error.isEmpty()) {
        report(QStringLiteral("error"), error);
    }
}

SettingsController::~SettingsController()
{
    if (remoteThread_) {
        remoteThread_->wait();
    }
}

Config SettingsController::config() const
{
    return {
        .serverUrl = serverUrl,
        .socks5Proxy = socks5Proxy,
        .token = token,
        .archiveFormat = archiveFormat,
        .retentionDays = retentionDays,
        .provider = provider,
        .remoteUrl = remote.value(QStringLiteral("remoteUrl")).toString(),
        .shareBaseUrl = remote.value(QStringLiteral("shareBaseUrl")).toString(),
        .username = remote.value(QStringLiteral("username")).toString(),
        .secret = remote.value(QStringLiteral("secret")).toString(),
        .region = remote.value(QStringLiteral("region")).toString(),
        .sessionToken = remote.value(QStringLiteral("sessionToken")).toString(),
        .privateKey = remote.value(QStringLiteral("privateKey")).toString(),
        .knownHosts = remote.value(QStringLiteral("knownHosts")).toString(),
        .captureMode = captureMode,
        .doubleClickConfirms = doubleClickConfirms,
        .showMagnifier = showMagnifier,
    };
}

void SettingsController::save()
{
    QString error = validateConfig(config());
    if (!error.isEmpty() || !saveConfig(config(), &error)) {
        report(QStringLiteral("error"), error);
        return;
    }
    report(QStringLiteral("success"), QStringLiteral("Settings saved."));
}

void SettingsController::testConnection()
{
    if (busy()) {
        return;
    }
    QString error;
    serverInfo.clear();
    const auto destination = config();
    if (!destination.usesGrabServer()) {
        auto error = std::make_shared<QString>();
        remoteThread_ = QThread::create([destination, error] { testRemoteDestination(destination, error.get()); });
        remoteThread_->setParent(this);
        connect(remoteThread_, &QThread::finished, this, [this, error] {
            remoteThread_->deleteLater();
            remoteThread_ = nullptr;
            report(error->isEmpty() ? QStringLiteral("success") : QStringLiteral("error"),
                   error->isEmpty() ? QStringLiteral("Connected to the destination.") : *error);
        });
        remoteThread_->start();
        report(QStringLiteral("testing"), QStringLiteral("Testing connection…"));
        return;
    }
    reply_ = testServer(network_, destination, &error);
    if (!reply_) {
        report(QStringLiteral("error"), error);
        return;
    }
    connect(reply_, &QNetworkReply::finished, this, [this] {
        QString error;
        const QJsonObject data = responseObject(reply_, 200, &error);
        reply_->deleteLater();
        reply_.clear();
        if (!error.isEmpty()) {
            report(QStringLiteral("error"), error);
            return;
        }
        serverInfo = {
            { QStringLiteral("defaultRetentionDays"), data.value(QStringLiteral("default_retention_seconds")).toDouble() / 86400 },
            { QStringLiteral("maxRetentionDays"), data.value(QStringLiteral("max_retention_seconds")).toDouble() / 86400 },
            { QStringLiteral("maxUploadBytes"), data.value(QStringLiteral("max_upload_bytes")).toDouble() }
        };
        report(QStringLiteral("success"), QStringLiteral("Connected to the server."));
    });
    report(QStringLiteral("testing"), QStringLiteral("Testing connection…"));
}

void SettingsController::signIn()
{
    if (busy()) {
        return;
    }
    login_ = new LoginRequest(this);
    connect(login_, &LoginRequest::browserReady, this, [this](const QUrl &url) {
        if (QDesktopServices::openUrl(url)) {
            report(QStringLiteral("signingIn"), QStringLiteral("Finish signing in in your browser."));
        } else {
            login_->deleteLater();
            login_.clear();
            report(QStringLiteral("error"), QStringLiteral("Could not open a browser to sign in."));
        }
    });
    connect(login_, &LoginRequest::signedIn, this, [this] {
        login_->deleteLater();
        login_.clear();
        report(QStringLiteral("success"), QStringLiteral("Signed in. You can now test the connection."));
    });
    connect(login_, &LoginRequest::failed, this, [this](const QString &message) {
        login_->deleteLater();
        login_.clear();
        report(QStringLiteral("error"), message);
    });
    report(QStringLiteral("signingIn"), QStringLiteral("Checking browser sign-in…"));
    login_->start(config());
}

void SettingsController::cancelSignIn()
{
    if (login_) {
        delete login_.data();
        report(QStringLiteral("idle"), QStringLiteral("Sign-in canceled."));
    }
}

void SettingsController::signOut()
{
    if (busy()) {
        return;
    }
    QString error;
    if (!forgetSession(serverUrl, &error)) {
        report(QStringLiteral("error"), error);
        return;
    }
    report(QStringLiteral("success"), QStringLiteral("Saved sign-in removed."));
}

void SettingsController::report(const QString &kind, const QString &message)
{
    statusKind = kind;
    status = message;
    emit changed();
}

// Qt Quick caches images by URL across engines, including the previews for other displays.
SnipController::SnipController(QImage frame, Config config, QObject *parent)
    : QObject(parent), frame_(std::move(frame)), config_(std::move(config))
    , imageUrl_(QStringLiteral("image://frame/") + QUuid::createUuid().toString(QUuid::Id128))
    , temporary_(QDir::temp().filePath(QStringLiteral("grab-snip-XXXXXX")))
{
}

SnipController::~SnipController()
{
    if (remoteThread_) {
        remoteThread_->requestInterruption();
        remoteThread_->wait();
    }
}

QString SnipController::initialMode() const
{
    return windowSource_ || config_.captureMode == QStringLiteral("display") ? QStringLiteral("display")
                                                                           : QStringLiteral("region");
}

void SnipController::setWindowOptions(bool available, bool windowSource)
{
    windowCapture_ = available;
    windowSource_ = windowSource;
}

void SnipController::chooseWindow()
{
    if (windowCapture_ && !busy()) {
        emit windowRequested();
    }
}

QVariantMap SnipController::capabilities() const
{
    return {
        { QStringLiteral("region"), true },
        { QStringLiteral("fullDisplay"), true },
        { QStringLiteral("activeWindow"), false },
        { QStringLiteral("windowPick"), windowCapture_ },
        { QStringLiteral("coveredWindows"), windowCapture_ },
    };
}

void SnipController::confirm(qreal x, qreal y, qreal width, qreal height,
                             qreal displayWidth, qreal displayHeight)
{
    if (!std::isfinite(x) || !std::isfinite(y) || !std::isfinite(width) || !std::isfinite(height)
        || !std::isfinite(displayWidth) || !std::isfinite(displayHeight)
        || displayWidth <= 0 || displayHeight <= 0 || width <= 0 || height <= 0) {
        report(QStringLiteral("error"), QStringLiteral("Drag to select a region first."));
        return;
    }
    const auto horizontal = [displayWidth, this](qreal value) {
        return qBound(qreal(0), value / displayWidth, qreal(1)) * frame_.width();
    };
    const auto vertical = [displayHeight, this](qreal value) {
        return qBound(qreal(0), value / displayHeight, qreal(1)) * frame_.height();
    };
    const QRect pixels(QPoint(qFloor(horizontal(x)), qFloor(vertical(y))),
                       QSize(qCeil(horizontal(x + width)) - qFloor(horizontal(x)),
                             qCeil(vertical(y + height)) - qFloor(vertical(y))));
    upload(pixels);
}

bool SnipController::copyImage(int x, int y, int width, int height)
{
    const QRect pixels(x, y, width, height);
    if (busy() || !resultUrl.isEmpty() || pixels.isEmpty() || !frame_.rect().contains(pixels)) {
        return false;
    }
    const QImage image = frame_.copy(pixels);
    if (image.isNull()) {
        return false;
    }
#ifdef Q_OS_LINUX
    // The clipboard owner needs to outlive the screenshot overlay.
    QBuffer png;
    if (!png.open(QIODevice::WriteOnly) || !image.save(&png, "PNG")
        || !copyToClipboard(png.data(), QStringLiteral("image/png"))) {
        return false;
    }
#else
    QGuiApplication::clipboard()->setImage(image);
#endif
    showNotification(tr("Image copied"));
    emit closed(false);
    return true;
}

void SnipController::confirmFull()
{
    upload(frame_.rect());
}

void SnipController::cancel()
{
    if (reply_) {
        aborting_ = true;
        reply_->abort();
        return;
    }
    if (remoteThread_) {
        aborting_ = true;
        remoteThread_->requestInterruption();
        return;
    }
    emit closed(!resultUrl.isEmpty());
}

void SnipController::retryCopy()
{
    if (!resultUrl.isEmpty()) {
        copied = copyShareUrl(resultUrl);
        report(QStringLiteral("success"), copied ? QStringLiteral("Link copied.") : QStringLiteral("Copy the link below."));
        if (copied) {
            showNotification(QStringLiteral("Share link copied"));
            QTimer::singleShot(1500, this, [this] { emit closed(true); });
        }
    }
}

void SnipController::upload(const QRect &pixels)
{
    if (busy() || !resultUrl.isEmpty()) {
        return;
    }
    if (pixels.isEmpty()) {
        report(QStringLiteral("error"), QStringLiteral("Drag to select a region first."));
        return;
    }
    const auto configError = configError_.isEmpty() ? validateConfig(config_) : configError_;
    if (!configError.isEmpty()) {
        report(QStringLiteral("error"), configError + tr(" Open Grab settings to configure uploads."));
        return;
    }
    if (!temporary_.isValid()) {
        report(QStringLiteral("error"), QStringLiteral("Could not create a temporary screenshot."));
        return;
    }
    const auto path = temporary_.filePath(QStringLiteral("screenshot.png"));
    if (!frame_.copy(pixels).save(path, "PNG")) {
        report(QStringLiteral("error"), QStringLiteral("Could not save the selected capture."));
        return;
    }
    progress = -1;
    if (!config_.usesGrabServer()) {
        uploadRemote(path);
        return;
    }
    QString error;
    reply_ = sendUpload(network_, config_, path, &error);
    if (!reply_) {
        report(QStringLiteral("error"), error);
        return;
    }
    connect(reply_, &QNetworkReply::uploadProgress, this, [this](qint64 completed, qint64 total) {
        if (total > 0) {
            progress = qreal(completed) / qreal(total);
            emit changed();
        }
    });
    connect(reply_, &QNetworkReply::finished, this, [this] {
        auto *reply = reply_.data();
        reply_.clear();
        reply->deleteLater();
        QString error;
        const QUrl url = uploadUrl(reply, &error);
        finishUpload(url, error);
    });
    report(QStringLiteral("uploading"), QStringLiteral("Uploading screenshot…"));
}

void SnipController::uploadRemote(const QString &path)
{
    auto outcome = std::make_shared<std::pair<QUrl, QString>>();
    remoteThread_ = QThread::create([this, destination = config_, path, outcome] {
        int lastPercent = -1;
        outcome->first = uploadToRemote(destination, path, &outcome->second, [&](qint64 completed, qint64 total) {
            if (total > 0) {
                const auto percent = int(qreal(completed) / qreal(total) * 100);
                if (percent != lastPercent) {
                    lastPercent = percent;
                    QMetaObject::invokeMethod(this, [this, percent] {
                        progress = qreal(percent) / 100;
                        emit changed();
                    }, Qt::QueuedConnection);
                }
            }
            return !QThread::currentThread()->isInterruptionRequested();
        });
    });
    remoteThread_->setParent(this);
    connect(remoteThread_, &QThread::finished, this, [this, outcome] {
        remoteThread_->deleteLater();
        remoteThread_ = nullptr;
        finishUpload(outcome->first, outcome->second);
    });
    remoteThread_->start();
    report(QStringLiteral("uploading"), QStringLiteral("Uploading screenshot…"));
}

void SnipController::finishUpload(const QUrl &url, const QString &error)
{
    progress = -1;
    if (aborting_) {
        aborting_ = false;
        report(QStringLiteral("idle"), QStringLiteral("Upload canceled."));
        return;
    }
    if (!error.isEmpty()) {
        report(QStringLiteral("error"), error);
        return;
    }
    resultUrl = url.toString(QUrl::FullyEncoded);
    QTextStream(stdout) << resultUrl << Qt::endl;
    retryCopy();
}

void SnipController::report(const QString &kind, const QString &message)
{
    statusKind = kind;
    status = message;
    emit changed();
}

}

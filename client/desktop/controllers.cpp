#include "controllers.h"

#include "desktop_services.h"
#include "upload.h"

#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QNetworkReply>
#include <QTextStream>
#include <QTimer>
#include <QtMath>
#include <cmath>

namespace grab {

SettingsController::SettingsController(QObject *parent, bool windowCapture)
    : QObject(parent), windowCapture_(windowCapture)
{
    QString error;
    const auto saved = readConfig(&error);
    serverUrl = saved.serverUrl;
    token = saved.token;
    archiveFormat = saved.archiveFormat;
    retentionDays = saved.retentionDays;
    captureMode = saved.captureMode;
    doubleClickConfirms = saved.doubleClickConfirms;
    showMagnifier = saved.showMagnifier;
    if (!error.isEmpty()) {
        report(QStringLiteral("error"), error);
    }
}

Config SettingsController::config() const
{
    return {
        .serverUrl = serverUrl,
        .token = token,
        .archiveFormat = archiveFormat,
        .retentionDays = retentionDays,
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
    reply_ = testServer(network_, config(), &error);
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
    QString error;
    const auto url = login_->start(serverUrl, &error);
    if (!error.isEmpty() || !QDesktopServices::openUrl(url)) {
        login_->deleteLater();
        login_.clear();
        report(QStringLiteral("error"), error.isEmpty()
            ? QStringLiteral("Could not open a browser to sign in.") : error);
        return;
    }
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
    report(QStringLiteral("signingIn"), QStringLiteral("Finish signing in in your browser."));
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

SnipController::SnipController(QImage frame, Config config, QObject *parent)
    : QObject(parent), frame_(std::move(frame)), config_(std::move(config))
    , temporary_(QDir::temp().filePath(QStringLiteral("grab-snip-XXXXXX")))
{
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
    if (!temporary_.isValid()) {
        report(QStringLiteral("error"), QStringLiteral("Could not create a temporary screenshot."));
        return;
    }
    const auto path = temporary_.filePath(QStringLiteral("screenshot.png"));
    if (!frame_.copy(pixels).save(path, "PNG")) {
        report(QStringLiteral("error"), QStringLiteral("Could not save the selected capture."));
        return;
    }
    QString error;
    reply_ = sendUpload(network_, config_, path, &error);
    if (!reply_) {
        report(QStringLiteral("error"), error);
        return;
    }
    progress = -1;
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
        progress = -1;
        if (aborting_) {
            aborting_ = false;
            report(QStringLiteral("idle"), QStringLiteral("Upload canceled."));
            return;
        }
        QString error;
        const QUrl url = uploadUrl(reply, &error);
        if (!error.isEmpty()) {
            report(QStringLiteral("error"), error);
            return;
        }
        resultUrl = url.toString(QUrl::FullyEncoded);
        QTextStream(stdout) << resultUrl << Qt::endl;
        retryCopy();
    });
    report(QStringLiteral("uploading"), QStringLiteral("Uploading screenshot…"));
}

void SnipController::report(const QString &kind, const QString &message)
{
    statusKind = kind;
    status = message;
    emit changed();
}

}

#include "history.h"

#include "desktop_services.h"
#include "upload.h"

#include <QDateTime>
#include <QJsonArray>
#include <QLocale>
#include <QNetworkReply>
#include <QRegularExpression>
#include <algorithm>

namespace grab {

void HistoryController::refresh()
{
    if (busy()) {
        return;
    }
    items_.clear();
    next_.clear();
    QString error;
    config_ = withEnvironmentOverrides(readConfig(&error));
    if (error.isEmpty() && !config_.usesGrabServer()) {
        report(tr("Upload history is available for Grab servers."));
        return;
    }
    if (error.isEmpty()) {
        error = validateConfig(config_);
    }
    if (!error.isEmpty()) {
        report(error);
        return;
    }
    fetch({});
}

void HistoryController::loadMore()
{
    if (!busy() && more()) {
        fetch(next_);
    }
}

void HistoryController::fetch(const QString &before)
{
    QString error;
    reply_ = listUploads(network_, config_, before, &error);
    if (!reply_) {
        report(error);
        return;
    }
    connect(reply_, &QNetworkReply::finished, this, [this] {
        auto *reply = reply_.data();
        reply_.clear();
        reply->deleteLater();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (status == 404 || status == 405) {
            report(tr("This Grab server needs an update to show upload history."));
            return;
        }
        QString error;
        const auto result = responseObject(reply, 200, &error);
        if (!error.isEmpty()) {
            report(error);
            return;
        }
        static const QRegularExpression shareId(QStringLiteral("^[0-9a-f]{32}$"));
        for (const auto &item : result.value(QStringLiteral("items")).toArray()) {
            const auto entry = item.toObject();
            const auto id = entry.value(QStringLiteral("id")).toString();
            const auto url = serverBaseUrl(entry.value(QStringLiteral("url")).toString());
            if (!shareId.match(id).hasMatch() || url.isEmpty()) {
                continue;
            }
            const auto expiry = QDateTime::fromString(entry.value(QStringLiteral("expires_at")).toString(), Qt::ISODate);
            items_.append(QVariantMap{
                {QStringLiteral("id"), id},
                {QStringLiteral("name"), entry.value(QStringLiteral("name")).toString()},
                {QStringLiteral("url"), url.toString(QUrl::FullyEncoded)},
                {QStringLiteral("expires"), QLocale().toString(expiry.toLocalTime(), QLocale::ShortFormat)},
            });
        }
        next_ = result.value(QStringLiteral("next")).toString();
        report({});
    });
    report({});
}

void HistoryController::remove(const QString &id)
{
    if (busy()) {
        return;
    }
    const auto item = std::find_if(items_.cbegin(), items_.cend(), [&](const QVariant &entry) {
        return entry.toMap().value(QStringLiteral("id")).toString() == id;
    });
    if (item == items_.cend()) {
        return;
    }
    QString error;
    reply_ = deleteUpload(network_, config_, id, &error);
    if (!reply_) {
        report(error);
        return;
    }
    const auto index = std::distance(items_.cbegin(), item);
    connect(reply_, &QNetworkReply::finished, this, [this, index] {
        auto *reply = reply_.data();
        reply_.clear();
        reply->deleteLater();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (status == 404) {
            items_.removeAt(index);
            report(tr("This share is already unavailable."));
            return;
        }
        QString error;
        responseObject(reply, 204, &error);
        if (!error.isEmpty()) {
            report(error);
            return;
        }
        items_.removeAt(index);
        report(tr("Share deleted."));
    });
    report({});
}

void HistoryController::copy(const QString &url)
{
    report(copyShareUrl(url) ? tr("Link copied.") : tr("Could not copy the link."));
}

void HistoryController::report(const QString &message)
{
    message_ = message;
    emit changed();
}

}

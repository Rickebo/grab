#include "upload.h"

#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QUrlQuery>
#include <memory>

namespace grab {
namespace {

QNetworkRequest requestFor(const Config &config, const QString &route)
{
    QUrl endpoint = serverBaseUrl(config.serverUrl);
    QString basePath = endpoint.path();
    if (basePath.endsWith(QLatin1Char('/'))) {
        basePath.chop(1);
    }
    endpoint.setPath(basePath + route);
    QNetworkRequest request(endpoint);
    request.setRawHeader("Authorization", "Bearer " + config.token.trimmed().toUtf8());
    request.setRawHeader("Accept", "application/json");
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    request.setTransferTimeout(30000);
    return request;
}

}

QNetworkReply *sendUpload(QNetworkAccessManager &network, const Config &config, const QString &path,
                          QString *error)
{
    *error = validateConfig(config);
    if (!error->isEmpty()) {
        return nullptr;
    }
    auto file = std::make_unique<QFile>(path);
    const QFileInfo info(path);
    if (!info.isFile() || !file->open(QIODevice::ReadOnly)) {
        *error = QStringLiteral("Could not open %1 for upload.").arg(info.fileName());
        return nullptr;
    }

    QNetworkRequest request = requestFor(config, QStringLiteral("/api/v1/uploads"));
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("name"), QString::fromLatin1(QUrl::toPercentEncoding(info.fileName())));
    if (config.retentionDays > 0) {
        query.addQueryItem(QStringLiteral("retention_seconds"), QString::number(qint64(config.retentionDays) * 86400));
    }
    QUrl endpoint = request.url();
    endpoint.setQuery(query);
    request.setUrl(endpoint);
    request.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/octet-stream"));
    request.setHeader(QNetworkRequest::ContentLengthHeader, file->size());
    request.setAttribute(QNetworkRequest::DoNotBufferUploadDataAttribute, true);
    auto *reply = network.post(request, file.get());
    file.release()->setParent(reply);
    return reply;
}

QNetworkReply *testServer(QNetworkAccessManager &network, const Config &config, QString *error)
{
    *error = validateConfig(config);
    if (!error->isEmpty()) {
        return nullptr;
    }
    return network.get(requestFor(config, QStringLiteral("/api/v1/status")));
}

QJsonObject responseObject(QNetworkReply *reply, int expectedStatus, QString *error)
{
    const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    const auto data = QJsonDocument::fromJson(reply->readAll());
    if (status != expectedStatus || reply->error() != QNetworkReply::NoError || !data.isObject()) {
        const QString message = data.object().value(QStringLiteral("error")).toString();
        if (status == 401) {
            *error = QStringLiteral("The server rejected the upload token. Check it in grab settings.");
        } else if (!message.isEmpty()) {
            const auto authorization = reply->request().rawHeader("Authorization");
            const auto token = QString::fromUtf8(authorization.mid(7));
            *error = message;
            if (!token.isEmpty()) {
                error->replace(token, QStringLiteral("[redacted]"));
            }
        } else if (status == 0) {
            *error = reply->errorString();
        } else {
            *error = QStringLiteral("Unexpected response from the server (HTTP %1).").arg(status);
        }
        return {};
    }
    return data.object();
}

QUrl uploadUrl(QNetworkReply *reply, QString *error)
{
    const auto object = responseObject(reply, 201, error);
    if (!error->isEmpty()) {
        return {};
    }
    const auto url = serverBaseUrl(object.value(QStringLiteral("url")).toString());
    if (url.isEmpty()) {
        *error = QStringLiteral("The upload server returned an invalid share URL.");
    }
    return url;
}

}

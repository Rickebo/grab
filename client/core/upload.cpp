#include "upload.h"

#include "login.h"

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

QNetworkRequest requestFor(QNetworkAccessManager &network, const Config &config,
                           const QString &route, const QString &credential)
{
    network.setProxy(config.serverProxy());
    QNetworkRequest request(serverEndpoint(config.serverUrl, route));
    request.setRawHeader("Authorization", "Bearer " + credential.toUtf8());
    request.setAttribute(QNetworkRequest::User, config.token.trimmed().isEmpty());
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
    const QString credential = uploadCredential(config.serverUrl, config.token, error);
    if (!error->isEmpty()) {
        return nullptr;
    }
    auto file = std::make_unique<QFile>(path);
    const QFileInfo info(path);
    if (!info.isFile() || !file->open(QIODevice::ReadOnly)) {
        *error = QStringLiteral("Could not open %1 for upload.").arg(info.fileName());
        return nullptr;
    }

    QNetworkRequest request = requestFor(network, config, QStringLiteral("/api/v1/uploads"), credential);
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
    const QString credential = uploadCredential(config.serverUrl, config.token, error);
    if (!error->isEmpty()) {
        return nullptr;
    }
    return network.get(requestFor(network, config, QStringLiteral("/api/v1/status"), credential));
}

QJsonObject responseObject(QNetworkReply *reply, int expectedStatus, QString *error)
{
    const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    if (expectedStatus == 204 && status == 204 && reply->error() == QNetworkReply::NoError) {
        return {};
    }
    const auto data = QJsonDocument::fromJson(reply->readAll());
    if (status != expectedStatus || reply->error() != QNetworkReply::NoError || !data.isObject()) {
        const QString message = data.object().value(QStringLiteral("error")).toString();
        if (status == 401) {
            *error = reply->request().attribute(QNetworkRequest::User).toBool()
                ? QStringLiteral("The server rejected the session. Sign in again in grab settings or run grab login.")
                : QStringLiteral("The server rejected the upload token. Check it in grab settings.");
        } else if (status == 403 && message.isEmpty()) {
            *error = QStringLiteral("Access denied (HTTP 403). Check your VPN, DNS and proxy access to the server.");
        } else if (status == 413 && message.isEmpty()) {
            *error = QStringLiteral("File too large (HTTP 413). Check the server and reverse proxy upload limits.");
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

QNetworkReply *listUploads(QNetworkAccessManager &network, const Config &config,
                           const QString &before, QString *error)
{
    const QString credential = uploadCredential(config.serverUrl, config.token, error);
    if (!error->isEmpty()) {
        return nullptr;
    }
    auto request = requestFor(network, config, QStringLiteral("/api/v1/uploads"), credential);
    if (!before.isEmpty()) {
        QUrlQuery query;
        query.addQueryItem(QStringLiteral("before"), before);
        auto url = request.url();
        url.setQuery(query);
        request.setUrl(url);
    }
    return network.get(request);
}

QNetworkReply *deleteUpload(QNetworkAccessManager &network, const Config &config,
                            const QString &id, QString *error)
{
    const QString credential = uploadCredential(config.serverUrl, config.token, error);
    if (!error->isEmpty()) {
        return nullptr;
    }
    const QString route = QStringLiteral("/api/v1/uploads/") + id;
    return network.deleteResource(requestFor(network, config, route, credential));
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

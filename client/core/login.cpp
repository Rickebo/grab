#include "login.h"

#include "config.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QFile>
#include <QJsonDocument>
#include <QNetworkReply>
#include <QRandomGenerator>
#include <QTcpSocket>
#include <QUrlQuery>

namespace grab {
namespace {

QByteArray randomVerifier()
{
    QByteArray value(32, Qt::Uninitialized);
    auto *random = QRandomGenerator::system();
    for (auto &byte : value) {
        byte = char(random->generate() & 255);
    }
    return value.toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals);
}

QString sessionPath(const QString &server)
{
    auto endpoint = serverEndpoint(server, QStringLiteral("/api/v1/auth/session"));
    endpoint.setPort(endpoint.port() == (endpoint.scheme() == QStringLiteral("https") ? 443 : 80)
        ? -1 : endpoint.port());
    const auto key = QCryptographicHash::hash(endpoint.toEncoded(), QCryptographicHash::Sha256).toHex();
    return configPath() + QStringLiteral(".session-") + QString::fromLatin1(key);
}

bool validCredential(const QByteArray &value)
{
    const auto decoded = QByteArray::fromBase64Encoding(value,
        QByteArray::Base64UrlEncoding | QByteArray::AbortOnBase64DecodingErrors);
    return value.size() == 43 && decoded && decoded.decoded.size() == 32
        && decoded.decoded.toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals) == value;
}

void respond(QTcpSocket *socket, int status, const QByteArray &page)
{
    const QByteArray reason = status == 200 ? " OK" : " Bad Request";
    socket->write("HTTP/1.1 " + QByteArray::number(status) + reason
        + "\r\nConnection: close\r\nContent-Type: text/plain; charset=utf-8\r\n"
          "Referrer-Policy: no-referrer\r\nCache-Control: no-store\r\nContent-Length: "
        + QByteArray::number(page.size()) + "\r\n\r\n" + page);
    socket->disconnectFromHost();
}

}

QString uploadCredential(const QString &server, const QString &token, QString *error)
{
    if (!token.trimmed().isEmpty()) {
        return token.trimmed();
    }
    if (supportsBrowserLogin(serverBaseUrl(server))) {
        QFile cache(sessionPath(server));
        if (cache.open(QIODevice::ReadOnly)) {
            const auto data = QJsonDocument::fromJson(cache.read(4096)).object();
            const auto session = data.value(QStringLiteral("token")).toString();
            if (data.value(QStringLiteral("expires_at")).toInteger() > QDateTime::currentSecsSinceEpoch()
                && validCredential(session.toLatin1())) {
                return session;
            }
        }
    }
    *error = QStringLiteral("Sign in again in grab settings or run grab login.");
    return {};
}

bool forgetSession(const QString &server, QString *error)
{
    QFile cache(sessionPath(server));
    if (cache.exists() && !cache.remove()) {
        *error = QStringLiteral("Could not remove the saved sign-in session.");
        return false;
    }
    return true;
}

LoginRequest::LoginRequest(QObject *parent) : QObject(parent)
{
    listener_.setMaxPendingConnections(4);
    connect(&listener_, &QTcpServer::newConnection, this, &LoginRequest::receiveConnection);
    timeout_.setSingleShot(true);
    connect(&timeout_, &QTimer::timeout, this, [this] {
        listener_.close();
        emit failed(QStringLiteral("Browser sign-in timed out."));
    });
}

void LoginRequest::start(const Config &config)
{
    const auto error = validateConfig(config);
    if (!error.isEmpty()) {
        emit failed(error);
        return;
    }
    const auto url = serverEndpoint(config.serverUrl, QStringLiteral("/auth/login"));
    if (!supportsBrowserLogin(url)) {
        emit failed(tr("Use an HTTPS server URL to sign in."));
        return;
    }
    server_ = config.serverUrl;
    network_.setProxy(config.serverProxy());
    // An enabled login route rejects missing parameters with 400 without creating a grant.
    QNetworkRequest probe(url);
    probe.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    probe.setTransferTimeout(10000);
    auto *reply = network_.head(probe);
    connect(reply, &QNetworkReply::finished, this, [this, reply, url] {
        reply->deleteLater();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (status == 404) {
            emit failed(tr("Browser sign-in is unavailable at this server URL. Use an upload token or check the URL."));
        } else if (status == 403) {
            emit failed(tr("Sign-in access denied (HTTP 403). Check your VPN, DNS and proxy access to the server."));
        } else if (!status || status >= 500) {
            emit failed(tr("Cannot reach the sign-in service. %1").arg(reply->errorString()));
        } else {
            openCallback(url);
        }
    });
}

void LoginRequest::openCallback(QUrl url)
{
    if (!listener_.listen(QHostAddress::LocalHost)) {
        emit failed(tr("Could not start the local sign-in callback: %1").arg(listener_.errorString()));
        return;
    }
    state_ = randomVerifier();
    verifier_ = randomVerifier();
    const auto challenge = QCryptographicHash::hash(verifier_, QCryptographicHash::Sha256)
        .toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals);
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("port"), QString::number(listener_.serverPort()));
    query.addQueryItem(QStringLiteral("state"), QString::fromLatin1(state_));
    query.addQueryItem(QStringLiteral("challenge"), QString::fromLatin1(challenge));
    url.setQuery(query);
    timeout_.start(300000);
    emit browserReady(url);
}

void LoginRequest::receiveConnection()
{
    auto *socket = listener_.nextPendingConnection();
    socket->setReadBufferSize(8192);
    connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
    QTimer::singleShot(5000, socket, [socket] { socket->disconnectFromHost(); });
    connect(socket, &QTcpSocket::readyRead, this, [this, socket] {
        if (!socket->canReadLine() && socket->bytesAvailable() < 8192) {
            return;
        }
        const auto line = socket->readLine(8192).trimmed().split(' ');
        const QUrl target = line.size() == 3 && line.at(0) == "GET"
            ? QUrl::fromEncoded(line.at(1), QUrl::StrictMode) : QUrl();
        const QUrlQuery query(target);
        if (!listener_.isListening() || !target.isValid() || !target.isRelative()
            || !target.authority().isEmpty() || target.path() != QStringLiteral("/callback")
            || query.queryItemValue(QStringLiteral("state")).toLatin1() != state_) {
            respond(socket, 400, "Invalid sign-in callback.");
            return;
        }

        const auto code = query.queryItemValue(QStringLiteral("code")).toLatin1();
        listener_.close();
        timeout_.stop();
        if (!validCredential(code)) {
            connect(socket, &QTcpSocket::disconnected, this, [this] {
                emit failed(QStringLiteral("Browser sign-in was canceled or rejected."));
            });
            respond(socket, 400, "Sign-in failed. Return to grab to try again.");
            return;
        }
        respond(socket, 200, "Return to grab to finish signing in. You can close this tab.");
        exchange(code);
    });
}

void LoginRequest::exchange(const QByteArray &code)
{
    QNetworkRequest request(serverEndpoint(server_, QStringLiteral("/api/v1/auth/session")));
    request.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    request.setTransferTimeout(15000);
    const QJsonObject input {
        { QStringLiteral("code"), QString::fromLatin1(code) },
        { QStringLiteral("verifier"), QString::fromLatin1(verifier_) },
    };
    auto *reply = network_.post(request, QJsonDocument(input).toJson(QJsonDocument::Compact));
    connect(reply, &QNetworkReply::finished, this, [this, reply] {
        reply->deleteLater();
        const auto data = QJsonDocument::fromJson(reply->readAll()).object();
        const auto token = data.value(QStringLiteral("token")).toString();
        if (reply->error() != QNetworkReply::NoError
            || reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() != 200
            || !validCredential(token.toLatin1())
            || data.value(QStringLiteral("expires_at")).toInteger() <= QDateTime::currentSecsSinceEpoch()) {
            emit failed(QStringLiteral("Could not complete the server sign-in."));
            return;
        }
        QString error;
        if (!savePrivateJson(sessionPath(server_), data, &error)) {
            emit failed(error);
            return;
        }
        emit signedIn();
    });
}

}

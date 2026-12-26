#include "config.h"

#include "remote_upload.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QHostAddress>
#include <QStandardPaths>

namespace grab {

QString configPath()
{
    const QString overridePath = qEnvironmentVariable("GRAB_CONFIG_FILE");
    if (!overridePath.isEmpty()) {
        return overridePath;
    }
    return QStandardPaths::writableLocation(QStandardPaths::AppConfigLocation)
        + QStringLiteral("/config.json");
}

Config readConfig(QString *error)
{
    QFile file(configPath());
    if (!file.exists()) {
        return {};
    }
    if (!file.open(QIODevice::ReadOnly)) {
        *error = QStringLiteral("Could not read configuration: %1").arg(file.errorString());
        return {};
    }
    QJsonParseError parseError;
    const auto document = QJsonDocument::fromJson(file.readAll(), &parseError);
    if (!document.isObject()) {
        *error = QStringLiteral("Invalid configuration file: %1").arg(file.fileName());
        return {};
    }
    const auto object = document.object();
    return {
        .serverUrl = object.value(QStringLiteral("serverUrl")).toString(),
        .socks5Proxy = object.value(QStringLiteral("socks5Proxy")).toString(),
        .token = object.value(QStringLiteral("token")).toString(),
        .archiveFormat = object.value(QStringLiteral("archiveFormat")).toString(QStringLiteral("zip")),
        .retentionDays = object.value(QStringLiteral("retentionDays")).toInt(),
        .provider = object.value(QStringLiteral("provider")).toString(QStringLiteral("http")),
        .remoteUrl = object.value(QStringLiteral("remoteUrl")).toString(),
        .shareBaseUrl = object.value(QStringLiteral("shareBaseUrl")).toString(),
        .username = object.value(QStringLiteral("username")).toString(),
        .secret = object.value(QStringLiteral("secret")).toString(),
        .region = object.value(QStringLiteral("region")).toString(QStringLiteral("us-east-1")),
        .sessionToken = object.value(QStringLiteral("sessionToken")).toString(),
        .privateKey = object.value(QStringLiteral("privateKey")).toString(),
        .knownHosts = object.value(QStringLiteral("knownHosts")).toString(),
        .captureMode = object.value(QStringLiteral("captureMode")).toString(QStringLiteral("region")),
        .doubleClickConfirms = object.value(QStringLiteral("doubleClickConfirms")).toBool(),
        .showMagnifier = object.value(QStringLiteral("showMagnifier")).toBool(true),
    };
}

Config withEnvironmentOverrides(Config config)
{
    if (qEnvironmentVariableIsSet("GRAB_SERVER_URL")) {
        config.serverUrl = qEnvironmentVariable("GRAB_SERVER_URL");
        config.provider = QStringLiteral("http");
    }
    if (qEnvironmentVariableIsSet("GRAB_TOKEN")) {
        config.token = qEnvironmentVariable("GRAB_TOKEN");
    }
    return config;
}

bool savePrivateJson(const QString &path, const QJsonObject &data, QString *error)
{
    if (!QDir().mkpath(QFileInfo(path).absolutePath())) {
        *error = QStringLiteral("Could not create the configuration directory.");
        return false;
    }
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly)) {
        *error = QStringLiteral("Could not open configuration: %1").arg(file.errorString());
        return false;
    }
    if (!file.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner)) {
        *error = QStringLiteral("Could not set private permissions for the configuration file.");
        return false;
    }
    const QByteArray json = QJsonDocument(data).toJson();
    if (file.write(json) != json.size() || !file.commit()) {
        *error = QStringLiteral("Could not save configuration: %1").arg(file.errorString());
        return false;
    }
    return true;
}

bool saveConfig(const Config &config, QString *error)
{
    const QJsonObject data {
        { QStringLiteral("serverUrl"), config.serverUrl.trimmed() },
        { QStringLiteral("socks5Proxy"), config.socks5Proxy },
        { QStringLiteral("token"), config.token.trimmed() },
        { QStringLiteral("archiveFormat"), config.archiveFormat },
        { QStringLiteral("retentionDays"), config.retentionDays },
        { QStringLiteral("provider"), config.provider },
        { QStringLiteral("remoteUrl"), config.remoteUrl },
        { QStringLiteral("shareBaseUrl"), config.shareBaseUrl },
        { QStringLiteral("username"), config.username },
        { QStringLiteral("secret"), config.secret },
        { QStringLiteral("region"), config.region },
        { QStringLiteral("sessionToken"), config.sessionToken },
        { QStringLiteral("privateKey"), config.privateKey },
        { QStringLiteral("knownHosts"), config.knownHosts },
        { QStringLiteral("captureMode"), config.captureMode },
        { QStringLiteral("doubleClickConfirms"), config.doubleClickConfirms },
        { QStringLiteral("showMagnifier"), config.showMagnifier },
    };
    return savePrivateJson(configPath(), data, error);
}

QUrl serverBaseUrl(const QString &input)
{
    QUrl url(input.trimmed(), QUrl::StrictMode);
    if (!url.isValid() || url.host().isEmpty() || !url.userInfo().isEmpty()
        || url.hasQuery() || url.hasFragment()
        || (url.scheme() != QStringLiteral("https") && url.scheme() != QStringLiteral("http"))) {
        return {};
    }
    return url;
}

QUrl serverEndpoint(const QString &base, const QString &route)
{
    auto endpoint = serverBaseUrl(base);
    if (!endpoint.isEmpty()) {
        auto path = endpoint.path(QUrl::FullyEncoded);
        while (path.endsWith(QLatin1Char('/'))) {
            path.chop(1);
        }
        endpoint.setPath(path + route, QUrl::StrictMode);
    }
    return endpoint;
}

bool supportsBrowserLogin(const QUrl &url)
{
    return url.scheme() == QStringLiteral("https")
        || (url.scheme() == QStringLiteral("http")
            && (url.host().compare(QStringLiteral("localhost"), Qt::CaseInsensitive) == 0
                || QHostAddress(url.host()).isLoopback()));
}

QNetworkProxy Config::serverProxy() const
{
    if (socks5Proxy.isEmpty()) {
        return {};
    }
    const QUrl proxy(socks5Proxy);
    return QNetworkProxy(QNetworkProxy::Socks5Proxy, proxy.host(), proxy.port());
}

QString validateConfig(const Config &config)
{
    if (config.archiveFormat != QStringLiteral("zip") && config.archiveFormat != QStringLiteral("tar.zst")) {
        return QStringLiteral("Choose ZIP or TAR.ZST for directory uploads.");
    }
    if (config.retentionDays < 0) {
        return QStringLiteral("Retention must be a positive number of days or the server default.");
    }
    if (config.captureMode != QStringLiteral("region") && config.captureMode != QStringLiteral("display")
        && config.captureMode != QStringLiteral("window")) {
        return QStringLiteral("Choose a default capture mode.");
    }
    if (!config.usesGrabServer()) {
        return validateRemoteDestination(config);
    }
    if (!config.socks5Proxy.isEmpty()) {
        const QUrl proxy(config.socks5Proxy, QUrl::StrictMode);
        if (!proxy.isValid() || proxy.scheme() != QStringLiteral("socks5") || proxy.host().isEmpty()
            || proxy.port() < 1 || !proxy.userInfo().isEmpty() || !proxy.path().isEmpty()
            || proxy.hasQuery() || proxy.hasFragment()) {
            return QStringLiteral("Set socks5Proxy to socks5://host:port or leave it empty.");
        }
    }
    if (serverBaseUrl(config.serverUrl).isEmpty()) {
        return QStringLiteral("Enter an HTTP or HTTPS server URL.");
    }
    const QString token = config.token.trimmed();
    if (token.contains(QLatin1Char('\n')) || token.contains(QLatin1Char('\r'))) {
        return QStringLiteral("Enter a valid upload token.");
    }
    if (token.isEmpty() && !supportsBrowserLogin(serverBaseUrl(config.serverUrl))) {
        return QStringLiteral("Use HTTPS for browser sign-in, or enter an upload token.");
    }
    return {};
}

}

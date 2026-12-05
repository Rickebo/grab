#include "config.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QStandardPaths>

namespace grab {
namespace {

QString configPath()
{
    const QString overridePath = qEnvironmentVariable("GRAB_CONFIG_FILE");
    if (!overridePath.isEmpty()) {
        return overridePath;
    }
    return QStandardPaths::writableLocation(QStandardPaths::AppConfigLocation)
        + QStringLiteral("/config.json");
}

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
        .token = object.value(QStringLiteral("token")).toString(),
        .archiveFormat = object.value(QStringLiteral("archiveFormat")).toString(QStringLiteral("zip")),
        .retentionDays = object.value(QStringLiteral("retentionDays")).toInt(),
    };
}

Config withEnvironmentOverrides(Config config)
{
    if (qEnvironmentVariableIsSet("GRAB_SERVER_URL")) {
        config.serverUrl = qEnvironmentVariable("GRAB_SERVER_URL");
    }
    if (qEnvironmentVariableIsSet("GRAB_TOKEN")) {
        config.token = qEnvironmentVariable("GRAB_TOKEN");
    }
    return config;
}

bool saveConfig(const Config &config, QString *error)
{
    const QString path = configPath();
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
    const QJsonObject data {
        { QStringLiteral("serverUrl"), config.serverUrl.trimmed() },
        { QStringLiteral("token"), config.token.trimmed() },
        { QStringLiteral("archiveFormat"), config.archiveFormat },
        { QStringLiteral("retentionDays"), config.retentionDays },
    };
    const QByteArray json = QJsonDocument(data).toJson();
    if (file.write(json) != json.size() || !file.commit()) {
        *error = QStringLiteral("Could not save configuration: %1").arg(file.errorString());
        return false;
    }
    return true;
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

QString validateConfig(const Config &config)
{
    if (serverBaseUrl(config.serverUrl).isEmpty()) {
        return QStringLiteral("Enter an HTTP or HTTPS server URL.");
    }
    const QString token = config.token.trimmed();
    if (token.isEmpty() || token.contains(QLatin1Char('\n')) || token.contains(QLatin1Char('\r'))) {
        return QStringLiteral("Enter a valid upload token.");
    }
    if (config.archiveFormat != QStringLiteral("zip") && config.archiveFormat != QStringLiteral("tar.zst")) {
        return QStringLiteral("Choose ZIP or TAR.ZST for directory uploads.");
    }
    if (config.retentionDays < 0) {
        return QStringLiteral("Retention must be a positive number of days or the server default.");
    }
    return {};
}

}

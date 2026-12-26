#pragma once

#include <QJsonObject>
#include <QNetworkProxy>
#include <QString>
#include <QUrl>

namespace grab {

struct Config {
    QString serverUrl;
    QString socks5Proxy;
    QString token;
    QString archiveFormat = QStringLiteral("zip");
    int retentionDays = 0;
    QString provider = QStringLiteral("http");
    QString remoteUrl;
    QString shareBaseUrl;
    QString username;
    QString secret;
    QString region = QStringLiteral("us-east-1");
    QString sessionToken;
    QString privateKey;
    QString knownHosts;
    QString captureMode = QStringLiteral("region");
    bool doubleClickConfirms = false;
    bool showMagnifier = true;

    QNetworkProxy serverProxy() const;
    bool usesGrabServer() const { return provider == QStringLiteral("http"); }
};

Config readConfig(QString *error);
Config withEnvironmentOverrides(Config config);
bool saveConfig(const Config &config, QString *error);
QUrl serverBaseUrl(const QString &input);
QUrl serverEndpoint(const QString &base, const QString &route);
bool supportsBrowserLogin(const QUrl &url);
QString configPath();
bool savePrivateJson(const QString &path, const QJsonObject &data, QString *error);
QString validateConfig(const Config &config);

}

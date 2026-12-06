#pragma once

#include <QJsonObject>
#include <QString>
#include <QUrl>

namespace grab {

struct Config {
    QString serverUrl;
    QString token;
    QString archiveFormat = QStringLiteral("zip");
    int retentionDays = 0;
    QString captureMode = QStringLiteral("region");
    bool doubleClickConfirms = false;
    bool showMagnifier = true;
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

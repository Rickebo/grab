#pragma once

#include <QString>
#include <QUrl>

namespace grab {

struct Config {
    QString serverUrl;
    QString token;
    QString archiveFormat = QStringLiteral("zip");
    int retentionDays = 0;
};

Config readConfig(QString *error);
Config withEnvironmentOverrides(Config config);
bool saveConfig(const Config &config, QString *error);
QUrl serverBaseUrl(const QString &input);
QString validateConfig(const Config &config);

}

#pragma once

#include "config.h"

#include <QJsonObject>

class QNetworkAccessManager;
class QNetworkReply;

namespace grab {

QNetworkReply *sendUpload(QNetworkAccessManager &network, const Config &config, const QString &path,
                          QString *error);
QNetworkReply *testServer(QNetworkAccessManager &network, const Config &config, QString *error);
QNetworkReply *listUploads(QNetworkAccessManager &network, const Config &config,
                           const QString &before, QString *error);
QNetworkReply *deleteUpload(QNetworkAccessManager &network, const Config &config,
                            const QString &id, QString *error);
QJsonObject responseObject(QNetworkReply *reply, int expectedStatus, QString *error);
QUrl uploadUrl(QNetworkReply *reply, QString *error);

}

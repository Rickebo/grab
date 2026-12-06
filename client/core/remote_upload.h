#pragma once

#include <QUrl>

#include <functional>

namespace grab {

struct Config;

using UploadProgress = std::function<bool(qint64 completed, qint64 total)>;

QString validateRemoteDestination(const Config &config);
bool testRemoteDestination(const Config &config, QString *error);
QUrl uploadToRemote(const Config &config, const QString &path, QString *error,
                    UploadProgress progress = {});

}

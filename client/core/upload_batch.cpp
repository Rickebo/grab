#include "upload_batch.h"

#include "config.h"
#include "directory_archive.h"
#include "remote_upload.h"
#include "upload.h"

#include <QDir>
#include <QEventLoop>
#include <QFileInfo>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QTemporaryDir>
#include <QTextStream>
#include <memory>

namespace grab {

void UploadBatch::cancel()
{
    requestInterruption();
    emit abortRequest();
}

QUrl UploadBatch::uploadFile(QNetworkAccessManager &network, const Config &config, const QString &path,
                             const QString &label, QString *error)
{
    int last = -1;
    const auto update = [&](qint64 sent, qint64 total) {
        if (total > 0) {
            const int percent = int(100.0 * sent / total);
            if (percent != last) {
                last = percent;
                emit progress(label, percent);
            }
        }
        return !isInterruptionRequested();
    };
    emit progress(label, -1);
    if (!config.usesGrabServer()) {
        return uploadToRemote(config, path, error, update);
    }
    std::unique_ptr<QNetworkReply> reply(sendUpload(network, config, path, error));
    if (!reply) {
        return {};
    }
    QEventLoop loop;
    QObject::connect(reply.get(), &QNetworkReply::finished, &loop, &QEventLoop::quit);
    connect(reply.get(), &QNetworkReply::uploadProgress, &loop, update);
    connect(this, &UploadBatch::abortRequest, reply.get(), &QNetworkReply::abort);
    if (isInterruptionRequested()) {
        reply->abort();
        return {};
    }
    if (!reply->isFinished()) {
        loop.exec();
    }
    if (isInterruptionRequested()) {
        return {};
    }
    const auto url = uploadUrl(reply.get(), error);
    const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    if (!error->isEmpty() && (status == 0 || status >= 500)) {
        *error += QStringLiteral(" Check the server, then retry the upload.");
    }
    return url;
}

void UploadBatch::run()
{
    QString error;
    const auto config = withEnvironmentOverrides(readConfig(&error));
    if (error.isEmpty()) {
        error = validateConfig(config);
    }
    if (!error.isEmpty()) {
        error += QStringLiteral(" Open grab settings to configure uploads.");
        QTextStream(stderr) << QStringLiteral("grab: ") << error << Qt::endl;
        errors.append(error);
        return;
    }

    QNetworkAccessManager network;
    QTextStream output(stdout);
    int index = 0;
    for (const auto &path : paths_) {
        if (isInterruptionRequested()) {
            cancelled = true;
            return;
        }
        const QFileInfo info(QDir::cleanPath(QFileInfo(path).absoluteFilePath()));
        const auto item = tr("%1 of %2 · %3").arg(++index).arg(paths_.size()).arg(info.fileName());
        QString uploadPath = info.absoluteFilePath();
        std::unique_ptr<QTemporaryDir> temporary;
        error.clear();
        if (info.isDir()) {
            emit progress(tr("Archiving %1").arg(item), -1);
            temporary = std::make_unique<QTemporaryDir>(QDir::temp().filePath(QStringLiteral("grab-archive-XXXXXX")));
            if (!temporary->isValid()) {
                error = temporary->errorString();
            } else {
                uploadPath = temporary->filePath(info.fileName() + QLatin1Char('.') + config.archiveFormat);
                archiveDirectory(info.absoluteFilePath(), config.archiveFormat, uploadPath, &error);
            }
        }

        if (error.isEmpty() && !isInterruptionRequested()) {
            const auto url = uploadFile(network, config, uploadPath, tr("Uploading %1").arg(item), &error);
            if (url.isValid() && !url.isEmpty()) {
                const QString link = url.toString(QUrl::FullyEncoded);
                links.append(link);
                output << link << Qt::endl;
            }
        }
        if (isInterruptionRequested()) {
            cancelled = true;
            return;
        }
        if (!error.isEmpty()) {
            errors.append(path + QStringLiteral(": ") + error);
            QTextStream(stderr) << QStringLiteral("grab: ") << errors.last() << Qt::endl;
        }
    }
}
}

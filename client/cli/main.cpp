#include "directory_archive.h"
#include "config.h"
#include "desktop_services.h"
#include "upload.h"

#include <QCommandLineParser>
#include <QCoreApplication>
#include <QDir>
#include <QEventLoop>
#include <QFile>
#include <QFileInfo>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QProcess>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTextStream>
#include <memory>

#ifdef Q_OS_UNIX
#include <unistd.h>
#endif

namespace {

int openDesktop(const QString &command)
{
    const QString executable = QStandardPaths::findExecutable(QStringLiteral("grab-desktop"),
        { QCoreApplication::applicationDirPath() });
    if (executable.isEmpty()) {
        QTextStream(stderr) << QStringLiteral("grab: the desktop app was not found.\n");
        return 1;
    }
#ifdef Q_OS_UNIX
    QByteArray path = QFile::encodeName(executable);
    QByteArray argument = command.toUtf8();
    char *args[] = { path.data(), argument.data(), nullptr };
    execv(path.constData(), args);
    QTextStream(stderr) << QStringLiteral("grab: could not run the desktop app.\n");
    return 1;
#else
    QProcess process;
    process.setProcessChannelMode(QProcess::ForwardedChannels);
    process.start(executable, { command });
    if (!process.waitForStarted() || !process.waitForFinished(-1)
        || process.exitStatus() != QProcess::NormalExit) {
        QTextStream(stderr) << QStringLiteral("grab: could not run the desktop app.\n");
        return 1;
    }
    return process.exitCode();
#endif
}

int uploadPaths(const QStringList &paths, bool desktopNotification)
{
    QString error;
    const auto config = grab::withEnvironmentOverrides(grab::readConfig(&error));
    if (error.isEmpty()) {
        error = grab::validateConfig(config);
    }
    if (!error.isEmpty()) {
        error += QStringLiteral(" Open grab settings to configure uploads.");
        QTextStream(stderr) << QStringLiteral("grab: ") << error << Qt::endl;
        if (desktopNotification) {
            grab::showNotification(error);
        }
        return 1;
    }

    QStringList urls;
    bool failed = false;
    QNetworkAccessManager network;
    QTextStream output(stdout);
    QTextStream errors(stderr);
    for (const auto &path : paths) {
        const QFileInfo info(QDir::cleanPath(QFileInfo(path).absoluteFilePath()));
        QString uploadPath = info.absoluteFilePath();
        std::unique_ptr<QTemporaryDir> temporary;
        error.clear();
        if (info.isDir()) {
            temporary = std::make_unique<QTemporaryDir>(QDir::temp().filePath(QStringLiteral("grab-archive-XXXXXX")));
            if (!temporary->isValid()) {
                error = temporary->errorString();
            } else {
                uploadPath = temporary->filePath(info.fileName() + QLatin1Char('.') + config.archiveFormat);
                grab::archiveDirectory(info.absoluteFilePath(), config.archiveFormat, uploadPath, &error);
            }
        }

        if (error.isEmpty()) {
            std::unique_ptr<QNetworkReply> reply(grab::sendUpload(network, config, uploadPath, &error));
            if (reply) {
                QEventLoop loop;
                QObject::connect(reply.get(), &QNetworkReply::finished, &loop, &QEventLoop::quit);
                if (!reply->isFinished()) {
                    loop.exec();
                }
                const auto url = grab::uploadUrl(reply.get(), &error);
                const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
                if (!error.isEmpty() && (status == 0 || status >= 500)) {
                    error += QStringLiteral(" Check the server, then retry the upload.");
                }
                if (url.isValid() && !url.isEmpty()) {
                    const QString link = url.toString(QUrl::FullyEncoded);
                    urls.append(link);
                    output << link << Qt::endl;
                }
            }
        }
        if (!error.isEmpty()) {
            failed = true;
            errors << QStringLiteral("grab: ") << path << QStringLiteral(": ") << error << Qt::endl;
            if (desktopNotification) {
                grab::showNotification(error);
            }
        }
    }
    if (!urls.isEmpty()) {
        const bool copied = grab::copyShareUrl(urls.join(QLatin1Char('\n')));
        if (desktopNotification) {
            grab::showNotification(copied ? QStringLiteral("Share link copied") : urls.join(QLatin1Char('\n')));
        }
    }
    return failed ? 1 : 0;
}

}

int main(int argc, char **argv)
{
    QCoreApplication application(argc, argv);
    QCoreApplication::setApplicationName(QStringLiteral("grab"));
    QCoreApplication::setApplicationVersion(QStringLiteral(GRAB_VERSION));
    QCommandLineParser parser;
    parser.setApplicationDescription(QStringLiteral("Upload files or capture a screenshot and get a share link."));
    parser.addHelpOption();
    parser.addVersionOption();
    const QCommandLineOption notify(QStringLiteral("notify"), QStringLiteral("Show desktop upload notifications."));
    parser.addOption(notify);
    parser.addPositionalArgument(QStringLiteral("command"), QStringLiteral("upload, snip, or settings"));
    parser.addPositionalArgument(QStringLiteral("paths"), QStringLiteral("Files or directories to upload."),
        QStringLiteral("[path…]"));
    parser.process(application);
    const auto positional = parser.positionalArguments();
    if (positional.isEmpty()) {
        parser.showHelp(2);
    }
    const auto command = positional.constFirst();
    if (command == QStringLiteral("upload") && positional.size() > 1) {
        return uploadPaths(positional.mid(1), parser.isSet(notify));
    }
    if ((command == QStringLiteral("snip") || command == QStringLiteral("settings")) && positional.size() == 1) {
        return openDesktop(command);
    }
    parser.showHelp(2);
}

#include "config.h"
#include "desktop_services.h"
#include "login.h"
#include "upload.h"
#include "upload_batch.h"

#include <QCommandLineParser>
#include <QCoreApplication>
#include <QDir>
#include <QEventLoop>
#include <QFile>
#include <QNetworkReply>
#include <QProcess>
#include <QStandardPaths>
#include <QTextStream>

#ifdef Q_OS_UNIX
#include <unistd.h>
#endif

namespace {

int openDesktop(const QString &command)
{
    const auto directory = QCoreApplication::applicationDirPath();
    QStringList locations{directory};
#ifdef Q_OS_MACOS
    locations.append(QDir(directory).filePath(QStringLiteral("grab-desktop.app/Contents/MacOS")));
#endif
    const auto executable = QStandardPaths::findExecutable(QStringLiteral("grab-desktop"), locations);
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

int browserSession(bool signIn)
{
    QString error;
    const auto config = grab::withEnvironmentOverrides(grab::readConfig(&error));
    const auto server = grab::serverBaseUrl(config.serverUrl);
    if (error.isEmpty() && server.isEmpty()) {
        error = QStringLiteral("Set the server URL in grab settings or GRAB_SERVER_URL.");
    }

    if (error.isEmpty() && !signIn) {
        grab::forgetSession(config.serverUrl, &error);
    }
    QTextStream messages(stderr);
    if (!error.isEmpty()) {
        messages << QStringLiteral("grab: ") << error << Qt::endl;
        return 1;
    }
    if (!signIn) {
        messages << QStringLiteral("Saved sign-in removed.\n");
        return 0;
    }

    QEventLoop wait;
    if (!config.token.trimmed().isEmpty()) {
        QNetworkAccessManager network;
        if (auto *reply = grab::testServer(network, config, &error)) {
            QObject::connect(reply, &QNetworkReply::finished, &wait, &QEventLoop::quit);
            if (!reply->isFinished()) {
                wait.exec();
            }
            grab::responseObject(reply, 200, &error);
        }
        if (!error.isEmpty()) {
            messages << QStringLiteral("grab: ") << error << Qt::endl;
            return 1;
        }
        messages << QStringLiteral("Upload token accepted. Browser sign-in is not needed.") << Qt::endl;
        return 0;
    }

    grab::LoginRequest request;
    QObject::connect(&request, &grab::LoginRequest::browserReady, &wait, [&](const QUrl &url) {
        messages << QStringLiteral("Open this address in a browser on this computer to sign in:\n")
                 << url.toString(QUrl::FullyEncoded) << Qt::endl;
    });
    QObject::connect(&request, &grab::LoginRequest::signedIn, &wait, [&] {
        messages << QStringLiteral("Signed in.") << Qt::endl;
        wait.exit(0);
    });
    QObject::connect(&request, &grab::LoginRequest::failed, &wait, [&](const QString &message) {
        messages << QStringLiteral("grab: ") << message << Qt::endl;
        wait.exit(1);
    });
    QTimer::singleShot(0, &wait, [&] { request.start(config); });
    return wait.exec();
}

int uploadPaths(const QStringList &paths, bool desktopNotification)
{
    grab::UploadBatch batch(paths);
    batch.start();
    batch.wait();
    if (desktopNotification) {
        for (const auto &error : batch.errors) {
            grab::showNotification(error);
        }
    }
    if (!batch.links.isEmpty()) {
        const auto links = batch.links.join(QLatin1Char('\n'));
        const bool copied = grab::copyShareUrl(links);
        if (desktopNotification) {
            grab::showNotification(copied ? QStringLiteral("Share link copied") : links);
        }
    }
    return batch.errors.isEmpty() ? 0 : 1;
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
    parser.addPositionalArgument(QStringLiteral("command"), QStringLiteral("upload, snip, window, history, settings, login, or logout"));
    parser.addPositionalArgument(QStringLiteral("paths"), QStringLiteral("Files or directories to upload."),
        QStringLiteral("[path…]"));
    parser.process(application);
    const auto positional = parser.positionalArguments();
    if (positional.isEmpty()) {
        return openDesktop(QStringLiteral("history"));
    }
    const auto command = positional.constFirst();
    if (command == QStringLiteral("upload") && positional.size() > 1) {
        return uploadPaths(positional.mid(1), parser.isSet(notify));
    }
    if ((command == QStringLiteral("snip") || command == QStringLiteral("window")
         || command == QStringLiteral("settings") || command == QStringLiteral("history")) && positional.size() == 1) {
        return openDesktop(command);
    }
    if ((command == QStringLiteral("login") || command == QStringLiteral("logout")) && positional.size() == 1) {
        return browserSession(command == QStringLiteral("login"));
    }
    parser.showHelp(2);
}

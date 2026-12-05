#include "desktop_services.h"

#include <QProcess>
#include <QStandardPaths>

namespace grab {

bool copyShareUrl(const QString &url)
{
    QString tool;
    QStringList arguments;
#ifdef Q_OS_LINUX
    if (qEnvironmentVariableIsSet("WAYLAND_DISPLAY")) {
        tool = QStringLiteral("wl-copy");
        arguments = { QStringLiteral("--type"), QStringLiteral("text/plain") };
    } else if (qEnvironmentVariableIsSet("DISPLAY")) {
        tool = QStringLiteral("xclip");
        arguments = { QStringLiteral("-selection"), QStringLiteral("clipboard") };
    }
#elif defined(Q_OS_MACOS)
    tool = QStringLiteral("pbcopy");
#elif defined(Q_OS_WIN)
    tool = QStringLiteral("clip.exe");
#endif
    const auto executable = QStandardPaths::findExecutable(tool);
    if (executable.isEmpty()) {
        return false;
    }
    QProcess process;
    process.setStandardOutputFile(QProcess::nullDevice());
    process.setStandardErrorFile(QProcess::nullDevice());
    process.start(executable, arguments);
    if (!process.waitForStarted(2000)) {
        return false;
    }
    process.write(url.toUtf8());
    process.closeWriteChannel();
    return process.waitForFinished(2000) && process.exitStatus() == QProcess::NormalExit && process.exitCode() == 0;
}

void showNotification(const QString &message)
{
#ifdef Q_OS_LINUX
    const auto executable = QStandardPaths::findExecutable(QStringLiteral("notify-send"));
    if (!executable.isEmpty()) {
        QProcess::startDetached(executable, { QStringLiteral("grab"), message.toHtmlEscaped() });
    }
#else
    Q_UNUSED(message)
#endif
}

}

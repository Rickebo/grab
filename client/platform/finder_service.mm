#include "finder_service.h"

#import <AppKit/AppKit.h>

#include <QCoreApplication>
#include <QDebug>
#include <QDir>
#include <QProcess>

namespace {

void uploadFiles(const QStringList &paths)
{
    auto *upload = new QProcess(QCoreApplication::instance());
    const auto showError = [upload](const QString &message) {
        qWarning().noquote() << message.trimmed();
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = @"Grab upload failed";
        alert.informativeText = message.trimmed().toNSString();
        [alert runModal];
        upload->deleteLater();
    };
    QObject::connect(upload, &QProcess::errorOccurred, upload, [upload, showError](QProcess::ProcessError failure) {
        if (failure == QProcess::FailedToStart) {
            showError(upload->errorString());
        }
    });
    QObject::connect(upload, &QProcess::finished, upload, [upload, showError](int code, QProcess::ExitStatus status) {
        if (status != QProcess::NormalExit || code != 0) {
            const auto output = QString::fromUtf8(upload->readAllStandardError());
            showError(output.isEmpty() ? upload->errorString() : output);
        } else {
            upload->deleteLater();
        }
    });
    upload->start(QDir(QCoreApplication::applicationDirPath()).filePath(QStringLiteral("grab")),
        QStringList{ QStringLiteral("upload"), QStringLiteral("--") } + paths);
}

}

@interface GrabFinderService : NSObject
- (void)uploadSelection:(NSPasteboard *)pasteboard userData:(NSString *)userData error:(NSString **)error;
@end

@implementation GrabFinderService
- (void)uploadSelection:(NSPasteboard *)pasteboard userData:(NSString *)userData error:(NSString **)error
{
    Q_UNUSED(userData)
    QStringList paths;
    for (NSURL *url in [pasteboard readObjectsForClasses:@[[NSURL class]]
                                                 options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}]) {
        paths.append(QString::fromNSString(url.path));
    }
    if (paths.isEmpty()) {
        id files = [pasteboard propertyListForType:@"NSFilenamesPboardType"];
        if ([files isKindOfClass:[NSArray class]]) {
            for (NSString *path in files) {
                paths.append(QString::fromNSString(path));
            }
        }
    }
    if (paths.isEmpty()) {
        *error = @"Select a file or folder to upload with Grab.";
        return;
    }

    NSLog(@"Grab Finder received %ld selected items", static_cast<long>(paths.size()));
    QMetaObject::invokeMethod(QCoreApplication::instance(), [paths] { uploadFiles(paths); }, Qt::QueuedConnection);
}
@end

namespace grab {

void registerFinderService()
{
    static GrabFinderService *const provider = [[GrabFinderService alloc] init];
    NSRegisterServicesProvider(provider, @"com.rickebo.grab");
}

}

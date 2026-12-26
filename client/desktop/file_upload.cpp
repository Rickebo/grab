#include "desktop_services.h"
#include "upload_batch.h"

#include <QApplication>
#include <QLabel>
#include <QMenu>
#include <QMessageBox>
#include <QProgressDialog>
#include <QStyle>
#include <QSystemTrayIcon>
#include <QTimer>

namespace grab {

int uploadFromDesktop(QApplication &app, const QStringList &paths)
{
    app.setQuitOnLastWindowClosed(false);
    UploadBatch batch(paths);
    QMenu menu;
    auto *status = menu.addAction(QObject::tr("Preparing upload…"));
    status->setEnabled(false);
    auto *cancel = menu.addAction(QObject::tr("Cancel upload"));
    const auto icon = QIcon::fromTheme(QStringLiteral("folder-upload"),
                                       app.style()->standardIcon(QStyle::SP_ArrowUp));
    QSystemTrayIcon tray(icon);
    tray.setContextMenu(&menu);
    tray.setToolTip(status->text());
    tray.show();

    QProgressDialog dialog;
    dialog.setWindowTitle(QStringLiteral("Grab"));
    dialog.setWindowIcon(icon);
    auto *label = new QLabel;
    label->setTextFormat(Qt::PlainText);
    dialog.setLabel(label);
    dialog.setAutoClose(false);
    dialog.setAutoReset(false);
    dialog.setRange(0, 0);
    dialog.setLabelText(status->text());
    const auto stop = [&] {
        cancel->setEnabled(false);
        status->setText(QObject::tr("Canceling…"));
        tray.setToolTip(status->text());
        dialog.hide();
        batch.cancel();
    };
    QObject::connect(cancel, &QAction::triggered, &app, stop);
    QObject::connect(&dialog, &QProgressDialog::canceled, &app, stop);
    QObject::connect(&tray, &QSystemTrayIcon::activated, &app, [&](auto reason) {
        if (reason == QSystemTrayIcon::Trigger && cancel->isEnabled()) {
            dialog.show();
            dialog.raise();
        }
    });
    QObject::connect(&batch, &UploadBatch::progress, &app, [&](QString text, int percent) {
        if (!cancel->isEnabled()) {
            return;
        }
        if (percent >= 0) {
            text = QString::number(percent) + QStringLiteral("% · ") + text;
        }
        tray.setToolTip(text.toHtmlEscaped());
        status->setText(QString(text).replace('&', "&&"));
        dialog.setLabelText(text);
        dialog.setRange(0, percent < 0 ? 0 : 100);
        dialog.setValue(qMax(0, percent));
    });
    QTimer::singleShot(QSystemTrayIcon::isSystemTrayAvailable() ? 1200 : 0, &dialog, [&] {
        if (cancel->isEnabled()) {
            dialog.show();
        }
    });
    QObject::connect(&batch, &QThread::finished, &app, [&] {
        batch.wait();
        cancel->setEnabled(false);
        menu.close();
        dialog.hide();
        const auto links = batch.links.join('\n');
        const bool copied = !links.isEmpty() && copyShareUrl(links);
        QString message;
        if (batch.cancelled) {
            message = QObject::tr("Upload canceled.");
        } else if (batch.errors.isEmpty()) {
            QApplication::beep();
        }
        if (copied) {
            message += batch.links.size() == 1 ? QObject::tr(" Share link copied.")
                                               : QObject::tr(" Copied %1 links.").arg(batch.links.size());
        }
        if (!batch.errors.isEmpty() || (!links.isEmpty() && !copied)) {
            QMessageBox box;
            box.setWindowTitle(QStringLiteral("Grab"));
            box.setTextFormat(Qt::PlainText);
            box.setTextInteractionFlags(Qt::TextSelectableByMouse | Qt::TextSelectableByKeyboard);
            if (!batch.errors.isEmpty()) {
                message += "\n" + batch.errors.join('\n');
            }
            if (!links.isEmpty() && !copied) {
                message += QObject::tr("\nCould not copy to the clipboard. Copy these links manually:\n") + links;
            }
            box.setText(message.trimmed());
            tray.hide();
            box.exec();
            app.exit(1);
            return;
        }
        status->setText(message.trimmed());
        tray.setToolTip(message.trimmed());
        tray.showMessage(QStringLiteral("Grab"), message.trimmed(), QSystemTrayIcon::Information, 2000);
        QTimer::singleShot(2000, &app, [&] { app.exit(batch.cancelled ? 1 : 0); });
    });
    batch.start();
    const int result = app.exec();
    batch.cancel();
    batch.wait();
    return result;
}
}

#pragma once

#include <QThread>
#include <QUrl>

class QNetworkAccessManager;

namespace grab {
struct Config;

class UploadBatch final : public QThread {
    Q_OBJECT
public:
    explicit UploadBatch(const QStringList &paths) : paths_(paths) {}
    void cancel();
    QStringList links;
    QStringList errors;
    bool cancelled = false;

signals:
    void progress(const QString &label, int percent);
    void abortRequest();

private:
    void run() override;
    QUrl uploadFile(QNetworkAccessManager &network, const Config &config, const QString &path,
                    const QString &label, QString *error);
    const QStringList paths_;
};
}

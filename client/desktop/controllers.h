#pragma once

#include "config.h"
#include "login.h"

#include <QImage>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QObject>
#include <QPointer>
#include <QTemporaryDir>
#include <QThread>
#include <QUrl>
#include <QVariantMap>


namespace grab {

class SettingsController : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString serverUrl MEMBER serverUrl NOTIFY changed)
    Q_PROPERTY(QString token MEMBER token NOTIFY changed)
    Q_PROPERTY(QString provider MEMBER provider NOTIFY changed)
    Q_PROPERTY(QVariantMap remote MEMBER remote NOTIFY changed)
    Q_PROPERTY(QString archiveFormat MEMBER archiveFormat NOTIFY changed)
    Q_PROPERTY(int retentionDays MEMBER retentionDays NOTIFY changed)
    Q_PROPERTY(QString shortcutCommand READ shortcutCommand CONSTANT)
    Q_PROPERTY(QString status READ statusText NOTIFY changed)
    Q_PROPERTY(QString statusKind READ kind NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(QVariantMap serverInfo READ serverDetails NOTIFY changed)

public:
    explicit SettingsController(QObject *parent = nullptr);
    ~SettingsController() override;

    QString shortcutCommand() const { return QStringLiteral("grab snip"); }
    bool busy() const { return reply_ != nullptr || login_ != nullptr || remoteThread_ != nullptr; }
    QString statusText() const { return status; }
    QString kind() const { return statusKind; }
    QVariantMap serverDetails() const { return serverInfo; }
    Q_INVOKABLE void save();
    Q_INVOKABLE void testConnection();
    Q_INVOKABLE void signIn();
    Q_INVOKABLE void cancelSignIn();
    Q_INVOKABLE void signOut();

signals:
    void changed();

private:
    Config config() const;
    void report(const QString &kind, const QString &message);

    QString serverUrl;
    QString provider;
    QVariantMap remote;
    QString token;
    QString archiveFormat;
    int retentionDays = 0;
    QString status;
    QString statusKind = QStringLiteral("idle");
    QVariantMap serverInfo;
    QNetworkAccessManager network_;
    QPointer<QNetworkReply> reply_;
    QPointer<LoginRequest> login_;
    QThread *remoteThread_ = nullptr;
};

class SnipController : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QUrl imageUrl READ imageUrl CONSTANT)
    Q_PROPERTY(int imageWidth READ imageWidth CONSTANT)
    Q_PROPERTY(int imageHeight READ imageHeight CONSTANT)
    Q_PROPERTY(QVariantMap capabilities READ capabilities CONSTANT)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(QString status READ statusText NOTIFY changed)
    Q_PROPERTY(QString statusKind READ kind NOTIFY changed)
    Q_PROPERTY(qreal progress READ uploadProgress NOTIFY changed)
    Q_PROPERTY(QString resultUrl READ shareLink NOTIFY changed)
    Q_PROPERTY(bool copied READ isCopied NOTIFY changed)

public:
    explicit SnipController(QImage frame, Config config, QObject *parent = nullptr);
    ~SnipController() override;

    QUrl imageUrl() const { return QUrl(QStringLiteral("image://frame/source")); }
    int imageWidth() const { return frame_.width(); }
    int imageHeight() const { return frame_.height(); }
    QVariantMap capabilities() const;
    bool busy() const { return reply_ != nullptr || remoteThread_ != nullptr; }
    QString statusText() const { return status; }
    QString kind() const { return statusKind; }
    qreal uploadProgress() const { return progress; }
    QString shareLink() const { return resultUrl; }
    bool isCopied() const { return copied; }
    Q_INVOKABLE void confirm(qreal x, qreal y, qreal width, qreal height,
                             qreal imageDisplayWidth, qreal imageDisplayHeight);
    Q_INVOKABLE void confirmFull();
    Q_INVOKABLE void cancel();
    Q_INVOKABLE void retryCopy();

signals:
    void changed();
    void closed(bool uploaded);

private:
    void upload(const QRect &pixels);
    void uploadRemote(const QString &path);
    void finishUpload(const QUrl &url, const QString &error);
    void report(const QString &kind, const QString &message);

    QThread *remoteThread_ = nullptr;
    QImage frame_;
    Config config_;
    QTemporaryDir temporary_;
    QNetworkAccessManager network_;
    QPointer<QNetworkReply> reply_;
    QString status;
    QString statusKind = QStringLiteral("idle");
    qreal progress = -1;
    QString resultUrl;
    bool copied = false;
    bool aborting_ = false;
};

}

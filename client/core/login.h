#pragma once

#include <QNetworkAccessManager>
#include <QTcpServer>
#include <QTimer>
#include <QUrl>

namespace grab {

struct Config;

QString uploadCredential(const QString &server, const QString &token, QString *error);
bool forgetSession(const QString &server, QString *error);

class LoginRequest : public QObject
{
    Q_OBJECT

public:
    explicit LoginRequest(QObject *parent = nullptr);
    void start(const Config &config);

signals:
    void browserReady(const QUrl &url);
    void signedIn();
    void failed(const QString &error);

private:
    void openCallback(QUrl url);
    void receiveConnection();
    void exchange(const QByteArray &code);

    QString server_;
    QByteArray state_;
    QByteArray verifier_;
    QTcpServer listener_;
    QNetworkAccessManager network_;
    QTimer timeout_;
};

}

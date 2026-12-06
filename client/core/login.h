#pragma once

#include <QNetworkAccessManager>
#include <QTcpServer>
#include <QTimer>
#include <QUrl>

namespace grab {

QString uploadCredential(const QString &server, const QString &token, QString *error);
bool forgetSession(const QString &server, QString *error);

class LoginRequest : public QObject
{
    Q_OBJECT

public:
    explicit LoginRequest(QObject *parent = nullptr);
    QUrl start(const QString &server, QString *error);

signals:
    void signedIn();
    void failed(const QString &error);

private:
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

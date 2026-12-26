#include "config.h"
#include "upload_batch.h"

#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QtTest>

class UploadBatchTest : public QObject {
    Q_OBJECT

private slots:
    void privateServerProxy()
    {
        QTemporaryDir directory;
        QVERIFY(directory.isValid());
        qputenv("GRAB_CONFIG_FILE", directory.filePath("config.json").toUtf8());
        grab::Config config;
        config.serverUrl = "https://example.org/grab";
        QCOMPARE(config.serverProxy().type(), QNetworkProxy::DefaultProxy);
        config.socks5Proxy = "socks5://127.0.0.1:1080";
        QVERIFY(grab::validateConfig(config).isEmpty());
        QString error;
        QVERIFY(grab::saveConfig(config, &error));
        const auto proxy = grab::readConfig(&error).serverProxy();
        QCOMPARE(proxy.type(), QNetworkProxy::Socks5Proxy);
        QCOMPARE(proxy.hostName(), QStringLiteral("127.0.0.1"));
        QCOMPARE(proxy.port(), 1080);
        QVERIFY(proxy.capabilities().testFlag(QNetworkProxy::HostNameLookupCapability));
        config.socks5Proxy = "http://localhost:1080";
        QVERIFY(!grab::validateConfig(config).isEmpty());
    }

    void upload_data()
    {
        QTest::addColumn<int>("status");
        QTest::newRow("cancel pending request and skip next file") << 0;
        QTest::newRow("proxy rejects upload") << 413;
        QTest::newRow("private network required") << 403;
    }

    void upload()
    {
        QFETCH(int, status);
        const bool cancel = status == 0;
        QTcpServer server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        QTemporaryDir directory;
        QVERIFY(directory.isValid());
        qputenv("GRAB_CONFIG_FILE", directory.filePath("config.json").toUtf8());
        qputenv("GRAB_SERVER_URL", "http://127.0.0.1:" + QByteArray::number(server.serverPort()));
        qputenv("GRAB_TOKEN", "test-token");
        QFile file(directory.filePath("sample.txt"));
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write("sample");
        file.close();

        QStringList paths{file.fileName()};
        if (cancel) {
            paths << directory.filePath("must-be-skipped");
        }
        grab::UploadBatch batch(paths);
        QSignalSpy progress(&batch, &grab::UploadBatch::progress);
        connect(&server, &QTcpServer::newConnection, this, [&] {
            auto *socket = server.nextPendingConnection();
            connect(socket, &QTcpSocket::readyRead, socket, [&, socket] {
                socket->readAll();
                if (cancel) {
                    batch.cancel();
                } else {
                    socket->write("HTTP/1.1 " + QByteArray::number(status)
                                  + " Rejected\r\nContent-Length: 0\r\n\r\n");
                    socket->disconnectFromHost();
                }
            });
        });
        QSignalSpy finished(&batch, &QThread::finished);
        batch.start();
        const bool completed = finished.wait(5000);
        batch.cancel();
        batch.wait();
        QVERIFY(completed);
        QVERIFY(!progress.isEmpty());
        QVERIFY(batch.links.isEmpty());
        QCOMPARE(batch.cancelled, cancel);
        if (cancel) {
            QVERIFY(batch.errors.isEmpty());
        } else {
            QCOMPARE(batch.errors.size(), 1);
            QVERIFY(batch.errors.first().contains(QString::number(status)));
            QVERIFY(batch.errors.first().contains("proxy"));
        }
    }
};

QTEST_GUILESS_MAIN(UploadBatchTest)
#include "upload_batch_test.moc"

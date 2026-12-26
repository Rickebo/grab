#include "upload_batch.h"

#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QtTest>

class UploadBatchTest : public QObject {
    Q_OBJECT

private slots:
    void upload_data()
    {
        QTest::addColumn<bool>("cancel");
        QTest::newRow("cancel pending request and skip next file") << true;
        QTest::newRow("proxy rejects upload") << false;
    }

    void upload()
    {
        QFETCH(bool, cancel);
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
                    socket->write("HTTP/1.1 413 Content Too Large\r\nContent-Length: 0\r\n\r\n");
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
            QVERIFY(batch.errors.first().contains("413"));
            QVERIFY(batch.errors.first().contains("proxy"));
        }
    }
};

QTEST_GUILESS_MAIN(UploadBatchTest)
#include "upload_batch_test.moc"

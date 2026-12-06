#pragma once

#include <QImage>
#include <QList>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QVariantMap>

class QScreen;

namespace grab {

QScreen *captureScreen();
QImage frameForDisplay(const QImage &frame, const QRect &workspace, const QRect &display);

struct DisplayFrame {
    QPointer<QScreen> screen;
    QImage image;
};

class CaptureRequest : public QObject
{
    Q_OBJECT

public:
    explicit CaptureRequest(QScreen *screen);
    void start();

signals:
    void captured(const QList<DisplayFrame> &frames);
    void failed(const QString &message);
    void cancelled();

private slots:
    void receiveResponse(uint response, const QVariantMap &results);

private:
    void startPortal();

    QPointer<QScreen> screen_;
    bool finished_ = false;
};

}

#pragma once

#include <QImage>
#include <QObject>
#include <QString>
#include <QVariantMap>

namespace grab {

class CaptureRequest : public QObject
{
    Q_OBJECT

public:
    using QObject::QObject;
    void start();

signals:
    void captured(const QImage &frame);
    void failed(const QString &message);
    void cancelled();

private slots:
    void receiveResponse(uint response, const QVariantMap &results);

private:
    bool finished_ = false;
};

}

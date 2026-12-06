#pragma once

#include <QImage>
#include <QObject>
#include <QTimer>
#include <QVariantMap>
#include <memory>

namespace grab {

bool portalWindowCaptureAvailable();

class PipeWireFrame;

class WindowPortal : public QObject
{
    Q_OBJECT

public:
    explicit WindowPortal(QObject *parent = nullptr);
    ~WindowPortal() override;
    void start();

signals:
    void captured(const QImage &frame);
    void cancelled();
    void failed(const QString &message);

private slots:
    void response(uint code, const QVariantMap &results);

private:
    enum class Step { Create, Select, Start };
    void call(Step step, const QString &method, QVariantList arguments, QVariantMap options = {});
    void openRemote(uint node, const QString &serial);
    void closeRequest();
    void fail(const QString &message);

    Step step_ = Step::Create;
    QString request_;
    QString session_;
    QTimer timeout_;
    std::unique_ptr<PipeWireFrame> frame_;
};

}

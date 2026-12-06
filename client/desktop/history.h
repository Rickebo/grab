#pragma once

#include "config.h"

#include <QNetworkAccessManager>
#include <QObject>
#include <QPointer>
#include <QVariantList>

class QNetworkReply;

namespace grab {

class HistoryController : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantList items READ items NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(bool more READ more NOTIFY changed)
    Q_PROPERTY(QString message READ message NOTIFY changed)

public:
    using QObject::QObject;

    QVariantList items() const { return items_; }
    bool busy() const { return reply_ != nullptr; }
    bool more() const { return !next_.isEmpty(); }
    QString message() const { return message_; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void loadMore();
    Q_INVOKABLE void remove(const QString &id);
    Q_INVOKABLE void copy(const QString &url);
    Q_INVOKABLE void openSettings() { emit settingsRequested(); }

signals:
    void changed();
    void settingsRequested();

private:
    void fetch(const QString &before);
    void report(const QString &message);

    Config config_;
    QNetworkAccessManager network_;
    QPointer<QNetworkReply> reply_;
    QVariantList items_;
    QString next_;
    QString message_;
};

}

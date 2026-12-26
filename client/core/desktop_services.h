#pragma once

#include <QString>

namespace grab {

bool copyToClipboard(const QByteArray &data, const QString &mimeType);
bool copyShareUrl(const QString &url);
void showNotification(const QString &message);

}

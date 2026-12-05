#pragma once

#include <QString>

namespace grab {

bool archiveDirectory(const QString &directory, const QString &format, const QString &output,
                      QString *error);

}

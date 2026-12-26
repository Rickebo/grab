#include "directory_archive.h"

#include <archive.h>
#include <archive_entry.h>

#include <QDir>
#include <QDirListing>
#include <QFile>
#include <QFileInfo>
#include <QThread>
#include <memory>

namespace grab {
namespace {

using Writer = std::unique_ptr<archive, decltype(&archive_write_free)>;
using Entry = std::unique_ptr<archive_entry, decltype(&archive_entry_free)>;

la_ssize_t writeChunk(archive *, void *data, const void *buffer, size_t size)
{
    return static_cast<QFile *>(data)->write(static_cast<const char *>(buffer), size);
}

QString archiveError(archive *writer)
{
    const char *reason = archive_error_string(writer);
    return reason ? QString::fromUtf8(reason) : QStringLiteral("Archive write failed.");
}

bool addItem(archive *writer, const QFileInfo &info, const QDir &parent, QString *error)
{
    Entry entry(archive_entry_new(), archive_entry_free);
    const QByteArray relativePath = parent.relativeFilePath(info.absoluteFilePath()).toUtf8();
    archive_entry_set_pathname_utf8(entry.get(), relativePath.constData());
    archive_entry_set_filetype(entry.get(), info.isDir() ? AE_IFDIR : AE_IFREG);
    archive_entry_set_perm(entry.get(), info.isDir() ? 0755 : 0644);
    archive_entry_set_size(entry.get(), info.isDir() ? 0 : info.size());
    if (archive_write_header(writer, entry.get()) != ARCHIVE_OK) {
        *error = archiveError(writer);
        return false;
    }
    if (info.isFile()) {
        QFile input(info.absoluteFilePath());
        if (!input.open(QIODevice::ReadOnly)) {
            *error = QStringLiteral("Could not read %1: %2").arg(info.fileName(), input.errorString());
            return false;
        }
        qint64 remaining = info.size();
        while (remaining > 0) {
            if (QThread::currentThread()->isInterruptionRequested()) {
                return false;
            }
            const QByteArray bytes = input.read(qMin<qint64>(remaining, 64 * 1024));
            if (bytes.isEmpty()) {
                *error = QStringLiteral("File changed or could not be read: %1").arg(info.fileName());
                return false;
            }
            if (archive_write_data(writer, bytes.constData(), bytes.size()) != bytes.size()) {
                *error = archiveError(writer);
                return false;
            }
            remaining -= bytes.size();
        }
    }
    if (archive_write_finish_entry(writer) != ARCHIVE_OK) {
        *error = archiveError(writer);
        return false;
    }
    return true;
}

}

bool archiveDirectory(const QString &directory, const QString &format, const QString &output,
                      QString *error)
{
    const QFileInfo root(directory);
    if (!root.isDir() || root.isSymLink() || root.fileName().isEmpty() || !root.isReadable()) {
        *error = QStringLiteral("Choose a readable local directory.");
        return false;
    }
    QFile destination(output);
    if (!destination.open(QIODevice::WriteOnly | QIODevice::NewOnly)) {
        *error = destination.errorString();
        return false;
    }

    Writer writer(archive_write_new(), archive_write_free);
    if (format == QStringLiteral("zip")) {
        if (archive_write_set_format_zip(writer.get()) != ARCHIVE_OK
            || archive_write_set_format_option(writer.get(), "zip", "hdrcharset", "UTF-8") != ARCHIVE_OK) {
            *error = archiveError(writer.get());
            return false;
        }
    } else if (format == QStringLiteral("tar.zst")) {
        if (archive_write_set_format_pax_restricted(writer.get()) != ARCHIVE_OK
            || archive_write_add_filter_zstd(writer.get()) != ARCHIVE_OK) {
            *error = archiveError(writer.get());
            return false;
        }
    } else {
        *error = QStringLiteral("Unsupported archive format.");
        return false;
    }

    if (archive_write_open(writer.get(), &destination, nullptr, writeChunk, nullptr) != ARCHIVE_OK) {
        *error = archiveError(writer.get());
        return false;
    }
    const QDir parent = root.dir();
    if (!addItem(writer.get(), root, parent, error)) {
        return false;
    }
    using Flag = QDirListing::IteratorFlag;
    for (const auto &item : QDirListing(root.absoluteFilePath(), Flag::Recursive | Flag::IncludeHidden)) {
        if (QThread::currentThread()->isInterruptionRequested()) {
            return false;
        }
        const QFileInfo info = item.fileInfo();
        if (!info.isSymLink() && (info.isFile() || info.isDir()) && !addItem(writer.get(), info, parent, error)) {
            return false;
        }
    }
    if (archive_write_close(writer.get()) != ARCHIVE_OK || !destination.flush()) {
        *error = destination.error() == QFileDevice::NoError ? archiveError(writer.get()) : destination.errorString();
        return false;
    }
    return true;
}

}

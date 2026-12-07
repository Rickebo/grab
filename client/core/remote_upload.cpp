#include "remote_upload.h"

#include "config.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QMimeDatabase>
#include <QUuid>
#include <curl/curl.h>
#include <memory>

namespace grab {
namespace {

QUrl remoteEndpoint(const Config &config)
{
    const QUrl endpoint(config.remoteUrl.trimmed(), QUrl::StrictMode);
    if (!endpoint.isValid() || endpoint.host().isEmpty() || !endpoint.userInfo().isEmpty()
        || endpoint.hasQuery() || endpoint.hasFragment()) {
        return {};
    }
    return endpoint;
}

QString knownHostsPath(const Config &config)
{
    return config.knownHosts.isEmpty() ? QDir::home().filePath(QStringLiteral(".ssh/known_hosts"))
                                       : config.knownHosts;
}

QStringList pathParts(const QUrl &url)
{
    return url.path(QUrl::FullyEncoded).split(QLatin1Char('/'), Qt::SkipEmptyParts);
}

QUrl appendPath(QUrl url, const QStringList &parts, bool directory = false)
{
    url.setPath(QLatin1Char('/') + parts.join(QLatin1Char('/'))
                + (directory && !parts.isEmpty() ? QStringLiteral("/") : QString()),
                QUrl::StrictMode);
    return url;
}

struct CurlRequest {
    explicit CurlRequest(const Config &config, const QUrl &url, QString *error)
    {
        static const auto initialized = curl_global_init(CURL_GLOBAL_DEFAULT);
        if (initialized == CURLE_OK) {
            handle.reset(curl_easy_init());
        }
        if (!handle) {
            *error = QStringLiteral("Could not initialize the upload connection.");
            return;
        }

        const QByteArray endpoint = url.toEncoded();
        const auto scheme = url.scheme().toLatin1();
        bool supported = false;
        for (auto protocol = curl_version_info(CURLVERSION_NOW)->protocols; *protocol; ++protocol) {
            if (scheme == *protocol) {
                supported = true;
                break;
            }
        }
        if (!supported) {
            *error = QStringLiteral("The installed libcurl does not support %1.").arg(url.scheme());
            handle.reset();
            return;
        }
        auto *curl = handle.get();
        curl_easy_setopt(curl, CURLOPT_URL, endpoint.constData());
        curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L);
        const QByteArray caFile = qgetenv("CURL_CA_BUNDLE");
        if (!caFile.isEmpty()) {
            curl_easy_setopt(curl, CURLOPT_CAINFO, caFile.constData());
#ifdef Q_OS_WIN
        } else {
            curl_easy_setopt(curl, CURLOPT_SSL_OPTIONS, long(CURLSSLOPT_NATIVE_CA));
#endif
        }
        if (config.provider == QStringLiteral("ftps")) {
            curl_easy_setopt(curl, CURLOPT_USE_SSL, long(CURLUSESSL_ALL));
        }
        curl_easy_setopt(curl, CURLOPT_CONNECTTIMEOUT, 10L);
        curl_easy_setopt(curl, CURLOPT_LOW_SPEED_LIMIT, 1L);
        curl_easy_setopt(curl, CURLOPT_LOW_SPEED_TIME, 30L);
        curl_easy_setopt(curl, CURLOPT_USERNAME, config.username.toUtf8().constData());
        curl_easy_setopt(curl, CURLOPT_PASSWORD, config.secret.toUtf8().constData());
        curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, +[](char *, size_t size, size_t count, void *) {
            return size * count;
        });

        if (config.provider == QStringLiteral("s3")) {
            const QByteArray signature = "aws:amz:" + config.region.trimmed().toLatin1() + ":s3";
            curl_easy_setopt(curl, CURLOPT_AWS_SIGV4, signature.constData());
            curl_easy_setopt(curl, CURLOPT_FAILONERROR, 1L);
            if (!config.sessionToken.isEmpty()) {
                addHeader("x-amz-security-token: " + config.sessionToken.toUtf8());
            }
        }
        if (config.provider == QStringLiteral("sftp")) {
            curl_easy_setopt(curl, CURLOPT_SSH_KNOWNHOSTS, QFile::encodeName(knownHostsPath(config)).constData());
            if (!config.privateKey.isEmpty()) {
                curl_easy_setopt(curl, CURLOPT_SSH_AUTH_TYPES, CURLSSH_AUTH_PUBLICKEY);
                curl_easy_setopt(curl, CURLOPT_SSH_PRIVATE_KEYFILE, QFile::encodeName(config.privateKey).constData());
                curl_easy_setopt(curl, CURLOPT_KEYPASSWD, config.secret.toUtf8().constData());
            } else {
                curl_easy_setopt(curl, CURLOPT_SSH_AUTH_TYPES, CURLSSH_AUTH_PASSWORD);
            }
        }
    }

    ~CurlRequest()
    {
        curl_slist_free_all(headers);
    }

    void addHeader(const QByteArray &line)
    {
        auto *appended = curl_slist_append(headers, line.constData());
        if (appended) {
            headers = appended;
        } else {
            completeHeaders = false;
        }
    }

    bool perform(QString *error)
    {
        if (!completeHeaders) {
            *error = QStringLiteral("Could not prepare upload headers.");
            return false;
        }
        auto *curl = handle.get();
        curl_easy_setopt(curl, CURLOPT_HTTPHEADER, headers);
        const auto result = curl_easy_perform(curl);
        long status = 0;
        curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &status);
        if (result != CURLE_OK) {
            *error = QString::fromUtf8(curl_easy_strerror(result));
        } else if (status >= 300 && status < 400) {
            *error = QStringLiteral("The destination replied with a redirect. Check the endpoint URL.");
        } else {
            return true;
        }
        if (status >= 400) {
            *error += QStringLiteral(" (server status %1)").arg(status);
        }
        return false;
    }

    std::unique_ptr<CURL, decltype(&curl_easy_cleanup)> handle{nullptr, curl_easy_cleanup};
    curl_slist *headers = nullptr;
    bool completeHeaders = true;
};

}

QString validateRemoteDestination(const Config &config)
{
    const auto url = remoteEndpoint(config);
    const auto scheme = url.scheme();
    const auto provider = config.provider;
    if (provider == QStringLiteral("s3")) {
        if (!supportsBrowserLogin(url) || pathParts(url).isEmpty()) {
            return QStringLiteral("Enter an HTTPS S3 endpoint with the bucket in its path.");
        }
        if (config.region.trimmed().isEmpty() || config.secret.isEmpty()) {
            return QStringLiteral("Enter the S3 region and secret access key.");
        }
    } else if (provider != QStringLiteral("ftp") && provider != QStringLiteral("ftps")
               && provider != QStringLiteral("sftp")) {
        return QStringLiteral("Choose an upload provider.");
    } else if (url.isEmpty() || (scheme != provider
                                  && !(provider == QStringLiteral("ftps") && scheme == QStringLiteral("ftp")))) {
        return QStringLiteral("Enter a %1 endpoint URL.").arg(provider.toUpper());
    }
    if (serverBaseUrl(config.shareBaseUrl).isEmpty()) {
        return QStringLiteral("Enter an HTTP or HTTPS base URL for public downloads.");
    }
    if (config.username.isEmpty()) {
        return QStringLiteral("Enter the destination user name or access key ID.");
    }
    if (config.sessionToken.contains(QLatin1Char('\r')) || config.sessionToken.contains(QLatin1Char('\n'))) {
        return QStringLiteral("Enter a valid S3 session token.");
    }
    if (provider == QStringLiteral("sftp") && !QFileInfo(knownHostsPath(config)).isReadable()) {
        return QStringLiteral("Add the SFTP server to a readable SSH known_hosts file.");
    }
    return {};
}

bool testRemoteDestination(const Config &config, QString *error)
{
    *error = validateRemoteDestination(config);
    if (!error->isEmpty()) {
        return false;
    }
    QUrl root = remoteEndpoint(config);
    const bool s3 = config.provider == QStringLiteral("s3");
    const auto parts = pathParts(root);
    root = s3 ? appendPath(root, {parts.constFirst()}) : appendPath(root, parts, true);
    CurlRequest request(config, root, error);
    if (!request.handle) {
        return false;
    }
    if (s3) {
        curl_easy_setopt(request.handle.get(), CURLOPT_NOBODY, 1L);
    } else {
        curl_easy_setopt(request.handle.get(), CURLOPT_DIRLISTONLY, 1L);
    }
    return request.perform(error);
}

QUrl uploadToRemote(const Config &config, const QString &path, QString *error, UploadProgress progress)
{
    *error = validateConfig(config);
    if (!error->isEmpty()) {
        return {};
    }
    QFile file(path);
    const QFileInfo info(path);
    if (!info.isFile() || !file.open(QIODevice::ReadOnly)) {
        *error = QStringLiteral("Could not open %1 for upload.").arg(info.fileName());
        return {};
    }

    QUrl remote = remoteEndpoint(config);
    const QStringList object {
        QUuid::createUuid().toString(QUuid::Id128),
        QString::fromLatin1(QUrl::toPercentEncoding(info.fileName())),
    };
    remote = appendPath(remote, pathParts(remote) + object);
    CurlRequest request(config, remote, error);
    auto *curl = request.handle.get();
    if (!curl) {
        return {};
    }
    curl_easy_setopt(curl, CURLOPT_UPLOAD, 1L);
    curl_easy_setopt(curl, CURLOPT_INFILESIZE_LARGE, curl_off_t(file.size()));
    curl_easy_setopt(curl, CURLOPT_READDATA, &file);
    curl_easy_setopt(curl, CURLOPT_READFUNCTION, +[](char *buffer, size_t size, size_t count, void *target) -> size_t {
        auto *file = static_cast<QFile *>(target);
        const auto bytes = file->read(buffer, qint64(size * count));
        return bytes < 0 ? CURL_READFUNC_ABORT : size_t(bytes);
    });
    if (progress) {
        curl_easy_setopt(curl, CURLOPT_NOPROGRESS, 0L);
        curl_easy_setopt(curl, CURLOPT_XFERINFODATA, &progress);
        curl_easy_setopt(curl, CURLOPT_XFERINFOFUNCTION, +[](void *state, curl_off_t, curl_off_t,
                                                            curl_off_t total, curl_off_t sent) {
            return (*static_cast<UploadProgress *>(state))(sent, total) ? 0 : 1;
        });
    }

    if (config.provider == QStringLiteral("s3")) {
        const auto mime = QMimeDatabase().mimeTypeForFile(info).name();
        request.addHeader("Content-Type: " + mime.toUtf8());
        if (config.retentionDays > 0) {
            request.addHeader("x-amz-tagging: grab-retention-days=" + QByteArray::number(config.retentionDays));
        }
    } else {
        curl_easy_setopt(curl, CURLOPT_FTP_CREATE_MISSING_DIRS, long(CURLFTP_CREATE_DIR_RETRY));
    }
    if (!request.perform(error)) {
        return {};
    }
    const auto share = serverBaseUrl(config.shareBaseUrl);
    return appendPath(share, pathParts(share) + object);
}

}

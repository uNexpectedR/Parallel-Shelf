#include "filebytes.h"
#include "cover_draw.h"
#include "epub.h"
#include "file_meta.h"
#include "file_read.h"
#include "incoming.h"
#include "page_render.h"
#include "pdf_text.h"

#include <QByteArray>
#include <QHash>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutex>
#include <QMutexLocker>
#include <atomic>
#include <QFile>
#if defined(Q_OS_MACOS)
#include <mach/mach.h>
#endif
#if defined(Q_OS_UNIX)
#include <unistd.h>
#endif

namespace {

QMutex &sandboxStoreMutex()
{
    static QMutex m;
    return m;
}

QHash<QString, QImage> &sandboxStore()
{
    static QHash<QString, QImage> store;
    return store;
}

} // namespace

FileBytes::FileBytes(QObject *parent)
    : QObject(parent)
{
}

qint64 FileBytes::fileSize(const QString &path) const
{
    return parallelShelfFileSize(path);
}

QString FileBytes::readPiece(const QString &path, int offset, int size) const
{
    return parallelShelfReadPiece(path, offset, size);
}

bool FileBytes::writePiece(const QString &path, int offset, const QString &piece) const
{
    return parallelShelfWritePiece(path, offset, piece);
}

QString FileBytes::mkdir(const QString &path) const
{
    return parallelShelfMkdir(path);
}

QString FileBytes::fetchDest(const QString &id, const QString &ext) const
{
    return parallelShelfFetchDest(id, ext);
}

QString FileBytes::downloadDest(const QString &filename) const
{
    return parallelShelfUniqueDownloadPath(filename);
}

QString FileBytes::holdFile(const QString &cid) const
{
    return parallelShelfHoldFile(cid);
}

bool FileBytes::writeHold(const QString &cid, const QString &path) const
{
    return parallelShelfWriteHold(cid, path);
}

QString FileBytes::readHold(const QString &cid) const
{
    return parallelShelfReadHold(cid);
}

QString FileBytes::holdRead(const QString &path, int offset, int size, const QString &key) const
{
    return parallelShelfHoldRead(path, offset, size, key);
}

QString FileBytes::keepHold(const QString &key, const QString &cid) const
{
    return parallelShelfKeepHold(key, cid);
}

QString FileBytes::copyToStaging(const QString &path) const
{
    return parallelShelfStageShare(path);
}

QString FileBytes::stageShare(const QString &path) const
{
    return parallelShelfStageShare(path);
}

bool FileBytes::discardFetched(const QString &path) const
{
    return parallelShelfDiscardFetched(path);
}

bool FileBytes::discardStaged(const QString &path) const
{
    return parallelShelfDiscardStaged(path);
}

QString FileBytes::stageAs(const QString &path, const QString &name) const
{
    return parallelShelfStageAs(path, name);
}

QString FileBytes::stageDest(const QString &filename) const
{
    return parallelShelfStageDest(filename);
}

qint64 FileBytes::writeBase64Piece(const QString &path, int offset, const QString &b64Piece) const
{
    qint64 newEnd = offset;
    if (!parallelShelfWriteBase64Piece(path, offset, b64Piece, &newEnd))
        return -1;
    return newEnd;
}

QString FileBytes::sha256File(const QString &path) const
{
    return parallelShelfSha256File(path);
}

QString FileBytes::readBase64(const QString &path) const
{
    if (!parallelShelfAllowDiskRead(path))
        return QString();
    const QString resolved = parallelShelfResolvePath(path);
    if (resolved.isEmpty() || !parallelShelfIsRegularFile(resolved))
        return QString();
    QFile f(resolved);
    if (!f.open(QIODevice::ReadOnly))
        return QString();
    return QString::fromLatin1(f.readAll().toBase64());
}

bool FileBytes::rememberSource(const QString &cid, const QString &path) const
{
    return parallelShelfRememberSource(cid, path);
}

QString FileBytes::readSource(const QString &cid) const
{
    return parallelShelfReadSource(cid);
}

bool FileBytes::copyFile(const QString &src, const QString &dest) const
{
    return parallelShelfCopyFile(src, dest);
}

QString FileBytes::renderPage(const QString &cid, int page, int width, const QString &dest) const
{
    return parallelShelfRenderPage(cid, page, width, dest);
}

QString FileBytes::renderPageDataUrl(const QString &cid, int page, int width) const
{
    return parallelShelfRenderPageDataUrl(cid, page, width);
}

// JSON {dataUrl, saved, kind, width}, or {error} (parallelShelfDrawCover).
QString FileBytes::drawCover(const QString &cid, int width, const QString &dest) const
{
    QString err;
    QJsonObject cover = parallelShelfDrawCover(cid, width, dest, &err);
    if (cover.isEmpty())
        cover.insert(QStringLiteral("error"), err.isEmpty() ? QStringLiteral("Could not draw this cover.") : err);
    return QString::fromUtf8(QJsonDocument(cover).toJson(QJsonDocument::Compact));
}

QString FileBytes::pictureDataUrl(const QString &path) const
{
    return parallelShelfPictureDataUrl(path);
}

int FileBytes::pdfPageCount(const QString &cid, const QString &path) const
{
    return parallelShelfPdfPageCount(cid, path);
}

static QString fileBytesCoreReply(bool ok, const QJsonValue &value, const QString &error)
{
    QJsonObject o;
    o.insert(QStringLiteral("success"), ok);
    o.insert(QStringLiteral("value"), value);
    o.insert(QStringLiteral("error"), error);
    return QString::fromUtf8(QJsonDocument(o).toJson(QJsonDocument::Compact));
}

QString FileBytes::epubInfo(const QString &cid) const
{
    QString err;
    const QJsonObject info = parallelShelfEpubInfo(cid, &err);
    if (info.isEmpty())
        return fileBytesCoreReply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("Could not read EPUB.") : err);
    return fileBytesCoreReply(true, QJsonValue(info), QString());
}

QString FileBytes::epubChapters(const QString &cid, int first, int maxCount) const
{
    QString err;
    const QJsonObject group = parallelShelfEpubChapters(cid, first, maxCount, qint64(1536) * 1024, &err);
    if (group.isEmpty())
        return fileBytesCoreReply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("Could not read chapters.") : err);
    return fileBytesCoreReply(true, QJsonValue(group), QString());
}

QString FileBytes::epubChapter(const QString &cid, int index) const
{
    QString err;
    const QJsonObject ch = parallelShelfEpubChapter(cid, index, &err);
    if (ch.isEmpty())
        return fileBytesCoreReply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("Could not read chapter.") : err);
    return fileBytesCoreReply(true, QJsonValue(ch), QString());
}

QString FileBytes::pdfText(const QString &cid) const
{
    QString err;
    const QJsonObject text = parallelShelfPdfText(cid, &err);
    if (text.isEmpty())
        return fileBytesCoreReply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("Could not extract PDF text.") : err);
    return fileBytesCoreReply(true, QJsonValue(text), QString());
}

QString FileBytes::fileMeta(const QString &path) const
{
    QString err;
    const QJsonObject meta = parallelShelfFileMetaJson(path, &err);
    if (meta.isEmpty())
        return fileBytesCoreReply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("File not found.") : err);
    return fileBytesCoreReply(true, QJsonValue(meta), QString());
}

QString FileBytes::forgetHold(const QString &cid) const
{
    const QJsonObject res = parallelShelfForgetHold(cid);
    if (res.isEmpty())
        return fileBytesCoreReply(false, QJsonValue(), QStringLiteral("Missing book CID."));
    return fileBytesCoreReply(true, QJsonValue(res), QString());
}

QString FileBytes::queueIncoming(const QString &source, const QString &title) const
{
    QString err;
    const QJsonObject res = parallelShelfQueueIncoming(source, title, &err);
    if (res.isEmpty())
        return fileBytesCoreReply(false, QJsonValue(),
                                  err.isEmpty() ? QStringLiteral("Could not queue item.") : err);
    return fileBytesCoreReply(true, QJsonValue(res), QString());
}

QString FileBytes::takeIncoming() const
{
    QString err;
    const QJsonObject res = parallelShelfTakeIncoming(&err);
    if (res.isEmpty())
        return fileBytesCoreReply(false, QJsonValue(),
                                  err.isEmpty() ? QStringLiteral("Could not read inbox.") : err);
    return fileBytesCoreReply(true, QJsonValue(res), QString());
}

QString FileBytes::commitVerifiedFile(const QString &src, const QString &dest,
                                      const QString &expectedSha256) const
{
    QString err;
    const QString committed = parallelShelfCommitVerifiedFile(src, dest, expectedSha256, &err);
    if (committed.isEmpty())
        return fileBytesCoreReply(false, QJsonValue(),
                                  err.isEmpty() ? QStringLiteral("This file failed its SHA-256 check.") : err);
    return fileBytesCoreReply(true, QJsonValue(committed), QString());
}

void FileBytes::setLegacyViewWrite(bool enabled) const
{
    parallelShelfSetLegacyViewWrite(enabled);
}

bool FileBytes::legacyViewWrite() const
{
    return parallelShelfLegacyViewWriteEnabled();
}

QString FileBytes::sandboxSourceFor(const QString &dataUrl) const
{
    static const QString kPngPrefix = QStringLiteral("data:image/png;base64,");
    static const QString kJpgPrefix = QStringLiteral("data:image/jpeg;base64,");
    const char *fmt = nullptr;
    QString payload;
    if (dataUrl.startsWith(kPngPrefix)) {
        fmt = "PNG";
        payload = dataUrl.mid(kPngPrefix.size());
    } else if (dataUrl.startsWith(kJpgPrefix)) {
        fmt = "JPG";
        payload = dataUrl.mid(kJpgPrefix.size());
    } else {
        return QString();
    }
    const QByteArray bytes = QByteArray::fromBase64(payload.toLatin1());
    if (bytes.isEmpty() || bytes.size() > kParallelShelfMaxSandboxImageBytes)
        return QString();
    const QImage img = QImage::fromData(bytes, fmt);
    if (img.isNull() || img.width() <= 0 || img.height() <= 0
            || img.width() > 4096 || img.height() > 4096)
        return QString();

    static std::atomic<quint64> nextId{0};
    const QString id = QString::number(++nextId);
    {
        QMutexLocker lock(&sandboxStoreMutex());
        sandboxStore().insert(id, img);
    }
    return QStringLiteral("image://sandbox-media/") + id;
}

bool FileBytes::sandboxRelease(const QString &url) const
{
    static const QString kPrefix = QStringLiteral("image://sandbox-media/");
    if (!url.startsWith(kPrefix))
        return false;
    const QString id = url.mid(kPrefix.size());
    QMutexLocker lock(&sandboxStoreMutex());
    return sandboxStore().remove(id) > 0;
}

QImage FileBytes::sandboxImageLookup(const QString &id)
{
    QMutexLocker lock(&sandboxStoreMutex());
    return sandboxStore().value(id);
}

double FileBytes::processRssBytes() const
{
#if defined(Q_OS_MACOS)
    mach_task_basic_info_data_t info;
    mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
    if (task_info(mach_task_self(), MACH_TASK_BASIC_INFO,
                  reinterpret_cast<task_info_t>(&info), &count) == KERN_SUCCESS)
        return double(info.resident_size);
    return -1;
#elif defined(Q_OS_LINUX)
    QFile f(QStringLiteral("/proc/self/statm"));
    if (!f.open(QIODevice::ReadOnly))
        return -1;
    const QList<QByteArray> parts = f.readAll().split(' ');
    if (parts.size() < 2)
        return -1;
    return double(parts.at(1).toLongLong()) * double(sysconf(_SC_PAGESIZE));
#else
    return -1;
#endif
}

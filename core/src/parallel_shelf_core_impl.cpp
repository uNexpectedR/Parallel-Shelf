#include "parallel_shelf_core_impl.h"
#include "cover_draw.h"
#include "epub.h"
#include "file_meta.h"
#include "file_read.h"
#include "free_books.h"
#include "incoming.h"
#include "lez_file.h"
#include "page_render.h"
#include "path_guard.h"
#include "pdf_text.h"
#include "seed.h"
#include "version.h"

#include <QDir>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QString>

namespace {

std::string reply(bool ok, const QJsonValue &value, const QString &error)
{
    QJsonObject o;
    o.insert(QStringLiteral("success"), ok);
    o.insert(QStringLiteral("value"), value);
    o.insert(QStringLiteral("error"), error);
    return QJsonDocument(o).toJson(QJsonDocument::Compact).toStdString();
}

} // namespace

void ParallelShelfCoreImpl::onContextReady()
{
    parallelShelfWakePdftoppm();
}

std::string ParallelShelfCoreImpl::snapshot()
{
    QJsonObject v;
    v.insert(QStringLiteral("version"), QStringLiteral(PARALLEL_SHELF_VERSION));
    return reply(true, v, QString());
}

std::string ParallelShelfCoreImpl::fetchDest(const std::string& id, const std::string& ext)
{
    QString dest = parallelShelfFetchDest(QString::fromStdString(id),
                                         QString::fromStdString(ext));
    if (dest.isEmpty() || dest.at(0) != QLatin1Char('/') || parallelShelfIsGlobalTmp(dest)
            || !parallelShelfAllowDiskWrite(dest))
        dest = parallelShelfFetchDest(QStringLiteral("book"), QStringLiteral("pdf"));
    if (dest.isEmpty() || !parallelShelfAllowDiskWrite(dest))
        return reply(false, QJsonValue(), QStringLiteral("Could not write the file."));
    const QString parentDir = QFileInfo(dest).absolutePath();
    if (!parallelShelfAllowMkdir(parentDir))
        return reply(false, QJsonValue(), QStringLiteral("Could not write the file."));
    QDir().mkpath(parentDir);
    return reply(true, QJsonValue(dest), QString());
}

std::string ParallelShelfCoreImpl::downloadDest(const std::string& filename)
{
    const QString dest = parallelShelfUniqueDownloadPath(QString::fromStdString(filename));
    if (dest.isEmpty() || dest.at(0) != QLatin1Char('/') || !parallelShelfAllowDownloadWrite(dest))
        return reply(false, QJsonValue(), QStringLiteral("Could not write the file."));
    return reply(true, QJsonValue(dest), QString());
}

std::string ParallelShelfCoreImpl::fileSize(const std::string& path)
{
    const QString qpath = QString::fromStdString(path);
    if (!parallelShelfAllowRead(qpath))
        return reply(false, QJsonValue(), QStringLiteral("File not found."));
    const qint64 n = parallelShelfFileSize(qpath);
    if (n < 0)
        return reply(false, QJsonValue(), QStringLiteral("File not found."));
    return reply(true, QJsonValue(static_cast<double>(n)), QString());
}

std::string ParallelShelfCoreImpl::readPiece(const std::string& path, int64_t offset, int64_t size)
{
    const QString qpath = QString::fromStdString(path);
    if (!parallelShelfAllowRead(qpath))
        return reply(false, QJsonValue(QString()), QStringLiteral("Could not read the file."));
    const QString piece = parallelShelfReadPiece(qpath, offset, size);
    if (piece.isEmpty() && size > 0)
        return reply(false, QJsonValue(QString()), QStringLiteral("Could not read the file."));
    return reply(true, QJsonValue(piece), QString());
}

std::string ParallelShelfCoreImpl::writePiece(const std::string& path, int64_t offset, const std::string& piece)
{
    const QString qpath = QString::fromStdString(path);
    if (!parallelShelfAllowWrite(qpath))
        return reply(false, QJsonValue(), QStringLiteral("Could not write the file."));
    const QString qpiece = QString::fromStdString(piece);
    QString why;
    if (!parallelShelfWritePiece(qpath, offset, qpiece, &why))
        return reply(false, QJsonValue(),
                     why.isEmpty() ? QStringLiteral("Could not write the file.") : why);
    return reply(true, QJsonValue(static_cast<double>(offset + static_cast<qint64>(piece.size()))), QString());
}

std::string ParallelShelfCoreImpl::mkdir(const std::string& path)
{
    const QString raw = QString::fromStdString(path);
    QString dir = parallelShelfMkdir(raw);
    if (dir.isEmpty() || !parallelShelfAllowMkdir(dir)) {
        const QString fallback = parallelShelfCacheDir();
        if (!fallback.isEmpty() && parallelShelfAllowMkdir(fallback))
            dir = parallelShelfResolvePath(fallback);
        else
            dir.clear();
    }
    if (dir.isEmpty() || !parallelShelfAllowMkdir(dir))
        return reply(false, QJsonValue(), QStringLiteral("Could not write the file."));
    QDir().mkpath(dir);
    return reply(true, QJsonValue(dir), QString());
}

std::string ParallelShelfCoreImpl::holdFile(const std::string& cid)
{
    const QString path = parallelShelfHoldFile(QString::fromStdString(cid));
    if (path.isEmpty() || path.at(0) != QLatin1Char('/') || !parallelShelfAllowDiskWrite(path))
        return reply(false, QJsonValue(), QStringLiteral("No hold path."));
    return reply(true, QJsonValue(path), QString());
}

std::string ParallelShelfCoreImpl::writeHold(const std::string& cid, const std::string& path)
{
    const QString qcid = QString::fromStdString(cid);
    const QString qpath = QString::fromStdString(path);
    if (!qpath.trimmed().isEmpty()) {
        if (!parallelShelfAllowDiskRead(qpath))
            return reply(false, QJsonValue(),
                         QStringLiteral("That file is outside Parallel Shelf's folders."));
    } else {
        const QString defHold = parallelShelfHoldFile(qcid);
        if (defHold.isEmpty())
            return reply(false, QJsonValue(), QStringLiteral("Could not remember the hold."));
        if (!parallelShelfAllowDiskWrite(defHold))
            return reply(false, QJsonValue(),
                         QStringLiteral("That file is outside Parallel Shelf's folders."));
    }
    if (!parallelShelfWriteHold(qcid, qpath))
        return reply(false, QJsonValue(), QStringLiteral("Could not remember the hold."));
    QString stored = parallelShelfReadHold(qcid);
    if (stored.isEmpty() && !qpath.trimmed().isEmpty() && parallelShelfAllowDiskRead(qpath))
        stored = parallelShelfResolvePath(qpath);
    if (stored.isEmpty()) {
        const QString defHold = parallelShelfHoldFile(qcid);
        if (!defHold.isEmpty() && parallelShelfAllowDiskWrite(defHold))
            stored = defHold;
    }
    if (stored.isEmpty())
        return reply(false, QJsonValue(), QStringLiteral("Could not remember the hold."));
    return reply(true, QJsonValue(stored), QString());
}

std::string ParallelShelfCoreImpl::readHold(const std::string& cid)
{
    const QString path = parallelShelfReadHold(QString::fromStdString(cid));
    if (path.isEmpty() || path.at(0) != QLatin1Char('/') || !parallelShelfAllowDiskRead(path))
        return reply(false, QJsonValue(), QStringLiteral("No hold."));
    return reply(true, QJsonValue(path), QString());
}

std::string ParallelShelfCoreImpl::holdRead(const std::string& path, int64_t offset, int64_t size,
                                           const std::string& key)
{
    const QString qpath = QString::fromStdString(path);
    if (!parallelShelfAllowRead(qpath))
        return reply(false, QJsonValue(QString()), QStringLiteral("Could not read the file."));
    QString why;
    const QString piece = parallelShelfHoldRead(qpath, offset, size,
                                               QString::fromStdString(key), &why);
    if (piece.isEmpty() && size > 0)
        return reply(false, QJsonValue(QString()),
                     why.isEmpty() ? QStringLiteral("Could not read the file.") : why);
    return reply(true, QJsonValue(piece), QString());
}

std::string ParallelShelfCoreImpl::discardPending(const std::string& key)
{
    const qint64 freed = parallelShelfDiscardPending(QString::fromStdString(key));
    return reply(true, QJsonValue(static_cast<double>(freed)), QString());
}

// Lines about memory copies the core dropped or refused since the last
// call, for the Dashboard log; then forgets them.
std::string ParallelShelfCoreImpl::takeHeldNotes()
{
    return reply(true, QJsonValue(QJsonArray::fromStringList(parallelShelfTakeHeldNotes())), QString());
}

std::string ParallelShelfCoreImpl::newSeed()
{
    return reply(true, QJsonValue(parallelShelfNewSeed()), QString());
}

std::string ParallelShelfCoreImpl::keepHold(const std::string& key, const std::string& cid)
{
    const QString qcid = QString::fromStdString(cid);
    const QString target = parallelShelfHoldFile(qcid);
    if (target.isEmpty() || !parallelShelfAllowDiskWrite(target))
        return reply(false, QJsonValue(), QStringLiteral("Could not keep the hold."));
    const QString path = parallelShelfKeepHold(QString::fromStdString(key), qcid);
    if (path.isEmpty() || path.at(0) != QLatin1Char('/') || !parallelShelfAllowDiskWrite(path))
        return reply(false, QJsonValue(), QStringLiteral("Could not keep the hold."));
    return reply(true, QJsonValue(path), QString());
}

std::string ParallelShelfCoreImpl::stageShare(const std::string& path)
{
    const QString qpath = QString::fromStdString(path);
    if (!parallelShelfAllowDiskRead(qpath) && !parallelShelfAllowEpubFolderRead(qpath))
        return reply(false, QJsonValue(), QStringLiteral("Could not copy the file."));
    const QString dest = parallelShelfStageShare(qpath);
    if (dest.isEmpty() || dest.at(0) != QLatin1Char('/') || parallelShelfIsGlobalTmp(dest)
            || dest.contains(QLatin1String("/Downloads/")) || !parallelShelfAllowDiskWrite(dest))
        return reply(false, QJsonValue(), QStringLiteral("Could not copy the file."));
    return reply(true, QJsonValue(dest), QString());
}

std::string ParallelShelfCoreImpl::stageAs(const std::string& path, const std::string& name)
{
    const QString dest = parallelShelfStageAs(QString::fromStdString(path), QString::fromStdString(name));
    if (dest.isEmpty())
        return reply(false, QJsonValue(), QStringLiteral("Could not prepare the file."));
    return reply(true, QJsonValue(dest), QString());
}

std::string ParallelShelfCoreImpl::discardStaged(const std::string& path)
{
    if (!parallelShelfDiscardStaged(QString::fromStdString(path)))
        return reply(false, QJsonValue(), QStringLiteral("Not a staged download."));
    return reply(true, QJsonValue(true), QString());
}

std::string ParallelShelfCoreImpl::stageDest(const std::string& filename)
{
    const QString dest = parallelShelfStageDest(QString::fromStdString(filename));
    if (dest.isEmpty() || dest.at(0) != QLatin1Char('/') || parallelShelfIsGlobalTmp(dest)
            || dest.contains(QLatin1String("/Downloads/")) || !parallelShelfAllowDiskWrite(dest))
        return reply(false, QJsonValue(), QStringLiteral("Could not prepare a staging file."));
    return reply(true, QJsonValue(dest), QString());
}

std::string ParallelShelfCoreImpl::writeBase64Piece(const std::string& path, int64_t offset,
                                                    const std::string& b64Piece)
{
    const QString qpath = QString::fromStdString(path);
    if (!parallelShelfAllowDiskWrite(qpath))
        return reply(false, QJsonValue(), QStringLiteral("Could not write the file."));
    qint64 newEnd = offset;
    if (!parallelShelfWriteBase64Piece(qpath, offset, QString::fromStdString(b64Piece), &newEnd))
        return reply(false, QJsonValue(), QStringLiteral("Could not write the file."));
    return reply(true, QJsonValue(static_cast<double>(newEnd)), QString());
}

std::string ParallelShelfCoreImpl::sha256File(const std::string& path)
{
    const QString qpath = QString::fromStdString(path);
    if (!parallelShelfAllowDiskRead(qpath))
        return reply(false, QJsonValue(), QStringLiteral("File not found."));
    const QString hex = parallelShelfSha256File(qpath);
    if (hex.isEmpty())
        return reply(false, QJsonValue(), QStringLiteral("Could not read the file."));
    return reply(true, QJsonValue(hex), QString());
}

std::string ParallelShelfCoreImpl::commitVerifiedFile(const std::string& src,
                                                      const std::string& dest,
                                                      const std::string& expectedSha256)
{
    QString err;
    const QString committed = parallelShelfCommitVerifiedFile(
        QString::fromStdString(src),
        QString::fromStdString(dest),
        QString::fromStdString(expectedSha256),
        &err);
    if (committed.isEmpty())
        return reply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("This file failed its SHA-256 check.") : err);
    return reply(true, QJsonValue(committed), QString());
}

std::string ParallelShelfCoreImpl::rememberSource(const std::string& cid, const std::string& path)
{
    const QString qcid = QString::fromStdString(cid);
    const QString qpath = QString::fromStdString(path);
    if (!qpath.trimmed().isEmpty() && !parallelShelfAllowDiskRead(qpath))
        return reply(false, QJsonValue(), QStringLiteral("Could not remember the source."));
    if (!parallelShelfRememberSource(qcid, qpath))
        return reply(false, QJsonValue(), QStringLiteral("Could not remember the source."));
    const QString stored = parallelShelfReadSource(qcid);
    return reply(true, QJsonValue(stored), QString());
}

std::string ParallelShelfCoreImpl::readSource(const std::string& cid)
{
    const QString path = parallelShelfReadSource(QString::fromStdString(cid));
    if (path.isEmpty() || path.at(0) != QLatin1Char('/') || !parallelShelfAllowDiskRead(path))
        return reply(false, QJsonValue(), QStringLiteral("No source."));
    return reply(true, QJsonValue(path), QString());
}

std::string ParallelShelfCoreImpl::copyFile(const std::string& src, const std::string& dest)
{
    const QString from = QString::fromStdString(src);
    const QString to = QString::fromStdString(dest);
    const bool allowDisk = parallelShelfAllowDiskWrite(to);
    const bool allowDownload = parallelShelfAllowDownloadWrite(to);
    const bool allowViewPng = parallelShelfAllowViewPngWrite(to);
    const bool destAllowed = allowDisk || allowDownload || allowViewPng;
    const QString resolvedFrom = parallelShelfResolvePath(from);
    const bool viewSrcOk = !allowViewPng || allowDisk || allowDownload
        || parallelShelfIsInsideAppFolder(resolvedFrom);
    if (!parallelShelfAllowDiskRead(from) || !destAllowed || !viewSrcOk)
        return reply(false, QJsonValue(),
                     QStringLiteral("That file is outside Parallel Shelf's folders."));
    if (!parallelShelfCopyFile(from, to))
        return reply(false, QJsonValue(), QStringLiteral("Could not copy the file."));
    return reply(true, QJsonValue(parallelShelfResolvePath(to)), QString());
}

static QString whyNoPage(const QString &cid)
{
    if (parallelShelfPdfForCid(cid.trimmed()).isEmpty())
        return QStringLiteral("No local copy of this book.");
    if (parallelShelfPdftoppmBin().isEmpty())
        return QStringLiteral("pdftoppm is missing from this install.");
    return QStringLiteral("pdftoppm could not be run.");
}

std::string ParallelShelfCoreImpl::renderPage(const std::string& cid, int64_t page, int64_t width,
                                             const std::string& dest)
{
    const QString qcid = QString::fromStdString(cid);
    const QString qdest = QString::fromStdString(dest);
    if (!qdest.trimmed().isEmpty()
            && !parallelShelfAllowDiskWrite(qdest)
            && !parallelShelfAllowViewPngWrite(qdest)
            && !(parallelShelfLegacyViewWriteEnabled()
                 && parallelShelfIsViewPngPath(qdest)
                 && parallelShelfPngReady(qdest)))
        return reply(false, QJsonValue(),
                     QStringLiteral("That page could not be drawn here."));
    const QString path = parallelShelfRenderPage(qcid, int(page), int(width), qdest);
    if (path.isEmpty() || path.at(0) != QLatin1Char('/')
            || !path.endsWith(QLatin1String(".png"))
            || !parallelShelfAllowDiskRead(path)
            || parallelShelfFileSize(path) < 32) {
        return reply(false, QJsonValue(), whyNoPage(qcid));
    }
    return reply(true, QJsonValue(path), QString());
}

std::string ParallelShelfCoreImpl::renderPageDataUrl(const std::string& cid, int64_t page,
                                                    int64_t width)
{
    const QString qcid = QString::fromStdString(cid);
    QString err;
    const QString dataUrl = parallelShelfRenderPageDataUrl(qcid, int(page), int(width), &err);
    if (dataUrl.isEmpty() || !dataUrl.startsWith(QLatin1String("data:image/png;base64,"))) {
        if (!err.isEmpty())
            return reply(false, QJsonValue(), err);
        return reply(false, QJsonValue(), whyNoPage(qcid));
    }
    return reply(true, QJsonValue(dataUrl), QString());
}

std::string ParallelShelfCoreImpl::drawCover(const std::string& cid, int64_t width,
                                            const std::string& dest)
{
    QString err;
    const QJsonObject cover = parallelShelfDrawCover(QString::fromStdString(cid), int(width),
                                                     QString::fromStdString(dest), &err);
    if (cover.isEmpty())
        return reply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("Could not draw this cover.") : err);
    return reply(true, QJsonValue(cover), QString());
}

std::string ParallelShelfCoreImpl::pictureDataUrl(const std::string& path)
{
    const QString url = parallelShelfPictureDataUrl(QString::fromStdString(path));
    if (url.isEmpty())
        return reply(false, QJsonValue(), QStringLiteral("Could not read this picture."));
    return reply(true, QJsonValue(url), QString());
}

std::string ParallelShelfCoreImpl::pdfPageCount(const std::string& cid, const std::string& path)
{
    const int n = parallelShelfPdfPageCount(QString::fromStdString(cid),
                                            QString::fromStdString(path));
    if (n < 1)
        return reply(false, QJsonValue(0), QStringLiteral("Could not count pages."));
    return reply(true, QJsonValue(n), QString());
}

std::string ParallelShelfCoreImpl::epubInfo(const std::string& cid)
{
    QString err;
    const QJsonObject info = parallelShelfEpubInfo(QString::fromStdString(cid), &err);
    if (info.isEmpty())
        return reply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("Could not read EPUB.") : err);
    return reply(true, QJsonValue(info), QString());
}

std::string ParallelShelfCoreImpl::epubChapter(const std::string& cid, int64_t index)
{
    QString err;
    const QJsonObject ch = parallelShelfEpubChapter(QString::fromStdString(cid), int(index), &err);
    if (ch.isEmpty())
        return reply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("Could not read chapter.") : err);
    return reply(true, QJsonValue(ch), QString());
}

std::string ParallelShelfCoreImpl::epubChapters(const std::string& cid, int64_t first, int64_t maxCount)
{
    QString err;
    // About 1.5 MB of text per answer keeps one reply small for the bridge.
    const QJsonObject group = parallelShelfEpubChapters(QString::fromStdString(cid), int(first),
                                                        int(maxCount), qint64(1536) * 1024, &err);
    if (group.isEmpty())
        return reply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("Could not read chapters.") : err);
    return reply(true, QJsonValue(group), QString());
}

std::string ParallelShelfCoreImpl::pdfText(const std::string& cid)
{
    QString err;
    const QJsonObject text = parallelShelfPdfText(QString::fromStdString(cid), &err);
    if (text.isEmpty())
        return reply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("Could not extract PDF text.") : err);
    return reply(true, QJsonValue(text), QString());
}

std::string ParallelShelfCoreImpl::fileMeta(const std::string& path)
{
    QString err;
    const QJsonObject meta = parallelShelfFileMetaJson(QString::fromStdString(path), &err);
    if (meta.isEmpty())
        return reply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("File not found.") : err);
    return reply(true, QJsonValue(meta), QString());
}

std::string ParallelShelfCoreImpl::forgetHold(const std::string& cid)
{
    const QJsonObject res = parallelShelfForgetHold(QString::fromStdString(cid));
    if (res.isEmpty())
        return reply(false, QJsonValue(), QStringLiteral("Missing book CID."));
    return reply(true, QJsonValue(res), QString());
}

std::string ParallelShelfCoreImpl::setLegacyViewWrite(bool enabled)
{
    parallelShelfSetLegacyViewWrite(enabled);
    return reply(true, QJsonValue(enabled), QString());
}

std::string ParallelShelfCoreImpl::queueIncoming(const std::string& source, const std::string& title)
{
    QString err;
    const QJsonObject res = parallelShelfQueueIncoming(
        QString::fromStdString(source),
        QString::fromStdString(title),
        &err);
    if (res.isEmpty())
        return reply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("Could not queue item.") : err);
    return reply(true, QJsonValue(res), QString());
}

std::string ParallelShelfCoreImpl::takeIncoming()
{
    QString err;
    const QJsonObject res = parallelShelfTakeIncoming(&err);
    if (res.isEmpty())
        return reply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("Could not read inbox.") : err);
    return reply(true, QJsonValue(res), QString());
}

std::string ParallelShelfCoreImpl::fetchLezToDir(const std::string& cid,
                                                 const std::string& expectedSha256,
                                                 int64_t maxBytes)
{
    QString err;
    const QJsonObject res = parallelShelfFetchLezToDir(
        QString::fromStdString(cid),
        QString::fromStdString(expectedSha256),
        static_cast<qint64>(maxBytes),
        &err);
    if (res.isEmpty())
        return reply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("Could not fetch from LEZ.") : err);
    return reply(true, QJsonValue(res), QString());
}

std::string ParallelShelfCoreImpl::freeCatalogStatus()
{
    return reply(true, QJsonValue(parallelShelfFreeCatalogStatus()), QString());
}

std::string ParallelShelfCoreImpl::freeCatalogUpdate(const std::string& force)
{
    QString err;
    const QJsonObject res = parallelShelfFreeCatalogUpdate(QString::fromStdString(force), &err);
    if (res.isEmpty())
        return reply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("Could not update the free book list.") : err);
    return reply(true, QJsonValue(res), QString());
}

std::string ParallelShelfCoreImpl::freeCatalogSearch(const std::string& query, const std::string& limit)
{
    bool ok = false;
    QString err;
    const QJsonArray res = parallelShelfFreeCatalogSearch(
        QString::fromStdString(query),
        QString::fromStdString(limit),
        &ok,
        &err);
    if (!ok)
        return reply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("Could not search the free book list.") : err);
    return reply(true, QJsonValue(res), QString());
}

std::string ParallelShelfCoreImpl::fetchGutenbergToDir(const std::string& id)
{
    QString err;
    const QJsonObject res = parallelShelfFetchGutenbergToDir(QString::fromStdString(id), &err);
    if (res.isEmpty())
        return reply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("Could not download this book from Project Gutenberg.") : err);
    return reply(true, QJsonValue(res), QString());
}

std::string ParallelShelfCoreImpl::openAccessByDoi(const std::string& doi)
{
    QString err;
    const QJsonObject res = parallelShelfOpenAccessByDoi(QString::fromStdString(doi), &err);
    if (res.isEmpty())
        return reply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("Could not look up that DOI.") : err);
    return reply(true, QJsonValue(res), QString());
}

std::string ParallelShelfCoreImpl::fetchPdfUrlToDir(const std::string& url, const std::string& title)
{
    QString err;
    QJsonObject errValue;
    const QJsonObject res = parallelShelfFetchPdfUrlToDir(
        QString::fromStdString(url),
        QString::fromStdString(title),
        &err,
        &errValue);
    if (res.isEmpty())
        return reply(false, errValue.isEmpty() ? QJsonValue() : QJsonValue(errValue),
                     err.isEmpty() ? QStringLiteral("Could not download the PDF.") : err);
    return reply(true, QJsonValue(res), QString());
}

std::string ParallelShelfCoreImpl::iaSearch(const std::string& query, const std::string& limit)
{
    bool ok = false;
    QString err;
    const QJsonArray res = parallelShelfIaSearch(
        QString::fromStdString(query),
        QString::fromStdString(limit),
        &ok,
        &err);
    if (!ok)
        return reply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("Could not search the Internet Archive.") : err);
    return reply(true, QJsonValue(res), QString());
}

std::string ParallelShelfCoreImpl::iaFiles(const std::string& identifier)
{
    QString err;
    const QJsonObject res = parallelShelfIaFiles(QString::fromStdString(identifier), &err);
    if (res.isEmpty())
        return reply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("Could not read this book's details from the Internet Archive.") : err);
    return reply(true, QJsonValue(res), QString());
}

std::string ParallelShelfCoreImpl::fetchArchiveToDir(const std::string& identifier, const std::string& format)
{
    QString err;
    const QJsonObject res = parallelShelfFetchArchiveToDir(
        QString::fromStdString(identifier),
        QString::fromStdString(format),
        &err);
    if (res.isEmpty())
        return reply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("Could not download this book from the Internet Archive.") : err);
    return reply(true, QJsonValue(res), QString());
}

std::string ParallelShelfCoreImpl::iaCover(const std::string& identifier)
{
    QString err;
    const QJsonObject res = parallelShelfIaCover(QString::fromStdString(identifier), &err);
    if (res.isEmpty())
        return reply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("Could not get a cover from the Internet Archive.") : err);
    return reply(true, QJsonValue(res), QString());
}

#include "parallel_shelf_core_impl.h"
#include "cover_draw.h"
#include "epub.h"
#include "errands.h"
#include "file_meta.h"
#include "file_read.h"
#include "free_books.h"
#include "parallel_wiki.h"
#include "incoming.h"
#include "lez_file.h"
#include "node_files.h"
#include "page_render.h"
#include "path_guard.h"
#include "pdf_text.h"
#include "pointer.h"
#include "room_window.h"
#include "seed.h"
#include "recorded_voice.h"
#include "sound.h"
#include "version.h"

#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QString>
#include <QTemporaryDir>

#include <dlfcn.h>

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

std::string ParallelShelfCoreImpl::nodeFiles()
{
    const ParallelShelfNodeFiles files = parallelShelfNodeFiles();
    if (files.config.isEmpty())
        return reply(false, QJsonValue(), QStringLiteral("No node is set up on this machine."));
    if (files.deploymentGone)
        return reply(false, QJsonValue(), QStringLiteral("The network file chosen for the node is gone."));
    QJsonObject v;
    v.insert(QStringLiteral("config"), files.config);
    v.insert(QStringLiteral("deployment"), files.deployment);
    return reply(true, v, QString());
}

std::string ParallelShelfCoreImpl::nodeLog(int64_t lines)
{
    const QString path = parallelShelfNodeLogPath(parallelShelfNodeFiles().config);
    if (path.isEmpty())
        return reply(false, QJsonValue(), QStringLiteral("The node has written no log yet."));
    const int wanted = int(qBound(qint64(1), qint64(lines), qint64(kParallelShelfNodeLogLines)));
    return reply(true, QJsonArray::fromStringList(parallelShelfNodeLog(path, wanted)), QString());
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

std::string ParallelShelfCoreImpl::discardFetched(const std::string& path)
{
    if (!parallelShelfDiscardFetched(QString::fromStdString(path)))
        return reply(false, QJsonValue(), QStringLiteral("Not a fetched book."));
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

std::string ParallelShelfCoreImpl::wikiRead(const std::string& path)
{
    QString err;
    const QJsonObject page = parallelWikiRead(QString::fromStdString(path), &err);
    if (page.isEmpty())
        return reply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("Could not read Parallel Wiki.") : err);
    return reply(true, QJsonValue(page), QString());
}

std::string ParallelShelfCoreImpl::openAccessSearch(const std::string& words, const std::string& limit)
{
    bool ok = false;
    QString err;
    const QJsonArray res = parallelShelfOpenAccessSearch(
        QString::fromStdString(words),
        QString::fromStdString(limit),
        &ok,
        &err);
    if (!ok)
        return reply(false, QJsonValue(), err.isEmpty() ? QStringLiteral("Could not search OpenAlex.") : err);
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

// Where the core keeps the sounds it makes itself.
static QString parallelShelfSoundFolder()
{
    const QString root = parallelShelfModuleDataRoot();
    QString dir = root.isEmpty() ? QString() : QDir(root).filePath(QStringLiteral("sound"));
    if (dir.isEmpty()) {
        // No folder of this core's own (Basecamp itself is running from a temporary place, where nothing
        // of the Shelf's is kept): the sounds, which this core makes itself, go in a private folder of
        // this run's, made here and gone with it.
        static QTemporaryDir own(QDir(QDir::tempPath()).filePath(QStringLiteral("parallel-shelf-sound-XXXXXX")));
        if (own.isValid())
            dir = own.path();
    }
    return dir;
}

std::string ParallelShelfCoreImpl::playSound(const std::string& name)
{
    QString err;
    if (!parallelShelfPlaySound(QString::fromStdString(name), parallelShelfSoundFolder(), &err))
        return reply(false, QJsonValue(), err);
    return reply(true, QJsonValue(true), QString());
}

std::string ParallelShelfCoreImpl::roomWindow(const std::string& what, const std::string& data)
{
    if (what == "here") {
        QJsonObject v;
        v.insert(QStringLiteral("here"), parallelShelfIsRoomWindow(ParallelShelfRoomWindow::home()));
        v.insert(QStringLiteral("can"), parallelShelfRoomExtraFits());
        v.insert(QStringLiteral("got"), double(parallelShelfRoomState().got));
        v.insert(QStringLiteral("size"), double(parallelShelfRoomExtra().size));
        return reply(true, v, QString());
    }
    ParallelShelfRoomWindow &w = ParallelShelfRoomWindow::one();
    QString err;
    bool told = false;
    if (what == "open" || what == "tell") {
        const QJsonDocument books = QJsonDocument::fromJson(QByteArray::fromStdString(data));
        if (!books.isArray() || data.size() > 400000)
            return reply(false, QJsonValue(), QStringLiteral("There is no list of books."));
        if (what == "tell")
            told = w.tell(books.toJson(QJsonDocument::Compact));
        else if (!w.open(books.toJson(QJsonDocument::Compact), &err))
            return reply(false, QJsonValue(), err);
    } else if (what == "front") {
        ParallelShelfRoomWindow::basecampForward();
    } else if (what == "close") {
        w.close();
    } else if (what != "news") {
        return reply(false, QJsonValue(), QStringLiteral("There is no such order."));
    }
    QJsonObject v;
    if (what == "tell")
        v.insert(QStringLiteral("told"), told);
    v.insert(QStringLiteral("news"), w.news());
    v.insert(QStringLiteral("running"), w.running());
    return reply(true, v, QString());
}

std::string ParallelShelfCoreImpl::speak(const std::string& text)
{
    QString err;
    if (!parallelShelfSpeak(QString::fromStdString(text), parallelShelfSoundFolder(), &err))
        return reply(false, QJsonValue(), err);
    return reply(true, QJsonValue(true), QString());
}

static QString parallelShelfVoiceFolder()
{
    const QString root = parallelShelfModuleDataRoot();
    return root.isEmpty() ? QString() : QDir(root).filePath(QStringLiteral("voice"));
}

// The English lines lie next to this core, in the package it came in.
static QString parallelShelfOwnVoiceFolder()
{
    Dl_info info;
    if (!dladdr(reinterpret_cast<const void *>(&parallelShelfOwnVoiceFolder), &info) || !info.dli_fname)
        return QString();
    return QFileInfo(QString::fromLocal8Bit(info.dli_fname)).absoluteDir().filePath(QStringLiteral("voice"));
}

std::string ParallelShelfCoreImpl::sayRecorded(const std::string& what)
{
    QString err;
    int rate = 0;
    const bool english = what.compare(0, 3, "en/") == 0;
    const QByteArray pcm = parallelShelfRecordedLine(QString::fromStdString(what), english ? parallelShelfOwnVoiceFolder() : parallelShelfVoiceFolder(),
                                                     &rate, &err, english ? parallelShelfEnglishVoice() : parallelShelfVoiceFile());
    if (pcm.isEmpty() || !parallelShelfSayRecorded(pcm, rate, parallelShelfSoundFolder(), &err))
        return reply(false, QJsonValue(), err);
    return reply(true, QJsonValue(true), QString());
}

std::string ParallelShelfCoreImpl::voiceFile(const std::string& what)
{
    const ParallelShelfVoiceFile &is = parallelShelfVoiceFile();
    const QString folder = parallelShelfVoiceFolder(), name = QLatin1String(is.name);
    QString err;
    if (what == "add") {
        const QString own = parallelShelfDownloadsDir();
        QStringList places;
        if (!own.isEmpty())
            places << QDir(own).filePath(name) << QDir(QFileInfo(own).path()).filePath(name);
        if (!parallelShelfAddVoice(places, folder, &err))
            return reply(false, QJsonValue(), err);
    } else if (what != "here") {
        return reply(false, QJsonValue(), QStringLiteral("There is no such order."));
    }
    QJsonObject v;
    v.insert(QStringLiteral("here"), !folder.isEmpty() && QFileInfo(QDir(folder).filePath(name)).size() == is.size);
    v.insert(QStringLiteral("name"), name);
    v.insert(QStringLiteral("size"), double(is.size));
    v.insert(QStringLiteral("got"), double(parallelShelfVoiceState().got));
    return reply(true, v, QString());
}

static std::string parallelShelfFetchExtraByName(const std::string &name)
{
    QString err;
    if (name != "voice" && name != "room")
        return reply(false, QJsonValue(), QStringLiteral("There is no such download."));
    const QString root = parallelShelfModuleDataRoot();
    const bool ok = name == "voice" ? parallelShelfFetchVoice(parallelShelfVoiceFolder(), &err)
        : parallelShelfFetchRoom(root.isEmpty() ? QString() : QDir(root).filePath(QStringLiteral("room-window")), &err);
    return reply(ok, QJsonValue(ok), err);
}

std::string ParallelShelfCoreImpl::speaking()
{
    return reply(true, QJsonValue(parallelShelfSpeaking()), QString());
}

std::string ParallelShelfCoreImpl::movePointer(int64_t x, int64_t y)
{
    QString err;
    if (!parallelShelfMovePointer(x, y, &err))
        return reply(false, QJsonValue(), err);
    return reply(true, QJsonValue(true), QString());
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

std::string ParallelShelfCoreImpl::fromWeb(const std::string& ticket, const std::string& method, const std::string& args)
{
    ParallelShelfErrands &errands = ParallelShelfErrands::one();
    if (method == "cancel") {
        errands.cancel(ticket);
        return reply(true, QJsonValue(true), QString());
    }
    // A file nobody waits for any more does not stay behind.
    errands.unclaimed = [](const std::string &answer) {
        const QJsonObject said = QJsonDocument::fromJson(QByteArray::fromStdString(answer)).object();
        const QString path = said.value(QStringLiteral("value")).toObject().value(QStringLiteral("path")).toString();
        if (!path.isEmpty())
            parallelShelfDiscardStaged(path);
    };
    const QJsonArray list = QJsonDocument::fromJson(QByteArray::fromStdString(args)).array();
    const auto text = [list](int i) { return list.at(i).toVariant().toString().toStdString(); };
    const std::map<std::string, std::function<std::string()>> calls = {
        { "freeCatalogUpdate", [this, text] { return freeCatalogUpdate(text(0)); } },
        { "fetchGutenbergToDir", [this, text] { return fetchGutenbergToDir(text(0)); } },
        { "openAccessByDoi", [this, text] { return openAccessByDoi(text(0)); } },
        { "wikiRead", [this, text] { return wikiRead(text(0)); } },
        { "openAccessSearch", [this, text] { return openAccessSearch(text(0), text(1)); } },
        { "fetchPdfUrlToDir", [this, text] { return fetchPdfUrlToDir(text(0), text(1)); } },
        { "iaSearch", [this, text] { return iaSearch(text(0), text(1)); } },
        { "iaFiles", [this, text] { return iaFiles(text(0)); } },
        { "fetchArchiveToDir", [this, text] { return fetchArchiveToDir(text(0), text(1)); } },
        { "iaCover", [this, text] { return iaCover(text(0)); } },
        { "fetchExtra", [text] { return parallelShelfFetchExtraByName(text(0)); } },
        { "fetchLezToDir", [this, text, list] { return fetchLezToDir(text(0), text(1), list.at(2).toVariant().toLongLong()); } },
    };
    const auto call = calls.find(method);
    if (ticket.empty() || call == calls.end())
        return reply(false, QJsonValue(), QStringLiteral("Not a call to the web."));
    QJsonObject v;
    std::string answer;
    if (errands.ask(ticket, call->second, &answer))
        v.insert(QStringLiteral("answer"), QString::fromStdString(answer));
    return reply(true, v, QString());
}

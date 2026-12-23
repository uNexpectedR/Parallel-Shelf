#pragma once

// A book's cover, drawn by this core at card size and saved by it.
//
// Cards show covers 138 px wide (276 px decoded, for 2x screens). A cover
// used to be page 1 rendered as a reading page (150 dpi or more, ~900 px
// wide, three PNG copies), sent to the view as a base64 data URL, decoded
// in QML and written back through this core in base64 pieces to keep it.
// drawCover renders the card size only and writes the file itself.

#include "epub.h"
#include "file_read.h"
#include "page_render.h"
#include "path_guard.h"

#include <QByteArray>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonObject>
#include <QSet>
#include <QStringList>
#include <atomic>

inline constexpr int kParallelShelfCoverWidthMin = 120;
inline constexpr int kParallelShelfCoverWidthMax = 800;
inline constexpr int kParallelShelfCoverWidthDefault = 276;

inline int parallelShelfCoverWidth(int width)
{
    if (width <= 0)
        return kParallelShelfCoverWidthDefault;
    return qBound(kParallelShelfCoverWidthMin, width, kParallelShelfCoverWidthMax);
}

// Page 1 of the book's PDF as a PNG `width` px wide (height keeps the page's
// shape). Cached next to the page renders; "" when it cannot be drawn.
inline QString parallelShelfRenderCoverPng(const QString &cid, int width, QString *errorOut = nullptr,
                                           const QDeadlineTimer &until = parallelShelfDrawTime())
{
    // Cards ask again whenever they come on screen: a page that took all the time is not tried twice.
    static QSet<QString> tooSlow;
    if (tooSlow.contains(cid)) {
        if (errorOut) *errorOut = QStringLiteral("This page takes too long to draw.");
        return QString();
    }
    const int w = parallelShelfCoverWidth(width);
    const QString out = parallelShelfPagePngPathAt(cid, 0, QStringLiteral("-cover%1").arg(w));
    if (out.isEmpty())
        return QString();
    if (parallelShelfPngReady(out))
        return out;
    const QString pdf = parallelShelfPdfForCid(cid);
    if (pdf.isEmpty() || !parallelShelfAllowDiskRead(pdf))
        return QString();
    const QString resolvedPdf = parallelShelfResolvePath(pdf);
    if (resolvedPdf.isEmpty())
        return QString();

    const QString dir = QFileInfo(out).absolutePath();
    if (!parallelShelfAllowMkdir(dir))
        return QString();
    static std::atomic<int> coverSeq{0};
    const QString stem = QStringLiteral("cover-%1-%2")
        .arg(parallelShelfHoldName(cid).left(24), QString::number(++coverSeq));
    const QString prefix = QDir(dir).filePath(stem);
    const QString got = prefix + QStringLiteral(".png");

    bool ran = false;
    for (const QString &raw : parallelShelfPresentTools(parallelShelfPdftoppmCandidates())) {
        const QString bin = parallelShelfPreparePdftoppm(raw);
        if (bin.isEmpty())
            continue;
        ran = parallelShelfDrawPng(bin, QStringList()
                   << QStringLiteral("-f") << QStringLiteral("1")
                   << QStringLiteral("-l") << QStringLiteral("1")
                   << QStringLiteral("-scale-to-x") << QString::number(w)
                   << QStringLiteral("-scale-to-y") << QStringLiteral("-1")
                   << resolvedPdf, prefix, until) && QFile::exists(got);
        if (ran)
            break;
        QFile::remove(got);
    }
    if (!ran) {
        if (until.hasExpired()) {
            tooSlow.insert(cid);
            if (errorOut) *errorOut = QStringLiteral("This page takes too long to draw.");
        }
        return QString();
    }
    QFile::remove(out);
    if (!QFile::rename(got, out)) {
        QFile::remove(got);
        return QString();
    }
    if (!parallelShelfPngReady(out)) {
        QFile::remove(out);
        return QString();
    }
    return out;
}

// Writes a cover picture to `rawDest` (inside this app's folder only).
inline bool parallelShelfSaveCoverFile(const QByteArray &bytes, const QString &rawDest)
{
    if (bytes.size() < 24 || rawDest.trimmed().isEmpty()
            || !parallelShelfAllowDiskWrite(rawDest))
        return false;
    const QString dest = parallelShelfResolvePath(rawDest);
    if (dest.isEmpty() || !parallelShelfIsInsideAppFolder(dest)
            || parallelShelfIsInsideInstallDir(dest) || !parallelShelfAllowDiskWrite(dest))
        return false;
    const QString parentDir = QFileInfo(dest).absolutePath();
    if (!parallelShelfAllowMkdir(parentDir))
        return false;
    QDir().mkpath(parentDir);
    return parallelShelfWriteJsonAtomic(dest, bytes);    // atomic write of any bytes
}

// A picture saved in this app's folder (a drawn or downloaded cover, PNG or
// JPEG) as a data URL, whole: the view used to read it in 64 KB pieces, one
// core call each, and encode it itself. "" when it is not such a picture.
inline QString parallelShelfPictureDataUrl(const QString &rawPath)
{
    if (!parallelShelfAllowDiskRead(rawPath))
        return QString();
    const QString path = parallelShelfResolvePath(rawPath);
    if (path.isEmpty() || !parallelShelfIsInsideAppFolder(path)
            || parallelShelfIsInsideInstallDir(path))
        return QString();
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly) || f.size() > kParallelShelfMaxSandboxImageBytes)
        return QString();
    return parallelShelfEpubCoverDataUrl(f.readAll());    // checks PNG/JPEG
}

// { dataUrl, saved, kind, width } for the book `rawCid` here: a PDF's page 1
// drawn `width` px wide, or an EPUB's own cover picture (kept as it is: this
// core has no image scaling). With `rawDest`, the picture is also saved there.
inline QJsonObject parallelShelfDrawCover(const QString &rawCid, int width, const QString &rawDest,
                                          QString *errorOut = nullptr)
{
    const QString cid = rawCid.trimmed();
    if (cid.isEmpty()) {
        if (errorOut) *errorOut = QStringLiteral("Missing book CID.");
        return QJsonObject();
    }
    QByteArray bytes;
    QString mime;
    QString kind;
    int pixels = 0;
    const QString file = parallelShelfPdfForCid(cid);
    if (file.isEmpty()) {
        if (errorOut) *errorOut = QStringLiteral("No local copy of this book.");
        return QJsonObject();
    }
    QFile probe(file);
    QByteArray head;
    if (probe.open(QIODevice::ReadOnly)) {
        head = probe.read(8);
        probe.close();
    }
    if (head.startsWith("%PDF-")) {
        if (errorOut) *errorOut = QStringLiteral("Could not draw this page.");
        const QString png = parallelShelfRenderCoverPng(cid, width, errorOut);
        if (png.isEmpty()) {
            return QJsonObject();
        }
        if (errorOut) errorOut->clear();
        QFile f(png);
        if (f.open(QIODevice::ReadOnly))
            bytes = f.read(kParallelShelfMaxSandboxImageBytes + 1);
        mime = QStringLiteral("image/png");
        kind = QStringLiteral("pdf");
        pixels = parallelShelfPngPixelWidth(png);
    } else if (head.startsWith("PK")) {
        ParallelShelfEpubBook book;
        if (!parallelShelfLoadEpubForCid(cid, &book, errorOut))
            return QJsonObject();
        const QString url = book.coverDataUrl;
        const int comma = url.indexOf(QLatin1Char(','));
        if (url.isEmpty() || comma < 0) {
            if (errorOut) *errorOut = QStringLiteral("No cover picture in this EPUB.");
            return QJsonObject();
        }
        bytes = QByteArray::fromBase64(url.mid(comma + 1).toLatin1());
        mime = url.startsWith(QLatin1String("data:image/png")) ? QStringLiteral("image/png")
                                                               : QStringLiteral("image/jpeg");
        kind = QStringLiteral("epub");
    } else {
        if (errorOut) *errorOut = QStringLiteral("Not a PDF or EPUB.");
        return QJsonObject();
    }
    if (bytes.size() < 24 || bytes.size() > kParallelShelfMaxSandboxImageBytes) {
        if (errorOut) *errorOut = QStringLiteral("Could not draw this cover.");
        return QJsonObject();
    }
    const bool saved = !rawDest.trimmed().isEmpty() && parallelShelfSaveCoverFile(bytes, rawDest);
    QJsonObject obj;
    obj.insert(QStringLiteral("dataUrl"),
               QStringLiteral("data:") + mime + QStringLiteral(";base64,")
                   + QString::fromLatin1(bytes.toBase64()));
    obj.insert(QStringLiteral("saved"), saved);
    obj.insert(QStringLiteral("kind"), kind);
    if (pixels > 0)
        obj.insert(QStringLiteral("width"), pixels);
    return obj;
}

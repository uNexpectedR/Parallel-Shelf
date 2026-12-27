#pragma once

#include <QImage>
#include <QObject>
#include <QString>

// QFile helper for qmltestrunner (tests/TestFileBytes), same algorithm as
// parallel_shelf_core. The packaged view never imports this plugin.
class FileBytes : public QObject
{
    Q_OBJECT
public:
    explicit FileBytes(QObject *parent = nullptr);

    Q_INVOKABLE qint64 fileSize(const QString &path) const;
    Q_INVOKABLE QString readPiece(const QString &path, int offset, int size) const;
    Q_INVOKABLE bool writePiece(const QString &path, int offset, const QString &piece) const;
    Q_INVOKABLE QString mkdir(const QString &path) const;
    Q_INVOKABLE QString fetchDest(const QString &id, const QString &ext) const;
    Q_INVOKABLE QString downloadDest(const QString &filename) const;
    Q_INVOKABLE QString holdFile(const QString &cid) const;
    Q_INVOKABLE bool writeHold(const QString &cid, const QString &path) const;
    Q_INVOKABLE QString readHold(const QString &cid) const;
    Q_INVOKABLE QString holdRead(const QString &path, int offset, int size, const QString &key) const;
    Q_INVOKABLE QString keepHold(const QString &key, const QString &cid) const;
    Q_INVOKABLE QString copyToStaging(const QString &path) const;
    Q_INVOKABLE QString stageShare(const QString &path) const;
    Q_INVOKABLE bool discardFetched(const QString &path) const;
    Q_INVOKABLE bool discardStaged(const QString &path) const;
    Q_INVOKABLE QString stageAs(const QString &path, const QString &name) const;
    Q_INVOKABLE QString stageDest(const QString &filename) const;
    Q_INVOKABLE qint64 writeBase64Piece(const QString &path, int offset, const QString &b64Piece) const;
    Q_INVOKABLE QString sha256File(const QString &path) const;
    Q_INVOKABLE QString commitVerifiedFile(const QString &src, const QString &dest,
                                           const QString &expectedSha256) const;
    Q_INVOKABLE QString readBase64(const QString &path) const;
    Q_INVOKABLE bool rememberSource(const QString &cid, const QString &path) const;
    Q_INVOKABLE QString readSource(const QString &cid) const;
    Q_INVOKABLE bool copyFile(const QString &src, const QString &dest) const;
    Q_INVOKABLE QString renderPage(const QString &cid, int page, int width,
                                   const QString &dest = QString()) const;
    Q_INVOKABLE QString renderPageDataUrl(const QString &cid, int page, int width) const;
    Q_INVOKABLE QString drawCover(const QString &cid, int width, const QString &dest) const;
    Q_INVOKABLE QString pictureDataUrl(const QString &path) const;
    Q_INVOKABLE int pdfPageCount(const QString &cid, const QString &path = QString()) const;
    Q_INVOKABLE QString epubInfo(const QString &cid) const;
    Q_INVOKABLE QString epubChapter(const QString &cid, int index) const;
    Q_INVOKABLE QString epubChapters(const QString &cid, int first, int maxCount) const;
    Q_INVOKABLE QString pdfText(const QString &cid) const;
    Q_INVOKABLE QString fileMeta(const QString &path) const;
    Q_INVOKABLE QString forgetHold(const QString &cid) const;
    Q_INVOKABLE QString queueIncoming(const QString &source, const QString &title) const;
    Q_INVOKABLE QString takeIncoming() const;
    Q_INVOKABLE void setLegacyViewWrite(bool enabled) const;
    Q_INVOKABLE bool legacyViewWrite() const;
    Q_INVOKABLE QString sandboxSourceFor(const QString &dataUrl) const;
    Q_INVOKABLE bool sandboxRelease(const QString &url) const;
    // Resident memory of this process in bytes (scale bench; tests only).
    Q_INVOKABLE double processRssBytes() const;

    static QImage sandboxImageLookup(const QString &id);
};

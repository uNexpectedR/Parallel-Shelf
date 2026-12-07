#pragma once

#include "path_guard.h"

#include <QByteArray>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutex>
#include <QMutexLocker>
#include <QString>
#include <QStringList>
#include <atomic>
#include <cstdio>
#include <cstring>

inline constexpr qint64 kParallelShelfMaxBufferBytes = qint64(2) * 1024 * 1024 * 1024;

inline bool parallelShelfBoundsOk(qint64 offset, qint64 size)
{
    if (offset < 0 || size < 0)
        return false;
    if (offset > kParallelShelfMaxBufferBytes)
        return false;
    return size <= kParallelShelfMaxBufferBytes - offset;
}

inline QMutex &parallelShelfHoldLock()
{
    static QMutex mutex;
    return mutex;
}

inline QHash<QString, QByteArray> &parallelShelfHold()
{
    static QHash<QString, QByteArray> held;
    return held;
}

inline QHash<QString, QByteArray> &parallelShelfPending()
{
    static QHash<QString, QByteArray> pending;
    return pending;
}

// In-process cid → path maps. QML Settings / lastShare get stripped on
// Mac Basecamp; these hashes live in the core host process and cannot.
inline QHash<QString, QString> &parallelShelfHoldPaths()
{
    static QHash<QString, QString> map;
    return map;
}

inline QHash<QString, QString> &parallelShelfSourcePaths()
{
    static QHash<QString, QString> map;
    return map;
}

inline QByteArray parallelShelfToBytes(const QString &piece)
{
    QByteArray bytes;
    bytes.resize(piece.size());
    for (int i = 0; i < piece.size(); ++i)
        bytes[i] = static_cast<char>(piece.at(i).cell());
    return bytes;
}

inline QString parallelShelfFromBytes(const QByteArray &bytes)
{
    QString out;
    out.resize(bytes.size());
    for (int i = 0; i < bytes.size(); ++i)
        out[i] = QChar(static_cast<uchar>(bytes.at(i)));
    return out;
}

inline qint64 parallelShelfFileSize(const QString &raw)
{
    if (!parallelShelfAllowRead(raw))
        return -1;
    const QString path = parallelShelfPath(raw);
    if (parallelShelfIsMemory(path)) {
        QMutexLocker lock(&parallelShelfHoldLock());
        const auto it = parallelShelfHold().constFind(path);
        if (it == parallelShelfHold().constEnd())
            return -1;
        return it.value().size();
    }
    const QString resolved = parallelShelfResolvePath(raw);
    if (resolved.isEmpty())
        return -1;
    const QFileInfo info(resolved);
    if (!info.isFile())
        return -1;
    return info.size();
}

inline QString parallelShelfReadPiece(const QString &raw, qint64 offset, qint64 size)
{
    if (offset < 0 || size <= 0 || !parallelShelfBoundsOk(offset, size))
        return QString();
    if (!parallelShelfAllowRead(raw))
        return QString();
    const QString path = parallelShelfPath(raw);
    if (parallelShelfIsMemory(path)) {
        QMutexLocker lock(&parallelShelfHoldLock());
        const auto it = parallelShelfHold().constFind(path);
        if (it == parallelShelfHold().constEnd())
            return QString();
        return parallelShelfFromBytes(it.value().mid(static_cast<qsizetype>(offset),
                                                     static_cast<qsizetype>(size)));
    }
    const QString resolved = parallelShelfResolvePath(raw);
    if (resolved.isEmpty())
        return QString();
    QFile file(resolved);
    if (!file.open(QIODevice::ReadOnly))
        return QString();
    if (!file.seek(offset))
        return QString();
    return parallelShelfFromBytes(file.read(size));
}

// Mirror of readPiece: downloadChunks → disk, the reverse of Share → uploadChunk.
inline QString parallelShelfMkdir(const QString &raw)
{
    const QString stripped = parallelShelfPath(raw);
    QString dir;
    if (!stripped.isEmpty() && !parallelShelfIsMemory(stripped)) {
        QString resolved = parallelShelfResolvePath(raw);
        if (!resolved.isEmpty()) {
            if (!stripped.endsWith(QLatin1Char('/'))) {
                const QFileInfo info(resolved);
                const QString name = info.fileName();
                if (name.contains(QLatin1Char('.')))
                    resolved = info.absolutePath();
            }
            if (parallelShelfAllowMkdir(resolved))
                dir = resolved;
        }
    }
    if (dir.isEmpty()) {
        const QString fallback = parallelShelfCacheDir();
        if (!fallback.isEmpty() && parallelShelfAllowMkdir(fallback))
            dir = parallelShelfResolvePath(fallback);
    }
    if (dir.isEmpty() || !parallelShelfAllowMkdir(dir))
        return QString();
    QDir().mkpath(dir);
    return dir;
}

inline bool parallelShelfWritePiece(const QString &raw, qint64 offset, const QString &piece)
{
    if (offset < 0 || !parallelShelfBoundsOk(offset, static_cast<qint64>(piece.size())))
        return false;
    if (!parallelShelfAllowWrite(raw))
        return false;
    const QString path = parallelShelfPath(raw);
    const QByteArray bytes = parallelShelfToBytes(piece);
    if (!parallelShelfBoundsOk(offset, static_cast<qint64>(bytes.size())))
        return false;
    if (parallelShelfIsMemory(path)) {
        QMutexLocker lock(&parallelShelfHoldLock());
        QByteArray &held = parallelShelfHold()[path];
        if (offset == 0)
            held = bytes;
        else {
            const qsizetype need = static_cast<qsizetype>(offset + static_cast<qint64>(bytes.size()));
            if (held.size() < need)
                held.resize(need);
            if (!bytes.isEmpty())
                memcpy(held.data() + static_cast<qsizetype>(offset), bytes.constData(), size_t(bytes.size()));
        }
        return true;
    }
    const QString resolved = parallelShelfResolvePath(raw);
    if (resolved.isEmpty() || !parallelShelfAllowDiskWrite(resolved))
        return false;
    const QString parentDir = QFileInfo(resolved).absolutePath();
    if (!parallelShelfAllowMkdir(parentDir))
        return false;
    QDir().mkpath(parentDir);
    if (piece.isEmpty())
        return true;
    QFile file(resolved);
    if (offset == 0) {
        if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate))
            return false;
        return file.write(bytes) == bytes.size();
    }
    if (!file.open(QIODevice::ReadWrite))
        return false;
    if (!file.seek(offset))
        return false;
    return file.write(bytes) == bytes.size();
}

inline QString parallelShelfSafeId(const QString &raw)
{
    QString id;
    const QString lower = raw.toLower();
    for (int i = 0; i < lower.size() && id.size() < 48; ++i) {
        const QChar c = lower.at(i);
        if ((c >= QLatin1Char('a') && c <= QLatin1Char('z'))
            || (c >= QLatin1Char('0') && c <= QLatin1Char('9'))
            || c == QLatin1Char('-'))
            id += c;
    }
    return id;
}

inline QString parallelShelfSafeExt(const QString &raw)
{
    QString ext = raw.toLower().trimmed();
    if (ext.startsWith(QLatin1Char('.')))
        ext = ext.mid(1);
    const int slash = ext.lastIndexOf(QLatin1Char('/'));
    if (slash >= 0)
        ext = ext.mid(slash + 1);
    static const QStringList ok = {
        QStringLiteral("txt"), QStringLiteral("md"),
        QStringLiteral("pdf"), QStringLiteral("epub"),
        QStringLiteral("mp3"), QStringLiteral("m4a"),
        QStringLiteral("ogg")
    };
    if (!ok.contains(ext))
        return QString();
    return ext;
}

inline QString parallelShelfFetchDest(const QString &rawId, const QString &rawExt)
{
    QString id = parallelShelfSafeId(rawId);
    QString ext = parallelShelfSafeExt(rawExt);
    if (id.isEmpty())
        id = QStringLiteral("book");
    if (ext.isEmpty())
        ext = QStringLiteral("pdf");
    const QString dir = parallelShelfCacheDir();
    if (dir.isEmpty() || !parallelShelfAllowMkdir(dir))
        return QString();
    const QString dest = QDir(dir).filePath(QStringLiteral("parallel-shelf-%1.%2").arg(id, ext));
    if (!parallelShelfAllowDiskWrite(dest))
        return QString();
    QDir().mkpath(dir);
    return parallelShelfResolvePath(dest);
}

// Hold file named for the CID, next to a cid→path map the core process owns.
inline QString parallelShelfHoldName(const QString &cid)
{
    QString name;
    for (int i = 0; i < cid.size() && name.size() < 200; ++i) {
        const QChar c = cid.at(i);
        if ((c >= QLatin1Char('A') && c <= QLatin1Char('Z'))
            || (c >= QLatin1Char('a') && c <= QLatin1Char('z'))
            || (c >= QLatin1Char('0') && c <= QLatin1Char('9'))
            || c == QLatin1Char('_') || c == QLatin1Char('-'))
            name += c;
    }
    return name;
}

inline QString parallelShelfWorkIndex(const QString &name)
{
    QString dir = parallelShelfWorkDir();
    if (dir.isEmpty() || dir.at(0) != QLatin1Char('/') || parallelShelfIsGlobalTmp(dir))
        dir = parallelShelfCacheDir();
    if (dir.isEmpty() || dir.at(0) != QLatin1Char('/') || !parallelShelfAllowMkdir(dir))
        return QString();
    const QString out = QDir(dir).filePath(name);
    if (!parallelShelfAllowDiskWrite(out))
        return QString();
    QDir().mkpath(dir);
    return parallelShelfResolvePath(out);
}

inline bool parallelShelfWriteJsonAtomic(const QString &resolved, const QByteArray &data)
{
    if (resolved.isEmpty() || !parallelShelfAllowDiskWrite(resolved))
        return false;
    static std::atomic<quint64> tmpSeq{0};
    const QString tmp = resolved + QStringLiteral(".tmp.%1.%2")
        .arg(QString::number(QCoreApplication::applicationPid()),
             QString::number(++tmpSeq));
    if (!parallelShelfAllowDiskWrite(tmp))
        return false;
    QFile out(tmp);
    if (!out.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return false;
    if (out.write(data) != data.size() || !out.flush()) {
        out.close();
        QFile::remove(tmp);
        return false;
    }
    out.close();
#if defined(Q_OS_UNIX)
    if (std::rename(QFile::encodeName(tmp).constData(),
                    QFile::encodeName(resolved).constData()) == 0)
        return true;
#endif
    QFile::remove(resolved);
    if (QFile::rename(tmp, resolved))
        return true;
    QFile::remove(tmp);
    return false;
}

inline void parallelShelfWriteIndex(const QString &indexPath, const QHash<QString, QString> &map)
{
    if (indexPath.isEmpty() || !parallelShelfAllowDiskWrite(indexPath))
        return;
    const QString resolved = parallelShelfResolvePath(indexPath);
    if (resolved.isEmpty())
        return;
    QJsonObject obj;
    for (auto it = map.constBegin(); it != map.constEnd(); ++it)
        obj.insert(it.key(), it.value());
    parallelShelfWriteJsonAtomic(resolved, QJsonDocument(obj).toJson(QJsonDocument::Compact));
}

// Must be called with parallelShelfHoldLock() held.
inline bool parallelShelfUpdateHoldsIndexLocked(const QString &indexPath,
                                                const QString &cid,
                                                const QString &path,
                                                const QHash<QString, QString> *memMap = nullptr)
{
    if (indexPath.isEmpty() || !parallelShelfAllowDiskWrite(indexPath))
        return false;
    const QString resolved = parallelShelfResolvePath(indexPath);
    if (resolved.isEmpty())
        return false;
    QJsonObject map;
    QFile existing(resolved);
    if (existing.open(QIODevice::ReadOnly)) {
        map = QJsonDocument::fromJson(existing.readAll()).object();
        existing.close();
    }
    if (memMap) {
        for (auto it = memMap->constBegin(); it != memMap->constEnd(); ++it)
            map.insert(it.key(), it.value());
    }
    if (!cid.isEmpty() && !path.isEmpty())
        map.insert(cid, path);
    return parallelShelfWriteJsonAtomic(resolved, QJsonDocument(map).toJson(QJsonDocument::Compact));
}

inline QString parallelShelfIndexLookup(const QString &indexPath, const QString &cid)
{
    if (indexPath.isEmpty() || cid.isEmpty() || !parallelShelfAllowDiskRead(indexPath))
        return QString();
    const QString resolved = parallelShelfResolvePath(indexPath);
    if (resolved.isEmpty())
        return QString();
    QFile index(resolved);
    if (!index.open(QIODevice::ReadOnly))
        return QString();
    const QJsonObject map = QJsonDocument::fromJson(index.readAll()).object();
    return parallelShelfPath(map.value(cid).toString());
}

inline QString parallelShelfHoldFile(const QString &cid)
{
    const QString name = parallelShelfHoldName(cid);
    if (name.isEmpty())
        return QString();
    QString dir = parallelShelfWorkDir();
    if (dir.isEmpty() || dir.at(0) != QLatin1Char('/') || parallelShelfIsGlobalTmp(dir)
            || dir.contains(QLatin1String("/Downloads/")))
        dir = parallelShelfCacheDir();
    if (dir.isEmpty() || dir.at(0) != QLatin1Char('/') || parallelShelfIsGlobalTmp(dir)
            || !parallelShelfAllowMkdir(dir))
        return QString();
    const QString dest = QDir(dir).filePath(QStringLiteral("parallel-shelf-hold-") + name
                                            + QStringLiteral(".bin"));
    if (!parallelShelfAllowDiskWrite(dest))
        return QString();
    QDir().mkpath(dir);
    return parallelShelfResolvePath(dest);
}

inline QString parallelShelfHoldsIndex(const QString &holdPath)
{
    const QString dir = QFileInfo(holdPath).absolutePath();
    if (dir.isEmpty() || dir.at(0) != QLatin1Char('/'))
        return QString();
    return QDir(dir).filePath(QStringLiteral("parallel-shelf-holds.json"));
}

// Memory first: Mac TCC can refuse a sidecar next to ~/Downloads, and QML
// lastShare is stripped. The core QHash cannot be stripped this session.
inline bool parallelShelfWriteHold(const QString &rawCid, const QString &rawPath)
{
    const QString cid = rawCid.trimmed();
    if (cid.isEmpty())
        return false;
    QString path;
    if (rawPath.trimmed().isEmpty()) {
        path = parallelShelfHoldFile(cid);
        if (path.isEmpty() || !parallelShelfAllowDiskWrite(path))
            return false;
    } else {
        if (!parallelShelfAllowDiskRead(rawPath))
            return false;
        path = parallelShelfResolvePath(rawPath);
    }
    if (path.isEmpty() || path.at(0) != QLatin1Char('/'))
        return false;
    const QString sidecarPath = path + QStringLiteral(".cid");
    const bool allowSidecar = parallelShelfAllowDiskWrite(sidecarPath);
    if (allowSidecar) {
        const QString resolvedSidecar = parallelShelfResolvePath(sidecarPath);
        if (!resolvedSidecar.isEmpty()) {
            const QString parentDir = QFileInfo(resolvedSidecar).absolutePath();
            if (parallelShelfAllowMkdir(parentDir)) {
                QDir().mkpath(parentDir);
                QFile sidecar(resolvedSidecar);
                if (sidecar.open(QIODevice::WriteOnly | QIODevice::Truncate))
                    sidecar.write(cid.toUtf8());
            }
        }
    }
    {
        QMutexLocker lock(&parallelShelfHoldLock());
        parallelShelfHoldPaths().insert(cid, path);
        const QString workIndex = parallelShelfWorkIndex(QStringLiteral("parallel-shelf-holds.json"));
        parallelShelfUpdateHoldsIndexLocked(workIndex, cid, path, &parallelShelfHoldPaths());
        if (allowSidecar) {
            const QString indexPath = parallelShelfHoldsIndex(path);
            if (!indexPath.isEmpty() && parallelShelfAllowDiskWrite(indexPath)) {
                const QString resolvedIndex = parallelShelfResolvePath(indexPath);
                const QString resolvedWork = workIndex.isEmpty() ? QString() : parallelShelfResolvePath(workIndex);
                if (!resolvedIndex.isEmpty() && resolvedIndex != resolvedWork)
                    parallelShelfUpdateHoldsIndexLocked(resolvedIndex, cid, path);
            }
        }
    }
    return true;
}

inline QString parallelShelfReadHold(const QString &rawCid)
{
    const QString cid = rawCid.trimmed();
    if (cid.isEmpty())
        return QString();
    {
        QMutexLocker lock(&parallelShelfHoldLock());
        const QString got = parallelShelfPath(parallelShelfHoldPaths().value(cid));
        if (!got.isEmpty() && parallelShelfAllowDiskRead(got)) {
            const QString resolved = parallelShelfResolvePath(got);
            if (!resolved.isEmpty())
                return resolved;
        }
    }
    const QString fromWork = parallelShelfIndexLookup(
        parallelShelfWorkIndex(QStringLiteral("parallel-shelf-holds.json")), cid);
    if (!fromWork.isEmpty() && parallelShelfAllowDiskRead(fromWork)) {
        const QString resolved = parallelShelfResolvePath(fromWork);
        if (!resolved.isEmpty()) {
            QMutexLocker lock(&parallelShelfHoldLock());
            parallelShelfHoldPaths().insert(cid, resolved);
            return resolved;
        }
    }
    const QString fallback = parallelShelfHoldFile(cid);
    const QString dir = fallback.isEmpty() ? parallelShelfCacheDir()
                                           : QFileInfo(fallback).absolutePath();
    if (!dir.isEmpty() && dir.at(0) == QLatin1Char('/')) {
        const QString got = parallelShelfIndexLookup(
            QDir(dir).filePath(QStringLiteral("parallel-shelf-holds.json")), cid);
        if (!got.isEmpty() && parallelShelfAllowDiskRead(got)) {
            const QString resolved = parallelShelfResolvePath(got);
            if (!resolved.isEmpty()) {
                QMutexLocker lock(&parallelShelfHoldLock());
                parallelShelfHoldPaths().insert(cid, resolved);
                return resolved;
            }
        }
    }
    if (!fallback.isEmpty() && parallelShelfAllowDiskRead(fallback)
            && parallelShelfFileSize(fallback) > 0)
        return parallelShelfResolvePath(fallback);
    return QString();
}

// Choose-file path keyed by CID. Empty path forgets (tests). Downloads is
// allowed: that is the path Share just used.
inline bool parallelShelfRememberSource(const QString &rawCid, const QString &rawPath)
{
    const QString cid = rawCid.trimmed();
    if (cid.isEmpty())
        return false;
    if (rawPath.trimmed().isEmpty()) {
        QMutexLocker lock(&parallelShelfHoldLock());
        parallelShelfSourcePaths().remove(cid);
        parallelShelfWriteIndex(parallelShelfWorkIndex(QStringLiteral("parallel-shelf-sources.json")),
                                parallelShelfSourcePaths());
        return true;
    }
    if (!parallelShelfAllowDiskRead(rawPath))
        return false;
    const QString resolved = parallelShelfResolvePath(rawPath);
    if (resolved.isEmpty() || resolved.at(0) != QLatin1Char('/'))
        return false;
    {
        QMutexLocker lock(&parallelShelfHoldLock());
        parallelShelfSourcePaths().insert(cid, resolved);
        parallelShelfWriteIndex(parallelShelfWorkIndex(QStringLiteral("parallel-shelf-sources.json")),
                                parallelShelfSourcePaths());
    }
    return true;
}

inline QString parallelShelfReadSource(const QString &rawCid)
{
    const QString cid = rawCid.trimmed();
    if (cid.isEmpty())
        return QString();
    {
        QMutexLocker lock(&parallelShelfHoldLock());
        const QString got = parallelShelfPath(parallelShelfSourcePaths().value(cid));
        if (!got.isEmpty() && parallelShelfAllowDiskRead(got)) {
            const QString resolved = parallelShelfResolvePath(got);
            if (!resolved.isEmpty())
                return resolved;
        }
    }
    const QString fromWork = parallelShelfIndexLookup(
        parallelShelfWorkIndex(QStringLiteral("parallel-shelf-sources.json")), cid);
    if (!fromWork.isEmpty() && parallelShelfAllowDiskRead(fromWork)) {
        const QString resolved = parallelShelfResolvePath(fromWork);
        if (!resolved.isEmpty()) {
            QMutexLocker lock(&parallelShelfHoldLock());
            parallelShelfSourcePaths().insert(cid, resolved);
            return resolved;
        }
    }
    return QString();
}

inline bool parallelShelfHasPngMagic(const QString &resolved)
{
    if (resolved.isEmpty() || !parallelShelfAllowDiskRead(resolved))
        return false;
    if (parallelShelfFileSize(resolved) < 32)
        return false;
    QFile f(resolved);
    if (!f.open(QIODevice::ReadOnly))
        return false;
    return f.read(8).startsWith("\x89PNG");
}

// Atomic non-overwriting 64 KiB copy (O_CREAT|O_EXCL via QIODevice::NewOnly).
// Used for ~/Downloads/Parallel Shelf/ and rendered page-*.png in the view dir.
inline bool parallelShelfCopyNewFile(const QString &resolvedSrc, const QString &resolvedDest)
{
    if (resolvedSrc.isEmpty() || resolvedDest.isEmpty()
            || resolvedSrc.at(0) != QLatin1Char('/')
            || resolvedDest.at(0) != QLatin1Char('/')
            || resolvedSrc == resolvedDest)
        return false;
    if (parallelShelfPathExistsOrSymlink(resolvedDest))
        return false;
    QFile in(resolvedSrc);
    if (!in.open(QIODevice::ReadOnly))
        return false;
    QFile out(resolvedDest);
    if (!out.open(QIODevice::WriteOnly | QIODevice::NewOnly)) {
        in.close();
        return false;
    }
    char buf[65536];
    qint64 total = 0;
    for (;;) {
        const qint64 n = in.read(buf, sizeof(buf));
        if (n < 0) {
            in.close();
            out.close();
            QFile::remove(resolvedDest);
            return false;
        }
        if (n == 0)
            break;
        if (out.write(buf, n) != n) {
            in.close();
            out.close();
            QFile::remove(resolvedDest);
            return false;
        }
        total += n;
    }
    in.close();
    out.close();
    if (total <= 0) {
        QFile::remove(resolvedDest);
        return false;
    }
    return true;
}

// 64 KiB QFile copy. Open/Download use this so the PDF does not ride QML IPC.
inline bool parallelShelfCopyFile(const QString &rawSrc, const QString &rawDest)
{
    if (!parallelShelfAllowDiskRead(rawSrc))
        return false;
    const QString src = parallelShelfResolvePath(rawSrc);
    const QString dest = parallelShelfResolvePath(rawDest);
    if (src.isEmpty() || dest.isEmpty() || src.at(0) != QLatin1Char('/')
            || dest.at(0) != QLatin1Char('/'))
        return false;

    if (parallelShelfAllowDownloadWrite(rawDest)) {
        const QString parentDir = QFileInfo(dest).absolutePath();
        if (!parallelShelfAllowMkdir(parentDir))
            return false;
        QDir().mkpath(parentDir);
        return parallelShelfCopyNewFile(src, dest);
    }

    if (parallelShelfAllowViewPngWrite(rawDest)) {
        if (!parallelShelfIsInsideAppFolder(src) || !parallelShelfHasPngMagic(src))
            return false;
        return parallelShelfCopyNewFile(src, dest);
    }

    if (!parallelShelfAllowDiskWrite(rawDest))
        return false;
    if (src == dest)
        return parallelShelfFileSize(src) > 0 || QFile(src).open(QIODevice::ReadOnly);
    const QString parentDir = QFileInfo(dest).absolutePath();
    if (!parallelShelfAllowMkdir(parentDir))
        return false;
    QDir().mkpath(parentDir);
    if (QFile::exists(dest) && dest != src)
        QFile::remove(dest);
    QFile in(src);
    if (!in.open(QIODevice::ReadOnly))
        return false;
    QFile out(dest);
    if (!out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        in.close();
        return false;
    }
    char buf[65536];
    qint64 total = 0;
    for (;;) {
        const qint64 n = in.read(buf, sizeof(buf));
        if (n < 0) {
            in.close();
            out.close();
            QFile::remove(dest);
            return false;
        }
        if (n == 0)
            break;
        if (out.write(buf, n) != n) {
            in.close();
            out.close();
            QFile::remove(dest);
            return false;
        }
        total += n;
    }
    in.close();
    out.close();
    if (total <= 0) {
        QFile::remove(dest);
        return false;
    }
    return true;
}

// Share: core reads the Choose file for uploadChunk and keeps those
// bytes in a pending buffer. QML never has to hold them.
inline QString parallelShelfHoldRead(const QString &raw, qint64 offset, qint64 size,
                                     const QString &key)
{
    if (offset < 0 || size <= 0 || !parallelShelfBoundsOk(offset, size))
        return QString();
    if (!parallelShelfAllowRead(raw))
        return QString();
    const QString piece = parallelShelfReadPiece(raw, offset, size);
    const QString k = key.trimmed();
    if (k.isEmpty() || piece.isEmpty())
        return piece;
    const QByteArray bytes = parallelShelfToBytes(piece);
    if (!parallelShelfBoundsOk(offset, static_cast<qint64>(bytes.size())))
        return QString();
    QMutexLocker lock(&parallelShelfHoldLock());
    QByteArray &held = parallelShelfPending()[k];
    if (offset == 0 || held.isEmpty())
        held = bytes;
    else if (offset == held.size())
        held += bytes;
    else {
        const qsizetype need = static_cast<qsizetype>(offset + static_cast<qint64>(bytes.size()));
        if (held.size() < need)
            held.resize(need);
        if (!bytes.isEmpty())
            memcpy(held.data() + static_cast<qsizetype>(offset), bytes.constData(), size_t(bytes.size()));
    }
    return piece;
}

// After uploadFinalize, bind the pending Share bytes to the CID hold
// file inside this core process. Open reads that file; not lastShare.
inline QString parallelShelfKeepHold(const QString &key, const QString &rawCid)
{
    const QString k = key.trimmed();
    const QString cid = rawCid.trimmed();
    if (k.isEmpty() || cid.isEmpty())
        return QString();
    const QString path = parallelShelfHoldFile(cid);
    if (path.isEmpty() || path.at(0) != QLatin1Char('/') || parallelShelfIsGlobalTmp(path)
            || !parallelShelfAllowDiskWrite(path))
        return QString();
    const QString resolved = parallelShelfResolvePath(path);
    if (resolved.isEmpty() || !parallelShelfAllowDiskWrite(resolved))
        return QString();
    QByteArray bytes;
    {
        QMutexLocker lock(&parallelShelfHoldLock());
        bytes = parallelShelfPending().take(k);
        if (bytes.isEmpty())
            return QString();
    }
    const QString parentDir = QFileInfo(resolved).absolutePath();
    if (!parallelShelfAllowMkdir(parentDir))
        return QString();
    QDir().mkpath(parentDir);
    QFile file(resolved);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return QString();
    if (file.write(bytes) != bytes.size())
        return QString();
    file.close();
    if (!parallelShelfWriteHold(cid, resolved))
        return QString();
    return resolved;
}

// Muster sealFile: 64 KiB read of src into the work dir, then uploadUrl that
// dest. Never write dest under ~/Downloads or global /tmp: Storage cannot
// QFile-open those.
inline QString parallelShelfStageShare(const QString &raw)
{
    if (!parallelShelfAllowDiskRead(raw))
        return QString();
    const QString src = parallelShelfResolvePath(raw);
    if (src.isEmpty() || src.at(0) != QLatin1Char('/'))
        return QString();
    QString dir = parallelShelfWorkDir();
    if (dir.isEmpty() || dir.at(0) != QLatin1Char('/') || parallelShelfIsGlobalTmp(dir)
            || dir.contains(QLatin1String("/Downloads/")) || !parallelShelfAllowMkdir(dir))
        dir = parallelShelfCacheDir();
    if (dir.isEmpty() || dir.at(0) != QLatin1Char('/') || parallelShelfIsGlobalTmp(dir)
            || dir.contains(QLatin1String("/Downloads/")) || !parallelShelfAllowMkdir(dir))
        return QString();
    QString name = QFileInfo(src).fileName();
    name.replace(QLatin1Char('/'), QLatin1Char('_'));
    if (name.isEmpty())
        name = QStringLiteral("file.bin");
    const QString rawDest = QDir(dir).filePath(
        QStringLiteral("parallel-shelf-stage-%1-%2")
            .arg(QString::number(QDateTime::currentMSecsSinceEpoch()), name));
    if (rawDest.contains(QLatin1String("/Downloads/")) || parallelShelfIsGlobalTmp(rawDest)
            || !parallelShelfAllowDiskWrite(rawDest))
        return QString();
    const QString dest = parallelShelfResolvePath(rawDest);
    if (dest.isEmpty() || !parallelShelfAllowDiskWrite(dest))
        return QString();
    QDir().mkpath(QFileInfo(dest).absolutePath());
    if (QFile::exists(dest))
        QFile::remove(dest);
    QFile in(src);
    if (!in.open(QIODevice::ReadOnly))
        return QString();
    QFile out(dest);
    if (!out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        in.close();
        return QString();
    }
    // Muster SealChunkBytes = 65536.
    char buf[65536];
    qint64 total = 0;
    for (;;) {
        const qint64 n = in.read(buf, sizeof(buf));
        if (n < 0) {
            in.close();
            out.close();
            QFile::remove(dest);
            return QString();
        }
        if (n == 0)
            break;
        if (out.write(buf, n) != n) {
            in.close();
            out.close();
            QFile::remove(dest);
            return QString();
        }
        total += n;
    }
    in.close();
    out.close();
    if (total <= 0) {
        QFile::remove(dest);
        return QString();
    }
    return dest;
}

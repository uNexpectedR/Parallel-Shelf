#pragma once

#include "path_guard.h"

#include <QByteArray>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QJsonArray>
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

// Must be called with parallelShelfHoldLock() held.
inline bool parallelShelfRemoveFromIndexLocked(const QString &indexPath,
                                               const QString &cid,
                                               QString *previousPathOut = nullptr)
{
    if (previousPathOut)
        previousPathOut->clear();
    if (indexPath.isEmpty() || cid.isEmpty() || !parallelShelfAllowDiskWrite(indexPath))
        return false;
    const QString resolved = parallelShelfResolvePath(indexPath);
    if (resolved.isEmpty())
        return false;
    QFile existing(resolved);
    if (!existing.open(QIODevice::ReadOnly))
        return false;
    QJsonObject map = QJsonDocument::fromJson(existing.readAll()).object();
    existing.close();
    if (!map.contains(cid))
        return false;
    if (previousPathOut)
        *previousPathOut = parallelShelfPath(map.value(cid).toString());
    map.remove(cid);
    parallelShelfWriteJsonAtomic(resolved, QJsonDocument(map).toJson(QJsonDocument::Compact));
    return true;
}

// Deletes this CID's hold file, staged share copy and source record, strictly
// refusing to delete any path outside the app folder or inside the install dir.
inline QJsonObject parallelShelfForgetHold(const QString &rawCid)
{
    const QString cid = rawCid.trimmed();
    if (cid.isEmpty())
        return QJsonObject();

    QStringList holdCandidates;
    QStringList sourceCandidates;
    bool removedHoldRecord = false;
    bool removedSourceRecord = false;

    auto addUnique = [](QStringList *list, const QString &p) {
        const QString trimmed = p.trimmed();
        if (!trimmed.isEmpty() && !list->contains(trimmed))
            list->append(trimmed);
    };

    {
        QMutexLocker lock(&parallelShelfHoldLock());
        if (parallelShelfHoldPaths().contains(cid)) {
            addUnique(&holdCandidates, parallelShelfHoldPaths().take(cid));
            removedHoldRecord = true;
        }
        if (parallelShelfSourcePaths().contains(cid)) {
            addUnique(&sourceCandidates, parallelShelfSourcePaths().take(cid));
            removedSourceRecord = true;
        }
        parallelShelfHold().remove(QStringLiteral("memory:") + cid);

        const QString workHoldsIdx = parallelShelfWorkIndex(QStringLiteral("parallel-shelf-holds.json"));
        QString prevHold;
        if (parallelShelfRemoveFromIndexLocked(workHoldsIdx, cid, &prevHold)) {
            removedHoldRecord = true;
            addUnique(&holdCandidates, prevHold);
        }

        const QString defHold = parallelShelfHoldFile(cid);
        addUnique(&holdCandidates, defHold);

        const QString resolvedWorkHolds = workHoldsIdx.isEmpty()
            ? QString() : parallelShelfResolvePath(workHoldsIdx);
        QStringList checkedIndices;
        if (!resolvedWorkHolds.isEmpty())
            checkedIndices << resolvedWorkHolds;

        const QStringList initialHolds = holdCandidates;
        for (const QString &hc : initialHolds) {
            const QString idx = parallelShelfHoldsIndex(hc);
            if (idx.isEmpty() || !parallelShelfAllowDiskWrite(idx))
                continue;
            const QString resolvedIdx = parallelShelfResolvePath(idx);
            if (resolvedIdx.isEmpty() || checkedIndices.contains(resolvedIdx))
                continue;
            checkedIndices << resolvedIdx;
            QString prevOther;
            if (parallelShelfRemoveFromIndexLocked(resolvedIdx, cid, &prevOther)) {
                removedHoldRecord = true;
                addUnique(&holdCandidates, prevOther);
            }
        }

        const QString workSourcesIdx = parallelShelfWorkIndex(QStringLiteral("parallel-shelf-sources.json"));
        QString prevSrc;
        if (parallelShelfRemoveFromIndexLocked(workSourcesIdx, cid, &prevSrc)) {
            removedSourceRecord = true;
            addUnique(&sourceCandidates, prevSrc);
        }
    }

    QStringList removedFiles;
    QStringList skippedPaths;

    auto tryRemove = [&](const QString &candidate, bool recordSkip) {
        const QString resolved = parallelShelfResolvePath(candidate);
        if (resolved.isEmpty())
            return;
        if (!parallelShelfAllowDiskWrite(resolved)) {
            if (recordSkip && !skippedPaths.contains(resolved))
                skippedPaths.append(resolved);
            return;
        }
        const QFileInfo fi(resolved);
        if (!fi.exists() || fi.isDir())
            return;
        if (QFile::remove(resolved)) {
            if (!removedFiles.contains(resolved))
                removedFiles.append(resolved);
        }
    };

    for (const QString &p : holdCandidates) {
        tryRemove(p, true);
        tryRemove(p + QStringLiteral(".cid"), false);
    }
    for (const QString &p : sourceCandidates) {
        tryRemove(p, true);
        tryRemove(p + QStringLiteral(".cid"), false);
    }

    QJsonObject out;
    out.insert(QStringLiteral("cid"), cid);
    QJsonArray removedArr;
    for (const QString &r : removedFiles)
        removedArr.append(r);
    out.insert(QStringLiteral("removedFiles"), removedArr);
    out.insert(QStringLiteral("removedHoldRecord"), removedHoldRecord);
    out.insert(QStringLiteral("removedSourceRecord"), removedSourceRecord);
    QJsonArray skippedArr;
    for (const QString &s : skippedPaths)
        skippedArr.append(s);
    out.insert(QStringLiteral("skippedPaths"), skippedArr);
    return out;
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

inline quint32 parallelShelfCrc32(quint32 crc, const char *data, qint64 len)
{
    static quint32 table[256];
    static bool ready = false;
    if (!ready) {
        for (quint32 i = 0; i < 256; ++i) {
            quint32 c = i;
            for (int k = 0; k < 8; ++k)
                c = (c & 1) ? (0xEDB88320u ^ (c >> 1)) : (c >> 1);
            table[i] = c;
        }
        ready = true;
    }
    crc = ~crc;
    for (qint64 i = 0; i < len; ++i)
        crc = table[(crc ^ quint8(data[i])) & 0xFFu] ^ (crc >> 8);
    return ~crc;
}

inline void parallelShelfPutLe16(QByteArray *b, quint32 v)
{
    b->append(char(v & 0xFF));
    b->append(char((v >> 8) & 0xFF));
}

inline void parallelShelfPutLe32(QByteArray *b, quint32 v)
{
    parallelShelfPutLe16(b, v & 0xFFFF);
    parallelShelfPutLe16(b, (v >> 16) & 0xFFFF);
}

// Limits match the EPUB reader (epub.h), so a packed book always opens.
constexpr int kParallelShelfPackMaxEntries = 2000;
constexpr qint64 kParallelShelfPackMaxEntryBytes = 16ll * 1024 * 1024;
constexpr qint64 kParallelShelfPackMaxTotalBytes = 64ll * 1024 * 1024;

// Packs an Apple Books EPUB folder (parallelShelfIsEpubFolder) into a normal
// .epub (stored ZIP, mimetype first) at dest. Skips symlinks, dot files and
// Apple's iTunesMetadata*.plist. Returns false and removes dest on any error.
inline bool parallelShelfPackEpubFolder(const QString &srcDir, const QString &dest)
{
    if (!parallelShelfIsEpubFolder(srcDir))
        return false;
    const QDir root(srcDir);
    QStringList rels;
    QDirIterator it(srcDir, QDir::Files | QDir::Hidden | QDir::NoDotAndDotDot | QDir::System,
                    QDirIterator::Subdirectories);
    while (it.hasNext()) {
        const QString full = it.next();
        const QFileInfo fi(full);
        const QString rel = root.relativeFilePath(full);
        if (rel.isEmpty() || rel.startsWith(QLatin1String("..")) || rel.contains(QChar(0)))
            return false;
        bool skip = fi.isSymLink() || !parallelShelfIsRegularFile(full);
        const QStringList parts = rel.split(QLatin1Char('/'));
        for (const QString &part : parts) {
            if (part.startsWith(QLatin1Char('.')))
                skip = true;
        }
        if (parts.size() == 1 && parts.first().startsWith(QLatin1String("iTunesMetadata"))
                && parts.first().endsWith(QLatin1String(".plist")))
            skip = true;
        if (skip || rel == QLatin1String("mimetype"))
            continue;
        rels << rel;
        if (rels.size() >= kParallelShelfPackMaxEntries)
            return false;
    }
    rels.sort();
    rels.prepend(QStringLiteral("mimetype"));

    QFile out(dest);
    if (!out.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return false;
    QByteArray central;
    qint64 total = 0;
    quint32 offset = 0;
    bool ok = true;
    for (const QString &rel : rels) {
        QFile in(root.filePath(rel));
        if (!in.open(QIODevice::ReadOnly) || in.size() > kParallelShelfPackMaxEntryBytes) {
            ok = false;
            break;
        }
        const QByteArray data = in.readAll();
        in.close();
        total += data.size();
        if (total > kParallelShelfPackMaxTotalBytes) {
            ok = false;
            break;
        }
        const QByteArray name = rel.toUtf8();
        const quint32 crc = parallelShelfCrc32(0, data.constData(), data.size());
        const quint32 flags = 0x0800; // names are UTF-8
        QByteArray local;
        parallelShelfPutLe32(&local, 0x04034b50);
        parallelShelfPutLe16(&local, 10);
        parallelShelfPutLe16(&local, flags);
        parallelShelfPutLe16(&local, 0); // stored
        parallelShelfPutLe16(&local, 0);
        parallelShelfPutLe16(&local, 0x21); // 1980-01-01
        parallelShelfPutLe32(&local, crc);
        parallelShelfPutLe32(&local, quint32(data.size()));
        parallelShelfPutLe32(&local, quint32(data.size()));
        parallelShelfPutLe16(&local, quint32(name.size()));
        parallelShelfPutLe16(&local, 0);
        local.append(name);
        if (out.write(local) != local.size() || out.write(data) != data.size()) {
            ok = false;
            break;
        }
        parallelShelfPutLe32(&central, 0x02014b50);
        parallelShelfPutLe16(&central, 20);
        parallelShelfPutLe16(&central, 10);
        parallelShelfPutLe16(&central, flags);
        parallelShelfPutLe16(&central, 0);
        parallelShelfPutLe16(&central, 0);
        parallelShelfPutLe16(&central, 0x21);
        parallelShelfPutLe32(&central, crc);
        parallelShelfPutLe32(&central, quint32(data.size()));
        parallelShelfPutLe32(&central, quint32(data.size()));
        parallelShelfPutLe16(&central, quint32(name.size()));
        parallelShelfPutLe16(&central, 0);
        parallelShelfPutLe16(&central, 0);
        parallelShelfPutLe16(&central, 0);
        parallelShelfPutLe16(&central, 0);
        parallelShelfPutLe32(&central, 0);
        parallelShelfPutLe32(&central, offset);
        central.append(name);
        offset += quint32(local.size() + data.size());
    }
    if (ok) {
        QByteArray end;
        parallelShelfPutLe32(&end, 0x06054b50);
        parallelShelfPutLe16(&end, 0);
        parallelShelfPutLe16(&end, 0);
        parallelShelfPutLe16(&end, quint32(rels.size()));
        parallelShelfPutLe16(&end, quint32(rels.size()));
        parallelShelfPutLe32(&end, quint32(central.size()));
        parallelShelfPutLe32(&end, offset);
        parallelShelfPutLe16(&end, 0);
        ok = out.write(central) == central.size() && out.write(end) == end.size();
    }
    out.close();
    if (!ok)
        QFile::remove(dest);
    return ok;
}

// Muster sealFile: 64 KiB read of src into the work dir, then uploadUrl that
// dest. Never write dest under ~/Downloads or global /tmp: Storage cannot
// QFile-open those.
inline QString parallelShelfStageShare(const QString &raw)
{
    const bool epubFolder = !parallelShelfAllowDiskRead(raw) && parallelShelfAllowEpubFolderRead(raw);
    if (!epubFolder && !parallelShelfAllowDiskRead(raw))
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
    if (epubFolder)
        return parallelShelfPackEpubFolder(src, dest) ? dest : QString();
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

inline bool parallelShelfIsSha256Hex(const QString &s)
{
    if (s.size() != 64)
        return false;
    for (int i = 0; i < 64; ++i) {
        const QChar c = s.at(i);
        const bool ok = (c >= QLatin1Char('0') && c <= QLatin1Char('9'))
            || (c >= QLatin1Char('a') && c <= QLatin1Char('f'))
            || (c >= QLatin1Char('A') && c <= QLatin1Char('F'));
        if (!ok)
            return false;
    }
    return true;
}

// Allocates a clean staging path `<workDir>/parallel-shelf-stage-<ms>-<seq>/<name>`
// with a validated shareable filename. Used for LEZ / LNS fetches so fileMeta and
// Share see the real filename while bytes stay strictly inside the app folder.
inline QString parallelShelfStageDest(const QString &rawFilename)
{
    if (rawFilename.contains(QChar(0)))
        return QString();
    QString name = rawFilename.trimmed();
    name.replace(QLatin1Char('\\'), QLatin1Char('/'));
    const int slash = name.lastIndexOf(QLatin1Char('/'));
    if (slash >= 0)
        name = name.mid(slash + 1);
    QString cleaned;
    cleaned.reserve(name.size());
    for (int i = 0; i < name.size() && cleaned.size() < 180; ++i) {
        const QChar c = name.at(i);
        if (c.unicode() < 32)
            continue;
        if (c == QLatin1Char('/') || c == QLatin1Char('\\') || c == QLatin1Char(':')
                || c == QLatin1Char('*') || c == QLatin1Char('?') || c == QLatin1Char('"')
                || c == QLatin1Char('<') || c == QLatin1Char('>') || c == QLatin1Char('|'))
            cleaned.append(QLatin1Char('_'));
        else
            cleaned.append(c);
    }
    while (cleaned.startsWith(QLatin1Char('.')))
        cleaned.remove(0, 1);
    cleaned = cleaned.trimmed();
    if (cleaned.isEmpty() || cleaned == QLatin1String(".") || cleaned == QLatin1String("..")
            || !parallelShelfIsShareableExt(cleaned))
        return QString();

    QString dir = parallelShelfWorkDir();
    if (dir.isEmpty() || dir.at(0) != QLatin1Char('/') || parallelShelfIsGlobalTmp(dir)
            || dir.contains(QLatin1String("/Downloads/")) || !parallelShelfAllowMkdir(dir))
        dir = parallelShelfCacheDir();
    if (dir.isEmpty() || dir.at(0) != QLatin1Char('/') || parallelShelfIsGlobalTmp(dir)
            || dir.contains(QLatin1String("/Downloads/")) || !parallelShelfAllowMkdir(dir))
        return QString();

    static std::atomic<quint64> stageSeq{0};
    const QString subDir = QDir(dir).filePath(
        QStringLiteral("parallel-shelf-stage-%1-%2")
            .arg(QString::number(QDateTime::currentMSecsSinceEpoch()),
                 QString::number(++stageSeq)));
    if (!parallelShelfAllowMkdir(subDir))
        return QString();
    QDir().mkpath(subDir);

    const QString rawDest = QDir(subDir).filePath(cleaned);
    if (rawDest.contains(QLatin1String("/Downloads/")) || parallelShelfIsGlobalTmp(rawDest)
            || !parallelShelfAllowDiskWrite(rawDest))
        return QString();
    const QString dest = parallelShelfResolvePath(rawDest);
    if (dest.isEmpty() || !parallelShelfAllowDiskWrite(dest))
        return QString();
    return dest;
}

// Decodes a base64 chunk and writes raw binary bytes at `offset` inside an
// app-folder file (path-guarded). Avoids QML IPC NUL-byte truncation for PDFs/EPUBs.
inline bool parallelShelfWriteBase64Piece(const QString &raw, qint64 offset,
                                          const QString &b64Piece, qint64 *newEndOut = nullptr)
{
    if (offset < 0 || raw.contains(QChar(0)) || b64Piece.contains(QChar(0)))
        return false;
    if (!parallelShelfAllowDiskWrite(raw))
        return false;
    const QString resolved = parallelShelfResolvePath(raw);
    if (resolved.isEmpty() || !parallelShelfAllowDiskWrite(resolved))
        return false;
    const QString parentDir = QFileInfo(resolved).absolutePath();
    if (!parallelShelfAllowMkdir(parentDir))
        return false;
    QDir().mkpath(parentDir);

    const QByteArray rawB64 = b64Piece.toLatin1().trimmed();
    if (rawB64.isEmpty()) {
        if (newEndOut)
            *newEndOut = offset;
        return true;
    }
    const QByteArray bytes = QByteArray::fromBase64(rawB64);
    if (bytes.isEmpty())
        return false;
    if (!parallelShelfBoundsOk(offset, static_cast<qint64>(bytes.size())))
        return false;

    QFile file(resolved);
    if (offset == 0) {
        if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate))
            return false;
        if (file.write(bytes) != bytes.size())
            return false;
    } else {
        if (!file.open(QIODevice::ReadWrite))
            return false;
        if (!file.seek(offset))
            return false;
        if (file.write(bytes) != bytes.size())
            return false;
    }
    if (newEndOut)
        *newEndOut = offset + static_cast<qint64>(bytes.size());
    return true;
}

inline QString parallelShelfSha256File(const QString &raw)
{
    if (!parallelShelfAllowDiskRead(raw))
        return QString();
    const QString resolved = parallelShelfResolvePath(raw);
    if (resolved.isEmpty() || !parallelShelfIsRegularFile(resolved))
        return QString();
    QFile file(resolved);
    if (!file.open(QIODevice::ReadOnly))
        return QString();
    QCryptographicHash hash(QCryptographicHash::Sha256);
    for (;;) {
        const QByteArray chunk = file.read(65536);
        if (chunk.isEmpty())
            break;
        hash.addData(chunk);
    }
    if (file.error() != QFileDevice::NoError)
        return QString();
    return QString::fromLatin1(hash.result().toHex());
}

// Verifies an app-folder file against expectedSha256 and moves it to dest
// (also strictly inside the app folder). Deletes src on any mismatch or error.
inline QString parallelShelfCommitVerifiedFile(const QString &rawSrc,
                                               const QString &rawDest,
                                               const QString &expectedSha256,
                                               QString *errorOut = nullptr)
{
    if (!parallelShelfAllowDiskRead(rawSrc) || !parallelShelfAllowDiskWrite(rawSrc)) {
        if (errorOut)
            *errorOut = QStringLiteral("That file is outside Parallel Shelf's folders.");
        return QString();
    }
    const QString src = parallelShelfResolvePath(rawSrc);
    if (src.isEmpty() || !parallelShelfAllowDiskWrite(src)) {
        if (errorOut)
            *errorOut = QStringLiteral("That file is outside Parallel Shelf's folders.");
        return QString();
    }
    if (!parallelShelfAllowDiskWrite(rawDest)) {
        QFile::remove(src);
        if (errorOut)
            *errorOut = QStringLiteral("That file is outside Parallel Shelf's folders.");
        return QString();
    }
    const QString dest = parallelShelfResolvePath(rawDest);
    if (dest.isEmpty() || !parallelShelfAllowDiskWrite(dest)) {
        QFile::remove(src);
        if (errorOut)
            *errorOut = QStringLiteral("That file is outside Parallel Shelf's folders.");
        return QString();
    }

    const QString want = expectedSha256.trimmed().toLower();
    if (!parallelShelfIsSha256Hex(want)) {
        QFile::remove(src);
        if (errorOut)
            *errorOut = QStringLiteral("Invalid SHA-256 checksum.");
        return QString();
    }
    const QString actual = parallelShelfSha256File(src);
    if (actual.isEmpty() || actual != want) {
        QFile::remove(src);
        if (errorOut)
            *errorOut = QStringLiteral("This file failed its SHA-256 check.");
        return QString();
    }
    if (src == dest)
        return dest;

    const QString parentDir = QFileInfo(dest).absolutePath();
    if (!parallelShelfAllowMkdir(parentDir)) {
        QFile::remove(src);
        if (errorOut)
            *errorOut = QStringLiteral("Could not write the file.");
        return QString();
    }
    QDir().mkpath(parentDir);
    if (QFile::exists(dest))
        QFile::remove(dest);
    if (!QFile::rename(src, dest)) {
        if (!parallelShelfCopyFile(src, dest)) {
            QFile::remove(src);
            if (errorOut)
                *errorOut = QStringLiteral("Could not write the file.");
            return QString();
        }
        QFile::remove(src);
    }
    return dest;
}

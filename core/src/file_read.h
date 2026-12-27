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
#include <filesystem>
#include <system_error>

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

// RAM the core holds, in three kinds:
// - mirrors: memory:<cid>, a whole book kept for opening it again. Never
//   refused; kept under kParallelShelfMirrorBudgetBytes in all, the least
//   recently used dropped first (it is still on disk or in Storage).
// - partial downloads: memory:partial:<cid>, filled while a download has
//   no disk path yet.
// - pending Share keys (holdRead), until keepHold binds them.
// Partial downloads and pending Share keys together are in flight: at most
// kParallelShelfMaxInFlightKeys at once. No one buffer may pass 300 MB.
inline constexpr qint64 kParallelShelfMaxHeldBytes = qint64(300) * 1024 * 1024;
inline constexpr qint64 kParallelShelfMirrorBudgetBytes = qint64(600) * 1024 * 1024;
inline constexpr int kParallelShelfMaxInFlightKeys = 4;

inline QString parallelShelfHeldTooBig()
{
    return QStringLiteral("This file is larger than Parallel Shelf can hold in memory (300 MB).");
}

inline QString parallelShelfHeldTooMany()
{
    return QStringLiteral("Too many downloads or shares are in memory at once. Wait for one to finish.");
}

inline bool parallelShelfIsPartialKey(const QString &key)
{
    return key.startsWith(QLatin1String("memory:partial:"));
}

// Caller holds parallelShelfHoldLock() for everything below that ends in Locked.
inline QHash<QString, quint64> &parallelShelfHeldUsedLocked()
{
    static QHash<QString, quint64> used;
    return used;
}

inline void parallelShelfTouchHeldLocked(const QString &key)
{
    static quint64 tick = 0;
    parallelShelfHeldUsedLocked()[key] = ++tick;
}

// What the core refused or dropped, for the Dashboard log (takeHeldNotes).
inline QStringList &parallelShelfHeldNotesLocked()
{
    static QStringList notes;
    return notes;
}

inline void parallelShelfNoteHeldLocked(const QString &line)
{
    QStringList &notes = parallelShelfHeldNotesLocked();
    notes.append(line);
    while (notes.size() > 50)
        notes.removeFirst();
}

inline QString parallelShelfHeldName(const QString &key)
{
    QString k = key;
    if (k.startsWith(QLatin1String("memory:partial:")))
        k = k.mid(15);
    else if (k.startsWith(QLatin1String("memory:")))
        k = k.mid(7);
    return k.left(16) + (k.size() > 16 ? QStringLiteral("…") : QString());
}

inline QString parallelShelfMb(qint64 bytes)
{
    return QString::number(double(bytes) / (1024.0 * 1024.0), 'f', 1) + QStringLiteral(" MB");
}

inline void parallelShelfDropHeldLocked(const QString &key)
{
    parallelShelfHold().remove(key);
    parallelShelfHeldUsedLocked().remove(key);
}

inline int parallelShelfInFlightCountLocked()
{
    int n = int(parallelShelfPending().size());
    for (auto it = parallelShelfHold().constBegin(); it != parallelShelfHold().constEnd(); ++it)
        if (parallelShelfIsPartialKey(it.key()))
            ++n;
    return n;
}

inline qint64 parallelShelfMirrorBytesLocked()
{
    qint64 total = 0;
    for (auto it = parallelShelfHold().constBegin(); it != parallelShelfHold().constEnd(); ++it)
        if (!parallelShelfIsPartialKey(it.key()))
            total += it.value().size();
    return total;
}

// Drop the least recently used mirrors (never `keep`) until mirrors fit
// the budget.
inline void parallelShelfEvictMirrorsLocked(const QString &keep)
{
    qint64 total = parallelShelfMirrorBytesLocked();
    while (total > kParallelShelfMirrorBudgetBytes) {
        QString oldest;
        quint64 oldestTick = 0;
        for (auto it = parallelShelfHold().constBegin(); it != parallelShelfHold().constEnd(); ++it) {
            if (it.key() == keep || parallelShelfIsPartialKey(it.key()))
                continue;
            const quint64 t = parallelShelfHeldUsedLocked().value(it.key(), 0);
            if (oldest.isEmpty() || t < oldestTick) {
                oldest = it.key();
                oldestTick = t;
            }
        }
        if (oldest.isEmpty())
            return;
        const qint64 size = parallelShelfHold().value(oldest).size();
        parallelShelfDropHeldLocked(oldest);
        total -= size;
        parallelShelfNoteHeldLocked(QStringLiteral("Freed the memory copy of %1 (%2) to stay under %3.")
                                        .arg(parallelShelfHeldName(oldest), parallelShelfMb(size),
                                             parallelShelfMb(kParallelShelfMirrorBudgetBytes)));
    }
}

// Copies `bytes` into map[key] at `offset`. Refuses a buffer past 300 MB,
// and a new in-flight key past the in-flight cap. Mirrors are never refused
// for count: older mirrors make room instead.
inline bool parallelShelfPutHeldLocked(QHash<QString, QByteArray> &map, const QString &key,
                                       qint64 offset, const QByteArray &bytes, QString *error)
{
    const bool pendingMap = (&map == &parallelShelfPending());
    const bool inFlight = pendingMap || parallelShelfIsPartialKey(key);
    const qint64 end = offset + static_cast<qint64>(bytes.size());
    if (offset < 0 || end > kParallelShelfMaxHeldBytes) {
        if (error) *error = parallelShelfHeldTooBig();
        parallelShelfNoteHeldLocked(QStringLiteral("Refused to hold %1 in memory: larger than 300 MB.")
                                        .arg(parallelShelfHeldName(key)));
        return false;
    }
    if (inFlight && !map.contains(key) && parallelShelfInFlightCountLocked() >= kParallelShelfMaxInFlightKeys) {
        if (error) *error = parallelShelfHeldTooMany();
        parallelShelfNoteHeldLocked(QStringLiteral("Refused to hold %1 in memory: %2 downloads or shares already are.")
                                        .arg(parallelShelfHeldName(key))
                                        .arg(kParallelShelfMaxInFlightKeys));
        return false;
    }
    QByteArray &held = map[key];
    if (offset == 0) {
        held = bytes;
    } else if (offset == held.size()) {
        held += bytes;
    } else {
        const qsizetype need = static_cast<qsizetype>(end);
        if (held.size() < need)
            held.resize(need);
        if (!bytes.isEmpty())
            memcpy(held.data() + static_cast<qsizetype>(offset), bytes.constData(), size_t(bytes.size()));
    }
    if (!pendingMap) {
        parallelShelfTouchHeldLocked(key);
        if (!inFlight)
            parallelShelfEvictMirrorsLocked(key);
    }
    return true;
}

// Frees what a cancelled or failed transfer left in RAM: the pending Share
// buffer under `key` and the memory:<key> buffer. Returns bytes freed.
inline qint64 parallelShelfDiscardPending(const QString &rawKey)
{
    QString key = rawKey.trimmed();
    if (key.startsWith(QLatin1String("memory:")))
        key = key.mid(7);
    if (key.isEmpty())
        return 0;
    QMutexLocker lock(&parallelShelfHoldLock());
    qint64 freed = 0;
    freed += parallelShelfPending().take(key).size();
    for (const QString &k : {QStringLiteral("memory:") + key, QStringLiteral("memory:partial:") + key}) {
        freed += parallelShelfHold().value(k).size();
        parallelShelfDropHeldLocked(k);
    }
    return freed;
}

inline int parallelShelfHeldCount()
{
    QMutexLocker lock(&parallelShelfHoldLock());
    return int(parallelShelfPending().size() + parallelShelfHold().size());
}

inline qint64 parallelShelfHeldMirrorBytes()
{
    QMutexLocker lock(&parallelShelfHoldLock());
    return parallelShelfMirrorBytesLocked();
}

inline QStringList parallelShelfTakeHeldNotes()
{
    QMutexLocker lock(&parallelShelfHoldLock());
    QStringList out = parallelShelfHeldNotesLocked();
    parallelShelfHeldNotesLocked().clear();
    return out;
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
        parallelShelfTouchHeldLocked(path);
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

// The key that signs your books is for you alone, not for other users of this
// computer. (Older versions let everybody read it.)
inline void parallelShelfKeepKeyPrivate(const QString &resolved)
{
    if (resolved.endsWith(QLatin1String("/publisher.json")))
        QFile::setPermissions(resolved, QFileDevice::ReadOwner | QFileDevice::WriteOwner);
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
        parallelShelfTouchHeldLocked(path);
        return parallelShelfFromBytes(it.value().mid(static_cast<qsizetype>(offset),
                                                     static_cast<qsizetype>(size)));
    }
    const QString resolved = parallelShelfResolvePath(raw);
    if (resolved.isEmpty())
        return QString();
    parallelShelfKeepKeyPrivate(resolved);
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

inline bool parallelShelfWritePiece(const QString &raw, qint64 offset, const QString &piece,
                                    QString *error = nullptr)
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
        if (parallelShelfPutHeldLocked(parallelShelfHold(), path, offset, bytes, error))
            return true;
        parallelShelfDropHeldLocked(path);
        return false;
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
        parallelShelfKeepKeyPrivate(resolved);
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

// Parsed index files, kept until the file changes (size or modification
// time) or this core writes it. A big Parallel Shelf looks up thousands of
// CIDs that are in no index; each used to read and parse the whole file.
struct ParallelShelfIndexCacheEntry {
    qint64 size = -1;
    qint64 mtimeMs = -1;
    QJsonObject map;
};

inline QMutex &parallelShelfIndexCacheLock()
{
    static QMutex lock;
    return lock;
}

inline QHash<QString, ParallelShelfIndexCacheEntry> &parallelShelfIndexCache()
{
    static QHash<QString, ParallelShelfIndexCacheEntry> cache;
    return cache;
}

inline void parallelShelfForgetIndexCache(const QString &resolved)
{
    QMutexLocker lock(&parallelShelfIndexCacheLock());
    parallelShelfIndexCache().remove(resolved);
}

// The index at `resolved` as a JSON object ({} when missing or unreadable).
inline QJsonObject parallelShelfReadIndexCached(const QString &resolved)
{
    const QFileInfo fi(resolved);
    if (!fi.isFile())
        return QJsonObject();
    const qint64 size = fi.size();
    const qint64 mtime = fi.lastModified().toMSecsSinceEpoch();
    {
        QMutexLocker lock(&parallelShelfIndexCacheLock());
        const auto it = parallelShelfIndexCache().constFind(resolved);
        if (it != parallelShelfIndexCache().constEnd() && it->size == size && it->mtimeMs == mtime)
            return it->map;
    }
    QFile index(resolved);
    if (!index.open(QIODevice::ReadOnly))
        return QJsonObject();
    ParallelShelfIndexCacheEntry entry;
    entry.size = size;
    entry.mtimeMs = mtime;
    entry.map = QJsonDocument::fromJson(index.readAll()).object();
    QMutexLocker lock(&parallelShelfIndexCacheLock());
    if (parallelShelfIndexCache().size() > 64)
        parallelShelfIndexCache().clear();
    parallelShelfIndexCache().insert(resolved, entry);
    return entry.map;
}

// Writes `map` to the index at `resolved` unless the file already holds it.
inline bool parallelShelfWriteIndexIfChanged(const QString &resolved, const QJsonObject &map)
{
    if (resolved.isEmpty())
        return false;
    if (QFileInfo(resolved).isFile() && parallelShelfReadIndexCached(resolved) == map)
        return true;
    parallelShelfForgetIndexCache(resolved);
    const bool ok = parallelShelfWriteJsonAtomic(resolved, QJsonDocument(map).toJson(QJsonDocument::Compact));
    parallelShelfForgetIndexCache(resolved);
    return ok;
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
    parallelShelfWriteIndexIfChanged(resolved, obj);
}

inline void parallelShelfLoadIndexInto(const QString &indexPath, QHash<QString, QString> *map)
{
    if (!map || indexPath.isEmpty())
        return;
    const QString resolved = parallelShelfResolvePath(indexPath);
    if (resolved.isEmpty() || !parallelShelfAllowDiskRead(resolved))
        return;
    const QJsonObject obj = parallelShelfReadIndexCached(resolved);
    for (auto it = obj.begin(); it != obj.end(); ++it) {
        const QString key = it.key();
        const QString path = parallelShelfPath(it.value().toString());
        if (key.isEmpty() || path.isEmpty())
            continue;
        if (!map->contains(key))
            map->insert(key, path);
    }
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
    QJsonObject map = parallelShelfReadIndexCached(resolved);
    if (memMap) {
        for (auto it = memMap->constBegin(); it != memMap->constEnd(); ++it)
            map.insert(it.key(), it.value());
    }
    if (!cid.isEmpty() && !path.isEmpty())
        map.insert(cid, path);
    return parallelShelfWriteIndexIfChanged(resolved, map);
}

inline QString parallelShelfIndexLookup(const QString &indexPath, const QString &cid)
{
    if (indexPath.isEmpty() || cid.isEmpty() || !parallelShelfAllowDiskRead(indexPath))
        return QString();
    const QString resolved = parallelShelfResolvePath(indexPath);
    if (resolved.isEmpty())
        return QString();
    return parallelShelfPath(parallelShelfReadIndexCached(resolved).value(cid).toString());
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
    const QString sourcesIdx = parallelShelfWorkIndex(QStringLiteral("parallel-shelf-sources.json"));
    if (rawPath.trimmed().isEmpty()) {
        QMutexLocker lock(&parallelShelfHoldLock());
        parallelShelfLoadIndexInto(sourcesIdx, &parallelShelfSourcePaths());
        parallelShelfSourcePaths().remove(cid);
        parallelShelfWriteIndex(sourcesIdx, parallelShelfSourcePaths());
        return true;
    }
    if (!parallelShelfAllowDiskRead(rawPath))
        return false;
    const QString resolved = parallelShelfResolvePath(rawPath);
    if (resolved.isEmpty() || resolved.at(0) != QLatin1Char('/'))
        return false;
    {
        QMutexLocker lock(&parallelShelfHoldLock());
        parallelShelfLoadIndexInto(sourcesIdx, &parallelShelfSourcePaths());
        if (parallelShelfSourcePaths().value(cid) == resolved)
            return true;                 // known already: no index write
        parallelShelfSourcePaths().insert(cid, resolved);
        parallelShelfWriteIndex(sourcesIdx, parallelShelfSourcePaths());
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
    if (!QFileInfo(resolved).isFile())
        return false;
    QJsonObject map = parallelShelfReadIndexCached(resolved);
    if (!map.contains(cid))
        return false;
    if (previousPathOut)
        *previousPathOut = parallelShelfPath(map.value(cid).toString());
    map.remove(cid);
    parallelShelfWriteIndexIfChanged(resolved, map);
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
        parallelShelfDropHeldLocked(QStringLiteral("memory:") + cid);
        parallelShelfDropHeldLocked(QStringLiteral("memory:partial:") + cid);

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

    auto isKeptDestFile = [](const QString &candidate) {
        const QString name = QFileInfo(candidate).fileName();
        if (name.startsWith(QLatin1String("parallel-shelf-hold-")))
            return false;
        if (name.startsWith(QLatin1String("parallel-shelf-stage-")))
            return false;
        return name.startsWith(QLatin1String("parallel-shelf-")) && name.contains(QLatin1Char('.'));
    };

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
        if (isKeptDestFile(resolved)) {
            if (recordSkip && !skippedPaths.contains(resolved))
                skippedPaths.append(resolved);
            return;
        }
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

// Copies a file 64 KiB at a time. Nothing is left at dest if it fails or if
// src is empty.
inline bool parallelShelfCopyBytes(const QString &src, const QString &dest, QIODevice::OpenMode how)
{
    QFile in(src);
    QFile out(dest);
    if (!in.open(QIODevice::ReadOnly) || !out.open(QIODevice::WriteOnly | how))
        return false;
    char buf[65536];
    qint64 total = 0;
    qint64 n = 0;
    while ((n = in.read(buf, sizeof(buf))) > 0 && out.write(buf, n) == n)
        total += n;
    const bool saved = out.flush();
    out.close();
    // n is 0 only when all of src was read and written.
    if (n == 0 && total > 0 && saved)
        return true;
    QFile::remove(dest);
    return false;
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
    return parallelShelfCopyBytes(resolvedSrc, resolvedDest, QIODevice::NewOnly);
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
    return parallelShelfCopyBytes(src, dest, QIODevice::Truncate);
}

// Share: core reads the Choose file for uploadChunk and keeps those
// bytes in a pending buffer. QML never has to hold them.
inline QString parallelShelfHoldRead(const QString &raw, qint64 offset, qint64 size,
                                     const QString &key, QString *error = nullptr)
{
    if (offset < 0 || size <= 0 || !parallelShelfBoundsOk(offset, size))
        return QString();
    if (!parallelShelfAllowRead(raw))
        return QString();
    const QString k = key.trimmed();
    const QString piece = parallelShelfReadPiece(raw, offset, size);
    if (k.isEmpty() || piece.isEmpty())
        return piece;
    const QByteArray bytes = parallelShelfToBytes(piece);
    if (!parallelShelfBoundsOk(offset, static_cast<qint64>(bytes.size())))
        return QString();
    QMutexLocker lock(&parallelShelfHoldLock());
    if (!parallelShelfPutHeldLocked(parallelShelfPending(), k, offset, bytes, error)) {
        parallelShelfPending().remove(k);
        return QString();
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
// True for a regular file directly inside <dir>/parallel-shelf-stage-*/, i.e. a download the core
// staged itself. <dir> is the core's work (or cache) folder; both sides are compared resolved.
inline bool parallelShelfIsOwnStagedDownload(const QString &resolvedFile, const QString &dir)
{
    if (resolvedFile.isEmpty() || dir.isEmpty() || resolvedFile.at(0) != QLatin1Char('/'))
        return false;
    const QFileInfo fi(resolvedFile);
    if (!fi.exists() || !fi.isFile() || fi.isSymLink())
        return false;
    const QFileInfo stageDir(fi.absolutePath());
    if (!stageDir.fileName().startsWith(QLatin1String("parallel-shelf-stage-")) || stageDir.isSymLink())
        return false;
    const QString parent = QDir::cleanPath(parallelShelfResolvePath(stageDir.absolutePath()));
    const QString want = QDir::cleanPath(parallelShelfResolvePath(dir));
    return !parent.isEmpty() && parent == want;
}

// A book the core fetched itself (parallelShelfFetchDest): it lies in the cache folder under
// the name given there. Never one of the core's own lists, a hold or a staged file.
inline bool parallelShelfIsOwnFetchedBook(const QString &resolvedFile)
{
    const QString dir = parallelShelfCacheDir();
    const QFileInfo fi(resolvedFile);
    if (dir.isEmpty() || parallelShelfIsGlobalTmp(dir) || !fi.isFile() || fi.isSymLink())
        return false;
    static const QRegularExpression name(QStringLiteral(
        "^parallel-shelf-(?!hold-|stage-|cover-)[A-Za-z0-9._-]+\\.(txt|md|pdf|epub|mp3|m4a|ogg)$"));
    return name.match(fi.fileName()).hasMatch()
        && QDir::cleanPath(parallelShelfResolvePath(fi.absolutePath())) == QDir::cleanPath(parallelShelfResolvePath(dir));
}

// Deletes a book the core fetched, once it is not wanted. Refuses anything else.
inline bool parallelShelfDiscardFetched(const QString &raw)
{
    const QString given = parallelShelfPath(raw);
    if (given.isEmpty() || given.at(0) != QLatin1Char('/') || QFileInfo(given).isSymLink())
        return false;
    const QString src = parallelShelfResolvePath(given);
    return parallelShelfIsOwnFetchedBook(src) && parallelShelfAllowDiskWrite(src) && QFile::remove(src);
}

// Deletes a download the core staged itself (and its folder once empty). Refuses anything else.
inline bool parallelShelfDiscardStaged(const QString &raw)
{
    const QString src = parallelShelfResolvePath(raw);
    if (src.isEmpty() || src.at(0) != QLatin1Char('/'))
        return false;
    bool own = false;
    for (const QString &dir : { parallelShelfWorkDir(), parallelShelfCacheDir() }) {
        if (!dir.isEmpty() && dir.at(0) == QLatin1Char('/') && !parallelShelfIsGlobalTmp(dir)
                && parallelShelfIsOwnStagedDownload(src, dir)) {
            own = true;
            break;
        }
    }
    if (!own || !parallelShelfAllowDiskWrite(src))
        return false;
    const QString folder = QFileInfo(src).absolutePath();
    if (!QFile::remove(src))
        return false;
    QDir().rmdir(folder); // only succeeds when empty
    return true;
}

// Core's own folder for files on their way in or out: the work folder, else
// the cache folder. Never the install folder (parallelShelfAllowMkdir),
// ~/Downloads or global /tmp.
inline QString parallelShelfStagingDir()
{
    for (const QString &dir : { parallelShelfWorkDir(), parallelShelfCacheDir() }) {
        if (!dir.isEmpty() && dir.at(0) == QLatin1Char('/') && !parallelShelfIsGlobalTmp(dir)
                && !dir.contains(QLatin1String("/Downloads/")) && parallelShelfAllowMkdir(dir))
            return dir;
    }
    return QString();
}

// Makes `<staging>/parallel-shelf-stage-<ms>-<n>/` and gives the path of
// `name` in it, "" if core may not write there.
inline QString parallelShelfNewStagePath(const QString &name)
{
    const QString dir = parallelShelfStagingDir();
    if (dir.isEmpty())
        return QString();
    static std::atomic<quint64> stageSeq{0};
    const QString subDir = QDir(dir).filePath(
        QStringLiteral("parallel-shelf-stage-%1-%2")
            .arg(QString::number(QDateTime::currentMSecsSinceEpoch()),
                 QString::number(++stageSeq)));
    if (!parallelShelfAllowMkdir(subDir))
        return QString();
    QDir().mkpath(subDir);

    const QString rawDest = QDir(subDir).filePath(name);
    if (rawDest.contains(QLatin1String("/Downloads/")) || parallelShelfIsGlobalTmp(rawDest)
            || parallelShelfIsInsideInstallDir(rawDest) || !parallelShelfAllowDiskWrite(rawDest))
        return QString();
    const QString dest = parallelShelfResolvePath(rawDest);
    if (dest.isEmpty() || dest.at(0) != QLatin1Char('/')
            || parallelShelfIsInsideInstallDir(dest) || !parallelShelfAllowDiskWrite(dest))
        return QString();
    return dest;
}

// The last part of a file name someone else gave, safe to write: no folders,
// control characters, reserved characters or leading dots. May be empty.
inline QString parallelShelfCleanFileName(const QString &rawFilename)
{
    QString name = rawFilename.trimmed();
    name.replace(QLatin1Char('\\'), QLatin1Char('/'));
    name = name.mid(name.lastIndexOf(QLatin1Char('/')) + 1);
    QString cleaned;
    cleaned.reserve(name.size());
    for (int i = 0; i < name.size() && cleaned.size() < 180; ++i) {
        const QChar c = name.at(i);
        if (c.unicode() < 32 || c.category() == QChar::Other_Control)
            continue;
        cleaned.append(QStringLiteral(":*?\"<>|").contains(c) ? QLatin1Char('_') : c);
    }
    // Dots and spaces together, or ". .." would come out as "..".
    int start = 0;
    while (start < cleaned.size() && (cleaned.at(start) == QLatin1Char('.') || cleaned.at(start).isSpace()))
        ++start;
    return cleaned.mid(start).trimmed();
}

inline QString parallelShelfStageShare(const QString &raw)
{
    const bool epubFolder = !parallelShelfAllowDiskRead(raw) && parallelShelfAllowEpubFolderRead(raw);
    if (!epubFolder && !parallelShelfAllowDiskRead(raw))
        return QString();
    const QString src = parallelShelfResolvePath(raw);
    if (src.isEmpty() || src.at(0) != QLatin1Char('/'))
        return QString();
    const QString dir = parallelShelfStagingDir();
    if (dir.isEmpty())
        return QString();
    // A file Parallel Shelf downloaded itself (Add from LEZ, Project Gutenberg, OpenAlex) already sits
    // in <dir>/parallel-shelf-stage-<ms>-<n>/, where nothing else changes it: share it in place
    // instead of keeping a second copy of the same bytes.
    if (!epubFolder && parallelShelfIsOwnStagedDownload(src, dir))
        return src;
    // Storage hands the file's name to everybody who asks for the book, and makes the address from
    // the name too. So it gets a name made from its contents: nothing private in it, and the same
    // file has the same address, whoever shares it.
    QString ext = QFileInfo(src).suffix().toLower();
    if (!parallelShelfIsShareableExt(QStringLiteral("book.") + ext))
        ext = QStringLiteral("bin");
    const QString copy = parallelShelfNewStagePath(QStringLiteral("book.") + ext);
    if (copy.isEmpty())
        return QString();
    QString dest;
    if (epubFolder ? parallelShelfPackEpubFolder(src, copy) : parallelShelfCopyBytes(src, copy, QIODevice::Truncate)) {
        QFile file(copy);
        QCryptographicHash sum(QCryptographicHash::Sha256);
        if (file.open(QIODevice::ReadOnly) && sum.addData(&file))
            dest = QFileInfo(copy).absolutePath() + QLatin1Char('/')
                + QString::fromLatin1(sum.result().toHex().left(16)) + QLatin1Char('.') + ext;
    }
    if (!dest.isEmpty() && QFile::rename(copy, dest))
        return dest;
    parallelShelfDiscardStaged(copy);
    return QString();
}

// The file again under `name`, the name Storage has for it: put in once more, it keeps its address.
// A link, not a second copy, in a folder of its own. "" when the name is not a plain file name.
inline QString parallelShelfStageAs(const QString &raw, const QString &name)
{
    if (name.isEmpty() || name.contains(QLatin1Char('/')) || name.contains(QChar(0))
            || name == QLatin1String(".") || name == QLatin1String("..") || name.toUtf8().size() > 255
            || !parallelShelfAllowDiskRead(raw))
        return QString();
    const QString src = parallelShelfResolvePath(raw);
    const QString dest = parallelShelfNewStagePath(name);
    if (src.isEmpty() || dest.isEmpty())
        return QString();
    std::error_code ec;
    std::filesystem::create_hard_link(QFile::encodeName(src).toStdString(), QFile::encodeName(dest).toStdString(), ec);
    if (!ec || parallelShelfCopyBytes(src, dest, QIODevice::Truncate))
        return dest;
    parallelShelfDiscardStaged(dest);
    return QString();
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
    const QString name = parallelShelfCleanFileName(rawFilename);
    return parallelShelfIsShareableExt(name) ? parallelShelfNewStagePath(name) : QString();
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

#pragma once

#include "file_read.h"

#include <QByteArray>
#include <QDateTime>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonValue>
#include <QMutex>
#include <QMutexLocker>
#include <QString>

#include <algorithm>
#include <cstring>

inline constexpr int kParallelShelfIncomingMax = 20;
inline constexpr int kParallelShelfIncomingTitleMax = 200;
inline constexpr int kParallelShelfLnsNameMax = 64;

inline QMutex &parallelShelfIncomingLock()
{
    static QMutex mutex;
    return mutex;
}

inline bool parallelShelfIsAsciiLowerAlnum(QChar c)
{
    const ushort u = c.unicode();
    return (u >= 'a' && u <= 'z') || (u >= '0' && u <= '9');
}

inline bool parallelShelfIsAsciiAlnum(QChar c)
{
    const ushort u = c.unicode();
    return (u >= 'a' && u <= 'z') || (u >= 'A' && u <= 'Z') || (u >= '0' && u <= '9');
}

inline bool parallelShelfIsBase58Char(QChar c)
{
    const ushort u = c.unicode();
    if (u == 0 || u > 127)
        return false;
    static const char kAlphabet[] =
        "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz";
    return std::strchr(kAlphabet, static_cast<char>(u)) != nullptr;
}

inline bool parallelShelfIsBase32LowerChar(QChar c)
{
    const ushort u = c.unicode();
    return (u >= 'a' && u <= 'z') || (u >= '2' && u <= '7');
}

inline bool parallelShelfBase58Decode(const QString &text, QByteArray *out)
{
    if (!out || text.isEmpty())
        return false;
    static const char kAlphabet[] =
        "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz";
    QByteArray bytes;
    for (int i = 0; i < text.size(); ++i) {
        const ushort u = text.at(i).unicode();
        if (u == 0 || u > 127)
            return false;
        const char *pos = std::strchr(kAlphabet, static_cast<char>(u));
        if (!pos)
            return false;
        int carry = static_cast<int>(pos - kAlphabet);
        for (int j = 0; j < bytes.size(); ++j) {
            carry += static_cast<unsigned char>(bytes.at(j)) * 58;
            bytes[j] = static_cast<char>(carry & 0xff);
            carry >>= 8;
        }
        while (carry > 0) {
            bytes.append(static_cast<char>(carry & 0xff));
            carry >>= 8;
        }
    }
    for (int i = 0; i < text.size() && text.at(i) == QLatin1Char('1'); ++i)
        bytes.append(char(0));
    std::reverse(bytes.begin(), bytes.end());
    *out = bytes;
    return true;
}

// The manifest transaction hash (64 lowercase hex) inside a lez-chunk CID
// (CIDv1, multicodec 0x300c01, sha2-256 multihash, base58btc "z..."), or empty.
inline QString parallelShelfLezChunkHashFromCid(const QString &cid)
{
    if (cid.size() < 2 || cid.size() > 80 || cid.at(0) != QLatin1Char('z')
            || cid.contains(QChar(0)))
        return QString();
    QByteArray raw;
    if (!parallelShelfBase58Decode(cid.mid(1), &raw))
        return QString();
    static const unsigned char kPrefix[7] = {
        0x01, 0x81, 0x98, 0xc0, 0x01, 0x12, 0x20
    };
    if (raw.size() != 7 + 32)
        return QString();
    for (int i = 0; i < 7; ++i) {
        if (static_cast<unsigned char>(raw.at(i)) != kPrefix[i])
            return QString();
    }
    return QString::fromLatin1(raw.mid(7).toHex());
}

inline bool parallelShelfIsValidLnsName(const QString &raw)
{
    if (raw.isEmpty() || raw.size() > kParallelShelfLnsNameMax || raw.contains(QChar(0)))
        return false;
    if (!parallelShelfIsAsciiLowerAlnum(raw.at(0))
            || !parallelShelfIsAsciiLowerAlnum(raw.at(raw.size() - 1)))
        return false;
    for (int i = 0; i < raw.size(); ++i) {
        const QChar c = raw.at(i);
        if (!parallelShelfIsAsciiLowerAlnum(c) && c != QLatin1Char('-'))
            return false;
    }
    return true;
}

inline QString parallelShelfNormalizeLnsName(const QString &raw)
{
    if (raw.contains(QChar(0)))
        return QString();
    QString s = raw.trimmed().toLower();
    if (s.startsWith(QLatin1String("lns://")))
        s = s.mid(6);
    if (s.size() > 4 && s.endsWith(QLatin1String(".lns")))
        s.chop(4);
    return parallelShelfIsValidLnsName(s) ? s : QString();
}

inline bool parallelShelfLooksLikeStorageCid(const QString &raw)
{
    if (raw.contains(QChar(0)))
        return false;
    const QString s = raw.trimmed();
    if (s.isEmpty() || !parallelShelfLezChunkHashFromCid(s).isEmpty())
        return false;
    // ^zDv[A-Za-z0-9]{2,197}$
    if (s.startsWith(QLatin1String("zDv")) && s.size() >= 5 && s.size() <= 200) {
        bool ok = true;
        for (int i = 3; i < s.size(); ++i) {
            if (!parallelShelfIsAsciiAlnum(s.at(i))) {
                ok = false;
                break;
            }
        }
        if (ok)
            return true;
    }
    // ^z[1-9A-HJ-NP-Za-km-z]{30,199}$
    if (s.at(0) == QLatin1Char('z') && s.size() >= 31 && s.size() <= 200) {
        bool ok = true;
        for (int i = 1; i < s.size(); ++i) {
            if (!parallelShelfIsBase58Char(s.at(i))) {
                ok = false;
                break;
            }
        }
        if (ok)
            return true;
    }
    // ^Qm[1-9A-HJ-NP-Za-km-z]{44}$
    if (s.startsWith(QLatin1String("Qm")) && s.size() == 46) {
        bool ok = true;
        for (int i = 2; i < s.size(); ++i) {
            if (!parallelShelfIsBase58Char(s.at(i))) {
                ok = false;
                break;
            }
        }
        if (ok)
            return true;
    }
    // ^baf[a-z2-7]{30,197}$
    if (s.startsWith(QLatin1String("baf")) && s.size() >= 33 && s.size() <= 200) {
        bool ok = true;
        for (int i = 3; i < s.size(); ++i) {
            if (!parallelShelfIsBase32LowerChar(s.at(i))) {
                ok = false;
                break;
            }
        }
        if (ok)
            return true;
    }
    return false;
}

struct ParallelShelfAddInput {
    enum class Kind {
        Empty,
        Invalid,
        Lez,
        Storage,
        Name
    };
    Kind kind = Kind::Empty;
    QString value; // canonical source ("lns://<name>" for Name, trimmed CID for Lez/Storage)
};

// C++ equivalent of Catalog.classifyAddInput in src/qml/catalog.js.
inline ParallelShelfAddInput parallelShelfClassifyAddInput(const QString &raw)
{
    ParallelShelfAddInput res;
    if (raw.contains(QChar(0))) {
        res.kind = ParallelShelfAddInput::Kind::Invalid;
        return res;
    }
    const QString s = raw.trimmed();
    if (s.isEmpty()) {
        res.kind = ParallelShelfAddInput::Kind::Empty;
        return res;
    }
    if (!parallelShelfLezChunkHashFromCid(s).isEmpty()) {
        res.kind = ParallelShelfAddInput::Kind::Lez;
        res.value = s;
        return res;
    }
    if (parallelShelfLooksLikeStorageCid(s)) {
        res.kind = ParallelShelfAddInput::Kind::Storage;
        res.value = s;
        return res;
    }
    const QString name = parallelShelfNormalizeLnsName(s);
    if (!name.isEmpty()) {
        res.kind = ParallelShelfAddInput::Kind::Name;
        res.value = QStringLiteral("lns://") + name;
        return res;
    }
    res.kind = ParallelShelfAddInput::Kind::Invalid;
    return res;
}

inline QString parallelShelfCleanIncomingTitle(const QString &raw,
                                               int maxLen = kParallelShelfIncomingTitleMax)
{
    if (maxLen <= 0 || raw.isEmpty())
        return QString();
    QString out;
    out.reserve(qMin(raw.size(), maxLen));
    bool lastSpace = true;
    for (int i = 0; i < raw.size() && out.size() < maxLen; ++i) {
        const QChar c = raw.at(i);
        if (c.isSpace()) {
            if (!lastSpace) {
                out.append(QLatin1Char(' '));
                lastSpace = true;
            }
            continue;
        }
        const ushort u = c.unicode();
        if (u < 32 || u == 0x7f)
            continue;
        out.append(c);
        lastSpace = false;
    }
    while (!out.isEmpty() && out.back().isSpace())
        out.chop(1);
    return out;
}

inline QString parallelShelfIncomingPath()
{
    return parallelShelfWorkIndex(QStringLiteral("parallel-shelf-incoming.json"));
}

// Must be called with parallelShelfIncomingLock() held.
inline QJsonArray parallelShelfReadIncomingLocked(const QString &resolvedPath)
{
    QJsonArray valid;
    if (resolvedPath.isEmpty() || !parallelShelfAllowDiskRead(resolvedPath))
        return valid;
    QFile f(resolvedPath);
    if (!f.open(QIODevice::ReadOnly))
        return valid;
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
    f.close();
    if (!doc.isArray())
        return valid;
    const QJsonArray raw = doc.array();
    for (const QJsonValue &v : raw) {
        if (!v.isObject())
            continue;
        const QJsonObject o = v.toObject();
        const ParallelShelfAddInput cls = parallelShelfClassifyAddInput(
            o.value(QStringLiteral("source")).toString());
        if (cls.kind != ParallelShelfAddInput::Kind::Lez
                && cls.kind != ParallelShelfAddInput::Kind::Storage
                && cls.kind != ParallelShelfAddInput::Kind::Name)
            continue;
        QJsonObject item;
        item.insert(QStringLiteral("source"), cls.value);
        item.insert(QStringLiteral("title"),
                    parallelShelfCleanIncomingTitle(o.value(QStringLiteral("title")).toString()));
        const qint64 ts = static_cast<qint64>(o.value(QStringLiteral("queued_at")).toDouble(0));
        item.insert(QStringLiteral("queued_at"), ts > 0 ? ts : qint64(0));
        valid.append(item);
    }
    while (valid.size() > kParallelShelfIncomingMax)
        valid.removeFirst();
    return valid;
}

inline QJsonObject parallelShelfQueueIncoming(const QString &rawSource,
                                              const QString &rawTitle,
                                              QString *errOut = nullptr)
{
    const ParallelShelfAddInput cls = parallelShelfClassifyAddInput(rawSource);
    if (cls.kind != ParallelShelfAddInput::Kind::Lez
            && cls.kind != ParallelShelfAddInput::Kind::Storage
            && cls.kind != ParallelShelfAddInput::Kind::Name) {
        if (errOut)
            *errOut = QStringLiteral("Invalid source: expected an LNS name (lns://<name>) or CID.");
        return QJsonObject();
    }
    const QString title = parallelShelfCleanIncomingTitle(rawTitle);
    const QString path = parallelShelfIncomingPath();
    if (path.isEmpty() || path.at(0) != QLatin1Char('/') || !parallelShelfAllowDiskWrite(path)) {
        if (errOut)
            *errOut = QStringLiteral("Could not access the Parallel Shelf inbox.");
        return QJsonObject();
    }
    const QString resolved = parallelShelfResolvePath(path);
    if (resolved.isEmpty() || !parallelShelfAllowDiskWrite(resolved)) {
        if (errOut)
            *errOut = QStringLiteral("Could not access the Parallel Shelf inbox.");
        return QJsonObject();
    }

    QMutexLocker lock(&parallelShelfIncomingLock());
    QJsonArray items = parallelShelfReadIncomingLocked(resolved);
    QJsonObject entry;
    entry.insert(QStringLiteral("source"), cls.value);
    entry.insert(QStringLiteral("title"), title);
    entry.insert(QStringLiteral("queued_at"), QDateTime::currentMSecsSinceEpoch());
    items.append(entry);
    while (items.size() > kParallelShelfIncomingMax)
        items.removeFirst();

    if (!parallelShelfWriteJsonAtomic(resolved,
                                      QJsonDocument(items).toJson(QJsonDocument::Compact))) {
        if (errOut)
            *errOut = QStringLiteral("Could not save to the Parallel Shelf inbox.");
        return QJsonObject();
    }

    QJsonObject res;
    res.insert(QStringLiteral("queued"), static_cast<int>(items.size()));
    return res;
}

inline QJsonObject parallelShelfTakeIncoming(QString *errOut = nullptr)
{
    const QString path = parallelShelfIncomingPath();
    if (path.isEmpty() || path.at(0) != QLatin1Char('/') || !parallelShelfAllowDiskWrite(path)) {
        if (errOut)
            *errOut = QStringLiteral("Could not access the Parallel Shelf inbox.");
        return QJsonObject();
    }
    const QString resolved = parallelShelfResolvePath(path);
    if (resolved.isEmpty() || !parallelShelfAllowDiskWrite(resolved)) {
        if (errOut)
            *errOut = QStringLiteral("Could not access the Parallel Shelf inbox.");
        return QJsonObject();
    }

    QMutexLocker lock(&parallelShelfIncomingLock());
    QJsonArray items = parallelShelfReadIncomingLocked(resolved);
    if (items.isEmpty()) {
        QJsonObject empty;
        empty.insert(QStringLiteral("empty"), true);
        return empty;
    }

    const QJsonObject oldest = items.first().toObject();
    items.removeFirst();
    if (!parallelShelfWriteJsonAtomic(resolved,
                                      QJsonDocument(items).toJson(QJsonDocument::Compact))) {
        if (errOut)
            *errOut = QStringLiteral("Could not update the Parallel Shelf inbox.");
        return QJsonObject();
    }
    return oldest;
}

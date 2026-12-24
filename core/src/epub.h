#pragma once

#include "file_read.h"
#include "page_render.h"
#include "path_guard.h"

#include <QByteArray>
#include <QDateTime>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QJsonArray>
#include <QJsonObject>
#include <QList>
#include <QMutex>
#include <QMutexLocker>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QUrl>
#include <QVector>
#include <QXmlStreamReader>

#include <zlib.h>

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <limits>

// In-memory EPUB reader for parallel_shelf_core.
// Never extracts files to disk. Enforces strict ZIP limits and sanitizes
// XHTML into plain reading blocks with only <b> and <i> markup kept.

inline constexpr int kParallelShelfEpubMaxEntries = 2000;
inline constexpr uint64_t kParallelShelfEpubMaxEntryBytes = 16ULL * 1024ULL * 1024ULL;
inline constexpr uint64_t kParallelShelfEpubMaxTotalBytes = 64ULL * 1024ULL * 1024ULL;
inline constexpr uint64_t kParallelShelfEpubMaxRatio = 200ULL;
inline constexpr uint64_t kParallelShelfEpubMaxZipBytes = 70ULL * 1024ULL * 1024ULL;
// Books come from strangers. These are far above any real book, and keep a small file made to do
// harm from holding up the core or filling its memory.
inline constexpr uint64_t kParallelShelfEpubMaxReadBytes = 4ULL * kParallelShelfEpubMaxZipBytes;
inline constexpr int kParallelShelfEpubMaxNameChars = 1024;
inline constexpr int kParallelShelfEpubMaxTitleChars = 300;
inline constexpr int kParallelShelfEpubMaxAuthors = 50;
inline constexpr int kParallelShelfEpubMaxItems = 5000;       // files, chapters
inline constexpr int kParallelShelfEpubMaxTocEntries = 10000;
inline constexpr int kParallelShelfEpubMaxBlocks = 200000;    // paragraphs, in the whole book
inline constexpr int kParallelShelfEpubMaxBlockChars = 20000; // a longer paragraph is shown as several

struct ParallelShelfZipEntry {
    QString name;
    uint16_t flags = 0;
    uint16_t method = 0;
    uint32_t crc32 = 0;
    uint32_t compSize = 0;
    uint32_t uncompSize = 0;
    uint32_t localHeaderOffset = 0;
};

struct ParallelShelfZipArchive {
    QByteArray data;
    QVector<ParallelShelfZipEntry> entries;
    QHash<QString, int> indexByName;
    uint64_t totalInflated = 0;
    uint64_t totalRead = 0;     // packed bytes read, the same file each time again
};

// XML from a stranger's book. Qt reads one tag in time that grows with the square of its attributes,
// and its readElementText calls itself for every level of nesting, until the core crashes. So it gets
// the text in pieces: no single tag may be longer than four of them, and all of it has three seconds.
class ParallelShelfXmlReader : public QXmlStreamReader {
public:
    explicit ParallelShelfXmlReader(const QByteArray &bytes) : m_bytes(bytes) { m_time.start(); }

    // On to the next token; false when there is none, or the limits are reached.
    bool more()
    {
        for (int waits = 0; m_time.elapsed() < 3000;) {
            const TokenType token = readNext();
            if (token != Invalid)
                return token != EndDocument;
            if (error() != PrematureEndOfDocumentError || m_pos >= m_bytes.size() || ++waits > 4)
                return false;
            addData(m_bytes.mid(m_pos, kPiece));
            m_pos += kPiece;
        }
        return false;
    }

    // The text inside the element just opened, without tags, cut to a title's length.
    QString textInside()
    {
        QString text;
        for (int depth = 1; depth > 0 && more();) {
            if (isStartElement())
                ++depth;
            else if (isEndElement())
                --depth;
            else if ((isCharacters() || isEntityReference()) && text.size() < kParallelShelfEpubMaxTitleChars)
                text += this->text().left(kParallelShelfEpubMaxTitleChars);
        }
        return text.left(kParallelShelfEpubMaxTitleChars);
    }

private:
    static constexpr qsizetype kPiece = 64 * 1024;
    QByteArray m_bytes;
    qsizetype m_pos = 0;
    QElapsedTimer m_time;
};

struct ParallelShelfEpubBlock {
    QString kind; // "h1", "h2", "h3", "p", "quote", "li", "hr"
    QString text; // escaped plain text with only <b> and <i>
};

struct ParallelShelfEpubChapter {
    QString title;
    QVector<ParallelShelfEpubBlock> blocks;
};

struct ParallelShelfEpubBook {
    QString title;
    QString author;
    QString coverDataUrl;
    QVector<ParallelShelfEpubChapter> chapters;
};

inline uint16_t parallelShelfReadU16LE(const uchar *p)
{
    return static_cast<uint16_t>(p[0]) | (static_cast<uint16_t>(p[1]) << 8);
}

inline uint32_t parallelShelfReadU32LE(const uchar *p)
{
    return static_cast<uint32_t>(p[0])
        | (static_cast<uint32_t>(p[1]) << 8)
        | (static_cast<uint32_t>(p[2]) << 16)
        | (static_cast<uint32_t>(p[3]) << 24);
}

inline bool parallelShelfZipEntryNameValid(const QString &name, QString *errorOut = nullptr)
{
    if (name.isEmpty() || name.contains(QChar(0)) || name.size() > kParallelShelfEpubMaxNameChars) {
        if (errorOut) *errorOut = QStringLiteral("EPUB contains an invalid entry name.");
        return false;
    }
    if (name.startsWith(QLatin1Char('/')) || name.startsWith(QLatin1Char('\\'))) {
        if (errorOut) *errorOut = QStringLiteral("EPUB contains an absolute entry path.");
        return false;
    }
    if (name.size() >= 2 && name.at(1) == QLatin1Char(':')) {
        if (errorOut) *errorOut = QStringLiteral("EPUB contains an absolute entry path.");
        return false;
    }
    const QString norm = QString(name).replace(QLatin1Char('\\'), QLatin1Char('/'));
    const QStringList parts = norm.split(QLatin1Char('/'));
    for (const QString &seg : parts) {
        if (seg == QLatin1String("..")) {
            if (errorOut) *errorOut = QStringLiteral("EPUB contains a parent-directory path.");
            return false;
        }
    }
    return true;
}

inline bool parallelShelfZipRatioExceeded(uint64_t compSize, uint64_t uncompSize)
{
    if (uncompSize == 0)
        return false;
    if (compSize == 0)
        return true;
    if (compSize > std::numeric_limits<uint64_t>::max() / kParallelShelfEpubMaxRatio)
        return false;
    return uncompSize > compSize * kParallelShelfEpubMaxRatio;
}

inline bool parallelShelfZipOpen(const QByteArray &zipData,
                                 ParallelShelfZipArchive *out,
                                 QString *errorOut = nullptr)
{
    if (!out)
        return false;
    *out = ParallelShelfZipArchive();

    const uint64_t sz = static_cast<uint64_t>(zipData.size());
    if (sz < 22) {
        if (errorOut) *errorOut = QStringLiteral("File is not a valid EPUB archive.");
        return false;
    }
    if (sz > kParallelShelfEpubMaxZipBytes) {
        if (errorOut) *errorOut = QStringLiteral("EPUB archive exceeds size limit.");
        return false;
    }

    const uchar *bytes = reinterpret_cast<const uchar *>(zipData.constData());
    const uint64_t minPos = sz > (22ULL + 65535ULL) ? (sz - 22ULL - 65535ULL) : 0ULL;
    int64_t eocdPos = -1;
    for (int64_t p = static_cast<int64_t>(sz) - 22; p >= static_cast<int64_t>(minPos); --p) {
        if (bytes[p] == 0x50 && bytes[p + 1] == 0x4b
                && bytes[p + 2] == 0x05 && bytes[p + 3] == 0x06) {
            const uint16_t commentLen = parallelShelfReadU16LE(bytes + p + 20);
            if (static_cast<uint64_t>(p) + 22ULL + commentLen == sz) {
                eocdPos = p;
                break;
            }
        }
    }
    if (eocdPos < 0) {
        if (errorOut) *errorOut = QStringLiteral("EPUB central directory not found.");
        return false;
    }

    const uchar *eocd = bytes + eocdPos;
    const uint16_t diskNo = parallelShelfReadU16LE(eocd + 4);
    const uint16_t cdDisk = parallelShelfReadU16LE(eocd + 6);
    const uint16_t entriesDisk = parallelShelfReadU16LE(eocd + 8);
    const uint16_t entriesTotal = parallelShelfReadU16LE(eocd + 10);
    const uint32_t cdSize = parallelShelfReadU32LE(eocd + 12);
    const uint32_t cdOffset = parallelShelfReadU32LE(eocd + 16);

    if (diskNo != 0 || cdDisk != 0 || entriesDisk != entriesTotal) {
        if (errorOut) *errorOut = QStringLiteral("Multi-disk EPUB archives are not supported.");
        return false;
    }
    if (entriesTotal == 0xFFFFu || cdSize == 0xFFFFFFFFu || cdOffset == 0xFFFFFFFFu) {
        if (errorOut) *errorOut = QStringLiteral("EPUB exceeds supported ZIP limits.");
        return false;
    }
    if (entriesTotal > kParallelShelfEpubMaxEntries) {
        if (errorOut) *errorOut = QStringLiteral("EPUB has too many entries.");
        return false;
    }
    if (static_cast<uint64_t>(cdOffset) + static_cast<uint64_t>(cdSize)
            > static_cast<uint64_t>(eocdPos)) {
        if (errorOut) *errorOut = QStringLiteral("EPUB central directory is truncated.");
        return false;
    }

    out->data = zipData;
    out->entries.reserve(entriesTotal);

    uint64_t pos = cdOffset;
    const uint64_t cdEnd = static_cast<uint64_t>(cdOffset) + static_cast<uint64_t>(cdSize);
    uint64_t totalDeclaredUncomp = 0;

    for (int i = 0; i < int(entriesTotal); ++i) {
        if (pos + 46ULL > cdEnd) {
            if (errorOut) *errorOut = QStringLiteral("EPUB central directory entry is truncated.");
            return false;
        }
        const uchar *h = bytes + pos;
        if (parallelShelfReadU32LE(h) != 0x02014b50u) {
            if (errorOut) *errorOut = QStringLiteral("EPUB central directory is corrupt.");
            return false;
        }
        ParallelShelfZipEntry e;
        e.flags = parallelShelfReadU16LE(h + 8);
        e.method = parallelShelfReadU16LE(h + 10);
        e.crc32 = parallelShelfReadU32LE(h + 16);
        e.compSize = parallelShelfReadU32LE(h + 20);
        e.uncompSize = parallelShelfReadU32LE(h + 24);
        const uint16_t nameLen = parallelShelfReadU16LE(h + 28);
        const uint16_t extraLen = parallelShelfReadU16LE(h + 30);
        const uint16_t commentLen = parallelShelfReadU16LE(h + 32);
        e.localHeaderOffset = parallelShelfReadU32LE(h + 42);

        if (pos + 46ULL + nameLen + extraLen + commentLen > cdEnd) {
            if (errorOut) *errorOut = QStringLiteral("EPUB central directory entry is truncated.");
            return false;
        }
        const QByteArray rawName(reinterpret_cast<const char *>(h + 46), nameLen);
        if (rawName.contains('\0')) {
            if (errorOut) *errorOut = QStringLiteral("EPUB contains an invalid entry name.");
            return false;
        }
        e.name = QString::fromUtf8(rawName);
        if (!parallelShelfZipEntryNameValid(e.name, errorOut))
            return false;

        if ((e.flags & 0x0041u) != 0) {
            if (errorOut) *errorOut = QStringLiteral("Encrypted EPUB entries are not supported.");
            return false;
        }
        if (e.method != 0 && e.method != 8) {
            if (errorOut) *errorOut = QStringLiteral("Unsupported EPUB compression method.");
            return false;
        }
        if (e.compSize == 0xFFFFFFFFu || e.uncompSize == 0xFFFFFFFFu
                || e.localHeaderOffset == 0xFFFFFFFFu) {
            if (errorOut) *errorOut = QStringLiteral("EPUB entry exceeds size limit.");
            return false;
        }
        if (e.uncompSize > kParallelShelfEpubMaxEntryBytes) {
            if (errorOut) *errorOut = QStringLiteral("EPUB entry exceeds 16 MB limit.");
            return false;
        }
        if (e.method == 0 && e.compSize != e.uncompSize) {
            if (errorOut) *errorOut = QStringLiteral("EPUB stored entry size mismatch.");
            return false;
        }
        if (parallelShelfZipRatioExceeded(e.compSize, e.uncompSize)) {
            if (errorOut) *errorOut = QStringLiteral("EPUB entry exceeds compression ratio limit.");
            return false;
        }
        if (e.uncompSize > kParallelShelfEpubMaxTotalBytes - totalDeclaredUncomp) {
            if (errorOut) *errorOut = QStringLiteral("EPUB total uncompressed size exceeds 64 MB limit.");
            return false;
        }
        totalDeclaredUncomp += e.uncompSize;

        if (static_cast<uint64_t>(e.localHeaderOffset) + 30ULL > static_cast<uint64_t>(eocdPos)) {
            if (errorOut) *errorOut = QStringLiteral("EPUB local header offset is invalid.");
            return false;
        }

        const int idx = out->entries.size();
        out->entries.push_back(e);
        if (!out->indexByName.contains(e.name))
            out->indexByName.insert(e.name, idx);

        pos += 46ULL + nameLen + extraLen + commentLen;
    }

    return true;
}

inline bool parallelShelfZipReadEntry(ParallelShelfZipArchive *arc,
                                      const QString &name,
                                      QByteArray *outBytes,
                                      QString *errorOut = nullptr)
{
    if (!arc || !outBytes)
        return false;
    outBytes->clear();

    const auto it = arc->indexByName.constFind(name);
    if (it == arc->indexByName.constEnd()) {
        if (errorOut) *errorOut = QStringLiteral("EPUB entry not found: ") + name;
        return false;
    }
    const ParallelShelfZipEntry &e = arc->entries.at(it.value());
    const uint64_t sz = static_cast<uint64_t>(arc->data.size());
    const uchar *bytes = reinterpret_cast<const uchar *>(arc->data.constData());

    const uint64_t lhPos = e.localHeaderOffset;
    if (lhPos + 30ULL > sz) {
        if (errorOut) *errorOut = QStringLiteral("EPUB local file header is truncated.");
        return false;
    }
    const uchar *lh = bytes + lhPos;
    if (parallelShelfReadU32LE(lh) != 0x04034b50u) {
        if (errorOut) *errorOut = QStringLiteral("EPUB local file header is corrupt.");
        return false;
    }
    const uint16_t localFlags = parallelShelfReadU16LE(lh + 6);
    const uint16_t localMethod = parallelShelfReadU16LE(lh + 8);
    const uint16_t localNameLen = parallelShelfReadU16LE(lh + 26);
    const uint16_t localExtraLen = parallelShelfReadU16LE(lh + 28);
    if ((localFlags & 0x0041u) != 0) {
        if (errorOut) *errorOut = QStringLiteral("Encrypted EPUB entries are not supported.");
        return false;
    }
    if (localMethod != e.method) {
        if (errorOut) *errorOut = QStringLiteral("EPUB entry header mismatch.");
        return false;
    }
    const uint64_t dataPos = lhPos + 30ULL + localNameLen + localExtraLen;
    if (dataPos + static_cast<uint64_t>(e.compSize) > sz) {
        if (errorOut) *errorOut = QStringLiteral("EPUB entry data is truncated.");
        return false;
    }

    arc->totalRead += e.compSize;
    if (arc->totalRead > kParallelShelfEpubMaxReadBytes) {
        if (errorOut) *errorOut = QStringLiteral("EPUB asks for the same files too often.");
        return false;
    }

    QByteArray result;
    if (e.method == 0) {
        if (e.compSize != e.uncompSize || e.uncompSize > kParallelShelfEpubMaxEntryBytes) {
            if (errorOut) *errorOut = QStringLiteral("EPUB entry size is invalid.");
            return false;
        }
        if (e.uncompSize > kParallelShelfEpubMaxTotalBytes - arc->totalInflated) {
            if (errorOut) *errorOut = QStringLiteral("EPUB total uncompressed size exceeds 64 MB limit.");
            return false;
        }
        result = QByteArray(reinterpret_cast<const char *>(bytes + dataPos),
                            static_cast<qsizetype>(e.compSize));
        arc->totalInflated += static_cast<uint64_t>(result.size());
    } else if (e.method == 8) {
        z_stream zs;
        std::memset(&zs, 0, sizeof(zs));
        zs.next_in = const_cast<Bytef *>(reinterpret_cast<const Bytef *>(bytes + dataPos));
        zs.avail_in = static_cast<uInt>(e.compSize);
        if (inflateInit2(&zs, -MAX_WBITS) != Z_OK) {
            if (errorOut) *errorOut = QStringLiteral("Could not initialize EPUB decompressor.");
            return false;
        }
        struct InflateGuard {
            z_stream *s;
            ~InflateGuard() { inflateEnd(s); }
        } guard{ &zs };

        uchar chunk[32768];
        int ret = Z_OK;
        while (ret != Z_STREAM_END) {
            zs.next_out = chunk;
            zs.avail_out = static_cast<uInt>(sizeof(chunk));
            ret = inflate(&zs, Z_NO_FLUSH);
            if (ret != Z_OK && ret != Z_STREAM_END) {
                if (errorOut) *errorOut = QStringLiteral("EPUB compressed data is corrupt.");
                return false;
            }
            const size_t have = sizeof(chunk) - zs.avail_out;
            if (have > 0) {
                const uint64_t nextLen = static_cast<uint64_t>(result.size()) + have;
                if (nextLen > kParallelShelfEpubMaxEntryBytes) {
                    if (errorOut) *errorOut = QStringLiteral("EPUB entry exceeds 16 MB limit.");
                    return false;
                }
                if (parallelShelfZipRatioExceeded(e.compSize, nextLen)) {
                    if (errorOut) *errorOut = QStringLiteral("EPUB entry exceeds compression ratio limit.");
                    return false;
                }
                if (have > kParallelShelfEpubMaxTotalBytes - arc->totalInflated) {
                    if (errorOut) *errorOut = QStringLiteral("EPUB total uncompressed size exceeds 64 MB limit.");
                    return false;
                }
                result.append(reinterpret_cast<const char *>(chunk), static_cast<qsizetype>(have));
                arc->totalInflated += have;
            }
            if (ret == Z_OK && zs.avail_in == 0 && have == 0) {
                if (errorOut) *errorOut = QStringLiteral("EPUB compressed stream ended early.");
                return false;
            }
        }
    } else {
        if (errorOut) *errorOut = QStringLiteral("Unsupported EPUB compression method.");
        return false;
    }

    if (static_cast<uint64_t>(result.size()) != static_cast<uint64_t>(e.uncompSize)) {
        if (errorOut) *errorOut = QStringLiteral("EPUB entry uncompressed size mismatch.");
        return false;
    }
    const uLong actualCrc = crc32(0L, Z_NULL, 0);
    const uLong computed = result.isEmpty()
        ? actualCrc
        : crc32(actualCrc,
                reinterpret_cast<const Bytef *>(result.constData()),
                static_cast<uInt>(result.size()));
    if (static_cast<uint32_t>(computed) != e.crc32) {
        if (errorOut) *errorOut = QStringLiteral("EPUB entry checksum mismatch.");
        return false;
    }

    *outBytes = result;
    return true;
}

// Resolve a relative URI href inside the archive against a directory path.
// Strips #fragment and ?query, percent-decodes, and normalizes . / .. segments.
inline QString parallelShelfEpubResolvePath(const QString &baseDir,
                                            const QString &rawHref,
                                            QString *fragmentOut = nullptr)
{
    if (fragmentOut)
        fragmentOut->clear();
    QString href = rawHref.trimmed();
    const int hash = href.indexOf(QLatin1Char('#'));
    if (hash >= 0) {
        if (fragmentOut)
            *fragmentOut = QUrl::fromPercentEncoding(href.mid(hash + 1).toUtf8());
        href = href.left(hash);
    }
    const int qm = href.indexOf(QLatin1Char('?'));
    if (qm >= 0)
        href = href.left(qm);

    href = QUrl::fromPercentEncoding(href.toUtf8());
    href.replace(QLatin1Char('\\'), QLatin1Char('/'));
    if (href.isEmpty())
        return QString();
    if (href.contains(QChar(0)) || href.startsWith(QLatin1Char('/')))
        return QString();
    // Reject external schemes like http:// or data:
    const int colon = href.indexOf(QLatin1Char(':'));
    const int slash = href.indexOf(QLatin1Char('/'));
    if (colon >= 0 && (slash < 0 || colon < slash))
        return QString();

    QString combined = baseDir.isEmpty()
        ? href
        : (baseDir.endsWith(QLatin1Char('/')) ? (baseDir + href) : (baseDir + QLatin1Char('/') + href));

    const QStringList rawParts = combined.split(QLatin1Char('/'), Qt::SkipEmptyParts);
    QStringList stack;
    for (const QString &part : rawParts) {
        if (part == QLatin1String("."))
            continue;
        if (part == QLatin1String("..")) {
            if (stack.isEmpty())
                return QString();
            stack.removeLast();
            continue;
        }
        stack.append(part);
    }
    return stack.join(QLatin1Char('/'));
}

inline QString parallelShelfEpubDirOf(const QString &archivePath)
{
    const int slash = archivePath.lastIndexOf(QLatin1Char('/'));
    if (slash < 0)
        return QString();
    return archivePath.left(slash);
}

inline QString parallelShelfEpubCollapseSpaces(const QString &in)
{
    QString out;
    out.reserve(in.size());
    bool inSpace = true;
    for (int i = 0; i < in.size(); ++i) {
        const QChar c = in.at(i);
        if (c == QChar(0x00AD)) // soft hyphen
            continue;
        if (c.isSpace() || c == QChar(0x00A0)) {
            if (!inSpace) {
                out.append(QLatin1Char(' '));
                inSpace = true;
            }
        } else {
            out.append(c);
            inSpace = false;
        }
    }
    if (out.endsWith(QLatin1Char(' ')))
        out.chop(1);
    return out;
}

inline QString parallelShelfDecodeHtmlEntity(const QString &entity)
{
    if (entity.isEmpty())
        return QString();
    if (entity.at(0) == QLatin1Char('#')) {
        bool ok = false;
        uint32_t cp = 0;
        if (entity.size() > 1 && (entity.at(1) == QLatin1Char('x') || entity.at(1) == QLatin1Char('X')))
            cp = entity.mid(2).toUInt(&ok, 16);
        else
            cp = entity.mid(1).toUInt(&ok, 10);
        if (!ok || cp == 0 || cp > 0x10FFFFu || (cp >= 0xD800u && cp <= 0xDFFFu))
            return QString();
        char32_t u = static_cast<char32_t>(cp);
        return QString::fromUcs4(&u, 1);
    }

    struct NamedEntity { const char *name; char32_t cp; };
    static const NamedEntity kEntities[] = {
        {"amp", '&'}, {"lt", '<'}, {"gt", '>'}, {"quot", '"'}, {"apos", '\''},
        {"nbsp", 0x0020}, {"ensp", 0x0020}, {"emsp", 0x0020}, {"thinsp", 0x0020},
        {"shy", 0x00AD},
        {"ndash", 0x2013}, {"mdash", 0x2014}, {"horbar", 0x2015},
        {"lsquo", 0x2018}, {"rsquo", 0x2019}, {"sbquo", 0x201A},
        {"ldquo", 0x201C}, {"rdquo", 0x201D}, {"bdquo", 0x201E},
        {"hellip", 0x2026}, {"bull", 0x2022}, {"middot", 0x00B7},
        {"dagger", 0x2020}, {"Dagger", 0x2021}, {"permil", 0x2030},
        {"lsaquo", 0x2039}, {"rsaquo", 0x203A}, {"laquo", 0x00AB}, {"raquo", 0x00BB},
        {"copy", 0x00A9}, {"reg", 0x00AE}, {"trade", 0x2122},
        {"sect", 0x00A7}, {"para", 0x00B6}, {"deg", 0x00B0},
        {"plusmn", 0x00B1}, {"times", 0x00D7}, {"divide", 0x00F7}, {"minus", 0x2212},
        {"pound", 0x00A3}, {"euro", 0x20AC}, {"cent", 0x00A2}, {"yen", 0x00A5},
        {"frac14", 0x00BC}, {"frac12", 0x00BD}, {"frac34", 0x00BE},
        {"iexcl", 0x00A1}, {"iquest", 0x00BF},
        {"prime", 0x2032}, {"Prime", 0x2033},
        {"larr", 0x2190}, {"uarr", 0x2191}, {"rarr", 0x2192}, {"darr", 0x2193}, {"harr", 0x2194},
        {"ne", 0x2260}, {"le", 0x2264}, {"ge", 0x2265}, {"infin", 0x221E},
        {"Agrave", 0x00C0}, {"Aacute", 0x00C1}, {"Acirc", 0x00C2}, {"Atilde", 0x00C3},
        {"Auml", 0x00C4}, {"Aring", 0x00C5}, {"AElig", 0x00C6}, {"Ccedil", 0x00C7},
        {"Egrave", 0x00C8}, {"Eacute", 0x00C9}, {"Ecirc", 0x00CA}, {"Euml", 0x00CB},
        {"Igrave", 0x00CC}, {"Iacute", 0x00CD}, {"Icirc", 0x00CE}, {"Iuml", 0x00CF},
        {"ETH", 0x00D0}, {"Ntilde", 0x00D1}, {"Ograve", 0x00D2}, {"Oacute", 0x00D3},
        {"Ocirc", 0x00D4}, {"Otilde", 0x00D5}, {"Ouml", 0x00D6}, {"Oslash", 0x00D8},
        {"Ugrave", 0x00D9}, {"Uacute", 0x00DA}, {"Ucirc", 0x00DB}, {"Uuml", 0x00DC},
        {"Yacute", 0x00DD}, {"THORN", 0x00DE}, {"szlig", 0x00DF},
        {"agrave", 0x00E0}, {"aacute", 0x00E1}, {"acirc", 0x00E2}, {"atilde", 0x00E3},
        {"auml", 0x00E4}, {"aring", 0x00E5}, {"aelig", 0x00E6}, {"ccedil", 0x00E7},
        {"egrave", 0x00E8}, {"eacute", 0x00E9}, {"ecirc", 0x00EA}, {"euml", 0x00EB},
        {"igrave", 0x00EC}, {"iacute", 0x00ED}, {"icirc", 0x00EE}, {"iuml", 0x00EF},
        {"eth", 0x00F0}, {"ntilde", 0x00F1}, {"ograve", 0x00F2}, {"oacute", 0x00F3},
        {"ocirc", 0x00F4}, {"otilde", 0x00F5}, {"ouml", 0x00F6}, {"oslash", 0x00F8},
        {"ugrave", 0x00F9}, {"uacute", 0x00FA}, {"ucirc", 0x00FB}, {"uuml", 0x00FC},
        {"yacute", 0x00FD}, {"thorn", 0x00FE}, {"yuml", 0x00FF},
        {"OElig", 0x0152}, {"oelig", 0x0153}, {"Scaron", 0x0160}, {"scaron", 0x0161},
        {"Yuml", 0x0178}, {"fnof", 0x0192}, {"circ", 0x02C6}, {"tilde", 0x02DC}
    };
    const QByteArray key = entity.toLatin1();
    for (const NamedEntity &ne : kEntities) {
        if (key == ne.name)
            return QString::fromUcs4(&ne.cp, 1);
    }
    return QString();
}

inline QString parallelShelfDecodeHtmlEntities(const QString &input)
{
    if (!input.contains(QLatin1Char('&')))
        return input;
    QString out;
    out.reserve(input.size());
    int i = 0;
    const int n = input.size();
    while (i < n) {
        if (input.at(i) == QLatin1Char('&')) {
            // Look for ';' only within the longest entity we decode. Searching
            // to the end of the input made a run of '&' quadratic (a 16 MB
            // chapter of '&' took hours).
            int semi = -1;
            for (int k = i + 1; k < n && k - i <= 16; ++k) {
                if (input.at(k) == QLatin1Char(';')) {
                    semi = k;
                    break;
                }
            }
            if (semi > i + 1 && semi - i <= 16) {
                const QString name = input.mid(i + 1, semi - i - 1);
                const QString decoded = parallelShelfDecodeHtmlEntity(name);
                if (!decoded.isEmpty()) {
                    out.append(decoded);
                    i = semi + 1;
                    continue;
                }
            }
        }
        out.append(input.at(i));
        ++i;
    }
    return out;
}

inline QString parallelShelfEscapeStyledText(const QString &plain)
{
    QString out;
    out.reserve(plain.size() + 16);
    for (int i = 0; i < plain.size(); ++i) {
        const QChar c = plain.at(i);
        if (c == QLatin1Char('&'))
            out.append(QLatin1String("&amp;"));
        else if (c == QLatin1Char('<'))
            out.append(QLatin1String("&lt;"));
        else if (c == QLatin1Char('>'))
            out.append(QLatin1String("&gt;"));
        else
            out.append(c);
    }
    return out;
}

// Parse attributes from the inside of an HTML/XHTML start tag (after tag name).
inline QHash<QString, QString> parallelShelfParseTagAttrs(const QString &attrText)
{
    QHash<QString, QString> attrs;
    int i = 0;
    const int n = attrText.size();
    while (i < n) {
        while (i < n && attrText.at(i).isSpace())
            ++i;
        if (i >= n)
            break;
        const int nameStart = i;
        while (i < n && !attrText.at(i).isSpace() && attrText.at(i) != QLatin1Char('=')
               && attrText.at(i) != QLatin1Char('/') && attrText.at(i) != QLatin1Char('>'))
            ++i;
        if (i == nameStart && attrText.at(i) != QLatin1Char('=')) {
            // A stray '/' or '>' between attributes: skip it, or this loop
            // never advances.
            ++i;
            continue;
        }
        const QString name = attrText.mid(nameStart, i - nameStart).toLower();
        while (i < n && attrText.at(i).isSpace())
            ++i;
        QString val;
        if (i < n && attrText.at(i) == QLatin1Char('=')) {
            ++i;
            while (i < n && attrText.at(i).isSpace())
                ++i;
            if (i < n && (attrText.at(i) == QLatin1Char('"') || attrText.at(i) == QLatin1Char('\''))) {
                const QChar q = attrText.at(i++);
                const int valStart = i;
                while (i < n && attrText.at(i) != q)
                    ++i;
                val = attrText.mid(valStart, i - valStart);
                if (i < n && attrText.at(i) == q)
                    ++i;
            } else {
                const int valStart = i;
                while (i < n && !attrText.at(i).isSpace() && attrText.at(i) != QLatin1Char('>'))
                    ++i;
                val = attrText.mid(valStart, i - valStart);
            }
        }
        if (!name.isEmpty()) {
            const QString decoded = parallelShelfDecodeHtmlEntities(val);
            attrs.insert(name, decoded);
            const int colon = name.indexOf(QLatin1Char(':'));
            if (colon >= 0) {
                const QString local = name.mid(colon + 1);
                if (!local.isEmpty() && !attrs.contains(local))
                    attrs.insert(local, decoded);
            }
        }
    }
    return attrs;
}

// Where the tag that is open at `p` ends: its '>' outside quotes, or the
// length of `src` when it never ends.
inline int parallelShelfEpubTagEnd(const QString &src, int p)
{
    QChar quote;
    for (; p < src.size(); ++p) {
        const QChar c = src.at(p);
        if (!quote.isNull()) {
            if (c == quote) quote = QChar();
        } else if (c == QLatin1Char('"') || c == QLatin1Char('\'')) {
            quote = c;
        } else if (c == QLatin1Char('>')) {
            break;
        }
    }
    return p;
}

// Convert spine XHTML/HTML bytes into reading blocks.
// Optionally populates idToBlock mapping element id/name -> block index.
inline QVector<ParallelShelfEpubBlock> parallelShelfParseXhtmlBlocks(
    const QByteArray &xhtmlBytes,
    QHash<QString, int> *idToBlockOut = nullptr)
{
    QVector<ParallelShelfEpubBlock> blocks;
    if (idToBlockOut)
        idToBlockOut->clear();

    QByteArray cleanBytes = xhtmlBytes;
    if (cleanBytes.startsWith("\xEF\xBB\xBF"))
        cleanBytes = cleanBytes.mid(3);
    const QString src = QString::fromUtf8(cleanBytes);
    const int n = src.size();

    QString curKind;
    QString curBuf;
    bool curHasNonSpace = false;
    bool curPendingSpace = false;
    QVector<char> openInline; // 'b' or 'i', max depth 2

    int boldDepth = 0;
    int italicDepth = 0;
    int blockquoteDepth = 0;
    int skipDepth = 0;
    QString skipTag;

    auto closeInlineTag = [&](char tag) {
        if (tag == 'b')
            curBuf.append(QLatin1String("</b>"));
        else if (tag == 'i')
            curBuf.append(QLatin1String("</i>"));
    };

    auto openInlineTag = [&](char tag) {
        if (tag == 'b')
            curBuf.append(QLatin1String("<b>"));
        else if (tag == 'i')
            curBuf.append(QLatin1String("<i>"));
    };

    auto syncInlineTags = [&](bool wantB, bool wantI) {
        const bool hasB = openInline.contains('b');
        const bool hasI = openInline.contains('i');
        if (hasB == wantB && hasI == wantI)
            return;
        // Close tags that must close (and temporarily close inner tag if outer closes)
        if ((hasB && !wantB) || (hasI && !wantI)) {
            QVector<char> reopen;
            while (!openInline.isEmpty()) {
                const char top = openInline.last();
                const bool keep = (top == 'b') ? wantB : wantI;
                if (keep && ((top == 'b' && hasI && !wantI) || (top == 'i' && hasB && !wantB))) {
                    closeInlineTag(top);
                    openInline.removeLast();
                    reopen.append(top);
                } else if (!keep) {
                    closeInlineTag(top);
                    openInline.removeLast();
                } else {
                    break;
                }
            }
            for (int r = reopen.size() - 1; r >= 0; --r) {
                openInlineTag(reopen.at(r));
                openInline.append(reopen.at(r));
            }
        }
        if (wantB && !openInline.contains('b')) {
            openInlineTag('b');
            openInline.append('b');
        }
        if (wantI && !openInline.contains('i')) {
            openInlineTag('i');
            openInline.append('i');
        }
    };

    auto flushBlock = [&]() {
        if (curHasNonSpace) {
            while (!openInline.isEmpty()) {
                closeInlineTag(openInline.last());
                openInline.removeLast();
            }
            QString kind = curKind;
            if (kind.isEmpty())
                kind = blockquoteDepth > 0 ? QStringLiteral("quote") : QStringLiteral("p");
            if (!curBuf.isEmpty())
                blocks.push_back({ kind, curBuf });
        }
        curKind.clear();
        curBuf.clear();
        curHasNonSpace = false;
        curPendingSpace = false;
        openInline.clear();
    };

    auto appendText = [&](const QString &rawChunk) {
        if (rawChunk.isEmpty())
            return;
        const QString decoded = parallelShelfDecodeHtmlEntities(rawChunk);
        const bool wantB = boldDepth > 0;
        const bool wantI = italicDepth > 0;

        for (int k = 0; k < decoded.size(); ++k) {
            const QChar c = decoded.at(k);
            if (c == QChar(0x00AD))
                continue;
            const bool space = c.isSpace() || c == QChar(0x00A0);
            // The view measures a paragraph again for every page it cuts from it: minutes for a very long one.
            if (curBuf.size() > kParallelShelfEpubMaxBlockChars
                    && (space || curBuf.size() > kParallelShelfEpubMaxBlockChars + 2000)) {
                const QString kind = curKind;
                flushBlock();
                curKind = kind;
            }
            if (space) {
                if (curHasNonSpace)
                    curPendingSpace = true;
                continue;
            }
            if (curPendingSpace) {
                curBuf.append(QLatin1Char(' '));
                curPendingSpace = false;
            }
            syncInlineTags(wantB, wantI);
            if (c == QLatin1Char('&'))
                curBuf.append(QLatin1String("&amp;"));
            else if (c == QLatin1Char('<'))
                curBuf.append(QLatin1String("&lt;"));
            else if (c == QLatin1Char('>'))
                curBuf.append(QLatin1String("&gt;"));
            else
                curBuf.append(c);
            curHasNonSpace = true;
        }
    };

    auto recordId = [&](const QString &id) {
        if (!idToBlockOut || id.isEmpty())
            return;
        if (!idToBlockOut->contains(id))
            idToBlockOut->insert(id, blocks.size());
    };

    auto isSkipSubtreeTag = [](const QString &t) {
        return t == QLatin1String("script")
            || t == QLatin1String("style")
            || t == QLatin1String("head")
            || t == QLatin1String("title")
            || t == QLatin1String("svg")
            || t == QLatin1String("noscript")
            || t == QLatin1String("template")
            || t == QLatin1String("object")
            || t == QLatin1String("iframe");
    };

    auto isVoidTag = [](const QString &t) {
        return t == QLatin1String("br") || t == QLatin1String("hr")
            || t == QLatin1String("img") || t == QLatin1String("image")
            || t == QLatin1String("meta") || t == QLatin1String("link")
            || t == QLatin1String("input") || t == QLatin1String("area")
            || t == QLatin1String("base") || t == QLatin1String("col")
            || t == QLatin1String("embed") || t == QLatin1String("param")
            || t == QLatin1String("source") || t == QLatin1String("track")
            || t == QLatin1String("wbr");
    };

    auto isContainerTag = [](const QString &t) {
        return t == QLatin1String("div") || t == QLatin1String("section")
            || t == QLatin1String("article") || t == QLatin1String("aside")
            || t == QLatin1String("header") || t == QLatin1String("footer")
            || t == QLatin1String("main") || t == QLatin1String("nav")
            || t == QLatin1String("ul") || t == QLatin1String("ol")
            || t == QLatin1String("dl") || t == QLatin1String("table")
            || t == QLatin1String("tbody") || t == QLatin1String("thead")
            || t == QLatin1String("tfoot") || t == QLatin1String("figure")
            || t == QLatin1String("body") || t == QLatin1String("html");
    };

    auto blockKindForTag = [&](const QString &t) -> QString {
        if (t == QLatin1String("h1")) return QStringLiteral("h1");
        if (t == QLatin1String("h2")) return QStringLiteral("h2");
        if (t == QLatin1String("h3") || t == QLatin1String("h4")
                || t == QLatin1String("h5") || t == QLatin1String("h6"))
            return QStringLiteral("h3");
        if (t == QLatin1String("li")) return QStringLiteral("li");
        if (t == QLatin1String("p") || t == QLatin1String("pre")
                || t == QLatin1String("figcaption") || t == QLatin1String("dt")
                || t == QLatin1String("dd") || t == QLatin1String("tr"))
            return blockquoteDepth > 0 ? QStringLiteral("quote") : QStringLiteral("p");
        return QString();
    };

    int i = 0;
    while (i < n && blocks.size() <= kParallelShelfEpubMaxBlocks) {
        // Raw-text skip for <script> and <style>
        if (skipDepth > 0 && (skipTag == QLatin1String("script") || skipTag == QLatin1String("style"))) {
            const QString closePat = QStringLiteral("</") + skipTag;
            int found = src.indexOf(closePat, i, Qt::CaseInsensitive);
            if (found < 0)
                break;
            const int gt = src.indexOf(QLatin1Char('>'), found + closePat.size());
            i = (gt < 0) ? n : (gt + 1);
            skipDepth = 0;
            skipTag.clear();
            continue;
        }

        const int lt = src.indexOf(QLatin1Char('<'), i);
        if (lt < 0) {
            if (skipDepth == 0)
                appendText(src.mid(i));
            break;
        }
        if (lt > i && skipDepth == 0)
            appendText(src.mid(i, lt - i));

        // Comments: <!-- ... -->
        if (src.mid(lt, 4) == QLatin1String("<!--")) {
            const int end = src.indexOf(QLatin1String("-->"), lt + 4);
            i = (end < 0) ? n : (end + 3);
            continue;
        }
        // CDATA: <![CDATA[ ... ]]>
        if (src.mid(lt, 9) == QLatin1String("<![CDATA[")) {
            const int end = src.indexOf(QLatin1String("]]>"), lt + 9);
            const int bodyEnd = (end < 0) ? n : end;
            if (skipDepth == 0)
                appendText(src.mid(lt + 9, bodyEnd - (lt + 9)));
            i = (end < 0) ? n : (end + 3);
            continue;
        }
        // Processing instructions: <? ... ?>
        if (lt + 1 < n && src.at(lt + 1) == QLatin1Char('?')) {
            const int end = src.indexOf(QLatin1String("?>"), lt + 2);
            i = (end < 0) ? n : (end + 2);
            continue;
        }
        // DOCTYPE / declarations: <! ... > (may include internal subset [...])
        if (lt + 1 < n && src.at(lt + 1) == QLatin1Char('!')) {
            int p = lt + 2;
            int bracketDepth = 0;
            QChar quote;
            while (p < n) {
                const QChar c = src.at(p);
                if (!quote.isNull()) {
                    if (c == quote) quote = QChar();
                } else if (c == QLatin1Char('"') || c == QLatin1Char('\'')) {
                    quote = c;
                } else if (c == QLatin1Char('[')) {
                    ++bracketDepth;
                } else if (c == QLatin1Char(']') && bracketDepth > 0) {
                    --bracketDepth;
                } else if (c == QLatin1Char('>') && bracketDepth == 0) {
                    ++p;
                    break;
                }
                ++p;
            }
            i = p;
            continue;
        }

        // Regular start/end tag: scan to matching '>' outside quotes
        const int p = parallelShelfEpubTagEnd(src, lt + 1);
        if (p >= n) {
            // Unclosed '<', treat literally
            if (skipDepth == 0)
                appendText(src.mid(lt));
            break;
        }

        const QString inside = src.mid(lt + 1, p - (lt + 1)).trimmed();
        i = p + 1;
        if (inside.isEmpty())
            continue;

        bool isClose = false;
        int namePos = 0;
        if (inside.at(0) == QLatin1Char('/')) {
            isClose = true;
            namePos = 1;
        }
        while (namePos < inside.size() && inside.at(namePos).isSpace())
            ++namePos;
        int nameEnd = namePos;
        while (nameEnd < inside.size() && !inside.at(nameEnd).isSpace()
               && inside.at(nameEnd) != QLatin1Char('/'))
            ++nameEnd;
        QString tag = inside.mid(namePos, nameEnd - namePos).toLower();
        const int colon = tag.indexOf(QLatin1Char(':'));
        if (colon >= 0)
            tag = tag.mid(colon + 1);
        if (tag.isEmpty())
            continue;

        const bool selfClosing = !isClose && inside.endsWith(QLatin1Char('/'));

        // Handle skipped subtrees (head, svg, noscript, etc.)
        if (skipDepth > 0) {
            if (!isClose && !selfClosing && tag == skipTag)
                ++skipDepth;
            else if (isClose && tag == skipTag) {
                --skipDepth;
                if (skipDepth <= 0) {
                    skipDepth = 0;
                    skipTag.clear();
                }
            }
            continue;
        }

        if (!isClose && isSkipSubtreeTag(tag)) {
            if (!selfClosing && !isVoidTag(tag)) {
                skipDepth = 1;
                skipTag = tag;
            }
            continue;
        }

        // Parse id/name on start tags for TOC fragment mapping
        QString tagId;
        QString tagNameAttr;
        if (!isClose && idToBlockOut && nameEnd < inside.size()) {
            QString attrSlice = inside.mid(nameEnd);
            if (selfClosing && attrSlice.endsWith(QLatin1Char('/')))
                attrSlice.chop(1);
            if (attrSlice.contains(QLatin1String("id"), Qt::CaseInsensitive)
                    || attrSlice.contains(QLatin1String("name"), Qt::CaseInsensitive)) {
                const QHash<QString, QString> attrs = parallelShelfParseTagAttrs(attrSlice);
                tagId = attrs.value(QStringLiteral("id")).trimmed();
                tagNameAttr = attrs.value(QStringLiteral("name")).trimmed();
            }
        }

        if (tag == QLatin1String("hr")) {
            flushBlock();
            recordId(tagId);
            blocks.push_back({ QStringLiteral("hr"), QString() });
            continue;
        }
        if (tag == QLatin1String("br")) {
            if (!isClose && curHasNonSpace)
                curPendingSpace = true;
            continue;
        }
        if (tag == QLatin1String("b") || tag == QLatin1String("strong")) {
            if (!isClose && !selfClosing)
                ++boldDepth;
            else if (isClose && boldDepth > 0)
                --boldDepth;
            continue;
        }
        if (tag == QLatin1String("i") || tag == QLatin1String("em")
                || tag == QLatin1String("cite")) {
            if (!isClose && !selfClosing)
                ++italicDepth;
            else if (isClose && italicDepth > 0)
                --italicDepth;
            continue;
        }
        if (tag == QLatin1String("blockquote")) {
            flushBlock();
            if (!isClose) {
                recordId(tagId);
                if (!selfClosing)
                    ++blockquoteDepth;
            } else if (blockquoteDepth > 0) {
                --blockquoteDepth;
            }
            continue;
        }

        const QString bkind = blockKindForTag(tag);
        if (!bkind.isEmpty()) {
            flushBlock();
            if (!isClose) {
                recordId(tagId);
                recordId(tagNameAttr);
                if (!selfClosing)
                    curKind = bkind;
            }
            continue;
        }

        if (isContainerTag(tag)) {
            flushBlock();
            if (!isClose) {
                recordId(tagId);
                recordId(tagNameAttr);
            }
            continue;
        }

        // Inline / transparent tags (e.g. <a id="...">, <span id="...">)
        if (!isClose) {
            recordId(tagId);
            if (tag == QLatin1String("a"))
                recordId(tagNameAttr);
        }
    }

    flushBlock();
    return blocks;
}

struct ParallelShelfEpubTocEntry {
    QString title;
    QString path;
    QString fragment;
};

// Parse EPUB3 navigation XHTML for <nav epub:type="toc"> (or first <nav>).
inline QVector<ParallelShelfEpubTocEntry> parallelShelfParseEpub3Nav(
    const QByteArray &navBytes,
    const QString &navArchivePath)
{
    QVector<ParallelShelfEpubTocEntry> tocEntries;
    QVector<ParallelShelfEpubTocEntry> fallbackEntries;

    const QString navDir = parallelShelfEpubDirOf(navArchivePath);
    QByteArray clean = navBytes;
    if (clean.startsWith("\xEF\xBB\xBF"))
        clean = clean.mid(3);
    const QString src = QString::fromUtf8(clean);
    const int n = src.size();

    bool inNav = false;
    bool navIsToc = false;
    bool haveTocNav = false;
    int navDepth = 0;
    bool inAnchor = false;
    QString anchorHref;
    QString anchorText;

    int i = 0;
    while (i < n && tocEntries.size() + fallbackEntries.size() < kParallelShelfEpubMaxTocEntries) {
        const int lt = src.indexOf(QLatin1Char('<'), i);
        if (lt < 0) {
            if (inAnchor)
                anchorText.append(src.mid(i));
            break;
        }
        if (lt > i && inAnchor)
            anchorText.append(src.mid(i, lt - i));

        if (src.mid(lt, 4) == QLatin1String("<!--")) {
            const int end = src.indexOf(QLatin1String("-->"), lt + 4);
            i = (end < 0) ? n : (end + 3);
            continue;
        }
        const int p = parallelShelfEpubTagEnd(src, lt + 1);
        if (p >= n)
            break;

        const QString inside = src.mid(lt + 1, p - (lt + 1)).trimmed();
        i = p + 1;
        if (inside.isEmpty() || inside.at(0) == QLatin1Char('!') || inside.at(0) == QLatin1Char('?'))
            continue;

        bool isClose = false;
        int pos = 0;
        if (inside.at(0) == QLatin1Char('/')) {
            isClose = true;
            pos = 1;
        }
        while (pos < inside.size() && inside.at(pos).isSpace())
            ++pos;
        int endName = pos;
        while (endName < inside.size() && !inside.at(endName).isSpace()
               && inside.at(endName) != QLatin1Char('/'))
            ++endName;
        QString tag = inside.mid(pos, endName - pos).toLower();
        const int colon = tag.indexOf(QLatin1Char(':'));
        if (colon >= 0)
            tag = tag.mid(colon + 1);
        const bool selfClosing = !isClose && inside.endsWith(QLatin1Char('/'));

        if (tag == QLatin1String("nav")) {
            if (!isClose && !selfClosing) {
                if (!inNav) {
                    inNav = true;
                    navDepth = 1;
                    const QHash<QString, QString> attrs = parallelShelfParseTagAttrs(inside.mid(endName));
                    const QString typeVal = attrs.value(QStringLiteral("type")).toLower();
                    const QString roleVal = attrs.value(QStringLiteral("role")).toLower();
                    const QStringList tokens = typeVal.split(QLatin1Char(' '), Qt::SkipEmptyParts);
                    navIsToc = tokens.contains(QLatin1String("toc"))
                        || roleVal == QLatin1String("doc-toc");
                    if (navIsToc)
                        haveTocNav = true;
                } else {
                    ++navDepth;
                }
            } else if (isClose && inNav) {
                --navDepth;
                if (navDepth <= 0) {
                    inNav = false;
                    navIsToc = false;
                    inAnchor = false;
                }
            }
        } else if (inNav && tag == QLatin1String("a")) {
            if (!isClose && !selfClosing) {
                const QHash<QString, QString> attrs = parallelShelfParseTagAttrs(inside.mid(endName));
                anchorHref = attrs.value(QStringLiteral("href"));
                anchorText.clear();
                inAnchor = true;
            } else if (isClose && inAnchor) {
                inAnchor = false;
                QString frag;
                const QString resolved = parallelShelfEpubResolvePath(navDir, anchorHref, &frag);
                const QString label = parallelShelfEpubCollapseSpaces(
                    parallelShelfDecodeHtmlEntities(anchorText)).left(kParallelShelfEpubMaxTitleChars);
                if (!resolved.isEmpty() && !label.isEmpty()) {
                    if (navIsToc)
                        tocEntries.push_back({ label, resolved, frag });
                    else if (!haveTocNav)
                        fallbackEntries.push_back({ label, resolved, frag });
                }
            }
        }
    }

    return !tocEntries.isEmpty() ? tocEntries : fallbackEntries;
}

// Parse EPUB2 NCX <navMap> recursively (including nested <navPoint>s).
inline QVector<ParallelShelfEpubTocEntry> parallelShelfParseEpub2Ncx(
    const QByteArray &ncxBytes,
    const QString &ncxArchivePath)
{
    QVector<ParallelShelfEpubTocEntry> entries;
    const QString ncxDir = parallelShelfEpubDirOf(ncxArchivePath);

    struct Frame {
        QString label;
        QString src;
        bool emitted = false;
    };
    QVector<Frame> stack;
    bool inNavLabel = false;

    ParallelShelfXmlReader xml(ncxBytes);
    while (entries.size() < kParallelShelfEpubMaxTocEntries && xml.more()) {
        const auto tok = xml.tokenType();
        if (tok == QXmlStreamReader::StartElement) {
            const QString tag = xml.name().toString().toLower();
            if (tag == QLatin1String("navpoint")) {
                stack.push_back(Frame());
            } else if (tag == QLatin1String("navlabel") && !stack.isEmpty()) {
                inNavLabel = true;
            } else if (tag == QLatin1String("text") && inNavLabel && !stack.isEmpty()) {
                const QString t = parallelShelfEpubCollapseSpaces(
                    parallelShelfDecodeHtmlEntities(
                        xml.textInside()));
                if (!t.isEmpty() && stack.last().label.isEmpty())
                    stack.last().label = t;
            } else if (tag == QLatin1String("content") && !stack.isEmpty()) {
                const QString src = xml.attributes().value(QLatin1String("src")).toString();
                if (!src.isEmpty() && !stack.last().emitted) {
                    stack.last().src = src;
                    QString frag;
                    const QString resolved = parallelShelfEpubResolvePath(ncxDir, src, &frag);
                    if (!resolved.isEmpty())
                        entries.push_back({ stack.last().label, resolved, frag });
                    stack.last().emitted = true;
                }
            }
        } else if (tok == QXmlStreamReader::EndElement) {
            const QString tag = xml.name().toString().toLower();
            if (tag == QLatin1String("navlabel")) {
                inNavLabel = false;
            } else if (tag == QLatin1String("navpoint") && !stack.isEmpty()) {
                stack.removeLast();
            }
        }
    }
    return entries;
}

inline QString parallelShelfEpubCoverDataUrl(const QByteArray &imgBytes)
{
    if (imgBytes.size() < 16 || imgBytes.size() > kParallelShelfMaxSandboxImageBytes)
        return QString();
    const uchar *b = reinterpret_cast<const uchar *>(imgBytes.constData());
    if (imgBytes.startsWith("\x89PNG\r\n\x1a\n")) {
        return QStringLiteral("data:image/png;base64,") + QString::fromLatin1(imgBytes.toBase64());
    }
    if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
        return QStringLiteral("data:image/jpeg;base64,") + QString::fromLatin1(imgBytes.toBase64());
    }
    return QString();
}

// Find first image href inside a cover wrapper XHTML (<img src> or <image href/xlink:href>).
inline QString parallelShelfEpubFirstImageHref(const QByteArray &xhtmlBytes)
{
    const QString src = QString::fromUtf8(xhtmlBytes);
    const int n = src.size();
    int i = 0;
    while (i < n) {
        const int lt = src.indexOf(QLatin1Char('<'), i);
        if (lt < 0)
            break;
        const int gt = src.indexOf(QLatin1Char('>'), lt + 1);
        if (gt < 0)
            break;
        const QString inside = src.mid(lt + 1, gt - lt - 1).trimmed();
        i = gt + 1;
        if (inside.isEmpty() || inside.startsWith(QLatin1Char('/'))
                || inside.startsWith(QLatin1Char('!')) || inside.startsWith(QLatin1Char('?')))
            continue;
        int endName = 0;
        while (endName < inside.size() && !inside.at(endName).isSpace()
               && inside.at(endName) != QLatin1Char('/'))
            ++endName;
        QString tag = inside.mid(0, endName).toLower();
        const int colon = tag.indexOf(QLatin1Char(':'));
        if (colon >= 0)
            tag = tag.mid(colon + 1);
        if (tag == QLatin1String("img") || tag == QLatin1String("image")) {
            QString attrText = inside.mid(endName);
            if (attrText.endsWith(QLatin1Char('/')))
                attrText.chop(1);
            const QHash<QString, QString> attrs = parallelShelfParseTagAttrs(attrText);
            const QString href = attrs.value(QStringLiteral("src")).isEmpty()
                ? attrs.value(QStringLiteral("href"))
                : attrs.value(QStringLiteral("src"));
            if (!href.trimmed().isEmpty())
                return href.trimmed();
        }
    }
    return QString();
}

// META-INF/container.xml names the book's package file.
inline QString parallelShelfEpubFindOpfPath(const QByteArray &containerBytes)
{
    QString opfPath;
    QString firstRoot;
    ParallelShelfXmlReader xml(containerBytes);
    while (xml.more()) {
        if (xml.isStartElement()
                && xml.name().toString().compare(QLatin1String("rootfile"), Qt::CaseInsensitive) == 0) {
            const QString fullPath = xml.attributes().value(QLatin1String("full-path")).toString().trimmed();
            const QString mediaType = xml.attributes().value(QLatin1String("media-type")).toString().trimmed();
            if (!fullPath.isEmpty()) {
                if (firstRoot.isEmpty())
                    firstRoot = fullPath;
                if (mediaType.compare(QLatin1String("application/oebps-package+xml"), Qt::CaseInsensitive) == 0) {
                    opfPath = fullPath;
                    break;
                }
            }
        }
    }
    if (opfPath.isEmpty())
        opfPath = firstRoot;
    return parallelShelfEpubResolvePath(QString(), opfPath);
}

inline bool parallelShelfParseEpubBytes(const QByteArray &epubBytes,
                                        ParallelShelfEpubBook *bookOut,
                                        QString *errorOut = nullptr)
{
    if (!bookOut)
        return false;
    *bookOut = ParallelShelfEpubBook();

    ParallelShelfZipArchive zip;
    if (!parallelShelfZipOpen(epubBytes, &zip, errorOut))
        return false;

    // 1. META-INF/container.xml -> OPF path
    QByteArray containerBytes;
    if (!parallelShelfZipReadEntry(&zip, QStringLiteral("META-INF/container.xml"),
                                   &containerBytes, errorOut))
        return false;

    const QString opfPath = parallelShelfEpubFindOpfPath(containerBytes);
    if (opfPath.isEmpty()) {
        if (errorOut) *errorOut = QStringLiteral("EPUB container.xml has no valid OPF rootfile.");
        return false;
    }

    // 2. Parse OPF: metadata, manifest, spine, guide
    QByteArray opfBytes;
    if (!parallelShelfZipReadEntry(&zip, opfPath, &opfBytes, errorOut))
        return false;
    const QString opfDir = parallelShelfEpubDirOf(opfPath);

    struct ManifestItem {
        QString id;
        QString rawHref;
        QString path;
        QString mediaType;
        QStringList properties;
    };
    QHash<QString, ManifestItem> manifestById;
    QVector<ManifestItem> manifestList;
    QStringList spineIdrefs;
    QString spineTocId;
    QString metaCoverRef;
    QString epub3CoverId;
    QString navId;
    QString ncxId;
    QString guideCoverHref;
    QStringList authors;

    {
        ParallelShelfXmlReader xml(opfBytes);
        bool inMetadata = false;
        while (xml.more()) {
            const auto tok = xml.tokenType();
            if (tok == QXmlStreamReader::StartElement) {
                const QString tag = xml.name().toString().toLower();
                if (tag == QLatin1String("metadata")) {
                    inMetadata = true;
                } else if (inMetadata && tag == QLatin1String("title")) {
                    const QString t = parallelShelfEpubCollapseSpaces(
                        parallelShelfDecodeHtmlEntities(
                            xml.textInside()));
                    if (!t.isEmpty() && bookOut->title.isEmpty())
                        bookOut->title = t;
                } else if (inMetadata && tag == QLatin1String("creator")) {
                    const QString a = parallelShelfEpubCollapseSpaces(
                        parallelShelfDecodeHtmlEntities(
                            xml.textInside()));
                    if (!a.isEmpty() && authors.size() < kParallelShelfEpubMaxAuthors && !authors.contains(a))
                        authors.append(a);
                } else if (inMetadata && tag == QLatin1String("meta")) {
                    const QString name = xml.attributes().value(QLatin1String("name")).toString().trimmed().toLower();
                    const QString content = xml.attributes().value(QLatin1String("content")).toString().trimmed();
                    if (name == QLatin1String("cover") && !content.isEmpty() && metaCoverRef.isEmpty())
                        metaCoverRef = content;
                } else if (tag == QLatin1String("item") && manifestList.size() < kParallelShelfEpubMaxItems) {
                    ManifestItem item;
                    item.id = xml.attributes().value(QLatin1String("id")).toString().trimmed();
                    item.rawHref = xml.attributes().value(QLatin1String("href")).toString().trimmed();
                    item.path = parallelShelfEpubResolvePath(opfDir, item.rawHref);
                    item.mediaType = xml.attributes().value(QLatin1String("media-type")).toString().trimmed().toLower();
                    const QString props = xml.attributes().value(QLatin1String("properties")).toString().trimmed().toLower();
                    if (!props.isEmpty())
                        item.properties = props.split(QLatin1Char(' '), Qt::SkipEmptyParts);
                    if (!item.id.isEmpty() && !item.path.isEmpty()) {
                        manifestById.insert(item.id, item);
                        manifestList.push_back(item);
                        if (item.properties.contains(QLatin1String("cover-image")) && epub3CoverId.isEmpty())
                            epub3CoverId = item.id;
                        if (item.properties.contains(QLatin1String("nav")) && navId.isEmpty())
                            navId = item.id;
                        if (item.mediaType == QLatin1String("application/x-dtbncx+xml") && ncxId.isEmpty())
                            ncxId = item.id;
                    }
                } else if (tag == QLatin1String("spine")) {
                    const QString toc = xml.attributes().value(QLatin1String("toc")).toString().trimmed();
                    if (!toc.isEmpty())
                        spineTocId = toc;
                } else if (tag == QLatin1String("itemref")) {
                    const QString idref = xml.attributes().value(QLatin1String("idref")).toString().trimmed();
                    if (!idref.isEmpty() && spineIdrefs.size() < kParallelShelfEpubMaxItems)
                        spineIdrefs.append(idref);
                } else if (tag == QLatin1String("reference")) {
                    const QString type = xml.attributes().value(QLatin1String("type")).toString().trimmed().toLower();
                    const QString href = xml.attributes().value(QLatin1String("href")).toString().trimmed();
                    if (type == QLatin1String("cover") && !href.isEmpty() && guideCoverHref.isEmpty())
                        guideCoverHref = href;
                }
            } else if (tok == QXmlStreamReader::EndElement) {
                if (xml.name().toString().compare(QLatin1String("metadata"), Qt::CaseInsensitive) == 0)
                    inMetadata = false;
            }
        }
    }

    if (spineIdrefs.isEmpty()) {
        if (errorOut) *errorOut = QStringLiteral("EPUB has no chapters in its spine.");
        return false;
    }
    bookOut->author = authors.join(QStringLiteral(", "));

    // 3. Cover image (EPUB3 properties="cover-image" -> EPUB2 <meta name="cover"> -> fallbacks)
    auto tryCoverPath = [&](const QString &archivePath) -> bool {
        if (archivePath.isEmpty() || !zip.indexByName.contains(archivePath))
            return false;
        QByteArray imgBytes;
        if (!parallelShelfZipReadEntry(&zip, archivePath, &imgBytes, nullptr))
            return false;
        const QString url = parallelShelfEpubCoverDataUrl(imgBytes);
        if (url.isEmpty())
            return false;
        bookOut->coverDataUrl = url;
        return true;
    };

    if (!epub3CoverId.isEmpty() && manifestById.contains(epub3CoverId))
        tryCoverPath(manifestById.value(epub3CoverId).path);

    if (bookOut->coverDataUrl.isEmpty() && !metaCoverRef.isEmpty()) {
        if (manifestById.contains(metaCoverRef)) {
            const ManifestItem &ci = manifestById.value(metaCoverRef);
            if (!tryCoverPath(ci.path) && ci.mediaType.contains(QLatin1String("html"))) {
                QByteArray covHtml;
                if (parallelShelfZipReadEntry(&zip, ci.path, &covHtml, nullptr)) {
                    const QString imgHref = parallelShelfEpubFirstImageHref(covHtml);
                    tryCoverPath(parallelShelfEpubResolvePath(parallelShelfEpubDirOf(ci.path), imgHref));
                }
            }
        } else {
            tryCoverPath(parallelShelfEpubResolvePath(opfDir, metaCoverRef));
        }
    }

    if (bookOut->coverDataUrl.isEmpty() && !guideCoverHref.isEmpty()) {
        const QString covPath = parallelShelfEpubResolvePath(opfDir, guideCoverHref);
        if (!tryCoverPath(covPath)) {
            QByteArray covHtml;
            if (parallelShelfZipReadEntry(&zip, covPath, &covHtml, nullptr)) {
                const QString imgHref = parallelShelfEpubFirstImageHref(covHtml);
                tryCoverPath(parallelShelfEpubResolvePath(parallelShelfEpubDirOf(covPath), imgHref));
            }
        }
    }

    if (bookOut->coverDataUrl.isEmpty()) {
        for (const ManifestItem &item : manifestList) {
            const bool isRaster = item.mediaType == QLatin1String("image/jpeg")
                || item.mediaType == QLatin1String("image/jpg")
                || item.mediaType == QLatin1String("image/png");
            if (isRaster && (item.id.contains(QLatin1String("cover"), Qt::CaseInsensitive)
                             || item.path.contains(QLatin1String("cover"), Qt::CaseInsensitive))) {
                if (tryCoverPath(item.path))
                    break;
            }
        }
    }

    // 4. TOC: EPUB3 nav preferred, fallback to EPUB2 NCX
    QVector<ParallelShelfEpubTocEntry> toc;
    if (!navId.isEmpty() && manifestById.contains(navId)) {
        const QString navPath = manifestById.value(navId).path;
        QByteArray navBytes;
        if (parallelShelfZipReadEntry(&zip, navPath, &navBytes, nullptr))
            toc = parallelShelfParseEpub3Nav(navBytes, navPath);
    }
    if (toc.isEmpty()) {
        const QString useNcx = (!ncxId.isEmpty() && manifestById.contains(ncxId))
            ? ncxId : spineTocId;
        if (!useNcx.isEmpty() && manifestById.contains(useNcx)) {
            const QString ncxPath = manifestById.value(useNcx).path;
            QByteArray ncxBytes;
            if (parallelShelfZipReadEntry(&zip, ncxPath, &ncxBytes, nullptr))
                toc = parallelShelfParseEpub2Ncx(ncxBytes, ncxPath);
        }
    }

    // Index TOC entries by target spine path
    QHash<QString, QVector<ParallelShelfEpubTocEntry>> tocByPath;
    for (const ParallelShelfEpubTocEntry &te : toc)
        tocByPath[te.path].push_back(te);

    auto firstHeadingTitle = [](const QVector<ParallelShelfEpubBlock> &blocks) -> QString {
        for (const ParallelShelfEpubBlock &b : blocks) {
            if (b.kind == QLatin1String("h1") || b.kind == QLatin1String("h2")
                    || b.kind == QLatin1String("h3")) {
                QString plain = b.text;
                plain.remove(QLatin1String("<b>"));
                plain.remove(QLatin1String("</b>"));
                plain.remove(QLatin1String("<i>"));
                plain.remove(QLatin1String("</i>"));
                plain = parallelShelfEpubCollapseSpaces(parallelShelfDecodeHtmlEntities(plain));
                if (!plain.isEmpty())
                    return plain.left(120);
            }
        }
        return QString();
    };

    // 5. Convert each spine XHTML into chapters/blocks
    QSet<QString> readPaths;
    qsizetype blockCount = 0;
    for (const QString &idref : spineIdrefs) {
        const auto mit = manifestById.constFind(idref);
        if (mit == manifestById.constEnd())
            continue;
        const ManifestItem &item = mit.value();
        if (!zip.indexByName.contains(item.path) || readPaths.contains(item.path))
            continue;                    // (a file is in the spine once)
        readPaths.insert(item.path);

        QByteArray xhtmlBytes;
        QString readErr;
        if (!parallelShelfZipReadEntry(&zip, item.path, &xhtmlBytes, &readErr)) {
            if (errorOut) *errorOut = readErr;
            return false;
        }

        // Fallback cover detection from a cover wrapper spine item if still missing
        if (bookOut->coverDataUrl.isEmpty() && bookOut->chapters.isEmpty()
                && (item.path.contains(QLatin1String("cover"), Qt::CaseInsensitive)
                    || item.path.contains(QLatin1String("wrap"), Qt::CaseInsensitive))) {
            const QString imgHref = parallelShelfEpubFirstImageHref(xhtmlBytes);
            if (!imgHref.isEmpty())
                tryCoverPath(parallelShelfEpubResolvePath(parallelShelfEpubDirOf(item.path), imgHref));
        }

        QHash<QString, int> idToBlock;
        const QVector<ParallelShelfEpubBlock> blocks =
            parallelShelfParseXhtmlBlocks(xhtmlBytes, &idToBlock);
        if (blocks.isEmpty())
            continue;
        blockCount += blocks.size();
        if (blockCount > kParallelShelfEpubMaxBlocks) {
            if (errorOut) *errorOut = QStringLiteral("EPUB has too many paragraphs.");
            return false;
        }

        const QVector<ParallelShelfEpubTocEntry> fileToc = tocByPath.value(item.path);
        if (fileToc.size() >= 2) {
            struct SplitPt {
                int startBlock;
                int order;
                QString title;
            };
            QVector<SplitPt> splits;
            for (int t = 0; t < fileToc.size(); ++t) {
                const ParallelShelfEpubTocEntry &te = fileToc.at(t);
                int bidx = -1;
                if (te.fragment.isEmpty()) {
                    bidx = 0;
                } else {
                    const auto hit = idToBlock.constFind(te.fragment);
                    if (hit != idToBlock.constEnd())
                        bidx = hit.value();
                }
                if (bidx >= 0 && bidx < blocks.size())
                    splits.push_back({ bidx, t, te.title });
            }
            std::stable_sort(splits.begin(), splits.end(),
                             [](const SplitPt &a, const SplitPt &b) {
                                 if (a.startBlock != b.startBlock)
                                     return a.startBlock < b.startBlock;
                                 return a.order < b.order;
                             });
            QVector<SplitPt> uniq;
            for (const SplitPt &sp : splits) {
                if (uniq.isEmpty() || uniq.last().startBlock != sp.startBlock)
                    uniq.push_back(sp);
            }
            if (uniq.size() >= 2) {
                if (uniq.first().startBlock > 0) {
                    ParallelShelfEpubChapter lead;
                    lead.blocks = blocks.mid(0, uniq.first().startBlock);
                    lead.title = firstHeadingTitle(lead.blocks);
                    if (lead.title.isEmpty())
                        lead.title = !bookOut->title.isEmpty()
                            ? bookOut->title
                            : QStringLiteral("Chapter %1").arg(bookOut->chapters.size() + 1);
                    if (!lead.blocks.isEmpty())
                        bookOut->chapters.push_back(lead);
                }
                for (int s = 0; s < uniq.size(); ++s) {
                    const int start = uniq.at(s).startBlock;
                    const int end = (s + 1 < uniq.size()) ? uniq.at(s + 1).startBlock : blocks.size();
                    if (end <= start)
                        continue;
                    ParallelShelfEpubChapter ch;
                    ch.blocks = blocks.mid(start, end - start);
                    ch.title = uniq.at(s).title;
                    if (ch.title.isEmpty())
                        ch.title = firstHeadingTitle(ch.blocks);
                    if (ch.title.isEmpty())
                        ch.title = QStringLiteral("Chapter %1").arg(bookOut->chapters.size() + 1);
                    bookOut->chapters.push_back(ch);
                }
                continue;
            }
        }

        ParallelShelfEpubChapter ch;
        ch.blocks = blocks;
        if (!fileToc.isEmpty() && !fileToc.first().title.isEmpty())
            ch.title = fileToc.first().title;
        if (ch.title.isEmpty())
            ch.title = firstHeadingTitle(blocks);
        if (ch.title.isEmpty())
            ch.title = QStringLiteral("Chapter %1").arg(bookOut->chapters.size() + 1);
        bookOut->chapters.push_back(ch);
    }

    if (bookOut->chapters.isEmpty()) {
        if (errorOut) *errorOut = QStringLiteral("EPUB contains no readable text.");
        return false;
    }

    return true;
}

inline bool parallelShelfParseEpubFile(const QString &resolvedPath,
                                       ParallelShelfEpubBook *bookOut,
                                       QString *errorOut = nullptr)
{
    if (resolvedPath.isEmpty() || !parallelShelfAllowDiskRead(resolvedPath)) {
        if (errorOut) *errorOut = QStringLiteral("EPUB file not found.");
        return false;
    }
    const qint64 sz = parallelShelfFileSize(resolvedPath);
    if (sz < 22) {
        if (errorOut) *errorOut = QStringLiteral("EPUB file is empty or invalid.");
        return false;
    }
    if (static_cast<uint64_t>(sz) > kParallelShelfEpubMaxZipBytes) {
        if (errorOut) *errorOut = QStringLiteral("EPUB archive exceeds size limit.");
        return false;
    }
    QFile f(resolvedPath);
    if (!f.open(QIODevice::ReadOnly)) {
        if (errorOut) *errorOut = QStringLiteral("Could not open EPUB file.");
        return false;
    }
    const QByteArray bytes = f.read(static_cast<qint64>(kParallelShelfEpubMaxZipBytes) + 1);
    f.close();
    if (static_cast<uint64_t>(bytes.size()) > kParallelShelfEpubMaxZipBytes) {
        if (errorOut) *errorOut = QStringLiteral("EPUB archive exceeds size limit.");
        return false;
    }
    return parallelShelfParseEpubBytes(bytes, bookOut, errorOut);
}

inline bool parallelShelfLoadEpubForCid(const QString &rawCid,
                                        ParallelShelfEpubBook *bookOut,
                                        QString *errorOut = nullptr)
{
    if (!bookOut)
        return false;
    const QString cid = rawCid.trimmed();
    if (cid.isEmpty()) {
        if (errorOut) *errorOut = QStringLiteral("Missing book CID.");
        return false;
    }

    const QString path = parallelShelfFileForCid(cid);
    if (path.isEmpty() || !parallelShelfAllowDiskRead(path)) {
        if (errorOut) *errorOut = QStringLiteral("EPUB file not found.");
        return false;
    }
    const QFileInfo fi(path);
    const QString cacheKey = cid + QLatin1Char('|') + path
        + QLatin1Char('|') + QString::number(fi.size())
        + QLatin1Char('|') + QString::number(fi.lastModified().toMSecsSinceEpoch());

    struct CacheEntry {
        QString key;
        ParallelShelfEpubBook book;
    };
    struct CacheState {
        QMutex mutex;
        QList<CacheEntry> items;
    };
    static CacheState cache;

    {
        QMutexLocker lock(&cache.mutex);
        for (int i = 0; i < cache.items.size(); ++i) {
            if (cache.items.at(i).key == cacheKey) {
                *bookOut = cache.items.at(i).book;
                return true;
            }
        }
    }

    ParallelShelfEpubBook parsed;
    if (!parallelShelfParseEpubFile(path, &parsed, errorOut))
        return false;

    {
        QMutexLocker lock(&cache.mutex);
        for (int i = 0; i < cache.items.size(); ++i) {
            if (cache.items.at(i).key == cacheKey) {
                cache.items.removeAt(i);
                break;
            }
        }
        cache.items.prepend({ cacheKey, parsed });
        while (cache.items.size() > 4)
            cache.items.removeLast();
    }

    *bookOut = parsed;
    return true;
}

inline QJsonObject parallelShelfEpubInfoJson(const ParallelShelfEpubBook &book)
{
    QJsonObject obj;
    obj.insert(QStringLiteral("title"), book.title);
    obj.insert(QStringLiteral("author"), book.author);
    QJsonArray chapters;
    for (const ParallelShelfEpubChapter &ch : book.chapters) {
        QJsonObject co;
        co.insert(QStringLiteral("title"), ch.title);
        co.insert(QStringLiteral("blocks"), ch.blocks.size());
        chapters.append(co);
    }
    obj.insert(QStringLiteral("chapters"), chapters);
    if (!book.coverDataUrl.isEmpty())
        obj.insert(QStringLiteral("coverDataUrl"), book.coverDataUrl);
    return obj;
}

inline QJsonObject parallelShelfEpubChapterJson(const ParallelShelfEpubBook &book,
                                                int index,
                                                QString *errorOut = nullptr)
{
    if (index < 0 || index >= book.chapters.size()) {
        if (errorOut) *errorOut = QStringLiteral("Chapter index out of range.");
        return QJsonObject();
    }
    const ParallelShelfEpubChapter &ch = book.chapters.at(index);
    QJsonObject obj;
    obj.insert(QStringLiteral("index"), index);
    obj.insert(QStringLiteral("title"), ch.title);
    QJsonArray blocks;
    for (const ParallelShelfEpubBlock &b : ch.blocks) {
        QJsonObject bo;
        bo.insert(QStringLiteral("kind"), b.kind);
        bo.insert(QStringLiteral("text"), b.text);
        blocks.append(bo);
    }
    obj.insert(QStringLiteral("blocks"), blocks);
    return obj;
}

// Several chapters from one parse of the book, for numbering pages across
// it: from `first`, at most `maxCount` chapters and about `maxChars` of text
// (at least one chapter). `next` is the first chapter not returned, or -1.
inline QJsonObject parallelShelfEpubChaptersJson(const ParallelShelfEpubBook &book, int first,
                                                 int maxCount, qint64 maxChars,
                                                 QString *errorOut = nullptr)
{
    const int total = int(book.chapters.size());
    if (first < 0 || first >= total) {
        if (errorOut) *errorOut = QStringLiteral("Chapter index out of range.");
        return QJsonObject();
    }
    maxCount = qBound(1, maxCount, 200);
    maxChars = qBound<qint64>(4096, maxChars, qint64(4) * 1024 * 1024);
    QJsonArray chapters;
    qint64 chars = 0;
    int i = first;
    for (; i < total && chapters.size() < maxCount; ++i) {
        qint64 size = 0;
        for (const ParallelShelfEpubBlock &b : book.chapters.at(i).blocks)
            size += b.text.size();
        if (!chapters.isEmpty() && chars + size > maxChars)
            break;
        chars += size;
        chapters.append(parallelShelfEpubChapterJson(book, i));
    }
    QJsonObject obj;
    obj.insert(QStringLiteral("first"), first);
    obj.insert(QStringLiteral("total"), total);
    obj.insert(QStringLiteral("next"), i < total ? i : -1);
    obj.insert(QStringLiteral("chapters"), chapters);
    return obj;
}

inline QJsonObject parallelShelfEpubChapters(const QString &rawCid, int first, int maxCount,
                                             qint64 maxChars, QString *errorOut = nullptr)
{
    ParallelShelfEpubBook book;
    if (!parallelShelfLoadEpubForCid(rawCid, &book, errorOut))
        return QJsonObject();
    return parallelShelfEpubChaptersJson(book, first, maxCount, maxChars, errorOut);
}

inline QJsonObject parallelShelfEpubInfo(const QString &rawCid, QString *errorOut = nullptr)
{
    ParallelShelfEpubBook book;
    if (!parallelShelfLoadEpubForCid(rawCid, &book, errorOut))
        return QJsonObject();
    return parallelShelfEpubInfoJson(book);
}

inline QJsonObject parallelShelfEpubChapter(const QString &rawCid,
                                            int index,
                                            QString *errorOut = nullptr)
{
    ParallelShelfEpubBook book;
    if (!parallelShelfLoadEpubForCid(rawCid, &book, errorOut))
        return QJsonObject();
    return parallelShelfEpubChapterJson(book, index, errorOut);
}

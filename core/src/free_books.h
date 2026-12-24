#pragma once

#include "file_read.h"
#include "path_guard.h"
#include "version.h"

#include <QAbstractSocket>
#include <QByteArray>
#include <QCryptographicHash>
#include <QDate>
#include <QDateTime>
#include <QDeadlineTimer>
#include <QDir>
#include <QEventLoop>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QHostAddress>
#include <QHostInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonParseError>
#include <QJsonValue>
#include <QMutex>
#include <QMutexLocker>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QThread>
#include <QTimer>
#include <QUrl>
#include <QVector>

#include <zlib.h>

#include <algorithm>
#include <atomic>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <functional>
#include <string>
#include <vector>

#if defined(Q_OS_UNIX)
#include <unistd.h>
#endif

// Free book discovery & download for parallel_shelf_core:
// - Project Gutenberg public-domain catalog (cached TSV in core's app data dir)
//   with fast in-memory case/accent-insensitive prefix search and EPUB/TXT fetch.
// - OpenAlex legal open-access paper lookup by DOI and verified PDF fetch.
// - Internet Archive (archive.org) search of public-domain scanned books and
//   EPUB / PDF fetch, checked against the SHA-1 in the item's metadata.
//
// All network calls are HTTPS-only with manual redirect checks (<= 5 hops),
// host/IP validation on every hop, transfer timeouts, size caps, and a fixed
// User-Agent carrying no user data.

inline constexpr char kParallelShelfFreeBooksUserAgent[] = PARALLEL_SHELF_USER_AGENT;
inline constexpr char kParallelShelfFreeBooksCatalogUrl[] =
    "https://www.gutenberg.org/cache/epub/feeds/pg_catalog.csv.gz";
inline constexpr char kParallelShelfFreeBooksCatalogFile[] =
    "parallel-shelf-pg-catalog.tsv";
inline constexpr char kParallelShelfFreeBooksCatalogMagic[] = "#PSPG1";

inline constexpr qint64 kParallelShelfFreeBooksCatalogTtlSecs = qint64(7) * 24 * 60 * 60;
inline constexpr uint64_t kParallelShelfFreeBooksMaxGzBytes = 64ULL * 1024ULL * 1024ULL;
inline constexpr uint64_t kParallelShelfFreeBooksMaxCsvBytes = 512ULL * 1024ULL * 1024ULL;
inline constexpr uint64_t kParallelShelfFreeBooksMaxFileBytes = 300ULL * 1024ULL * 1024ULL;
inline constexpr uint64_t kParallelShelfFreeBooksMaxApiBytes = 8ULL * 1024ULL * 1024ULL;
inline constexpr int kParallelShelfFreeBooksMaxRedirects = 5;
inline constexpr int kParallelShelfFreeBooksMaxFilenameChars = 120;
inline constexpr int kParallelShelfFreeBooksMaxDoiChars = 300;
inline constexpr int kParallelShelfFreeBooksSearchLimitDefault = 30;
inline constexpr int kParallelShelfFreeBooksSearchLimitMax = 100;
inline constexpr int kParallelShelfFreeBooksApiTimeoutMs = 30000;
inline constexpr int kParallelShelfFreeBooksDownloadTimeoutMs = 60000;
// One request of the view, all its tries together. The view stops waiting after
// 180 s, and the core can do nothing else until this ends.
inline constexpr int kParallelShelfFreeBooksWholeTimeoutMs = 170000;
inline constexpr char kParallelShelfFreeBooksArchiveSource[] = "Internet Archive";
inline constexpr int kParallelShelfFreeBooksArchiveRowsDefault = 30;
inline constexpr int kParallelShelfFreeBooksArchiveRowsMax = 50;
inline constexpr int kParallelShelfFreeBooksArchiveMaxIdChars = 100;
inline constexpr int kParallelShelfFreeBooksArchiveMaxQueryChars = 200;
// A 30 MB scanned PDF on a slow line. Like every transfer timeout here it is an idle
// timeout: it restarts each time bytes arrive.
inline constexpr int kParallelShelfFreeBooksArchiveDownloadTimeoutMs = 180000;
// The view's cover upload takes at most 400000 bytes.
inline constexpr uint64_t kParallelShelfFreeBooksArchiveMaxCoverBytes = 400000ULL;
// When an Internet Archive EPUB is over 60 MB (usually page pictures), take a smaller PDF instead.
inline constexpr uint64_t kParallelShelfFreeBooksArchiveEpubPreferPdfBytes = 60ULL * 1000ULL * 1000ULL;

enum class ParallelShelfFreeBooksHostPolicy {
    AnyPublicHttps,
    GutenbergOnly,
    OpenAlexOnly,
    ArchiveOnly
};

struct ParallelShelfFreeBooksEntry {
    int id = 0;
    QString title;
    QString authors;
    QString language;
    QString issued;
    std::string titleNorm;
    std::string authorsNorm;
};

struct ParallelShelfFreeBooksCatalogStatus {
    bool have = false;
    int rows = 0;
    qint64 fetchedAt = 0;
};

// ── Host, IP, DOI, ID and filename validation ───────────────────────────────

inline bool parallelShelfFreeBooksIsBlockedIpv4(quint32 ip)
{
    if ((ip & 0xff000000u) == 0x00000000u) return true; // 0.0.0.0/8
    if ((ip & 0xff000000u) == 0x0a000000u) return true; // 10.0.0.0/8
    if ((ip & 0xffc00000u) == 0x64400000u) return true; // 100.64.0.0/10 (CGNAT)
    if ((ip & 0xff000000u) == 0x7f000000u) return true; // 127.0.0.0/8 (loopback)
    if ((ip & 0xffff0000u) == 0xa9fe0000u) return true; // 169.254.0.0/16 (link-local)
    if ((ip & 0xfff00000u) == 0xac100000u) return true; // 172.16.0.0/12 (private)
    if ((ip & 0xffffff00u) == 0xc0000000u) return true; // 192.0.0.0/24
    if ((ip & 0xffffff00u) == 0xc0000200u) return true; // 192.0.2.0/24 (TEST-NET-1)
    if ((ip & 0xffff0000u) == 0xc0a80000u) return true; // 192.168.0.0/16 (private)
    if ((ip & 0xfffe0000u) == 0xc6120000u) return true; // 198.18.0.0/15 (benchmark)
    if ((ip & 0xffffff00u) == 0xc6336400u) return true; // 198.51.100.0/24 (TEST-NET-2)
    if ((ip & 0xffffff00u) == 0xcb007100u) return true; // 203.0.113.0/24 (TEST-NET-3)
    if ((ip & 0xf0000000u) == 0xe0000000u) return true; // 224.0.0.0/4 (multicast)
    if ((ip & 0xf0000000u) == 0xf0000000u) return true; // 240.0.0.0/4 (reserved/broadcast)
    return false;
}

inline bool parallelShelfFreeBooksIsBlockedIp(const QHostAddress &addr)
{
    if (addr.isNull() || addr.isLoopback() || addr.isLinkLocal() || addr.isMulticast()
            || addr.isBroadcast() || addr.isUniqueLocalUnicast() || addr.isSiteLocal())
        return true;

    bool okV4 = false;
    const quint32 v4 = addr.toIPv4Address(&okV4);
    if (okV4)
        return parallelShelfFreeBooksIsBlockedIpv4(v4);

    if (addr.protocol() == QAbstractSocket::IPv6Protocol) {
        const Q_IPV6ADDR b = addr.toIPv6Address();
        bool allZero = true;
        bool loopback = true;
        for (int i = 0; i < 16; ++i) {
            if (b[i] != 0) allZero = false;
            if (i < 15 && b[i] != 0) loopback = false;
        }
        if (allZero || (loopback && b[15] == 1))
            return true;
        if ((b[0] & 0xfe) == 0xfc) return true; // fc00::/7 unique local
        if (b[0] == 0xfe && (b[1] & 0xc0) == 0x80) return true; // fe80::/10 link-local
        if (b[0] == 0xfe && (b[1] & 0xc0) == 0xc0) return true; // fec0::/10 site-local
        if (b[0] == 0xff) return true; // ff00::/8 multicast
        if (b[0] == 0x01 && b[1] == 0 && b[2] == 0 && b[3] == 0
                && b[4] == 0 && b[5] == 0 && b[6] == 0 && b[7] == 0)
            return true; // 100::/64 discard
        if (b[0] == 0x20 && b[1] == 0x01 && b[2] == 0x0d && b[3] == 0xb8)
            return true; // 2001:db8::/32 docs
        // NAT64 well-known prefix 64:ff9b::/96 embeds an IPv4 address in the last 4 bytes.
        if (b[0] == 0x00 && b[1] == 0x64 && b[2] == 0xff && b[3] == 0x9b
                && b[4] == 0 && b[5] == 0 && b[6] == 0 && b[7] == 0
                && b[8] == 0 && b[9] == 0 && b[10] == 0 && b[11] == 0) {
            const quint32 embedded = (quint32(b[12]) << 24) | (quint32(b[13]) << 16)
                | (quint32(b[14]) << 8) | quint32(b[15]);
            return parallelShelfFreeBooksIsBlockedIpv4(embedded);
        }
        return false;
    }

    return true;
}

inline bool parallelShelfFreeBooksIsNumericOrHexLabel(const QString &label)
{
    if (label.isEmpty())
        return false;
    bool allDigits = true;
    for (int i = 0; i < label.size(); ++i) {
        const ushort u = label.at(i).unicode();
        if (u < '0' || u > '9') {
            allDigits = false;
            break;
        }
    }
    if (allDigits)
        return true;
    if (label.size() > 2 && label.at(0) == QLatin1Char('0')
            && (label.at(1) == QLatin1Char('x') || label.at(1) == QLatin1Char('X'))) {
        for (int i = 2; i < label.size(); ++i) {
            const ushort u = label.at(i).unicode();
            const bool hex = (u >= '0' && u <= '9')
                || (u >= 'a' && u <= 'f') || (u >= 'A' && u <= 'F');
            if (!hex)
                return false;
        }
        return true;
    }
    return false;
}

inline bool parallelShelfFreeBooksValidateUrlHost(const QUrl &url,
                                                  ParallelShelfFreeBooksHostPolicy policy,
                                                  QString *errOut = nullptr)
{
    if (!url.isValid()) {
        if (errOut) *errOut = QStringLiteral("Invalid URL.");
        return false;
    }
    if (url.scheme().toLower() != QLatin1String("https")) {
        if (errOut) *errOut = QStringLiteral("Only HTTPS links are allowed.");
        return false;
    }
    if (!url.userInfo().isEmpty()) {
        if (errOut) *errOut = QStringLiteral("Links with embedded credentials are not allowed.");
        return false;
    }
    QString host = url.host(QUrl::FullyEncoded).trimmed().toLower();
    if (host.isEmpty()) {
        if (errOut) *errOut = QStringLiteral("URL is missing a host name.");
        return false;
    }
    if (host.endsWith(QLatin1Char('.')))
        host.chop(1);
    if (host.isEmpty() || host.startsWith(QLatin1Char('.')) || host.contains(QLatin1String(".."))) {
        if (errOut) *errOut = QStringLiteral("Invalid host name.");
        return false;
    }
    for (int i = 0; i < host.size(); ++i) {
        const QChar c = host.at(i);
        const ushort u = c.unicode();
        if (u <= 32 || u >= 127 || c == QLatin1Char(':') || c == QLatin1Char('[')
                || c == QLatin1Char(']') || c == QLatin1Char('@')
                || c == QLatin1Char('/') || c == QLatin1Char('\\')) {
            if (errOut) *errOut = QStringLiteral("That host is not allowed.");
            return false;
        }
    }

    QHostAddress parsedIp;
    if (parsedIp.setAddress(host)) {
        if (errOut) *errOut = QStringLiteral("IP addresses are not allowed.");
        return false;
    }

    if (host == QLatin1String("localhost")
            || host.endsWith(QLatin1String(".localhost"))
            || host.endsWith(QLatin1String(".local"))
            || host.endsWith(QLatin1String(".internal"))) {
        if (errOut) *errOut = QStringLiteral("Local or internal hosts are not allowed.");
        return false;
    }

    const QStringList labels = host.split(QLatin1Char('.'));
    if (labels.size() < 2) {
        if (errOut) *errOut = QStringLiteral("Single-label hosts are not allowed.");
        return false;
    }
    for (const QString &lbl : labels) {
        if (lbl.isEmpty()) {
            if (errOut) *errOut = QStringLiteral("Invalid host name.");
            return false;
        }
    }
    // Reject numeric/hex TLDs (blocks dotted/octal/hex IPv4 forms like 0177.0.0.1 or 0x7f.1).
    if (parallelShelfFreeBooksIsNumericOrHexLabel(labels.last())) {
        if (errOut) *errOut = QStringLiteral("IP addresses are not allowed.");
        return false;
    }

    if (policy == ParallelShelfFreeBooksHostPolicy::GutenbergOnly) {
        if (host != QLatin1String("gutenberg.org") && !host.endsWith(QLatin1String(".gutenberg.org"))) {
            if (errOut) *errOut = QStringLiteral("Only Project Gutenberg hosts are allowed.");
            return false;
        }
    } else if (policy == ParallelShelfFreeBooksHostPolicy::OpenAlexOnly) {
        if (host != QLatin1String("api.openalex.org") && !host.endsWith(QLatin1String(".openalex.org"))) {
            if (errOut) *errOut = QStringLiteral("Only OpenAlex hosts are allowed.");
            return false;
        }
    } else if (policy == ParallelShelfFreeBooksHostPolicy::ArchiveOnly) {
        // archive.org itself and its storage hosts (ia600609.us.archive.org,
        // dn790002.ca.archive.org, ...) that downloads redirect to.
        if (host != QLatin1String("archive.org") && !host.endsWith(QLatin1String(".archive.org"))) {
            if (errOut) *errOut = QStringLiteral("Only Internet Archive hosts are allowed.");
            return false;
        }
    }

    return true;
}

inline bool parallelShelfFreeBooksCheckUrlDns(const QUrl &url, QString *errOut = nullptr)
{
    QString host = url.host(QUrl::FullyEncoded).trimmed().toLower();
    if (host.endsWith(QLatin1Char('.')))
        host.chop(1);
    if (host.isEmpty()) {
        if (errOut) *errOut = QStringLiteral("Invalid host name.");
        return false;
    }
    const QHostInfo info = QHostInfo::fromName(host);
    if (info.error() != QHostInfo::NoError || info.addresses().isEmpty()) {
        if (errOut) *errOut = QStringLiteral("Could not look up the host name.");
        return false;
    }
    const QList<QHostAddress> addrs = info.addresses();
    for (const QHostAddress &addr : addrs) {
        if (parallelShelfFreeBooksIsBlockedIp(addr)) {
            if (errOut) *errOut = QStringLiteral("That link points to a local or private network address.");
            return false;
        }
    }
    return true;
}

inline bool parallelShelfFreeBooksValidateId(const QString &rawId, int *idOut = nullptr)
{
    if (rawId.contains(QChar(0)))
        return false;
    const QString s = rawId.trimmed();
    if (s.isEmpty() || s.size() > 7)
        return false;
    if (s.at(0) == QLatin1Char('0'))
        return false;
    int val = 0;
    for (int i = 0; i < s.size(); ++i) {
        const ushort u = s.at(i).unicode();
        if (u < '0' || u > '9')
            return false;
        val = val * 10 + int(u - '0');
    }
    if (val < 1 || val > 9999999)
        return false;
    if (idOut)
        *idOut = val;
    return true;
}

inline QString parallelShelfFreeBooksNormalizeDoi(const QString &raw)
{
    if (raw.contains(QChar(0)))
        return QString();
    QString s = raw.trimmed();
    const QString low = s.toLower();
    if (low.startsWith(QLatin1String("https://doi.org/")))
        s = s.mid(16);
    else if (low.startsWith(QLatin1String("http://doi.org/")))
        s = s.mid(15);
    else if (low.startsWith(QLatin1String("https://dx.doi.org/")))
        s = s.mid(19);
    else if (low.startsWith(QLatin1String("http://dx.doi.org/")))
        s = s.mid(18);
    else if (low.startsWith(QLatin1String("doi:")))
        s = s.mid(4);
    s = s.trimmed().toLower();
    if (s.isEmpty() || s.size() > kParallelShelfFreeBooksMaxDoiChars)
        return QString();
    for (int i = 0; i < s.size(); ++i) {
        const QChar c = s.at(i);
        if (c.isSpace() || c.unicode() < 32 || c.unicode() == 0x7f
                || c.category() == QChar::Other_Control)
            return QString();
    }
    static const QRegularExpression kDoiRe(QStringLiteral("^10\\.\\d{4,9}/\\S+$"));
    if (!kDoiRe.match(s).hasMatch())
        return QString();
    return s;
}

inline QString parallelShelfFreeBooksSanitizeFilename(const QString &rawTitle,
                                                      const QString &suffix,
                                                      const QString &ext,
                                                      const QString &fallbackStem = QStringLiteral("book"))
{
    QString cleanExt = ext.trimmed().toLower();
    if (cleanExt.startsWith(QLatin1Char('.')))
        cleanExt = cleanExt.mid(1);
    if (cleanExt.isEmpty())
        cleanExt = QStringLiteral("bin");

    auto stripBad = [](const QString &in) {
        QString out;
        out.reserve(in.size());
        bool lastSpace = true;
        for (int i = 0; i < in.size(); ++i) {
            const QChar c = in.at(i);
            const ushort u = c.unicode();
            if (c == QLatin1Char('\r') || c == QLatin1Char('\n') || c == QLatin1Char('\t')) {
                if (!lastSpace) {
                    out.append(QLatin1Char(' '));
                    lastSpace = true;
                }
                continue;
            }
            if (u < 32 || u == 0x7f || c.category() == QChar::Other_Control)
                continue;
            if (c == QLatin1Char('/') || c == QLatin1Char('\\') || c == QLatin1Char(':')
                    || c == QLatin1Char('*') || c == QLatin1Char('?') || c == QLatin1Char('"')
                    || c == QLatin1Char('<') || c == QLatin1Char('>') || c == QLatin1Char('|'))
                continue;
            if (c.isSpace()) {
                if (!lastSpace) {
                    out.append(QLatin1Char(' '));
                    lastSpace = true;
                }
                continue;
            }
            out.append(c);
            lastSpace = false;
        }
        while (!out.isEmpty() && (out.front().isSpace() || out.front() == QLatin1Char('.')))
            out.remove(0, 1);
        while (!out.isEmpty() && (out.back().isSpace() || out.back() == QLatin1Char('.')))
            out.chop(1);
        return out;
    };

    const QString cleanSuffix = stripBad(suffix);
    const QString tail = (cleanSuffix.isEmpty() ? QString() : (QStringLiteral(" ") + cleanSuffix))
        + QLatin1Char('.') + cleanExt;

    QString stem = stripBad(rawTitle);
    const int maxStem = kParallelShelfFreeBooksMaxFilenameChars - tail.size();
    if (maxStem > 0 && stem.size() > maxStem) {
        stem.truncate(maxStem);
        while (!stem.isEmpty() && (stem.back().isSpace() || stem.back() == QLatin1Char('.')
                || stem.back() == QLatin1Char('-')))
            stem.chop(1);
    }

    if (stem.isEmpty() || stem == QLatin1String(".") || stem == QLatin1String("..")) {
        QString fb = stripBad(fallbackStem);
        if (fb.isEmpty())
            fb = QStringLiteral("book");
        QString full = fb + QLatin1Char('.') + cleanExt;
        if (full.size() > kParallelShelfFreeBooksMaxFilenameChars) {
            const int fbMax = qMax(1, kParallelShelfFreeBooksMaxFilenameChars - cleanExt.size() - 1);
            full = fb.left(fbMax) + QLatin1Char('.') + cleanExt;
        }
        return full;
    }

    QString result = stem + tail;
    if (result.size() > kParallelShelfFreeBooksMaxFilenameChars) {
        const int limit = qMax(1, kParallelShelfFreeBooksMaxFilenameChars - cleanExt.size() - 1);
        result = result.left(limit).trimmed() + QLatin1Char('.') + cleanExt;
    }
    return result;
}

// ── Content verification (EPUB, PDF, UTF-8) ─────────────────────────────────

struct ParallelShelfFreeBooksUtf8State {
    int expected = 0;
    uint8_t firstByte = 0;
    bool ok = true;

    bool feed(const uint8_t *data, size_t len)
    {
        if (!ok)
            return false;
        for (size_t i = 0; i < len; ++i) {
            const uint8_t b = data[i];
            if (expected == 0) {
                if (b <= 0x7Fu) {
                    continue;
                } else if (b >= 0xC2u && b <= 0xDFu) {
                    expected = 1;
                    firstByte = b;
                } else if (b >= 0xE0u && b <= 0xEFu) {
                    expected = 2;
                    firstByte = b;
                } else if (b >= 0xF0u && b <= 0xF4u) {
                    expected = 3;
                    firstByte = b;
                } else {
                    ok = false;
                    return false;
                }
            } else {
                if ((b & 0xC0u) != 0x80u) {
                    ok = false;
                    return false;
                }
                if (firstByte == 0xE0u && expected == 2 && b < 0xA0u) {
                    ok = false;
                    return false;
                }
                if (firstByte == 0xEDu && expected == 2 && b > 0x9Fu) {
                    ok = false;
                    return false;
                }
                if (firstByte == 0xF0u && expected == 3 && b < 0x90u) {
                    ok = false;
                    return false;
                }
                if (firstByte == 0xF4u && expected == 3 && b > 0x8Fu) {
                    ok = false;
                    return false;
                }
                firstByte = 0;
                --expected;
            }
        }
        return true;
    }

    bool finish() const { return ok && expected == 0; }
};

inline bool parallelShelfFreeBooksValidateUtf8File(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return false;
    if (f.size() <= 0)
        return false;
    ParallelShelfFreeBooksUtf8State st;
    char buf[65536];
    for (;;) {
        const qint64 n = f.read(buf, sizeof(buf));
        if (n < 0)
            return false;
        if (n == 0)
            break;
        if (!st.feed(reinterpret_cast<const uint8_t *>(buf), static_cast<size_t>(n)))
            return false;
    }
    return st.finish();
}

inline bool parallelShelfFreeBooksIsPdfHead(const QByteArray &head)
{
    const qsizetype limit = qMin<qsizetype>(head.size(), 1024);
    if (limit < 5)
        return false;
    return head.left(limit).contains("%PDF-");
}

inline uint16_t parallelShelfFreeBooksU16LE(const uchar *p)
{
    return static_cast<uint16_t>(p[0]) | (static_cast<uint16_t>(p[1]) << 8);
}

inline uint32_t parallelShelfFreeBooksU32LE(const uchar *p)
{
    return static_cast<uint32_t>(p[0])
        | (static_cast<uint32_t>(p[1]) << 8)
        | (static_cast<uint32_t>(p[2]) << 16)
        | (static_cast<uint32_t>(p[3]) << 24);
}

inline bool parallelShelfFreeBooksInflateRawCapped(const QByteArray &compressed,
                                                   size_t maxOut,
                                                   QByteArray *out)
{
    z_stream strm;
    std::memset(&strm, 0, sizeof(strm));
    if (inflateInit2(&strm, -MAX_WBITS) != Z_OK)
        return false;
    strm.next_in = reinterpret_cast<Bytef *>(const_cast<char *>(compressed.constData()));
    strm.avail_in = static_cast<uInt>(compressed.size());
    QByteArray res;
    char chunk[1024];
    int ret = Z_OK;
    while (ret == Z_OK) {
        strm.next_out = reinterpret_cast<Bytef *>(chunk);
        strm.avail_out = sizeof(chunk);
        ret = inflate(&strm, Z_NO_FLUSH);
        if (ret != Z_OK && ret != Z_STREAM_END) {
            inflateEnd(&strm);
            return false;
        }
        const size_t have = sizeof(chunk) - strm.avail_out;
        if (static_cast<size_t>(res.size()) + have > maxOut) {
            inflateEnd(&strm);
            return false;
        }
        if (have > 0)
            res.append(chunk, static_cast<qsizetype>(have));
    }
    inflateEnd(&strm);
    if (ret != Z_STREAM_END)
        return false;
    if (out)
        *out = res;
    return true;
}

inline bool parallelShelfFreeBooksCheckEpubDevice(QIODevice &dev)
{
    const qint64 totalSize = dev.size();
    if (totalSize < 38)
        return false;
    if (!dev.seek(0))
        return false;
    const QByteArray head = dev.read(qMin<qint64>(totalSize, 256));
    if (head.size() < 30 || std::memcmp(head.constData(), "PK\x03\x04", 4) != 0)
        return false;

    // Fast path: EPUB spec places uncompressed `mimetype` as the first entry.
    {
        const uchar *p = reinterpret_cast<const uchar *>(head.constData());
        const uint16_t method = parallelShelfFreeBooksU16LE(p + 8);
        const uint32_t compSize = parallelShelfFreeBooksU32LE(p + 18);
        const uint16_t nameLen = parallelShelfFreeBooksU16LE(p + 26);
        const uint16_t extraLen = parallelShelfFreeBooksU16LE(p + 28);
        if (method == 0 && nameLen == 8 && compSize <= 64
                && qint64(30) + nameLen + extraLen + compSize <= head.size()) {
            const QByteArray name = head.mid(30, nameLen);
            if (name == "mimetype") {
                const QByteArray payload = head.mid(30 + nameLen + extraLen, static_cast<qsizetype>(compSize));
                if (payload.trimmed() == "application/epub+zip")
                    return true;
            }
        }
    }

    // General path: locate EOCD and search Central Directory for `mimetype`.
    const qint64 tailLen = qMin<qint64>(totalSize, 65557);
    if (!dev.seek(totalSize - tailLen))
        return false;
    const QByteArray tail = dev.read(tailLen);
    if (tail.size() < 22)
        return false;

    qsizetype eocdPos = -1;
    for (qsizetype i = tail.size() - 22; i >= 0; --i) {
        if (tail.at(i) == 'P' && tail.at(i + 1) == 'K'
                && tail.at(i + 2) == '\x05' && tail.at(i + 3) == '\x06') {
            eocdPos = i;
            break;
        }
    }
    if (eocdPos < 0)
        return false;

    const uchar *ep = reinterpret_cast<const uchar *>(tail.constData() + eocdPos);
    const uint32_t cdSize = parallelShelfFreeBooksU32LE(ep + 12);
    const uint32_t cdOffset = parallelShelfFreeBooksU32LE(ep + 16);
    if (cdSize == 0 || cdSize > 32U * 1024U * 1024U
            || qint64(cdOffset) + qint64(cdSize) > totalSize)
        return false;

    if (!dev.seek(cdOffset))
        return false;
    const QByteArray cd = dev.read(cdSize);
    if (cd.size() != static_cast<qsizetype>(cdSize))
        return false;

    qsizetype pos = 0;
    while (pos + 46 <= cd.size()) {
        const uchar *cp = reinterpret_cast<const uchar *>(cd.constData() + pos);
        if (std::memcmp(cp, "PK\x01\x02", 4) != 0)
            break;
        const uint16_t method = parallelShelfFreeBooksU16LE(cp + 10);
        const uint32_t compSize = parallelShelfFreeBooksU32LE(cp + 20);
        const uint32_t uncompSize = parallelShelfFreeBooksU32LE(cp + 24);
        const uint16_t nameLen = parallelShelfFreeBooksU16LE(cp + 28);
        const uint16_t extraLen = parallelShelfFreeBooksU16LE(cp + 30);
        const uint16_t commentLen = parallelShelfFreeBooksU16LE(cp + 32);
        const uint32_t localOff = parallelShelfFreeBooksU32LE(cp + 42);
        const qsizetype nextPos = pos + 46 + nameLen + extraLen + commentLen;
        if (nextPos > cd.size())
            break;
        if (nameLen == 8 && cd.mid(pos + 46, 8) == "mimetype") {
            if (uncompSize > 1024 || compSize > 1024)
                return false;
            if (qint64(localOff) + 30 > totalSize || !dev.seek(localOff))
                return false;
            const QByteArray lhdr = dev.read(30);
            if (lhdr.size() != 30 || std::memcmp(lhdr.constData(), "PK\x03\x04", 4) != 0)
                return false;
            const uchar *lp = reinterpret_cast<const uchar *>(lhdr.constData());
            const uint16_t lNameLen = parallelShelfFreeBooksU16LE(lp + 26);
            const uint16_t lExtraLen = parallelShelfFreeBooksU16LE(lp + 28);
            const qint64 dataOff = qint64(localOff) + 30 + lNameLen + lExtraLen;
            if (dataOff + compSize > totalSize || !dev.seek(dataOff))
                return false;
            const QByteArray raw = dev.read(compSize);
            if (raw.size() != static_cast<qsizetype>(compSize))
                return false;
            QByteArray content;
            if (method == 0) {
                content = raw;
            } else if (method == 8) {
                if (!parallelShelfFreeBooksInflateRawCapped(raw, 1024, &content))
                    return false;
            } else {
                return false;
            }
            return content.trimmed() == "application/epub+zip";
        }
        pos = nextPos;
    }
    return false;
}

inline bool parallelShelfFreeBooksValidateEpubFile(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return false;
    return parallelShelfFreeBooksCheckEpubDevice(f);
}

// ── Gunzip (zlib) ───────────────────────────────────────────────────────────

inline bool parallelShelfFreeBooksGunzip(const QByteArray &gzData,
                                         QByteArray *out,
                                         QString *errOut = nullptr,
                                         uint64_t maxCompressedBytes = kParallelShelfFreeBooksMaxGzBytes,
                                         uint64_t maxUnpackedBytes = kParallelShelfFreeBooksMaxCsvBytes)
{
    if (gzData.isEmpty()) {
        if (errOut) *errOut = QStringLiteral("Compressed catalog is empty.");
        return false;
    }
    if (static_cast<uint64_t>(gzData.size()) > maxCompressedBytes) {
        if (errOut) *errOut = QStringLiteral("Compressed catalog exceeds size limit.");
        return false;
    }

    z_stream strm;
    std::memset(&strm, 0, sizeof(strm));
    if (inflateInit2(&strm, 16 + MAX_WBITS) != Z_OK) {
        if (errOut) *errOut = QStringLiteral("Could not initialize gzip decoder.");
        return false;
    }

    strm.next_in = reinterpret_cast<Bytef *>(const_cast<char *>(gzData.constData()));
    strm.avail_in = static_cast<uInt>(gzData.size());

    QByteArray unpacked;
    std::vector<char> chunk(65536);
    bool finishedStream = false;

    for (;;) {
        strm.next_out = reinterpret_cast<Bytef *>(chunk.data());
        strm.avail_out = static_cast<uInt>(chunk.size());
        const int ret = inflate(&strm, Z_NO_FLUSH);
        if (ret != Z_OK && ret != Z_STREAM_END) {
            inflateEnd(&strm);
            if (errOut) *errOut = QStringLiteral("Could not unpack gzip catalog.");
            return false;
        }
        const size_t have = chunk.size() - strm.avail_out;
        if (static_cast<uint64_t>(unpacked.size()) + have > maxUnpackedBytes) {
            inflateEnd(&strm);
            if (errOut) *errOut = QStringLiteral("Unpacked catalog exceeds size limit.");
            return false;
        }
        if (have > 0)
            unpacked.append(chunk.data(), static_cast<qsizetype>(have));

        if (ret == Z_STREAM_END) {
            finishedStream = true;
            if (strm.avail_in == 0)
                break;
            if (inflateReset(&strm) != Z_OK) {
                inflateEnd(&strm);
                if (errOut) *errOut = QStringLiteral("Could not unpack concatenated gzip catalog.");
                return false;
            }
            finishedStream = false;
        } else if (strm.avail_in == 0 && have == 0) {
            break;
        }
    }

    inflateEnd(&strm);
    if (!finishedStream) {
        if (errOut) *errOut = QStringLiteral("Compressed catalog is truncated.");
        return false;
    }
    if (out)
        *out = std::move(unpacked);
    return true;
}

// ── Text normalization, RFC 4180 CSV parser & TSV catalog cache ─────────────

inline QString parallelShelfFreeBooksCleanDisplayTitle(const QString &raw)
{
    QString s = raw;
    s.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
    s.replace(QLatin1Char('\r'), QLatin1Char('\n'));

    const QStringList lines = s.split(QLatin1Char('\n'));
    QStringList cleanedParts;
    cleanedParts.reserve(lines.size());
    for (const QString &line : lines) {
        QString part;
        part.reserve(line.size());
        bool lastSpace = true;
        for (int i = 0; i < line.size(); ++i) {
            const QChar c = line.at(i);
            const ushort u = c.unicode();
            if (c == QLatin1Char('\t') || c.isSpace()) {
                if (!lastSpace) {
                    part.append(QLatin1Char(' '));
                    lastSpace = true;
                }
                continue;
            }
            if (u < 32 || u == 0x7f || c.category() == QChar::Other_Control)
                continue;
            part.append(c);
            lastSpace = false;
        }
        part = part.trimmed();
        if (!part.isEmpty())
            cleanedParts.append(part);
    }
    return cleanedParts.join(QStringLiteral(" — "));
}

inline QString parallelShelfFreeBooksCleanField(const QString &raw)
{
    QString out;
    out.reserve(raw.size());
    bool lastSpace = true;
    for (int i = 0; i < raw.size(); ++i) {
        const QChar c = raw.at(i);
        const ushort u = c.unicode();
        if (c == QLatin1Char('\r') || c == QLatin1Char('\n') || c == QLatin1Char('\t') || c.isSpace()) {
            if (!lastSpace) {
                out.append(QLatin1Char(' '));
                lastSpace = true;
            }
            continue;
        }
        if (u < 32 || u == 0x7f || c.category() == QChar::Other_Control)
            continue;
        out.append(c);
        lastSpace = false;
    }
    return out.trimmed();
}

// Case- and accent-insensitive word normalization.
// Returns space-padded normalized words (" word1 word2 ") as UTF-8 for fast
// word-start prefix matching with std::string::find(" " + prefix).
inline std::string parallelShelfFreeBooksNormalizeForSearch(const QString &raw)
{
    if (raw.isEmpty())
        return std::string();
    const QString kd = raw.normalized(QString::NormalizationForm_KD);
    QString out;
    out.reserve(kd.size() + 2);
    bool inWord = false;

    auto appendWordChar = [&](QChar ch) {
        if (!inWord) {
            out.append(QLatin1Char(' '));
            inWord = true;
        }
        out.append(ch);
    };

    for (int i = 0; i < kd.size(); ++i) {
        const QChar c = kd.at(i);
        const QChar::Category cat = c.category();
        if (cat == QChar::Mark_NonSpacing || cat == QChar::Mark_SpacingCombining
                || cat == QChar::Mark_Enclosing)
            continue;

        const ushort u = c.unicode();
        if (u == 0x00DF) { // ß
            appendWordChar(QLatin1Char('s'));
            appendWordChar(QLatin1Char('s'));
            continue;
        }
        if (u == 0x00E6 || u == 0x00C6) { // æ / Æ
            appendWordChar(QLatin1Char('a'));
            appendWordChar(QLatin1Char('e'));
            continue;
        }
        if (u == 0x0153 || u == 0x0152) { // œ / Œ
            appendWordChar(QLatin1Char('o'));
            appendWordChar(QLatin1Char('e'));
            continue;
        }
        if (u == 0x00F8 || u == 0x00D8) { // ø / Ø
            appendWordChar(QLatin1Char('o'));
            continue;
        }
        if (u == 0x0142 || u == 0x0141) { // ł / Ł
            appendWordChar(QLatin1Char('l'));
            continue;
        }
        if (u == 0x0111 || u == 0x0110 || u == 0x00F0 || u == 0x00D0) { // đ/Đ/ð/Ð
            appendWordChar(QLatin1Char('d'));
            continue;
        }
        if (u == 0x00FE || u == 0x00DE) { // þ / Þ
            appendWordChar(QLatin1Char('t'));
            appendWordChar(QLatin1Char('h'));
            continue;
        }

        if (c.isLetterOrNumber()) {
            appendWordChar(c.toLower());
        } else {
            inWord = false;
        }
    }

    if (out.isEmpty())
        return std::string();
    out.append(QLatin1Char(' '));
    return out.toUtf8().toStdString();
}

inline std::vector<std::string> parallelShelfFreeBooksSplitQueryWords(const QString &query)
{
    const std::string norm = parallelShelfFreeBooksNormalizeForSearch(query);
    std::vector<std::string> words;
    size_t i = 0;
    while (i < norm.size()) {
        while (i < norm.size() && norm[i] == ' ')
            ++i;
        const size_t start = i;
        while (i < norm.size() && norm[i] != ' ')
            ++i;
        if (i > start) {
            std::string w = norm.substr(start, i - start);
            if (std::find(words.begin(), words.end(), w) == words.end())
                words.push_back(std::move(w));
        }
    }
    return words;
}

// RFC 4180 CSV parser: parses a byte buffer into rows of fields, properly
// handling quoted fields with embedded commas, doubled quotes (""), and
// embedded newlines (\r\n or \n).
inline void parallelShelfFreeBooksParseCsv(
    const QByteArray &csvBytes,
    const std::function<void(const std::vector<QByteArray> &row)> &onRow)
{
    const char *data = csvBytes.constData();
    const size_t len = static_cast<size_t>(csvBytes.size());
    size_t pos = 0;
    // Strip UTF-8 BOM if present.
    if (len >= 3 && static_cast<unsigned char>(data[0]) == 0xEF
            && static_cast<unsigned char>(data[1]) == 0xBB
            && static_cast<unsigned char>(data[2]) == 0xBF) {
        pos = 3;
    }

    std::vector<QByteArray> row;
    row.reserve(10);
    QByteArray field;
    field.reserve(256);

    while (pos < len) {
        row.clear();
        for (;;) {
            field.clear();
            if (pos < len && data[pos] == '"') {
                ++pos; // consume opening quote
                while (pos < len) {
                    if (data[pos] == '"') {
                        if (pos + 1 < len && data[pos + 1] == '"') {
                            field.append('"');
                            pos += 2;
                        } else {
                            ++pos; // closing quote
                            break;
                        }
                    } else {
                        field.append(data[pos++]);
                    }
                }
                // Consume any characters up to next delimiter/newline (lenient).
                while (pos < len && data[pos] != ',' && data[pos] != '\r' && data[pos] != '\n')
                    ++pos;
            } else {
                const size_t start = pos;
                while (pos < len && data[pos] != ',' && data[pos] != '\r' && data[pos] != '\n')
                    ++pos;
                if (pos > start)
                    field.append(data + start, static_cast<qsizetype>(pos - start));
            }

            row.push_back(field);

            if (pos < len && data[pos] == ',') {
                ++pos;
                continue;
            }
            if (pos < len && data[pos] == '\r') {
                ++pos;
                if (pos < len && data[pos] == '\n')
                    ++pos;
            } else if (pos < len && data[pos] == '\n') {
                ++pos;
            }
            break;
        }

        if (row.size() == 1 && row[0].isEmpty())
            continue;
        onRow(row);
    }
}

inline std::vector<ParallelShelfFreeBooksEntry> parallelShelfFreeBooksParseGutenbergCsv(
    const QByteArray &csvBytes)
{
    std::vector<ParallelShelfFreeBooksEntry> entries;
    entries.reserve(80000);

    bool sawHeader = false;
    int colId = 0;
    int colType = 1;
    int colIssued = 2;
    int colTitle = 3;
    int colLang = 4;
    int colAuthors = 5;

    parallelShelfFreeBooksParseCsv(csvBytes, [&](const std::vector<QByteArray> &row) {
        if (!sawHeader) {
            sawHeader = true;
            for (size_t i = 0; i < row.size(); ++i) {
                const QString h = QString::fromUtf8(row[i]).trimmed().toLower();
                if (h == QLatin1String("text#")) colId = int(i);
                else if (h == QLatin1String("type")) colType = int(i);
                else if (h == QLatin1String("issued")) colIssued = int(i);
                else if (h == QLatin1String("title")) colTitle = int(i);
                else if (h == QLatin1String("language")) colLang = int(i);
                else if (h == QLatin1String("authors")) colAuthors = int(i);
            }
            return;
        }

        auto at = [&](int idx) -> QByteArray {
            if (idx < 0 || static_cast<size_t>(idx) >= row.size())
                return QByteArray();
            return row[static_cast<size_t>(idx)];
        };

        const QString type = QString::fromUtf8(at(colType)).trimmed();
        if (type != QLatin1String("Text"))
            return;

        int id = 0;
        if (!parallelShelfFreeBooksValidateId(QString::fromUtf8(at(colId)), &id))
            return;

        const QString title = parallelShelfFreeBooksCleanDisplayTitle(QString::fromUtf8(at(colTitle)));
        if (title.isEmpty())
            return;

        ParallelShelfFreeBooksEntry e;
        e.id = id;
        e.title = title;
        e.authors = parallelShelfFreeBooksCleanField(QString::fromUtf8(at(colAuthors)));
        e.language = parallelShelfFreeBooksCleanField(QString::fromUtf8(at(colLang)));
        e.issued = parallelShelfFreeBooksCleanField(QString::fromUtf8(at(colIssued)));
        entries.push_back(std::move(e));
    });

    std::sort(entries.begin(), entries.end(),
              [](const ParallelShelfFreeBooksEntry &a, const ParallelShelfFreeBooksEntry &b) {
                  return a.id < b.id;
              });
    entries.erase(std::unique(entries.begin(), entries.end(),
                              [](const ParallelShelfFreeBooksEntry &a,
                                 const ParallelShelfFreeBooksEntry &b) {
                                  return a.id == b.id;
                              }),
                  entries.end());
    return entries;
}

inline QString parallelShelfFreeBooksCatalogPath()
{
    return parallelShelfWorkIndex(QString::fromLatin1(kParallelShelfFreeBooksCatalogFile));
}

inline bool parallelShelfFreeBooksWriteCatalogTsv(
    const QString &path,
    const std::vector<ParallelShelfFreeBooksEntry> &entries,
    qint64 fetchedAt,
    QString *errOut = nullptr)
{
    if (path.isEmpty() || !parallelShelfAllowDiskWrite(path)) {
        if (errOut) *errOut = QStringLiteral("Could not write the catalog cache.");
        return false;
    }
    const QString resolved = parallelShelfResolvePath(path);
    if (resolved.isEmpty() || parallelShelfIsInsideInstallDir(resolved)
            || !parallelShelfAllowDiskWrite(resolved)) {
        if (errOut) *errOut = QStringLiteral("Could not write the catalog cache.");
        return false;
    }
    const QString parentDir = QFileInfo(resolved).absolutePath();
    if (!parallelShelfAllowMkdir(parentDir)) {
        if (errOut) *errOut = QStringLiteral("Could not create the catalog folder.");
        return false;
    }
    QDir().mkpath(parentDir);

    static std::atomic<quint64> tmpSeq{0};
    const QString tmpPath = resolved + QStringLiteral(".tmp.%1.%2")
        .arg(QString::number(QCoreApplication::applicationPid()),
             QString::number(++tmpSeq));
    if (!parallelShelfAllowDiskWrite(tmpPath)) {
        if (errOut) *errOut = QStringLiteral("Could not write temporary catalog file.");
        return false;
    }

    QFile f(tmpPath);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        if (errOut) *errOut = QStringLiteral("Could not open temporary catalog file.");
        return false;
    }

    const QByteArray header = QStringLiteral("%1\t%2\t%3\n")
        .arg(QString::fromLatin1(kParallelShelfFreeBooksCatalogMagic),
             QString::number(fetchedAt),
             QString::number(entries.size())).toUtf8();
    if (f.write(header) != header.size()) {
        f.close();
        QFile::remove(tmpPath);
        if (errOut) *errOut = QStringLiteral("Could not write catalog header.");
        return false;
    }

    QByteArray batch;
    batch.reserve(131072);
    for (const ParallelShelfFreeBooksEntry &e : entries) {
        batch.append(QByteArray::number(e.id));
        batch.append('\t');
        batch.append(e.title.toUtf8());
        batch.append('\t');
        batch.append(e.authors.toUtf8());
        batch.append('\t');
        batch.append(e.language.toUtf8());
        batch.append('\t');
        batch.append(e.issued.toUtf8());
        batch.append('\n');
        if (batch.size() >= 65536) {
            if (f.write(batch) != batch.size()) {
                f.close();
                QFile::remove(tmpPath);
                if (errOut) *errOut = QStringLiteral("Could not write catalog cache.");
                return false;
            }
            batch.clear();
        }
    }
    if (!batch.isEmpty() && f.write(batch) != batch.size()) {
        f.close();
        QFile::remove(tmpPath);
        if (errOut) *errOut = QStringLiteral("Could not write catalog cache.");
        return false;
    }

    const bool flushed = f.flush();
    const QFileDevice::FileError fErr = f.error();
    f.close();
    if (!flushed || fErr != QFileDevice::NoError) {
        QFile::remove(tmpPath);
        if (errOut) *errOut = QStringLiteral("Could not finish writing catalog cache.");
        return false;
    }

#if defined(Q_OS_UNIX)
    const QByteArray srcEnc = QFile::encodeName(tmpPath);
    const QByteArray dstEnc = QFile::encodeName(resolved);
    if (::rename(srcEnc.constData(), dstEnc.constData()) != 0) {
        QFile::remove(tmpPath);
        if (errOut) *errOut = QStringLiteral("Could not replace catalog cache.");
        return false;
    }
#else
    if (QFile::exists(resolved))
        QFile::remove(resolved);
    if (!QFile::rename(tmpPath, resolved)) {
        QFile::remove(tmpPath);
        if (errOut) *errOut = QStringLiteral("Could not replace catalog cache.");
        return false;
    }
#endif
    return true;
}

inline ParallelShelfFreeBooksCatalogStatus parallelShelfFreeBooksReadCatalogHeader(const QString &path)
{
    ParallelShelfFreeBooksCatalogStatus st;
    if (path.isEmpty() || !parallelShelfAllowDiskRead(path))
        return st;
    const QString resolved = parallelShelfResolvePath(path);
    if (resolved.isEmpty() || !parallelShelfIsRegularFile(resolved))
        return st;
    QFile f(resolved);
    if (!f.open(QIODevice::ReadOnly))
        return st;
    const QByteArray firstLine = f.readLine(256).trimmed();
    f.close();
    const QList<QByteArray> parts = firstLine.split('\t');
    if (parts.size() != 3 || parts[0] != kParallelShelfFreeBooksCatalogMagic)
        return st;
    bool okTs = false;
    bool okRows = false;
    const qint64 ts = parts[1].toLongLong(&okTs);
    const int rows = parts[2].toInt(&okRows);
    if (!okTs || !okRows || ts < 0 || rows < 0)
        return st;
    st.have = true;
    st.fetchedAt = ts;
    st.rows = rows;
    return st;
}

inline bool parallelShelfFreeBooksReadCatalogTsv(
    const QString &path,
    std::vector<ParallelShelfFreeBooksEntry> *entriesOut,
    qint64 *fetchedAtOut = nullptr,
    QString *errOut = nullptr)
{
    if (path.isEmpty() || !parallelShelfAllowDiskRead(path)) {
        if (errOut) *errOut = QStringLiteral("Catalog cache not found.");
        return false;
    }
    const QString resolved = parallelShelfResolvePath(path);
    if (resolved.isEmpty() || !parallelShelfIsRegularFile(resolved)) {
        if (errOut) *errOut = QStringLiteral("Catalog cache not found.");
        return false;
    }
    QFile f(resolved);
    if (!f.open(QIODevice::ReadOnly)) {
        if (errOut) *errOut = QStringLiteral("Could not read catalog cache.");
        return false;
    }
    const QByteArray raw = f.readAll();
    f.close();

    const char *p = raw.constData();
    const char *end = p + raw.size();
    const char *nl = static_cast<const char *>(std::memchr(p, '\n', static_cast<size_t>(end - p)));
    if (!nl) {
        if (errOut) *errOut = QStringLiteral("Catalog cache is corrupted.");
        return false;
    }
    const QByteArray headerLine = QByteArray(p, static_cast<qsizetype>(nl - p)).trimmed();
    const QList<QByteArray> hparts = headerLine.split('\t');
    if (hparts.size() != 3 || hparts[0] != kParallelShelfFreeBooksCatalogMagic) {
        if (errOut) *errOut = QStringLiteral("Catalog cache header is invalid.");
        return false;
    }
    bool okTs = false;
    bool okRows = false;
    const qint64 ts = hparts[1].toLongLong(&okTs);
    const int expectedRows = hparts[2].toInt(&okRows);
    if (!okTs || !okRows || ts < 0 || expectedRows < 0) {
        if (errOut) *errOut = QStringLiteral("Catalog cache header is invalid.");
        return false;
    }

    std::vector<ParallelShelfFreeBooksEntry> list;
    if (expectedRows > 0 && expectedRows < 2000000)
        list.reserve(static_cast<size_t>(expectedRows));

    p = nl + 1;
    while (p < end) {
        const char *lineEnd = static_cast<const char *>(std::memchr(p, '\n', static_cast<size_t>(end - p)));
        if (!lineEnd)
            lineEnd = end;
        const char *cur = p;
        const char *nextLine = (lineEnd < end) ? (lineEnd + 1) : end;
        if (lineEnd > cur && *(lineEnd - 1) == '\r')
            --lineEnd;
        p = nextLine;
        if (cur == lineEnd)
            continue;

        const char *t1 = static_cast<const char *>(std::memchr(cur, '\t', static_cast<size_t>(lineEnd - cur)));
        if (!t1) continue;
        const char *t2 = static_cast<const char *>(std::memchr(t1 + 1, '\t', static_cast<size_t>(lineEnd - (t1 + 1))));
        if (!t2) continue;
        const char *t3 = static_cast<const char *>(std::memchr(t2 + 1, '\t', static_cast<size_t>(lineEnd - (t2 + 1))));
        if (!t3) continue;
        const char *t4 = static_cast<const char *>(std::memchr(t3 + 1, '\t', static_cast<size_t>(lineEnd - (t3 + 1))));
        if (!t4) continue;

        int id = 0;
        if (!parallelShelfFreeBooksValidateId(QString::fromLatin1(cur, static_cast<qsizetype>(t1 - cur)), &id))
            continue;

        ParallelShelfFreeBooksEntry e;
        e.id = id;
        e.title = QString::fromUtf8(t1 + 1, static_cast<qsizetype>(t2 - (t1 + 1)));
        e.authors = QString::fromUtf8(t2 + 1, static_cast<qsizetype>(t3 - (t2 + 1)));
        e.language = QString::fromUtf8(t3 + 1, static_cast<qsizetype>(t4 - (t3 + 1)));
        e.issued = QString::fromUtf8(t4 + 1, static_cast<qsizetype>(lineEnd - (t4 + 1)));
        e.titleNorm = parallelShelfFreeBooksNormalizeForSearch(e.title);
        e.authorsNorm = parallelShelfFreeBooksNormalizeForSearch(e.authors);
        list.push_back(std::move(e));
    }

    if (fetchedAtOut)
        *fetchedAtOut = ts;
    if (entriesOut)
        *entriesOut = std::move(list);
    return true;
}

// ── In-memory catalog cache & search ────────────────────────────────────────

struct ParallelShelfFreeBooksMemoryCache {
    QMutex mutex;
    QString path;
    qint64 mtimeMs = -1;
    qint64 fileSize = -1;
    qint64 fetchedAt = 0;
    std::vector<ParallelShelfFreeBooksEntry> entries;
    QHash<int, int> indexById;
};

inline ParallelShelfFreeBooksMemoryCache &parallelShelfFreeBooksMemoryCache()
{
    static ParallelShelfFreeBooksMemoryCache cache;
    return cache;
}

inline void parallelShelfFreeBooksClearMemoryCache()
{
    auto &cache = parallelShelfFreeBooksMemoryCache();
    QMutexLocker lock(&cache.mutex);
    cache.path.clear();
    cache.mtimeMs = -1;
    cache.fileSize = -1;
    cache.fetchedAt = 0;
    cache.entries.clear();
    cache.indexById.clear();
}

inline bool parallelShelfFreeBooksEnsureLoadedLocked(ParallelShelfFreeBooksMemoryCache &cache,
                                                     const QString &rawPath,
                                                     QString *errOut = nullptr)
{
    const QString resolved = parallelShelfResolvePath(rawPath);
    if (resolved.isEmpty() || !parallelShelfIsRegularFile(resolved)) {
        if (errOut) *errOut = QStringLiteral("Free book list is not downloaded yet.");
        return false;
    }
    const QFileInfo fi(resolved);
    const qint64 mtime = fi.lastModified().toMSecsSinceEpoch();
    const qint64 size = fi.size();
    if (cache.path == resolved && cache.mtimeMs == mtime && cache.fileSize == size
            && !cache.entries.empty()) {
        return true;
    }

    std::vector<ParallelShelfFreeBooksEntry> loaded;
    qint64 ts = 0;
    if (!parallelShelfFreeBooksReadCatalogTsv(resolved, &loaded, &ts, errOut))
        return false;

    QHash<int, int> byId;
    byId.reserve(static_cast<int>(loaded.size()));
    for (size_t i = 0; i < loaded.size(); ++i)
        byId.insert(loaded[i].id, static_cast<int>(i));

    cache.path = resolved;
    cache.mtimeMs = mtime;
    cache.fileSize = size;
    cache.fetchedAt = ts;
    cache.entries = std::move(loaded);
    cache.indexById = std::move(byId);
    return true;
}

inline std::vector<const ParallelShelfFreeBooksEntry *> parallelShelfFreeBooksSearchEntries(
    const std::vector<ParallelShelfFreeBooksEntry> &entries,
    const QString &query,
    int limit)
{
    std::vector<const ParallelShelfFreeBooksEntry *> results;
    const std::vector<std::string> words = parallelShelfFreeBooksSplitQueryWords(query);
    if (words.empty() || entries.empty())
        return results;

    if (limit <= 0)
        limit = kParallelShelfFreeBooksSearchLimitDefault;
    if (limit > kParallelShelfFreeBooksSearchLimitMax)
        limit = kParallelShelfFreeBooksSearchLimitMax;

    std::vector<std::string> needles;
    needles.reserve(words.size());
    for (const std::string &w : words)
        needles.push_back(" " + w);

    struct Scored {
        int tier; // 0 = all words in title, 1 = title+author mix, 2 = authors only
        int id;
        const ParallelShelfFreeBooksEntry *entry;
    };

    std::vector<Scored> matches;
    matches.reserve(256);

    for (const ParallelShelfFreeBooksEntry &e : entries) {
        bool allInTitle = true;
        bool anyInTitle = false;
        bool matchedAll = true;
        for (const std::string &needle : needles) {
            const bool inTitle = (e.titleNorm.find(needle) != std::string::npos);
            if (inTitle) {
                anyInTitle = true;
            } else {
                allInTitle = false;
                if (e.authorsNorm.find(needle) == std::string::npos) {
                    matchedAll = false;
                    break;
                }
            }
        }
        if (!matchedAll)
            continue;
        const int tier = allInTitle ? 0 : (anyInTitle ? 1 : 2);
        matches.push_back(Scored{ tier, e.id, &e });
    }

    const size_t take = std::min(matches.size(), static_cast<size_t>(limit));
    auto cmp = [](const Scored &a, const Scored &b) {
        if (a.tier != b.tier)
            return a.tier < b.tier;
        return a.id < b.id;
    };
    if (take < matches.size())
        std::partial_sort(matches.begin(), matches.begin() + static_cast<std::ptrdiff_t>(take),
                          matches.end(), cmp);
    else
        std::sort(matches.begin(), matches.end(), cmp);

    results.reserve(take);
    for (size_t i = 0; i < take; ++i)
        results.push_back(matches[i].entry);
    return results;
}

inline QString parallelShelfFreeBooksLookupTitleById(int id)
{
    auto &cache = parallelShelfFreeBooksMemoryCache();
    QMutexLocker lock(&cache.mutex);
    if (!parallelShelfFreeBooksEnsureLoadedLocked(cache, parallelShelfFreeBooksCatalogPath()))
        return QString();
    const auto it = cache.indexById.constFind(id);
    if (it == cache.indexById.constEnd())
        return QString();
    const int idx = it.value();
    if (idx < 0 || static_cast<size_t>(idx) >= cache.entries.size())
        return QString();
    return cache.entries[static_cast<size_t>(idx)].title;
}

// ── Staging path helper ─────────────────────────────────────────────────────

inline QString parallelShelfFreeBooksStagePath(const QString &safeFilename)
{
    if (safeFilename.isEmpty() || safeFilename.contains(QLatin1Char('/'))
            || safeFilename.contains(QLatin1Char('\\')) || safeFilename.contains(QChar(0)))
        return QString();

    return parallelShelfNewStagePath(safeFilename);
}

// ── HTTPS GET with manual redirects, host/DNS checks, streaming & caps ──────

struct ParallelShelfFreeBooksHttpResult {
    bool ok = false;
    int httpStatus = 0;
    bool oversized = false;
    bool notPdf = false;
    QString finalUrl;
    QString contentType;
    QString error;
    QByteArray body;       // populated when destPath is empty
    qint64 bytesWritten = 0;
    QString sha256Hex;
};

class ParallelShelfFreeBooksHttpThread : public QThread
{
public:
    QUrl initialUrl;
    ParallelShelfFreeBooksHostPolicy hostPolicy = ParallelShelfFreeBooksHostPolicy::AnyPublicHttps;
    bool checkDns = true;
    uint64_t maxBytes = kParallelShelfFreeBooksMaxFileBytes;
    int transferTimeoutMs = kParallelShelfFreeBooksDownloadTimeoutMs;
    QDeadlineTimer whole{kParallelShelfFreeBooksWholeTimeoutMs};
    QString destPath;      // if non-empty, stream response to this file
    bool requirePdfHead = false;
    QByteArray acceptHeader;

    ParallelShelfFreeBooksHttpResult res;

protected:
    void run() override
    {
        QNetworkAccessManager nam;
        QUrl current = initialUrl;

        for (int hop = 0; hop <= kParallelShelfFreeBooksMaxRedirects; ++hop) {
            QString hostErr;
            if (!parallelShelfFreeBooksValidateUrlHost(current, hostPolicy, &hostErr)) {
                res.error = hostErr;
                res.finalUrl = current.toString();
                return;
            }
            if (checkDns && !parallelShelfFreeBooksCheckUrlDns(current, &hostErr)) {
                res.error = hostErr;
                res.finalUrl = current.toString();
                return;
            }

            QNetworkRequest req(current);
            req.setHeader(QNetworkRequest::UserAgentHeader,
                          QByteArray(kParallelShelfFreeBooksUserAgent));
            if (!acceptHeader.isEmpty())
                req.setRawHeader("Accept", acceptHeader);
            req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                             QNetworkRequest::ManualRedirectPolicy);
            req.setTransferTimeout(transferTimeoutMs);

            QNetworkReply *reply = nam.get(req);
            QEventLoop loop;
            QFile outFile;
            bool openedFile = false;
            QCryptographicHash hasher(QCryptographicHash::Sha256);
            QByteArray memBuf;
            QByteArray pdfProbe;
            uint64_t received = 0;
            bool oversized = false;
            bool timedOut = false;
            bool writeFailed = false;
            bool notPdf = false;
            bool checkedPdf = false;

            QTimer idleTimer;
            idleTimer.setSingleShot(true);
            QObject::connect(&idleTimer, &QTimer::timeout, reply, [&]() {
                timedOut = true;
                reply->abort();
            });
            // A byte now and then does not keep it going for ever.
            auto waitOn = [&]() {
                idleTimer.start(static_cast<int>(std::min<qint64>(transferTimeoutMs, whole.remainingTime())));
            };
            waitOn();

            auto handleChunk = [&](const QByteArray &chunk) {
                if (chunk.isEmpty() || oversized || writeFailed || notPdf)
                    return;
                waitOn();
                if (received + static_cast<uint64_t>(chunk.size()) > maxBytes) {
                    oversized = true;
                    reply->abort();
                    return;
                }
                if (requirePdfHead && !checkedPdf) {
                    const qsizetype need = 1024 - pdfProbe.size();
                    if (need > 0)
                        pdfProbe.append(chunk.left(need));
                    if (pdfProbe.size() >= 1024) {
                        checkedPdf = true;
                        if (!parallelShelfFreeBooksIsPdfHead(pdfProbe)) {
                            notPdf = true;
                            reply->abort();
                            return;
                        }
                    }
                }
                hasher.addData(chunk);
                received += static_cast<uint64_t>(chunk.size());
                if (!destPath.isEmpty()) {
                    if (!openedFile) {
                        outFile.setFileName(destPath);
                        if (!outFile.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
                            writeFailed = true;
                            reply->abort();
                            return;
                        }
                        openedFile = true;
                    }
                    if (outFile.write(chunk) != chunk.size()) {
                        writeFailed = true;
                        reply->abort();
                        return;
                    }
                } else {
                    memBuf.append(chunk);
                }
            };

            QObject::connect(reply, &QNetworkReply::metaDataChanged, reply, [&]() {
                waitOn();
                const QVariant cl = reply->header(QNetworkRequest::ContentLengthHeader);
                if (cl.isValid()) {
                    const qint64 len = cl.toLongLong();
                    if (len > 0 && static_cast<uint64_t>(len) > maxBytes) {
                        oversized = true;
                        reply->abort();
                    }
                }
            });

            QObject::connect(reply, &QNetworkReply::readyRead, reply, [&]() {
                const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
                if (status >= 300 && status < 400) {
                    reply->readAll(); // discard redirect body
                    return;
                }
                handleChunk(reply->readAll());
            });

            QObject::connect(reply, &QNetworkReply::finished, &loop, [&]() {
                idleTimer.stop();
                const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
                if (!(status >= 300 && status < 400)) {
                    const QByteArray rem = reply->readAll();
                    if (!rem.isEmpty())
                        handleChunk(rem);
                }
                loop.quit();
            });

            loop.exec();

            if (openedFile) {
                if (!writeFailed && !oversized && !notPdf && !timedOut) {
                    if (!outFile.flush() || outFile.error() != QFileDevice::NoError)
                        writeFailed = true;
                }
                outFile.close();
            }

            const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            const QString contentType = reply->header(QNetworkRequest::ContentTypeHeader).toString();
            const QUrl redirTarget = reply->attribute(QNetworkRequest::RedirectionTargetAttribute).toUrl();
            const QNetworkReply::NetworkError netErr = reply->error();
            const QString netErrStr = reply->errorString();
            reply->deleteLater();

            res.httpStatus = status;
            res.finalUrl = current.toString();
            res.contentType = contentType;

            if (status == 301 || status == 302 || status == 303 || status == 307 || status == 308) {
                if (openedFile)
                    QFile::remove(destPath);
                if (hop >= kParallelShelfFreeBooksMaxRedirects) {
                    res.error = QStringLiteral("Too many redirects.");
                    return;
                }
                if (redirTarget.isEmpty()) {
                    res.error = QStringLiteral("Redirect had no target address.");
                    return;
                }
                current = current.resolved(redirTarget);
                continue;
            }

            if (notPdf) {
                if (openedFile) QFile::remove(destPath);
                res.notPdf = true;
                res.error = QStringLiteral("This link gives a web page, not a PDF.");
                return;
            }
            if (oversized) {
                if (openedFile) QFile::remove(destPath);
                res.oversized = true;
                res.error = QStringLiteral("This file is too large.");
                return;
            }
            if (timedOut) {
                if (openedFile) QFile::remove(destPath);
                res.error = QStringLiteral("The download timed out.");
                return;
            }
            if (writeFailed) {
                if (openedFile) QFile::remove(destPath);
                res.error = QStringLiteral("Could not write the downloaded file.");
                return;
            }
            if (netErr != QNetworkReply::NoError || status < 200 || status >= 300) {
                if (openedFile) QFile::remove(destPath);
                if (status > 0)
                    res.error = QStringLiteral("Server returned HTTP %1.").arg(status);
                else
                    res.error = netErrStr.isEmpty()
                        ? QStringLiteral("Network request failed.")
                        : netErrStr;
                return;
            }

            if (requirePdfHead && !parallelShelfFreeBooksIsPdfHead(pdfProbe)) {
                if (openedFile) QFile::remove(destPath);
                res.notPdf = true;
                res.error = QStringLiteral("This link gives a web page, not a PDF.");
                return;
            }

            res.ok = true;
            res.bytesWritten = static_cast<qint64>(received);
            res.sha256Hex = QString::fromLatin1(hasher.result().toHex());
            if (destPath.isEmpty())
                res.body = std::move(memBuf);
            return;
        }

        res.error = QStringLiteral("Too many redirects.");
    }
};

inline ParallelShelfFreeBooksHttpResult parallelShelfFreeBooksHttpGet(
    const QUrl &url,
    ParallelShelfFreeBooksHostPolicy hostPolicy,
    uint64_t maxBytes,
    int timeoutMs,
    const QString &destPath = QString(),
    bool requirePdfHead = false,
    const QByteArray &acceptHeader = QByteArray(),
    bool checkDns = true,
    QDeadlineTimer whole = QDeadlineTimer(kParallelShelfFreeBooksWholeTimeoutMs))
{
    ParallelShelfFreeBooksHttpThread worker;
    worker.initialUrl = url;
    worker.hostPolicy = hostPolicy;
    worker.checkDns = checkDns;
    worker.maxBytes = maxBytes;
    worker.transferTimeoutMs = timeoutMs;
    worker.whole = whole;
    worker.destPath = destPath;
    worker.requirePdfHead = requirePdfHead;
    worker.acceptHeader = acceptHeader;
    worker.start();
    worker.wait();
    return worker.res;
}

// ── OpenAlex JSON parsing (pure, offline-testable) ──────────────────────────

inline QJsonObject parallelShelfFreeBooksParseOpenAlexWork(const QString &normalizedDoi,
                                                           const QByteArray &jsonBytes,
                                                           QString *errOut = nullptr)
{
    QJsonParseError jerr;
    const QJsonDocument doc = QJsonDocument::fromJson(jsonBytes, &jerr);
    if (jerr.error != QJsonParseError::NoError || !doc.isObject()) {
        if (errOut) *errOut = QStringLiteral("Could not read the answer from OpenAlex.");
        return QJsonObject();
    }
    const QJsonObject obj = doc.object();

    const QString title = parallelShelfFreeBooksCleanField(obj.value(QStringLiteral("title")).toString());
    const int year = obj.value(QStringLiteral("publication_year")).toInt(0);

    // Authors: first 3 names, then "et al."
    QStringList names;
    const QJsonArray authorships = obj.value(QStringLiteral("authorships")).toArray();
    for (const QJsonValue &av : authorships) {
        if (!av.isObject()) continue;
        const QJsonObject ao = av.toObject();
        QString name = parallelShelfFreeBooksCleanField(
            ao.value(QStringLiteral("author")).toObject().value(QStringLiteral("display_name")).toString());
        if (name.isEmpty())
            name = parallelShelfFreeBooksCleanField(ao.value(QStringLiteral("raw_author_name")).toString());
        if (!name.isEmpty())
            names.append(name);
    }
    QString authorsStr;
    if (names.size() <= 3) {
        authorsStr = names.join(QStringLiteral(", "));
    } else {
        authorsStr = names.mid(0, 3).join(QStringLiteral(", ")) + QStringLiteral(" et al.");
    }

    const QJsonObject oa = obj.value(QStringLiteral("open_access")).toObject();
    const bool isOa = oa.value(QStringLiteral("is_oa")).toBool(false);
    const QJsonObject bestLoc = obj.value(QStringLiteral("best_oa_location")).toObject();
    const QJsonArray locations = obj.value(QStringLiteral("locations")).toArray();

    QStringList pdfUrlList;
    QSet<QString> seenPdf;
    auto addPdfUrl = [&](const QString &rawUrl) {
        const QString trimmed = rawUrl.trimmed();
        if (trimmed.isEmpty() || seenPdf.contains(trimmed))
            return;
        const QUrl u(trimmed);
        if (!parallelShelfFreeBooksValidateUrlHost(u, ParallelShelfFreeBooksHostPolicy::AnyPublicHttps))
            return;
        seenPdf.insert(trimmed);
        pdfUrlList.append(trimmed);
    };

    addPdfUrl(bestLoc.value(QStringLiteral("pdf_url")).toString());
    addPdfUrl(oa.value(QStringLiteral("oa_url")).toString());
    for (const QJsonValue &lv : locations) {
        if (!lv.isObject()) continue;
        addPdfUrl(lv.toObject().value(QStringLiteral("pdf_url")).toString());
    }

    QString landingUrl;
    auto tryLanding = [&](const QString &rawUrl) {
        if (!landingUrl.isEmpty())
            return;
        const QString trimmed = rawUrl.trimmed();
        if (trimmed.isEmpty())
            return;
        const QUrl u(trimmed);
        if (u.isValid() && u.scheme().toLower() == QLatin1String("https") && !u.host().isEmpty())
            landingUrl = trimmed;
    };
    tryLanding(bestLoc.value(QStringLiteral("landing_page_url")).toString());
    for (const QJsonValue &lv : locations) {
        if (!lv.isObject()) continue;
        tryLanding(lv.toObject().value(QStringLiteral("landing_page_url")).toString());
    }
    if (landingUrl.isEmpty() && !normalizedDoi.isEmpty())
        landingUrl = QStringLiteral("https://doi.org/") + normalizedDoi;

    QJsonArray pdfUrls;
    for (const QString &u : pdfUrlList)
        pdfUrls.append(u);

    QJsonObject res;
    res.insert(QStringLiteral("doi"), normalizedDoi);
    res.insert(QStringLiteral("title"), title);
    res.insert(QStringLiteral("authors"), authorsStr);
    res.insert(QStringLiteral("year"), year);
    res.insert(QStringLiteral("isOa"), isOa);
    res.insert(QStringLiteral("pdfUrls"), pdfUrls);
    res.insert(QStringLiteral("landingUrl"), landingUrl);
    return res;
}

// ── Internet Archive helpers (pure, offline-testable) ───────────────────────

// IA identifiers: ASCII letters, digits, '.', '_' and '-', 1-100 characters. Checked before any
// request, because the identifier becomes a URL path segment ("." and ".." are refused too).
inline bool parallelShelfFreeBooksValidateArchiveId(const QString &raw)
{
    if (raw.isEmpty() || raw.size() > kParallelShelfFreeBooksArchiveMaxIdChars)
        return false;
    for (int i = 0; i < raw.size(); ++i) {
        const ushort u = raw.at(i).unicode();
        const bool fine = (u >= 'a' && u <= 'z') || (u >= 'A' && u <= 'Z') || (u >= '0' && u <= '9')
            || u == '.' || u == '_' || u == '-';
        if (!fine)
            return false;
    }
    return raw != QLatin1String(".") && raw != QLatin1String("..");
}

// Newest publication year searched. A book is public domain in the USA from 1 January of the
// 96th year after it was published, so this is the current year - 96 (1930 in 2026).
// Known limit: the Internet Archive's `year` field is catalogue data and sometimes wrong (the
// year of a reprint or of the scan, or a typo), so a listed book can be newer than this, and an
// old book with a wrong year is missed.
inline int parallelShelfFreeBooksArchiveCutoffYear(int currentYear = 0)
{
    if (currentYear <= 0)
        currentYear = QDate::currentDate().year();
    return currentYear - 96;
}

// The user's words for the Lucene query: control characters dropped, spaces collapsed, at most
// 200 characters, each Lucene special character (+ - & | ! ( ) { } [ ] ^ " ~ * ? : \ /) escaped
// with a backslash, and the bare operators AND / OR / NOT lowercased so they stay plain words.
inline QString parallelShelfFreeBooksArchiveEscapeWords(const QString &raw)
{
    QString clean = parallelShelfFreeBooksCleanField(raw);
    if (clean.size() > kParallelShelfFreeBooksArchiveMaxQueryChars)
        clean = clean.left(kParallelShelfFreeBooksArchiveMaxQueryChars).trimmed();
    static const QString kSpecials = QStringLiteral("+-&|!(){}[]^\"~*?:\\/");
    QStringList words;
    const QStringList parts = clean.split(QLatin1Char(' '), Qt::SkipEmptyParts);
    for (const QString &part : parts) {
        if (part == QLatin1String("AND") || part == QLatin1String("OR") || part == QLatin1String("NOT")) {
            words.append(part.toLower());
            continue;
        }
        QString w;
        w.reserve(part.size() * 2);
        for (int i = 0; i < part.size(); ++i) {
            const QChar c = part.at(i);
            if (kSpecials.contains(c))
                w.append(QLatin1Char('\\'));
            w.append(c);
        }
        words.append(w);
    }
    return words.join(QLatin1Char(' '));
}

// q for advancedsearch.php: the user's words, scanned books only, published in or before the
// cutoff year, and no lending-only items. Empty when there are no words to search.
inline QString parallelShelfFreeBooksArchiveSearchQuery(const QString &userWords, int cutoffYear)
{
    const QString words = parallelShelfFreeBooksArchiveEscapeWords(userWords);
    if (words.isEmpty())
        return QString();
    return QStringLiteral("(") + words
        + QStringLiteral(") AND mediatype:texts AND year:[1000 TO ")
        + QString::number(cutoffYear)
        + QStringLiteral("] AND NOT access-restricted-item:true");
}

inline int parallelShelfFreeBooksArchiveRows(const QString &limitStr)
{
    int rows = kParallelShelfFreeBooksArchiveRowsDefault;
    bool okInt = false;
    const int parsed = limitStr.trimmed().toInt(&okInt);
    if (okInt && parsed > 0)
        rows = qMin(parsed, kParallelShelfFreeBooksArchiveRowsMax);
    return rows;
}

// The search URL. Every key and value is percent-encoded here (QUrlQuery would leave '+' bare,
// which the server reads as a space), so a '&', '#' or '+' typed by the user cannot split or
// change the query.
inline QUrl parallelShelfFreeBooksArchiveSearchUrl(const QString &q, int rows)
{
    auto enc = [](const QString &s) { return QString::fromLatin1(QUrl::toPercentEncoding(s)); };
    QStringList parts;
    parts.append(QStringLiteral("q=") + enc(q));
    static const char *const kFields[] = { "identifier", "title", "creator", "year", "language", "downloads", "format" };
    for (const char *f : kFields)
        parts.append(enc(QStringLiteral("fl[]")) + QLatin1Char('=') + enc(QString::fromLatin1(f)));
    parts.append(enc(QStringLiteral("sort[]")) + QLatin1Char('=') + enc(QStringLiteral("downloads desc")));
    parts.append(QStringLiteral("rows=")
                 + QString::number(qBound(1, rows, kParallelShelfFreeBooksArchiveRowsMax)));
    parts.append(QStringLiteral("output=json"));
    QUrl url(QStringLiteral("https://archive.org/advancedsearch.php"));
    url.setQuery(parts.join(QLatin1Char('&')), QUrl::StrictMode);
    return url;
}

// IA metadata fields can be a string, a number or an array of strings.
inline QStringList parallelShelfFreeBooksJsonTextList(const QJsonValue &v)
{
    QStringList out;
    if (v.isString()) {
        out.append(v.toString());
    } else if (v.isDouble()) {
        out.append(QString::number(v.toDouble(), 'g', 15));
    } else if (v.isArray()) {
        const QJsonArray arr = v.toArray();
        for (const QJsonValue &item : arr) {
            if (item.isString())
                out.append(item.toString());
        }
    }
    return out;
}

inline QString parallelShelfFreeBooksJsonText(const QJsonValue &v)
{
    const QStringList list = parallelShelfFreeBooksJsonTextList(v);
    return list.isEmpty() ? QString() : list.first();
}

// A year from a number (1894) or the first four digits in a string ("1894", "c1909", "1922-01-01").
inline int parallelShelfFreeBooksJsonYear(const QJsonValue &v)
{
    if (v.isDouble()) {
        const double d = v.toDouble();
        return (d >= 1000 && d <= 9999) ? int(d) : 0;
    }
    static const QRegularExpression kYearRe(QStringLiteral("(?<![0-9])([0-9]{4})(?![0-9])"));
    const QRegularExpressionMatch m = kYearRe.match(parallelShelfFreeBooksJsonText(v));
    if (!m.hasMatch())
        return 0;
    const int y = m.captured(1).toInt();
    return (y >= 1000 && y <= 9999) ? y : 0;
}

inline qint64 parallelShelfFreeBooksJsonInt64(const QJsonValue &v)
{
    if (v.isDouble()) {
        const double d = v.toDouble();
        return (d >= 0 && d < 9.0e15) ? qint64(d) : -1;
    }
    if (v.isString()) {
        bool okNum = false;
        const qint64 n = v.toString().trimmed().toLongLong(&okNum);
        return (okNum && n >= 0) ? n : -1;
    }
    return -1;
}

// true, "true", "yes", "1" or a non-zero number.
inline bool parallelShelfFreeBooksJsonTruthy(const QJsonValue &v)
{
    if (v.isBool())
        return v.toBool();
    if (v.isDouble())
        return v.toDouble() != 0;
    if (v.isString()) {
        const QString s = v.toString().trimmed().toLower();
        return s == QLatin1String("true") || s == QLatin1String("yes") || s == QLatin1String("1");
    }
    if (v.isArray())
        return parallelShelfFreeBooksJsonTruthy(QJsonValue(parallelShelfFreeBooksJsonText(v)));
    return false;
}

inline bool parallelShelfFreeBooksIsLowerHex(const QString &s, int len)
{
    if (s.size() != len)
        return false;
    for (int i = 0; i < s.size(); ++i) {
        const ushort u = s.at(i).unicode();
        if (!((u >= '0' && u <= '9') || (u >= 'a' && u <= 'f')))
            return false;
    }
    return true;
}

inline QString parallelShelfFreeBooksArchiveAuthors(const QJsonValue &creator)
{
    QStringList names;
    const QStringList raw = parallelShelfFreeBooksJsonTextList(creator);
    for (const QString &r : raw) {
        const QString name = parallelShelfFreeBooksCleanField(r);
        if (!name.isEmpty() && !names.contains(name))
            names.append(name);
    }
    return names.join(QStringLiteral("; "));
}

// Rank usable Internet Archive PDF formats: 0 = Text PDF, 1 = Additional Text PDF,
// 2 = Image Container PDF, -1 = not a usable PDF format.
inline int parallelShelfFreeBooksArchivePdfRank(const QString &format)
{
    if (format == QLatin1String("Text PDF")) return 0;
    if (format == QLatin1String("Additional Text PDF")) return 1;
    if (format == QLatin1String("Image Container PDF")) return 2;
    return -1;
}

// A relative filename from archive.org metadata that is safe to append to
// https://archive.org/download/<id>/ (no leading slash, no backslashes, no empty/./.. segments,
// no control characters).
inline bool parallelShelfFreeBooksArchiveSafeFileName(const QString &name)
{
    if (name.isEmpty() || name.size() > 512)
        return false;
    if (name.startsWith(QLatin1Char('/')))
        return false;
    for (int i = 0; i < name.size(); ++i) {
        const ushort u = name.at(i).unicode();
        if (u < 0x20 || u == 0x7f || u == '\\')
            return false;
    }
    const QStringList segs = name.split(QLatin1Char('/'));
    for (const QString &seg : segs) {
        if (seg.isEmpty() || seg == QLatin1String(".") || seg == QLatin1String(".."))
            return false;
    }
    return true;
}

// Build https://archive.org/download/<id>/<remoteName> with each path segment percent-encoded.
inline QUrl parallelShelfFreeBooksArchiveDownloadUrl(const QString &id, const QString &remoteName)
{
    if (!parallelShelfFreeBooksValidateArchiveId(id)
            || !parallelShelfFreeBooksArchiveSafeFileName(remoteName))
        return QUrl();
    const QStringList segs = remoteName.split(QLatin1Char('/'));
    QStringList encoded;
    encoded.reserve(segs.size());
    for (const QString &seg : segs)
        encoded.append(QString::fromLatin1(QUrl::toPercentEncoding(seg)));
    const QByteArray raw = (QStringLiteral("https://archive.org/download/") + id
                            + QLatin1Char('/') + encoded.join(QLatin1Char('/'))).toLatin1();
    return QUrl::fromEncoded(raw, QUrl::StrictMode);
}

inline QString parallelShelfFreeBooksArchiveTooBigMessage(qint64 bytes)
{
    const qint64 mb = qMax<qint64>(1, (bytes + 500000) / 1000000);
    return QStringLiteral("This book is too big to get (%1 MB).").arg(mb);
}

// Rows from an advancedsearch.php answer: {id, title, authors, year, language, downloads, format}.
// Rows with a bad identifier, no title, a year after the cutoff, or no usable EPUB/PDF format
// are dropped.
inline QJsonArray parallelShelfFreeBooksParseArchiveSearch(const QByteArray &jsonBytes,
                                                           int cutoffYear,
                                                           bool *okOut = nullptr,
                                                           QString *errOut = nullptr)
{
    if (okOut) *okOut = false;
    QJsonParseError jerr;
    const QJsonDocument doc = QJsonDocument::fromJson(jsonBytes, &jerr);
    const QJsonValue docs = doc.object().value(QStringLiteral("response"))
        .toObject().value(QStringLiteral("docs"));
    if (jerr.error != QJsonParseError::NoError || !doc.isObject() || !docs.isArray()) {
        if (errOut) *errOut = QStringLiteral("Could not read the answer from the Internet Archive.");
        return QJsonArray();
    }

    QJsonArray out;
    QSet<QString> seen;
    const QJsonArray list = docs.toArray();
    for (const QJsonValue &dv : list) {
        if (!dv.isObject())
            continue;
        const QJsonObject d = dv.toObject();
        const QString id = d.value(QStringLiteral("identifier")).toString();
        if (!parallelShelfFreeBooksValidateArchiveId(id) || seen.contains(id))
            continue;
        const QString title = parallelShelfFreeBooksCleanDisplayTitle(
            parallelShelfFreeBooksJsonText(d.value(QStringLiteral("title"))));
        if (title.isEmpty())
            continue;
        const int year = parallelShelfFreeBooksJsonYear(d.value(QStringLiteral("year")));
        if (year > cutoffYear)
            continue; // the query already asks for this; never list a newer book
        const QStringList formats = parallelShelfFreeBooksJsonTextList(d.value(QStringLiteral("format")));
        bool hasEpub = false;
        bool hasPdf = false;
        for (const QString &fmt : formats) {
            if (fmt == QLatin1String("EPUB"))
                hasEpub = true;
            else if (parallelShelfFreeBooksArchivePdfRank(fmt) >= 0)
                hasPdf = true;
        }
        if (!hasEpub && !hasPdf)
            continue; // leave out items with no usable plain EPUB or PDF (e.g. only LCP Encrypted EPUB)
        const qint64 downloads = parallelShelfFreeBooksJsonInt64(d.value(QStringLiteral("downloads")));

        QJsonObject row;
        row.insert(QStringLiteral("id"), id);
        row.insert(QStringLiteral("title"), title);
        row.insert(QStringLiteral("authors"),
                   parallelShelfFreeBooksArchiveAuthors(d.value(QStringLiteral("creator"))));
        row.insert(QStringLiteral("year"), year);
        row.insert(QStringLiteral("language"), parallelShelfFreeBooksCleanField(
            parallelShelfFreeBooksJsonText(d.value(QStringLiteral("language")))).left(24));
        row.insert(QStringLiteral("downloads"), static_cast<double>(downloads > 0 ? downloads : 0));
        row.insert(QStringLiteral("format"), hasEpub ? QStringLiteral("epub") : QStringLiteral("pdf"));
        out.append(row);
        seen.insert(id);
        if (out.size() >= kParallelShelfFreeBooksArchiveRowsMax)
            break;
    }
    if (okOut) *okOut = true;
    return out;
}

inline QJsonObject parallelShelfFreeBooksArchiveFileInfo(const QJsonObject &f)
{
    QString md5 = f.value(QStringLiteral("md5")).toString().trimmed().toLower();
    QString sha1 = f.value(QStringLiteral("sha1")).toString().trimmed().toLower();
    if (!parallelShelfFreeBooksIsLowerHex(md5, 32)) md5.clear();
    if (!parallelShelfFreeBooksIsLowerHex(sha1, 40)) sha1.clear();
    QJsonObject o;
    o.insert(QStringLiteral("name"), f.value(QStringLiteral("name")).toString());
    o.insert(QStringLiteral("size"),
             static_cast<double>(parallelShelfFreeBooksJsonInt64(f.value(QStringLiteral("size")))));
    o.insert(QStringLiteral("md5"), md5);
    o.insert(QStringLiteral("sha1"), sha1);
    return o;
}

// Book details and its picked file from an archive.org/metadata/<id> answer:
// {id, title, authors, year, epub?: {name, size, md5, sha1}, pdf?: {...},
//  picked?: {format, name, size, md5, sha1}, tooBig?: true, oversizedBytes?: N, note}.
// EPUB: any non-private file with format exactly "EPUB" (never "LCP Encrypted EPUB"), preferring
// "<id>.epub". PDF: any non-private "Text PDF", else "Additional Text PDF", else
// "Image Container PDF", preferring "<id>.pdf" within the same format. Never picks a file over
// kParallelShelfFreeBooksMaxFileBytes (300 MB). Prefers a smaller fitting PDF when EPUB > 60 MB.
// Refuses lending-only (access-restricted-item) and dark items.
inline QJsonObject parallelShelfFreeBooksParseArchiveMetadata(const QString &id,
                                                              const QByteArray &jsonBytes,
                                                              QString *errOut = nullptr)
{
    if (!parallelShelfFreeBooksValidateArchiveId(id)) {
        if (errOut) *errOut = QStringLiteral("That is not a valid Internet Archive identifier.");
        return QJsonObject();
    }
    QJsonParseError jerr;
    const QJsonDocument doc = QJsonDocument::fromJson(jsonBytes, &jerr);
    if (jerr.error != QJsonParseError::NoError || !doc.isObject()) {
        if (errOut) *errOut = QStringLiteral("Could not read the answer from the Internet Archive.");
        return QJsonObject();
    }
    const QJsonObject root = doc.object();
    if (parallelShelfFreeBooksJsonTruthy(root.value(QStringLiteral("is_dark")))) {
        if (errOut) *errOut = QStringLiteral("This book is not available on the Internet Archive.");
        return QJsonObject();
    }
    const QJsonObject meta = root.value(QStringLiteral("metadata")).toObject();
    const QJsonValue filesValue = root.value(QStringLiteral("files"));
    if (meta.isEmpty() || !filesValue.isArray()) {
        // archive.org answers {} for an identifier it does not have.
        if (errOut) *errOut = QStringLiteral("No book with this identifier was found on the Internet Archive.");
        return QJsonObject();
    }
    const QString metaId = parallelShelfFreeBooksJsonText(meta.value(QStringLiteral("identifier")));
    if (!metaId.isEmpty() && metaId != id) {
        if (errOut) *errOut = QStringLiteral("The Internet Archive answered with a different book.");
        return QJsonObject();
    }
    if (parallelShelfFreeBooksJsonTruthy(meta.value(QStringLiteral("access-restricted-item")))) {
        if (errOut) *errOut = QStringLiteral("This book is lending-only on the Internet Archive, so it cannot be downloaded.");
        return QJsonObject();
    }

    QString title = parallelShelfFreeBooksCleanDisplayTitle(
        parallelShelfFreeBooksJsonText(meta.value(QStringLiteral("title"))));
    if (title.isEmpty())
        title = id;
    int year = parallelShelfFreeBooksJsonYear(meta.value(QStringLiteral("year")));
    if (year == 0)
        year = parallelShelfFreeBooksJsonYear(meta.value(QStringLiteral("date")));

    const QString epubName = id + QStringLiteral(".epub");
    const QString pdfName = id + QStringLiteral(".pdf");

    struct PickCand {
        bool have = false;
        int rank = 99;
        bool exactName = false;
        bool notBw = false;
        bool hasSha1 = false;
        qint64 size = -1;
        QJsonObject info;
    };
    auto better = [](const PickCand &cand, const PickCand &best) {
        if (!best.have) return true;
        if (cand.rank != best.rank) return cand.rank < best.rank;
        if (cand.exactName != best.exactName) return cand.exactName;
        if (cand.notBw != best.notBw) return cand.notBw;
        if (cand.hasSha1 != best.hasSha1) return cand.hasSha1;
        return false;
    };

    PickCand bestEpub;
    PickCand bestPdf;
    qint64 smallestOversized = 0;

    const QJsonArray files = filesValue.toArray();
    for (const QJsonValue &fv : files) {
        if (!fv.isObject())
            continue;
        const QJsonObject f = fv.toObject();
        if (parallelShelfFreeBooksJsonTruthy(f.value(QStringLiteral("private"))))
            continue;
        const QString name = f.value(QStringLiteral("name")).toString();
        if (!parallelShelfFreeBooksArchiveSafeFileName(name))
            continue;
        const QString format = f.value(QStringLiteral("format")).toString();
        const bool isEpub = (format == QLatin1String("EPUB"));
        const int pdfRank = isEpub ? -1 : parallelShelfFreeBooksArchivePdfRank(format);
        if (!isEpub && pdfRank < 0)
            continue;

        const QJsonObject info = parallelShelfFreeBooksArchiveFileInfo(f);
        const qint64 sz = parallelShelfFreeBooksJsonInt64(f.value(QStringLiteral("size")));
        if (sz > 0 && static_cast<uint64_t>(sz) > kParallelShelfFreeBooksMaxFileBytes) {
            if (smallestOversized == 0 || sz < smallestOversized)
                smallestOversized = sz;
            continue;
        }

        PickCand cand;
        cand.have = true;
        cand.rank = isEpub ? 0 : pdfRank;
        cand.exactName = isEpub ? (name == epubName) : (name == pdfName);
        cand.notBw = isEpub ? true : !name.endsWith(QLatin1String("_bw.pdf"), Qt::CaseInsensitive);
        cand.hasSha1 = !info.value(QStringLiteral("sha1")).toString().isEmpty();
        cand.size = sz;
        cand.info = info;

        if (isEpub) {
            if (better(cand, bestEpub))
                bestEpub = cand;
        } else {
            if (better(cand, bestPdf))
                bestPdf = cand;
        }
    }

    QJsonObject picked;
    if (bestEpub.have && bestPdf.have) {
        const bool epubHugeAndPdfSmaller = bestEpub.size > 0
            && static_cast<uint64_t>(bestEpub.size) > kParallelShelfFreeBooksArchiveEpubPreferPdfBytes
            && bestPdf.size > 0
            && bestPdf.size < bestEpub.size;
        if (epubHugeAndPdfSmaller) {
            picked = bestPdf.info;
            picked.insert(QStringLiteral("format"), QStringLiteral("pdf"));
        } else {
            picked = bestEpub.info;
            picked.insert(QStringLiteral("format"), QStringLiteral("epub"));
        }
    } else if (bestEpub.have) {
        picked = bestEpub.info;
        picked.insert(QStringLiteral("format"), QStringLiteral("epub"));
    } else if (bestPdf.have) {
        picked = bestPdf.info;
        picked.insert(QStringLiteral("format"), QStringLiteral("pdf"));
    }

    QString note;
    bool tooBig = false;
    if (picked.isEmpty()) {
        if (smallestOversized > 0) {
            tooBig = true;
            note = parallelShelfFreeBooksArchiveTooBigMessage(smallestOversized);
        } else {
            note = QStringLiteral("This book has no EPUB or PDF copy on the Internet Archive.");
        }
    } else if (!bestEpub.have) {
        note = QStringLiteral("This book has no EPUB copy on the Internet Archive.");
    } else if (!bestPdf.have) {
        note = QStringLiteral("This book has no PDF copy on the Internet Archive.");
    }

    QJsonObject out;
    out.insert(QStringLiteral("id"), id);
    out.insert(QStringLiteral("title"), title);
    out.insert(QStringLiteral("authors"),
               parallelShelfFreeBooksArchiveAuthors(meta.value(QStringLiteral("creator"))));
    out.insert(QStringLiteral("year"), year);
    if (bestEpub.have)
        out.insert(QStringLiteral("epub"), bestEpub.info);
    if (bestPdf.have)
        out.insert(QStringLiteral("pdf"), bestPdf.info);
    if (!picked.isEmpty())
        out.insert(QStringLiteral("picked"), picked);
    if (tooBig) {
        out.insert(QStringLiteral("tooBig"), true);
        out.insert(QStringLiteral("oversizedBytes"), static_cast<double>(smallestOversized));
    }
    out.insert(QStringLiteral("note"), note);
    return out;
}

inline QString parallelShelfFreeBooksFileSha1Hex(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return QString();
    QCryptographicHash hash(QCryptographicHash::Sha1);
    if (!hash.addData(&f))
        return QString();
    return QString::fromLatin1(hash.result().toHex());
}

// A downloaded Internet Archive file must match the SHA-1 in the item's metadata, then pass the
// same EPUB / PDF checks the other free-book downloads get.
inline bool parallelShelfFreeBooksCheckArchiveFile(const QString &path,
                                                   const QJsonObject &fileInfo,
                                                   bool isEpub,
                                                   QString *errOut = nullptr)
{
    const QString want = fileInfo.value(QStringLiteral("sha1")).toString().trimmed().toLower();
    if (!parallelShelfFreeBooksIsLowerHex(want, 40)) {
        if (errOut) *errOut = QStringLiteral("The Internet Archive lists no checksum for this file, so it was not kept.");
        return false;
    }
    const QString got = parallelShelfFreeBooksFileSha1Hex(path);
    if (got.isEmpty() || got != want) {
        if (errOut) *errOut = QStringLiteral("The downloaded file did not match the Internet Archive's checksum, so it was not kept.");
        return false;
    }
    if (isEpub) {
        if (!parallelShelfFreeBooksValidateEpubFile(path)) {
            if (errOut) *errOut = QStringLiteral("The downloaded EPUB was not valid.");
            return false;
        }
        return true;
    }
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly) || !parallelShelfFreeBooksIsPdfHead(f.read(1024))) {
        if (errOut) *errOut = QStringLiteral("The downloaded PDF was not valid.");
        return false;
    }
    return true;
}

// A cover picture as a data URL the view can show and share: JPEG (what archive.org/services/img
// sends) or PNG, 24 bytes to 400000 bytes. Anything else gives "".
inline QString parallelShelfFreeBooksImageDataUrl(const QByteArray &bytes,
                                                  uint64_t maxBytes = kParallelShelfFreeBooksArchiveMaxCoverBytes)
{
    if (bytes.size() < 24 || static_cast<uint64_t>(bytes.size()) > maxBytes)
        return QString();
    const uchar *p = reinterpret_cast<const uchar *>(bytes.constData());
    if (p[0] == 0xFF && p[1] == 0xD8 && p[2] == 0xFF)
        return QStringLiteral("data:image/jpeg;base64,") + QString::fromLatin1(bytes.toBase64());
    if (bytes.startsWith(QByteArray("\x89PNG\r\n\x1a\n", 8)))
        return QStringLiteral("data:image/png;base64,") + QString::fromLatin1(bytes.toBase64());
    return QString();
}

// ── Public core entry points ────────────────────────────────────────────────

inline QJsonObject parallelShelfFreeCatalogStatus()
{
    const ParallelShelfFreeBooksCatalogStatus st =
        parallelShelfFreeBooksReadCatalogHeader(parallelShelfFreeBooksCatalogPath());
    QJsonObject o;
    o.insert(QStringLiteral("have"), st.have);
    o.insert(QStringLiteral("rows"), st.rows);
    o.insert(QStringLiteral("fetchedAt"), static_cast<double>(st.fetchedAt));
    return o;
}

inline QJsonObject parallelShelfFreeCatalogUpdate(const QString &forceStr, QString *errOut = nullptr)
{
    const QString f = forceStr.trimmed().toLower();
    const bool force = (f == QLatin1String("1") || f == QLatin1String("true") || f == QLatin1String("yes"));

    const QString cachePath = parallelShelfFreeBooksCatalogPath();
    if (cachePath.isEmpty()) {
        if (errOut) *errOut = QStringLiteral("Could not access the Parallel Shelf data folder.");
        return QJsonObject();
    }

    const qint64 now = QDateTime::currentSecsSinceEpoch();
    const ParallelShelfFreeBooksCatalogStatus existing = parallelShelfFreeBooksReadCatalogHeader(cachePath);
    if (!force && existing.have && existing.rows > 0
            && existing.fetchedAt > 0 && (now - existing.fetchedAt) < kParallelShelfFreeBooksCatalogTtlSecs) {
        QJsonObject res;
        res.insert(QStringLiteral("rows"), existing.rows);
        res.insert(QStringLiteral("fetchedAt"), static_cast<double>(existing.fetchedAt));
        return res;
    }

    const ParallelShelfFreeBooksHttpResult http = parallelShelfFreeBooksHttpGet(
        QUrl(QString::fromLatin1(kParallelShelfFreeBooksCatalogUrl)),
        ParallelShelfFreeBooksHostPolicy::GutenbergOnly,
        kParallelShelfFreeBooksMaxGzBytes,
        kParallelShelfFreeBooksDownloadTimeoutMs);
    if (!http.ok) {
        if (errOut) {
            *errOut = http.error.isEmpty()
                ? QStringLiteral("Could not download the Project Gutenberg catalog.")
                : QStringLiteral("Could not download the Project Gutenberg catalog: %1").arg(http.error);
        }
        return QJsonObject();
    }

    QByteArray csvBytes;
    QString gzErr;
    if (!parallelShelfFreeBooksGunzip(http.body, &csvBytes, &gzErr)) {
        if (errOut) *errOut = gzErr.isEmpty() ? QStringLiteral("Could not unpack the Project Gutenberg catalog.") : gzErr;
        return QJsonObject();
    }

    const std::vector<ParallelShelfFreeBooksEntry> entries =
        parallelShelfFreeBooksParseGutenbergCsv(csvBytes);
    if (entries.empty()) {
        if (errOut) *errOut = QStringLiteral("The Project Gutenberg catalog was empty.");
        return QJsonObject();
    }

    const qint64 fetchedAt = QDateTime::currentSecsSinceEpoch();
    QString writeErr;
    if (!parallelShelfFreeBooksWriteCatalogTsv(cachePath, entries, fetchedAt, &writeErr)) {
        if (errOut) *errOut = writeErr.isEmpty() ? QStringLiteral("Could not save the catalog cache.") : writeErr;
        return QJsonObject();
    }

    parallelShelfFreeBooksClearMemoryCache();

    QJsonObject res;
    res.insert(QStringLiteral("rows"), static_cast<int>(entries.size()));
    res.insert(QStringLiteral("fetchedAt"), static_cast<double>(fetchedAt));
    return res;
}

inline QJsonArray parallelShelfFreeCatalogSearch(const QString &query,
                                                 const QString &limitStr,
                                                 bool *okOut = nullptr,
                                                 QString *errOut = nullptr)
{
    int limit = kParallelShelfFreeBooksSearchLimitDefault;
    const QString limTrim = limitStr.trimmed();
    if (!limTrim.isEmpty()) {
        bool okInt = false;
        const int parsed = limTrim.toInt(&okInt);
        if (okInt && parsed > 0)
            limit = qMin(parsed, kParallelShelfFreeBooksSearchLimitMax);
    }

    auto &cache = parallelShelfFreeBooksMemoryCache();
    QMutexLocker lock(&cache.mutex);
    if (!parallelShelfFreeBooksEnsureLoadedLocked(cache, parallelShelfFreeBooksCatalogPath(), errOut)) {
        if (okOut) *okOut = false;
        return QJsonArray();
    }

    const auto hits = parallelShelfFreeBooksSearchEntries(cache.entries, query, limit);
    QJsonArray arr;
    for (const ParallelShelfFreeBooksEntry *e : hits) {
        QJsonObject row;
        row.insert(QStringLiteral("id"), e->id);
        row.insert(QStringLiteral("title"), e->title);
        row.insert(QStringLiteral("authors"), e->authors);
        row.insert(QStringLiteral("language"), e->language);
        row.insert(QStringLiteral("issued"), e->issued);
        arr.append(row);
    }
    if (okOut) *okOut = true;
    return arr;
}

inline QJsonObject parallelShelfFetchGutenbergToDir(const QString &rawId, QString *errOut = nullptr)
{
    int id = 0;
    if (!parallelShelfFreeBooksValidateId(rawId, &id)) {
        if (errOut) *errOut = QStringLiteral("Invalid Project Gutenberg book number.");
        return QJsonObject();
    }

    const QString idStr = QString::number(id);
    const QString title = parallelShelfFreeBooksLookupTitleById(id);

    struct Candidate {
        QString url;
        QString ext;
        QString contentType;
        bool isEpub;
    };
    const Candidate candidates[3] = {
        {
            QStringLiteral("https://www.gutenberg.org/cache/epub/%1/pg%1-images-3.epub").arg(idStr),
            QStringLiteral("epub"),
            QStringLiteral("application/epub+zip"),
            true
        },
        {
            QStringLiteral("https://www.gutenberg.org/cache/epub/%1/pg%1.epub").arg(idStr),
            QStringLiteral("epub"),
            QStringLiteral("application/epub+zip"),
            true
        },
        {
            QStringLiteral("https://www.gutenberg.org/cache/epub/%1/pg%1.txt").arg(idStr),
            QStringLiteral("txt"),
            QStringLiteral("text/plain; charset=utf-8"),
            false
        }
    };

    QString lastErr;
    const QDeadlineTimer whole(kParallelShelfFreeBooksWholeTimeoutMs);
    for (const Candidate &cand : candidates) {
        const QString safeName = parallelShelfFreeBooksSanitizeFilename(
            title,
            QStringLiteral("- pg") + idStr,
            cand.ext,
            QStringLiteral("pg") + idStr);
        const QString destPath = parallelShelfFreeBooksStagePath(safeName);
        if (destPath.isEmpty()) {
            if (errOut) *errOut = QStringLiteral("Could not prepare a staging file.");
            return QJsonObject();
        }

        const ParallelShelfFreeBooksHttpResult http = parallelShelfFreeBooksHttpGet(
            QUrl(cand.url),
            ParallelShelfFreeBooksHostPolicy::GutenbergOnly,
            kParallelShelfFreeBooksMaxFileBytes,
            kParallelShelfFreeBooksDownloadTimeoutMs,
            destPath, false, QByteArray(), true, whole);

        if (!http.ok) {
            QFile::remove(destPath);
            if (http.httpStatus == 404 || http.httpStatus == 410 || http.oversized) {
                lastErr = http.oversized
                    ? QStringLiteral("This book is larger than 300 MB.")
                    : QStringLiteral("No readable copy of this book was found on Project Gutenberg.");
                continue;
            }
            if (errOut) {
                *errOut = http.error.isEmpty()
                    ? QStringLiteral("Could not download this book from Project Gutenberg.")
                    : http.error;
            }
            return QJsonObject();
        }

        const bool validBytes = cand.isEpub
            ? parallelShelfFreeBooksValidateEpubFile(destPath)
            : parallelShelfFreeBooksValidateUtf8File(destPath);
        if (!validBytes) {
            QFile::remove(destPath);
            lastErr = cand.isEpub
                ? QStringLiteral("The downloaded EPUB was not valid.")
                : QStringLiteral("The downloaded text file was not valid UTF-8.");
            continue;
        }

        QJsonObject out;
        out.insert(QStringLiteral("path"), destPath);
        out.insert(QStringLiteral("size"), static_cast<double>(http.bytesWritten));
        out.insert(QStringLiteral("bytes"), static_cast<double>(http.bytesWritten));
        out.insert(QStringLiteral("sha256"), http.sha256Hex);
        out.insert(QStringLiteral("filename"), safeName);
        out.insert(QStringLiteral("contentType"), cand.contentType);
        out.insert(QStringLiteral("source"), QStringLiteral("Project Gutenberg"));
        return out;
    }

    if (errOut) {
        *errOut = lastErr.isEmpty()
            ? QStringLiteral("Could not download this book from Project Gutenberg.")
            : lastErr;
    }
    return QJsonObject();
}

inline QJsonObject parallelShelfOpenAccessByDoi(const QString &rawDoi, QString *errOut = nullptr)
{
    const QString doi = parallelShelfFreeBooksNormalizeDoi(rawDoi);
    if (doi.isEmpty()) {
        if (errOut) *errOut = QStringLiteral("Enter a valid DOI (for example, 10.1038/nature12373).");
        return QJsonObject();
    }

    const QString encodedDoi = QString::fromLatin1(QUrl::toPercentEncoding(doi));
    const QString urlStr = QStringLiteral(
        "https://api.openalex.org/works/doi:%1"
        "?select=id,title,publication_year,authorships,open_access,best_oa_location,locations")
        .arg(encodedDoi);

    const ParallelShelfFreeBooksHttpResult http = parallelShelfFreeBooksHttpGet(
        QUrl(urlStr),
        ParallelShelfFreeBooksHostPolicy::OpenAlexOnly,
        kParallelShelfFreeBooksMaxApiBytes,
        kParallelShelfFreeBooksApiTimeoutMs,
        QString(),
        false,
        QByteArrayLiteral("application/json"));

    if (!http.ok) {
        if (http.httpStatus == 404) {
            if (errOut) *errOut = QStringLiteral("No paper with this DOI was found.");
            return QJsonObject();
        }
        if (http.httpStatus == 429) {
            if (errOut) *errOut = QStringLiteral("OpenAlex is busy; try again in a minute.");
            return QJsonObject();
        }
        if (errOut) {
            *errOut = http.error.isEmpty()
                ? QStringLiteral("Could not look up that DOI on OpenAlex.")
                : http.error;
        }
        return QJsonObject();
    }

    return parallelShelfFreeBooksParseOpenAlexWork(doi, http.body, errOut);
}

inline QJsonObject parallelShelfFetchPdfUrlToDir(const QString &rawUrl,
                                                 const QString &rawTitle,
                                                 QString *errOut = nullptr,
                                                 QJsonObject *errValueOut = nullptr)
{
    const QUrl url(rawUrl.trimmed());
    QString hostErr;
    if (!parallelShelfFreeBooksValidateUrlHost(url, ParallelShelfFreeBooksHostPolicy::AnyPublicHttps, &hostErr)) {
        if (errOut) *errOut = hostErr;
        return QJsonObject();
    }

    const QString safeName = parallelShelfFreeBooksSanitizeFilename(
        rawTitle, QString(), QStringLiteral("pdf"), QStringLiteral("paper"));
    const QString destPath = parallelShelfFreeBooksStagePath(safeName);
    if (destPath.isEmpty()) {
        if (errOut) *errOut = QStringLiteral("Could not prepare a staging file.");
        return QJsonObject();
    }

    const ParallelShelfFreeBooksHttpResult http = parallelShelfFreeBooksHttpGet(
        url,
        ParallelShelfFreeBooksHostPolicy::AnyPublicHttps,
        kParallelShelfFreeBooksMaxFileBytes,
        kParallelShelfFreeBooksDownloadTimeoutMs,
        destPath,
        true,
        QByteArrayLiteral("application/pdf,*/*;q=0.5"));

    if (!http.ok) {
        QFile::remove(destPath);
        if (http.notPdf) {
            if (errOut) *errOut = QStringLiteral("This link gives a web page, not a PDF.");
            if (errValueOut) {
                QJsonObject ev;
                ev.insert(QStringLiteral("landingUrl"),
                          http.finalUrl.isEmpty() ? url.toString() : http.finalUrl);
                *errValueOut = ev;
            }
            return QJsonObject();
        }
        if (errOut) {
            *errOut = http.error.isEmpty()
                ? QStringLiteral("Could not download the PDF.")
                : http.error;
        }
        return QJsonObject();
    }

    QJsonObject out;
    out.insert(QStringLiteral("path"), destPath);
    out.insert(QStringLiteral("size"), static_cast<double>(http.bytesWritten));
    out.insert(QStringLiteral("bytes"), static_cast<double>(http.bytesWritten));
    out.insert(QStringLiteral("sha256"), http.sha256Hex);
    out.insert(QStringLiteral("filename"), safeName);
    out.insert(QStringLiteral("contentType"), QStringLiteral("application/pdf"));
    out.insert(QStringLiteral("source"), QStringLiteral("OpenAlex (open access)"));
    return out;
}

// ── Internet Archive entry points ───────────────────────────────────────────

inline QString parallelShelfFreeBooksArchiveHttpError(const ParallelShelfFreeBooksHttpResult &http,
                                                     const QString &fallback)
{
    if (http.httpStatus == 429 || http.httpStatus == 503)
        return QStringLiteral("The Internet Archive is busy; try again in a minute.");
    return http.error.isEmpty() ? fallback : (fallback + QStringLiteral(" ") + http.error);
}

// One advancedsearch.php request per call; nothing else is fetched for the rows.
inline QJsonArray parallelShelfIaSearch(const QString &query,
                                        const QString &limitStr,
                                        bool *okOut = nullptr,
                                        QString *errOut = nullptr)
{
    if (okOut) *okOut = false;
    const int cutoff = parallelShelfFreeBooksArchiveCutoffYear();
    const QString q = parallelShelfFreeBooksArchiveSearchQuery(query, cutoff);
    if (q.isEmpty()) {
        if (errOut) *errOut = QStringLiteral("Type a title or author to search.");
        return QJsonArray();
    }
    const ParallelShelfFreeBooksHttpResult http = parallelShelfFreeBooksHttpGet(
        parallelShelfFreeBooksArchiveSearchUrl(q, parallelShelfFreeBooksArchiveRows(limitStr)),
        ParallelShelfFreeBooksHostPolicy::ArchiveOnly,
        kParallelShelfFreeBooksMaxApiBytes,
        kParallelShelfFreeBooksApiTimeoutMs,
        QString(),
        false,
        QByteArrayLiteral("application/json"));
    if (!http.ok) {
        if (errOut)
            *errOut = parallelShelfFreeBooksArchiveHttpError(
                http, QStringLiteral("Could not search the Internet Archive."));
        return QJsonArray();
    }
    return parallelShelfFreeBooksParseArchiveSearch(http.body, cutoff, okOut, errOut);
}

inline QJsonObject parallelShelfIaFiles(const QString &rawId, QString *errOut = nullptr)
{
    if (!parallelShelfFreeBooksValidateArchiveId(rawId)) {
        if (errOut) *errOut = QStringLiteral("That is not a valid Internet Archive identifier.");
        return QJsonObject();
    }
    const ParallelShelfFreeBooksHttpResult http = parallelShelfFreeBooksHttpGet(
        QUrl(QStringLiteral("https://archive.org/metadata/") + rawId),
        ParallelShelfFreeBooksHostPolicy::ArchiveOnly,
        kParallelShelfFreeBooksMaxApiBytes,
        kParallelShelfFreeBooksApiTimeoutMs,
        QString(),
        false,
        QByteArrayLiteral("application/json"));
    if (!http.ok) {
        if (errOut) {
            *errOut = http.httpStatus == 404
                ? QStringLiteral("No book with this identifier was found on the Internet Archive.")
                : parallelShelfFreeBooksArchiveHttpError(
                      http, QStringLiteral("Could not read this book's details from the Internet Archive."));
        }
        return QJsonObject();
    }
    return parallelShelfFreeBooksParseArchiveMetadata(rawId, http.body, errOut);
}

// Why a book with this Internet Archive year may not be fetched (empty when it may). The search
// only lists books with a year from 1000 to the cutoff, so a book with no year (0) is refused
// too: nothing says it is old enough to be free to share.
inline QString parallelShelfFreeBooksArchiveYearRefusal(int year, int cutoff)
{
    if (year < 1000) {
        return QStringLiteral("The Internet Archive gives no year for this book, so it cannot be "
                              "checked as free to share (only books from ")
            + QString::number(cutoff) + QStringLiteral(" or earlier).");
    }
    if (year > cutoff) {
        return QStringLiteral("This book is from ") + QString::number(year)
            + QStringLiteral(", so it may not be free to share yet (only books from ")
            + QString::number(cutoff) + QStringLiteral(" or earlier).");
    }
    return QString();
}

// format: "" or "auto" picks the best usable file (EPUB if it fits and is not an oversized
// scan, else PDF); "epub" or "pdf" requests that specific format.
// Staged like parallelShelfFetchGutenbergToDir, with the same result shape.
inline QJsonObject parallelShelfFetchArchiveToDir(const QString &rawId,
                                                  const QString &rawFormat,
                                                  QString *errOut = nullptr)
{
    if (!parallelShelfFreeBooksValidateArchiveId(rawId)) {
        if (errOut) *errOut = QStringLiteral("That is not a valid Internet Archive identifier.");
        return QJsonObject();
    }
    const QString format = rawFormat.trimmed().toLower();
    const bool isAuto = format.isEmpty() || format == QLatin1String("auto");
    if (!isAuto && format != QLatin1String("epub") && format != QLatin1String("pdf")) {
        if (errOut) *errOut = QStringLiteral("Choose EPUB or PDF.");
        return QJsonObject();
    }

    const QJsonObject item = parallelShelfIaFiles(rawId, errOut);
    if (item.isEmpty())
        return QJsonObject();
    // The search only lists books from the cutoff year or earlier; check again here, because the
    // identifier reaches this call from the view, not from a search answer.
    const QString yearRefusal = parallelShelfFreeBooksArchiveYearRefusal(
        item.value(QStringLiteral("year")).toInt(), parallelShelfFreeBooksArchiveCutoffYear());
    if (!yearRefusal.isEmpty()) {
        if (errOut) *errOut = yearRefusal;
        return QJsonObject();
    }

    QJsonObject file;
    bool isEpub = false;
    if (isAuto) {
        file = item.value(QStringLiteral("picked")).toObject();
        isEpub = (file.value(QStringLiteral("format")).toString() == QLatin1String("epub"));
        if (file.isEmpty()) {
            if (errOut) {
                const QString note = item.value(QStringLiteral("note")).toString();
                *errOut = note.isEmpty()
                    ? QStringLiteral("This book has no EPUB or PDF copy on the Internet Archive.")
                    : note;
            }
            return QJsonObject();
        }
    } else {
        isEpub = (format == QLatin1String("epub"));
        file = item.value(isEpub ? QStringLiteral("epub") : QStringLiteral("pdf")).toObject();
        if (file.isEmpty()) {
            if (errOut) {
                if (item.value(QStringLiteral("tooBig")).toBool()) {
                    *errOut = item.value(QStringLiteral("note")).toString();
                } else {
                    *errOut = isEpub
                        ? QStringLiteral("This book has no EPUB copy on the Internet Archive.")
                        : QStringLiteral("This book has no PDF copy on the Internet Archive.");
                }
            }
            return QJsonObject();
        }
    }

    const QString ext = isEpub ? QStringLiteral("epub") : QStringLiteral("pdf");
    const QString remoteName = file.value(QStringLiteral("name")).toString();
    const QUrl downloadUrl = parallelShelfFreeBooksArchiveDownloadUrl(rawId, remoteName);
    if (!downloadUrl.isValid()) {
        if (errOut) *errOut = QStringLiteral("Could not read this book's details from the Internet Archive.");
        return QJsonObject();
    }
    const double fileSize = file.value(QStringLiteral("size")).toDouble();
    if (fileSize > double(kParallelShelfFreeBooksMaxFileBytes)) {
        if (errOut) *errOut = parallelShelfFreeBooksArchiveTooBigMessage(qint64(fileSize));
        return QJsonObject();
    }
    if (!parallelShelfFreeBooksIsLowerHex(file.value(QStringLiteral("sha1")).toString(), 40)) {
        if (errOut) *errOut = QStringLiteral("The Internet Archive lists no checksum for this file, so it was not downloaded.");
        return QJsonObject();
    }

    const QString title = item.value(QStringLiteral("title")).toString();
    const QString safeName = parallelShelfFreeBooksSanitizeFilename(
        title, QStringLiteral("- ") + rawId, ext, rawId);
    const QString destPath = parallelShelfFreeBooksStagePath(safeName);
    if (destPath.isEmpty()) {
        if (errOut) *errOut = QStringLiteral("Could not prepare a staging file.");
        return QJsonObject();
    }

    // archive.org/download/... redirects to a storage host (ia600609.us.archive.org, ...);
    // every hop is checked against ArchiveOnly and the IP/DNS rules.
    const ParallelShelfFreeBooksHttpResult http = parallelShelfFreeBooksHttpGet(
        downloadUrl,
        ParallelShelfFreeBooksHostPolicy::ArchiveOnly,
        kParallelShelfFreeBooksMaxFileBytes,
        kParallelShelfFreeBooksArchiveDownloadTimeoutMs,
        destPath,
        !isEpub,
        isEpub ? QByteArrayLiteral("application/epub+zip,*/*;q=0.5")
               : QByteArrayLiteral("application/pdf,*/*;q=0.5"));
    if (!http.ok) {
        QFile::remove(destPath);
        if (errOut) {
            if (http.oversized)
                *errOut = QStringLiteral("This book is too big to get (over 300 MB).");
            else if (http.notPdf)
                *errOut = QStringLiteral("The Internet Archive sent a web page, not the PDF.");
            else if (http.httpStatus == 404 || http.httpStatus == 410)
                *errOut = QStringLiteral("The Internet Archive does not have this file right now.");
            else if (http.httpStatus == 401 || http.httpStatus == 403)
                *errOut = QStringLiteral("The Internet Archive refused this download. The book may be lending-only.");
            else
                *errOut = parallelShelfFreeBooksArchiveHttpError(
                    http, QStringLiteral("Could not download this book from the Internet Archive."));
        }
        return QJsonObject();
    }

    QString checkErr;
    if (!parallelShelfFreeBooksCheckArchiveFile(destPath, file, isEpub, &checkErr)) {
        QFile::remove(destPath);
        if (errOut) *errOut = checkErr;
        return QJsonObject();
    }

    QJsonObject out;
    out.insert(QStringLiteral("path"), destPath);
    out.insert(QStringLiteral("size"), static_cast<double>(http.bytesWritten));
    out.insert(QStringLiteral("bytes"), static_cast<double>(http.bytesWritten));
    out.insert(QStringLiteral("sha256"), http.sha256Hex);
    out.insert(QStringLiteral("filename"), safeName);
    out.insert(QStringLiteral("contentType"), isEpub ? QStringLiteral("application/epub+zip")
                                                     : QStringLiteral("application/pdf"));
    out.insert(QStringLiteral("source"), QString::fromLatin1(kParallelShelfFreeBooksArchiveSource));
    out.insert(QStringLiteral("id"), rawId);
    out.insert(QStringLiteral("format"), ext);
    out.insert(QStringLiteral("title"), title);
    out.insert(QStringLiteral("authors"), item.value(QStringLiteral("authors")).toString());
    return out;
}

// The small cover JPEG archive.org/services/img/<id> gives, as a data URL ({dataUrl}).
inline QJsonObject parallelShelfIaCover(const QString &rawId, QString *errOut = nullptr)
{
    if (!parallelShelfFreeBooksValidateArchiveId(rawId)) {
        if (errOut) *errOut = QStringLiteral("That is not a valid Internet Archive identifier.");
        return QJsonObject();
    }
    const ParallelShelfFreeBooksHttpResult http = parallelShelfFreeBooksHttpGet(
        QUrl(QStringLiteral("https://archive.org/services/img/") + rawId),
        ParallelShelfFreeBooksHostPolicy::ArchiveOnly,
        kParallelShelfFreeBooksArchiveMaxCoverBytes,
        kParallelShelfFreeBooksApiTimeoutMs,
        QString(),
        false,
        QByteArrayLiteral("image/jpeg,image/png;q=0.8"));
    if (!http.ok) {
        if (errOut)
            *errOut = parallelShelfFreeBooksArchiveHttpError(
                http, QStringLiteral("Could not get a cover from the Internet Archive."));
        return QJsonObject();
    }
    const QString dataUrl = parallelShelfFreeBooksImageDataUrl(http.body);
    if (dataUrl.isEmpty()) {
        if (errOut) *errOut = QStringLiteral("The Internet Archive sent no cover picture.");
        return QJsonObject();
    }
    QJsonObject out;
    out.insert(QStringLiteral("dataUrl"), dataUrl);
    return out;
}

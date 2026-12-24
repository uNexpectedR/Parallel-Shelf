#pragma once

#include "file_read.h"
#include "lez_network.h"
#include "path_guard.h"

#include <QByteArray>
#include <QByteArrayView>
#include <QCryptographicHash>
#include <QDeadlineTimer>
#include <QDir>
#include <QEventLoop>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonParseError>
#include <QJsonValue>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QString>
#include <QStringList>
#include <QThread>
#include <QTimer>
#include <QUrl>
#include <QVariant>

#include <zstd.h>

#include <algorithm>
#include <array>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <functional>
#include <limits>
#include <memory>
#include <vector>

// Verified reader for files stored permanently on LEZ v0.4.1 with `lez-chunk`
// (format versions 1 and 2). Mirrors LNS Browser's `lez_chunk.rs` checks:
// - Accepts only a lez-chunk CIDv1 (`z...`, prefix 01 81 98 c0 01 12 20).
// - Fetches manifest and pieces via JSON-RPC `getTransaction`, <= 4 in flight,
//   20 s per call, 2 MiB max response, zero redirects, strict answer shape,
//   SHA-256 transaction-hash binding, and allowed program-id verification.
// - Enforces manifest limits, leaf hashes, binary Merkle root, zstd decoding
//   capped at original_size (without preallocation), original length, manifest
//   file SHA-256, optional expectedSha256, and <= 128 MiB (or maxBytes).
// - Writes verified bytes only into core's own staging folder via path_guard.h.

using ParallelShelfLezHash32 = std::array<uint8_t, 32>;

inline constexpr uint8_t kParallelShelfLezVersion1 = 1;
inline constexpr uint8_t kParallelShelfLezVersion2 = 2;
inline constexpr size_t kParallelShelfLezMaxPieceV1 = 65536;
inline constexpr size_t kParallelShelfLezMaxPiece = 458752; // 448 KiB
inline constexpr uint8_t kParallelShelfLezEncodingNone = 0;
inline constexpr uint8_t kParallelShelfLezEncodingZstd = 1;
inline constexpr uint64_t kParallelShelfLezMaxOriginalSize = uint64_t(1) << 32;
inline constexpr uint32_t kParallelShelfLezMaxPieces = 4096;
inline constexpr size_t kParallelShelfLezMaxFilename = 256;
inline constexpr size_t kParallelShelfLezMaxMime = 128;
inline constexpr uint64_t kParallelShelfLezMaxFileBytes = uint64_t(128) * 1024 * 1024;
inline constexpr size_t kParallelShelfLezMaxConcurrentRpc = 4;
// The whole file. The view stops waiting after 180 s, and the core can do
// nothing else until this ends.
inline constexpr int kParallelShelfLezWholeTimeoutMs = 170000;
inline constexpr int kParallelShelfLezMaxRpcResponseBytes = 2 * 1024 * 1024;
inline constexpr size_t kParallelShelfLezMaxInstructionBytes = 512 * 1024;
inline constexpr int kParallelShelfLezRpcTimeoutMs = 20000;

static_assert(kParallelShelfLezMaxInstructionBytes >= 1 + 32 + 4 + 4 + 4 + kParallelShelfLezMaxPiece,
              "MAX_INSTRUCTION_BYTES must hold a max-size Piece instruction");

inline constexpr char kParallelShelfLezLeafDomain[] = "lez-chunk/leaf/v1";
inline constexpr size_t kParallelShelfLezLeafDomainLen = 17;
inline constexpr char kParallelShelfLezNodeDomain[] = "lez-chunk/node/v1";
inline constexpr size_t kParallelShelfLezNodeDomainLen = 17;
inline constexpr char kParallelShelfLezCheckFailPrefix[] = "This file failed its check on LEZ";
inline constexpr std::array<uint8_t, 7> kParallelShelfLezCidPrefix = {
    0x01, 0x81, 0x98, 0xc0, 0x01, 0x12, 0x20
};
inline constexpr char kParallelShelfLezBase58Alphabet[] =
    "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz";

inline QString parallelShelfLezCheckErr(const QString &reason)
{
    const QString prefix = QString::fromLatin1(kParallelShelfLezCheckFailPrefix);
    if (reason.startsWith(prefix))
        return reason;
    if (reason.isEmpty())
        return prefix + QLatin1Char('.');
    return prefix + QStringLiteral(": ") + reason;
}

struct ParallelShelfLezManifest {
    uint8_t version = 0;
    ParallelShelfLezHash32 root{};
    uint64_t totalSize = 0;
    uint32_t pieceSize = 0;
    uint32_t total = 0;
    ParallelShelfLezHash32 fileSha256{};
    QString filename;
    QString mime;
    std::vector<ParallelShelfLezHash32> pieceTxs;
    uint8_t encoding = kParallelShelfLezEncodingNone;
    uint64_t originalSize = 0;
};

struct ParallelShelfLezPiece {
    ParallelShelfLezHash32 root{};
    uint32_t index = 0;
    uint32_t total = 0;
    QByteArray data;
};

struct ParallelShelfLezInstruction {
    enum class Kind {
        Piece,
        Manifest
    };
    Kind kind = Kind::Piece;
    ParallelShelfLezPiece piece;
    ParallelShelfLezManifest manifest;
};

// ── Hex & SHA-256 helpers ───────────────────────────────────────────────────

inline QString parallelShelfLezHexEncode(const uint8_t *data, size_t len)
{
    static constexpr char kHex[] = "0123456789abcdef";
    QString out;
    out.reserve(static_cast<qsizetype>(len * 2));
    for (size_t i = 0; i < len; ++i) {
        const uint8_t b = data[i];
        out.append(QLatin1Char(kHex[(b >> 4) & 0x0f]));
        out.append(QLatin1Char(kHex[b & 0x0f]));
    }
    return out;
}

inline QString parallelShelfLezHexEncode32(const ParallelShelfLezHash32 &h)
{
    return parallelShelfLezHexEncode(h.data(), h.size());
}

inline int parallelShelfLezHexNibble(QChar ch)
{
    const ushort u = ch.unicode();
    if (u >= '0' && u <= '9')
        return int(u - '0');
    if (u >= 'a' && u <= 'f')
        return int(u - 'a' + 10);
    if (u >= 'A' && u <= 'F')
        return int(u - 'A' + 10);
    return -1;
}

inline bool parallelShelfLezHexDecode32(const QString &s, ParallelShelfLezHash32 *out,
                                        QString *errOut = nullptr)
{
    const QString trimmed = s.trimmed();
    if (trimmed.size() != 64) {
        if (errOut) {
            *errOut = QStringLiteral("expected 32 bytes (64 hex chars), got %1 chars")
                .arg(trimmed.size());
        }
        return false;
    }
    ParallelShelfLezHash32 arr{};
    for (int i = 0; i < 32; ++i) {
        const int hi = parallelShelfLezHexNibble(trimmed.at(i * 2));
        const int lo = parallelShelfLezHexNibble(trimmed.at(i * 2 + 1));
        if (hi < 0 || lo < 0) {
            if (errOut)
                *errOut = QStringLiteral("invalid hex character");
            return false;
        }
        arr[static_cast<size_t>(i)] = static_cast<uint8_t>((hi << 4) | lo);
    }
    if (out)
        *out = arr;
    return true;
}

inline ParallelShelfLezHash32 parallelShelfLezSha256(const uint8_t *data, size_t len)
{
    QCryptographicHash h(QCryptographicHash::Sha256);
    if (len > 0)
        h.addData(QByteArrayView(reinterpret_cast<const char *>(data), static_cast<qsizetype>(len)));
    const QByteArray digest = h.result();
    ParallelShelfLezHash32 out{};
    if (digest.size() == 32)
        std::memcpy(out.data(), digest.constData(), 32);
    return out;
}

inline ParallelShelfLezHash32 parallelShelfLezSha256(const QByteArray &data)
{
    return parallelShelfLezSha256(reinterpret_cast<const uint8_t *>(data.constData()),
                                  static_cast<size_t>(data.size()));
}

inline ParallelShelfLezHash32 parallelShelfLezLeafHash(uint32_t index, const uint8_t *data, size_t len)
{
    QCryptographicHash h(QCryptographicHash::Sha256);
    h.addData(QByteArrayView(kParallelShelfLezLeafDomain,
                             static_cast<qsizetype>(kParallelShelfLezLeafDomainLen)));
    const uint8_t idxLe[4] = {
        static_cast<uint8_t>(index & 0xffu),
        static_cast<uint8_t>((index >> 8) & 0xffu),
        static_cast<uint8_t>((index >> 16) & 0xffu),
        static_cast<uint8_t>((index >> 24) & 0xffu)
    };
    h.addData(QByteArrayView(reinterpret_cast<const char *>(idxLe), 4));
    if (len > 0)
        h.addData(QByteArrayView(reinterpret_cast<const char *>(data), static_cast<qsizetype>(len)));
    const QByteArray digest = h.result();
    ParallelShelfLezHash32 out{};
    if (digest.size() == 32)
        std::memcpy(out.data(), digest.constData(), 32);
    return out;
}

inline ParallelShelfLezHash32 parallelShelfLezNodeHash(const ParallelShelfLezHash32 &left,
                                                       const ParallelShelfLezHash32 &right)
{
    QCryptographicHash h(QCryptographicHash::Sha256);
    h.addData(QByteArrayView(kParallelShelfLezNodeDomain,
                             static_cast<qsizetype>(kParallelShelfLezNodeDomainLen)));
    h.addData(QByteArrayView(reinterpret_cast<const char *>(left.data()), 32));
    h.addData(QByteArrayView(reinterpret_cast<const char *>(right.data()), 32));
    const QByteArray digest = h.result();
    ParallelShelfLezHash32 out{};
    if (digest.size() == 32)
        std::memcpy(out.data(), digest.constData(), 32);
    return out;
}

inline bool parallelShelfLezMerkleRootFromLeaves(const std::vector<ParallelShelfLezHash32> &leaves,
                                                 ParallelShelfLezHash32 *rootOut,
                                                 QString *errOut = nullptr)
{
    if (leaves.empty()) {
        if (errOut)
            *errOut = QStringLiteral("cannot compute Merkle root of zero leaves");
        return false;
    }
    std::vector<ParallelShelfLezHash32> layer = leaves;
    while (layer.size() > 1) {
        std::vector<ParallelShelfLezHash32> next;
        next.reserve((layer.size() + 1) / 2);
        size_t i = 0;
        while (i + 1 < layer.size()) {
            next.push_back(parallelShelfLezNodeHash(layer[i], layer[i + 1]));
            i += 2;
        }
        if (i < layer.size())
            next.push_back(layer[i]);
        layer = std::move(next);
    }
    if (rootOut)
        *rootOut = layer[0];
    return true;
}

// ── Base58btc & lez-chunk CID codec ─────────────────────────────────────────

inline bool parallelShelfLezBase58DecodeBytes(const QString &text,
                                              std::vector<uint8_t> *out,
                                              QString *errOut = nullptr)
{
    const QString s = text.trimmed();
    if (s.isEmpty() || s.size() > 128 || s.contains(QChar(0))) {
        if (errOut)
            *errOut = QStringLiteral("invalid base58 length: %1").arg(s.size());
        return false;
    }
    size_t leadingOnes = 0;
    while (leadingOnes < static_cast<size_t>(s.size())
            && s.at(static_cast<qsizetype>(leadingOnes)) == QLatin1Char('1')) {
        ++leadingOnes;
    }
    std::vector<uint8_t> buf(1, 0);
    for (int i = 0; i < s.size(); ++i) {
        const ushort u = s.at(i).unicode();
        if (u == 0 || u > 127) {
            if (errOut)
                *errOut = QStringLiteral("invalid base58 character");
            return false;
        }
        const char *pos = std::strchr(kParallelShelfLezBase58Alphabet, static_cast<char>(u));
        if (!pos) {
            if (errOut)
                *errOut = QStringLiteral("invalid base58 character `%1`").arg(s.at(i));
            return false;
        }
        uint32_t carry = static_cast<uint32_t>(pos - kParallelShelfLezBase58Alphabet);
        for (size_t j = buf.size(); j-- > 0;) {
            carry += static_cast<uint32_t>(buf[j]) * 58u;
            buf[j] = static_cast<uint8_t>(carry & 0xffu);
            carry >>= 8;
        }
        while (carry > 0) {
            buf.insert(buf.begin(), static_cast<uint8_t>(carry & 0xffu));
            carry >>= 8;
        }
    }
    size_t firstNz = 0;
    while (firstNz < buf.size() && buf[firstNz] == 0)
        ++firstNz;
    std::vector<uint8_t> res;
    res.reserve(leadingOnes + (buf.size() - firstNz));
    res.assign(leadingOnes, 0);
    res.insert(res.end(), buf.begin() + static_cast<std::ptrdiff_t>(firstNz), buf.end());
    if (out)
        *out = std::move(res);
    return true;
}

inline QString parallelShelfLezBase58EncodeBytes(const uint8_t *bytes, size_t len)
{
    size_t leadingZeros = 0;
    while (leadingZeros < len && bytes[leadingZeros] == 0)
        ++leadingZeros;
    std::vector<uint8_t> num(bytes + leadingZeros, bytes + len);
    std::vector<char> chars;
    chars.reserve(len * 2);
    while (!num.empty()) {
        uint32_t rem = 0;
        std::vector<uint8_t> next;
        next.reserve(num.size());
        for (uint8_t b : num) {
            const uint32_t acc = (rem << 8) | static_cast<uint32_t>(b);
            const uint8_t q = static_cast<uint8_t>(acc / 58u);
            rem = acc % 58u;
            if (!next.empty() || q != 0)
                next.push_back(q);
        }
        chars.push_back(kParallelShelfLezBase58Alphabet[rem]);
        num = std::move(next);
    }
    QString out;
    out.reserve(static_cast<qsizetype>(leadingZeros + chars.size()));
    for (size_t i = 0; i < leadingZeros; ++i)
        out.append(QLatin1Char('1'));
    for (size_t i = chars.size(); i-- > 0;)
        out.append(QLatin1Char(chars[i]));
    return out;
}

inline bool parallelShelfLezBase58Decode32(const QString &text,
                                           ParallelShelfLezHash32 *out,
                                           QString *errOut = nullptr)
{
    const QString s = text.trimmed();
    if (s.isEmpty() || s.size() > 44) {
        if (errOut)
            *errOut = QStringLiteral("invalid base58 account id length: %1").arg(s.size());
        return false;
    }
    std::vector<uint8_t> decoded;
    if (!parallelShelfLezBase58DecodeBytes(s, &decoded, errOut))
        return false;
    if (decoded.size() != 32) {
        if (errOut) {
            *errOut = QStringLiteral("base58 account id decoded to %1 bytes, expected 32")
                .arg(decoded.size());
        }
        return false;
    }
    if (out)
        std::memcpy(out->data(), decoded.data(), 32);
    return true;
}

inline QString parallelShelfLezBase58Encode32(const ParallelShelfLezHash32 &bytes)
{
    return parallelShelfLezBase58EncodeBytes(bytes.data(), bytes.size());
}

inline bool parallelShelfLezParseCid(const QString &cid,
                                     ParallelShelfLezHash32 *hashOut = nullptr,
                                     QString *hexOut = nullptr)
{
    if (cid.contains(QChar(0)))
        return false;
    const QString s = cid.trimmed();
    if (s.size() < 2 || s.size() > 80 || s.at(0) != QLatin1Char('z'))
        return false;
    std::vector<uint8_t> raw;
    if (!parallelShelfLezBase58DecodeBytes(s.mid(1), &raw))
        return false;
    if (raw.size() != kParallelShelfLezCidPrefix.size() + 32)
        return false;
    if (std::memcmp(raw.data(), kParallelShelfLezCidPrefix.data(), kParallelShelfLezCidPrefix.size()) != 0)
        return false;
    ParallelShelfLezHash32 h{};
    std::memcpy(h.data(), raw.data() + kParallelShelfLezCidPrefix.size(), 32);
    if (hashOut)
        *hashOut = h;
    if (hexOut)
        *hexOut = parallelShelfLezHexEncode32(h);
    return true;
}

inline bool parallelShelfIsLezChunkCid(const QString &cid)
{
    return parallelShelfLezParseCid(cid);
}

inline QString parallelShelfLezCidFromHash(const ParallelShelfLezHash32 &hash)
{
    std::array<uint8_t, 39> raw{};
    std::memcpy(raw.data(), kParallelShelfLezCidPrefix.data(), kParallelShelfLezCidPrefix.size());
    std::memcpy(raw.data() + kParallelShelfLezCidPrefix.size(), hash.data(), 32);
    return QStringLiteral("z") + parallelShelfLezBase58EncodeBytes(raw.data(), raw.size());
}

// ── Strict Base64 (RFC 4648) & UTF-8 validation ─────────────────────────────

inline bool parallelShelfLezIsValidUtf8(const uint8_t *s, size_t len)
{
    size_t i = 0;
    while (i < len) {
        const uint8_t b0 = s[i];
        if (b0 <= 0x7Fu) {
            ++i;
        } else if (b0 >= 0xC2u && b0 <= 0xDFu) {
            if (i + 1 >= len || (s[i + 1] & 0xC0u) != 0x80u)
                return false;
            i += 2;
        } else if (b0 == 0xE0u) {
            if (i + 2 >= len || s[i + 1] < 0xA0u || s[i + 1] > 0xBFu || (s[i + 2] & 0xC0u) != 0x80u)
                return false;
            i += 3;
        } else if ((b0 >= 0xE1u && b0 <= 0xECu) || (b0 >= 0xEEu && b0 <= 0xEFu)) {
            if (i + 2 >= len || (s[i + 1] & 0xC0u) != 0x80u || (s[i + 2] & 0xC0u) != 0x80u)
                return false;
            i += 3;
        } else if (b0 == 0xEDu) {
            if (i + 2 >= len || s[i + 1] < 0x80u || s[i + 1] > 0x9Fu || (s[i + 2] & 0xC0u) != 0x80u)
                return false;
            i += 3;
        } else if (b0 == 0xF0u) {
            if (i + 3 >= len || s[i + 1] < 0x90u || s[i + 1] > 0xBFu
                    || (s[i + 2] & 0xC0u) != 0x80u || (s[i + 3] & 0xC0u) != 0x80u)
                return false;
            i += 4;
        } else if (b0 >= 0xF1u && b0 <= 0xF3u) {
            if (i + 3 >= len || (s[i + 1] & 0xC0u) != 0x80u
                    || (s[i + 2] & 0xC0u) != 0x80u || (s[i + 3] & 0xC0u) != 0x80u)
                return false;
            i += 4;
        } else if (b0 == 0xF4u) {
            if (i + 3 >= len || s[i + 1] < 0x80u || s[i + 1] > 0x8Fu
                    || (s[i + 2] & 0xC0u) != 0x80u || (s[i + 3] & 0xC0u) != 0x80u)
                return false;
            i += 4;
        } else {
            return false;
        }
    }
    return true;
}

inline bool parallelShelfLezHasControlChar(const QString &s)
{
    for (int i = 0; i < s.size(); ++i) {
        if (s.at(i).category() == QChar::Other_Control)
            return true;
    }
    return false;
}

inline bool parallelShelfLezBase64Decode(const QString &text,
                                         QByteArray *out,
                                         QString *errOut = nullptr)
{
    const QByteArray t = text.trimmed().toUtf8();
    if (t.isEmpty() || (t.size() % 4) != 0) {
        if (errOut)
            *errOut = QStringLiteral("transaction is not valid base64 (length)");
        return false;
    }
    auto val = [](uint8_t c) -> int {
        if (c >= 'A' && c <= 'Z') return int(c - 'A');
        if (c >= 'a' && c <= 'z') return int(c - 'a' + 26);
        if (c >= '0' && c <= '9') return int(c - '0' + 52);
        if (c == '+') return 62;
        if (c == '/') return 63;
        return -1;
    };
    QByteArray res;
    res.reserve((t.size() / 4) * 3);
    const qsizetype quads = t.size() / 4;
    for (qsizetype i = 0; i < quads; ++i) {
        const uint8_t q[4] = {
            static_cast<uint8_t>(t.at(i * 4)),
            static_cast<uint8_t>(t.at(i * 4 + 1)),
            static_cast<uint8_t>(t.at(i * 4 + 2)),
            static_cast<uint8_t>(t.at(i * 4 + 3))
        };
        const bool last = (i == quads - 1);
        int pad = 0;
        for (int k = 3; k >= 0 && q[k] == '='; --k)
            ++pad;
        if (pad > 2 || (pad > 0 && !last)) {
            if (errOut)
                *errOut = QStringLiteral("transaction is not valid base64 (padding)");
            return false;
        }
        uint32_t acc = 0;
        for (int k = 0; k < 4 - pad; ++k) {
            const int v = val(q[k]);
            if (v < 0) {
                if (errOut)
                    *errOut = QStringLiteral("transaction is not valid base64 (character)");
                return false;
            }
            acc = (acc << 6) | static_cast<uint32_t>(v);
        }
        acc <<= static_cast<uint32_t>(6 * pad);
        const char b[3] = {
            static_cast<char>((acc >> 16) & 0xffu),
            static_cast<char>((acc >> 8) & 0xffu),
            static_cast<char>(acc & 0xffu)
        };
        res.append(b, 3 - pad);
    }
    if (out)
        *out = std::move(res);
    return true;
}

// ── Borsh Instruction & LEZ v0.4.1 LeeTransaction decoders ──────────────────

struct ParallelShelfLezBorshReader {
    const uint8_t *data = nullptr;
    size_t size = 0;
    size_t pos = 0;

    size_t remaining() const { return size >= pos ? (size - pos) : 0; }

    bool take(size_t n, const uint8_t **ptrOut, QString *errOut)
    {
        if (n > remaining()) {
            if (errOut) {
                *errOut = QStringLiteral("unexpected EOF reading %1 bytes (%2 remaining)")
                    .arg(n).arg(remaining());
            }
            return false;
        }
        if (ptrOut)
            *ptrOut = data + pos;
        pos += n;
        return true;
    }

    bool readU8(uint8_t *out, QString *errOut)
    {
        const uint8_t *p = nullptr;
        if (!take(1, &p, errOut))
            return false;
        *out = p[0];
        return true;
    }

    bool readU32(uint32_t *out, QString *errOut)
    {
        const uint8_t *p = nullptr;
        if (!take(4, &p, errOut))
            return false;
        *out = static_cast<uint32_t>(p[0])
            | (static_cast<uint32_t>(p[1]) << 8)
            | (static_cast<uint32_t>(p[2]) << 16)
            | (static_cast<uint32_t>(p[3]) << 24);
        return true;
    }

    bool readU64(uint64_t *out, QString *errOut)
    {
        const uint8_t *p = nullptr;
        if (!take(8, &p, errOut))
            return false;
        *out = static_cast<uint64_t>(p[0])
            | (static_cast<uint64_t>(p[1]) << 8)
            | (static_cast<uint64_t>(p[2]) << 16)
            | (static_cast<uint64_t>(p[3]) << 24)
            | (static_cast<uint64_t>(p[4]) << 32)
            | (static_cast<uint64_t>(p[5]) << 40)
            | (static_cast<uint64_t>(p[6]) << 48)
            | (static_cast<uint64_t>(p[7]) << 56);
        return true;
    }

    bool readFixed32(ParallelShelfLezHash32 *out, QString *errOut)
    {
        const uint8_t *p = nullptr;
        if (!take(32, &p, errOut))
            return false;
        std::memcpy(out->data(), p, 32);
        return true;
    }

    bool readBytesCapped(size_t maxLen, const char *field, QByteArray *out, QString *errOut)
    {
        uint32_t len = 0;
        if (!readU32(&len, errOut))
            return false;
        if (static_cast<size_t>(len) > maxLen) {
            if (errOut) {
                *errOut = QStringLiteral("%1 length %2 exceeds maximum %3")
                    .arg(QString::fromLatin1(field)).arg(len).arg(maxLen);
            }
            return false;
        }
        const uint8_t *p = nullptr;
        if (!take(static_cast<size_t>(len), &p, errOut))
            return false;
        *out = QByteArray(reinterpret_cast<const char *>(p), static_cast<qsizetype>(len));
        return true;
    }

    bool readStringCapped(size_t maxLen, const char *field, QString *out, QString *errOut)
    {
        QByteArray raw;
        if (!readBytesCapped(maxLen, field, &raw, errOut))
            return false;
        if (!parallelShelfLezIsValidUtf8(reinterpret_cast<const uint8_t *>(raw.constData()),
                                         static_cast<size_t>(raw.size()))) {
            if (errOut) {
                *errOut = QStringLiteral("%1 is not valid UTF-8")
                    .arg(QString::fromLatin1(field));
            }
            return false;
        }
        *out = QString::fromUtf8(raw);
        return true;
    }
};

inline bool parallelShelfLezDecodeInstructionBorsh(const uint8_t *bytes,
                                                   size_t len,
                                                   ParallelShelfLezInstruction *out,
                                                   QString *errOut = nullptr)
{
    if (len == 0 || len > kParallelShelfLezMaxInstructionBytes) {
        if (errOut)
            *errOut = QStringLiteral("instruction length %1 out of bounds").arg(len);
        return false;
    }
    ParallelShelfLezBorshReader r{ bytes, len, 0 };
    uint8_t tag = 0;
    if (!r.readU8(&tag, errOut))
        return false;

    ParallelShelfLezInstruction ix;
    if (tag == 0) {
        ix.kind = ParallelShelfLezInstruction::Kind::Piece;
        if (!r.readFixed32(&ix.piece.root, errOut)
                || !r.readU32(&ix.piece.index, errOut)
                || !r.readU32(&ix.piece.total, errOut)
                || !r.readBytesCapped(kParallelShelfLezMaxPiece, "piece.data", &ix.piece.data, errOut)) {
            return false;
        }
    } else if (tag == 1) {
        ix.kind = ParallelShelfLezInstruction::Kind::Manifest;
        auto &m = ix.manifest;
        if (!r.readU8(&m.version, errOut)
                || !r.readFixed32(&m.root, errOut)
                || !r.readU64(&m.totalSize, errOut)
                || !r.readU32(&m.pieceSize, errOut)
                || !r.readU32(&m.total, errOut)
                || !r.readFixed32(&m.fileSha256, errOut)
                || !r.readStringCapped(kParallelShelfLezMaxFilename, "manifest.filename", &m.filename, errOut)
                || !r.readStringCapped(kParallelShelfLezMaxMime, "manifest.mime", &m.mime, errOut)) {
            return false;
        }
        uint32_t txCount = 0;
        if (!r.readU32(&txCount, errOut))
            return false;
        if (txCount > kParallelShelfLezMaxPieces) {
            if (errOut) {
                *errOut = QStringLiteral("manifest.piece_txs length %1 exceeds MAX_PIECES (%2)")
                    .arg(txCount).arg(kParallelShelfLezMaxPieces);
            }
            return false;
        }
        m.pieceTxs.resize(txCount);
        for (uint32_t i = 0; i < txCount; ++i) {
            if (!r.readFixed32(&m.pieceTxs[i], errOut))
                return false;
        }
        if (m.version == kParallelShelfLezVersion2) {
            if (!r.readU8(&m.encoding, errOut) || !r.readU64(&m.originalSize, errOut))
                return false;
        } else {
            m.encoding = kParallelShelfLezEncodingNone;
            m.originalSize = m.totalSize;
        }
    } else {
        if (errOut)
            *errOut = QStringLiteral("unknown Instruction variant discriminant %1").arg(tag);
        return false;
    }

    if (r.remaining() != 0) {
        if (errOut) {
            *errOut = QStringLiteral("trailing %1 bytes in Borsh Instruction payload")
                .arg(r.remaining());
        }
        return false;
    }
    if (out)
        *out = std::move(ix);
    return true;
}

inline bool parallelShelfLezDecodePublicRootCall(const uint8_t *rawTx,
                                                 size_t rawLen,
                                                 ParallelShelfLezHash32 *programOut,
                                                 QByteArray *messageOut,
                                                 QString *errOut = nullptr)
{
    size_t pos = 0;
    auto take = [&](size_t n, const char *what, const uint8_t **ptrOut) -> bool {
        if (n > rawLen - pos) {
            if (errOut)
                *errOut = QStringLiteral("transaction is truncated in %1").arg(QString::fromLatin1(what));
            return false;
        }
        if (ptrOut)
            *ptrOut = rawTx + pos;
        pos += n;
        return true;
    };
    auto readCount = [&](const char *what, size_t itemSize, size_t *countOut) -> bool {
        const uint8_t *p = nullptr;
        if (!take(4, what, &p))
            return false;
        const uint32_t n = static_cast<uint32_t>(p[0])
            | (static_cast<uint32_t>(p[1]) << 8)
            | (static_cast<uint32_t>(p[2]) << 16)
            | (static_cast<uint32_t>(p[3]) << 24);
        if (itemSize > 0 && static_cast<size_t>(n) > (rawLen - pos) / itemSize) {
            if (errOut) {
                *errOut = QStringLiteral("transaction has an impossible %1 count %2")
                    .arg(QString::fromLatin1(what)).arg(n);
            }
            return false;
        }
        *countOut = static_cast<size_t>(n);
        return true;
    };

    const uint8_t *vPtr = nullptr;
    if (!take(1, "the variant", &vPtr))
        return false;
    if (vPtr[0] == 1) {
        if (errOut)
            *errOut = QStringLiteral("transaction is not a public LEZ transaction (it is private)");
        return false;
    }
    if (vPtr[0] != 0) {
        if (errOut)
            *errOut = QStringLiteral("transaction has unknown variant %1").arg(vPtr[0]);
        return false;
    }

    size_t n = 0;
    if (!readCount("actors", 65, &n) || !take(n * 65, "actors", nullptr))
        return false;
    if (!readCount("authorized accounts", 32, &n) || !take(n * 32, "authorized accounts", nullptr))
        return false;
    if (!readCount("promotions", 8, &n) || !take(n * 8, "promotions", nullptr))
        return false;
    if (!readCount("private signers", 64, &n) || !take(n * 64, "private signers", nullptr))
        return false;
    if (!take(32, "the root call's account", nullptr))
        return false;
    const uint8_t *progPtr = nullptr;
    if (!take(32, "the root call's program", &progPtr))
        return false;
    ParallelShelfLezHash32 program{};
    std::memcpy(program.data(), progPtr, 32);

    size_t msgLen = 0;
    if (!readCount("root message", 1, &msgLen))
        return false;
    if (msgLen > kParallelShelfLezMaxInstructionBytes) {
        if (errOut)
            *errOut = QStringLiteral("root message of %1 bytes is over the limit").arg(msgLen);
        return false;
    }
    const uint8_t *msgPtr = nullptr;
    if (!take(msgLen, "the root message", &msgPtr))
        return false;

    if (programOut)
        *programOut = program;
    if (messageOut)
        *messageOut = QByteArray(reinterpret_cast<const char *>(msgPtr), static_cast<qsizetype>(msgLen));
    return true;
}

inline bool parallelShelfLezDecodePublicTxInstruction(
    const QByteArray &rawTx,
    const std::vector<ParallelShelfLezHash32> &acceptedPrograms,
    ParallelShelfLezInstruction *ixOut,
    ParallelShelfLezHash32 *programOut,
    QString *errOut = nullptr)
{
    ParallelShelfLezHash32 program{};
    QByteArray message;
    if (!parallelShelfLezDecodePublicRootCall(
            reinterpret_cast<const uint8_t *>(rawTx.constData()),
            static_cast<size_t>(rawTx.size()),
            &program, &message, errOut)) {
        return false;
    }
    const bool allowed = std::find(acceptedPrograms.begin(), acceptedPrograms.end(), program)
        != acceptedPrograms.end();
    if (!allowed) {
        if (errOut) {
            QStringList expected;
            for (const auto &p : acceptedPrograms)
                expected << parallelShelfLezBase58Encode32(p);
            const QString expStr = expected.isEmpty()
                ? QStringLiteral("a configured lez-chunk program")
                : expected.join(QStringLiteral(" or "));
            *errOut = QStringLiteral("transaction calls program %1, expected %2")
                .arg(parallelShelfLezBase58Encode32(program), expStr);
        }
        return false;
    }
    if (!parallelShelfLezDecodeInstructionBorsh(
            reinterpret_cast<const uint8_t *>(message.constData()),
            static_cast<size_t>(message.size()),
            ixOut, errOut)) {
        return false;
    }
    if (programOut)
        *programOut = program;
    return true;
}

inline bool parallelShelfLezParseProgramIds(const QStringList &programIds,
                                            std::vector<ParallelShelfLezHash32> *out,
                                            QString *errOut = nullptr)
{
    std::vector<ParallelShelfLezHash32> parsed;
    parsed.reserve(static_cast<size_t>(programIds.size()));
    for (const QString &id : programIds) {
        const QString clean = id.trimmed();
        if (clean.isEmpty())
            continue;
        ParallelShelfLezHash32 bytes{};
        QString decErr;
        if (!parallelShelfLezBase58Decode32(clean, &bytes, &decErr)) {
            if (errOut)
                *errOut = parallelShelfLezCheckErr(QStringLiteral("invalid lez-chunk program id: %1").arg(decErr));
            return false;
        }
        if (std::find(parsed.begin(), parsed.end(), bytes) == parsed.end())
            parsed.push_back(bytes);
    }
    if (parsed.empty()) {
        if (errOut)
            *errOut = parallelShelfLezCheckErr(QStringLiteral("no lez-chunk program id is configured"));
        return false;
    }
    if (out)
        *out = std::move(parsed);
    return true;
}

// ── Validation, verification & zstd decompression ───────────────────────────

inline bool parallelShelfLezValidatePiece(uint32_t index,
                                          uint32_t total,
                                          const QByteArray &data,
                                          QString *errOut = nullptr)
{
    if (total == 0 || total > kParallelShelfLezMaxPieces) {
        if (errOut) {
            *errOut = QStringLiteral("total must be in 1..=%1, got %2")
                .arg(kParallelShelfLezMaxPieces).arg(total);
        }
        return false;
    }
    if (index >= total) {
        if (errOut)
            *errOut = QStringLiteral("piece index (%1) must be < total (%2)").arg(index).arg(total);
        return false;
    }
    if (data.isEmpty()) {
        if (errOut)
            *errOut = QStringLiteral("piece data must not be empty");
        return false;
    }
    if (static_cast<size_t>(data.size()) > kParallelShelfLezMaxPiece) {
        if (errOut) {
            *errOut = QStringLiteral("piece data length %1 exceeds MAX_PIECE (%2)")
                .arg(data.size()).arg(kParallelShelfLezMaxPiece);
        }
        return false;
    }
    return true;
}

inline bool parallelShelfLezValidateManifest(const ParallelShelfLezManifest &m,
                                             QString *errOut = nullptr)
{
    size_t maxPiece = kParallelShelfLezMaxPieceV1;
    if (m.version == kParallelShelfLezVersion1) {
        if (m.encoding != kParallelShelfLezEncodingNone || m.originalSize != m.totalSize) {
            if (errOut) {
                *errOut = QStringLiteral("a version 1 manifest has no encoding: encoding must be 0 and original_size == total_size");
            }
            return false;
        }
        maxPiece = kParallelShelfLezMaxPieceV1;
    } else if (m.version == kParallelShelfLezVersion2) {
        if (m.encoding == kParallelShelfLezEncodingNone) {
            if (m.originalSize != m.totalSize) {
                if (errOut) {
                    *errOut = QStringLiteral("encoding 0 stores the file as is: original_size (%1) must equal total_size (%2)")
                        .arg(m.originalSize).arg(m.totalSize);
                }
                return false;
            }
        } else if (m.encoding != kParallelShelfLezEncodingZstd) {
            if (errOut)
                *errOut = QStringLiteral("unknown encoding %1 (0 = none, 1 = zstd)").arg(m.encoding);
            return false;
        }
        if (m.originalSize == 0 || m.originalSize > kParallelShelfLezMaxOriginalSize) {
            if (errOut) {
                *errOut = QStringLiteral("original_size must be in 1..=%1, got %2")
                    .arg(kParallelShelfLezMaxOriginalSize).arg(m.originalSize);
            }
            return false;
        }
        maxPiece = kParallelShelfLezMaxPiece;
    } else {
        if (errOut) {
            *errOut = QStringLiteral("unsupported manifest version %1, expected %2 or %3")
                .arg(m.version).arg(kParallelShelfLezVersion1).arg(kParallelShelfLezVersion2);
        }
        return false;
    }

    if (m.totalSize == 0) {
        if (errOut)
            *errOut = QStringLiteral("empty file is refused (total_size must be > 0)");
        return false;
    }
    if (m.pieceSize == 0 || static_cast<size_t>(m.pieceSize) > maxPiece) {
        if (errOut) {
            *errOut = QStringLiteral("piece_size must be in 1..=%1 for version %2, got %3")
                .arg(maxPiece).arg(m.version).arg(m.pieceSize);
        }
        return false;
    }
    if (m.total == 0 || m.total > kParallelShelfLezMaxPieces) {
        if (errOut) {
            *errOut = QStringLiteral("total must be in 1..=%1, got %2")
                .arg(kParallelShelfLezMaxPieces).arg(m.total);
        }
        return false;
    }
    const uint64_t expectedTotal = 1ULL + (m.totalSize - 1ULL) / static_cast<uint64_t>(m.pieceSize);
    if (expectedTotal != static_cast<uint64_t>(m.total)) {
        if (errOut) {
            *errOut = QStringLiteral("total (%1) does not match ceil(total_size %2 / piece_size %3) = %4")
                .arg(m.total).arg(m.totalSize).arg(m.pieceSize).arg(expectedTotal);
        }
        return false;
    }
    if (m.pieceTxs.size() != static_cast<size_t>(m.total)) {
        if (errOut) {
            *errOut = QStringLiteral("piece_txs length (%1) must equal total (%2)")
                .arg(m.pieceTxs.size()).arg(m.total);
        }
        return false;
    }
    const QByteArray fnUtf8 = m.filename.toUtf8();
    if (static_cast<size_t>(fnUtf8.size()) > kParallelShelfLezMaxFilename) {
        if (errOut) {
            *errOut = QStringLiteral("filename length %1 exceeds MAX_FILENAME (%2)")
                .arg(fnUtf8.size()).arg(kParallelShelfLezMaxFilename);
        }
        return false;
    }
    if (parallelShelfLezHasControlChar(m.filename)) {
        if (errOut)
            *errOut = QStringLiteral("filename must not contain control characters");
        return false;
    }
    const QByteArray mimeUtf8 = m.mime.toUtf8();
    if (static_cast<size_t>(mimeUtf8.size()) > kParallelShelfLezMaxMime) {
        if (errOut) {
            *errOut = QStringLiteral("mime length %1 exceeds MAX_MIME (%2)")
                .arg(mimeUtf8.size()).arg(kParallelShelfLezMaxMime);
        }
        return false;
    }
    if (parallelShelfLezHasControlChar(m.mime)) {
        if (errOut)
            *errOut = QStringLiteral("mime must not contain control characters");
        return false;
    }
    return true;
}

// Whether `p` can be piece `i` of this file: checked as each one arrives, so a
// list that lies is given up at the first wrong piece.
inline bool parallelShelfLezPieceFits(const ParallelShelfLezManifest &manifest, size_t i,
                                      const ParallelShelfLezPiece &p, QString *errOut = nullptr)
{
    QString why;
    const uint64_t before = static_cast<uint64_t>(i) * manifest.pieceSize;
    const uint64_t expectedLen = std::min<uint64_t>(manifest.pieceSize,
        manifest.totalSize > before ? manifest.totalSize - before : 0);
    if (p.root != manifest.root)
        why = QStringLiteral("piece %1 root mismatch: piece has %2, manifest has %3")
            .arg(i).arg(parallelShelfLezHexEncode32(p.root), parallelShelfLezHexEncode32(manifest.root));
    else if (p.index != static_cast<uint32_t>(i))
        why = QStringLiteral("piece %1 index mismatch: piece has %2, expected %1").arg(i).arg(p.index);
    else if (p.total != manifest.total)
        why = QStringLiteral("piece %1 total mismatch: piece has %2, manifest has %3")
            .arg(i).arg(p.total).arg(manifest.total);
    else if (!parallelShelfLezValidatePiece(p.index, p.total, p.data, &why))
        ;
    else if (static_cast<uint64_t>(p.data.size()) != expectedLen)
        why = QStringLiteral("piece %1 length is %2, expected %3").arg(i).arg(p.data.size()).arg(expectedLen);
    if (errOut && !why.isEmpty())
        *errOut = why;
    return why.isEmpty();
}

inline bool parallelShelfLezVerifyAndReassembleStored(
    const ParallelShelfLezManifest &manifest,
    const std::vector<ParallelShelfLezPiece> &pieces,
    QByteArray *storedOut,
    QString *errOut = nullptr)
{
    if (!parallelShelfLezValidateManifest(manifest, errOut))
        return false;
    if (pieces.size() != static_cast<size_t>(manifest.total)) {
        if (errOut) {
            *errOut = QStringLiteral("expected %1 pieces, got %2")
                .arg(manifest.total).arg(pieces.size());
        }
        return false;
    }
    if (manifest.totalSize > kParallelShelfLezMaxFileBytes) {
        if (errOut)
            *errOut = QStringLiteral("stored size exceeds 128 MiB limit");
        return false;
    }

    std::vector<ParallelShelfLezHash32> leaves;
    leaves.reserve(pieces.size());
    QByteArray assembled;
    assembled.reserve(static_cast<qsizetype>(manifest.totalSize));

    for (size_t i = 0; i < pieces.size(); ++i) {
        const ParallelShelfLezPiece &p = pieces[i];
        if (!parallelShelfLezPieceFits(manifest, i, p, errOut))
            return false;
        leaves.push_back(parallelShelfLezLeafHash(
            p.index,
            reinterpret_cast<const uint8_t *>(p.data.constData()),
            static_cast<size_t>(p.data.size())));
        assembled.append(p.data);
    }

    ParallelShelfLezHash32 computedRoot{};
    if (!parallelShelfLezMerkleRootFromLeaves(leaves, &computedRoot, errOut))
        return false;
    if (computedRoot != manifest.root) {
        if (errOut) {
            *errOut = QStringLiteral("Merkle root mismatch: computed %1, manifest has %2")
                .arg(parallelShelfLezHexEncode32(computedRoot),
                     parallelShelfLezHexEncode32(manifest.root));
        }
        return false;
    }
    if (static_cast<uint64_t>(assembled.size()) != manifest.totalSize) {
        if (errOut) {
            *errOut = QStringLiteral("reassembled size %1 does not match manifest total_size %2")
                .arg(assembled.size()).arg(manifest.totalSize);
        }
        return false;
    }
    if (storedOut)
        *storedOut = std::move(assembled);
    return true;
}

// Decompresses a zstd stream without preallocating `cap`. Stops immediately if
// decoded output would exceed `cap` bytes (zip-bomb guard).
inline bool parallelShelfLezZstdDecompressCapped(const QByteArray &stored,
                                                 uint64_t cap,
                                                 QByteArray *out,
                                                 QString *errOut = nullptr)
{
    if (!out)
        return false;
    out->clear();
    if (stored.isEmpty()) {
        if (errOut)
            *errOut = QStringLiteral("zstd decompression failed: empty stream");
        return false;
    }
    struct DStreamGuard {
        ZSTD_DStream *ds = nullptr;
        ~DStreamGuard()
        {
            if (ds)
                ZSTD_freeDStream(ds);
        }
    } guard;
    guard.ds = ZSTD_createDStream();
    if (!guard.ds) {
        if (errOut)
            *errOut = QStringLiteral("zstd: failed to create decompression stream");
        return false;
    }
    const size_t initRet = ZSTD_initDStream(guard.ds);
    if (ZSTD_isError(initRet)) {
        if (errOut) {
            *errOut = QStringLiteral("zstd: %1")
                .arg(QString::fromUtf8(ZSTD_getErrorName(initRet)));
        }
        return false;
    }

    ZSTD_inBuffer input{ stored.constData(), static_cast<size_t>(stored.size()), 0 };
    std::vector<char> chunk(65536);
    size_t lastRet = 1;
    bool sawFrame = false;

    while (input.pos < input.size || lastRet != 0) {
        ZSTD_outBuffer output{ chunk.data(), chunk.size(), 0 };
        const size_t prevInPos = input.pos;
        const size_t ret = ZSTD_decompressStream(guard.ds, &output, &input);
        if (ZSTD_isError(ret)) {
            if (errOut) {
                *errOut = QStringLiteral("zstd decompression failed: %1")
                    .arg(QString::fromUtf8(ZSTD_getErrorName(ret)));
            }
            out->clear();
            return false;
        }
        if (output.pos > 0) {
            const uint64_t curSize = static_cast<uint64_t>(out->size());
            if (curSize > cap || static_cast<uint64_t>(output.pos) > cap - curSize) {
                if (errOut) {
                    *errOut = QStringLiteral("zstd stream decompresses to more than original_size (%1 bytes): refused")
                        .arg(cap);
                }
                out->clear();
                return false;
            }
            out->append(chunk.data(), static_cast<qsizetype>(output.pos));
        }
        lastRet = ret;
        if (ret == 0)
            sawFrame = true;
        if (input.pos == prevInPos && output.pos == 0 && lastRet != 0) {
            if (errOut)
                *errOut = QStringLiteral("zstd decompression failed: truncated frame");
            out->clear();
            return false;
        }
    }

    if (!sawFrame || lastRet != 0) {
        if (errOut)
            *errOut = QStringLiteral("zstd decompression failed: incomplete frame");
        out->clear();
        return false;
    }
    return true;
}

inline bool parallelShelfLezDecodeStored(const ParallelShelfLezManifest &manifest,
                                         const QByteArray &stored,
                                         QByteArray *originalOut,
                                         QString *errOut = nullptr)
{
    QByteArray original;
    if (manifest.encoding == kParallelShelfLezEncodingNone) {
        original = stored;
    } else if (manifest.encoding == kParallelShelfLezEncodingZstd) {
        if (!parallelShelfLezZstdDecompressCapped(stored, manifest.originalSize, &original, errOut))
            return false;
    } else {
        if (errOut)
            *errOut = QStringLiteral("unknown encoding %1").arg(manifest.encoding);
        return false;
    }

    if (static_cast<uint64_t>(original.size()) != manifest.originalSize) {
        if (errOut) {
            *errOut = QStringLiteral("decoded size %1 does not match manifest original_size %2")
                .arg(original.size()).arg(manifest.originalSize);
        }
        return false;
    }

    const ParallelShelfLezHash32 computedSha = parallelShelfLezSha256(original);
    if (computedSha != manifest.fileSha256) {
        if (errOut) {
            *errOut = QStringLiteral("file SHA-256 mismatch: computed %1, manifest has %2")
                .arg(parallelShelfLezHexEncode32(computedSha),
                     parallelShelfLezHexEncode32(manifest.fileSha256));
        }
        return false;
    }
    if (originalOut)
        *originalOut = std::move(original);
    return true;
}

// ── JSON-RPC `getTransaction` parsing ───────────────────────────────────────

inline bool parallelShelfLezRpcResultBytes(const QJsonValue &result,
                                           QByteArray *rawOut,
                                           QString *errOut = nullptr)
{
    if (result.isNull() || result.isUndefined()) {
        if (errOut)
            *errOut = QStringLiteral("transaction not found on LEZ");
        return false;
    }
    if (!result.isArray()) {
        if (errOut)
            *errOut = QStringLiteral("getTransaction answered in an unexpected shape");
        return false;
    }
    const QJsonArray arr = result.toArray();
    if (arr.size() != 2) {
        if (errOut)
            *errOut = QStringLiteral("getTransaction answered in an unexpected shape");
        return false;
    }
    if (!arr.at(0).isString()) {
        if (errOut)
            *errOut = QStringLiteral("getTransaction's transaction is not a string");
        return false;
    }
    const QString text = arr.at(0).toString();
    if (text.toUtf8().size() > kParallelShelfLezMaxRpcResponseBytes) {
        if (errOut)
            *errOut = QStringLiteral("transaction exceeds size limit");
        return false;
    }
    if (!arr.at(1).isDouble() || arr.at(1).toInteger(-1) < 0) {
        if (errOut)
            *errOut = QStringLiteral("getTransaction's block id is not a number");
        return false;
    }
    return parallelShelfLezBase64Decode(text, rawOut, errOut);
}

inline bool parallelShelfLezExtractInstructionFromRpcResult(
    const QJsonValue &result,
    const ParallelShelfLezHash32 &expectedHash,
    const std::vector<ParallelShelfLezHash32> &acceptedPrograms,
    ParallelShelfLezInstruction *ixOut,
    ParallelShelfLezHash32 *programOut,
    QString *errOut = nullptr)
{
    QByteArray raw;
    if (!parallelShelfLezRpcResultBytes(result, &raw, errOut))
        return false;
    if (raw.isEmpty() || static_cast<uint8_t>(raw.at(0)) != 0u) {
        if (errOut)
            *errOut = QStringLiteral("the sequencer answered with another transaction than the one asked for");
        return false;
    }
    const ParallelShelfLezHash32 actualHash = parallelShelfLezSha256(
        reinterpret_cast<const uint8_t *>(raw.constData()) + 1,
        static_cast<size_t>(raw.size() - 1));
    if (actualHash != expectedHash) {
        if (errOut)
            *errOut = QStringLiteral("the sequencer answered with another transaction than the one asked for");
        return false;
    }
    return parallelShelfLezDecodePublicTxInstruction(raw, acceptedPrograms, ixOut, programOut, errOut);
}

inline bool parallelShelfLezParseRpcResponse(
    const QByteArray &body,
    const ParallelShelfLezHash32 &expectedHash,
    const std::vector<ParallelShelfLezHash32> &acceptedPrograms,
    ParallelShelfLezInstruction *ixOut,
    ParallelShelfLezHash32 *programOut,
    QString *errOut = nullptr)
{
    if (body.size() > kParallelShelfLezMaxRpcResponseBytes) {
        if (errOut)
            *errOut = QStringLiteral("LEZ RPC response exceeded maximum allowed size");
        return false;
    }
    QJsonParseError parseErr;
    const QJsonDocument doc = QJsonDocument::fromJson(body, &parseErr);
    if (parseErr.error != QJsonParseError::NoError || !doc.isObject()) {
        if (errOut) {
            *errOut = QStringLiteral("LEZ RPC returned invalid JSON: %1")
                .arg(parseErr.error != QJsonParseError::NoError
                         ? parseErr.errorString()
                         : QStringLiteral("root is not an object"));
        }
        return false;
    }
    const QJsonObject root = doc.object();
    if (root.contains(QStringLiteral("error")) && !root.value(QStringLiteral("error")).isNull()) {
        const QJsonValue errVal = root.value(QStringLiteral("error"));
        QString msg;
        if (errVal.isObject() && errVal.toObject().value(QStringLiteral("message")).isString()) {
            msg = errVal.toObject().value(QStringLiteral("message")).toString();
        } else if (errVal.isObject()) {
            msg = QString::fromUtf8(QJsonDocument(errVal.toObject()).toJson(QJsonDocument::Compact));
        } else {
            msg = errVal.toVariant().toString();
        }
        if (errOut)
            *errOut = QStringLiteral("LEZ RPC error: %1").arg(msg);
        return false;
    }
    if (!root.contains(QStringLiteral("result"))) {
        if (errOut)
            *errOut = QStringLiteral("LEZ RPC response missing `result` field");
        return false;
    }
    return parallelShelfLezExtractInstructionFromRpcResult(
        root.value(QStringLiteral("result")),
        expectedHash,
        acceptedPrograms,
        ixOut,
        programOut,
        errOut);
}

// ── Staging file path & metadata helpers ────────────────────────────────────

inline QString parallelShelfLezCleanDisplayText(const QString &raw, int maxLen)
{
    QString out;
    out.reserve(qMin(raw.size(), maxLen));
    for (int i = 0; i < raw.size() && out.size() < maxLen; ++i) {
        const QChar c = raw.at(i);
        if (c.category() == QChar::Other_Control)
            continue;
        out.append(c);
    }
    return out.trimmed();
}

inline QString parallelShelfLezBareMime(const QString &mime)
{
    QString s = mime.trimmed().toLower();
    const int semi = s.indexOf(QLatin1Char(';'));
    if (semi >= 0)
        s = s.left(semi).trimmed();
    return s;
}

inline QString parallelShelfLezExtFromMime(const QString &mime)
{
    const QString bare = parallelShelfLezBareMime(mime);
    if (bare == QLatin1String("application/pdf")) return QStringLiteral("pdf");
    if (bare == QLatin1String("application/epub+zip")) return QStringLiteral("epub");
    if (bare == QLatin1String("text/plain")) return QStringLiteral("txt");
    if (bare == QLatin1String("text/markdown") || bare == QLatin1String("text/x-markdown"))
        return QStringLiteral("md");
    if (bare == QLatin1String("audio/mpeg") || bare == QLatin1String("audio/mp3"))
        return QStringLiteral("mp3");
    if (bare == QLatin1String("audio/mp4") || bare == QLatin1String("audio/x-m4a")
            || bare == QLatin1String("audio/m4a"))
        return QStringLiteral("m4a");
    if (bare == QLatin1String("audio/ogg") || bare == QLatin1String("application/ogg"))
        return QStringLiteral("ogg");
    return QString();
}

// Allocates a staging file path strictly inside core's own staging folder via
// path_guard.h, never in the install folder, ~/Downloads, or global /tmp.
inline QString parallelShelfLezStagePath(const QString &rawFilename,
                                         const QString &contentType,
                                         bool isPdf)
{
    QString cleaned = parallelShelfCleanFileName(rawFilename);
    if (cleaned.isEmpty()) {
        const QString ext = !parallelShelfLezExtFromMime(contentType).isEmpty()
            ? parallelShelfLezExtFromMime(contentType)
            : (isPdf ? QStringLiteral("pdf") : QStringLiteral("bin"));
        cleaned = QStringLiteral("lez-fetch.") + ext;
    }

    return parallelShelfNewStagePath(cleaned);
}

// ── Bounded-parallel HTTP JSON-RPC fetcher on a dedicated QThread ───────────

struct ParallelShelfLezFetchedTx {
    ParallelShelfLezInstruction instruction;
    ParallelShelfLezHash32 program{};
};

class ParallelShelfLezFetchThread : public QThread
{
public:
    QString rpcUrl;
    QStringList acceptedProgramIds;
    QString cid;
    QString expectedSha256;
    qint64 maxBytes = 0;
    int rpcTimeoutMs = kParallelShelfLezRpcTimeoutMs;
    int wholeTimeoutMs = kParallelShelfLezWholeTimeoutMs;

    QJsonObject result;
    QString error;

protected:
    void run() override
    {
        ParallelShelfLezHash32 manifestHash{};
        if (!parallelShelfLezParseCid(cid, &manifestHash)) {
            error = parallelShelfLezCheckErr(QStringLiteral("invalid lez-chunk CID"));
            return;
        }

        const QString expSha = expectedSha256.trimmed().toLower();
        ParallelShelfLezHash32 expShaBytes{};
        const bool hasExpectedSha = !expSha.isEmpty();
        if (hasExpectedSha) {
            QString hexErr;
            if (!parallelShelfLezHexDecode32(expSha, &expShaBytes, &hexErr)) {
                error = parallelShelfLezCheckErr(QStringLiteral("invalid expected SHA-256: %1").arg(hexErr));
                return;
            }
        }

        const QUrl url(rpcUrl.trimmed());
        if (!url.isValid() || (url.scheme() != QLatin1String("http")
                && url.scheme() != QLatin1String("https"))
                || url.host().isEmpty()) {
            error = parallelShelfLezCheckErr(QStringLiteral("invalid LEZ RPC URL"));
            return;
        }

        std::vector<ParallelShelfLezHash32> acceptedPrograms;
        if (!parallelShelfLezParseProgramIds(acceptedProgramIds, &acceptedPrograms, &error))
            return;

        QNetworkAccessManager nam;
        const QDeadlineTimer whole(wholeTimeoutMs);

        // `fits` looks at each answer as it comes; the first that does not fit ends it all.
        using Fits = std::function<bool(size_t, const ParallelShelfLezInstruction &, QString *)>;
        auto fetchBatch = [&](const std::vector<ParallelShelfLezHash32> &hashes,
                              const std::vector<ParallelShelfLezHash32> &programs,
                              const Fits &fits,
                              std::vector<ParallelShelfLezFetchedTx> *outList,
                              QString *batchErr) -> bool {
            if (hashes.empty()) {
                outList->clear();
                return true;
            }
            outList->assign(hashes.size(), ParallelShelfLezFetchedTx{});

            struct ReplyState {
                QByteArray buf;
                bool oversized = false;
                bool timedOut = false;
            };

            QEventLoop loop;
            size_t nextIdx = 0;
            size_t inFlight = 0;
            bool failed = false;
            QString firstErr;
            std::vector<QNetworkReply *> activeReplies;

            auto abortActive = [&]() {
                std::vector<QNetworkReply *> copy = activeReplies;
                for (QNetworkReply *r : copy) {
                    if (r)
                        r->abort();
                }
            };

            QTimer giveUp;
            giveUp.setSingleShot(true);
            QObject::connect(&giveUp, &QTimer::timeout, &loop, [&]() {
                failed = true;
                firstErr = QStringLiteral("LEZ took too long to send this file");
                abortActive();
            });
            giveUp.start(static_cast<int>(whole.remainingTime()));

            std::function<void()> dispatch;
            dispatch = [&]() {
                while (!failed && inFlight < kParallelShelfLezMaxConcurrentRpc && nextIdx < hashes.size()) {
                    const size_t idx = nextIdx++;
                    const ParallelShelfLezHash32 txHash = hashes[idx];
                    const QString txHex = parallelShelfLezHexEncode32(txHash);

                    QJsonObject reqObj;
                    reqObj.insert(QStringLiteral("jsonrpc"), QStringLiteral("2.0"));
                    reqObj.insert(QStringLiteral("id"), 1);
                    reqObj.insert(QStringLiteral("method"), QStringLiteral("getTransaction"));
                    QJsonArray params;
                    params.append(txHex);
                    reqObj.insert(QStringLiteral("params"), params);
                    const QByteArray reqBody = QJsonDocument(reqObj).toJson(QJsonDocument::Compact);

                    QNetworkRequest req(url);
                    req.setHeader(QNetworkRequest::ContentTypeHeader, QByteArrayLiteral("application/json"));
                    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                                     QNetworkRequest::ManualRedirectPolicy);
                    req.setTransferTimeout(rpcTimeoutMs);

                    QNetworkReply *reply = nam.post(req, reqBody);
                    ++inFlight;
                    activeReplies.push_back(reply);

                    auto rstate = std::make_shared<ReplyState>();
                    QTimer *timer = new QTimer(reply);
                    timer->setSingleShot(true);
                    QObject::connect(timer, &QTimer::timeout, reply, [reply, rstate]() {
                        rstate->timedOut = true;
                        reply->abort();
                    });
                    timer->start(rpcTimeoutMs);

                    QObject::connect(reply, &QNetworkReply::readyRead, reply, [reply, rstate]() {
                        if (rstate->oversized)
                            return;
                        const qint64 limit = qint64(kParallelShelfLezMaxRpcResponseBytes) + 1
                            - qint64(rstate->buf.size());
                        if (limit <= 0) {
                            rstate->oversized = true;
                            reply->abort();
                            return;
                        }
                        const QByteArray chunk = reply->read(limit);
                        rstate->buf.append(chunk);
                        if (rstate->buf.size() > kParallelShelfLezMaxRpcResponseBytes) {
                            rstate->oversized = true;
                            reply->abort();
                        }
                    });

                    QObject::connect(reply, &QNetworkReply::finished, &loop,
                                     [&, idx, txHash, txHex, reply, timer, rstate]() {
                        timer->stop();
                        auto it = std::find(activeReplies.begin(), activeReplies.end(), reply);
                        if (it != activeReplies.end())
                            activeReplies.erase(it);
                        if (inFlight > 0)
                            --inFlight;

                        if (!failed) {
                            if (!rstate->oversized) {
                                const qint64 rem = qint64(kParallelShelfLezMaxRpcResponseBytes) + 1
                                    - qint64(rstate->buf.size());
                                if (rem > 0)
                                    rstate->buf.append(reply->read(rem));
                                if (rstate->buf.size() > kParallelShelfLezMaxRpcResponseBytes)
                                    rstate->oversized = true;
                            }

                            QString parseErr;
                            const int httpStatus = reply->attribute(
                                QNetworkRequest::HttpStatusCodeAttribute).toInt();
                            if (rstate->oversized) {
                                parseErr = QStringLiteral("LEZ RPC response exceeded maximum allowed size");
                            } else if (rstate->timedOut) {
                                parseErr = QStringLiteral("LEZ RPC getTransaction(%1) timed out").arg(txHex);
                            } else if (reply->error() != QNetworkReply::NoError) {
                                parseErr = QStringLiteral("LEZ RPC getTransaction(%1) failed: %2")
                                    .arg(txHex, reply->errorString());
                            } else if (httpStatus < 200 || httpStatus >= 300) {
                                parseErr = QStringLiteral("LEZ RPC getTransaction(%1) returned HTTP %2")
                                    .arg(txHex).arg(httpStatus);
                            } else {
                                ParallelShelfLezFetchedTx fetched;
                                if (parallelShelfLezParseRpcResponse(
                                        rstate->buf, txHash, programs,
                                        &fetched.instruction, &fetched.program, &parseErr)
                                        && fits(idx, fetched.instruction, &parseErr)) {
                                    (*outList)[idx] = std::move(fetched);
                                }
                            }

                            if (!parseErr.isEmpty()) {
                                failed = true;
                                firstErr = parseErr;
                                abortActive();
                            }
                        }

                        reply->deleteLater();

                        if (!failed && nextIdx < hashes.size())
                            dispatch();
                        if (inFlight == 0 && (failed || nextIdx >= hashes.size()))
                            loop.quit();
                    });
                }
            };

            dispatch();
            if (inFlight > 0)
                loop.exec();

            if (failed) {
                if (batchErr)
                    *batchErr = firstErr;
                return false;
            }
            return true;
        };

        // 1. Fetch & validate manifest transaction
        std::vector<ParallelShelfLezFetchedTx> manifestList;
        QString rpcErr;
        const Fits isManifest = [](size_t, const ParallelShelfLezInstruction &got, QString *why) {
            if (got.kind == ParallelShelfLezInstruction::Kind::Manifest)
                return true;
            *why = QStringLiteral("handle points to a Piece transaction, expected a Manifest");
            return false;
        };
        if (!fetchBatch({ manifestHash }, acceptedPrograms, isManifest, &manifestList, &rpcErr)) {
            error = parallelShelfLezCheckErr(rpcErr);
            return;
        }
        const ParallelShelfLezManifest manifest = manifestList[0].instruction.manifest;
        const ParallelShelfLezHash32 manifestProgram = manifestList[0].program;

        QString valErr;
        if (!parallelShelfLezValidateManifest(manifest, &valErr)) {
            error = parallelShelfLezCheckErr(valErr);
            return;
        }

        // 2. Enforce file size limits BEFORE fetching pieces
        const uint64_t effectiveMax = (maxBytes > 0
                && static_cast<uint64_t>(maxBytes) < kParallelShelfLezMaxFileBytes)
            ? static_cast<uint64_t>(maxBytes)
            : kParallelShelfLezMaxFileBytes;
        const uint64_t largest = std::max(manifest.totalSize, manifest.originalSize);
        if (largest > kParallelShelfLezMaxFileBytes) {
            error = parallelShelfLezCheckErr(
                QStringLiteral("file size (%1 bytes) exceeds the 128 MiB limit").arg(largest));
            return;
        }
        if (largest > effectiveMax) {
            error = parallelShelfLezCheckErr(
                QStringLiteral("file size (%1 bytes) exceeds the %2-byte limit")
                    .arg(largest).arg(effectiveMax));
            return;
        }
        if (hasExpectedSha && manifest.fileSha256 != expShaBytes) {
            error = parallelShelfLezCheckErr(
                QStringLiteral("file SHA-256 mismatch: expected %1, manifest has %2")
                    .arg(expSha, parallelShelfLezHexEncode32(manifest.fileSha256)));
            return;
        }

        // 3. Fetch all pieces (at most 4 RPC calls in flight; every piece must call
        //    the same program as the manifest)
        std::vector<ParallelShelfLezFetchedTx> pieceTxs;
        const Fits isPiece = [&manifest](size_t i, const ParallelShelfLezInstruction &got, QString *why) {
            if (got.kind == ParallelShelfLezInstruction::Kind::Piece)
                return parallelShelfLezPieceFits(manifest, i, got.piece, why);
            *why = QStringLiteral("expected a Piece instruction, got a Manifest");
            return false;
        };
        if (!fetchBatch(manifest.pieceTxs, { manifestProgram }, isPiece, &pieceTxs, &rpcErr)) {
            error = parallelShelfLezCheckErr(rpcErr);
            return;
        }

        std::vector<ParallelShelfLezPiece> pieces;
        pieces.reserve(pieceTxs.size());
        for (ParallelShelfLezFetchedTx &tx : pieceTxs)
            pieces.push_back(std::move(tx.instruction.piece));

        // 4. Verify leaves, Merkle root, stored length, zstd decode (capped),
        //    original length, manifest SHA-256, and expectedSha256.
        QByteArray stored;
        if (!parallelShelfLezVerifyAndReassembleStored(manifest, pieces, &stored, &valErr)) {
            error = parallelShelfLezCheckErr(valErr);
            return;
        }
        pieces.clear();

        QByteArray original;
        if (!parallelShelfLezDecodeStored(manifest, stored, &original, &valErr)) {
            error = parallelShelfLezCheckErr(valErr);
            return;
        }
        stored.clear();

        const ParallelShelfLezHash32 actualSha = parallelShelfLezSha256(original);
        const QString actualShaHex = parallelShelfLezHexEncode32(actualSha);
        if (hasExpectedSha && actualSha != expShaBytes) {
            error = parallelShelfLezCheckErr(
                QStringLiteral("file SHA-256 mismatch: expected %1, got %2")
                    .arg(expSha, actualShaHex));
            return;
        }

        // 5. Write verified file into core's own staging folder via path_guard.h
        const bool isPdf = original.startsWith("%PDF-");
        const QString cleanFilename = parallelShelfLezCleanDisplayText(
            manifest.filename, static_cast<int>(kParallelShelfLezMaxFilename));
        const QString bareMime = parallelShelfLezBareMime(manifest.mime);
        const QString contentType = (isPdf && (bareMime.isEmpty()
                || bareMime == QLatin1String("application/octet-stream")))
            ? QStringLiteral("application/pdf")
            : manifest.mime.trimmed();

        const QString destPath = parallelShelfLezStagePath(cleanFilename, contentType, isPdf);
        if (destPath.isEmpty()) {
            error = QStringLiteral("Could not prepare a staging file.");
            return;
        }

        QFile outFile(destPath);
        if (!outFile.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            error = QStringLiteral("Could not write the file from LEZ.");
            return;
        }
        const qint64 written = outFile.write(original);
        const bool flushed = outFile.flush();
        const QFileDevice::FileError fErr = outFile.error();
        outFile.close();
        if (written != original.size() || !flushed || fErr != QFileDevice::NoError) {
            QFile::remove(destPath);
            error = QStringLiteral("Could not write the file from LEZ.");
            return;
        }

        QJsonObject outObj;
        outObj.insert(QStringLiteral("path"), destPath);
        outObj.insert(QStringLiteral("size"), static_cast<double>(original.size()));
        outObj.insert(QStringLiteral("sha256"), actualShaHex);
        outObj.insert(QStringLiteral("filename"), cleanFilename);
        outObj.insert(QStringLiteral("contentType"), contentType);
        outObj.insert(QStringLiteral("source"), QStringLiteral("LEZ"));
        result = outObj;
    }
};

inline QJsonObject parallelShelfFetchLezToDirWithRpc(const QString &cid,
                                                     const QString &expectedSha256,
                                                     qint64 maxBytes,
                                                     const QString &rpcUrl,
                                                     const QStringList &acceptedProgramIds,
                                                     QString *errOut = nullptr,
                                                     int rpcTimeoutMs = kParallelShelfLezRpcTimeoutMs,
                                                     int wholeTimeoutMs = kParallelShelfLezWholeTimeoutMs)
{
    ParallelShelfLezFetchThread worker;
    worker.rpcUrl = rpcUrl;
    worker.acceptedProgramIds = acceptedProgramIds;
    worker.cid = cid;
    worker.expectedSha256 = expectedSha256;
    worker.maxBytes = maxBytes;
    worker.rpcTimeoutMs = rpcTimeoutMs > 0 ? rpcTimeoutMs : kParallelShelfLezRpcTimeoutMs;
    worker.wholeTimeoutMs = wholeTimeoutMs;
    worker.start();
    worker.wait();
    if (worker.result.isEmpty()) {
        if (errOut) {
            *errOut = worker.error.isEmpty()
                ? QStringLiteral("Could not fetch from LEZ.")
                : worker.error;
        }
        return QJsonObject();
    }
    return worker.result;
}

inline QJsonObject parallelShelfFetchLezToDir(const QString &cid,
                                              const QString &expectedSha256,
                                              qint64 maxBytes,
                                              QString *errOut = nullptr)
{
    const ParallelShelfLezNetwork net = parallelShelfLezNetwork();
    return parallelShelfFetchLezToDirWithRpc(
        cid,
        expectedSha256,
        maxBytes,
        net.rpcUrl,
        net.lezChunkPrograms,
        errOut);
}

#include "lez_file.h"
#include "lez_network.h"

#include <QByteArray>
#include <QCoreApplication>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QHostAddress>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonValue>
#include <QList>
#include <QMutex>
#include <QMutexLocker>
#include <QString>
#include <QStringList>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QThread>
#include <QTimer>

#include <zstd.h>

#include <atomic>
#include <cstdio>
#include <cstring>
#include <future>
#include <memory>
#include <vector>

namespace {

int gFailures = 0;

void check(bool cond, const char *msg)
{
    if (!cond) {
        std::fprintf(stderr, "LEZ_FILE_FAIL: %s\n", msg);
        ++gFailures;
    }
}

void appendU32LE(QByteArray &out, uint32_t v)
{
    out.append(static_cast<char>(v & 0xffu));
    out.append(static_cast<char>((v >> 8) & 0xffu));
    out.append(static_cast<char>((v >> 16) & 0xffu));
    out.append(static_cast<char>((v >> 24) & 0xffu));
}

void appendU64LE(QByteArray &out, uint64_t v)
{
    for (int i = 0; i < 8; ++i)
        out.append(static_cast<char>((v >> (i * 8)) & 0xffu));
}

void appendHash32(QByteArray &out, const ParallelShelfLezHash32 &h)
{
    out.append(reinterpret_cast<const char *>(h.data()), 32);
}

QByteArray encodeInstructionBorsh(const ParallelShelfLezInstruction &ix)
{
    QByteArray out;
    if (ix.kind == ParallelShelfLezInstruction::Kind::Piece) {
        out.append(char(0));
        appendHash32(out, ix.piece.root);
        appendU32LE(out, ix.piece.index);
        appendU32LE(out, ix.piece.total);
        appendU32LE(out, static_cast<uint32_t>(ix.piece.data.size()));
        out.append(ix.piece.data);
    } else {
        const auto &m = ix.manifest;
        out.append(char(1));
        out.append(static_cast<char>(m.version));
        appendHash32(out, m.root);
        appendU64LE(out, m.totalSize);
        appendU32LE(out, m.pieceSize);
        appendU32LE(out, m.total);
        appendHash32(out, m.fileSha256);
        const QByteArray fn = m.filename.toUtf8();
        appendU32LE(out, static_cast<uint32_t>(fn.size()));
        out.append(fn);
        const QByteArray mime = m.mime.toUtf8();
        appendU32LE(out, static_cast<uint32_t>(mime.size()));
        out.append(mime);
        appendU32LE(out, static_cast<uint32_t>(m.pieceTxs.size()));
        for (const auto &tx : m.pieceTxs)
            appendHash32(out, tx);
        if (m.version == kParallelShelfLezVersion2) {
            out.append(static_cast<char>(m.encoding));
            appendU64LE(out, m.originalSize);
        }
    }
    return out;
}

// Exact LEZ v0.4.1 LeeTransaction::Public Borsh layout (matching lez_chunk.rs).
QByteArray encodePublicTxBorsh(const ParallelShelfLezHash32 &sender,
                               const ParallelShelfLezHash32 &program,
                               const ParallelShelfLezInstruction &ix)
{
    const QByteArray msg = encodeInstructionBorsh(ix);
    QByteArray out;
    out.append(char(0));          // Public variant
    appendU32LE(out, 1u);         // actors: 1
    appendHash32(out, sender);
    appendHash32(out, program);
    out.append(char(1));          // Authority::Signer
    appendU32LE(out, 1u);         // authorized_accounts: 1
    appendHash32(out, sender);
    appendU32LE(out, 0u);         // promotions: 0
    appendU32LE(out, 0u);         // private_signers: 0
    appendHash32(out, sender);    // root call to.account_id
    appendHash32(out, program);   // root call to.program_account_id
    appendU32LE(out, static_cast<uint32_t>(msg.size()));
    out.append(msg);
    appendU32LE(out, 0u);         // nonces
    out.append(char(0));          // fee: None
    appendU32LE(out, 0u);         // admission_evidence
    return out;
}

ParallelShelfLezHash32 txIdOf(const QByteArray &rawTx)
{
    return parallelShelfLezSha256(
        reinterpret_cast<const uint8_t *>(rawTx.constData()) + 1,
        static_cast<size_t>(rawTx.size() - 1));
}

QByteArray zstdCompress(const QByteArray &in)
{
    const size_t bound = ZSTD_compressBound(static_cast<size_t>(in.size()));
    QByteArray out(static_cast<qsizetype>(bound), Qt::Uninitialized);
    const size_t sz = ZSTD_compress(
        out.data(), bound,
        in.constData(), static_cast<size_t>(in.size()),
        3);
    if (ZSTD_isError(sz))
        return QByteArray();
    out.resize(static_cast<qsizetype>(sz));
    return out;
}

QByteArray patternMod251(size_t len)
{
    QByteArray out(static_cast<qsizetype>(len), Qt::Uninitialized);
    for (size_t i = 0; i < len; ++i)
        out[static_cast<qsizetype>(i)] = static_cast<char>(i % 251);
    return out;
}

struct BuiltFile {
    ParallelShelfLezManifest manifest;
    std::vector<ParallelShelfLezPiece> pieces;
    QByteArray manifestTx;
    ParallelShelfLezHash32 manifestHash{};
    std::vector<QByteArray> pieceRawTxs;
};

BuiltFile buildTestFile(const QByteArray &original,
                        uint8_t version,
                        uint8_t encoding,
                        uint32_t pieceSize,
                        const QString &filename,
                        const QString &mime,
                        const ParallelShelfLezHash32 &sender,
                        const ParallelShelfLezHash32 &manifestProgram,
                        const ParallelShelfLezHash32 &pieceProgram)
{
    const QByteArray stored = (encoding == kParallelShelfLezEncodingZstd)
        ? zstdCompress(original)
        : original;
    BuiltFile bf;
    const uint32_t total = static_cast<uint32_t>(
        (static_cast<uint64_t>(stored.size()) + pieceSize - 1) / pieceSize);

    std::vector<ParallelShelfLezHash32> leaves;
    leaves.reserve(total);
    for (uint32_t i = 0; i < total; ++i) {
        const qsizetype off = static_cast<qsizetype>(uint64_t(i) * pieceSize);
        const qsizetype len = qMin(static_cast<qsizetype>(pieceSize), stored.size() - off);
        const QByteArray slice = stored.mid(off, len);
        leaves.push_back(parallelShelfLezLeafHash(
            i,
            reinterpret_cast<const uint8_t *>(slice.constData()),
            static_cast<size_t>(slice.size())));
    }
    ParallelShelfLezHash32 root{};
    parallelShelfLezMerkleRootFromLeaves(leaves, &root);

    bf.manifest.version = version;
    bf.manifest.root = root;
    bf.manifest.totalSize = static_cast<uint64_t>(stored.size());
    bf.manifest.pieceSize = pieceSize;
    bf.manifest.total = total;
    bf.manifest.fileSha256 = parallelShelfLezSha256(original);
    bf.manifest.filename = filename;
    bf.manifest.mime = mime;
    bf.manifest.encoding = encoding;
    bf.manifest.originalSize = static_cast<uint64_t>(original.size());
    bf.manifest.pieceTxs.resize(total);

    for (uint32_t i = 0; i < total; ++i) {
        const qsizetype off = static_cast<qsizetype>(uint64_t(i) * pieceSize);
        const qsizetype len = qMin(static_cast<qsizetype>(pieceSize), stored.size() - off);
        ParallelShelfLezPiece p;
        p.root = root;
        p.index = i;
        p.total = total;
        p.data = stored.mid(off, len);
        bf.pieces.push_back(p);

        ParallelShelfLezInstruction pix;
        pix.kind = ParallelShelfLezInstruction::Kind::Piece;
        pix.piece = p;
        QByteArray ptx = encodePublicTxBorsh(sender, pieceProgram, pix);
        bf.manifest.pieceTxs[i] = txIdOf(ptx);
        bf.pieceRawTxs.push_back(std::move(ptx));
    }

    ParallelShelfLezInstruction mix;
    mix.kind = ParallelShelfLezInstruction::Kind::Manifest;
    mix.manifest = bf.manifest;
    bf.manifestTx = encodePublicTxBorsh(sender, manifestProgram, mix);
    bf.manifestHash = txIdOf(bf.manifestTx);
    return bf;
}

class MockLezRpcServer : public QThread
{
public:
    QMutex mutex;
    QHash<QString, QJsonValue> txResults;
    QHash<QString, QByteArray> rawHttpOverrides;
    std::atomic<int> delayMs{0};
    std::atomic<int> calls{0};
    std::atomic<int> inFlight{0};
    std::atomic<int> peakInFlight{0};

    void putTx(const ParallelShelfLezHash32 &hash, const QByteArray &rawTx, qint64 blockId = 100)
    {
        QJsonArray arr;
        arr.append(QString::fromLatin1(rawTx.toBase64()));
        arr.append(blockId);
        QMutexLocker lock(&mutex);
        txResults.insert(parallelShelfLezHexEncode32(hash), arr);
    }

    void putJsonResult(const QString &hashHex, const QJsonValue &val)
    {
        QMutexLocker lock(&mutex);
        txResults.insert(hashHex.toLower(), val);
    }

    void putRawHttp(const QString &hashHex, const QByteArray &rawHttp)
    {
        QMutexLocker lock(&mutex);
        rawHttpOverrides.insert(hashHex.toLower(), rawHttp);
    }

    void putBuiltFile(const BuiltFile &bf)
    {
        putTx(bf.manifestHash, bf.manifestTx, 200);
        for (size_t i = 0; i < bf.pieceRawTxs.size(); ++i)
            putTx(bf.manifest.pieceTxs[i], bf.pieceRawTxs[i], static_cast<qint64>(100 + i));
    }

    QString startServer()
    {
        std::future<quint16> fut = m_portPromise.get_future();
        start();
        const quint16 port = fut.get();
        return QStringLiteral("http://127.0.0.1:%1/").arg(port);
    }

    void stopServer()
    {
        quit();
        wait();
    }

protected:
    void run() override
    {
        QTcpServer server;
        if (!server.listen(QHostAddress::LocalHost, 0)) {
            m_portPromise.set_value(0);
            return;
        }
        m_portPromise.set_value(server.serverPort());

        QObject::connect(&server, &QTcpServer::newConnection, &server, [&]() {
            while (QTcpSocket *sock = server.nextPendingConnection()) {
                auto buf = std::make_shared<QByteArray>();
                auto handled = std::make_shared<bool>(false);
                auto counted = std::make_shared<bool>(false);

                QObject::connect(sock, &QTcpSocket::disconnected, sock, &QObject::deleteLater);
                QObject::connect(sock, &QObject::destroyed, &server, [this, counted]() {
                    if (*counted) {
                        *counted = false;
                        inFlight.fetch_sub(1);
                    }
                });

                QObject::connect(sock, &QTcpSocket::readyRead, sock, [this, sock, buf, handled, counted]() {
                    if (*handled)
                        return;
                    buf->append(sock->readAll());
                    const qsizetype hdrEnd = buf->indexOf("\r\n\r\n");
                    if (hdrEnd < 0)
                        return;
                    const QByteArray hdrs = buf->left(hdrEnd);
                    qsizetype contentLen = 0;
                    const QList<QByteArray> lines = hdrs.split('\n');
                    for (const QByteArray &rawLine : lines) {
                        const QByteArray line = rawLine.trimmed();
                        if (line.toLower().startsWith("content-length:")) {
                            contentLen = line.mid(15).trimmed().toLongLong();
                        }
                    }
                    if (buf->size() < hdrEnd + 4 + contentLen)
                        return;
                    *handled = true;

                    const QByteArray reqBody = buf->mid(hdrEnd + 4, contentLen);
                    const QJsonDocument reqDoc = QJsonDocument::fromJson(reqBody);
                    const QJsonArray params = reqDoc.object().value(QStringLiteral("params")).toArray();
                    const QString hashHex = params.isEmpty()
                        ? QString()
                        : params.at(0).toString().trimmed().toLower();

                    const int cur = inFlight.fetch_add(1) + 1;
                    *counted = true;
                    int prev = peakInFlight.load();
                    while (cur > prev && !peakInFlight.compare_exchange_weak(prev, cur)) {}
                    calls.fetch_add(1);

                    QByteArray rawHttp;
                    bool hasRaw = false;
                    QJsonValue resultVal(QJsonValue::Null);
                    {
                        QMutexLocker lock(&mutex);
                        if (rawHttpOverrides.contains(hashHex)) {
                            rawHttp = rawHttpOverrides.value(hashHex);
                            hasRaw = true;
                        } else if (txResults.contains(hashHex)) {
                            resultVal = txResults.value(hashHex);
                        }
                    }

                    auto sendReply = [this, sock, counted, hasRaw, rawHttp, resultVal]() {
                        if (hasRaw) {
                            sock->write(rawHttp);
                        } else {
                            QJsonObject resp;
                            resp.insert(QStringLiteral("jsonrpc"), QStringLiteral("2.0"));
                            resp.insert(QStringLiteral("id"), 1);
                            resp.insert(QStringLiteral("result"), resultVal);
                            const QByteArray body = QJsonDocument(resp).toJson(QJsonDocument::Compact);
                            const QByteArray hdr = QByteArrayLiteral(
                                "HTTP/1.1 200 OK\r\n"
                                "Content-Type: application/json\r\n"
                                "Content-Length: ") + QByteArray::number(body.size())
                                + QByteArrayLiteral("\r\nConnection: close\r\n\r\n");
                            sock->write(hdr);
                            sock->write(body);
                        }
                        sock->flush();
                        if (*counted) {
                            *counted = false;
                            inFlight.fetch_sub(1);
                        }
                        sock->disconnectFromHost();
                    };

                    const int d = delayMs.load();
                    if (d > 0)
                        QTimer::singleShot(d, sock, sendReply);
                    else
                        sendReply();
                });
            }
        });

        exec();
        server.close();
    }

private:
    std::promise<quint16> m_portPromise;
};

void testCidParsing()
{
    // Real LEZ testnet v1 & v2 CIDs from lez_chunk.rs
    {
        QString hex;
        ParallelShelfLezHash32 hash{};
        check(parallelShelfLezParseCid(
                  QStringLiteral("zz3MgqSM51NLftJAXR78DJxXHjVKvugoDyb1fcqPqWemgNZVEAxNp"),
                  &hash, &hex),
              "valid testnet v1 CID parses");
        check(hex == QLatin1String("582c077edf5fa6cef0ae8fcb53d6784d45f26560fff9a1d2003dfb6b802509e5"),
              "valid testnet v1 CID yields exact manifest hash");
        check(parallelShelfLezCidFromHash(hash)
                  == QLatin1String("zz3MgqSM51NLftJAXR78DJxXHjVKvugoDyb1fcqPqWemgNZVEAxNp"),
              "CID roundtrip matches v1 testnet CID");
    }
    {
        QString hex;
        check(parallelShelfLezParseCid(
                  QStringLiteral("zz3MgqSM5AzPQMtbnmETiw71PuVnGmx9U83j8AyonzxCZD1dAipc7"),
                  nullptr, &hex),
              "valid testnet v2 CID parses");
        check(hex == QLatin1String("e72135d061802710cd21ab384a8d075f39a687460249edb9af91137fbcc7b208"),
              "valid testnet v2 CID yields exact manifest hash");
    }
    // All-zero and all-0xff hashes roundtrip
    {
        ParallelShelfLezHash32 zeros{};
        const QString zCid = parallelShelfLezCidFromHash(zeros);
        QString hex;
        check(parallelShelfLezParseCid(zCid, nullptr, &hex) && hex == QString(64, QLatin1Char('0')),
              "all-zero CID roundtrip");

        ParallelShelfLezHash32 ones{};
        ones.fill(0xffu);
        const QString fCid = parallelShelfLezCidFromHash(ones);
        check(parallelShelfLezParseCid(fCid, nullptr, &hex) && hex == QString(64, QLatin1Char('f')),
              "all-0xff CID roundtrip");
    }
    // Wrong prefix (Storage CID, IPFS CID, mutated prefix byte)
    check(!parallelShelfIsLezChunkCid(QStringLiteral("zDvZRwzm4VddExampleNotLezChunkAAAAAAAAAAAAAAAAAAAAAAAAAA")),
          "Storage CID rejected");
    check(!parallelShelfIsLezChunkCid(QStringLiteral("bafybeigdyrzt5sfp7udm7hu76uh7y26nf3efuylqabf3oclgtqy55fbzdi")),
          "IPFS CID rejected");
    {
        std::array<uint8_t, 39> wrongPrefix{};
        std::memcpy(wrongPrefix.data(), kParallelShelfLezCidPrefix.data(), 7);
        wrongPrefix[2] ^= 0x01; // corrupt multicodec varint
        const QString badPrefixCid = QStringLiteral("z")
            + parallelShelfLezBase58EncodeBytes(wrongPrefix.data(), wrongPrefix.size());
        check(!parallelShelfIsLezChunkCid(badPrefixCid), "CID with wrong multicodec prefix rejected");
    }
    // Bad base58 & malformed strings
    check(!parallelShelfIsLezChunkCid(QString()), "empty CID rejected");
    check(!parallelShelfIsLezChunkCid(QStringLiteral("z111")), "short CID rejected");
    check(!parallelShelfIsLezChunkCid(QStringLiteral("zz3MgqSM51NLftJAXR78DJxXHjVKvugoDyb1fcqPqWemgNZVEAxN0")),
          "bad base58 char '0' rejected");
    check(!parallelShelfIsLezChunkCid(QStringLiteral("zz3MgqSM51NLftJAXR78DJxXHjVKvugoDyb1fcqPqWemgNZVEAxNO")),
          "bad base58 char 'O' rejected");
    check(!parallelShelfIsLezChunkCid(QStringLiteral("zz3MgqSM51NLftJAXR78DJxXHjVKvugoDyb1fcqPqWemgNZVEAxNl")),
          "bad base58 char 'l' rejected");
    check(!parallelShelfIsLezChunkCid(QStringLiteral("az3MgqSM51NLftJAXR78DJxXHjVKvugoDyb1fcqPqWemgNZVEAxNp")),
          "non-z multibase prefix rejected");
}

void testNetworkSettings()
{
    const ParallelShelfLezNetwork net = parallelShelfLezNetwork();
    check(net.rpcUrl == QLatin1String("https://testnet.lez.logos.co/"),
          "network settings has official LEZ testnet RPC");
    check(net.lezChunkPrograms.size() == 2, "network settings lists both testnet lez-chunk programs");
    check(net.lezChunkPrograms.contains(QStringLiteral("G6P3usoP91WiTi8ZnvtMLfPgayK5z8wCtoXqC4uJmCHE")),
          "network settings includes v1 lez-chunk program");
    check(net.lezChunkPrograms.contains(QStringLiteral("Gh1qTEPBjXcSTrWFuyG5vH3WqtKYesMCHoALGCjKCRVb")),
          "network settings includes v2 lez-chunk program");
    std::vector<ParallelShelfLezHash32> parsed;
    QString err;
    check(parallelShelfLezParseProgramIds(net.lezChunkPrograms, &parsed, &err) && parsed.size() == 2,
          "both configured program IDs decode cleanly");
}

void testManifestLimits()
{
    ParallelShelfLezManifest base;
    base.version = kParallelShelfLezVersion2;
    base.root.fill(0x11u);
    base.totalSize = 1000;
    base.pieceSize = 500;
    base.total = 2;
    base.fileSha256.fill(0x22u);
    base.filename = QStringLiteral("book.pdf");
    base.mime = QStringLiteral("application/pdf");
    base.pieceTxs = { ParallelShelfLezHash32{}, ParallelShelfLezHash32{} };
    base.encoding = kParallelShelfLezEncodingNone;
    base.originalSize = 1000;

    QString err;
    check(parallelShelfLezValidateManifest(base, &err), "valid v2 manifest accepted");

    // Unsupported version
    for (uint8_t v : { uint8_t(0), uint8_t(3), uint8_t(255) }) {
        auto m = base;
        m.version = v;
        check(!parallelShelfLezValidateManifest(m, &err), "unsupported version rejected");
    }
    // Version 1 cannot have encoding or piece_size > 64 KiB
    {
        auto m = base;
        m.version = kParallelShelfLezVersion1;
        check(parallelShelfLezValidateManifest(m, &err), "valid v1 manifest accepted");
        m.encoding = kParallelShelfLezEncodingZstd;
        check(!parallelShelfLezValidateManifest(m, &err), "v1 with zstd encoding rejected");
        m.encoding = kParallelShelfLezEncodingNone;
        m.pieceSize = static_cast<uint32_t>(kParallelShelfLezMaxPieceV1 + 1);
        m.totalSize = m.pieceSize;
        m.originalSize = m.totalSize;
        m.total = 1;
        m.pieceTxs.resize(1);
        check(!parallelShelfLezValidateManifest(m, &err), "v1 piece_size > 64 KiB rejected");
    }
    // Version 2 piece_size up to 448 KiB allowed, > 448 KiB rejected
    {
        auto m = base;
        m.pieceSize = static_cast<uint32_t>(kParallelShelfLezMaxPiece);
        m.totalSize = m.pieceSize;
        m.originalSize = m.totalSize;
        m.total = 1;
        m.pieceTxs.resize(1);
        check(parallelShelfLezValidateManifest(m, &err), "v2 piece_size == 448 KiB accepted");
        m.pieceSize = static_cast<uint32_t>(kParallelShelfLezMaxPiece + 1);
        m.totalSize = m.pieceSize;
        m.originalSize = m.totalSize;
        check(!parallelShelfLezValidateManifest(m, &err), "v2 piece_size > 448 KiB rejected");
    }
    // MAX_PIECES
    {
        auto m = base;
        m.total = kParallelShelfLezMaxPieces + 1;
        m.totalSize = uint64_t(m.total) * m.pieceSize;
        m.originalSize = m.totalSize;
        m.pieceTxs.assign(m.total, ParallelShelfLezHash32{});
        check(!parallelShelfLezValidateManifest(m, &err), "total > MAX_PIECES rejected");
    }
    // MAX_ORIGINAL_SIZE and unknown encoding
    {
        auto m = base;
        m.encoding = kParallelShelfLezEncodingZstd;
        m.originalSize = kParallelShelfLezMaxOriginalSize;
        check(parallelShelfLezValidateManifest(m, &err), "v2 original_size == 2^32 accepted");
        m.originalSize = kParallelShelfLezMaxOriginalSize + 1;
        check(!parallelShelfLezValidateManifest(m, &err), "v2 original_size > 2^32 rejected");
        m.originalSize = 0;
        check(!parallelShelfLezValidateManifest(m, &err), "v2 original_size == 0 rejected");
        m.originalSize = 1000;
        m.encoding = 2;
        check(!parallelShelfLezValidateManifest(m, &err), "unknown encoding 2 rejected");
    }
    // Filename & MIME length and control chars
    {
        auto m = base;
        m.filename = QString(static_cast<int>(kParallelShelfLezMaxFilename + 1), QLatin1Char('a'));
        check(!parallelShelfLezValidateManifest(m, &err), "filename > MAX_FILENAME rejected");
        m.filename = QStringLiteral("bad\nname.pdf");
        check(!parallelShelfLezValidateManifest(m, &err), "filename with control char rejected");
        m.filename = QStringLiteral("ok.pdf");
        m.mime = QString(static_cast<int>(kParallelShelfLezMaxMime + 1), QLatin1Char('a'));
        check(!parallelShelfLezValidateManifest(m, &err), "mime > MAX_MIME rejected");
        m.mime = QStringLiteral("text/plain\x07");
        check(!parallelShelfLezValidateManifest(m, &err), "mime with control char rejected");
    }
    // Trailing garbage in Borsh Instruction rejected
    {
        ParallelShelfLezInstruction ix;
        ix.kind = ParallelShelfLezInstruction::Kind::Manifest;
        ix.manifest = base;
        QByteArray wire = encodeInstructionBorsh(ix);
        ParallelShelfLezInstruction decoded;
        check(parallelShelfLezDecodeInstructionBorsh(
                  reinterpret_cast<const uint8_t *>(wire.constData()),
                  static_cast<size_t>(wire.size()),
                  &decoded, &err),
              "valid Borsh manifest decodes");
        wire.append(char(0));
        check(!parallelShelfLezDecodeInstructionBorsh(
                  reinterpret_cast<const uint8_t *>(wire.constData()),
                  static_cast<size_t>(wire.size()),
                  &decoded, &err),
              "trailing byte in Borsh instruction rejected");
    }
}

void testZstdBombDirect()
{
    const QByteArray zeros(8 * 1024 * 1024, '\0');
    const QByteArray bomb = zstdCompress(zeros);
    check(!bomb.isEmpty() && bomb.size() < 4096, "8 MiB zeros compresses to < 4 KiB zstd");

    QByteArray out;
    QString err;
    check(!parallelShelfLezZstdDecompressCapped(bomb, 1000, &out, &err),
          "zstd bomb over cap rejected");
    check(err.contains(QLatin1String("more than original_size")),
          "zstd bomb error mentions original_size cap");
    check(out.isEmpty(), "zstd bomb output cleared on error");

    check(parallelShelfLezZstdDecompressCapped(bomb, uint64_t(8) * 1024 * 1024, &out, &err)
              && out.size() == 8 * 1024 * 1024,
          "zstd stream within cap decompresses cleanly");

    // Tiny stream with huge cap (2^32) must not preallocate cap
    const QByteArray tiny = zstdCompress(QByteArrayLiteral("hello"));
    check(parallelShelfLezZstdDecompressCapped(tiny, kParallelShelfLezMaxOriginalSize, &out, &err)
              && out == QByteArrayLiteral("hello"),
          "tiny zstd stream with 4 GiB cap succeeds without preallocation");

    check(!parallelShelfLezZstdDecompressCapped(QByteArrayLiteral("not zstd"), 100, &out, &err),
          "invalid zstd garbage rejected");
}

void testEndToEndThroughFakeRpc()
{
    const ParallelShelfLezNetwork net = parallelShelfLezNetwork();
    ParallelShelfLezHash32 progV1{};
    ParallelShelfLezHash32 progV2{};
    check(parallelShelfLezBase58Decode32(net.lezChunkPrograms.at(0), &progV1), "decode prog v1");
    check(parallelShelfLezBase58Decode32(net.lezChunkPrograms.at(1), &progV2), "decode prog v2");
    ParallelShelfLezHash32 strangerProg{};
    strangerProg.fill(0x77u);
    ParallelShelfLezHash32 sender{};
    sender.fill(0x22u);

    MockLezRpcServer server;

    // 1. Good 10-piece v1 raw file under real hashes (also checks <= 4 concurrent RPC)
    const QByteArray payload10 = patternMod251(100);
    const BuiltFile goodV1 = buildTestFile(
        payload10, kParallelShelfLezVersion1, kParallelShelfLezEncodingNone,
        10, QStringLiteral("demo.txt"), QStringLiteral("text/plain"),
        sender, progV1, progV1);
    server.putBuiltFile(goodV1);

    // 2. Good v2 zstd PDF file (with application/octet-stream promoted to application/pdf)
    QByteArray pdfPayload("%PDF-1.7\n");
    for (int i = 0; i < 300; ++i)
        pdfPayload.append("% repeated compressible PDF comment line for zstd test\n");
    const BuiltFile goodV2Zstd = buildTestFile(
        pdfPayload, kParallelShelfLezVersion2, kParallelShelfLezEncodingZstd,
        512, QStringLiteral("magazine.pdf"), QStringLiteral("application/octet-stream"),
        sender, progV2, progV2);
    check(goodV2Zstd.manifest.totalSize < goodV2Zstd.manifest.originalSize,
          "v2 zstd fixture actually compressed");
    server.putBuiltFile(goodV2Zstd);

    // 3. Tampered piece (piece 0 flipped byte, served under its real tx hash -> fails Merkle root)
    BuiltFile tampered = goodV1;
    {
        ParallelShelfLezPiece badP0 = tampered.pieces[0];
        badP0.data[0] = static_cast<char>(badP0.data[0] ^ 0xff);
        ParallelShelfLezInstruction badIx;
        badIx.kind = ParallelShelfLezInstruction::Kind::Piece;
        badIx.piece = badP0;
        const QByteArray badP0Tx = encodePublicTxBorsh(sender, progV1, badIx);
        const ParallelShelfLezHash32 badP0Hash = txIdOf(badP0Tx);
        server.putTx(badP0Hash, badP0Tx, 201);

        tampered.manifest.pieceTxs[0] = badP0Hash;
        ParallelShelfLezInstruction badMIx;
        badMIx.kind = ParallelShelfLezInstruction::Kind::Manifest;
        badMIx.manifest = tampered.manifest;
        tampered.manifestTx = encodePublicTxBorsh(sender, progV1, badMIx);
        tampered.manifestHash = txIdOf(tampered.manifestTx);
        server.putTx(tampered.manifestHash, tampered.manifestTx, 202);
    }

    // 4. Piece from another program (manifest calls progV2, piece calls progV1)
    const BuiltFile mixedProg = buildTestFile(
        QByteArrayLiteral("mixed program file"),
        kParallelShelfLezVersion2, kParallelShelfLezEncodingNone,
        8, QStringLiteral("mixed.txt"), QStringLiteral("text/plain"),
        sender, progV2, progV1);
    server.putBuiltFile(mixedProg);

    // 5. Manifest from an unlisted stranger program
    const BuiltFile foreignProg = buildTestFile(
        QByteArrayLiteral("stranger program file"),
        kParallelShelfLezVersion2, kParallelShelfLezEncodingNone,
        8, QStringLiteral("foreign.txt"), QStringLiteral("text/plain"),
        sender, strangerProg, strangerProg);
    server.putBuiltFile(foreignProg);

    // 6. Zstd bomb over original_size cap (1 MiB of zeros claiming original_size = 1000)
    BuiltFile zstdBomb = buildTestFile(
        QByteArray(1024 * 1024, '\0'),
        kParallelShelfLezVersion2, kParallelShelfLezEncodingZstd,
        4096, QStringLiteral("bomb.bin"), QStringLiteral("application/octet-stream"),
        sender, progV2, progV2);
    {
        zstdBomb.manifest.originalSize = 1000;
        ParallelShelfLezInstruction bIx;
        bIx.kind = ParallelShelfLezInstruction::Kind::Manifest;
        bIx.manifest = zstdBomb.manifest;
        zstdBomb.manifestTx = encodePublicTxBorsh(sender, progV2, bIx);
        zstdBomb.manifestHash = txIdOf(zstdBomb.manifestTx);
        server.putBuiltFile(zstdBomb);
    }

    // 7. Truncated RPC answer: half of a valid tx base64-encoded (fails tx hash / Borsh)
    ParallelShelfLezHash32 truncPayloadHash{};
    truncPayloadHash.fill(0x33u);
    {
        QJsonArray arr;
        arr.append(QString::fromLatin1(goodV1.manifestTx.left(goodV1.manifestTx.size() / 2).toBase64()));
        arr.append(300);
        server.putJsonResult(parallelShelfLezHexEncode32(truncPayloadHash), arr);
    }

    // 8. Truncated HTTP JSON answer (incomplete JSON body)
    ParallelShelfLezHash32 truncJsonHash{};
    truncJsonHash.fill(0x44u);
    {
        const QByteArray body("{\"jsonrpc\":\"2.0\",\"id\":1,\"res");
        const QByteArray raw = QByteArrayLiteral(
            "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: ")
            + QByteArray::number(body.size())
            + QByteArrayLiteral("\r\nConnection: close\r\n\r\n") + body;
        server.putRawHttp(parallelShelfLezHexEncode32(truncJsonHash), raw);
    }

    // 9. Oversized RPC response (> 2 MiB)
    ParallelShelfLezHash32 hugeRespHash{};
    hugeRespHash.fill(0x55u);
    {
        const QByteArray body = QByteArrayLiteral("{\"jsonrpc\":\"2.0\",\"id\":1,\"result\":[\"")
            + QByteArray(kParallelShelfLezMaxRpcResponseBytes + 1024, 'A')
            + QByteArrayLiteral("\",1]}");
        const QByteArray raw = QByteArrayLiteral(
            "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: ")
            + QByteArray::number(body.size())
            + QByteArrayLiteral("\r\nConnection: close\r\n\r\n") + body;
        server.putRawHttp(parallelShelfLezHexEncode32(hugeRespHash), raw);
    }

    // 10. Sequencer swaps transaction (serves goodV1's piece under another hash)
    ParallelShelfLezHash32 swappedHash{};
    swappedHash.fill(0x66u);
    server.putTx(swappedHash, goodV1.manifestTx, 305);

    // 11. A manifest of 300 pieces that are all the same one
    BuiltFile liar = goodV1;
    liar.manifest.total = 300;
    liar.manifest.totalSize = uint64_t(300) * liar.manifest.pieceSize;
    liar.manifest.originalSize = liar.manifest.totalSize;
    liar.manifest.pieceTxs.assign(300, goodV1.manifest.pieceTxs[0]);
    {
        ParallelShelfLezInstruction mix;
        mix.kind = ParallelShelfLezInstruction::Kind::Manifest;
        mix.manifest = liar.manifest;
        liar.manifestTx = encodePublicTxBorsh(sender, progV1, mix);
        liar.manifestHash = txIdOf(liar.manifestTx);
        server.putTx(liar.manifestHash, liar.manifestTx, 306);
    }

    const QString rpcUrl = server.startServer();
    check(!rpcUrl.endsWith(QLatin1String(":0/")), "mock RPC server bound to port");

    // Case A: Good 10-piece v1 file with 15ms server delay -> verifies peak <= 4 in flight
    {
        server.delayMs.store(15);
        server.calls.store(0);
        server.peakInFlight.store(0);
        QString err;
        const QString cid = parallelShelfLezCidFromHash(goodV1.manifestHash);
        const QString wantSha = parallelShelfLezHexEncode32(goodV1.manifest.fileSha256);
        const QJsonObject res = parallelShelfFetchLezToDirWithRpc(
            cid, wantSha, static_cast<qint64>(kParallelShelfLezMaxFileBytes),
            rpcUrl, net.lezChunkPrograms, &err);
        check(!res.isEmpty() && err.isEmpty(), "good 10-piece v1 file succeeds");
        check(server.calls.load() == 11, "1 manifest + 10 piece RPC calls made");
        check(server.peakInFlight.load() <= static_cast<int>(kParallelShelfLezMaxConcurrentRpc),
              "at most 4 RPC calls in flight");
        const QString stagedPath = res.value(QStringLiteral("path")).toString();
        check(!stagedPath.isEmpty() && QFileInfo(stagedPath).isFile(), "staged file exists on disk");
        check(parallelShelfIsInsideAppFolder(stagedPath) && !parallelShelfIsInsideInstallDir(stagedPath),
              "staged file lives in app folder, never install dir");
        check(static_cast<qint64>(res.value(QStringLiteral("size")).toDouble()) == payload10.size(),
              "returned size matches payload");
        check(res.value(QStringLiteral("sha256")).toString() == wantSha,
              "returned sha256 matches");
        check(res.value(QStringLiteral("filename")).toString() == QLatin1String("demo.txt"),
              "returned filename matches");
        check(res.value(QStringLiteral("contentType")).toString() == QLatin1String("text/plain"),
              "returned contentType matches");
        check(res.value(QStringLiteral("source")).toString() == QLatin1String("LEZ"),
              "returned source is LEZ");
        QFile f(stagedPath);
        check(f.open(QIODevice::ReadOnly) && f.readAll() == payload10,
              "staged file bytes match original payload");
    }

    server.delayMs.store(0);

    // Case B: Good v2 zstd PDF file (decompressed + PDF contentType promoted)
    {
        QString err;
        const QString cid = parallelShelfLezCidFromHash(goodV2Zstd.manifestHash);
        const QJsonObject res = parallelShelfFetchLezToDirWithRpc(
            cid, QString(), 0, rpcUrl, net.lezChunkPrograms, &err);
        check(!res.isEmpty() && err.isEmpty(), "good v2 zstd PDF file succeeds");
        check(static_cast<qint64>(res.value(QStringLiteral("size")).toDouble()) == pdfPayload.size(),
              "v2 zstd returned original decoded size");
        check(res.value(QStringLiteral("contentType")).toString() == QLatin1String("application/pdf"),
              "v2 zstd PDF promoted octet-stream to application/pdf");
        QFile f(res.value(QStringLiteral("path")).toString());
        check(f.open(QIODevice::ReadOnly) && f.readAll() == pdfPayload,
              "v2 zstd staged bytes match original PDF");
    }

    // Case C: maxBytes smaller than file size rejected before fetching pieces
    {
        const int callsBefore = server.calls.load();
        QString err;
        const QJsonObject res = parallelShelfFetchLezToDirWithRpc(
            parallelShelfLezCidFromHash(goodV1.manifestHash),
            QString(), 50, rpcUrl, net.lezChunkPrograms, &err);
        check(res.isEmpty(), "file larger than maxBytes rejected");
        check(err.startsWith(QLatin1String(kParallelShelfLezCheckFailPrefix)),
              "maxBytes rejection starts with LEZ_CHECK_FAIL_PREFIX");
        check(server.calls.load() == callsBefore + 1,
              "maxBytes rejection stops after manifest without fetching pieces");
    }

    // Case D: Tampered piece rejected at Merkle root
    {
        QString err;
        const QJsonObject res = parallelShelfFetchLezToDirWithRpc(
            parallelShelfLezCidFromHash(tampered.manifestHash),
            QString(), 0, rpcUrl, net.lezChunkPrograms, &err);
        check(res.isEmpty(), "tampered piece rejected");
        check(err.startsWith(QLatin1String(kParallelShelfLezCheckFailPrefix))
                  && err.contains(QLatin1String("Merkle root mismatch")),
              "tampered piece fails with Merkle root mismatch");
    }

    // Case D2: a list that lies is given up at the first wrong piece
    {
        const int before = server.calls.load();
        QString err;
        const QJsonObject res = parallelShelfFetchLezToDirWithRpc(
            parallelShelfLezCidFromHash(liar.manifestHash),
            QString(), 0, rpcUrl, net.lezChunkPrograms, &err);
        check(res.isEmpty() && err.contains(QLatin1String("mismatch")), "the same piece again and again is rejected");
        check(server.calls.load() - before <= 1 + 2 * static_cast<int>(kParallelShelfLezMaxConcurrentRpc),
              "and the rest of 300 pieces is not asked for");
    }

    // Case D3: a slow server cannot keep the core busy
    {
        server.delayMs.store(150);
        QElapsedTimer t;
        t.start();
        QString err;
        const QJsonObject res = parallelShelfFetchLezToDirWithRpc(
            parallelShelfLezCidFromHash(goodV1.manifestHash),
            QString(), 0, rpcUrl, net.lezChunkPrograms, &err, 5000, 400);
        server.delayMs.store(0);
        check(res.isEmpty() && err.contains(QLatin1String("took too long")), "a slow file is given up");
        check(t.elapsed() < 2000, "at the time set for the whole file");
    }

    // Case E: Piece from another program rejected
    {
        QString err;
        const QJsonObject res = parallelShelfFetchLezToDirWithRpc(
            parallelShelfLezCidFromHash(mixedProg.manifestHash),
            QString(), 0, rpcUrl, net.lezChunkPrograms, &err);
        check(res.isEmpty(), "piece from another program rejected");
        check(err.startsWith(QLatin1String(kParallelShelfLezCheckFailPrefix))
                  && err.contains(QLatin1String("calls program")),
              "mixed program error mentions calls program");
    }

    // Case F: Manifest from unlisted stranger program rejected
    {
        QString err;
        const QJsonObject res = parallelShelfFetchLezToDirWithRpc(
            parallelShelfLezCidFromHash(foreignProg.manifestHash),
            QString(), 0, rpcUrl, net.lezChunkPrograms, &err);
        check(res.isEmpty(), "foreign program manifest rejected");
        check(err.startsWith(QLatin1String(kParallelShelfLezCheckFailPrefix))
                  && err.contains(QLatin1String("calls program")),
              "foreign program error mentions calls program");
    }

    // Case G: Wrong expectedSha256 rejected
    {
        QString err;
        const QJsonObject res = parallelShelfFetchLezToDirWithRpc(
            parallelShelfLezCidFromHash(goodV1.manifestHash),
            QString(64, QLatin1Char('0')), 0, rpcUrl, net.lezChunkPrograms, &err);
        check(res.isEmpty(), "wrong expectedSha256 rejected");
        check(err.startsWith(QLatin1String(kParallelShelfLezCheckFailPrefix))
                  && err.contains(QLatin1String("SHA-256")),
              "wrong expectedSha256 error mentions SHA-256");
    }

    // Case H: Zstd bomb over manifest cap rejected end-to-end
    {
        QString err;
        const QJsonObject res = parallelShelfFetchLezToDirWithRpc(
            parallelShelfLezCidFromHash(zstdBomb.manifestHash),
            QString(), 0, rpcUrl, net.lezChunkPrograms, &err);
        check(res.isEmpty(), "zstd bomb over cap rejected through RPC");
        check(err.startsWith(QLatin1String(kParallelShelfLezCheckFailPrefix))
                  && err.contains(QLatin1String("more than original_size")),
              "zstd bomb error mentions original_size");
    }

    // Case I: Truncated tx payload, truncated JSON, oversized RPC, and swapped tx hash rejected
    {
        QString err;
        check(parallelShelfFetchLezToDirWithRpc(
                  parallelShelfLezCidFromHash(truncPayloadHash),
                  QString(), 0, rpcUrl, net.lezChunkPrograms, &err).isEmpty()
                  && err.startsWith(QLatin1String(kParallelShelfLezCheckFailPrefix)),
              "truncated transaction payload rejected");

        err.clear();
        check(parallelShelfFetchLezToDirWithRpc(
                  parallelShelfLezCidFromHash(truncJsonHash),
                  QString(), 0, rpcUrl, net.lezChunkPrograms, &err).isEmpty()
                  && err.startsWith(QLatin1String(kParallelShelfLezCheckFailPrefix)),
              "truncated JSON RPC answer rejected");

        err.clear();
        check(parallelShelfFetchLezToDirWithRpc(
                  parallelShelfLezCidFromHash(hugeRespHash),
                  QString(), 0, rpcUrl, net.lezChunkPrograms, &err).isEmpty()
                  && err.startsWith(QLatin1String(kParallelShelfLezCheckFailPrefix))
                  && err.contains(QLatin1String("exceeded maximum allowed size")),
              "oversized (>2 MiB) RPC response rejected");

        err.clear();
        check(parallelShelfFetchLezToDirWithRpc(
                  parallelShelfLezCidFromHash(swappedHash),
                  QString(), 0, rpcUrl, net.lezChunkPrograms, &err).isEmpty()
                  && err.startsWith(QLatin1String(kParallelShelfLezCheckFailPrefix))
                  && err.contains(QLatin1String("another transaction")),
              "sequencer returning wrong transaction rejected");
    }

    server.stopServer();
}

} // namespace

// Names come from strangers: whatever they send, the file stays in its own
// new folder under core's staging folder.
void testStageNames()
{
    const struct { const char *raw; const char *want; } names[] = {
        { "book.pdf", "book.pdf" },
        { "../../etc/book.pdf", "book.pdf" },
        { "C:\\books\\a:b?.pdf", "a_b_.pdf" },
        { "...book.pdf", "book.pdf" },
        { ". .. book.pdf", "book.pdf" },
        { "bo\x01ok.pdf", "book.pdf" },
        { "..", "" }, { ". ..", "" }, { ". . ..", "" }, { "a/", "" }, { "", "" },
    };
    for (const auto &n : names) {
        const QString raw = QString::fromLatin1(n.raw);
        const QString want = QString::fromLatin1(n.want);
        check(parallelShelfCleanFileName(raw) == want, n.raw);
        const QString lez = parallelShelfLezStagePath(raw, QStringLiteral("application/pdf"), true);
        check(QFileInfo(lez).fileName() == (want.isEmpty() ? QStringLiteral("lez-fetch.pdf") : want), n.raw);
        check(QFileInfo(QFileInfo(lez).absolutePath()).fileName().startsWith(QLatin1String("parallel-shelf-stage-")),
              "a fetched file gets its own folder");
        check(parallelShelfStageDest(raw).isEmpty() == want.isEmpty(), "no name, no staging path");
    }
    check(parallelShelfStageDest(QStringLiteral("book.exe")).isEmpty(), "only shareable files are staged");
}

void testCopyBytes()
{
    QTemporaryDir dir;
    const auto at = [&](const char *name) { return dir.filePath(QString::fromLatin1(name)); };
    const auto put = [](const QString &path, const QByteArray &bytes) {
        QFile f(path);
        return f.open(QIODevice::WriteOnly) && f.write(bytes) == bytes.size();
    };
    const auto get = [](const QString &path) {
        QFile f(path);
        return f.open(QIODevice::ReadOnly) ? f.readAll() : QByteArray("(none)");
    };
    const QByteArray big(65536 * 2 + 7, 'x');
    check(put(at("big"), big) && put(at("empty"), QByteArray()) && put(at("old"), "old"), "write the sources");
    check(parallelShelfCopyBytes(at("big"), at("copy"), QIODevice::NewOnly) && get(at("copy")) == big,
          "a file over two blocks is copied whole");
    check(!parallelShelfCopyBytes(at("big"), at("old"), QIODevice::NewOnly) && get(at("old")) == "old",
          "a new copy never touches a file that is there");
    check(parallelShelfCopyBytes(at("big"), at("old"), QIODevice::Truncate) && get(at("old")) == big,
          "a copy may replace a file");
    check(!parallelShelfCopyBytes(at("empty"), at("none"), QIODevice::Truncate) && !QFile::exists(at("none")),
          "an empty file leaves nothing behind");
    check(!parallelShelfCopyBytes(at("missing"), at("none"), QIODevice::Truncate) && !QFile::exists(at("none")),
          "a missing file leaves nothing behind");
}

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    app.setOrganizationName(QStringLiteral("parallel-shelf-tests"));
    app.setApplicationName(QStringLiteral("parallel-shelf-tests"));

    QTemporaryDir tmpHome;
    if (!tmpHome.isValid()) {
        std::fprintf(stderr, "LEZ_FILE could not create temporary HOME\n");
        return 1;
    }
    qputenv("HOME", tmpHome.path().toLocal8Bit());
    qunsetenv("XDG_CACHE_HOME");
    qunsetenv("XDG_DATA_HOME");

    testStageNames();
    testCopyBytes();
    testCidParsing();
    testNetworkSettings();
    testManifestLimits();
    testZstdBombDirect();
    testEndToEndThroughFakeRpc();

    if (gFailures > 0) {
        std::fprintf(stderr, "LEZ_FILE FAILED (%d failures)\n", gFailures);
        return 1;
    }
    std::printf("LEZ_FILE_OK\n");
    return 0;
}

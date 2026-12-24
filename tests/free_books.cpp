#include "free_books.h"

#include <QBuffer>
#include <QByteArray>
#include <QCoreApplication>
#include <QDir>
#include <QCryptographicHash>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QHostAddress>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QString>
#include <QTemporaryDir>
#include <QUrl>

#include <zlib.h>

#include <cstdio>
#include <cstring>
#include <functional>
#include <string>
#include <vector>

namespace {

int gFailures = 0;

void check(bool cond, const char *msg)
{
    if (!cond) {
        std::fprintf(stderr, "FREE_BOOKS_FAIL: %s\n", msg);
        ++gFailures;
    }
}

QByteArray gzipCompress(const QByteArray &raw)
{
    z_stream strm;
    std::memset(&strm, 0, sizeof(strm));
    if (deflateInit2(&strm, Z_DEFAULT_COMPRESSION, Z_DEFLATED, 16 + MAX_WBITS, 8, Z_DEFAULT_STRATEGY) != Z_OK)
        return QByteArray();
    strm.next_in = reinterpret_cast<Bytef *>(const_cast<char *>(raw.constData()));
    strm.avail_in = static_cast<uInt>(raw.size());
    QByteArray out;
    char buf[16384];
    int ret = Z_OK;
    while (ret == Z_OK) {
        strm.next_out = reinterpret_cast<Bytef *>(buf);
        strm.avail_out = sizeof(buf);
        ret = deflate(&strm, Z_FINISH);
        const size_t have = sizeof(buf) - strm.avail_out;
        if (have > 0)
            out.append(buf, static_cast<qsizetype>(have));
    }
    deflateEnd(&strm);
    return (ret == Z_STREAM_END) ? out : QByteArray();
}

QByteArray deflateRaw(const QByteArray &raw)
{
    z_stream strm;
    std::memset(&strm, 0, sizeof(strm));
    if (deflateInit2(&strm, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY) != Z_OK)
        return QByteArray();
    strm.next_in = reinterpret_cast<Bytef *>(const_cast<char *>(raw.constData()));
    strm.avail_in = static_cast<uInt>(raw.size());
    QByteArray out;
    char buf[4096];
    int ret = Z_OK;
    while (ret == Z_OK) {
        strm.next_out = reinterpret_cast<Bytef *>(buf);
        strm.avail_out = sizeof(buf);
        ret = deflate(&strm, Z_FINISH);
        const size_t have = sizeof(buf) - strm.avail_out;
        if (have > 0)
            out.append(buf, static_cast<qsizetype>(have));
    }
    deflateEnd(&strm);
    return (ret == Z_STREAM_END) ? out : QByteArray();
}

struct ZipSpec {
    QByteArray name;
    QByteArray data;
    bool deflate = false;
};

QByteArray makeZip(const std::vector<ZipSpec> &files)
{
    QByteArray out;
    QByteArray cd;
    for (const ZipSpec &f : files) {
        const quint32 offset = static_cast<quint32>(out.size());
        const QByteArray payload = f.deflate ? deflateRaw(f.data) : f.data;
        const quint16 method = f.deflate ? 8 : 0;
        const quint32 crc = parallelShelfCrc32(0, f.data.constData(), f.data.size());

        parallelShelfPutLe32(&out, 0x04034b50);
        parallelShelfPutLe16(&out, 20);
        parallelShelfPutLe16(&out, 0);
        parallelShelfPutLe16(&out, method);
        parallelShelfPutLe16(&out, 0);
        parallelShelfPutLe16(&out, 0);
        parallelShelfPutLe32(&out, crc);
        parallelShelfPutLe32(&out, static_cast<quint32>(payload.size()));
        parallelShelfPutLe32(&out, static_cast<quint32>(f.data.size()));
        parallelShelfPutLe16(&out, static_cast<quint16>(f.name.size()));
        parallelShelfPutLe16(&out, 0);
        out.append(f.name);
        out.append(payload);

        parallelShelfPutLe32(&cd, 0x02014b50);
        parallelShelfPutLe16(&cd, 20);
        parallelShelfPutLe16(&cd, 20);
        parallelShelfPutLe16(&cd, 0);
        parallelShelfPutLe16(&cd, method);
        parallelShelfPutLe16(&cd, 0);
        parallelShelfPutLe16(&cd, 0);
        parallelShelfPutLe32(&cd, crc);
        parallelShelfPutLe32(&cd, static_cast<quint32>(payload.size()));
        parallelShelfPutLe32(&cd, static_cast<quint32>(f.data.size()));
        parallelShelfPutLe16(&cd, static_cast<quint16>(f.name.size()));
        parallelShelfPutLe16(&cd, 0);
        parallelShelfPutLe16(&cd, 0);
        parallelShelfPutLe16(&cd, 0);
        parallelShelfPutLe16(&cd, 0);
        parallelShelfPutLe32(&cd, 0);
        parallelShelfPutLe32(&cd, offset);
        cd.append(f.name);
    }
    const quint32 cdOff = static_cast<quint32>(out.size());
    out.append(cd);
    parallelShelfPutLe32(&out, 0x06054b50);
    parallelShelfPutLe16(&out, 0);
    parallelShelfPutLe16(&out, 0);
    parallelShelfPutLe16(&out, static_cast<quint16>(files.size()));
    parallelShelfPutLe16(&out, static_cast<quint16>(files.size()));
    parallelShelfPutLe32(&out, static_cast<quint32>(cd.size()));
    parallelShelfPutLe32(&out, cdOff);
    parallelShelfPutLe16(&out, 0);
    return out;
}

void testCsvParser()
{
    const QByteArray csv =
        "\xEF\xBB\xBF"
        "Text#,Type,Issued,Title,Language,Authors,Subjects,LoCC,Bookshelves\r\n"
        "1342,Text,1998-06-01,\"Pride and Prejudice\",en,\"Austen, Jane, 1775-1817\",\"Courtship -- Fiction\",PR,\"Best Books Ever\"\r\n"
        "11,Text,2008-06-27,\"Alice's Adventures in Wonderland\r\nA \"\"Classic\"\" Tale\",en,\"Carroll, Lewis, 1832-1898\",,PZ,\r\n"
        "9999,Sound,2004-01-01,\"Spoken Audio Book\",en,\"Reader, Some\",,,\r\n"
        "17489,Text,2006-01-01,\"Les Misérables\nTome I\",fr,\"Hugo, Victor, 1802-1885\",,PQ,\r\n"
        "42,Text,1993-02-01,\"\",en,\"Empty Title\",,,\r\n"
        "badid,Text,1993-02-01,\"Bad ID\",en,\"Nobody\",,,\r\n";

    std::vector<std::vector<QByteArray>> rawRows;
    parallelShelfFreeBooksParseCsv(csv, [&](const std::vector<QByteArray> &row) {
        rawRows.push_back(row);
    });
    check(rawRows.size() == 7, "CSV parser parses header + 6 records with embedded newlines");
    check(rawRows[0].size() == 9 && rawRows[0][0] == "Text#", "CSV parser strips UTF-8 BOM from header");
    check(rawRows[2][3] == "Alice's Adventures in Wonderland\r\nA \"Classic\" Tale",
          "CSV parser unescapes doubled quotes and preserves embedded newlines");
    check(rawRows[2][6].isEmpty() && rawRows[2][8].isEmpty(), "CSV parser preserves empty fields");

    const auto entries = parallelShelfFreeBooksParseGutenbergCsv(csv);
    check(entries.size() == 3, "Gutenberg CSV filter keeps only valid Type==Text rows with non-empty title");
    check(entries[0].id == 11, "entries sorted by ebook number ascending (11 first)");
    check(entries[0].title == QStringLiteral("Alice's Adventures in Wonderland — A \"Classic\" Tale"),
          "multiline title becomes ' — ' separated display text");
    check(entries[1].id == 1342 && entries[1].title == QStringLiteral("Pride and Prejudice"),
          "Pride and Prejudice parsed cleanly");
    check(entries[2].id == 17489 && entries[2].language == QStringLiteral("fr"),
          "French book language and accents preserved");
}

void testGunzip()
{
    const QByteArray sample =
        "Text#,Type,Issued,Title,Language,Authors\n"
        "1342,Text,1998-06-01,Pride and Prejudice,en,\"Austen, Jane\"\n";
    const QByteArray gz = gzipCompress(sample);
    check(!gz.isEmpty(), "test fixture gzipped");

    QByteArray out;
    QString err;
    check(parallelShelfFreeBooksGunzip(gz, &out, &err), "gunzip succeeds on valid fixture");
    check(out == sample, "gunzip output matches original");

    // Multi-member gzip stream
    QByteArray concat = gz + gz;
    QByteArray out2;
    check(parallelShelfFreeBooksGunzip(concat, &out2, &err), "gunzip handles concatenated members");
    check(out2 == sample + sample, "concatenated gunzip matches");

    // Unpacked size cap
    QByteArray capped;
    check(!parallelShelfFreeBooksGunzip(gz, &capped, &err, 1024 * 1024, 20),
          "gunzip rejects output exceeding unpacked cap");

    // Compressed size cap
    check(!parallelShelfFreeBooksGunzip(gz, &capped, &err, 5, 1024 * 1024),
          "gunzip rejects input exceeding compressed cap");

    // Corrupt / truncated gzip
    check(!parallelShelfFreeBooksGunzip(QByteArray("not gzip at all"), &capped, &err),
          "gunzip rejects non-gzip bytes");
    check(!parallelShelfFreeBooksGunzip(gz.left(gz.size() / 2), &capped, &err),
          "gunzip rejects truncated gzip stream");
}

void testCacheRoundTripAndSearchRanking()
{
    QTemporaryDir tmp;
    check(tmp.isValid(), "temp dir created");
    const QByteArray oldHome = qgetenv("HOME");
    qputenv("HOME", tmp.path().toLocal8Bit());
    parallelShelfFreeBooksClearMemoryCache();

    const QString cachePath = parallelShelfFreeBooksCatalogPath();
    check(!cachePath.isEmpty() && parallelShelfAllowDiskWrite(cachePath),
          "catalog cache path is inside core app data folder");
    QFile::remove(cachePath);
    parallelShelfFreeBooksClearMemoryCache();

    const QJsonObject stBefore = parallelShelfFreeCatalogStatus();
    check(stBefore.value(QStringLiteral("have")).toBool() == false, "status before write has have=false");
    check(stBefore.value(QStringLiteral("rows")).toInt() == 0, "status before write has rows=0");

    const QByteArray csv =
        "Text#,Type,Issued,Title,Language,Authors,Subjects,LoCC,Bookshelves\n"
        "42671,Text,2013-05-05,\"Pride and Prejudice\",en,\"Austen, Jane, 1775-1817\",,,\n"
        "1342,Text,1998-06-01,\"Pride and Prejudice\",en,\"Austen, Jane, 1775-1817\",,,\n"
        "161,Text,1994-09-01,\"Sense and Sensibility\",en,\"Austen, Jane, 1775-1817\",,,\n"
        "50000,Text,2015-01-01,\"Austen and Pride: A Critical Study\",en,\"Scholar, A.\",,,\n"
        "60000,Text,2016-01-01,\"The Pride of Austen\",en,\"Writer, B.\",,,\n"
        "70000,Text,2017-01-01,\"Essays\",en,\"Austen Pride, C.\",,,\n"
        "17489,Text,2006-01-01,\"Les Misérables\",fr,\"Hugo, Victor, 1802-1885\",,,\n"
        "20001,Text,2007-01-01,\"Über die Straße\",de,\"Müller, André\",,,\n"
        "30001,Text,2008-01-01,\"Bride of Lammermoor\",en,\"Scott, Walter\",,,\n";

    const auto entries = parallelShelfFreeBooksParseGutenbergCsv(csv);
    const qint64 ts = 1734600000;
    QString err;
    check(parallelShelfFreeBooksWriteCatalogTsv(cachePath, entries, ts, &err),
          "catalog TSV cache writes atomically");

    const QJsonObject stAfter = parallelShelfFreeCatalogStatus();
    check(stAfter.value(QStringLiteral("have")).toBool() == true, "status after write has have=true");
    check(stAfter.value(QStringLiteral("rows")).toInt() == static_cast<int>(entries.size()),
          "status row count matches written entries");
    check(static_cast<qint64>(stAfter.value(QStringLiteral("fetchedAt")).toDouble()) == ts,
          "status fetchedAt matches written timestamp");

    // Round trip search: "austen pride"
    // Tier 0 (all words in title): 50000, 60000 (sorted by id)
    // Tier 1 (title+author mix): 1342 (Pride and Prejudice), 42671 (Pride and Prejudice)
    // Tier 2 (authors only): 70000
    bool ok = false;
    const QJsonArray mix = parallelShelfFreeCatalogSearch(QStringLiteral("austen pride"), QStringLiteral("30"), &ok, &err);
    check(ok && mix.size() == 5, "austen pride finds all 5 matching books");
    check(mix[0].toObject().value(QStringLiteral("id")).toInt() == 50000,
          "tier 0 (all words in title) ranks first, lower id first");
    check(mix[1].toObject().value(QStringLiteral("id")).toInt() == 60000,
          "tier 0 second tie by id");
    check(mix[2].toObject().value(QStringLiteral("id")).toInt() == 1342,
          "tier 1 (title+author mix) ranks Pride and Prejudice #1342 before #42671");
    check(mix[3].toObject().value(QStringLiteral("id")).toInt() == 42671,
          "tier 1 higher id comes second");
    check(mix[4].toObject().value(QStringLiteral("id")).toInt() == 70000,
          "tier 2 (authors only) ranks last");

    // When searching with realistic catalog (no fake title containing "austen"):
    // "austen pride" -> Pride and Prejudice (#1342) is first!
    std::vector<ParallelShelfFreeBooksEntry> realLike;
    for (const auto &e : entries) {
        if (e.id != 50000 && e.id != 60000) {
            auto copy = e;
            copy.titleNorm = parallelShelfFreeBooksNormalizeForSearch(copy.title);
            copy.authorsNorm = parallelShelfFreeBooksNormalizeForSearch(copy.authors);
            realLike.push_back(std::move(copy));
        }
    }
    const auto realHits = parallelShelfFreeBooksSearchEntries(realLike, QStringLiteral("austen pride"), 30);
    check(!realHits.empty() && realHits[0]->id == 1342
              && realHits[0]->title == QStringLiteral("Pride and Prejudice"),
          "austen pride returns Pride and Prejudice #1342 first");

    // Accent-insensitive & case-insensitive
    const QJsonArray acc1 = parallelShelfFreeCatalogSearch(QStringLiteral("miserables hugo"), QStringLiteral("30"), &ok);
    check(ok && acc1.size() == 1 && acc1[0].toObject().value(QStringLiteral("id")).toInt() == 17489,
          "accent-insensitive search matches Les Misérables");
    const QJsonArray acc2 = parallelShelfFreeCatalogSearch(QStringLiteral("uber strasse muller andre"), QStringLiteral("30"), &ok);
    check(ok && acc2.size() == 1 && acc2[0].toObject().value(QStringLiteral("id")).toInt() == 20001,
          "German umlauts and ß fold properly");

    // Prefix match matches start of word, NOT mid-word ("rid" must NOT match "Pride" or "Bride")
    const QJsonArray prefOk = parallelShelfFreeCatalogSearch(QStringLiteral("prej"), QStringLiteral("30"), &ok);
    check(ok && prefOk.size() == 2 && prefOk[0].toObject().value(QStringLiteral("id")).toInt() == 1342,
          "prefix match matches start of word");
    const QJsonArray midWord = parallelShelfFreeCatalogSearch(QStringLiteral("rid"), QStringLiteral("30"), &ok);
    check(ok && midWord.isEmpty(), "substring inside word does not match");

    // Limit enforcement
    const QJsonArray lim1 = parallelShelfFreeCatalogSearch(QStringLiteral("austen"), QStringLiteral("2"), &ok);
    check(ok && lim1.size() == 2, "limit parameter caps result count");

    // Performance on full-sized 78,500-row catalog (must be well under 100 ms)
    std::vector<ParallelShelfFreeBooksEntry> big;
    big.reserve(78500);
    for (int i = 1; i <= 78500; ++i) {
        ParallelShelfFreeBooksEntry e;
        e.id = i;
        if (i == 1342) {
            e.title = QStringLiteral("Pride and Prejudice");
            e.authors = QStringLiteral("Austen, Jane, 1775-1817");
        } else {
            e.title = QStringLiteral("Volume Number %1 of Classic Literature").arg(i);
            e.authors = QStringLiteral("Author%1, Sample").arg(i % 1000);
        }
        e.titleNorm = parallelShelfFreeBooksNormalizeForSearch(e.title);
        e.authorsNorm = parallelShelfFreeBooksNormalizeForSearch(e.authors);
        big.push_back(std::move(e));
    }
    QElapsedTimer timer;
    timer.start();
    const auto bigHits = parallelShelfFreeBooksSearchEntries(big, QStringLiteral("austen pride"), 30);
    const qint64 elapsedMs = timer.elapsed();
    check(bigHits.size() == 1 && bigHits[0]->id == 1342, "78.5k catalog search finds #1342");
    check(elapsedMs < 100, "78.5k catalog search runs well under 100 ms");
    std::fprintf(stderr, "FREE_BOOKS_BENCH: 78500 rows searched in %lld ms\n",
                 static_cast<long long>(elapsedMs));

    // Limit max cap 100
    const auto capHits = parallelShelfFreeBooksSearchEntries(big, QStringLiteral("volume"), 500);
    check(capHits.size() == 100, "search limit caps at 100");

    // Restore HOME and clean up test cache file
    QFile::remove(cachePath);
    if (oldHome.isEmpty()) qunsetenv("HOME");
    else qputenv("HOME", oldHome);
    parallelShelfFreeBooksClearMemoryCache();
}

void testIdAndFilenameAndDoi()
{
    int id = 0;
    check(parallelShelfFreeBooksValidateId(QStringLiteral("1"), &id) && id == 1, "id 1 valid");
    check(parallelShelfFreeBooksValidateId(QStringLiteral("1342"), &id) && id == 1342, "id 1342 valid");
    check(parallelShelfFreeBooksValidateId(QStringLiteral("9999999"), &id) && id == 9999999, "id 9999999 valid");
    check(!parallelShelfFreeBooksValidateId(QStringLiteral("0")), "id 0 rejected");
    check(!parallelShelfFreeBooksValidateId(QStringLiteral("01342")), "leading zero id rejected");
    check(!parallelShelfFreeBooksValidateId(QStringLiteral("10000000")), "id > 9999999 rejected");
    check(!parallelShelfFreeBooksValidateId(QStringLiteral("-5")), "negative id rejected");
    check(!parallelShelfFreeBooksValidateId(QStringLiteral("1342a")), "non-digit id rejected");
    check(!parallelShelfFreeBooksValidateId(QStringLiteral("")), "empty id rejected");
    check(!parallelShelfFreeBooksValidateId(QStringLiteral("../1342")), "traversal id rejected");

    // Filename sanitising
    const QString fn1 = parallelShelfFreeBooksSanitizeFilename(
        QStringLiteral("Pride: A/B\\C*?\"<>|\x01\x02 Tale"),
        QStringLiteral("- pg1342"),
        QStringLiteral("epub"),
        QStringLiteral("pg1342"));
    check(fn1 == QStringLiteral("Pride ABC Tale - pg1342.epub"), "illegal filename chars and control chars stripped");

    const QString longTitle(200, QLatin1Char('A'));
    const QString fn2 = parallelShelfFreeBooksSanitizeFilename(
        longTitle, QStringLiteral("- pg1342"), QStringLiteral("epub"), QStringLiteral("pg1342"));
    check(fn2.size() <= 120 && fn2.endsWith(QStringLiteral(" - pg1342.epub")),
          "long filename capped to 120 chars preserving suffix and extension");

    const QString fn3 = parallelShelfFreeBooksSanitizeFilename(
        QStringLiteral("///:::***"), QString(), QStringLiteral("pdf"), QStringLiteral("paper"));
    check(fn3 == QStringLiteral("paper.pdf"), "all-illegal title falls back cleanly");

    // DOI normalization
    check(parallelShelfFreeBooksNormalizeDoi(QStringLiteral("10.1038/Nature12373"))
              == QStringLiteral("10.1038/nature12373"), "bare DOI lowercased");
    check(parallelShelfFreeBooksNormalizeDoi(QStringLiteral("  https://doi.org/10.1038/nature12373 "))
              == QStringLiteral("10.1038/nature12373"), "https://doi.org/ stripped");
    check(parallelShelfFreeBooksNormalizeDoi(QStringLiteral("http://dx.doi.org/10.1145/12345.67890"))
              == QStringLiteral("10.1145/12345.67890"), "http://dx.doi.org/ stripped");
    check(parallelShelfFreeBooksNormalizeDoi(QStringLiteral("DOI: 10.48550/arXiv.2301.00001"))
              == QStringLiteral("10.48550/arxiv.2301.00001"), "doi: prefix stripped");
    check(parallelShelfFreeBooksNormalizeDoi(QStringLiteral("")).isEmpty(), "empty DOI rejected");
    check(parallelShelfFreeBooksNormalizeDoi(QStringLiteral("not-a-doi")).isEmpty(), "bad DOI rejected");
    check(parallelShelfFreeBooksNormalizeDoi(QStringLiteral("10.123/short")).isEmpty(), "3-digit registrant rejected");
    check(parallelShelfFreeBooksNormalizeDoi(QStringLiteral("10.1234567890/long")).isEmpty(), "10-digit registrant rejected");
    check(parallelShelfFreeBooksNormalizeDoi(QStringLiteral("10.1038/has space")).isEmpty(), "DOI with space rejected");
    check(parallelShelfFreeBooksNormalizeDoi(QStringLiteral("10.1038/") + QString(300, QLatin1Char('x'))).isEmpty(),
          "DOI > 300 chars rejected");
}

void testOpenAlexParsing()
{
    const QByteArray payload = R"json({
        "id": "https://openalex.org/W123",
        "title": "A Very Good\nPaper",
        "publication_year": 2024,
        "authorships": [
            {"author": {"display_name": "Alice Smith"}},
            {"author": {"display_name": "Bob Jones"}},
            {"author": {"display_name": "Carol Lee"}},
            {"author": {"display_name": "Dave Kim"}}
        ],
        "open_access": {
            "is_oa": true,
            "oa_url": "https://repo.example.org/oa.pdf"
        },
        "best_oa_location": {
            "pdf_url": "https://best.example.org/best.pdf",
            "landing_page_url": "https://best.example.org/landing"
        },
        "locations": [
            {"pdf_url": "https://best.example.org/best.pdf"},
            {"pdf_url": "http://insecure.example.org/no.pdf"},
            {"pdf_url": "https://127.0.0.1/local.pdf"},
            {"pdf_url": "https://mirror.example.org/alt.pdf"}
        ]
    })json";

    QString err;
    const QJsonObject parsed = parallelShelfFreeBooksParseOpenAlexWork(
        QStringLiteral("10.1038/nature12373"), payload, &err);
    check(!parsed.isEmpty(), "OpenAlex JSON parsed");
    check(parsed.value(QStringLiteral("title")).toString() == QStringLiteral("A Very Good Paper"),
          "OpenAlex title cleaned");
    check(parsed.value(QStringLiteral("authors")).toString()
              == QStringLiteral("Alice Smith, Bob Jones, Carol Lee et al."),
          "OpenAlex >3 authors formatted with et al.");
    check(parsed.value(QStringLiteral("year")).toInt() == 2024, "OpenAlex year parsed");
    check(parsed.value(QStringLiteral("isOa")).toBool() == true, "OpenAlex isOa parsed");
    check(parsed.value(QStringLiteral("landingUrl")).toString()
              == QStringLiteral("https://best.example.org/landing"),
          "OpenAlex landingUrl parsed");

    const QJsonArray pdfs = parsed.value(QStringLiteral("pdfUrls")).toArray();
    check(pdfs.size() == 3, "OpenAlex pdfUrls keeps 3 unique valid https URLs");
    check(pdfs[0].toString() == QStringLiteral("https://best.example.org/best.pdf"), "best_oa_location first");
    check(pdfs[1].toString() == QStringLiteral("https://repo.example.org/oa.pdf"), "open_access.oa_url second");
    check(pdfs[2].toString() == QStringLiteral("https://mirror.example.org/alt.pdf"), "locations[].pdf_url third");
}

void testHostAndIpChecks()
{
    auto okAny = [](const char *u) {
        return parallelShelfFreeBooksValidateUrlHost(
            QUrl(QString::fromLatin1(u)), ParallelShelfFreeBooksHostPolicy::AnyPublicHttps);
    };
    auto okPg = [](const char *u) {
        return parallelShelfFreeBooksValidateUrlHost(
            QUrl(QString::fromLatin1(u)), ParallelShelfFreeBooksHostPolicy::GutenbergOnly);
    };

    // Allowed
    check(okAny("https://www.gutenberg.org/cache/epub/1342/pg1342.epub"), "www.gutenberg.org allowed");
    check(okAny("https://arxiv.org/pdf/2301.00001.pdf"), "public https host allowed");
    check(okPg("https://www.gutenberg.org/cache/epub/1342/pg1342.epub"), "www.gutenberg.org allowed for PG");
    check(okPg("https://gutenberg.org/ebooks/1342"), "gutenberg.org allowed for PG");
    check(okPg("https://mirror.gutenberg.org/pg1342.epub"), "*.gutenberg.org allowed for PG");

    // Rejected schemes
    check(!okAny("http://www.gutenberg.org/cache/epub/1342/pg1342.epub"), "http rejected");
    check(!okAny("file:///etc/passwd"), "file:// rejected");
    check(!okAny("ftp://example.org/book.pdf"), "ftp:// rejected");

    // Rejected hosts
    check(!okAny("https://127.0.0.1/a.pdf"), "IPv4 loopback literal rejected");
    check(!okAny("https://8.8.8.8/a.pdf"), "IPv4 public literal rejected");
    check(!okAny("https://[::1]/a.pdf"), "IPv6 loopback literal rejected");
    check(!okAny("https://[2606:4700::1]/a.pdf"), "IPv6 public literal rejected");
    check(!okAny("https://0177.0.0.1/a.pdf"), "octal IPv4 literal rejected");
    check(!okAny("https://0x7f.0.0.1/a.pdf"), "hex IPv4 literal rejected");
    check(!okAny("https://localhost/a.pdf"), "localhost rejected");
    check(!okAny("https://sub.localhost/a.pdf"), "*.localhost rejected");
    check(!okAny("https://printer.local/a.pdf"), "*.local rejected");
    check(!okAny("https://service.internal/a.pdf"), "*.internal rejected");
    check(!okAny("https://intranet/a.pdf"), "single-label host rejected");
    check(!okAny("https://user:pass@example.org/a.pdf"), "userinfo rejected");
    check(!okPg("https://evil-gutenberg.org/a.epub"), "suffix spoof rejected for PG");
    check(!okPg("https://example.org/a.epub"), "non-gutenberg host rejected for PG");

    // IP range checks
    check(parallelShelfFreeBooksIsBlockedIp(QHostAddress(QStringLiteral("127.0.0.1"))), "127.0.0.1 blocked");
    check(parallelShelfFreeBooksIsBlockedIp(QHostAddress(QStringLiteral("10.0.0.1"))), "10/8 blocked");
    check(parallelShelfFreeBooksIsBlockedIp(QHostAddress(QStringLiteral("172.16.5.1"))), "172.16/12 blocked");
    check(parallelShelfFreeBooksIsBlockedIp(QHostAddress(QStringLiteral("192.168.1.1"))), "192.168/16 blocked");
    check(parallelShelfFreeBooksIsBlockedIp(QHostAddress(QStringLiteral("169.254.169.254"))), "169.254/16 link-local blocked");
    check(parallelShelfFreeBooksIsBlockedIp(QHostAddress(QStringLiteral("100.64.0.1"))), "100.64/10 CGNAT blocked");
    check(parallelShelfFreeBooksIsBlockedIp(QHostAddress(QStringLiteral("100.127.255.254"))), "100.127.255.254 CGNAT blocked");
    check(!parallelShelfFreeBooksIsBlockedIp(QHostAddress(QStringLiteral("100.128.0.1"))), "100.128.0.1 public allowed");
    check(!parallelShelfFreeBooksIsBlockedIp(QHostAddress(QStringLiteral("152.19.134.47"))), "public IPv4 allowed");
    check(parallelShelfFreeBooksIsBlockedIp(QHostAddress(QStringLiteral("::1"))), "::1 blocked");
    check(parallelShelfFreeBooksIsBlockedIp(QHostAddress(QStringLiteral("fc00::1"))), "fc00::/7 blocked");
    check(parallelShelfFreeBooksIsBlockedIp(QHostAddress(QStringLiteral("fe80::1"))), "fe80::/10 blocked");
    check(parallelShelfFreeBooksIsBlockedIp(QHostAddress(QStringLiteral("::ffff:127.0.0.1"))), "v4-mapped loopback blocked");
    check(parallelShelfFreeBooksIsBlockedIp(QHostAddress(QStringLiteral("::ffff:10.1.2.3"))), "v4-mapped private blocked");
    check(!parallelShelfFreeBooksIsBlockedIp(QHostAddress(QStringLiteral("2606:4700:4700::1111"))), "public IPv6 allowed");
}

bool isEpub(QByteArray data)
{
    QBuffer buf(&data);
    return buf.open(QIODevice::ReadOnly) && parallelShelfFreeBooksCheckEpubDevice(buf);
}

bool isUtf8(const QByteArray &data)
{
    ParallelShelfFreeBooksUtf8State st;
    return !data.isEmpty()
        && st.feed(reinterpret_cast<const uint8_t *>(data.constData()), static_cast<size_t>(data.size()))
        && st.finish();
}

void testContentChecks()
{
    // EPUB checks
    const QByteArray epubStored = makeZip({
        { "mimetype", "application/epub+zip", false },
        { "META-INF/container.xml", "<container/>", true }
    });
    check(isEpub(epubStored), "valid EPUB with stored mimetype accepted");

    const QByteArray epubDeflated = makeZip({
        { "META-INF/container.xml", "<container/>", true },
        { "mimetype", "application/epub+zip", true }
    });
    check(isEpub(epubDeflated), "valid EPUB with deflated mimetype in CD accepted");

    const QByteArray zipWrongMime = makeZip({
        { "mimetype", "text/html", false }
    });
    check(!isEpub(zipWrongMime), "ZIP with wrong mimetype rejected");

    const QByteArray zipNoMime = makeZip({
        { "index.html", "<html></html>", false }
    });
    check(!isEpub(zipNoMime), "ZIP without mimetype rejected");
    check(!isEpub(QByteArray("<html>not an epub</html>")),
          "HTML rejected as EPUB");

    // PDF checks
    check(parallelShelfFreeBooksIsPdfHead(QByteArray("%PDF-1.7\n...")), "PDF header at offset 0 accepted");
    check(parallelShelfFreeBooksIsPdfHead(QByteArray(500, ' ') + "%PDF-1.4\n"), "PDF header within first 1024 bytes accepted");
    check(!parallelShelfFreeBooksIsPdfHead(QByteArray(1025, ' ') + "%PDF-1.4\n"), "PDF header after 1024 bytes rejected");
    check(!parallelShelfFreeBooksIsPdfHead(QByteArray("<!DOCTYPE html><html><body>Paywall</body></html>")),
          "HTML page rejected as PDF");

    // UTF-8 checks
    check(isUtf8(QByteArray("Hello, world! Café — 日本語 📚\n")),
          "valid UTF-8 accepted");
    check(!isUtf8(QByteArray()), "empty bytes rejected as UTF-8");
    check(!isUtf8(QByteArray("\xFF\xFE\x00\x01", 4)), "invalid UTF-8 bytes rejected");
    check(!isUtf8(QByteArray("ok \xC3", 4)), "truncated multibyte UTF-8 rejected");
    check(!isUtf8(QByteArray("\xED\xA0\x80", 3)), "UTF-16 surrogate in UTF-8 rejected");
    check(!isUtf8(QByteArray("\xC0\xAF", 2)), "overlong UTF-8 rejected");
}

// Saved real archive.org answers next to this file (run-ui.sh compiles it by absolute path).
QByteArray readIaFixture(const char *name)
{
    const QString dir = QFileInfo(QString::fromUtf8(__FILE__)).absolutePath()
        + QStringLiteral("/fixtures/ia/");
    QFile f(dir + QString::fromLatin1(name));
    if (!f.open(QIODevice::ReadOnly))
        return QByteArray();
    return f.readAll();
}

QByteArray withJsonChange(const QByteArray &raw, const std::function<void(QJsonObject &)> &change)
{
    QJsonObject root = QJsonDocument::fromJson(raw).object();
    change(root);
    return QJsonDocument(root).toJson(QJsonDocument::Compact);
}

void testArchiveHostAndIds()
{
    auto okIa = [](const char *u) {
        return parallelShelfFreeBooksValidateUrlHost(
            QUrl(QString::fromLatin1(u)), ParallelShelfFreeBooksHostPolicy::ArchiveOnly);
    };
    check(okIa("https://archive.org/advancedsearch.php?q=x"), "archive.org allowed for IA");
    check(okIa("https://archive.org/metadata/prideprejudice00aust"), "archive.org metadata allowed for IA");
    check(okIa("https://ia600609.us.archive.org/12/items/prideprejudice00aust/prideprejudice00aust.epub"),
          "storage host ia600609.us.archive.org allowed for IA");
    check(okIa("https://dn790002.ca.archive.org/0/items/prideprejudice00aust/prideprejudice00aust.pdf"),
          "storage host dn790002.ca.archive.org allowed for IA");
    check(!okIa("https://archive.org.evil.com/download/x/x.epub"), "archive.org.evil.com rejected for IA");
    check(!okIa("https://evilarchive.org/download/x/x.epub"), "evilarchive.org rejected for IA");
    check(!okIa("http://archive.org/download/x/x.epub"), "http archive.org rejected for IA");
    check(!okIa("https://www.gutenberg.org/cache/epub/1342/pg1342.epub"), "gutenberg.org rejected for IA");
    check(!okIa("https://207.241.224.2/download/x/x.epub"), "IP literal rejected for IA");
    check(!okIa("https://user:pw@archive.org/x"), "userinfo rejected for IA");
    check(!parallelShelfFreeBooksValidateUrlHost(QUrl(QStringLiteral("https://archive.org/x")),
                                                 ParallelShelfFreeBooksHostPolicy::GutenbergOnly),
          "archive.org rejected for PG");

    // Identifiers: [A-Za-z0-9._-]{1,100}
    check(parallelShelfFreeBooksValidateArchiveId(QStringLiteral("prideprejudice00aust")), "IA id valid");
    check(parallelShelfFreeBooksValidateArchiveId(QStringLiteral("bwb_KS-179-237")), "IA id with _ and - valid");
    check(parallelShelfFreeBooksValidateArchiveId(QStringLiteral("prideprejudice00aust_5")), "IA id with digit tail valid");
    check(parallelShelfFreeBooksValidateArchiveId(QStringLiteral("a.b")), "IA id with dot valid");
    check(parallelShelfFreeBooksValidateArchiveId(QString(100, QLatin1Char('a'))), "IA id of 100 chars valid");
    check(!parallelShelfFreeBooksValidateArchiveId(QString(101, QLatin1Char('a'))), "IA id of 101 chars rejected");
    check(!parallelShelfFreeBooksValidateArchiveId(QString()), "empty IA id rejected");
    check(!parallelShelfFreeBooksValidateArchiveId(QStringLiteral("../etc")), "IA id with slash rejected");
    check(!parallelShelfFreeBooksValidateArchiveId(QStringLiteral(".")), "IA id . rejected");
    check(!parallelShelfFreeBooksValidateArchiveId(QStringLiteral("..")), "IA id .. rejected");
    check(!parallelShelfFreeBooksValidateArchiveId(QStringLiteral("a b")), "IA id with space rejected");
    check(!parallelShelfFreeBooksValidateArchiveId(QStringLiteral("a%2Fb")), "IA id with % rejected");
    check(!parallelShelfFreeBooksValidateArchiveId(QStringLiteral("a?x=1")), "IA id with ? rejected");
    check(!parallelShelfFreeBooksValidateArchiveId(QStringLiteral("a#b")), "IA id with # rejected");
    check(!parallelShelfFreeBooksValidateArchiveId(QStringLiteral("café")), "IA id with non-ASCII rejected");
    check(!parallelShelfFreeBooksValidateArchiveId(QStringLiteral(" prideprejudice00aust")), "IA id with space padding rejected");
}

void testArchiveQuery()
{
    check(parallelShelfFreeBooksArchiveCutoffYear(2026) == 1930, "IA cutoff is 1930 in 2026");
    check(parallelShelfFreeBooksArchiveCutoffYear(2031) == 1935, "IA cutoff is 1935 in 2031");
    check(parallelShelfFreeBooksArchiveCutoffYear() >= 1930, "IA cutoff from today's date");
    // The download re-checks the year: only 1000..cutoff, as the search lists.
    check(parallelShelfFreeBooksArchiveYearRefusal(1813, 1930).isEmpty(), "IA year 1813 may be fetched");
    check(parallelShelfFreeBooksArchiveYearRefusal(1930, 1930).isEmpty(), "IA year at the cutoff may be fetched");
    check(parallelShelfFreeBooksArchiveYearRefusal(1931, 1930).contains(QStringLiteral("1931")),
          "IA year after the cutoff is refused");
    check(!parallelShelfFreeBooksArchiveYearRefusal(0, 1930).isEmpty(), "IA book with no year is refused");
    check(!parallelShelfFreeBooksArchiveYearRefusal(999, 1930).isEmpty(), "IA year under 1000 is refused");

    check(parallelShelfFreeBooksArchiveEscapeWords(
              QStringLiteral("+ - & | ! ( ) { } [ ] ^ \" ~ * ? : \\ /"))
              == QStringLiteral("\\+ \\- \\& \\| \\! \\( \\) \\{ \\} \\[ \\] \\^ \\\" \\~ \\* \\? \\: \\\\ \\/"),
          "every Lucene special character escaped once");
    check(parallelShelfFreeBooksArchiveEscapeWords(QStringLiteral("a) OR (b"))
              == QStringLiteral("a\\) or \\(b"), "user cannot close the group or add operators");
    check(parallelShelfFreeBooksArchiveEscapeWords(QStringLiteral("  moby \t\n dick  ")) == QStringLiteral("moby dick"),
          "spaces collapsed and control characters dropped");
    check(parallelShelfFreeBooksArchiveEscapeWords(QStringLiteral("   ")).isEmpty(), "blank words are empty");
    check(parallelShelfFreeBooksArchiveEscapeWords(QString(500, QLatin1Char('x'))).size() == 200,
          "words capped at 200 characters");

    // The saved search was made with this exact q (responseHeader.params.qin).
    const QByteArray search = readIaFixture("search-pride.json");
    check(!search.isEmpty(), "IA search fixture readable");
    const QString savedQ = QJsonDocument::fromJson(search).object()
        .value(QStringLiteral("responseHeader")).toObject()
        .value(QStringLiteral("params")).toObject()
        .value(QStringLiteral("qin")).toString();
    check(parallelShelfFreeBooksArchiveSearchQuery(QStringLiteral("pride and prejudice"), 1930) == savedQ,
          "IA q matches the saved real query");
    check(parallelShelfFreeBooksArchiveSearchQuery(QStringLiteral(" \t "), 1930).isEmpty(), "no q for blank words");

    check(parallelShelfFreeBooksArchiveRows(QString()) == 30, "IA rows default 30");
    check(parallelShelfFreeBooksArchiveRows(QStringLiteral("10")) == 10, "IA rows 10");
    check(parallelShelfFreeBooksArchiveRows(QStringLiteral("500")) == 50, "IA rows capped at 50");
    check(parallelShelfFreeBooksArchiveRows(QStringLiteral("-3")) == 30, "IA negative rows use default");

    const QString q = parallelShelfFreeBooksArchiveSearchQuery(QStringLiteral("c++ & #x"), 1930);
    const QUrl url = parallelShelfFreeBooksArchiveSearchUrl(q, 50);
    check(parallelShelfFreeBooksValidateUrlHost(url, ParallelShelfFreeBooksHostPolicy::ArchiveOnly),
          "IA search URL passes ArchiveOnly");
    check(url.host() == QStringLiteral("archive.org") && url.path() == QStringLiteral("/advancedsearch.php"),
          "IA search URL is archive.org/advancedsearch.php");
    check(url.fragment().isEmpty(), "user # does not become a fragment");
    const QString encoded = url.query(QUrl::FullyEncoded);
    check(encoded.contains(QStringLiteral("c%5C%2B%5C%2B")), "user + sent escaped and as %2B");
    check(!encoded.contains(QLatin1Char('+')) && !encoded.contains(QLatin1Char('#'))
              && !encoded.contains(QLatin1Char(' ')),
          "no bare +, # or space in the query string");
    const QStringList parts = encoded.split(QLatin1Char('&'));
    check(parts.size() == 11, "IA search URL has exactly 11 parameters");
    QStringList keys;
    QString gotQ;
    for (const QString &part : parts) {
        const int eq = part.indexOf(QLatin1Char('='));
        const QString key = QUrl::fromPercentEncoding(part.left(eq).toLatin1());
        const QString val = QUrl::fromPercentEncoding(part.mid(eq + 1).toLatin1());
        keys.append(key + QLatin1Char('=') + (key == QStringLiteral("q") ? QString() : val));
        if (key == QStringLiteral("q"))
            gotQ = val;
    }
    check(gotQ == q, "q decodes back to the escaped query");
    check(gotQ.startsWith(QStringLiteral("(c\\+\\+ \\& #x) AND mediatype:texts AND year:[1000 TO 1930]")),
          "q escapes + and & in the user's words");
    check(keys == QStringList({ QStringLiteral("q="),
                                QStringLiteral("fl[]=identifier"), QStringLiteral("fl[]=title"),
                                QStringLiteral("fl[]=creator"), QStringLiteral("fl[]=year"),
                                QStringLiteral("fl[]=language"), QStringLiteral("fl[]=downloads"),
                                QStringLiteral("fl[]=format"),
                                QStringLiteral("sort[]=downloads desc"), QStringLiteral("rows=50"),
                                QStringLiteral("output=json") }),
          "IA search fields, sort, rows and output");
}

void testArchiveParsing()
{
    bool ok = false;
    QString err;
    // The saved search fixture predates fl[]=format: without formats, rows are left out.
    const QByteArray rawSearch = readIaFixture("search-pride.json");
    const QJsonArray noFormatRows = parallelShelfFreeBooksParseArchiveSearch(rawSearch, 1930, &ok, &err);
    check(ok && noFormatRows.isEmpty(), "rows listing no format are left out");

    const QByteArray searchWithFormats = withJsonChange(rawSearch, [](QJsonObject &root) {
        QJsonObject resp = root.value(QStringLiteral("response")).toObject();
        QJsonArray docs = resp.value(QStringLiteral("docs")).toArray();
        QJsonArray updated;
        for (const QJsonValue &dv : docs) {
            QJsonObject d = dv.toObject();
            d.insert(QStringLiteral("format"), QJsonArray({ QStringLiteral("EPUB"), QStringLiteral("Text PDF") }));
            updated.append(d);
        }
        resp.insert(QStringLiteral("docs"), updated);
        root.insert(QStringLiteral("response"), resp);
    });
    const QJsonArray rows = parallelShelfFreeBooksParseArchiveSearch(searchWithFormats, 1930, &ok, &err);
    check(ok && rows.size() == 10, "IA search fixture with formats gives 10 rows");
    const QJsonObject r0 = rows.at(0).toObject();
    check(r0.value(QStringLiteral("id")).toString() == QStringLiteral("prideprejudice00aust"), "IA row id");
    check(r0.value(QStringLiteral("title")).toString() == QStringLiteral("Pride and prejudice"), "IA row title");
    check(r0.value(QStringLiteral("authors")).toString()
              == QStringLiteral("Austen, Jane, 1775-1817; Thomson, Hugh, 1860-1920, ill"),
          "IA creator array joined");
    check(r0.value(QStringLiteral("year")).toInt() == 1894, "IA row year");
    check(r0.value(QStringLiteral("language")).toString() == QStringLiteral("eng"), "IA row language");
    check(r0.value(QStringLiteral("downloads")).toDouble() == 322410, "IA row downloads");
    check(r0.value(QStringLiteral("format")).toString() == QStringLiteral("epub"), "IA row format hint");
    check(rows.at(1).toObject().value(QStringLiteral("authors")).toString() == QStringLiteral("Austen, Jane, 1775-1817"),
          "IA creator string kept");

    const QByteArray odd = R"json({"response":{"docs":[
        {"identifier":"../etc","title":"Bad id","year":1900,"format":["EPUB"]},
        {"identifier":"newbook","title":"Too new","year":1950,"format":["EPUB"]},
        {"identifier":"lcpOnly","title":"LCP Only","year":1905,"format":["LCP Encrypted EPUB","DjVu"]},
        {"identifier":"noFmt","title":"No Formats","year":1905},
        {"identifier":"emptyFmt","title":"Empty Formats","year":1905,"format":[]},
        {"identifier":"strYear","title":["Array title"],"year":"1901","creator":"A","format":"EPUB"},
        {"identifier":"strYear","title":"Duplicate","year":1901,"format":["EPUB"]},
        {"identifier":"noTitle","year":1901,"format":["Text PDF"]},
        {"identifier":"addPdf","title":"Additional PDF Book","year":1910,"format":["LCP Encrypted EPUB","Additional Text PDF"]},
        {"identifier":"imgPdf","title":"Image PDF Book","year":1911,"format":["Image Container PDF"]}
    ]}})json";
    const QJsonArray oddRows = parallelShelfFreeBooksParseArchiveSearch(odd, 1930, &ok, &err);
    check(ok && oddRows.size() == 3, "bad id, newer, duplicate, untitled, LCP-only and formatless rows dropped");
    check(oddRows.at(0).toObject().value(QStringLiteral("year")).toInt() == 1901, "string year parsed");
    check(oddRows.at(0).toObject().value(QStringLiteral("title")).toString() == QStringLiteral("Array title"),
          "array title parsed");
    check(oddRows.at(0).toObject().value(QStringLiteral("format")).toString() == QStringLiteral("epub"),
          "string format EPUB parsed");
    check(oddRows.at(1).toObject().value(QStringLiteral("id")).toString() == QStringLiteral("addPdf")
              && oddRows.at(1).toObject().value(QStringLiteral("format")).toString() == QStringLiteral("pdf"),
          "LCP Encrypted EPUB + Additional Text PDF kept as pdf");
    check(oddRows.at(2).toObject().value(QStringLiteral("id")).toString() == QStringLiteral("imgPdf")
              && oddRows.at(2).toObject().value(QStringLiteral("format")).toString() == QStringLiteral("pdf"),
          "Image Container PDF kept as pdf");
    parallelShelfFreeBooksParseArchiveSearch(QByteArray("<html>busy</html>"), 1930, &ok, &err);
    check(!ok && !err.isEmpty(), "non-JSON search answer refused plainly");

    // Metadata from the saved answers.
    const QByteArray pride = readIaFixture("prideprejudice00aust.metadata.json");
    check(!pride.isEmpty(), "IA metadata fixture readable");
    err.clear();
    const QJsonObject item = parallelShelfFreeBooksParseArchiveMetadata(QStringLiteral("prideprejudice00aust"), pride, &err);
    check(!item.isEmpty() && err.isEmpty(), "IA metadata parsed");
    const QJsonObject epub = item.value(QStringLiteral("epub")).toObject();
    const QJsonObject pdf = item.value(QStringLiteral("pdf")).toObject();
    check(epub.value(QStringLiteral("name")).toString() == QStringLiteral("prideprejudice00aust.epub"), "IA EPUB name");
    check(epub.value(QStringLiteral("size")).toDouble() == 2252529, "IA EPUB size from a string");
    check(epub.value(QStringLiteral("sha1")).toString() == QStringLiteral("157a967c7edfa1b9ae7b35bdb3c0d92774e1ecec"),
          "IA EPUB sha1");
    check(epub.value(QStringLiteral("md5")).toString() == QStringLiteral("6e1db1e83a39065eb58b65bc221ffc0c"), "IA EPUB md5");
    check(pdf.value(QStringLiteral("name")).toString() == QStringLiteral("prideprejudice00aust.pdf"),
          "IA Text PDF picked, not the grayscale _bw.pdf");
    check(pdf.value(QStringLiteral("sha1")).toString() == QStringLiteral("2c7c7337edf25ed30ec8f34f35e94393c1e8abb9"),
          "IA PDF sha1");
    check(item.value(QStringLiteral("year")).toInt() == 1894, "IA metadata year");
    check(item.value(QStringLiteral("title")).toString() == QStringLiteral("Pride and prejudice"), "IA metadata title");
    check(item.value(QStringLiteral("note")).toString().isEmpty(), "no note when both files exist");

    const QJsonObject darwin = parallelShelfFreeBooksParseArchiveMetadata(
        QStringLiteral("originofspecies00darwuoft"), readIaFixture("originofspecies00darwuoft.metadata.json"), &err);
    check(darwin.value(QStringLiteral("year")).toInt() == 1909, "IA year from date c1909");
    check(darwin.value(QStringLiteral("authors")).toString() == QStringLiteral("Darwin, Charles, 1809-1882"),
          "IA metadata creator string");
    check(darwin.value(QStringLiteral("epub")).toObject().value(QStringLiteral("sha1")).toString()
              == QStringLiteral("bf5432f380fb8505ec9cdb2a41919417e81ae40a"), "Darwin EPUB sha1");
    const QJsonObject moby = parallelShelfFreeBooksParseArchiveMetadata(
        QStringLiteral("mobydickorwhale01melvuoft"), readIaFixture("mobydickorwhale01melvuoft.metadata.json"), &err);
    check(moby.value(QStringLiteral("pdf")).toObject().value(QStringLiteral("size")).toDouble() == 29450706,
          "Moby Dick PDF size");

    // Lending-only, dark, missing and mismatched items are refused.
    err.clear();
    const QByteArray restricted = withJsonChange(pride, [](QJsonObject &root) {
        QJsonObject meta = root.value(QStringLiteral("metadata")).toObject();
        meta.insert(QStringLiteral("access-restricted-item"), QStringLiteral("true"));
        root.insert(QStringLiteral("metadata"), meta);
    });
    check(parallelShelfFreeBooksParseArchiveMetadata(QStringLiteral("prideprejudice00aust"), restricted, &err).isEmpty()
              && err.contains(QStringLiteral("lending-only")),
          "access-restricted-item \"true\" refused");
    err.clear();
    const QByteArray restrictedBool = withJsonChange(pride, [](QJsonObject &root) {
        QJsonObject meta = root.value(QStringLiteral("metadata")).toObject();
        meta.insert(QStringLiteral("access-restricted-item"), true);
        root.insert(QStringLiteral("metadata"), meta);
    });
    check(parallelShelfFreeBooksParseArchiveMetadata(QStringLiteral("prideprejudice00aust"), restrictedBool, &err).isEmpty(),
          "access-restricted-item true refused");
    err.clear();
    const QByteArray dark = withJsonChange(pride, [](QJsonObject &root) {
        root.insert(QStringLiteral("is_dark"), true);
    });
    check(parallelShelfFreeBooksParseArchiveMetadata(QStringLiteral("prideprejudice00aust"), dark, &err).isEmpty()
              && !err.isEmpty(),
          "dark item refused");
    err.clear();
    check(parallelShelfFreeBooksParseArchiveMetadata(QStringLiteral("nosuchitem"), QByteArray("{}"), &err).isEmpty()
              && err.contains(QStringLiteral("No book")),
          "unknown identifier ({}) refused");
    err.clear();
    check(parallelShelfFreeBooksParseArchiveMetadata(QStringLiteral("otheritem"), pride, &err).isEmpty(),
          "metadata for a different identifier refused");
    err.clear();
    check(parallelShelfFreeBooksParseArchiveMetadata(QStringLiteral("../x"), pride, &err).isEmpty(),
          "bad identifier refused before parsing");

    const QByteArray noEpub = withJsonChange(pride, [](QJsonObject &root) {
        QJsonArray kept;
        const QJsonArray files = root.value(QStringLiteral("files")).toArray();
        for (const QJsonValue &f : files) {
            if (f.toObject().value(QStringLiteral("format")).toString() != QStringLiteral("EPUB"))
                kept.append(f);
        }
        root.insert(QStringLiteral("files"), kept);
    });
    const QJsonObject noEpubItem = parallelShelfFreeBooksParseArchiveMetadata(
        QStringLiteral("prideprejudice00aust"), noEpub, &err);
    check(!noEpubItem.contains(QStringLiteral("epub")) && noEpubItem.contains(QStringLiteral("pdf")),
          "missing EPUB left out, PDF kept");
    check(noEpubItem.value(QStringLiteral("picked")).toObject().value(QStringLiteral("format")).toString()
              == QStringLiteral("pdf"),
          "missing EPUB picks PDF automatically");
    check(noEpubItem.value(QStringLiteral("note")).toString()
              == QStringLiteral("This book has no EPUB copy on the Internet Archive."),
          "missing EPUB said plainly");

    // Round 4 fixture 1: in.ernet.dli.2015.459824 ("Death In The Afternoon", Digital Library of India).
    // The 503 MB EPUB exceeds the 300 MB cap and must be skipped; Additional Text PDF beats Image Container PDF.
    const QByteArray dliJson = R"json({
        "metadata": {
            "identifier": "in.ernet.dli.2015.459824",
            "title": "Death In The Afternoon",
            "creator": "Ernest Hemingway",
            "year": "1923"
        },
        "files": [
            {
                "name": "2015.459824.Death-In-The-Afternoon.epub",
                "format": "EPUB",
                "size": "503868692",
                "sha1": "1111111111111111111111111111111111111111"
            },
            {
                "name": "2015.459824.Death-In-The-Afternoon.pdf",
                "format": "Image Container PDF",
                "size": "36016811",
                "sha1": "2222222222222222222222222222222222222222"
            },
            {
                "name": "2015.459824.Death-In-The-Afternoon_text.pdf",
                "format": "Additional Text PDF",
                "size": "37153489",
                "sha1": "3333333333333333333333333333333333333333"
            }
        ]
    })json";
    err.clear();
    const QJsonObject dli = parallelShelfFreeBooksParseArchiveMetadata(
        QStringLiteral("in.ernet.dli.2015.459824"), dliJson, &err);
    check(!dli.isEmpty() && err.isEmpty(), "DLI metadata parsed");
    check(!dli.contains(QStringLiteral("epub")), "503 MB EPUB skipped over 300 MB limit");
    check(dli.value(QStringLiteral("pdf")).toObject().value(QStringLiteral("name")).toString()
              == QStringLiteral("2015.459824.Death-In-The-Afternoon_text.pdf"),
          "DLI picks Additional Text PDF over Image Container PDF");
    check(dli.value(QStringLiteral("picked")).toObject().value(QStringLiteral("format")).toString()
              == QStringLiteral("pdf"),
          "DLI picked format is pdf");
    check(dli.value(QStringLiteral("picked")).toObject().value(QStringLiteral("size")).toDouble() == 37153489,
          "DLI picked file size is 37153489");

    // Without Additional Text PDF, Image Container PDF is picked.
    const QByteArray dliImgOnly = withJsonChange(dliJson, [](QJsonObject &root) {
        QJsonArray kept;
        for (const QJsonValue &fv : root.value(QStringLiteral("files")).toArray()) {
            if (fv.toObject().value(QStringLiteral("format")).toString() != QStringLiteral("Additional Text PDF"))
                kept.append(fv);
        }
        root.insert(QStringLiteral("files"), kept);
    });
    const QJsonObject dliImg = parallelShelfFreeBooksParseArchiveMetadata(
        QStringLiteral("in.ernet.dli.2015.459824"), dliImgOnly, &err);
    check(dliImg.value(QStringLiteral("picked")).toObject().value(QStringLiteral("name")).toString()
              == QStringLiteral("2015.459824.Death-In-The-Afternoon.pdf"),
          "DLI falls back to Image Container PDF");
    check(dliImg.value(QStringLiteral("picked")).toObject().value(QStringLiteral("size")).toDouble() == 36016811,
          "DLI Image Container PDF size is 36016811");

    // Round 4 fixture 2: hemingway_202012 (files not named <identifier>.epub / <identifier>.pdf).
    const QByteArray hemJson = R"json({
        "metadata": {
            "identifier": "hemingway_202012",
            "title": "The Complet Short Story",
            "creator": "Ernest Hemingway",
            "year": "1927"
        },
        "files": [
            {
                "name": "hemingway.epub",
                "format": "EPUB",
                "size": "864127",
                "sha1": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
            },
            {
                "name": "hemingway.pdf",
                "format": "Text PDF",
                "size": "2264137",
                "sha1": "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
            }
        ]
    })json";
    err.clear();
    const QJsonObject hem = parallelShelfFreeBooksParseArchiveMetadata(
        QStringLiteral("hemingway_202012"), hemJson, &err);
    check(!hem.isEmpty() && err.isEmpty(), "hemingway_202012 metadata parsed");
    check(hem.value(QStringLiteral("epub")).toObject().value(QStringLiteral("name")).toString()
              == QStringLiteral("hemingway.epub"),
          "hemingway_202012 finds non-id-named EPUB");
    check(hem.value(QStringLiteral("pdf")).toObject().value(QStringLiteral("name")).toString()
              == QStringLiteral("hemingway.pdf"),
          "hemingway_202012 finds non-id-named Text PDF");
    check(hem.value(QStringLiteral("picked")).toObject().value(QStringLiteral("format")).toString()
              == QStringLiteral("epub"),
          "hemingway_202012 picks EPUB");
    check(hem.value(QStringLiteral("picked")).toObject().value(QStringLiteral("size")).toDouble() == 864127,
          "hemingway_202012 picked size is 864127");

    // Round 4 fixture 3: LCP Encrypted EPUB + Text PDF (never pick LCP Encrypted EPUB).
    const QByteArray lcpJson = R"json({
        "metadata": {
            "identifier": "lcp_plus_pdf",
            "title": "LCP Book",
            "creator": "Some Author",
            "year": "1920"
        },
        "files": [
            {
                "name": "lcp_plus_pdf.epub",
                "format": "LCP Encrypted EPUB",
                "size": "900000",
                "sha1": "cccccccccccccccccccccccccccccccccccccccc"
            },
            {
                "name": "scan_copy.pdf",
                "format": "Text PDF",
                "size": "4500000",
                "sha1": "dddddddddddddddddddddddddddddddddddddddd"
            }
        ]
    })json";
    const QJsonObject lcp = parallelShelfFreeBooksParseArchiveMetadata(
        QStringLiteral("lcp_plus_pdf"), lcpJson, &err);
    check(!lcp.contains(QStringLiteral("epub")), "LCP Encrypted EPUB never picked as EPUB");
    check(lcp.value(QStringLiteral("picked")).toObject().value(QStringLiteral("format")).toString()
              == QStringLiteral("pdf"),
          "LCP Encrypted EPUB + Text PDF picks Text PDF");
    check(lcp.value(QStringLiteral("picked")).toObject().value(QStringLiteral("name")).toString()
              == QStringLiteral("scan_copy.pdf"),
          "LCP + Text PDF picks scan_copy.pdf");

    // Private files skipped; <id>.epub / <id>.pdf preferred within same format.
    const QByteArray privPrefJson = R"json({
        "metadata": { "identifier": "prefbook", "title": "Pref", "year": "1910" },
        "files": [
            { "name": "prefbook.epub", "format": "EPUB", "private": "true", "size": "500000", "sha1": "1111111111111111111111111111111111111111" },
            { "name": "other.epub", "format": "EPUB", "size": "600000", "sha1": "2222222222222222222222222222222222222222" },
            { "name": "prefbook.pdf", "format": "Image Container PDF", "size": "1000000", "sha1": "3333333333333333333333333333333333333333" },
            { "name": "scan_text.pdf", "format": "Text PDF", "size": "2000000", "sha1": "4444444444444444444444444444444444444444" }
        ]
    })json";
    const QJsonObject pref = parallelShelfFreeBooksParseArchiveMetadata(
        QStringLiteral("prefbook"), privPrefJson, &err);
    check(pref.value(QStringLiteral("epub")).toObject().value(QStringLiteral("name")).toString()
              == QStringLiteral("other.epub"),
          "private EPUB skipped in favour of public EPUB");
    check(pref.value(QStringLiteral("pdf")).toObject().value(QStringLiteral("name")).toString()
              == QStringLiteral("scan_text.pdf"),
          "Text PDF beats Image Container PDF even when Image Container PDF is named <id>.pdf");

    // Exact <id>.epub preferred over another public EPUB.
    const QByteArray twoEpubsJson = R"json({
        "metadata": { "identifier": "twoepubs", "title": "Two", "year": "1910" },
        "files": [
            { "name": "alt.epub", "format": "EPUB", "size": "500000", "sha1": "1111111111111111111111111111111111111111" },
            { "name": "twoepubs.epub", "format": "EPUB", "size": "600000", "sha1": "2222222222222222222222222222222222222222" }
        ]
    })json";
    const QJsonObject twoEpubs = parallelShelfFreeBooksParseArchiveMetadata(
        QStringLiteral("twoepubs"), twoEpubsJson, &err);
    check(twoEpubs.value(QStringLiteral("picked")).toObject().value(QStringLiteral("name")).toString()
              == QStringLiteral("twoepubs.epub"),
          "prefers <identifier>.epub when both are public EPUBs");

    // Nothing fits under 300 MB -> tooBig refusal with size in MB.
    const QByteArray tooBigJson = R"json({
        "metadata": { "identifier": "giantbook", "title": "Giant", "year": "1910" },
        "files": [
            { "name": "giant.epub", "format": "EPUB", "size": "503868692", "sha1": "1111111111111111111111111111111111111111" },
            { "name": "giant.pdf", "format": "Text PDF", "size": "420000000", "sha1": "2222222222222222222222222222222222222222" }
        ]
    })json";
    const QJsonObject giant = parallelShelfFreeBooksParseArchiveMetadata(
        QStringLiteral("giantbook"), tooBigJson, &err);
    check(!giant.contains(QStringLiteral("picked")), "oversized-only book has no picked file");
    check(giant.value(QStringLiteral("tooBig")).toBool(), "oversized-only book flags tooBig");
    check(giant.value(QStringLiteral("note")).toString() == QStringLiteral("This book is too big to get (420 MB)."),
          "oversized-only book gives plain too-big refusal with MB");

    // EPUB > 60 MB and smaller fitting PDF -> take the PDF.
    const QByteArray bigEpubSmallPdfJson = R"json({
        "metadata": { "identifier": "pic_epub", "title": "Pic EPUB", "year": "1910" },
        "files": [
            { "name": "pic_epub.epub", "format": "EPUB", "size": "80000000", "sha1": "1111111111111111111111111111111111111111" },
            { "name": "pic_epub.pdf", "format": "Text PDF", "size": "25000000", "sha1": "2222222222222222222222222222222222222222" }
        ]
    })json";
    const QJsonObject picEpub = parallelShelfFreeBooksParseArchiveMetadata(
        QStringLiteral("pic_epub"), bigEpubSmallPdfJson, &err);
    check(picEpub.value(QStringLiteral("picked")).toObject().value(QStringLiteral("format")).toString()
              == QStringLiteral("pdf"),
          "EPUB over 60 MB with smaller PDF picks PDF");

    // EPUB > 60 MB but PDF is larger -> keep EPUB.
    const QByteArray bigEpubBiggerPdfJson = R"json({
        "metadata": { "identifier": "pic_epub2", "title": "Pic EPUB 2", "year": "1910" },
        "files": [
            { "name": "pic_epub2.epub", "format": "EPUB", "size": "80000000", "sha1": "1111111111111111111111111111111111111111" },
            { "name": "pic_epub2.pdf", "format": "Text PDF", "size": "95000000", "sha1": "2222222222222222222222222222222222222222" }
        ]
    })json";
    const QJsonObject picEpub2 = parallelShelfFreeBooksParseArchiveMetadata(
        QStringLiteral("pic_epub2"), bigEpubBiggerPdfJson, &err);
    check(picEpub2.value(QStringLiteral("picked")).toObject().value(QStringLiteral("format")).toString()
              == QStringLiteral("epub"),
          "EPUB over 60 MB with larger PDF keeps EPUB");

    // EPUB under 60 MB with smaller PDF -> keep EPUB.
    const QByteArray medEpubSmallPdfJson = R"json({
        "metadata": { "identifier": "med_epub", "title": "Med EPUB", "year": "1910" },
        "files": [
            { "name": "med_epub.epub", "format": "EPUB", "size": "50000000", "sha1": "1111111111111111111111111111111111111111" },
            { "name": "med_epub.pdf", "format": "Text PDF", "size": "20000000", "sha1": "2222222222222222222222222222222222222222" }
        ]
    })json";
    const QJsonObject medEpub = parallelShelfFreeBooksParseArchiveMetadata(
        QStringLiteral("med_epub"), medEpubSmallPdfJson, &err);
    check(medEpub.value(QStringLiteral("picked")).toObject().value(QStringLiteral("format")).toString()
              == QStringLiteral("epub"),
          "EPUB at or under 60 MB keeps EPUB even when PDF is smaller");

    // Safe remote filenames & download URL encoding.
    check(parallelShelfFreeBooksArchiveSafeFileName(QStringLiteral("2015.459824.Death-In-The-Afternoon_text.pdf")),
          "DLI filename safe");
    check(parallelShelfFreeBooksArchiveSafeFileName(QStringLiteral("sub/Book Name (1).pdf")),
          "subdir filename with spaces safe");
    check(!parallelShelfFreeBooksArchiveSafeFileName(QStringLiteral("../etc/passwd")), "parent traversal rejected");
    check(!parallelShelfFreeBooksArchiveSafeFileName(QStringLiteral("/abs.pdf")), "leading slash rejected");
    check(!parallelShelfFreeBooksArchiveSafeFileName(QStringLiteral("a\\b.pdf")), "backslash rejected");
    const QUrl dlUrl = parallelShelfFreeBooksArchiveDownloadUrl(
        QStringLiteral("hemingway_202012"), QStringLiteral("sub/The Book #1.pdf"));
    check(dlUrl.isValid() && dlUrl.fragment().isEmpty()
              && dlUrl.toString(QUrl::FullyEncoded)
                     == QStringLiteral("https://archive.org/download/hemingway_202012/sub/The%20Book%20%231.pdf"),
          "download URL encodes spaces and # per path segment");
    check(parallelShelfFreeBooksValidateUrlHost(dlUrl, ParallelShelfFreeBooksHostPolicy::ArchiveOnly),
          "download URL passes ArchiveOnly");
}

void testArchiveFileChecks()
{
    QTemporaryDir tmp;
    check(tmp.isValid(), "temp dir for IA file checks");
    auto writeFile = [&](const QString &name, const QByteArray &bytes) {
        const QString path = tmp.filePath(name);
        QFile f(path);
        if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            f.write(bytes);
            f.close();
        }
        return path;
    };
    auto sha1Of = [](const QByteArray &bytes) {
        return QString::fromLatin1(QCryptographicHash::hash(bytes, QCryptographicHash::Sha1).toHex());
    };
    auto info = [](const QString &sha1) {
        QJsonObject o;
        o.insert(QStringLiteral("sha1"), sha1);
        return o;
    };

    const QByteArray epubBytes = makeZip({
        { "mimetype", "application/epub+zip", false },
        { "META-INF/container.xml", "<container/>", true }
    });
    const QString epubPath = writeFile(QStringLiteral("book.epub"), epubBytes);
    check(parallelShelfFreeBooksFileSha1Hex(epubPath) == sha1Of(epubBytes), "file SHA-1 computed");
    QString err;
    check(parallelShelfFreeBooksCheckArchiveFile(epubPath, info(sha1Of(epubBytes)), true, &err),
          "EPUB with matching SHA-1 kept");
    err.clear();
    check(!parallelShelfFreeBooksCheckArchiveFile(
              epubPath, info(QStringLiteral("157a967c7edfa1b9ae7b35bdb3c0d92774e1ecec")), true, &err)
              && err.contains(QStringLiteral("checksum")),
          "SHA-1 mismatch refused");
    err.clear();
    check(!parallelShelfFreeBooksCheckArchiveFile(epubPath, info(QString()), true, &err),
          "missing SHA-1 refused");

    const QByteArray html("<!DOCTYPE html><html><body>Please log in</body></html>");
    const QString htmlPath = writeFile(QStringLiteral("page.epub"), html);
    err.clear();
    check(!parallelShelfFreeBooksCheckArchiveFile(htmlPath, info(sha1Of(html)), true, &err)
              && err.contains(QStringLiteral("EPUB")),
          "web page with matching SHA-1 still refused as EPUB");
    err.clear();
    check(!parallelShelfFreeBooksCheckArchiveFile(htmlPath, info(sha1Of(html)), false, &err)
              && err.contains(QStringLiteral("PDF")),
          "web page refused as PDF");

    const QByteArray pdfBytes("%PDF-1.4\n%scanned pages\n");
    const QString pdfPath = writeFile(QStringLiteral("book.pdf"), pdfBytes);
    check(parallelShelfFreeBooksCheckArchiveFile(pdfPath, info(sha1Of(pdfBytes)), false, &err),
          "PDF with matching SHA-1 kept");

    // Cover pictures
    const QByteArray jpeg = QByteArray("\xFF\xD8\xFF\xE0", 4) + QByteArray(40, 'j');
    check(parallelShelfFreeBooksImageDataUrl(jpeg).startsWith(QStringLiteral("data:image/jpeg;base64,/9j/")),
          "JPEG cover becomes a data URL");
    const QByteArray png = QByteArray("\x89PNG\r\n\x1a\n", 8) + QByteArray(40, 'p');
    check(parallelShelfFreeBooksImageDataUrl(png).startsWith(QStringLiteral("data:image/png;base64,")),
          "PNG cover becomes a data URL");
    check(parallelShelfFreeBooksImageDataUrl(html).isEmpty(), "web page is not a cover");
    check(parallelShelfFreeBooksImageDataUrl(QByteArray("\xFF\xD8\xFF", 3)).isEmpty(), "tiny cover refused");
    check(parallelShelfFreeBooksImageDataUrl(jpeg + QByteArray(400000, 'x')).isEmpty(), "cover over 400000 bytes refused");
}

} // namespace

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    app.setOrganizationName(QStringLiteral("parallel-shelf-tests"));
    app.setApplicationName(QStringLiteral("free-books-test"));

    testCsvParser();
    testGunzip();
    testCacheRoundTripAndSearchRanking();
    testIdAndFilenameAndDoi();
    testOpenAlexParsing();
    testHostAndIpChecks();
    testContentChecks();
    testArchiveHostAndIds();
    testArchiveQuery();
    testArchiveParsing();
    testArchiveFileChecks();

    if (gFailures > 0) {
        std::fprintf(stderr, "FREE_BOOKS_FAIL: %d failures\n", gFailures);
        return 1;
    }
    std::fprintf(stdout, "FREE_BOOKS_OK\n");
    return 0;
}

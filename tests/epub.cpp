#include "epub.h"
#include "file_read.h"
#include "pdf_text.h"

#include <QByteArray>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonObject>
#include <QString>
#include <QTemporaryDir>
#include <QVector>

#include <zlib.h>

#include <cstdio>
#include <cstring>

static int g_failures = 0;

static void check(bool cond, const char *label)
{
    if (!cond) {
        std::fprintf(stderr, "EPUB_TEST_FAIL: %s\n", label);
        ++g_failures;
    }
}

struct TestZipSpec {
    QByteArray name;
    QByteArray data;
    uint16_t method = 8; // 0 = stored, 8 = deflate
    uint16_t cdFlags = 0;
    uint16_t lhFlags = 0;
    bool overrideUncomp = false;
    uint32_t fakeUncomp = 0;
};

static void appendU16(QByteArray &out, uint16_t v)
{
    out.append(char(v & 0xFF));
    out.append(char((v >> 8) & 0xFF));
}

static void appendU32(QByteArray &out, uint32_t v)
{
    out.append(char(v & 0xFF));
    out.append(char((v >> 8) & 0xFF));
    out.append(char((v >> 16) & 0xFF));
    out.append(char((v >> 24) & 0xFF));
}

static QByteArray rawDeflate(const QByteArray &in)
{
    z_stream zs;
    std::memset(&zs, 0, sizeof(zs));
    if (deflateInit2(&zs, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY) != Z_OK)
        return QByteArray();
    zs.next_in = reinterpret_cast<Bytef *>(const_cast<char *>(in.constData()));
    zs.avail_in = static_cast<uInt>(in.size());
    QByteArray out;
    uchar buf[16384];
    int ret = Z_OK;
    while (ret != Z_STREAM_END) {
        zs.next_out = buf;
        zs.avail_out = static_cast<uInt>(sizeof(buf));
        ret = deflate(&zs, Z_FINISH);
        const size_t have = sizeof(buf) - zs.avail_out;
        if (have > 0)
            out.append(reinterpret_cast<const char *>(buf), static_cast<qsizetype>(have));
        if (ret != Z_OK && ret != Z_STREAM_END)
            break;
    }
    deflateEnd(&zs);
    return out;
}

static QByteArray buildTestZip(const QVector<TestZipSpec> &specs)
{
    QByteArray out;
    QByteArray cd;
    for (const TestZipSpec &s : specs) {
        const uint32_t lhOff = static_cast<uint32_t>(out.size());
        const QByteArray payload = (s.method == 8) ? rawDeflate(s.data) : s.data;
        const uint32_t c = s.data.isEmpty()
            ? static_cast<uint32_t>(crc32(0L, Z_NULL, 0))
            : static_cast<uint32_t>(crc32(crc32(0L, Z_NULL, 0),
                                          reinterpret_cast<const Bytef *>(s.data.constData()),
                                          static_cast<uInt>(s.data.size())));
        const uint32_t compSz = static_cast<uint32_t>(payload.size());
        const uint32_t uncompSz = s.overrideUncomp ? s.fakeUncomp
                                                   : static_cast<uint32_t>(s.data.size());

        // Local file header
        appendU32(out, 0x04034b50u);
        appendU16(out, 20);
        appendU16(out, s.lhFlags);
        appendU16(out, s.method);
        appendU16(out, 0);
        appendU16(out, 0);
        appendU32(out, c);
        appendU32(out, compSz);
        appendU32(out, uncompSz);
        appendU16(out, static_cast<uint16_t>(s.name.size()));
        appendU16(out, 0);
        out.append(s.name);
        out.append(payload);

        // Central directory header
        appendU32(cd, 0x02014b50u);
        appendU16(cd, 20);
        appendU16(cd, 20);
        appendU16(cd, s.cdFlags);
        appendU16(cd, s.method);
        appendU16(cd, 0);
        appendU16(cd, 0);
        appendU32(cd, c);
        appendU32(cd, compSz);
        appendU32(cd, uncompSz);
        appendU16(cd, static_cast<uint16_t>(s.name.size()));
        appendU16(cd, 0);
        appendU16(cd, 0);
        appendU16(cd, 0);
        appendU16(cd, 0);
        appendU32(cd, 0);
        appendU32(cd, lhOff);
        cd.append(s.name);
    }

    const uint32_t cdOff = static_cast<uint32_t>(out.size());
    const uint32_t cdSz = static_cast<uint32_t>(cd.size());
    out.append(cd);

    // EOCD
    appendU32(out, 0x06054b50u);
    appendU16(out, 0);
    appendU16(out, 0);
    appendU16(out, static_cast<uint16_t>(specs.size()));
    appendU16(out, static_cast<uint16_t>(specs.size()));
    appendU32(out, cdSz);
    appendU32(out, cdOff);
    appendU16(out, 0);
    return out;
}

static QByteArray minimalPng()
{
    // Valid 1x1 PNG header + bytes (>= 16 bytes)
    static const uchar kPng[] = {
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01
    };
    return QByteArray(reinterpret_cast<const char *>(kPng), sizeof(kPng));
}

static QByteArray minimalJpeg()
{
    static const uchar kJpg[] = {
        0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46,
        0x49, 0x46, 0x00, 0x01, 0x01, 0x00, 0x00, 0x01,
        0x00, 0x01, 0x00, 0x00, 0xFF, 0xD9
    };
    return QByteArray(reinterpret_cast<const char *>(kJpg), sizeof(kJpg));
}

static void testZipLimits()
{
    // 1. Valid stored + deflated ZIP
    {
        QVector<TestZipSpec> specs;
        specs.push_back({ "mimetype", "application/epub+zip", 0, 0, 0, false, 0 });
        specs.push_back({ "hello.txt", "Hello Parallel Shelf EPUB!", 8, 0, 0, false, 0 });
        const QByteArray z = buildTestZip(specs);
        ParallelShelfZipArchive arc;
        QString err;
        check(parallelShelfZipOpen(z, &arc, &err), "valid zip opens");
        QByteArray got;
        check(parallelShelfZipReadEntry(&arc, QStringLiteral("hello.txt"), &got, &err), "valid deflate entry reads");
        check(got == "Hello Parallel Shelf EPUB!", "valid deflate entry matches");
    }

    // 2. Bomb ratio (> 200:1)
    {
        QVector<TestZipSpec> specs;
        specs.push_back({ "bomb.txt", QByteArray(500 * 1024, 'A'), 8, 0, 0, false, 0 });
        const QByteArray z = buildTestZip(specs);
        ParallelShelfZipArchive arc;
        QString err;
        check(!parallelShelfZipOpen(z, &arc, &err), "zip bomb ratio rejected");
        check(!err.isEmpty(), "zip bomb gives plain error");
    }

    // 3. Too many entries (> 2000)
    {
        QVector<TestZipSpec> specs;
        specs.reserve(2001);
        for (int i = 0; i < 2001; ++i) {
            specs.push_back({ QByteArray("f") + QByteArray::number(i) + ".txt", "x", 0, 0, 0, false, 0 });
        }
        const QByteArray z = buildTestZip(specs);
        ParallelShelfZipArchive arc;
        QString err;
        check(!parallelShelfZipOpen(z, &arc, &err), ">2000 entries rejected");
        check(!err.isEmpty(), ">2000 entries gives plain error");
    }

    // 4. Parent traversal ".." and absolute entry names
    {
        QVector<TestZipSpec> dotdot;
        dotdot.push_back({ "OEBPS/../../etc/passwd", "nope", 0, 0, 0, false, 0 });
        ParallelShelfZipArchive arc;
        QString err;
        check(!parallelShelfZipOpen(buildTestZip(dotdot), &arc, &err), ".. entry name rejected");

        QVector<TestZipSpec> absPath;
        absPath.push_back({ "/etc/passwd", "nope", 0, 0, 0, false, 0 });
        check(!parallelShelfZipOpen(buildTestZip(absPath), &arc, &err), "absolute entry name rejected");
    }

    // 5. Encrypted flag (CD and local header)
    {
        QVector<TestZipSpec> encCd;
        encCd.push_back({ "secret.txt", "secret", 0, 0x0001, 0x0001, false, 0 });
        ParallelShelfZipArchive arc;
        QString err;
        check(!parallelShelfZipOpen(buildTestZip(encCd), &arc, &err), "encrypted CD entry rejected");

        QVector<TestZipSpec> encLh;
        encLh.push_back({ "secret.txt", "secret", 0, 0x0000, 0x0001, false, 0 });
        check(parallelShelfZipOpen(buildTestZip(encLh), &arc, &err), "unflagged CD opens");
        QByteArray out;
        check(!parallelShelfZipReadEntry(&arc, QStringLiteral("secret.txt"), &out, &err),
              "encrypted local header rejected on read");
    }

    // 6. Entry size > 16 MB and total > 64 MB
    {
        QVector<TestZipSpec> bigEntry;
        bigEntry.push_back({ "huge.txt", QByteArray(100000, 'x'), 8, 0, 0, true, 17u * 1024u * 1024u });
        ParallelShelfZipArchive arc;
        QString err;
        check(!parallelShelfZipOpen(buildTestZip(bigEntry), &arc, &err), ">16MB entry rejected");
        check(err.contains(QLatin1String("16 MB")), ">16MB error mentions 16 MB");

        // Incompressible payload (~80 KB) so each 14 MB claimed entry stays under 200:1 ratio
        // (14 MB / 80 KB = 183 < 200) and specifically trips the 64 MB total cap.
        QByteArray noisy(80000, '\0');
        uint32_t rng = 0x12345678u;
        for (int k = 0; k < noisy.size(); ++k) {
            rng = rng * 1664525u + 1013904223u;
            noisy[k] = static_cast<char>((rng >> 24) & 0xFF);
        }
        QVector<TestZipSpec> bigTotal;
        for (int i = 0; i < 5; ++i) {
            bigTotal.push_back({ QByteArray("p") + QByteArray::number(i) + ".txt",
                                 noisy, 8, 0, 0, true, 14u * 1024u * 1024u });
        }
        err.clear();
        check(!parallelShelfZipOpen(buildTestZip(bigTotal), &arc, &err), ">64MB total rejected");
        check(err.contains(QLatin1String("64 MB")), ">64MB error mentions 64 MB");
    }
}

static void testXhtmlBlocks()
{
    const QByteArray html =
        "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n"
        "<!DOCTYPE html>\n"
        "<html><head><title>Hidden Head Title</title>"
        "<style>body { color: red; }</style>"
        "<script>var x = '<p>evil</p>'; alert(1);</script></head>"
        "<body>"
        "<h1 id=\"top\">Main &amp; <i>Italic</i> Heading</h1>"
        "<p>5 &lt; 6 &mdash; &ldquo;Hello,&rdquo; said <a href=\"https://evil.example\">Alice</a>&nbsp;to <strong>Bob</strong>.</p>"
        "<p>Malformed <b>bold <i>both</b> still italic</i> end&#x2014;ok.</p>"
        "<blockquote><p>A quoted thought with <img src=\"pic.png\" alt=\"ignored\"/> image stripped.</p></blockquote>"
        "<ul><li>First <em>item</em></li><li>Second item</li></ul>"
        "<hr/>"
        "<h3>Subhead</h3>"
        "</body></html>";

    QHash<QString, int> ids;
    const QVector<ParallelShelfEpubBlock> blocks = parallelShelfParseXhtmlBlocks(html, &ids);
    check(blocks.size() == 8, "xhtml produces 8 blocks");
    if (blocks.size() == 8) {
        check(blocks[0].kind == QLatin1String("h1"), "block 0 is h1");
        check(QString(blocks[0].text).remove(QLatin1Char(0x20)) == QLatin1String("Main&amp;<i>Italic</i>Heading"), "h1 keeps <i> and escapes &");
        check(ids.value(QStringLiteral("top"), -1) == 0, "id='top' maps to block 0");

        check(blocks[1].kind == QLatin1String("p"), "block 1 is p");
        check(blocks[1].text.contains(QStringLiteral("5 &lt; 6")), "entities decoded and < escaped");
        check(blocks[1].text.contains(QChar(0x2014)), "&mdash; decoded");
        check(blocks[1].text.contains(QChar(0x201C)) && blocks[1].text.contains(QChar(0x201D)), "&ldquo;/&rdquo; decoded");
        check(blocks[1].text.contains(QStringLiteral("said Alice to <b>Bob</b>.")), "link stripped to plain text, strong -> b");
        check(!blocks[1].text.contains(QLatin1String("href")), "href stripped");

        check(blocks[2].kind == QLatin1String("p"), "block 2 is p");
        check(QString(blocks[2].text).remove(QLatin1Char(0x20)).contains(QStringLiteral("<b>bold<i>both</i></b><i>stillitalic</i>")),
              "overlapping b/i normalized to valid nesting");
        check(blocks[2].text.contains(QStringLiteral("end") + QChar(0x2014) + QStringLiteral("ok.")),
              "hex numeric entity decoded");

        check(blocks[3].kind == QLatin1String("quote"), "blockquote p becomes quote");
        check(!blocks[3].text.contains(QLatin1String("pic.png")), "img stripped");

        check(blocks[4].kind == QLatin1String("li") && blocks[4].text == QLatin1String("First <i>item</i>"),
              "first li keeps em -> i");
        check(blocks[5].kind == QLatin1String("li") && blocks[5].text == QLatin1String("Second item"),
              "second li plain");
        check(blocks[6].kind == QLatin1String("hr") && blocks[6].text.isEmpty(), "hr block");
        check(blocks[7].kind == QLatin1String("h3") && blocks[7].text == QLatin1String("Subhead"), "h3 block");
    }
    for (const ParallelShelfEpubBlock &b : blocks) {
        check(!b.text.contains(QLatin1String("Hidden Head Title")), "head title stripped");
        check(!b.text.contains(QLatin1String("alert")), "script stripped");
        check(!b.text.contains(QLatin1String("color: red")), "style stripped");
    }
}

static void testSyntheticEpub2And3()
{
    // EPUB2: NCX + <meta name="cover"> + PNG cover
    {
        QVector<TestZipSpec> files;
        files.push_back({ "mimetype", "application/epub+zip", 0, 0, 0, false, 0 });
        files.push_back({ "META-INF/container.xml",
            "<?xml version=\"1.0\"?><container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">"
            "<rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles>"
            "</container>", 8, 0, 0, false, 0 });
        files.push_back({ "OEBPS/content.opf",
            "<?xml version=\"1.0\"?><package version=\"2.0\" xmlns=\"http://www.idpf.org/2007/opf\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\">"
            "<metadata><dc:title>Test EPUB2</dc:title><dc:creator>Ada Lovelace</dc:creator>"
            "<meta name=\"cover\" content=\"cover-img\"/></metadata>"
            "<manifest>"
            "<item id=\"ncx\" href=\"toc.ncx\" media-type=\"application/x-dtbncx+xml\"/>"
            "<item id=\"cover-img\" href=\"cover.png\" media-type=\"image/png\"/>"
            "<item id=\"c1\" href=\"ch1.xhtml\" media-type=\"application/xhtml+xml\"/>"
            "<item id=\"c2\" href=\"ch2.xhtml\" media-type=\"application/xhtml+xml\"/>"
            "</manifest>"
            "<spine toc=\"ncx\"><itemref idref=\"c1\"/><itemref idref=\"c2\"/></spine>"
            "</package>", 8, 0, 0, false, 0 });
        files.push_back({ "OEBPS/toc.ncx",
            "<?xml version=\"1.0\"?><ncx><navMap>"
            "<navPoint id=\"n1\"><navLabel><text>First Act</text></navLabel><content src=\"ch1.xhtml\"/></navPoint>"
            "<navPoint id=\"n2\"><navLabel><text>Second Act</text></navLabel><content src=\"ch2.xhtml\"/></navPoint>"
            "</navMap></ncx>", 8, 0, 0, false, 0 });
        files.push_back({ "OEBPS/cover.png", minimalPng(), 0, 0, 0, false, 0 });
        files.push_back({ "OEBPS/ch1.xhtml", "<html><body><h2>One</h2><p>Alpha paragraph.</p></body></html>", 8, 0, 0, false, 0 });
        files.push_back({ "OEBPS/ch2.xhtml", "<html><body><h2>Two</h2><p>Beta paragraph.</p></body></html>", 8, 0, 0, false, 0 });

        ParallelShelfEpubBook book;
        QString err;
        check(parallelShelfParseEpubBytes(buildTestZip(files), &book, &err), "EPUB2 parses");
        check(book.title == QLatin1String("Test EPUB2"), "EPUB2 title");
        check(book.author == QLatin1String("Ada Lovelace"), "EPUB2 author");
        check(book.coverDataUrl.startsWith(QLatin1String("data:image/png;base64,")), "EPUB2 PNG cover");
        check(book.chapters.size() == 2, "EPUB2 has 2 chapters");
        if (book.chapters.size() == 2) {
            check(book.chapters[0].title == QLatin1String("First Act"), "EPUB2 NCX ch1 title");
            check(book.chapters[1].title == QLatin1String("Second Act"), "EPUB2 NCX ch2 title");
        }
    }

    // EPUB3: nav + properties="cover-image" JPEG + fragment splitting
    {
        QVector<TestZipSpec> files;
        files.push_back({ "mimetype", "application/epub+zip", 0, 0, 0, false, 0 });
        files.push_back({ "META-INF/container.xml",
            "<?xml version=\"1.0\"?><container version=\"1.0\">"
            "<rootfiles><rootfile full-path=\"EPUB/package.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles>"
            "</container>", 8, 0, 0, false, 0 });
        files.push_back({ "EPUB/package.opf",
            "<?xml version=\"1.0\"?><package version=\"3.0\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\">"
            "<metadata><dc:title>Test EPUB3</dc:title><dc:creator>Grace Hopper</dc:creator></metadata>"
            "<manifest>"
            "<item id=\"nav\" href=\"nav.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/>"
            "<item id=\"cov\" href=\"img/cover.jpg\" media-type=\"image/jpeg\" properties=\"cover-image\"/>"
            "<item id=\"body\" href=\"text/book.xhtml\" media-type=\"application/xhtml+xml\"/>"
            "</manifest>"
            "<spine><itemref idref=\"body\"/></spine>"
            "</package>", 8, 0, 0, false, 0 });
        files.push_back({ "EPUB/nav.xhtml",
            "<html><body><nav epub:type=\"toc\"><ol>"
            "<li><a href=\"text/book.xhtml#sec1\">Part One</a></li>"
            "<li><a href=\"text/book.xhtml#sec2\">Part Two</a></li>"
            "</ol></nav></body></html>", 8, 0, 0, false, 0 });
        files.push_back({ "EPUB/img/cover.jpg", minimalJpeg(), 0, 0, 0, false, 0 });
        files.push_back({ "EPUB/text/book.xhtml",
            "<html><body>"
            "<section id=\"sec1\"><h1>Part One</h1><p>First section body.</p></section>"
            "<section id=\"sec2\"><h1>Part Two</h1><p>Second section body.</p></section>"
            "</body></html>", 8, 0, 0, false, 0 });

        ParallelShelfEpubBook book;
        QString err;
        check(parallelShelfParseEpubBytes(buildTestZip(files), &book, &err), "EPUB3 parses");
        check(book.title == QLatin1String("Test EPUB3"), "EPUB3 title");
        check(book.author == QLatin1String("Grace Hopper"), "EPUB3 author");
        check(book.coverDataUrl.startsWith(QLatin1String("data:image/jpeg;base64,")), "EPUB3 JPEG cover");
        check(book.chapters.size() == 2, "EPUB3 nav fragments split into 2 chapters");
        if (book.chapters.size() == 2) {
            check(book.chapters[0].title == QLatin1String("Part One"), "EPUB3 nav ch1 title");
            check(book.chapters[1].title == QLatin1String("Part Two"), "EPUB3 nav ch2 title");
        }
    }
}

static void writeTestFile(const QString &path, const QByteArray &data)
{
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile f(path);
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        f.write(data);
        f.close();
    }
}

static void makeTestEpubFolder(const QString &dir)
{
    writeTestFile(dir + "/mimetype", "application/epub+zip");
    writeTestFile(dir + "/META-INF/container.xml",
        "<?xml version=\"1.0\"?><container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">"
        "<rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles>"
        "</container>");
    writeTestFile(dir + "/OEBPS/content.opf",
        "<?xml version=\"1.0\"?><package version=\"2.0\" xmlns=\"http://www.idpf.org/2007/opf\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\">"
        "<metadata><dc:title>Folder Book</dc:title><dc:creator>Apple Books</dc:creator></metadata>"
        "<manifest><item id=\"ncx\" href=\"toc.ncx\" media-type=\"application/x-dtbncx+xml\"/>"
        "<item id=\"c1\" href=\"ch1.xhtml\" media-type=\"application/xhtml+xml\"/>"
        "<item id=\"c2\" href=\"ch2.xhtml\" media-type=\"application/xhtml+xml\"/></manifest>"
        "<spine toc=\"ncx\"><itemref idref=\"c1\"/><itemref idref=\"c2\"/></spine></package>");
    writeTestFile(dir + "/OEBPS/toc.ncx",
        "<?xml version=\"1.0\"?><ncx><navMap>"
        "<navPoint id=\"n1\"><navLabel><text>One</text></navLabel><content src=\"ch1.xhtml\"/></navPoint>"
        "<navPoint id=\"n2\"><navLabel><text>Two</text></navLabel><content src=\"ch2.xhtml\"/></navPoint>"
        "</navMap></ncx>");
    writeTestFile(dir + "/OEBPS/ch1.xhtml", "<html><body><h2>One</h2><p>First folder paragraph.</p></body></html>");
    writeTestFile(dir + "/OEBPS/ch2.xhtml", "<html><body><h2>Two</h2><p>Second folder paragraph.</p></body></html>");
    writeTestFile(dir + "/iTunesMetadata.plist", "<plist>purchase details</plist>");
    writeTestFile(dir + "/.DS_Store", "junk");
}

// Apple Books keeps EPUBs as folders in its iCloud folder under ~/Library.
static void testEpubFolderShare()
{
    const QString home = QString::fromLocal8Bit(qgetenv("HOME"));
    const QString mobile = home + "/Library/Mobile Documents";
    const QString book = mobile + "/iCloud~com~apple~iBooks/Documents/Folder Book.epub";
    makeTestEpubFolder(book);

    check(!parallelShelfAllowDiskRead(book), "EPUB folder is not a plain file read");
    check(parallelShelfAllowEpubFolderRead(book), "Apple Books EPUB folder may be read");
    check(parallelShelfAllowEpubFolderRead(book + "/"), "EPUB folder path with trailing slash");

    const QString staged = parallelShelfStageShare(book + "/");
    check(!staged.isEmpty() && staged.endsWith(QLatin1String(".epub")), "EPUB folder stages to a .epub file");
    QFile f(staged);
    QByteArray bytes;
    if (f.open(QIODevice::ReadOnly)) {
        bytes = f.readAll();
        f.close();
    }
    check(bytes.startsWith("PK\x03\x04") && bytes.mid(30, 8) == QByteArray("mimetype")
          && bytes.mid(38, 20) == QByteArray("application/epub+zip"), "packed EPUB starts with stored mimetype");
    check(!bytes.contains("iTunesMetadata") && !bytes.contains(".DS_Store") && !bytes.contains("purchase details"),
          "packed EPUB leaves out Apple metadata and dot files");
    ParallelShelfEpubBook parsed;
    QString err;
    check(parallelShelfParseEpubBytes(bytes, &parsed, &err), "packed EPUB folder parses");
    check(parsed.title == QLatin1String("Folder Book"), "packed EPUB title");
    check(parsed.chapters.size() == 2, "packed EPUB has 2 chapters");

    // Not a real EPUB folder: no mimetype.
    const QString fake = mobile + "/iCloud~com~apple~iBooks/Documents/Fake.epub";
    writeTestFile(fake + "/META-INF/container.xml", "<container/>");
    check(!parallelShelfAllowEpubFolderRead(fake), "folder without mimetype is refused");
    check(parallelShelfStageShare(fake).isEmpty(), "folder without mimetype does not stage");

    // Other ~/Library places stay closed.
    const QString prefs = home + "/Library/Preferences/Hidden.epub";
    makeTestEpubFolder(prefs);
    check(!parallelShelfAllowEpubFolderRead(prefs), "EPUB folder in ~/Library/Preferences is refused");
    writeTestFile(mobile + "/com~apple~CloudDocs/Papers/a.pdf", "%PDF-1.4\n");
    check(parallelShelfAllowDiskRead(mobile + "/com~apple~CloudDocs/Papers/a.pdf"), "iCloud Drive PDF may be read");
    writeTestFile(mobile + "/com~apple~Other/a.pdf", "%PDF-1.4\n");
    check(!parallelShelfAllowDiskRead(mobile + "/com~apple~Other/a.pdf"), "other app's iCloud folder is refused");
    writeTestFile(mobile + "/iCloud~com~apple~iBooks/a.pdf", "%PDF-1.4\n");
    check(!parallelShelfAllowDiskRead(mobile + "/iCloud~com~apple~iBooks/a.pdf"), "Apple Books folder outside Documents is refused");
    writeTestFile(home + "/Library/Application Support/x.pdf", "%PDF-1.4\n");
    check(!parallelShelfAllowDiskRead(home + "/Library/Application Support/x.pdf"), "~/Library/Application Support is refused");
}

static void testPdfTextPostProcessing()
{
    const QString raw =
        QStringLiteral("Farewell to Westphalia   1\n\n"
                       "CHAPTER ONE\n\n"
                       "This is the first para-\n"
                       "graph with a hyphenated word\n"
                       "and wrapped lines.\n\n"
                       "Second paragraph on page one.\n\n"
                       "1\n"
                       "\f"
                       "Farewell to Westphalia   2\n\n"
                       "Third paragraph starts on page two and con-\n"
                       "tinues nicely with <escaped> & safe text.\n\n"
                       "- 2 -\n"
                       "\f"
                       "Farewell to Westphalia   3\n\n"
                       "Fourth paragraph on page three.\n\n"
                       "Page 3 of 4\n"
                       "\f"
                       "Farewell to Westphalia   4\n\n"
                       "Fifth paragraph on page four.\n\n"
                       "4\n\f");

    const ParallelShelfPdfTextResult res = parallelShelfProcessPdfText(raw);
    check(res.pageBlocks.size() == 4, "pdftotext splits 4 pages (trailing empty dropped)");
    check(res.blocks.size() == 6, "pdftotext produces 1 heading + 5 paragraphs");
    if (res.blocks.size() == 6) {
        check(res.blocks[0].kind == QLatin1String("h2")
              && res.blocks[0].text == QLatin1String("CHAPTER ONE"), "heading preserved");
        check(res.blocks[1].text == QLatin1String("This is the first paragraph with a hyphenated word and wrapped lines."),
              "hyphenation undone and wrapped lines joined");
        check(res.blocks[2].text == QLatin1String("Second paragraph on page one."),
              "blank-line paragraph break preserved");
        check(res.blocks[3].text == QLatin1String("Third paragraph starts on page two and continues nicely with &lt;escaped&gt; &amp; safe text."),
              "page 2 hyphenation undone and HTML escaped");
        check(res.blocks[4].text == QLatin1String("Fourth paragraph on page three."),
              "page 3 text kept");
        check(res.blocks[5].text == QLatin1String("Fifth paragraph on page four."),
              "page 4 text kept");
    }
    for (const ParallelShelfEpubBlock &b : res.blocks) {
        check(!b.text.contains(QLatin1String("Farewell to Westphalia")), "repeated running header dropped");
        check(b.text != QLatin1String("1") && b.text != QLatin1String("- 2 -")
              && b.text != QLatin1String("Page 3 of 4") && b.text != QLatin1String("4"),
              "lone page numbers dropped");
    }
    if (res.pageBlocks.size() == 4) {
        check(res.pageBlocks[0] == 0, "page 0 maps to block 0");
        check(res.pageBlocks[1] == 3, "page 1 maps to block 3");
        check(res.pageBlocks[2] == 4, "page 2 maps to block 4");
        check(res.pageBlocks[3] == 5, "page 3 maps to block 5");
    }
}

static void testRealPrideAndPrejudice(const QString &epubPath)
{
    QFile in(epubPath);
    if (!in.open(QIODevice::ReadOnly)) {
        std::fprintf(stderr, "EPUB_TEST_FAIL: cannot open fixture %s\n", qPrintable(epubPath));
        ++g_failures;
        return;
    }
    const QByteArray bytes = in.readAll();
    in.close();
    check(bytes.size() > 100000, "real EPUB fixture is non-empty");

    // Store in core hold so we exercise CID lookup + path guard + caching.
    const QString cid = QStringLiteral("zDvPridePrejudice-%1").arg(QCoreApplication::applicationPid());
    const QString hold = parallelShelfHoldFile(cid);
    check(!hold.isEmpty(), "holdFile allocated for EPUB");
    QFile out(hold);
    check(out.open(QIODevice::WriteOnly | QIODevice::Truncate) && out.write(bytes) == bytes.size(),
          "wrote EPUB into core hold");
    out.close();
    check(parallelShelfWriteHold(cid, hold), "writeHold succeeded for EPUB");

    QString err;
    const QJsonObject info = parallelShelfEpubInfo(cid, &err);
    check(!info.isEmpty(), "epubInfo succeeded on Pride and Prejudice");
    if (!info.isEmpty()) {
        const QString title = info.value(QStringLiteral("title")).toString();
        const QString author = info.value(QStringLiteral("author")).toString();
        const QJsonArray chapters = info.value(QStringLiteral("chapters")).toArray();
        const QString cover = info.value(QStringLiteral("coverDataUrl")).toString();

        std::printf("REAL_EPUB title=\"%s\" author=\"%s\" chapters=%d coverLen=%d\n",
                    qPrintable(title), qPrintable(author), int(chapters.size()), int(cover.size()));

        check(title == QLatin1String("Pride and Prejudice"), "real EPUB title is Pride and Prejudice");
        check(author == QLatin1String("Jane Austen"), "real EPUB author is Jane Austen");
        check(chapters.size() > 60, "real EPUB chapter count > 60");
        check(cover.startsWith(QLatin1String("data:image/jpeg;base64,"))
              || cover.startsWith(QLatin1String("data:image/png;base64,")),
              "real EPUB cover data URL present");

        // Locate Chapter 1 / Chapter I and verify opening sentence.
        bool foundOpening = false;
        int foundAt = -1;
        for (int idx = 0; idx < qMin(int(chapters.size()), 12); ++idx) {
            const QJsonObject ch = parallelShelfEpubChapter(cid, idx, &err);
            const QJsonArray blocks = ch.value(QStringLiteral("blocks")).toArray();
            for (int b = 0; b < qMin(int(blocks.size()), 6); ++b) {
                const QJsonObject bo = blocks.at(b).toObject();
                if (bo.value(QStringLiteral("kind")).toString() == QLatin1String("p")) {
                    const QString txt = bo.value(QStringLiteral("text")).toString();
                    if (txt.startsWith(QLatin1String("It is a truth universally acknowledged"), Qt::CaseInsensitive)) {
                        foundOpening = true;
                        foundAt = idx;
                        break;
                    }
                }
            }
            if (foundOpening)
                break;
        }
        check(foundOpening, "first chapter text starts with 'It is a truth universally acknowledged'");
        std::printf("REAL_EPUB opening_chapter_index=%d\n", foundAt);

        // Out-of-range chapter returns empty + error
        QString oobErr;
        check(parallelShelfEpubChapter(cid, -1, &oobErr).isEmpty(), "negative chapter index rejected");
        check(parallelShelfEpubChapter(cid, int(chapters.size()) + 5, &oobErr).isEmpty(),
              "out-of-range chapter index rejected");
    }

    QFile::remove(hold);
    QFile::remove(hold + QStringLiteral(".cid"));
}

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    app.setOrganizationName(QStringLiteral("parallel-shelf-tests"));
    app.setApplicationName(QStringLiteral("parallel-shelf-tests"));

    QTemporaryDir tmpHome;
    if (!tmpHome.isValid()) {
        std::fprintf(stderr, "EPUB_TEST_FAIL: could not create temporary HOME\n");
        return 1;
    }
    qputenv("HOME", tmpHome.path().toLocal8Bit());
    qunsetenv("XDG_CACHE_HOME");
    qunsetenv("XDG_DATA_HOME");

    testZipLimits();
    testXhtmlBlocks();
    testSyntheticEpub2And3();
    testEpubFolderShare();
    testPdfTextPostProcessing();
    if (argc > 1)
        testRealPrideAndPrejudice(QString::fromLocal8Bit(argv[1]));

    if (g_failures > 0) {
        std::fprintf(stderr, "EPUB_TEST_FAIL failures=%d\n", g_failures);
        return 1;
    }
    std::printf("EPUB_TEST_OK\n");
    return 0;
}

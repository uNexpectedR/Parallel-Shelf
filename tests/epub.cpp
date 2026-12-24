#include "epub.h"
#include "file_meta.h"
#include "file_read.h"
#include "pdf_text.h"

#include <QByteArray>
#include <QCoreApplication>
#include <QDir>
#include <QElapsedTimer>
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
#include <csignal>
#include <unistd.h>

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

// A stray '/' or '>' inside a start tag's attributes must not stall the
// attribute scanner (it used to spin forever on `<p id="a"/ class="b">`, so a
// shared EPUB could hang the core on open).
static void testAttrParserTerminates()
{
    alarm(10); // a regression hangs; fail the run instead of CI timing out
    const QHash<QString, QString> a = parallelShelfParseTagAttrs(QStringLiteral(" id=\"a\"/ class=\"b\""));
    check(a.value(QStringLiteral("id")) == QLatin1String("a"), "attrs: id before stray '/'");
    check(a.value(QStringLiteral("class")) == QLatin1String("b"), "attrs: class after stray '/'");
    const QHash<QString, QString> b = parallelShelfParseTagAttrs(QStringLiteral(" x>y id=\"c\""));
    check(b.value(QStringLiteral("id")) == QLatin1String("c"), "attrs: id after stray '>'");
    const QByteArray html = "<html><body><p id=\"a\"/ class=\"b\">Hello</p></body></html>";
    QHash<QString, int> ids;
    const QVector<ParallelShelfEpubBlock> blocks = parallelShelfParseXhtmlBlocks(html, &ids);
    check(blocks.size() == 1 && blocks[0].text == QLatin1String("Hello"), "xhtml with stray '/' in a tag still parses");
    alarm(0);
}

// A long run of '&' with no ';' used to make the entity decoder quadratic
// (400 KiB took ~30 s; a 16 MB chapter, hours), hanging the core on Open.
static void testEntityDecoderLinear()
{
    alarm(20);
    QElapsedTimer t;
    t.start();
    const QByteArray html = "<html><body><p>" + QByteArray(2 * 1024 * 1024, '&') + "</p></body></html>";
    QHash<QString, int> ids;
    const QVector<ParallelShelfEpubBlock> blocks = parallelShelfParseXhtmlBlocks(html, &ids);
    qsizetype letters = 0;
    for (const ParallelShelfEpubBlock &block : blocks)
        letters += block.text.size();
    check(letters == 5 * 2 * 1024 * 1024, "2 MB of '&' is all there");
    check(t.elapsed() < 5000, "2 MB of '&' parses in under 5 s");
    check(parallelShelfDecodeHtmlEntities(QStringLiteral("a &amp; b &mdash;c &bogus; &&lt;")) == QStringLiteral("a & b ") + QChar(0x2014) + QStringLiteral("c &bogus; &<"),
          "entities still decode next to stray '&'");
    alarm(0);
}

// An EPUB of one chapter, with these pieces in place of the usual ones.
static QByteArray smallEpub(const QByteArray &metadata, const QByteArray &manifest, const QByteArray &spine,
                            const QByteArray &ncx, const QByteArray &chapter)
{
    return buildTestZip({
        { "META-INF/container.xml", "<container><rootfiles><rootfile full-path=\"c.opf\"/></rootfiles></container>",
          0, 0, 0, false, 0 },
        { "c.opf", "<package><metadata>" + metadata + "</metadata><manifest>"
              "<item id=\"n\" href=\"n.ncx\" media-type=\"application/x-dtbncx+xml\"/>"
              "<item id=\"c\" href=\"c.xhtml\" media-type=\"application/xhtml+xml\"/>" + manifest
              + "</manifest><spine toc=\"n\"><itemref idref=\"c\"/>" + spine + "</spine></package>",
          0, 0, 0, false, 0 },
        { "n.ncx", "<ncx><navMap>" + ncx + "</navMap></ncx>", 0, 0, 0, false, 0 },
        { "c.xhtml", "<html><body>" + chapter + "</body></html>", 0, 0, 0, false, 0 },
    });
}

// Books come from strangers: a small file must not crash the core or hold it up.
static void testBooksMadeToHarm()
{
    alarm(60);
    const QByteArray text = "<p>Hello</p>";
    ParallelShelfEpubBook book;
    QString err;
    QElapsedTimer t;
    t.start();

    // Tags inside tags, 200,000 deep: reading them one inside the other ran out of stack.
    const QByteArray deep = QByteArray("<b>").repeated(200000) + "Deep" + QByteArray("</b>").repeated(200000);
    check(parallelShelfParseEpubBytes(smallEpub("<title>" + deep + "</title><creator>" + deep + "</creator>", "", "",
              "<navPoint><navLabel><text>" + deep + "</text></navLabel><content src=\"c.xhtml\"/></navPoint>", text),
              &book, &err) && book.title == QLatin1String("Deep") && book.author == QLatin1String("Deep")
              && book.chapters.size() == 1 && book.chapters[0].title == QLatin1String("Deep"),
          "a deeply nested title, author and contents line are read");
    QString title;
    QString author;
    parallelShelfEpubExtractOpfMeta("<package><metadata><title>" + deep + "</title><creator>" + deep
                                        + "</creator></metadata></package>", &title, &author);
    check(title == QLatin1String("Deep") && author == QLatin1String("Deep"), "the Add form reads them too");

    // One chapter listed 20,000 times, with 20,000 lines in the contents.
    QByteArray lines;
    for (int i = 0; i < 20000; ++i)
        lines += "<navPoint><navLabel><text>L</text></navLabel><content src=\"c.xhtml#x\"/></navPoint>";
    check(parallelShelfParseEpubBytes(smallEpub("<title>T</title>", "",
              QByteArray("<itemref idref=\"c\"/>").repeated(20000), lines, text), &book, &err)
              && book.chapters.size() == 1, "a chapter listed many times is read once");

    // Very long names, and very many of them.
    QByteArray people;
    for (int i = 0; i < 20000; ++i)
        people += "<creator>A" + QByteArray::number(i) + "</creator>";
    check(parallelShelfParseEpubBytes(smallEpub("<title>" + QByteArray(200000, 'x') + "</title>" + people, "", "",
              "", text), &book, &err) && book.title.size() == kParallelShelfEpubMaxTitleChars
              && book.author.count(QLatin1Char('A')) <= kParallelShelfEpubMaxAuthors,
          "a long title is cut, and so is a long list of authors");
    QByteArray attributes;
    for (int i = 0; i < 60000; ++i)
        attributes += " a" + QByteArray::number(i) + "=\"\"";
    parallelShelfParseEpubBytes(smallEpub("<title" + attributes + ">T</title>", "", "", "", text), &book, &err);
    check(!parallelShelfParseEpubBytes(buildTestZip({ { QByteArray(5000, 'd') + "/c.opf", "x", 8, 0, 0, false, 0 } }),
              &book, &err), "a file name of 5,000 letters is refused");

    // A paragraph for every four letters.
    check(!parallelShelfParseEpubBytes(smallEpub("<title>T</title>", "", "", "",
              QByteArray("<hr>x").repeated(300000)), &book, &err) && err.contains(QLatin1String("paragraphs")),
          "a book of endless paragraphs is refused");
    check(t.elapsed() < 20000, "books made to harm are done with quickly");
    std::printf("EPUB_HARM_OK ms=%lld\n", static_cast<long long>(t.elapsed()));

    // One endless paragraph is shown as several, with nothing lost and its bold text still bold.
    const QByteArray words = QByteArray("word ").repeated(20000);
    const QVector<ParallelShelfEpubBlock> parts =
        parallelShelfParseXhtmlBlocks("<html><body><blockquote><p><b>" + words + "</b></p></blockquote></body></html>");
    QString joined;
    bool alike = parts.size() > 3;
    for (const ParallelShelfEpubBlock &part : parts) {
        alike = alike && part.kind == QLatin1String("quote") && part.text.size() < kParallelShelfEpubMaxBlockChars + 3000
            && part.text.startsWith(QLatin1String("<b>")) && part.text.endsWith(QLatin1String("</b>"));
        joined += part.text.mid(3, part.text.size() - 7) + QLatin1Char(' ');
    }
    check(alike && joined == QString::fromLatin1(words), "a very long paragraph is cut into equal ones");
    alarm(0);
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

static void appendU32BE(QByteArray &out, uint32_t v)
{
    out.append(char((v >> 24) & 0xFF));
    out.append(char((v >> 16) & 0xFF));
    out.append(char((v >> 8) & 0xFF));
    out.append(char(v & 0xFF));
}

static void appendSynchsafe32(QByteArray &out, uint32_t v)
{
    out.append(char((v >> 21) & 0x7F));
    out.append(char((v >> 14) & 0x7F));
    out.append(char((v >> 7) & 0x7F));
    out.append(char(v & 0x7F));
}

static QByteArray makeId3v23Frame(const char id[4], const QByteArray &payload)
{
    QByteArray out;
    out.append(id, 4);
    appendU32BE(out, static_cast<uint32_t>(payload.size()));
    out.append('\0');
    out.append('\0');
    out.append(payload);
    return out;
}

static QByteArray makeId3v23Mp3(const QByteArray &frames)
{
    QByteArray out("ID3");
    out.append(char(3)); // v2.3
    out.append(char(0));
    out.append(char(0));
    appendSynchsafe32(out, static_cast<uint32_t>(frames.size()));
    out.append(frames);
    out.append("\xFF\xFB\x90\x00", 4);
    return out;
}

static QByteArray makeMp4Box(const char type[4], const QByteArray &payload)
{
    QByteArray out;
    appendU32BE(out, static_cast<uint32_t>(8 + payload.size()));
    out.append(type, 4);
    out.append(payload);
    return out;
}

static QByteArray makeM4aWithMeta(const QByteArray &titleUtf8, const QByteArray &artistUtf8)
{
    auto makeDataAtom = [](const QByteArray &utf8) {
        QByteArray d;
        appendU32BE(d, 1u); // UTF-8
        appendU32BE(d, 0u); // locale
        d.append(utf8);
        return makeMp4Box("data", d);
    };
    const char kNam[4] = { char(0xA9), 'n', 'a', 'm' };
    const char kArt[4] = { char(0xA9), 'A', 'R', 'T' };
    QByteArray ilstPayload;
    if (!titleUtf8.isEmpty())
        ilstPayload += makeMp4Box(kNam, makeDataAtom(titleUtf8));
    if (!artistUtf8.isEmpty())
        ilstPayload += makeMp4Box(kArt, makeDataAtom(artistUtf8));
    QByteArray metaPayload(4, '\0'); // FullBox version + flags
    metaPayload += makeMp4Box("ilst", ilstPayload);
    const QByteArray udta = makeMp4Box("udta", makeMp4Box("meta", metaPayload));
    const QByteArray moov = makeMp4Box("moov", udta);
    const QByteArray ftyp = makeMp4Box("ftyp", QByteArray("M4A \0\0\0\0M4A ", 12));
    return ftyp + moov;
}

static QByteArray makeOggVorbisWithMeta(const QByteArray &titleUtf8, const QByteArray &artistUtf8)
{
    QByteArray pkt;
    pkt.append("\x03vorbis", 7);
    const QByteArray vendor("test");
    appendU32(pkt, static_cast<uint32_t>(vendor.size()));
    pkt.append(vendor);
    QVector<QByteArray> comments;
    if (!titleUtf8.isEmpty())
        comments.push_back(QByteArray("TITLE=") + titleUtf8);
    if (!artistUtf8.isEmpty())
        comments.push_back(QByteArray("ARTIST=") + artistUtf8);
    appendU32(pkt, static_cast<uint32_t>(comments.size()));
    for (const QByteArray &c : comments) {
        appendU32(pkt, static_cast<uint32_t>(c.size()));
        pkt.append(c);
    }
    QByteArray page("OggS");
    page.append(char(0)); // version
    page.append(char(0)); // header type
    page.append(QByteArray(8, '\0')); // granule
    appendU32(page, 1u); // serial
    appendU32(page, 1u); // seq
    appendU32(page, 0u); // crc
    page.append(char(1)); // segment count
    page.append(char(pkt.size() & 0xFF));
    page.append(pkt);
    return page;
}

static bool writeBinaryFile(const QString &path, const QByteArray &bytes)
{
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return false;
    const bool ok = f.write(bytes) == bytes.size();
    f.close();
    return ok;
}

static void testFileMeta()
{
    const QString home = QDir::homePath();
    const QString docs = home + QStringLiteral("/Documents/meta-tests");
    QDir().mkpath(docs);

    // 1. Synthetic EPUB file (dc:title + first dc:creator).
    const QByteArray containerXml(
        "<?xml version=\"1.0\"?>\n"
        "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">\n"
        "  <rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles>\n"
        "</container>\n");
    const QByteArray opfXml(
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\">\n"
        "  <metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">\n"
        "    <dc:title>The Dispossessed</dc:title>\n"
        "    <dc:creator>Ursula K. Le Guin</dc:creator>\n"
        "    <dc:creator>Second Creator Ignored</dc:creator>\n"
        "  </metadata>\n"
        "  <manifest><item id=\"c1\" href=\"ch1.xhtml\" media-type=\"application/xhtml+xml\"/></manifest>\n"
        "  <spine><itemref idref=\"c1\"/></spine>\n"
        "</package>\n");
    const QByteArray epubBytes = buildTestZip({
        { "mimetype", "application/epub+zip", 0 },
        { "META-INF/container.xml", containerXml, 8 },
        { "OEBPS/content.opf", opfXml, 8 },
        { "OEBPS/ch1.xhtml", "<html><body><p>Hello</p></body></html>", 8 }
    });
    const QString epubPath = docs + QStringLiteral("/the-dispossessed.epub");
    check(writeBinaryFile(epubPath, epubBytes), "wrote synthetic EPUB for fileMeta");
    const QString linkPath = docs + QStringLiteral("/link.epub");
    QFile::remove(linkPath);
    check(QFile::link(epubPath, linkPath), "made a link to the EPUB");
    check(parallelShelfFileMetaJson(linkPath).value(QStringLiteral("link")).toBool(false), "a link is named as one");
    check(!parallelShelfFileMetaJson(epubPath).value(QStringLiteral("link")).toBool(true), "a file is not a link");

    ParallelShelfFileMeta meta;
    QString err;
    check(parallelShelfFileMeta(epubPath, &meta, &err), "fileMeta succeeds on EPUB file");
    check(meta.title == QLatin1String("The Dispossessed"), "EPUB file title extracted");
    check(meta.author == QLatin1String("Ursula K. Le Guin"), "EPUB file first creator extracted");
    check(meta.source == QLatin1String("epub"), "EPUB file source is epub");

    // 2. Synthetic EPUB folder (Apple Books layout, with trailing slash).
    const QString epubDir = docs + QStringLiteral("/AppleBooksFolder.epub");
    check(writeBinaryFile(epubDir + QStringLiteral("/mimetype"), "application/epub+zip"),
          "wrote EPUB folder mimetype");
    check(writeBinaryFile(epubDir + QStringLiteral("/META-INF/container.xml"), containerXml),
          "wrote EPUB folder container.xml");
    check(writeBinaryFile(epubDir + QStringLiteral("/OEBPS/content.opf"),
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\">\n"
        "  <metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">\n"
        "    <dc:title>Folder Book</dc:title>\n"
        "    <dc:creator>Folder Author</dc:creator>\n"
        "  </metadata>\n"
        "</package>\n"), "wrote EPUB folder OPF");

    check(parallelShelfFileMeta(epubDir + QStringLiteral("/"), &meta, &err),
          "fileMeta succeeds on EPUB folder with trailing slash");
    check(meta.title == QLatin1String("Folder Book"), "EPUB folder title extracted");
    check(meta.author == QLatin1String("Folder Author"), "EPUB folder author extracted");
    check(meta.source == QLatin1String("epub"), "EPUB folder source is epub");

    // 3. Synthetic ID3v2.3 MP3 (encoding 0 Latin-1, encoding 1 UTF-16LE w/ BOM, encoding 3 UTF-8).
    {
        QByteArray pTitle;
        pTitle.append(char(3)); // UTF-8
        pTitle.append("Dune Audiobook");
        QByteArray pAuthor;
        pAuthor.append(char(0)); // Latin-1
        pAuthor.append("Frank Herbert");
        const QByteArray mp3 = makeId3v23Mp3(
            makeId3v23Frame("TIT2", pTitle) + makeId3v23Frame("TPE1", pAuthor));
        const QString mp3Path = docs + QStringLiteral("/dune.mp3");
        check(writeBinaryFile(mp3Path, mp3), "wrote synthetic ID3v2.3 MP3");
        check(parallelShelfFileMeta(mp3Path, &meta, &err), "fileMeta succeeds on MP3");
        check(meta.title == QLatin1String("Dune Audiobook"), "MP3 TIT2 UTF-8 title extracted");
        check(meta.author == QLatin1String("Frank Herbert"), "MP3 TPE1 Latin-1 author extracted");
        check(meta.source == QLatin1String("audio"), "MP3 source is audio");
    }
    {
        // UTF-16LE with BOM (encoding 1)
        QByteArray pTitle;
        pTitle.append(char(1));
        pTitle.append(char(0xFF));
        pTitle.append(char(0xFE));
        const QString uTitle = QStringLiteral("Solaris");
        for (int i = 0; i < uTitle.size(); ++i) {
            const ushort u = uTitle.at(i).unicode();
            pTitle.append(char(u & 0xFF));
            pTitle.append(char((u >> 8) & 0xFF));
        }
        QByteArray pAuthor;
        pAuthor.append(char(3));
        pAuthor.append("Stanislaw Lem");
        const QByteArray mp3 = makeId3v23Mp3(
            makeId3v23Frame("TIT2", pTitle) + makeId3v23Frame("TPE1", pAuthor));
        const QString mp3Path = docs + QStringLiteral("/solaris.mp3");
        check(writeBinaryFile(mp3Path, mp3), "wrote UTF-16 MP3");
        check(parallelShelfFileMeta(mp3Path, &meta, &err), "fileMeta succeeds on UTF-16 MP3");
        check(meta.title == QLatin1String("Solaris"), "MP3 TIT2 UTF-16LE title extracted");
        check(meta.author == QLatin1String("Stanislaw Lem"), "MP3 TPE1 UTF-8 author extracted");
        check(meta.source == QLatin1String("audio"), "UTF-16 MP3 source is audio");
    }

    // 4. Synthetic M4A with moov/udta/meta/ilst ©nam / ©ART.
    {
        const QByteArray m4a = makeM4aWithMeta("Neuromancer", "William Gibson");
        const QString m4aPath = docs + QStringLiteral("/neuromancer.m4a");
        check(writeBinaryFile(m4aPath, m4a), "wrote synthetic M4A");
        check(parallelShelfFileMeta(m4aPath, &meta, &err), "fileMeta succeeds on M4A");
        check(meta.title == QLatin1String("Neuromancer"), "M4A ©nam title extracted");
        check(meta.author == QLatin1String("William Gibson"), "M4A ©ART author extracted");
        check(meta.source == QLatin1String("audio"), "M4A source is audio");
    }

    // 5. Synthetic OGG Vorbis comment.
    {
        const QByteArray ogg = makeOggVorbisWithMeta("Ogg Story", "Ogg Author");
        const QString oggPath = docs + QStringLiteral("/ogg-story.ogg");
        check(writeBinaryFile(oggPath, ogg), "wrote synthetic OGG");
        check(parallelShelfFileMeta(oggPath, &meta, &err), "fileMeta succeeds on OGG");
        check(meta.title == QLatin1String("Ogg Story"), "OGG TITLE extracted");
        check(meta.author == QLatin1String("Ogg Author"), "OGG ARTIST extracted");
        check(meta.source == QLatin1String("audio"), "OGG source is audio");
    }

    // 6. Junk filter cases.
    check(parallelShelfCleanMetaField(QString(), 80).isEmpty(), "junk: empty rejected");
    check(parallelShelfCleanMetaField(QStringLiteral("   \t\n  "), 80).isEmpty(), "junk: whitespace rejected");
    check(parallelShelfCleanMetaField(QStringLiteral("--- ... !!!"), 80).isEmpty(), "junk: punctuation-only rejected");
    check(parallelShelfCleanMetaField(QStringLiteral("Untitled"), 80).isEmpty(), "junk: Untitled rejected");
    check(parallelShelfCleanMetaField(QStringLiteral("unknown"), 80).isEmpty(), "junk: unknown rejected");
    check(parallelShelfCleanMetaField(QStringLiteral("Microsoft Word - Report"), 80).isEmpty(),
          "junk: Microsoft Word - rejected");
    check(parallelShelfCleanMetaField(QStringLiteral("draft.doc"), 80).isEmpty(), "junk: .doc rejected");
    check(parallelShelfCleanMetaField(QStringLiteral("draft.docx"), 80).isEmpty(), "junk: .docx rejected");
    check(parallelShelfCleanMetaField(QStringLiteral("book.indd"), 80).isEmpty(), "junk: .indd rejected");
    check(parallelShelfCleanMetaField(QStringLiteral("scan.pdf"), 80).isEmpty(), "junk: .pdf rejected");
    check(parallelShelfCleanMetaField(QStringLiteral("paper.tex"), 80).isEmpty(), "junk: .tex rejected");
    check(parallelShelfCleanMetaField(QStringLiteral("notes.dvi"), 80).isEmpty(), "junk: .dvi rejected");
    check(parallelShelfCleanMetaField(QString(81, QLatin1Char('A')), 80).isEmpty(), "junk: >80 chars rejected");
    check(parallelShelfCleanMetaField(QStringLiteral("Real Title"), 80) == QLatin1String("Real Title"),
          "valid title accepted");

    // Junk EPUB title falls back to filename (author stays empty).
    {
        const QByteArray junkOpf(
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
            "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\">\n"
            "  <metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">\n"
            "    <dc:title>Microsoft Word - chapter1.docx</dc:title>\n"
            "    <dc:creator>Some Author</dc:creator>\n"
            "  </metadata>\n"
            "</package>\n");
        const QByteArray junkEpub = buildTestZip({
            { "mimetype", "application/epub+zip", 0 },
            { "META-INF/container.xml", containerXml, 8 },
            { "OEBPS/content.opf", junkOpf, 8 }
        });
        const QString junkPath = docs + QStringLiteral("/pride-and-prejudice-pg1342-noimages.epub");
        check(writeBinaryFile(junkPath, junkEpub), "wrote junk-title EPUB");
        check(parallelShelfFileMeta(junkPath, &meta, &err), "fileMeta succeeds on junk-title EPUB");
        check(meta.title == QLatin1String("Pride and Prejudice"), "junk EPUB falls back to filename title");
        check(meta.author.isEmpty(), "junk EPUB fallback leaves author empty");
        check(meta.source == QLatin1String("filename"), "junk EPUB fallback source is filename");
    }

    // 7. Path guard refusals: ~/Library/Preferences and EPUB folder without mimetype.
    {
        const QString prefsFile = home + QStringLiteral("/Library/Preferences/secret.txt");
        check(writeBinaryFile(prefsFile, "secret"), "wrote ~/Library/Preferences file");
        check(!parallelShelfFileMeta(prefsFile, &meta, &err),
              "fileMeta refuses ~/Library/Preferences path");

        const QString badFolder = docs + QStringLiteral("/NotAnEpub.epub");
        check(writeBinaryFile(badFolder + QStringLiteral("/META-INF/container.xml"), containerXml),
              "wrote EPUB folder missing mimetype");
        check(!parallelShelfFileMeta(badFolder, &meta, &err),
              "fileMeta refuses EPUB folder without mimetype");
    }

    // 8. PDF pdfinfo output parsing on a captured string.
    {
        const QString sample = QStringLiteral(
            "Title:          Farewell to Westphalia: FOSS Edition\n"
            "Subject:        Network States\n"
            "Author:         Logos Press\n"
            "Creator:        LaTeX\n"
            "Pages:          381\n");
        QString pdfTitle;
        QString pdfAuthor;
        parallelShelfParsePdfinfoOutput(sample, &pdfTitle, &pdfAuthor);
        check(pdfTitle == QLatin1String("Farewell to Westphalia: FOSS Edition"),
              "pdfinfo parser extracts Title with colon");
        check(pdfAuthor == QLatin1String("Logos Press"),
              "pdfinfo parser extracts Author");
    }

    // 9. Optional live pdfinfo run (skipped when PARALLEL_SHELF_NO_PDFINFO is set or missing).
    if (qgetenv("PARALLEL_SHELF_NO_PDFINFO").isEmpty() && !parallelShelfPdfinfoBin().isEmpty()) {
        QByteArray infoPdf("%PDF-1.4\n");
        QVector<int> offsets;
        offsets.push_back(0);
        auto addObj = [&](const QByteArray &body) {
            offsets.push_back(infoPdf.size());
            infoPdf += QByteArray::number(offsets.size() - 1) + " 0 obj\n" + body + "\nendobj\n";
        };
        addObj("<< /Type /Catalog /Pages 2 0 R >>");
        addObj("<< /Type /Pages /Kids [3 0 R] /Count 1 >>");
        addObj("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] >>");
        addObj("<< /Title (Captured Info Title) /Author (Captured Info Author) >>");
        const int xrefPos = infoPdf.size();
        infoPdf += "xref\n0 " + QByteArray::number(offsets.size()) + "\n";
        infoPdf += "0000000000 65535 f \n";
        for (int i = 1; i < offsets.size(); ++i) {
            QByteArray off = QByteArray::number(offsets.at(i));
            while (off.size() < 10)
                off.prepend('0');
            infoPdf += off + " 00000 n \n";
        }
        infoPdf += "trailer\n<< /Size " + QByteArray::number(offsets.size())
            + " /Root 1 0 R /Info 4 0 R >>\nstartxref\n"
            + QByteArray::number(xrefPos) + "\n%%EOF\n";
        const QString pdfPath = docs + QStringLiteral("/info-sample.pdf");
        check(writeBinaryFile(pdfPath, infoPdf), "wrote Info-dict PDF");
        check(parallelShelfFileMeta(pdfPath, &meta, &err), "fileMeta succeeds on PDF with pdfinfo");
        check(meta.title == QLatin1String("Captured Info Title"), "live pdfinfo extracted Title");
        check(meta.author == QLatin1String("Captured Info Author"), "live pdfinfo extracted Author");
        check(meta.source == QLatin1String("pdf"), "live pdfinfo source is pdf");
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

        // Grouped chapters (page numbering across the book): one parse per
        // group, the same chapters as one-by-one, every chapter exactly once.
        int calls = 0, seen = 0, at = 0;
        bool sameAsSingle = true;
        while (at >= 0 && calls < 200) {
            const QJsonObject group = parallelShelfEpubChapters(cid, at, 40, qint64(1536) * 1024, &err);
            ++calls;
            const QJsonArray got = group.value(QStringLiteral("chapters")).toArray();
            if (got.isEmpty()) { sameAsSingle = false; break; }
            for (const QJsonValue &v : got) {
                const QJsonObject o = v.toObject();
                if (o.value(QStringLiteral("index")).toInt() != seen) sameAsSingle = false;
                ++seen;
            }
            const int pick = at + got.size() / 2;
            const QJsonObject single = parallelShelfEpubChapter(cid, pick, &err);
            if (single.value(QStringLiteral("blocks")).toArray()
                    != got.at(pick - at).toObject().value(QStringLiteral("blocks")).toArray())
                sameAsSingle = false;
            at = group.value(QStringLiteral("next")).toInt(-1);
        }
        check(seen == int(chapters.size()), "grouped calls return every chapter once");
        check(sameAsSingle, "grouped chapters match single-chapter reads");
        check(calls <= 4, "a novel takes a few grouped calls, not one per chapter");
        check(parallelShelfEpubChapters(cid, int(chapters.size()), 10, 100000, &oobErr).isEmpty(),
              "grouped read past the end rejected");
        const QJsonObject tiny = parallelShelfEpubChapters(cid, 0, 10, 1, &err);
        check(tiny.value(QStringLiteral("chapters")).toArray().size() >= 1,
              "a group always holds at least one chapter");
        std::printf("REAL_EPUB grouped chapters=%d calls=%d\n", seen, calls);
    }

    QFile::remove(hold);
    QFile::remove(hold + QStringLiteral(".cid"));
}

static void onAlarm(int)
{
    static const char msg[] = "EPUB_TEST_FAIL: timed out (parser did not terminate)\n";
    (void)!write(2, msg, sizeof(msg) - 1);
    _exit(1);
}

int main(int argc, char **argv)
{
    signal(SIGALRM, onAlarm);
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
    testAttrParserTerminates();
    testEntityDecoderLinear();
    testBooksMadeToHarm();
    testSyntheticEpub2And3();
    testEpubFolderShare();
    testPdfTextPostProcessing();
    testFileMeta();
    if (argc > 1)
        testRealPrideAndPrejudice(QString::fromLocal8Bit(argv[1]));

    if (g_failures > 0) {
        std::fprintf(stderr, "EPUB_TEST_FAIL failures=%d\n", g_failures);
        return 1;
    }
    std::printf("EPUB_TEST_OK\n");
    return 0;
}

#include "file_read.h"
#include "page_render.h"

#include <QByteArray>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QRgb>
#include <QString>
#include <QTemporaryDir>
#include <cstdio>

static QByteArray makeMinimalValidPdf()
{
    const QByteArray stream("0 0 0 rg 50 50 400 400 re f\n");
    QByteArray out("%PDF-1.4\n");
    QList<int> offsets;
    offsets << 0;
    auto addObj = [&](const QByteArray &body) {
        offsets << out.size();
        out += QByteArray::number(offsets.size() - 1) + " 0 obj\n" + body + "\nendobj\n";
    };
    addObj("<< /Type /Catalog /Pages 2 0 R >>");
    addObj("<< /Type /Pages /Kids [3 0 R] /Count 1 >>");
    addObj("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R >>");
    addObj("<< /Length " + QByteArray::number(stream.size()) + " >>\nstream\n" + stream + "endstream");
    const int xrefPos = out.size();
    out += "xref\n0 " + QByteArray::number(offsets.size()) + "\n";
    out += "0000000000 65535 f \n";
    for (int i = 1; i < offsets.size(); ++i) {
        QByteArray off = QByteArray::number(offsets.at(i));
        while (off.size() < 10)
            off.prepend('0');
        out += off + " 00000 n \n";
    }
    out += "trailer\n<< /Size " + QByteArray::number(offsets.size())
        + " /Root 1 0 R >>\nstartxref\n" + QByteArray::number(xrefPos) + "\n%%EOF\n";
    return out;
}

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    app.setOrganizationName(QStringLiteral("parallel-shelf-tests"));
    app.setApplicationName(QStringLiteral("parallel-shelf-tests"));

    QTemporaryDir tmpHome;
    if (!tmpHome.isValid()) {
        std::fprintf(stderr, "RENDER_FAIL could not create temporary HOME\n");
        return 1;
    }
    qputenv("HOME", tmpHome.path().toLocal8Bit());
    qunsetenv("XDG_CACHE_HOME");
    qunsetenv("XDG_DATA_HOME");

    const QString home = QFileInfo(tmpHome.path()).canonicalFilePath();
    const QString pdf = home + QStringLiteral("/Documents/sample.pdf");
    QDir().mkpath(QFileInfo(pdf).absolutePath());

    int pageToRender = 0;
    bool copiedReal = false;
    if (argc > 1) {
        const QString argPdf = QString::fromLocal8Bit(argv[1]);
        QFile in(argPdf);
        if (in.open(QIODevice::ReadOnly)) {
            const QByteArray bytes = in.readAll();
            in.close();
            if (bytes.startsWith("%PDF-") && bytes.contains("%%EOF")) {
                QFile out(pdf);
                if (out.open(QIODevice::WriteOnly | QIODevice::Truncate)
                        && out.write(bytes) == bytes.size()) {
                    out.close();
                    copiedReal = true;
                    pageToRender = bytes.count("/Type /Page") > 12 || bytes.count("/Type/Page") > 12 ? 11 : 0;
                }
            }
        }
    }
    if (!copiedReal) {
        const QByteArray minimal = makeMinimalValidPdf();
        QFile out(pdf);
        if (!out.open(QIODevice::WriteOnly | QIODevice::Truncate)
                || out.write(minimal) != minimal.size()) {
            std::fprintf(stderr, "RENDER_FAIL write minimal PDF\n");
            return 1;
        }
        out.close();
    }

    const QString cid = QStringLiteral("zDvRenderPage48-%1").arg(QCoreApplication::applicationPid());
    if (!parallelShelfWriteHold(cid, pdf)) {
        std::fprintf(stderr, "RENDER_FAIL writeHold\n");
        return 1;
    }

    {
        const QString root = home + QStringLiteral("/mac-unpack");
        QDir().mkpath(root + QStringLiteral("/variants/darwin-arm64/bin"));
        QFile plug(root + QStringLiteral("/variants/darwin-arm64/parallel_shelf_core_plugin.dylib"));
        if (!plug.open(QIODevice::WriteOnly) || plug.write("dylib") < 1) {
            std::fprintf(stderr, "FIND_FAIL write plugin\n");
            return 1;
        }
        plug.close();
        const QString ppm = root + QStringLiteral("/variants/darwin-arm64/bin/pdftoppm");
        QFile b(ppm);
        if (!b.open(QIODevice::WriteOnly) || b.write("ppm") < 1) {
            std::fprintf(stderr, "FIND_FAIL write bin/pdftoppm\n");
            return 1;
        }
        b.close();
        QFile sib(root + QStringLiteral("/variants/darwin-arm64/pdftoppm"));
        if (!sib.open(QIODevice::WriteOnly) || sib.write("sibling") < 1) {
            std::fprintf(stderr, "FIND_FAIL write sibling\n");
            return 1;
        }
        sib.close();
        QStringList bins;
        parallelShelfCollectFromPluginFile(&bins,
                root + QStringLiteral("/variants/darwin-arm64/parallel_shelf_core_plugin.dylib"));
        bool hit = false;
        bool sibling = false;
        const QString want = QFileInfo(ppm).absoluteFilePath();
        const QString bad = QFileInfo(sib).absoluteFilePath();
        for (const QString &p : bins) {
            if (QFileInfo(p).absoluteFilePath() == want)
                hit = true;
            if (QFileInfo(p).absoluteFilePath() == bad)
                sibling = true;
        }
        if (!hit || sibling || !parallelShelfPpmLooksPresent(ppm)) {
            std::fprintf(stderr, "FIND_FAIL hit=%d sibling=%d present=%d\n",
                         int(hit), int(sibling), int(parallelShelfPpmLooksPresent(ppm)));
            return 1;
        }
        bool relOk = false;
        const QStringList rel = parallelShelfPdftoppmRelatives();
        for (const QString &r : rel) {
            if (r == QLatin1String("variants/darwin-arm64/bin/pdftoppm")
                    || r == QLatin1String("bin/pdftoppm"))
                relOk = true;
        }
        if (!relOk) {
            std::fprintf(stderr, "FIND_FAIL relatives missing bin/pdftoppm\n");
            return 1;
        }
        std::printf("FIND_OK plugin-dir bin/pdftoppm (not sibling) relatives=%d\n",
                    int(rel.size()));

        const QString txtBin = root + QStringLiteral("/variants/darwin-arm64/bin/pdftotext");
        QFile tb(txtBin);
        if (!tb.open(QIODevice::WriteOnly) || tb.write("txt") < 1) {
            std::fprintf(stderr, "FIND_FAIL write bin/pdftotext\n");
            return 1;
        }
        tb.close();
        QFile txtSib(root + QStringLiteral("/variants/darwin-arm64/pdftotext"));
        if (!txtSib.open(QIODevice::WriteOnly) || txtSib.write("sibling") < 1) {
            std::fprintf(stderr, "FIND_FAIL write sibling pdftotext\n");
            return 1;
        }
        txtSib.close();
        QStringList txtBins;
        parallelShelfCollectPopplerFromPluginFile(&txtBins,
                root + QStringLiteral("/variants/darwin-arm64/parallel_shelf_core_plugin.dylib"),
                QStringLiteral("pdftotext"));
        bool txtHit = false;
        bool txtBad = false;
        const QString txtWant = QFileInfo(txtBin).absoluteFilePath();
        const QString txtSibPath = QFileInfo(txtSib).absoluteFilePath();
        for (const QString &p : txtBins) {
            if (QFileInfo(p).absoluteFilePath() == txtWant)
                txtHit = true;
            if (QFileInfo(p).absoluteFilePath() == txtSibPath)
                txtBad = true;
        }
        if (!txtHit || txtBad || !parallelShelfPpmLooksPresent(txtBin)) {
            std::fprintf(stderr, "FIND_FAIL pdftotext hit=%d sibling=%d\n",
                         int(txtHit), int(txtBad));
            return 1;
        }
        qputenv("PARALLEL_SHELF_NO_PDFTOTEXT", "1");
        if (!parallelShelfPdftotextBin().isEmpty()) {
            std::fprintf(stderr, "FIND_FAIL pdftotext bin still found when disabled\n");
            return 1;
        }
        qunsetenv("PARALLEL_SHELF_NO_PDFTOTEXT");

        const QString infoBin = root + QStringLiteral("/variants/darwin-arm64/bin/pdfinfo");
        QFile ib(infoBin);
        if (!ib.open(QIODevice::WriteOnly) || ib.write("info") < 1) {
            std::fprintf(stderr, "FIND_FAIL write bin/pdfinfo\n");
            return 1;
        }
        ib.close();
        QFile infoSib(root + QStringLiteral("/variants/darwin-arm64/pdfinfo"));
        if (!infoSib.open(QIODevice::WriteOnly) || infoSib.write("sibling") < 1) {
            std::fprintf(stderr, "FIND_FAIL write sibling pdfinfo\n");
            return 1;
        }
        infoSib.close();
        QStringList infoBins;
        parallelShelfCollectPopplerFromPluginFile(&infoBins,
                root + QStringLiteral("/variants/darwin-arm64/parallel_shelf_core_plugin.dylib"),
                QStringLiteral("pdfinfo"));
        bool infoHit = false;
        bool infoBad = false;
        const QString infoWant = QFileInfo(infoBin).absoluteFilePath();
        const QString infoSibPath = QFileInfo(infoSib).absoluteFilePath();
        for (const QString &p : infoBins) {
            if (QFileInfo(p).absoluteFilePath() == infoWant)
                infoHit = true;
            if (QFileInfo(p).absoluteFilePath() == infoSibPath)
                infoBad = true;
        }
        if (!infoHit || infoBad || !parallelShelfPpmLooksPresent(infoBin)) {
            std::fprintf(stderr, "FIND_FAIL pdfinfo hit=%d sibling=%d\n",
                         int(infoHit), int(infoBad));
            return 1;
        }
        qputenv("PARALLEL_SHELF_NO_PDFINFO", "1");
        if (!parallelShelfPdfinfoBin().isEmpty()) {
            std::fprintf(stderr, "FIND_FAIL pdfinfo bin still found when disabled\n");
            return 1;
        }
        qunsetenv("PARALLEL_SHELF_NO_PDFINFO");
    }

    qputenv("PARALLEL_SHELF_NO_PDFTOPPM", "1");
    if (!parallelShelfPdftoppmBin().isEmpty()) {
        std::fprintf(stderr, "TIMEOUT_FAIL pdftoppm bin still found\n");
        return 1;
    }
    const QString miss = parallelShelfRenderPage(cid, 17, 800);
    if (!miss.isEmpty()) {
        std::fprintf(stderr, "TIMEOUT_FAIL missing pdftoppm returned %s\n",
                     qPrintable(miss.left(80)));
        return 1;
    }
    std::printf("TIMEOUT_OK missing pdftoppm returns empty\n");
    qputenv("PARALLEL_SHELF_NO_PDFTOPPM", QByteArray());
    qunsetenv("PARALLEL_SHELF_NO_PDFTOPPM");

    const QString path = parallelShelfRenderPage(cid, pageToRender, 800);
    if (path.isEmpty() || path.at(0) != QLatin1Char('/')
            || !path.endsWith(QLatin1String(".png"))
            || path.startsWith(QLatin1String("data:"))) {
        std::fprintf(stderr, "RENDER_FAIL path=%s\n", qPrintable(path.left(80)));
        return 1;
    }
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) {
        std::fprintf(stderr, "RENDER_FAIL open %s\n", qPrintable(path));
        return 1;
    }
    const QByteArray png = f.readAll();
    f.close();
    if (png.size() < 32 || !png.startsWith("\x89PNG")) {
        std::fprintf(stderr, "RENDER_FAIL png bytes=%d\n", int(png.size()));
        return 1;
    }
    const QString out = home + QStringLiteral("/page-rendered.png");
    QFile copy(out);
    if (!copy.open(QIODevice::WriteOnly) || copy.write(png) != png.size()) {
        std::fprintf(stderr, "RENDER_FAIL write %s\n", qPrintable(out));
        return 1;
    }
    copy.close();
    const QImage img = QImage::fromData(png, "PNG");
    int ink = 0;
    for (int y = 0; y < img.height(); ++y) {
        for (int x = 0; x < img.width(); ++x) {
            const QRgb p = img.pixel(x, y);
            if ((qRed(p) + qGreen(p) + qBlue(p)) / 3 < 180)
                ++ink;
        }
    }
    const double ratio = img.width() * img.height() > 0
            ? double(ink) / double(img.width() * img.height()) : 0;
    std::printf("RENDER_OK path=%s %dx%d ink=%d ratio=%.4f renderer=pdftoppm\n",
                qPrintable(out), img.width(), img.height(), ink, ratio);
    if (img.width() < 200 || img.height() < 200 || ink < 4000 || ratio < 0.01) {
        QFile::remove(path);
        return 1;
    }

    qputenv("PARALLEL_SHELF_NO_PDFTOPPM", "1");
    const QString cached = parallelShelfRenderPage(cid, pageToRender, 800);
    if (cached != path) {
        std::fprintf(stderr, "CACHE_FAIL got=%s want=%s\n",
                     qPrintable(cached.left(80)), qPrintable(path.left(80)));
        QFile::remove(path);
        return 1;
    }
    std::printf("CACHE_OK Open is a local read of %s\n", qPrintable(path));

    // Basecamp 0.4.1 SandboxImages: renderPageDataUrl reuses cached PNG in core's
    // data dir without re-running pdftoppm and returns data:image/png;base64,...
    QString dataErr;
    const QString dataUrl = parallelShelfRenderPageDataUrl(cid, pageToRender, 800, &dataErr);
    const QString prefix = QStringLiteral("data:image/png;base64,");
    if (!dataUrl.startsWith(prefix)) {
        std::fprintf(stderr, "DATAURL_FAIL err=%s got=%s\n",
                     qPrintable(dataErr), qPrintable(dataUrl.left(80)));
        QFile::remove(path);
        return 1;
    }
    const QByteArray decoded = QByteArray::fromBase64(dataUrl.mid(prefix.size()).toLatin1());
    if (decoded != png) {
        std::fprintf(stderr, "DATAURL_FAIL decoded size=%d want=%d\n",
                     int(decoded.size()), int(png.size()));
        QFile::remove(path);
        return 1;
    }
    std::printf("DATAURL_OK bytes=%d (cached)\n", int(decoded.size()));

    // Core page count reads the PDF directly without any view-dir count marker.
    const int counted = parallelShelfPdfPageCount(cid, pdf);
    if (counted < 1 || (copiedReal && counted < 2)) {
        std::fprintf(stderr, "PAGECOUNT_FAIL counted=%d\n", counted);
        QFile::remove(path);
        return 1;
    }
    std::printf("PAGECOUNT_OK pages=%d\n", counted);

    // Oversized (> 6 MB) PNG must be rejected by renderPageDataUrl.
    const QString hugeCid = QStringLiteral("zDvHugePng-%1").arg(QCoreApplication::applicationPid());
    const QString hugePath = parallelShelfPagePngPath(hugeCid, 0);
    if (!hugePath.isEmpty()) {
        QFile hf(hugePath);
        if (hf.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            QByteArray huge(int(kParallelShelfMaxSandboxImageBytes) + 64, 'A');
            huge.replace(0, 8, "\x89PNG\r\n\x1a\n");
            hf.write(huge);
            hf.close();
            QString overErr;
            const QString overUrl = parallelShelfRenderPageDataUrl(hugeCid, 0, 800, &overErr);
            QFile::remove(hugePath);
            if (!overUrl.isEmpty() || overErr.isEmpty()) {
                std::fprintf(stderr, "DATAURL_CAP_FAIL expected >6MB rejection\n");
                QFile::remove(path);
                return 1;
            }
            std::printf("DATAURL_CAP_OK rejected >6MB (%s)\n", qPrintable(overErr));
        }
    }

    qunsetenv("PARALLEL_SHELF_NO_PDFTOPPM");

    // Unknown CID (no cached PNG and no local PDF) reports "No local copy of this book."
    {
        const QString noCid = QStringLiteral("zDvNoSuchBook-%1").arg(QCoreApplication::applicationPid());
        QString noLocalErr;
        const QString noLocalUrl = parallelShelfRenderPageDataUrl(noCid, 0, 800, &noLocalErr);
        if (!noLocalUrl.isEmpty() || noLocalErr != QLatin1String("No local copy of this book.")) {
            std::fprintf(stderr, "NOLOCAL_FAIL url=%s err=%s\n",
                         qPrintable(noLocalUrl.left(80)), qPrintable(noLocalErr));
            QFile::remove(path);
            return 1;
        }
        std::printf("NOLOCAL_OK err=%s\n", qPrintable(noLocalErr));
    }

    QFile::remove(path);
    return 0;
}

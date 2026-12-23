#include "cover_draw.h"
#include "file_read.h"
#include "page_render.h"

#include <QByteArray>
#include <QCoreApplication>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QRgb>
#include <QString>
#include <QTemporaryDir>
#include <QThread>
#include <cstdio>

static QByteArray makeMinimalValidPdf(const QByteArray &pageSize = "612 792")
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
    addObj("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 " + pageSize + "] /Contents 4 0 R >>");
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

// The app packs pdftoppm's plain picture into a PNG itself. A PNG reader must
// see the same pixels, for a picture of one packed piece and of many.
static bool packedPngIsTheSame(const QString &dir, int width, int height)
{
    QByteArray pixels(width * height * 3, '\0');
    unsigned seed = 7;
    for (char &c : pixels) {
        seed = seed * 1103515245u + 12345u;
        c = char(seed >> 16);
    }
    const QString ppm = dir + QStringLiteral("/packed.ppm");
    const QString png = dir + QStringLiteral("/packed.png");
    QFile out(ppm);
    if (!out.open(QIODevice::WriteOnly))
        return false;
    out.write("P6\n" + QByteArray::number(width) + " " + QByteArray::number(height) + "\n255\n" + pixels);
    out.close();
    if (!parallelShelfPpmToPng(ppm, png))
        return false;
    const QImage got = QImage(png).convertToFormat(QImage::Format_RGB888);
    if (got.width() != width || got.height() != height)
        return false;
    for (int y = 0; y < height; ++y) {
        if (std::memcmp(got.constScanLine(y), pixels.constData() + y * width * 3, size_t(width) * 3) != 0)
            return false;
    }
    // One cut short is refused.
    return QFile::resize(ppm, QFileInfo(ppm).size() - 1) && !parallelShelfPpmToPng(ppm, png);
}

// The core starts the tool early and does not wait for it: a slow one here
// takes 2 seconds.
static bool wakesWithoutWaiting(const QString &dir)
{
    const QString tool = dir + QStringLiteral("/slow-tool");
    const QString mark = dir + QStringLiteral("/woken");
    QFile out(tool);
    if (!out.open(QIODevice::WriteOnly)
            || out.write("#!/bin/sh\nsleep 2\necho \"$1\" > \"" + QFile::encodeName(mark) + "\"\n") < 0)
        return false;
    out.close();
    out.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner);
    const QByteArray before = qgetenv("PARALLEL_SHELF_PDFTOPPM");
    qputenv("PARALLEL_SHELF_PDFTOPPM", QFile::encodeName(tool));
    QElapsedTimer timer;
    timer.start();
    const bool started = parallelShelfWakePdftoppm();
    const qint64 took = timer.elapsed();
    if (before.isNull())
        qunsetenv("PARALLEL_SHELF_PDFTOPPM");
    else
        qputenv("PARALLEL_SHELF_PDFTOPPM", before);
    while (!QFileInfo(mark).size() && timer.elapsed() < 15000)
        QThread::msleep(50);
    QFile in(mark);
    return started && took < 1500 && in.open(QIODevice::ReadOnly) && in.readAll() == "-v\n";
}

// A PDF from a stranger: a page may claim any size, and may take for ever to draw. Neither may fill
// the memory or keep the core busy for long.
static bool harmfulPdfIsBounded(const QString &dir)
{
    const QStringList tools = parallelShelfPresentTools(parallelShelfPdftoppmCandidates());
    const QString pdf = dir + QStringLiteral("/tall.pdf");
    const QString prefix = dir + QStringLiteral("/tall");
    QFile out(pdf);
    if (tools.isEmpty() || !out.open(QIODevice::WriteOnly) || out.write(makeMinimalValidPdf("10 14400")) < 0)
        return false;
    out.close();
    const QStringList wide = { QStringLiteral("-f"), QStringLiteral("1"), QStringLiteral("-l"), QStringLiteral("1"),
                               QStringLiteral("-scale-to-x"), QStringLiteral("400"),
                               QStringLiteral("-scale-to-y"), QStringLiteral("-1"), pdf };
    const bool drawn = parallelShelfDrawPng(tools.first(), wide, prefix, QDeadlineTimer(10000));
    const QImage picture(prefix + QStringLiteral(".png"));
    if (!drawn || picture.width() != 400 || picture.height() > 8000) {
        std::fprintf(stderr, "tall page: drawn=%d %dx%d\n", int(drawn), picture.width(), picture.height());
        return false;
    }
    // A tool that never ends: every try together stays within the time.
    const QString slow = dir + QStringLiteral("/endless-tool");
    QFile tool(slow);
    if (!tool.open(QIODevice::WriteOnly) || tool.write("#!/bin/sh\nexec sleep 30\n") < 0)
        return false;
    tool.close();
    tool.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner);
    QElapsedTimer timer;
    timer.start();
    const QDeadlineTimer until(1000);
    const bool ended = parallelShelfDrawPng(slow, wide, prefix, until) || parallelShelfDrawPng(slow, wide, prefix, until);
    return !ended && timer.elapsed() < 3500;
}

// The core does not wait for a cover that takes long: it answers at once and is asked again. One
// that takes too long is given up, and not tried again.
static bool slowCoverHoldsNobodyUp(const QString &dir, const QString &cid)
{
    const QByteArray before = qgetenv("PARALLEL_SHELF_PDFTOPPM");
    const auto ask = [&](int width, qint64 *longest) {
        QString error = kParallelShelfCoverStillDrawing;
        QString png;
        for (int i = 0; i < 100 && error == kParallelShelfCoverStillDrawing; ++i) {
            QElapsedTimer timer;
            timer.start();
            error.clear();
            png = parallelShelfRenderCoverPng(cid, width, &error, QDeadlineTimer(2500));
            *longest = qMax(*longest, timer.elapsed());
            QThread::msleep(50);
        }
        return png.isEmpty() ? error : png;
    };
    // A second and a half late, but it arrives.
    const QStringList real = parallelShelfPresentTools(parallelShelfPdftoppmCandidates());
    const QString late = dir + QStringLiteral("/late-tool");
    QFile tool(late);
    if (real.isEmpty() || !tool.open(QIODevice::WriteOnly)
            || tool.write("#!/bin/sh\nsleep 1.5\nexec \"" + QFile::encodeName(real.first()) + "\" \"$@\"\n") < 0)
        return false;
    tool.close();
    tool.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner);
    qint64 longest = 0;
    qputenv("PARALLEL_SHELF_PDFTOPPM", QFile::encodeName(late));
    const QString arrived = ask(301, &longest);
    qputenv("PARALLEL_SHELF_PDFTOPPM", QFile::encodeName(dir + QStringLiteral("/endless-tool")));
    const QString never = ask(311, &longest);
    qint64 again = 0;
    const QString still = ask(311, &again);
    if (before.isNull())
        qunsetenv("PARALLEL_SHELF_PDFTOPPM");
    else
        qputenv("PARALLEL_SHELF_PDFTOPPM", before);
    std::printf("COVER longest call %lld ms, asked again %lld ms\n", static_cast<long long>(longest),
                static_cast<long long>(again));
    return QImage(arrived).width() == 301 && longest < 1300 && never.contains(QLatin1String("too long"))
        && still == never && again < 200;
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
    if (!packedPngIsTheSame(tmpHome.path(), 5, 3) || !packedPngIsTheSame(tmpHome.path(), 601, 407)) {
        std::fprintf(stderr, "PACK_FAIL the packed picture is not the same\n");
        return 1;
    }
    std::printf("PACK_OK the packed picture is the same\n");
    if (!wakesWithoutWaiting(tmpHome.path())) {
        std::fprintf(stderr, "WAKE_FAIL the tool was not started, or was waited for\n");
        return 1;
    }
    std::printf("WAKE_OK the tool is started without waiting for it\n");
    if (!harmfulPdfIsBounded(tmpHome.path())) {
        std::fprintf(stderr, "HARM_FAIL a harmful PDF is not kept within limits\n");
        return 1;
    }
    std::printf("HARM_OK a harmful PDF is kept within limits\n");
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
    // QTemporaryDir is under /tmp, and skipPaintPath refuses global tmp (and
    // Downloads). Copy into a dest in the app folder, then hold that path —
    // same place a real 0.3.6 dest lives after fetch.
    const QString destPdf = parallelShelfFetchDest(cid, QStringLiteral("pdf"));
    if (destPdf.isEmpty() || !parallelShelfCopyFile(pdf, destPdf)
            || parallelShelfFileSize(destPdf) <= 4) {
        std::fprintf(stderr, "RENDER_FAIL dest copy dest=%s size=%lld pdf=%s\n",
                     qPrintable(destPdf),
                     static_cast<long long>(parallelShelfFileSize(destPdf)),
                     qPrintable(pdf));
        return 1;
    }
    if (!parallelShelfWriteHold(cid, destPdf)) {
        std::fprintf(stderr, "RENDER_FAIL writeHold dest=%s\n", qPrintable(destPdf));
        return 1;
    }
    if (!slowCoverHoldsNobodyUp(tmpHome.path(), cid)) {
        std::fprintf(stderr, "HARM_FAIL a slow cover holds up the core\n");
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
        // Not from a folder everybody can write to, nor from above it.
        const QFileDevice::Permissions before = QFile::permissions(root);
        QFile::setPermissions(root, before | QFileDevice::WriteOther);
        QStringList open;
        parallelShelfCollectFromPluginFile(&open,
                root + QStringLiteral("/variants/darwin-arm64/parallel_shelf_core_plugin.dylib"));
        QFile::setPermissions(root, before);
        if (!open.contains(ppm) || open.contains(root + QStringLiteral("/bin/pdftoppm"))
                || open.contains(home + QStringLiteral("/bin/pdftoppm"))) {
            std::fprintf(stderr, "FIND_FAIL looks in a folder open to everybody\n");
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
        std::fprintf(stderr,
                     "RENDER_FAIL path=%s pdfForCid=%s hold=%s skip=%d ppm=%s\n",
                     qPrintable(path.left(80)),
                     qPrintable(parallelShelfPdfForCid(cid).left(80)),
                     qPrintable(parallelShelfReadHold(cid).left(80)),
                     int(parallelShelfSkipPaintPath(parallelShelfReadHold(cid))),
                     qPrintable(parallelShelfPdftoppmBin()));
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
    // 0.3.6 cache is width-keyed; the live unsized path is not consulted first.
    const QString hugeCid = QStringLiteral("zDvHugePng-%1").arg(QCoreApplication::applicationPid());
    const QString hugePath = parallelShelfPagePngPathWidth(hugeCid, 0, 800);
    if (!hugePath.isEmpty()) {
        QFile hf(hugePath);
        if (hf.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            QByteArray huge(int(kParallelShelfMaxSandboxImageBytes) + 64, 'A');
            // PNG sig + IHDR width/height 800 so pngPixelWidth >= 700.
            huge.replace(0, 24, QByteArray::fromHex(
                    "89504e470d0a1a0a0000000d494844520000032000000320"));
            const qint64 wrote = hf.write(huge);
            hf.close();
            if (wrote != huge.size()) {
                std::fprintf(stderr, "DATAURL_CAP_FAIL write size=%lld\n",
                             static_cast<long long>(wrote));
                QFile::remove(hugePath);
                QFile::remove(path);
                return 1;
            }
            QString overErr;
            const QString overUrl = parallelShelfRenderPageDataUrl(hugeCid, 0, 800, &overErr);
            QFile::remove(hugePath);
            if (!overUrl.isEmpty() || overErr.isEmpty()) {
                std::fprintf(stderr, "DATAURL_CAP_FAIL expected >6MB rejection url=%s err=%s\n",
                             qPrintable(overUrl.left(80)), qPrintable(overErr));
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

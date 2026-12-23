#pragma once

#include "file_read.h"
#include "path_guard.h"

#include <QByteArray>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileDevice>
#include <QElapsedTimer>
#include <QFileInfo>
#include <QDeadlineTimer>
#include <QProcess>
#include <QProcessEnvironment>
#include <QStandardPaths>
#include <QStringList>

#include <zlib.h>

#include <atomic>
#include <cstring>

#if defined(Q_OS_UNIX)
#include <dlfcn.h>
#endif
#if defined(Q_OS_MACOS)
#include <mach-o/dyld.h>
#endif

// Rasterize one PDF page in this Logos core process with poppler pdftoppm.
// Do not link Qt Pdf / Qt WebEngine / QPdfDocument — that crash-loads logoscore
// on Mac Basecamp. Return a short AppData path (page-<cid>-N.png). The view copies
// that PNG next to PdfPages.qml as page-<cid>-N.png via QFile of the path
// PdfPages.pathFor resolved (never file://, never data:, never a QML
// XHR PUT, never a guessed host qml dir). pdftoppm lives in
// variants/<plat>/bin so
// logoscore does not dlopen libpoppler beside the plugin.

// parallelShelfPluginAnchor() is defined in path_guard.h.

inline void parallelShelfAddPpm(QStringList *bins, const QString &path)
{
    if (!bins || path.isEmpty() || bins->contains(path))
        return;
    *bins << path;
}

// Relatives at every parent of the plugin / unpack root. Never a sibling
// named pdftoppm/pdftotext in the plugin directory (0.43.0 crash-opened).
inline QStringList parallelShelfPopplerRelatives(const QString &toolName)
{
    return QStringList()
            << (QStringLiteral("bin/") + toolName)
            << (QStringLiteral("lib/bin/") + toolName)
            << (QStringLiteral("Contents/MacOS/bin/") + toolName)
            << (QStringLiteral("darwin-arm64/bin/") + toolName)
            << (QStringLiteral("darwin-arm64-dev/bin/") + toolName)
            << (QStringLiteral("linux-amd64/bin/") + toolName)
            << (QStringLiteral("linux-amd64-dev/bin/") + toolName)
            << (QStringLiteral("variants/darwin-arm64/bin/") + toolName)
            << (QStringLiteral("variants/darwin-arm64-dev/bin/") + toolName)
            << (QStringLiteral("variants/linux-amd64/bin/") + toolName)
            << (QStringLiteral("variants/linux-amd64-dev/bin/") + toolName)
            << (QStringLiteral("parallel_shelf_core/variants/darwin-arm64/bin/") + toolName)
            << (QStringLiteral("parallel_shelf_core/variants/darwin-arm64-dev/bin/") + toolName)
            << (QStringLiteral("parallel_shelf_core/variants/linux-amd64/bin/") + toolName)
            << (QStringLiteral("parallel_shelf_core/variants/linux-amd64-dev/bin/") + toolName);
}

inline QStringList parallelShelfPdftoppmRelatives()
{
    return parallelShelfPopplerRelatives(QStringLiteral("pdftoppm"));
}

inline bool parallelShelfSkipPaintPath(const QString &path)
{
    if (path.isEmpty() || path.at(0) != QLatin1Char('/'))
        return true;
    if (parallelShelfIsGlobalTmp(path))
        return true;
    if (path.contains(QLatin1String("/Downloads/")))
        return true;
    return false;
}

inline QString parallelShelfPdfForCid(const QString &cid)
{
    const QString hold = parallelShelfReadHold(cid);
    if (!parallelShelfSkipPaintPath(hold) && parallelShelfAllowDiskRead(hold)
            && parallelShelfFileSize(hold) > 4)
        return parallelShelfResolvePath(hold);
    const QString src = parallelShelfReadSource(cid);
    if (!parallelShelfSkipPaintPath(src) && parallelShelfAllowDiskRead(src)
            && parallelShelfFileSize(src) > 4)
        return parallelShelfResolvePath(src);
    const QString file = parallelShelfHoldFile(cid);
    if (!parallelShelfSkipPaintPath(file) && parallelShelfAllowDiskRead(file)
            && parallelShelfFileSize(file) > 4)
        return parallelShelfResolvePath(file);
    return QString();
}

inline QString parallelShelfFileForCid(const QString &cid)
{
    return parallelShelfPdfForCid(cid);
}

inline QString parallelShelfPageCacheKey(const QString &cid)
{
    QString key;
    for (int i = 0; i < cid.size() && key.size() < 40; ++i) {
        const QChar c = cid.at(i);
        if (c.isLetterOrNumber() || c == QLatin1Char('-') || c == QLatin1Char('_'))
            key += c;
    }
    if (key.isEmpty())
        key = QStringLiteral("page");
    return key;
}

inline int parallelShelfPngPixelWidth(const QString &path)
{
    if (path.isEmpty() || !parallelShelfAllowDiskRead(path))
        return 0;
    QFile f(parallelShelfResolvePath(path));
    if (!f.open(QIODevice::ReadOnly))
        return 0;
    const QByteArray head = f.read(24);
    if (head.size() < 24 || !head.startsWith("\x89PNG"))
        return 0;
    const auto *p = reinterpret_cast<const unsigned char *>(head.constData() + 16);
    return (int(p[0]) << 24) | (int(p[1]) << 16) | (int(p[2]) << 8) | int(p[3]);
}

inline int parallelShelfHonorWidth(int width)
{
    if (width <= 0)
        return 640;
    return qBound(400, width, 2400);
}

inline QString parallelShelfPagePngPathAt(const QString &cid, int page, const QString &suffix)
{
    const QString dir = parallelShelfCacheDir();
    if (dir.isEmpty() || dir.at(0) != QLatin1Char('/') || !parallelShelfAllowMkdir(dir))
        return QString();
    const QString key = parallelShelfPageCacheKey(cid);
    const QString out = QDir(dir).filePath(
        QStringLiteral("%1-p%2%3.png").arg(key, QString::number(qMax(0, page)), suffix));
    if (!parallelShelfAllowDiskWrite(out))
        return QString();
    QDir().mkpath(dir);
    return parallelShelfResolvePath(out);
}

inline QString parallelShelfPagePngPath(const QString &cid, int page)
{
    return parallelShelfPagePngPathAt(cid, page, QString());
}

inline QString parallelShelfPagePngPathWidth(const QString &cid, int page, int width)
{
    return parallelShelfPagePngPathAt(cid, page,
        QStringLiteral("-w%1").arg(parallelShelfHonorWidth(width)));
}

inline QString parallelShelfPagePngPathDpi(const QString &cid, int page, int dpi)
{
    return parallelShelfPagePngPathAt(cid, page, QStringLiteral("-r%1").arg(qMax(150, dpi)));
}

inline bool parallelShelfPngReady(const QString &path)
{
    if (path.isEmpty() || !parallelShelfAllowDiskRead(path))
        return false;
    const QString resolved = parallelShelfResolvePath(path);
    if (resolved.isEmpty() || resolved.at(0) != QLatin1Char('/'))
        return false;
    if (parallelShelfFileSize(resolved) < 32)
        return false;
    QFile f(resolved);
    if (!f.open(QIODevice::ReadOnly))
        return false;
    const QByteArray head = f.read(8);
    return head.startsWith("\x89PNG");
}

inline void parallelShelfCollectPoppler(QStringList *bins, const QDir &start, const QString &toolName)
{
    if (!bins)
        return;
    QDir dir = start;
    const QStringList rel = parallelShelfPopplerRelatives(toolName);
    for (int i = 0; i < 16; ++i) {
        // Any program could have put a tool in a folder everybody writes to (/tmp).
        if (QFileInfo(dir.absolutePath()).permission(QFileDevice::WriteOther))
            break;
        for (const QString &r : rel)
            parallelShelfAddPpm(bins, dir.filePath(r));
        if (!dir.cdUp())
            break;
    }
}

inline void parallelShelfCollectPopplerFromPluginFile(QStringList *bins,
                                                      const QString &pluginPath,
                                                      const QString &toolName)
{
    if (!bins || pluginPath.isEmpty())
        return;
    QString path = pluginPath;
    if (path.startsWith(QLatin1String("@rpath/")) || path.startsWith(QLatin1String("@")))
        return;
    QFileInfo plug(path);
    if (!plug.isAbsolute()) {
        const QString app = QCoreApplication::applicationDirPath();
        if (!app.isEmpty())
            plug = QFileInfo(QDir(app).filePath(path));
    }
    if (!plug.exists() && QFileInfo::exists(path))
        plug = QFileInfo(path);
    parallelShelfCollectPoppler(bins, plug.absoluteDir(), toolName);
}

inline void parallelShelfCollectFromPluginFile(QStringList *bins, const QString &pluginPath)
{
    parallelShelfCollectPopplerFromPluginFile(bins, pluginPath, QStringLiteral("pdftoppm"));
}

inline bool parallelShelfPpmLooksPresent(const QString &path)
{
    if (path.isEmpty() || path.at(0) != QLatin1Char('/'))
        return false;
    const QFileInfo fi(path);
    if (fi.isDir())
        return false;
    // Do not require isFile()/isExecutable(): Mac extract may drop +x, and
    // chmod of the bundled Mach-O invalidates codesign. Still count it found.
    return fi.exists() || QFile::exists(path);
}

inline QStringList parallelShelfPopplerCandidates(const QString &toolName,
                                                  const char *envOverride,
                                                  const char *disableEnv)
{
    QStringList bins;
    if (disableEnv && !qgetenv(disableEnv).isEmpty())
        return bins;

    if (envOverride) {
        const QByteArray env = qgetenv(envOverride);
        if (!env.isEmpty())
            parallelShelfAddPpm(&bins, QString::fromLocal8Bit(env));
    }

    // Prefer the binary shipped in this lgx under variants/<plat>/bin,
    // never a sibling of the plugin. Mac logoscore PATH has no poppler tools.
#if defined(Q_OS_UNIX)
    Dl_info info;
    info.dli_fname = nullptr;
    info.dli_fbase = nullptr;
    info.dli_sname = nullptr;
    info.dli_saddr = nullptr;
    if (dladdr(parallelShelfPluginAnchor(), &info)
            && info.dli_fname && info.dli_fname[0])
        parallelShelfCollectPopplerFromPluginFile(&bins, QString::fromLocal8Bit(info.dli_fname), toolName);
#endif
#if defined(Q_OS_MACOS)
    const uint32_t nimg = _dyld_image_count();
    for (uint32_t i = 0; i < nimg; ++i) {
        const char *name = _dyld_get_image_name(i);
        if (!name || !name[0])
            continue;
        if (!std::strstr(name, "parallel_shelf_core_plugin"))
            continue;
        parallelShelfCollectPopplerFromPluginFile(&bins, QString::fromLocal8Bit(name), toolName);
    }
#endif

    const QString app = QCoreApplication::applicationDirPath();
    if (!app.isEmpty())
        parallelShelfCollectPoppler(&bins, QDir(app), toolName);

    const QList<QStandardPaths::StandardLocation> locs = {
        QStandardPaths::AppDataLocation,
        QStandardPaths::AppLocalDataLocation,
        QStandardPaths::GenericDataLocation,
        QStandardPaths::CacheLocation,
        QStandardPaths::HomeLocation,
    };
    for (QStandardPaths::StandardLocation loc : locs) {
        const QStringList roots = QStandardPaths::standardLocations(loc);
        for (const QString &root : roots) {
            if (root.isEmpty())
                continue;
            parallelShelfCollectPoppler(&bins, QDir(root), toolName);
            parallelShelfCollectPoppler(&bins, QDir(root + QStringLiteral("/modules")), toolName);
            parallelShelfCollectPoppler(&bins, QDir(root + QStringLiteral("/Logos")), toolName);
            parallelShelfCollectPoppler(&bins, QDir(root + QStringLiteral("/logoscore")), toolName);
            parallelShelfCollectPoppler(&bins, QDir(root + QStringLiteral("/Basecamp")), toolName);
        }
    }

    const QString found = QStandardPaths::findExecutable(toolName);
    if (!found.isEmpty())
        parallelShelfAddPpm(&bins, found);

    parallelShelfAddPpm(&bins, QStringLiteral("/usr/bin/") + toolName);
    parallelShelfAddPpm(&bins, QStringLiteral("/opt/homebrew/bin/") + toolName);
    parallelShelfAddPpm(&bins, QStringLiteral("/usr/local/bin/") + toolName);
    parallelShelfAddPpm(&bins, QStringLiteral("/opt/local/bin/") + toolName);
    return bins;
}

inline QStringList parallelShelfPdftoppmCandidates()
{
    return parallelShelfPopplerCandidates(
        QStringLiteral("pdftoppm"), "PARALLEL_SHELF_PDFTOPPM", "PARALLEL_SHELF_NO_PDFTOPPM");
}

inline QStringList parallelShelfPdftotextCandidates()
{
    QStringList bins = parallelShelfPopplerCandidates(
        QStringLiteral("pdftotext"), "PARALLEL_SHELF_PDFTOTEXT", "PARALLEL_SHELF_NO_PDFTOTEXT");
    if (qgetenv("PARALLEL_SHELF_NO_PDFTOTEXT").isEmpty()) {
        const QByteArray ppmEnv = qgetenv("PARALLEL_SHELF_PDFTOPPM");
        if (!ppmEnv.isEmpty()) {
            const QString sibling = QFileInfo(QString::fromLocal8Bit(ppmEnv))
                .absoluteDir().filePath(QStringLiteral("pdftotext"));
            parallelShelfAddPpm(&bins, sibling);
        }
    }
    return bins;
}

inline QStringList parallelShelfPdfinfoCandidates()
{
    QStringList bins = parallelShelfPopplerCandidates(
        QStringLiteral("pdfinfo"), "PARALLEL_SHELF_PDFINFO", "PARALLEL_SHELF_NO_PDFINFO");
    if (qgetenv("PARALLEL_SHELF_NO_PDFINFO").isEmpty()) {
        const QByteArray ppmEnv = qgetenv("PARALLEL_SHELF_PDFTOPPM");
        if (!ppmEnv.isEmpty()) {
            const QString sibling = QFileInfo(QString::fromLocal8Bit(ppmEnv))
                .absoluteDir().filePath(QStringLiteral("pdfinfo"));
            parallelShelfAddPpm(&bins, sibling);
        }
    }
    return bins;
}

inline QString parallelShelfPdftoppmBin()
{
    const QStringList bins = parallelShelfPdftoppmCandidates();
    for (const QString &b : bins) {
        if (parallelShelfPpmLooksPresent(b))
            return QFileInfo(b).absoluteFilePath();
    }
    return QString();
}

inline QString parallelShelfPdftotextBin()
{
    const QStringList bins = parallelShelfPdftotextCandidates();
    for (const QString &b : bins) {
        if (parallelShelfPpmLooksPresent(b))
            return QFileInfo(b).absoluteFilePath();
    }
    return QString();
}

inline QString parallelShelfPdfinfoBin()
{
    const QStringList bins = parallelShelfPdfinfoCandidates();
    for (const QString &b : bins) {
        if (parallelShelfPpmLooksPresent(b))
            return QFileInfo(b).absoluteFilePath();
    }
    return QString();
}

// Do not chmod the bundled Mach-O (breaks codesign). Copy to AppData and
// chmod the copy when the extract has no +x. Dylibs stay next to that copy,
// never beside the plugin.
inline QString parallelShelfPreparePopplerBin(const QString &bin, const QString &toolName)
{
    QFileInfo fi(bin);
    if (!parallelShelfPpmLooksPresent(bin))
        return QString();
    const QString src = fi.absoluteFilePath();
    if (fi.isExecutable())
        return src;
    QString dir = parallelShelfCacheDir();
    if (dir.isEmpty() || dir.at(0) != QLatin1Char('/'))
        return src;
    dir += QStringLiteral("/pdftoppm-bin");
    if (!parallelShelfAllowMkdir(dir))
        return src;
    const QString dest = QDir(dir).filePath(toolName);
    if (!parallelShelfAllowDiskWrite(dest))
        return src;
    QDir().mkpath(dir);
    QFile::remove(dest);
    if (!QFile::copy(src, dest) && !QFile::exists(dest))
        return src;
    const QDir srcDir = fi.absoluteDir();
    const QStringList names = srcDir.entryList(QDir::Files);
    for (const QString &name : names) {
        if (name == toolName)
            continue;
        if (!name.contains(QLatin1String("poppler"))
                && !name.endsWith(QLatin1String(".dylib"))
                && !name.contains(QLatin1String(".so")))
            continue;
        const QString to = QDir(dir).filePath(name);
        if (!parallelShelfAllowDiskWrite(to))
            continue;
        QFile::remove(to);
        QFile::copy(srcDir.filePath(name), to);
    }
    QFile::setPermissions(dest,
            QFileDevice::ReadOwner | QFileDevice::WriteOwner
            | QFileDevice::ExeOwner | QFileDevice::ExeUser
            | QFileDevice::ReadUser);
    return dest;
}

inline QString parallelShelfPreparePdftoppm(const QString &bin)
{
    return parallelShelfPreparePopplerBin(bin, QStringLiteral("pdftoppm"));
}

inline QString parallelShelfPreparePdftotext(const QString &bin)
{
    return parallelShelfPreparePopplerBin(bin, QStringLiteral("pdftotext"));
}

inline QString parallelShelfPreparePdfinfo(const QString &bin)
{
    return parallelShelfPreparePopplerBin(bin, QStringLiteral("pdfinfo"));
}

inline void parallelShelfKillProc(QProcess *proc)
{
    if (!proc || proc->state() == QProcess::NotRunning)
        return;
    proc->kill();
    proc->waitForFinished(1000);
}

// The candidates that are really there, as full paths.
inline QStringList parallelShelfPresentTools(const QStringList &candidates)
{
    QStringList present;
    for (const QString &c : candidates) {
        if (parallelShelfPpmLooksPresent(c))
            present << QFileInfo(c).absoluteFilePath();
    }
    return present;
}

// A poppler tool finds its libraries only in its own bin/ folder. Not in the
// plugin folder: that re-exposes poppler on logoscore's load path.
inline void parallelShelfUseToolFolder(QProcess *proc, const QString &bin)
{
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    const QString libdir = QFileInfo(bin).absolutePath();
    for (const char *name : { "LD_LIBRARY_PATH", "DYLD_LIBRARY_PATH", "DYLD_FALLBACK_LIBRARY_PATH" })
        env.insert(QString::fromLatin1(name), libdir);
    proc->setProcessEnvironment(env);
}

// Starts pdftoppm once without waiting for it. macOS checks a newly installed
// program and its libraries when it first runs: about 10 seconds, which the
// core spent stuck on the first page opened after an install.
inline bool parallelShelfWakePdftoppm()
{
    const QString bin = parallelShelfPreparePdftoppm(parallelShelfPdftoppmBin());
    if (bin.isEmpty())
        return false;
    QProcess proc;
    parallelShelfUseToolFolder(&proc, bin);
    proc.setProgram(bin);
    proc.setArguments({ QStringLiteral("-v") });
    proc.setStandardOutputFile(QProcess::nullDevice());
    proc.setStandardErrorFile(QProcess::nullDevice());
    return proc.startDetached();
}

// The time one picture may take, with every try counted: the core does nothing else meanwhile, and a
// PDF from a stranger can be made to take for ever.
inline QDeadlineTimer parallelShelfDrawTime() { return QDeadlineTimer(10000); }

// Starts a tool. What it prints is thrown away: kept, the complaints about a broken file filled the
// core's memory.
inline bool parallelShelfStartTool(QProcess *proc, const QString &bin, const QStringList &args)
{
    parallelShelfUseToolFolder(proc, bin);
    proc->setStandardOutputFile(QProcess::nullDevice());
    proc->setStandardErrorFile(QProcess::nullDevice());
    proc->start(bin, args);
    return proc->waitForStarted(2000);
}

// Runs a tool to the end; true when it said it went well.
inline bool parallelShelfRunTool(const QString &bin, const QStringList &args, const QDeadlineTimer &until)
{
    if (until.hasExpired())
        return false;
    QProcess proc;
    if (!parallelShelfStartTool(&proc, bin, args) || !proc.waitForFinished(int(until.remainingTime()))) {
        parallelShelfKillProc(&proc);
        return false;
    }
    return proc.exitStatus() == QProcess::NormalExit && proc.exitCode() == 0;
}

// The biggest picture the view shows.
inline constexpr qint64 kParallelShelfMaxSandboxImageBytes = qint64(6) * 1024 * 1024;

// pdftoppm's plain picture (P6: size, then three bytes per pixel) as a PNG,
// packed lightly.
inline bool parallelShelfPpmToPng(const QString &ppm, const QString &png)
{
    QFile in(ppm);
    QFile out(png);
    if (!in.open(QIODevice::ReadOnly) || in.readLine(8) != "P6\n")
        return false;
    const QList<QByteArray> size = in.readLine(32).trimmed().split(' ');
    const quint32 width = size.value(0).toUInt();
    const quint32 height = size.value(1).toUInt();
    const qint64 rowBytes = qint64(width) * 3;
    if (!width || !height || in.readLine(8) != "255\n"
            || in.size() - in.pos() != rowBytes * height
            || !out.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return false;
    const auto number = [](quint32 n) {
        return QByteArray(1, char(n >> 24)) + char(n >> 16) + char(n >> 8) + char(n);
    };
    const auto chunk = [&](const QByteArray &named) {
        const uLong crc = crc32(0L, reinterpret_cast<const Bytef *>(named.constData()), uInt(named.size()));
        return out.write(number(quint32(named.size() - 4)) + named + number(quint32(crc))) == named.size() + 8;
    };
    z_stream z = {};
    if (deflateInit(&z, Z_BEST_SPEED) != Z_OK)
        return false;
    bool ok = out.write("\x89PNG\r\n\x1a\n", 8) == 8
        && chunk("IHDR" + number(width) + number(height) + QByteArray("\x08\x02\0\0\0", 5));
    QByteArray above(rowBytes, '\0');
    QByteArray packed(65536, '\0');
    for (quint32 y = 0; ok && y < height; ++y) {
        const QByteArray row = in.read(rowBytes);
        ok = row.size() == rowBytes;
        // Each row as its difference from the one above ("Up"): photos pack
        // a quarter smaller that way.
        QByteArray line(1 + rowBytes, '\x02');
        char *to = line.data() + 1;
        for (qint64 x = 0; ok && x < rowBytes; ++x)
            to[x] = char(row.at(x) - above.at(x));
        above = row;
        z.next_in = reinterpret_cast<Bytef *>(line.data());
        z.avail_in = uInt(line.size());
        do {
            z.next_out = reinterpret_cast<Bytef *>(packed.data());
            z.avail_out = uInt(packed.size());
            deflate(&z, y + 1 == height ? Z_FINISH : Z_NO_FLUSH);
            const qsizetype got = packed.size() - z.avail_out;
            ok = ok && (got == 0 || chunk("IDAT" + packed.left(got)));
        } while (ok && z.avail_out == 0);
    }
    deflateEnd(&z);
    return ok && chunk("IEND") && out.flush();
}

inline QStringList parallelShelfDrawLimit()
{
    return { QStringLiteral("-x"), QStringLiteral("0"), QStringLiteral("-y"), QStringLiteral("0"),
             QStringLiteral("-W"), QStringLiteral("8000"), QStringLiteral("-H"), QStringLiteral("8000") };
}

// Draws one page into `prefix`.png. pdftoppm can write the PNG itself, but it
// packs it as tightly as it can: that took ten times as long as the drawing,
// over 5 seconds for some pages. It still does so for a picture that would
// otherwise be too big for the view.
// It never draws more than 8000 by 8000 dots: a page can claim any size, and one of 300 bytes took
// 1.7 GB. (An A0 poster at 150 dpi is 7022 high. More than that is cut off.)
inline bool parallelShelfDrawPng(const QString &bin, const QStringList &args, const QString &prefix,
                                 const QDeadlineTimer &until)
{
    const QString ppm = prefix + QStringLiteral(".ppm");
    const QString png = prefix + QStringLiteral(".png");
    const QStringList all = QStringList(QStringLiteral("-singlefile")) + parallelShelfDrawLimit()
        + args + QStringList(prefix);
    const bool ran = parallelShelfRunTool(bin, all, until);
    const bool light = ran && parallelShelfPpmToPng(ppm, png)
        && QFileInfo(png).size() <= kParallelShelfMaxSandboxImageBytes;
    QFile::remove(ppm);
    return light || (ran && parallelShelfRunTool(bin, QStringList(QStringLiteral("-png")) + all, until));
}

// Runs a tool and takes what it writes, at most maxBytes (*tooBig when it
// writes more) and for at most timeoutMs.
inline bool parallelShelfReadTool(const QString &bin, const QStringList &args, qint64 timeoutMs,
                                  qint64 maxBytes, QByteArray *out, bool *tooBig)
{
    QProcess proc;
    parallelShelfUseToolFolder(&proc, bin);
    proc.setStandardErrorFile(QProcess::nullDevice());
    proc.start(bin, args, QIODevice::ReadOnly);
    if (!proc.waitForStarted(2000)) {
        parallelShelfKillProc(&proc);
        return false;
    }
    out->clear();
    QElapsedTimer timer;
    timer.start();
    bool running = true;
    while (running) {
        running = proc.state() != QProcess::NotRunning;
        const qint64 remaining = timeoutMs - timer.elapsed();
        if (running && remaining > 0)
            proc.waitForReadyRead(int(qMin<qint64>(150, remaining)));
        out->append(proc.readAllStandardOutput());
        *tooBig = out->size() > maxBytes;
        if (*tooBig || (running && remaining <= 0)) {
            parallelShelfKillProc(&proc);
            return false;
        }
    }
    return proc.exitStatus() == QProcess::NormalExit && proc.exitCode() == 0;
}

// `dest` already is a ready PNG of `src`'s size (the same render).
inline bool parallelShelfSamePngThere(const QString &src, const QString &dest)
{
    return parallelShelfPngReady(dest) && QFileInfo(dest).size() == QFileInfo(src).size();
}

inline bool parallelShelfKeepPngCopy(const QString &src, const QString &dest)
{
    if (src.isEmpty() || dest.isEmpty() || src == dest)
        return parallelShelfPngReady(dest);
    if (!parallelShelfAllowDiskWrite(dest) || !parallelShelfPngReady(src))
        return false;
    if (parallelShelfSamePngThere(src, dest))
        return true;                     // nothing to copy
    QFile::remove(dest);
    if (!QFile::copy(src, dest))
        return false;
    return parallelShelfPngReady(dest);
}

inline QString parallelShelfRasterPng(const QString &cid, const QString &pdf, int page, int width)
{
    const int wantWidth = parallelShelfHonorWidth(width);
    if (!parallelShelfAllowDiskRead(pdf))
        return QString();
    const QString resolvedPdf = parallelShelfResolvePath(pdf);
    if (resolvedPdf.isEmpty())
        return QString();
    const QString live = parallelShelfPagePngPath(cid, page);
    const QString sized = parallelShelfPagePngPathWidth(cid, page, wantWidth);
    const QString r150 = parallelShelfPagePngPathDpi(cid, page, 150);
    if (sized.isEmpty() || live.isEmpty() || r150.isEmpty())
        return QString();

    auto acceptCached = [&](const QString &path) -> QString {
        if (!parallelShelfPngReady(path))
            return QString();
        const int px = parallelShelfPngPixelWidth(path);
        // Old 72 dpi rasters are ~438–612 px. 150 dpi floor is sharper.
        if (px > 0 && px < 700)
            return QString();
        if (px > 0 && px + 8 < wantWidth)
            return QString();
        return path;
    };

    QString dest = acceptCached(sized);
    if (dest.isEmpty())
        dest = acceptCached(r150);
    if (dest.isEmpty())
        dest = acceptCached(live);
    if (!dest.isEmpty()) {
        parallelShelfKeepPngCopy(dest, sized);
        parallelShelfKeepPngCopy(dest, r150);
        parallelShelfKeepPngCopy(dest, live);
        return sized.isEmpty() ? dest : (parallelShelfPngReady(sized) ? sized : dest);
    }
    dest = sized;

    const QStringList present = parallelShelfPresentTools(parallelShelfPdftoppmCandidates());
    if (present.isEmpty())
        return QString();

    const QString dir = QFileInfo(dest).absolutePath();
    if (!parallelShelfAllowMkdir(dir))
        return QString();
    static std::atomic<int> renderSeq{0};
    const int seq = ++renderSeq;
    const QString key = parallelShelfHoldName(cid).left(24);
    const QString prefix = QDir(dir).filePath(
        QStringLiteral("ppm-%1-%2-%3")
            .arg(key.isEmpty() ? QStringLiteral("page") : key,
                 QString::number(qMax(0, page)),
                 QString::number(seq)));
    const QString stem = QFileInfo(prefix).fileName();
    auto cleanupTemps = [&](const QString &keep = QString()) {
        const QStringList leftover = QDir(dir).entryList(
            QStringList() << (stem + QLatin1String(".png"))
                          << (stem + QLatin1String("-*.png")),
            QDir::Files);
        for (const QString &name : leftover) {
            const QString p = QDir(dir).filePath(name);
            if (p != keep && p != dest && p != live && p != sized && p != r150)
                QFile::remove(p);
        }
    };
    int dpi = 150;
    const int have150 = parallelShelfPngPixelWidth(r150);
    if (have150 > 0 && wantWidth > have150)
        dpi = qMax(150, int(qRound(150.0 * double(wantWidth) / double(have150))));
    const QDeadlineTimer until = parallelShelfDrawTime();
    auto run = [&](const QString &rawBin, bool single) -> bool {
        const QString bin = parallelShelfPreparePdftoppm(rawBin);
        if (bin.isEmpty())
            return false;
        QStringList args;
        args << QStringLiteral("-f") << QString::number(page + 1)
             << QStringLiteral("-l") << QString::number(page + 1)
             << QStringLiteral("-r") << QString::number(dpi);
        if (dpi > 150)
            args << QStringLiteral("-scale-to-x") << QString::number(wantWidth);
        args << resolvedPdf;
        return single ? parallelShelfDrawPng(bin, args, prefix, until)
                      : parallelShelfRunTool(bin, QStringList(QStringLiteral("-png")) + parallelShelfDrawLimit()
                                                      + args + QStringList(prefix), until);
    };
    bool ran = false;
    for (const QString &raw : present) {
        if (run(raw, true) || run(raw, false)) {
            ran = true;
            break;
        }
    }
    if (!ran) {
        cleanupTemps();
        return QString();
    }

    QString got = prefix + QStringLiteral(".png");
    if (!QFile::exists(got))
        got = prefix + QStringLiteral("-") + QString::number(page + 1)
                + QStringLiteral(".png");
    if (!QFile::exists(got)) {
        const QStringList matches = QDir(dir).entryList(
                    QStringList() << (stem + QLatin1String(".png"))
                                  << (stem + QLatin1String("-*.png")),
                    QDir::Files);
        if (matches.isEmpty())
            return QString();
        got = QDir(dir).filePath(matches.first());
    }
    if (got != dest) {
        QFile::remove(dest);
        if (!QFile::rename(got, dest)) {
            if (!QFile::copy(got, dest)) {
                QFile::remove(got);
                cleanupTemps();
                return QString();
            }
            QFile::remove(got);
        }
    }
    cleanupTemps();
    if (!parallelShelfPngReady(dest)) {
        QFile::remove(dest);
        return QString();
    }
    parallelShelfKeepPngCopy(dest, sized);
    parallelShelfKeepPngCopy(dest, r150);
    parallelShelfKeepPngCopy(dest, live);
    return parallelShelfPngReady(sized) ? sized : dest;
}

inline QString parallelShelfRenderPage(const QString &rawCid, int page, int width,
                                      const QString &destHint = QString())
{
    const QString cid = rawCid.trimmed();
    if (cid.isEmpty() || page < 0)
        return QString();

    const QString trimmedDest = destHint.trimmed();
    QString targetDest;
    bool targetIsView = false;
    if (!trimmedDest.isEmpty()) {
        if (parallelShelfAllowDiskWrite(trimmedDest)) {
            targetDest = parallelShelfResolvePath(trimmedDest);
        } else if (parallelShelfIsViewPngPath(trimmedDest)) {
            if (!parallelShelfLegacyViewWriteEnabled())
                return QString();
            targetDest = parallelShelfResolvePath(trimmedDest);
            targetIsView = true;
            // If this page PNG already exists and is a valid PNG in the view dir,
            // return it without overwriting.
            if (parallelShelfPngReady(targetDest))
                return targetDest;
            // Never overwrite an existing/shipped file in the view dir.
            if (!parallelShelfAllowViewPngWrite(trimmedDest))
                return QString();
        } else {
            return QString();
        }
        if (targetDest.isEmpty())
            return QString();
    }

    const int wantWidth = parallelShelfHonorWidth(width);
    const QString cached = parallelShelfPagePngPathWidth(cid, page, wantWidth);
    if (cached.isEmpty())
        return QString();

    QString readyCache;
    if (parallelShelfPngReady(cached) && parallelShelfPngPixelWidth(cached) >= 700) {
        readyCache = cached;
    } else {
        const QString pdf = parallelShelfPdfForCid(cid);
        if (pdf.isEmpty())
            return QString();
        readyCache = parallelShelfRasterPng(cid, pdf, page, wantWidth);
        if (readyCache.isEmpty() || !parallelShelfPngReady(readyCache))
            return QString();
    }

    if (targetDest.isEmpty() || targetDest == readyCache)
        return readyCache;
    // The page is already there (asked for again): no copy.
    if (!targetIsView && parallelShelfSamePngThere(readyCache, targetDest))
        return targetDest;

    if (targetIsView) {
        if (!parallelShelfCopyNewFile(readyCache, targetDest))
            return QString();
        return parallelShelfPngReady(targetDest) ? targetDest : QString();
    }

    if (!parallelShelfCopyFile(readyCache, targetDest))
        return QString();
    return parallelShelfPngReady(targetDest) ? targetDest : QString();
}

// Basecamp 0.4.1+: render (or reuse the cached PNG in core's own data dir) and
// return it as a PNG data URL for QML SandboxImages.sourceFor(). Never writes
// into the plugin install folder and enforces the 6 MB sandbox image cap.
inline QString parallelShelfRenderPageDataUrl(const QString &rawCid, int page, int width,
                                              QString *errorOut = nullptr)
{
    const QString cid = rawCid.trimmed();
    if (cid.isEmpty() || page < 0)
        return QString();

    const int wantWidth = parallelShelfHonorWidth(width);
    const QString pagePng = parallelShelfPagePngPathWidth(cid, page, wantWidth);
    const QString livePng = parallelShelfPagePngPath(cid, page);
    const bool haveCache = (parallelShelfPngReady(pagePng) && parallelShelfPngPixelWidth(pagePng) >= 700)
            || (parallelShelfPngReady(livePng) && parallelShelfPngPixelWidth(livePng) >= 700);
    if (!haveCache && parallelShelfPdfForCid(cid).isEmpty()) {
        if (errorOut)
            *errorOut = QStringLiteral("No local copy of this book.");
        return QString();
    }

    const QString cached = parallelShelfRenderPage(cid, page, wantWidth, QString());
    if (cached.isEmpty())
        return QString();

    const QString resolved = parallelShelfResolvePath(cached);
    if (resolved.isEmpty()
            || !parallelShelfIsInsideAppFolder(resolved)
            || parallelShelfIsInsideInstallDir(resolved)
            || !parallelShelfPngReady(resolved))
        return QString();

    const qint64 sz = parallelShelfFileSize(resolved);
    if (sz < 32)
        return QString();
    if (sz > kParallelShelfMaxSandboxImageBytes) {
        if (errorOut)
            *errorOut = QStringLiteral("Page image exceeds the 6 MB display limit.");
        return QString();
    }

    QFile f(resolved);
    if (!f.open(QIODevice::ReadOnly))
        return QString();
    const QByteArray bytes = f.read(kParallelShelfMaxSandboxImageBytes + 1);
    f.close();
    if (bytes.size() > kParallelShelfMaxSandboxImageBytes) {
        if (errorOut)
            *errorOut = QStringLiteral("Page image exceeds the 6 MB display limit.");
        return QString();
    }
    if (bytes.size() < 32 || !bytes.startsWith("\x89PNG"))
        return QString();

    return QStringLiteral("data:image/png;base64,") + QString::fromLatin1(bytes.toBase64());
}

inline int parallelShelfCountPdfPageTokens(const QByteArray &data)
{
    int n = 0;
    const int len = data.size();
    const char *s = data.constData();
    int i = 0;
    while (i < len) {
        const char *hit = static_cast<const char *>(std::memchr(s + i, '/', size_t(len - i)));
        if (!hit)
            break;
        const int at = int(hit - s);
        if (at + 5 > len || std::memcmp(s + at, "/Type", 5) != 0) {
            i = at + 1;
            continue;
        }
        int j = at + 5;
        while (j < len && (s[j] == ' ' || s[j] == '\t' || s[j] == '\n' || s[j] == '\r'))
            ++j;
        if (j >= len || s[j] != '/') {
            i = at + 5;
            continue;
        }
        ++j;
        if (j + 5 <= len && std::memcmp(s + j, "Pages", 5) == 0) {
            i = j + 5;
            continue;
        }
        if (j + 4 <= len && std::memcmp(s + j, "Page", 4) == 0) {
            ++n;
            i = j + 4;
            continue;
        }
        i = at + 5;
    }
    return n;
}

inline int parallelShelfPdfPageCount(const QString &rawCid, const QString &rawPath = QString())
{
    QString target;
    const QString trimmedPath = rawPath.trimmed();
    if (!trimmedPath.isEmpty() && parallelShelfAllowDiskRead(trimmedPath))
        target = parallelShelfResolvePath(trimmedPath);
    if (target.isEmpty()) {
        const QString cid = rawCid.trimmed();
        if (!cid.isEmpty())
            target = parallelShelfPdfForCid(cid);
    }
    if (target.isEmpty() || !parallelShelfAllowDiskRead(target))
        return 0;

    QFile f(target);
    if (!f.open(QIODevice::ReadOnly))
        return 0;

    QByteArray tail;
    int pages = 0;
    bool first = true;
    qint64 totalRead = 0;
    for (;;) {
        const QByteArray chunk = f.read(65536);
        if (chunk.isEmpty())
            break;
        if (first) {
            first = false;
            if (!chunk.startsWith("%PDF-"))
                return 0;
        }
        const QByteArray combined = tail + chunk;
        const int combinedCount = parallelShelfCountPdfPageTokens(combined);
        const int tailCount = parallelShelfCountPdfPageTokens(tail);
        pages += (combinedCount - tailCount);
        tail = combined.right(24);
        totalRead += chunk.size();
        if (totalRead > kParallelShelfMaxBufferBytes)
            break;
    }
    if (first)
        return 0;
    return pages > 0 ? pages : 1;
}

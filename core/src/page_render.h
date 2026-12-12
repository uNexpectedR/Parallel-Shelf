#pragma once

#include "file_read.h"
#include "path_guard.h"

#include <QByteArray>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileDevice>
#include <QFileInfo>
#include <QProcess>
#include <QProcessEnvironment>
#include <QStandardPaths>
#include <QStringList>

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

inline QStringList parallelShelfPdftotextRelatives()
{
    return parallelShelfPopplerRelatives(QStringLiteral("pdftotext"));
}

inline QStringList parallelShelfPdfinfoRelatives()
{
    return parallelShelfPopplerRelatives(QStringLiteral("pdfinfo"));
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

inline QString parallelShelfPagePngPath(const QString &cid, int page)
{
    const QString dir = parallelShelfCacheDir();
    if (dir.isEmpty() || dir.at(0) != QLatin1Char('/') || !parallelShelfAllowMkdir(dir))
        return QString();
    QString key;
    for (int i = 0; i < cid.size() && key.size() < 40; ++i) {
        const QChar c = cid.at(i);
        if (c.isLetterOrNumber() || c == QLatin1Char('-') || c == QLatin1Char('_'))
            key += c;
    }
    if (key.isEmpty())
        key = QStringLiteral("page");
    const QString out = QDir(dir).filePath(QStringLiteral("%1-p%2.png").arg(key, QString::number(qMax(0, page))));
    if (!parallelShelfAllowDiskWrite(out))
        return QString();
    QDir().mkpath(dir);
    return parallelShelfResolvePath(out);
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
        for (const QString &r : rel)
            parallelShelfAddPpm(bins, dir.filePath(r));
        if (!dir.cdUp())
            break;
    }
}

inline void parallelShelfCollectPdftoppm(QStringList *bins, const QDir &start)
{
    parallelShelfCollectPoppler(bins, start, QStringLiteral("pdftoppm"));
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

inline QString parallelShelfRasterPng(const QString &cid, const QString &pdf, int page, int width)
{
    Q_UNUSED(width);
    if (!parallelShelfAllowDiskRead(pdf))
        return QString();
    const QString resolvedPdf = parallelShelfResolvePath(pdf);
    if (resolvedPdf.isEmpty())
        return QString();
    const QString dest = parallelShelfPagePngPath(cid, page);
    if (dest.isEmpty() || !parallelShelfAllowDiskWrite(dest))
        return QString();
    if (parallelShelfPngReady(dest))
        return dest;

    const QStringList cands = parallelShelfPdftoppmCandidates();
    QStringList present;
    for (const QString &c : cands) {
        if (parallelShelfPpmLooksPresent(c))
            present << QFileInfo(c).absoluteFilePath();
    }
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
            if (p != keep && p != dest)
                QFile::remove(p);
        }
    };
    const int dpi = 72;
    auto run = [&](const QString &rawBin, bool single) -> bool {
        const QString bin = parallelShelfPreparePdftoppm(rawBin);
        if (bin.isEmpty())
            return false;
        QProcess proc;
        QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
        // Only the bin/ dir (pdftoppm + its dylibs). Do not add the plugin
        // directory — that re-exposes poppler on logoscore's load path.
        const QString libdir = QFileInfo(bin).absolutePath();
        env.insert(QStringLiteral("LD_LIBRARY_PATH"), libdir);
        env.insert(QStringLiteral("DYLD_LIBRARY_PATH"), libdir);
        env.insert(QStringLiteral("DYLD_FALLBACK_LIBRARY_PATH"), libdir);
        proc.setProcessEnvironment(env);
        QStringList args;
        args << QStringLiteral("-png");
        if (single)
            args << QStringLiteral("-singlefile");
        args << QStringLiteral("-f") << QString::number(page + 1)
             << QStringLiteral("-l") << QString::number(page + 1)
             << QStringLiteral("-r") << QString::number(dpi)
             << resolvedPdf
             << prefix;
        proc.start(bin, args);
        if (!proc.waitForStarted(2000)) {
            parallelShelfKillProc(&proc);
            return false;
        }
        if (!proc.waitForFinished(8000)) {
            parallelShelfKillProc(&proc);
            return false;
        }
        return proc.exitStatus() == QProcess::NormalExit && proc.exitCode() == 0;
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
    return dest;
}

inline constexpr qint64 kParallelShelfMaxSandboxImageBytes = qint64(6) * 1024 * 1024;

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

    const QString cached = parallelShelfPagePngPath(cid, page);
    if (cached.isEmpty())
        return QString();

    QString readyCache;
    if (parallelShelfPngReady(cached)) {
        readyCache = cached;
    } else {
        const QString pdf = parallelShelfPdfForCid(cid);
        if (pdf.isEmpty())
            return QString();
        readyCache = parallelShelfRasterPng(cid, pdf, page, qBound(400, width, 800));
        if (readyCache.isEmpty() || !parallelShelfPngReady(readyCache))
            return QString();
    }

    if (targetDest.isEmpty() || targetDest == readyCache)
        return readyCache;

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

    const QString pagePng = parallelShelfPagePngPath(cid, page);
    if ((pagePng.isEmpty() || !parallelShelfPngReady(pagePng))
            && parallelShelfPdfForCid(cid).isEmpty()) {
        if (errorOut)
            *errorOut = QStringLiteral("No local copy of this book.");
        return QString();
    }

    const QString cached = parallelShelfRenderPage(cid, page, qBound(400, width, 800), QString());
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

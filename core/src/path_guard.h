#pragma once

#include <QByteArray>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QMutex>
#include <QMutexLocker>
#include <QStandardPaths>
#include <QString>
#include <QStringList>

#include <cstring>

#if defined(Q_OS_UNIX)
#include <dlfcn.h>
#include <pwd.h>
#include <sys/stat.h>
#include <unistd.h>
#endif
#if defined(Q_OS_MACOS)
#include <mach-o/dyld.h>
#endif

// Lives in this core dylib's data, not logoscore. Taking the address of an
// inline empty function was inlined away on Mac 0.44.0, so dladdr pointed at
// the host and sibling/module paths were never found.
inline const void *parallelShelfPluginAnchor()
{
    static volatile int k = 45;
    return const_cast<int *>(&k);
}

// Test-only hooks (never exposed via ParallelShelfCoreImpl RPC).
inline QMutex &parallelShelfGuardTestMutex()
{
    static QMutex mutex;
    return mutex;
}

inline QString &parallelShelfCoreBinaryOverrideRef()
{
    static QString path;
    return path;
}

inline QString &parallelShelfViewDirOverrideRef()
{
    static QString dir;
    return dir;
}

inline void parallelShelfSetCoreBinaryForTest(const QString &path)
{
    QMutexLocker lock(&parallelShelfGuardTestMutex());
    parallelShelfCoreBinaryOverrideRef() = path;
}

inline void parallelShelfSetViewDirForTest(const QString &dir)
{
    QMutexLocker lock(&parallelShelfGuardTestMutex());
    parallelShelfViewDirOverrideRef() = dir;
}

inline bool &parallelShelfForceEmptyAppFoldersForTestRef()
{
    static bool force = false;
    return force;
}

inline void parallelShelfSetForceEmptyAppFoldersForTest(bool force)
{
    QMutexLocker lock(&parallelShelfGuardTestMutex());
    parallelShelfForceEmptyAppFoldersForTestRef() = force;
}

// Basecamp 0.4.1 hashes every file in plugins/parallel_shelf/ and refuses to
// load the app on next start if anything there changed. Refuse view-dir PNG
// writes by default; older Basecamp QML (without SandboxImages) explicitly
// enables legacy view writes before requesting a view-dir render.
inline bool &parallelShelfLegacyViewWriteRef()
{
    static bool allow = false;
    return allow;
}

inline bool parallelShelfLegacyViewWriteEnabled()
{
    QMutexLocker lock(&parallelShelfGuardTestMutex());
    return parallelShelfLegacyViewWriteRef();
}

inline void parallelShelfSetLegacyViewWrite(bool allow)
{
    QMutexLocker lock(&parallelShelfGuardTestMutex());
    parallelShelfLegacyViewWriteRef() = allow;
}

// QFile in the Logos host process (parallel_shelf_core), not in QmlSandbox.
inline QString parallelShelfPath(const QString &raw)
{
    if (raw.contains(QChar(0)))
        return QString();
    QString path = raw.trimmed();
    if (path.startsWith(QLatin1String("file://"), Qt::CaseInsensitive)) {
        path = path.mid(7);
        if (path.startsWith(QLatin1String("localhost/"), Qt::CaseInsensitive))
            path = path.mid(9);
        if (!path.startsWith(QLatin1Char('/')))
            path.prepend(QLatin1Char('/'));
    }
    return path;
}

inline bool parallelShelfIsMemory(const QString &path)
{
    return !path.contains(QChar(0)) && path.startsWith(QLatin1String("memory:"));
}

// Mac Storage cannot write a file sitting in global /tmp. Skip that root
// and keep looking; fetchDest must still return a path.
inline bool parallelShelfIsGlobalTmp(const QString &dir)
{
    QString abs = QDir(dir).absolutePath();
    while (abs.endsWith(QLatin1Char('/')) && abs.size() > 1)
        abs.chop(1);
    if (abs == QLatin1String("/tmp") || abs == QLatin1String("/private/tmp")
            || abs == QLatin1String("/var/tmp") || abs == QLatin1String("/private/var/tmp"))
        return true;
    if (abs.startsWith(QLatin1String("/tmp/"))
            || abs.startsWith(QLatin1String("/private/tmp/"))
            || abs.startsWith(QLatin1String("/var/tmp/"))
            || abs.startsWith(QLatin1String("/private/var/tmp/")))
        return true;
    return false;
}

inline bool parallelShelfIsBareTmpRoot(const QString &dir)
{
    QString abs = dir;
    while (abs.endsWith(QLatin1Char('/')) && abs.size() > 1)
        abs.chop(1);
    return abs == QLatin1String("/tmp")
        || abs == QLatin1String("/private/tmp")
        || abs == QLatin1String("/var/tmp")
        || abs == QLatin1String("/private/var/tmp");
}

// Mac Offscreen / a helper with HOME=/tmp still has a real account home.
inline QString parallelShelfUnixHome()
{
    auto take = [](const QString &raw) {
        QString p = raw.trimmed();
        if (p.isEmpty() || p.contains(QChar(0)) || p.at(0) != QLatin1Char('/')
                || parallelShelfIsGlobalTmp(p))
            return QString();
        return QDir(p).absolutePath();
    };
    const QString fromEnv = take(QString::fromLocal8Bit(qgetenv("HOME")));
    if (!fromEnv.isEmpty())
        return fromEnv;
    const QString user = QString::fromLocal8Bit(qgetenv("USER"));
    if (!user.isEmpty() && !user.contains(QLatin1Char('/'))) {
        const QString mac = take(QStringLiteral("/Users/") + user);
        if (!mac.isEmpty() && QFileInfo(mac).isDir())
            return mac;
        const QString lin = take(QStringLiteral("/home/") + user);
        if (!lin.isEmpty() && QFileInfo(lin).isDir())
            return lin;
    }
#if defined(Q_OS_UNIX)
    struct passwd *pw = getpwuid(getuid());
    if (pw && pw->pw_dir)
        return take(QString::fromLocal8Bit(pw->pw_dir));
#endif
    return take(QDir::homePath());
}

// Canonical user home for read-guard checks. Honors a dedicated temporary HOME
// (e.g. /tmp/ps-test-XXXX in tests), while rejecting bare /, /tmp, /var/tmp.
inline QString parallelShelfGuardHome()
{
    auto canonicalHome = [](const QString &raw) -> QString {
        const QString p = raw.trimmed();
        if (p.isEmpty() || p.contains(QChar(0)) || p.at(0) != QLatin1Char('/'))
            return QString();
        const QFileInfo fi(p);
        const QString canon = fi.canonicalFilePath();
        if (canon.isEmpty() || canon == QLatin1String("/") || !fi.isDir())
            return QString();
        if (parallelShelfIsBareTmpRoot(canon) || parallelShelfIsBareTmpRoot(p))
            return QString();
        return canon;
    };
    const QString fromEnv = canonicalHome(QString::fromLocal8Bit(qgetenv("HOME")));
    if (!fromEnv.isEmpty())
        return fromEnv;
    return canonicalHome(parallelShelfUnixHome());
}

inline QString parallelShelfDetectCoreBinaryPath()
{
    {
        QMutexLocker lock(&parallelShelfGuardTestMutex());
        if (!parallelShelfCoreBinaryOverrideRef().isEmpty())
            return parallelShelfCoreBinaryOverrideRef();
    }
#if defined(Q_OS_UNIX)
    Dl_info info;
    info.dli_fname = nullptr;
    info.dli_fbase = nullptr;
    info.dli_sname = nullptr;
    info.dli_saddr = nullptr;
    if (dladdr(parallelShelfPluginAnchor(), &info)
            && info.dli_fname && info.dli_fname[0]) {
        const QString p = QString::fromLocal8Bit(info.dli_fname);
        if (!p.startsWith(QLatin1String("@"))) {
            QFileInfo fi(p);
            if (!fi.isAbsolute()) {
                const QString app = QCoreApplication::applicationDirPath();
                if (!app.isEmpty())
                    fi = QFileInfo(QDir(app).filePath(p));
            }
            const QString canon = fi.canonicalFilePath();
            if (!canon.isEmpty())
                return canon;
        }
    }
#endif
#if defined(Q_OS_MACOS)
    const uint32_t nimg = _dyld_image_count();
    for (uint32_t i = 0; i < nimg; ++i) {
        const char *name = _dyld_get_image_name(i);
        if (!name || !name[0])
            continue;
        if (!std::strstr(name, "parallel_shelf_core_plugin"))
            continue;
        const QString canon = QFileInfo(QString::fromLocal8Bit(name)).canonicalFilePath();
        if (!canon.isEmpty())
            return canon;
    }
#endif
    return QString();
}

// Derive the Basecamp install root (<root>) strictly from the core module's
// own binary location: <root>/modules/parallel_shelf_core/... -> <root>.
inline QString parallelShelfBasecampRootFromCore(const QString &coreBinaryPath)
{
    if (coreBinaryPath.isEmpty() || coreBinaryPath.contains(QChar(0)))
        return QString();
    const QFileInfo fi(coreBinaryPath);
    QString cur = fi.canonicalFilePath();
    if (cur.isEmpty())
        cur = fi.absoluteFilePath();
    if (cur.isEmpty() || !cur.startsWith(QLatin1Char('/')))
        return QString();
    QDir dir = QFileInfo(cur).isDir() ? QDir(cur) : QFileInfo(cur).absoluteDir();
    for (int i = 0; i < 8; ++i) {
        const QString name = dir.dirName();
        QDir parent = dir;
        if (!parent.cdUp())
            break;
        if (name == QLatin1String("parallel_shelf_core")
                && parent.dirName() == QLatin1String("modules")) {
            QDir root = parent;
            if (root.cdUp()) {
                const QString canonRoot = QFileInfo(root.absolutePath()).canonicalFilePath();
                if (!canonRoot.isEmpty() && canonRoot != QLatin1String("/")
                        && !parallelShelfIsBareTmpRoot(canonRoot))
                    return canonRoot;
            }
        }
        dir = parent;
    }
    return QString();
}

inline QString parallelShelfBasecampRoot()
{
    return parallelShelfBasecampRootFromCore(parallelShelfDetectCoreBinaryPath());
}

inline QString parallelShelfModuleDataRoot()
{
    const QString root = parallelShelfBasecampRoot();
    if (root.isEmpty() || parallelShelfIsGlobalTmp(root))
        return QString();
    return QDir(root).filePath(QStringLiteral("module_data/parallel_shelf_core"));
}

// AppImage runtime mounts live under /tmp/.mount_* (or /private/tmp/.mount_*).
inline bool parallelShelfIsAppImageMount(const QString &resolved)
{
    if (resolved.isEmpty() || !resolved.startsWith(QLatin1Char('/')))
        return false;
    return resolved.startsWith(QLatin1String("/tmp/.mount_"))
        || resolved.startsWith(QLatin1String("/private/tmp/.mount_"));
}

// Refuse writes under any Basecamp /plugins/ or /modules/ directory on any
// platform (Linux ~/.local/share/Logos/..., macOS ~/Library/Application Support/Logos/...,
// AppData, /usr, /opt, /Applications, or the detected Basecamp install root),
// while still allowing sibling module_data/.
inline bool parallelShelfIsBasecampInstallSubpath(const QString &resolved)
{
    if (resolved.isEmpty() || !resolved.startsWith(QLatin1Char('/')))
        return false;
    const QString withSlash = resolved.endsWith(QLatin1Char('/'))
        ? resolved : (resolved + QLatin1Char('/'));
    const QString root = parallelShelfBasecampRoot();
    if (!root.isEmpty() && root.startsWith(QLatin1Char('/')) && root != QLatin1String("/")) {
        const QString rootSlash = root.endsWith(QLatin1Char('/')) ? root : (root + QLatin1Char('/'));
        if (withSlash.startsWith(rootSlash + QLatin1String("plugins/"))
                || withSlash.startsWith(rootSlash + QLatin1String("modules/")))
            return true;
    }
    const int idxPlugins = withSlash.indexOf(QLatin1String("/plugins/"));
    const int idxModules = withSlash.indexOf(QLatin1String("/modules/"));
    const int idx = (idxPlugins >= 0 && idxModules >= 0)
        ? (idxPlugins < idxModules ? idxPlugins : idxModules)
        : (idxPlugins >= 0 ? idxPlugins : idxModules);
    if (idx < 0)
        return false;
    const QString prefix = withSlash.left(idx + 1).toLower();
    return prefix.contains(QLatin1String("/logosbasecamp/"))
        || prefix.contains(QLatin1String("/logos/"))
        || prefix.contains(QLatin1String("/.local/share/"))
        || prefix.contains(QLatin1String("/library/application support/"))
        || prefix.contains(QLatin1String("/appdata/"))
        || prefix.startsWith(QLatin1String("/usr/"))
        || prefix.startsWith(QLatin1String("/opt/"))
        || prefix.startsWith(QLatin1String("/applications/"));
}

inline QString parallelShelfJoinCache(const QString &root)
{
    if (root.trimmed().isEmpty() || root.contains(QChar(0)))
        return QString();
    QString abs = QDir(root.trimmed()).absolutePath();
    while (abs.endsWith(QLatin1Char('/')) && abs.size() > 1)
        abs.chop(1);
    if (abs.isEmpty() || abs == QLatin1String("/"))
        return QString();
    if (QFileInfo(abs).fileName() == QLatin1String("parallel-shelf")) {
        const QString home = QDir::homePath();
        const QString cwd = QDir::currentPath();
        if (abs != home && abs != cwd)
            return abs;
    }
    return QDir(abs).filePath(QStringLiteral("parallel-shelf"));
}

inline QString parallelShelfTryRoot(const QString &root, bool skipGlobalTmp)
{
    if (root.trimmed().isEmpty())
        return QString();
    if (skipGlobalTmp && parallelShelfIsGlobalTmp(root))
        return QString();
    const QString dir = parallelShelfJoinCache(root);
    if (dir.isEmpty())
        return QString();
    if (parallelShelfIsAppImageMount(dir) || parallelShelfIsBasecampInstallSubpath(dir))
        return QString();
    QDir().mkpath(dir);
    return dir;
}

inline bool parallelShelfCanWriteDir(const QString &dir)
{
    if (dir.isEmpty() || dir.at(0) != QLatin1Char('/') || parallelShelfIsGlobalTmp(dir)
            || parallelShelfIsAppImageMount(dir) || parallelShelfIsBasecampInstallSubpath(dir))
        return false;
    QDir().mkpath(dir);
    if (!QFileInfo(dir).isDir())
        return false;
    const QString probe = QDir(dir).filePath(QStringLiteral(".ps-write"));
    QFile file(probe);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return false;
    const bool ok = file.write("ok") == 2;
    file.close();
    QFile::remove(probe);
    return ok;
}

inline bool parallelShelfIsStandardAppRoot(const QString &canonDir)
{
    const QString home = parallelShelfUnixHome();
    const QString guardHome = parallelShelfGuardHome();
    QStringList bases;
    const QStandardPaths::StandardLocation locs[] = {
        QStandardPaths::CacheLocation,
        QStandardPaths::GenericCacheLocation,
        QStandardPaths::AppDataLocation,
        QStandardPaths::AppLocalDataLocation,
        QStandardPaths::GenericDataLocation
    };
    for (QStandardPaths::StandardLocation loc : locs) {
        const QString p = QStandardPaths::writableLocation(loc);
        if (!p.isEmpty()) {
            const QString c = QFileInfo(p).canonicalFilePath();
            if (!c.isEmpty() && !bases.contains(c))
                bases << c;
        }
    }
    auto addSub = [&](const QString &h) {
        if (h.isEmpty())
            return;
        const char *subs[] = {
            "Library/Caches",
            "Library/Application Support",
            ".cache",
            ".local/share"
        };
        for (const char *s : subs) {
            const QString c = QFileInfo(QDir(h).filePath(QString::fromLatin1(s))).canonicalFilePath();
            if (!c.isEmpty() && !bases.contains(c))
                bases << c;
        }
    };
    addSub(home);
    if (guardHome != home)
        addSub(guardHome);
    const QString modData = parallelShelfModuleDataRoot();
    if (!modData.isEmpty()) {
        const QString c = QFileInfo(modData).canonicalFilePath();
        if (!c.isEmpty() && !bases.contains(c))
            bases << c;
    }
    for (const QString &b : bases) {
        if (canonDir == b)
            continue;
        const QString prefix = b.endsWith(QLatin1Char('/')) ? b : (b + QLatin1Char('/'));
        if (canonDir.startsWith(prefix))
            return true;
    }
    return false;
}

inline bool parallelShelfIsOwnAppEntry(const QString &name)
{
    if (name == QLatin1String(".ps-write")
            || name == QLatin1String(".DS_Store")
            || name == QLatin1String("pdftoppm-bin"))
        return true;
    if (name.startsWith(QLatin1String("parallel-shelf-")))
        return true;
    if ((name.startsWith(QLatin1String("ppm-"))
             || name.startsWith(QLatin1String("page-")))
            && name.endsWith(QLatin1String(".png")))
        return true;
    if (name.endsWith(QLatin1String(".png")) && name.contains(QLatin1String("-p")))
        return true;
    return false;
}

// An app folder must be a dedicated Parallel Shelf directory, never bare home,
// QDir::currentPath(), /, /tmp, or a folder containing unrelated files.
inline bool parallelShelfIsValidAppFolder(const QString &rawDir)
{
    if (rawDir.isEmpty() || rawDir.contains(QChar(0)))
        return false;
    const QFileInfo fi(rawDir);
    const QString canon = fi.canonicalFilePath();
    if (canon.isEmpty() || !canon.startsWith(QLatin1Char('/'))
            || canon == QLatin1String("/") || !fi.isDir())
        return false;
    if (parallelShelfIsGlobalTmp(canon) || parallelShelfIsGlobalTmp(rawDir)
            || parallelShelfIsAppImageMount(canon) || parallelShelfIsAppImageMount(rawDir)
            || parallelShelfIsBasecampInstallSubpath(canon)
            || parallelShelfIsBasecampInstallSubpath(rawDir))
        return false;
    if (QFileInfo(canon).fileName() != QLatin1String("parallel-shelf"))
        return false;

    const QString cwdCanon = QFileInfo(QDir::currentPath()).canonicalFilePath();
    if (!cwdCanon.isEmpty() && canon == cwdCanon)
        return false;
    const QString homes[] = {
        parallelShelfGuardHome(),
        QFileInfo(parallelShelfUnixHome()).canonicalFilePath(),
        QFileInfo(QDir::homePath()).canonicalFilePath()
    };
    for (const QString &h : homes) {
        if (!h.isEmpty() && canon == h)
            return false;
    }

    const QDir d(canon);
    const char *repoMarkers[] = {
        ".git", "flake.nix", "CMakeLists.txt", "metadata.json", "Makefile", "package.json"
    };
    for (const char *m : repoMarkers) {
        if (QFileInfo::exists(d.filePath(QString::fromLatin1(m))))
            return false;
    }

    if (!parallelShelfIsStandardAppRoot(canon)) {
        const QStringList entries = d.entryList(
            QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System);
        for (const QString &entry : entries) {
            if (!parallelShelfIsOwnAppEntry(entry))
                return false;
        }
    }
    return true;
}

inline QString parallelShelfPickDir(const QString &root)
{
    const QString dir = parallelShelfTryRoot(root, true);
    if (parallelShelfIsValidAppFolder(dir) && parallelShelfCanWriteDir(dir))
        return dir;
    return QString();
}

inline QString parallelShelfCacheDir()
{
    const QString home = parallelShelfUnixHome();
    const QString modData = parallelShelfModuleDataRoot();
    const QString candidates[] = {
        modData,
        QStandardPaths::writableLocation(QStandardPaths::CacheLocation),
        QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation),
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation),
        QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation),
        QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation),
        QStandardPaths::writableLocation(QStandardPaths::TempLocation),
#if defined(Q_OS_MACOS)
        home.isEmpty() ? QString() : QDir(home).filePath(QStringLiteral("Library/Caches")),
        home.isEmpty() ? QString() : QDir(home).filePath(QStringLiteral("Library/Application Support")),
        home.isEmpty() ? QString() : QDir(home).filePath(QStringLiteral(".cache")),
        home.isEmpty() ? QString() : QDir(home).filePath(QStringLiteral(".local/share")),
#else
        home.isEmpty() ? QString() : QDir(home).filePath(QStringLiteral(".cache")),
        home.isEmpty() ? QString() : QDir(home).filePath(QStringLiteral(".local/share")),
        home.isEmpty() ? QString() : QDir(home).filePath(QStringLiteral("Library/Caches")),
        home.isEmpty() ? QString() : QDir(home).filePath(QStringLiteral("Library/Application Support")),
#endif
        QStandardPaths::writableLocation(QStandardPaths::HomeLocation),
        home
    };
    for (const QString &root : candidates) {
        const QString dir = parallelShelfPickDir(root);
        if (!dir.isEmpty())
            return dir;
    }
    return QString();
}

// Muster swarmWorkDir: instance persistence / AppData, never global /tmp
// and never Cache (Mac wipes Cache across Basecamp restarts).
inline QString parallelShelfWorkDir()
{
    const QString home = parallelShelfUnixHome();
    const QString modData = parallelShelfModuleDataRoot();
    const QString candidates[] = {
        modData,
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation),
        QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation),
        QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation),
        QStandardPaths::writableLocation(QStandardPaths::CacheLocation),
        QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation),
#if defined(Q_OS_MACOS)
        home.isEmpty() ? QString() : QDir(home).filePath(QStringLiteral("Library/Application Support")),
        home.isEmpty() ? QString() : QDir(home).filePath(QStringLiteral(".local/share")),
        home.isEmpty() ? QString() : QDir(home).filePath(QStringLiteral("Library/Caches")),
        home.isEmpty() ? QString() : QDir(home).filePath(QStringLiteral(".cache")),
#else
        home.isEmpty() ? QString() : QDir(home).filePath(QStringLiteral(".local/share")),
        home.isEmpty() ? QString() : QDir(home).filePath(QStringLiteral(".cache")),
        home.isEmpty() ? QString() : QDir(home).filePath(QStringLiteral("Library/Application Support")),
        home.isEmpty() ? QString() : QDir(home).filePath(QStringLiteral("Library/Caches")),
#endif
        home
    };
    for (const QString &root : candidates) {
        const QString dir = parallelShelfPickDir(root);
        if (!dir.isEmpty())
            return dir;
    }
    return parallelShelfCacheDir();
}

inline QString parallelShelfAppFoldersEnvKey()
{
    const QString org = QCoreApplication::instance()
        ? QCoreApplication::organizationName() : QString();
    const QString app = QCoreApplication::instance()
        ? QCoreApplication::applicationName() : QString();
    return QString::fromLocal8Bit(qgetenv("HOME"))
        + QLatin1Char('\n') + QString::fromLocal8Bit(qgetenv("XDG_CACHE_HOME"))
        + QLatin1Char('\n') + QString::fromLocal8Bit(qgetenv("XDG_DATA_HOME"))
        + QLatin1Char('\n') + QString::fromLocal8Bit(qgetenv("TMPDIR"))
        + QLatin1Char('\n') + org
        + QLatin1Char('\n') + app
        + QLatin1Char('\n') + parallelShelfDetectCoreBinaryPath();
}

// App folders = canonicalized parallelShelfCacheDir() and parallelShelfWorkDir(),
// each ending with '/' so prefix checks cannot match sibling names.
inline QStringList parallelShelfAppFolders()
{
    struct Cache {
        QMutex mutex;
        bool ready = false;
        QString key;
        QStringList dirs;
    };
    static Cache cache;

    const QString envKey = parallelShelfAppFoldersEnvKey();
    {
        QMutexLocker lock(&cache.mutex);
        if (cache.ready && cache.key == envKey && !cache.dirs.isEmpty())
            return cache.dirs;
    }

    QStringList computed;
    bool forceEmpty = false;
    {
        QMutexLocker lock(&parallelShelfGuardTestMutex());
        forceEmpty = parallelShelfForceEmptyAppFoldersForTestRef();
    }
    if (!forceEmpty) {
        auto addDir = [&](const QString &raw) {
            if (!parallelShelfIsValidAppFolder(raw))
                return;
            QString canon = QFileInfo(raw).canonicalFilePath();
            if (canon.isEmpty() || !canon.startsWith(QLatin1Char('/')))
                return;
            if (!canon.endsWith(QLatin1Char('/')))
                canon += QLatin1Char('/');
            if (!computed.contains(canon))
                computed << canon;
        };
        addDir(parallelShelfCacheDir());
        addDir(parallelShelfWorkDir());
    }

    if (!computed.isEmpty()) {
        QMutexLocker lock(&cache.mutex);
        cache.ready = true;
        cache.key = envKey;
        cache.dirs = computed;
    }
    return computed;
}

// Strip file://, make absolute, resolve symlinks and "..".
// Existing files use canonicalFilePath(); non-existent paths resolve the
// nearest existing parent directory and append validated leaf names.
inline QString parallelShelfResolvePath(const QString &raw)
{
    if (raw.contains(QChar(0)))
        return QString();
    QString path = parallelShelfPath(raw);
    if (path.isEmpty() || parallelShelfIsMemory(path))
        return QString();
    if (!path.startsWith(QLatin1Char('/'))) {
        const QString cwd = QDir::currentPath();
        if (cwd.isEmpty() || !cwd.startsWith(QLatin1Char('/')))
            return QString();
        path = cwd + QLatin1Char('/') + path;
    }
    while (path.size() > 1 && path.endsWith(QLatin1Char('/')))
        path.chop(1);

    const QFileInfo fi(path);
    const QString canon = fi.canonicalFilePath();
    if (!canon.isEmpty())
        return canon;

    // Reject dangling symlinks (target does not exist).
    if (fi.isSymLink())
        return QString();

    QString cur = path;
    QStringList tail;
    for (int depth = 0; depth < 64; ++depth) {
        while (cur.size() > 1 && cur.endsWith(QLatin1Char('/')))
            cur.chop(1);
        if (cur == QLatin1String("/"))
            return QString();
        const int slash = cur.lastIndexOf(QLatin1Char('/'));
        if (slash < 0)
            return QString();
        const QString name = cur.mid(slash + 1);
        if (name.isEmpty() || name == QLatin1String(".")
                || name == QLatin1String("..")
                || name.contains(QLatin1Char('/')))
            return QString();
        tail.prepend(name);

        QString parent = (slash == 0) ? QStringLiteral("/") : cur.left(slash);
        while (parent.size() > 1 && parent.endsWith(QLatin1Char('/')))
            parent.chop(1);

        const QFileInfo pfi(parent);
        const QString canonParent = pfi.canonicalFilePath();
        if (!canonParent.isEmpty()) {
            if (!pfi.isDir())
                return QString();
            const QString firstChild = (canonParent == QLatin1String("/"))
                ? (QLatin1Char('/') + tail.first())
                : (canonParent + QLatin1Char('/') + tail.first());
            if (QFileInfo(firstChild).isSymLink())
                return QString();
            QString out = canonParent;
            for (const QString &seg : tail) {
                if (!out.endsWith(QLatin1Char('/')))
                    out += QLatin1Char('/');
                out += seg;
            }
            return out;
        }
        if (pfi.isSymLink())
            return QString();
        cur = parent;
    }
    return QString();
}

inline bool parallelShelfIsInsideAppFolder(const QString &resolved)
{
    if (resolved.isEmpty() || !resolved.startsWith(QLatin1Char('/')))
        return false;
    const QStringList dirs = parallelShelfAppFolders();
    for (const QString &dirSlash : dirs) {
        if (resolved.startsWith(dirSlash))
            return true;
    }
    return false;
}

inline bool parallelShelfIsAppFolderOrInside(const QString &resolved)
{
    if (resolved.isEmpty() || !resolved.startsWith(QLatin1Char('/')))
        return false;
    const QStringList dirs = parallelShelfAppFolders();
    for (const QString &dirSlash : dirs) {
        const QString dirNoSlash = dirSlash.left(dirSlash.size() - 1);
        if (resolved == dirNoSlash || resolved.startsWith(dirSlash))
            return true;
    }
    return false;
}

inline bool parallelShelfIsShareableExt(const QString &fileName)
{
    const int dot = fileName.lastIndexOf(QLatin1Char('.'));
    if (dot <= 0 || dot + 1 >= fileName.size())
        return false;
    const QString ext = fileName.mid(dot + 1).toLower();
    return ext == QLatin1String("txt")
        || ext == QLatin1String("md")
        || ext == QLatin1String("pdf")
        || ext == QLatin1String("epub")
        || ext == QLatin1String("mp3")
        || ext == QLatin1String("m4a")
        || ext == QLatin1String("ogg");
}

inline bool parallelShelfIsRegularFile(const QString &resolved)
{
    if (resolved.isEmpty() || !resolved.startsWith(QLatin1Char('/')))
        return false;
#if defined(Q_OS_UNIX)
    struct stat st;
    if (::lstat(QFile::encodeName(resolved).constData(), &st) != 0)
        return false;
    return S_ISREG(st.st_mode);
#else
    const QFileInfo fi(resolved);
    return fi.exists() && fi.isFile() && !fi.isSymLink();
#endif
}

inline bool parallelShelfPathExistsOrSymlink(const QString &resolved)
{
    if (resolved.isEmpty() || !resolved.startsWith(QLatin1Char('/')))
        return true;
#if defined(Q_OS_UNIX)
    struct stat st;
    if (::lstat(QFile::encodeName(resolved).constData(), &st) == 0)
        return true;
#endif
    const QFileInfo fi(resolved);
    return fi.exists() || fi.isSymLink();
}

// View install directory (<root>/plugins/parallel_shelf[/qml]) derived from
// the core module's own location, never from a caller-passed path.
inline QString parallelShelfViewDirFromRoot(const QString &root)
{
    if (root.isEmpty() || !root.startsWith(QLatin1Char('/')))
        return QString();
    const QString pluginRaw = QDir(root).filePath(QStringLiteral("plugins/parallel_shelf"));
    const QFileInfo pfi(pluginRaw);
    if (!pfi.exists() || !pfi.isDir() || pfi.isSymLink())
        return QString();
    const QString pluginCanon = pfi.canonicalFilePath();
    if (pluginCanon.isEmpty() || pluginCanon == QLatin1String("/"))
        return QString();

    const QString qmlRaw = QDir(pluginCanon).filePath(QStringLiteral("qml"));
    const QFileInfo qfi(qmlRaw);
    if (qfi.exists() && qfi.isDir() && !qfi.isSymLink()) {
        const QString qmlCanon = qfi.canonicalFilePath();
        if (!qmlCanon.isEmpty()
                && (QFileInfo(QDir(qmlCanon).filePath(QStringLiteral("Main.qml"))).isFile()
                    || QFileInfo(QDir(qmlCanon).filePath(QStringLiteral("PdfPages.qml"))).isFile()))
            return qmlCanon;
    }
    if (QFileInfo(QDir(pluginCanon).filePath(QStringLiteral("Main.qml"))).isFile()
            || QFileInfo(QDir(pluginCanon).filePath(QStringLiteral("PdfPages.qml"))).isFile())
        return pluginCanon;
    if (qfi.exists() && qfi.isDir() && !qfi.isSymLink()) {
        const QString qmlCanon = qfi.canonicalFilePath();
        if (!qmlCanon.isEmpty())
            return qmlCanon;
    }
    return pluginCanon;
}

inline QString parallelShelfViewDir()
{
    {
        QMutexLocker lock(&parallelShelfGuardTestMutex());
        const QString overrideDir = parallelShelfViewDirOverrideRef();
        if (!overrideDir.isEmpty()) {
            const QFileInfo fi(overrideDir);
            if (fi.exists() && fi.isDir() && !fi.isSymLink()) {
                const QString canon = fi.canonicalFilePath();
                if (!canon.isEmpty() && canon != QLatin1String("/"))
                    return canon;
            }
            return QString();
        }
    }
    return parallelShelfViewDirFromRoot(parallelShelfBasecampRoot());
}

// Generated page PNGs the view loads from its own install dir: page-<key>.png
// (e.g. page-<cid>-0.png or page-1.png). Never .qml, .js, qmldir, or shipped assets.
inline bool parallelShelfIsValidViewPngName(const QString &fileName)
{
    if (!fileName.startsWith(QLatin1String("page-"))
            || !fileName.endsWith(QLatin1String(".png")))
        return false;
    // "page-" (5) + stem (1..220) + ".png" (4)
    const int stemLen = fileName.size() - 9;
    if (stemLen <= 0 || stemLen > 220)
        return false;
    for (int i = 5; i < fileName.size() - 4; ++i) {
        const QChar c = fileName.at(i);
        const bool ok = (c >= QLatin1Char('A') && c <= QLatin1Char('Z'))
                || (c >= QLatin1Char('a') && c <= QLatin1Char('z'))
                || (c >= QLatin1Char('0') && c <= QLatin1Char('9'))
                || c == QLatin1Char('-')
                || c == QLatin1Char('_');
        if (!ok)
            return false;
    }
    return true;
}

inline bool parallelShelfIsViewPngPath(const QString &raw)
{
    const QString viewDir = parallelShelfViewDir();
    if (viewDir.isEmpty())
        return false;
    const QString resolved = parallelShelfResolvePath(raw);
    if (resolved.isEmpty())
        return false;
    const QFileInfo fi(resolved);
    if (fi.absolutePath() != viewDir)
        return false;
    return parallelShelfIsValidViewPngName(fi.fileName());
}

inline QString parallelShelfPluginInstallDir()
{
    const QString root = parallelShelfBasecampRoot();
    if (!root.isEmpty() && root.startsWith(QLatin1Char('/'))) {
        const QString pluginRaw = QDir(root).filePath(QStringLiteral("plugins/parallel_shelf"));
        const QFileInfo pfi(pluginRaw);
        if (pfi.exists() && pfi.isDir() && !pfi.isSymLink()) {
            const QString canon = pfi.canonicalFilePath();
            if (!canon.isEmpty() && canon != QLatin1String("/"))
                return canon;
        }
    }
    const QString vdir = parallelShelfViewDir();
    if (vdir.isEmpty())
        return QString();
    if (QFileInfo(vdir).fileName() == QLatin1String("qml")) {
        const QString parent = QFileInfo(vdir).absolutePath();
        if (!parent.isEmpty() && parent != QLatin1String("/"))
            return parent;
    }
    return vdir;
}

inline bool parallelShelfIsInsideInstallDir(const QString &resolved)
{
    if (resolved.isEmpty() || !resolved.startsWith(QLatin1Char('/')))
        return false;
    if (parallelShelfIsAppImageMount(resolved) || parallelShelfIsBasecampInstallSubpath(resolved))
        return true;
    const QString dirs[] = { parallelShelfViewDir(), parallelShelfPluginInstallDir() };
    for (const QString &d : dirs) {
        if (d.isEmpty() || !d.startsWith(QLatin1Char('/')) || d == QLatin1String("/"))
            continue;
        if (resolved == d || resolved.startsWith(d + QLatin1Char('/')))
            return true;
    }
    return false;
}

// Narrow write rule for rendered pages: only new page-*.png directly inside
// the core-derived view dir, and ONLY when legacy mode is explicitly enabled
// (older Basecamp without SandboxImages). Never writes .qml, .js, qmldir,
// subdirectories, caller-chosen dirs, AppImage mounts, or overwrites any
// existing/shipped file.
inline bool parallelShelfAllowViewPngWrite(const QString &raw)
{
    if (!parallelShelfLegacyViewWriteEnabled())
        return false;
    if (!parallelShelfIsViewPngPath(raw))
        return false;
    const QString resolved = parallelShelfResolvePath(raw);
    if (resolved.isEmpty())
        return false;
    if (parallelShelfIsAppImageMount(resolved))
        return false;
    if (parallelShelfPathExistsOrSymlink(resolved))
        return false;
    return true;
}

// Dedicated user download folder: ~/Downloads/Parallel Shelf (never symlinks,
// never elsewhere in Downloads).
inline QString parallelShelfDownloadsDir()
{
    const QString home = parallelShelfGuardHome();
    if (home.isEmpty() || !home.startsWith(QLatin1Char('/'))
            || home == QLatin1String("/"))
        return QString();
    const QString dlParent = home + QStringLiteral("/Downloads");
    if (QFileInfo(dlParent).isSymLink())
        return QString();
    if (QFileInfo::exists(dlParent) && !QFileInfo(dlParent).isDir())
        return QString();
    const QString dlDir = dlParent + QStringLiteral("/Parallel Shelf");
    if (QFileInfo(dlDir).isSymLink())
        return QString();
    if (QFileInfo::exists(dlDir) && !QFileInfo(dlDir).isDir())
        return QString();
    const QString resolved = parallelShelfResolvePath(dlDir);
    if (resolved != dlDir)
        return QString();
    return dlDir;
}

// Narrow write rule for user Downloads: only new files with shareable
// extensions directly inside ~/Downloads/Parallel Shelf/. Never overwrites
// an existing file, never writes anywhere else in ~/Downloads.
inline bool parallelShelfAllowDownloadWrite(const QString &raw)
{
    const QString dlDir = parallelShelfDownloadsDir();
    if (dlDir.isEmpty())
        return false;
    const QString resolved = parallelShelfResolvePath(raw);
    if (resolved.isEmpty() || parallelShelfIsInsideInstallDir(resolved))
        return false;
    const QFileInfo fi(resolved);
    if (fi.absolutePath() != dlDir)
        return false;
    const QString name = fi.fileName();
    if (name.isEmpty() || name.startsWith(QLatin1Char('.')))
        return false;
    if (!parallelShelfIsShareableExt(name))
        return false;
    if (parallelShelfPathExistsOrSymlink(resolved))
        return false;
    return true;
}

// Create ~/Downloads/Parallel Shelf/ and pick a non-existing path for a
// shareable filename, appending " (2)", " (3)", ... to avoid overwriting.
inline QString parallelShelfUniqueDownloadPath(const QString &rawFilename)
{
    if (rawFilename.contains(QChar(0)))
        return QString();
    QString name = rawFilename.trimmed();
    name.replace(QLatin1Char('\\'), QLatin1Char('/'));
    const int slash = name.lastIndexOf(QLatin1Char('/'));
    if (slash >= 0)
        name = name.mid(slash + 1);
    name = name.trimmed();
    if (name.isEmpty() || name == QLatin1String(".") || name == QLatin1String("..")
            || name.startsWith(QLatin1Char('.'))
            || name.contains(QLatin1Char('/'))
            || name.contains(QLatin1Char(':')))
        return QString();
    if (!parallelShelfIsShareableExt(name))
        return QString();

    const QString dlDir = parallelShelfDownloadsDir();
    if (dlDir.isEmpty())
        return QString();
    QDir().mkpath(dlDir);
    if (!QFileInfo(dlDir).isDir() || QFileInfo(dlDir).isSymLink())
        return QString();

    const int dot = name.lastIndexOf(QLatin1Char('.'));
    if (dot <= 0 || dot + 1 >= name.size())
        return QString();
    const QString stem = name.left(dot);
    const QString ext = name.mid(dot + 1);

    const QString first = QDir(dlDir).filePath(stem + QLatin1Char('.') + ext);
    if (parallelShelfAllowDownloadWrite(first))
        return parallelShelfResolvePath(first);

    for (int n = 2; n < 10000; ++n) {
        const QString cand = QDir(dlDir).filePath(
            QStringLiteral("%1 (%2).%3").arg(stem, QString::number(n), ext));
        if (parallelShelfAllowDownloadWrite(cand))
            return parallelShelfResolvePath(cand);
    }
    return QString();
}

inline bool parallelShelfIsICloudRel(const QStringList &parts);
inline bool parallelShelfAllowHomePath(const QString &resolved);

inline bool parallelShelfAllowDiskRead(const QString &raw)
{
    const QString resolved = parallelShelfResolvePath(raw);
    if (resolved.isEmpty())
        return false;

    if (parallelShelfIsInsideAppFolder(resolved))
        return true;

    if (parallelShelfIsViewPngPath(resolved) && parallelShelfIsRegularFile(resolved))
        return true;

    if (!parallelShelfIsRegularFile(resolved))
        return false;
    if (!parallelShelfIsShareableExt(QFileInfo(resolved).fileName()))
        return false;
    return parallelShelfAllowHomePath(resolved);
}

// iCloud Drive and the Apple Books iCloud folder are the only places under
// ~/Library a book may be read from. rel is the path below $HOME.
inline bool parallelShelfIsICloudRel(const QStringList &parts)
{
    if (parts.size() < 4)
        return false;
    if (parts.at(0) != QLatin1String("Library") || parts.at(1) != QLatin1String("Mobile Documents"))
        return false;
    if (parts.at(2) == QLatin1String("com~apple~CloudDocs"))
        return true;
    return parts.at(2) == QLatin1String("iCloud~com~apple~iBooks")
            && parts.at(3) == QLatin1String("Documents") && parts.size() >= 5;
}

// Home-relative rules shared by file reads and EPUB-folder reads: under
// $HOME, no dot parts, and not inside app data (~/Library except iCloud).
inline bool parallelShelfAllowHomePath(const QString &resolved)
{
    const QString home = parallelShelfGuardHome();
    if (home.isEmpty() || !home.startsWith(QLatin1Char('/'))
            || home == QLatin1String("/"))
        return false;
    const QString homePrefix = home + QLatin1Char('/');
    if (!resolved.startsWith(homePrefix))
        return false;

    const QString rel = resolved.mid(homePrefix.size());
    const QStringList parts = rel.split(QLatin1Char('/'));
    if (parts.isEmpty())
        return false;

    for (const QString &part : parts) {
        if (part.isEmpty() || part.startsWith(QLatin1Char('.')))
            return false;
    }

    const QString top = parts.first();
    if (top.compare(QLatin1String("Library"), Qt::CaseInsensitive) == 0)
        return parallelShelfIsICloudRel(parts);
    if (top.compare(QLatin1String("AppData"), Qt::CaseInsensitive) == 0
            || top.compare(QLatin1String("snap"), Qt::CaseInsensitive) == 0
            || top == QLatin1String(".local")
            || top == QLatin1String(".config")
            || top == QLatin1String(".cache"))
        return false;

    return true;
}

inline bool parallelShelfAllowRead(const QString &raw)
{
    if (raw.contains(QChar(0)))
        return false;
    const QString stripped = parallelShelfPath(raw);
    if (parallelShelfIsMemory(stripped))
        return true;
    return parallelShelfAllowDiskRead(raw);
}

// Apple Books keeps an EPUB as an unpacked folder named *.epub (Finder shows
// it as one item). True for such a folder: real directory, not a symlink,
// a mimetype file saying application/epub+zip and META-INF/container.xml.
inline bool parallelShelfIsEpubFolder(const QString &resolved)
{
    if (resolved.isEmpty() || !resolved.startsWith(QLatin1Char('/')))
        return false;
    const QFileInfo fi(resolved);
    if (!fi.isDir() || fi.isSymLink())
        return false;
    if (!fi.fileName().endsWith(QLatin1String(".epub"), Qt::CaseInsensitive))
        return false;
    const QString mt = resolved + QLatin1String("/mimetype");
    if (!parallelShelfIsRegularFile(mt) || QFileInfo(mt).size() > 64)
        return false;
    QFile f(mt);
    if (!f.open(QIODevice::ReadOnly))
        return false;
    const QByteArray kind = f.readAll().trimmed();
    f.close();
    if (kind != QByteArray("application/epub+zip"))
        return false;
    return parallelShelfIsRegularFile(resolved + QLatin1String("/META-INF/container.xml"));
}

inline bool parallelShelfAllowEpubFolderRead(const QString &raw)
{
    if (raw.contains(QChar(0)))
        return false;
    const QString resolved = parallelShelfResolvePath(raw);
    if (resolved.isEmpty() || !parallelShelfIsEpubFolder(resolved))
        return false;
    if (parallelShelfIsInsideInstallDir(resolved))
        return false;
    return parallelShelfAllowHomePath(resolved);
}

inline bool parallelShelfAllowDiskWrite(const QString &raw)
{
    const QString resolved = parallelShelfResolvePath(raw);
    if (resolved.isEmpty())
        return false;
    if (QFileInfo(resolved).isDir())
        return false;
    if (parallelShelfIsInsideInstallDir(resolved))
        return false;
    return parallelShelfIsInsideAppFolder(resolved);
}

inline bool parallelShelfAllowWrite(const QString &raw)
{
    if (raw.contains(QChar(0)))
        return false;
    const QString stripped = parallelShelfPath(raw);
    if (parallelShelfIsMemory(stripped))
        return true;
    return parallelShelfAllowDiskWrite(raw);
}

inline bool parallelShelfAllowMkdir(const QString &raw)
{
    const QString resolved = parallelShelfResolvePath(raw);
    if (resolved.isEmpty())
        return false;
    if (parallelShelfIsInsideInstallDir(resolved))
        return false;
    if (parallelShelfIsAppFolderOrInside(resolved))
        return true;
    const QString dlDir = parallelShelfDownloadsDir();
    if (!dlDir.isEmpty() && resolved == dlDir)
        return true;
    return false;
}

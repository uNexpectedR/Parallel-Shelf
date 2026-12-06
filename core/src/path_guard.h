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

#if defined(Q_OS_UNIX)
#include <pwd.h>
#include <sys/stat.h>
#include <unistd.h>
#endif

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
    QDir().mkpath(dir);
    return dir;
}

inline bool parallelShelfCanWriteDir(const QString &dir)
{
    if (dir.isEmpty() || dir.at(0) != QLatin1Char('/') || parallelShelfIsGlobalTmp(dir))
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
    if (parallelShelfIsGlobalTmp(canon) || parallelShelfIsGlobalTmp(rawDir))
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
    const QString candidates[] = {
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
    const QString candidates[] = {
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
        + QLatin1Char('\n') + app;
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
        if (cache.ready && cache.key == envKey)
            return cache.dirs;
    }

    QStringList computed;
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

    QMutexLocker lock(&cache.mutex);
    cache.ready = true;
    cache.key = envKey;
    cache.dirs = computed;
    return cache.dirs;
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

inline bool parallelShelfAllowDiskRead(const QString &raw)
{
    const QString resolved = parallelShelfResolvePath(raw);
    if (resolved.isEmpty())
        return false;

    if (parallelShelfIsInsideAppFolder(resolved))
        return true;

    if (!parallelShelfIsRegularFile(resolved))
        return false;
    if (!parallelShelfIsShareableExt(QFileInfo(resolved).fileName()))
        return false;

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
    if (top.compare(QLatin1String("Library"), Qt::CaseInsensitive) == 0
            || top.compare(QLatin1String("AppData"), Qt::CaseInsensitive) == 0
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

inline bool parallelShelfAllowDiskWrite(const QString &raw)
{
    const QString resolved = parallelShelfResolvePath(raw);
    if (resolved.isEmpty())
        return false;
    if (QFileInfo(resolved).isDir())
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
    return parallelShelfIsAppFolderOrInside(resolved);
}

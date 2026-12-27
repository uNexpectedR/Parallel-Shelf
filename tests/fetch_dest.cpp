#include "file_read.h"

#include <QByteArray>
#include <QDir>
#include <QCoreApplication>
#include <QFile>
#include <QFileInfo>
#include <QString>
#include <cstdio>

static bool isFileInGlobalTmp(const QString &dest)
{
    return parallelShelfIsGlobalTmp(dest)
        || parallelShelfIsGlobalTmp(QFileInfo(dest).absolutePath());
}

static int proveNeverEmpty(const char *label)
{
    const QString cases[][2] = {
        { QStringLiteral("mwgvu2lo-9qytof"), QStringLiteral("pdf") },
        { QString(), QString() },
        { QStringLiteral("!!!"), QStringLiteral("exe") },
        { QStringLiteral("ok-id"), QStringLiteral("PDF") },
        { QStringLiteral("x"), QStringLiteral("mp3") }
    };
    for (const auto &pair : cases) {
        const QString dest = parallelShelfFetchDest(pair[0], pair[1]);
        const QString dir = QFileInfo(dest).absolutePath();
        const bool existsDir = QFileInfo(dir).isDir();
        std::printf("FETCHDEST %s dest=%s dir=%s mkdir=%d empty=%d global_tmp_file=%d\n",
                    label, qPrintable(dest), qPrintable(dir),
                    existsDir ? 1 : 0, dest.isEmpty() ? 1 : 0,
                    isFileInGlobalTmp(dest) ? 1 : 0);
        if (dest.isEmpty() || dest.at(0) != QLatin1Char('/') || isFileInGlobalTmp(dest))
            return 1;
        QDir().mkpath(dir);
        if (!QFileInfo(dir).isDir())
            return 1;
    }
    return 0;
}


// A download the core staged itself (<work dir>/parallel-shelf-stage-*/file) is shared in place
// (no second copy) and can be discarded; nothing else can be discarded.
static bool writeFile(const QString &path, const QByteArray &bytes)
{
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) return false;
    return f.write(bytes) == bytes.size();
}

static int proveStagedDownloads()
{
    QString dir = parallelShelfWorkDir();
    if (dir.isEmpty() || dir.at(0) != QLatin1Char('/') || parallelShelfIsGlobalTmp(dir)
            || dir.contains(QLatin1String("/Downloads/")) || !parallelShelfAllowMkdir(dir))
        dir = parallelShelfCacheDir();
    if (dir.isEmpty() || dir.at(0) != QLatin1Char('/')) {
        std::printf("STAGED no work dir\n");
        return 1;
    }
    const QString tag = QString::number(QCoreApplication::applicationPid());
    const QString stageDir = QDir(dir).filePath(QStringLiteral("parallel-shelf-stage-test-") + tag);
    const QString staged = QDir(stageDir).filePath(QStringLiteral("Book - pg1.epub"));
    const QString loose = QDir(dir).filePath(QStringLiteral("parallel-shelf-loose-test-") + tag + QStringLiteral(".epub"));
    const QString other = QDir(dir).filePath(QStringLiteral("not-a-stage-") + tag + QStringLiteral("/x.epub"));
    const QString linkDir = QDir(dir).filePath(QStringLiteral("parallel-shelf-stage-link-") + tag);
    const QString link = QDir(linkDir).filePath(QStringLiteral("link.epub"));
    if (!writeFile(staged, "PK\x03\x04 staged") || !writeFile(loose, "loose") || !writeFile(other, "other"))
        return 1;
    QDir().mkpath(linkDir);
    QFile::link(loose, link);

    const QString inPlace = parallelShelfStageShare(staged);
    const bool sameFile = QDir::cleanPath(parallelShelfResolvePath(inPlace))
        == QDir::cleanPath(parallelShelfResolvePath(staged));
    const bool looseRefused = !parallelShelfDiscardStaged(loose) && QFile::exists(loose);
    const bool otherRefused = !parallelShelfDiscardStaged(other) && QFile::exists(other);
    const bool linkRefused = !parallelShelfDiscardStaged(link) && QFile::exists(loose);
    const bool discarded = parallelShelfDiscardStaged(staged) && !QFile::exists(staged)
        && !QFileInfo(stageDir).exists();
    // A fetched book goes when it is not wanted; nothing else can be deleted that way.
    const QString cache = parallelShelfCacheDir();
    const QString book = QDir(cache).filePath(QStringLiteral("parallel-shelf-fetched-test-") + tag + QStringLiteral(".epub"));
    const QString bookLink = QDir(cache).filePath(QStringLiteral("parallel-shelf-link-test-") + tag + QStringLiteral(".epub"));
    const QString hold = QDir(cache).filePath(QStringLiteral("parallel-shelf-hold-test-") + tag + QStringLiteral(".epub"));
    const QString list = QDir(cache).filePath(QStringLiteral("parallel-shelf-test-") + tag + QStringLiteral(".json"));
    const QString named = QDir(cache).filePath(QStringLiteral("my-book-") + tag + QStringLiteral(".epub"));
    bool fetchedGoes = true;
    for (const QString &p : { book, hold, list, named, staged })
        fetchedGoes = writeFile(p, "x") && fetchedGoes;
    QFile::link(book, bookLink);
    for (const QString &p : { bookLink, hold, list, named, staged, other })
        fetchedGoes = !parallelShelfDiscardFetched(p) && QFile::exists(p) && fetchedGoes;
    fetchedGoes = parallelShelfDiscardFetched(book) && !QFile::exists(book) && !parallelShelfDiscardFetched(book) && fetchedGoes;
    std::printf("FETCHED goes=%d\n", fetchedGoes ? 1 : 0);
    for (const QString &p : { bookLink, hold, list, named })
        QFile::remove(p);
    std::printf("STAGED in_place=%d loose_refused=%d other_refused=%d link_refused=%d discarded=%d\n",
                sameFile ? 1 : 0, looseRefused ? 1 : 0, otherRefused ? 1 : 0,
                linkRefused ? 1 : 0, discarded ? 1 : 0);
    QFile::remove(link);
    QDir().rmdir(linkDir);
    QFile::remove(loose);
    QFile::remove(other);
    QDir().rmdir(QFileInfo(other).absolutePath());
    QFile::remove(staged);
    QDir().rmdir(stageDir);
    return (sameFile && looseRefused && otherRefused && linkRefused && discarded && fetchedGoes) ? 0 : 1;
}

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    if (proveNeverEmpty("no-app-name") != 0)
        return 1;
    app.setOrganizationName(QStringLiteral("parallel-shelf"));
    app.setApplicationName(QStringLiteral("parallel-shelf"));
    if (proveNeverEmpty("named") != 0)
        return 1;
    if (proveStagedDownloads() != 0)
        return 1;
    const QByteArray oldHome = qgetenv("HOME");
    qputenv("HOME", "/tmp");
    const QString homeTmpDir = parallelShelfCacheDir();
    std::printf("CACHEDIR home-is-tmp dir=%s global_tmp=%d\n",
                qPrintable(homeTmpDir),
                (homeTmpDir.isEmpty() || isFileInGlobalTmp(homeTmpDir)) ? 1 : 0);
    if (homeTmpDir.isEmpty() || homeTmpDir.at(0) != QLatin1Char('/')
            || isFileInGlobalTmp(homeTmpDir) || proveNeverEmpty("home-is-tmp") != 0)
        return 1;
    if (!oldHome.isEmpty())
        qputenv("HOME", oldHome);
    else
        qunsetenv("HOME");
    const QString id = argc > 1 ? QString::fromLocal8Bit(argv[1]) : QStringLiteral("mwgvu2lo-9qytof");
    const QString ext = argc > 2 ? QString::fromLocal8Bit(argv[2]) : QStringLiteral("pdf");
    const QString dest = parallelShelfFetchDest(id, ext);
    const QString dir = QFileInfo(dest).absolutePath();
    std::printf("FETCHDEST dest=%s dir=%s mkdir=%d global_tmp=%d\n",
                qPrintable(dest), qPrintable(dir),
                QFileInfo(dir).isDir() ? 1 : 0, isFileInGlobalTmp(dest) ? 1 : 0);
    if (dest.isEmpty() || dest.at(0) != QLatin1Char('/') || !QFileInfo(dir).isDir()
            || isFileInGlobalTmp(dest))
        return 1;
    if (argc > 3) {
        const QString written = QString::fromLocal8Bit(argv[3]);
        const qint64 n = parallelShelfFileSize(written);
        const QString head = parallelShelfReadPiece(written, 0, 5);
        std::printf("FETCHDEST_OPEN size=%lld head=%s path=%s\n",
                    static_cast<long long>(n), qPrintable(head), qPrintable(written));
        return (n > 0 && head == QLatin1String("%PDF-")) ? 0 : 2;
    }
    return 0;
}

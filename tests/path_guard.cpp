#include "path_guard.h"
#include "file_read.h"
#include "page_render.h"

#include <QByteArray>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QString>
#include <QStringList>
#include <QTemporaryDir>
#include <cstdio>

#if defined(Q_OS_UNIX)
#include <unistd.h>
#endif

static int g_failures = 0;

static void check(bool cond, const char *label)
{
    if (!cond) {
        std::fprintf(stderr, "FAIL: %s\n", label);
        ++g_failures;
    }
}

static bool writeRawFile(const QString &path, const QByteArray &data)
{
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return false;
    const bool ok = f.write(data) == data.size();
    f.close();
    return ok;
}

static bool makeSymlink(const QString &target, const QString &linkPath)
{
    QFile::remove(linkPath);
    QDir().mkpath(QFileInfo(linkPath).absolutePath());
#if defined(Q_OS_UNIX)
    return ::symlink(QFile::encodeName(target).constData(),
                     QFile::encodeName(linkPath).constData()) == 0;
#else
    return QFile::link(target, linkPath);
#endif
}

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    app.setOrganizationName(QStringLiteral("parallel-shelf-guard-test"));
    app.setApplicationName(QStringLiteral("parallel-shelf-guard-test"));

    QTemporaryDir tmpHome;
    if (!tmpHome.isValid()) {
        std::fprintf(stderr, "FAIL: could not create temporary HOME\n");
        return 1;
    }

    qputenv("HOME", tmpHome.path().toLocal8Bit());
    qunsetenv("XDG_CACHE_HOME");
    qunsetenv("XDG_DATA_HOME");

    const QString home = QFileInfo(tmpHome.path()).canonicalFilePath();
    check(!home.isEmpty(), "temporary HOME canonicalized");
    check(parallelShelfGuardHome() == home, "guard home matches temporary HOME");

    // Set up fixture files inside the temporary HOME.
    const QString bookPdf = home + QStringLiteral("/Downloads/book.pdf");
    const QString bookUpper = home + QStringLiteral("/Documents/NOTES.MD");
    const QString audioMp3 = home + QStringLiteral("/Music/track.mp3");
    const QString audioM4a = home + QStringLiteral("/Music/track.m4a");
    const QString audioOgg = home + QStringLiteral("/Music/track.ogg");
    const QString plainTxt = home + QStringLiteral("/Desktop/readme.txt");
    const QString notesJson = home + QStringLiteral("/Downloads/notes.json");
    const QString sshKey = home + QStringLiteral("/.ssh/id_ed25519");
    const QString sshPdf = home + QStringLiteral("/.ssh/x.pdf");
    const QString libPdf = home + QStringLiteral("/Library/Application Support/x/key.pdf");
    const QString appDataPdf = home + QStringLiteral("/AppData/Roaming/x/key.pdf");
    const QString snapPdf = home + QStringLiteral("/snap/app/current/x.pdf");
    const QString localPdf = home + QStringLiteral("/.local/share/x.pdf");
    const QString configPdf = home + QStringLiteral("/.config/x.pdf");
    const QString cacheDotPdf = home + QStringLiteral("/.cache/x.pdf");
    const QString hiddenSubPdf = home + QStringLiteral("/Downloads/.secret/book.pdf");
    const QString hiddenFilePdf = home + QStringLiteral("/Downloads/.hidden.pdf");

    const QByteArray pdfBytes("%PDF-1.4\nhello parallel shelf\n");
    check(writeRawFile(bookPdf, pdfBytes), "create ~/Downloads/book.pdf");
    check(writeRawFile(bookUpper, QByteArray("# title\n")), "create ~/Documents/NOTES.MD");
    check(writeRawFile(audioMp3, QByteArray("ID3mp3")), "create ~/Music/track.mp3");
    check(writeRawFile(audioM4a, QByteArray("m4adata")), "create ~/Music/track.m4a");
    check(writeRawFile(audioOgg, QByteArray("OggS")), "create ~/Music/track.ogg");
    check(writeRawFile(plainTxt, QByteArray("hello")), "create ~/Desktop/readme.txt");
    check(writeRawFile(notesJson, QByteArray("{\"secret\":1}")), "create ~/Downloads/notes.json");
    check(writeRawFile(sshKey, QByteArray("PRIVATE-KEY")), "create ~/.ssh/id_ed25519");
    check(writeRawFile(sshPdf, QByteArray("%PDF-secret")), "create ~/.ssh/x.pdf");
    check(writeRawFile(libPdf, QByteArray("%PDF-library")), "create ~/Library/.../key.pdf");
    check(writeRawFile(appDataPdf, QByteArray("%PDF-appdata")), "create ~/AppData/.../key.pdf");
    check(writeRawFile(snapPdf, QByteArray("%PDF-snap")), "create ~/snap/.../x.pdf");
    check(writeRawFile(localPdf, QByteArray("%PDF-local")), "create ~/.local/.../x.pdf");
    check(writeRawFile(configPdf, QByteArray("%PDF-config")), "create ~/.config/x.pdf");
    check(writeRawFile(cacheDotPdf, QByteArray("%PDF-cache")), "create ~/.cache/x.pdf");
    check(writeRawFile(hiddenSubPdf, QByteArray("%PDF-hidden-dir")), "create ~/Downloads/.secret/book.pdf");
    check(writeRawFile(hiddenFilePdf, QByteArray("%PDF-hidden-file")), "create ~/Downloads/.hidden.pdf");

    // Resolve app folders.
    const QString cacheDir = parallelShelfCacheDir();
    const QString workDir = parallelShelfWorkDir();
    check(!cacheDir.isEmpty() && cacheDir.startsWith(QLatin1Char('/')), "cacheDir non-empty");
    check(!workDir.isEmpty() && workDir.startsWith(QLatin1Char('/')), "workDir non-empty");
    check(parallelShelfIsValidAppFolder(cacheDir), "cacheDir is valid app folder");
    check(parallelShelfIsValidAppFolder(workDir), "workDir is valid app folder");

    // Track files written in app folders for cleanup before exit.
    QStringList cleanupFiles;
    QStringList cleanupDirs;

    // 1. Allowed reads under home (shareable extensions, case-insensitive, file://).
    check(parallelShelfAllowRead(bookPdf), "~/Downloads/book.pdf allowRead");
    check(parallelShelfAllowRead(QStringLiteral("file://") + bookPdf), "file://~/Downloads/book.pdf allowRead");
    check(parallelShelfFileSize(bookPdf) == pdfBytes.size(), "~/Downloads/book.pdf fileSize");
    check(parallelShelfReadPiece(bookPdf, 0, 5) == QLatin1String("%PDF-"), "~/Downloads/book.pdf readPiece");
    check(parallelShelfAllowRead(bookUpper), "~/Documents/NOTES.MD allowRead (case-insensitive)");
    check(parallelShelfAllowRead(audioMp3), "~/Music/track.mp3 allowRead");
    check(parallelShelfAllowRead(audioM4a), "~/Music/track.m4a allowRead");
    check(parallelShelfAllowRead(audioOgg), "~/Music/track.ogg allowRead");
    check(parallelShelfAllowRead(plainTxt), "~/Desktop/readme.txt allowRead");

    // 2. Refused reads: wrong extension, dotfiles, excluded folders, traversal.
    check(!parallelShelfAllowRead(notesJson), "~/Downloads/notes.json refused");
    check(parallelShelfFileSize(notesJson) == -1, "~/Downloads/notes.json fileSize -1");
    check(parallelShelfReadPiece(notesJson, 0, 10).isEmpty(), "~/Downloads/notes.json readPiece empty");

    check(!parallelShelfAllowRead(sshKey), "~/.ssh/id_ed25519 refused");
    check(parallelShelfFileSize(sshKey) == -1, "~/.ssh/id_ed25519 fileSize -1");
    check(parallelShelfReadPiece(sshKey, 0, 10).isEmpty(), "~/.ssh/id_ed25519 readPiece empty");
    check(parallelShelfHoldRead(sshKey, 0, 10, QStringLiteral("bad-key")).isEmpty(),
          "~/.ssh/id_ed25519 holdRead empty");

    check(!parallelShelfAllowRead(libPdf), "~/Library/Application Support/x/key.pdf refused");
    check(parallelShelfFileSize(libPdf) == -1, "~/Library/.../key.pdf fileSize -1");
    check(!parallelShelfAllowRead(appDataPdf), "~/AppData/.../key.pdf refused");
    check(!parallelShelfAllowRead(snapPdf), "~/snap/.../x.pdf refused");
    check(!parallelShelfAllowRead(localPdf), "~/.local/.../x.pdf refused");
    check(!parallelShelfAllowRead(configPdf), "~/.config/x.pdf refused");
    check(!parallelShelfAllowRead(cacheDotPdf), "~/.cache/x.pdf refused");
    check(!parallelShelfAllowRead(hiddenSubPdf), "~/Downloads/.secret/book.pdf refused");
    check(!parallelShelfAllowRead(hiddenFilePdf), "~/Downloads/.hidden.pdf refused");

    const QString dotdotSsh = home + QStringLiteral("/Downloads/../.ssh/x.pdf");
    check(!parallelShelfAllowRead(dotdotSsh), "~/Downloads/../.ssh/x.pdf refused");
    check(parallelShelfFileSize(dotdotSsh) == -1, "~/Downloads/../.ssh/x.pdf fileSize -1");
    check(parallelShelfReadPiece(dotdotSsh, 0, 5).isEmpty(), "~/Downloads/../.ssh/x.pdf readPiece empty");

    // 3. Writes: cache dir allowed; outside and traversal refused.
    const QString pidTag = QString::number(QCoreApplication::applicationPid());
    const QString cacheOut = QDir(cacheDir).filePath(QStringLiteral("ps-guard-%1.pdf").arg(pidTag));
    cleanupFiles << cacheOut;
    check(parallelShelfAllowWrite(cacheOut), "write into cacheDir allowed");
    check(parallelShelfWritePiece(cacheOut, 0, QStringLiteral("%PDF-cache-ok")),
          "writePiece into cacheDir succeeds");
    check(parallelShelfFileSize(cacheOut) == 13, "fileSize of written cache file");
    check(parallelShelfReadPiece(cacheOut, 0, 13) == QLatin1String("%PDF-cache-ok"),
          "readPiece of written cache file");

    const QString downloadsOut = home + QStringLiteral("/Downloads/x.pdf");
    check(!parallelShelfAllowWrite(downloadsOut), "write to ~/Downloads/x.pdf refused");
    check(!parallelShelfWritePiece(downloadsOut, 0, QStringLiteral("nope")),
          "writePiece to ~/Downloads/x.pdf refused");
    check(!QFileInfo::exists(downloadsOut), "~/Downloads/x.pdf not created");

    const QString traversalOut = cacheDir + QStringLiteral("/../ps-guard-evil-%1").arg(pidTag);
    check(!parallelShelfAllowWrite(traversalOut), "write via <cachedir>/../evil refused");
    check(!parallelShelfWritePiece(traversalOut, 0, QStringLiteral("evil")),
          "writePiece via <cachedir>/../evil refused");
    check(!QFileInfo::exists(traversalOut), "<cachedir>/../evil not created");

    const QString siblingEvil = cacheDir + QStringLiteral("-evil/x.pdf");
    check(!parallelShelfAllowWrite(siblingEvil), "write to <cachedir>-evil/x.pdf refused");
    check(!parallelShelfAllowRead(siblingEvil), "read from <cachedir>-evil/x.pdf refused");

    // Dangling symlink inside cacheDir pointing outside must be refused.
    const QString danglingLink = QDir(cacheDir).filePath(QStringLiteral("ps-guard-dangling-%1.pdf").arg(pidTag));
    const QString danglingTarget = home + QStringLiteral("/Downloads/dangling-target.pdf");
    if (makeSymlink(danglingTarget, danglingLink)) {
        cleanupFiles << danglingLink;
        check(!parallelShelfAllowWrite(danglingLink), "dangling symlink write inside cacheDir refused");
        check(!parallelShelfAllowRead(danglingLink), "dangling symlink read inside cacheDir refused");
        check(!parallelShelfWritePiece(danglingLink, 0, QStringLiteral("pwn")),
              "writePiece through dangling symlink refused");
        check(!QFileInfo::exists(danglingTarget), "dangling symlink target not created");
    }

    // mkdir outside app folders falls back to cacheDir and creates nothing outside.
    const QString outsideDir = home + QStringLiteral("/Downloads/ps-guard-outside-dir");
    const QString mkdirGot = parallelShelfMkdir(outsideDir);
    check(!mkdirGot.isEmpty() && parallelShelfAllowMkdir(mkdirGot), "mkdir outside falls back to cache dir");
    check(!QFileInfo::exists(outsideDir), "mkdir outside created nothing in ~/Downloads");

    const QString subDir = QDir(cacheDir).filePath(QStringLiteral("ps-guard-sub-%1").arg(pidTag));
    cleanupDirs << subDir;
    const QString subGot = parallelShelfMkdir(subDir);
    check(!subGot.isEmpty() && QFileInfo(subDir).isDir(), "mkdir inside cacheDir allowed");

    // 4. copyFile and stageShare.
    const QString workCopy = QDir(workDir).filePath(QStringLiteral("ps-guard-copy-%1.pdf").arg(pidTag));
    cleanupFiles << workCopy;
    check(parallelShelfCopyFile(bookPdf, workCopy), "copyFile from ~/Downloads/book.pdf into workDir allowed");
    check(parallelShelfFileSize(workCopy) == pdfBytes.size(), "copied file size matches");
    check(parallelShelfReadPiece(workCopy, 0, 5) == QLatin1String("%PDF-"), "copied file content matches");

    const QString docsCopy = home + QStringLiteral("/Documents/copied.pdf");
    check(!parallelShelfCopyFile(bookPdf, docsCopy), "copyFile into ~/Documents refused");
    check(!QFileInfo::exists(docsCopy), "~/Documents/copied.pdf not created");

    const QString stolenCopy = QDir(workDir).filePath(QStringLiteral("ps-guard-stolen-%1.bin").arg(pidTag));
    cleanupFiles << stolenCopy;
    check(!parallelShelfCopyFile(sshKey, stolenCopy), "copyFile from ~/.ssh/id_ed25519 refused");
    check(!QFileInfo::exists(stolenCopy), "stolen file not created");

    const QString staged = parallelShelfStageShare(bookPdf);
    if (!staged.isEmpty())
        cleanupFiles << staged;
    check(!staged.isEmpty() && parallelShelfAllowWrite(staged), "stageShare of ~/Downloads/book.pdf allowed");
    check(parallelShelfStageShare(sshKey).isEmpty(), "stageShare of ~/.ssh/id_ed25519 refused");

    // 5. writeHold / readHold / rememberSource / readSource + symlink swap on read-back.
    const QString testCid = QStringLiteral("psGuardCid%1").arg(pidTag);
    check(parallelShelfRememberSource(testCid, bookPdf), "rememberSource on ~/Downloads/book.pdf allowed");
    check(parallelShelfReadSource(testCid) == QFileInfo(bookPdf).canonicalFilePath(),
          "readSource returns canonical book.pdf");
    check(parallelShelfWriteHold(testCid, bookPdf), "writeHold on ~/Downloads/book.pdf allowed");
    check(!QFileInfo::exists(bookPdf + QStringLiteral(".cid")),
          "writeHold does not create .cid sidecar outside app folders");
    check(!QFileInfo::exists(home + QStringLiteral("/Downloads/parallel-shelf-holds.json")),
          "writeHold does not create holds.json outside app folders");
    check(parallelShelfReadHold(testCid) == QFileInfo(bookPdf).canonicalFilePath(),
          "readHold returns canonical book.pdf");

    check(!parallelShelfWriteHold(QStringLiteral("badHoldCid"), sshKey),
          "writeHold on ~/.ssh/id_ed25519 refused");
    check(!parallelShelfRememberSource(QStringLiteral("badSrcCid"), sshKey),
          "rememberSource on ~/.ssh/id_ed25519 refused");

    // Replace ~/Downloads/book.pdf with a symlink to ~/.ssh/id_ed25519.
    check(makeSymlink(sshKey, bookPdf), "replace ~/Downloads/book.pdf with symlink -> ~/.ssh/id_ed25519");
    check(!parallelShelfAllowRead(bookPdf), "symlink ~/Downloads/book.pdf -> ~/.ssh/id_ed25519 refused");
    check(parallelShelfFileSize(bookPdf) == -1, "symlinked book.pdf fileSize -1");
    check(parallelShelfReadPiece(bookPdf, 0, 10).isEmpty(), "symlinked book.pdf readPiece empty");
    check(parallelShelfStageShare(bookPdf).isEmpty(), "symlinked book.pdf stageShare empty");
    check(parallelShelfReadHold(testCid).isEmpty(),
          "readHold refuses previously stored path once swapped to symlink -> ~/.ssh/id_ed25519");
    check(parallelShelfReadSource(testCid).isEmpty(),
          "readSource refuses previously stored path once swapped to symlink -> ~/.ssh/id_ed25519");

    // Clean up source entry from persistent index.
    parallelShelfRememberSource(testCid, QString());

    // renderPage must refuse an outside destination without writing anything.
    const QString outsidePng = home + QStringLiteral("/Downloads/page-evil-0.png");
    check(parallelShelfRenderPage(testCid, 0, 640, outsidePng).isEmpty(),
          "renderPage with ~/Downloads dest refused");
    check(!QFileInfo::exists(outsidePng), "renderPage outside dest not created");

    // 6. memory: pseudo-paths still work.
    const QString memKey = QStringLiteral("memory:ps-guard-%1").arg(pidTag);
    check(parallelShelfAllowWrite(memKey), "memory: allowWrite");
    check(parallelShelfAllowRead(memKey), "memory: allowRead");
    check(parallelShelfWritePiece(memKey, 0, QStringLiteral("hello-mem")), "memory: writePiece");
    check(parallelShelfFileSize(memKey) == 9, "memory: fileSize");
    check(parallelShelfReadPiece(memKey, 0, 9) == QLatin1String("hello-mem"), "memory: readPiece");
    check(parallelShelfHoldRead(memKey, 0, 5, QStringLiteral("mem-hold")) == QLatin1String("hello"),
          "memory: holdRead");

    // 7. Bare home, cwd, /, /tmp, and folders containing unrelated files never count as app folders.
    check(!parallelShelfIsValidAppFolder(home), "bare HOME never counts as app folder");
    check(!parallelShelfIsValidAppFolder(QDir::currentPath()), "cwd never counts as app folder");
    check(!parallelShelfIsValidAppFolder(QStringLiteral("/")), "/ never counts as app folder");
    check(!parallelShelfIsValidAppFolder(QStringLiteral("/tmp")), "/tmp never counts as app folder");
    const QString polluted = home + QStringLiteral("/parallel-shelf");
    check(writeRawFile(polluted + QStringLiteral("/wallet.dat"), QByteArray("keys")),
          "create ~/parallel-shelf/wallet.dat");
    check(!parallelShelfIsValidAppFolder(polluted),
          "~/parallel-shelf containing unrelated files never counts as app folder");

    // Clean up temporary files created inside cacheDir / workDir.
    for (const QString &f : cleanupFiles)
        QFile::remove(f);
    for (const QString &d : cleanupDirs)
        QDir(d).removeRecursively();

    if (g_failures > 0) {
        std::fprintf(stderr, "PATH_GUARD_FAIL failures=%d\n", g_failures);
        return 1;
    }
    std::printf("PATH_GUARD_OK cache=%s work=%s\n", qPrintable(cacheDir), qPrintable(workDir));
    return 0;
}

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
    const QString bookEpub = home + QStringLiteral("/Downloads/novel.epub");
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
    check(writeRawFile(bookEpub, QByteArray("PK\x03\x04epub", 8)), "create ~/Downloads/novel.epub");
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

    // 0. App-folder cache must not lock in an empty allowlist after a transient failure.
    parallelShelfSetForceEmptyAppFoldersForTest(true);
    check(parallelShelfAppFolders().isEmpty(),
          "app-folder cache: transient empty lookup returns empty");
    parallelShelfSetForceEmptyAppFoldersForTest(false);
    check(!parallelShelfAppFolders().isEmpty(),
          "app-folder cache: recovers on next call with same envKey");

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
    check(parallelShelfAllowRead(bookEpub), "~/Downloads/novel.epub allowRead");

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

    // The key that signs your books: nobody else on this computer reads it.
    const QString key = QFileInfo(cacheOut).absolutePath() + QStringLiteral("/publisher.json");
    const QFileDevice::Permissions others = QFileDevice::ReadGroup | QFileDevice::ReadOther;
    check(writeRawFile(key, "{}"), "a key file of an older version");
    QFile::setPermissions(key, QFile::permissions(key) | others);
    check(parallelShelfReadPiece(key, 0, 10) == QStringLiteral("{}")
              && !(QFile::permissions(key) & others), "is made private when it is read");
    QFile::remove(key);
    check(parallelShelfWritePiece(key, 0, QStringLiteral("{\"seed\":1}"))
              && !(QFile::permissions(key) & others)
              && (QFile::permissions(key) & QFileDevice::WriteOwner), "a new key file is private");
    QFile::remove(key);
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
    // What goes to Storage tells neither the name the file had nor when it was added, and the
    // same contents get the same name.
    const QString stagedName = QFileInfo(staged).fileName();
    check(stagedName == QString::fromLatin1(QCryptographicHash::hash(pdfBytes, QCryptographicHash::Sha256).toHex().left(16))
              + QStringLiteral(".pdf"), "stageShare names the copy after its contents");
    const QString stagedAgain = parallelShelfStageShare(bookPdf);
    check(QFileInfo(stagedAgain).fileName() == stagedName && stagedAgain != staged, "the same name again, in another folder");
    check(parallelShelfDiscardStaged(stagedAgain) && QFileInfo::exists(staged), "one copy goes, the other stays");
    // Put in again under the name Storage has for it: that name and no other place.
    const QString renewName = QString::fromUtf8("parallel-shelf-stage-1766-\xD0\x9A\xD0\xBD\xD0\xB8\xD0\xB3\xD0\xB0 \xC3\xA9.pdf");
    const QString renewed = parallelShelfStageAs(staged, renewName);
    check(!renewed.isEmpty() && renewed.endsWith(QLatin1Char('/') + renewName) && parallelShelfAllowWrite(renewed), "stageAs keeps the name exactly");
    check(parallelShelfFileSize(renewed) == pdfBytes.size(), "stageAs gives the whole file");
    check(parallelShelfDiscardStaged(renewed) && parallelShelfFileSize(staged) == pdfBytes.size(), "and the file itself stays when it is discarded");
    for (const QString &bad : { QString(), QStringLiteral("."), QStringLiteral(".."), QStringLiteral("../up.pdf"), QStringLiteral("/tmp/x.pdf"),
                                QStringLiteral("a/b.pdf"), QString(300, QLatin1Char('a')), QStringLiteral("a") + QChar(0) + QStringLiteral(".pdf") })
        check(parallelShelfStageAs(staged, bad).isEmpty(), "stageAs refuses a name that is not a plain file name");
    check(parallelShelfStageAs(sshKey, QStringLiteral("key.pdf")).isEmpty(), "stageAs of ~/.ssh/id_ed25519 refused");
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

    // 8. Narrow view-dir page PNG rule: derived from core's own location
    //    (<root>/modules/parallel_shelf_core/... -> <root>/plugins/parallel_shelf/).
    {
        const QString basecampRoot = home + QStringLiteral("/Library/Application Support/Logos/LogosBasecamp");
        const QString fakeCorePlug = basecampRoot
            + QStringLiteral("/modules/parallel_shelf_core/parallel_shelf_core_plugin.dylib");
        const QString viewDir = basecampRoot + QStringLiteral("/plugins/parallel_shelf");
        const QString mainQml = viewDir + QStringLiteral("/Main.qml");
        const QString shippedIcon = viewDir + QStringLiteral("/shelf-icon.png");
        const QString shippedPage = viewDir + QStringLiteral("/page-shipped.png");
        const QString otherAppDir = basecampRoot + QStringLiteral("/plugins/other_app");
        const QString callerDir = home + QStringLiteral("/Documents/caller-view");

        const QByteArray fakePng = QByteArray("\x89PNG\r\n\x1a\n", 8) + QByteArray(40, 'P');
        check(writeRawFile(fakeCorePlug, QByteArray("dylib")), "create simulated core plugin");
        check(writeRawFile(mainQml, QByteArray("import QtQuick 2.15\nItem {}\n")), "create shipped Main.qml");
        check(writeRawFile(shippedIcon, fakePng), "create shipped shelf-icon.png");
        check(writeRawFile(shippedPage, QByteArray("shipped-png-bytes")), "create shipped page-shipped.png");
        QDir().mkpath(otherAppDir);
        QDir().mkpath(callerDir);

        parallelShelfSetCoreBinaryForTest(fakeCorePlug);
        const QString activeCacheDir = parallelShelfCacheDir();
        const QString cachePng = QDir(activeCacheDir).filePath(QStringLiteral("ps-guard-src-%1.png").arg(pidTag));
        cleanupFiles << cachePng;
        check(writeRawFile(cachePng, fakePng), "create cache PNG source");
        check(parallelShelfViewDir() == QFileInfo(viewDir).canonicalFilePath(),
              "viewDir derived from core binary location");

        // Default 0.4.1 safe mode: refuse ALL writes into the plugin install folder
        // until QML explicitly enables legacy view-dir mode.
        const QString page1 = viewDir + QStringLiteral("/page-1.png");
        check(!parallelShelfLegacyViewWriteEnabled(),
              "view dir: legacy view-dir write is disabled by default");
        check(!parallelShelfAllowViewPngWrite(page1),
              "view dir (0.4.1 default): page-1.png write refused");
        check(!parallelShelfCopyFile(cachePng, page1),
              "view dir (0.4.1 default): copyFile cache PNG -> page-1.png refused");
        check(!QFileInfo::exists(page1),
              "view dir (0.4.1 default): page-1.png not created");
        check(parallelShelfRenderPage(testCid, 0, 640, page1).isEmpty(),
              "view dir (0.4.1 default): renderPage to view dir refused");
        check(!QFileInfo::exists(page1),
              "view dir (0.4.1 default): renderPage did not create page-1.png");
        check(!parallelShelfAllowDiskWrite(viewDir + QStringLiteral("/count-abc.png")),
              "view dir: count-*.png write refused");
        check(!parallelShelfAllowDiskWrite(viewDir + QStringLiteral("/wanted-abc-0.txt")),
              "view dir: wanted-*.txt write refused");
        check(!parallelShelfAllowMkdir(viewDir + QStringLiteral("/sub")),
              "view dir: mkdir inside install dir refused");

        // Legacy mode (older Basecamp without SandboxImages):
        // Allowed: new page-1.png directly in view dir
        parallelShelfSetLegacyViewWrite(true);
        check(parallelShelfAllowViewPngWrite(page1), "view dir (legacy): new page-1.png allowed");
        check(parallelShelfCopyFile(cachePng, page1), "view dir (legacy): copyFile cache PNG -> page-1.png succeeds");
        check(parallelShelfAllowDiskRead(page1), "view dir (legacy): written page-1.png readable");
        check(!parallelShelfAllowViewPngWrite(page1), "view dir (legacy): existing page-1.png not overwritten");
        check(!parallelShelfCopyFile(cachePng, page1), "view dir (legacy): copyFile refuses overwriting page-1.png");

        // Refused: writePiece into view dir even for page-*.png
        const QString page2 = viewDir + QStringLiteral("/page-2.png");
        check(!parallelShelfAllowWrite(page2), "view dir: writePiece to page-2.png refused");
        check(!parallelShelfWritePiece(page2, 0, QStringLiteral("raw")),
              "view dir: writePiece does not write page-2.png");
        check(!QFileInfo::exists(page2), "view dir: page-2.png not created by writePiece");

        // Refused: Main.qml, x.js, qmldir
        const QString xJs = viewDir + QStringLiteral("/x.js");
        const QString qmldir = viewDir + QStringLiteral("/qmldir");
        check(!parallelShelfAllowViewPngWrite(mainQml), "view dir: Main.qml refused");
        check(!parallelShelfCopyFile(cachePng, mainQml), "view dir: copyFile to Main.qml refused");
        check(!parallelShelfAllowViewPngWrite(xJs), "view dir: x.js refused");
        check(!parallelShelfCopyFile(cachePng, xJs), "view dir: copyFile to x.js refused");
        check(!QFileInfo::exists(xJs), "view dir: x.js not created");
        check(!parallelShelfAllowViewPngWrite(qmldir), "view dir: qmldir refused");
        check(!parallelShelfCopyFile(cachePng, qmldir), "view dir: copyFile to qmldir refused");
        check(!QFileInfo::exists(qmldir), "view dir: qmldir not created");

        // Refused: existing shipped files (both non-page asset and existing page-shipped.png)
        check(!parallelShelfAllowViewPngWrite(shippedIcon), "view dir: existing shelf-icon.png refused");
        check(!parallelShelfCopyFile(cachePng, shippedIcon), "view dir: copyFile to shelf-icon.png refused");
        check(!parallelShelfAllowViewPngWrite(shippedPage), "view dir: existing shipped page-shipped.png refused");
        check(!parallelShelfCopyFile(cachePng, shippedPage), "view dir: copyFile to shipped page-shipped.png refused");
        {
            QFile checkShipped(shippedPage);
            check(checkShipped.open(QIODevice::ReadOnly)
                      && checkShipped.readAll() == QByteArray("shipped-png-bytes"),
                  "view dir: existing shipped file bytes unchanged");
        }

        // Refused: caller-chosen view dir and subdirectories
        const QString callerPage = callerDir + QStringLiteral("/page-1.png");
        const QString otherAppPage = otherAppDir + QStringLiteral("/page-1.png");
        const QString subPage = viewDir + QStringLiteral("/sub/page-1.png");
        check(!parallelShelfAllowViewPngWrite(callerPage), "caller-chosen view dir refused");
        check(!parallelShelfCopyFile(cachePng, callerPage), "copyFile to caller-chosen view dir refused");
        check(!QFileInfo::exists(callerPage), "caller-chosen view dir page-1.png not created");
        check(!parallelShelfAllowViewPngWrite(otherAppPage), "other plugin dir refused");
        check(!parallelShelfAllowViewPngWrite(subPage), "view dir subdirectory refused");

        // Also verify qml/ subdirectory layout (<root>/plugins/parallel_shelf/qml/Main.qml)
        const QString qmlSubDir = viewDir + QStringLiteral("/qml");
        check(writeRawFile(qmlSubDir + QStringLiteral("/Main.qml"), QByteArray("Item {}\n")),
              "create plugins/parallel_shelf/qml/Main.qml");
        check(parallelShelfViewDir() == QFileInfo(qmlSubDir).canonicalFilePath(),
              "viewDir resolves to qml/ subdir when qml/Main.qml exists");
        check(parallelShelfAllowViewPngWrite(qmlSubDir + QStringLiteral("/page-1.png")),
              "qml/ view dir (legacy): new page-1.png allowed");
        check(!parallelShelfAllowViewPngWrite(qmlSubDir + QStringLiteral("/Main.qml")),
              "qml/ view dir (legacy): Main.qml refused");

        parallelShelfSetLegacyViewWrite(false);
        check(!parallelShelfAllowViewPngWrite(qmlSubDir + QStringLiteral("/page-9.png")),
              "qml/ view dir (0.4.1 default): page-9.png refused again after disabling legacy mode");

        parallelShelfSetCoreBinaryForTest(QString());
    }

    // 9. Narrow Downloads/Parallel Shelf/ rule: create folder, allow only new
    //    files with shareable extensions, never overwrite, refuse elsewhere in Downloads.
    {
        const QString dlDir = home + QStringLiteral("/Downloads/Parallel Shelf");
        check(parallelShelfDownloadsDir() == dlDir, "downloads dir is ~/Downloads/Parallel Shelf");

        const QString dlBook = dlDir + QStringLiteral("/book.pdf");
        check(parallelShelfAllowDownloadWrite(dlBook), "Downloads/Parallel Shelf/book.pdf allowed");
        const QString firstPath = parallelShelfUniqueDownloadPath(QStringLiteral("book.pdf"));
        check(firstPath == dlBook, "uniqueDownloadPath creates dir and returns book.pdf");
        check(QFileInfo(dlDir).isDir(), "Downloads/Parallel Shelf directory created");

        const QString src1 = QDir(workDir).filePath(QStringLiteral("ps-guard-dl1-%1.pdf").arg(pidTag));
        const QString src2 = QDir(workDir).filePath(QStringLiteral("ps-guard-dl2-%1.pdf").arg(pidTag));
        cleanupFiles << src1 << src2;
        check(writeRawFile(src1, QByteArray("%PDF-first")), "create first download source");
        check(writeRawFile(src2, QByteArray("%PDF-second")), "create second download source");

        check(parallelShelfCopyFile(src1, firstPath), "copyFile to Downloads/Parallel Shelf/book.pdf succeeds");
        check(!parallelShelfAllowDownloadWrite(dlBook), "existing Downloads/Parallel Shelf/book.pdf refused");
        check(!parallelShelfCopyFile(src2, dlBook), "copyFile does not overwrite existing book.pdf");
        {
            QFile orig(dlBook);
            check(orig.open(QIODevice::ReadOnly) && orig.readAll() == QByteArray("%PDF-first"),
                  "existing book.pdf content unchanged");
        }

        const QString secondPath = parallelShelfUniqueDownloadPath(QStringLiteral("book.pdf"));
        check(secondPath == dlDir + QStringLiteral("/book (2).pdf"),
              "uniqueDownloadPath appends ' (2)' when book.pdf exists");
        check(parallelShelfAllowDownloadWrite(secondPath), "Downloads/Parallel Shelf/book (2).pdf allowed");
        check(parallelShelfCopyFile(src2, secondPath), "copyFile to book (2).pdf succeeds");

        // Refused: directly in ~/Downloads/ (outside Parallel Shelf/)
        const QString bareDownloadsBook = home + QStringLiteral("/Downloads/new-book.pdf");
        check(!parallelShelfAllowDownloadWrite(bareDownloadsBook), "~/Downloads/new-book.pdf refused");
        check(!parallelShelfCopyFile(src1, bareDownloadsBook), "copyFile to ~/Downloads/new-book.pdf refused");
        check(!QFileInfo::exists(bareDownloadsBook), "~/Downloads/new-book.pdf not created");

        // Refused: subdirectory under ~/Downloads/Parallel Shelf/
        const QString dlSubBook = dlDir + QStringLiteral("/sub/book.pdf");
        check(!parallelShelfAllowDownloadWrite(dlSubBook), "Downloads/Parallel Shelf/sub/book.pdf refused");

        // Refused: non-shareable extension (notes.json)
        const QString dlJson = dlDir + QStringLiteral("/notes.json");
        check(!parallelShelfAllowDownloadWrite(dlJson), "Downloads/Parallel Shelf/notes.json refused");
        check(parallelShelfUniqueDownloadPath(QStringLiteral("notes.json")).isEmpty(),
              "uniqueDownloadPath refuses notes.json");
        check(!parallelShelfCopyFile(src1, dlJson), "copyFile to notes.json refused");
        check(!QFileInfo::exists(dlJson), "Downloads/Parallel Shelf/notes.json not created");

        // Allowed: shareable audiobook extension (track.mp3) and epub (novel.epub)
        const QString dlMp3 = parallelShelfUniqueDownloadPath(QStringLiteral("track.mp3"));
        check(dlMp3 == dlDir + QStringLiteral("/track.mp3"), "uniqueDownloadPath allows track.mp3");
        check(parallelShelfAllowDownloadWrite(dlMp3), "Downloads/Parallel Shelf/track.mp3 allowed");
        const QString dlEpub = parallelShelfUniqueDownloadPath(QStringLiteral("novel.epub"));
        check(dlEpub == dlDir + QStringLiteral("/novel.epub"), "uniqueDownloadPath allows novel.epub");
        check(parallelShelfAllowDownloadWrite(dlEpub), "Downloads/Parallel Shelf/novel.epub allowed");
    }

    // 10. Never write inside the installed app on Linux, AppImage, or macOS
    //     (even without a core binary override). Sibling module_data/ stays allowed.
    {
        parallelShelfSetCoreBinaryForTest(QString());
        parallelShelfSetViewDirForTest(QString());
        parallelShelfSetLegacyViewWrite(false);

        const QString linuxPluginDir = home + QStringLiteral("/.local/share/Logos/LogosBasecamp/plugins/parallel_shelf");
        const QString linuxPluginPng = linuxPluginDir + QStringLiteral("/page-0.png");
        const QString linuxModuleFile = home + QStringLiteral("/.local/share/Logos/LogosBasecamp/modules/parallel_shelf_core/x.dat");
        const QString linuxModuleData = home + QStringLiteral("/.local/share/Logos/LogosBasecamp/module_data/parallel_shelf_core/parallel-shelf/hold.pdf");

        const QString appImagePng = QStringLiteral("/tmp/.mount_LogosB123/plugins/parallel_shelf/page-0.png");
        const QString appImageCover = QStringLiteral("/tmp/.mount_LogosB123/usr/share/parallel_shelf/cover.png");

        const QString macPluginDir = home + QStringLiteral("/Library/Application Support/Logos/LogosBasecamp/plugins/parallel_shelf/qml");
        const QString macPluginPng = macPluginDir + QStringLiteral("/page-0.png");
        const QString macModuleFile = home + QStringLiteral("/Library/Application Support/Logos/LogosBasecamp/modules/parallel_shelf_core/x.dat");
        const QString macModuleData = home + QStringLiteral("/Library/Application Support/Logos/LogosBasecamp/module_data/parallel_shelf_core/parallel-shelf/hold.pdf");

        // Linux ~/.local/share/Logos/LogosBasecamp/plugins & modules
        check(parallelShelfIsInsideInstallDir(linuxPluginPng), "Linux plugins/ path flagged as install dir");
        check(parallelShelfIsInsideInstallDir(linuxModuleFile), "Linux modules/ path flagged as install dir");
        check(!parallelShelfAllowWrite(linuxPluginPng), "Linux plugins/ write refused");
        check(!parallelShelfAllowDiskWrite(linuxPluginPng), "Linux plugins/ disk write refused");
        check(!parallelShelfAllowMkdir(linuxPluginDir), "Linux plugins/ mkdir refused");
        check(!parallelShelfAllowWrite(linuxModuleFile), "Linux modules/ write refused");
        check(parallelShelfTryRoot(linuxPluginDir, true).isEmpty(), "Linux plugins/ tryRoot refused");
        check(parallelShelfRenderPage(testCid, 0, 640, linuxPluginPng).isEmpty(),
              "Linux plugins/ renderPage refused");
        check(!QFileInfo::exists(linuxPluginPng), "Linux plugins/ page-0.png not created");

        // AppImage /tmp/.mount_*/...
        check(parallelShelfIsAppImageMount(appImagePng), "AppImage mount detected");
        check(parallelShelfIsInsideInstallDir(appImagePng), "AppImage plugins/ flagged as install dir");
        check(parallelShelfIsInsideInstallDir(appImageCover), "AppImage usr/share flagged as install dir");
        check(!parallelShelfAllowWrite(appImagePng), "AppImage plugins/ write refused");
        check(!parallelShelfAllowWrite(appImageCover), "AppImage cover write refused");
        check(!parallelShelfAllowMkdir(QStringLiteral("/tmp/.mount_LogosB123/plugins/parallel_shelf")),
              "AppImage mkdir refused");
        check(parallelShelfTryRoot(QStringLiteral("/tmp/.mount_LogosB123/usr"), false).isEmpty(),
              "AppImage tryRoot refused");
        parallelShelfSetLegacyViewWrite(true);
        check(!parallelShelfAllowViewPngWrite(appImagePng), "AppImage refused even in legacy view mode");
        parallelShelfSetLegacyViewWrite(false);

        // macOS ~/Library/Application Support/Logos/LogosBasecamp/plugins & modules
        check(parallelShelfIsInsideInstallDir(macPluginPng), "macOS plugins/ path flagged as install dir");
        check(parallelShelfIsInsideInstallDir(macModuleFile), "macOS modules/ path flagged as install dir");
        check(!parallelShelfAllowWrite(macPluginPng), "macOS plugins/ write refused");
        check(!parallelShelfAllowDiskWrite(macPluginPng), "macOS plugins/ disk write refused");
        check(!parallelShelfAllowMkdir(macPluginDir), "macOS plugins/ mkdir refused");
        check(!parallelShelfAllowWrite(macModuleFile), "macOS modules/ write refused");
        check(parallelShelfTryRoot(macPluginDir, true).isEmpty(), "macOS plugins/ tryRoot refused");
        check(parallelShelfRenderPage(testCid, 0, 640, macPluginPng).isEmpty(),
              "macOS plugins/ renderPage refused");
        check(!QFileInfo::exists(macPluginPng), "macOS plugins/ page-0.png not created");

        // Sibling module_data/ must NOT be flagged as an install dir.
        check(!parallelShelfIsInsideInstallDir(linuxModuleData), "Linux module_data/ is not an install dir");
        check(!parallelShelfIsInsideInstallDir(macModuleData), "macOS module_data/ is not an install dir");
    }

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

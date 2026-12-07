#include "file_read.h"

#include <QByteArray>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QString>
#include <QTemporaryDir>
#include <cstdio>

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    app.setOrganizationName(QStringLiteral("parallel-shelf-tests"));
    app.setApplicationName(QStringLiteral("parallel-shelf-tests"));

    QTemporaryDir tmpHome;
    if (!tmpHome.isValid()) {
        std::printf("HOLD_MAP could not create temporary HOME\n");
        return 1;
    }
    qputenv("HOME", tmpHome.path().toLocal8Bit());
    qunsetenv("XDG_CACHE_HOME");
    qunsetenv("XDG_DATA_HOME");

    const QString home = QFileInfo(tmpHome.path()).canonicalFilePath();
    QDir().mkpath(home + QStringLiteral("/Downloads"));

    const QString cid = QStringLiteral("zDvHoldMapTestCid");
    const QString hold = parallelShelfHoldFile(cid);
    if (hold.isEmpty() || hold.at(0) != QLatin1Char('/') || parallelShelfIsGlobalTmp(hold)) {
        std::printf("HOLD_MAP no hold path\n");
        return 1;
    }
    const QString piece = QStringLiteral("%PDF-hold");
    if (!parallelShelfWritePiece(hold, 0, piece)) {
        std::printf("HOLD_MAP writePiece failed path=%s\n", qPrintable(hold));
        return 1;
    }
    if (!parallelShelfWriteHold(cid, hold)) {
        std::printf("HOLD_MAP writeHold failed\n");
        return 1;
    }
    const QString sidecar = hold + QStringLiteral(".cid");
    const QString index = QDir(QFileInfo(hold).absolutePath())
            .filePath(QStringLiteral("parallel-shelf-holds.json"));
    if (!QFileInfo(sidecar).isFile() || !QFileInfo(index).isFile()) {
        std::printf("HOLD_MAP missing sidecar=%d index=%d dir=%s\n",
                    QFileInfo(sidecar).isFile() ? 1 : 0,
                    QFileInfo(index).isFile() ? 1 : 0,
                    qPrintable(QFileInfo(hold).absolutePath()));
        return 1;
    }
    const QString got = parallelShelfReadHold(cid);
    std::printf("HOLD_MAP hold=%s got=%s sidecar=1 index=1\n",
                qPrintable(hold), qPrintable(got));
    if (got != hold)
        return 2;
    if (parallelShelfFileSize(got) <= 0)
        return 2;

    const QString src = home + QStringLiteral("/Downloads/ps-keep-hold-src.pdf");
    QFile srcFile(src);
    if (!srcFile.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return 3;
    srcFile.write("%PDF-keep");
    srcFile.close();
    const QString key = QStringLiteral("share-keep-hold");
    if (parallelShelfHoldRead(src, 0, 9, key) != QStringLiteral("%PDF-keep"))
        return 3;
    const QString keptCid = QStringLiteral("zDvKeepHoldTestCid");
    const QString kept = parallelShelfKeepHold(key, keptCid);
    if (kept.isEmpty() || parallelShelfFileSize(kept) != 9)
        return 3;
    if (parallelShelfReadHold(keptCid) != kept)
        return 3;

    const QString choose = home + QStringLiteral("/Downloads/farewell-to-westphalia-foss-edition.pdf");
    QFile chooseFile(choose);
    if (!chooseFile.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return 4;
    chooseFile.write("%PDF-choose");
    chooseFile.close();
    const QString chooseCanon = QFileInfo(choose).canonicalFilePath();

    const QString sourceCid = QStringLiteral("zDvRememberSourceCid");
    if (!parallelShelfRememberSource(sourceCid, choose)) {
        std::printf("HOLD_MAP rememberSource failed\n");
        return 4;
    }
    if (parallelShelfReadSource(sourceCid) != chooseCanon) {
        std::printf("HOLD_MAP readSource=%s\n", qPrintable(parallelShelfReadSource(sourceCid)));
        return 4;
    }
    if (!parallelShelfRememberSource(sourceCid, QString()))
        return 4;
    if (!parallelShelfReadSource(sourceCid).isEmpty())
        return 4;
    if (!parallelShelfRememberSource(sourceCid, choose))
        return 4;
    parallelShelfRememberSource(sourceCid, QString());

    const QString copyDest = QDir(QFileInfo(hold).absolutePath())
            .filePath(QStringLiteral("parallel-shelf-copy.bin"));
    if (!parallelShelfCopyFile(hold, copyDest)) {
        std::printf("HOLD_MAP copyFile failed\n");
        return 5;
    }
    if (parallelShelfFileSize(copyDest) != parallelShelfFileSize(hold))
        return 5;

    QFile::remove(copyDest);
    QFile::remove(kept);
    QFile::remove(kept + QStringLiteral(".cid"));
    QFile::remove(hold);
    QFile::remove(sidecar);

    // forgetHold: deletes hold file, .cid sidecar, staged share copy and index records,
    // while refusing to touch paths outside the app folder (user original file, install dir).
    {
        const QString userOrig = home + QStringLiteral("/Downloads/user-original-keep.pdf");
        QFile uof(userOrig);
        if (!uof.open(QIODevice::WriteOnly | QIODevice::Truncate)
                || uof.write("%PDF-user-original") != 18) {
            std::printf("FORGET_HOLD could not write user original\n");
            return 6;
        }
        uof.close();

        const QString staged = parallelShelfStageShare(userOrig);
        if (staged.isEmpty() || !QFileInfo::exists(staged)) {
            std::printf("FORGET_HOLD stageShare failed\n");
            return 6;
        }
        const QString fCid = QStringLiteral("zDvForgetHoldTestCid");
        if (!parallelShelfWriteHold(fCid, staged)) {
            std::printf("FORGET_HOLD writeHold(staged) failed\n");
            return 6;
        }
        if (!parallelShelfRememberSource(fCid, userOrig)) {
            std::printf("FORGET_HOLD rememberSource(userOrig) failed\n");
            return 6;
        }
        const QString defHold = parallelShelfHoldFile(fCid);
        if (!parallelShelfWritePiece(defHold, 0, QStringLiteral("%PDF-def"))) {
            std::printf("FORGET_HOLD writePiece(defHold) failed\n");
            return 6;
        }

        const QJsonObject res = parallelShelfForgetHold(fCid);
        if (!res.value(QStringLiteral("removedHoldRecord")).toBool()
                || !res.value(QStringLiteral("removedSourceRecord")).toBool()) {
            std::printf("FORGET_HOLD missing record removal flags\n");
            return 7;
        }
        if (QFileInfo::exists(staged) || QFileInfo::exists(staged + QStringLiteral(".cid"))
                || QFileInfo::exists(defHold)) {
            std::printf("FORGET_HOLD staged/hold files still exist\n");
            return 7;
        }
        if (!parallelShelfReadHold(fCid).isEmpty() || !parallelShelfReadSource(fCid).isEmpty()) {
            std::printf("FORGET_HOLD readHold/readSource still populated\n");
            return 7;
        }
        if (!QFileInfo::exists(userOrig) || parallelShelfFileSize(userOrig) != 18) {
            std::printf("FORGET_HOLD touched user original file!\n");
            return 7;
        }
        bool skippedOrig = false;
        const QString origCanon = QFileInfo(userOrig).canonicalFilePath();
        const QJsonArray skipped = res.value(QStringLiteral("skippedPaths")).toArray();
        for (const QJsonValue &v : skipped) {
            if (v.toString() == origCanon)
                skippedOrig = true;
        }
        if (!skippedOrig) {
            std::printf("FORGET_HOLD did not record skipped user original path\n");
            return 7;
        }

        // Refuses paths inside install dir too.
        const QString fakeInstall = home + QStringLiteral("/fake-install/plugins/parallel_shelf/qml");
        QDir().mkpath(fakeInstall);
        const QString installFile = fakeInstall + QStringLiteral("/Main.qml");
        QFile inf(installFile);
        if (!inf.open(QIODevice::WriteOnly | QIODevice::Truncate) || inf.write("Item{}") != 6)
            return 8;
        inf.close();
        parallelShelfSetViewDirForTest(fakeInstall);
        const QString iCid = QStringLiteral("zDvForgetInstallCid");
        {
            QMutexLocker lock(&parallelShelfHoldLock());
            parallelShelfHoldPaths().insert(iCid, installFile);
        }
        parallelShelfForgetHold(iCid);
        parallelShelfSetViewDirForTest(QString());
        if (!QFileInfo::exists(installFile)) {
            std::printf("FORGET_HOLD deleted file inside install dir!\n");
            return 8;
        }
        std::printf("FORGET_HOLD_OK\n");
    }

    return 0;
}

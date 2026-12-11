#include "incoming.h"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QJsonObject>
#include <QString>
#include <QStringList>
#include <QTemporaryDir>
#include <cstdio>

namespace {

int gFailures = 0;

void check(bool cond, const char *msg)
{
    if (!cond) {
        std::printf("INCOMING FAIL: %s\n", msg);
        ++gFailures;
    }
}

} // namespace

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    app.setOrganizationName(QStringLiteral("parallel-shelf-tests"));
    app.setApplicationName(QStringLiteral("parallel-shelf-tests"));

    QTemporaryDir tmpHome;
    if (!tmpHome.isValid()) {
        std::printf("INCOMING could not create temporary HOME\n");
        return 1;
    }
    qputenv("HOME", tmpHome.path().toLocal8Bit());
    qunsetenv("XDG_CACHE_HOME");
    qunsetenv("XDG_DATA_HOME");

    // 1. Take on empty inbox (before any file exists).
    {
        QString err;
        const QJsonObject empty = parallelShelfTakeIncoming(&err);
        check(err.isEmpty(), "takeIncoming on empty has no error");
        check(empty.value(QStringLiteral("empty")).toBool() == true,
              "takeIncoming on empty returns {empty: true}");
    }

    // 2. Refusal of bad sources leaves inbox untouched.
    {
        const QStringList badSources = {
            QString(),
            QStringLiteral("   "),
            QStringLiteral("https://example.com/lan-03.pdf"),
            QStringLiteral("http://example.com/a.pdf"),
            QStringLiteral("file:///etc/passwd"),
            QStringLiteral("/etc/passwd"),
            QStringLiteral("../secret.pdf"),
            QStringLiteral("bad name!"),
            QStringLiteral("lns://bad_name"),
            QStringLiteral("lns://"),
            QStringLiteral("lns://lan-03/subpath.pdf"),
            QStringLiteral("-leading"),
            QStringLiteral("trailing-"),
            QString(65, QLatin1Char('a')),
            QStringLiteral("cid://zz3MgqSM57Y167qWgdmpmtomg2zAiBd3uhVXBfaiUNC3NKHyZLjC2"),
            QStringLiteral("z") + QString(65, QLatin1Char('0')),
            QStringLiteral("zz3_short")
        };
        for (const QString &bad : badSources) {
            QString err;
            const QJsonObject res = parallelShelfQueueIncoming(bad, QStringLiteral("Title"), &err);
            check(res.isEmpty(), "bad source refused");
            check(!err.isEmpty(), "bad source sets error message");
        }
        // Embedded NUL byte is also refused.
        {
            QString nulSrc = QStringLiteral("lns://lan");
            nulSrc.append(QChar(0));
            nulSrc.append(QStringLiteral("03"));
            QString err;
            const QJsonObject res = parallelShelfQueueIncoming(nulSrc, QStringLiteral("Title"), &err);
            check(res.isEmpty() && !err.isEmpty(), "source containing NUL refused");
        }
        const QJsonObject stillEmpty = parallelShelfTakeIncoming();
        check(stillEmpty.value(QStringLiteral("empty")).toBool() == true,
              "inbox remains empty after refused sources");
    }

    // 3. Title trimmed, flattened, control-stripped, and cut at 200 characters.
    {
        QString err;
        QString messyTitle = QStringLiteral("  LAN\tIssue\n  03");
        messyTitle.append(QChar(1));
        messyTitle.append(QChar(2));
        messyTitle.append(QStringLiteral("  "));
        const QJsonObject q1 = parallelShelfQueueIncoming(QStringLiteral("  LNS://LAN-03  "), messyTitle, &err);
        check(err.isEmpty() && q1.value(QStringLiteral("queued")).toInt() == 1,
              "valid lns:// source queued (queued=1)");

        const QString longTitle = QStringLiteral("  ") + QString(250, QLatin1Char('X')) + QStringLiteral("  ");
        const QString lezCid = QStringLiteral("zz3MgqSM57Y167qWgdmpmtomg2zAiBd3uhVXBfaiUNC3NKHyZLjC2");
        const QJsonObject q2 = parallelShelfQueueIncoming(lezCid, longTitle, &err);
        check(err.isEmpty() && q2.value(QStringLiteral("queued")).toInt() == 2,
              "valid lez-chunk CID queued (queued=2)");

        const QString storageCid = QStringLiteral("zDvZRwzkzrrYB6sS1rRpRLt4gBhc1pWoyTSjkfszfmj1seaYYLCZ");
        const QJsonObject q3 = parallelShelfQueueIncoming(storageCid, QString(), &err);
        check(err.isEmpty() && q3.value(QStringLiteral("queued")).toInt() == 3,
              "valid Logos Storage CID queued with empty title (queued=3)");

        const QString qmCid = QStringLiteral("QmYwAPJzv5CZsnA625s3Xf2nemtYgPpHdWEz79ojWnPbdG");
        const QJsonObject q4 = parallelShelfQueueIncoming(qmCid, QStringLiteral("IPFS Qm"), &err);
        check(err.isEmpty() && q4.value(QStringLiteral("queued")).toInt() == 4,
              "valid Qm CID queued (queued=4)");

        const QString bafCid = QStringLiteral("bafybeigdyrzt5sfp7udm7hu76uh7y26nf3efuylqabf3oclgtqy55fbzdi");
        const QJsonObject q5 = parallelShelfQueueIncoming(bafCid, QStringLiteral("IPFS baf"), &err);
        check(err.isEmpty() && q5.value(QStringLiteral("queued")).toInt() == 5,
              "valid baf CID queued (queued=5)");

        // Verify inbox file lives in core's data folder, never in install dir.
        const QString inboxPath = parallelShelfIncomingPath();
        check(!inboxPath.isEmpty() && QFileInfo(inboxPath).isFile(),
              "parallel-shelf-incoming.json written in core data folder");
        check(!parallelShelfIsBasecampInstallSubpath(inboxPath),
              "inbox file is never inside Basecamp install folder");

        const QJsonObject t1 = parallelShelfTakeIncoming(&err);
        check(t1.value(QStringLiteral("source")).toString() == QStringLiteral("lns://lan-03"),
              "t1 source normalized to lns://lan-03");
        check(t1.value(QStringLiteral("title")).toString() == QStringLiteral("LAN Issue 03"),
              "t1 title trimmed, flattened, and control chars removed");
        check(t1.value(QStringLiteral("queued_at")).toDouble() > 0,
              "t1 queued_at timestamp set");

        const QJsonObject t2 = parallelShelfTakeIncoming(&err);
        check(t2.value(QStringLiteral("source")).toString() == lezCid,
              "t2 source is lez-chunk CID");
        check(t2.value(QStringLiteral("title")).toString().size() == 200
                  && t2.value(QStringLiteral("title")).toString() == QString(200, QLatin1Char('X')),
              "t2 title cut to 200 characters");

        const QJsonObject t3 = parallelShelfTakeIncoming(&err);
        check(t3.value(QStringLiteral("source")).toString() == storageCid
                  && t3.value(QStringLiteral("title")).toString().isEmpty(),
              "t3 storage CID and empty title preserved");

        const QJsonObject t4 = parallelShelfTakeIncoming(&err);
        check(t4.value(QStringLiteral("source")).toString() == qmCid, "t4 Qm CID preserved");

        const QJsonObject t5 = parallelShelfTakeIncoming(&err);
        check(t5.value(QStringLiteral("source")).toString() == bafCid, "t5 baf CID preserved");

        const QJsonObject t6 = parallelShelfTakeIncoming(&err);
        check(t6.value(QStringLiteral("empty")).toBool() == true,
              "takeIncoming after draining returns {empty: true}");
    }

    // 4. Queue cap 20 (oldest dropped).
    {
        for (int i = 1; i <= 25; ++i) {
            QString err;
            const QString src = QStringLiteral("lns://book-%1").arg(i);
            const QString title = QStringLiteral("Book %1").arg(i);
            const QJsonObject res = parallelShelfQueueIncoming(src, title, &err);
            const int expectedCount = i <= 20 ? i : 20;
            check(err.isEmpty() && res.value(QStringLiteral("queued")).toInt() == expectedCount,
                  "queue cap stays at 20");
        }
        for (int i = 6; i <= 25; ++i) {
            QString err;
            const QJsonObject item = parallelShelfTakeIncoming(&err);
            const QString expectedSrc = QStringLiteral("lns://book-%1").arg(i);
            const QString expectedTitle = QStringLiteral("Book %1").arg(i);
            check(err.isEmpty()
                      && item.value(QStringLiteral("source")).toString() == expectedSrc
                      && item.value(QStringLiteral("title")).toString() == expectedTitle,
                  "oldest 5 dropped, remaining 20 returned in FIFO order");
        }
        const QJsonObject drained = parallelShelfTakeIncoming();
        check(drained.value(QStringLiteral("empty")).toBool() == true,
              "empty after draining 20 capped items");
    }

    if (gFailures > 0) {
        std::printf("INCOMING FAILED (%d failures)\n", gFailures);
        return 1;
    }
    std::printf("INCOMING_OK\n");
    return 0;
}

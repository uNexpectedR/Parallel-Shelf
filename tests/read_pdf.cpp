#include "file_read.h"

#include <QByteArray>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QString>
#include <QTemporaryDir>
#include <cstdio>

static bool preparePdfFixture(const QString &sourceArg, const QString &destPath)
{
    QDir().mkpath(QFileInfo(destPath).absolutePath());
    if (!sourceArg.isEmpty() && QFileInfo(sourceArg).isFile()) {
        QFile::remove(destPath);
        if (QFile::copy(sourceArg, destPath))
            return true;
    }
    QByteArray data(2276462, '\0');
    data.replace(0, 5, "%PDF-");
    data[819] = '\0';
    QFile out(destPath);
    if (!out.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return false;
    const bool ok = out.write(data) == data.size();
    out.close();
    return ok;
}

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    app.setOrganizationName(QStringLiteral("parallel-shelf-tests"));
    app.setApplicationName(QStringLiteral("parallel-shelf-tests"));

    QTemporaryDir tmpHome;
    if (!tmpHome.isValid()) {
        std::fprintf(stderr, "FILEBYTES_FAIL could not create temporary HOME\n");
        return 1;
    }
    qputenv("HOME", tmpHome.path().toLocal8Bit());
    qunsetenv("XDG_CACHE_HOME");
    qunsetenv("XDG_DATA_HOME");

    const QString home = QFileInfo(tmpHome.path()).canonicalFilePath();
    const QString srcArg = argc > 1 ? QString::fromLocal8Bit(argv[1]) : QString();
    const QString path = home + QStringLiteral("/Downloads/farewell-to-westphalia-foss-edition.pdf");
    if (!preparePdfFixture(srcArg, path)) {
        std::fprintf(stderr, "FILEBYTES_FAIL could not create fixture at %s\n", qPrintable(path));
        return 1;
    }

    const qint64 n = parallelShelfFileSize(path);
    const QString head = parallelShelfReadPiece(path, 0, 5);
    const QString nul = parallelShelfReadPiece(path, 819, 1);
    const int nulCode = nul.isEmpty() ? -1 : int(nul.at(0).unicode());
    const QString dest = parallelShelfStageShare(path);
    const qint64 staged = dest.isEmpty() ? -1 : parallelShelfFileSize(dest);
    std::printf("FILEBYTES_OK size=%lld head=%s nul=%d path=%s staged=%s stagedSize=%lld\n",
                static_cast<long long>(n), qPrintable(head), nulCode, qPrintable(path),
                qPrintable(dest), static_cast<long long>(staged));
    const bool copied = dest.startsWith(QLatin1Char('/'))
            && !dest.contains(QLatin1String("/Downloads/"))
            && staged == n;
    if (!dest.isEmpty())
        QFile::remove(dest);
    return (n == 2276462 && head == QLatin1String("%PDF-") && nulCode == 0 && copied) ? 0 : 1;
}

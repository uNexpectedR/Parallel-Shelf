#pragma once

#include "epub.h"
#include "page_render.h"
#include "path_guard.h"

#include <QByteArray>
#include <QDateTime>
#include <QElapsedTimer>
#include <QFileInfo>
#include <QHash>
#include <QJsonArray>
#include <QJsonObject>
#include <QList>
#include <QMutex>
#include <QMutexLocker>
#include <QProcess>
#include <QProcessEnvironment>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QVector>

// Extract and reflow PDF text using staged poppler pdftotext (without -layout).
// Splits on form feed, removes repeated running headers/footers and lone page
// numbers, undoes end-of-line hyphenation, joins wrapped lines into paragraphs,
// and maps each PDF page index to its first block index.

inline constexpr qint64 kParallelShelfMaxPdfTextBytes = qint64(32) * 1024 * 1024;

struct ParallelShelfPdfTextResult {
    QVector<ParallelShelfEpubBlock> blocks;
    QVector<int> pageBlocks;
};

inline QString parallelShelfNormalizeHeaderFooter(const QString &line)
{
    const QString trimmed = parallelShelfEpubCollapseSpaces(line);
    if (trimmed.isEmpty() || trimmed.size() > 120)
        return QString();
    QString out;
    out.reserve(trimmed.size());
    bool inDigit = false;
    for (int i = 0; i < trimmed.size(); ++i) {
        const QChar c = trimmed.at(i);
        if (c.isDigit()) {
            if (!inDigit) {
                out.append(QLatin1Char('#'));
                inDigit = true;
            }
        } else {
            inDigit = false;
            out.append(c.toLower());
        }
    }
    return out;
}

inline bool parallelShelfIsSmallRoman(const QString &s)
{
    if (s.isEmpty() || s.size() > 7)
        return false;
    // Avoid dropping a standalone uppercase "I" that could be a pronoun/heading.
    if (s == QLatin1String("I"))
        return false;
    const QString low = s.toLower();
    for (int i = 0; i < low.size(); ++i) {
        const QChar c = low.at(i);
        if (c != QLatin1Char('i') && c != QLatin1Char('v')
                && c != QLatin1Char('x') && c != QLatin1Char('l')
                && c != QLatin1Char('c'))
            return false;
    }
    // Validate common Roman numeral shape (1..99)
    static const char *kRomans[] = {
        "i","ii","iii","iv","v","vi","vii","viii","ix","x",
        "xi","xii","xiii","xiv","xv","xvi","xvii","xviii","xix","xx",
        "xxi","xxii","xxiii","xxiv","xxv","xxvi","xxvii","xxviii","xxix","xxx",
        "xxxi","xxxii","xxxiii","xxxiv","xxxv","xxxvi","xxxvii","xxxviii","xxxix","xl",
        "xli","xlii","xliii","xliv","xlv","xlvi","xlvii","xlviii","xlix","l"
    };
    const QByteArray b = low.toLatin1();
    for (const char *r : kRomans) {
        if (b == r)
            return true;
    }
    return false;
}

inline bool parallelShelfIsLonePageNumber(const QString &rawLine, bool atPageEdge)
{
    const QString s = parallelShelfEpubCollapseSpaces(rawLine);
    if (s.isEmpty() || s.size() > 32)
        return false;

    // Strip common decorative wrappers around page numbers: "- 12 -", "[12]", "(12)"
    QString core = s;
    auto isDecor = [](QChar c) {
        return c == QLatin1Char('-') || c == QChar(0x2013) || c == QChar(0x2014)
            || c == QLatin1Char('[') || c == QLatin1Char(']')
            || c == QLatin1Char('(') || c == QLatin1Char(')')
            || c == QLatin1Char('|') || c == QChar(0x00B7) || c == QChar(0x2022)
            || c.isSpace();
    };
    int a = 0;
    int b = core.size();
    while (a < b && isDecor(core.at(a)))
        ++a;
    while (b > a && isDecor(core.at(b - 1)))
        --b;
    core = core.mid(a, b - a);
    if (core.isEmpty())
        return false;

    auto allDigits = [](const QString &t) {
        if (t.isEmpty() || t.size() > 5)
            return false;
        for (int i = 0; i < t.size(); ++i) {
            if (!t.at(i).isDigit())
                return false;
        }
        return true;
    };

    if (allDigits(core))
        return true;

    const QString low = core.toLower();
    if (low.startsWith(QLatin1String("page "))) {
        const QString rest = low.mid(5).trimmed();
        if (allDigits(rest))
            return true;
        const int ofIdx = rest.indexOf(QLatin1String(" of "));
        if (ofIdx > 0 && allDigits(rest.left(ofIdx).trimmed())
                && allDigits(rest.mid(ofIdx + 4).trimmed()))
            return true;
    }
    if (low.startsWith(QLatin1String("p. ")) && allDigits(low.mid(3).trimmed()))
        return true;
    const int slash = core.indexOf(QLatin1Char('/'));
    if (slash > 0 && allDigits(core.left(slash).trimmed())
            && allDigits(core.mid(slash + 1).trimmed()))
        return true;

    if (atPageEdge && parallelShelfIsSmallRoman(core))
        return true;

    return false;
}

inline void parallelShelfAppendPdfLine(QString *acc, const QString &nextLine)
{
    if (!acc)
        return;
    const QString next = parallelShelfEpubCollapseSpaces(nextLine);
    if (next.isEmpty())
        return;
    if (acc->isEmpty()) {
        *acc = next;
        return;
    }
    // Undo end-of-line hyphenation when hyphen follows a letter (not "--")
    // and the continuation begins with a lowercase letter.
    const QChar last = acc->at(acc->size() - 1);
    if ((last == QLatin1Char('-') || last == QChar(0x2010))
            && acc->size() >= 2
            && acc->at(acc->size() - 2).isLetter()
            && next.at(0).isLower()) {
        acc->chop(1);
        acc->append(next);
        return;
    }
    acc->append(QLatin1Char(' '));
    acc->append(next);
}

inline bool parallelShelfPdfLineLooksHeading(const QString &plain, int lineCount)
{
    if (lineCount != 1 || plain.size() < 3 || plain.size() > 80)
        return false;
    const QChar end = plain.at(plain.size() - 1);
    if (end == QLatin1Char('.') || end == QLatin1Char(',')
            || end == QLatin1Char(';') || end == QLatin1Char(':'))
        return false;
    if (plain.startsWith(QLatin1String("Chapter "), Qt::CaseInsensitive)
            || plain.startsWith(QLatin1String("Part "), Qt::CaseInsensitive))
        return true;
    int letters = 0;
    int uppers = 0;
    for (int i = 0; i < plain.size(); ++i) {
        const QChar c = plain.at(i);
        if (c.isLetter()) {
            ++letters;
            if (c.isUpper())
                ++uppers;
        }
    }
    return letters >= 4 && uppers == letters;
}

inline bool parallelShelfEndsSentence(const QString &plain)
{
    if (plain.isEmpty())
        return true;
    const QChar c = plain.at(plain.size() - 1);
    return c == QLatin1Char('.') || c == QLatin1Char('!') || c == QLatin1Char('?')
        || c == QLatin1Char(':') || c == QLatin1Char(';')
        || c == QLatin1Char('"') || c == QLatin1Char('\'')
        || c == QChar(0x201D) || c == QChar(0x2019)
        || c == QLatin1Char(')') || c == QLatin1Char(']');
}

inline ParallelShelfPdfTextResult parallelShelfProcessPdfText(const QString &rawInput)
{
    ParallelShelfPdfTextResult res;
    QString normalized = rawInput;
    normalized.replace(QLatin1String("\r\n"), QLatin1String("\n"));
    normalized.replace(QLatin1Char('\r'), QLatin1Char('\n'));

    QStringList rawPages = normalized.split(QChar(0x0c));
    while (rawPages.size() > 1 && rawPages.last().trimmed().isEmpty())
        rawPages.removeLast();

    const int pageCount = rawPages.size();
    QVector<QStringList> pageLines;
    pageLines.reserve(pageCount);

    QHash<QString, int> topCounts;
    QHash<QString, int> botCounts;

    for (int p = 0; p < pageCount; ++p) {
        QStringList lines = rawPages.at(p).split(QLatin1Char('\n'));
        int firstNonBlank = -1;
        int lastNonBlank = -1;
        for (int i = 0; i < lines.size(); ++i) {
            if (!lines.at(i).trimmed().isEmpty()) {
                if (firstNonBlank < 0)
                    firstNonBlank = i;
                lastNonBlank = i;
            }
        }
        if (firstNonBlank >= 0) {
            const QString normTop = parallelShelfNormalizeHeaderFooter(lines.at(firstNonBlank));
            if (!normTop.isEmpty())
                topCounts[normTop] = topCounts.value(normTop, 0) + 1;
        }
        if (lastNonBlank >= 0 && lastNonBlank != firstNonBlank) {
            const QString normBot = parallelShelfNormalizeHeaderFooter(lines.at(lastNonBlank));
            if (!normBot.isEmpty())
                botCounts[normBot] = botCounts.value(normBot, 0) + 1;
        }
        pageLines.push_back(lines);
    }

    QSet<QString> repeatedHeaders;
    QSet<QString> repeatedFooters;
    if (pageCount >= 3) {
        const int threshold = (pageCount <= 5) ? 2 : 3;
        for (auto it = topCounts.constBegin(); it != topCounts.constEnd(); ++it) {
            if (it.value() >= threshold)
                repeatedHeaders.insert(it.key());
        }
        for (auto it = botCounts.constBegin(); it != botCounts.constEnd(); ++it) {
            if (it.value() >= threshold)
                repeatedFooters.insert(it.key());
        }
    }

    struct PlainBlock {
        QString kind;
        QString text;
    };
    QVector<PlainBlock> plainBlocks;
    res.pageBlocks.reserve(pageCount);

    for (int p = 0; p < pageCount; ++p) {
        QStringList lines = pageLines.at(p);

        // Trim leading/trailing blank lines and drop repeated headers/footers & edge page numbers.
        auto trimEdges = [&]() {
            while (!lines.isEmpty() && lines.first().trimmed().isEmpty())
                lines.removeFirst();
            while (!lines.isEmpty() && lines.last().trimmed().isEmpty())
                lines.removeLast();
        };

        trimEdges();
        for (int pass = 0; pass < 2 && !lines.isEmpty(); ++pass) {
            const QString normTop = parallelShelfNormalizeHeaderFooter(lines.first());
            if ((!normTop.isEmpty() && repeatedHeaders.contains(normTop))
                    || parallelShelfIsLonePageNumber(lines.first(), true)) {
                lines.removeFirst();
                trimEdges();
            } else {
                break;
            }
        }
        for (int pass = 0; pass < 2 && !lines.isEmpty(); ++pass) {
            const QString normBot = parallelShelfNormalizeHeaderFooter(lines.last());
            if ((!normBot.isEmpty() && repeatedFooters.contains(normBot))
                    || parallelShelfIsLonePageNumber(lines.last(), true)) {
                lines.removeLast();
                trimEdges();
            } else {
                break;
            }
        }

        // Split remaining lines into paragraphs on blank lines
        QVector<QStringList> pageParas;
        QStringList curPara;
        for (const QString &line : lines) {
            if (line.trimmed().isEmpty()) {
                if (!curPara.isEmpty()) {
                    pageParas.push_back(curPara);
                    curPara.clear();
                }
            } else {
                curPara.append(line);
            }
        }
        if (!curPara.isEmpty())
            pageParas.push_back(curPara);

        int firstBlockForPage = -1;
        for (int pi = 0; pi < pageParas.size(); ++pi) {
            const QStringList &plines = pageParas.at(pi);
            if (plines.size() == 1 && parallelShelfIsLonePageNumber(plines.first(), false))
                continue;

            QString joined;
            for (const QString &l : plines)
                parallelShelfAppendPdfLine(&joined, l);
            if (joined.isEmpty())
                continue;

            const bool isHeading = parallelShelfPdfLineLooksHeading(joined, plines.size());

            // Check cross-page continuation for first paragraph on page p > 0
            if (pi == 0 && !isHeading && !plainBlocks.isEmpty()
                    && plainBlocks.last().kind == QLatin1String("p")) {
                const QString &prev = plainBlocks.last().text;
                const bool prevHyphen = prev.size() >= 2
                    && (prev.at(prev.size() - 1) == QLatin1Char('-')
                        || prev.at(prev.size() - 1) == QChar(0x2010))
                    && prev.at(prev.size() - 2).isLetter();
                const bool startsLower = !joined.isEmpty() && joined.at(0).isLower();
                if ((prevHyphen && startsLower) || (!parallelShelfEndsSentence(prev) && startsLower)) {
                    parallelShelfAppendPdfLine(&plainBlocks.last().text, joined);
                    firstBlockForPage = plainBlocks.size() - 1;
                    continue;
                }
            }

            if (firstBlockForPage < 0)
                firstBlockForPage = plainBlocks.size();
            plainBlocks.push_back({ isHeading ? QStringLiteral("h2") : QStringLiteral("p"), joined });
        }

        if (firstBlockForPage < 0)
            firstBlockForPage = plainBlocks.isEmpty() ? 0 : (plainBlocks.size() - 1);
        res.pageBlocks.push_back(firstBlockForPage);
    }

    res.blocks.reserve(plainBlocks.size());
    for (const PlainBlock &pb : plainBlocks)
        res.blocks.push_back({ pb.kind, parallelShelfEscapeStyledText(pb.text) });

    return res;
}

inline QByteArray parallelShelfRunPdftotext(const QString &resolvedPdf, QString *errorOut = nullptr)
{
    if (resolvedPdf.isEmpty() || !parallelShelfAllowDiskRead(resolvedPdf)) {
        if (errorOut) *errorOut = QStringLiteral("PDF file not found.");
        return QByteArray();
    }

    const QStringList cands = parallelShelfPdftotextCandidates();
    QStringList present;
    for (const QString &c : cands) {
        if (parallelShelfPpmLooksPresent(c))
            present << QFileInfo(c).absoluteFilePath();
    }
    if (present.isEmpty()) {
        if (errorOut) *errorOut = QStringLiteral("pdftotext is missing from this install.");
        return QByteArray();
    }

    for (const QString &rawBin : present) {
        const QString bin = parallelShelfPreparePdftotext(rawBin);
        if (bin.isEmpty())
            continue;
        QProcess proc;
        QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
        const QString libdir = QFileInfo(bin).absolutePath();
        env.insert(QStringLiteral("LD_LIBRARY_PATH"), libdir);
        env.insert(QStringLiteral("DYLD_LIBRARY_PATH"), libdir);
        env.insert(QStringLiteral("DYLD_FALLBACK_LIBRARY_PATH"), libdir);
        proc.setProcessEnvironment(env);

        QStringList args;
        args << QStringLiteral("-enc") << QStringLiteral("UTF-8")
             << resolvedPdf << QStringLiteral("-");
        proc.start(bin, args, QIODevice::ReadOnly);
        if (!proc.waitForStarted(2000)) {
            parallelShelfKillProc(&proc);
            continue;
        }

        QByteArray out;
        QElapsedTimer timer;
        timer.start();
        const qint64 kTimeoutMs = 15000;
        bool failed = false;

        while (proc.state() != QProcess::NotRunning) {
            const qint64 remaining = kTimeoutMs - timer.elapsed();
            if (remaining <= 0) {
                parallelShelfKillProc(&proc);
                failed = true;
                break;
            }
            proc.waitForReadyRead(int(qMin<qint64>(200, remaining)));
            const QByteArray chunk = proc.readAllStandardOutput();
            if (!chunk.isEmpty()) {
                if (out.size() + chunk.size() > kParallelShelfMaxPdfTextBytes) {
                    parallelShelfKillProc(&proc);
                    if (errorOut) *errorOut = QStringLiteral("PDF text exceeds size limit.");
                    return QByteArray();
                }
                out.append(chunk);
            }
        }
        if (failed)
            continue;
        const QByteArray tail = proc.readAllStandardOutput();
        if (!tail.isEmpty()) {
            if (out.size() + tail.size() > kParallelShelfMaxPdfTextBytes) {
                if (errorOut) *errorOut = QStringLiteral("PDF text exceeds size limit.");
                return QByteArray();
            }
            out.append(tail);
        }
        if (proc.exitStatus() == QProcess::NormalExit && proc.exitCode() == 0)
            return out;
    }

    if (errorOut) *errorOut = QStringLiteral("pdftotext could not be run.");
    return QByteArray();
}

inline QJsonObject parallelShelfPdfTextToJson(const ParallelShelfPdfTextResult &res)
{
    QJsonObject obj;
    QJsonArray blocks;
    for (const ParallelShelfEpubBlock &b : res.blocks) {
        QJsonObject bo;
        bo.insert(QStringLiteral("kind"), b.kind);
        bo.insert(QStringLiteral("text"), b.text);
        blocks.append(bo);
    }
    QJsonArray pageBlocks;
    for (int idx : res.pageBlocks)
        pageBlocks.append(idx);
    obj.insert(QStringLiteral("blocks"), blocks);
    obj.insert(QStringLiteral("pageBlocks"), pageBlocks);
    return obj;
}

inline QJsonObject parallelShelfPdfText(const QString &rawCid, QString *errorOut = nullptr)
{
    const QString cid = rawCid.trimmed();
    if (cid.isEmpty()) {
        if (errorOut) *errorOut = QStringLiteral("Missing book CID.");
        return QJsonObject();
    }
    const QString pdf = parallelShelfPdfForCid(cid);
    if (pdf.isEmpty()) {
        if (errorOut) *errorOut = QStringLiteral("PDF file not found.");
        return QJsonObject();
    }
    const QFileInfo fi(pdf);
    const QString cacheKey = cid + QLatin1Char('|') + pdf
        + QLatin1Char('|') + QString::number(fi.size())
        + QLatin1Char('|') + QString::number(fi.lastModified().toMSecsSinceEpoch());

    struct CacheEntry {
        QString key;
        QJsonObject json;
    };
    struct CacheState {
        QMutex mutex;
        QList<CacheEntry> items;
    };
    static CacheState cache;

    {
        QMutexLocker lock(&cache.mutex);
        for (int i = 0; i < cache.items.size(); ++i) {
            if (cache.items.at(i).key == cacheKey)
                return cache.items.at(i).json;
        }
    }

    const QByteArray raw = parallelShelfRunPdftotext(pdf, errorOut);
    if (raw.isEmpty()) {
        if (errorOut && errorOut->isEmpty())
            *errorOut = QStringLiteral("No extractable text found in this PDF.");
        return QJsonObject();
    }
    const ParallelShelfPdfTextResult parsed =
        parallelShelfProcessPdfText(QString::fromUtf8(raw));
    if (parsed.blocks.isEmpty()) {
        if (errorOut) *errorOut = QStringLiteral("No extractable text found in this PDF.");
        return QJsonObject();
    }
    const QJsonObject json = parallelShelfPdfTextToJson(parsed);

    {
        QMutexLocker lock(&cache.mutex);
        for (int i = 0; i < cache.items.size(); ++i) {
            if (cache.items.at(i).key == cacheKey) {
                cache.items.removeAt(i);
                break;
            }
        }
        cache.items.prepend({ cacheKey, json });
        while (cache.items.size() > 4)
            cache.items.removeLast();
    }
    return json;
}

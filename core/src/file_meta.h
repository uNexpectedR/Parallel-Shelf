#pragma once

#include "epub.h"
#include "page_render.h"
#include "path_guard.h"

#include <QByteArray>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QJsonObject>
#include <QProcess>
#include <QProcessEnvironment>
#include <QString>
#include <QStringList>
#include <QVector>
#include <QXmlStreamReader>

#include <cstdint>
#include <cstring>

// Read-only metadata extraction for the Add form (EPUB file/folder, PDF via
// pdfinfo, MP3 ID3v2, M4A ilst, OGG Vorbis comments) with strict path-guard
// enforcement, bounded reads, junk filtering, and filename fallback.

inline constexpr int kParallelShelfMetaTitleMax = 80;
inline constexpr int kParallelShelfMetaAuthorMax = 80;
inline constexpr qint64 kParallelShelfMetaMaxOpfBytes = qint64(1) * 1024 * 1024;
inline constexpr qint64 kParallelShelfMetaMaxMp3Bytes = qint64(256) * 1024;
inline constexpr qint64 kParallelShelfMetaMaxM4aBytes = qint64(4) * 1024 * 1024;
inline constexpr qint64 kParallelShelfMetaMaxOggBytes = qint64(256) * 1024;
inline constexpr qint64 kParallelShelfMetaMaxPdfinfoBytes = qint64(256) * 1024;

struct ParallelShelfFileMeta {
    QString title;
    QString author;
    QString source; // "epub" | "pdf" | "audio" | "filename"
};

inline QString parallelShelfMetaNormalizeSpace(const QString &raw)
{
    QString out;
    out.reserve(raw.size());
    bool inSpace = true;
    for (int i = 0; i < raw.size(); ++i) {
        const QChar c = raw.at(i);
        if (c == QChar(0) || c == QChar(0xFEFF) || c == QChar(0x00AD))
            continue;
        if (c.isSpace() || c == QChar(0x00A0)) {
            if (!inSpace) {
                out.append(QLatin1Char(' '));
                inSpace = true;
            }
            continue;
        }
        if (c.unicode() < 32)
            continue;
        out.append(c);
        inSpace = false;
    }
    if (out.endsWith(QLatin1Char(' ')))
        out.chop(1);
    return out;
}

inline QString parallelShelfCleanMetaField(const QString &raw, int maxLen)
{
    const QString s = parallelShelfMetaNormalizeSpace(raw);
    if (s.isEmpty() || s.size() > maxLen)
        return QString();

    bool hasAlphaNum = false;
    for (int i = 0; i < s.size(); ++i) {
        if (s.at(i).isLetterOrNumber()) {
            hasAlphaNum = true;
            break;
        }
    }
    if (!hasAlphaNum)
        return QString();

    const QString low = s.toLower();
    if (low == QLatin1String("untitled") || low == QLatin1String("unknown"))
        return QString();
    if (low.startsWith(QLatin1String("microsoft word -"))
            || low.startsWith(QStringLiteral("microsoft word \u2013"))
            || low.startsWith(QStringLiteral("microsoft word \u2014")))
        return QString();

    static const char *kBadExts[] = {
        ".doc", ".docx", ".indd", ".pdf", ".tex", ".dvi"
    };
    for (const char *ext : kBadExts) {
        if (low.endsWith(QLatin1String(ext)))
            return QString();
    }

    return s;
}

inline bool parallelShelfIsAsciiDigits(const QString &s)
{
    if (s.isEmpty())
        return false;
    for (int i = 0; i < s.size(); ++i) {
        const ushort u = s.at(i).unicode();
        if (u < '0' || u > '9')
            return false;
    }
    return true;
}

inline QString parallelShelfFilenameTitle(const QString &rawPath)
{
    QString s = parallelShelfPath(rawPath);
    while (s.size() > 1 && s.endsWith(QLatin1Char('/')))
        s.chop(1);
    s.replace(QLatin1Char('\\'), QLatin1Char('/'));
    const int slash = s.lastIndexOf(QLatin1Char('/'));
    if (slash >= 0)
        s = s.mid(slash + 1);
    const int dot = s.lastIndexOf(QLatin1Char('.'));
    if (dot > 0)
        s = s.left(dot);

    for (int i = 0; i < s.size(); ++i) {
        const QChar c = s.at(i);
        if (c == QLatin1Char('_') || c == QLatin1Char('-'))
            s[i] = QLatin1Char(' ');
    }

    const QStringList rawTokens = parallelShelfMetaNormalizeSpace(s)
        .split(QLatin1Char(' '), Qt::SkipEmptyParts);
    QStringList tokens;
    tokens.reserve(rawTokens.size());
    for (const QString &tok : rawTokens) {
        const QString low = tok.toLower();
        if (low == QLatin1String("noimages") || low == QLatin1String("images"))
            continue;
        if (low.size() >= 3 && low.startsWith(QLatin1String("pg"))
                && parallelShelfIsAsciiDigits(low.mid(2)))
            continue;
        tokens.append(tok);
    }
    while (tokens.size() > 1 && parallelShelfIsAsciiDigits(tokens.last()))
        tokens.removeLast();

    QString joined = tokens.join(QLatin1Char(' '));
    if (joined.isEmpty())
        return QString();

    bool hasLower = false;
    bool hasUpper = false;
    for (int i = 0; i < joined.size(); ++i) {
        const QChar c = joined.at(i);
        if (c.isLower())
            hasLower = true;
        else if (c.isUpper())
            hasUpper = true;
    }

    if (hasLower && !hasUpper) {
        static const QStringList kSmall = {
            QStringLiteral("and"), QStringLiteral("of"), QStringLiteral("the"),
            QStringLiteral("a"), QStringLiteral("to"), QStringLiteral("in")
        };
        for (int i = 0; i < tokens.size(); ++i) {
            QString w = tokens.at(i);
            if (i > 0 && kSmall.contains(w))
                continue;
            if (!w.isEmpty())
                w[0] = w.at(0).toUpper();
            tokens[i] = w;
        }
        joined = tokens.join(QLatin1Char(' '));
    }

    if (joined.size() > kParallelShelfMetaTitleMax)
        joined = joined.left(kParallelShelfMetaTitleMax).trimmed();
    return joined;
}

// ---- EPUB (file and Apple Books folder) -----------------------------------

inline QString parallelShelfEpubFindOpfPath(const QByteArray &containerBytes)
{
    QString opfPath;
    QString firstRoot;
    QXmlStreamReader xml(containerBytes);
    while (!xml.atEnd()) {
        if (xml.readNext() == QXmlStreamReader::StartElement
                && xml.name().toString().compare(QLatin1String("rootfile"), Qt::CaseInsensitive) == 0) {
            const QString fullPath = xml.attributes().value(QLatin1String("full-path")).toString().trimmed();
            const QString mediaType = xml.attributes().value(QLatin1String("media-type")).toString().trimmed();
            if (!fullPath.isEmpty()) {
                if (firstRoot.isEmpty())
                    firstRoot = fullPath;
                if (mediaType.compare(QLatin1String("application/oebps-package+xml"), Qt::CaseInsensitive) == 0) {
                    opfPath = fullPath;
                    break;
                }
            }
        }
    }
    if (opfPath.isEmpty())
        opfPath = firstRoot;
    return parallelShelfEpubResolvePath(QString(), opfPath);
}

inline void parallelShelfEpubExtractOpfMeta(const QByteArray &opfBytes,
                                            QString *titleOut,
                                            QString *authorOut)
{
    if (titleOut)
        titleOut->clear();
    if (authorOut)
        authorOut->clear();

    QXmlStreamReader xml(opfBytes);
    bool inMetadata = false;
    while (!xml.atEnd()) {
        const auto tok = xml.readNext();
        if (tok == QXmlStreamReader::StartElement) {
            const QString tag = xml.name().toString().toLower();
            if (tag == QLatin1String("metadata")) {
                inMetadata = true;
            } else if (inMetadata && tag == QLatin1String("title")) {
                const QString t = parallelShelfEpubCollapseSpaces(
                    parallelShelfDecodeHtmlEntities(
                        xml.readElementText(QXmlStreamReader::IncludeChildElements)));
                if (titleOut && titleOut->isEmpty() && !t.isEmpty())
                    *titleOut = t;
            } else if (inMetadata && tag == QLatin1String("creator")) {
                const QString a = parallelShelfEpubCollapseSpaces(
                    parallelShelfDecodeHtmlEntities(
                        xml.readElementText(QXmlStreamReader::IncludeChildElements)));
                if (authorOut && authorOut->isEmpty() && !a.isEmpty())
                    *authorOut = a;
            }
        } else if (tok == QXmlStreamReader::EndElement) {
            if (xml.name().toString().compare(QLatin1String("metadata"), Qt::CaseInsensitive) == 0)
                break;
        }
    }
}

inline bool parallelShelfExtractEpubFileMeta(const QString &resolvedPath,
                                             QString *titleOut,
                                             QString *authorOut)
{
    const qint64 sz = parallelShelfFileSize(resolvedPath);
    if (sz < 22 || static_cast<uint64_t>(sz) > kParallelShelfEpubMaxZipBytes)
        return false;
    QFile f(resolvedPath);
    if (!f.open(QIODevice::ReadOnly))
        return false;
    const QByteArray bytes = f.read(static_cast<qint64>(kParallelShelfEpubMaxZipBytes) + 1);
    f.close();
    if (static_cast<uint64_t>(bytes.size()) > kParallelShelfEpubMaxZipBytes)
        return false;

    ParallelShelfZipArchive zip;
    if (!parallelShelfZipOpen(bytes, &zip, nullptr))
        return false;

    const auto cit = zip.indexByName.constFind(QStringLiteral("META-INF/container.xml"));
    if (cit == zip.indexByName.constEnd())
        return false;
    if (zip.entries.at(cit.value()).uncompSize > static_cast<uint32_t>(kParallelShelfMetaMaxOpfBytes))
        return false;

    QByteArray containerBytes;
    if (!parallelShelfZipReadEntry(&zip, QStringLiteral("META-INF/container.xml"),
                                   &containerBytes, nullptr))
        return false;

    const QString opfPath = parallelShelfEpubFindOpfPath(containerBytes);
    if (opfPath.isEmpty())
        return false;
    const auto oit = zip.indexByName.constFind(opfPath);
    if (oit == zip.indexByName.constEnd())
        return false;
    if (zip.entries.at(oit.value()).uncompSize > static_cast<uint32_t>(kParallelShelfMetaMaxOpfBytes))
        return false;

    QByteArray opfBytes;
    if (!parallelShelfZipReadEntry(&zip, opfPath, &opfBytes, nullptr))
        return false;
    if (opfBytes.size() > kParallelShelfMetaMaxOpfBytes)
        return false;

    parallelShelfEpubExtractOpfMeta(opfBytes, titleOut, authorOut);
    return true;
}

inline bool parallelShelfExtractEpubFolderMeta(const QString &resolvedDir,
                                               QString *titleOut,
                                               QString *authorOut)
{
    if (!parallelShelfIsEpubFolder(resolvedDir))
        return false;

    const QString containerPath = resolvedDir + QLatin1String("/META-INF/container.xml");
    if (!parallelShelfIsRegularFile(containerPath))
        return false;
    const QFileInfo cfi(containerPath);
    if (cfi.size() <= 0 || cfi.size() > kParallelShelfMetaMaxOpfBytes)
        return false;
    QFile cf(containerPath);
    if (!cf.open(QIODevice::ReadOnly))
        return false;
    const QByteArray containerBytes = cf.read(kParallelShelfMetaMaxOpfBytes + 1);
    cf.close();
    if (containerBytes.size() > kParallelShelfMetaMaxOpfBytes)
        return false;

    const QString opfRel = parallelShelfEpubFindOpfPath(containerBytes);
    if (opfRel.isEmpty())
        return false;

    const QString opfFull = resolvedDir + QLatin1Char('/') + opfRel;
    if (!parallelShelfIsRegularFile(opfFull))
        return false;
    const QFileInfo ofi(opfFull);
    const QString opfCanon = ofi.canonicalFilePath();
    const QString dirPrefix = resolvedDir.endsWith(QLatin1Char('/'))
        ? resolvedDir : (resolvedDir + QLatin1Char('/'));
    if (opfCanon.isEmpty() || !opfCanon.startsWith(dirPrefix))
        return false;
    if (ofi.size() <= 0 || ofi.size() > kParallelShelfMetaMaxOpfBytes)
        return false;

    QFile of(opfCanon);
    if (!of.open(QIODevice::ReadOnly))
        return false;
    const QByteArray opfBytes = of.read(kParallelShelfMetaMaxOpfBytes + 1);
    of.close();
    if (opfBytes.size() > kParallelShelfMetaMaxOpfBytes)
        return false;

    parallelShelfEpubExtractOpfMeta(opfBytes, titleOut, authorOut);
    return true;
}

// ---- PDF (poppler pdfinfo) ------------------------------------------------

inline void parallelShelfParsePdfinfoOutput(const QString &output,
                                            QString *titleOut,
                                            QString *authorOut)
{
    if (titleOut)
        titleOut->clear();
    if (authorOut)
        authorOut->clear();

    QString norm = output;
    norm.replace(QLatin1String("\r\n"), QLatin1String("\n"));
    norm.replace(QLatin1Char('\r'), QLatin1Char('\n'));

    const QStringList lines = norm.split(QLatin1Char('\n'));
    for (const QString &line : lines) {
        if (titleOut && titleOut->isEmpty() && line.startsWith(QLatin1String("Title:"))) {
            const QString v = line.mid(6).trimmed();
            if (!v.isEmpty())
                *titleOut = v;
        } else if (authorOut && authorOut->isEmpty() && line.startsWith(QLatin1String("Author:"))) {
            const QString v = line.mid(7).trimmed();
            if (!v.isEmpty())
                *authorOut = v;
        }
    }
}

inline QString parallelShelfRunPdfinfo(const QString &resolvedPdf)
{
    if (resolvedPdf.isEmpty() || !parallelShelfAllowDiskRead(resolvedPdf))
        return QString();

    const QStringList cands = parallelShelfPdfinfoCandidates();
    QStringList present;
    for (const QString &c : cands) {
        if (parallelShelfPpmLooksPresent(c))
            present << QFileInfo(c).absoluteFilePath();
    }
    if (present.isEmpty())
        return QString();

    for (const QString &rawBin : present) {
        const QString bin = parallelShelfPreparePdfinfo(rawBin);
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
        args << QStringLiteral("-enc") << QStringLiteral("UTF-8") << resolvedPdf;
        proc.start(bin, args, QIODevice::ReadOnly);
        if (!proc.waitForStarted(2000)) {
            parallelShelfKillProc(&proc);
            continue;
        }

        QByteArray out;
        QElapsedTimer timer;
        timer.start();
        const qint64 kTimeoutMs = 5000;
        bool failed = false;

        while (proc.state() != QProcess::NotRunning) {
            const qint64 remaining = kTimeoutMs - timer.elapsed();
            if (remaining <= 0) {
                parallelShelfKillProc(&proc);
                failed = true;
                break;
            }
            proc.waitForReadyRead(int(qMin<qint64>(150, remaining)));
            const QByteArray chunk = proc.readAllStandardOutput();
            if (!chunk.isEmpty()) {
                if (out.size() + chunk.size() > kParallelShelfMetaMaxPdfinfoBytes) {
                    parallelShelfKillProc(&proc);
                    failed = true;
                    break;
                }
                out.append(chunk);
            }
        }
        if (failed)
            continue;
        const QByteArray tail = proc.readAllStandardOutput();
        if (!tail.isEmpty() && out.size() + tail.size() <= kParallelShelfMetaMaxPdfinfoBytes)
            out.append(tail);
        if (proc.exitStatus() == QProcess::NormalExit && proc.exitCode() == 0)
            return QString::fromUtf8(out);
    }
    return QString();
}

// ---- Audio (MP3 ID3v2.3/v2.4, M4A ilst, OGG Vorbis/Opus) ------------------

inline uint32_t parallelShelfReadU32BE(const uchar *p)
{
    return (uint32_t(p[0]) << 24)
        | (uint32_t(p[1]) << 16)
        | (uint32_t(p[2]) << 8)
        | uint32_t(p[3]);
}

inline uint64_t parallelShelfReadU64BE(const uchar *p)
{
    return (uint64_t(parallelShelfReadU32BE(p)) << 32)
        | uint64_t(parallelShelfReadU32BE(p + 4));
}

inline bool parallelShelfReadSynchsafe32(const uchar *p, uint32_t *out)
{
    if ((p[0] & 0x80u) || (p[1] & 0x80u) || (p[2] & 0x80u) || (p[3] & 0x80u))
        return false;
    *out = (uint32_t(p[0]) << 21)
        | (uint32_t(p[1]) << 14)
        | (uint32_t(p[2]) << 7)
        | uint32_t(p[3]);
    return true;
}

inline QByteArray parallelShelfId3Deunsync(const QByteArray &in)
{
    QByteArray out;
    out.reserve(in.size());
    for (int i = 0; i < in.size(); ++i) {
        const uchar b = static_cast<uchar>(in.at(i));
        out.append(char(b));
        if (b == 0xFF && i + 1 < in.size() && in.at(i + 1) == '\0')
            ++i;
    }
    return out;
}

inline QString parallelShelfDecodeUtf16Bytes(const QByteArray &raw, bool bigEndian)
{
    const int n = raw.size() & ~1;
    QString out;
    out.reserve(n / 2);
    const uchar *p = reinterpret_cast<const uchar *>(raw.constData());
    for (int i = 0; i + 1 < n; i += 2) {
        const ushort u = bigEndian
            ? static_cast<ushort>((uint16_t(p[i]) << 8) | uint16_t(p[i + 1]))
            : static_cast<ushort>(uint16_t(p[i]) | (uint16_t(p[i + 1]) << 8));
        if (u == 0)
            break;
        if (i == 0 && u == 0xFEFF)
            continue;
        out.append(QChar(u));
    }
    return out;
}

inline QString parallelShelfDecodeId3TextFrame(const QByteArray &payload)
{
    if (payload.size() < 2)
        return QString();
    const uchar enc = static_cast<uchar>(payload.at(0));
    QByteArray body = payload.mid(1);
    if (enc == 0) {
        const int nul = body.indexOf('\0');
        if (nul >= 0)
            body.truncate(nul);
        return QString::fromLatin1(body.constData(), body.size());
    }
    if (enc == 1) {
        bool be = false;
        if (body.size() >= 2) {
            const uchar b0 = static_cast<uchar>(body.at(0));
            const uchar b1 = static_cast<uchar>(body.at(1));
            if (b0 == 0xFE && b1 == 0xFF) {
                be = true;
                body = body.mid(2);
            } else if (b0 == 0xFF && b1 == 0xFE) {
                be = false;
                body = body.mid(2);
            }
        }
        return parallelShelfDecodeUtf16Bytes(body, be);
    }
    if (enc == 2) {
        return parallelShelfDecodeUtf16Bytes(body, true);
    }
    if (enc == 3) {
        const int nul = body.indexOf('\0');
        if (nul >= 0)
            body.truncate(nul);
        return QString::fromUtf8(body.constData(), body.size());
    }
    return QString();
}

inline bool parallelShelfParseId3v2Bytes(const QByteArray &data,
                                        QString *titleOut,
                                        QString *authorOut)
{
    if (titleOut)
        titleOut->clear();
    if (authorOut)
        authorOut->clear();
    if (data.size() < 10)
        return false;
    const uchar *b = reinterpret_cast<const uchar *>(data.constData());
    if (b[0] != 'I' || b[1] != 'D' || b[2] != '3')
        return false;
    const uchar ver = b[3];
    const uchar rev = b[4];
    if ((ver != 3 && ver != 4) || rev == 0xFF)
        return false;
    const uchar flags = b[5];
    uint32_t tagSize = 0;
    if (!parallelShelfReadSynchsafe32(b + 6, &tagSize))
        return false;

    const int maxAvail = data.size();
    const int tagEnd = qMin<int>(maxAvail, 10 + int(qMin<uint32_t>(tagSize, uint32_t(maxAvail))));
    int pos = 10;

    if ((flags & 0x40u) != 0) {
        if (pos + 4 > tagEnd)
            return false;
        if (ver == 3) {
            const uint32_t extSz = parallelShelfReadU32BE(b + pos);
            if (extSz > uint32_t(tagEnd - pos - 4))
                return false;
            pos += 4 + int(extSz);
        } else {
            uint32_t extSz = 0;
            if (!parallelShelfReadSynchsafe32(b + pos, &extSz) || extSz < 6
                    || extSz > uint32_t(tagEnd - pos))
                return false;
            pos += int(extSz);
        }
    }

    int frames = 0;
    while (pos + 10 <= tagEnd && frames < 256) {
        ++frames;
        if (b[pos] == 0)
            break;
        bool validId = true;
        for (int k = 0; k < 4; ++k) {
            const uchar c = b[pos + k];
            if (!((c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9'))) {
                validId = false;
                break;
            }
        }
        if (!validId)
            break;

        uint32_t frameSize = 0;
        if (ver == 4) {
            if (!parallelShelfReadSynchsafe32(b + pos + 4, &frameSize))
                break;
        } else {
            frameSize = parallelShelfReadU32BE(b + pos + 4);
        }
        const uchar f2 = b[pos + 9];
        const int dataStart = pos + 10;
        if (frameSize == 0 || frameSize > uint32_t(tagEnd - dataStart))
            break;

        const bool isTitle = std::memcmp(b + pos, "TIT2", 4) == 0;
        const bool isAuthor = std::memcmp(b + pos, "TPE1", 4) == 0;
        if (isTitle || isAuthor) {
            QByteArray payload(data.constData() + dataStart, int(frameSize));
            if (ver == 4 && (f2 & 0x01u) && payload.size() >= 4)
                payload = payload.mid(4);
            if ((ver == 4 && ((flags & 0x80u) || (f2 & 0x02u)))
                    || (ver == 3 && (flags & 0x80u)))
                payload = parallelShelfId3Deunsync(payload);

            const QString val = parallelShelfDecodeId3TextFrame(payload);
            if (isTitle && titleOut && titleOut->isEmpty() && !val.isEmpty())
                *titleOut = val;
            if (isAuthor && authorOut && authorOut->isEmpty() && !val.isEmpty())
                *authorOut = val;
            if ((!titleOut || !titleOut->isEmpty()) && (!authorOut || !authorOut->isEmpty()))
                break;
        }
        pos = dataStart + int(frameSize);
    }
    return true;
}

inline bool parallelShelfExtractMp3Meta(const QString &resolvedPath,
                                        QString *titleOut,
                                        QString *authorOut)
{
    QFile f(resolvedPath);
    if (!f.open(QIODevice::ReadOnly))
        return false;
    const QByteArray head = f.read(kParallelShelfMetaMaxMp3Bytes);
    f.close();
    return parallelShelfParseId3v2Bytes(head, titleOut, authorOut);
}

inline bool parallelShelfM4aReadBoxHeader(const uchar *data,
                                          int start,
                                          int end,
                                          char typeOut[4],
                                          int *payloadStartOut,
                                          int *boxEndOut)
{
    if (start < 0 || start + 8 > end)
        return false;
    const uint32_t sz32 = parallelShelfReadU32BE(data + start);
    std::memcpy(typeOut, data + start + 4, 4);
    int hdr = 8;
    uint64_t total = sz32;
    if (sz32 == 1) {
        if (start + 16 > end)
            return false;
        total = parallelShelfReadU64BE(data + start + 8);
        hdr = 16;
    } else if (sz32 == 0) {
        total = static_cast<uint64_t>(end - start);
    }
    if (total < static_cast<uint64_t>(hdr)
            || total > static_cast<uint64_t>(end - start))
        return false;
    *payloadStartOut = start + hdr;
    *boxEndOut = start + static_cast<int>(total);
    return true;
}

inline QString parallelShelfM4aExtractIlstText(const uchar *data, int start, int end, int *budget)
{
    int pos = start;
    while (pos + 8 <= end && *budget > 0) {
        --(*budget);
        char type[4];
        int pStart = 0;
        int bEnd = 0;
        if (!parallelShelfM4aReadBoxHeader(data, pos, end, type, &pStart, &bEnd))
            break;
        if (std::memcmp(type, "data", 4) == 0 && bEnd - pStart > 8) {
            const uint32_t kind = parallelShelfReadU32BE(data + pStart);
            const int textOff = pStart + 8;
            const int textLen = bEnd - textOff;
            if (kind == 1) {
                return QString::fromUtf8(reinterpret_cast<const char *>(data + textOff), textLen);
            }
            if (kind == 2) {
                return parallelShelfDecodeUtf16Bytes(
                    QByteArray(reinterpret_cast<const char *>(data + textOff), textLen), true);
            }
        }
        pos = bEnd;
    }
    return QString();
}

inline void parallelShelfM4aScanIlst(const uchar *data,
                                     int start,
                                     int end,
                                     int *budget,
                                     QString *titleOut,
                                     QString *authorOut)
{
    static const char kNam[4] = { char(0xA9), 'n', 'a', 'm' };
    static const char kArt[4] = { char(0xA9), 'A', 'R', 'T' };

    int pos = start;
    while (pos + 8 <= end && *budget > 0) {
        --(*budget);
        char type[4];
        int pStart = 0;
        int bEnd = 0;
        if (!parallelShelfM4aReadBoxHeader(data, pos, end, type, &pStart, &bEnd))
            break;
        if (titleOut && titleOut->isEmpty() && std::memcmp(type, kNam, 4) == 0) {
            *titleOut = parallelShelfM4aExtractIlstText(data, pStart, bEnd, budget);
        } else if (authorOut && authorOut->isEmpty() && std::memcmp(type, kArt, 4) == 0) {
            *authorOut = parallelShelfM4aExtractIlstText(data, pStart, bEnd, budget);
        }
        if ((!titleOut || !titleOut->isEmpty()) && (!authorOut || !authorOut->isEmpty()))
            return;
        pos = bEnd;
    }
}

inline void parallelShelfM4aScanMeta(const uchar *data,
                                     int start,
                                     int end,
                                     int *budget,
                                     QString *titleOut,
                                     QString *authorOut)
{
    // Standard ISO BMFF 'meta' is a FullBox (4-byte version+flags before children).
    auto tryAt = [&](int off) -> bool {
        int pos = off;
        while (pos + 8 <= end && *budget > 0) {
            --(*budget);
            char type[4];
            int pStart = 0;
            int bEnd = 0;
            if (!parallelShelfM4aReadBoxHeader(data, pos, end, type, &pStart, &bEnd))
                return false;
            if (std::memcmp(type, "ilst", 4) == 0) {
                parallelShelfM4aScanIlst(data, pStart, bEnd, budget, titleOut, authorOut);
                return true;
            }
            pos = bEnd;
        }
        return false;
    };

    if (start + 4 <= end && tryAt(start + 4))
        return;
    tryAt(start);
}

inline void parallelShelfM4aScanContainer(const uchar *data,
                                          int start,
                                          int end,
                                          int depth,
                                          int *budget,
                                          QString *titleOut,
                                          QString *authorOut)
{
    if (depth > 6)
        return;
    int pos = start;
    while (pos + 8 <= end && *budget > 0) {
        --(*budget);
        char type[4];
        int pStart = 0;
        int bEnd = 0;
        if (!parallelShelfM4aReadBoxHeader(data, pos, end, type, &pStart, &bEnd))
            break;
        if (std::memcmp(type, "moov", 4) == 0 || std::memcmp(type, "udta", 4) == 0) {
            parallelShelfM4aScanContainer(data, pStart, bEnd, depth + 1, budget, titleOut, authorOut);
            if ((!titleOut || !titleOut->isEmpty()) && (!authorOut || !authorOut->isEmpty()))
                return;
        } else if (std::memcmp(type, "meta", 4) == 0) {
            parallelShelfM4aScanMeta(data, pStart, bEnd, budget, titleOut, authorOut);
            if ((!titleOut || !titleOut->isEmpty()) && (!authorOut || !authorOut->isEmpty()))
                return;
        }
        pos = bEnd;
    }
}

inline bool parallelShelfParseM4aBytes(const QByteArray &data,
                                       QString *titleOut,
                                       QString *authorOut)
{
    if (titleOut)
        titleOut->clear();
    if (authorOut)
        authorOut->clear();
    if (data.size() < 8)
        return false;
    int budget = 512;
    parallelShelfM4aScanContainer(reinterpret_cast<const uchar *>(data.constData()),
                                  0, data.size(), 0, &budget, titleOut, authorOut);
    return true;
}

inline bool parallelShelfExtractM4aMeta(const QString &resolvedPath,
                                        QString *titleOut,
                                        QString *authorOut)
{
    const qint64 sz = parallelShelfFileSize(resolvedPath);
    if (sz < 8)
        return false;
    QFile f(resolvedPath);
    if (!f.open(QIODevice::ReadOnly))
        return false;
    if (sz <= kParallelShelfMetaMaxM4aBytes) {
        const QByteArray buf = f.read(kParallelShelfMetaMaxM4aBytes);
        f.close();
        return parallelShelfParseM4aBytes(buf, titleOut, authorOut);
    }

    // For >4 MB M4As where 'moov' sits after 'mdat', seek across top-level box
    // headers and read only 'moov', staying strictly within the 4 MB read cap.
    qint64 pos = 0;
    qint64 bytesRead = 0;
    for (int boxes = 0; boxes < 64 && pos + 8 <= sz; ++boxes) {
        if (!f.seek(pos))
            break;
        const QByteArray hdr = f.read(16);
        bytesRead += hdr.size();
        if (hdr.size() < 8 || bytesRead > kParallelShelfMetaMaxM4aBytes)
            break;
        const uchar *p = reinterpret_cast<const uchar *>(hdr.constData());
        const uint32_t sz32 = parallelShelfReadU32BE(p);
        uint64_t boxSize = sz32;
        if (sz32 == 1) {
            if (hdr.size() < 16)
                break;
            boxSize = parallelShelfReadU64BE(p + 8);
            if (boxSize < 16)
                break;
        } else if (sz32 == 0) {
            boxSize = static_cast<uint64_t>(sz - pos);
        } else if (sz32 < 8) {
            break;
        }
        if (boxSize > static_cast<uint64_t>(sz - pos))
            break;
        if (std::memcmp(p + 4, "moov", 4) == 0) {
            const qint64 remain = kParallelShelfMetaMaxM4aBytes - bytesRead;
            if (static_cast<qint64>(boxSize) <= remain && f.seek(pos)) {
                const QByteArray moov = f.read(static_cast<qint64>(boxSize));
                f.close();
                return parallelShelfParseM4aBytes(moov, titleOut, authorOut);
            }
            break;
        }
        pos += static_cast<qint64>(boxSize);
    }
    f.close();
    return false;
}

inline bool parallelShelfParseOggBytes(const QByteArray &data,
                                       QString *titleOut,
                                       QString *authorOut)
{
    if (titleOut)
        titleOut->clear();
    if (authorOut)
        authorOut->clear();
    if (data.size() < 27 || !data.startsWith("OggS"))
        return false;

    const uchar *b = reinterpret_cast<const uchar *>(data.constData());
    QByteArray stream;
    int pos = 0;
    for (int page = 0; page < 8 && pos + 27 <= data.size(); ++page) {
        if (std::memcmp(b + pos, "OggS", 4) != 0)
            break;
        const int segCount = b[pos + 26];
        if (pos + 27 + segCount > data.size())
            break;
        int payloadLen = 0;
        for (int s = 0; s < segCount; ++s)
            payloadLen += b[pos + 27 + s];
        const int bodyPos = pos + 27 + segCount;
        if (bodyPos + payloadLen > data.size())
            break;
        const int take = qMin(payloadLen, 65536 - stream.size());
        if (take > 0)
            stream.append(data.constData() + bodyPos, take);
        pos = bodyPos + payloadLen;
        if (stream.size() >= 65536)
            break;
    }

    int off = stream.indexOf(QByteArray("\x03vorbis", 7));
    int hdrLen = 7;
    if (off < 0) {
        off = stream.indexOf("OpusTags");
        hdrLen = 8;
    }
    if (off < 0)
        return false;

    int p = off + hdrLen;
    const uchar *sb = reinterpret_cast<const uchar *>(stream.constData());
    const int sn = stream.size();
    if (p + 4 > sn)
        return false;
    const uint32_t vendorLen = parallelShelfReadU32LE(sb + p);
    p += 4;
    if (vendorLen > uint32_t(sn - p))
        return false;
    p += int(vendorLen);
    if (p + 4 > sn)
        return false;
    const uint32_t count = qMin<uint32_t>(parallelShelfReadU32LE(sb + p), 256u);
    p += 4;

    for (uint32_t i = 0; i < count && p + 4 <= sn; ++i) {
        const uint32_t clen = parallelShelfReadU32LE(sb + p);
        p += 4;
        if (clen > uint32_t(sn - p))
            break;
        const QString entry = QString::fromUtf8(stream.constData() + p, int(clen));
        p += int(clen);
        const int eq = entry.indexOf(QLatin1Char('='));
        if (eq <= 0)
            continue;
        const QString key = entry.left(eq).trimmed().toLower();
        const QString val = entry.mid(eq + 1);
        if (key == QLatin1String("title") && titleOut && titleOut->isEmpty())
            *titleOut = val;
        else if (key == QLatin1String("artist") && authorOut && authorOut->isEmpty())
            *authorOut = val;
    }
    return true;
}

inline bool parallelShelfExtractOggMeta(const QString &resolvedPath,
                                        QString *titleOut,
                                        QString *authorOut)
{
    QFile f(resolvedPath);
    if (!f.open(QIODevice::ReadOnly))
        return false;
    const QByteArray head = f.read(kParallelShelfMetaMaxOggBytes);
    f.close();
    return parallelShelfParseOggBytes(head, titleOut, authorOut);
}

// ---- Entry point ----------------------------------------------------------

inline bool parallelShelfFileMeta(const QString &rawPath,
                                  ParallelShelfFileMeta *out,
                                  QString *errorOut = nullptr)
{
    if (!out)
        return false;
    *out = ParallelShelfFileMeta();

    QString stripped = rawPath.trimmed();
    while (stripped.size() > 1 && stripped.endsWith(QLatin1Char('/')))
        stripped.chop(1);

    const bool epubFolder = !parallelShelfAllowDiskRead(stripped)
        && parallelShelfAllowEpubFolderRead(stripped);
    if (!epubFolder && !parallelShelfAllowDiskRead(stripped)) {
        if (errorOut) *errorOut = QStringLiteral("File not found.");
        return false;
    }

    const QString resolved = parallelShelfResolvePath(stripped);
    if (resolved.isEmpty() || resolved.at(0) != QLatin1Char('/')) {
        if (errorOut) *errorOut = QStringLiteral("File not found.");
        return false;
    }

    const QString fileName = QFileInfo(resolved).fileName();
    QString rawTitle;
    QString rawAuthor;
    QString formatSource;

    if (epubFolder) {
        parallelShelfExtractEpubFolderMeta(resolved, &rawTitle, &rawAuthor);
        formatSource = QStringLiteral("epub");
    } else {
        const int dot = fileName.lastIndexOf(QLatin1Char('.'));
        const QString ext = (dot > 0) ? fileName.mid(dot + 1).toLower() : QString();
        if (ext == QLatin1String("epub")) {
            parallelShelfExtractEpubFileMeta(resolved, &rawTitle, &rawAuthor);
            formatSource = QStringLiteral("epub");
        } else if (ext == QLatin1String("pdf")) {
            const QString infoOut = parallelShelfRunPdfinfo(resolved);
            if (!infoOut.isEmpty())
                parallelShelfParsePdfinfoOutput(infoOut, &rawTitle, &rawAuthor);
            formatSource = QStringLiteral("pdf");
        } else if (ext == QLatin1String("mp3")) {
            parallelShelfExtractMp3Meta(resolved, &rawTitle, &rawAuthor);
            formatSource = QStringLiteral("audio");
        } else if (ext == QLatin1String("m4a")) {
            parallelShelfExtractM4aMeta(resolved, &rawTitle, &rawAuthor);
            formatSource = QStringLiteral("audio");
        } else if (ext == QLatin1String("ogg")) {
            parallelShelfExtractOggMeta(resolved, &rawTitle, &rawAuthor);
            formatSource = QStringLiteral("audio");
        }
    }

    const QString cleanTitle = parallelShelfCleanMetaField(rawTitle, kParallelShelfMetaTitleMax);
    const QString cleanAuthor = parallelShelfCleanMetaField(rawAuthor, kParallelShelfMetaAuthorMax);

    if (!cleanTitle.isEmpty()) {
        out->title = cleanTitle;
        out->author = cleanAuthor;
        out->source = formatSource.isEmpty() ? QStringLiteral("filename") : formatSource;
        return true;
    }

    // No usable title metadata: fall back to filename (author stays empty).
    out->title = parallelShelfFilenameTitle(fileName);
    out->author = QString();
    out->source = QStringLiteral("filename");
    return true;
}

inline QJsonObject parallelShelfFileMetaJson(const QString &rawPath, QString *errorOut = nullptr)
{
    ParallelShelfFileMeta meta;
    if (!parallelShelfFileMeta(rawPath, &meta, errorOut))
        return QJsonObject();
    QJsonObject obj;
    obj.insert(QStringLiteral("title"), meta.title);
    obj.insert(QStringLiteral("author"), meta.author);
    obj.insert(QStringLiteral("source"), meta.source);
    return obj;
}

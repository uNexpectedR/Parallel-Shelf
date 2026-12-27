#pragma once

#include "epub.h"

#include <QByteArray>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>
#include <QString>
#include <QStringList>

#include <opus/opus.h>

#include <algorithm>
#include <cstring>

// Bagira's recorded lines. The English ones come with this core (parallelShelfEnglishVoice). The Serbian ones are an extra: one file,
// which this core comes without and which the reader may add. Only the very file named here is taken, by its size and its fingerprint, and it is kept in this core's own data folder. It is a ZIP,
// nothing in it packed again: sr/<name>.wav, each IMA ADPCM (format 17: four bits a sample, one channel). Both are read
// here, so that nothing else is needed for them on any system.
struct ParallelShelfVoiceFile { const char *language, *name, *sha256; qint64 size; const char *ending = ".wav"; };
inline const ParallelShelfVoiceFile &parallelShelfVoiceFile()
{
    static const ParallelShelfVoiceFile f = { "sr", "bagira-serbian-voice.zip", "81beb9376fdf82f4a103960e0b8732a977cae9fad9ed96cbd198df69010c20ea", 34008429 };
    return f;
}

// The samples of such a file, sixteen bit, low byte first. Empty where it is not one.
inline QByteArray parallelShelfImaPcm(const QByteArray &wav, int *rate)
{
    static const int steps[89] = {
        7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118,
        130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963, 1060,
        1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132,
        7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767 };
    static const int moves[8] = { -1, -1, -1, -1, 2, 4, 6, 8 };
    const auto *b = reinterpret_cast<const unsigned char *>(wav.constData());
    const qint64 size = wav.size();
    auto u16 = [b](qint64 k) { return int(b[k]) | int(b[k + 1]) << 8; };
    auto u32 = [b](qint64 k) { return qint64(b[k]) | qint64(b[k + 1]) << 8 | qint64(b[k + 2]) << 16 | qint64(b[k + 3]) << 24; };
    if (size < 12 || std::memcmp(b, "RIFF", 4) != 0 || std::memcmp(b + 8, "WAVE", 4) != 0)
        return QByteArray();
    int hz = 0, block = 0;
    qint64 count = -1, from = 0, bytes = 0;
    for (qint64 at = 12; at + 8 <= size;) {
        const qint64 n = std::min(u32(at + 4), size - at - 8);
        if (!std::memcmp(b + at, "fmt ", 4) && n >= 16) {
            if (u16(at + 8) != 17 || u16(at + 10) != 1 || u16(at + 22) != 4)
                return QByteArray();
            hz = int(u32(at + 12));
            block = u16(at + 20);
        } else if (!std::memcmp(b + at, "fact", 4) && n >= 4) {
            count = u32(at + 8);
        } else if (!std::memcmp(b + at, "data", 4)) {
            from = at + 8;
            bytes = n;
        }
        at += 8 + n + (n & 1);
    }
    if (hz < 8000 || hz > 48000 || block < 8 || !from)
        return QByteArray();
    const qint64 most = bytes * 2;                                       // (no file says it is longer than what it carries)
    if (count < 0 || count > most)
        count = most;
    QByteArray pcm;
    pcm.reserve(count * 2);
    qint64 made = 0;
    auto put = [&](int v) {
        if (made >= count) return;
        pcm.append(char(v & 0xff));
        pcm.append(char((v >> 8) & 0xff));
        ++made;
    };
    for (qint64 at = 0; at + 4 <= bytes && made < count; at += block) {
        const unsigned char *p = b + from + at;
        int value = qint16(quint16(p[0]) | quint16(p[1]) << 8), index = std::min(int(p[2]), 88);
        put(value);
        const qint64 end = std::min<qint64>(block, bytes - at);
        for (qint64 k = 4; k < end; ++k) {
            for (int half = 0; half < 2; ++half) {
                const int n = half ? p[k] >> 4 : p[k] & 15, s = steps[index];
                int d = s >> 3;
                if (n & 1) d += s >> 2;
                if (n & 2) d += s >> 1;
                if (n & 4) d += s;
                value = std::max(-32768, std::min(32767, n & 8 ? value - d : value + d));
                index = std::max(0, std::min(88, index + moves[n & 7]));
                put(value);
            }
        }
    }
    *rate = hz;
    return pcm;
}

// The English lines, in the folder "voice" next to this core: en/<name>.opus, stored in a ZIP as well. Not Ogg files: "PSO1", the
// samples to leave out at the start (two bytes), the samples of the line (four), then each packet behind its length (two).
inline const ParallelShelfVoiceFile &parallelShelfEnglishVoice()
{
    static const ParallelShelfVoiceFile f = { "en", "bagira-english-voice.zip", "80c662543d6bc226e0863ff78f116e889cea99ec97ce359c676af1d91169f61c", 5778228, ".opus" };
    return f;
}
inline QByteArray parallelShelfOpusPcm(const QByteArray &line, int *rate)
{
    constexpr int hz = 24000, most = hz / 25 * 3;                        // (a packet holds 120 ms at most)
    const auto *b = reinterpret_cast<const unsigned char *>(line.constData());
    const qint64 size = line.size();
    auto u16 = [b](qint64 k) { return int(b[k]) | int(b[k + 1]) << 8; };
    if (size < 10 || std::memcmp(b, "PSO1", 4) != 0)
        return QByteArray();
    const qint64 skip = u16(4), count = qint64(u16(6)) | qint64(u16(8)) << 16;
    if (count < 1 || count > hz * 60)
        return QByteArray();
    int err = 0;
    OpusDecoder *d = opus_decoder_create(hz, 1, &err);
    if (!d)
        return QByteArray();
    QByteArray pcm;
    pcm.reserve((skip + count + most) * 2);
    opus_int16 some[most];
    for (qint64 at = 10; at + 2 <= size && pcm.size() < (skip + count) * 2;) {
        const int n = u16(at);
        const int got = n > 0 && at + 2 + n <= size ? opus_decode(d, b + at + 2, n, some, most, 0) : -1;
        if (got < 0) { pcm.clear(); break; }
        for (int i = 0; i < got; ++i) { pcm.append(char(some[i] & 0xff)); pcm.append(char((some[i] >> 8) & 0xff)); }
        at += 2 + n;
    }
    opus_decoder_destroy(d);
    if (pcm.size() < (skip + count) * 2)
        return QByteArray();
    *rate = hz;
    return pcm.mid(skip * 2, count * 2);
}

// Whether this file is that voice, byte for byte.
inline bool parallelShelfIsVoice(const QString &path, const ParallelShelfVoiceFile &is = parallelShelfVoiceFile())
{
    const QFileInfo info(path);
    QFile f(path);
    if (!info.isFile() || info.size() != is.size || !f.open(QIODevice::ReadOnly))
        return false;
    QCryptographicHash hash(QCryptographicHash::Sha256);
    return hash.addData(&f) && hash.result().toHex() == is.sha256;
}

// Takes the voice from the first of these places that has it into `folder`. A file that is not it is left alone.
inline bool parallelShelfAddVoice(const QStringList &places, const QString &folder, QString *why, const ParallelShelfVoiceFile &is = parallelShelfVoiceFile())
{
    if (folder.isEmpty() || !QDir().mkpath(folder)) { *why = QStringLiteral("There is nowhere to keep the voice."); return false; }
    const QString to = QDir(folder).filePath(QLatin1String(is.name)), part = to + QStringLiteral(".part");
    for (const QString &from : places) {
        if (!parallelShelfIsVoice(from, is))
            continue;
        QFile::remove(part);
        if (!QFile::copy(from, part) || !parallelShelfIsVoice(part, is)) { QFile::remove(part); *why = QStringLiteral("The voice could not be written."); return false; }
        QFile::remove(to);
        if (!QFile::rename(part, to)) { QFile::remove(part); *why = QStringLiteral("The voice could not be written."); return false; }
        return true;
    }
    *why = QStringLiteral("The voice was not found.");
    return false;
}

// What to say: "sr/T08", or several names with a space between ("sr/T14b T16"), one after the other with a breath between them.
inline QByteArray parallelShelfRecordedLine(const QString &what, const QString &folder, int *rate, QString *why, const ParallelShelfVoiceFile &is = parallelShelfVoiceFile())
{
    static const QRegularExpression form(QStringLiteral("^([a-z]{2})/([A-Za-z0-9-]{1,24}(?: [A-Za-z0-9-]{1,24}){0,3})$"));
    const QRegularExpressionMatch m = form.match(what);
    if (!m.hasMatch() || m.captured(1) != QLatin1String(is.language)) { *why = QStringLiteral("There is no such line."); return QByteArray(); }
    QFile f(QDir(folder).filePath(QLatin1String(is.name)));
    if (folder.isEmpty() || !f.open(QIODevice::ReadOnly) || f.size() != is.size) { *why = QStringLiteral("Her voice is not on this machine."); return QByteArray(); }
    uchar *map = f.map(0, f.size());                                     // (only the line that is said is read from the disk)
    if (!map) { *why = QStringLiteral("The line could not be read."); return QByteArray(); }
    ParallelShelfZipArchive zip;
    QByteArray all;
    int hz = 0;
    if (parallelShelfZipOpen(QByteArray::fromRawData(reinterpret_cast<const char *>(map), f.size()), &zip)) {
        for (const QString &name : m.captured(2).split(QLatin1Char(' '))) {
            QByteArray wav;
            int r = 0;
            if (!parallelShelfZipReadEntry(&zip, m.captured(1) + QLatin1Char('/') + name + QLatin1String(is.ending), &wav)) { *why = QStringLiteral("There is no such line."); return QByteArray(); }
            const QByteArray pcm = wav.startsWith("PSO1") ? parallelShelfOpusPcm(wav, &r) : parallelShelfImaPcm(wav, &r);
            if (pcm.isEmpty() || (hz && r != hz)) { *why = QStringLiteral("The line could not be read."); return QByteArray(); }
            if (hz)
                all.append(QByteArray(int(0.34 * r) * 2, '\0'));
            hz = r;
            all.append(pcm);
        }
    } else {
        *why = QStringLiteral("The line could not be read.");
    }
    *rate = hz;
    return all;
}

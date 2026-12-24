#pragma once

#include "logos_module_context.h"
#include <cstdint>
#include <string>

class ParallelShelfCoreImpl : public LogosModuleContext {
public:
    std::string snapshot();
    std::string fileSize(const std::string& path);
    std::string readPiece(const std::string& path, int64_t offset, int64_t size);
    std::string writePiece(const std::string& path, int64_t offset, const std::string& piece);
    std::string mkdir(const std::string& path);
    std::string fetchDest(const std::string& id, const std::string& ext);
    std::string downloadDest(const std::string& filename);
    std::string holdFile(const std::string& cid);
    std::string writeHold(const std::string& cid, const std::string& path);
    std::string readHold(const std::string& cid);
    std::string holdRead(const std::string& path, int64_t offset, int64_t size, const std::string& key);
    std::string keepHold(const std::string& key, const std::string& cid);
    std::string discardPending(const std::string& key);
    std::string takeHeldNotes();
    std::string newSeed();
    std::string stageShare(const std::string& path);
    std::string stageAs(const std::string& path, const std::string& name);
    // Delete a download staged by the core (Add from LEZ / free books) that was not shared.
    std::string discardStaged(const std::string& path);
    std::string stageDest(const std::string& filename);
    std::string writeBase64Piece(const std::string& path, int64_t offset, const std::string& b64Piece);
    std::string sha256File(const std::string& path);
    std::string commitVerifiedFile(const std::string& src, const std::string& dest,
                                   const std::string& expectedSha256);
    std::string rememberSource(const std::string& cid, const std::string& path);
    std::string readSource(const std::string& cid);
    std::string copyFile(const std::string& src, const std::string& dest);
    std::string renderPage(const std::string& cid, int64_t page, int64_t width,
                           const std::string& dest);
    std::string renderPageDataUrl(const std::string& cid, int64_t page, int64_t width);
    // A book's cover at card size ({dataUrl, saved, kind, width}); with a
    // dest inside this app's folder, also saved there by this core.
    std::string drawCover(const std::string& cid, int64_t width, const std::string& dest);
    // A cover picture saved in this app's folder, whole, as a data URL.
    std::string pictureDataUrl(const std::string& path);
    std::string pdfPageCount(const std::string& cid, const std::string& path);
    std::string epubInfo(const std::string& cid);
    std::string epubChapter(const std::string& cid, int64_t index);
    std::string epubChapters(const std::string& cid, int64_t first, int64_t maxCount);
    std::string pdfText(const std::string& cid);
    std::string fileMeta(const std::string& path);
    std::string forgetHold(const std::string& cid);
    std::string setLegacyViewWrite(bool enabled);
    // Queue an LNS name (lns://<name>) or CID with a plain-text title in Parallel Shelf's inbox (FIFO, max 20).
    std::string queueIncoming(const std::string& source, const std::string& title);
    // Pop and return the oldest pending inbox item ({source, title, queued_at}), or {empty: true}.
    std::string takeIncoming();
    // Fetch and verify a lez-chunk file from LEZ into core's own staging folder.
    std::string fetchLezToDir(const std::string& cid,
                              const std::string& expectedSha256,
                              int64_t maxBytes);
    // Free public-domain books (Project Gutenberg) and open-access papers (OpenAlex).
    std::string freeCatalogStatus();
    std::string freeCatalogUpdate(const std::string& force);
    std::string freeCatalogSearch(const std::string& query, const std::string& limit);
    std::string fetchGutenbergToDir(const std::string& id);
    std::string openAccessByDoi(const std::string& doi);
    std::string fetchPdfUrlToDir(const std::string& url, const std::string& title);
    // Free public-domain scanned books from the Internet Archive (archive.org).
    std::string iaSearch(const std::string& query, const std::string& limit);
    std::string iaFiles(const std::string& identifier);
    std::string fetchArchiveToDir(const std::string& identifier, const std::string& format);
    std::string iaCover(const std::string& identifier);

protected:
    void onContextReady() override;
};

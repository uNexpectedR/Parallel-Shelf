#pragma once

#include "logos_module_context.h"
#include <cstdint>
#include <string>

class ParallelShelfCoreImpl : public LogosModuleContext {
public:
    std::string snapshot();
    // This machine's blockchain node: where its settings file is ({config, deployment}), and its log's last lines.
    std::string nodeFiles();
    std::string nodeLog(int64_t lines);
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
    // Deletes a book the core fetched into its own folder.
    std::string discardFetched(const std::string& path);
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
    std::string openAccessSearch(const std::string& words, const std::string& limit);
    std::string fetchPdfUrlToDir(const std::string& url, const std::string& title);
    // One page of Parallel Wiki (parallelwiki.org) as plain blocks, by its path; a search is the path "/search?q=...".
    std::string wikiRead(const std::string& path);
    // Puts the mouse pointer at a point of the screen: the room keeps it inside while you look around.
    std::string movePointer(int64_t x, int64_t y);
    // Sound for the room (core/src/sound.h): one of its own two sounds ("chime", "purr"), or a few
    // sentences said aloud. Both start the system's player and return at once.
    std::string playSound(const std::string& name);
    // The 3D view (room_window.h). what: "open" (data: the books as a JSON list), "tell" (what has changed), "news", "front"
    // (Basecamp comes forward), "close"; "here": { here, can (it can be downloaded for this machine), got, size }.
    std::string roomWindow(const std::string& what, const std::string& data);
    std::string speak(const std::string& text);
    // A recorded line of the cat's (recorded_voice.h), "en/T08" or "sr/T14b T16", in the place of whatever is being said.
    // The English ones come with this core.
    std::string sayRecorded(const std::string& what);
    // The voice the Serbian lines are in, an extra the reader may add. what: "here" (is it on this machine?), "add" (take it from the
    // Downloads folder, if it is there). The answer: { here, name, size, got (bytes, while it is being downloaded) }.
    std::string voiceFile(const std::string& what);
    // Whether the voice speak() or sayRecorded() started is still talking (true/false), told at once.
    std::string speaking();
    // Free public-domain scanned books from the Internet Archive (archive.org).
    std::string iaSearch(const std::string& query, const std::string& limit);
    std::string iaFiles(const std::string& identifier);
    std::string fetchArchiveToDir(const std::string& identifier, const std::string& format);
    std::string iaCover(const std::string& identifier);
    // Runs one of the calls above that wait for the web beside the core, or "fetchExtra" ("voice" or "room", extras.h): {answer: its whole reply} once it
    // is there, {} until then (ask again with the same ticket). args: a JSON list. The method "cancel"
    // stops the one with this ticket and deletes what it brought.
    std::string fromWeb(const std::string& ticket, const std::string& method, const std::string& args);

protected:
    void onContextReady() override;
};

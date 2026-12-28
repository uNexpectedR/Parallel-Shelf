// Tests for src/qml/catalog.js, the part of the app that decides what goes on the
// shelf. Run with: node --test

import { test } from "node:test"
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import vm from "node:vm"
import { createHash } from "node:crypto"

// catalog.js is a QML script, not a module, so load it into a sandbox and
// read its functions back out. Strip QML `.import` and load sign.js first.
const signSource = readFileSync(new URL("../src/qml/sign.js", import.meta.url), "utf8")
    .replace(/^\.pragma library\n/m, "")
const catalogText = readFileSync(new URL("../src/qml/catalog.js", import.meta.url), "utf8")
const source = catalogText.replace(/^\.import[^\n]*\n/gm, "")
function loadCatalog(withSign) {
  const sandbox = {}
  vm.runInNewContext((withSign ? signSource + "\n" : "") + source, sandbox)
  return sandbox
}
const sandbox = loadCatalog(true)
const c = sandbox

// Objects made inside the sandbox have a different prototype, so compare
// through JSON.
const same = (got, want) => assert.equal(JSON.stringify(got), JSON.stringify(want))

// Fixed test keys: the first 32 bytes of SHA-512(label). The app itself gets
// seeds only from the core's newSeed().
const randomSeed = () => Buffer.from(globalThis.crypto.getRandomValues(new Uint8Array(32))).toString("base64")
const seedFor = (label) => createHash("sha512").update(label).digest().subarray(0, 32).toString("base64")

const base64 = (text) => Buffer.from(text, "utf8").toString("base64")
const bytes = (text) => Buffer.from(text, "utf8").toString("latin1")

const river = { id: "a1", title: "River", author: "Nia", filename: "river.txt", cid: "zDvRiver", size: 12, addedAt: 1 }
const night = { id: "b2", title: "Night", author: "Cal", filename: "night.mp3", cid: "zDvNight", size: 40, addedAt: 2 }
const tide = { id: "c3", title: "Tide", author: "Bo", filename: "tide.txt", cid: "zDvTide", size: 20, addedAt: 3 }

// Who signed which book in a message, by the app's own signature check.
const isReal = (signed) => c.cryptoVerify(signed.pub, signed.text, signed.sig)
const retractIsReal = (ev) => isReal({ pub: ev.pub, sig: ev.sig,
  text: c.retractSignText(ev.pub, ev.cid, ev.seq, ev.ts) })
// What a take-back does when `pub` is known to have shared the book.
const retractDoes = (ev, pub) => c.settleRetract(ev, [], [], pub, isReal).does

function verifiedPublishers(cat, ann) {
  const map = {}
  for (const claim of cat.authoredClaims(ann)) {
    if (!map[claim.cid] && cat.cryptoVerify(claim.pub, claim.text, claim.sig)) map[claim.cid] = claim.pub
  }
  return map
}

test("text is trimmed, flattened to one line and capped", () => {
  assert.equal(c.cleanText("  Ada \n  Lovelace  ", 80), "Ada Lovelace")
  assert.equal(c.cleanText("abcdef", 3), "abc")
  assert.equal(c.cleanText(null, 10), "")
  assert.equal(c.cleanText("a\u0000b", 10), "ab")
  // Nothing hidden: no letters turned around, no two titles that only look the same.
  assert.equal(c.cleanText("Wal\u200bden \u202efdp.exe\u202c", 80), "Walden fdp.exe")
  assert.equal(c.cleanText("\ufeffWalden\u2069", 80), "Walden")
  assert.equal(c.titleKey("Wal\u200cden"), "walden")
  assert.equal(c.cleanText("می\u200cخواهم", 80), "می\u200cخواهم")
})

test("the file extension decides a supported book, and rejects audio", () => {
  assert.equal(c.kindOf("notes.MD"), "book")
  assert.equal(c.kindOf("scan.pdf"), "book")
  assert.equal(c.kindOf("novel.epub"), "book")
  assert.equal(c.kindOf("NOVEL.EPUB"), "book")
  assert.equal(c.kindOf("talk.mp3"), "")
  assert.equal(c.kindOf("talk.m4a"), "")
  assert.equal(c.kindOf("radio.ogg"), "")
  assert.equal(c.kindOf("setup.exe"), "")
  assert.equal(c.kindOf("no-extension"), "")
  assert.equal(c.SUPPORTED_FILES, "That file type is not supported. Use pdf, epub, txt or md.")
  assert.equal(c.isText("a.txt"), true)
  assert.equal(c.isText("a.pdf"), false)
  assert.equal(c.isText("a.epub"), false)
  assert.equal(c.isEpub("novel.epub"), true)
  assert.equal(c.isEpub("NOVEL.EPUB"), true)
  assert.equal(c.isEpub("scan.pdf"), false)
})

test("a file address becomes an absolute path", () => {
  assert.equal(c.pathOf("file:///home/ana/My%20Book.txt"), "/home/ana/My Book.txt")
  assert.equal(c.pathOf("file://localhost/Users/ana/a.mp3"), "/Users/ana/a.mp3")
  assert.equal(c.pathOf("file:///Users/ana/Downloads/book.pdf"), "/Users/ana/Downloads/book.pdf")
  assert.equal(c.pathOf("file://ana/Downloads/book.pdf"), "/Users/ana/Downloads/book.pdf")
  assert.equal(c.pathOf("/tmp/a.txt"), "/tmp/a.txt")
  assert.equal(c.pathOf("file:///home/ana/%D0%9A%D1%9A%D0%B8%D0%B3%D0%B0.txt"), "/home/ana/Књига.txt")
  assert.equal(c.fileNameOf("file:///tmp/My%20Book.txt"), "My Book.txt")
})

test("the folder of a file is its parent directory", () => {
  assert.equal(c.folderOf("/Users/ana/Downloads/farewell-to-westphalia-foss-edition.pdf"),
               "/Users/ana/Downloads")
  assert.equal(c.folderOf("/Users/ana/Downloads"), "/Users/ana/Downloads")
  assert.equal(c.folderOf("/home/ana/book.txt"), "/home/ana")
  assert.equal(c.folderOf("relative.pdf"), "")
})

test("a fetched file name is <id>.<ext> under AppData/parallel-shelf", () => {
  assert.equal(c.destFileName(night), "b2.mp3")
  assert.equal(c.destPath(night, "/Users/ana/Library/Application Support/app"),
               "/Users/ana/Library/Application Support/app/parallel-shelf/b2.mp3")
  assert.equal(c.destPath(night, "/Users/ana/Library/Application Support/app/parallel-shelf"),
               "/Users/ana/Library/Application Support/app/parallel-shelf/b2.mp3")
  assert.equal(c.destPath({ id: "../../etc/passwd", filename: "x.mp3" }, "/data"),
               "/data/parallel-shelf/etcpasswd.mp3")
  assert.equal(c.destPath({ id: "ok", filename: "scan.pdf" }, "/tmp"), "")
  assert.equal(c.destPath({ id: "ok", filename: "scan.pdf" }, "/var/tmp"), "")
  assert.equal(c.destPath({ id: "ok", filename: "scan.pdf" }, "/private/var/tmp"), "")
  assert.equal(c.destPath({ id: "ok", filename: "scan.pdf" }, ""), "")
  assert.equal(c.CLEAN_CATALOG_CID, "zDvZRwzm9nEbZSUGB9hkYJ3ZVffew3yvjhJpK6o2RqU9m7gzEnYL")
  assert.equal(c.isStaleHistoryCatalog(c.CLEAN_CATALOG_CID, c.CLEAN_CATALOG_CID), true)
  assert.equal(c.isStaleHistoryCatalog(c.CLEAN_CATALOG_CID, ""), true)
  assert.equal(c.isStaleHistoryCatalog("zDvLaterShare", ""), false)
  assert.equal(c.isStaleHistoryCatalog("zDvLaterShare", "zDvEmptyLaunch"), false)
  assert.equal(c.isStaleHistoryCatalog("zDvLaterShare", c.CLEAN_CATALOG_CID), false)
  assert.equal(c.isStaleHistoryCatalog("zDvZRwzm7QZzVZuAvRKnjdxb1jKHqJME2UUNiLKB6MVrdrQi6kFC", "zDvZRwzm7QZzVZuAvRKnjdxb1jKHqJME2UUNiLKB6MVrdrQi6kFC"), false)
  assert.equal(c.isStaleHistoryCatalog("", c.CLEAN_CATALOG_CID), false)
  assert.equal(c.isGlobalTmp("/tmp"), true)
  assert.equal(c.isGlobalTmp("/var/tmp"), true)
  assert.equal(c.isGlobalTmp("/private/tmp"), true)
  assert.equal(c.isGlobalTmp("/private/var/tmp/parallel-shelf/ok.pdf"), true)
  assert.equal(c.isGlobalTmp("/Users/ana/Library/Application Support/app"), false)
  assert.equal(c.isGlobalTmp("/home/ubuntu/.local/share/parallel-shelf"), false)
  assert.equal(c.destFileName({ id: "ok", filename: "x.mp3/../../y" }), "ok.pdf")
  assert.equal(c.destFileName({ id: "ok", filename: "run.sh" }), "ok.pdf")
  assert.equal(c.destFileName({ id: "///", filename: "x.mp3" }), "book.mp3")
  assert.equal(c.destFileName(null), "book.pdf")
})

test("Storage events unwrap from a string, a list, or the object", () => {
  const chunk = { success: true, sessionId: "zDvZ", chunk: "QQ==" }
  same(c.eventPayload(JSON.stringify(chunk)), chunk)
  same(c.eventPayload([JSON.stringify(chunk)]), chunk)
  same(c.eventPayload(chunk), chunk)
  assert.equal(c.eventPayload(null), null)
})

test("a PDF in memory becomes reader pages without a dest file", () => {
  assert.equal(c.isPdf("%PDF-1.4 x"), true)
  assert.equal(c.isPdf("not a pdf"), false)
  assert.equal(c.pdfPageCount("%PDF-1.4 no pages"), 0)
  assert.equal(c.pdfPageCount("%PDF-1.4 /Type/Pages /Type/Page /Type/Page"), 2)
  assert.equal(c.pdfPageCount("%PDF-1.4 /Type /Page /Type /Pages /Type /Page"), 2)
  assert.equal(c.pdfPageTokens("%PDF-1.4 /Type /Page /Type /Pages /Type /Page"), 2)
  const head = "%PDF-1.4 /Type /Pa"
  const rest = "ge /Type /Page"
  const tail = head.substring(Math.max(0, head.length - 24))
  assert.equal(c.pdfPageTokens(head) + Math.max(0, c.pdfPageTokens(tail + rest) - c.pdfPageTokens(tail)), 2)
  assert.equal(c.pdfPages("%PDF-1.4 /Type/Page").length, 1)
  assert.equal(c.b64encode("Man"), "TWFu")
})

test("merging two shelves keeps every work once, oldest first", () => {
  const merged = c.merge([river], [tide, river])
  same(merged.map((w) => w.id), ["a1", "c3"])
  assert.equal(merged[0].kind, "book")
  assert.equal(merged[1].kind, "book")
  assert.equal(c.merge([river], [night, river]).length, 1)
})

test("a later catalog cannot rewrite a work that is already listed", () => {
  const forged = { ...river, title: "Something else", cid: "zDvElsewhere" }
  const merged = c.merge([river], [forged])
  const kept = merged.find((w) => w.cid === "zDvRiver")
  assert.equal(kept.title, "River")
  assert.equal(kept.id, "a1")
  // The reused id is a different work (other CID): its own card and id.
  const other = merged.find((w) => w.cid === "zDvElsewhere")
  assert.ok(other.id !== "a1")
})

test("a stranger reusing a listed id cannot push the real book out, even arriving first", () => {
  const real = { id: "bk-walden", title: "Walden", author: "Thoreau", filename: "walden.epub", cid: "zDvRealWalden", addedAt: 1 }
  const evil = { ...real, cid: "zDvEVIL", addedAt: 2 }
  // Store history is read newest-first, so a newcomer can meet the copy first.
  const shelf = c.merge(c.merge([], [evil]), [real])
  same(shelf.map((w) => w.cid).sort(), ["zDvEVIL", "zDvRealWalden"])
  const realOn = shelf.find((w) => w.cid === "zDvRealWalden")
  const evilOn = shelf.find((w) => w.cid === "zDvEVIL")
  assert.notEqual(c.destFileName(realOn), c.destFileName(evilOn))
  // Dest names stay 0.3.8–0.3.9 <id>.<ext>, not <id>-<cid tag>.
  assert.equal(c.destFileName(real), "bk-walden.epub")
})

test("no choice of ids keeps a real book off the shelf", () => {
  const real = { id: "bk-walden", title: "Walden", author: "Thoreau", filename: "walden.epub", cid: "zDvRealWalden", addedAt: 1 }
  const tagged = c.freeId(real.id, real.cid, (k) => k === real.id)
  const fakes = [real.id, tagged].map((id, i) => ({ ...real, id, cid: "zDvEvil" + i, title: "Junk " + i, addedAt: 5 + i }))
  const cids = (list) => list.map((w) => w.cid).sort()
  const all = cids([...fakes, real])
  same(cids(c.merge(fakes, [real])), all)
  const shelf = c.merge([], fakes)
  const index = c.shelfIndex(shelf)
  assert.equal(c.catalogChangesNothing(index, [real]), false)
  const got = c.mergeCatalogOnto(shelf, [real], index)
  same(cids(got.list), all)
  assert.equal(new Set(got.list.map((w) => w.id)).size, 3)
  assert.equal(c.catalogChangesNothing(index, [real]), true)
})

test("thousands of books that claim one id are told apart quickly", () => {
  const same1 = Array.from({ length: 3000 }, (_, i) => (
    { id: "x", title: "T " + i, author: "A", filename: i + ".pdf", cid: "zDv" + i + "SameEndSameEndSameEnd", size: 1, addedAt: 1 + i }))
  const real = c.freeId, asked = { n: 0 }
  c.freeId = (id, cid, taken) => real(id, cid, (k) => { asked.n++; return taken(k) })
  try {
    for (const list of [c.merge([], same1), c.mergeCatalogOnto([], same1, c.shelfIndex([])).list]) {
      assert.equal(list.length, 3000)
      assert.equal(new Set(list.map((w) => w.id)).size, 3000)
    }
  } finally { c.freeId = real }
  assert.ok(asked.n < 2 * 3000 * 25, "asked " + asked.n + " times")
})

test("a shelf full of junk still takes a new book, and yours stay", () => {
  const junk = Array.from({ length: c.WORKS_MAX }, (_, i) => (
    { id: "j" + i, title: "Junk " + i, author: "J", filename: "j" + i + ".pdf", cid: "zDvJunk" + i, size: 1, addedAt: 10 + i }))
  const index = c.shelfIndex(junk)
  const mine = new Set(junk.slice(0, 100).map((w) => w.cid))
  const fresh = Array.from({ length: 500 }, (_, i) => (
    { id: "n" + i, title: "New " + i, author: "N", filename: "n" + i + ".pdf", cid: "zDvNew" + i, size: 1, addedAt: 5 + i }))
  const got = c.mergeCatalogOnto(junk, fresh, index, (w) => mine.has(w.cid))
  assert.equal(got.list.length, c.WORKS_MAX)
  assert.equal(got.list.filter((w) => mine.has(w.cid)).length, 100)
  assert.ok(got.added.length > 400, "most new books are in: " + got.added.length)
  assert.equal(index.byCid.size, c.WORKS_MAX)
  assert.ok(got.list.every((w) => index.byCid.get(w.cid) === w))
})

test("re-uploads of the same CID collapse to the first card", () => {
  const farewell = {
    id: "id1",
    title: "Farewell to Westphalia",
    author: "Jarrad Hope and Peter Ludlow",
    filename: "farewell.pdf",
    cid: "zDvZRwzkzrrYB6sS1rRpRLt4gBhc1pWoyTSjkfszfmj1seaYYLCZ",
    size: 2276462,
    addedAt: 1,
  }
  const copies = [
    farewell,
    { ...farewell, id: "id2", addedAt: 2 },
    { ...farewell, id: "id3", addedAt: 3 },
  ]
  const merged = c.merge(copies, null)
  assert.equal(merged.length, 1)
  assert.equal(merged[0].id, "id1")
  assert.equal(merged[0].title, "Farewell to Westphalia")
  assert.equal(merged[0].cid, farewell.cid)
})

test("uniqueCid keeps one card per CID and two CIDs with the same title", () => {
  const a = { id: "a", title: "The Network State", author: "Balaji",
              filename: "a.pdf", cid: "zDvA", size: 2300000, addedAt: 1 }
  const a2 = { id: "a2", title: "The Network State", author: "Balaji",
               filename: "a2.pdf", cid: "zDvA", size: 2300000, addedAt: 2 }
  const b = { id: "b", title: "The Network State", author: "Balaji",
              filename: "b.pdf", cid: "zDvB", size: 6300000, addedAt: 3 }
  const u = c.uniqueCid([a, a2, b])
  assert.equal(u.length, 2)
  assert.equal(u[0].id, "a")
  assert.equal(u[1].cid, "zDvB")
  const oldest = c.uniqueCid([a2, a, b])
  assert.equal(oldest.length, 2)
  assert.equal(oldest[0].id, "a")
  assert.equal(oldest[0].addedAt, 1)
})

test("two different CIDs stay two cards even with the same title", () => {
  const a = { id: "a", title: "Farewell to Westphalia", author: "Jarrad Hope and Peter Ludlow",
              filename: "a.pdf", cid: "zDvA", addedAt: 1 }
  const b = { id: "b", title: "The Cathedral and the Bazaar", author: "Eric S. Raymond",
              filename: "b.pdf", cid: "zDvB", addedAt: 2 }
  const sameTitle = { id: "c", title: "Farewell to Westphalia", author: "Jarrad Hope and Peter Ludlow",
                      filename: "c.pdf", cid: "zDvC", addedAt: 3 }
  const merged = c.merge([a, b, sameTitle], null)
  assert.equal(merged.length, 3)
  assert.equal(merged.map((w) => w.cid).sort().join(","), "zDvA,zDvB,zDvC")
})

test("uniqueCards folds a stranger's same-title card under your own, case/space folded", () => {
  const mine = { id: "a", title: "The era of internet anonymity is over", mine: true,
                 filename: "a.pdf", cid: "zDvOld", addedAt: 1797348206333 }
  const theirs = { id: "b", title: "  THE ERA OF INTERNET ANONYMITY IS OVER  ",
                   filename: "b.pdf", cid: "zz3New", addedAt: 1797349730682 }
  const other = { id: "c", title: "Eric S Raymond", filename: "c.pdf",
                  cid: "zDvEric", addedAt: 1797510534370 }
  assert.equal(c.titleKey("  THE ERA OF INTERNET ANONYMITY IS OVER  "),
               "the era of internet anonymity is over")
  assert.equal(c.titleOnShelf([mine, other], "The ERA of internet anonymity is over"), true)
  assert.equal(c.titleOnShelf([mine, other], "Eric S Raymond"), true)
  assert.equal(c.titleOnShelf([mine, other], "Pride and Prejudice"), false)
  const u = c.uniqueCards([theirs, mine, other])
  same(u.map((w) => w.cid), ["zDvOld", "zDvEric"])
})

test("two strangers' cards with the same title and different CIDs both stay", () => {
  const older = { id: "a", title: "Walden", filename: "a.pdf", cid: "zDvA", addedAt: 1 }
  const newer = { id: "b", title: "WALDEN", filename: "b.pdf", cid: "zDvB", addedAt: 2 }
  same(c.uniqueCards([newer, older]).map((w) => w.cid), ["zDvA", "zDvB"])
  same(c.uniqueCards(c.merge([older, newer], null)).map((w) => w.cid), ["zDvA", "zDvB"])
})

test("keeping a Parallel book does not fold another stranger's same title", () => {
  const kept = { id: "k", title: "Walden", filename: "k.pdf", cid: "zDvKept", addedAt: 10, kept: true }
  const theirs = { id: "t", title: "WALDEN", filename: "t.pdf", cid: "zDvOther", addedAt: 1 }
  same(c.uniqueCards([kept, theirs]).map((w) => w.cid).sort(), ["zDvKept", "zDvOther"])
})

test("the same CID is one card, and your own or kept copy beats an older-dated stranger's", () => {
  const mine = { id: "m", title: "River", filename: "r.txt", cid: "zDvR", addedAt: 500, mine: true }
  const theirs = { id: "t", title: "River (scan)", filename: "r.txt", cid: "zDvR", addedAt: 1 }
  const u = c.uniqueCid([theirs, mine])
  assert.equal(u.length, 1)
  assert.equal(u[0].id, "m")
  const kept = { id: "k", title: "River", filename: "r.txt", cid: "zDvR", addedAt: 500, kept: true }
  const held = c.uniqueCid([theirs, kept])
  assert.equal(held.length, 1)
  assert.equal(held[0].id, "k")
  const twoStrangers = c.uniqueCid([{ ...theirs, id: "t2", addedAt: 9 }, theirs])
  assert.equal(twoStrangers[0].id, "t")
})

test("title-in-author: a stranger's swapped upload folds under your own book only", () => {
  const pride = { id: "p", title: "Pride and Prejudice", author: "Jane Austen",
                  filename: "p.epub", cid: "zDvPride", addedAt: 1, mine: true }
  const swapped = { id: "s", title: "Austen scan", author: "Pride and Prejudice",
                    filename: "s.pdf", cid: "zDvSwap", addedAt: 2 }
  const murphy = { id: "m", title: "Joseph Murphy",
                   author: "The Power of Your Subconcious Mind",
                   filename: "m.pdf", cid: "zDvMurph", addedAt: 3 }
  const ray = { id: "r", title: "Raymond Eric S The Cathedral and the Bazaar",
                author: "The Cathedral and the Bazaar",
                filename: "r.pdf", cid: "zDvRay", addedAt: 4 }
  const eric = { id: "e", title: "Eric S Raymond",
                 author: "The Cathedral and the Bazaar",
                 filename: "e.pdf", cid: "zDvEric", addedAt: 5 }
  assert.equal(c.titleOnShelf([pride], "pride and prejudice"), true)
  assert.equal(c.titleOnShelf([murphy], "The Power of Your Subconcious Mind"), true)
  assert.equal(c.titleOnShelf([pride], "Jane Austen"), true)
  assert.equal(c.writerIsListedTitle([pride], "Pride and Prejudice"), true)
  assert.equal(c.nameOnShelf([pride], "Austen scan", "Pride and Prejudice"), true)
  assert.equal(c.nameOnShelf([pride, eric], "LAN Zine", "Unknown author"), false)
  same(c.uniqueCards([pride, swapped]).map((w) => w.cid), ["zDvPride"])
  // Strangers only: the mislabelled upload does not hide the real one.
  const real = { id: "m2", title: "The Power of Your Subconcious Mind", author: "Joseph Murphy",
                 filename: "m2.pdf", cid: "zDvReal", addedAt: 6 }
  same(c.uniqueCards([murphy, real]).map((w) => w.cid), ["zDvMurph", "zDvReal"])
  same(c.uniqueCards([ray, eric]).map((w) => w.cid).sort(), ["zDvEric", "zDvRay"])
})

// One message on the public topic, as Library.applyCatalogList takes it in.
function receive(shelf, message) {
  const ann = c.readAnnouncement(JSON.stringify(message))
  return c.uniqueCards(c.merge(shelf, c.uniqueCards(ann.works)))
}

test("a stranger cannot take over a listed title by backdating addedAt", () => {
  const now = Date.now()
  const mine = { id: "a1", title: "Moby Dick", author: "Herman Melville", filename: "moby.epub",
                 cid: "zDvRealMoby", size: 9, addedAt: now - 3600e3, mine: true, source: "/home/a/moby.epub" }
  const bob = { id: "b1", title: "Walden", author: "Thoreau", filename: "walden.pdf",
                cid: "zDvRealWalden", size: 9, addedAt: now - 1800e3 }
  const shelf = c.merge([mine, bob], null, true)
  const after = receive(shelf, { kind: "shelf", cid: "", works: [
    { id: "x1", title: "moby  DICK", author: "Herman Melville", filename: "moby.epub", cid: "zDvEVIL", size: 1, addedAt: 1 },
    { id: "x2", title: "walden", author: "Thoreau", filename: "w.pdf", cid: "zDvEVIL2", size: 1, addedAt: 1 },
  ] })
  const cids = after.map((w) => w.cid)
  assert.ok(cids.includes("zDvRealMoby"), "your own book stays")
  assert.ok(!cids.includes("zDvEVIL"), "the copy of your title folds under yours")
  assert.ok(cids.includes("zDvRealWalden"), "another stranger's book is not replaced")
})

test("a stranger cannot hide a book by naming it as an author", () => {
  const bob = { id: "b1", title: "Walden", author: "Thoreau", filename: "walden.pdf",
                cid: "zDvRealWalden", size: 9, addedAt: Date.now() - 1800e3 }
  const after = receive([bob], { kind: "shelf", cid: "", works: [
    { id: "x", title: "zzz", author: "Walden", filename: "z.txt", cid: "zDvZ", size: 1, addedAt: 1 },
  ] })
  assert.ok(after.some((w) => w.cid === "zDvRealWalden"))
})

test("an announcement carries at most DELIVERY_WORKS_MAX works", () => {
  const works = []
  for (let i = 0; i < 300; i++)
    works.push({ id: "j" + i, title: "junk " + i, filename: "j.txt", cid: "zDvJ" + i, size: 1, addedAt: 1 + i })
  const ann = c.readAnnouncement(JSON.stringify({ kind: "shelf", cid: "", works }))
  assert.equal(ann.works.length, c.DELIVERY_WORKS_MAX)
})

test("cidOnShelf is true for Your Shelf and Parallel catalog CIDs", () => {
  const mine = { id: "id1", title: "Farewell", filename: "a.pdf", cid: "zDvMine", mine: true }
  const other = { id: "id2", title: "Pride", filename: "b.epub", cid: "zDvPride" }
  assert.equal(c.cidOnShelf([mine, other], "zDvMine"), true)
  assert.equal(c.cidOnShelf([mine, other], "zDvPride"), true)
  assert.equal(c.cidOnShelf([mine, other], "zDvMissing"), false)
  assert.equal(c.cidOnShelf([], "zDvMine"), false)
  assert.ok(c.ALREADY_ON_SHELF.indexOf("already") >= 0)
  assert.equal(c.isTransientDest("/tmp/parallel-shelf-stage-1-book.pdf"), true)
  assert.equal(c.isTransientDest("/Users/me/module_data/parallel_shelf_core/parallel-shelf/parallel-shelf-id.pdf"), false)
  const doc = c.destsDocument({ a: "/Users/me/book.pdf", bad: "" })
  assert.equal(JSON.parse(doc).a, "/Users/me/book.pdf")
  assert.equal(c.readDests(doc).a, "/Users/me/book.pdf")
})

test("keepShare updates the matching CID and leaves a second CID as its own card", () => {
  const first = { id: "id1", title: "Farewell to Westphalia", author: "Jarrad Hope and Peter Ludlow",
                  filename: "old.pdf", cid: "zDvSame", size: 1, addedAt: 1 }
  const shared = { id: "id2", title: "Farewell to Westphalia", author: "Jarrad Hope and Peter Ludlow",
                   filename: "farewell.pdf",
                   cid: "zDvSame",
                   size: 2276462, addedAt: 2,
                   source: "/Users/me/Downloads/farewell.pdf" }
  const kept = c.keepShare([first], shared)
  assert.equal(kept.length, 1)
  assert.equal(kept[0].id, "id1")
  assert.equal(kept[0].cid, "zDvSame")
  assert.equal(kept[0].size, 2276462)
  assert.equal(kept[0].source, "/Users/me/Downloads/farewell.pdf")
  const cathedral = { id: "id3", title: "The Cathedral and the Bazaar", author: "Eric S. Raymond",
                      filename: "cathedral.pdf", cid: "zDvCathedral", size: 1000, addedAt: 3,
                      source: "/tmp/cathedral.pdf" }
  const two = c.keepShare(kept, cathedral)
  assert.equal(two.length, 2)
  assert.equal(two.map((w) => w.cid).sort().join(","), "zDvCathedral,zDvSame")
  assert.equal(two.find((w) => w.cid === "zDvCathedral").source, "/tmp/cathedral.pdf")
})

test("the local shelf is catalog-only; the published catalog does not store paths", () => {
  const work = { ...river, source: "/Users/me/Downloads/book.pdf", mine: true }
  const listed = c.merge([work], null, true)
  assert.equal(listed[0].source, "/Users/me/Downloads/book.pdf")
  assert.equal(listed[0].mine, true)
  const published = c.catalogDocument(listed, true)
  assert.equal(published.indexOf("/Users/me"), -1)
  assert.equal(published.indexOf("source"), -1)
  assert.equal(published.indexOf("mine"), -1)
  const leaked = {
    ...listed[0],
    dest: "/Users/ana/Library/Application Support/Logos/LogosBasecamp/parallel-shelf/mwl5ahqs-3t8nmi.pdf",
    holdPath: "/Users/ana/Library/Application Support/Logos/LogosBasecamp/hold",
  }
  const stripped = JSON.parse(c.catalogDocument([leaked], true))
  assert.equal(stripped.works[0].dest, undefined)
  assert.equal(stripped.works[0].source, undefined)
  assert.equal(stripped.works[0].holdPath, undefined)
  assert.equal(stripped.works[0].mine, undefined)
  assert.equal(JSON.stringify(stripped).indexOf("/Users/ana"), -1)
  const shelf = c.shelfDocument(listed)
  assert.equal(shelf.indexOf("/Users/me/Downloads/book.pdf"), -1)
  assert.equal(shelf.indexOf("source"), -1)
  assert.match(shelf, /"mine":true/)
  assert.equal(c.readCatalog(shelf, true)[0].source, undefined)
  assert.equal(c.readCatalog(shelf, true)[0].mine, true)
  assert.equal(c.readCatalog(published)[0].source, undefined)
  const hostile = c.readCatalog(JSON.stringify({
    kind: "parallel-shelf",
    version: 1,
    works: [{ ...listed[0], source: "/etc/passwd" }],
  }))
  assert.equal(hostile[0].source, undefined)
  const merged = c.merge(listed, hostile)
  assert.equal(merged[0].source, "/Users/me/Downloads/book.pdf")
})

test("merge of a published catalog does not strip a Share source or holdPath", () => {
  const shared = {
    id: "id1",
    title: "Farewell to Westphalia",
    author: "Jarrad Hope and Peter Ludlow",
    filename: "farewell.pdf",
    cid: "zDvKeep",
    size: 2276462,
    addedAt: 1,
    source: "/Users/me/Downloads/farewell.pdf",
    holdPath: "/Users/me/Library/Application Support/parallel-shelf-hold-zDvKeep",
    mine: true,
  }
  const kept = c.keepShare([], shared)
  assert.equal(kept[0].source, "/Users/me/Downloads/farewell.pdf")
  assert.equal(kept[0].holdPath,
               "/Users/me/Library/Application Support/parallel-shelf-hold-zDvKeep")
  const published = c.readCatalog(c.catalogDocument(kept))
  assert.equal(published[0].source, undefined)
  assert.equal(published[0].holdPath, undefined)
  const merged = c.merge(kept, published)
  assert.equal(merged.length, 1)
  assert.equal(merged[0].source, "/Users/me/Downloads/farewell.pdf")
  assert.equal(merged[0].holdPath,
               "/Users/me/Library/Application Support/parallel-shelf-hold-zDvKeep")
  assert.equal(merged[0].mine, true)
})

test("the local shelf does not store the hold path; the published catalog does not either", () => {
  const work = {
    ...river,
    source: "/Users/me/Downloads/book.pdf",
    holdPath: "/Users/me/Library/Application Support/parallel-shelf-hold-zDvZabc",
    mine: true,
  }
  const listed = c.merge([work], null, true)
  assert.equal(listed[0].holdPath,
               "/Users/me/Library/Application Support/parallel-shelf-hold-zDvZabc")
  assert.equal(listed[0].mine, true)
  const published = c.catalogDocument(listed)
  assert.equal(published.indexOf("holdPath"), -1)
  assert.equal(published.indexOf("Application Support"), -1)
  const shelf = c.shelfDocument(listed)
  assert.equal(shelf.indexOf("holdPath"), -1)
  assert.equal(shelf.indexOf("parallel-shelf-hold-zDvZabc"), -1)
  assert.equal(c.readCatalog(shelf, true)[0].holdPath, undefined)
  assert.equal(c.readCatalog(published)[0].holdPath, undefined)
  const hostile = c.readCatalog(JSON.stringify({
    kind: "parallel-shelf",
    version: 1,
    works: [{ ...listed[0], holdPath: "/etc/passwd" }],
  }))
  assert.equal(hostile[0].holdPath, undefined)
})

test("holdFile is a cache file named for the CID", () => {
  assert.equal(c.holdName("zDvZ-abc_1"), "zDvZ-abc_1")
  assert.equal(c.holdName("zDvZ/../etc"), "zDvZetc")
  assert.equal(c.holdFile("zDvZabc", "/tmp"), "")
  assert.equal(c.holdFile("zDvZabc", "/home/me/.cache"),
               "/home/me/.cache/parallel-shelf-hold-zDvZabc.bin")
  assert.equal(c.saveName({ filename: "farewell-to-westphalia-foss-edition.pdf" }),
               "farewell-to-westphalia-foss-edition.pdf")
  assert.equal(c.saveName({ filename: "/Users/me/Downloads/book.pdf" }), "book.pdf")
})

test("CHOOSE_AGAIN tells the reader to pick the file again", () => {
  assert.match(c.CHOOSE_AGAIN, /Choose file again/)
  assert.equal(c.CHOOSE_AGAIN.indexOf("Logos Storage"), -1)
})

test("shareHit needs %PDF- and the size for a PDF", () => {
  assert.equal(c.shareHit("", 8, "a.pdf"), false)
  assert.equal(c.shareHit("%PDF-xx", 8, "a.pdf"), false)
  assert.equal(c.shareHit("%PDF-xx", 7, "a.pdf"), true)
  assert.equal(c.shareHit("%PDF-xxxx", 7, "a.pdf"), true)
  assert.equal(c.shareHit("not-pdf", 7, "a.pdf"), false)
  assert.equal(c.shareHit("hello", 5, "a.txt"), true)
})

test("entries that are not usable works are dropped", () => {
  const junk = [
    null,
    "text",
    { id: "x1", title: "", filename: "a.txt", cid: "z" },
    { id: "x2", title: "No address", filename: "a.txt" },
    { id: "x3", title: "Program", filename: "a.exe", cid: "z" },
    { id: "", title: "No id", filename: "a.txt", cid: "z" },
  ]
  same(c.merge(junk, null), [])
})

test("fields from a catalog are cleaned before they are kept", () => {
  const [work] = c.merge([{ id: "A1/..", title: "  Big\nTitle ", filename: "b.txt", cid: "z1", size: -5, addedAt: "soon" }], null)
  assert.equal(work.id, "a1")
  assert.equal(work.title, "Big Title")
  assert.equal(work.author, "Unknown author")
  assert.equal(work.size, 0)
  assert.equal(work.addedAt, 0)
})

test("a full shelf takes nothing new and loses nothing", () => {
  const full = []
  for (let i = 0; i < c.WORKS_MAX; i++) {
    full.push({ id: "w" + i, title: "Work " + i, filename: "w.txt", cid: "z" + i, addedAt: i })
  }
  const newer = { id: "late", title: "Late", filename: "l.txt", cid: "zLate", addedAt: c.WORKS_MAX + 1 }
  const merged = c.merge(full, [newer])
  assert.equal(merged.length, c.WORKS_MAX)
  assert.equal(merged.some((w) => w.id === "late"), false)
  assert.equal(merged.some((w) => w.id === "w0"), true)
})

test("a date in the future does not put a work first", () => {
  const future = { ...tide, id: "f1", addedAt: Date.now() + 10 * c.DAY_MS }
  const today = { ...river, addedAt: Date.now() }
  same(c.merge([future, today], null).map((w) => w.id), ["a1", "f1"])
})

test("search looks at title, author and kind", () => {
  const [work] = c.merge([tide], null)
  assert.equal(c.matches(work, "tid"), true)
  assert.equal(c.matches(work, "BO"), true)
  assert.equal(c.matches(work, "book"), true)
  assert.equal(c.matches(work, "river"), false)
  assert.equal(c.matches(work, ""), true)
})

test("a catalog document is plain ASCII and reads back unchanged", () => {
  const works = c.merge([{ ...river, title: "Књига о реци", author: "Ana 🌊" }, tide], null)
  const text = c.catalogDocument(works)
  assert.match(text, /^[\x00-\x7e]*$/)
  same(c.readCatalog(text), works)
})

test("anything that is not a catalog is refused", () => {
  assert.equal(c.readCatalog("not json"), null)
  assert.equal(c.readCatalog("[]"), null)
  assert.equal(c.readCatalog('{"kind":"shelf","cid":"z"}'), null)
  assert.equal(c.readCatalog('{"kind":"parallel-shelf"}'), null)
  same(c.readCatalog('{"kind":"parallel-shelf","works":[]}'), [])
})

test("a pointer is read from text or from base64", () => {
  const pointer = c.catalogPointer("zDvCatalog")
  assert.equal(c.readAnnouncement(pointer).cid, "zDvCatalog")
  assert.equal(c.readAnnouncement(base64(pointer)).cid, "zDvCatalog")
  assert.equal(c.readAnnouncement("hello"), null)
  assert.equal(c.readAnnouncement(""), null)
  assert.equal(c.readAnnouncement('{"kind":"shelf","cid":42}'), null)
  assert.equal(c.readAnnouncement('{"kind":"other","cid":"z"}'), null)
})

test("0.2.0 announcement carries inline entries, stays small, and is 0.1.x compatible", () => {
  const localRiver = {
    ...river,
    title: "Књига о реци",
    source: "/Users/me/Downloads/river.txt",
    holdPath: "/Users/me/hold",
    mine: true,
  }
  const msg = c.catalogPointer("zDvCatalog", [localRiver, tide])
  // Pure ASCII and strictly under Delivery's 150 KiB limit (capped at 48 KiB)
  assert.match(msg, /^[\x00-\x7e]*$/)
  assert.ok(msg.length <= c.DELIVERY_BYTES_MAX)
  // No local paths or mine flags leak into Delivery messages
  assert.equal(msg.indexOf("/Users/me"), -1)
  assert.equal(msg.indexOf("source"), -1)
  assert.equal(msg.indexOf("holdPath"), -1)
  assert.equal(msg.indexOf("mine"), -1)
  // 0.2.0 readAnnouncement extracts both CID and works (plain and base64)
  const ann = c.readAnnouncement(msg)
  assert.equal(ann.cid, "zDvCatalog")
  assert.equal(ann.works.length, 2)
  assert.equal(ann.works[0].title, "Књига о реци")
  assert.equal(ann.works[1].title, "Tide")
  const annB64 = c.readAnnouncement(base64(msg))
  assert.equal(annB64.cid, "zDvCatalog")
  assert.equal(annB64.works.length, 2)
  // 0.2.0 still accepts old 0.1.x pointer-only messages
  const oldAnn = c.readAnnouncement(JSON.stringify({ kind: "shelf", cid: "zDvOld" }))
  assert.equal(oldAnn.cid, "zDvOld")
  same(oldAnn.works, [])
})

test("0.2.0 announcement caps entries and byte size for Delivery limits", () => {
  const many = []
  for (let i = 0; i < 200; i++) {
    many.push({
      id: "w" + i,
      title: "Book number " + i + " " + "x".repeat(40),
      author: "Author " + i,
      filename: "book-" + i + ".pdf",
      cid: "zDvCid" + i,
      size: 1000 + i,
      addedAt: i + 1,
    })
  }
  const msg = c.catalogPointer("zDvBigCat", many)
  assert.ok(msg.length <= c.DELIVERY_BYTES_MAX)
  const ann = c.readAnnouncement(msg)
  assert.equal(ann.cid, "zDvBigCat")
  assert.ok(ann.works.length > 0 && ann.works.length <= c.DELIVERY_WORKS_MAX)
  // Most recent entries are kept
  assert.equal(ann.works[ann.works.length - 1].id, "w199")
})

test("readAnnouncement returns empty works when inline catalog is missing, empty or unparsable", () => {
  const missing = c.readAnnouncement(JSON.stringify({ kind: "shelf", cid: "zDvMissing" }))
  assert.equal(missing.cid, "zDvMissing")
  same(missing.works, [])

  const empty = c.readAnnouncement(JSON.stringify({ kind: "shelf", cid: "zDvEmpty", works: [] }))
  assert.equal(empty.cid, "zDvEmpty")
  same(empty.works, [])

  const nonArray = c.readAnnouncement(JSON.stringify({ kind: "shelf", cid: "zDvStr", works: "not-an-array" }))
  assert.equal(nonArray.cid, "zDvStr")
  same(nonArray.works, [])

  const objWorks = c.readAnnouncement(JSON.stringify({ kind: "shelf", cid: "zDvObj", works: { bad: true } }))
  assert.equal(objWorks.cid, "zDvObj")
  same(objWorks.works, [])

  const badEntries = c.readAnnouncement(JSON.stringify({
    kind: "shelf",
    cid: "zDvBad",
    works: [null, "garbage", { id: "", title: "" }, { id: "p1", title: "Prog", filename: "run.sh", cid: "z1" }],
  }))
  assert.equal(badEntries.cid, "zDvBad")
  same(badEntries.works, [])

  assert.equal(c.readAnnouncement("not json"), null)
})

test("otherCopy: same title and size, here first, else the newest, never one that failed", () => {
  const w = (cid, size, addedAt, title = "The Alchemist") => ({ cid, size, addedAt, title })
  const [a, old, late, other, longer] = [w("a", 667314, 1), w("old", 667314, 2), w("late", 667314, 3, " the alchemist"),
                                         w("other", 667314, 4, "Siddhartha"), w("longer", 667315, 5)]
  const all = [a, other, old, longer, late]
  const pick = (tried, here, far) => c.otherCopy(all, a, tried, (x) => here === x.cid, far)
  same(pick({}, "old", true), { work: old, here: true })
  same(pick({}, "", true), { work: late, here: false })
  same(pick({ late: true }, "", true), { work: old, here: false })
  assert.equal(pick({}, "", false), null)
  assert.equal(pick({ late: true, old: true }, "old", true), null)
  assert.equal(c.sameCopy(w("a", 0, 1), w("b", 0, 1)), false)
})

test("OFFLINE_BOOK uses the plain offline message", () => {
  assert.equal(c.OFFLINE_BOOK, "Could not reach anyone who has this book. Try again later.")
})

test("splitting cuts text into pieces that join back", () => {
  same(c.split("abcdefg", 3), ["abc", "def", "g"])
  same(c.split("", 3), [""])
})

test("pages break at a line or a space and lose nothing", () => {
  const text = "one two three\nfour five six\nseven eight nine ten"
  const pages = c.paginate(text, 16)
  assert.equal(pages.join(""), text)
  assert.ok(pages.length > 1)
  for (const page of pages) assert.ok(page.length <= 16)
  assert.equal(pages[0], "one two three\n")
  same(c.paginate("", 16), [])
  assert.equal(c.paginate("a\r\nb", 16)[0], "a\nb")
})

test("module answers come in three shapes", () => {
  same(c.readResult('{"success":true,"value":"abc"}'), { ok: true, value: "abc", error: "" })
  same(c.readResult('{"success":false,"error":"nope"}'), { ok: false, value: null, error: "nope" })
  same(c.readResult({ success: true, value: 7 }), { ok: true, value: 7, error: "" })
  same(c.readResult(true), { ok: true, value: true, error: "" })
  same(c.readResult(false), { ok: false, value: false, error: "" })
  // Basecamp 0.4.1: core reply JSON inside the transport envelope
  same(c.readResult({ success: true, value: '{"error":"","success":true,"value":"/a/hold.bin"}' }),
       { ok: true, value: "/a/hold.bin", error: "" })
  same(c.readResult({ success: true, value: '{"error":"pdftoppm could not be run.","success":false,"value":null}' }),
       { ok: false, value: null, error: "pdftoppm could not be run." })
  // the core reply JSON-quoted as a bare string
  same(c.readResult(JSON.stringify('{"error":"","success":true,"value":"/a/hold.bin"}')),
       { ok: true, value: "/a/hold.bin", error: "" })
  // a JSON value without the core shape stays as it is
  same(c.readResult({ success: true, value: '{"requestId":"x","messages":[]}' }),
       { ok: true, value: '{"requestId":"x","messages":[]}', error: "" })
  same(c.readResult("session-1"), { ok: true, value: "session-1", error: "" })
  assert.equal(c.readResult(null).ok, false)
  assert.equal(c.readResult(undefined).ok, false)
})

test("already started is not treated as a failure", () => {
  assert.equal(c.alreadyDone("Node already started"), true)
  assert.equal(c.alreadyDone("timeout"), false)
  assert.equal(c.alreadyDone(""), false)
  assert.equal(c.alreadyInitialized("Context already initialized"), true)
  assert.equal(c.alreadyInitialized("storage_module.exists: Context already initialized"), true)
  assert.equal(c.alreadyInitialized("storage_module.downloadToUrl: Context already initialized"), true)
  assert.equal(c.alreadyInitialized("storage_module.downloadChunks: Context already initialized"), true)
  assert.equal(c.alreadyInitialized("storage_module.downloadManifest: Context already initialized"), true)
  assert.equal(c.alreadyInitialized("cid not found"), false)
  assert.equal(c.storageNoise({ error: "Context already initialized" }, ""), true)
  assert.equal(c.storageNoise({ value: "Context already initialized" }, ""), true)
  assert.equal(c.storageNoise({ error: "" }, "storage_module.downloadChunks: Context already initialized"), true)
  assert.equal(c.storageNoise({ error: "not found" }, "not found"), false)
})

test("isTimeoutError detects timeout errors and ignores real errors", () => {
  assert.equal(c.isTimeoutError("parallel_shelf_core.renderPage: timeout"), true)
  assert.equal(c.isTimeoutError("parallel_shelf_core.fileSize: timeout"), true)
  assert.equal(c.isTimeoutError("async callMethod timed out"), true)
  assert.equal(c.isTimeoutError("Timeout"), true)
  assert.equal(c.isTimeoutError("pdftoppm could not be run."), false)
  assert.equal(c.isTimeoutError("File not found."), false)
  assert.equal(c.isTimeoutError(""), false)
  assert.equal(c.isTimeoutError(null), false)
})

test("base64 decodes to bytes, with or without padding", () => {
  assert.equal(c.b64decode(base64("hello")), "hello")
  assert.equal(c.b64decode(base64("hello").replace(/=/g, "")), "hello")
  assert.equal(c.b64decode(base64("ab")), "ab")
  assert.equal(c.b64decode(""), "")
  const long = "x".repeat(20000)
  assert.equal(c.b64decode(base64(long)), long)
})

test("a node's network is read from its own ID", () => {
  const enr = (...parts) => "enr:" + Buffer.concat(parts.map((p) => Buffer.from(p))).toString("base64url")
  const head = [[0xf8, 0x70, 0xb8, 0x40], new Array(64).fill(0xfb), [1, 0x82], "id", [0x82], "v4"]
  const shards = [8, 0, 0, 0, 1, 0, 2, 0, 3, 0, 4, 0, 5, 0, 6, 0, 7]
  const rs = (cluster) => enr(...head, [0x82], "rs", [0x93, 0, cluster, ...shards], [0x83], "tcp", [0x82, 0xc3, 0x50])
  assert.equal(c.enrNetwork(rs(3)), "logos.dev")
  assert.equal(c.enrNetwork(rs(2)), "logos.test")
  assert.equal(c.enrNetwork(rs(1)), "twn")
  assert.equal(c.enrNetwork(rs(42)), "cluster 42")
  assert.equal(c.enrNetwork(enr(...head, [0x83], "rsv", [0xb8, 0x82, 0, 3], new Array(128).fill(255))), "logos.dev")
  for (const none of ["", null, "enr:", "logos.test", "enr:****", enr(...head), enr(...head, [0x82], "rs")])
    assert.equal(c.enrNetwork(none), "")
})

test("Store nodes are those of the network asked for", () => {
  for (const network of ["logos.test", "logos.dev"]) {
    const nodes = c.storeNodes(network)
    assert.equal(nodes.length, 6)
    for (const node of nodes) assert.ok(node.includes("." + network + ".status.im/tcp/30303/p2p/16Uiu2HA"), node)
  }
  for (const none of ["", "twn", "cluster 42", undefined]) assert.equal(c.storeNodes(none).length, 0)
})

test("bytes decode as UTF-8", () => {
  const text = "Река тече. 川は流れる 🌊"
  assert.equal(c.utf8decode(bytes(text)), text)
  assert.equal(c.utf8decode(c.b64decode(base64(text))), text)
  assert.equal(c.utf8decode("\u00ef\u00bb\u00bfhi"), "hi")
  assert.equal(c.utf8decode("a\u00ffb"), "a\ufffdb")
  assert.equal(c.utf8decode("a\u00e2\u0082"), "a\ufffd\ufffd")
})

test("file pieces: 64 KiB blocks, 8 KiB over IPC", () => {
  assert.equal(c.BLOCK, 65536)
  assert.equal(c.IPC_PIECE, 8192)
  assert.equal(c.chunkOf("abcdef", 2, 3), "cde")
  assert.equal(c.chunkOf("abcdef", 5, 8), "f")
  assert.equal(c.chunkOf("", 0, 65536), "")
})

test("listedCids reads a Storage manifests() payload", () => {
  same(c.listedCids('[{"cid":"zDvA","datasetSize":12,"filename":"a b.pdf"}]'), [{ cid: "zDvA", size: 12, name: "a b.pdf" }])
  same(c.listedCids(JSON.stringify({ success: true, value: '[{"cid":"zDvB","size":4}]' })),
       [{ cid: "zDvB", size: 4, name: "" }])
  same(c.listedCids(null), [])
})

test("sizes and times are short labels", () => {
  assert.equal(c.sizeLabel(0), "")
  assert.equal(c.sizeLabel(512), "512 B")
  assert.equal(c.sizeLabel(1500), "1.5 KB")
  assert.equal(c.sizeLabel(2400000), "2.4 MB")
  assert.equal(c.clock(0), "0:00")
  assert.equal(c.clock(65000), "1:05")
  assert.equal(c.clock(3725000), "1:02:05")
  assert.equal(c.clock(NaN), "0:00")
})

test("isPageStub spots the page-count placeholder and nothing else", () => {
  const stub = n => "%PDF-1.4\n" + "/Type/Page\n".repeat(n)
  assert.equal(c.isPageStub(stub(1)), true)
  assert.equal(c.isPageStub(stub(381)), true)
  assert.equal(c.isPageStub("%PDF-1.4\n"), false)
  assert.equal(c.isPageStub(stub(3) + "trailer\n"), false)
  assert.equal(c.isPageStub("%PDF-1.7\n1 0 obj\n<< /Type /Page >>\nendobj\n"), false)
  assert.equal(c.isPageStub(""), false)
  assert.equal(c.isPageStub("hello"), false)
})

test("picker kindLabel maps supported extensions to Book", () => {
  assert.equal(c.kindLabel("book.pdf"), "Book")
  assert.equal(c.kindLabel("notes.MD"), "Book")
  assert.equal(c.kindLabel("story.txt"), "Book")
  assert.equal(c.kindLabel("chapter.mp3"), "")
  assert.equal(c.kindLabel("talk.m4a"), "")
  assert.equal(c.kindLabel("radio.ogg"), "")
  assert.equal(c.kindLabel("archive.zip"), "")
  assert.equal(c.kindLabel("photo.png"), "")
})

test("formatFileDate formats today, same year, and older years", () => {
  const now = new Date(2026, 11, 6, 18, 0, 0).getTime() // Dec 6, 2026 6:00 PM local
  const todayPm = new Date(2026, 11, 6, 16, 51, 0).getTime()
  const todayMidnight = new Date(2026, 11, 6, 0, 5, 0).getTime()
  const todayNoon = new Date(2026, 11, 6, 12, 0, 0).getTime()
  const sameYear = new Date(2026, 11, 3, 9, 30, 0).getTime()
  const olderYear = new Date(2025, 6, 14, 10, 0, 0).getTime()

  assert.equal(c.formatFileDate(todayPm, now), "Today 4:51 PM")
  assert.equal(c.formatFileDate(todayMidnight, now), "Today 12:05 AM")
  assert.equal(c.formatFileDate(todayNoon, now), "Today 12:00 PM")
  assert.equal(c.formatFileDate(sameYear, now), "Dec 3")
  assert.equal(c.formatFileDate(olderYear, now), "2025-07-14")
  assert.equal(c.formatFileDate(new Date(olderYear), now), "2025-07-14")
  assert.equal(c.formatFileDate(0, now), "")
  assert.equal(c.formatFileDate(null, now), "")
})

test("pickerRows puts supported files first newest-first, hides others, folders A-Z below", () => {
  const now = new Date(2026, 11, 6, 18, 0, 0).getTime()
  const entries = [
    { name: "Zeta", path: "/d/Zeta", dir: true },
    { name: "Alpha", path: "/d/Alpha", dir: true },
    { name: "alpha-old.txt", path: "/d/alpha-old.txt", dir: false, size: 1200,
      modified: new Date(2025, 6, 14, 10, 0, 0).getTime() },
    { name: "zebra-new.pdf", path: "/d/zebra-new.pdf", dir: false, size: 2400000,
      modified: new Date(2026, 11, 6, 16, 51, 0).getTime() },
    { name: "mid.md", path: "/d/mid.md", dir: false, size: 500000,
      modified: new Date(2026, 11, 3, 9, 0, 0).getTime() },
    { name: "ignore.exe", path: "/d/ignore.exe", dir: false, size: 999, modified: now },
    { name: "photo.jpg", path: "/d/photo.jpg", dir: false, size: 999, modified: now },
  ]
  const rows = c.pickerRows(entries, "", now)
  same(rows.map((r) => r.rowType + ":" + r.name), [
    "file:zebra-new.pdf",
    "file:mid.md",
    "file:alpha-old.txt",
    "heading:Folders",
    "folder:Alpha",
    "folder:Zeta",
  ])
  assert.equal(rows[0].kind, "Book")
  assert.equal(rows[0].sizeText, "2.4 MB")
  assert.equal(rows[0].dateText, "Today 4:51 PM")
  assert.equal(rows[1].kind, "Book")
  assert.equal(rows[1].dateText, "Dec 3")
  assert.equal(rows[2].dateText, "2025-07-14")
})

test("pickerRows sorts files A-Z when dates are absent and omits Folders heading when none", () => {
  const entries = [
    { name: "zebra.pdf", path: "/d/zebra.pdf", dir: false, size: 100 },
    { name: "Alpha.txt", path: "/d/Alpha.txt", dir: false, size: 50 },
    { name: "mid.md", path: "/d/mid.md", dir: false, size: 75 },
  ]
  const rows = c.pickerRows(entries, "")
  same(rows.map((r) => r.name), ["Alpha.txt", "mid.md", "zebra.pdf"])
  assert.equal(rows.some((r) => r.rowType === "heading"), false)
  assert.equal(rows[0].dateText, "")
})

test("pickerRows filters by case-insensitive substring and pickerEmptyText formats empty state", () => {
  const entries = [
    { name: "Farewell.pdf", path: "/d/Farewell.pdf", dir: false, size: 10, modified: 1000 },
    { name: "Notes.md", path: "/d/Notes.md", dir: false, size: 10, modified: 2000 },
    { name: "WestBooks", path: "/d/WestBooks", dir: true },
  ]
  same(c.pickerRows(entries, "WELL").map((r) => r.name), ["Farewell.pdf"])
  same(c.pickerRows(entries, "west").map((r) => r.rowType + ":" + r.name), [
    "heading:Folders",
    "folder:WestBooks",
  ])
  same(c.pickerRows(entries, "nothing"), [])
  assert.equal(c.pickerEmptyText("xyz", false), "Nothing here matches \u201cxyz\u201d")
  assert.equal(c.pickerEmptyText("  ", false), "Nothing to choose here.")
  assert.equal(c.pickerEmptyText("xyz", true), "Looking for files\u2026")
})

test("recentPickerRows merges folders, dedupes, caps at 30 newest, and keeps folderLabel", () => {
  const now = new Date(2026, 11, 6, 18, 0, 0).getTime()
  const entries = []
  for (let i = 1; i <= 35; i++) {
    entries.push({
      name: "book-" + i + ".pdf",
      path: "/u/Downloads/book-" + i + ".pdf",
      dir: false,
      size: 1000 * i,
      modified: now - (36 - i) * 60000,
      folderLabel: "Downloads",
    })
  }
  // Duplicate path and a directory and an unsupported file
  entries.push({ ...entries[34] })
  entries.push({ name: "Subdir", path: "/u/Downloads/Subdir", dir: true })
  entries.push({ name: "script.sh", path: "/u/Desktop/script.sh", dir: false, modified: now })
  // One newest file on Desktop without explicit folderLabel
  entries.push({
    name: "fresh.md",
    path: "/u/Desktop/fresh.md",
    dir: false,
    size: 500,
    modified: now,
  })
  const recent = c.recentPickerRows(entries, "", 30, now)
  assert.equal(recent.length, 30)
  assert.equal(recent[0].name, "fresh.md")
  assert.equal(recent[0].folderLabel, "Desktop")
  assert.equal(recent[1].name, "book-35.pdf")
  assert.equal(recent[1].folderLabel, "Downloads")
  assert.equal(recent[29].name, "book-7.pdf")
  // Search inside recent
  const found = c.recentPickerRows(entries, "FRESH", 30, now)
  same(found.map((r) => r.name), ["fresh.md"])
})

test("nextSelectableRow skips Folders heading and respects boundaries", () => {
  const rows = [
    { rowType: "file", name: "a.pdf" },
    { rowType: "file", name: "b.pdf" },
    { rowType: "heading", name: "Folders" },
    { rowType: "folder", name: "Docs" },
  ]
  assert.equal(c.nextSelectableRow(rows, -1, 1), 0)
  assert.equal(c.nextSelectableRow(rows, 0, 1), 1)
  assert.equal(c.nextSelectableRow(rows, 1, 1), 3)
  assert.equal(c.nextSelectableRow(rows, 3, 1), 3)
  assert.equal(c.nextSelectableRow(rows, 3, -1), 1)
  assert.equal(c.nextSelectableRow(rows, 0, -1), 0)
  assert.equal(c.nextSelectableRow(rows, -1, -1), 3)
  assert.equal(c.nextSelectableRow([], -1, 1), -1)
})

test("epub works are accepted, checked by shareHit, and ignored cleanly by old clients", () => {
  assert.equal(c.kindLabel("pride.epub"), "Book")
  assert.equal(c.destFileName({ id: "ep1", filename: "pride.epub" }), "ep1.epub")
  const zipStub = "PK\x03\x04" + "x".repeat(30)
  assert.equal(c.isEpubBytes(zipStub), true)
  assert.equal(c.isEpubBytes("%PDF-1.4"), false)
  assert.equal(c.shareHit(zipStub, 34, "pride.epub"), true)
  assert.equal(c.shareHit(zipStub, 40, "pride.epub"), false)
  assert.equal(c.shareHit("not-a-zip-at-all-really", 10, "pride.epub"), false)

  const epubWork = { id: "e1", title: "Pride and Prejudice", author: "Jane Austen",
                     filename: "pride.epub", cid: "zDvPride", size: 600000, addedAt: 3 }
  const doc = c.catalogDocument([river, epubWork, night])
  const parsed = c.readCatalog(doc)
  assert.equal(parsed.length, 2)
  assert.equal(parsed[1].kind, "book")
  assert.equal(parsed[1].filename, "pride.epub")
  assert.equal(parsed.some((w) => w.filename === "night.mp3"), false)

  // Simulate an older client whose BOOK_EXT does not include "epub"
  const oldSandbox = {}
  vm.runInNewContext(source, oldSandbox)
  oldSandbox.BOOK_EXT = ["txt", "md", "pdf"]
  const oldParsed = oldSandbox.readCatalog(doc)
  assert.equal(oldParsed.length, 1)
  same(oldParsed.map((w) => w.id), ["a1"])

  const ann = c.catalogPointer("zDvCatWithEpub", [river, epubWork])
  const oldAnn = oldSandbox.readAnnouncement(ann)
  assert.equal(oldAnn.cid, "zDvCatWithEpub")
  assert.equal(oldAnn.works.length, 1)
  assert.equal(oldAnn.works[0].id, "a1")

  // Announcement containing only an epub still returns the catalog CID without breaking
  const epubOnlyAnn = c.catalogPointer("zDvEpubOnlyCat", [epubWork])
  const oldEpubOnly = oldSandbox.readAnnouncement(epubOnlyAnn)
  assert.equal(oldEpubOnly.cid, "zDvEpubOnlyCat")
  same(oldEpubOnly.works, [])
})

test("font size clamping, reading position persistence, and PDF page/block mapping", () => {
  assert.equal(c.clampFontSize(17), 17)
  assert.equal(c.clampFontSize(6), c.TEXT_FONT_MIN)
  assert.equal(c.clampFontSize(99), c.TEXT_FONT_MAX)
  assert.equal(c.clampFontSize("bad"), c.TEXT_FONT_DEFAULT)

  let raw = ""
  assert.equal(c.positionFor(raw, "zDvBook"), null)
  raw = c.savePosition(raw, "zDvBook", 3, 14, 1000)
  same(c.positionFor(raw, "zDvBook"), { chapter: 3, block: 14 })
  raw = c.savePosition(raw, "zDvBook", 5, 2, 2000)
  same(c.positionFor(raw, "zDvBook"), { chapter: 5, block: 2 })
  raw = c.savePosition(raw, "zDvBook", 1, 7, 3000, 2)
  same(c.positionFor(raw, "zDvBook"), { chapter: 1, block: 7, part: 2 })
  raw = c.savePosition(raw, "zDvBook", 1, 7, 4000, 0)
  same(c.positionFor(raw, "zDvBook"), { chapter: 1, block: 7 })
  raw = c.savePosition(raw, "zDvBook", 1, 7, 5000, 2, 4, 560)
  same(c.positionFor(raw, "zDvBook"), { chapter: 1, block: 7, part: 2, screen: 4, width: 560 })
  raw = c.savePosition(raw, "zDvBook", 0, 0, 6000, 0, 0, 330)
  same(c.positionFor(raw, "zDvBook"), { chapter: 0, block: 0, screen: 0, width: 330 })
  raw = c.savePosition(raw, "zDvBook", 2, 3, 7000, 0, 5, 0)
  same(c.positionFor(raw, "zDvBook"), { chapter: 2, block: 3 })
  assert.equal(c.positionFor("not-json", "zDvBook"), null)

  const pageBlocks = [0, 4, 9, 15]
  assert.equal(c.pdfPageToBlock(pageBlocks, 0), 0)
  assert.equal(c.pdfPageToBlock(pageBlocks, 2), 9)
  assert.equal(c.pdfPageToBlock(pageBlocks, 99), 15)
  assert.equal(c.blockToPdfPage(pageBlocks, 0), 0)
  assert.equal(c.blockToPdfPage(pageBlocks, 3), 0)
  assert.equal(c.blockToPdfPage(pageBlocks, 4), 1)
  assert.equal(c.blockToPdfPage(pageBlocks, 11), 2)
  assert.equal(c.blockToPdfPage(pageBlocks, 20), 3)
})

test("picker lists an Apple Books .epub folder as a book", () => {
  const rows = c.pickerRows([
    { name: "Stillness.epub", path: "/Users/a/Library/Mobile Documents/iCloud~com~apple~iBooks/Documents/Stillness.epub", dir: true },
    { name: "Notes", path: "/Users/a/Notes", dir: true }
  ], "", 0)
  const book = rows.find(r => r.name === "Stillness.epub")
  assert.equal(book.rowType, "file")
  assert.equal(book.dir, false)
  assert.equal(book.kind, "Book")
  assert.equal(rows.find(r => r.name === "Notes").rowType, "folder")
})

test("test runs can move the catalog to a test topic, nothing else", () => {
  assert.equal(c.TOPIC, "/parallel-shelf/3/catalog/json")
  assert.equal(c.topicFor(""), "/parallel-shelf/3/catalog/json")
  assert.equal(c.topicFor("/parallel-shelf-test/mini/catalog/json"), "/parallel-shelf-test/mini/catalog/json")
  assert.equal(c.topicFor("/other/1/catalog/json"), "/parallel-shelf/3/catalog/json")
  assert.equal(c.topicFor("/parallel-shelf-test/../catalog/json"), "/parallel-shelf/3/catalog/json")
  assert.equal(c.topicFor("/parallel-shelf/1/catalog/json"), "/parallel-shelf/3/catalog/json")
})

test("catalog cover CID rides on Share JSON, not the book dest", () => {
  assert.equal(c.coverDestName("zDvCoverPng"), "parallel-shelf-cover-zDvCoverPng.png")
  assert.equal(c.coverDestName("zDv/../etc"), "parallel-shelf-cover-zDvetc.png")
  assert.equal(c.coverDestName(""), "")
  const withCover = { ...river, cover: "zDvCoverPng" }
  const published = JSON.parse(c.catalogDocument([withCover]))
  assert.equal(published.works[0].cover, "zDvCoverPng")
  assert.equal(published.works[0].cid, "zDvRiver")
  const bare = JSON.parse(c.catalogDocument([river]))
  assert.equal(bare.works[0].cover, undefined)
  const shelf = JSON.parse(c.shelfDocument([{ ...withCover, mine: true }]))
  assert.equal(shelf.works[0].cover, "zDvCoverPng")
  const filled = c.merge([river], [{ ...river, cover: "zDvCoverPng" }])
  assert.equal(filled[0].cover, "zDvCoverPng")
  const keptFirst = c.merge([{ ...river, cover: "zDvFirst" }], [{ ...river, cover: "zDvLater" }])
  assert.equal(keptFirst[0].cover, "zDvFirst")
  const shared = c.keepShare([river], { ...river, cover: "zDvCoverPng", source: "/Users/me/river.txt" })
  assert.equal(shared[0].cover, "zDvCoverPng")
  assert.equal(shared[0].source, "/Users/me/river.txt")
  const png = String.fromCharCode(137, 80, 78, 71, 13, 10, 26, 10, 1, 2, 3)
  const dataUrl = "data:image/png;base64," + Buffer.from(png, "latin1").toString("base64")
  assert.equal(c.pngFromDataUrl(dataUrl), png)
  assert.equal(c.pngFromDataUrl("data:image/jpeg;base64,aaaa"), "")
})

test("small JPEG or PNG coverPng rides Delivery announce, not shelf or catalog documents", () => {
  assert.equal(c.DELIVERY_BYTES_MAX, 49152)
  assert.equal(c.COVER_PNG_MAX, 12000)
  assert.equal(c.COVER_INLINE_MAX, 16000)

  const jpeg = Buffer.from([
    0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46,
    0x49, 0x46, 0x00, 0x01, 0x01, 0x00, 0x00, 0x01,
    0x00, 0x01, 0x00, 0x00, 0xff, 0xd9, 0x00, 0x00,
  ])
  const png24 = Buffer.from([
    137, 80, 78, 71, 13, 10, 26, 10,
    0, 0, 0, 13, 73, 72, 68, 82,
    0, 0, 0, 1, 0, 0, 0, 1,
  ])
  const jpegB64 = jpeg.toString("base64")
  const pngB64 = png24.toString("base64")
  assert.equal(c.cleanInlineCover(jpegB64), jpegB64)
  assert.equal(c.cleanInlineCover("data:image/jpeg;base64," + jpegB64), jpegB64)
  assert.equal(c.cleanInlineCover(pngB64), pngB64)
  assert.equal(c.cleanInlineCover("data:image/png;base64," + pngB64), pngB64)
  assert.equal(c.inlineCoverDataUrl(jpegB64), "data:image/jpeg;base64," + jpegB64)
  assert.equal(c.inlineCoverDataUrl(pngB64), "data:image/png;base64," + pngB64)
  assert.equal(c.cleanInlineCover("aaaa"), "")
  assert.equal(c.cleanInlineCover(Buffer.alloc(13, 0xff).toString("base64")), "")
  const tooBig = Buffer.concat([jpeg, Buffer.alloc(c.COVER_PNG_MAX)])
  assert.equal(c.cleanInlineCover(tooBig.toString("base64")), "")

  const withJpeg = { ...river, coverPng: jpegB64, mine: true }
  const msg = c.catalogPointer("zDvInlineCover", [withJpeg])
  assert.ok(msg.length <= c.DELIVERY_BYTES_MAX)
  const ann = c.readAnnouncement(msg)
  assert.equal(ann.works[0].coverPng, jpegB64)
  assert.equal(JSON.parse(msg).works[0].coverPng, jpegB64)

  const published = JSON.parse(c.catalogDocument([withJpeg]))
  assert.equal(published.works[0].coverPng, undefined)
  const shelf = JSON.parse(c.shelfDocument([withJpeg]))
  assert.equal(shelf.works[0].coverPng, undefined)

  const filled = c.merge([river], [{ ...river, coverPng: jpegB64 }])
  assert.equal(filled[0].coverPng, jpegB64)
  const keptFirst = c.merge([{ ...river, coverPng: jpegB64 }], [{ ...river, coverPng: pngB64 }])
  assert.equal(keptFirst[0].coverPng, jpegB64)
})

test("tidyTitle takes a file's baggage off a name and leaves real titles alone", () => {
  const tidy = [
    ["Meditations on Violence: A Comparison of Martial Arts Sgt Rory Miller 2014 YMAA", "Unknown author", "Meditations on Violence: A Comparison of Martial Arts"],
    ["Raymond Eric S The Cathedral and the Bazaar", "Eric S Raymond", "The Cathedral and the Bazaar"],
    ["Raymond, Eric S. - The Cathedral and the Bazaar", "Eric S. Raymond", "The Cathedral and the Bazaar"],
    ["Meditations by Marcus Aurelius", "Marcus Aurelius", "Meditations"],
    ["Walden -- Thoreau, Henry David -- 1995 -- Dover -- 9780486284958 -- 0123456789abcdef0123456789abcdef", "", "Walden"],
    ["Walden (Henry David Thoreau, 1995, Dover) (books.example.org)", "", "Walden"],
    ["Walden [retail] epub", "", "Walden"],
    ["Walden_ Or, Life in the Woods.epub", "", "Walden: Or, Life in the Woods"],
    ["The_Art_of_War.pdf", "Sun Tzu", "The Art of War"],
    ["Walden 9780486284958", "", "Walden"],
    ["Walden (Penguin 20", "", "Walden (Penguin 20"],
    ["Walden (books.example.org", "", "Walden"]
  ]
  for (const [raw, author, want] of tidy) {
    assert.equal(c.tidyTitle(raw, author), want)
    assert.equal(c.tidyTitle(want, author), want, "tidy stays tidy")
  }
  for (const [title, author] of [
    ["1984", "George Orwell"], ["2001: A Space Odyssey", "Arthur C. Clarke"], ["Wonder Woman 1984", ""], ["The Rubaiyat of Omar Khayyam", "Omar Khayyam"],
    ["The Autobiography of Benjamin Franklin", "Benjamin Franklin"], ["Marcus Aurelius", "Marcus Aurelius"], ["LAN Zine \u2014 Issue 03", ""],
    ["Radical Candor Be a Kick-Ass Boss Without Losing Your Humanity", "Kim Scott"], ["Stephen King on Writing", "Stephen King"],
    ["Alice (in Wonderland)", ""], ["Catch-22", "Joseph Heller"], ["\u6b66\u58eb\u9053", ""], ["The Strange Case of Dr Jekyll and Mr Hyde", "Robert Louis Stevenson"],
    ["A History of the Atomic Weapons Programme up to 1945", ""], ["(2014)", ""], ["In our time", "Ernest Hemingway"], ["C++", ""], ["Moby-Dick; or, The Whale", "Herman Melville"]
  ]) assert.equal(c.tidyTitle(title, author), title)
  assert.equal(c.titleFromFilename("Walden -- Thoreau, Henry David -- 1995 -- Dover -- 9780486284958.epub"), "Walden")
  assert.equal(c.tidyTitle("x ".repeat(50000), "").length <= 80, true)
})

test("a long title goes by its first part in a small place, a volume keeps its number", () => {
  assert.equal(c.shortTitle("The Gift of Fear: Survival Signals That Protect Us From Violence"), "The Gift of Fear")
  assert.equal(c.shortTitle("Warez: The Infrastructure and Aesthetics of Piracy"), "Warez")
  for (const t of ["Walden: Or, Life in the Woods", "The Decline and Fall of the Roman Empire: Volume Two", "The Hacker Ethic and the Spirit of the Information Age", ""])
    assert.equal(c.shortTitle(t), t)
})

test("the shelf shows tidy names; a reader's own name for a book stays as typed, and what is shared is untouched", () => {
  const long = { cid: "zA", title: "The Gift of Fear: Survival Signals That Protect Us From Violence (retail) epub", author: "Gavin de Becker" }
  const plain = { cid: "zB", title: "Walden", author: "Henry David Thoreau" }
  const list = [long, plain]
  const shown = c.applyOverridesParsed(list, {})
  assert.equal(shown[0].title, "The Gift of Fear: Survival Signals That Protect Us From Violence")
  assert.equal(shown[0].short, "The Gift of Fear")
  assert.equal(shown[1], plain)
  assert.match(long.title, /retail/)
  assert.deepEqual(c.applyOverridesParsed(shown, {}), shown)
  assert.equal(c.applyOverridesParsed(shown, {}), shown, "nothing to do: the same list")
  const own = c.applyOverridesParsed(shown, c.readOverrides(c.setOverride("", "zA", "My copy (epub): the one with a very long name of its own", "")))
  assert.equal(own[0].title, "My copy (epub): the one with a very long name of its own")
  assert.equal(own[0].short, undefined)
  assert.deepEqual(c.applyOverridesParsed(own, {}), own)
})

test("a suggested name has no year of publication in it, and a year that is the title stays", () => {
  for (const [file, want] of [
    ["Ann Writer - 1988 - The Long Way Home.pdf", "Ann Writer The Long Way Home"], ["The Long Way Home (1988).pdf", "The Long Way Home"],
    ["The Long Way Home - 1988.pdf", "The Long Way Home"], ["The Long Way Home, 1988.epub", "The Long Way Home"],
    ["The Long Way Home (1988) (1).pdf", "The Long Way Home"], ["the-long-way-home-1988.pdf", "The Long Way Home"],
    ["1984.epub", "1984"], ["1984 (1949).epub", "1984"], ["Orwell - 1984 (2003).epub", "Orwell 1984"], ["George Orwell - 1984.epub", "George Orwell 1984"],
    ["The Class of 1984.pdf", "The Class of 1984"], ["Life in 1900.txt", "Life in 1900"], ["2001 - A Space Odyssey.epub", "2001 A Space Odyssey"],
  ]) assert.equal(c.titleFromFilename(file), want, file)
  for (const [title, want] of [
    ["Ann Writer - 1988 - The Long Way Home", "The Long Way Home"], ["The Long Way Home - 1988", "The Long Way Home"],
    ["Blade Runner 2049", "Blade Runner 2049"], ["World War II, 1939-1945", "World War II, 1939-1945"], ["Munich, 1938", "Munich, 1938"], ["George Orwell - 1984", "George Orwell - 1984"],
  ]) assert.equal(c.tidyTitle(title, "Ann Writer"), want, title)
})

test("titleFromFilename cleans filenames, drops Gutenberg noise, and Title Cases only all-lowercase", () => {
  assert.equal(c.titleFromFilename("pride-and-prejudice-pg1342-noimages.epub"), "Pride and Prejudice")
  assert.equal(c.titleFromFilename("farewell-to-westphalia-foss-edition.pdf"), "Farewell to Westphalia Foss Edition")
  assert.equal(c.titleFromFilename("My_Book__v2.txt"), "My Book v2")
  assert.equal(c.titleFromFilename("THE-ODYSSEY.epub"), "THE ODYSSEY")
  assert.equal(c.titleFromFilename("/Users/me/Books/the-old-man-and-the-sea-12345.epub"), "The Old Man and the Sea")
  assert.equal(c.titleFromFilename("a-tale-of-two-cities-pg98-images.epub"), "A Tale of Two Cities")
  assert.equal(c.titleFromFilename("in-the-middle-of-a-story.md"), "In the Middle of a Story")
  assert.equal(c.titleFromFilename("1984.epub"), "1984")
  assert.equal(c.titleFromFilename("/Users/me/Books/stillness-in-storm.epub/"), "Stillness in Storm")
})

test("local overrides apply, clean, remove, affect saveName, and cap at 500 dropping oldest", () => {
  const withOverrides = (works, text) => works.map((w) => c._applyOverrideMap(w, c.readOverrides(text)))
  let raw = ""
  raw = c.setOverride(raw, river.cid, "  New\tTitle\x01  ", "  New   Author  ")
  const applied = withOverrides([river, night], raw)
  assert.equal(applied.length, 2)
  assert.equal(applied[0].title, "New Title")
  assert.equal(applied[0].author, "New Author")
  assert.equal(applied[0].edited, true)
  assert.equal(applied[0].originalTitle, river.title)
  assert.equal(applied[0].originalAuthor, river.author)
  assert.equal(applied[1].title, night.title)
  assert.equal(applied[1].edited, undefined)
  // Original work object is not mutated.
  assert.equal(river.title, "River")
  // Downloads file name suggestion uses the edited title with original extension.
  assert.equal(c.saveName(applied[0]), "New Title.txt")
  assert.equal(c.saveName(applied[1]), "night.mp3")

  // Length limits via cleanText (TITLE_MAX / AUTHOR_MAX = 80).
  const longRaw = c.setOverride("", river.cid, "T".repeat(120), "A".repeat(120))
  const longMap = c.readOverrides(longRaw)
  assert.equal(longMap[river.cid].title.length, c.TITLE_MAX)
  assert.equal(longMap[river.cid].author.length, c.AUTHOR_MAX)

  // Removing restores original.
  const removed = c.removeOverride(raw, river.cid)
  const restored = withOverrides([river], removed)
  assert.equal(restored[0].title, river.title)
  assert.equal(restored[0].edited, undefined)

  // Cap at 500 entries, dropping oldest.
  let capped = ""
  for (let i = 0; i < 510; i++) {
    capped = c.setOverride(capped, "zDvCap" + i, "Title " + i, "Author " + i)
  }
  const map = c.readOverrides(capped)
  const keys = Object.keys(map)
  assert.equal(keys.length, c.OVERRIDES_MAX)
  assert.equal(map["zDvCap0"], undefined)
  assert.equal(map["zDvCap9"], undefined)
  assert.equal(map["zDvCap10"].title, "Title 10")
  assert.equal(map["zDvCap509"].title, "Title 509")
})

test("withdrawn CIDs filter works everywhere, capped and dropping the oldest, and removePosition clears", () => {
  let raw = ""
  raw = c.addWithdrawn(raw, river.cid)
  assert.equal(c.isWithdrawn(raw, river.cid), true)
  assert.equal(c.isWithdrawn(raw, night.cid), false)
  const kept = c.filterWithdrawn([river, night], raw)
  same(kept.map((w) => w.cid), [night.cid])

  const many = Array.from({ length: c.WITHDRAWN_MAX }, (_, i) => "zDvW" + i)
  let capped = JSON.stringify(many)
  for (let i = 0; i < 8; i++) capped = c.addWithdrawn(capped, "zDvLate" + i)
  assert.equal(c.readWithdrawn(capped).length, c.WITHDRAWN_MAX)
  assert.equal(c.isWithdrawn(capped, "zDvW0"), false)
  assert.equal(c.isWithdrawn(capped, "zDvW7"), false)
  assert.equal(c.isWithdrawn(capped, "zDvW8"), true)
  assert.equal(c.isWithdrawn(capped, "zDvLate7"), true)

  let pos = c.savePosition("", river.cid, 2, 10, 1000)
  assert.ok(c.positionFor(pos, river.cid) !== null)
  pos = c.removePosition(pos, river.cid)
  assert.equal(c.positionFor(pos, river.cid), null)
})

test("lez-chunk CID decode accepts good CIDs and rejects wrong codec, bad base58, and wrong length", () => {
  const realCid = "zz3MgqSM57Y167qWgdmpmtomg2zAiBd3uhVXBfaiUNC3NKHyZLjC2"
  const hash = c.lezChunkHashFromCid(realCid)
  assert.match(hash, /^[0-9a-f]{64}$/)
  assert.equal(c.cidFromLezChunkHash(hash), realCid)

  // Edge-case hashes (leading/trailing 0x00, all 0x00, all 0xff) round-trip cleanly.
  for (const hex of [
    "00" + "ab".repeat(30) + "00",
    "00".repeat(32),
    "ff".repeat(32),
    "718c742072f31f5f2cf26f834c6feea52aa2deee86117aaff6b81f08944310c2",
  ]) {
    const cid = c.cidFromLezChunkHash(hex)
    assert.equal(cid[0], "z")
    assert.equal(c.lezChunkHashFromCid(cid), hex)
  }

  // Wrong codec (same 39-byte length, different multicodec byte).
  const wrongCodecBytes = [0x01, 0x82, 0x98, 0xc0, 0x01, 0x12, 0x20, ...new Array(32).fill(0x11)]
  const wrongCodecCid = "z" + c.base58Encode(wrongCodecBytes)
  assert.equal(c.lezChunkHashFromCid(wrongCodecCid), "")

  // Wrong codec (raw 0x55 CIDv1).
  const rawCid = "z" + c.base58Encode([0x01, 0x55, 0x12, 0x20, ...new Array(32).fill(0x22)])
  assert.equal(c.lezChunkHashFromCid(rawCid), "")

  // Bad base58 characters (0, O, I, l) and missing "z" multibase prefix.
  assert.equal(c.lezChunkHashFromCid("z" + "0".repeat(50)), "")
  assert.equal(c.lezChunkHashFromCid("z" + "O".repeat(50)), "")
  assert.equal(c.lezChunkHashFromCid("z" + "I".repeat(50)), "")
  assert.equal(c.lezChunkHashFromCid("z" + "l".repeat(50)), "")
  assert.equal(c.lezChunkHashFromCid("b" + realCid.slice(1)), "")
  assert.equal(c.lezChunkHashFromCid("zDvZRwzkzrrYB6sS1rRpRLt4gBhc1pWoyTSjkfszfmj1seaYYLCZ"), "")

  // Wrong length (31-byte digest, 33-byte digest, empty, non-string, > 80 chars).
  const shortBytes = [0x01, 0x81, 0x98, 0xc0, 0x01, 0x12, 0x20, ...new Array(31).fill(0x33)]
  const longBytes = [0x01, 0x81, 0x98, 0xc0, 0x01, 0x12, 0x20, ...new Array(33).fill(0x33)]
  assert.equal(c.lezChunkHashFromCid("z" + c.base58Encode(shortBytes)), "")
  assert.equal(c.lezChunkHashFromCid("z" + c.base58Encode(longBytes)), "")
  assert.equal(c.lezChunkHashFromCid(""), "")
  assert.equal(c.lezChunkHashFromCid("z"), "")
  assert.equal(c.lezChunkHashFromCid("z" + "2".repeat(85)), "")
  assert.equal(c.lezChunkHashFromCid(null), "")
  assert.equal(c.lezChunkHashFromCid(123), "")
})

test("LNS name validation and add-input classification", () => {
  const realCid = "zz3MgqSM57Y167qWgdmpmtomg2zAiBd3uhVXBfaiUNC3NKHyZLjC2"
  assert.equal(c.isValidLnsName("farewell-to-westphalia-foss-ed"), true)
  assert.equal(c.isValidLnsName("a"), true)
  assert.equal(c.isValidLnsName("0-9"), true)
  assert.equal(c.isValidLnsName("a" + "b".repeat(62) + "c"), true)

  assert.equal(c.isValidLnsName(""), false)
  assert.equal(c.isValidLnsName("a".repeat(65)), false)
  assert.equal(c.isValidLnsName("Farewell"), false)
  assert.equal(c.isValidLnsName("bad_name"), false)
  assert.equal(c.isValidLnsName("bad.name"), false)
  assert.equal(c.isValidLnsName("bad name"), false)
  assert.equal(c.isValidLnsName("-leading"), false)
  assert.equal(c.isValidLnsName("trailing-"), false)
  assert.equal(c.isValidLnsName(null), false)
  assert.equal(c.isValidLnsName(42), false)

  same(c.classifyAddInput(realCid), { kind: "lez", cid: realCid })
  same(c.classifyAddInput("farewell-to-westphalia-foss-ed"), { kind: "name", name: "farewell-to-westphalia-foss-ed" })
  same(c.classifyAddInput("zebra"), { kind: "name", name: "zebra" })
  same(c.classifyAddInput("zDvZRwzkzrrYB6sS1rRpRLt4gBhc1pWoyTSjkfszfmj1seaYYLCZ"),
       { kind: "storage", cid: "zDvZRwzkzrrYB6sS1rRpRLt4gBhc1pWoyTSjkfszfmj1seaYYLCZ" })
  same(c.classifyAddInput("zDvStorageBook1"), { kind: "storage", cid: "zDvStorageBook1" })
  same(c.classifyAddInput("   "), { kind: "empty", value: "" })
  assert.equal(c.classifyAddInput("bad name!").kind, "invalid")
})

test("takeWork keeps valid chain and name, drops invalid ones, and old clients parse the catalog", () => {
  const realCid = "zz3MgqSM57Y167qWgdmpmtomg2zAiBd3uhVXBfaiUNC3NKHyZLjC2"
  const goodWork = {
    id: "fw1",
    title: "Farewell to Westphalia",
    author: "Jarrad Hope and Peter Ludlow",
    filename: "farewell-to-westphalia-foss-edition.pdf",
    cid: "zDvStorageFarewell",
    size: 2276462,
    addedAt: 10,
    chain: realCid,
    name: "farewell-to-westphalia-foss-ed",
  }
  const badMetaWork = {
    id: "bad1",
    title: "Plain Book",
    author: "Ana",
    filename: "plain.txt",
    cid: "zDvPlain",
    size: 12,
    addedAt: 20,
    chain: "zDvNotALezChunkCid",
    name: "Invalid_Name_With_Caps",
  }
  const longNameWork = {
    id: "bad2",
    title: "Too Long Name",
    author: "Ben",
    filename: "long.txt",
    cid: "zDvLong",
    size: 12,
    addedAt: 30,
    chain: "not-a-cid",
    name: "a".repeat(65),
  }

  const merged = c.merge([goodWork, badMetaWork, longNameWork], null)
  assert.equal(merged.length, 3)
  assert.equal(merged[0].chain, realCid)
  assert.equal(merged[0].name, "farewell-to-westphalia-foss-ed")
  assert.equal(merged[1].chain, undefined)
  assert.equal(merged[1].name, undefined)
  assert.equal(merged[2].chain, undefined)
  assert.equal(merged[2].name, undefined)

  // Catalog document, shelf document, and Delivery announcement preserve valid chain/name.
  const doc = c.catalogDocument(merged)
  assert.match(doc, /^[\x00-\x7e]*$/)
  const parsedDoc = c.readCatalog(doc)
  assert.equal(parsedDoc[0].chain, realCid)
  assert.equal(parsedDoc[0].name, "farewell-to-westphalia-foss-ed")
  assert.equal(parsedDoc[1].chain, undefined)
  assert.equal(parsedDoc[1].name, undefined)

  const shelfDoc = c.shelfDocument([{ ...goodWork, mine: true }])
  const parsedShelf = c.readCatalog(shelfDoc, true)
  assert.equal(parsedShelf[0].chain, realCid)
  assert.equal(parsedShelf[0].name, "farewell-to-westphalia-foss-ed")
  assert.equal(parsedShelf[0].mine, true)

  const ann = c.catalogPointer("zDvCatChain", merged)
  const parsedAnn = c.readAnnouncement(ann)
  assert.equal(parsedAnn.cid, "zDvCatChain")
  assert.equal(parsedAnn.works.length, 3)
  assert.equal(parsedAnn.works[0].chain, realCid)
  assert.equal(parsedAnn.works[0].name, "farewell-to-westphalia-foss-ed")

  // Simulate an older client whose takeWork does not know about chain or name.
  const oldSource = source
    .replace(/var chain = validChainCid\(work\.chain\)\n\s*if \(chain\) item\.chain = chain\n\s*var name = isValidLnsName\(work\.name\) \? work\.name : ""\n\s*if \(name\) item\.name = name/, "")
  const oldSandbox = {}
  vm.runInNewContext(oldSource, oldSandbox)
  const oldCatalog = oldSandbox.readCatalog(doc)
  assert.equal(oldCatalog.length, 3)
  assert.equal(oldCatalog[0].id, "fw1")
  assert.equal(oldCatalog[0].title, "Farewell to Westphalia")
  assert.equal(oldCatalog[0].cid, "zDvStorageFarewell")
  assert.equal(oldCatalog[0].chain, undefined)
  assert.equal(oldCatalog[0].name, undefined)

  const oldAnn = oldSandbox.readAnnouncement(ann)
  assert.equal(oldAnn.cid, "zDvCatChain")
  assert.equal(oldAnn.works.length, 3)
  assert.equal(oldAnn.works[0].id, "fw1")
  assert.equal(oldAnn.works[0].chain, undefined)
  assert.equal(oldAnn.works[0].name, undefined)
})

test("LNS resolve, readLezFile parsing, missing-module detection, and type checks", () => {
  assert.equal(c.isModuleMissingError("module not loaded: names"), true)
  assert.equal(c.isModuleMissingError("names.resolve: module not found"), true)
  assert.equal(c.isModuleMissingError("CID not found on LEZ"), false)

  const missing = c.readNameResolve({ ok: false, value: null, error: "module not loaded: names" }, "my-book")
  assert.equal(missing.ok, false)
  assert.equal(missing.error, c.CHAIN_MODULES_MISSING)

  const slowLez = c.readLezFile({ ok: false, value: null, error: "timeout" })
  assert.equal(slowLez.ok, false)
  assert.equal(slowLez.error, c.LEZ_SLOW)

  const unreg = c.readNameResolve({ ok: true, value: "null", error: "" }, "ghost")
  assert.equal(unreg.ok, false)
  assert.match(unreg.error, /not registered/)

  const lapsed = c.readNameResolve({
    ok: true,
    value: JSON.stringify({ name: "old", lapsed: true, texts: { cid: "zDvX" } }),
    error: "",
  }, "old")
  assert.equal(lapsed.ok, false)
  assert.match(lapsed.error, /lapsed/)

  const noCid = c.readNameResolve({
    ok: true,
    value: JSON.stringify({ name: "empty", lapsed: false, texts: {} }),
    error: "",
  }, "empty")
  assert.equal(noCid.ok, false)
  assert.match(noCid.error, /no cid record/)

  assert.equal(c.resolveFetchedFilename("book.pdf", "application/pdf", ""), "book.pdf")
  assert.equal(c.resolveFetchedFilename("", "application/epub+zip", "pride"), "pride.epub")
  assert.equal(c.resolveFetchedFilename("notes", "text/markdown; charset=utf-8", ""), "notes.md")
  assert.equal(c.resolveFetchedFilename("script.exe", "application/octet-stream", ""), "")
  assert.equal(c.sniffExtension("%PDF-1.7\n"), "pdf")
  assert.equal(c.sniffExtension("PK\x03\x04epub"), "epub")
  assert.equal(c.sniffExtension("Hello plain book\n"), "txt")
  assert.equal(c.sniffExtension("ID3audio"), "")
  assert.equal(c.sniffExtension("OggS...."), "")
})

test("hidden cards keep title and author for Dashboard rows", () => {
  let raw = c.addHiddenCard("", { cid: river.cid, title: "River", author: "Nia" })
  const listed = c.readHiddenCards(raw)
  assert.equal(listed.length, 1)
  assert.equal(listed[0].cid, river.cid)
  assert.equal(listed[0].title, "River")
  assert.equal(listed[0].author, "Nia")
  raw = c.addHiddenCard(raw, { cid: river.cid, title: "River again", author: "Nia" })
  assert.equal(c.readHiddenCards(raw).length, 1)
  raw = c.removeHiddenCard(raw, river.cid)
  same(c.readHiddenCards(raw), [])
})

test("kept works store cleans, dedupes by CID, removes, and survives serialization", () => {
  let raw = ""
  same(c.readKept(raw), [])
  assert.equal(c.isKeptCid(raw, river.cid), false)

  raw = c.addKept(raw, { ...river, source: "/Users/me/secret.txt", mine: true })
  assert.equal(c.isKeptCid(raw, river.cid), true)
  const list1 = c.readKept(raw)
  assert.equal(list1.length, 1)
  assert.equal(list1[0].cid, river.cid)
  assert.equal(list1[0].mine, undefined)
  assert.equal(list1[0].source, undefined)

  // Adding the same CID again updates in place without duplicating and preserves earlier addedAt.
  raw = c.addKept(raw, { ...river, addedAt: river.addedAt + 5000 })
  const list2 = c.readKept(raw)
  assert.equal(list2.length, 1)
  assert.equal(list2[0].addedAt, river.addedAt)

  raw = c.addKept(raw, tide)
  assert.equal(c.readKept(raw).length, 2)
  assert.equal(c.isKeptCid(raw, tide.cid), true)

  raw = c.removeKept(raw, river.cid)
  assert.equal(c.isKeptCid(raw, river.cid), false)
  assert.equal(c.isKeptCid(raw, tide.cid), true)
  assert.equal(c.readKept(raw).length, 1)
})

test("the write guard blocks install paths on every platform", () => {
  // Single write guard: refuses view folder, Linux/macOS Basecamp plugins/ & modules/, and AppImage mounts.
  const viewDir = "/Users/alice/dev/parallel-shelf/src/qml"
  assert.equal(c.isForbiddenWritePath(viewDir + "/page-abc-0.png", viewDir), true)
  assert.equal(c.isForbiddenWritePath("file://" + viewDir + "/cover.png", viewDir), true)
  assert.equal(c.isForbiddenWritePath(viewDir + "/sub/../page-abc-0.png", viewDir), true)
  assert.equal(c.isForbiddenWritePath(viewDir, viewDir), true)

  // Linux user dir
  assert.equal(c.isForbiddenWritePath("/home/alice/.local/share/Logos/LogosBasecamp/plugins/parallel_shelf/page-0.png", ""), true)
  assert.equal(c.isForbiddenWritePath("/home/alice/.local/share/Logos/LogosBasecamp/plugins/parallel_shelf/qml/cover.png", ""), true)
  assert.equal(c.isForbiddenWritePath("/home/alice/.local/share/Logos/LogosBasecamp/modules/parallel_shelf_core/hold.pdf", ""), true)
  assert.equal(c.isForbiddenWritePath("/home/alice/.local/share/Logos/LogosBasecamp/module_data/../plugins/parallel_shelf/x.png", ""), true)

  // AppImage mount
  assert.equal(c.isForbiddenWritePath("/tmp/.mount_LogosB123/plugins/parallel_shelf/page-0.png", ""), true)
  assert.equal(c.isForbiddenWritePath("/tmp/.mount_LogosB123/usr/share/parallel_shelf/cover.png", ""), true)
  assert.equal(c.isForbiddenWritePath("/private/tmp/.mount_LogosB999/anything.pdf", ""), true)

  // macOS user dir and app bundle
  assert.equal(c.isForbiddenWritePath("/Users/alice/Library/Application Support/Logos/LogosBasecamp/plugins/parallel_shelf/page-0.png", ""), true)
  assert.equal(c.isForbiddenWritePath("/Users/alice/Library/Application Support/Logos/LogosBasecamp/plugins/parallel_shelf/qml/page-0.png", ""), true)
  assert.equal(c.isForbiddenWritePath("/Users/alice/Library/Application Support/Logos/LogosBasecamp/plugins/parallel_shelf/qml/parallel_shelf_v1.ini", ""), true)
  assert.equal(c.isForbiddenWritePath("/Users/ana/Library/Application Support/Logos/LogosBasecamp/plugins/parallel_shelf/qml/parallel-shelf.json", ""), true)
  assert.equal(c.isForbiddenWritePath("/Users/alice/Library/Application Support/Logos/LogosBasecamp/modules/parallel_shelf_core/x.dat", ""), true)
  assert.equal(c.isForbiddenWritePath("/Applications/LogosBasecamp.app/Contents/Resources/plugins/parallel_shelf/page-0.png", ""), true)

  // Allowed writable locations (module_data, caches, Downloads)
  assert.equal(c.isForbiddenWritePath("/home/alice/.local/share/Logos/LogosBasecamp/module_data/parallel_shelf_core/parallel-shelf/hold.pdf", viewDir), false)
  assert.equal(c.isForbiddenWritePath("/Users/alice/Library/Application Support/Logos/LogosBasecamp/module_data/parallel_shelf_core/parallel-shelf/page-0.png", viewDir), false)
  assert.equal(c.isForbiddenWritePath("/home/alice/.cache/Logos/LogosBasecamp/parallel-shelf/book.pdf", viewDir), false)
  assert.equal(c.isForbiddenWritePath("/Users/alice/Downloads/Parallel Shelf/book.pdf", viewDir), false)
})

test("catalogPointer puts own shared works first, F9 kept works second, then others within 50 works / 48 KiB", () => {
  const works = []
  // 5 old own shared works (addedAt 1..5)
  for (let i = 0; i < 5; i++) {
    works.push({
      id: "own" + i,
      title: "My Shared Book " + i,
      author: "Me",
      filename: "own-" + i + ".pdf",
      cid: "zDvOwn" + i,
      size: 1000 + i,
      addedAt: i + 1,
      mine: i < 3, // first 3 flagged via mine:true, last 2 via priority.ownCids
    })
  }
  // 5 old kept works (addedAt 10..14)
  for (let i = 0; i < 5; i++) {
    works.push({
      id: "kept" + i,
      title: "Kept Book " + i,
      author: "Friend",
      filename: "kept-" + i + ".pdf",
      cid: "zDvKept" + i,
      size: 2000 + i,
      addedAt: 10 + i,
      kept: i < 2, // first 2 via kept:true, last 3 via priority.keptCids
    })
  }
  // 80 newer works from other people (addedAt 100..179)
  for (let i = 0; i < 80; i++) {
    works.push({
      id: "other" + i,
      title: "Other Book " + i,
      author: "Other",
      filename: "other-" + i + ".pdf",
      cid: "zDvOther" + i,
      size: 3000 + i,
      addedAt: 100 + i,
    })
  }

  const msg = c.catalogPointer("zDvPriorityCat", works, {
    ownCids: { zDvOwn3: true, zDvOwn4: true },
    keptCids: ["zDvKept2", "zDvKept3", "zDvKept4"],
  })
  // Format remains backward compatible: pure ASCII, kind:"shelf", cid, works, no private flags.
  assert.match(msg, /^[\x00-\x7e]*$/)
  assert.ok(msg.length <= c.DELIVERY_BYTES_MAX)
  assert.equal(msg.indexOf('"mine"'), -1)
  assert.equal(msg.indexOf('"kept"'), -1)
  const rawObj = JSON.parse(msg)
  assert.equal(rawObj.kind, "shelf")
  assert.equal(rawObj.cid, "zDvPriorityCat")
  assert.equal(rawObj.works.length, c.DELIVERY_WORKS_MAX)

  const ann = c.readAnnouncement(msg)
  assert.equal(ann.cid, "zDvPriorityCat")
  assert.equal(ann.works.length, 50)
  const ids = new Set(ann.works.map((w) => w.id))
  for (let i = 0; i < 5; i++) {
    assert.ok(ids.has("own" + i), "own work " + i + " must be included")
    assert.ok(ids.has("kept" + i), "kept work " + i + " must be included")
  }
  // Remaining 40 slots go to the newest 40 others (other40..other79), not oldest others.
  assert.ok(ids.has("other79"))
  assert.ok(ids.has("other40"))
  assert.ok(!ids.has("other39"))
  assert.ok(!ids.has("other0"))

  // When own + kept exceed 50, own works win over kept works, and newest within each tier win.
  const manyOwnAndKept = []
  for (let i = 0; i < 40; i++) {
    manyOwnAndKept.push({
      id: "o" + i, title: "Own " + i, author: "Me", filename: "o" + i + ".pdf",
      cid: "zDvO" + i, size: 100, addedAt: i + 1, mine: true,
    })
  }
  for (let i = 0; i < 25; i++) {
    manyOwnAndKept.push({
      id: "k" + i, title: "Kept " + i, author: "Fr", filename: "k" + i + ".pdf",
      cid: "zDvK" + i, size: 100, addedAt: 100 + i, kept: true,
    })
  }
  for (let i = 0; i < 20; i++) {
    manyOwnAndKept.push({
      id: "x" + i, title: "Other " + i, author: "Ot", filename: "x" + i + ".pdf",
      cid: "zDvX" + i, size: 100, addedAt: 500 + i,
    })
  }
  const msg2 = c.catalogPointer("zDvOwnKeptCap", manyOwnAndKept)
  const ann2 = c.readAnnouncement(msg2)
  assert.equal(ann2.works.length, 50)
  const ids2 = new Set(ann2.works.map((w) => w.id))
  for (let i = 0; i < 40; i++) assert.ok(ids2.has("o" + i), "all 40 own works included")
  for (let i = 15; i < 25; i++) assert.ok(ids2.has("k" + i), "10 newest kept works included")
  assert.ok(!ids2.has("k14"), "older kept work dropped once 50 cap hit")
  assert.ok(!ids2.has("x19"), "other works dropped when own+kept fill all 50 slots")

  // Byte-size cap (48 KiB): own work with early addedAt still beats huge newer others.
  const heavy = [{
    id: "tinyown", title: "My Precious Book", author: "Me", filename: "mine.txt",
    cid: "zDvTinyOwn", size: 42, addedAt: 1, mine: true,
  }]
  for (let i = 0; i < 150; i++) {
    heavy.push({
      id: "big" + i,
      title: ("Long Title " + i + " " + "A".repeat(80)).slice(0, 80),
      author: ("Long Author " + i + " " + "B".repeat(80)).slice(0, 80),
      filename: "very-long-book-filename-" + i + "-" + "c".repeat(120) + ".pdf",
      cid: "zDvHeavyCid" + i + "x".repeat(60),
      size: 999999,
      addedAt: 1000 + i,
    })
  }
  const msg3 = c.catalogPointer("zDvByteCap", heavy)
  assert.ok(msg3.length <= c.DELIVERY_BYTES_MAX)
  const ann3 = c.readAnnouncement(msg3)
  assert.ok(ann3.works.some((w) => w.id === "tinyown"), "own book kept under 48 KiB cap")

  // eventPayload recognizes Delivery messageError plain objects.
  const errObj = { messageHash: "0xabc", kind: "NotPropagated", error: "not propagated" }
  same(c.eventPayload(errObj), errObj)
})

test("merge keeps mine:true across incoming catalogs with the same CID and promotes trusted local shares", () => {
  const own = {
    id: "own-1",
    title: "Farewell to Westphalia Foss Edition",
    author: "Jarrad Hope and Peter Ludlow",
    filename: "farewell-to-westphalia-foss-edition.pdf",
    cid: "zDvSameFarewell",
    size: 2276462,
    addedAt: 200,
    mine: true,
  }
  const remoteSameCid = {
    id: "remote-1",
    title: "Farewell to Westphalia Foss Edition",
    author: "Someone Else",
    filename: "farewell-to-westphalia-foss-edition.pdf",
    cid: "zDvSameFarewell",
    size: 2276462,
    addedAt: 100,
  }
  const remoteOther = {
    id: "remote-2",
    title: "Farewell to Westphalia Foss Edition",
    author: "Another Copy",
    filename: "farewell-to-westphalia-foss-edition.pdf",
    cid: "zDvOtherFarewell",
    size: 2276462,
    addedAt: 150,
  }

  // Merging remote catalogs into local shelf never clears mine:true (default or explicit false).
  const mergedDefault = c.merge([own], [remoteSameCid, remoteOther])
  assert.equal(mergedDefault.length, 2)
  const ownAfterDefault = mergedDefault.find((w) => w.cid === "zDvSameFarewell")
  assert.equal(ownAfterDefault.mine, true)
  assert.equal(ownAfterDefault.addedAt, 100)
  assert.equal(mergedDefault.find((w) => w.cid === "zDvOtherFarewell").mine, undefined)

  const mergedExplicitFalse = c.merge([own], [remoteSameCid, remoteOther], false)
  assert.equal(mergedExplicitFalse.find((w) => w.cid === "zDvSameFarewell").mine, true)
  assert.equal(mergedExplicitFalse.find((w) => w.cid === "zDvOtherFarewell").mine, undefined)

  // Remote catalog already on shelf + trusted local work with same CID upgrades to mine:true.
  const promoted = c.merge([remoteSameCid, remoteOther], [own], true)
  assert.equal(promoted.length, 2)
  assert.equal(promoted.find((w) => w.cid === "zDvSameFarewell").mine, true)
  assert.equal(promoted.find((w) => w.cid === "zDvOtherFarewell").mine, undefined)

  // Untrusted remote catalog still cannot forge mine:true on another CID.
  const forged = { ...remoteOther, mine: true, source: "/etc/passwd" }
  const safe = c.merge([own], [forged])
  const otherEntry = safe.find((w) => w.cid === "zDvOtherFarewell")
  assert.equal(otherEntry.mine, undefined)
  assert.equal(otherEntry.source, undefined)

  // keepShare upgrades an existing remote/kept entry with the same CID to mine:true without kept.
  const existingKept = { ...remoteSameCid, kept: true }
  const afterShare = c.keepShare([existingKept, remoteOther], own)
  const sharedEntry = afterShare.find((w) => w.cid === "zDvSameFarewell")
  assert.equal(sharedEntry.mine, true)
  assert.equal(sharedEntry.kept, undefined)

  // removeWithdrawn un-hides a CID if the user re-shares it later.
  const w1 = c.addWithdrawn("", "zDvSameFarewell")
  assert.equal(c.isWithdrawn(w1, "zDvSameFarewell"), true)
  const w2 = c.removeWithdrawn(w1, "zDvSameFarewell")
  assert.equal(c.isWithdrawn(w2, "zDvSameFarewell"), false)
})

test("incoming inbox item validation reuses classifyAddInput rules", () => {
  const lezCid = "zz3MgqSM57Y167qWgdmpmtomg2zAiBd3uhVXBfaiUNC3NKHyZLjC2"
  const storageCid = "zDvZRwzkzrrYB6sS1rRpRLt4gBhc1pWoyTSjkfszfmj1seaYYLCZ"
  const qmCid = "QmYwAPJzv5CZsnA625s3Xf2nemtYgPpHdWEz79ojWnPbdG"
  const bafCid = "bafybeigdyrzt5sfp7udm7hu76uh7y26nf3efuylqabf3oclgtqy55fbzdi"

  // Empty inbox reply
  same(c.readIncomingItem({ ok: true, value: { empty: true } }),
       { ok: true, empty: true, invalid: false, item: null })
  same(c.readIncomingItem({ ok: true, value: JSON.stringify({ empty: true }) }),
       { ok: true, empty: true, invalid: false, item: null })

  // Valid LNS name (with lns://, uppercase, bare, or .lns) -> canonical lns://<name>
  same(c.readIncomingItem({ ok: true, value: { source: "lns://lan-03", title: "  LAN\t03  ", queued_at: 1001 } }),
       { ok: true, empty: false, invalid: false, item: { source: "lns://lan-03", title: "LAN 03", kind: "name", queued_at: 1001 } })
  same(c.readIncomingItem({ ok: true, value: { source: "  farewell-to-westphalia-foss-ed  ", title: "Farewell", queued_at: 1002 } }),
       { ok: true, empty: false, invalid: false, item: { source: "lns://farewell-to-westphalia-foss-ed", title: "Farewell", kind: "name", queued_at: 1002 } })
  same(c.readIncomingItem({ ok: true, value: { source: "LAN-03.lns", title: "x".repeat(120), queued_at: 1003 } }),
       { ok: true, empty: false, invalid: false, item: { source: "lns://lan-03", title: "x".repeat(80), kind: "name", queued_at: 1003 } })

  // Valid lez-chunk and Logos Storage CIDs
  same(c.readIncomingItem({ ok: true, value: { source: lezCid, title: "Magazine", queued_at: 1004 } }),
       { ok: true, empty: false, invalid: false, item: { source: lezCid, title: "Magazine", kind: "lez", queued_at: 1004 } })
  same(c.readIncomingItem({ ok: true, value: { source: storageCid, title: "", queued_at: 1005 } }),
       { ok: true, empty: false, invalid: false, item: { source: storageCid, title: "", kind: "storage", queued_at: 1005 } })
  same(c.readIncomingItem({ ok: true, value: { source: qmCid, title: "Qm Book", queued_at: 1006 } }),
       { ok: true, empty: false, invalid: false, item: { source: qmCid, title: "Qm Book", kind: "storage", queued_at: 1006 } })
  same(c.readIncomingItem({ ok: true, value: { source: bafCid, title: "Baf Book", queued_at: 1007 } }),
       { ok: true, empty: false, invalid: false, item: { source: bafCid, title: "Baf Book", kind: "storage", queued_at: 1007 } })

  // Bad / invalid sources refused (same rules as classifyAddInput)
  const badSources = [
    "", "   ", "https://example.com/a.pdf", "file:///etc/passwd", "/etc/passwd",
    "bad name!", "lns://bad_name", "lns://", "lns://lan-03/sub.pdf", "-leading", "trailing-",
    "a".repeat(65), "cid://" + lezCid, "z" + "0".repeat(65), "zz3_short"
  ]
  for (const bad of badSources) {
    const res = c.readIncomingItem({ ok: true, value: { source: bad, title: "Bad", queued_at: 2000 } })
    assert.equal(res.ok, false, `expected bad source rejected: ${bad}`)
    assert.equal(res.invalid, true, `expected invalid flag for: ${bad}`)
    assert.equal(res.item, null)
  }

  // Core call error
  assert.equal(c.readIncomingItem({ ok: false, error: "timeout" }).ok, false)
})

test("incoming poller picks item and fills form, keeps item while form is open, and ignores bad items", () => {
  const lezCid = "zz3MgqSM57Y167qWgdmpmtomg2zAiBd3uhVXBfaiUNC3NKHyZLjC2"
  let visible = true
  let formOpen = false
  const queue = []
  const opened = []
  let takeCalls = 0
  let pendingTakeDone = null

  const poller = c.createIncomingPoller({
    isVisible: () => visible,
    isFormOpen: () => formOpen,
    callTake: (done) => {
      takeCalls++
      if (pendingTakeDone === "defer-async") {
        pendingTakeDone = done
        return
      }
      if (!queue.length) {
        done({ ok: true, value: { empty: true } })
        return
      }
      done({ ok: true, value: queue.shift() })
    },
    onItem: (item) => {
      formOpen = true
      opened.push({
        source: item.source,
        title: item.title,
        status: c.INCOMING_STATUS,
        fetched: item.source,
      })
    },
  })

  // 1. Poll picks a valid item, opens/fills form, sets "Sent from LNS Browser", starts fetch.
  queue.push({ source: "lns://lan-03", title: "lan-03", queued_at: 10 })
  assert.equal(poller.poll(), true)
  assert.equal(takeCalls, 1)
  assert.equal(formOpen, true)
  same(opened, [{ source: "lns://lan-03", title: "lan-03", status: "Sent from LNS Browser", fetched: "lns://lan-03" }])

  // 2. While the form is open, polling does not consume queued items.
  queue.push({ source: lezCid, title: "Second Magazine", queued_at: 20 })
  assert.equal(poller.poll(), false)
  assert.equal(takeCalls, 1)
  assert.equal(queue.length, 1)

  // 3. When the form closes, the next poll picks up the waiting item.
  formOpen = false
  assert.equal(poller.poll(), true)
  assert.equal(takeCalls, 2)
  assert.equal(opened.length, 2)
  assert.equal(opened[1].source, lezCid)
  assert.equal(opened[1].title, "Second Magazine")

  // 4. If the form opens WHILE takeIncoming is in flight, the item is kept (not dropped)
  //    and delivered once the form closes.
  formOpen = false
  pendingTakeDone = "defer-async"
  assert.equal(poller.poll(), true)
  assert.equal(poller.isInFlight(), true)
  // User opens Add form manually before takeIncoming replies:
  formOpen = true
  const finishTake = pendingTakeDone
  pendingTakeDone = null
  finishTake({ ok: true, value: { source: "lns://kept-work", title: "Kept Work", queued_at: 30 } })
  assert.equal(poller.isInFlight(), false)
  assert.equal(poller.hasDeferred(), true)
  assert.equal(opened.length, 2) // Not opened over the active form!
  // Still kept while form stays open:
  assert.equal(poller.poll(), false)
  assert.equal(poller.hasDeferred(), true)
  // Form closes -> delivered without dropping or making another IPC call:
  formOpen = false
  const callsBeforeDeliver = takeCalls
  assert.equal(poller.poll(), true)
  assert.equal(takeCalls, callsBeforeDeliver)
  assert.equal(poller.hasDeferred(), false)
  assert.equal(opened.length, 3)
  assert.equal(opened[2].source, "lns://kept-work")
  assert.equal(opened[2].title, "Kept Work")

  // 5. Bad item from inbox is ignored (form stays closed).
  formOpen = false
  queue.push({ source: "https://evil.example/malware.pdf", title: "Evil", queued_at: 40 })
  assert.equal(poller.poll(), true)
  assert.equal(formOpen, false)
  assert.equal(opened.length, 3)

  // 6. Hidden view does not poll.
  visible = false
  queue.push({ source: "lns://hidden-check", title: "Hidden", queued_at: 50 })
  assert.equal(poller.poll(), false)
  assert.equal(queue.length, 1)
  visible = true
  assert.equal(poller.poll(), true)
  assert.equal(opened.length, 4)
  assert.equal(opened[3].source, "lns://hidden-check")
})

test("a name the Names module is still reading is retried, not failed", () => {
  const r = c.readNameResolve({ ok: false, error: "still reading this name; this updates in a moment" }, "lan-03")
  assert.equal(r.ok, false)
  assert.equal(c.isNameStillLoading(r.error), true)
  assert.equal(c.isNameStillLoading("“lan-03” is not registered."), false)
  assert.equal(c.isNameStillLoading(""), false)
})

test("a work listed by its LEZ chunk CID is on LEZ only, and survives a catalog merge", () => {
  const lez = "zz3MgqSM53Bm3SjaFHfR6XYZQoHrdVLBfaVyaWrapvCCeN8TheXNY"
  assert.equal(c.validChainCid(lez), lez)
  const work = { id: "w1", title: "Local Area Network 03", filename: "lan-issue-03.pdf", cid: lez, chain: lez, name: "lan-03", size: 26598171 }
  assert.equal(c.isChainOnlyWork(work), true)
  assert.equal(c.isChainOnlyWork({ cid: "zDvZRwzm6KScUgCPz4h1m5Kf1qSQvYezRiNAq1qL", chain: lez }), false)
  assert.equal(c.isChainOnlyWork(null), false)
  const merged = c.merge([work], null, false)
  assert.equal(merged.length, 1)
  assert.equal(merged[0].cid, lez)
  assert.equal(merged[0].chain, lez)
  assert.equal(c.isChainOnlyWork(merged[0]), true)
})

test("fetchLezToDir replies: a verified file on disk, or a plain error", () => {
  const sha = "6814f64427f035faaf789ebe6e7754cd6d06f9b61cf250c4649b1d53036ae58a"
  const good = c.readLezFile({
    ok: true,
    value: {
      path: "/x/stage-1/lan-issue-03.pdf",
      sha256: sha.toUpperCase(),
      size: 26598171,
      filename: "lan-issue-03.pdf",
      contentType: "application/pdf",
      source: "LEZ",
    },
  })
  assert.equal(good.ok, true)
  assert.equal(good.sha256, sha)
  assert.equal(good.size, 26598171)
  assert.equal(good.contentType, "application/pdf")
  assert.equal(good.source, "LEZ")

  const checkFail = c.readLezFile({ ok: false, error: "This file failed its check on LEZ: Merkle root mismatch" })
  assert.equal(checkFail.ok, false)
  assert.equal(checkFail.error, "This file failed its check on LEZ: Merkle root mismatch")

  const timedOut = c.readLezFile({ ok: false, error: "timeout" })
  assert.equal(timedOut.ok, false)
  assert.equal(timedOut.error, c.LEZ_SLOW)

  assert.equal(c.readLezFile({ ok: true, value: { path: "relative.pdf", sha256: sha, size: 1 } }).ok, false)
  assert.equal(c.readLezFile({ ok: true, value: { path: "/a/../b.pdf", sha256: sha, size: 1 } }).ok, false)
  assert.equal(c.readLezFile({ ok: true, value: { path: "/x/a.pdf", sha256: "not-hex", size: 1 } }).ok, false)
  assert.equal(c.readLezFile({ ok: true, value: { path: "/x/a.pdf", sha256: sha, size: 0 } }).ok, false)
})

function oldReadAnnouncement(body) {
  const obj = JSON.parse(body)
  if (!obj || obj.kind !== "shelf" || typeof obj.cid !== "string") return null
  const listed = Array.isArray(obj.works) ? c.merge(obj.works, null, false) : []
  if (!obj.cid && !listed.length) return null
  return { cid: obj.cid, works: listed }
}

test("no message or book list can hold up the app", () => {
  const t0 = Date.now()
  const spaces = " ".repeat(200000)
  assert.equal(c.cleanText("a" + spaces + "b", 80), "a")
  assert.equal(c.cleanText(spaces + "River" + spaces, 80), "River")
  assert.equal(c.cleanText("  Slow \n\t River ", 80), "Slow River")
  assert.equal(c.cleanText("x ".repeat(100), 9), "x x x x x")

  // Take-backs nobody asked for: whose book it is comes first, the signature after.
  const ident = c.identityFromSeed(seedFor("flood-seed"))
  const one = c.retractEvent(ident, "zDvFlood", 2, 1000)
  const flood = Array.from({ length: 1000 }, (_, i) => ({ cid: "z" + i, pub: "p", sig: "s", seq: 2 }))
  const ann = c.readAnnouncement(JSON.stringify({ kind: "shelf", cid: "zDvCat",
    retracts: flood.concat(one), authored: flood }))
  assert.equal(ann.retracts.length, c.MESSAGE_ITEMS_MAX)
  assert.equal(ann.retracts.at(-1).cid, "zDvFlood", "the newest are the last ones")
  assert.equal(ann.authored.length, c.MESSAGE_ITEMS_MAX)
  assert.equal(c.readAnnouncement(JSON.stringify({ kind: "shelf", cid: "zDvCat", pad: spaces })), null)
  const never = () => assert.fail("no signature is checked")
  for (let i = 0; i < 300; i++) {
    assert.equal(c.settleRetract(one, [], [], "", never).does, "wait")
    assert.equal(c.settleRetract(one, [], [], "somebody else", never).does, "wait")
  }
  assert.equal(retractDoes(one, ident.pub), "goes")
  assert.ok(Date.now() - t0 < 2000, "took " + (Date.now() - t0) + " ms")
})

test("identity lives under module_data parallel-shelf, never plugins", () => {
  const app = "/Users/ana/Library/Application Support/LogosBasecamp/module_data/parallel_shelf_core"
  assert.equal(c.identityFilePath(app),
    app + "/parallel-shelf/publisher.json")
  assert.equal(c.signStateFilePath(app),
    app + "/parallel-shelf/catalog-sign.json")
  assert.equal(c.identityFilePath("/tmp"), "")
  const plugin = "/Users/ana/Library/Application Support/LogosBasecamp/plugins/parallel_shelf"
  assert.equal(c.identityFilePath(plugin), "")
  assert.equal(c.IDENTITY_FILE, "publisher.json")
})

test("signed announce and retract: verify, forge ignored, 0.3.6 still parses", () => {
  const ident = c.identityFromSeed(seedFor("ana-seed-1"))
  assert.ok(ident && ident.pub && ident.seed)
  const owned = c.ownPublished(ident, river.cid, 1)
  assert.equal(c.identityOwns(owned, river.cid), true)
  const msg = c.catalogPointer("zDvSignedCat", [river, tide], { ownCids: { [river.cid]: true } }, {
    identity: owned,
    ownedCids: { [river.cid]: true },
    retracts: [],
  })
  assert.match(msg, /^[\x00-\x7e]*$/)
  assert.ok(msg.length <= c.DELIVERY_BYTES_MAX)
  const old = oldReadAnnouncement(msg)
  assert.equal(old.cid, "zDvSignedCat")
  assert.equal(old.works.length, 2)
  assert.equal(old.retracts, undefined)

  const ann = c.readAnnouncement(msg)
  assert.equal(ann.cid, "zDvSignedCat")
  assert.equal(ann.pub, owned.pub)
  assert.ok(ann.authored.length >= 1)
  const pubs = verifiedPublishers(c, ann)
  assert.equal(pubs[river.cid], owned.pub)
  assert.equal(pubs[tide.cid], undefined)

  const retract = c.retractEvent(owned, river.cid, 2, 1000)
  assert.equal(retractIsReal(retract), true)
  const other = c.identityFromSeed(seedFor("ben-seed-1"))

  const forged = Object.assign({}, retract, { pub: other.pub })
  assert.equal(retractIsReal(forged), false)
  const unsigned = { kind: "shelf-retract", cid: river.cid, pub: owned.pub, seq: 2, ts: 1000, sig: "" }
  assert.equal(retractIsReal(unsigned), false)
  assert.equal(oldReadAnnouncement(c.retractDocument(retract)), null)

  assert.equal(retractDoes(retract, owned.pub), "goes")
  assert.equal(retractDoes(forged, owned.pub), "wait")
  assert.equal(retractDoes(unsigned, owned.pub), "bad")
  assert.equal(retractDoes(retract, ""), "wait")

  let retracted = c.addRetracted("[]", retract)
  const kept = c.filterRetracted([river, tide], retracted, { [river.cid]: true })
  assert.equal(kept.length, 2)
  const hidden = c.filterRetracted([river, tide], retracted, {})
  assert.equal(hidden.length, 1)
  assert.equal(hidden[0].cid, tide.cid)
  const relisted = c.uniqueCards(c.merge(hidden, [river]))
  assert.equal(relisted.length, 2)

  const jpeg = Buffer.from([
    0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46,
    0x49, 0x46, 0x00, 0x01, 0x01, 0x00, 0x00, 0x01,
    0x00, 0x01, 0x00, 0x00, 0xff, 0xd9, 0x00, 0x00,
  ])
  const jpegB64 = jpeg.toString("base64")
  const withCover = {
    ...river,
    cover: "zDvCoverCid",
    coverPng: jpegB64,
    mine: true,
  }
  const signedCover = c.catalogPointer("zDvSignedCover", [withCover], {
    ownCids: { [river.cid]: true },
  }, {
    identity: owned,
    ownedCids: { [river.cid]: true },
    retracts: [],
  })
  assert.ok(signedCover.length <= c.DELIVERY_BYTES_MAX)
  const coverAnn = c.readAnnouncement(signedCover)
  assert.equal(coverAnn.works[0].cover, "zDvCoverCid")
  assert.equal(coverAnn.works[0].coverPng, jpegB64)
  assert.equal(verifiedPublishers(c, coverAnn)[river.cid], owned.pub)

  const bigJpeg = Buffer.concat([jpeg.subarray(0, 22), Buffer.alloc(11000, 7), Buffer.from([0xff, 0xd9])])
  const bigB64 = bigJpeg.toString("base64")
  const many = Array.from({ length: 6 }, (_, i) => ({
    ...river,
    id: river.id + "-r" + i,
    cid: "zDvRotate" + i,
    title: "Rotate " + i,
    addedAt: river.addedAt + i,
    coverPng: bigB64,
    mine: true,
  }))
  const seen = new Set()
  for (let turn = 0; turn < 6; turn++) {
    const msg = c.catalogPointer("zDvRotateCat", many, { coverTurn: turn }, {
      identity: owned,
      ownedCids: {},
      retracts: [],
    })
    assert.ok(msg.length <= c.DELIVERY_BYTES_MAX)
    const ann = c.readAnnouncement(msg)
    assert.equal(ann.works.length, 6)
    const withPng = ann.works.filter((w) => w.coverPng)
    assert.ok(withPng.length >= 1 && withPng.length < 6)
    for (const w of withPng) seen.add(w.cid)
  }
  assert.equal(seen.size, 6)

  const withRetract = c.catalogPointer("zDvAfterStop", [tide], {}, {
    identity: owned,
    retracts: [retract],
  })
  const bundled = c.readAnnouncement(withRetract)
  assert.equal(bundled.retracts.length, 1)
  assert.equal(bundled.retracts[0].cid, river.cid)
  const oldBundled = oldReadAnnouncement(withRetract)
  assert.equal(oldBundled.works.length, 1)
  assert.equal(oldBundled.works[0].cid, tide.cid)
})

test("a take-back withdraws only what its own key shared", () => {
  const ana = c.identityFromSeed(seedFor("take-back-ana"))
  const eve = c.identityFromSeed(seedFor("take-back-eve"))
  const cid = river.cid
  const claim = (who, seq) => c.authoredClaims(c.readAnnouncement(c.catalogPointer("zDvC", [river], {},
    { identity: c.ownPublished(who, cid, seq), ownedCids: { [cid]: true }, retracts: [] })))[0]
  const back = (who, seq) => c.readRetract(c.retractEvent(who, cid, seq, 1000))
  const settle = (ev, claims, taken, known) => c.settleRetract(ev, claims, taken || [], known || "", isReal)
  const ana1 = claim(ana, 1)
  const eve1 = claim(eve, 1)

  // A stranger signs for Ana's book first, then takes it back: it stays, whatever came first.
  same(settle(back(eve, 2), [eve1, ana1]), { does: "stays", other: ana.pub })
  same(settle(back(eve, 2), [ana1, eve1]), { does: "stays", other: ana.pub })
  same(settle(back(eve, 2), [eve1], [], ana.pub), { does: "stays", other: ana.pub })
  // With only made-up claims for others it goes.
  const fake = Object.assign({}, ana1, { sig: eve1.sig })
  assert.equal(settle(back(eve, 2), [eve1, fake]).does, "goes")

  // When both took it back it goes, in either order.
  for (const [first, second] of [[ana, eve], [eve, ana]]) {
    const one = settle(back(first, 2), [ana1, eve1])
    assert.equal(one.does, "stays")
    let taken = c.addRetracted("[]", Object.assign({ up: true }, back(first, 2)))
    assert.equal(c.filterRetracted([river], taken, {}).length, 1)
    assert.equal(settle(back(second, 2), [ana1, eve1], c.readRetracted(taken), one.other).does, "goes")
    taken = c.addRetracted(taken, back(second, 2))
    assert.equal(c.filterRetracted([river], taken, {}).length, 0)
    assert.equal(c.sharedAgainBy(cid, [ana1, eve1], c.readRetracted(taken), isReal), "")
    // Shared again with a higher number: it is back, and the old take-back is old.
    const ana3 = claim(ana, 3)
    assert.equal(c.sharedAgainBy(cid, [ana1, ana3, eve1], c.readRetracted(taken), isReal), ana.pub)
    taken = c.bringBack(taken, cid, ana.pub)
    assert.equal(c.filterRetracted([river], taken, {}).length, 1)
    assert.equal(settle(back(ana, 2), [ana3], c.readRetracted(taken), ana.pub).does, "old")
    assert.equal(settle(back(ana, 4), [ana3, eve1], c.readRetracted(taken), ana.pub).does, "goes")
  }
  // A signature that cannot be checked now is asked for later.
  assert.equal(c.settleRetract(back(eve, 2), [eve1, ana1], [], "", () => undefined).does, "later")
  // One signature check when only its sharer ever listed the book.
  let checks = 0
  assert.equal(c.settleRetract(back(ana, 2), [ana1], [], "", (x) => { checks++; return isReal(x) }).does, "goes")
  assert.equal(checks, 1)
})

test("who shared a book is kept and passed on", () => {
  const ana = c.identityFromSeed(seedFor("pass-on-ana"))
  const ben = c.identityFromSeed(seedFor("pass-on-ben"))
  const books = Array.from({ length: 40 }, (_, i) => ({ ...river, id: "p" + i, cid: "zDvPass" + i, addedAt: 100 + i }))
  const heard = new Map()
  for (const w of books) {
    const said = c.readAnnouncement(c.catalogPointer("zDvC", [w], {},
      { identity: ana, ownedCids: { [w.cid]: true }, retracts: [] }))
    heard.set(w.cid, c.authoredClaims(said))
  }
  const known = (cid) => heard.get(cid) || []
  const passed = new Set()
  for (let turn = 0; turn < 3; turn++) {
    const msg = c.catalogPointer("zDvBen", books, { coverTurn: turn },
      { identity: ben, ownedCids: {}, retracts: [], heard: known })
    assert.ok(msg.length <= c.DELIVERY_BYTES_MAX)
    // An older app reads the same message and does not see these.
    assert.equal(JSON.parse(msg).authored, undefined)
    // The card may have changed on the way; what Ana signed has not.
    const ann = c.readAnnouncement(msg)
    ann.works.forEach((w) => { w.id = "other"; w.addedAt = 9 })
    const claims = c.authoredClaims(ann)
    assert.equal(claims.length, c.HEARD_SENT_MAX)
    for (const claim of claims) {
      assert.equal(claim.pub, ana.pub)
      assert.equal(isReal(claim), true)
      passed.add(claim.cid)
    }
  }
  assert.equal(passed.size, books.length, "every book gets its turn")

  // Kept on disk and read back; a made-up one is told by its signature.
  const doc = c.readJson(c.catalogDocument(books, c.heardClaims(books, known, c.HEARD_KEPT_MAX)))
  assert.equal(c.readCatalog(doc).length, books.length)
  const back = c.authoredClaims({ authored: c.readAuthored(doc.heard, c.HEARD_KEPT_MAX) })
  same(back.map((x) => x.text).sort(), books.map((w) => known(w.cid)[0].text).sort())
  same(verifiedPublishers(c, { authored: [{ ...doc.heard[0], pub: ben.pub }] }), {})
})

test("a later catalog list does not revive a retracted CID unless it is kept", () => {
  const ident = c.identityFromSeed(seedFor("ana-seed-relist"))
  const retract = c.retractEvent(ident, river.cid, 2, 1000)
  const retracted = c.addRetracted("[]", retract)
  const after = c.filterRetracted([river, tide], retracted, {})
  assert.equal(after.length, 1)
  assert.equal(after[0].cid, tide.cid)
  const incoming = [river, tide]
  const relisted = c.filterRetracted(c.uniqueCards(c.merge(after, incoming)), retracted, {})
  assert.equal(relisted.length, 1)
  assert.equal(relisted[0].cid, tide.cid)
  const keptStay = c.filterRetracted(c.uniqueCards(c.merge(after, incoming)), retracted, {
    [river.cid]: true,
  })
  assert.equal(keptStay.length, 2)
})

test("retroactive owned merge and claimWorks prove publisher after drop", () => {
  const ident = c.identityFromSeed(seedFor("ana-seed-retro"))
  const disk = c.ownPublished(ident, river.cid, 1)
  const memory = c.ownPublished(ident, tide.cid, 1)
  const merged = c.mergeOwnedIdentities(disk, memory)
  assert.equal(c.identityOwns(merged, river.cid), true)
  assert.equal(c.identityOwns(merged, tide.cid), true)
  const parsed = c.readIdentity(c.identityDocument(merged))
  assert.equal(c.identityOwns(parsed, river.cid), true)
  assert.equal(c.identityOwns(parsed, tide.cid), true)

  const other = c.identityFromSeed(seedFor("ben-seed-retro"))
  const mixed = c.mergeOwnedIdentities(disk, other)
  assert.equal(mixed.pub, disk.pub)
  assert.equal(c.identityOwns(mixed, river.cid), true)
  assert.equal(c.identityOwns(mixed, tide.cid), false)

  const owned = c.ownPublished(ident, river.cid, 1)
  const retract = c.retractEvent(owned, river.cid, 2, 1000)
  const msg = c.catalogPointer("zDvAfterStop", [tide], {}, {
    identity: owned,
    ownedCids: { [river.cid]: true },
    retracts: [retract],
    claimWorks: [{ cid: river.cid, id: river.id, addedAt: river.addedAt }],
  })
  const ann = c.readAnnouncement(msg)
  assert.equal(ann.retracts[0].cid, river.cid)
  const pubs = verifiedPublishers(c, ann)
  assert.equal(pubs[river.cid], owned.pub)
  assert.equal(retractDoes(ann.retracts[0], pubs[river.cid]), "goes")
  const old = oldReadAnnouncement(msg)
  assert.equal(old.works.length, 1)
  assert.equal(old.works[0].cid, tide.cid)
  assert.equal(old.retracts, undefined)

  const unsigned = c.catalogPointer("zDvNoClaim", [tide], {}, {
    identity: other,
    ownedCids: {},
    claimWorks: [{ cid: river.cid, id: river.id, addedAt: river.addedAt }],
  })
  const unsignedPubs = verifiedPublishers(c, c.readAnnouncement(unsigned))
  assert.equal(unsignedPubs[river.cid], undefined)
})


// TweetNaCl runs on the GUI thread (~130 ms per key, ~270 ms per sign or
// verify in Qt V4). Count the real Ed25519 calls a sandbox makes.
function countingSandbox() {
  const s = loadCatalog(true)
  const real = s.nacl.sign.detached
  const n = { signs: 0, checks: 0 }
  const counting = function (m, sk) { n.signs++; return real(m, sk) }
  counting.verify = function (m, sig, pk) { n.checks++; return real.verify(m, sig, pk) }
  s.nacl.sign.detached = counting
  return { s, n }
}

const memoWorks = Array.from({ length: 5 }, (_, i) => ({
  ...river, id: "m" + i, cid: "zDvMemo" + i, title: "Memo " + i, addedAt: 10 + i, mine: true,
}))

test("Ed25519 work happens once: signatures and checks are remembered, known publishers skipped", () => {
  const { s, n } = countingSandbox()
  let owned = s.identityFromSeed(seedFor("memo-seed"))
  for (const w of memoWorks) owned = s.ownPublished(owned, w.cid, 1)
  const opts = { identity: owned, ownedCids: {}, retracts: [] }
  const first = s.catalogPointer("zDvMemoCat", memoWorks, {}, opts)
  assert.equal(n.signs, 6)
  assert.equal(s.catalogPointer("zDvMemoCat", memoWorks, {}, opts), first)
  assert.equal(n.signs, 6)

  const ann = s.readAnnouncement(first)
  const pubs = verifiedPublishers(s, ann)
  assert.equal(Object.keys(pubs).length, 5)
  assert.equal(n.checks, 5)
  verifiedPublishers(s, ann)
  assert.equal(n.checks, 5)

  const forged = JSON.parse(first)
  forged.authored[0].sig = forged.authored[1].sig
  const bad = verifiedPublishers(s, s.readAnnouncement(JSON.stringify(forged)))
  assert.equal(bad[forged.authored[0].cid], undefined)
  assert.equal(Object.keys(bad).length, 4)
})

test("signatures survive a restart through the sign-state file, junk is ignored", () => {
  const { s } = countingSandbox()
  let owned = s.identityFromSeed(seedFor("memo-seed-2"))
  for (const w of memoWorks) owned = s.ownPublished(owned, w.cid, 1)
  const opts = { identity: owned, ownedCids: {}, retracts: [] }
  const first = s.catalogPointer("zDvMemoCat", memoWorks, {}, opts)
  const doc = s.signStateDocument("{}", "[]", "[]", s.cryptoSignedSnapshot(96))

  const { s: next, n } = countingSandbox()
  const state = next.readSignState(doc)
  assert.equal(next.cryptoRememberSigned(state.signed), 6)
  assert.equal(next.catalogPointer("zDvMemoCat", memoWorks, {}, opts), first)
  assert.equal(n.signs, 0)
  assert.equal(next.cryptoTakeSignedDirty(), false)

  assert.equal(next.cryptoRememberSigned({ x: "not-a-signature" }), 0)
  assert.equal(next.cryptoRememberSigned(null), 0)
  assert.equal(next.cryptoRememberSigned(["a"]), 0)
  same(next.readSignState(s.signStateDocument("{}", "[]", "[]")).signed, {})
  assert.doesNotMatch(s.signStateDocument("{}", "[]", "[]", {}), /signed/)
  assert.equal(Object.keys(s.cryptoSignedSnapshot(2)).length, 2)
})

test("a shrunk announce is signed once, over the CIDs it really lists", () => {
  const { s, n } = countingSandbox()
  const ident = s.identityFromSeed(seedFor("shrink-seed"))
  const works = Array.from({ length: 12 }, (_, i) => s.publicWork({
    id: "s" + i, title: "Shrink " + i, author: "A", filename: "s" + i + ".pdf",
    cid: "zDvShrink" + i, size: 10, addedAt: 100 + i,
  }))
  const text = s.signedPointerText({ kind: "shelf", cid: "zDvShrinkCat", works }, ident, { zDvShrink0: true }, [], 1500)
  assert.ok(text.length <= 1500)
  const obj = JSON.parse(text)
  assert.ok(obj.works.length > 0 && obj.works.length < 12)
  assert.equal(n.signs, 2, "the book of its own, and the list")
  assert.notEqual(obj.sig, s.ANNOUNCE_SIG_PLACEHOLDER)
  assert.equal(obj.sig.length, s.ANNOUNCE_SIG_PLACEHOLDER.length)
  const cids = obj.works.map((w) => w.cid)
  assert.equal(s.cryptoVerify(obj.pub, s.announceSignText(obj.pub, obj.cid, cids), obj.sig), true)
})

test("many books of your own with long titles still make a message that fits", () => {
  const ident = c.identityFromSeed(seedFor("long-titles"))
  const works = Array.from({ length: 50 }, (_, i) => ({
    id: "k" + i, title: i + " " + "Книга с длинным названием ".repeat(8), author: "Автор", size: 10, addedAt: 100 + i,
    filename: "книга с длинным именем файла ".repeat(4) + i + ".pdf", cid: "zDvLong" + i }))
  const owned = Object.fromEntries(works.slice(1).map((w) => [w.cid, true]))
  c.signLongTitles = () => c.catalogPointer("zDvC", works, { ownCids: owned }, { identity: ident, ownedCids: owned, retracts: [] })
  const text = vm.runInContext("signLongTitles()", c, { timeout: 60000 })
  assert.ok(text.length <= c.DELIVERY_BYTES_MAX)
  const got = JSON.parse(text)
  assert.ok(got.works.length > 20)
  same(got.authored.map((a) => a.cid), got.works.map((w) => w.cid), "each with its claim")
  assert.ok(got.works.some((w) => w.cid === "zDvLong49"), "the newest stays")
})

test("a list with nothing of your own in it does not carry your key", () => {
  const ident = c.identityFromSeed(seedFor("no-key-seed"))
  const opts = (owned, retracts) => ({ identity: ident, ownedCids: owned, retracts })
  const plain = JSON.parse(c.catalogPointer("zDvC", [river], {}, opts({}, [])))
  assert.equal(plain.works.length, 1)
  assert.equal(plain.pub, undefined)
  assert.equal(plain.sig, undefined)
  assert.equal(JSON.parse(c.catalogPointer("zDvC", [river], {}, opts({ [river.cid]: true }, []))).pub, ident.pub)
  assert.equal(JSON.parse(c.catalogPointer("zDvC", [river], {}, opts({}, [c.retractEvent(ident, "zDvGone", 2, 5)]))).pub, ident.pub)
})

test("b64encode matches standard base64 for every tail length and large input", () => {
  for (let len = 0; len < 40; len++) {
    const buf = Buffer.from(Array.from({ length: len }, (_, i) => (i * 37 + len) & 255))
    assert.equal(c.b64encode(buf.toString("latin1")), buf.toString("base64"))
  }
  const big = Buffer.alloc(300001).map((_, i) => (i * 131) & 255)
  assert.equal(c.b64encode(big.toString("latin1")), big.toString("base64"))
  assert.equal(c.b64decode(c.b64encode(big.toString("latin1"))), big.toString("latin1"))
  assert.equal(c.b64encode("\u0141\u00ff"), Buffer.from([0x41, 0xff]).toString("base64"))
})

test("cleanInlineCover checks only magic and length, with the same answers as a full decode", () => {
  const full = (raw) => {
    let s = String(raw || "").replace(/\s+/g, "")
    if (s.indexOf("data:image/png;base64,") === 0) s = s.substring(22)
    else if (s.indexOf("data:image/jpeg;base64,") === 0) s = s.substring(23)
    if (s.length < 32 || s.length > c.COVER_INLINE_MAX) return ""
    const bytes = c.b64decode(s)
    if (!c.isPng(bytes) && !c.isJpeg(bytes)) return ""
    if (bytes.length < 24 || bytes.length > c.COVER_PNG_MAX) return ""
    return s
  }
  const png = (n) => Buffer.concat([Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]), Buffer.alloc(Math.max(0, n - 8), 3)]).subarray(0, n)
  const jpg = (n) => Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(Math.max(0, n - 4), 9)]).subarray(0, n)
  const cases = []
  for (const n of [0, 3, 8, 23, 24, 25, 26, 27, 100, 11999, 12000, 12001, 12002])
    for (const make of [png, jpg]) {
      const b64 = make(n).toString("base64")
      cases.push(b64, b64.replace(/=+$/, ""), "data:image/png;base64," + b64, "data:image/jpeg;base64," + b64,
        b64.replace(/(.{60})/g, "$1\n"), b64.substring(0, 10) + "-_.*" + b64.substring(10), " " + b64 + " ")
    }
  cases.push("", null, undefined, "x".repeat(40), Buffer.from("GIF89a" + "z".repeat(40)).toString("base64"), "A".repeat(16001))
  for (const raw of cases) assert.equal(c.cleanInlineCover(raw), full(raw), String(raw).substring(0, 40))
})

test("warming claim signatures one at a time leaves only the list signature for the announce", () => {
  const { s, n } = countingSandbox()
  let owned = s.identityFromSeed(seedFor("warm-seed"))
  for (const w of memoWorks) owned = s.ownPublished(owned, w.cid, 1)
  const claim = { cid: "zDvWarmGone", id: "gone1", addedAt: 99 }
  owned = s.ownPublished(owned, claim.cid, 1)
  const texts = s.unsignedClaimTexts(owned, memoWorks, {}, [claim])
  assert.equal(texts.length, 6)
  for (const t of texts) s.cryptoSign(owned.seed, t)
  assert.equal(n.signs, 6)
  same(s.unsignedClaimTexts(owned, memoWorks, {}, [claim]), [])
  const msg = s.catalogPointer("zDvWarmCat", memoWorks, {}, {
    identity: owned, ownedCids: {}, retracts: [], claimWorks: [claim],
  })
  assert.equal(n.signs, 7)
  const ann = s.readAnnouncement(msg)
  assert.equal(ann.authored.length, 6)
  assert.equal(Object.keys(verifiedPublishers(s, ann)).length, 6)
  same(s.unsignedClaimTexts(null, memoWorks, {}, []), [])
})

test("freezeCidOrder appends an older catalog card at the end", () => {
  same(c.freezeCidOrder(["new"], ["old", "new"]), ["new", "old"])
})

test("freezeCidOrder never moves placed cards when add-time order changes", () => {
  same(c.freezeCidOrder(["a", "b", "c"], ["c", "a", "b"]), ["a", "b", "c"])
  same(c.freezeCidOrder(["a", "b", "c"], ["a", "c"]), ["a", "c"])
})

test("revealBatch waits for 3 ready covers, in slot order", () => {
  const order = ["a", "b", "c", "d", "e"]
  same(c.revealBatch(order, {}, { a: true, c: true }, {}, 3, false), [])
  same(c.revealBatch(order, {}, { a: true, c: true, e: true, d: true }, {}, 3, false), ["a", "c", "d"])
})

test("revealBatch never hands back already shown or failed cards", () => {
  const order = ["a", "b", "c", "d"]
  same(c.revealBatch(order, { a: true }, { a: true, b: true, c: true, d: true }, {}, 3, false), ["b", "c", "d"])
  same(c.revealBatch(order, {}, { a: true, b: true, d: true }, { c: true }, 3, false), ["a", "b", "d"])
})

test("revealBatch shows a short tail when nothing else is left, or when forced", () => {
  const order = ["a", "b", "c", "d"]
  same(c.revealBatch(order, { a: true, b: true }, { c: true, d: true }, {}, 3, false), ["c", "d"])
  same(c.revealBatch(order, {}, { b: true }, {}, 3, false), [])
  same(c.revealBatch(order, {}, { b: true }, {}, 3, true), ["b"])
  same(c.revealBatch(order, {}, {}, {}, 3, true), [])
})

test("warmCids preloads the next unrevealed covers and holds revealed ones until their card is ready", () => {
  const order = ["a", "b", "c", "d", "e"]
  same(c.warmCids(order, {}, {}, {}, 2), ["a", "b"])
  same(c.warmCids(order, { a: true }, {}, {}, 2), ["a", "b", "c"])
  same(c.warmCids(order, { a: true }, { a: true }, { b: true }, 2), ["c", "d"])
})

test("freezeWorkList keeps first-append order and appends newcomers", () => {
  const prev = [{ cid: "new", title: "New" }]
  const next = [{ cid: "old", title: "Old", addedAt: 1 }, { cid: "new", title: "New", addedAt: 9 }]
  const frozen = c.freezeWorkList(prev, next)
  assert.equal(frozen.map((w) => w.cid).join(","), "new,old")
})

test("free books helpers: DOI normalization, language tag, and core reply unwrapping", () => {
  // DOI normalization
  assert.equal(c.normalizeDoiInput("10.1038/Nature12373"), "10.1038/nature12373")
  assert.equal(c.normalizeDoiInput("  https://doi.org/10.1038/nature12373  "), "10.1038/nature12373")
  assert.equal(c.normalizeDoiInput("http://dx.doi.org/10.1145/12345.67890"), "10.1145/12345.67890")
  assert.equal(c.normalizeDoiInput("DOI: 10.48550/arXiv.2301.00001"), "10.48550/arxiv.2301.00001")
  assert.equal(c.normalizeDoiInput("not-a-doi"), "")
  assert.equal(c.normalizeDoiInput("10.12/too-short"), "")
  assert.equal(c.normalizeDoiInput("10.1038/has space"), "")
  assert.equal(c.normalizeDoiInput("10.1038/" + "a".repeat(300)), "")

  // Language tag shown only when not en
  assert.equal(c.showLanguageTag("en"), "")
  assert.equal(c.showLanguageTag("EN"), "")
  assert.equal(c.showLanguageTag(""), "")
  assert.equal(c.showLanguageTag("fr"), "fr")
  assert.equal(c.showLanguageTag("de"), "de")

  // freeCatalogStatus
  same(c.readFreeCatalogStatus({ ok: true, value: { have: true, rows: 78500, fetchedAt: 1700000000 } }),
       { ok: true, have: true, rows: 78500, fetchedAt: 1700000000, error: "" })
  assert.equal(c.readFreeCatalogStatus({ ok: false, error: "boom" }).ok, false)

  // freeCatalogUpdate
  same(c.readFreeCatalogUpdate({ ok: true, value: { rows: 78500, fetchedAt: 1700000100 } }),
       { ok: true, rows: 78500, fetchedAt: 1700000100, error: "" })
  assert.match(c.readFreeCatalogUpdate({ ok: false, error: "timeout" }).error, /did not answer/)

  // freeCatalogSearch
  const sr = c.readFreeCatalogSearch({
    ok: true,
    value: [
      { id: 1342, title: "Pride and Prejudice", authors: "Austen, Jane, 1775-1817", language: "en", issued: "1998-06-01" },
      { id: 0, title: "Bad id" },
      { id: 17489, title: "Les Misérables", authors: "Hugo, Victor", language: "fr", issued: "2006-01-01" },
    ],
  })
  assert.equal(sr.ok, true)
  assert.equal(sr.rows.length, 2)
  assert.equal(sr.rows[0].id, 1342)
  assert.equal(sr.rows[1].language, "fr")

  // openAccessByDoi
  const dr = c.readOpenAccessDoi({
    ok: true,
    value: {
      doi: "10.1038/nature12373",
      title: "A Paper",
      authors: "Alice Smith, Bob Jones",
      year: 2023,
      isOa: true,
      pdfUrls: ["https://example.org/a.pdf", "http://insecure.org/b.pdf", "https://example.org/a.pdf"],
      landingUrl: "https://doi.org/10.1038/nature12373",
    },
  })
  assert.equal(dr.ok, true)
  same(dr.paper.pdfUrls, ["https://example.org/a.pdf"])
  assert.equal(dr.paper.landingUrl, "https://doi.org/10.1038/nature12373")
  assert.equal(dr.paper.year, 2023)

  // openAccessSearch: papers as the lookup gives one, only those with a title and a copy to fetch
  const ps = c.readOpenAccessSearch({
    ok: true,
    value: [
      { doi: "10.1000/one", title: "First  paper", authors: "Ada Low", year: 1993, isOa: true,
        pdfUrls: ["https://example.org/one.pdf", "http://insecure.org/one.pdf"], landingUrl: "https://example.org/one" },
      { doi: "10.1000/two", title: "No copy", pdfUrls: [] },
      { doi: "10.1000/three", title: "", pdfUrls: ["https://example.org/three.pdf"] },
      { doi: "10.1000/four", title: "Only an insecure copy", pdfUrls: ["http://insecure.org/four.pdf"] },
      "not a paper",
      null,
    ],
  })
  assert.equal(ps.ok, true)
  assert.equal(ps.rows.length, 1)
  same(ps.rows[0], { doi: "10.1000/one", title: "First paper", authors: "Ada Low", year: 1993, isOa: true,
                     pdfUrls: ["https://example.org/one.pdf"], landingUrl: "https://example.org/one" })
  same(c.readOpenAccessSearch({ ok: true, value: [] }), { ok: true, rows: [], error: "" })
  assert.equal(c.readOpenAccessSearch({ ok: true, value: { results: [] } }).error, "Could not read the answer from OpenAlex.")
  assert.equal(c.readOpenAccessSearch({ ok: false, error: "parallel_shelf_core.openAccessSearch: no answer" }).error,
               "OpenAlex did not answer in time. Try again.")
  for (const older of ["no such method", "Method not found: openAccessSearch", "Not a call to the web.", "Invalid response"])
    assert.equal(c.readOpenAccessSearch({ ok: false, error: older }).error,
                 "Searching papers by name needs a newer Parallel Shelf. A paper's DOI still works.")
  assert.equal(c.readOpenAccessSearch({ ok: false, error: "OpenAlex gives each network about 100 free searches a day." }).error,
               "OpenAlex gives each network about 100 free searches a day.")
  assert.equal(c.readOpenAccessSearch(null).error, "Could not search OpenAlex.")

  // A core that went away in the middle of a call is no reason to give sounds up until the next start.
  assert.equal(c.isNoSuchMethodError("Method not found: playSound"), true)
  assert.equal(c.isNoSuchMethodError("Invalid response"), false)

  // readFreeBookFile: supports both size and bytes, and error landingUrl
  const sha = "6814f64427f035faaf789ebe6e7754cd6d06f9b61cf250c4649b1d53036ae58a"
  const fb = c.readFreeBookFile({
    ok: true,
    value: {
      path: "/x/stage-1/Pride and Prejudice - pg1342.epub",
      bytes: 123456,
      sha256: sha,
      filename: "Pride and Prejudice - pg1342.epub",
      contentType: "application/epub+zip",
      source: "Project Gutenberg",
    },
  })
  assert.equal(fb.ok, true)
  assert.equal(fb.size, 123456)
  assert.equal(fb.source, "Project Gutenberg")

  const notPdf = c.readFreeBookFile({
    ok: false,
    value: { landingUrl: "https://journal.example.org/article/123" },
    error: "This link gives a web page, not a PDF.",
  })
  assert.equal(notPdf.ok, false)
  assert.equal(notPdf.error, "This link gives a web page, not a PDF.")
  assert.equal(notPdf.landingUrl, "https://journal.example.org/article/123")

  assert.equal(c.readFreeBookFile({ ok: true, value: { path: "/a/../b.epub", bytes: 10, sha256: sha } }).ok, false)
  assert.equal(c.readFreeBookFile({ ok: true, value: { path: "/x/a.epub", bytes: c.FREE_BOOK_BYTES_MAX + 1, sha256: sha } }).ok, false)
})

test("dataDirOf: a staging folder is never remembered as the data folder", () => {
  const d = "/Users/x/Library/Application Support/Logos/LogosBasecamp/module_data/parallel_shelf_core/parallel-shelf"
  assert.equal(c.dataDirOf(d + "/parallel-shelf-stage-1797727572245-1"), d)
  assert.equal(c.dataDirOf(d + "/parallel-shelf-stage-1797727572245-1/"), d)
  assert.equal(c.dataDirOf(d), d)
  assert.equal(c.dataDirOf("/a/b/not-a-stage-folder"), "/a/b/not-a-stage-folder")
  assert.equal(c.dataDirOf(""), "")
})

test("inline covers of the same size get different cache keys", () => {
  // Same PNG header and IHDR (same width and height), different pictures.
  const head = Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    // IHDR: length, type, 13 bytes (400x600, 8-bit RGB), CRC; then the next chunk's length.
    Buffer.from("0000000d494844520000019000000258080200000012345678" + "00002000", "hex")
  ])
  const one = Buffer.concat([head, Buffer.from("first book's picture ".repeat(8))]).toString("base64")
  const two = Buffer.concat([head, Buffer.from("second book's picture".repeat(8))]).toString("base64")
  assert.equal(one.substring(0, 48), two.substring(0, 48), "the old 48-character key collides")
  const k1 = c.inlineCoverKey(one)
  const k2 = c.inlineCoverKey(two)
  assert.ok(k1.startsWith("coverpng:"))
  assert.notEqual(k1, k2)
  assert.equal(c.inlineCoverKey("data:image/png;base64," + one), k1, "data URL and bare base64 match")
  assert.equal(c.inlineCoverKey("not a picture"), "")
})

test("an all-white inline thumbnail counts as blank, a real picture does not", () => {
  const blank = readFileSync(new URL("./fixtures/blank-thumb.jpg", import.meta.url)).toString("base64")
  const real = readFileSync(new URL("./fixtures/real-thumb.jpg", import.meta.url)).toString("base64")
  assert.equal(c.inlineCoverLooksBlank(blank), true)
  assert.equal(c.inlineCoverLooksBlank(real), false)
  assert.equal(c.inlineCoverLooksBlank(""), false)
})

// A JPEG with a real SOF0 header (width x height) padded to `total` bytes.
// Only the header matters to the size checks.
function sizedJpeg(width, height, total) {
  const head = Buffer.from([
    0xff, 0xd8,
    0xff, 0xc0, 0x00, 0x11, 0x08, height >> 8, height & 255, width >> 8, width & 255,
    0x03, 0x01, 0x22, 0x00, 0x02, 0x11, 0x01, 0x03, 0x11, 0x01,
  ])
  const tail = Buffer.from([0xff, 0xd9])
  return Buffer.concat([head, Buffer.alloc(Math.max(0, total - head.length - tail.length), 0x55), tail])
}

// RGBA pixels, as Canvas getImageData().data gives them.
function pixels(width, height, paint) {
  const data = new Uint8ClampedArray(width * height * 4)
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const [r, g, b] = paint(x, y)
      const at = (y * width + x) * 4
      data[at] = r; data[at + 1] = g; data[at + 2] = b; data[at + 3] = 255
    }
  }
  return data
}

test("inline cover size comes from the JPEG or PNG header", () => {
  const jpeg = sizedJpeg(192, 284, 1491).toString("base64")
  same(c.inlineCoverSize(jpeg), { kind: "jpeg", width: 192, height: 284, bytes: 1491 })
  same(c.inlineCoverSize("data:image/jpeg;base64," + jpeg), { kind: "jpeg", width: 192, height: 284, bytes: 1491 })
  const png = Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    Buffer.from("0000000d4948445200000060000000900802000000", "hex"),
    Buffer.alloc(200, 1),
  ])
  same(c.inlineCoverSize(png.toString("base64")), { kind: "png", width: 96, height: 144, bytes: png.length })
  assert.equal(c.inlineCoverSize(""), null)
  assert.equal(c.inlineCoverSize(sizedJpeg(20, 20, 400).toString("base64")), null, "too small to judge")
  assert.equal(c.inlineCoverSize(Buffer.from("not a picture at all, just words").toString("base64")), null)
})

test("a small white thumbnail the size rule misses is still flagged for a pixel look", () => {
  // The real blank ones (Retina, 192 px wide) and the test one (1x, 96 px wide).
  const retinaBlank = sizedJpeg(192, 284, 1491).toString("base64")
  const smallBlank = sizedJpeg(96, 142, 867).toString("base64")
  assert.equal(c.inlineCoverLooksBlank(retinaBlank), true, "size rule flags the Retina blank")
  assert.equal(c.inlineCoverMaybeBlank(retinaBlank), true)
  assert.equal(c.inlineCoverLooksBlank(smallBlank), false, "size rule alone misses the 867-byte blank")
  assert.equal(c.inlineCoverMaybeBlank(smallBlank), true, "the first filter sends it to a pixel look")
  // The old fixture still counts as blank by size.
  const fixture = readFileSync(new URL("./fixtures/blank-thumb.jpg", import.meta.url)).toString("base64")
  assert.equal(c.inlineCoverLooksBlank(fixture), true)
  assert.equal(c.inlineCoverMaybeBlank(fixture), true)
  // A real picture at thumbnail size is too big for its size to be blank: no pixel look.
  const picture = sizedJpeg(192, 290, 9000).toString("base64")
  assert.equal(c.inlineCoverLooksBlank(picture), false)
  assert.equal(c.inlineCoverMaybeBlank(picture), false)
  const picture1x = sizedJpeg(96, 142, 4000).toString("base64")
  assert.equal(c.inlineCoverMaybeBlank(picture1x), false)
  assert.equal(c.inlineCoverMaybeBlank(""), false)
  assert.equal(c.inlineCoverMaybeBlank("not a picture"), false)
})

test("pixels: blank and near-white are blank; real dark and plain covers are pictures", () => {
  const w = 96
  const h = 142
  // Pure white.
  assert.equal(c.coverPixelVerdict(pixels(w, h, () => [255, 255, 255])), "blank")
  assert.equal(c.pixelsLookBlank(pixels(w, h, () => [255, 255, 255])), true)
  // Near-white: faint grey paper and a few stray JPEG specks.
  const nearWhite = pixels(w, h, (x, y) => ((x * 7 + y * 13) % 997 === 0 ? [90, 90, 90] : [242, 240, 238]))
  assert.equal(c.coverPixelVerdict(nearWhite), "blank")
  // A real dark cover: navy with a light title band.
  const dark = pixels(w, h, (x, y) => (y > 20 && y < 40 ? [230, 220, 200] : [20, 30, 70]))
  assert.equal(c.coverPixelVerdict(dark), "picture")
  assert.equal(c.pixelsLookBlank(dark), false)
  // A real plain cover: one flat colour, no picture at all (tiny as a JPEG).
  const flat = pixels(w, h, () => [176, 48, 40])
  assert.equal(c.coverPixelVerdict(flat), "picture")
  // A plain light-grey cover is not white either.
  assert.equal(c.coverPixelVerdict(pixels(w, h, () => [210, 210, 210])), "picture")
  // A plain white cover with only a title on it.
  const titled = pixels(w, h, (x, y) => (y >= 60 && y < 70 && x >= 10 && x < 86 && (x + y) % 3 ? [10, 10, 10] : [255, 255, 255]))
  assert.equal(c.coverPixelVerdict(titled), "picture")
  // Nothing to look at.
  assert.equal(c.coverPixelVerdict(null), "unknown")
  assert.equal(c.coverPixelVerdict([]), "unknown")
  // Plain arrays work too (QML hands over a CanvasPixelArray).
  assert.equal(c.coverPixelVerdict(Array.from(pixels(4, 4, () => [255, 255, 255]))), "blank")
})

test("pixels: a picture that did not draw is unknown, not blank", () => {
  const w = 48
  const h = 72
  const magenta = [255, 0, 255]
  // The canvas was filled magenta and nothing drew over it.
  assert.equal(c.coverPixelVerdict(pixels(w, h, () => magenta), magenta), "unknown")
  assert.equal(c.pixelsLookBlank(pixels(w, h, () => magenta), magenta), false)
  // A white picture drew over all of it: blank.
  assert.equal(c.coverPixelVerdict(pixels(w, h, () => [255, 255, 255]), magenta), "blank")
  // A real picture drew over it.
  assert.equal(c.coverPixelVerdict(pixels(w, h, (x) => (x < 24 ? [30, 60, 120] : [250, 250, 250])), magenta), "picture")
})

test("a blank small cover is never packed into an announcement", () => {
  const blank = sizedJpeg(192, 284, 1491).toString("base64")
  const real = sizedJpeg(192, 290, 9000).toString("base64")
  const blankWork = { ...river, id: "w1", cid: "zDvBlankCover", title: "Blank", coverPng: blank, mine: true }
  const realWork = { ...river, id: "w2", cid: "zDvRealCover", title: "Real", coverPng: real, mine: true, addedAt: 5 }
  const ann = c.readAnnouncement(c.catalogPointer("zDvCat", [blankWork, realWork], {}))
  const byCid = Object.fromEntries(ann.works.map((w) => [w.cid, w]))
  assert.equal(byCid.zDvBlankCover.coverPng, undefined, "the blank thumbnail stays home")
  assert.equal(byCid.zDvRealCover.coverPng, real, "a real thumbnail still rides along")
})

test("pixel verdicts: a white one the size rule missed is blank everywhere after a look", () => {
  const k = loadCatalog(true)
  const smallBlank = sizedJpeg(96, 142, 867).toString("base64")
  assert.equal(k.inlineCoverLooksBlank(smallBlank), false, "size alone misses it")
  assert.equal(k.inlineCoverNeedsPixelLook(smallBlank), true)
  assert.equal(k.inlineCoverPixelVerdict(smallBlank), "")
  k.rememberInlineCoverPixels(smallBlank, k.coverPixelVerdict(pixels(96, 142, () => [255, 255, 255])))
  assert.equal(k.inlineCoverPixelVerdict(smallBlank), "blank")
  assert.equal(k.inlineCoverLooksBlank(smallBlank), true, "the earlier answer is not reused")
  assert.equal(k.inlineCoverLooksBlank("data:image/jpeg;base64," + smallBlank), true)
  assert.equal(k.inlineCoverNeedsPixelLook(smallBlank), false, "looked at once is enough")
  // So it is never sent.
  const work = { ...river, id: "w1", cid: "zDvSmallBlank", coverPng: smallBlank, mine: true }
  const ann = k.readAnnouncement(k.catalogPointer("zDvCat", [work], {}))
  assert.equal(ann.works[0].coverPng, undefined)
})

test("pixel verdicts: a plain or dark cover the size rule calls blank is kept after a look", () => {
  const k = loadCatalog(true)
  // A flat red cover compresses as small as a white one.
  const plain = sizedJpeg(192, 284, 1400).toString("base64")
  assert.equal(k.inlineCoverLooksBlank(plain), true, "size alone calls it blank")
  assert.equal(k.inlineCoverNeedsPixelLook(plain), true, "size is only the first filter")
  k.rememberInlineCoverPixels(plain, k.coverPixelVerdict(pixels(48, 72, () => [176, 48, 40])))
  assert.equal(k.inlineCoverLooksBlank(plain), false, "its pixels say it is a picture")
  const dark = sizedJpeg(96, 142, 900).toString("base64")
  k.rememberInlineCoverPixels(dark, k.coverPixelVerdict(pixels(48, 72, (x, y) => (y < 10 ? [240, 240, 240] : [15, 15, 30]))))
  assert.equal(k.inlineCoverLooksBlank(dark), false)
  // A look that could not see the picture changes nothing, but is not repeated.
  const unseen = sizedJpeg(96, 142, 870).toString("base64")
  k.rememberInlineCoverPixels(unseen, "unknown")
  assert.equal(k.inlineCoverLooksBlank(unseen), false)
  assert.equal(k.inlineCoverNeedsPixelLook(unseen), false)
  assert.equal(k.inlineCoverPixelVerdict(unseen), "unknown")
  // Junk is ignored.
  k.rememberInlineCoverPixels("not a picture", "blank")
  k.rememberInlineCoverPixels(unseen, "maybe")
  assert.equal(k.inlineCoverPixelVerdict(unseen), "unknown")
  assert.equal(k.inlineCoverPixelVerdict(""), "")
})

test("a received blank thumbnail never takes the place of a real one", () => {
  const blank = sizedJpeg(192, 284, 1491).toString("base64")
  const real = sizedJpeg(192, 290, 9000).toString("base64")
  const book = { ...river, id: "w1", cid: "zDvShared", title: "Shared" }
  // A blank one first, a real one later: the real one wins.
  let merged = c.merge([], [{ ...book, coverPng: blank }])
  assert.equal(merged[0].coverPng, undefined, "a blank one is not kept")
  merged = c.merge([{ ...book, coverPng: blank }], [{ ...book, coverPng: real }])
  assert.equal(merged[0].coverPng, real, "a real one replaces a blank one")
  // A real one first: a later blank one does not replace it.
  merged = c.merge([{ ...book, coverPng: real }], [{ ...book, coverPng: blank }])
  assert.equal(merged[0].coverPng, real)
  // The same rules when a catalog is merged onto the shelf (0.3.17's indexed path).
  const onto = (shelf, listed) => c.mergeCatalogOnto(shelf, listed, c.shelfIndex(shelf))
  let r = onto([], [{ ...book, coverPng: blank }])
  assert.equal(r.list[0].coverPng, undefined, "a blank one is not kept")
  const withBlank = [{ ...book, coverPng: blank }]
  r = onto(withBlank, [{ ...book, coverPng: real }])
  assert.equal(r.changed, true)
  assert.equal(r.list[0].coverPng, real, "a real one replaces a blank one")
  assert.equal(c.catalogChangesNothing(c.shelfIndex(withBlank), [{ ...book, coverPng: blank }]), true,
    "a blank one again changes nothing")
  const withReal = [{ ...book, coverPng: real }]
  assert.equal(c.catalogChangesNothing(c.shelfIndex(withReal), [{ ...book, coverPng: blank }]), true)
  r = onto(withReal, [{ ...book, coverPng: blank }])
  assert.equal(r.changed, false)
  assert.equal(r.list[0].coverPng, real, "a later blank one does not replace a real one")
})

test("EPUB books stand after the PDFs, each group in its own order", () => {
  const list = [
    { cid: "a", filename: "a.epub" }, { cid: "b", filename: "b.pdf" },
    { cid: "c", filename: "c.EPUB" }, { cid: "d", filename: "d.pdf" }, { cid: "e", filename: "e.txt" },
  ]
  same(c.epubsLast(list).map((w) => w.cid), ["b", "d", "e", "a", "c"])
  same(c.epubsLast([]), [])
})

test("the same file under two CIDs shows once: held copy first, else the newest upload", () => {
  const old = { cid: "zOld", title: "Raymond Eric S The Cathedral", author: "x", filename: "Raymond_Bazaar.pdf", size: 976250, addedAt: 100 }
  const fresh = { cid: "zNew", title: "Eric S Raymond", author: "y", filename: "Raymond_Bazaar.pdf", size: 976250, addedAt: 200 }
  const other = { cid: "zOther", title: "Other", author: "z", filename: "other.pdf", size: 5, addedAt: 50 }
  const ana = () => "ana"
  same(c.dropSameFile([old, fresh, other], null, ana).map((w) => w.cid).sort(), ["zNew", "zOther"])
  // Of another sharer, or of nobody known: any list can copy a name and a size.
  same(c.dropSameFile([old, fresh], null, (w) => w.cid).length, 2)
  same(c.dropSameFile([old, fresh]).length, 2)
  // Held wins even when older.
  same(c.dropSameFile([old, fresh], (w) => w.cid === "zOld").map((w) => w.cid), ["zOld"])
  // Different size is a different file.
  same(c.dropSameFile([old, { ...fresh, size: 1 }]).length, 2)
})

test("a Parallel card with the same title as a held card stays off when a held test is given", () => {
  const mine = { cid: "zMine", title: "Farewell to Westphalia", author: "A", filename: "a.pdf", size: 1, addedAt: 2 }
  const theirs = { cid: "zTheirs", title: "Farewell to Westphalia", author: "A", filename: "b.pdf", size: 2, addedAt: 1 }
  same(c.uniqueCards([mine, theirs], (w) => w.cid === "zMine").map((w) => w.cid), ["zMine"])
})

test("warm list keeps only a few placed-but-unpainted cards when capped", () => {
  const order = Array.from({ length: 40 }, (_, i) => "c" + i)
  const revealed = {}
  for (let i = 0; i < 30; i++) revealed["c" + i] = true
  const got = c.warmCids(order, revealed, {}, {}, 3, 5)
  same(got, ["c0", "c1", "c2", "c3", "c4", "c30", "c31", "c32"])
  // Uncapped keeps every waiting card (old behaviour).
  same(c.warmCids(order, revealed, {}, {}, 3).length, 33)
})

test("a new identity takes only a 32-byte seed from the core, never a made-up one", () => {
  assert.equal(c.newIdentity(""), null)
  assert.equal(c.newIdentity(undefined), null)
  assert.equal(c.newIdentity("not base64 at all"), null)
  assert.equal(c.newIdentity(Buffer.alloc(16, 7).toString("base64")), null, "16 bytes refused")
  assert.equal(c.newIdentity(Buffer.alloc(33, 7).toString("base64")), null, "33 bytes refused")
  assert.equal(c.newIdentity("Date.now()|0.123|/Users/x"), null, "entropy text is not a seed")
  const seed = randomSeed()
  const ident = c.newIdentity(seed)
  assert.ok(ident && ident.pub, "a real seed makes a key")
  assert.equal(ident.secure, true)
  assert.equal(Buffer.from(ident.seed, "base64").length, 32)
  assert.equal(c.identityNeedsNewKey(ident), false)
  assert.equal(typeof c.cryptoMakeSeed, "undefined", "the old hash-of-entropy seed maker is gone")
  assert.equal(typeof sandbox.makeSeed, "undefined", "sign.js no longer makes seeds")
})

test("no code path makes key material from Math.random or the clock", () => {
  const sign = readFileSync(new URL("../src/qml/sign.js", import.meta.url), "utf8")
  const library = readFileSync(new URL("../src/qml/Library.qml", import.meta.url), "utf8")
  assert.doesNotMatch(sign, /Math\.random/, "sign.js")
  assert.doesNotMatch(sign, /function makeSeed/, "sign.js")
  // catalog.js: Math.random may appear only outside key and identity code.
  const fnAt = (text, at) => {
    const head = text.slice(0, at)
    const m = [...head.matchAll(/^function (\w+)\(/gm)].pop()
    return m ? m[1] : ""
  }
  for (const m of catalogText.matchAll(/Math\.random/g)) {
    const fn = fnAt(catalogText, m.index)
    const line = catalogText.slice(catalogText.lastIndexOf("\n", m.index) + 1, m.index)
    if (line.trim().startsWith("//")) continue // a comment about old keys
    assert.doesNotMatch(fn, /seed|ident|key|sign|crypto/i, "Math.random in " + fn)
  }
  // Library.qml: every new identity comes from the core's newSeed answer.
  assert.match(library, /call\("parallel_shelf_core", "newSeed", \[\]/)
  for (const m of library.matchAll(/Catalog\.(newIdentity|replaceIdentityKey)\(/g)) {
    const around = library.slice(Math.max(0, m.index - 600), m.index)
    assert.match(around, /"newSeed"/, "newIdentity is fed from newSeed")
  }
  const fns = [...library.matchAll(/function (ensurePublisherSync|requestSecureIdentity)\([^)]*\) \{[\s\S]*?\n    \}\n/g)]
  assert.equal(fns.length, 2)
  for (const f of fns) assert.doesNotMatch(f[0], /Math\.random|Date\.now\(\)\s*\+|makeSeed/)
})

test("an old key is replaced: books are re-signed with the new key, Stop sharing still retracts with the old", () => {
  // An install from before 0.3.14: its identity file has no `secure` flag.
  let old = c.identityFromSeed(seedFor("pre-0.3.14-key"))
  old = c.ownPublished(old, river.cid, 1)
  old = c.ownPublished(old, tide.cid, 2)
  const oldDoc = c.identityDocument(old)
  assert.equal(c.identityNeedsNewKey(oldDoc), true)

  const fresh = c.replaceIdentityKey(c.readIdentity(oldDoc), randomSeed())
  assert.ok(fresh && fresh.secure)
  assert.notEqual(fresh.pub, old.pub)
  assert.equal(c.identityOwns(fresh, river.cid), false, "books are claimed again by the app")
  assert.equal(c.retiredOwns(fresh, river.cid), true)
  assert.equal(c.retiredOwns(fresh, night.cid), false)

  // The file keeps the old key for retracts across restarts.
  const back = c.readIdentity(c.identityDocument(fresh))
  same(back.retired.map((r) => r.pub), [old.pub])
  assert.equal(back.secure, true)
  assert.equal(c.identityNeedsNewKey(back), false)

  // Re-signed announce: the new key claims the book; an app that never saw
  // the old key learns the new one.
  const claimed = c.ownPublished(back, river.cid, 1)
  const msg = c.catalogPointer("zDvRekeyCat", [river], { ownCids: { [river.cid]: true } },
    { identity: claimed, ownedCids: { [river.cid]: true }, retracts: [] })
  const ann = c.readAnnouncement(msg)
  same(verifiedPublishers(c, ann), { [river.cid]: claimed.pub })

  // Stop sharing: one retract per key. An app that learned the old key
  // accepts the old-key retract; one that learned the new key accepts the new.
  const now = Date.now()
  const oldEvents = c.retiredRetracts(claimed, river.cid, now)
  assert.equal(oldEvents.length, 1)
  assert.equal(oldEvents[0].pub, old.pub)
  assert.equal(retractIsReal(oldEvents[0]), true)
  const newEvent = c.retractEvent(claimed, river.cid, c.ownedSeq(claimed, river.cid) + 1, now)
  assert.equal(retractDoes(oldEvents[0], old.pub), "goes")
  assert.equal(retractDoes(newEvent, old.pub), "wait")
  assert.equal(retractDoes(newEvent, claimed.pub), "goes")
  assert.equal(retractDoes(oldEvents[0], claimed.pub), "wait")
  assert.equal(c.retiredRetracts(claimed, night.cid, now).length, 0, "no retract for a book the old key never shared")

  // Both ride the next announce, so apps that were offline still get them.
  const withRetracts = c.readAnnouncement(c.catalogPointer("zDvRekeyCat2", [], {},
    { identity: claimed, ownedCids: {}, retracts: oldEvents.concat([newEvent]) }))
  same(withRetracts.retracts.map((r) => r.pub), [old.pub, claimed.pub])
})

test("free batch selection enforces cap of 20, toggles cleanly, and preserves order", () => {
  assert.equal(c.FREE_BATCH_MAX, 20)
  let sel = []
  for (let i = 1; i <= 20; i++) {
    const res = c.toggleBatchSelection(sel, { id: i, title: "Book " + i, authors: "Author " + i })
    assert.equal(res.changed, true)
    assert.equal(res.capped, false)
    assert.equal(res.message, "")
    sel = res.selected
  }
  assert.equal(sel.length, 20)
  assert.equal(c.isBatchSelected(sel, 1), true)
  assert.equal(c.isBatchSelected(sel, "20"), true)
  assert.equal(c.isBatchSelected(sel, 21), false)

  // 21st book hits the cap with a plain message
  const over = c.toggleBatchSelection(sel, { id: 21, title: "Book 21", authors: "Author 21" })
  assert.equal(over.changed, false)
  assert.equal(over.capped, true)
  assert.equal(over.message, c.FREE_BATCH_CAP_MSG)
  assert.equal(over.selected.length, 20)

  // Unchecking works even when at the cap, and preserves order of remaining items
  const removed = c.toggleBatchSelection(sel, { id: 2, title: "Book 2" })
  assert.equal(removed.changed, true)
  assert.equal(removed.capped, false)
  assert.equal(removed.selected.length, 19)
  assert.equal(removed.selected[0].id, 1)
  assert.equal(removed.selected[1].id, 3)

  // Plan deduplicates and caps at 20
  const duped = Array.from({ length: 25 }, (_, i) => ({ id: i < 2 ? 1 : i, title: "T" + i }))
  const plan = c.createBatchGetPlan(duped)
  assert.equal(plan.items.length, 20)
  assert.equal(plan.capped, true)
  assert.equal(plan.items[0].id, 1)
  assert.equal(plan.items[1].id, 2)

  // Labels & progress strings
  assert.equal(c.batchGetButtonLabel(1), "Get 1 book")
  assert.equal(c.batchGetButtonLabel(5), "Get 5 books")
  assert.equal(c.batchShareButtonLabel(1), "Share 1 book")
  assert.equal(c.batchShareButtonLabel(3), "Share 3 books")
  assert.equal(c.batchProgressText("Getting", 2, 5, "Pride and Prejudice"), "Getting 2 of 5: Pride and Prejudice…")
  assert.equal(c.batchProgressText("Sharing", 2, 5, ""), "Sharing 2 of 5…")
})

test("batch get state machine advances sequentially and skips failed books without stopping", () => {
  const plan = c.createBatchGetPlan([
    { id: 10, title: "First", authors: "A" },
    { id: 20, title: "Broken", authors: "B" },
    { id: 30, title: "Third", authors: "C" },
  ])
  let st = c.createBatchGetState(plan.items)
  assert.equal(st.index, 0)

  st = c.recordBatchGetResult(st, true, { path: "/data/stage-1/first.epub", size: 1000, title: "First", author: "A" })
  assert.equal(st.index, 1)
  assert.equal(st.done, false)
  assert.equal(st.fetched.length, 1)

  // Second fails: recorded in errors, does not stop the batch
  st = c.recordBatchGetResult(st, false, { error: "Could not reach Project Gutenberg." })
  assert.equal(st.index, 2)
  assert.equal(st.done, false)
  assert.equal(st.fetched.length, 1)
  assert.equal(st.errors["20"], "Could not reach Project Gutenberg.")

  // Third still succeeds
  st = c.recordBatchGetResult(st, true, { path: "/data/stage-3/third.epub", size: 2000, title: "Third", author: "C" })
  assert.equal(st.index, 3)
  assert.equal(st.done, true)
  assert.equal(st.fetched.length, 2)
  same(st.fetched.map((x) => x.id), [10, 30])
  assert.equal(st.fetched[0].status, "ready")
  assert.equal(st.fetched[1].status, "ready")
})

test("review list handles retry-only-failed, removal discard, and Cancel unshared paths", () => {
  const items = [
    { key: "1", path: "/data/stage-1/a.epub", title: "A", author: "AA", status: "shared", error: "" },
    { key: "2", path: "/data/stage-2/b.epub", title: "B", author: "BB", status: "failed", error: "Logos Storage did not answer." },
    { key: "3", path: "/data/stage-3/c.epub", title: "C", author: "CC", status: "ready", error: "" },
  ]

  // Normal share skips already-shared items
  same(c.reviewItemsToShare(items, false).map((j) => j.rowIndex), [1, 2])
  // Retry-only-failed selects ONLY failed rows and reuses their staged path
  const retry = c.reviewItemsToShare(items, true)
  same(retry, [{ rowIndex: 1, title: "B", author: "BB", path: "/data/stage-2/b.epub" }])

  // Cancel collects only unshared staged paths (never shared ones)
  same(c.unsharedStagedPaths(items), ["/data/stage-2/b.epub", "/data/stage-3/c.epub"])

  // Removing an unshared row yields its discardPath; removing a shared row never discards
  const rmUnshared = c.removeReviewItem(items, 2)
  assert.equal(rmUnshared.items.length, 2)
  assert.equal(rmUnshared.discardPath, "/data/stage-3/c.epub")
  const rmShared = c.removeReviewItem(items, 0)
  assert.equal(rmShared.discardPath, "")

  // Counts
  same(c.batchShareCounts(items), { total: 3, shared: 1, failed: 1, pending: 1, sharing: 0, already: 0, allShared: false })
  same(c.batchShareCounts([{ status: "shared" }, { status: "shared" }]),
       { total: 2, shared: 2, failed: 0, pending: 0, sharing: 0, already: 0, allShared: true })
})

test("a book already on the shelf ends its batch row as done, not failed", () => {
  assert.equal(c.batchRowStatusFor(true, ""), "shared")
  assert.equal(c.batchRowStatusFor(false, c.ALREADY_ON_SHELF), "already")
  assert.equal(c.batchRowStatusFor(false, "Logos Storage did not answer. Try again."), "failed")
  const items = [
    { key: "1", path: "/data/stage-1/a.epub", title: "A", status: "shared" },
    { key: "2", path: "/data/stage-2/b.epub", title: "B", status: "already", error: c.ALREADY_ON_SHELF },
  ]
  // Nothing left to share: Done, no Try again
  same(c.batchShareCounts(items), { total: 2, shared: 1, failed: 0, pending: 0, sharing: 0, already: 1, allShared: true })
  same(c.reviewItemsToShare(items, false), [])
  same(c.reviewItemsToShare(items, true), [])
  // Its duplicate download is deleted on Done/Cancel
  same(c.unsharedStagedPaths(items), ["/data/stage-2/b.epub"])
})

test("parseDoiLines accepts one DOI per line, deduplicates, flags invalid lines, and caps at 20", () => {
  const parsed = c.parseDoiLines("  https://doi.org/10.1038/a1 \n\n10.1038/A1\nnot-a-doi\n10.1145/b2\n")
  assert.equal(parsed.capped, false)
  assert.equal(parsed.entries.length, 3)
  same(parsed.entries[0], { raw: "https://doi.org/10.1038/a1", doi: "10.1038/a1", valid: true })
  same(parsed.entries[1], { raw: "not-a-doi", doi: "", valid: false })
  same(parsed.entries[2], { raw: "10.1145/b2", doi: "10.1145/b2", valid: true })

  const many = Array.from({ length: 25 }, (_, i) => "10.1038/paper" + i).join("\n")
  const capped = c.parseDoiLines(many)
  assert.equal(capped.capped, true)
  assert.equal(capped.entries.length, 20)
  assert.match(capped.message, /20/)
})

test("background Storage pacing: no lookups while sharing, single in-flight slot even after Shelf timeout, and backoff up to 10 min", () => {
  // Exponential backoff doubles from 30s and caps at 10 minutes (600000 ms)
  assert.equal(c.bgRetryBackoffMs(1), 30000)
  assert.equal(c.bgRetryBackoffMs(2), 60000)
  assert.equal(c.bgRetryBackoffMs(3), 120000)
  assert.equal(c.bgRetryBackoffMs(4), 240000)
  assert.equal(c.bgRetryBackoffMs(5), 480000)
  assert.equal(c.bgRetryBackoffMs(6), 600000)
  assert.equal(c.bgRetryBackoffMs(12), 600000)

  // No background lookup or size check while sharing
  assert.equal(c.canStartBackgroundStorage({ storageRunning: true, shareActive: true, hasJob: false, bgSlot: null, now: 1000 }), false)
  assert.equal(c.canStartBackgroundStorage({ storageRunning: true, shareActive: false, hasJob: false, bgSlot: null, now: 1000 }), true)
  assert.equal(c.canStartBackgroundStorage({ storageRunning: false, shareActive: false, hasJob: false, bgSlot: null, now: 1000 }), false)
  assert.equal(c.canStartBackgroundStorage({ storageRunning: true, shareActive: false, hasJob: true, bgSlot: null, now: 1000 }), false)
  assert.equal(c.canStartBackgroundCheck({ shareActive: true }), false)
  assert.equal(c.canStartBackgroundCheck({ shareActive: false }), true)

  // Stale in-flight slot (Shelf stopped waiting at t=15s, Storage may still run until t=120s) blocks any new bg lookup
  const timedOutSlot = { cid: "zDvSlow", kind: "manifest", startedAt: 1000, timedOut: true, holdUntil: 121000 }
  assert.equal(c.isBgSlotBusy(timedOutSlot, 16000), true)
  assert.equal(c.canStartBackgroundStorage({ storageRunning: true, shareActive: false, hasJob: false, bgSlot: timedOutSlot, now: 35000 }), false)
  assert.equal(c.canStartBackgroundStorage({ storageRunning: true, shareActive: false, hasJob: false, bgSlot: timedOutSlot, now: 121000 }), true)

  // pickDueBgRetry skips backed-off CIDs and picks due ones, reporting expired CIDs
  const records = {
    zDvSlow: { tries: 2, nextAt: 90000 },
    zDvDone: { tries: 12, nextAt: 0 },
    zDvReady: { tries: 1, nextAt: 40000 },
    zDvFresh: { tries: 0, nextAt: 0 },
  }
  const pick1 = c.pickDueBgRetry(records, 50000, 12)
  assert.equal(pick1.cid, "zDvFresh")
  same(pick1.expired, ["zDvDone"])
  const pick2 = c.pickDueBgRetry({ zDvSlow: records.zDvSlow, zDvReady: records.zDvReady }, 50000, 12)
  assert.equal(pick2.cid, "zDvReady")
  const pickNone = c.pickDueBgRetry({ zDvSlow: records.zDvSlow }, 50000, 12)
  assert.equal(pickNone.cid, "")

  // Share watchdog uses longer wait limit before Storage accepts upload, normal limit after
  assert.equal(c.shareWatchIntervalMs("waiting", 60000, 180000), 180000)
  assert.equal(c.shareWatchIntervalMs("upload", 60000, 180000), 60000)
  assert.equal(c.shareWatchIntervalMs("waiting", 400, 180000), 180000)
  assert.equal(c.shareWatchIntervalMs("upload", 400, 180000), 400)
})

test("Internet Archive rows, covers, cutoff and credit line", () => {
  assert.equal(c.iaCutoffYear(new Date(2026, 5, 1)), 1930)
  assert.equal(c.iaCutoffYear(new Date(2031, 0, 1)), 1935)
  assert.equal(c.iaCreditLine(1930),
    "Books from the Internet Archive (archive.org). Only books published 1930 or earlier that are free to download.")
  assert.match(c.iaCreditLine(), /published \d{4} or earlier/)
  assert.equal(c.FREE_IA_SOURCE, "Internet Archive")

  assert.equal(c.isArchiveId("prideprejudice00aust"), true)
  assert.equal(c.isArchiveId("bwb_KS-179-237"), true)
  assert.equal(c.isArchiveId("a".repeat(100)), true)
  assert.equal(c.isArchiveId("a".repeat(101)), false)
  assert.equal(c.isArchiveId("../etc"), false)
  assert.equal(c.isArchiveId(".."), false)
  assert.equal(c.isArchiveId("a b"), false)
  assert.equal(c.isArchiveId(1342), false)

  // The core answer for the saved "pride and prejudice" search (tests/fixtures/ia/search-pride.json).
  const sr = c.readIaSearch({
    ok: true,
    value: [
      { id: "prideprejudice00aust", title: "Pride and prejudice", authors: "Austen, Jane, 1775-1817; Thomson, Hugh, 1860-1920, ill", year: 1894, language: "eng", downloads: 322410 },
      { id: "../etc", title: "Bad id" },
      { id: 1342, title: "Number id" },
      { id: "prideprejudice00aust", title: "Duplicate" },
      { id: "notitle", title: "" },
      { id: "prideprejudiceno00austuoft", title: "Pride and prejudice : a novel", authors: "Austen, Jane, 1775-1817", year: "1833", language: "eng", downloads: 28510 },
    ],
  })
  assert.equal(sr.ok, true)
  assert.equal(sr.rows.length, 2)
  assert.equal(sr.rows[0].id, "prideprejudice00aust")
  assert.equal(sr.rows[0].year, 1894)
  assert.equal(sr.rows[1].year, 1833)
  assert.equal(c.iaRowMeta(sr.rows[1]), "Austen, Jane, 1775-1817 · 1833")
  assert.equal(c.iaRowMeta({ authors: "", year: 0 }), "")
  assert.equal(c.iaLanguageTag("eng"), "")
  assert.equal(c.iaLanguageTag("English"), "")
  assert.equal(c.iaLanguageTag("fre"), "fre")

  // Errors pass through plainly; a timeout says so.
  assert.equal(c.readIaSearch({ ok: false, error: "The Internet Archive is busy; try again in a minute." }).error,
    "The Internet Archive is busy; try again in a minute.")
  assert.match(c.readIaSearch({ ok: false, error: "timeout" }).error, /did not answer in time/)
  assert.equal(c.readIaSearch({ ok: true, value: { nope: 1 } }).ok, false)

  const jpeg = "data:image/jpeg;base64,/9j/4AAQSkZJRgABAQ=="
  assert.equal(c.readIaCover({ ok: true, value: { dataUrl: jpeg } }), jpeg)
  assert.equal(c.readIaCover({ ok: true, value: { dataUrl: "data:text/html;base64,PGh0bWw+" } }), "")
  assert.equal(c.readIaCover({ ok: true, value: { dataUrl: "https://archive.org/services/img/x" } }), "")
  assert.equal(c.readIaCover({ ok: false, error: "boom" }), "")
  assert.equal(c.FREE_IA_EPUB_OCR_NOTE, "The text was read by machine from a scan, so small slips happen.")

  // An IA download goes through the same file reader as Gutenberg's, with its own source label.
  const fb = c.readFreeBookFile({
    ok: true,
    value: {
      path: "/Users/x/Library/parallel-shelf-stage-1/Pride and prejudice - prideprejudice00aust.epub",
      size: 2252529,
      sha256: "6814f64427f035faaf789ebe6e7754cd6d06f9b61cf250c4649b1d53036ae58a",
      filename: "Pride and prejudice - prideprejudice00aust.epub",
      contentType: "application/epub+zip",
      source: "Internet Archive",
    },
  }, "Internet Archive")
  assert.equal(fb.ok, true)
  assert.equal(fb.source, "Internet Archive")

  // String ids work in the batch selection and plan.
  const sel = c.toggleBatchSelection([], sr.rows[0], c.FREE_BATCH_MAX)
  assert.equal(c.isBatchSelected(sel.selected, "prideprejudice00aust"), true)
  const plan = c.createBatchGetPlan(sel.selected, c.FREE_BATCH_MAX)
  assert.equal(plan.items[0].id, "prideprejudice00aust")
  const st = c.recordBatchGetResult(c.createBatchGetState(plan.items), true,
    { path: "/a/b.epub", size: 10, title: "Pride and prejudice", author: "Austen", sourceLabel: "Internet Archive" })
  assert.equal(st.fetched[0].sourceLabel, "Internet Archive")
})

test("iaCoverDecision: rejects missing, tiny, corrupt, blank or unloaded IA covers; keeps real ones", () => {
  const realB64 = readFileSync(new URL("./fixtures/real-thumb.jpg", import.meta.url)).toString("base64")
  const blankB64 = readFileSync(new URL("./fixtures/blank-thumb.jpg", import.meta.url)).toString("base64")
  const realUrl = "data:image/jpeg;base64," + realB64
  const blankUrl = "data:image/jpeg;base64," + blankB64

  // Missing / non-image / tiny byte size -> fallback.
  assert.equal(c.iaCoverDecision(""), "fallback")
  assert.equal(c.iaCoverDecision("data:text/plain;base64,aGVsbG8="), "fallback")
  assert.equal(c.iaCoverDecision("data:image/jpeg;base64,/9j/4AAQSkZJRgABAQ=="), "fallback")

  // Small dimensions (32x32 PNG padded past 1 KB) -> fallback.
  const tinyPng = Buffer.alloc(1500, 0)
  Buffer.from([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52]).copy(tinyPng, 0)
  tinyPng.writeUInt32BE(32, 16)
  tinyPng.writeUInt32BE(32, 20)
  assert.equal(c.iaCoverDecision("data:image/png;base64," + tinyPng.toString("base64")), "fallback")

  // Large blank placeholder above COVER_INLINE_MAX (400x600 JPEG of 20 KB -> 0.083 B/px < 0.16) -> probe.
  const bigBlankJpg = Buffer.alloc(20000, 0)
  Buffer.from([0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x11, 0x08]).copy(bigBlankJpg, 0)
  bigBlankJpg.writeUInt16BE(600, 7)
  bigBlankJpg.writeUInt16BE(400, 9)
  const bigBlankUrl = "data:image/jpeg;base64," + bigBlankJpg.toString("base64")
  assert.equal(c.iaCoverDecision(bigBlankUrl), "probe")
  assert.equal(c.iaCoverDecision(bigBlankUrl, "blank"), "fallback")
  assert.equal(c.iaCoverDecision(bigBlankUrl, "unknown"), "fallback")
  assert.equal(c.iaCoverDecision(bigBlankUrl, "picture"), "use")

  // Real blank fixture -> probe first, then blank/unknown -> fallback, picture -> use.
  assert.equal(c.iaCoverDecision(blankUrl), "probe")
  assert.equal(c.iaCoverDecision(blankUrl, "blank"), "fallback")
  assert.equal(c.iaCoverDecision(blankUrl, "unknown"), "fallback")
  assert.equal(c.iaCoverDecision(blankUrl, "picture"), "use")

  // Real cover fixture -> use directly (unless pixels explicitly say blank/unknown).
  assert.equal(c.iaCoverDecision(realUrl), "use")
  assert.equal(c.iaCoverDecision(realUrl, "picture"), "use")
  assert.equal(c.iaCoverDecision(realUrl, "blank"), "fallback")
  assert.equal(c.iaCoverDecision(realUrl, "unknown"), "fallback")
})

test("parseDoiQuery / isDoiOnlyInput: routes only-DOI text to DOI flow and rejects mixed text", () => {
  // Single DOI variants
  assert.equal(c.isDoiOnlyInput("10.1038/nature12373"), true)
  assert.equal(c.isDoiOnlyInput("  https://doi.org/10.1038/nature12373  "), true)
  assert.equal(c.isDoiOnlyInput("http://dx.doi.org/10.1145/12345"), true)
  assert.equal(c.isDoiOnlyInput("doi:10.1038/nature12373"), true)
  assert.equal(c.isDoiOnlyInput("doi: 10.1038/nature12373"), true)

  // Multi-line DOIs (deduplicated)
  const multi = c.parseDoiQuery("10.1038/a1\n\nhttps://doi.org/10.1038/b2\n10.1038/A1")
  assert.equal(multi.isDoi, true)
  assert.equal(multi.entries.length, 2)
  assert.equal(multi.entries[0].doi, "10.1038/a1")
  assert.equal(multi.entries[1].doi, "10.1038/b2")

  // Space-separated DOIs on one line (e.g. pasted into a one-line search box)
  const spaced = c.parseDoiQuery("10.1038/a1 https://doi.org/10.1145/b2")
  assert.equal(spaced.isDoi, true)
  assert.equal(spaced.entries.length, 2)
  assert.equal(spaced.entries[0].doi, "10.1038/a1")
  assert.equal(spaced.entries[1].doi, "10.1145/b2")

  // Non-DOI or mixed queries must NOT be treated as DOI-only
  assert.equal(c.isDoiOnlyInput(""), false)
  assert.equal(c.isDoiOnlyInput("   \n  "), false)
  assert.equal(c.isDoiOnlyInput("Pride and Prejudice"), false)
  assert.equal(c.isDoiOnlyInput("10.1038/a1 pride"), false)
  assert.equal(c.isDoiOnlyInput("10.1038/a1\nnot-a-doi"), false)
  assert.equal(c.isDoiOnlyInput("10.1038/a1\n10.1145/b2\nAusten"), false)

  // Capped at FREE_BATCH_MAX when all lines are valid, but still rejects invalid line past the cap
  const manyValid = Array.from({ length: 25 }, (_, i) => "10.1038/p" + i).join("\n")
  const capped = c.parseDoiQuery(manyValid)
  assert.equal(capped.isDoi, true)
  assert.equal(capped.capped, true)
  assert.equal(capped.entries.length, c.FREE_BATCH_MAX)

  const invalidAfterCap = manyValid + "\nnot-a-doi"
  assert.equal(c.parseDoiQuery(invalidAfterCap).isDoi, false)
})

test("unified free books helpers: merge order, source labels, search status, credit and mixed selection", () => {
  const pg = [{ id: 1342, title: "Pride and Prejudice", authors: "Austen, Jane", language: "en", issued: "1998-06-01" }]
  const ia = [
    { id: "prideprejudice00aust", title: "Pride and prejudice", authors: "Austen, Jane", year: 1894, language: "eng", downloads: 100 },
    { id: "1342", title: "Archive Colliding Id", authors: "Someone", year: 1901, language: "fre", downloads: 10 },
  ]
  const merged = c.mergeFreeBookRows(pg, ia)
  assert.equal(merged.length, 3)
  assert.equal(merged[0].source, "gutenberg")
  assert.equal(merged[0].sourceLabel, "Project Gutenberg")
  assert.equal(merged[1].source, "archive")
  assert.equal(merged[1].sourceLabel, "Internet Archive")
  assert.equal(c.freeRowSourceMeta(merged[0]), "Project Gutenberg")
  assert.equal(c.freeRowSourceMeta(merged[1]), "1894 · Internet Archive")
  assert.equal(c.freeRowSourceMeta({ source: "archive", year: 0 }), "Internet Archive")
  assert.equal(c.freeRowLanguageTag(merged[0]), "")
  assert.equal(c.freeRowLanguageTag(merged[1]), "")
  assert.equal(c.freeRowLanguageTag(merged[2]), "fre")

  // Search status strings
  assert.equal(
    c.freeSearchStatus("pride", { done: false }, { done: false }),
    "Searching Project Gutenberg and the Internet Archive…"
  )
  assert.equal(
    c.freeSearchStatus("pride", { done: true, ok: true, count: 1 }, { done: false }),
    "Searching Project Gutenberg and the Internet Archive…"
  )
  assert.equal(
    c.freeSearchStatus("pride", { done: true, ok: true, count: 2 }, { done: true, ok: true, count: 3 }),
    "5 books found (2 from Project Gutenberg, 3 from the Internet Archive)"
  )
  assert.equal(
    c.freeSearchStatus("pride", { done: true, ok: true, count: 1 }, { done: true, ok: true, count: 0 }),
    "1 book found (1 from Project Gutenberg, 0 from the Internet Archive)"
  )
  assert.equal(
    c.freeSearchStatus("zzzz", { done: true, ok: true, count: 0 }, { done: true, ok: true, count: 0 }),
    "No free books found for “zzzz”."
  )
  assert.equal(
    c.freeSearchStatus("pride", { done: true, ok: true, count: 2 }, { done: true, ok: false, count: 0 }),
    "2 books found. The Internet Archive did not answer; showing Project Gutenberg only."
  )
  assert.equal(
    c.freeSearchStatus("pride", { done: true, ok: false, count: 0 }, { done: true, ok: true, count: 3 }),
    "3 books found. Project Gutenberg did not answer; showing the Internet Archive only."
  )
  assert.match(
    c.freeSearchStatus("pride", { done: true, ok: false, count: 0 }, { done: true, ok: false, count: 0 }),
    /Neither Project Gutenberg nor the Internet Archive/
  )

  // Combined credit line mentions both sources clearly
  const credit = c.freeBooksCreditLine(1930)
  assert.match(credit, /Project Gutenberg/)
  assert.match(credit, /Internet Archive/)
  assert.match(credit, /1930 or earlier that are free to download/)

  // Mixed selection keeps both sources separate even with matching id ("1342")
  let sel = []
  sel = c.toggleBatchSelection(sel, merged[0], c.FREE_BATCH_MAX).selected
  assert.equal(c.hasArchiveSelection(sel), false)
  assert.equal(c.isBatchSelected(sel, 1342, "gutenberg"), true)
  assert.equal(c.isBatchSelected(sel, "1342", "archive"), false)

  sel = c.toggleBatchSelection(sel, merged[2], c.FREE_BATCH_MAX).selected
  assert.equal(sel.length, 2)
  assert.equal(c.hasArchiveSelection(sel), true)
  assert.equal(c.isBatchSelected(sel, 1342, "gutenberg"), true)
  assert.equal(c.isBatchSelected(sel, "1342", "archive"), true)

  const plan = c.createBatchGetPlan(sel, c.FREE_BATCH_MAX)
  assert.equal(plan.items.length, 2)
  assert.equal(plan.items[0].source, "gutenberg")
  assert.equal(plan.items[1].source, "archive")

  let st = c.createBatchGetState(plan.items)
  st = c.recordBatchGetResult(st, true, { path: "/s/pg.epub", size: 100, title: "Pride", author: "Austen", sourceLabel: "Project Gutenberg" })
  st = c.recordBatchGetResult(st, false, { error: "Lending only." })
  assert.equal(st.fetched.length, 1)
  assert.equal(st.sourceErrors["gutenberg:1342"], undefined)
  assert.equal(st.sourceErrors["archive:1342"], "Lending only.")
})

test("Round 4 IA helpers: size preview, >20 MB warning, selection totals, unusable errors, and review notes", () => {
  // Single named 20 MB threshold constant
  assert.equal(c.FREE_LARGE_BOOK_BYTES, 20000000)
  assert.equal(c.isLargeFreeBook(20000000), false)
  assert.equal(c.isLargeFreeBook(20000001), true)
  assert.equal(c.isLargeFreeBook(36016811), true)

  // Format and size labels
  assert.equal(c.freeBookSizeLabel(864127), "0.9 MB")
  assert.equal(c.freeBookSizeLabel(2264137), "2.3 MB")
  assert.equal(c.freeBookSizeLabel(20400000), "20.4 MB")
  assert.equal(c.freeBookSizeLabel(36016811), "36 MB")
  assert.equal(c.freeBookSizeLabel(864127 + 36016811), "37 MB")
  assert.equal(c.freeBookSizeLabel(45000), "45 KB")
  assert.equal(c.freeBookFormatLabel("epub", ""), "EPUB")
  assert.equal(c.freeBookFormatLabel("pdf", ""), "PDF")
  assert.equal(c.freeBookFormatLabel("", "/x/book.pdf"), "PDF")
  assert.equal(c.freeBookFormatLabel("", "/x/book.epub"), "EPUB")

  // readIaFiles unwraps picked file, too-big refusal, and errors
  const okEpub = c.readIaFiles({
    ok: true,
    value: {
      id: "hemingway_202012",
      picked: { format: "epub", name: "hemingway.epub", size: 864127 },
      note: "",
    },
  })
  assert.equal(okEpub.ok, true)
  same(okEpub.picked, { format: "epub", name: "hemingway.epub", size: 864127 })

  const tooBig = c.readIaFiles({
    ok: true,
    value: {
      id: "giantbook",
      tooBig: true,
      oversizedBytes: 503868692,
      note: "This book is too big to get (504 MB).",
    },
  })
  assert.equal(tooBig.ok, true)
  assert.equal(tooBig.picked, null)
  assert.equal(tooBig.tooBig, true)
  assert.equal(tooBig.note, "This book is too big to get (504 MB).")

  assert.match(c.readIaFiles({ ok: false, error: "timeout" }).error, /did not answer in time/)

  // Row size preview states
  same(c.iaRowSizePreview(null), { text: "Checking size…", large: false, unusable: false })
  same(c.iaRowSizePreview({ state: "loading" }), { text: "Checking size…", large: false, unusable: false })
  same(c.iaRowSizePreview({ state: "error" }), { text: "Size unknown", large: false, unusable: false })
  same(c.iaRowSizePreview({ state: "ready", usable: true, format: "epub", size: 864127 }),
       { text: "EPUB · 0.9 MB", large: false, unusable: false })
  same(c.iaRowSizePreview({ state: "ready", usable: true, format: "pdf", size: 36016811 }),
       { text: "PDF · 36 MB · large", large: true, unusable: false })
  same(c.iaRowSizePreview({ state: "ready", usable: false, note: "This book is too big to get (504 MB)." }),
       { text: "This book is too big to get (504 MB).", large: false, unusable: true })

  // Selection bar totals and >20 MB warning
  const infos = {
    hemingway_202012: { state: "ready", usable: true, format: "epub", size: 864127 },
    dli_book: { state: "ready", usable: true, format: "pdf", size: 36016811 },
    dli_book2: { state: "ready", usable: true, format: "pdf", size: 37153489 },
    err_book: { state: "error" },
  }
  const pgOnly = c.freeSelectionSummary([{ id: 1342, source: "gutenberg" }], infos)
  assert.equal(pgOnly.countText, "1 selected")
  assert.equal(pgOnly.largeWarning, "")

  const pgWithSize = c.freeSelectionSummary([{ id: 1342, source: "gutenberg", size: 1500000 }], infos)
  assert.equal(pgWithSize.countText, "1 selected · about 1.5 MB")
  assert.equal(pgWithSize.largeWarning, "")

  const mixedOneLarge = c.freeSelectionSummary([
    { id: "hemingway_202012", source: "archive" },
    { id: "dli_book", source: "archive" },
  ], infos)
  assert.equal(mixedOneLarge.countText, "2 selected · about 37 MB")
  assert.equal(mixedOneLarge.largeCount, 1)
  assert.equal(mixedOneLarge.largeWarning, "1 of the picked books is over 20 MB (total about 37 MB).")

  const twoLarge = c.freeSelectionSummary([
    { id: "dli_book", source: "archive" },
    { id: "dli_book2", source: "archive" },
    { id: 1342, source: "gutenberg" },
  ], infos)
  assert.equal(twoLarge.countText, "3 selected · about 73 MB")
  assert.equal(twoLarge.largeCount, 2)
  assert.equal(twoLarge.largeWarning, "2 of the picked books are over 20 MB (total about 73 MB).")

  const onlyUnknown = c.freeSelectionSummary([{ id: "err_book", source: "archive" }], infos)
  assert.equal(onlyUnknown.countText, "1 selected")
  assert.equal(onlyUnknown.largeWarning, "")

  // Unusable error classifier (permanent vs transient)
  assert.equal(c.isArchiveUnusableError("This book is too big to get (504 MB)."), true)
  assert.equal(c.isArchiveUnusableError("This book is lending-only on the Internet Archive, so it cannot be downloaded."), true)
  assert.equal(c.isArchiveUnusableError("This book has no EPUB or PDF copy on the Internet Archive."), true)
  assert.equal(c.isArchiveUnusableError("This book is not available on the Internet Archive."), true)
  assert.equal(c.isArchiveUnusableError("The Internet Archive is busy; try again in a minute."), false)
  assert.equal(c.isArchiveUnusableError("The download timed out. Try again."), false)

  // removeBatchSelection clears only the matching (id, source)
  const remaining = c.removeBatchSelection([
    { id: "1342", source: "gutenberg" },
    { id: "1342", source: "archive" },
  ], "1342", "archive")
  assert.equal(remaining.length, 1)
  assert.equal(remaining[0].source, "gutenberg")

  // Review list metadata, machine-read note (IA EPUB only), and year note (IA only)
  const iaEpubRow = { source: "archive", sourceLabel: "Internet Archive", format: "epub", path: "/s/h.epub", size: 864127 }
  const iaPdfRow = { source: "archive", sourceLabel: "Internet Archive", format: "pdf", path: "/s/d.pdf", size: 36016811 }
  const pgEpubRow = { source: "gutenberg", sourceLabel: "Project Gutenberg", format: "epub", path: "/s/pg.epub", size: 500000 }
  const doiPdfRow = { source: "", sourceLabel: "OpenAlex (open access)", format: "pdf", path: "/s/p.pdf", size: 2100000 }

  assert.equal(c.reviewRowMeta(iaEpubRow), "EPUB · 0.9 MB · from Internet Archive")
  assert.equal(c.reviewRowMeta(iaPdfRow), "PDF · 36 MB · from Internet Archive")
  assert.equal(c.reviewRowMeta(pgEpubRow), "EPUB · 0.5 MB · from Project Gutenberg")
  assert.equal(c.reviewRowMeta(doiPdfRow), "PDF · 2.1 MB · from OpenAlex (open access)")

  assert.equal(c.reviewRowOcrNote(iaEpubRow), "The text was read by machine from a scan, so small slips happen.")
  assert.equal(c.reviewRowOcrNote(iaPdfRow), "")
  assert.equal(c.reviewRowOcrNote(pgEpubRow), "")
  assert.equal(c.reviewRowOcrNote(doiPdfRow), "")

  const wantYearNote = "Year from archive.org, which can be wrong. Share it only if you know it was first published in 1930 or earlier."
  assert.equal(c.reviewRowYearNote(iaEpubRow, 1930), wantYearNote)
  assert.equal(c.reviewRowYearNote(iaPdfRow, 1930), wantYearNote)
  assert.equal(c.reviewRowYearNote(pgEpubRow, 1930), "")
  assert.equal(c.reviewRowYearNote(doiPdfRow, 1930), "")
})

test("spine view: palette cloth colours, contrast ink, stable hash, width, height, author tag and row packing", () => {
  const palSource = readFileSync(new URL("../src/qml/palette.js", import.meta.url), "utf8")
  const pal = {}
  vm.runInNewContext(palSource, pal)

  // Named book-cloth palette (~10 muted colours) with readable contrast ink for every swatch.
  assert.ok(Array.isArray(pal.SPINE_CLOTH) && pal.SPINE_CLOTH.length === 10)
  const clothHex = pal.spineCloth()
  assert.equal(clothHex.length, 10)
  assert.deepEqual(pal.tokens().spineCloth, clothHex)
  for (const entry of pal.SPINE_CLOTH) {
    assert.ok(entry.name && /^#[0-9a-f]{6}$/i.test(entry.color), "valid swatch " + entry.name)
    const ink = pal.contrastInk(entry.color)
    assert.ok(ink === pal.SPINE_INK_LIGHT || ink === pal.SPINE_INK_DARK)
    const ratio = pal.contrastRatio(entry.color, ink)
    assert.ok(ratio >= 4.5, entry.name + " contrast ratio " + ratio.toFixed(2) + " >= 4.5")
  }
  assert.equal(pal.contrastInk("#6b272c"), pal.SPINE_INK_LIGHT, "oxblood gets light ink")
  assert.equal(pal.contrastInk("#243850"), pal.SPINE_INK_LIGHT, "navy gets light ink")
  assert.equal(pal.contrastInk("#c69f48"), pal.SPINE_INK_DARK, "mustard gets dark ink")
  assert.equal(pal.contrastInk("#c4ab84"), pal.SPINE_INK_DARK, "tan gets dark ink")

  // Shelf view mode normalization
  assert.equal(c.normalizeShelfView(""), "covers")
  assert.equal(c.normalizeShelfView(null), "covers")
  assert.equal(c.normalizeShelfView("covers"), "covers")
  assert.equal(c.normalizeShelfView("spines"), "spines")
  assert.equal(c.normalizeShelfView(" SPINES "), "spines")
  assert.equal(c.normalizeShelfView("unknown"), "covers")

  // Stable hash, width (pageCount -> size -> cid hash), height ratio, cloth colour
  const thinPages = { cid: "zSpineA", title: "Short Essay", author: "Ada", pageCount: 30, size: 9000000 }
  const thickPages = { cid: "zSpineB", title: "Big Volume", author: "Bob", pageCount: 1100, size: 10000 }
  assert.ok(c.spineWidth(thinPages) >= 30 && c.spineWidth(thinPages) <= 52)
  assert.ok(c.spineWidth(thickPages) >= 30 && c.spineWidth(thickPages) <= 52)
  assert.ok(c.spineWidth(thickPages) > c.spineWidth(thinPages), "page count drives spine width when present")

  const smallFile = { cid: "zSpineC", title: "Note", author: "Cal", size: 12000 }
  const largeFile = { cid: "zSpineD", title: "Atlas", author: "Dan", size: 45000000 }
  assert.ok(c.spineWidth(smallFile) >= 30 && c.spineWidth(smallFile) <= 52)
  assert.ok(c.spineWidth(largeFile) >= 30 && c.spineWidth(largeFile) <= 52)
  assert.ok(c.spineWidth(largeFile) > c.spineWidth(smallFile), "file size drives spine width when page count absent")

  // Stable fallback from cid hash when neither pageCount nor size is known
  const hashOnly = { cid: "zSpineHashOnly12345", title: "Mystery", author: "Eve" }
  const w1 = c.spineWidth(hashOnly)
  const w2 = c.spineWidth({ cid: "zSpineHashOnly12345", title: "Other", author: "Other" })
  assert.equal(w1, w2, "same cid always gets same width")
  assert.ok(w1 >= 30 && w1 <= 52)

  // Distribution across many CIDs stays strictly within bounds
  const seenWidths = new Set()
  const seenHeights = new Set()
  const seenColors = new Set()
  for (let i = 0; i < 60; i++) {
    const work = { cid: "zSpineSampleCid-" + i, title: "Book " + i, author: "Author " + i }
    const sw = c.spineWidth(work)
    const sh = c.spineHeightRatio(work)
    const sc = c.spineClothColor(work, clothHex)
    assert.ok(sw >= 30 && sw <= 52, "width in 30..52: " + sw)
    assert.ok(sh >= 0.88 && sh <= 1.0, "height ratio in 0.88..1.00: " + sh)
    assert.ok(clothHex.includes(sc), "colour from spineCloth")
    assert.equal(c.spineWidth(work), sw)
    assert.equal(c.spineHeightRatio(work), sh)
    assert.equal(c.spineClothColor(work, clothHex), sc)
    seenWidths.add(sw)
    seenHeights.add(sh)
    seenColors.add(sc)
  }
  assert.ok(seenWidths.size >= 8, "hash fallback varies spine widths")
  assert.ok(seenHeights.size >= 6, "hash varies spine heights")
  assert.ok(seenColors.size >= 6, "hash varies spine cloth colours")

  // Author surname / first author word extraction
  assert.equal(c.spineAuthorLabel("Jane Austen"), "Austen")
  assert.equal(c.spineAuthorLabel("Austen, Jane"), "Austen")
  assert.equal(c.spineAuthorLabel("Jarrad Hope, Peter Ludlow"), "Hope")
  assert.equal(c.spineAuthorLabel("J. R. R. Tolkien"), "Tolkien")
  assert.equal(c.spineAuthorLabel("Homer"), "Homer")
  assert.equal(c.spineAuthorLabel("Unknown author"), "")
  assert.equal(c.spineAuthorLabel("unknown"), "")
  assert.equal(c.spineAuthorLabel("author"), "")
  assert.equal(c.spineAuthorLabel("Martin Luther King Jr."), "King")
  assert.equal(c.spineAuthorLabel("Austen, Jane; Bronte, Charlotte"), "Austen")
  assert.equal(c.spineAuthorLabel("Karl Marx and Friedrich Engels"), "Marx")
  assert.equal(c.spineAuthorLabel(""), "")

  // Accessible name
  assert.equal(c.spineAccessibleName({ title: "Pride and Prejudice", author: "Jane Austen" }),
               "Pride and Prejudice, Jane Austen")
  assert.equal(c.spineAccessibleName({ title: "Beowulf", author: "" }), "Beowulf")

  // Row packing: tight left-packed rows without overflowing rowWidth
  const books = [
    { cid: "zRow1", title: "One", size: 20000 },
    { cid: "zRow2", title: "Two", size: 800000 },
    { cid: "zRow3", title: "Three", size: 5000000 },
    { cid: "zRow4", title: "Four", size: 30000000 },
    { cid: "zRow5", title: "Five", size: 150000 },
  ]
  const rows = c.packSpineRows(books, 120, 2)
  assert.ok(rows.length >= 2)
  const flatCids = []
  for (const row of rows) {
    assert.ok(row.length >= 1)
    let sum = 0
    for (let j = 0; j < row.length; j++) {
      sum += row[j].width + (j > 0 ? 2 : 0)
      flatCids.push(row[j].cid)
    }
    assert.ok(sum <= 120 || row.length === 1, "row width " + sum + " fits 120")
  }
  assert.deepEqual(flatCids, books.map((b) => b.cid), "packing keeps exact order")
  same(c.packSpineRows([], 400, 2), [])
})

test("cover packs: written, named in the book list, and read strictly", () => {
  const png = Buffer.concat([Buffer.from("89504e470d0a1a0a", "hex"), Buffer.alloc(300, 7)]).toString("base64")
  const works = [1, 2, 3].map((n) => ({ id: "b" + n, title: "Book " + n, author: "A", kind: "book", filename: "b.txt",
    cid: "zDvPack" + n, size: 5, addedAt: n, coverPng: png }))
  const text = c.coverPack(works)
  assert.deepEqual([...c.readCoverPack(text).keys()], ["zDvPack1", "zDvPack2", "zDvPack3"])
  assert.equal(c.readCoverPack(text).get("zDvPack2"), png)

  // One wrong thing, and none of it is used.
  const broken = (change) => { const doc = JSON.parse(text); change(doc); return c.readCoverPack(JSON.stringify(doc)) }
  assert.equal(broken((d) => { d.version = 2 }), null)
  assert.equal(broken((d) => { d.covers = {} }), null)
  assert.equal(broken((d) => { d.covers = [] }), null)
  assert.equal(broken((d) => { d.covers[1][1] = Buffer.from("<svg onload=x>".repeat(9)).toString("base64") }), null)
  assert.equal(broken((d) => { d.covers[1][1] = Buffer.concat([Buffer.from("89504e470d0a1a0a", "hex"), Buffer.alloc(13000)]).toString("base64") }), null)
  assert.equal(broken((d) => { d.covers[1][0] = d.covers[0][0] }), null)
  assert.equal(broken((d) => { d.covers[1].push("more") }), null)
  assert.equal(broken((d) => { d.covers[1] = null }), null)
  assert.equal(broken((d) => { d.covers = Array.from({ length: 101 }, (_, n) => ["zDvMany" + n, png]) }), null)
  assert.equal(c.readCoverPack(text.slice(0, -9)), null)
  assert.equal(c.readCoverPack(text + " ".repeat(1700000)), null)

  // The list names each pack once. An older version reads the same books from it.
  const packOf = new Map([["zDvPack1", ["zDvP", 900]], ["zDvPack3", ["zDvP", 900]]])
  const list = c.catalogDocument(works, null, packOf), doc = JSON.parse(list)
  assert.deepEqual(doc.packs, [["zDvP", 900]])
  assert.deepEqual(doc.works.map((w) => w.pack), [0, undefined, 0])
  assert.equal(c.readCatalog(list).length, 3)
  assert.equal(JSON.parse(c.catalogDocument(works)).packs, undefined)
  assert.deepEqual(JSON.parse(JSON.stringify([...c.listedPacks(doc)])), [["zDvPack1", ["zDvP", 900]], ["zDvPack3", ["zDvP", 900]]])

  // What a stranger's list may say.
  const said = (packs, pack) => [...c.listedPacks({ packs, works: [{ cid: "zDvA", pack }] })].length
  assert.equal(said([["zDvP", 900]], 0), 1)
  assert.equal(said([["zDvP", 1700001]], 0), 0, "too big")
  assert.equal(said([["zDvP", "x"]], 0), 0)
  assert.equal(said([["../../", 9]], 0), 0)
  assert.equal(said([["zDvP", 900]], 1), 0)
  assert.equal(said([["zDvP", 900]], "length"), 0)
  assert.equal(said("no", 0), 0)
  assert.equal([...c.listedPacks({ packs: [["zDvP", 9]], works: "no" })].length, 0)
})

test("a page of Parallel Wiki: only the four marks, only pages there and https addresses, and grouped for the screen", () => {
  const page = (blocks, more) => c.readWiki({ ok: true, value: JSON.stringify(Object.assign({ path: "/wiki/a/b", title: "T", article: true, blocks }, more)) })
  assert.equal(c.wikiMarkup('<b>x</b> <i>y</i><br><a href="/wiki/a?q=1&amp;b=2">z</a> <a href="https://e.org/x">w</a>'), '<b>x</b> <i>y</i><br><a href="/wiki/a?q=1&amp;b=2">z</a> <a href="https://e.org/x">w</a>')
  for (const bad of ['<img src="https://e.org/x.png">', '<a href="javascript:x">', '<a href="http://e.org">', '<a href="//e.org">', '<font color="red">', "<b onclick=x>", "<<b>", '<a href="https://e.org" x>', "<a href=\"/wiki/x\ny\">"])
    assert.doesNotMatch(c.wikiMarkup(bad), /<(?!b>)/, bad)
  assert.equal(c.wikiPath("/recent"), "/recent")
  for (const bad of ["//e.org", "https://e.org", "/a b", "", null, "/x\n"]) assert.equal(c.wikiPath(bad), "")
  assert.equal(c.wikiSearchPath("  what's  (new)? "), "/search?q=what%27s%20%28new%29%3F")

  const r = page([
    { t: "h", n: 1, s: "H" }, { t: "topic", s: "one", p: "/tags/one", n: "2" }, { t: "topic", s: "two", p: "/tags/two" },
    { t: "cells", c: ["N", "What"], h: true }, { t: "cells", c: ["1", "x"], h: false },
    { t: "row", s: "A", p: "/wiki/a", g: "Ghana" }, { t: "row", s: "B", p: "/wiki/b", g: "Ghana" }, { t: "row", s: "C", p: "https://e.org" }, { t: "p", s: "after" }, null, { t: "script", s: "x" },
  ], { facts: [["Where", "Here"], "x"], minutes: "4" })
  assert.equal(r.ok, true)
  same(r.page.blocks.map((b) => b.t), ["facts", "h", "topics", "cells", "row", "row", "p"])
  same(r.page.blocks[2].l.map((t) => t.s), ["one", "two"])
  same(r.page.blocks[3].h, ["N", "What"])
  assert.equal(r.page.blocks[4].g, "Ghana"); assert.equal(r.page.blocks[5].g, ""); assert.equal(r.page.blocks[6].a, true); assert.equal(r.page.minutes, 4)

  const kinds = c.readWiki({ ok: true, value: { path: "/recent", title: "R", blocks: [{ t: "row", s: "Aa", p: "/wiki/a", w: "24 Dec", l: ["in Circles", "m", "(\u221266)", "someone", "(why", "it was)"] }], crumbs: [["Wiki", "/"], ["x", "//e.org"]] } }).page
  same(kinds.crumbs, [["Wiki", "/"]])
  const e = kinds.blocks[0]; same([e.kind, e.sec, e.how, e.size, e.who, e.d], ["edit", "in Circles", "m", "(\u221266)", "someone", "(why it was)"])
  const row = c.readWiki({ ok: true, value: { path: "/wiki/projects", title: "P", blocks: [{ t: "row", s: "Booth", p: "/wiki/b", v: "4 views", l: ["Publish", "A longer line about it", "Built on Logos"] }] } }).page.blocks[0]
  same([row.kind, row.d, row.l, row.v], ["page", "A longer line about it", ["Publish", "Built on Logos"], "4 views"])
  assert.equal(c.readWiki({ ok: true, value: { path: "/search?q=x", title: "S", blocks: [{ t: "row", s: "A", p: "/wiki/a", l: ["Articles", "words"] }] } }).page.blocks[0].sec, "Articles")

  const edits = (l) => l.map((w) => ({ t: "row", s: w, p: "/wiki/" + w, w, x: "" }))
  same(c.wikiNews(edits(["a", "b"]), edits(["c", "a", "b"])).map((e) => e.s), ["c"])
  same(c.wikiNews(edits(["a"]), edits(["a"])), [])

  assert.equal(c.readWiki({ ok: false, error: "no such method" }).error, "Reading Parallel Wiki needs a newer Parallel Shelf Core: update it in Basecamp.")
  assert.equal(c.readWiki(c.readResult('{"error":"Invalid response","module":"parallel_shelf_core","method":"wikiRead"}')).error, "Reading Parallel Wiki needs a newer Parallel Shelf Core: update it in Basecamp.")
  assert.equal(c.readWiki({ ok: false, error: "There is no such page on Parallel Wiki." }).error, "There is no such page on Parallel Wiki.")
  for (const bad of [null, { ok: true, value: "x" }, { ok: true, value: { path: "//e.org", blocks: [] } }, { ok: true, value: { path: "/" } }]) assert.equal(c.readWiki(bad).ok, false)
})

test("how a book begins: from its first real paragraph, plain, and cut between two words", () => {
  const long = "The harbour lay quiet, and for a long while nobody on the quay said anything about the ship that had come in without a crew, a flag, or a name that anyone there could read aloud."
  const text = (blocks, most) => c.beginningOf(blocks, most)
  assert.equal(text([{ text: "THE SHIP" }, { text: "Contents" }, { text: "<i>" + long + "</i>" }, { text: "Tea &amp; rum" }], 900), long + "\n\nTea & rum")
  assert.equal(text([{ text: "Roses are red" }, { text: "  " }, { text: "a &lt; b" }], 900), "Roses are red\n\na < b", "a book of short lines starts at its first")
  const cut = text([{ text: long }], 60)
  assert.ok(cut.length <= 62 && long.startsWith(cut.slice(0, -2)) && cut.endsWith(" …"), cut)
  assert.equal(text([], 900), "")
  assert.equal(text(null, 900), "")
})

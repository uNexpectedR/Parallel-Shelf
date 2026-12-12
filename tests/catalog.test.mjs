// Tests for src/qml/catalog.js, the part of the app that decides what goes on the
// shelf. Run with: node --test

import { test } from "node:test"
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import vm from "node:vm"

// catalog.js is a QML script, not a module, so load it into a sandbox and
// read its functions back out.
const source = readFileSync(new URL("../src/qml/catalog.js", import.meta.url), "utf8")
const sandbox = {}
vm.runInNewContext(source, sandbox)
const c = sandbox

// Objects made inside the sandbox have a different prototype, so compare
// through JSON.
const same = (got, want) => assert.equal(JSON.stringify(got), JSON.stringify(want))

const base64 = (text) => Buffer.from(text, "utf8").toString("base64")
const bytes = (text) => Buffer.from(text, "utf8").toString("latin1")

const river = { id: "a1", title: "River", author: "Nia", filename: "river.txt", cid: "zDvRiver", size: 12, addedAt: 1 }
const night = { id: "b2", title: "Night", author: "Cal", filename: "night.mp3", cid: "zDvNight", size: 40, addedAt: 2 }

test("text is trimmed, flattened to one line and capped", () => {
  assert.equal(c.cleanText("  Ada \n  Lovelace  ", 80), "Ada Lovelace")
  assert.equal(c.cleanText("abcdef", 3), "abc")
  assert.equal(c.cleanText(null, 10), "")
  assert.equal(c.cleanText("a\u0000b", 10), "ab")
})

test("the file extension decides book or audiobook", () => {
  assert.equal(c.kindOf("notes.MD"), "book")
  assert.equal(c.kindOf("scan.pdf"), "book")
  assert.equal(c.kindOf("novel.epub"), "book")
  assert.equal(c.kindOf("NOVEL.EPUB"), "book")
  assert.equal(c.kindOf("talk.mp3"), "audiobook")
  assert.equal(c.kindOf("setup.exe"), "")
  assert.equal(c.kindOf("no-extension"), "")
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
  assert.equal(c.pathOf("file:///Users/unexpectedr/Downloads/book.pdf"), "/Users/unexpectedr/Downloads/book.pdf")
  assert.equal(c.pathOf("file://unexpectedr/Downloads/book.pdf"), "/Users/unexpectedr/Downloads/book.pdf")
  assert.equal(c.pathOf("/tmp/a.txt"), "/tmp/a.txt")
  assert.equal(c.pathOf("file:///home/ana/%D0%9A%D1%9A%D0%B8%D0%B3%D0%B0.txt"), "/home/ana/Књига.txt")
  assert.equal(c.fileNameOf("file:///tmp/My%20Book.txt"), "My Book.txt")
})

test("the folder of a file is its parent directory", () => {
  assert.equal(c.folderOf("/Users/unexpectedr/Downloads/farewell-to-westphalia-foss-edition.pdf"),
               "/Users/unexpectedr/Downloads")
  assert.equal(c.folderOf("/Users/unexpectedr/Downloads"), "/Users/unexpectedr/Downloads")
  assert.equal(c.folderOf("/home/ana/book.txt"), "/home/ana")
  assert.equal(c.folderOf("relative.pdf"), "")
})

test("a fetched file name is <id>.<ext> under AppData/parallel-shelf", () => {
  assert.equal(c.destFileName(night), "b2.mp3")
  assert.equal(c.localName(night), "b2.mp3")
  assert.equal(c.destPath(night, "/Users/ana/Library/Application Support/app"),
               "/Users/ana/Library/Application Support/app/parallel-shelf/b2.mp3")
  assert.equal(c.destPath({ id: "../../etc/passwd", filename: "x.mp3" }, "/data"),
               "/data/parallel-shelf/etcpasswd.mp3")
  assert.equal(c.destPath({ id: "ok", filename: "scan.pdf" }, "/tmp"), "")
  assert.equal(c.destPath({ id: "ok", filename: "scan.pdf" }, "/var/tmp"), "")
  assert.equal(c.destPath({ id: "ok", filename: "scan.pdf" }, "/private/var/tmp"), "")
  assert.equal(c.destPath({ id: "ok", filename: "scan.pdf" }, ""), "")
  assert.equal(c.installRootFromQml("/Users/ana/Library/Application Support/Logos/LogosBasecamp/plugins/parallel_shelf/qml/Library.qml"),
               "/Users/ana/Library/Application Support/Logos/LogosBasecamp")
  assert.equal(c.installRootFromQml("/home/bob/.local/share/LogosBasecamp/plugins/parallel_shelf/qml/Main.qml"),
               "/home/bob/.local/share/LogosBasecamp")
  assert.equal(c.installRootFromQml("/tmp/plugins/parallel_shelf/qml/Library.qml"), "")
  assert.equal(c.isGlobalTmp("/tmp"), true)
  assert.equal(c.isGlobalTmp("/var/tmp"), true)
  assert.equal(c.isGlobalTmp("/private/tmp"), true)
  assert.equal(c.isGlobalTmp("/private/var/tmp/parallel-shelf/ok.pdf"), true)
  assert.equal(c.isGlobalTmp("/Users/ana/Library/Application Support/app"), false)
  assert.equal(c.isGlobalTmp("/home/ubuntu/.local/share/parallel-shelf"), false)
  assert.equal(c.localName({ id: "ok", filename: "x.mp3/../../y" }), "ok.pdf")
  assert.equal(c.localName({ id: "ok", filename: "run.sh" }), "ok.pdf")
  assert.equal(c.localName({ id: "///", filename: "x.mp3" }), "book.mp3")
  assert.equal(c.localName(null), "book.pdf")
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
  assert.equal(c.pdfDataUrl("%PDF-x").indexOf("data:application/pdf;base64,"), 0)
})

test("merging two shelves keeps every work once, oldest first", () => {
  const merged = c.merge([river], [night, river])
  same(merged.map((w) => w.id), ["a1", "b2"])
  assert.equal(merged[0].kind, "book")
  assert.equal(merged[1].kind, "audiobook")
})

test("a later catalog cannot rewrite a work that is already listed", () => {
  const forged = { ...river, title: "Something else", cid: "zDvElsewhere" }
  const merged = c.merge([river], [forged])
  assert.equal(merged.length, 1)
  assert.equal(merged[0].title, "River")
  assert.equal(merged[0].cid, "zDvRiver")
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
    dest: "/Users/unexpectedr/Library/Application Support/Logos/LogosBasecamp/parallel-shelf/mwl5ahqs-3t8nmi.pdf",
    holdPath: "/Users/unexpectedr/Library/Application Support/Logos/LogosBasecamp/hold",
  }
  const stripped = JSON.parse(c.catalogDocument([leaked], true))
  assert.equal(stripped.works[0].dest, undefined)
  assert.equal(stripped.works[0].source, undefined)
  assert.equal(stripped.works[0].holdPath, undefined)
  assert.equal(stripped.works[0].mine, undefined)
  assert.equal(JSON.stringify(stripped).indexOf("/Users/unexpectedr"), -1)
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

test("adoptStoredCid picks the local manifest CID of the same size", () => {
  const work = { id: "id1", title: "Farewell to Westphalia", filename: "f.pdf",
                 cid: "zDvStale", size: 2276462 }
  const found = [{ cid: "zDvZRwzkzrrYB6sS1rRpRLt4gBhc1pWoyTSjkfszfmj1seaYYLCZ", size: 2276462 }]
  assert.equal(c.adoptStoredCid(work, found).cid, found[0].cid)
  assert.equal(c.adoptStoredCid(work, [{ cid: "zDvStale", size: 2276462 }]).cid, "zDvStale")
  assert.equal(c.adoptStoredCid({ cid: "zDvMissing", size: 0, filename: "g.txt" }, found).cid,
               "zDvMissing")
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
  const future = { ...night, id: "f1", addedAt: Date.now() + 10 * c.DAY_MS }
  const today = { ...river, addedAt: Date.now() }
  same(c.merge([future, today], null).map((w) => w.id), ["a1", "f1"])
})

test("search looks at title, author and kind", () => {
  const [work] = c.merge([night], null)
  assert.equal(c.matches(work, "nig"), true)
  assert.equal(c.matches(work, "CAL"), true)
  assert.equal(c.matches(work, "audiobook"), true)
  assert.equal(c.matches(work, "river"), false)
  assert.equal(c.matches(work, ""), true)
})

test("a catalog document is plain ASCII and reads back unchanged", () => {
  const works = c.merge([{ ...river, title: "Књига о реци", author: "Ana 🌊" }, night], null)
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
  assert.equal(c.readPointer(pointer), "zDvCatalog")
  assert.equal(c.readPointer(base64(pointer)), "zDvCatalog")
  assert.equal(c.readPointer("hello"), "")
  assert.equal(c.readPointer(""), "")
  assert.equal(c.readPointer('{"kind":"shelf","cid":42}'), "")
  assert.equal(c.readPointer('{"kind":"other","cid":"z"}'), "")
})

test("0.2.0 announcement carries inline entries, stays small, and is 0.1.x compatible", () => {
  const localRiver = {
    ...river,
    title: "Књига о реци",
    source: "/Users/me/Downloads/river.txt",
    holdPath: "/Users/me/hold",
    mine: true,
  }
  const msg = c.catalogPointer("zDvCatalog", [localRiver, night])
  // Pure ASCII and strictly under Delivery's 150 KiB limit (capped at 32 KiB)
  assert.match(msg, /^[\x00-\x7e]*$/)
  assert.ok(msg.length <= c.DELIVERY_BYTES_MAX)
  // No local paths or mine flags leak into Delivery messages
  assert.equal(msg.indexOf("/Users/me"), -1)
  assert.equal(msg.indexOf("source"), -1)
  assert.equal(msg.indexOf("holdPath"), -1)
  assert.equal(msg.indexOf("mine"), -1)
  // 0.1.x readPointer still extracts the catalog CID
  assert.equal(c.readPointer(msg), "zDvCatalog")
  // 0.2.0 readAnnouncement extracts both CID and works (plain and base64)
  const ann = c.readAnnouncement(msg)
  assert.equal(ann.cid, "zDvCatalog")
  assert.equal(ann.works.length, 2)
  assert.equal(ann.works[0].title, "Књига о реци")
  assert.equal(ann.works[1].title, "Night")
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

test("OFFLINE_BOOK uses the plain offline message", () => {
  assert.equal(c.OFFLINE_BOOK, "Nobody who has this book is online right now. Try again later.")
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

test("bytes decode as UTF-8", () => {
  const text = "Река тече. 川は流れる 🌊"
  assert.equal(c.utf8decode(bytes(text)), text)
  assert.equal(c.utf8decode(c.b64decode(base64(text))), text)
  assert.equal(c.utf8decode("\u00ef\u00bb\u00bfhi"), "hi")
  assert.equal(c.utf8decode("a\u00ffb"), "a\ufffdb")
  assert.equal(c.utf8decode("a\u00e2\u0082"), "a\ufffd\ufffd")
})

test("blockSizeFor matches backpack: 64 KiB, or 512 KiB over 128 KiB", () => {
  assert.equal(c.blockSizeFor(0), 65536)
  assert.equal(c.blockSizeFor(131072), 65536)
  assert.equal(c.blockSizeFor(131073), 524288)
  assert.equal(c.IPC_PIECE, 8192)
  assert.equal(c.chunkOf("abcdef", 2, 3), "cde")
  assert.equal(c.chunkOf("abcdef", 5, 8), "f")
  assert.equal(c.chunkOf("", 0, 65536), "")
  assert.equal(c.fileXhrAllowed(), false)
})

test("listedCids reads a Storage manifests() payload", () => {
  same(c.listedCids('[{"cid":"zDvA","datasetSize":12}]'), [{ cid: "zDvA", size: 12 }])
  same(c.listedCids(JSON.stringify({ success: true, value: '[{"cid":"zDvB","size":4}]' })),
       [{ cid: "zDvB", size: 4 }])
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

test("picker kindLabel maps supported extensions to Book or Audiobook", () => {
  assert.equal(c.kindLabel("book.pdf"), "Book")
  assert.equal(c.kindLabel("notes.MD"), "Book")
  assert.equal(c.kindLabel("story.txt"), "Book")
  assert.equal(c.kindLabel("chapter.mp3"), "Audiobook")
  assert.equal(c.kindLabel("talk.m4a"), "Audiobook")
  assert.equal(c.kindLabel("radio.ogg"), "Audiobook")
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
    { name: "mid.mp3", path: "/d/mid.mp3", dir: false, size: 500000,
      modified: new Date(2026, 11, 3, 9, 0, 0).getTime() },
    { name: "ignore.exe", path: "/d/ignore.exe", dir: false, size: 999, modified: now },
    { name: "photo.jpg", path: "/d/photo.jpg", dir: false, size: 999, modified: now },
  ]
  const rows = c.pickerRows(entries, "", now)
  same(rows.map((r) => r.rowType + ":" + r.name), [
    "file:zebra-new.pdf",
    "file:mid.mp3",
    "file:alpha-old.txt",
    "heading:Folders",
    "folder:Alpha",
    "folder:Zeta",
  ])
  assert.equal(rows[0].kind, "Book")
  assert.equal(rows[0].sizeText, "2.4 MB")
  assert.equal(rows[0].dateText, "Today 4:51 PM")
  assert.equal(rows[1].kind, "Audiobook")
  assert.equal(rows[1].dateText, "Dec 3")
  assert.equal(rows[2].dateText, "2025-07-14")
})

test("pickerRows sorts files A-Z when dates are absent and omits Folders heading when none", () => {
  const entries = [
    { name: "zebra.pdf", path: "/d/zebra.pdf", dir: false, size: 100 },
    { name: "Alpha.txt", path: "/d/Alpha.txt", dir: false, size: 50 },
    { name: "mid.ogg", path: "/d/mid.ogg", dir: false, size: 75 },
  ]
  const rows = c.pickerRows(entries, "")
  same(rows.map((r) => r.name), ["Alpha.txt", "mid.ogg", "zebra.pdf"])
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
  assert.equal(parsed.length, 3)
  assert.equal(parsed[2].kind, "book")
  assert.equal(parsed[2].filename, "pride.epub")

  // Simulate an older client whose BOOK_EXT does not include "epub"
  const oldSandbox = {}
  vm.runInNewContext(source, oldSandbox)
  oldSandbox.BOOK_EXT = ["txt", "md", "pdf"]
  const oldParsed = oldSandbox.readCatalog(doc)
  assert.equal(oldParsed.length, 2)
  same(oldParsed.map((w) => w.id), ["a1", "b2"])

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
  assert.equal(c.topicFor(""), "/parallel-shelf/1/catalog/json")
  assert.equal(c.topicFor("/parallel-shelf-test/mini/catalog/json"), "/parallel-shelf-test/mini/catalog/json")
  assert.equal(c.topicFor("/other/1/catalog/json"), "/parallel-shelf/1/catalog/json")
  assert.equal(c.topicFor("/parallel-shelf-test/../catalog/json"), "/parallel-shelf/1/catalog/json")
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
  let raw = ""
  raw = c.setOverride(raw, river.cid, "  New\tTitle\x01  ", "  New   Author  ")
  const applied = c.applyOverrides([river, night], raw)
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
  const restored = c.applyOverrides([river], removed)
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

test("withdrawn CIDs filter works everywhere, cap at 500 dropping oldest, and removePosition clears", () => {
  let raw = ""
  raw = c.addWithdrawn(raw, river.cid)
  assert.equal(c.isWithdrawn(raw, river.cid), true)
  assert.equal(c.isWithdrawn(raw, night.cid), false)
  const kept = c.filterWithdrawn([river, night], raw)
  same(kept.map((w) => w.cid), [night.cid])

  let capped = ""
  for (let i = 0; i < 508; i++) {
    capped = c.addWithdrawn(capped, "zDvW" + i)
  }
  const list = c.readWithdrawn(capped)
  assert.equal(list.length, c.WITHDRAWN_MAX)
  assert.equal(c.isWithdrawn(capped, "zDvW0"), false)
  assert.equal(c.isWithdrawn(capped, "zDvW7"), false)
  assert.equal(c.isWithdrawn(capped, "zDvW8"), true)
  assert.equal(c.isWithdrawn(capped, "zDvW507"), true)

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

test("LNS resolve, fetch_cid_blob parsing, missing-module detection, and type checks", () => {
  assert.equal(c.isModuleMissingError("module not loaded: names"), true)
  assert.equal(c.isModuleMissingError("lns_browser_core.fetch_cid_blob: module not found"), true)
  assert.equal(c.isModuleMissingError("CID not found on LEZ"), false)

  const missing = c.readNameResolve({ ok: false, value: null, error: "module not loaded: names" }, "my-book")
  assert.equal(missing.ok, false)
  assert.equal(missing.error, c.CHAIN_MODULES_MISSING)

  const slowBlob = c.readCidBlob({ ok: false, value: null, error: "timeout" })
  assert.equal(slowBlob.ok, false)
  assert.equal(slowBlob.error, c.BROWSER_SLOW)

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

  raw = c.addKept(raw, night)
  assert.equal(c.readKept(raw).length, 2)
  assert.equal(c.isKeptCid(raw, night.cid), true)

  raw = c.removeKept(raw, river.cid)
  assert.equal(c.isKeptCid(raw, river.cid), false)
  assert.equal(c.isKeptCid(raw, night.cid), true)
  assert.equal(c.readKept(raw).length, 1)
})

test("installRootFromQml returns empty without /plugins/parallel_shelf and write guard blocks install paths on every platform", () => {
  // installRootFromQml: only strips /plugins/parallel_shelf, never falls back to the QML folder itself.
  assert.equal(
    c.installRootFromQml("file:///home/alice/.local/share/Logos/LogosBasecamp/plugins/parallel_shelf/qml/Library.qml"),
    "/home/alice/.local/share/Logos/LogosBasecamp",
  )
  assert.equal(
    c.installRootFromQml("file:///Users/alice/Library/Application Support/Logos/LogosBasecamp/plugins/parallel_shelf/Library.qml"),
    "/Users/alice/Library/Application Support/Logos/LogosBasecamp",
  )
  // AppImage mounts live under /tmp/.mount_*, so installRootFromQml refuses them too.
  assert.equal(
    c.installRootFromQml("file:///tmp/.mount_LogosB123/plugins/parallel_shelf/qml/Library.qml"),
    "",
  )
  // Without /plugins/parallel_shelf, must return "" (never the QML file's own folder).
  assert.equal(c.installRootFromQml("file:///opt/parallel-shelf/src/qml/Library.qml"), "")
  assert.equal(c.installRootFromQml("file:///tmp/.mount_LogosB123/usr/qml/Library.qml"), "")
  assert.equal(c.installRootFromQml("file:///Users/alice/app/qml/Library.qml"), "")
  assert.equal(c.installRootFromQml(""), "")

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
  assert.equal(c.isForbiddenWritePath("/Users/alice/Library/Application Support/Logos/LogosBasecamp/modules/parallel_shelf_core/x.dat", ""), true)
  assert.equal(c.isForbiddenWritePath("/Applications/LogosBasecamp.app/Contents/Resources/plugins/parallel_shelf/page-0.png", ""), true)

  // Allowed writable locations (module_data, caches, Downloads)
  assert.equal(c.isForbiddenWritePath("/home/alice/.local/share/Logos/LogosBasecamp/module_data/parallel_shelf_core/parallel-shelf/hold.pdf", viewDir), false)
  assert.equal(c.isForbiddenWritePath("/Users/alice/Library/Application Support/Logos/LogosBasecamp/module_data/parallel_shelf_core/parallel-shelf/page-0.png", viewDir), false)
  assert.equal(c.isForbiddenWritePath("/home/alice/.cache/Logos/LogosBasecamp/parallel-shelf/book.pdf", viewDir), false)
  assert.equal(c.isForbiddenWritePath("/Users/alice/Downloads/Parallel Shelf/book.pdf", viewDir), false)
})

test("catalogPointer puts own shared works first, F9 kept works second, then others within 50 works / 32 KiB", () => {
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

  // Byte-size cap (32 KiB): own work with early addedAt still beats huge newer others.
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
  assert.ok(ann3.works.some((w) => w.id === "tinyown"), "own book kept under 32 KiB cap")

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

test("a reader opening a LEZ book with the LNS Browser closed is told to open it", () => {
  const missing = c.readCidBlob({ ok: false, error: "module not loaded: lns_browser_core" })
  assert.equal(c.readerChainError(missing.error), c.BOOK_NEEDS_BROWSER)
  assert.equal(c.readerChainError(c.BROWSER_SLOW), c.BOOK_NEEDS_BROWSER)
  assert.equal(c.readerChainError("This file failed its SHA-256 check."), "This file failed its SHA-256 check.")
})

test("fetch_cid_to_dir replies: a file on disk, or fall back, or stop", () => {
  const sha = "6814f64427f035faaf789ebe6e7754cd6d06f9b61cf250c4649b1d53036ae58a"
  const good = c.readCidFile({ ok: true, value: JSON.stringify({ path: "/x/stage-1/lan-issue-03.pdf", sha256: sha.toUpperCase(), size: 26598171, filename: "lan-issue-03.pdf", content_type: "application/pdf", source: "LEZ" }) })
  assert.equal(good.ok, true)
  assert.equal(good.sha256, sha)
  assert.equal(good.size, 26598171)
  const oldCore = c.readCidFile({ ok: false, error: "Method fetch_cid_to_dir not found" })
  assert.equal(oldCore.ok, false)
  assert.equal(oldCore.final, false)
  const gone = c.readCidFile({ ok: false, error: "module not loaded: lns_browser_core" })
  assert.equal(gone.final, true)
  assert.equal(c.readCidFile({ ok: true, value: JSON.stringify({ path: "relative.pdf", sha256: sha, size: 1 }) }).ok, false)
  assert.equal(c.readCidFile({ ok: true, value: JSON.stringify({ path: "/a/../b.pdf", sha256: sha, size: 1 }) }).ok, false)
})

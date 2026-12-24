import QtQuick 2.15
import QtTest 1.2
import QtCore
import "../../src/qml"
import "bytes.js" as Bytes
import "../../src/qml/sandbox_images.js" as SandboxImg
import "../../src/qml/catalog.js" as Catalog

// QML screen tests for shelf card covers: own shared books draw their real
// cover from the file, not the small inline thumbnail.
// Run with tests/run-ui.sh.
Item {
    id: bench
    width: 960
    height: 680

    readonly property string dir: "/tmp/parallel-shelf-tests"

    Component { id: networkMaker; FakeNetwork {} }
    Component { id: installMaker; Install {} }
    Component { id: memoryMaker; Settings { category: "parallel_shelf_v1" } }

    // Test pictures, made here as the app's paint step makes them
    // (Canvas toDataURL("image/jpeg")): a white page and a real cover.
    Canvas {
        id: whitePaper
        width: 96
        height: 144
        renderTarget: Canvas.Image
        renderStrategy: Canvas.Immediate
        property bool done: false
        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            ctx.fillStyle = "#ffffff"
            ctx.fillRect(0, 0, width, height)
        }
        onPainted: done = true
    }

    Canvas {
        id: realPicture
        width: 96
        height: 144
        renderTarget: Canvas.Image
        renderStrategy: Canvas.Immediate
        property bool done: false
        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            ctx.fillStyle = "#1b2a4a"
            ctx.fillRect(0, 0, width, height)
            ctx.fillStyle = "#c0392b"
            ctx.fillRect(0, 30, width, 26)
            ctx.fillStyle = "#f1c40f"
            ctx.beginPath()
            ctx.arc(48, 100, 22, 0, Math.PI * 2)
            ctx.fill()
            ctx.fillStyle = "#ecf0f1"
            var i
            for (i = 0; i < 4; i++)
                ctx.fillRect(12, 6 + i * 5, 72 - i * 9, 2)
        }
        onPainted: done = true
    }

    TestCase {
        id: check
        name: "Covers"
        when: windowShown

        property var network: null
        property var memory: null

        function initTestCase() {
            Qt.application.organization = "parallel-shelf-tests"
            Qt.application.domain = "parallel-shelf.test"
            memory = memoryMaker.createObject(bench)
        }

        function forget() {
            memory.setValue("catalog", "")
            memory.setValue("shelf", "")
            memory.setValue("locals", "")
            memory.setValue("holds", "")
            memory.setValue("epoch", "")
            memory.setValue("downloaded", "")
            memory.sync()
        }

        function init() {
            forget()
            network = createTemporaryObject(networkMaker, bench)
        }

        function cleanup() {
            compare(network.mistakes, [], "calls the real modules would refuse")
        }

        function install(options) {
            var made = createTemporaryObject(installMaker, bench, { network: network })
            var name
            for (name in options || {}) made.basecamp[name] = options[name]
            return made
        }

        function running(person) {
            var library = person.shelf.library
            tryVerify(function () {
                return library.storageState === "running" && library.deliveryState === "running"
            }, 5000, "Storage and Delivery start")
        }

        function share(person, title, author, path) {
            var library = person.shelf.library
            var before = library.works.length
            library.share(title, author, path)
            tryVerify(function () {
                return !library.sharing && library.works.length === before + 1
            }, 20000, "the work is added")
        }

        function test_own_shared_epub_card_draws_its_own_cover() {
            var epub = dir + "/pride-and-prejudice-pg1342-noimages.epub"
            verify(Bytes.readFile(epub).length > 100000, "Pride and Prejudice EPUB fixture exists")
            var ana = install({ sandboxImagesEnabled: true })
            running(ana)
            share(ana, "Pride and Prejudice", "Jane Austen", epub)
            // The shelf list is rebuilt a moment later (0.3.13 batches rebuilds).
            tryVerify(function () { return ana.shelf.shown.length === 1 }, 5000, "the shelf shows the book")
            var work = ana.shelf.shown[0]
            verify(ana.shelf.library.isMine(work), "a book shared from disk is mine")
            // Test HOME is under /tmp, so there is no dest copy: the book's file is the share.
            compare(ana.shelf.library.destLooksReady(work), false)

            var cover = null
            tryVerify(function () {
                cover = findChild(ana.shelf, "cardCoverImage")
                return cover
                        && String(cover.source).indexOf("image://sandbox-media/") === 0
                        && cover.status === Image.Ready
            }, 20000, "the card cover loads")
            var epubUrl = SandboxImg.lookupCachedSandboxImage(ana.shelf.ensureSandboxRegistry(),
                                                             SandboxImg.epubCoverCacheKey(work.cid))
            verify(epubUrl, "the EPUB's own cover was drawn for the card")
            compare(String(cover.source), epubUrl, "the card shows the EPUB's own cover, not an inline thumbnail")
        }

        // A cover-file check put off because a share runs is done after it
        // (port review: it was marked settled first and then skipped).
        function test_cover_file_check_put_off_by_a_share_runs_after_it() {
            var ana = install()
            running(ana)
            var lib = ana.shelf.library
            var w = { cid: "zDvCoverCheckDeferred1", filename: "deferred.pdf", title: "Deferred" }
            lib.batchSharing = true
            lib.checkCoverFiles([w])
            verify(lib.bgCoverFilesDeferred, "the check waits for the share")
            verify(!lib.coverCheckSeen[w.cid], "a check put off is not marked done")
            lib.batchSharing = false
            lib.checkCoverFiles([w])
            verify(!!lib.coverCheckSeen[w.cid], "the book is checked after the share")
        }

        // ---- Blank white small covers -----------------------------------

        function jpegOf(canvas) {
            canvas.done = false
            canvas.requestPaint()
            tryVerify(function () { return canvas.done }, 5000, "the test picture is painted")
            var url = String(canvas.toDataURL("image/jpeg") || "")
            verify(url.indexOf("data:image/jpeg;base64,") === 0, "the canvas gives a JPEG")
            return url
        }

        function sharedPride(person) {
            var epub = dir + "/pride-and-prejudice-pg1342-noimages.epub"
            verify(Bytes.readFile(epub).length > 100000, "Pride and Prejudice EPUB fixture exists")
            share(person, "Pride and Prejudice", "Jane Austen", epub)
            tryVerify(function () { return network.history.length >= 1 }, 20000, "the shelf is announced")
            // Let the first announce's small cover settle.
            wait(500)
            var works = person.shelf.library.works
            var i
            for (i = 0; i < works.length; i++)
                if (works[i].title === "Pride and Prejudice") return works[i]
            fail("the shared book is on the shelf")
            return null
        }

        function workByCid(library, cid) {
            var i
            for (i = 0; i < library.works.length; i++)
                if (library.works[i].cid === cid) return library.works[i]
            return null
        }

        // The small cover each announcement carried for `cid` ("" for none).
        function sentCovers(cid) {
            var out = []
            var i
            for (i = 0; i < network.history.length; i++) {
                var ann = Catalog.readAnnouncement(network.history[i].body)
                var j
                for (j = 0; ann && ann.works && j < ann.works.length; j++)
                    if (ann.works[j].cid === cid) out.push(String(ann.works[j].coverPng || ""))
            }
            return out
        }

        function neverSent(b64, what) {
            var i
            for (i = 0; i < network.history.length; i++)
                verify(String(network.history[i].body).indexOf(b64) < 0, what + " is never in an announcement")
        }

        function test_white_small_cover_is_dropped_remade_and_never_sent() {
            var white = jpegOf(whitePaper)
            var real = jpegOf(realPicture)
            var whiteB64 = Catalog.cleanInlineCover(white)
            var realB64 = Catalog.cleanInlineCover(real)
            verify(whiteB64 && realB64 && whiteB64 !== realB64)
            console.log("white small cover: " + Catalog.inlineCoverInfo(whiteB64)
                        + ", size rule says blank: " + Catalog.inlineCoverLooksBlank(whiteB64))

            var ana = install()
            running(ana)
            var lib = ana.shelf.library
            lib.announceMinMs = 0
            var work = sharedPride(ana)
            var cid = work.cid
            tryVerify(function () { return (Number(lib.smallCoverTries[cid]) || 0) >= 1 }, 20000,
                      "the first announce tried a small cover")
            // Start from no small cover at all: none held, none saved.
            var path = lib.smallCoverPath(cid)
            if (path) {
                var dropped = null
                lib.dropSavedSmallCover(path, function (ok) { dropped = ok })
                tryVerify(function () { return dropped !== null }, 5000)
            }
            work.coverPng = ""
            lib.smallCoverTries = ({})

            // The small-cover paint step makes a white page first, a real cover after.
            var offered = []
            lib.smallCoverStep = function (url, done) {
                offered.push(url)
                done(offered.length === 1 ? white : real)
            }
            var before = network.history.length
            lib.retryAnnounce()
            tryVerify(function () { return network.history.length > before }, 20000, "announced again")

            compare(offered.length, 2, "the white small cover was dropped and made again")
            compare(Catalog.cleanInlineCover(work.coverPng), realB64, "the remade cover is kept")
            var sent = sentCovers(cid)
            compare(sent[sent.length - 1], realB64, "the remade cover goes out")
            neverSent(whiteB64, "the white small cover")
            if (path)
                compare(String(Bytes.readFile(path) || "").length, Catalog.b64decode(realB64).length,
                        "the remade cover is saved, not the white one")
        }

        function test_saved_blank_small_cover_is_remade_at_start() {
            var white = jpegOf(whitePaper)
            var real = jpegOf(realPicture)
            var whiteB64 = Catalog.cleanInlineCover(white)
            var realB64 = Catalog.cleanInlineCover(real)

            var ana = install()
            running(ana)
            var work = sharedPride(ana)
            var cid = work.cid
            var path = ana.shelf.library.smallCoverPath(cid)
            if (!path)
                skip("no data folder for small covers on this host (HOME under /tmp)")
            tryVerify(function () {
                memory.sync()
                return String(memory.value("shelf", "")).indexOf(cid) >= 0
            }, 5000, "own shelf saved to Settings")
            // A white small cover the size rule let through was saved for the book.
            tryVerify(function () { return (Number(ana.shelf.library.smallCoverTries[cid]) || 0) >= 1 }, 20000,
                      "the first announce tried a small cover")
            var wrote = null
            ana.shelf.library.files.writeAll(path, Catalog.b64decode(whiteB64), function (ok) { wrote = ok })
            tryVerify(function () { return wrote !== null }, 5000)
            verify(wrote, "the white small cover is saved")
            compare(String(Bytes.readFile(path) || "").length, Catalog.b64decode(whiteB64).length)
            ana.destroy()
            wait(50)
            memory.sync()
            // No one else on the network: no announcement hands the book a
            // cover, so the card's small cover can only come from the file.
            var before = network
            network = createTemporaryObject(networkMaker, bench)

            // Start again.
            var again = install()
            var lib = again.shelf.library
            // The fake core's data folder, as the first run learned it (a real
            // Basecamp's module_data guess matches its core; this fake's does not).
            lib.files.rememberCoreDataDir(path)
            compare(lib.smallCoverPath(cid), path, "the same small cover file as before")
            var offered = []
            lib.smallCoverStep = function (url, done) {
                offered.push(url)
                done(real)
            }
            running(again)
            tryVerify(function () {
                var w = workByCid(lib, cid)
                return w && Catalog.cleanInlineCover(w.coverPng) === realB64
            }, 20000, "the first announce after the start read the white file, dropped it and remade it")
            verify(offered.length >= 1, "the small cover was made again")
            tryVerify(function () {
                return String(Bytes.readFile(path) || "").length === Catalog.b64decode(realB64).length
            }, 5000, "the remade cover replaced the white file")
            neverSent(whiteB64, "the saved white small cover")
            var i
            for (i = 0; i < before.history.length; i++)
                verify(String(before.history[i].body).indexOf(whiteB64) < 0,
                       "the saved white small cover was never in an announcement")
        }
    }
}

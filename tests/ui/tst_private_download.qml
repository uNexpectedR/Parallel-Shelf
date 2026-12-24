import QtQuick 2.15
import QtTest 1.2
import QtCore
import TestFileBytes 1.0
import "../../src/qml"
import "bytes.js" as Bytes
import "../../src/qml/catalog.js" as Catalog

// Download asks how: the normal way, or privately through the mixnet.
Item {
    id: bench
    width: 960
    height: 680

    Component { id: networkMaker; FakeNetwork {} }
    Component { id: installMaker; Install {} }
    Component { id: memoryMaker; Settings { category: "parallel_shelf_v1" } }

    TestCase {
        id: check
        name: "PrivateDownload"
        when: windowShown

        property var network: null
        property var memory: null
        property string savedPath: ""

        function initTestCase() {
            Qt.application.organization = "parallel-shelf-tests"
            Qt.application.domain = "parallel-shelf.test"
            memory = memoryMaker.createObject(bench)
        }

        function init() {
            var keys = ["catalog", "shelf", "locals", "holds", "epoch", "downloaded", "readingPositions",
                        "overrides", "withdrawn", "kept", "privates", "dests"]
            keys.forEach(function (k) { memory.setValue(k, "") })
            memory.sync()
            savedPath = ""
            network = createTemporaryObject(networkMaker, bench)
        }

        function cleanup() {
            compare(network.mistakes, [], "calls the real modules would refuse")
        }

        function install(options) {
            var ben = createTemporaryObject(installMaker, bench, { network: network })
            Object.assign(ben.basecamp, options || {})
            var lib = ben.shelf.library
            lib.files.coreDataDir = Catalog.folderOf(TestFileBytes.holdFile("zDvCoreFolder"))
            lib.fetchPollIntervalMs = 60
            lib.privateRetryMs = 50
            lib.privateWarmUpMs = 0
            lib.saveReady.connect(function (w, path) { check.savedPath = path })
            tryVerify(function () { return lib.storageState === "running" && lib.deliveryState === "running" }, 5000)
            return ben
        }

        function publish(ben, title, filename, bytes, announced) {
            var cid = network.put(bytes)
            var work = { id: title.toLowerCase().replace(/ /g, "-") + Date.now(), title: title, author: "Cleo", kind: "book",
                         filename: filename, cid: cid, size: announced || bytes.length, addedAt: Date.now() }
            network.send(null, Catalog.TOPIC, Catalog.catalogPointer(network.put(Catalog.catalogDocument([work])), [work]))
            tryVerify(function () { return !!shown(ben, cid) }, 5000, "the book is on Parallel Shelf")
            return shown(ben, cid)
        }

        function shown(ben, cid) {
            return ben.shelf.shownOthers.filter(function (w) { return w.cid === cid })[0]
        }

        function asked(ben, method, cid) {
            return ben.basecamp.calls.filter(function (c) {
                return c.module === "storage_module" && c.method === method && c.args[0] === cid
            }).map(function (c) { return c.args })
        }

        function press(ben, name) {
            var button = findChild(ben.shelf, name)
            verify(button && button.visible, name + " is there")
            waitForRendering(ben.shelf)
            mouseClick(button)
        }

        function popup(ben) { return findChild(ben.shelf, "shelf.download.dialog") }

        function askFor(ben, work) {
            ben.shelf.askDownload(work)
            tryVerify(function () { return popup(ben).visible }, 3000, "Download asks how")
        }

        // Nothing about this book was asked for, or offered, in the open.
        function onlyPrivate(ben, cid) {
            asked(ben, "downloadToUrl", cid).forEach(function (a) { compare([a[4], a[5]], [true, false]) })
            asked(ben, "fetch", cid).forEach(function (a) { compare([a[1], a[2]], [true, false]) })
            asked(ben, "downloadManifest", cid).forEach(function (a) { compare([a[1], a[2]], [true, false]) })
            asked(ben, "downloadChunks", cid).forEach(function (a) { compare([a[3], a[4]], [true, false]) })
            compare(asked(ben, "setAdvertise", cid).length, 0, "never offered to others")
            verify(!ben.basecamp.advertised[cid], "never offered to others")
        }

        function test_private_from_the_card_is_saved_and_never_shared_on() {
            var ben = install()
            var body = "A book fetched through the mixnet.\n"
            var work = publish(ben, "Quiet Book", "quiet.txt", body)
            var face = null
            tryVerify(function () { face = findChild(findChild(ben.shelf, "rightCase"), "cardFace"); return !!face }, 8000)
            tryCompare(face.parent, "opacity", 1, 8000)
            compare(findChild(ben.shelf, "cardPrivateButton"), null, "only under the pointer")
            mouseMove(face, face.width / 2, face.height / 2)
            tryVerify(function () { return !!findChild(ben.shelf, "cardPrivateButton") }, 2000)
            press(ben, "cardPrivateButton")
            tryVerify(function () { return popup(ben).visible }, 3000, "the popup explains it first")
            compare(asked(ben, "downloadToUrl", work.cid).length, 0, "nothing is fetched before you choose")
            verify(findChild(popup(ben), "shelf.download.private.text").text.indexOf("through the mixnet") > 0)
            verify(findChild(popup(ben), "shelf.download.private.text").text.indexOf("about 2 minutes") > 0, "says how long")

            press(ben, "shelf.download.private")
            verify(!popup(ben).visible)
            verify(ben.shelf.notice.indexOf("“Quiet Book”: Finding a route through the mixnet.") === 0, ben.shelf.notice)
            tryVerify(function () { return savedPath !== "" }, 8000, "saved to Downloads")
            compare(Bytes.readFile(savedPath), body)
            compare(asked(ben, "downloadToUrl", work.cid).length, 1)
            verify(ben.shelf.library.isKept(work))
            onlyPrivate(ben, work.cid)

            // Opening it uses the copy here.
            ben.shelf.open(work)
            tryVerify(function () { return ben.shelf.readingPages.length > 0 }, 5000)
            ben.shelf.closeReader()
            compare(asked(ben, "downloadToUrl", work.cid).length, 1)
            onlyPrivate(ben, work.cid)

            // The list this computer sends does not say it has the book.
            var lib = ben.shelf.library
            verify(!lib.announcePriority().keptCids[work.cid])
            lib.attachInlineCovers([lib.workByCid(work.cid)])
            compare(lib.smallCoverTries[work.cid], undefined, "sends no cover made here")

            // Nor does it offer the book after a restart.
            ben.destroy()
            wait(0)
            var later = install()
            verify(later.shelf.library.isPrivate(work.cid))
            verify(later.shelf.library.wantedReadvertiseCids().indexOf(work.cid) < 0)
        }

        // What others could learn from this computer without a book being shared.
        function test_nothing_tells_what_you_read() {
            var ben = install()
            var lib = ben.shelf.library
            var work = publish(ben, "Quiet Reading", "quiet-reading.txt", "Only for me.\n")
            var plain = publish(ben, "Plain Reading", "plain-reading.epub", "PK plain")
            function sent(cid) { return lib.worksToSend().some(function (w) { return w.cid === cid }) }
            function lists() { return ben.basecamp.calls.filter(function (c) { return c.method === "uploadInit" || c.method === "send" }).length }

            // Two lists heard make the longest one known here, and it is still nobody's business.
            lib.largestCatalog = 1
            lib.shelfSettled()
            wait(200)
            verify(!lib.hasAnnounceWorks)
            compare(lists(), 0, "a reader who shares nothing sends nothing")

            compare(lib.epubPrefetchBlock(plain), "", "a cover may be drawn from the book")
            lib.downloadPrivately(work, false)
            verify(lib.epubPrefetchBlock(plain) !== "", "not once you download privately")
            tryVerify(function () { return lib.isKept(work) }, 8000)
            verify(sent(work.cid), "others list it too")
            lib.heardCids = new Map()
            verify(!sent(work.cid), "nobody else lists it: it would say you have it")
            verify(sent(plain.cid))
        }

        // Kept, but nobody else lists them: a list sent now would have no books in it.
        function test_with_private_books_only_nothing_is_sent() {
            var ben = install(), cid = publish(ben, "Only Mine", "only-mine.txt", "Only for me.\n").cid
            ben.shelf.library.downloadPrivately(shown(ben, cid), false)
            tryVerify(function () { return ben.shelf.library.isKept({ cid: cid }) }, 8000)
            wait(700)       // the settings are written
            network = createTemporaryObject(networkMaker, bench)
            var later = install()
            verify(later.shelf.library.isKept({ cid: cid }), "still here at the next start")
            wait(2500)
            compare(later.basecamp.calls.filter(function (c) { return c.method === "send" }).length, 0)
        }

        function test_normal_and_cancel() {
            var ben = install()
            var work = publish(ben, "Open Book", "open.txt", "A book fetched the usual way.\n")
            askFor(ben, work)
            press(ben, "shelf.download.cancel")
            verify(!popup(ben).visible)
            compare(asked(ben, "downloadToUrl", work.cid).length, 0)

            // A private try that was given up does not make Normal private.
            ben.shelf.library.downloadPrivately(work, false)
            ben.shelf.library.cancelPrivate(work.cid)
            verify(ben.shelf.library.isPrivate(work.cid))
            askFor(ben, work)
            press(ben, "shelf.download.normal")
            tryVerify(function () { return savedPath !== "" }, 8000)
            compare(asked(ben, "downloadToUrl", work.cid)[0].slice(4), [false, true])
            verify(!ben.shelf.library.isPrivate(work.cid))

            // It is here now: nothing to choose.
            savedPath = ""
            ben.shelf.askDownload(work)
            tryVerify(function () { return savedPath !== "" }, 8000)
            verify(!popup(ben).visible)
        }

        function test_another_book_opens_while_one_comes_privately() {
            var ben = install({ hangDownloadToUrl: true })
            var body = "The slow one, " + Array(40).join("page ")
            var slow = publish(ben, "Slow Book", "slow.txt", body)
            var other = publish(ben, "Other Book", "other.txt", "Read me meanwhile.\n")
            askFor(ben, slow)
            press(ben, "shelf.download.private")
            tryVerify(function () { return asked(ben, "downloadToUrl", slow.cid).length === 1 }, 3000)
            var dest = ben.basecamp.lastDownloadToUrlDest

            verify(ben.shelf.notice.indexOf("about a minute") > 0, ben.shelf.notice)
            ben.shelf.library.privateFetches[slow.cid].aliveMs -= 100000
            tryVerify(function () { return ben.shelf.notice.indexOf("“Slow Book”: Still finding a route") === 0 }, 3000, ben.shelf.notice)

            // A long title does not push the line into the search box.
            var line = findChild(ben.shelf, "shelf.notice")
            var search = findChild(ben.shelf, "shelf.search")
            ben.shelf.notice = "A long title. ".repeat(20) + ben.shelf.notice
            verify(line.lineCount > 2)
            tryVerify(function () { return search.y >= line.y + line.height }, 1000, "the search box makes room")
            ben.shelf.notice = ""

            // Storage sets up a private download before it answers others.
            ben.basecamp.hangDownloadToUrl = false
            ben.shelf.library.privateAsking = true
            var said = []
            ben.shelf.library.fetchStatusChanged.connect(function (w, note) { if (w.cid === other.cid) said.push(note) })
            ben.shelf.open(other)
            tryVerify(function () { return ben.shelf.readingPages.length > 0 }, 5000, "the other book opens")
            verify(said[0].indexOf("this book waits a few seconds") > 0, said[0])
            compare(said[1], "Downloading…")
            ben.shelf.closeReader()

            // Opening the slow one waits for the private download.
            ben.shelf.open(slow)
            tryVerify(function () { return ben.shelf.readingNote.indexOf("mixnet") > 0 }, 3000, ben.shelf.readingNote)
            verify(TestFileBytes.writePiece(dest, 0, body.substring(0, 50)))
            tryVerify(function () { return ben.shelf.readingNote.indexOf("%") > 0 }, 3000, "says how far it is")

            // The longer waits are explained, in the book view, the popup and
            // the line on the shelf.
            var lib = ben.shelf.library
            verify(ben.shelf.readingNote.indexOf("How the mixnet works, 1 of 6") > 0, ben.shelf.readingNote)
            lib.privateFetches[slow.cid].startMs -= 15000
            tryVerify(function () { return ben.shelf.readingNote.indexOf("How the mixnet works, 2 of 6") > 0 }, 3000, ben.shelf.readingNote)
            lib.privateFetches[slow.cid].aliveMs -= 30000
            tryVerify(function () { return ben.shelf.readingNote.indexOf("route is slow") > 0 }, 3000, ben.shelf.readingNote)
            var card = findChild(ben.shelf, "rightCase").cardByCid.get(slow.cid)
            verify(findChild(card, "cardFetchBar").visible, "on its card too")
            verify(findChild(card, "cardFetchPct").text.indexOf("%") > 0)
            askFor(ben, slow)
            verify(findChild(popup(ben), "shelf.download.status").text.indexOf("%. The route is slow") > 0)
            press(ben, "shelf.download.normal")
            verify(!popup(ben).visible, "Close leaves it running")
            askFor(ben, slow)
            verify(TestFileBytes.writePiece(dest, 0, body))
            tryVerify(function () { return ben.shelf.readingPages.length > 0 && savedPath !== "" }, 5000, "opens and is saved")
            verify(!popup(ben).visible, "the popup closes when the book is here")
            ben.shelf.closeReader()
            compare(asked(ben, "downloadToUrl", slow.cid).length, 1)
            onlyPrivate(ben, slow.cid)
        }

        function test_refused_stopped_and_stalled() {
            // Not asked for before Storage is connected to the mixnet.
            var ben = install({ firstDownloadError: "Failed to start download." })
            var lib = ben.shelf.library
            var work = publish(ben, "Early Book", "early.txt", "Asked for a little too early.\n", 900)
            askFor(ben, work)
            lib.privateWarmUpMs = Date.now() - lib.storageStartedAt + 1200
            press(ben, "shelf.download.private")
            wait(500)
            compare(asked(ben, "downloadToUrl", work.cid).length, 0, "waits, so other downloads do not")
            tryVerify(function () { return savedPath !== "" }, 8000, "asked again, and whole whatever size was announced")
            compare(asked(ben, "downloadToUrl", work.cid).length, 2)
            onlyPrivate(ben, work.cid)

            // One that breaks off on the way is asked for again.
            savedPath = ""
            ben.basecamp.downloadsLosingPieces = 1
            var broken = publish(ben, "Broken Book", "broken.txt", Array(40).join("piece "))
            askFor(ben, broken)
            press(ben, "shelf.download.private")
            tryVerify(function () { return savedPath !== "" }, 8000, "whole the second time")
            compare(Bytes.readFile(savedPath), Array(40).join("piece "))
            compare(asked(ben, "downloadToUrl", broken.cid).length, 2)

            ben.basecamp.hangDownloadToUrl = true
            var other = publish(ben, "Stopped Book", "stopped.txt", "Never arrives.\n")
            askFor(ben, other)
            press(ben, "shelf.download.private")
            tryVerify(function () { return asked(ben, "downloadToUrl", other.cid).length === 1 }, 3000)
            askFor(ben, other)
            press(ben, "shelf.download.cancel")
            compare(asked(ben, "downloadCancel", other.cid).length, 1)
            compare(Object.keys(lib.privateFetches).length, 0)
            verify(ben.shelf.notice.indexOf("stopped") > 0, ben.shelf.notice)
            var card = findChild(ben.shelf, "rightCase").cardByCid.get(other.cid)
            verify(!card.openReady && !card.fetchPending, "its card offers the private way again")

            // Opening it later still goes the private way; a stall says so.
            lib.privateStallMs = 200
            ben.shelf.open(other)
            tryVerify(function () { return ben.shelf.readingFailed }, 5000)
            verify(ben.shelf.readingNote.indexOf("did not get through") > 0, ben.shelf.readingNote)
            ben.shelf.closeReader()
            onlyPrivate(ben, other.cid)
        }
    }
}

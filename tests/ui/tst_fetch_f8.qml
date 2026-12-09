import QtQuick 2.15
import QtTest 1.2
import QtCore
import TestFileBytes 1.0
import "../../src/qml"
import "bytes.js" as Bytes
import "../../src/qml/catalog.js" as Catalog

Item {
    id: bench
    width: 960
    height: 680

    readonly property string dir: "/tmp/parallel-shelf-tests"

    Component { id: networkMaker; FakeNetwork {} }
    Component { id: installMaker; Install {} }
    Component { id: memoryMaker; Settings { category: "parallel_shelf_v1" } }

    TestCase {
        id: check
        name: "FetchDependableF8"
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
            memory.setValue("textFontSize", 17)
            memory.setValue("readingPositions", "")
            memory.setValue("overrides", "")
            memory.setValue("withdrawn", "")
            memory.setValue("kept", "")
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

        function countDownloadToUrl(person, cid) {
            var n = 0
            var i
            for (i = 0; i < person.basecamp.calls.length; i++) {
                var c = person.basecamp.calls[i]
                if (c.module === "storage_module" && c.method === "downloadToUrl"
                        && (!cid || String(c.args[0]) === String(cid)))
                    n++
            }
            return n
        }

        function publishRemoteBook(id, title, filename, bytes) {
            var cid = network.put(bytes)
            var work = {
                id: id,
                title: title,
                author: "Remote Author",
                kind: "book",
                filename: filename,
                cid: cid,
                size: bytes.length,
                addedAt: Date.now()
            }
            var catCid = network.put(Catalog.catalogDocument([work]))
            network.send(null, Catalog.TOPIC, Catalog.catalogPointer(catCid, [work]))
            return work
        }

        function test_poll_opens_when_done_event_never_arrives() {
            var ben = install({ hangDownloadToUrl: true })
            running(ben)
            ben.shelf.library.fetchPollIntervalMs = 80

            var body = "Chapter 1. The river runs wide across the valley.\n"
                     + "Chapter 2. Morning light on the harbor.\n"
            var work = publishRemoteBook("f8-poll-1", "Silent Done Book", "silent-done.txt", body)
            tryVerify(function () { return ben.shelf.shownOthers.length === 1 }, 5000,
                      "remote book appears on Parallel Shelf")

            ben.shelf.open(ben.shelf.shownOthers[0])
            tryVerify(function () { return ben.basecamp.lastDownloadToUrlDest.length > 0 }, 5000,
                      "downloadToUrl started with a destination path")
            var dest = ben.basecamp.lastDownloadToUrlDest

            // Write a partial chunk first so a stale fileSize cache would stay stuck at < 100%.
            var part = body.substring(0, 12)
            verify(TestFileBytes.writePiece(dest, 0, part))
            tryVerify(function () { return ben.shelf.library.fetchProgress > 0 && ben.shelf.library.fetchProgress < 1 }, 3000,
                      "poll observes partial growth on disk")
            compare(ben.shelf.readingPages.length, 0, "partial file does not open prematurely")

            // Now finish writing the full file on disk with NO storageDownloadDone event.
            verify(TestFileBytes.writePiece(dest, 0, body))
            tryVerify(function () { return ben.shelf.readingPages.length > 0 }, 5000,
                      "reader opens once polled disk size reaches work size without done event")
            compare(ben.shelf.readingPages.join(""), body)
            compare(countDownloadToUrl(ben, work.cid), 1)
            ben.shelf.closeReader()
        }

        function test_two_opens_dedupe_to_one_downloadToUrl() {
            var ben = install({ hangDownloadToUrl: true })
            running(ben)
            ben.shelf.library.fetchPollIntervalMs = 80

            var body = "Two opens join one in-flight download without duplicating downloadToUrl."
            var work = publishRemoteBook("f8-dedupe-1", "Dedupe Book", "dedupe.txt", body)
            tryVerify(function () { return ben.shelf.shownOthers.length === 1 }, 5000)

            var remoteWork = ben.shelf.shownOthers[0]
            ben.shelf.open(remoteWork)
            tryVerify(function () { return ben.basecamp.lastDownloadToUrlDest.length > 0 }, 5000)
            var dest = ben.basecamp.lastDownloadToUrlDest
            compare(countDownloadToUrl(ben, work.cid), 1)

            // Write partial bytes so progress > 0, close and reopen, and also request Download.
            verify(TestFileBytes.writePiece(dest, 0, body.substring(0, 20)))
            tryVerify(function () { return ben.shelf.library.fetchProgress > 0 }, 3000)

            ben.shelf.closeReader()
            ben.shelf.open(remoteWork)
            wait(120)
            compare(countDownloadToUrl(ben, work.cid), 1,
                    "second open joins in-flight download instead of calling downloadToUrl again")
            verify(ben.shelf.library.fetchProgress > 0, "rejoined open shares progress")

            var savedPath = ""
            ben.shelf.library.saveReady.connect(function (w, p) {
                if (w && w.cid === work.cid) savedPath = p
            })
            ben.shelf.download(remoteWork)
            wait(120)
            compare(countDownloadToUrl(ben, work.cid), 1,
                    "Download joins in-flight download instead of calling downloadToUrl again")

            // Complete the single in-flight file on disk; both open and Download succeed.
            verify(TestFileBytes.writePiece(dest, 0, body))
            tryVerify(function () {
                return ben.shelf.readingPages.length > 0 && savedPath.length > 0
            }, 5000, "both open and Download finish from the single download")
            compare(ben.shelf.readingPages.join(""), body)
            compare(Bytes.readFile(savedPath), body)
            compare(countDownloadToUrl(ben, work.cid), 1)
            ben.shelf.closeReader()
        }

        function test_stalled_fetch_shows_message_and_retry() {
            var ben = install({ hangDownloadToUrl: true })
            running(ben)
            ben.shelf.library.fetchPollIntervalMs = 60
            ben.shelf.library.fetchStallMs = 250

            var body = "Recovered after pressing Retry in the reader."
            var work = publishRemoteBook("f8-stall-1", "Stalled Book", "stalled.txt", body)
            tryVerify(function () { return ben.shelf.shownOthers.length === 1 }, 5000)

            ben.shelf.open(ben.shelf.shownOthers[0])
            tryVerify(function () {
                return String(ben.shelf.readingNote) === Catalog.STALLED_BOOK
            }, 4000, "stalled fetch shows plain unreachable message after fetchStallMs")
            compare(ben.shelf.readingNote, "No one who has this book is reachable right now. Try again later.")

            var retryBtn = ben.shelf.readerPanel.retryButton
            verify(retryBtn !== null)
            tryVerify(function () { return retryBtn.visible }, 2000, "Retry button is visible")
            compare(ben.shelf.readerPanel.fetching, false)

            // Network recovers; pressing Retry fetches and opens the book.
            ben.basecamp.hangDownloadToUrl = false
            waitForRendering(retryBtn)
            mouseClick(retryBtn)
            tryVerify(function () { return ben.shelf.readingPages.length > 0 }, 5000,
                      "Retry fetches and opens the book")
            compare(ben.shelf.readingPages.join(""), body)
            compare(countDownloadToUrl(ben, work.cid), 2)
            ben.shelf.closeReader()
        }
    }
}

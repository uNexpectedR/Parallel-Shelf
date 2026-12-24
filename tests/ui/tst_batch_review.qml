import QtQuick 2.15
import QtTest 1.2
import QtCore
import TestFileBytes 1.0
import "../../src/qml/catalog.js" as Catalog
import "bytes.js" as Bytes

// The review list of a batch of free books, and the switch between Covers and Spines.
Item {
    id: bench
    width: 960
    height: 680

    Component { id: networkMaker; FakeNetwork {} }
    Component { id: installMaker; Install {} }
    Component { id: memoryMaker; Settings { category: "parallel_shelf_v1" } }

    TestCase {
        id: check
        name: "BatchReview"
        when: windowShown

        property var network: null
        property var memory: null

        function initTestCase() {
            Qt.application.organization = "parallel-shelf-tests"
            Qt.application.domain = "parallel-shelf.test"
            memory = memoryMaker.createObject(bench)
        }

        function forget() {
            ["catalog", "shelf", "locals", "holds", "epoch", "downloaded", "overrides", "withdrawn", "hiddenCards", "kept",
             "dests", "drawnCovers"].forEach(function (k) { memory.setValue(k, "") })
            memory.setValue("shelfView", "covers")
            memory.sync()
        }

        function init() {
            forget()
            network = createTemporaryObject(networkMaker, bench)
        }

        function cleanup() {
            compare(network.mistakes, [], "calls the real modules would refuse")
            forget()
        }

        function install(options) {
            var made = createTemporaryObject(installMaker, bench, { network: network })
            for (var name in options || {}) made.basecamp[name] = options[name]
            tryVerify(function () { return made.shelf.library.storageState === "running" && made.shelf.library.deliveryState === "running" }, 8000)
            return made
        }

        // n downloaded books, in the review list of the Add window.
        function review(person, n) {
            var items = [], written = 0
            for (var i = 0; i < n; i++) {
                items.push({ path: TestFileBytes.stageDest("review-" + i + ".txt"), title: "Review " + i, author: "Writer " + i, status: "ready", error: "" })
                Bytes.writeFile(items[i].path, "The text of review " + i, function () { written++ })
            }
            tryVerify(function () { return written === n }, 5000)
            person.shelf.library.fetchedBatchForAdd = items.map(function (it) { return it.path })
            person.shelf.openAdd()
            person.shelf.uploadPanel.setBatchItems(items, 0)
            waitForRendering(person.shelf.uploadPanel)
            return items
        }

        // Cancelled while its list is on the way out: the book is on the shelf already.
        function test_the_file_of_a_book_on_the_shelf_is_never_deleted() {
            var ana = install(), lib = ana.shelf.library, up = ana.shelf.uploadPanel
            var path = review(ana, 1)[0].path, cancelled = false
            lib.worksChanged.connect(function () {
                if (cancelled || !lib.batchSharing || !lib.ownWorks().length) return
                cancelled = true
                Qt.callLater(function () { up.cancel() })
            })
            up.triggerBatchShare(false)
            tryVerify(function () { return cancelled && !lib.batchSharing && !lib.sharing }, 10000)
            wait(300)
            compare(lib.ownWorks().length, 1, "it is on the shelf")
            compare(ana.basecamp.discardCalls.indexOf(path), -1, "so its file is not thrown away")
        }

        function test_the_next_download_is_shown_after_escape() {
            var ana = install({ gutenbergFiles: { "1342": { base64: Qt.btoa("A new book"), filename: "new.txt", contentType: "text/plain", source: "Project Gutenberg" } } })
            var lib = ana.shelf.library, up = ana.shelf.uploadPanel
            var items = review(ana, 3)
            ana.shelf.forceActiveFocus()
            keyClick(Qt.Key_Escape)
            verify(!ana.shelf.adding)
            ana.shelf.openAdd()
            lib.startFreeBookFetch("gutenberg", "1342", "New Book", "New Writer", "")
            tryVerify(function () { return !!lib.fetchedForAdd }, 8000)
            wait(200)
            compare(items.filter(function (it) { return ana.basecamp.discardCalls.indexOf(it.path) >= 0 }).length, 3, "the old downloads made way")
            verify(!up.batchMode, "the new book is what the window shows")
        }

        function test_a_corrected_title_outlives_scrolling() {
            var ana = install(), up = ana.shelf.uploadPanel
            review(ana, 14)
            var list = findChild(up, "shelf.add.batchList"), field = findChild(up, "shelf.add.batchTitle.1")
            verify(list && field)
            field.text = "Corrected"
            compare(up.batchItems[1].title, "Corrected")
            list.positionViewAtEnd()
            tryVerify(function () { return !findChild(up, "shelf.add.batchTitle.1") }, 3000)
            list.positionViewAtBeginning()
            tryVerify(function () { return !!findChild(up, "shelf.add.batchTitle.1") }, 3000)
            compare(up.batchItems[1].title, "Corrected")
        }

        function test_covers_go_on_after_a_look_at_the_spines_data() { return [{ tag: "no look", look: false }, { tag: "look", look: true }] }
        function test_covers_go_on_after_a_look_at_the_spines(data) {
            var ana = install({ sandboxImagesEnabled: true }), left = ana.shelf.findNamed(ana.shelf, "leftCase"), works = []
            for (var i = 0; i < 40; i++)
                works.push({ id: "own-" + i, cid: "zDvCoverOrSpine" + (1000 + i), title: "Book " + i, author: "Writer", filename: "b" + i + ".pdf",
                             kind: "book", size: 1000, addedAt: i + 1, mine: true })
            left.revealGraceMs = 100
            ana.shelf.library.works = works
            ana.shelf.refreshNow()
            tryVerify(function () { return left.grid.count > 0 && left.staggerQueue.length > 0 }, 5000)
            if (data.look) {
                ana.shelf.setShelfView("spines")
                tryVerify(function () { return left.isSpines }, 2000)
                ana.shelf.setShelfView("covers")
            }
            tryVerify(function () { return left.grid.count === 40 }, 8000, "every book comes")
        }
    }
}

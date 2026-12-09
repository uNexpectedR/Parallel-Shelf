import QtQuick 2.15
import QtTest 1.2
import QtCore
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
        name: "ShareHistoryF12"
        when: windowShown

        property var network: null
        property var memory: null

        function initTestCase() {
            Qt.application.organization = "parallel-shelf-tests"
            Qt.application.domain = "parallel-shelf.test"
            memory = memoryMaker.createObject(bench)
            forget()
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

        function file(name, content) {
            var path = dir + "/" + name
            var written = false
            Bytes.writeFile(path, content, function () { written = true })
            tryVerify(function () { return written }, 5000)
            return path
        }

        function findNamed(node, name) {
            if (!node) return null
            if (node.objectName === name) return node
            var kids = node.children || []
            var i
            for (i = 0; i < kids.length; i++) {
                var hit = findNamed(kids[i], name)
                if (hit) return hit
            }
            return null
        }

        function publishCatalog(worksList) {
            var catCid = network.put(Catalog.catalogDocument(worksList))
            network.send(null, Catalog.TOPIC, Catalog.catalogPointer(catCid, worksList))
            return catCid
        }

        function hasCid(list, cid) {
            var i
            for (i = 0; i < (list || []).length; i++) {
                if (list[i] && list[i].cid === cid) return true
            }
            return false
        }

        function test_share_survives_busy_history_republish_and_same_cid() {
            var bookBytes = "Farewell to Westphalia Foss Edition -- shared locally while busy catalog history replays."
            var filename = "farewell-to-westphalia-foss-edition.txt"
            var localPath = file(filename, bookBytes)
            var expectedCid = network.put(bookBytes)
            compare(expectedCid, Bytes.address(bookBytes))

            // Populate history with >50 works across multiple catalogs (mirroring
            // the live 57-book topic), including several copies of the same title
            // and remote entries carrying the exact CID the share will produce.
            var cat1 = []
            var cat2 = []
            var i
            for (i = 0; i < 29; i++) {
                var b1 = "Other peer copy A-" + i + " of Farewell to Westphalia Foss Edition."
                var c1 = network.put(b1)
                cat1.push({
                    id: "hist-a-" + i,
                    title: i % 2 === 0 ? "Farewell to Westphalia Foss Edition" : ("Pride and Prejudice " + i),
                    author: "Other Peer",
                    kind: "book",
                    filename: i % 2 === 0 ? filename : ("book-" + i + ".txt"),
                    cid: c1,
                    size: b1.length,
                    addedAt: 1000 + i
                })
            }
            cat1.push({
                id: "hist-same-cid-1",
                title: "Farewell to Westphalia Foss Edition",
                author: "Jarrad Hope and Peter Ludlow",
                kind: "book",
                filename: filename,
                cid: expectedCid,
                size: bookBytes.length,
                addedAt: 1500
            })
            for (i = 0; i < 25; i++) {
                var b2 = "Other peer copy B-" + i + " of Farewell to Westphalia Foss Edition."
                var c2 = network.put(b2)
                cat2.push({
                    id: "hist-b-" + i,
                    title: "Farewell to Westphalia Foss Edition",
                    author: "Another Peer",
                    kind: "book",
                    filename: filename,
                    cid: c2,
                    size: b2.length,
                    addedAt: 2000 + i
                })
            }
            cat2.push({
                id: "hist-same-cid-2",
                title: "Farewell to Westphalia Foss Edition",
                author: "Another Peer",
                kind: "book",
                filename: filename,
                cid: expectedCid,
                size: bookBytes.length,
                addedAt: 2500
            })
            publishCatalog(cat1)
            publishCatalog(cat2)

            var ana = install()
            ana.shelf.library.historyFallbackMs = 50
            running(ana)

            tryVerify(function () {
                return ana.shelf.library.works.length >= 55
                    && ana.shelf.shownOthers.length >= 55
            }, 5000, "history catalogs loaded onto Parallel Shelf")
            compare(ana.shelf.shownMine.length, 0, "Your Shelf starts empty before sharing")
            verify(hasCid(ana.shelf.shownOthers, expectedCid),
                   "remote copy with same CID starts on Parallel Shelf")

            // Reproduce F12: a background republish finishes while Share's uploadUrl
            // is still in flight, and another catalog with the same CID arrives mid-share.
            var histBefore = network.history.length
            ana.basecamp.holdUploadDone = true
            ana.shelf.library.publishCatalog()
            compare(ana.shelf.library.catalogBusy, true, "background republish started")

            ana.shelf.library.share("Farewell to Westphalia Foss Edition",
                                    "Jarrad Hope and Peter Ludlow",
                                    localPath)
            compare(ana.shelf.library.sharing, true, "share started")

            var duringCatCid = publishCatalog([{
                id: "hist-during-same-cid",
                title: "Farewell to Westphalia Foss Edition",
                author: "During Peer",
                kind: "book",
                filename: filename,
                cid: expectedCid,
                size: bookBytes.length,
                addedAt: 900
            }])

            tryVerify(function () {
                return !ana.shelf.library.catalogBusy
                    && ana.basecamp.heldUploadDoneSteps.length === 1
                    && ana.shelf.library.fileSession.length > 0
                    && ana.shelf.library.fetchedCatalogs[duringCatCid] === true
                    && network.history.length >= histBefore + 2
            }, 5000, "background republish and during-share catalog completed while uploadUrl held")

            // The background republish must NOT abort or falsely complete the active share.
            compare(ana.shelf.library.sharing, true,
                    "share stays active until its own upload and catalog publish finish")

            // Now let uploadUrl complete and finish the share.
            var histBeforeFlush = network.history.length
            ana.basecamp.holdUploadDone = false
            ana.basecamp.flushUploadDone()
            tryVerify(function () { return !ana.shelf.library.sharing }, 10000, "Share completed")
            tryVerify(function () { return network.history.length > histBeforeFlush }, 5000,
                      "share announced updated catalog")
            var finalAnn = Catalog.readAnnouncement(network.history[network.history.length - 1].body)
            verify(finalAnn !== null && hasCid(finalAnn.works, expectedCid),
                   "announced catalog includes the newly shared CID")

            // Deliver another catalog listing the same CID and title right after Share finishes.
            var afterCatCid = publishCatalog([{
                id: "hist-after-same-cid",
                title: "Farewell to Westphalia Foss Edition",
                author: "After Peer",
                kind: "book",
                filename: filename,
                cid: expectedCid,
                size: bookBytes.length,
                addedAt: 500
            }])
            tryVerify(function () {
                return ana.shelf.library.fetchedCatalogs[afterCatCid] === true
            }, 5000, "post-share catalog applied")

            // Rule 1 & 2: the shared book is on Your Shelf, owned by you, with no kept tag.
            tryVerify(function () {
                return ana.shelf.shownMine.length === 1
                    && ana.shelf.shownMine[0].cid === expectedCid
            }, 3000, "shared book stands on Your Shelf")
            compare(ana.shelf.shownMine[0].title, "Farewell to Westphalia Foss Edition")
            compare(!!ana.shelf.shownMine[0].kept, false, "own shared book has no kept flag")
            compare(ana.shelf.library.isMine(ana.shelf.shownMine[0]), true)
            compare(ana.shelf.library.isKept(ana.shelf.shownMine[0]), false)

            // Rule 3: Parallel Shelf never shows a CID that is on Your Shelf.
            compare(hasCid(ana.shelf.shownOthers, expectedCid), false,
                    "Parallel Shelf does not duplicate a CID on Your Shelf")

            // Card on Your Shelf renders with no visible kept tag.
            var leftCase = findNamed(ana.shelf, "leftCase")
            verify(leftCase !== null)
            tryVerify(function () {
                return findNamed(leftCase, "cardFace") !== null
            }, 3000, "card rendered on Your Shelf")
            var keptTag = findNamed(leftCase, "cardKeptMark")
            verify(keptTag === null || !keptTag.visible, "no kept tag visible on Your Shelf card")

            // Opening the book shows Edit and Stop sharing, and hides Remove from my shelf.
            ana.shelf.open(ana.shelf.shownMine[0])
            tryVerify(function () { return ana.shelf.readingPages.length > 0 }, 8000,
                      "shared book opens in reader")
            var rp = ana.shelf.readerPanel
            compare(rp.isKept, false, "reader does not treat own shared book as kept")
            compare(rp.canEdit, true, "Edit is allowed on own shared book")
            compare(rp.canStopSharing, true, "Stop sharing is allowed on own shared book")
            compare(rp.editButton.visible, true, "Edit button visible")
            compare(rp.stopSharingButton.visible, true, "Stop sharing button visible")
            compare(rp.removeFromShelfButton.visible, false, "Remove from my shelf button hidden")
            ana.shelf.closeReader()
        }

        function test_kept_book_shared_by_you_becomes_yours_without_kept_tag() {
            var bookBytes = "A book first opened as kept and then shared by this install."
            var filename = "kept-then-shared.txt"
            var localPath = file(filename, bookBytes)
            var expectedCid = network.put(bookBytes)

            var ana = install()
            running(ana)

            // Another peer publishes the book; Ana opens it so it becomes kept (F9).
            publishCatalog([{
                id: "remote-kept-1",
                title: "Kept Then Shared",
                author: "Remote Author",
                kind: "book",
                filename: filename,
                cid: expectedCid,
                size: bookBytes.length,
                addedAt: 1000
            }])
            tryVerify(function () { return ana.shelf.shownOthers.length === 1 }, 5000)

            ana.shelf.open(ana.shelf.shownOthers[0])
            tryVerify(function () {
                return ana.shelf.readingPages.length > 0
                    && ana.shelf.shownMine.length === 1
                    && ana.shelf.shownMine[0].kept === true
            }, 8000, "opened remote book is kept on Your Shelf")
            compare(ana.shelf.readerPanel.isKept, true)
            compare(ana.shelf.readerPanel.editButton.visible, false)
            compare(ana.shelf.readerPanel.stopSharingButton.visible, false)
            ana.shelf.closeReader()

            // Ana now shares the exact same file (same CID) herself.
            ana.shelf.library.share("Kept Then Shared", "Ana", localPath)
            tryVerify(function () { return !ana.shelf.library.sharing }, 10000, "Share completed")

            // Another catalog listing the same CID arrives right after.
            var afterCid = publishCatalog([{
                id: "remote-kept-2",
                title: "Kept Then Shared",
                author: "Remote Author",
                kind: "book",
                filename: filename,
                cid: expectedCid,
                size: bookBytes.length,
                addedAt: 900
            }])
            tryVerify(function () {
                return ana.shelf.library.fetchedCatalogs[afterCid] === true
            }, 5000)

            // It must be yours (no kept tag), never duplicated on Parallel Shelf.
            compare(ana.shelf.shownMine.length, 1)
            compare(ana.shelf.shownMine[0].cid, expectedCid)
            compare(!!ana.shelf.shownMine[0].kept, false, "shared CID is no longer marked kept")
            compare(hasCid(ana.shelf.shownOthers, expectedCid), false,
                    "Parallel Shelf never shows a CID on Your Shelf")
            compare(ana.shelf.library.isMine(ana.shelf.shownMine[0]), true)
            compare(ana.shelf.library.isKept(ana.shelf.shownMine[0]), false)

            var leftCase = findNamed(ana.shelf, "leftCase")
            verify(leftCase !== null)
            tryVerify(function () {
                return findNamed(leftCase, "cardFace") !== null
            }, 3000, "card rendered on Your Shelf")
            var keptTag = findNamed(leftCase, "cardKeptMark")
            verify(keptTag === null || !keptTag.visible, "kept tag hidden after sharing own copy")

            ana.shelf.open(ana.shelf.shownMine[0])
            tryVerify(function () { return ana.shelf.readingPages.length > 0 }, 8000)
            var rp = ana.shelf.readerPanel
            compare(rp.isKept, false)
            compare(rp.canEdit, true)
            compare(rp.canStopSharing, true)
            compare(rp.editButton.visible, true)
            compare(rp.stopSharingButton.visible, true)
            compare(rp.removeFromShelfButton.visible, false)
            ana.shelf.closeReader()
        }
    }
}

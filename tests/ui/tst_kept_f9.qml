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
        name: "KeptBooksF9"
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

        function publishRemoteBook(id, title, author, filename, bytes) {
            var cid = network.put(bytes)
            var work = {
                id: id,
                title: title,
                author: author,
                kind: Catalog.kindOf(filename),
                filename: filename,
                cid: cid,
                size: bytes.length,
                addedAt: Date.now()
            }
            var catCid = network.put(Catalog.catalogDocument([work]))
            network.send(null, Catalog.TOPIC, Catalog.catalogPointer(catCid, [work]))
            return work
        }

        function test_open_other_book_keeps_it_survives_restart_offline_and_removes() {
            var ben = install()
            running(ben)

            var story = "The lighthouse keeper kept a careful log of every ship."
            var work = publishRemoteBook("f9-book-1", "Lighthouse Log", "M. Silva", "lighthouse.txt", story)
            tryVerify(function () { return ben.shelf.shownOthers.length === 1 }, 5000,
                      "other person's book starts on Parallel Shelf")
            compare(ben.shelf.shownMine.length, 0)

            var uploadsBefore = ben.basecamp.sessions
            ben.shelf.open(ben.shelf.shownOthers[0])
            tryVerify(function () { return ben.shelf.readingPages.length > 0 }, 8000,
                      "Ben opens the other person's book")
            compare(ben.shelf.readingPages.join(""), story)

            // Kept on Your Shelf with kept=true, not duplicated on Parallel Shelf, no re-upload.
            tryVerify(function () { return ben.shelf.shownMine.length === 1 }, 3000,
                      "opened book moves to Your Shelf")
            compare(ben.shelf.shownMine[0].cid, work.cid)
            compare(ben.shelf.shownMine[0].kept, true)
            compare(ben.shelf.shownOthers.length, 0, "kept book is not duplicated on Parallel Shelf")
            compare(ben.basecamp.sessions, uploadsBefore, "keeping does not re-upload")
            verify(ben.basecamp.advertised[work.cid] === true, "kept book stays advertised")

            // Small "kept" tag visible on the card on Your Shelf.
            var leftCase = findNamed(ben.shelf, "leftCase")
            verify(leftCase !== null)
            tryVerify(function () {
                var tag = findNamed(leftCase, "cardKeptMark")
                return tag !== null && tag.visible
            }, 3000, "kept tag visible on Your Shelf card")

            // Book view hides Edit and Stop sharing and shows Remove from my shelf.
            var rp = ben.shelf.readerPanel
            compare(rp.editButton.visible, false, "kept book shows no Edit button")
            compare(rp.stopSharingButton.visible, false, "kept book shows no Stop sharing button")
            compare(rp.removeFromShelfButton.visible, true, "kept book shows Remove from my shelf button")

            // Wait for hold binding to settle so the local file path is recorded.
            var holdPath = ""
            tryVerify(function () {
                holdPath = ben.shelf.library.cardHold(work) || TestFileBytes.readHold(work.cid)
                return holdPath.length > 0 && TestFileBytes.fileSize(holdPath) === story.length
            }, 5000, "local copy is held on disk")

            ben.shelf.closeReader()

            // Simulate sharer going offline (remove from Storage and Delivery history) and restart.
            delete network.files[work.cid]
            network.history = []
            ben.destroy()
            wait(20)

            var ben2 = install()
            running(ben2)
            tryVerify(function () {
                return ben2.shelf.shownMine.length === 1
                    && ben2.shelf.shownMine[0].cid === work.cid
                    && ben2.shelf.shownMine[0].kept === true
            }, 5000, "kept book survives restart on Your Shelf")
            compare(ben2.shelf.shownOthers.length, 0)

            // Opens from local copy even while sharer / Storage is offline.
            ben2.shelf.open(ben2.shelf.shownMine[0])
            tryVerify(function () { return ben2.shelf.readingPages.length > 0 }, 5000,
                      "kept book opens from local copy while sharer is offline")
            compare(ben2.shelf.readingPages.join(""), story)

            // Remove from my shelf asks to confirm inside the panel (no OS dialog).
            var rp2 = ben2.shelf.readerPanel
            compare(rp2.editButton.visible, false)
            compare(rp2.stopSharingButton.visible, false)
            compare(rp2.removeFromShelfButton.visible, true)
            var confirmBox = findNamed(rp2, "readerRemoveConfirmBox")
            verify(confirmBox !== null)
            compare(confirmBox.visible, false)

            waitForRendering(rp2.removeFromShelfButton)
            mouseClick(rp2.removeFromShelfButton)
            tryVerify(function () { return confirmBox.visible }, 2000,
                      "in-panel confirmation shown without OS dialog")
            compare(rp2.confirmRemoveKeptButton.visible, true)
            compare(rp2.cancelRemoveKeptButton.visible, true)

            // Cancel keeps the book on Your Shelf.
            waitForRendering(rp2.cancelRemoveKeptButton)
            mouseClick(rp2.cancelRemoveKeptButton)
            tryVerify(function () { return !confirmBox.visible }, 2000)
            compare(ben2.shelf.shownMine.length, 1)

            // Confirm removes the hold, deletes local copy, and moves book back to Parallel Shelf.
            waitForRendering(rp2.removeFromShelfButton)
            mouseClick(rp2.removeFromShelfButton)
            tryVerify(function () { return confirmBox.visible }, 2000)
            waitForRendering(rp2.confirmRemoveKeptButton)
            mouseClick(rp2.confirmRemoveKeptButton)

            tryVerify(function () {
                return !rp2.visible
                    && ben2.shelf.shownMine.length === 0
                    && ben2.shelf.shownOthers.length === 1
                    && ben2.shelf.shownOthers[0].cid === work.cid
            }, 5000, "book moves back to Parallel Shelf after Remove")
            compare(!!ben2.shelf.shownOthers[0].kept, false)
            // 0.3.6 keeps downloaded files (dest) across Remove and restart, so the
            // book still opens from Parallel Shelf without a fetch. Only the hold
            // record goes.
            tryVerify(function () { return TestFileBytes.readHold(work.cid) === "" }, 5000,
                      "hold record is forgotten")
            compare(TestFileBytes.fileSize(holdPath), story.length, "the downloaded copy stays on disk")
        }

        function test_download_other_book_also_keeps_it() {
            var ben = install()
            running(ben)

            var sound = ""
            var i
            for (i = 0; i < 1500; i++) sound += String.fromCharCode((i * 7) % 256)
            var work = publishRemoteBook("f9-book-2", "Evening Radio", "K. Cho", "evening.txt", sound)
            tryVerify(function () { return ben.shelf.shownOthers.length === 1 }, 5000)

            var savedPath = ""
            ben.shelf.library.saveReady.connect(function (w, p) {
                if (w && w.cid === work.cid) savedPath = p
            })
            ben.shelf.download(ben.shelf.shownOthers[0])
            tryVerify(function () { return savedPath.length > 0 }, 8000, "book downloaded")
            tryVerify(function () {
                return ben.shelf.shownMine.length === 1
                    && ben.shelf.shownMine[0].cid === work.cid
                    && ben.shelf.shownMine[0].kept === true
                    && ben.shelf.shownOthers.length === 0
            }, 3000, "downloaded book stands on Your Shelf as kept")
        }
    }
}

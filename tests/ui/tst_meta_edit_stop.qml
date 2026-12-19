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
        name: "MetaEditStop"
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

        function file(relPath, bytes) {
            var full = dir + "/" + relPath
            var written = false
            Bytes.writeFile(full, bytes, function () { written = true })
            tryVerify(function () { return written }, 5000)
            return full
        }

        function share(person, title, author, path) {
            var library = person.shelf.library
            var before = library.works.length
            library.share(title, author, path)
            tryVerify(function () {
                return !library.sharing && library.works.length === before + 1
            }, 5000, "share completed")
            tryVerify(function () { return !library.catalogBusy }, 5000, "catalog published")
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

        function test_autofill_fills_empty_fields_and_cancel_clears() {
            var ana = install()
            running(ana)

            waitForRendering(ana.shelf.addButton)
            mouseClick(ana.shelf.addButton)
            var upload = ana.shelf.uploadPanel
            tryVerify(function () { return upload.visible }, 2000)
            waitForRendering(upload)

            var warning = findNamed(upload, "shelf.add.warning")
            verify(warning !== null)
            verify(warning.text.indexOf("You can stop sharing later, but copies people already downloaded stay with them.") >= 0)

            var epubPath = dir + "/pride-and-prejudice-pg1342-noimages.epub"
            upload.setSource(epubPath)
            tryVerify(function () { return upload.titleInput.text === "Pride and Prejudice" }, 5000,
                      "real EPUB title auto-filled")
            compare(upload.authorInput.text, "Jane Austen")
            compare(upload.metaHintText.visible, true)
            compare(upload.metaHintText.text, "Filled in from the file. Check before sharing.")

            waitForRendering(upload.cancelButton)
            mouseClick(upload.cancelButton)
            tryVerify(function () { return !upload.visible }, 2000)
            compare(upload.titleInput.text, "")
            compare(upload.authorInput.text, "")
            compare(upload.pathInput.text, "")
            compare(upload.metaHintText.visible, false)
        }

        function test_autofill_keeps_typed_title_and_refills_auto_fields() {
            var f1 = file("Documents/first-book.epub", "dummy1")
            var f2 = file("Documents/second-book.pdf", "dummy2")
            var f3 = file("Documents/third-note.txt", "dummy3")
            var map = {}
            map[f1] = { title: "Auto One", author: "Author One", source: "epub" }
            map[f2] = { title: "Auto Two", author: "Author Two", source: "pdf" }
            map[f3] = { title: "Auto Three", author: "", source: "filename" }

            var ana = install({ fileMetaMap: map })
            running(ana)

            waitForRendering(ana.shelf.addButton)
            mouseClick(ana.shelf.addButton)
            var upload = ana.shelf.uploadPanel
            tryVerify(function () { return upload.visible }, 2000)
            waitForRendering(upload.titleInput)

            // User types a title first.
            upload.titleInput.text = "My Typed Title"
            compare(upload.titleAuto, false)

            // Picking f1 must NOT overwrite typed title, but fills empty author.
            upload.setSource(f1)
            tryVerify(function () { return upload.authorInput.text === "Author One" }, 3000)
            compare(upload.titleInput.text, "My Typed Title")
            compare(upload.metaHintText.visible, true)

            // Picking f2 refills only the auto-filled author; typed title stays untouched.
            upload.setSource(f2)
            tryVerify(function () { return upload.authorInput.text === "Author Two" }, 3000)
            compare(upload.titleInput.text, "My Typed Title")
            compare(upload.metaHintText.visible, true)

            // Picking f3 (empty author) clears the previously auto-filled author; typed title stays.
            upload.setSource(f3)
            tryVerify(function () { return upload.authorInput.text === "" }, 3000)
            compare(upload.titleInput.text, "My Typed Title")
            compare(upload.metaHintText.visible, false)
        }

        function test_autofill_ignores_stale_reply() {
            var f1 = file("Documents/stale-a.txt", "a")
            var f2 = file("Documents/fresh-b.txt", "b")
            var map = {}
            map[f1] = { title: "Stale Title", author: "Stale Author", source: "epub" }
            map[f2] = { title: "Fresh Title", author: "Fresh Author", source: "epub" }

            var ana = install({ fileMetaMap: map, holdFileMeta: true })
            running(ana)

            waitForRendering(ana.shelf.addButton)
            mouseClick(ana.shelf.addButton)
            var upload = ana.shelf.uploadPanel
            tryVerify(function () { return upload.visible }, 2000)
            waitForRendering(upload)

            upload.setSource(f1)
            tryVerify(function () { return ana.basecamp.heldFileMetaSteps.length === 1 }, 2000)
            upload.setSource(f2)
            tryVerify(function () { return ana.basecamp.heldFileMetaSteps.length === 2 }, 2000)

            // Deliver the stale reply for f1 first — must be ignored.
            ana.basecamp.flushFileMeta(1)
            wait(50)
            compare(upload.titleInput.text, "")
            compare(upload.authorInput.text, "")

            // Deliver the fresh reply for f2 — must apply.
            ana.basecamp.flushFileMeta(1)
            tryVerify(function () { return upload.titleInput.text === "Fresh Title" }, 3000)
            compare(upload.authorInput.text, "Fresh Author")
            compare(upload.metaHintText.visible, true)

            // Typed/pasted path debounces before calling fileMeta.
            upload.reset()
            ana.basecamp.holdFileMeta = false
            upload.metaDebounceMs = 40
            upload.pathInput.text = f2
            // Immediately after typing, debounce has not fired yet.
            compare(upload.titleInput.text, "")
            tryVerify(function () { return upload.titleInput.text === "Fresh Title" }, 2000,
                      "debounced typed path auto-fills")
            compare(upload.authorInput.text, "Fresh Author")
        }

        function test_autofill_survives_first_meta_timeout() {
            var path = file("Documents/my-first-book.txt", "hello world")
            var map = {}
            map[path] = { title: "Core Title", author: "Core Author", source: "epub" }

            var ana = install({ fileMetaMap: map, fileMetaTimeouts: 1 })
            running(ana)

            waitForRendering(ana.shelf.addButton)
            mouseClick(ana.shelf.addButton)
            var upload = ana.shelf.uploadPanel
            tryVerify(function () { return upload.visible }, 2000)
            waitForRendering(upload)

            upload.metaRetryMs = 100
            upload.setSource(path)

            var fallbackTitle = Catalog.titleFromFilename(path)
            tryVerify(function () { return upload.titleInput.text === fallbackTitle }, 3000,
                      "filename title applied after first meta timeout")
            tryVerify(function () {
                return upload.titleInput.text === "Core Title"
                    && upload.authorInput.text === "Core Author"
            }, 3000, "retry replaced filename title with core metadata")

            var metaCalls = 0
            var i
            for (i = 0; i < ana.basecamp.calls.length; i++) {
                var c = ana.basecamp.calls[i]
                if (c.module === "parallel_shelf_core" && c.method === "fileMeta")
                    metaCalls++
            }
            compare(metaCalls, 2)
        }

        function test_edit_override_search_mark_original_and_restart() {
            var ana = install()
            running(ana)

            var p = file("Documents/river-edit.txt", "A quiet river story.")
            share(ana, "Original Title", "Original Author", p)
            compare(ana.shelf.shownMine.length, 1)

            var leftCase = findNamed(ana.shelf, "leftCase")
            verify(leftCase !== null)
            tryVerify(function () { return findNamed(leftCase, "cardEditedMark") !== null }, 3000)
            compare(findNamed(leftCase, "cardEditButton"), null, "Edit is not on the shelf card")
            var editedMark = findNamed(leftCase, "cardEditedMark")
            verify(editedMark !== null)
            compare(editedMark.visible, false)

            var sendsBefore = network.history.length
            // Edit lives in the book view.
            ana.shelf.open(ana.shelf.shownMine[0])
            tryVerify(function () { return ana.shelf.readerPanel.visible }, 3000)
            waitForRendering(ana.shelf.readerPanel)
            mouseClick(ana.shelf.readerPanel.editButton)

            var dlg = ana.shelf.editDialog
            tryVerify(function () { return dlg.visible }, 2000)
            waitForRendering(dlg)
            compare(dlg.titleInput.text, "Original Title")
            compare(dlg.authorInput.text, "Original Author")
            var explain = findNamed(dlg, "shelf.edit.explain")
            verify(explain !== null)
            compare(explain.text, "Changes show only on this computer. Other people still see the title it was shared with.")

            dlg.titleInput.text = "Corrected Title"
            dlg.authorInput.text = "Corrected Author"
            waitForRendering(dlg.saveButton)
            mouseClick(dlg.saveButton)
            tryVerify(function () { return !dlg.visible }, 2000)
            ana.shelf.closeReader()

            // Card updates, shows "edited" mark, no catalog re-announcement happens.
            compare(ana.shelf.shownMine[0].title, "Corrected Title")
            compare(ana.shelf.shownMine[0].author, "Corrected Author")
            compare(ana.shelf.shownMine[0].edited, true)
            compare(ana.shelf.library.works[0].title, "Original Title")
            compare(network.history.length, sendsBefore, "Edit does not re-announce")
            compare(Catalog.saveName(ana.shelf.shownMine[0]), "Corrected Title.txt")

            tryVerify(function () {
                var m = findNamed(leftCase, "cardEditedMark")
                return m !== null && m.visible
            }, 3000, "edited mark visible on edited card")

            // Search finds the new title.
            var search = findNamed(ana.shelf, "shelf.search")
            verify(search !== null)
            search.text = "Corrected"
            tryVerify(function () {
                return ana.shelf.shownMine.length === 1
                    && ana.shelf.shownMine[0].title === "Corrected Title"
            }, 2000)
            search.text = ""
            tryVerify(function () { return ana.shelf.shownMine.length === 1 }, 2000)

            // Reader header shows the edited title and author.
            ana.shelf.open(ana.shelf.shownMine[0])
            tryVerify(function () { return ana.shelf.readerPanel.visible }, 3000)
            var rTitle = findNamed(ana.shelf.readerPanel, "readerTitle")
            var rAuthor = findNamed(ana.shelf.readerPanel, "readerAuthor")
            compare(rTitle.text, "Corrected Title")
            compare(rAuthor.text, "Corrected Author")
            ana.shelf.closeReader()

            // Restart: overrides survive without forget().
            ana.destroy()
            wait(20)
            var ana2 = install()
            running(ana2)
            tryVerify(function () {
                return ana2.shelf.shownMine.length === 1
                    && ana2.shelf.shownMine[0].title === "Corrected Title"
            }, 5000, "override survived restart")
            compare(ana2.shelf.shownMine[0].author, "Corrected Author")
            compare(ana2.shelf.shownMine[0].edited, true)

            // "Use original" restores original title & author and clears edited mark.
            ana2.shelf.open(ana2.shelf.shownMine[0])
            tryVerify(function () { return ana2.shelf.readerPanel.visible }, 3000)
            waitForRendering(ana2.shelf.readerPanel)
            mouseClick(ana2.shelf.readerPanel.editButton)
            var dlg2 = ana2.shelf.editDialog
            tryVerify(function () { return dlg2.visible }, 2000)
            waitForRendering(dlg2.originalButton)
            mouseClick(dlg2.originalButton)
            tryVerify(function () { return !dlg2.visible }, 2000)
            ana2.shelf.closeReader()

            compare(ana2.shelf.shownMine[0].title, "Original Title")
            compare(ana2.shelf.shownMine[0].author, "Original Author")
            compare(!!ana2.shelf.shownMine[0].edited, false)
        }

        function test_stop_sharing_own_book_and_not_offered_for_others() {
            var ana = install()
            running(ana)

            var anaBytes = "Ana's story bytes on disk"
            var anaFile = file("Documents/ana-stop-book.txt", anaBytes)
            share(ana, "Ana's Book", "Ana", anaFile)
            compare(ana.shelf.shownMine.length, 1)
            var anaWork = ana.shelf.library.works[0]
            var anaCid = anaWork.cid

            // Deliver another person's book over Delivery so it stands on Parallel Shelf (rightCase).
            var benBytes = "Ben's public book"
            var benCid = network.put(benBytes)
            var benWork = {
                id: "ben-book-1",
                title: "Ben's Book",
                author: "Ben",
                kind: "book",
                filename: "ben.txt",
                cid: benCid,
                size: benBytes.length,
                addedAt: Date.now()
            }
            var benCatCid = network.put(Catalog.catalogDocument([benWork]))
            network.send(null, Catalog.TOPIC, Catalog.catalogPointer(benCatCid, [benWork]))
            tryVerify(function () { return ana.shelf.shownOthers.length === 1 }, 5000,
                      "other person's book appeared on Parallel Shelf")

            var leftCase = findNamed(ana.shelf, "leftCase")
            var rightCase = findNamed(ana.shelf, "rightCase")
            compare(findNamed(leftCase, "cardStopSharingButton"), null, "Stop sharing is not on the shelf card")
            compare(findNamed(rightCase, "cardStopSharingButton"), null, "Stop sharing is not on the shelf card")

            // Reader header also hides Stop sharing on other person's book and shows it on own book.
            ana.shelf.open(ana.shelf.shownOthers[0])
            tryVerify(function () { return ana.shelf.readerPanel.visible }, 3000)
            compare(ana.shelf.readerPanel.stopSharingButton.visible, false,
                    "Stop sharing NOT offered in reader header for other person's book")
            ana.shelf.closeReader()

            ana.shelf.open(ana.shelf.shownMine[0])
            tryVerify(function () { return ana.shelf.readerPanel.visible }, 3000)
            compare(ana.shelf.readerPanel.stopSharingButton.visible, true,
                    "Stop sharing offered in reader header for own book")
            ana.shelf.closeReader()

            var callsBefore = ana.basecamp.calls.length
            var historyBefore = network.history.length

            ana.shelf.open(ana.shelf.shownMine[0])
            tryVerify(function () { return ana.shelf.readerPanel.visible }, 3000)
            waitForRendering(ana.shelf.readerPanel)
            mouseClick(ana.shelf.readerPanel.stopSharingButton)
            var stopDlg = ana.shelf.stopDialog
            tryVerify(function () { return stopDlg.visible }, 2000)
            waitForRendering(stopDlg.confirmButton)
            var stopBody = findNamed(stopDlg, "shelf.stop.body")
            verify(stopBody !== null && stopBody.text.indexOf("Stop sharing “Ana's Book”?") === 0)

            mouseClick(stopDlg.confirmButton)
            tryVerify(function () { return stopDlg.finished }, 5000, "Stop sharing finished")
            compare(stopDlg.resultOk, true)
            verify(stopDlg.resultText.indexOf("Stopped sharing") >= 0)

            // Verify ordered calls: setAdvertise(cid, false), remove(cid), forgetHold(cid).
            var advIdx = -1
            var remIdx = -1
            var forgetIdx = -1
            var i
            for (i = callsBefore; i < ana.basecamp.calls.length; i++) {
                var c = ana.basecamp.calls[i]
                if (c.module === "storage_module" && c.method === "setAdvertise"
                        && c.args[0] === anaCid && c.args[1] === false && advIdx < 0)
                    advIdx = i
                if (c.module === "storage_module" && c.method === "remove"
                        && c.args[0] === anaCid && remIdx < 0)
                    remIdx = i
                if (c.module === "parallel_shelf_core" && c.method === "forgetHold"
                        && c.args[0] === anaCid && forgetIdx < 0)
                    forgetIdx = i
            }
            verify(advIdx >= 0, "setAdvertise(cid, false) called")
            verify(remIdx > advIdx, "remove(cid) called after setAdvertise(cid, false)")
            verify(forgetIdx > remIdx, "forgetHold(cid) called after remove(cid)")

            // Book left both shelves; Ben's book stays.
            compare(ana.shelf.shownMine.length, 0)
            compare(ana.shelf.shownOthers.length, 1)
            compare(ana.shelf.shownOthers[0].cid, benCid)

            // Re-announce went out without anaCid.
            verify(network.history.length > historyBefore, "re-announce sent")
            var latestMsg = network.history[network.history.length - 1]
            var latestAnn = Catalog.readAnnouncement(latestMsg.body)
            verify(latestAnn !== null && latestAnn.cid.length > 0, "new catalog CID announced")
            var latestCat = Catalog.readCatalog(network.files[latestAnn.cid])
            verify(latestCat !== null)
            for (i = 0; i < latestCat.length; i++)
                verify(latestCat[i].cid !== anaCid, "re-announced catalog omits stopped CID")

            // User's original file on disk was never touched.
            compare(Bytes.readFile(anaFile), anaBytes, "user original file untouched")

            waitForRendering(stopDlg.closeButton)
            mouseClick(stopDlg.closeButton)
            tryVerify(function () { return !stopDlg.visible }, 2000)

            // A catalog that still lists anaCid does NOT bring it back.
            var staleCatCid = network.put(Catalog.catalogDocument([anaWork, benWork]))
            network.send(null, Catalog.TOPIC, Catalog.catalogPointer(staleCatCid, [anaWork, benWork]))
            wait(120)
            compare(ana.shelf.shownMine.length, 0, "withdrawn CID does not return to Your Shelf")
            compare(ana.shelf.shownOthers.length, 1, "withdrawn CID does not return to Parallel Shelf")
            compare(ana.shelf.shownOthers[0].cid, benCid)
        }

        function test_share_again_after_stop_sharing() {
            var ana = install()
            running(ana)
            var bytes = "A book shared, stopped, then shared again"
            var path = file("Documents/again-book.txt", bytes)
            share(ana, "Again Book", "Ana", path)
            var cid = ana.shelf.library.works[0].cid
            ana.shelf.library.stopSharing(ana.shelf.library.works[0])
            tryVerify(function () { return !ana.shelf.library.stoppingShare }, 5000, "Stop sharing finished")
            compare(ana.shelf.shownMine.length, 0)
            verify(ana.shelf.library.isWithdrawnCid(cid), "stopped CID is withdrawn")

            share(ana, "Again Book", "Ana", path)
            compare(ana.shelf.shownMine.length, 1, "the book is back on Your Shelf")
            compare(ana.shelf.shownMine[0].cid, cid)
            verify(!ana.shelf.library.isWithdrawnCid(cid), "sharing again lifts the withdrawal")
        }

        function test_stop_sharing_remove_timeout_reports_and_still_cleans_up() {
            var ana = install({ hangRemoveDone: true })
            running(ana)
            ana.shelf.library.stopRemoveTimeoutMs = 120

            var p = file("Documents/timeout-stop.txt", "timeout bytes")
            share(ana, "Timeout Book", "Author", p)
            var cid = ana.shelf.library.works[0].cid

            ana.shelf.openStopSharing(ana.shelf.shownMine[0])
            var stopDlg = ana.shelf.stopDialog
            tryVerify(function () { return stopDlg.visible }, 2000)
            waitForRendering(stopDlg.confirmButton)
            mouseClick(stopDlg.confirmButton)

            tryVerify(function () { return stopDlg.finished }, 5000, "Stop sharing finished after timeout")
            verify(stopDlg.resultText.indexOf("Could not remove the stored copy") >= 0)
            compare(ana.shelf.shownMine.length, 0, "book still removed from shelf after timeout")
            compare(Catalog.isWithdrawn(ana.shelf.library.savedWithdrawn, cid), true)
        }
    }
}

import QtQuick 2.15
import QtTest 1.2
import QtCore
import "../../src/qml"
import "bytes.js" as Bytes
import "../../src/qml/catalog.js" as Catalog

// Tests for adding and reading books by LNS name or LEZ chain CID (lez-chunk).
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
        name: "ChainAndLns"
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

        function file(name, bytes) {
            var written = false
            Bytes.writeFile(dir + "/" + name, bytes, function () { written = true })
            tryVerify(function () { return written }, 5000)
            return dir + "/" + name
        }

        function openAddDialog(person) {
            waitForRendering(person.shelf.addButton)
            mouseClick(person.shelf.addButton)
            tryVerify(function () { return person.shelf.uploadPanel.visible }, 3000, "Add panel opens")
            waitForRendering(person.shelf.uploadPanel)
        }

        function countCalls(person, module, method) {
            var n = 0
            var i
            for (i = 0; i < person.basecamp.calls.length; i++) {
                var c = person.basecamp.calls[i]
                if (c.module === module && c.method === method) n++
            }
            return n
        }

        function test_add_by_cid_pdf_shows_mark_and_stop_sharing_text() {
            var ana = install({ sandboxImagesEnabled: true, holdChainCalls: true })
            running(ana)
            openAddDialog(ana)

            var up = ana.shelf.uploadPanel
            var pdfCid = ana.basecamp.defaultPdfChainCid
            up.chainInput.text = pdfCid
            waitForRendering(up.fetchChainButton)
            mouseClick(up.fetchChainButton)

            // Immediate feedback, then the LEZ fetch once the LNS Browser answers.
            compare(up.fetchingChain, true)
            compare(up.fetchChainButton.enabled, false)
            tryVerify(function () { return up.noteLabel.text === "Fetching from LEZ… (verified piece by piece)" }, 3000)

            ana.basecamp.flushChainCalls()
            tryVerify(function () {
                return !up.fetchingChain && up.pathInput.text.length > 0 && up.titleInput.text.length > 0
            }, 20000, "PDF fetched from LEZ, staged, and title auto-filled")

            verify(up.chainSizeLabel.visible, "size line shows after LEZ fetch")
            verify(up.chainSizeLabel.text.indexOf("MB") >= 0, "size line includes formatted size")
            compare(up.chainCid, pdfCid)
            compare(up.chainName, "")

            // Verify fetch_cid_blob contract args.
            var blobCalls = ana.basecamp.calls.filter(function (c) {
                return c.module === "lns_browser_core" && c.method === "fetch_cid_blob"
            })
            compare(blobCalls.length, 1)
            compare(blobCalls[0].args[0], pdfCid)
            compare(blobCalls[0].args[1], "")
            compare(blobCalls[0].args[2], String(Catalog.FILE_BYTES_MAX))
            compare(blobCalls[0].args[3], "")

            // Share onto the shelf.
            waitForRendering(up.shareButton)
            mouseClick(up.shareButton)
            tryVerify(function () {
                return !ana.shelf.library.sharing && ana.shelf.library.works.length === 1
            }, 20000, "LEZ-fetched PDF is shared")

            var work = ana.shelf.library.works[0]
            compare(work.chain, pdfCid)
            compare(work.name, undefined)

            // "on LEZ" mark shows on the shelf card.
            var leftCase = findChild(ana.shelf, "leftCase")
            var cardMark = null
            tryVerify(function () {
                cardMark = findChild(leftCase, "cardLezMark")
                return cardMark !== null && cardMark.visible
            }, 5000, "card shows on LEZ mark")
            var cardMarkText = findChild(cardMark, "cardLezMarkText")
            compare(cardMarkText.text, "on LEZ")

            // Open the work and check "on LEZ" mark in the reader header.
            ana.shelf.open(work)
            tryVerify(function () {
                return ana.shelf.readerPanel.visible && ana.shelf.readingPages.length === 381
            }, 20000, "Farewell PDF opens from hold")
            var readerMark = findChild(ana.shelf.readerPanel, "readerLezMark")
            verify(readerMark !== null && readerMark.visible, "reader header shows on LEZ mark")
            compare(findChild(readerMark, "readerLezMarkText").text, "on LEZ")

            // Stop sharing confirm text mentions the permanent copy on LEZ.
            var stopBtn = ana.shelf.readerPanel.stopSharingButton
            waitForRendering(stopBtn)
            mouseClick(stopBtn)
            tryVerify(function () { return ana.shelf.stopDialog.visible }, 3000, "Stop sharing dialog opens")
            var stopBody = findChild(ana.shelf.stopDialog, "shelf.stop.body")
            verify(stopBody !== null)
            verify(stopBody.text.indexOf("The copy on LEZ is permanent and cannot be removed; this only stops your computer serving it.") >= 0,
                   "Stop sharing confirm text mentions permanent LEZ copy")

            waitForRendering(ana.shelf.stopDialog.cancelButton)
            mouseClick(ana.shelf.stopDialog.cancelButton)
            ana.shelf.closeReader()
        }

        function test_add_by_name_epub_auto_fills_and_saves_chain_and_name() {
            var ana = install({ sandboxImagesEnabled: true, holdChainCalls: true })
            running(ana)
            openAddDialog(ana)

            var up = ana.shelf.uploadPanel
            up.chainInput.text = "pride-and-prejudice-epub"
            waitForRendering(up.fetchChainButton)
            mouseClick(up.fetchChainButton)

            // Immediate feedback: looking up name.
            compare(up.fetchingChain, true)
            compare(up.noteLabel.text, "Looking up name…")

            // Resolve name -> transitions to fetching from LEZ.
            ana.basecamp.flushChainCalls(1)
            tryVerify(function () {
                return up.noteLabel.text === "Fetching from LEZ… (verified piece by piece)"
            }, 5000, "status switches to LEZ fetch after name lookup")

            // Complete LEZ fetch -> stages EPUB and auto-fills metadata.
            ana.basecamp.flushChainCalls(1)
            tryVerify(function () {
                return !up.fetchingChain && up.titleInput.text === "Pride and Prejudice"
                        && up.authorInput.text === "Jane Austen"
            }, 20000, "EPUB metadata auto-filled from staged LEZ file")

            verify(up.chainSizeLabel.visible, "size line shows for EPUB")
            compare(up.chainCid, ana.basecamp.defaultEpubChainCid)
            compare(up.chainName, "pride-and-prejudice-epub")

            waitForRendering(up.shareButton)
            mouseClick(up.shareButton)
            tryVerify(function () {
                return !ana.shelf.library.sharing && ana.shelf.library.works.length === 1
            }, 20000, "EPUB added by name is shared")

            var work = ana.shelf.library.works[0]
            compare(work.chain, ana.basecamp.defaultEpubChainCid)
            compare(work.name, "pride-and-prejudice-epub")
            compare(work.title, "Pride and Prejudice")
            compare(work.author, "Jane Austen")
        }

        function test_browser_not_open_says_so_within_seconds() {
            var ana = install({ lnsBrowserCoreNotStarted: true })
            running(ana)
            openAddDialog(ana)
            ana.shelf.library.chainProbeTimeoutMs = 1000
            var up = ana.shelf.uploadPanel
            up.chainInput.text = ana.basecamp.defaultPdfChainCid
            waitForRendering(up.fetchChainButton)
            mouseClick(up.fetchChainButton)
            compare(up.fetchingChain, true)
            compare(up.noteLabel.text, "Checking the LNS Browser…")
            tryVerify(function () { return !up.fetchingChain }, 10000, "gives up within the probe wait, not the long fetch wait")
            compare(up.noteLabel.text, Catalog.BROWSER_NOT_OPEN)
            compare(up.fetchChainButton.enabled, true)
            var fetches = ana.basecamp.calls.filter(function (c) { return c.method === "fetch_cid_blob" })
            compare(fetches.length, 0, "no long fetch is started")
        }

        function test_busy_browser_core_is_waited_for() {
            var ana = install({ lnsBrowserCoreTimeouts: 1 })
            running(ana)
            openAddDialog(ana)
            ana.shelf.library.chainProbeTimeoutMs = 500
            var up = ana.shelf.uploadPanel
            var sawWaiting = false
            var sawNotOpen = false
            up.noteLabel.textChanged.connect(function () {
                if (up.noteLabel.text.indexOf("Waiting for the LNS Browser") >= 0)
                    sawWaiting = true
                if (up.noteLabel.text === Catalog.BROWSER_NOT_OPEN)
                    sawNotOpen = true
            })
            up.chainInput.text = ana.basecamp.defaultPdfChainCid
            waitForRendering(up.fetchChainButton)
            mouseClick(up.fetchChainButton)
            tryVerify(function () { return sawWaiting }, 5000,
                      "shows waiting status while retrying probe")
            tryVerify(function () {
                return !up.fetchingChain && up.pathInput.text.length > 0
            }, 10000, "busy browser core is waited for and fetch completes")
            compare(countCalls(ana, "lns_browser_core", "fetch_cid_blob"), 1)
            compare(sawNotOpen, false, "never showed BROWSER_NOT_OPEN while browser core was busy")
            verify(up.noteLabel.text !== Catalog.BROWSER_NOT_OPEN)
        }

        function test_add_by_name_errors_for_missing_cid_unregistered_and_lapsed() {
            var ana = install({
                lnsRecords: {
                    "no-cid-name": { name: "no-cid-name", lapsed: false, texts: {} },
                    "lapsed-name": {
                        name: "lapsed-name",
                        lapsed: true,
                        texts: { cid: "zz3MgqSM57Y167qWgdmpmtomg2zAiBd3uhVXBfaiUNC3NKHyZLjC2" }
                    },
                    "ghost-name": null
                }
            })
            running(ana)
            openAddDialog(ana)
            var up = ana.shelf.uploadPanel

            up.chainInput.text = "no-cid-name"
            waitForRendering(up.fetchChainButton)
            mouseClick(up.fetchChainButton)
            tryVerify(function () {
                return !up.fetchingChain && up.note.indexOf("no cid record") >= 0
            }, 5000, "name with no cid record gives plain message")

            up.chainInput.text = "lapsed-name"
            mouseClick(up.fetchChainButton)
            tryVerify(function () {
                return !up.fetchingChain && up.note.indexOf("lapsed") >= 0
            }, 5000, "lapsed name gives plain message")

            up.chainInput.text = "ghost-name"
            mouseClick(up.fetchChainButton)
            tryVerify(function () {
                return !up.fetchingChain && up.note.indexOf("not registered") >= 0
            }, 5000, "unregistered name gives plain message")

            compare(countCalls(ana, "lns_browser_core", "fetch_cid_blob"), 0)
            compare(ana.shelf.library.works.length, 0)
        }

        function test_non_lez_cid_uses_storage_path() {
            var textBook = "A short book kept only on Logos Storage.\n"
            var storageCid = network.put(textBook)

            var ana = install({
                lnsRecords: {
                    "storage-book": {
                        name: "storage-book",
                        lapsed: false,
                        texts: { cid: storageCid }
                    }
                }
            })
            running(ana)
            openAddDialog(ana)
            var up = ana.shelf.uploadPanel

            // Case 1: LNS name pointing to a Logos Storage CID.
            up.chainInput.text = "storage-book"
            waitForRendering(up.fetchChainButton)
            mouseClick(up.fetchChainButton)
            tryVerify(function () {
                return !up.fetchingChain && up.pathInput.text.length > 0
            }, 10000, "non-lez CID from LNS name downloaded via Storage")

            compare(countCalls(ana, "lns_browser_core", "fetch_cid_blob"), 0,
                    "non-lez CID never calls fetch_cid_blob")
            verify(countCalls(ana, "storage_module", "downloadToUrl") >= 1,
                   "non-lez CID uses Storage downloadToUrl path")
            compare(up.chainCid, "")
            compare(up.chainName, "storage-book")

            up.titleInput.text = "Storage Book"
            waitForRendering(up.shareButton)
            mouseClick(up.shareButton)
            tryVerify(function () {
                return !ana.shelf.library.sharing && ana.shelf.library.works.length === 1
            }, 15000, "Storage-fetched book shares cleanly")

            compare(ana.shelf.library.works[0].chain, undefined)
            compare(ana.shelf.library.works[0].name, "storage-book")
            var leftCase = findChild(ana.shelf, "leftCase")
            var mark = findChild(leftCase, "cardLezMark")
            verify(!mark || !mark.visible, "non-LEZ book does not show on LEZ mark")

            // Case 2: Non-lez Storage CID entered directly.
            openAddDialog(ana)
            var namesBefore = countCalls(ana, "names", "resolve")
            var dlBefore = countCalls(ana, "storage_module", "downloadToUrl")
            up.chainInput.text = storageCid
            waitForRendering(up.fetchChainButton)
            mouseClick(up.fetchChainButton)
            tryVerify(function () {
                return !up.fetchingChain && up.pathInput.text.length > 0
            }, 10000, "direct Storage CID downloaded via Storage")
            compare(countCalls(ana, "names", "resolve"), namesBefore,
                    "direct Storage CID skips names.resolve")
            compare(countCalls(ana, "lns_browser_core", "fetch_cid_blob"), 0,
                    "direct Storage CID skips fetch_cid_blob")
            verify(countCalls(ana, "storage_module", "downloadToUrl") > dlBefore)
        }

        function test_missing_modules_shows_message_and_never_blocks_app() {
            var ana = install({ namesInstalled: false, lnsBrowserCoreInstalled: false })
            running(ana)
            openAddDialog(ana)
            var up = ana.shelf.uploadPanel

            up.chainInput.text = "farewell-to-westphalia-foss-ed"
            waitForRendering(up.fetchChainButton)
            mouseClick(up.fetchChainButton)
            tryVerify(function () {
                return !up.fetchingChain && up.note === Catalog.CHAIN_MODULES_MISSING
            }, 5000, "missing names module shows plain message")

            up.chainInput.text = ana.basecamp.defaultPdfChainCid
            mouseClick(up.fetchChainButton)
            tryVerify(function () {
                return !up.fetchingChain && up.note === Catalog.CHAIN_MODULES_MISSING
            }, 5000, "missing lns_browser_core module shows plain message")

            // Normal local file sharing stays completely unblocked.
            var localFile = file("still-works.txt", "Parallel Shelf works without optional modules.")
            up.setSource(localFile)
            up.titleInput.text = "Local Still Works"
            waitForRendering(up.shareButton)
            mouseClick(up.shareButton)
            tryVerify(function () {
                return !ana.shelf.library.sharing && ana.shelf.library.works.length === 1
            }, 15000, "local share succeeds when optional modules are missing")
        }

        function test_open_chain_work_falls_back_to_lez_when_storage_fails_and_keeps_hold() {
            var ana = install({ sandboxImagesEnabled: true })
            var ben = install({ sandboxImagesEnabled: true })
            ben.visible = false
            running(ana)
            running(ben)

            // Ana adds Farewell PDF from LEZ and shares it; Ben learns of it via Delivery.
            openAddDialog(ana)
            var up = ana.shelf.uploadPanel
            up.chainInput.text = ana.basecamp.defaultPdfChainCid
            waitForRendering(up.fetchChainButton)
            mouseClick(up.fetchChainButton)
            tryVerify(function () {
                return !up.fetchingChain && up.pathInput.text.length > 0 && up.titleInput.text.length > 0
            }, 20000, "Ana fetches Farewell from LEZ")
            waitForRendering(up.shareButton)
            mouseClick(up.shareButton)
            tryVerify(function () {
                return !ana.shelf.library.sharing && ana.shelf.library.works.length === 1
                        && ben.shelf.library.works.length === 1
            }, 20000, "book reaches Ben with chain field")

            ana.visible = false
            ben.visible = true
            var benWork = ben.shelf.shownOthers[0]
            compare(benWork.chain, ana.basecamp.defaultPdfChainCid)

            // Ben's card shows the "on LEZ" mark.
            var rightCase = findChild(ben.shelf, "rightCase")
            var benCardMark = null
            tryVerify(function () {
                benCardMark = findChild(rightCase, "cardLezMark")
                return benCardMark !== null && benCardMark.visible
            }, 5000, "Ben's card shows on LEZ mark")

            // Remove the file from Logos Storage AND clear the shared test-process hold
            // so Ben genuinely misses both local hold and Storage and must fall back to LEZ.
            delete network.files[benWork.cid]
            var forgot = false
            ben.shelf.library.files.forgetHold(benWork.cid, function () { forgot = true })
            tryVerify(function () { return forgot }, 5000)
            ben.shelf.library.forgetHoldSetting(benWork.cid)
            delete ana.basecamp.holdMap[benWork.cid]
            delete ben.basecamp.holdMap[benWork.cid]
            ben.shelf.library.files.sizes = ({})

            ben.shelf.open(benWork)
            tryVerify(function () {
                return ben.shelf.readingPages.length === 381
            }, 25000, "Ben opens Farewell via LEZ fallback when Storage fails")

            compare(ben.shelf.library.lastFetchFrom, "lez")
            verify(countCalls(ben, "storage_module", "downloadToUrl") >= 1,
                   "Storage was tried before falling back to LEZ")
            compare(countCalls(ben, "lns_browser_core", "fetch_cid_blob"), 1,
                    "LEZ fetch_cid_blob ran as fallback")
            verify(String(ben.basecamp.holdMap[benWork.cid] || "").length > 0,
                   "LEZ bytes are kept as the local hold")

            var benReaderMark = findChild(ben.shelf.readerPanel, "readerLezMark")
            verify(benReaderMark !== null && benReaderMark.visible,
                   "Ben's reader header shows on LEZ mark")

            // Re-opening uses the local hold without calling fetch_cid_blob again.
            ben.shelf.closeReader()
            ben.shelf.library.lastShare = ({})
            ben.shelf.library.lastShareBytes = ""
            ben.shelf.open(benWork)
            tryVerify(function () {
                return ben.shelf.readingPages.length === 381
            }, 20000, "second open succeeds from local hold")
            compare(countCalls(ben, "lns_browser_core", "fetch_cid_blob"), 1,
                    "second open uses local hold without re-fetching from LEZ")
            ben.shelf.closeReader()
        }

        function test_open_chain_work_falls_back_on_storage_stall_and_rejects_bad_sha256() {
            // Part A: Storage accepts downloadToUrl but makes no progress -> falls back after chainFallbackMs.
            var ben = install({ sandboxImagesEnabled: true, hangDownloadToUrl: true })
            running(ben)
            ben.shelf.library.chainFallbackMs = 250

            var epubCid = ben.basecamp.defaultEpubChainCid
            var storageCid = "zDvStalledEpubCid"
            var cleared = false
            ben.shelf.library.files.forgetHold(storageCid, function () { cleared = true })
            tryVerify(function () { return cleared }, 5000)
            network.files[storageCid] = "placeholder"
            var stalledWork = {
                id: "stalled-epub",
                title: "Pride and Prejudice",
                author: "Jane Austen",
                kind: "book",
                filename: "pride-and-prejudice-pg1342-noimages.epub",
                cid: storageCid,
                size: 500000,
                addedAt: 1,
                chain: epubCid,
                name: "pride-and-prejudice-epub"
            }
            ben.shelf.library.works = [stalledWork]
            ben.shelf.refresh()

            ben.shelf.open(ben.shelf.shownOthers[0])
            tryVerify(function () {
                return ben.shelf.readingEpub && ben.shelf.readingEpubInfo !== null
                        && ben.shelf.readingEpubInfo.chapters.length > 0
            }, 20000, "stalled Storage download falls back to LEZ and opens EPUB")
            compare(ben.shelf.library.lastFetchFrom, "lez")
            compare(countCalls(ben, "lns_browser_core", "fetch_cid_blob"), 1)
            ben.shelf.closeReader()

            // Part B: Tampered SHA-256 from LEZ is rejected and never kept as a hold.
            var badChainCid = Catalog.cidFromLezChunkHash("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa")
            var carol = install({
                lezBlobs: (function () {
                    var m = {}
                    m[badChainCid] = {
                        base64: Bytes.base64("hello tampered"),
                        sha256: "0000000000000000000000000000000000000000000000000000000000000000",
                        content_type: "text/plain",
                        filename: "tampered.txt",
                        source: "LEZ"
                    }
                    return m
                })()
            })
            running(carol)
            var badWork = {
                id: "bad-sha",
                title: "Tampered Book",
                author: "Eve",
                kind: "book",
                filename: "tampered.txt",
                cid: "zDvMissingTampered",
                size: 14,
                addedAt: 2,
                chain: badChainCid
            }
            carol.shelf.library.works = [badWork]
            carol.shelf.refresh()
            carol.shelf.open(carol.shelf.shownOthers[0])
            tryVerify(function () {
                return carol.shelf.readingNote.indexOf("SHA-256") >= 0
            }, 10000, "SHA-256 mismatch is refused with a plain error")
            compare(carol.shelf.readingPages.length, 0)
            verify(!carol.basecamp.holdMap[badWork.cid], "tampered bytes are not kept as hold")
            carol.shelf.closeReader()
        }
    }
}

import QtQuick 2.15
import QtTest 1.2
import QtCore
import "../../src/qml"
import "bytes.js" as Bytes
import "../../src/qml/catalog.js" as Catalog

// QML screen tests for EPUB books and Text reading mode (EPUB + PDF Text toggle).
// Run with tests/run-ui.sh.
Item {
    id: bench
    width: 960
    height: 680

    readonly property string dir: "/tmp/parallel-shelf-tests"

    Component { id: networkMaker; FakeNetwork {} }
    Component { id: installMaker; Install {} }
    Component { id: memoryMaker; Settings { category: "parallel_shelf_v1" } }
    Component { id: textReaderMaker; TextReader {} }

    TestCase {
        id: check
        name: "EpubAndTextMode"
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

        function countCoreCalls(person, method) {
            var n = 0
            var i
            for (i = 0; i < person.basecamp.calls.length; i++) {
                var c = person.basecamp.calls[i]
                if (c.module === "parallel_shelf_core" && c.method === method)
                    n++
            }
            return n
        }

        function test_epub_share_open_page_font_and_restore_position() {
            var epub = dir + "/pride-and-prejudice-pg1342-noimages.epub"
            var raw = Bytes.readFile(epub)
            verify(raw && raw.length > 100000, "Pride and Prejudice EPUB fixture exists")
            verify(Catalog.isEpubBytes(raw), "EPUB starts with ZIP magic")

            var ana = install({ sandboxImagesEnabled: true })
            running(ana)

            share(ana, "Pride and Prejudice", "Jane Austen", epub)
            var work = ana.shelf.shown[0]
            compare(work.kind, "book")
            compare(Catalog.isEpub(work.filename), true)

            // Bookcase card shows EPUB cover via SandboxImages
            var cover = null
            tryVerify(function () {
                cover = findChild(ana.shelf, "cardCoverImage")
                return cover
                        && String(cover.source).indexOf("image://sandbox-media/") === 0
                        && cover.status === Image.Ready
            }, 20000, "EPUB cover loads via SandboxImages URL")

            // Open the EPUB
            ana.shelf.open(work)
            var reader = ana.shelf.readerPanel
            tryVerify(function () {
                return reader.visible
                        && reader.showingEpub
                        && reader.inTextReader
                        && ana.shelf.readingEpubInfo !== null
                        && reader.textChapters.length > 60
                        && reader.textReader.screenCount > 0
            }, 20000, "EPUB opens into paginated TextReader with > 60 chapters")

            compare(ana.shelf.readingEpubInfo.title, "Pride and Prejudice")
            compare(ana.shelf.readingEpubInfo.author, "Jane Austen")
            verify(String(ana.shelf.readingEpubInfo.coverDataUrl || "").indexOf("data:image/") === 0)

            // Pick a chapter with plenty of blocks (Chapter I or similar) so it spans multiple screens
            var targetCh = 0
            var i
            for (i = 0; i < reader.textChapters.length; i++) {
                if (reader.textChapters[i].blocks >= 15) {
                    targetCh = i
                    break
                }
            }
            verify(targetCh >= 0)
            if (reader.textChapter !== targetCh) {
                reader.chapterRequested(targetCh, false)
                tryVerify(function () {
                    return reader.textChapter === targetCh && reader.textReader.screenCount >= 2
                }, 10000, "loaded multi-screen chapter")
            } else {
                tryVerify(function () { return reader.textReader.screenCount >= 2 }, 5000)
            }

            // Chapter list button opens and closes drawer
            verify(reader.chaptersButton.visible, "Chapters button visible for multi-chapter EPUB")
            mouseClick(reader.chaptersButton)
            compare(reader.chaptersOpen, true)
            keyClick(Qt.Key_Escape)
            compare(reader.chaptersOpen, false)
            compare(reader.visible, true, "Escape closes chapter drawer without closing reader")

            // Page turning with keys (Right / Left / Space / Shift+Space)
            waitForRendering(reader)
            reader.focusReader()
            wait(300) // focus moves on the next event-loop turn; a key sent sooner is lost
            compare(reader.textReader.screenIndex, 0)
            keyClick(Qt.Key_Right)
            compare(reader.textReader.screenIndex, 1, "Right arrow turns to next screen")
            keyClick(Qt.Key_Left)
            compare(reader.textReader.screenIndex, 0, "Left arrow turns to previous screen")
            keyClick(Qt.Key_Space)
            compare(reader.textReader.screenIndex, 1, "Space turns to next screen")
            keyClick(Qt.Key_Space, Qt.ShiftModifier)
            compare(reader.textReader.screenIndex, 0, "Shift+Space turns to previous screen")

            // Page turning with one-page-per-flick wheel logic
            var wheelArea = findChild(reader, "textReaderWheelArea")
            verify(wheelArea !== null && wheelArea.visible)
            reader.resetWheelState()
            mouseWheel(wheelArea, wheelArea.width / 2, wheelArea.height / 2, 0, -120)
            compare(reader.textReader.screenIndex, 1, "wheel down turns one screen")
            // Second immediate flick inside cooldown must not skip another screen
            mouseWheel(wheelArea, wheelArea.width / 2, wheelArea.height / 2, 0, -120)
            compare(reader.textReader.screenIndex, 1, "wheel cooldown blocks double-turn")
            wait(reader.wheelCooldownMs + 60)
            mouseWheel(wheelArea, wheelArea.width / 2, wheelArea.height / 2, 0, 120)
            compare(reader.textReader.screenIndex, 0, "wheel up turns back one screen")

            // Move to screen 1 so currentBlockIndex > 0, then test A+ / A- keeps first visible block on screen
            keyClick(Qt.Key_Right)
            compare(reader.textReader.screenIndex, 1)
            var anchor1 = reader.textReader.currentBlockIndex
            verify(anchor1 > 0, "screen 1 starts past block 0")

            mouseClick(reader.fontIncreaseButton)
            compare(reader.textFontSize, 19, "A+ increases font size")
            verify(reader.textReader.currentScreen.firstBlock <= anchor1
                   && anchor1 <= reader.textReader.currentScreen.lastBlock,
                   "A+ keeps first visible block on screen")

            // Cmd+= / Ctrl+= shortcut
            var anchor2 = reader.textReader.currentBlockIndex
            reader.focusReader()
            keyClick(Qt.Key_Equal, Qt.ControlModifier)
            compare(reader.textFontSize, 21, "Cmd/Ctrl+= increases font size")
            verify(reader.textReader.currentScreen.firstBlock <= anchor2
                   && anchor2 <= reader.textReader.currentScreen.lastBlock,
                   "Cmd/Ctrl+= keeps first visible block on screen")

            // A- button
            var anchor3 = reader.textReader.currentBlockIndex
            mouseClick(reader.fontDecreaseButton)
            compare(reader.textFontSize, 19, "A- decreases font size")
            verify(reader.textReader.currentScreen.firstBlock <= anchor3
                   && anchor3 <= reader.textReader.currentScreen.lastBlock,
                   "A- keeps first visible block on screen")
            compare(ana.shelf.library.savedTextFontSize(), 19, "font size remembered in Settings")

            // Full screen works in text mode and keeps position
            var anchor4 = reader.textReader.currentBlockIndex
            reader.fullScreen = true
            compare(reader.width, ana.shelf.width)
            compare(reader.height, ana.shelf.height)
            verify(reader.textReader.currentScreen.firstBlock <= anchor4
                   && anchor4 <= reader.textReader.currentScreen.lastBlock,
                   "full screen keeps first visible block on screen")
            reader.fullScreen = false

            // Close and reopen restores chapter + block position
            var savedChapter = reader.textChapter
            var savedBlock = reader.textReader.currentBlockIndex
            ana.shelf.closeReader()
            compare(ana.shelf.reading, null)

            ana.shelf.open(work)
            tryVerify(function () {
                return reader.visible
                        && reader.showingEpub
                        && reader.textReader.screenCount > 0
                        && reader.textChapter === savedChapter
            }, 20000, "reopening EPUB restores saved chapter")
            verify(reader.textReader.currentScreen.firstBlock <= savedBlock
                   && savedBlock <= reader.textReader.currentScreen.lastBlock,
                   "reopening EPUB restores saved block on screen")
            compare(reader.textFontSize, 19, "reopening restores remembered font size")
            ana.shelf.closeReader()

            // Download saves the .epub file cleanly
            var savedPath = ""
            ana.shelf.library.saveReady.connect(function (w, path) { savedPath = path })
            ana.shelf.download(work)
            tryVerify(function () { return savedPath.length > 0 }, 15000, "EPUB download completes")
            verify(savedPath.indexOf("/Downloads/Parallel Shelf/") >= 0)
            verify(savedPath.indexOf(".epub") === savedPath.length - 5)
            compare(Bytes.readFile(savedPath).length, raw.length)
        }

        function test_pdf_text_button_toggles_and_back() {
            var pdf = dir + "/farewell-to-westphalia-foss-edition.pdf"
            var ana = install({ sandboxImagesEnabled: true })
            running(ana)

            share(ana, "Farewell to Westphalia", "Jarrad Hope and Peter Ludlow", pdf)
            var work = ana.shelf.shown[0]
            ana.shelf.open(work)

            var reader = ana.shelf.readerPanel
            tryVerify(function () {
                return reader.visible && reader.showingPdf && ana.shelf.readingPages.length === 381
            }, 20000, "PDF opens in Pages mode")

            compare(reader.textMode, false)
            verify(reader.textModeButton.visible, "Text button is visible on PDF")
            compare(reader.textModeButton.text, "Text")

            // Move to page 5 before switching to Text mode
            reader.page = 5
            var callsBefore = countCoreCalls(ana, "pdfText")
            waitForRendering(reader)
            mouseClick(reader.textModeButton)
            compare(reader.textMode, true)
            compare(reader.textModeButton.text, "Pages")

            tryVerify(function () {
                return reader.inTextReader && reader.textReader.screenCount > 1
            }, 20000, "PDF Text mode extracts and paginates text")
            compare(countCoreCalls(ana, "pdfText"), callsBefore + 1, "pdfText called once")
            verify(ana.shelf.pdfTextCache[work.cid] !== undefined, "PDF text cached in memory per CID")

            // Turn screens in PDF text mode
            var beforeScreen = reader.textReader.screenIndex
            reader.focusReader()
            keyClick(Qt.Key_Right)
            compare(reader.textReader.screenIndex, beforeScreen + 1, "Right arrow turns screen in PDF text mode")

            // Toggle back to Pages mode
            mouseClick(reader.textModeButton)
            compare(reader.textMode, false)
            compare(reader.textModeButton.text, "Text")
            verify(!reader.inTextReader)

            // Toggle back to Text mode again: uses cache, no second core pdfText call
            mouseClick(reader.textModeButton)
            tryVerify(function () {
                return reader.inTextReader && reader.textReader.screenCount > 1
            }, 5000, "second Text toggle reuses cached PDF text")
            compare(countCoreCalls(ana, "pdfText"), callsBefore + 1, "cached PDF text avoids second core call")

            ana.shelf.closeReader()
            compare(Object.keys(ana.shelf.pdfTextCache).length, 0, "closing reader clears PDF text cache")
        }

        function test_split_block_reopen() {
            var tr = createTemporaryObject(textReaderMaker, bench, { width: 260, height: 300 })
            verify(tr !== null)

            var sentence = "The quiet river winds through the sunlit valley past tall elms and stone bridges every morning. "
            var longText = ""
            var i
            for (i = 0; i < 40; i++) longText += sentence
            var sameBlocks = [
                { kind: "h1", text: "Chapter One" },
                { kind: "p", text: longText }
            ]

            tr.setBlocks(sameBlocks, 0, false, 0)
            verify(tr.screenCount >= 4, "long paragraph splits across at least 4 screens (got " + tr.screenCount + ")")

            compare(tr.goToScreen(2), true)
            var savedScreen = tr.screenIndex
            var savedBlock = tr.currentBlockIndex
            var savedPart = tr.currentBlockPart
            compare(savedScreen, 2)
            compare(savedBlock, 1)
            verify(savedPart > 0, "3rd screen starts on a continuation slice (got part " + savedPart + ")")

            tr.setBlocks(sameBlocks, savedBlock, false, savedPart)
            compare(tr.screenIndex, savedScreen, "reopening with (block, part) restores the exact screen")
            compare(tr.currentBlockIndex, savedBlock)
            compare(tr.currentBlockPart, savedPart)

            tr.setBlocks(sameBlocks, savedBlock, false, 0)
            verify(tr.screenIndex < savedScreen,
                   "reopening with part 0 lands on the block's first screen (" + tr.screenIndex + " < " + savedScreen + ")")
            compare(tr.currentBlockPart, 0)
        }

        function test_epub_reopen_same_screen_at_560_and_330() {
            var epub = dir + "/pride-and-prejudice-pg1342-noimages.epub"
            var ana = install({ sandboxImagesEnabled: true })
            running(ana)

            share(ana, "Pride and Prejudice", "Jane Austen", epub)
            var work = ana.shelf.shown[0]
            var reader = ana.shelf.readerPanel

            function checkEpubReopenAtWidth(panelW) {
                ana.width = panelW + 32
                ana.height = 680
                ana.shelf.library.forgetReadingPosition(work.cid)

                ana.shelf.open(work)
                tryVerify(function () {
                    return reader.visible
                            && reader.showingEpub
                            && reader.inTextReader
                            && reader.width === panelW
                            && reader.textReader.screenCount >= 3
                }, 20000, "EPUB opens at panel width " + panelW)
                waitForRendering(reader)
                compare(reader.textReader.screenIndex, 0, "starts on screen 0 at " + panelW)

                mouseClick(reader.nextButton)
                compare(reader.textReader.screenIndex, 1, "first Next reaches screen 1 at " + panelW)
                mouseClick(reader.nextButton)
                compare(reader.textReader.screenIndex, 2, "second Next reaches screen 2 at " + panelW)

                var expectedChapter = reader.textChapter
                ana.shelf.closeReader()
                compare(ana.shelf.reading, null)

                var saved = ana.shelf.library.savedReadingPosition(work.cid)
                verify(saved !== null, "position saved on close at " + panelW)
                compare(saved.chapter, expectedChapter)
                compare(saved.screen, 2, "saved screen index is 2 at " + panelW)
                compare(saved.width, panelW, "saved layout width is " + panelW)

                ana.shelf.open(work)
                tryVerify(function () {
                    return reader.visible
                            && reader.showingEpub
                            && reader.inTextReader
                            && reader.textChapter === expectedChapter
                            && reader.textReader.screenCount >= 3
                }, 20000, "EPUB reopens at panel width " + panelW)
                waitForRendering(reader)
                wait(100)
                compare(reader.textReader.screenIndex, 2,
                        "reopened EPUB lands on screen 2 at " + panelW)
                ana.shelf.closeReader()
            }

            checkEpubReopenAtWidth(560)
            checkEpubReopenAtWidth(330)

            // Also verify a paragraph split across screens at both 560 px and 330 px,
            // including surviving an interim width before final layout settles.
            var sentence = "The quiet river winds through the sunlit valley past tall elms and stone bridges every morning. "
            var longText = ""
            var i
            for (i = 0; i < 60; i++) longText += sentence
            var splitBlocks = [
                { kind: "h1", text: "Chapter One" },
                { kind: "p", text: longText }
            ]

            var widths = [560, 330]
            for (i = 0; i < widths.length; i++) {
                var w = widths[i]
                ana.width = w + 32
                ana.height = 680
                ana.shelf.library.forgetReadingPosition(work.cid)

                ana.shelf.open(work)
                tryVerify(function () {
                    return reader.visible
                            && reader.showingEpub
                            && reader.inTextReader
                            && reader.width === w
                            && reader.textReader.screenCount > 0
                }, 20000, "reader ready for split-block check at " + w)
                waitForRendering(reader)
                wait(100)

                reader.setTextBlocks(splitBlocks, 0, false, 0, -1, 0)
                verify(reader.textReader.screenCount >= 4,
                       "split paragraph spans >= 4 screens at " + w + " (got " + reader.textReader.screenCount + ")")
                compare(reader.textReader.screenIndex, 0)

                mouseClick(reader.nextButton)
                compare(reader.textReader.screenIndex, 1)
                mouseClick(reader.nextButton)
                compare(reader.textReader.screenIndex, 2)
                var splitBlock = reader.textReader.currentBlockIndex
                var splitPart = reader.textReader.currentBlockPart
                compare(splitBlock, 1)
                verify(splitPart > 0, "screen 2 is a continuation slice at " + w + " (part=" + splitPart + ")")

                ana.shelf.closeReader()
                var savedSplit = ana.shelf.library.savedReadingPosition(work.cid)
                verify(savedSplit !== null)
                compare(savedSplit.block, splitBlock)
                compare(savedSplit.part, splitPart, "close preserves split part at " + w)
                compare(savedSplit.screen, 2, "close preserves screen index at " + w)
                compare(savedSplit.width, w, "close preserves layout width at " + w)

                // Reopen and simulate an interim layout width before settling to w.
                ana.shelf.open(work)
                tryVerify(function () {
                    return reader.visible
                            && reader.showingEpub
                            && reader.inTextReader
                            && reader.textReader.screenCount > 0
                }, 20000, "reopened reader ready for split-block restore at " + w)
                waitForRendering(reader)
                wait(100)

                ana.width = (w === 560 ? 362 : 592)
                reader.setTextBlocks(splitBlocks, savedSplit.block, false, savedSplit.part, savedSplit.screen, savedSplit.width)
                ana.width = w + 32
                waitForRendering(reader)
                wait(100)

                compare(reader.textReader.screenIndex, 2,
                        "split paragraph restores screen 2 after interim width at " + w)
                compare(reader.textReader.currentBlockIndex, splitBlock)
                compare(reader.textReader.currentBlockPart, splitPart)
                ana.shelf.closeReader()
            }
        }
    }
}

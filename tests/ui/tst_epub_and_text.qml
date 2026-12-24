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
            var beforeCids = library.works.map(function (w) { return w.cid })
            library.share(title, author, path)
            tryVerify(function () {
                return !library.sharing && library.works.length === before + 1
            }, 20000, "the work is added")
            // The shelf is rebuilt a moment after the works change (refresh is
            // debounced): wait for the card, as a person would see it.
            var fresh = library.works.filter(function (w) { return beforeCids.indexOf(w.cid) < 0 })[0]
            tryVerify(function () {
                return !!fresh && person.shelf.shown.some(function (w) { return w && w.cid === fresh.cid })
            }, 5000, "the shared book is on Your Shelf")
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

        // Cards, the shelf and the reader ask for the same picture at once.
        function test_everyone_who_asks_for_a_picture_gets_it() {
            var ana = install({ sandboxImagesEnabled: true })
            running(ana)
            var main = ana.shelf
            var got = []
            function ask() { return main.imageRequest("test:one", function (r) { got.push(r) }) }
            var request = ask()
            verify(!!request, "the first one starts it")
            compare(ask(), null, "the second one joins")
            compare(got.length, 0)
            var png = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="
            request.deliver(request.resolve(png))
            compare(got.length, 2, "both have it")
            verify(got[0].ok && got[0].source === got[1].source)
            compare(ask(), null, "a later one starts nothing")
            compare(got.length, 3, "and has it at once")
            var url = got[0].source
            compare(main.sandboxImageRegistry.refs.get(url), 3, "one use for each")

            // Without a picture everyone hears why, and the next one may try again.
            got = []
            request = main.imageRequest("test:two", function (r) { got.push(r) })
            request.deliver(request.resolve("", "gone"))
            compare(got.length, 1)
            verify(!got[0].ok && got[0].reason === "gone")
            verify(!!main.imageRequest("test:two", null))
        }

        function test_an_epub_without_a_picture_is_marked_so() {
            var ana = install({ sandboxImagesEnabled: true })
            running(ana)
            var got = null
            ana.shelf.requestSandboxEpubCover("zDvNoSuchEpub", function (r) { got = r })
            tryVerify(function () { return got !== null }, 5000)
            compare(got.ok, false)
            compare(got.code, "not_found", "so it is not asked for again at once")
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

            // Wheel and arrow scrolling: test_epub_text_scrolls_with_wheel_keys_and_chapters.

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

            // Since 0.3.14 every book opens on page 1; the font size is kept.
            ana.shelf.closeReader()
            compare(ana.shelf.reading, null)

            ana.shelf.open(work)
            tryVerify(function () {
                return reader.visible
                        && reader.showingEpub
                        && reader.textReader.screenCount > 0
                        && reader.textChapter === 0
            }, 20000, "reopening EPUB starts at the first chapter")
            compare(reader.textReader.screenIndex, 0, "reopening EPUB starts on page 1")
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

        function test_epub_text_scrolls_with_wheel_keys_and_chapters() {
            var epub = dir + "/pride-and-prejudice-pg1342-noimages.epub"
            var ana = install({ sandboxImagesEnabled: true })
            running(ana)
            share(ana, "Pride and Prejudice", "Jane Austen", epub)
            var work = ana.shelf.shown[0]
            ana.shelf.open(work)
            var reader = ana.shelf.readerPanel
            tryVerify(function () {
                return reader.visible && reader.showingEpub && reader.inTextReader
                        && reader.textChapters.length > 60 && reader.textReader.screenCount > 0
            }, 20000, "the EPUB opens in the text reader")
            var targetCh = 0
            var i
            for (i = 0; i < reader.textChapters.length; i++) {
                if (reader.textChapters[i].blocks >= 15) {
                    targetCh = i
                    break
                }
            }
            if (reader.textChapter !== targetCh) {
                reader.chapterRequested(targetCh, false)
                tryVerify(function () {
                    return reader.textChapter === targetCh && reader.textReader.screenCount >= 2
                }, 10000, "loaded a chapter of several pages")
            } else {
                tryVerify(function () { return reader.textReader.screenCount >= 2 }, 5000)
            }
            waitForRendering(reader)
            reader.focusReader()
            wait(300)
            compare(reader.textReader.screenIndex, 0)
            // Pages are numbered across the whole book (0.3.14): wait for the count.
            tryVerify(function () { return reader.bookPageTotal > 0 }, 30000, "the book's pages are counted")
            var before = reader.pagesBeforeChapter(reader.textChapter)
            var indicator = findChild(reader, "pageIndicator")
            verify(indicator !== null)
            compare(indicator.text, "Page " + (before + 1) + " of " + reader.bookPageTotal)

            // The text scrolls with the wheel: a notch moves three lines, the page
            // number follows the text at the top, and wheeling back returns.
            var wheelArea = findChild(reader, "textReaderWheelArea")
            verify(wheelArea !== null && wheelArea.visible)
            var tr = reader.textReader
            var scroll = findChild(tr, "textScroll")
            verify(scroll !== null, "the text is one scrolling column")
            wait(50)
            var top0 = scroll.contentY
            mouseWheel(wheelArea, wheelArea.width / 2, wheelArea.height / 2, 0, -120)
            verify(Math.abs(scroll.contentY - top0 - tr.wheelStep) < 1, "one wheel notch scrolls three lines")
            compare(tr.screenIndex, 0, "a few lines down is still page 1")
            var notches = 1
            while (tr.screenIndex === 0 && notches < 60) {
                mouseWheel(wheelArea, wheelArea.width / 2, wheelArea.height / 2, 0, -120)
                notches++
            }
            compare(tr.screenIndex, 1, "scrolling on reaches page 2")
            verify(notches >= 3, "page 2 comes after several notches, not in one jump")
            compare(indicator.text, "Page " + (before + 2) + " of " + reader.bookPageTotal,
                    "the whole-book page label follows the scrolled text")
            compare(findChild(reader, "pageJump").text, String(before + 2), "and so does the Go to box")
            for (i = 0; i < notches; i++)
                mouseWheel(wheelArea, wheelArea.width / 2, wheelArea.height / 2, 0, 120)
            compare(tr.screenIndex, 0, "wheeling back returns to page 1")
            verify(Math.abs(scroll.contentY - top0) < 1, "back at the top")
            // Down and Up scroll two lines.
            reader.focusReader()
            wait(300)
            keyClick(Qt.Key_Down)
            verify(scroll.contentY > top0 + 10, "Down scrolls the text")
            keyClick(Qt.Key_Up)
            verify(Math.abs(scroll.contentY - top0) < 1, "Up scrolls back")
            // Next page puts the start of page 2 at the top; scrolling one line on keeps page 2.
            keyClick(Qt.Key_Right)
            compare(tr.screenIndex, 1)
            wait(50)
            var page2Top = scroll.contentY
            verify(page2Top > top0 + 100, "page 2 is further down the column")
            keyClick(Qt.Key_Down)
            compare(tr.screenIndex, 1, "a line below the start of page 2 is still page 2")
            keyClick(Qt.Key_Left)
            compare(tr.screenIndex, 0)

            // At the end of a chapter, wheeling on opens the next one.
            var startCh = reader.textChapter
            if (startCh + 1 < reader.textChapters.length) {
                reader.focusReader()
                wait(300)
                keyClick(Qt.Key_End)
                wait(50)
                var pushes = 0
                while (reader.textChapter === startCh && pushes < 300) {
                    mouseWheel(wheelArea, wheelArea.width / 2, wheelArea.height / 2, 0, -120)
                    pushes++
                }
                tryVerify(function () {
                    return reader.textChapter === startCh + 1 && reader.textReader.screenCount > 0
                }, 10000, "wheeling past the end opens the next chapter")
                wait(600)
                for (i = 0; i < 4; i++)
                    mouseWheel(wheelArea, wheelArea.width / 2, wheelArea.height / 2, 0, -120)
                compare(reader.textChapter, startCh + 1, "scrolling inside the new chapter stays in it")

                // Go to a whole-book page in another chapter: the last page of the
                // chapter scrolled out of. It opens there, scrolled to that page.
                tryVerify(function () { return reader.bookPageTotal > 0 && !reader.chapterLoading }, 30000)
                var target = reader.pagesBeforeChapter(startCh + 1)
                var counts = reader.chapterPageCounts
                var expectCh = -1
                var expectScreen = -1
                var sum = 0
                var ch
                for (ch = 0; ch < counts.length; ch++) {
                    var cnt = (ch === reader.textChapter) ? tr.screenCount : counts[ch]
                    if (target <= sum + cnt) {
                        expectCh = ch
                        expectScreen = target - sum - 1
                        break
                    }
                    sum += cnt
                }
                compare(expectCh, startCh, "that page is in the chapter before")
                reader.skipToPage(String(target))
                tryVerify(function () {
                    return reader.textChapter === expectCh && !reader.chapterLoading
                            && tr.screenIndex === expectScreen
                }, 10000, "Go to opens that chapter on that page")
                compare(reader.textPageNumber(), target, "the page number is the one asked for")
                if (expectScreen > 0)
                    tryVerify(function () { return scroll.contentY > scroll.originY + 100 }, 5000,
                              "the column is scrolled down to that page")
            }

            ana.shelf.closeReader()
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
            verify(!reader.textModeButton.visible, "Text dump control is not offered on PDF")
            verify(!reader.inTextReader)
            mouseClick(reader.textModeButton)
            compare(reader.textMode, false)
            verify(!reader.inTextReader)

            ana.shelf.closeReader()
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

        function test_epub_reopens_on_page_1_at_560_and_330() {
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
                            && reader.textChapter === 0
                            && reader.textReader.screenCount > 0
                }, 20000, "EPUB reopens at panel width " + panelW)
                waitForRendering(reader)
                wait(100)
                compare(reader.textReader.screenIndex, 0,
                        "reopened EPUB starts on page 1 at " + panelW)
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

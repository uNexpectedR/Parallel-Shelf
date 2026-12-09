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

    readonly property string rootDir: "/tmp/parallel-shelf-tests"
    readonly property string pickerDir: rootDir + "/picker-dir"
    readonly property string recentRoot: rootDir + "/picker-recent"
    readonly property string recentDownloads: recentRoot + "/Downloads"
    readonly property string recentDesktop: recentRoot + "/Desktop"
    readonly property string recentDocuments: recentRoot + "/Documents"

    Component { id: networkMaker; FakeNetwork {} }
    Component { id: installMaker; Install {} }
    Component { id: pickerMaker; Picker {} }
    Component { id: memoryMaker; Settings { category: "parallel_shelf_v1" } }

    TestCase {
        id: check
        name: "FilePicker"
        when: windowShown

        property var network: null
        property var memory: null
        property bool fixturesReady: false

        function writeBytes(path, bytes) {
            var done = false
            Bytes.writeFile(path, bytes, function () { done = true })
            tryVerify(function () { return done }, 5000, "wrote " + path)
            return path
        }

        function initTestCase() {
            Qt.application.organization = "parallel-shelf-tests"
            Qt.application.domain = "parallel-shelf.test"
            memory = memoryMaker.createObject(bench)

            // Older files first, then wait >1s so mtimes are strictly ordered
            // even on 1-second timestamp filesystems. Names are intentionally
            // reverse-alphabetical relative to mtime to prove newest-first sort.
            writeBytes(pickerDir + "/alpha-old.txt", "older book text")
            writeBytes(pickerDir + "/ignored.exe", "MZ")
            writeBytes(recentDocuments + "/aaa-old.md", "# old doc")
            writeBytes(recentDownloads + "/Nested/nested-deep.pdf", "%PDF-1.4 nested")
            wait(1150)

            writeBytes(recentDesktop + "/mmm-mid.mp3", "ID3audio")
            wait(1150)

            writeBytes(pickerDir + "/zebra-new.pdf", "%PDF-1.4 newer book")
            writeBytes(recentDownloads + "/zzz-newest.pdf", "%PDF-1.4 newest dl")
            fixturesReady = true
        }

        function init() {
            memory.setValue("catalog", "")
            memory.setValue("shelf", "")
            memory.setValue("locals", "")
            memory.setValue("holds", "")
            memory.setValue("epoch", "")
            memory.setValue("downloaded", "")
            memory.sync()
            network = createTemporaryObject(networkMaker, bench)
        }

        function cleanup() {
            compare(network.mistakes, [], "calls the real modules would refuse")
        }

        function openInstallWithAdd() {
            var person = createTemporaryObject(installMaker, bench, { network: network })
            person.shelf.adding = true
            tryVerify(function () { return person.shelf.uploadPanel.visible }, 3000)
            return person
        }

        function test_browse_files_first_newest_first_and_folders_below() {
            var ana = openInstallWithAdd()
            var panel = ana.shelf.uploadPanel
            if (!panel.listsInView) {
                skip("Qt.labs.folderlistmodel is not available")
                return
            }
            var picker = panel.picker
            picker.openAt(pickerDir)
            tryVerify(function () {
                return picker.picking && picker.rows.length === 5
            }, 5000, "picker lists 2 supported files, Folders heading, and 2 folders")

            // Files first, newest first (zebra-new.pdf before alpha-old.txt)
            compare(picker.rows[0].rowType, "file")
            compare(picker.rows[0].name, "zebra-new.pdf")
            compare(picker.rows[0].kind, "Book")
            verify(picker.rows[0].sizeText.length > 0, "file row has size label")
            verify(picker.rows[0].dateText.length > 0, "file row has date label")

            compare(picker.rows[1].rowType, "file")
            compare(picker.rows[1].name, "alpha-old.txt")
            compare(picker.rows[1].kind, "Book")

            // Quiet Folders heading, then folders A-Z
            compare(picker.rows[2].rowType, "heading")
            compare(picker.rows[2].name, "Folders")
            compare(picker.rows[3].rowType, "folder")
            compare(picker.rows[3].name, "AlphaFolder")
            compare(picker.rows[4].rowType, "folder")
            compare(picker.rows[4].name, "ZetaFolder")

            // Unsupported file stays hidden
            var i
            for (i = 0; i < picker.rows.length; i++)
                verify(picker.rows[i].name !== "ignored.exe", "unsupported file type stays hidden")

            // Picker uses most of the Add window height
            verify(panel.height >= bench.height - 40, "picker uses most of window height")

            // Required objectNames exist
            verify(findChild(picker, "shelf.pick.search") !== null, "shelf.pick.search exists")
            verify(findChild(picker, "shelf.pick.recent") !== null, "shelf.pick.recent exists")
            verify(findChild(picker, "shelf.pick.open") !== null, "shelf.pick.open exists")
            verify(findChild(picker, "shelf.picker.up") !== null, "shelf.picker.up exists")
            verify(findChild(picker, "shelf.picker.close") !== null, "shelf.picker.close exists")
            verify(findChild(picker, "shelf.picker.downloads") !== null, "shelf.picker.downloads exists")
            verify(findChild(picker, "shelf.picker.documents") !== null, "shelf.picker.documents exists")
            verify(findChild(picker, "shelf.picker.desktop") !== null, "shelf.picker.desktop exists")
            verify(findChild(picker, "shelf.picker.music") !== null, "shelf.picker.music exists")
            verify(findChild(picker, "shelf.picker.home") !== null, "shelf.picker.home exists")
        }

        function test_browse_search_filters_and_shows_empty_message() {
            var ana = openInstallWithAdd()
            var panel = ana.shelf.uploadPanel
            if (!panel.listsInView) {
                skip("Qt.labs.folderlistmodel is not available")
                return
            }
            var picker = panel.picker
            picker.openAt(pickerDir)
            tryVerify(function () { return picker.rows.length === 5 }, 5000)

            var search = findChild(picker, "shelf.pick.search")
            verify(search !== null)
            tryVerify(function () { return search.activeFocus }, 2000, "search box is focused on open")

            search.text = "ZEBRA"
            compare(picker.rows.length, 1)
            compare(picker.rows[0].name, "zebra-new.pdf")

            search.text = "zeta"
            compare(picker.rows.length, 2)
            compare(picker.rows[0].rowType, "heading")
            compare(picker.rows[1].name, "ZetaFolder")

            search.text = "no-such-book"
            compare(picker.rows.length, 0)
            compare(Catalog.pickerEmptyText(search.text, picker.loading),
                    "Nothing here matches \u201cno-such-book\u201d")
        }

        function test_browse_recent_is_default_and_merges_three_folders_one_level() {
            var ana = openInstallWithAdd()
            var panel = ana.shelf.uploadPanel
            if (!panel.listsInView) {
                skip("Qt.labs.folderlistmodel is not available")
                return
            }
            var picker = panel.picker
            picker.recentDirs = [
                { path: recentDownloads, label: "Downloads" },
                { path: recentDesktop, label: "Desktop" },
                { path: recentDocuments, label: "Documents" }
            ]

            // Fresh open via Choose file opens Recent by default
            mouseClick(panel.chooseButton)
            tryVerify(function () {
                return picker.picking && picker.recentMode && picker.rows.length === 3
            }, 5000, "Recent opens by default and merges Downloads, Desktop, Documents")

            compare(picker.rows[0].name, "zzz-newest.pdf")
            compare(picker.rows[0].folderLabel, "Downloads")
            compare(picker.rows[0].kind, "Book")

            compare(picker.rows[1].name, "mmm-mid.mp3")
            compare(picker.rows[1].folderLabel, "Desktop")
            compare(picker.rows[1].kind, "Audiobook")

            compare(picker.rows[2].name, "aaa-old.md")
            compare(picker.rows[2].folderLabel, "Documents")
            compare(picker.rows[2].kind, "Book")

            // One-level only: nested-deep.pdf in Downloads/Nested must not appear
            var i
            for (i = 0; i < picker.rows.length; i++)
                verify(picker.rows[i].name !== "nested-deep.pdf", "Recent does not deep scan")

            // Switching to a folder and back via the Recent place button works
            picker.go(pickerDir)
            tryVerify(function () { return !picker.recentMode && picker.rows.length === 5 }, 5000)
            var recentBtn = findChild(picker, "shelf.pick.recent")
            mouseClick(recentBtn)
            tryVerify(function () { return picker.recentMode && picker.rows.length === 3 }, 5000)
            compare(picker.rows[0].name, "zzz-newest.pdf")
        }

        function test_browse_click_selects_double_click_and_open_and_keys_pick() {
            var ana = openInstallWithAdd()
            var panel = ana.shelf.uploadPanel
            if (!panel.listsInView) {
                skip("Qt.labs.folderlistmodel is not available")
                return
            }
            var picker = panel.picker
            var openBtn = findChild(picker, "shelf.pick.open")
            verify(openBtn !== null)

            // 1. One click selects, does not pick; Open button picks selected row
            picker.openAt(pickerDir)
            tryVerify(function () {
                return picker.rows.length === 5 && picker.listView.itemAtIndex(1) !== null
            }, 5000)
            compare(openBtn.enabled, false, "Open starts disabled until a row is selected")
            mouseClick(picker.listView.itemAtIndex(1))
            compare(picker.picking, true, "single click selects without picking")
            compare(picker.selectedIndex, 1)
            compare(openBtn.enabled, true)
            mouseClick(openBtn)
            tryVerify(function () { return !picker.picking }, 2000)
            compare(panel.pathInput.text, pickerDir + "/alpha-old.txt")

            // 2. Double-click picks directly
            picker.openAt(pickerDir)
            tryVerify(function () {
                return picker.rows.length === 5 && picker.listView.itemAtIndex(0) !== null
            }, 5000)
            mouseDoubleClickSequence(picker.listView.itemAtIndex(0))
            tryVerify(function () { return !picker.picking }, 2000, "double-click picks file")
            compare(panel.pathInput.text, pickerDir + "/zebra-new.pdf")

            // 3. Arrow keys skip Folders heading and Enter picks
            picker.openAt(pickerDir)
            tryVerify(function () { return picker.rows.length === 5 }, 5000)
            var search = findChild(picker, "shelf.pick.search")
            tryVerify(function () { return search.activeFocus }, 2000)
            keyClick(Qt.Key_Down)
            compare(picker.selectedIndex, 0)
            keyClick(Qt.Key_Down)
            compare(picker.selectedIndex, 1)
            keyClick(Qt.Key_Down)
            compare(picker.selectedIndex, 3, "Down skips Folders heading at index 2")
            keyClick(Qt.Key_Up)
            compare(picker.selectedIndex, 1, "Up skips Folders heading back to index 1")
            keyClick(Qt.Key_Return)
            tryVerify(function () { return !picker.picking }, 2000, "Enter picks selected file")
            compare(panel.pathInput.text, pickerDir + "/alpha-old.txt")

            // 4. Clicking a folder opens it; Escape closes picker without closing Add panel
            picker.openAt(pickerDir)
            tryVerify(function () {
                return picker.rows.length === 5 && picker.listView.itemAtIndex(3) !== null
            }, 5000)
            mouseClick(picker.listView.itemAtIndex(3))
            tryVerify(function () {
                return picker.here === pickerDir + "/AlphaFolder"
            }, 3000, "clicking a folder navigates into it")
            tryVerify(function () { return search.activeFocus }, 2000)
            keyClick(Qt.Key_Escape)
            tryVerify(function () { return !picker.picking }, 2000, "Escape closes picker")
            compare(ana.shelf.adding, true, "Escape on picker does not close Add panel")
        }

        function test_fallback_picker_sorts_searches_and_picks() {
            var p = createTemporaryObject(pickerMaker, bench, {
                width: 520,
                height: 580
            })
            var pickedPath = ""
            var listedPath = ""
            p.picked.connect(function (path) { pickedPath = path })
            p.listed.connect(function (path) { listedPath = path })

            // Undated rows: files first sorted A-Z, unsupported hidden, Folders A-Z below
            p.show("/books", [
                { name: "ZFolder", path: "/books/ZFolder", dir: true },
                { name: "AFolder", path: "/books/AFolder", dir: true },
                { name: "zebra.pdf", path: "/books/zebra.pdf", dir: false, size: 1200 },
                { name: "alpha.mp3", path: "/books/alpha.mp3", dir: false, size: 5000 },
                { name: "junk.bin", path: "/books/junk.bin", dir: false, size: 10 }
            ])
            compare(p.rows.length, 5)
            compare(p.rows[0].name, "alpha.mp3")
            compare(p.rows[0].kind, "Audiobook")
            compare(p.rows[1].name, "zebra.pdf")
            compare(p.rows[2].rowType, "heading")
            compare(p.rows[3].name, "AFolder")
            compare(p.rows[4].name, "ZFolder")

            // Dated rows sort newest first
            p.show("/dated", [
                { name: "alpha.txt", path: "/dated/alpha.txt", dir: false, size: 100, modified: 1700000000000 },
                { name: "zebra.pdf", path: "/dated/zebra.pdf", dir: false, size: 200, modified: 1700005000000 }
            ])
            compare(p.rows.length, 2)
            compare(p.rows[0].name, "zebra.pdf")
            compare(p.rows[1].name, "alpha.txt")

            // Search filter
            var search = findChild(p, "shelf.pick.search")
            var openBtn = findChild(p, "shelf.pick.open")
            verify(search !== null)
            verify(openBtn !== null)
            search.text = "ZEB"
            compare(p.rows.length, 1)
            compare(p.rows[0].name, "zebra.pdf")
            search.text = ""
            compare(p.rows.length, 2)

            // One-click selects, Open button picks
            tryVerify(function () { return p.listView.itemAtIndex(0) !== null }, 2000)
            compare(openBtn.enabled, false)
            mouseClick(p.listView.itemAtIndex(0))
            compare(p.picking, true)
            compare(p.selectedIndex, 0)
            compare(pickedPath, "")
            compare(openBtn.enabled, true)
            mouseClick(openBtn)
            compare(p.picking, false)
            compare(pickedPath, "/dated/zebra.pdf")

            // Double-click picks directly
            pickedPath = ""
            p.show("/dated", [
                { name: "alpha.txt", path: "/dated/alpha.txt", dir: false, size: 100, modified: 1700000000000 },
                { name: "zebra.pdf", path: "/dated/zebra.pdf", dir: false, size: 200, modified: 1700005000000 }
            ])
            tryVerify(function () { return p.listView.itemAtIndex(1) !== null }, 2000)
            mouseDoubleClickSequence(p.listView.itemAtIndex(1))
            compare(p.picking, false)
            compare(pickedPath, "/dated/alpha.txt")

            // Clicking a folder emits listed
            p.show("/books", [
                { name: "AFolder", path: "/books/AFolder", dir: true },
                { name: "alpha.mp3", path: "/books/alpha.mp3", dir: false, size: 5000 }
            ])
            tryVerify(function () { return p.listView.itemAtIndex(2) !== null }, 2000)
            mouseClick(p.listView.itemAtIndex(2))
            compare(listedPath, "/books/AFolder")

            // Escape closes
            p.show("/books", [
                { name: "alpha.mp3", path: "/books/alpha.mp3", dir: false, size: 5000 }
            ])
            tryVerify(function () { return search.activeFocus }, 2000)
            keyClick(Qt.Key_Escape)
            compare(p.picking, false)
        }
    }
}

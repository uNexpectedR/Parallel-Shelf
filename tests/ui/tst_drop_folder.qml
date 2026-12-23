import QtQuick 2.15
import QtTest 1.2
import QtCore
import TestFileBytes 1.0
import "../../src/qml/catalog.js" as Catalog
import "bytes.js" as Bytes

// The drop folder: what is put in it is added and shared by itself.
Item {
    id: bench
    width: 960
    height: 680

    Component { id: networkMaker; FakeNetwork {} }
    Component { id: installMaker; Install {} }
    Component { id: memoryMaker; Settings { category: "parallel_shelf_v1" } }

    TestCase {
        name: "DropFolder"
        when: windowShown

        readonly property string dir: "/tmp/parallel-shelf-tests"
        property string folder: ""
        property int runs: 0
        property var network: null
        property var memory: null

        function initTestCase() {
            Qt.application.organization = "parallel-shelf-tests"
            Qt.application.domain = "parallel-shelf.test"
            memory = memoryMaker.createObject(bench)
        }

        function forget() {
            ["catalog", "shelf", "locals", "holds", "epoch", "downloaded", "readingPositions", "overrides", "withdrawn",
             "hiddenCards", "kept", "privates", "dests", "drawnCovers", "dropFolderSeen"].forEach(function (k) { memory.setValue(k, "") })
            memory.setValue("dropFolderOn", false)
            memory.sync()
        }

        function init() {
            forget()
            network = createTemporaryObject(networkMaker, bench)
            // The core makes folders inside its own data folder only.
            folder = Catalog.folderOf(TestFileBytes.holdFile("zDvDrop")) + "/drop " + Date.now() + "-" + (++runs)
            verify(TestFileBytes.mkdir(folder).indexOf("/drop ") > 0, "made " + folder)
        }

        function cleanup() {
            compare(network.mistakes, [], "calls the real modules would refuse")
            forget()
        }

        function install() {
            var made = createTemporaryObject(installMaker, bench, { network: network })
            var drop = made.shelf.library.dropFolder
            drop.folder = folder
            drop.lookMs = 150
            drop.stillMs = 200
            drop.stepMs = 20
            tryVerify(function () { return made.shelf.library.storageState === "running" && made.shelf.library.deliveryState === "running" }, 8000)
            return made
        }

        function put(name, text) {
            var written = false
            Bytes.writeFile(folder + "/" + name, text || ("The text of " + name), function () { written = true })
            tryVerify(function () { return written }, 5000)
        }

        function titles(person) {
            return person.shelf.library.ownWorks().map(function (w) { return w.title }).sort()
        }

        function calls(person, method) {
            return person.basecamp.calls.filter(function (c) { return c.method === method }).length
        }

        function test_off_does_nothing() {
            put("Quiet Book.txt")
            var ana = install()
            wait(700)
            compare(titles(ana), [])
            compare(calls(ana, "fileMeta"), 0)
        }

        function test_books_are_added_and_others_see_them() {
            var ana = install(), ben = install(), drop = ana.shelf.library.dropFolder
            put("First Book.txt")
            put("Second Book.md")
            put(".Hidden Book.txt")
            put("notes.zip")
            drop.setOn(true)
            tryVerify(function () { return drop.added === 2 }, 10000)
            compare(titles(ana), ["First Book", "Second Book"])
            tryVerify(function () { return ben.shelf.shownOthers.length === 2 }, 10000, "the list went out")
            wait(600)
            compare(drop.added, 2)
            compare(drop.problems, [])
            compare(ana.shelf.notice, "")
        }

        // The listing of a folder that is not there is the listing of another one.
        function test_a_folder_that_is_not_there_shares_nothing() {
            var ana = install(), drop = ana.shelf.library.dropFolder
            drop.folder = dir + "/no such folder"
            var n = -1
            drop.count(function (k) { n = k })
            tryVerify(function () { return n >= 0 }, 3000)
            compare(n, 0)
            drop.setOn(true)
            wait(700)
            compare(titles(ana), [])
        }

        function test_a_file_still_arriving_waits() {
            var ana = install(), drop = ana.shelf.library.dropFolder
            drop.stillMs = 700
            put("Slow Book.txt", "one")
            drop.setOn(true)
            for (var i = 0; i < 5; i++) {
                wait(300)
                put("Slow Book.txt", "one" + "more".repeat(i + 1))
                compare(drop.added, 0, "shared before it was whole")
            }
            tryVerify(function () { return drop.added === 1 }, 5000)
            compare(ana.shelf.library.ownWorks()[0].size, 3 + 4 * 5)
        }

        function test_many_books_make_few_lists() {
            var ana = install(), ben = install(), drop = ana.shelf.library.dropFolder
            for (var i = 0; i < 25; i++) put("Volume " + (100 + i) + ".txt")
            var before = calls(ana, "uploadFinalize")
            drop.setOn(true)
            tryVerify(function () { return drop.added === 25 }, 40000)
            tryVerify(function () { return ben.shelf.shownOthers.length === 25 }, 15000)
            verify(calls(ana, "uploadFinalize") - before <= 4, "lists sent: " + (calls(ana, "uploadFinalize") - before))
        }

        function test_nothing_is_added_twice_after_a_restart() {
            put("Kept Book.txt")
            var ana = install(), drop = ana.shelf.library.dropFolder
            drop.setOn(true)
            tryVerify(function () { return drop.added === 1 }, 8000)
            wait(700)
            ana.destroy()
            wait(50)
            var again = install(), later = again.shelf.library.dropFolder
            verify(later.on, "still on after a restart")
            var uploads = calls(again, "uploadUrl")
            wait(900)
            compare(later.added + later.skipped, 0)
            compare(calls(again, "uploadUrl"), uploads)
        }

        function test_a_book_you_took_off_stays_off() {
            put("Regret.txt", "the same text")
            var ana = install(), lib = ana.shelf.library, drop = lib.dropFolder
            drop.setOn(true)
            tryVerify(function () { return drop.added === 1 }, 8000)
            tryVerify(function () { return lib.listHeld === 0 && !lib.catalogBusy }, 5000)
            var book = lib.ownWorks()[0]
            lib.stopSharing(book)
            tryVerify(function () { return !lib.stoppingShare && lib.ownWorks().length === 0 }, 10000)
            put("Regret again.txt", "the same text")
            tryVerify(function () { return drop.skipped === 1 }, 8000)
            compare(drop.problems, [{ name: "Regret again.txt", why: Catalog.TAKEN_OFF }])
            compare(titles(ana), [])
            tryVerify(function () { return ana.basecamp.calls.some(function (c) { return c.method === "remove" && c.args[0] === book.cid }) }, 3000)
        }

        function test_a_shortcut_is_not_followed() {
            put("Diary.txt")
            var ana = install(), drop = ana.shelf.library.dropFolder
            var map = {}
            map[folder + "/Diary.txt"] = { title: "Diary", author: "", source: "filename", link: true }
            ana.basecamp.fileMetaMap = map
            drop.setOn(true)
            tryVerify(function () { return drop.problems.length === 1 }, 8000)
            compare(drop.problems[0].name, "Diary.txt")
            wait(500)
            compare(titles(ana), [])
            compare(drop.problems.length, 1)
        }

        function test_it_waits_for_storage() {
            var ana = install(), lib = ana.shelf.library, drop = lib.dropFolder
            lib.storageState = "down"
            put("Patient Book.txt")
            drop.setOn(true)
            wait(900)
            compare(drop.added, 0)
            compare(drop.problems, [])
            lib.storageState = "running"
            tryVerify(function () { return drop.added === 1 }, 8000)
        }

        // Your own add goes first, and the Add window keeps what you typed.
        function test_your_own_add_goes_first() {
            put("Folder One.txt")
            put("Folder Two.txt")
            var mine = dir + "/my own book.txt", written = false
            Bytes.writeFile(mine, "my own", function () { written = true })
            tryVerify(function () { return written }, 5000)
            var ana = install(), lib = ana.shelf.library, drop = lib.dropFolder, told = []
            lib.shared.connect(function (title) { told.push(title) })
            drop.setOn(true)
            tryVerify(function () { return lib.sharing }, 8000)
            ana.shelf.openAdd()
            verify(!lib.formSharing)
            lib.share("My Own Book", "Me", mine)
            verify(lib.formSharing)
            tryVerify(function () { return told.length === 1 }, 10000)
            compare(told, ["My Own Book"])
            compare(titles(ana), ["Folder One", "My Own Book"])
            tryVerify(function () { return drop.added === 2 }, 10000)
            compare(told.length, 1)
        }

        function test_an_open_add_window_is_left_alone() {
            put("Folder Book.txt")
            var ana = install(), lib = ana.shelf.library, drop = lib.dropFolder
            drop.setOn(true)
            ana.shelf.openAdd()
            wait(900)
            compare(drop.added, 0)
            verify(ana.shelf.adding)
            ana.shelf.adding = false
            tryVerify(function () { return drop.added === 1 }, 8000)
        }

        function test_turning_it_on_asks_first() {
            put("One.txt")
            var ana = install(), drop = ana.shelf.library.dropFolder
            ana.shelf.setDashboardOpen(true)
            var button = ana.shelf.findNamed(ana.shelf, "shelf.dashboard.dropSwitch")
            var text = ana.shelf.findNamed(ana.shelf, "shelf.dashboard.dropText")
            button.clicked()
            tryVerify(function () { return button.text === "Share everything in it" }, 3000)
            verify(!drop.on)
            verify(text.text.indexOf("Everyone") === 0 && text.text.indexOf("1 book is in it") > 0, text.text)
            ana.shelf.findNamed(ana.shelf, "shelf.dashboard.dropCancel").clicked()
            compare(button.text, "Turn on")
            verify(!drop.on)
            button.clicked()
            tryVerify(function () { return button.text === "Share everything in it" }, 3000)
            button.clicked()
            verify(drop.on)
            tryVerify(function () { return text.text.indexOf("1 book added") > 0 }, 8000, text.text)
            button.clicked()
            verify(!drop.on)
        }
    }
}

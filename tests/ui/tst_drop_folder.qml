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
             "hiddenCards", "kept", "privates", "dests", "drawnCovers", "dropFolderSeen", "dropFolderPlan", "stored"].forEach(function (k) { memory.setValue(k, "") })
            memory.setValue("dropFolderOn", false)
            memory.setValue("dropFolderAsk", false)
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

        // A computer nobody sits at: Storage deletes its books after 30 days, and they come back by themselves.
        function test_its_books_are_put_in_again() {
            var ana = install(), lib = ana.shelf.library
            put("First Book.txt")
            put("Second Book.md")
            lib.dropFolder.setOn(true)
            tryVerify(function () { return lib.dropFolder.added === 2 && !lib.catalogBusy }, 10000)
            var cids = lib.ownWorks().map(function (w) { return w.cid })
            network.files = {}
            lib.renewStepMs = 20
            lib.renewIn(1)
            tryVerify(function () { return cids.every(function (c) { return !!network.files[c] }) }, 8000)
            verify(cids.every(function (c) { return ana.basecamp.advertised[c] }))
        }

        // The listing of a folder that is not there is the listing of another one.
        function test_a_folder_that_is_not_there_shares_nothing() {
            var ana = install(), drop = ana.shelf.library.dropFolder
            drop.folder = dir + "/no such folder"
            drop.startReview()
            tryVerify(function () { return drop.looked }, 3000)
            compare(drop.review.count, 0)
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
            // 3, and one or two more on a slow computer: the list is also sent again every few seconds.
            verify(calls(ana, "uploadFinalize") - before <= 8, "lists sent: " + (calls(ana, "uploadFinalize") - before))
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

        // A batch of free books shared while a folder book is on its way waits for
        // it, and each answer goes to the right one. Cancelling leaves the folder's.
        // A message carries 50 books. The rest is in the list it names.
        function test_all_books_of_a_big_sharer_arrive() {
            var ben = install(), lib = ben.shelf.library, works = []
            for (var i = 0; i < 120; i++)
                works.push({ id: "many-" + i, title: "Many " + i, author: "Ana", kind: "book", filename: i + ".txt",
                             cid: "zDvManyBooks" + i, size: 5, addedAt: 1000 + i })
            network.send(null, Catalog.TOPIC, Catalog.catalogPointer(network.put(Catalog.catalogDocument(works)), works))
            tryVerify(function () { return lib.works.length >= 50 }, 5000)
            tryVerify(function () { return lib.works.length === 120 }, 6000, "all of them, not " + lib.works.length)
        }

        function test_a_batch_waits_for_the_folder_book() {
            put("Folder One.txt")
            put("Folder Two.txt")
            var jobs = [], written = 0
            for (var i = 0; i < 2; i++) {
                jobs.push({ rowIndex: i, title: "Batch " + i, author: "Me", path: dir + "/batch " + i + ".txt" })
                Bytes.writeFile(jobs[i].path, "batch text " + i, function () { written++ })
            }
            tryVerify(function () { return written === 2 }, 5000)
            var ana = install(), lib = ana.shelf.library, drop = lib.dropFolder, rows = [], ended = [], told = 0
            lib.batchRowFinished.connect(function (row, ok, why) { rows.push(row + ":" + ok + ":" + why) })
            lib.batchShareFinished.connect(function (n, failed) { ended.push(n + "/" + failed) })
            lib.shared.connect(function () { told++ })
            lib.shareFailed.connect(function () { told++ })
            ana.shelf.openAdd()
            ana.shelf.adding = false
            drop.setOn(true)
            tryVerify(function () { return lib.sharing }, 8000)
            ana.shelf.openAdd()
            verify(lib.startBatchShare(jobs))
            lib.cancelBatchShare()
            verify(!lib.formSharing && lib.sharing, "only the batch is cancelled")
            verify(lib.startBatchShare(jobs))
            tryVerify(function () { return ended.length === 1 }, 15000)
            compare(rows, ["0:true:", "1:true:"])
            compare(ended, ["2/0"])
            compare(titles(ana), ["Batch 0", "Batch 1", "Folder One"])
            ana.shelf.adding = false
            tryVerify(function () { return drop.added === 2 }, 10000)
            compare(told, 0, "neither the folder nor the batch speaks as a single add")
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

        function named(person, name) {
            return person.shelf.findNamed(person.shelf, name)
        }

        function press(person, name) {
            var button = named(person, name)
            verify(button && button.visible && button.enabled, name)
            button.clicked()
        }

        function names(drop) {
            var out = []
            for (var i = 0; i < drop.review.count; i++) out.push(drop.review.get(i).title)
            return out.sort()
        }

        function indexOf(drop, name) {
            for (var i = 0; i < drop.review.count; i++) if (drop.review.get(i).name === name) return i
            return -1
        }

        // The list, with the title and author of every file, is ready.
        function listed(drop, n) {
            tryVerify(function () { return drop.looked && drop.review.count === n && !drop.unread.length }, 8000)
        }

        function share(person, n) {
            var lib = person.shelf.library, drop = lib.dropFolder
            for (var i = 0; i < n; i++) put("Book " + String.fromCharCode(65 + i) + ".txt")
            drop.setOn(true)
            tryVerify(function () { return drop.added === n && lib.listHeld === 0 && !lib.catalogBusy && !lib.sharing }, 30000)
        }

        function test_turning_it_on_shows_the_books_first() {
            put("One.txt")
            put("Two.txt")
            var ana = install(), drop = ana.shelf.library.dropFolder
            ana.shelf.setDashboardOpen(true)
            var button = named(ana, "shelf.dashboard.dropSwitch"), text = named(ana, "shelf.dashboard.dropText")
            compare(button.text, "Turn on")
            press(ana, "shelf.dashboard.dropSwitch")
            tryVerify(function () { return button.text === "Share 2 books" }, 3000)
            verify(!drop.on)
            verify(text.text.indexOf("Everyone") === 0, text.text)
            tryVerify(function () { return named(ana, "shelf.drop.list").contentHeight > 100 }, 3000)
            press(ana, "shelf.dashboard.dropCancel")
            compare(button.text, "Turn on")
            wait(500)
            verify(!drop.on)
            compare(titles(ana), [])
            press(ana, "shelf.dashboard.dropSwitch")
            tryVerify(function () { return button.text === "Share 2 books" }, 3000)
            press(ana, "shelf.dashboard.dropSwitch")
            verify(drop.on)
            tryVerify(function () { return text.text.indexOf("2 books added") > 0 }, 8000, text.text)
            press(ana, "shelf.dashboard.dropSwitch")
            verify(!drop.on)
        }

        function test_titles_and_authors_can_be_changed() {
            put("wrong name.txt")
            put("Right Name.txt")
            var ana = install(), drop = ana.shelf.library.dropFolder, map = {}
            map[folder + "/Right Name.txt"] = { title: "The Right Name", author: "Ann Author", source: "epub", link: false }
            map[folder + "/wrong name.txt"] = { title: "wrong name", author: "nobody", source: "epub", link: false }
            ana.basecamp.fileMetaMap = map
            ana.shelf.setDashboardOpen(true)
            press(ana, "shelf.dashboard.dropSwitch")
            listed(drop, 2)
            compare(names(drop), ["The Right Name", "wrong name"])
            // Typed in the row on the screen.
            var i = indexOf(drop, "wrong name.txt"), list = named(ana, "shelf.drop.list")
            tryVerify(function () { return !!list.itemAtIndex(i) }, 3000)
            var field = ana.shelf.findNamed(list.itemAtIndex(i), "shelf.drop.title")
            field.focusInput()
            field.input.selectAll()
            "Good".split("").forEach(function (key) { keyClick(key) })
            compare(drop.review.get(i).title, "Good")
            drop.change(i, "author", "Me")
            press(ana, "shelf.dashboard.dropSwitch")
            tryVerify(function () { return drop.added === 2 }, 10000)
            compare(ana.shelf.library.ownWorks().map(function (w) { return w.title + "/" + w.author }).sort(), ["Good/Me", "The Right Name/Ann Author"])
        }

        // Share pressed before the files were read: they still get their own titles.
        function test_sharing_before_the_titles_are_read() {
            put("file one.txt")
            var ana = install(), drop = ana.shelf.library.dropFolder, map = {}
            map[folder + "/file one.txt"] = { title: "Real Title", author: "Real Author", source: "epub", link: false }
            ana.basecamp.fileMetaMap = map
            drop.startReview()
            tryVerify(function () { return drop.review.count === 1 }, 3000)
            drop.unread = [drop.marks[0]]
            drop.review.setProperty(0, "title", Catalog.titleFromFilename("file one.txt"))
            drop.review.setProperty(0, "author", "")
            drop.approve()
            tryVerify(function () { return drop.added === 1 }, 8000)
            compare(ana.shelf.library.ownWorks()[0].title, "Real Title")
            compare(ana.shelf.library.ownWorks()[0].author, "Real Author")
        }

        function test_a_book_left_out_is_never_shared() {
            put("Public.txt")
            put("Private.txt")
            var ana = install(), drop = ana.shelf.library.dropFolder
            drop.startReview()
            listed(drop, 2)
            drop.pick(indexOf(drop, "Private.txt"), false)
            compare(drop.picked, 1)
            drop.approve()
            tryVerify(function () { return drop.added === 1 }, 8000)
            wait(900)
            compare(titles(ana), ["Public"])
            ana.destroy()
            wait(50)
            var again = install(), later = again.shelf.library.dropFolder
            verify(later.on)
            wait(900)
            compare(later.added, 0)
            compare(titles(again), ["Public"])
            // Off and on again: not in the list any more.
            later.setOn(false)
            later.startReview()
            tryVerify(function () { return later.looked }, 3000)
            compare(later.review.count, 0)
        }

        // A changed title is kept if the app closes before its turn came.
        function test_changed_titles_outlive_a_restart() {
            put("draft.txt")
            var ana = install(), lib = ana.shelf.library, drop = lib.dropFolder
            drop.startReview()
            listed(drop, 1)
            drop.change(0, "title", "Final Title")
            lib.storageState = "down"
            drop.approve()
            wait(800)
            compare(drop.added, 0)
            ana.destroy()
            wait(50)
            var again = install(), later = again.shelf.library.dropFolder
            tryVerify(function () { return later.added === 1 }, 8000)
            compare(titles(again), ["Final Title"])
            tryVerify(function () { return Object.keys(later.plan).length === 0 }, 3000)
        }

        function test_ask_me_first_lists_later_books() {
            var ana = install(), drop = ana.shelf.library.dropFolder
            ana.shelf.setDashboardOpen(true)
            press(ana, "shelf.dashboard.dropSwitch")
            tryVerify(function () { return drop.looked }, 3000)
            named(ana, "shelf.drop.ask").toggled()
            verify(drop.askFirst)
            press(ana, "shelf.dashboard.dropSwitch")
            verify(drop.on)
            put("Later One.txt")
            put("Later Two.txt")
            listed(drop, 2)
            wait(700)
            compare(titles(ana), [])
            drop.pick(indexOf(drop, "Later Two.txt"), false)
            compare(named(ana, "shelf.dashboard.dropSwitch").text, "Share 1 book")
            press(ana, "shelf.dashboard.dropSwitch")
            tryVerify(function () { return drop.added === 1 }, 8000)
            wait(700)
            compare(titles(ana), ["Later One"])
            compare(drop.review.count, 0)
            // Switched off: the next one is shared by itself.
            named(ana, "shelf.drop.ask").toggled()
            put("Later Three.txt")
            tryVerify(function () { return drop.added === 2 }, 8000)
        }

        // No title or author inside, and awkward names: added all the same.
        function test_a_file_without_details_is_added() {
            var files = ["IMG_0001.txt", "IMG_0002.txt", "pg1342.txt", "___.txt", "1984.txt", "2024-01-02.txt", "2024-01-03.txt", "Dune 2.txt", "broken.pdf", "broken.epub"]
            files.forEach(function (name) { put(name) })
            var ana = install(), drop = ana.shelf.library.dropFolder
            drop.startReview()
            listed(drop, files.length)
            compare(drop.picked, files.length)
            var expected = ["1984", "2024 01 02", "2024 01 03", "Broken", "Dune 2", "IMG 0001", "IMG 0002", "___", "pg1342"]
            compare(names(drop).filter(function (n, i, all) { return all.indexOf(n) === i }), expected)
            drop.approve()
            tryVerify(function () { return drop.added + drop.skipped === files.length }, 30000)
            // The two called "broken" have one title: the second is skipped, and it says so.
            compare(titles(ana), expected)
            compare(drop.problems.length, 1)
        }

        function test_a_book_you_have_is_not_ticked() {
            var ana = install(), drop = ana.shelf.library.dropFolder
            share(ana, 1)
            drop.setOn(false)
            drop.seen = new Set()
            drop.startReview()
            listed(drop, 1)
            compare(drop.review.get(indexOf(drop, "Book A.txt")).note, Catalog.ALREADY_ON_SHELF)
            verify(!drop.review.get(indexOf(drop, "Book A.txt")).picked)
        }

        function test_select_and_stop_sends_one_list() {
            var ana = install(), ben = install(), lib = ana.shelf.library
            share(ana, 6)
            tryVerify(function () { return ben.shelf.shownOthers.length === 6 }, 15000)
            lib.stopStepMs = 20
            ana.shelf.setDashboardOpen(true)
            verify(!named(ana, "shelf.dashboard.selectAll").visible)
            press(ana, "shelf.dashboard.select")
            verify(!named(ana, "shelf.dashboard.stopSelected").enabled)
            press(ana, "shelf.dashboard.selectAll")
            var panel = named(ana, "shelf.dashboard.panel")
            compare(panel.tickedRows.length, 6)
            panel.tick(panel.yours.filter(function (r) { return r.title === "Book C" }), false)
            compare(panel.tickedRows.length, 5)
            var before = calls(ana, "uploadFinalize")
            press(ana, "shelf.dashboard.stopSelected")
            compare(lib.stopTotal, 0, "it asks first")
            press(ana, "shelf.dashboard.stopSelected")
            compare(lib.stopTotal, 5)
            tryVerify(function () { return lib.stopTotal === 0 }, 20000)
            compare(titles(ana), ["Book C"])
            compare(ana.shelf.notice, "Stopped sharing 5 books.")
            compare(calls(ana, "uploadFinalize") - before, 1)
            tryVerify(function () { return ben.shelf.shownOthers.length === 1 }, 40000, "others see them go")
            // The files are still in the folder.
            wait(900)
            compare(titles(ana), ["Book C"])
            verify(!ana.shelf.stopFinished)
        }

        function test_stopping_many_can_be_cut_short() {
            var ana = install(), ben = install(), lib = ana.shelf.library
            share(ana, 5)
            tryVerify(function () { return ben.shelf.shownOthers.length === 5 }, 15000)
            lib.stopStepMs = 300
            lib.stopMany(lib.ownWorks())
            tryVerify(function () { return lib.stopped === 2 && !lib.stoppingShare }, 10000)
            lib.cancelStops()
            tryVerify(function () { return lib.stopTotal === 0 }, 5000)
            wait(700)
            compare(lib.ownWorks().length, 3)
            compare(ana.shelf.notice, "Stopped sharing 2 of 5 books.")
            tryVerify(function () { return ben.shelf.shownOthers.length === 3 }, 15000)
        }
    }
}

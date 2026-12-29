import QtQuick 2.15
import QtTest 1.2
import QtCore
import TestFileBytes 1.0
import "../../src/qml"
import "../../src/qml/catalog.js" as Catalog
import "../../src/qml/room" as RoomParts
import "../../src/qml/room/logic.mjs" as RoomLogic
import "../../src/qml/room/comebacks.mjs" as Comebacks
import "../../src/qml/room/books.mjs" as HerBooks
import "../../src/qml/room/lessons.mjs" as LessonBook
import "../../src/qml/room/serbian-lines.mjs" as HerLines
import "../../src/qml/room/hoop.mjs" as HoopRules
import "../../src/qml/room/serbian-lines.mjs" as HerSerbian

// The Shelf as it opens for a reader: in its room. (The other tests start on
// the two bookcases.) Tests have no graphics card, so what the room looks
// like is not checked here; what it does is.
Item {
    id: bench
    property bool isActiveTab: true                // what Basecamp tells a view: its tab is the one in front
    width: 1200
    height: 760
    readonly property string pdf: "/tmp/parallel-shelf-tests/farewell-to-westphalia-foss-edition.pdf"

    Component { id: networkMaker; FakeNetwork {} }
    Component { id: installMaker; Install {} }
    Component { id: warmerMaker; RoomParts.Warmer {} }
    Component { id: memoryMaker; Settings { category: "parallel_shelf_v1" } }

    Canvas {                                       // a small cover
        id: painted; width: 96; height: 144; renderTarget: Canvas.Image; renderStrategy: Canvas.Immediate
        property bool done: false
        onPaint: { var c = getContext("2d"); c.fillStyle = "#1b2a4a"; c.fillRect(0, 0, 96, 144); c.fillStyle = "#c0392b"; c.fillRect(0, 30, 96, 26); c.fillStyle = "#f1c40f"; c.fillRect(30, 80, 40, 40) }
        onPainted: done = true
    }

    Canvas {                                       // a narrow cover: three wide, five high
        id: narrow; width: 90; height: 150; renderTarget: Canvas.Image; renderStrategy: Canvas.Immediate
        property bool done: false
        onPaint: { var c = getContext("2d"); c.fillStyle = "#24331f"; c.fillRect(0, 0, 90, 150); c.fillStyle = "#d8c9a3"; c.fillRect(12, 24, 66, 18) }
        onPainted: done = true
    }

    TestCase {
        name: "Room"
        when: windowShown

        property var network: null
        property var memory: null

        function initTestCase() {
            Qt.application.organization = "parallel-shelf-tests"
            Qt.application.domain = "parallel-shelf.test"
            memory = memoryMaker.createObject(bench)
        }

        function forget() {
            var keys = ["catalog", "shelf", "locals", "holds", "epoch", "downloaded", "readingPositions", "overrides",
                        "withdrawn", "kept", "privates", "dests", "requests", "art", "takedowns",
                        "drawnCovers", "covers", "sources", "darts", "scores", "likes", "likedBooks"]
            keys.forEach(function (k) { memory.setValue(k, "") })
            memory.setValue("roomFull", true)          // (the still view has its own tests)
            memory.sync()
        }

        function init() {
            failOnWarning(/room\/\w+\.(qml|mjs):\d+.*(Error|not an lvalue|Unable to assign)/)      // a handler that stops half way is a fault, seen or not
            failOnWarning(/Binding loop detected/)              // and so is a value that is worked out twice because asking for it changed it
            forget()
            network = createTemporaryObject(networkMaker, bench)
            mouseMove(bench, 600, 90)          // (the pointer does not rest where the last test left it: a row under it would have the light)
        }

        function cleanup() {
            bench.isActiveTab = true
            bench.width = 1200; bench.height = 760           // (a test of another size of window leaves the bench as it found it)
            compare(network.mistakes, [], "calls the real modules would refuse")
        }

        function install(options) {
            var reader = createTemporaryObject(installMaker, bench, { network: network, privacy: true })
            Object.assign(reader.basecamp, options || {})
            var lib = reader.shelf.library
            lib.files.coreDataDir = Catalog.folderOf(TestFileBytes.holdFile("zDvCoreFolder"))
            lib.ledger.retryMs = 20
            lib.gallery.retryMs = 20
            lib.scores.retryMs = 20
            lib.likes.retryMs = 20
            lib.likes.soon.interval = 60
            tryVerify(function () { return [lib.ledger, lib.gallery, lib.scores, lib.likes].every(function (l) { return l.listening && l.spareSecret }) }, 8000)
            return reader
        }

        function openRoom(reader) {
            reader.shelf.canDrawRoom = true
            reader.shelf.openRoom()
            tryVerify(function () { return reader.shelf.roomView.item && reader.shelf.roomView.item.mode === "menu" && !reader.shelf.roomView.item.still }, 60000)
            return reader.shelf.roomView.item
        }

        // From here on nothing moves but by the test's own steps, and Bagira lies where she lies when the room opens
        // (nine seconds later she gets up, and a slow machine can need longer than that to open it).
        function ownPace(room) {
            room.visible = false
            Object.assign(room.kitty, RoomLogic.newCat())
        }

        function books(n) {
            var list = []
            for (var i = 0; i < n; i++)
                list.push({ cid: "zDvRoomBook" + i, title: "Book " + i, author: "Writer " + i, filename: "b" + i + ".txt", size: 1000, kind: "book" })
            return list
        }

        function sent(kind) {
            return network.history.filter(function (m) { return JSON.stringify(m).indexOf(kind) >= 0 }).length
        }

        function find(item, name) {
            if (item.objectName === name) return item
            for (var i = 0; i < item.children.length; i++) {
                var got = find(item.children[i], name)
                if (got) return got
            }
            return null
        }

        // The window, the page in it and the room at one size: a press outside the page reaches nothing. (cleanup puts the bench back.)
        function sized(reader, room, w, h) {
            bench.width = w; bench.height = h; reader.width = w; reader.height = h; reader.shelf.width = w; reader.shelf.height = h; room.width = w; room.height = h
            wait(80)
        }
        // Where a part stands in its card.
        function boxIn(card, item) { var p = item.mapToItem(card, 0, 0); return { x: p.x, y: p.y, r: p.x + item.width, b: p.y + item.height } }
        // Books on the three shelves, for the tests of their cards: nine from other readers, three of your own and two you
        // keep, and three of them on the Reading Shelf. The Shelf has them in its own list and sorts them onto its shelves
        // itself, so they stay there whenever it looks again.
        function threeShelves(reader, room, mark) {
            var lib = reader.shelf.library, others = [], own = [], kept = []
            function book(cid, title, more) { return Object.assign({ id: (mark + cid).toLowerCase(), cid: mark + cid, title: title, author: "Writer of " + title, filename: cid + ".epub", size: 5000, kind: "book" }, more || {}) }
            for (var i = 0; i < 9; i++) others.push(book("O" + i, "Book " + i))
            for (i = 0; i < 3; i++) own.push(book("M" + i, "Own " + i, { mine: true }))
            for (i = 0; i < 2; i++) { kept.push(book("K" + i, "Kept " + i)); lib.keepWork(kept[i], "", "") }
            tryVerify(function () { return lib.isKept(kept[0]) && lib.isKept(kept[1]) }, 3000)
            for (var w of [own[0], kept[0], others[3]]) lib.setOnReadingShelf(w.cid, true)
            lib.works = others.concat(own, kept)
            reader.shelf.refreshNow()
            tryVerify(function () { return room.parallel.length === 14 && room.added.length === 5 && room.taken.length === 2 && room.readingList.length === 3 }, 3000,
                      "the three shelves are set: " + [room.parallel.length, room.added.length, room.taken.length, room.readingList.length])
            return { others: others, own: own, kept: kept }
        }

        function test_room_opens_and_its_places_open() {
            var room = openRoom(install())
            room.go("shelves")
            tryCompare(room, "panel", "shelves", 6000)
            room.go("desk")
            tryCompare(room, "panel", "desk", 6000)
            room.setMode("roam")
            compare(room.panel, "")
        }

        // A room whose file cannot be read says so and can be asked for again. The bookcases never stand in for it.
        function test_a_room_that_cannot_be_read_says_so() {
            var shelf = install().shelf, room = shelf.roomView, source = room.source
            ignoreWarning(/no-such-room/)
            room.source = "room/no-such-room.qml"
            shelf.openRoom()
            tryCompare(room, "status", Loader.Error, 5000)
            compare(shelf.roomOpen, true); verify(!find(shelf, "readingRoom").visible)
            var again = find(shelf, "shelf.roomAgain"); verify(again.visible && find(shelf, "shelf.roomComing").visible)
            room.source = source; again.clicked()
            tryVerify(function () { return room.item }, 25000); verify(!again.visible)
        }

        function test_a_coming_book_does_not_rebuild_the_list() {
            var reader = install()
            var room = openRoom(reader)
            reader.shelf.shownOthers = books(60)
            room.panel = "shelves"
            compare(find(reader.shelf, "rightCase").works.length, 0)     // no cards built behind the room
            var rows = find(room, "others.rows")
            tryCompare(rows, "count", 60)
            room.ordered = { "zDvGone": { cid: "zDvGone", title: "On its way" } }
            room.setComing("zDvGone", 0)
            tryCompare(rows, "count", 61)       // not on the shelf's own list any more, still shown
            rows.contentY = 900
            var rebuilt = 0
            room.othersChanged.connect(function () { rebuilt++ })
            room.takenChanged.connect(function () { rebuilt++ })
            for (var p = 1; p <= 9; p++) room.setComing("zDvGone", p / 10)
            compare(room.comingOf({ cid: "zDvGone" }), 0.9)
            compare(rebuilt, 0, "every percent rebuilt the whole list")
            compare(rows.contentY, 900)
            room.setComing("zDvGone", -1)
            tryCompare(rows, "count", 60)
        }

        function test_note_reaches_others_once_and_comes_down_again() {
            var ana = install(), ledger = ana.shelf.library.ledger
            forget()
            var ben = install(), board = ben.shelf.library.ledger
            compare(ledger.ask("The Machine Stops"), "")
            ledger.sendWaiting()
            tryVerify(function () { return board.list.length === 1 }, 3000)
            compare(board.list[0].text, "The Machine Stops")
            compare(board.list[0].secret, "")
            tryVerify(function () { return ledger.list[0].sent }, 3000)
            compare(sent("book-request"), 1)
            ledger.crossOut(ledger.list[0].id)
            tryVerify(function () { return board.list.length === 0 }, 3000)
            tryCompare(ledger.takenDown, "length", 0)
        }

        // The leaderboard of the dartboard: a game of 501 goes up under a name, every reader sees it, a better one takes
        // its place, and a name stands there once.
        readonly property string slowGame: "T20 T20 T20 T20 T20 T20 T20 T19 0 0 0 D12"
        readonly property string goodGame: "T20 T20 T20 T20 T20 T20 T20 T19 0 D12"
        readonly property string bestGame: "T20 T20 T20 T20 T20 T20 T20 T19 D12"
        function board(lib) { return lib.scores.list.map(function (e) { return e.name + " " + e.n }).join(", ") }

        function test_the_leaderboard_reaches_every_reader() {
            var ana = install(), hers = ana.shelf.library
            forget()
            var ben = install(), his = ben.shelf.library
            verify(hers.scores.put("  ", goodGame) !== "", "a name is asked for")
            verify(hers.scores.put("Ana", "D12") !== "", "and a whole game")
            compare(sent("darts-501"), 0, "until then nothing is sent")
            compare(hers.scores.put("Ana", slowGame), "")
            tryVerify(function () { return board(his) === "Ana 12" }, 3000)
            compare(his.scores.list[0].secret, "")
            verify(his.scores.put("ANA", slowGame) !== "", "the name is taken")
            tryVerify(function () { return his.scores.spareSecret !== "" }, 3000)
            compare(his.scores.put("Ben", goodGame), "")
            tryVerify(function () { return board(hers) === "Ben 10, Ana 12" }, 3000, "the fewest darts first")
            tryVerify(function () { return hers.scores.spareSecret !== "" }, 3000)
            verify(hers.scores.put("Ana", slowGame) !== "", "no better than the line she has")
            compare(hers.scores.put("Ana", bestGame), "")
            tryVerify(function () { return board(his) === "Ana 9, Ben 10" && board(hers) === "Ana 9, Ben 10" }, 3000, "one line for each: " + board(his) + " / " + board(hers))
            tryCompare(hers.scores.takenDown, "length", 0)
            hers.scores.takeDown(hers.scores.mine.id)
            tryVerify(function () { return board(his) === "Ben 10" }, 3000, "and it comes down for everybody")
            // what does not add up, or is somebody else's to take down, changes nothing
            his.scores.hear([JSON.stringify({ kind: "darts-501", v: 1, id: "0123456789abcdef0123456789abcdef", by: "0123456789abcdef0123456789abcdef", name: "Eve", darts: bestGame, at: 5 }),
                             JSON.stringify({ kind: "darts-501-done", v: 1, id: his.scores.list[0].id, secret: "0123456789abcdef0123456789abcdef" })])
            compare(board(his), "Ben 10")
            his.scores.save()
            compare(JSON.parse(his.scores.store.scores).list.length, 1)
        }

        // A like is anonymous, reaches every reader, and can be taken back. The picture with the most hangs by the door.
        function test_the_most_liked_picture_hangs_by_the_door() {
            var readers = [install()]
            for (var k = 0; k < 2; k++) { forget(); readers.push(install()) }
            var libs = readers.map(function (r) { return r.shelf.library }), ana = libs[0], ben = libs[1], cleo = libs[2]
            compare(ana.gallery.keep("0.3100001111"), ""); compare(ana.gallery.share(ana.gallery.list[0].id), "")
            compare(ben.gallery.keep("0.3200002222"), ""); compare(ben.gallery.share(ben.gallery.list[0].id), "")
            tryVerify(function () { return libs.every(function (l) { return l.gallery.list.length === 2 && l.gallery.list.every(function (p) { return p.sent }) }) }, 4000)
            function of(lib, art) { return lib.gallery.list.filter(function (p) { return p.art === art })[0] }
            function top(lib) { var b = lib.likes.best(lib.gallery.list); return b ? b.art + " " + lib.likes.counts[b.id] : "" }
            function everywhere(what) { tryVerify(function () { return libs.every(function (l) { return top(l) === what }) }, 4000, libs.map(top).join(" / ") + ", not " + what) }
            everywhere("")
            verify(ana.likes.toggle(of(ana, "0.3100001111")) !== "", "not her own")
            compare(cleo.likes.toggle(of(cleo, "0.3100001111")), "")
            everywhere("0.3100001111 1")
            compare(ana.likes.list[0].secret, "", "the secret stays with who gave it")
            compare(cleo.likes.toggle(of(cleo, "0.3200002222")), "")
            tryVerify(function () { return ana.likes.spareSecret !== "" }, 3000)
            compare(ana.likes.toggle(of(ana, "0.3200002222")), "")
            everywhere("0.3200002222 2")
            // taken back
            compare(ana.likes.toggle(of(ana, "0.3200002222")), ""); compare(cleo.likes.toggle(of(cleo, "0.3200002222")), "")
            everywhere("0.3100001111 1")
            // given and taken back at once: nothing goes out
            tryVerify(function () { return ben.likes.spareSecret !== "" && libs.every(function (l) { return l.likes.takenDown.length === 0 }) }, 3000)
            ben.likes.soon.interval = 3000
            var before = sent("art-like") + sent("art-like-done")
            compare(ben.likes.toggle(of(ben, "0.3100001111")), ""); compare(top(ben), "0.3100001111 2"); compare(ben.likes.toggle(of(ben, "0.3100001111")), "")
            wait(200); compare(sent("art-like") + sent("art-like-done"), before)
            // nobody else can take one back
            var one = cleo.likes.list[0]
            ben.likes.hear([JSON.stringify({ kind: "art-like-done", v: 1, id: one.id, secret: "0123456789abcdef0123456789abcdef" })])
            compare(top(ben), "0.3100001111 1")
            // and it is there after a restart
            cleo.likes.save(); compare(JSON.parse(cleo.likes.store.likes).list.length, 1)
        }

        // In the room: the canvas by the door has it, its plate says how many, E opens it in the collection, and the
        // heart there gives a like and takes it back.
        function test_the_canvas_by_the_door() {
            var maker = install(), hers = maker.shelf.library
            forget()
            var reader = install(), room = openRoom(reader), lib = reader.shelf.library
            tryCompare(room, "fade", 1, 5000)
            var plate = find(room, "artArt.plate")
            compare(room.mostLikedArt, ""); compare(plate.text, "MOST LIKED")
            hers.gallery.keep("0.3100001111"); hers.gallery.share(hers.gallery.list[0].id)
            tryVerify(function () { return room.pictures.length === 1 }, 4000)
            compare(room.mostLikedArt, "", "no like, no picture")
            room.setMode("roam"); room.forceActiveFocus()
            room.me.x = 1.30; room.me.z = 1.72; room.me.yaw = 3.65; room.me.pitch = 0.2
            tryVerify(function () { return room.aimed && room.aimed[0] === "liked" }, 3000, "looking at it")
            keyClick(Qt.Key_E)
            tryCompare(room, "panel", "collection", 6000)
            var card = find(room, "collection"), heart = find(room, "collection.like")
            verify(/^Give a like/.test(find(room, "collection.head").words), "the collection asks for likes"); verify(/Do you like it/.test(find(room, "collection.head.left").words), find(room, "collection.head.left").words)
            tryCompare(card, "opacity", 1, 3000)
            verify(heart.visible && !heart.on); compare(heart.words, "Like")
            mouseClick(heart)
            tryVerify(function () { return heart.on && heart.words === "1 like" }, 2000)
            compare(room.mostLikedArt, "0.3100001111"); compare(plate.text, "MOST LIKED · 1 LIKE")
            tryVerify(function () { return hers.likes.list.length === 1 }, 4000, "and its maker hears of it")
            mouseClick(heart)
            tryVerify(function () { return !heart.on && room.mostLikedArt === "" }, 2000)
            compare(plate.text, "MOST LIKED")
            // a picture of your own: how many like it, and no heart to press
            room.keepAndHang(); lib.gallery.keep("0.3200002222"); lib.gallery.share(lib.gallery.list[0].id)
            var mine = lib.gallery.list.filter(function (p) { return p.mine })[0]
            room.picked = mine.id; verify(!heart.visible)
            tryVerify(function () { return hers.gallery.list.length === 2 }, 4000)
            tryVerify(function () { return hers.likes.spareSecret !== "" }, 3000)
            compare(hers.likes.toggle(hers.gallery.list.filter(function (p) { return p.id === mine.id })[0]), "")
            tryVerify(function () { return heart.visible && heart.still && heart.words === "1 like" }, 4000)
            mouseClick(heart); wait(50); compare(lib.likes.list.length, 1)
        }

        // Books you like: the heart beside the cover, on every shelf's card. They have a list of their own in the reading
        // corner and the lower board of the small bookcase; it is kept on this machine and nothing of it is sent.
        function test_the_books_you_like() {
            var reader = install(), room = openRoom(reader), lib = reader.shelf.library
            tryCompare(room, "fade", 1, 5000)
            var on = threeShelves(reader, room, "zDvLike"), art = find(room, "readingArt")
            function levels() { return art.books.map(function (b) { return b.level + " " + b.title }).sort().join(", ") }
            var before = levels(); verify(before.indexOf("1 ") < 0, before)
            var said = sent("art-like")
            for (var size of [[1440, 860], [1100, 720], [900, 560], [700, 760]]) {
                var what = size.join("x")
                sized(reader, room, size[0], size[1])
                room.panel = ""; room.panel = "shelves"
                var card = room.shelfUp, heart = find(room, "others.like")
                tryCompare(card, "opacity", 1, 3000)
                card.chosen = on.others[2]
                tryVerify(function () { return heart.visible && !heart.on }, 2000, what)
                var h = boxIn(card, heart); verify(h.x >= 36 && h.r <= card.width - 36 && h.b <= card.height, "inside the card, " + what)
                mouseClick(heart); tryCompare(heart, "on", true, 1000, what)
                compare(room.likedList.map(function (w) { return w.cid }), [on.others[2].cid], what)
                compare(room.standing[3], 1); verify(levels().indexOf("1 " + on.others[2].title) >= 0, "on the lower board: " + levels())
                room.notice = ""; room.panel = ""; room.panel = "yours"
                var corner = room.shelfUp; tryCompare(corner, "opacity", 1, 3000)
                compare(corner.tab, "reading")
                var tabs = boxIn(corner, find(room, "table.tabs")); verify(tabs.r <= corner.width - 36, "three lists beside each other, " + what + ": " + tabs.r + " of " + corner.width)
                if (corner.wide) verify(tabs.r <= 36 + find(room, "table.find").parent.width + 0.5, "and over the search, " + what)
                mouseClick(find(room, "table.tab.liked")); compare(corner.tab, "liked")
                tryCompare(find(room, "table.rows"), "count", 1, 2000)
                corner.chosen = on.others[2]; var there = find(room, "table.like")
                tryVerify(function () { return there.visible && there.on }, 2000)
                mouseClick(there); tryCompare(find(room, "table.rows"), "count", 0, 2000)
                compare(levels(), before, "as it stood before")
                room.notice = ""; room.panel = ""
            }
            lib.setLikesBook(on.own[0].cid, true); lib.setLikesBook(on.others[1].cid, true)
            compare(JSON.parse(lib.gallery.store.likedBooks), [on.others[1].cid, on.own[0].cid], "kept, the last one first")
            compare(sent("art-like"), said, "nothing goes out")
        }

        // The privacy switch has two notes, up and down. The party has music: on with it, off with it, asked for again
        // while it lasts, and off while you read, when the room is out of sight and when it is closed.
        function test_the_switches_are_heard() {
            var reader = install(), room = openRoom(reader), lib = reader.shelf.library
            var heard = function () { return reader.basecamp.soundsPlayed.filter(function (s) { return /^(notes|party)/.test(s) }).join(" ") }
            var next = function (want) { reader.basecamp.soundsPlayed = []; return want }
            room.privacy = false
            room.togglePrivacy(); tryVerify(function () { return heard() === "notes-up" && !lib.soundAsked }, 2000)
            room.togglePrivacy(); tryVerify(function () { return heard() === "notes-up notes-down" }, 2000)
            var told = function () { return !lib.musicAsked }
            next(); room.toggleParty(); tryVerify(function () { return heard() === "party" && told() }, 2000)
            next(); lib.musicTimer.interval = 60; tryVerify(function () { return /^party( party)+$/.test(heard()) }, 2000, "asked for again"); lib.musicTimer.interval = 60000
            tryVerify(told, 2000); next()
            room.toggleParty(); tryVerify(function () { return heard() === "party-off" && !lib.musicHeard }, 2000)
            compare(lib.musicTimer.running, false, "and then nothing is asked any more")
            // on and off again before the core has answered: off is what counts
            next(); room.toggleParty(); room.toggleParty()
            tryVerify(function () { return /party-off$/.test(heard()) && !lib.musicHeard && told() }, 3000)
            next(); room.toggleParty(); tryVerify(function () { return heard() === "party" && told() }, 2000)
            room.visible = false; tryVerify(function () { return heard() === "party party-off" && told() }, 2000, "out of sight")
            room.visible = true; tryVerify(function () { return heard() === "party party-off party" && told() }, 2000)
            reader.shelf.roomView.sourceComponent = undefined; reader.shelf.roomView.source = ""
            tryVerify(function () { return heard() === "party party-off party party-off" && !lib.musicHeard }, 3000, "the room is closed: " + heard())
        }

        function test_an_older_core_has_no_party_music() {
            var reader = install({ noMusic: true }), lib = reader.shelf.library
            lib.music(true)
            tryVerify(function () { return !lib.musicWorks }, 2000)
            verify(!lib.musicTimer.running && lib.soundWorks, "it is asked once, and the other sounds go on")
        }

        // The dartboard by the door: you walk to the line, aim, hold, let go, and it is scored; Esc brings you back.
        function test_darts_are_thrown_from_the_line() {
            var reader = install(), room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            var darts = find(room, "darts"), card = find(room, "darts.card")
            verify(!darts.visible && !card.visible)
            room.setMode("roam")
            room.use("darts")
            tryVerify(function () { return room.panel === "darts" }, 8000, "you are at the line")
            tryVerify(function () { return darts.ready && darts.awake }, 5000, "and look at the board")
            verify(Math.abs(room.fov - darts.fov) < 0.001)
            verify(darts.dart0.y > 0 && darts.dart0.x > -2, "a dart is in your hand")
            // the mouse: pressed it is held, let go it flies to where the sight is
            var hand = find(room, "darts.hand"), p = darts.onScreen(0, 0.134)
            verify(p.y > hand.y && p.y < card.y, "the board stands clear of the card")
            mouseMove(hand, p.x, p.y - hand.y)
            verify(find(room, "darts.sight").visible)
            var back = darts.onBoard(p.x, p.y)
            verify(Math.abs(back[0]) < 1e-6 && Math.abs(back[1] - 0.134) < 1e-6)
            mousePress(hand, p.x, p.y - hand.y)
            verify(darts.held >= 0)
            tryVerify(function () { return darts.held > 1 }, 4000)
            mouseRelease(hand, p.x, p.y - hand.y)
            verify(darts.flying !== null)
            tryVerify(function () { return darts.game.turn.length === 1 }, 3000)
            verify(Math.abs(darts.dart0.x + 2.96) < 0.01 && Math.abs(darts.dart0.y - 1.864) < 0.03, "it stands where you aimed: " + darts.dart0)
            compare(darts.game.left[0], 301 - darts.game.turn[0].value)
            compare(find(room, "darts.left.you").text, String(darts.game.left[0]))
            compare(reader.basecamp.calls.filter(function (c) { return c.method === "playSound" && c.args[0] === "dart" }).length, 1)
            // the keys: the arrows aim, the space bar is the hand
            keyClick(Qt.Key_Left)
            keyPress(Qt.Key_Space); wait(60); keyRelease(Qt.Key_Space)
            tryVerify(function () { return darts.game.turn.length === 2 }, 3000)
            verify(room.me.y < 0.001, "and you do not jump")
            // the third: the darts come out by themselves
            keyPress(Qt.Key_Space); wait(60); keyRelease(Qt.Key_Space)
            tryVerify(function () { return darts.game.turn.length === 3 }, 3000)
            tryVerify(function () { return darts.game.turn.length === 0 && darts.dart1.y === 0 && darts.dart0.x > -2 }, 5000)
            var left = darts.game.left[0]
            keyClick(Qt.Key_Escape)
            tryCompare(room, "panel", "", 3000)
            tryVerify(function () { return Math.abs(room.fov - 0.6745) < 0.001 }, 3000, "you look up again")
            compare(darts.dart0.y, 0, "the dart in your hand is put away")
            room.use("darts")
            tryVerify(function () { return darts.awake }, 8000)
            compare(darts.game.left[0], left, "the game is as you left it")
        }

        // Against Bagira: she comes to your feet, where you cannot see her or look down at her; her darts come up from there.
        function test_bagira_comes_to_the_line_and_throws_from_your_feet() {
            var room = openRoom(install())
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam"); room.party = true
            RoomLogic.catPut(room.kitty, "top3", "lie", 9999)
            room.me = Object.assign(room.me, { x: -0.46, z: 1.575, yaw: 1.5708, pitch: 0.08 })
            room.panel = "darts"
            var darts = find(room, "darts"), go = function (until, secs) { for (var t = 0; t < secs && !until(); t += 0.05) room.step(0.05); return until() }
            darts.fresh(301, true)
            tryVerify(function () { room.step(0.02); return room.dartsCat }, 8000, "you are at the line, and she is asked for")
            verify(!darts.herReady)
            verify(go(function () { return room.dartsThere }, 19), "and comes, from the top of the bookcases, before anybody tires of waiting")
            verify(room.hunt === 0, "the spots of the party do not matter to her now")
            verify(Math.hypot(room.kitty.x - room.me.x, room.kitty.z - room.me.z) < 0.7, "she sits at your feet")
            ;[room.kitty.y, room.kitty.y + 0.35].forEach(function (y) {      // (a hand of space above her ears, too)
                var far = Math.abs(room.kitty.x - room.me.x)
                verify(Math.atan2(RoomLogic.EYE - y, far) - room.me.pitch > Math.atan(darts.fov) + 0.3, "far under the foot of your view")
            })
            // she stays there
            go(function () { return false }, 6)
            verify(room.dartsThere && room.kitty.place === "you")
            // looking down: the mouse and the keys aim, and move nothing else
            var pitch = room.me.pitch, yaw = room.me.yaw
            room.visible = true
            mousePress(room, 600, 300); mouseMove(room, 600, 700); mouseMove(room, 300, 740); mouseRelease(room, 300, 740)
            keyClick(Qt.Key_Down); keyClick(Qt.Key_Left)
            room.visible = false
            compare(room.me.pitch, pitch); compare(room.me.yaw, yaw)
            darts.flying = null; darts.fresh(301, true)
            go(function () { return room.dartsThere }, 10)
            tryVerify(function () { return darts.awake }, 9000, "the view has come to rest on the board")      // (that takes real time, not the room's)
            darts.game = Object.assign({}, darts.game, { who: 1 })
            verify(go(function () { return darts.flying !== null }, 5), "she throws")
            var f = darts.flying
            verify(f.from[1] < 0.5 && Math.abs(f.from[0] - room.kitty.x) < 0.2 && Math.abs(f.from[2] - room.kitty.z) < 0.2, "from where she sits: " + f.from)
            verify(go(function () { return darts.game.turn.length === 3 || darts.game.over }, 12))
            room.panel = ""
            verify(!room.dartsCat && !room.kitty.tour, "and afterwards she is her own again")
        }

        // Every line she was given to say, as words: read by the system's voice, or one of her recordings.
        function saidAloud(calls) {
            return calls.filter(function (c) { return c.method === "speak" || c.method === "sayRecorded" }).map(function (c) {
                return c.method === "speak" ? String(c.args[0]) : c.args[0].slice(3).split(" ").map(function (n) { return HerLines.LINES.filter(function (l) { return l[0] === n })[0][2] }).join(" ")
            })
        }

        // Now and then she asks for a game herself: Y takes you to the line and she comes; N, or no answer, and it is let be.
        // A game won from Bagira can be claimed as an NFT in Logos Pioneers: only when asked, and never twice at once.
        function test_a_game_won_from_bagira_can_be_claimed() {
            var reader = install(), room = openRoom(reader), lib = reader.shelf.library, asked = [], answers = []
            tryCompare(room, "fade", 1, 5000)
            room.glide = null; room.panel = "darts"
            var darts = find(room, "darts"), button = find(room, "darts.claim"), says = find(room, "darts.claim.says"), was = lib.host
            var win = function (her) {
                darts.fresh(301, her)
                var all = [["T20", "T20", "T20", "T20", "T19"], ["20", "5", "Bull"]]
                darts.game = Object.assign({}, darts.game, { left: [4, 226], begun: 121, turn: [{ n: 20, m: 3, value: 60, name: "T20" }, { n: 19, m: 3, value: 57, name: "T19" }], count: [5, 3], all: all })
                darts.flying = { i: 2, from: darts.hand, to: [0, 0, 0], u: 0.134 * Math.sin(3 * Math.PI / 10), v: 0.134 * Math.cos(3 * Math.PI / 10), w: 0, k: 0, secs: 0.3, rise: 0.3 }
                darts.land()
                compare(darts.game.winner, 0, "a 4 finishes it")
            }
            lib.host = { request: function (what, args, done) { asked.push([what, args]); answers.push(done) } }
            win(false); verify(!room.toClaim, "alone there is nobody to beat")
            win(true); verify(room.toClaim, "you won, and Basecamp can ask")
            tryVerify(function () { return button.visible && find(room, "darts.card").opacity === 1 }, 5000, "the button is on the card")
            compare(asked.length, 0, "nothing goes out before you ask")
            button.clicked(); button.clicked()
            compare(asked.length, 1, "once, however often it is pressed")
            compare(asked[0][0], "lez.game.finish")
            var run = JSON.parse(asked[0][1].replay)
            compare([run.from, run.you, run.bagira, run.end.status], [301, "T20 T20 T20 T20 T19 4", "20 5 Bull", "WON"])
            verify(!button.enabled)
            answers[0]({ ok: false, error: "unavailable" })
            verify(button.enabled); verify(says.text.indexOf("Logos Pioneers") >= 0)
            button.clicked(); compare(asked[1][1].replay, asked[0][1].replay, "the same game, word for word")
            answers[1]({ ok: true, data: { ok: true, state: "sent", message: "On its way." } })
            compare(room.claimState, "working"); compare(says.text, "On its way.")
            button.clicked(); answers[2]({ ok: true, data: { ok: true, state: "landed", message: "Yours, #3." } })
            verify(!button.visible, "it is yours: nothing more to ask"); compare(says.text, "Yours, #3.")
            room.claimWin(); compare(asked.length, 3)
            // an answer that comes when another game is on says nothing about that one
            win(true); button.clicked(); compare(asked.length, 4)
            darts.fresh(301, true); verify(!room.toClaim)
            win(true); answers[3]({ ok: true, data: { ok: true, state: "landed" } })
            compare(room.claimState, ""); verify(button.enabled)
            // the card holds it at every size
            var card = find(room, "darts.card")
            ;[[1200, 760], [700, 600], [420, 700]].forEach(function (z) {
                sized(reader, room, z[0], z[1])
                var b = boxIn(card, button), t = boxIn(card, says)
                verify(b.x >= 0 && t.r <= card.width + 0.5 && b.b <= card.height && t.b <= card.height + 0.5 && t.x >= b.r, z + ": " + JSON.stringify([b, t, card.width, card.height]))
            })
            lib.host = was
        }
        function test_bagira_offers_a_game_of_darts() {
            var room = openRoom(install())
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            var hint = find(room, "book.offer"), ask = function (turn) {
                for (var i = 0; i < 400 && (room.catLine >= 0 || room.kitty.mode !== "rest" || room.notice !== ""); i++) { room.notice = ""; room.step(0.1) }
                room.bookTurn = turn; room.bookT = 1e6; room.idleT = 0; room.dartsOffer = 0; room.step(0.02)
            }
            ask(1); compare(room.dartsOffer, 0)
            ask(2); verify(room.dartsOffer > 0, "the third time she has something to say")
            verify(room.dartsAsks.indexOf(room.catLines[0]) >= 0)
            room.keyLent(Qt.Key_N, "n"); compare(room.dartsOffer, 0); compare(room.panel, "")
            ask(2); verify(room.dartsOffer > 0)
            for (var i = 0; i < 500; i++) room.step(0.1)
            compare(room.dartsOffer, 0, "she does not ask twice")
            ask(2)
            room.keyLent(Qt.Key_Y, "y")
            verify(find(room, "darts").game.her && room.glide && room.glide.name === "darts", "and you walk to the line")
        }

        // Against Bagira: she has her turn after yours, and gives it back.
        function test_bagira_plays_darts_too() {
            var room = openRoom(install())
            tryCompare(room, "fade", 1, 5000)
            room.go("darts")
            var darts = find(room, "darts")
            tryVerify(function () { return darts.awake }, 9000)
            ownPace(room)
            mouseClick(find(room, "darts.her"))
            if (!darts.game.her) darts.fresh(301, true)
            var beat = function (until, most) { for (var i = 0; i < most && !until(); i++) darts.step(0.05); return until() }
            for (var i = 0; i < 3; i++) { darts.fly(0, 0.134, darts.hand, 0.3); verify(beat(function () { return darts.game.turn.length === i + 1 }, 40)) }
            compare(darts.game.left[0], 241)
            verify(beat(function () { return darts.game.who === 1 }, 80), "her turn")
            verify(!darts.canThrow)
            room.dartsThere = true
            darts.press(); compare(darts.held, -1, "you wait for her")
            verify(beat(function () { return darts.game.who === 1 && darts.game.turn.length === 3 || darts.game.bust }, 200), "she throws three")
            verify(darts.dart0.w > 5, "hers have their own colour")
            verify(beat(function () { return darts.game.who === 0 }, 100), "and it is your turn again")
            compare(darts.chalked[1].name, "BAGIRA")
        }

        // The hoop on the door is Bagira's: now and then she offers a game, and then you play by turns.
        function test_the_hoop_is_played_when_bagira_asks() {
            var reader = install(), room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            var hoop = find(room, "hoop"), card = find(room, "hoop.card")
            ownPace(room)
            room.setMode("roam")
            var beat = function (until, most) { for (var i = 0; i < most && !until(); i++) { room.idleT = 0; room.step(0.05) } return until() }
            var lies = hoop.ballAt
            room.notice = ""; room.bookTurn = 1; room.bookT = 0; room.hoopT = 1e6 - 1; room.hoopDue = 1e6
            verify(beat(function () { room.notice = ""; return room.dartsOffer > 0 }, 1500), "she asks")
            compare(room.offerOf, "hoop"); verify(room.hoopAsks.indexOf(room.catLines[0]) >= 0)
            // yes: you pick up the ball and carry it to a mark; from there you throw it to her; she takes it in her mouth, runs,
            // leaps, and puts it through the ring
            room.keyLent(Qt.Key_Y, "y"); compare(room.dartsOffer, 0)
            var seen = [], top = 0, near = 9, go = function () { room.idleT = 0; if (room.dunk && seen[seen.length - 1] !== room.dunk) seen.push(room.dunk)
                if (room.dunk === 1 && !room.glide && !room.goTo) room.keyLent(Qt.Key_1, "1")
                if (room.dunk === 5) { top = Math.max(top, room.kitty.y); var m = RoomLogic.catFace(room.kitty); near = Math.min(near, Math.hypot(hoop.ballAt.x, hoop.ballAt.y - 1.72, hoop.ballAt.z - 2.125)); verify(Math.hypot(m[0] - hoop.ballAt.x, m[1] - hoop.ballAt.y, m[2] - hoop.ballAt.z) < 0.25, "in her mouth") }
                room.step(0.03); room.showCat() }
            tryVerify(function () { for (var k = 0; k < 4; k++) go(); return hoop.awake }, 30000)
            compare(seen.join(" "), "1 2 3 4 5 6"); verify(top > 1.3, "that was a leap: " + top); verify(near < 0.12, "right over the ring: " + near)
            compare(hoop.game.points[1], 1, "the dunk is worth a point"); compare(hoop.game.who, 0)
            verify(hoop.canThrow && hoop.ballAt.z < 1 && hoop.ballAt.y > 1.2, "and the ball is in your hand")
            // yours: point, hold until the bar meets the mark, let go
            var hand = find(room, "hoop.hand"), ring = hoop.onScreen([0, 1.72, 2.125])
            verify(ring.y > hand.y && ring.y < card.y)
            var under = hoop.pointed(ring.x, ring.y); verify(Math.abs(under.x) < 1e-3 && Math.abs(under.y - 1.72) < 1e-3)
            hoop.aim = Qt.point(0, 1.72); hoop.sighted = true
            hoop.press(); hoop.held = 0.735; hoop.release()
            verify(hoop.ball !== null)
            verify(beat(function () { return hoop.game.who === 1 }, 100)); compare(hoop.game.points[0], 2); compare(find(room, "hoop.left.you").text, "2")
            tryVerify(function () { return reader.basecamp.calls.filter(function (c) { return c.method === "playSound" && c.args[0] === "dart" }).length > 0 }, 2000, "it bounces, and you hear it")
            // you may go, and come back to the same game; when it is over the ball is hers again
            room.panel = ""; beat(function () { return false }, 5)
            verify(Qt.vector4d(0, 0, 0, 0).plus(lies).minus(hoop.ballAt).length() < 1e-6)
            room.use("hoop"); verify(room.glide && room.glide.name === "hoop"); tryVerify(function () { room.step(0.05); return hoop.awake }, 9000)
            compare(hoop.game.points[0], 2)
            hoop.game = Object.assign({}, hoop.game, { who: 0, points: [6, 3], thrown: [4, 5] }); hoop.wait = 0; hoop.coming = null; hoop.ball = null; hoop.place()
            hoop.press(); hoop.held = 0.735; hoop.release()
            verify(beat(function () { return hoop.game.winner === 0 }, 100)); verify(!hoop.open)
            verify(JSON.parse(lib(room).dartsBest).hoop > 0, "she remembers how good you are")
            keyClick(Qt.Key_Escape); compare(room.panel, ""); room.notice = ""
            room.use("hoop"); verify(!hoop.open && (room.goTo || room.touchT < room.touchLen || room.dunk > 0), "and you may ask her for the next one")
        }
        // The cable boxes: the one between the shelves works, the one from the computer to the hatch is under construction.
        function test_the_cable_boxes_say_what_they_are() {
            var room = openRoom(install())
            tryCompare(room, "fade", 1, 5000); ownPace(room); room.setMode("roam")
            var looks = function (x, z, at) { room.me.x = x; room.me.z = z; room.me.yaw = Math.atan2(-(at[0] - x), -(at[2] - z)); room.me.pitch = Math.atan2(at[1] - RoomLogic.EYE, Math.hypot(at[0] - x, at[2] - z)); var on = RoomLogic.pick(room.me, 0, 0, 1, 0.6745, 3.2); return on ? on[0] : "" }
            compare(looks(-1.85, -0.2, [-2.55, 1.25, -0.2]), "mixnet"); compare(looks(-1.85, -0.2, [-2.62, 1.25, -0.6]), "shelves"); compare(looks(-1.85, 0.0, [-2.62, 1.25, 0.3]), "mine")
            compare(looks(-1.50, -0.85, [-1.50, 0.45, -1.62]), "weblink"); compare(looks(-1.50, -0.85, [-1.48, 0.95, -1.72]), "weblink")
            compare(looks(-1.00, -0.40, [-1.50, 0.36, -1.62]), "weblink"); compare(looks(-1.50, 0.60, [-1.50, 0.30, -1.62]), "weblink")          // (in under the desk: from its side, and from across the room)
            compare(looks(-1.18, -0.7, [-1.18, 0.48, -1.42]), "delivery"); compare(looks(-1.18, -0.7, [-1.18, 1.0, -1.74]), "pc"); compare(looks(-1.70, -0.9, [-1.75, 0.82, -1.66]), "requests")
            room.use("mixnet"); verify(/^This one works\./.test(room.notice), room.notice); compare(room.panel, "")
            room.use("weblink"); verify(/^Under construction\./.test(room.notice), room.notice); compare(room.panel, "")
            verify(RoomLogic.NAMES.weblink.indexOf("under construction") > 0)
        }
        // Her favourite book is Farewell to Westphalia. When it stands on the shelves it is the first that she recommends,
        // and she says that it is hers; you name it, and she says so too, whether it is here or not.
        function test_her_favourite_book_is_farewell_to_westphalia() {
            var reader = install(), room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            ownPace(room); room.setMode("roam")
            compare(HerBooks.FAVOURITE, "Farewell to Westphalia")
            var note = HerBooks.BOOKS.filter(function (b) { return b[0] === HerBooks.FAVOURITE })
            compare(note.length, 1); verify(/^My favourite\. /.test(note[0][2]), note[0][2])
            compare(HerBooks.BOOKS.filter(function (b) { return /favourite/i.test(b[2]) }).length, 1, "she has one favourite")
            verify(room.bookAsks.some(function (l) { return l.indexOf("My favourite book is Farewell to Westphalia.") === 0 }), "one of her questions says which is hers")
            var frank = { cid: "zDvTip", title: "Frankenstein; Or, The Modern Prometheus", author: "Mary Shelley", filename: "a.epub", size: 5, kind: "book" }
            var dear = { cid: "zDvFav", title: "Farewell to Westphalia", author: "Jarrad Hope and Peter Ludlow", filename: "f.pdf", size: 5, kind: "book" }
            var plain = { cid: "zDvAny", title: "The Quiet Net", author: "", filename: "b.epub", size: 5, kind: "book" }
            // on the shelves: the first she names, with her own line; then the others, and never twice in a row
            reader.shelf.shownOthers = [frank, plain, dear]; reader.shelf.shownMine = []
            for (var i = 0; i < 12; i++) {
                room.tipsTold = []
                var t = room.nextTip()
                compare(t.title, "Farewell to Westphalia"); compare(t.work.cid, "zDvFav"); compare(t.words, note[0][2])
                var next = room.nextTip(); verify(next.title !== "Farewell to Westphalia", "then another: " + next.title)
            }
            compare(room.tipLines(room.nextTip() || { title: "", words: "" }).length, 2)
            // not on the shelves: she does not send you after it
            reader.shelf.shownOthers = [frank, plain]
            for (i = 0; i < 12; i++) { room.tipsTold = []; verify(room.nextTip().title !== "Farewell to Westphalia") }
            // you name it: it is hers too, here or not
            reader.shelf.shownOthers = [frank, dear]
            room.tellBook("farewell to westphalia"); verify(room.bookHersYes.indexOf(room.bookSaid) >= 0, room.bookSaid); verify(!room.favouriteMissing)
            room.tellBook("Westphalia"); verify(room.bookHersYes.indexOf(room.bookSaid) >= 0, room.bookSaid)
            room.tellBook("Frankenstein"); verify(room.bookYes.indexOf(room.bookSaid) >= 0, "another book is not hers: " + room.bookSaid)
            reader.shelf.shownOthers = [frank]
            room.tellBook("Farewell to Westphalia"); verify(room.bookHersNo.indexOf(room.bookSaid) >= 0, room.bookSaid); verify(room.favouriteMissing)
            // and on her tour she says so before the painting
            var lines = JSON.stringify(room.tourStops)
            verify(lines.indexOf("The painting is Farewell to Westphalia, my favourite book:") >= 0)
        }

        // The ball in your hand, you turn to the room: three marks before you. You carry it to one, or press the mark's number
        // and walk there. How she dunks goes by the mark: with a run and one turn in the air, off the painter's chair, from the
        // top of the bookcases. Before any of them she warms up: she says so, and stretches.
        // The numbers on the signs, pressed as a reader presses them, in a room that is to be seen: there the window hears a
        // number before the room does, and it must not take you to a place of the menu while the ball is in your hand.
        function test_the_number_keys_choose_the_mark_while_you_hold_the_ball() {
            var room = openRoom(install())
            tryCompare(room, "fade", 1, 5000)
            ownPace(room); room.setMode("roam"); room.forceActiveFocus()
            function pressed(k) { room.visible = true; room.forceActiveFocus(); verify(room.heard, "the window hears the numbers"); keyClick(k); room.visible = false }
            var marks = ["spin", "shelf", "chair"], keys = [Qt.Key_1, Qt.Key_2, Qt.Key_3]
            for (var i = 0; i < 3; i++) {
                room.toDunk()
                tryVerify(function () { room.step(0.05); return !room.glide }, 6000)
                pressed(keys[i])
                compare(room.dunkHow, marks[i], "number " + (i + 1)); compare(room.dunk, 2); compare(room.mode, "roam", "and you stay in the room")
                room.endDunk(); room.glide = null
            }
            pressed(Qt.Key_2); compare(room.mode, "menu", "without the ball a number takes you to its place"); compare(room.at, "shelves")
        }
        // With her ball in your fist your arm holds still: one pose whatever the length of a frame (few pictures a second
        // while you stand, many while you walk), and the ball exactly where the fist is, also when the view has just turned.
        function test_the_arm_holds_still_with_her_ball() {
            var room = openRoom(install()), hoop = find(room, "hoop")
            tryCompare(room, "fade", 1, 5000)
            ownPace(room); room.setMode("roam"); room.forceActiveFocus()
            room.toDunk()
            tryVerify(function () { room.step(0.05); return !room.glide }, 6000)
            compare(room.dunk, 1, "the ball is in your hand")
            for (var i = 0; i < 12; i++) room.step(0.016)          // (the arm has come up)
            var pose = room.tossNow, inHand = function (why) { var at = room.hand().at
                fuzzyCompare(hoop.ballAt.x, at[0], 1e-5, why); fuzzyCompare(hoop.ballAt.y, at[1], 1e-5, why); fuzzyCompare(hoop.ballAt.z, at[2], 1e-5, why)          // (as near as the picture's numbers can say)
                }
            fuzzyCompare(pose, room.tossHeld / room.tossLen, 1e-9, "held at its place in the throw")
            ;[0.016, 0.05, 0.033, 0.008, 0.05, 0.016, 0.041].forEach(function (dt) {
                room.step(dt); compare(room.tossNow, pose, "the same pose after a frame of " + dt + " s"); inHand("and the ball in the fist") })
            room.me.yaw += 0.3; room.me.pitch -= 0.1; room.sync()          // the view turns between two steps, as the mouse turns it
            inHand("the ball goes with the fist at once")
            room.keyLent(Qt.Key_2, "2"); compare(room.dunk, 2, "on to a mark: she warms up, and you still hold it")
            for (i = 0; i < 6; i++) { room.step(i % 2 ? 0.05 : 0.016); if (room.dunk === 2) { compare(room.tossNow, pose, "the same pose while she takes her time"); inHand("the ball") } }
            room.endDunk(); room.glide = null
        }
        // A title that begins with a number, typed when she asks for your favourite book, in a room that is to be seen.
        function test_a_title_may_begin_with_a_number() {
            var room = openRoom(install()), title = "1984"
            tryCompare(room, "fade", 1, 5000)
            ownPace(room); room.setMode("roam"); room.visible = true; room.forceActiveFocus()
            tryVerify(function () { return !room.glide && room.heard }, 5000)
            room.tip = null; room.bookOffer = 45
            for (var i = 0; i < title.length; i++) keyClick(title[i])
            compare(room.panel, "favourite"); compare(findChild(room, "favourite.field").text, title)
        }

        function test_where_you_throw_from_decides_how_she_dunks_data() {
            return [{ tag: "spin", key: Qt.Key_1, text: "1", wait: "dunk0", warm: "dunk0", word: "hoopSpin", walk: false, turn: true, high: 1.3 },
                    { tag: "shelf", key: Qt.Key_2, text: "2", wait: "top3", warm: "top3", word: "hoopShelf", walk: false, turn: false, high: 2.25 },
                    { tag: "chair", key: Qt.Key_3, text: "3", wait: "dunkR", warm: "dunkR", word: "hoopChair", walk: true, turn: false, high: 1.9, dives: true }]
        }
        function test_where_you_throw_from_decides_how_she_dunks(d) {
            var reader = install(), room = openRoom(reader), hoop = find(room, "hoop")
            tryCompare(room, "fade", 1, 5000)
            ownPace(room); room.setMode("roam"); room.toDunk()
            room.step(0.05)
            compare(room.dunk, 1); compare(room.dunkHow, "")
            verify(/Three marks/.test(room.notice), room.notice)
            var foot = find(room, "keysHint").says
            verify(room.narrow ? foot.indexOf("1  turn     2  bookcases     3  chair") >= 0 : foot.indexOf("1  with a turn     2  from the bookcases     3  off the chair") >= 0, "the foot of the window names them: " + foot)
            var names = []
            for (var i = 0; i < room.dunkMarks.length; i++) { verify(find(room, "dunk.mark." + room.dunkMarks[i].how) !== null, room.dunkMarks[i].how); names.push(room.dunkMarks[i].cap + " " + room.dunkMarks[i].name) }
            compare(names.join(" / "), "1 With a turn / 2 From the bookcases / 3 Off the chair")
            compare(room.dunkMarks[Number(d.text) - 1].how, d.tag, "the number on its plate")
            // with the ball you turn to the room: all three stand before you, left to right as they are numbered
            verify(room.glide && room.glide.name === "dunkPick")
            tryVerify(function () { room.step(0.03); return !room.glide }, 6000)
            compare(room.dunk, 1)
            var xs = []
            for (i = 0; i < room.dunkMarks.length; i++) { var m = find(room, "dunk.mark." + room.dunkMarks[i].how); verify(m.before && m.head.x > 0 && m.head.x < room.width && m.head.y > 0 && m.head.y < room.height, room.dunkMarks[i].how + " is in view: " + m.head); xs.push(m.head.x) }
            verify(xs[0] < xs[1] && xs[1] < xs[2], "left to right: " + xs)
            // a mark's sign stands in the window where the mark is: turned to it, it is in the middle, and its foot lower than its head
            var at = RoomLogic.SPOTS[RoomLogic.DUNKS[d.tag].spot], sign = find(room, "dunk.mark." + d.tag)
            room.me.x = at.x; room.me.z = at.z + 1.5; room.me.yaw = 0; room.me.pitch = -0.2; room.step(0.001)
            verify(Math.abs(sign.foot.x - room.width / 2) < 2 && sign.foot.y > sign.head.y && sign.before, "before you: " + sign.foot + " " + sign.head)
            room.me.yaw = Math.PI; room.step(0.001); verify(!sign.before, "and not when it is behind you")
            // walking keeps the ball; nothing else can be taken up meanwhile
            room.throwWool(); compare(room.play, 0); room.use("pc"); compare(room.panel, "")
            if (d.walk) { room.me.x = at.x + 0.12; room.me.z = at.z - 0.15; room.step(0.05) }       // you walk onto it
            else room.keyLent(d.key, d.text)                                                         // or its number takes you there
            compare(room.dunkHow, d.tag); compare(room.dunk, 2); verify(room.glide && room.glide.name === RoomLogic.DUNKS[d.tag].spot)
            compare(room.notice, room.dunkSays[d.tag])
            verify(find(room, "dunk.mark." + d.tag) === null || !find(room, "dunk.mark." + d.tag).visible, "the signs are gone")
            var seen = [], top = 0, near = 9, turned = 0, from = null, waited = "", hung = 0, low = 9, bowed = 0, bowedAt = "", said = "", close = 9, flew = 0, over = 9, wide = 0, held = 0, ran = 0, laid = null
            tryVerify(function () {
                for (var k = 0; k < 4; k++) {
                    room.idleT = 0
                    if (seen[seen.length - 1] !== room.dunk) seen.push(room.dunk)
                    if (room.dunk === 2) {
                        if (room.kitty.bow > bowed) { bowed = room.kitty.bow; bowedAt = room.kitty.place }
                        if (Comebacks.SAID.hoopWarm.indexOf(room.catSaid) >= 0) said = room.catSaid       // (a trill as she lands on the chair is written too: not that)
                        if (room.dunkWarm === 1) verify(!room.glide, "she does not begin before you are on your mark")
                        if (!room.glide) verify(hoop.ballAt.y > 0.8, "you hold the ball where you see it: " + hoop.ballAt.y)
                    }
                    if (room.dunk === 3 && seen[seen.length - 1] !== 3) verify(room.catSaid === "" || room.dunkSaid > 5.5, "the ball waits for her to have said it")
                    if (room.dunk === 3) waited = room.kitty.place
                    if (room.dunk === 5) {
                        ran = Math.max(ran, room.kitty.speed); top = Math.max(top, room.kitty.y); close = Math.min(close, room.fov)
                        var mouth = RoomLogic.catFace(room.kitty), l = RoomLogic.catLeap(room.kitty)
                        verify(Math.hypot(mouth[0] - hoop.ballAt.x, mouth[1] - hoop.ballAt.y, mouth[2] - hoop.ballAt.z) < 0.25, "in her mouth")
                        if (l && l.u > 0 && l.u < 1) { flew += 0.03; if (from === null) from = room.kitty.a; turned = Math.max(turned, Math.abs(room.kitty.a - from)) }
                    }
                    if (room.dunk === 5) { near = Math.hypot(hoop.ballAt.x, hoop.ballAt.z - 2.125); over = hoop.ballAt.y - 1.72 }                       // (the last of it: as it leaves her mouth)
                    if (room.dunk === 6) {                                                       // her paws are on the rim, and the rest of her under it
                        var l6 = RoomLogic.catLeap(room.kitty)
                        if (d.dives && room.kitty.dunks) {                       // ... or she is on her way through it, the ball in her teeth and the net wide round her
                            var teeth = RoomLogic.catJaws(room.kitty); held++; wide = Math.max(wide, hoop.ballAt.w)
                            verify(Math.hypot(teeth[0] - hoop.ballAt.x, teeth[1] - hoop.ballAt.y, teeth[2] - hoop.ballAt.z) < 0.02, "still in her teeth")
                        } else if (d.dives) laid = hoop.ballAt.y
                        if (l6 && l6.hangs) { hung++; low = Math.min(low, room.kitty.y); verify(room.kitty.paws && room.kitty.paws[0][3] === 1, "she holds on with both forepaws") }
                    }
                    room.step(0.03); room.showCat()
                }
                return hoop.awake
            }, 60000)
            compare(seen.join(" "), "2 3 4 5 6 0")
            verify(bowed > 0.9, "she stretched first: " + bowed); compare(bowedAt, d.warm, "where there is room for it")
            verify(Comebacks.SAID.hoopWarm.indexOf(said) >= 0, "and said so: " + said)
            compare(waited, d.wait, "where she took the ball")
            verify(top > d.high, "that was a leap: " + top); verify(near < 0.105 && over > (d.dives ? -0.10 : 0.045) && over < 0.18, "the ball is over the ring, and inside its edge: " + near + " " + over)
            verify(d.turn ? turned > 6.0 : turned < (d.dives ? 1.4 : 0.5), "turned in the air: " + turned)
            verify(flew > 0.3 && flew < (d.dives ? 1.1 : 1.0), "a leap as long as a leap is, with nothing slowed: " + flew)
            if (d.dives) { compare(hung, 0, "she does not stop at the rim"); verify(held >= 8 && held <= 16, "through it and down: " + held); verify(wide > 2.2, "the net gives way: " + wide); verify(ran > 2, "she ran: " + ran); verify(laid !== null && laid < 0.12, "and the ball rolls on the floor: " + laid) }
            else { verify(hung >= 6 && hung <= 22, "and she hung from the rim for a moment: " + hung); verify(low < 1.42 && low > 1.15, "under it: " + low) }
            compare(room.kitty.paws, null, "and let go")
            verify(close < RoomLogic.EYE * 0 + 0.66, "and you looked closer: " + close)
            compare(room.dunk, 0); compare(room.panel, "hoop"); verify(hoop.open)
            compare(hoop.game.points[1], 1, "her first ball, worth a point"); compare(hoop.game.points[0], 0); compare(hoop.game.who, 0)
            verify(hoop.canThrow, "and the ball is in your hand")
            tryVerify(function () { hoop.step(0.2); return hoop.words !== "" }, 5000)
            verify(Comebacks.SAID[d.word].indexOf(hoop.words) >= 0, "her word on it: " + hoop.words)
        }
        function hoop0(room) { find(room, "hoop").fresh(); room.toGame("hoop") }
        // She lets go of it where she has it: it is not seen at its resting place in between.
        function test_the_ball_falls_from_where_she_lets_go_data() {
            return [{ tag: "dunked", at: [HoopRules.RING.x, HoopRules.RING.y + 0.06, HoopRules.RING.z] }, { tag: "slammed", at: [HoopRules.RING.x, HoopRules.RING.y + 0.06, HoopRules.RING.z], slam: true },
                    { tag: "dropped", at: [0.3, 0.2, 0.9] }]
        }
        function test_the_ball_falls_from_where_she_lets_go(way) {
            var hoop = find(openRoom(install()), "hoop"), seen = []
            hoop.carried = way.at
            var note = () => seen.push(hoop.ballAt)
            hoop.ballAtChanged.connect(note)
            if (way.tag === "dropped") hoop.dropped(way.at); else hoop.dunked(!!way.slam)
            hoop.ballAtChanged.disconnect(note)
            verify(!hoop.carried && hoop.loose)
            seen.concat([hoop.ballAt]).forEach((b) => verify(Math.hypot(b.x - way.at[0], b.y - way.at[1], b.z - way.at[2]) < 0.01, "seen at " + b))
        }
        // She is called away, or you turn to something else: the ball lies in its place again, and she is free.
        function test_a_dunk_can_be_broken_off() {
            var room = openRoom(install()), hoop = find(room, "hoop")
            tryCompare(room, "fade", 1, 5000)
            ownPace(room); room.setMode("roam"); room.toDunk()
            for (var i = 0; i < 4; i++) room.step(0.05)
            compare(room.dunk, 1); verify(hoop.ballAt.y > 0.8, "the ball is in your hand, where you see it")
            room.dunkAt("spin")
            for (i = 0; i < 20; i++) room.step(0.05)
            compare(room.dunk, 2); verify(room.kitty.tour)
            room.mus.x = -2.2; room.glanceAt(5); verify(!room.glance, "your eyes stay with her, whoever puts his nose out")
            room.throwWool(); compare(room.play, 0, "your hand is full"); room.feedCat(); compare(room.meal, 0)
            room.glide = null; room.panel = "requests"; room.step(0.05)
            compare(room.dunk, 0); verify(!room.kitty.tour && !hoop.carried && !hoop.open)
            verify(Math.abs(hoop.ballAt.y - 0.045) < 1e-6 && hoop.ballAt.z > 2)
            // ... or you turn to the still view, in the middle of the dunk or of the game
            room.panel = ""; room.setMode("roam"); room.toDunk(); room.chooseRoom(false)
            verify(room.still); compare(room.dunk, 0); verify(!hoop.carried)
            room.still = false; room.setMode("roam"); hoop0(room)
            tryVerify(function () { room.step(0.05); return room.panel === "hoop" }, 5000); room.chooseRoom(false)
            compare(room.panel, ""); verify(!hoop.shown)
        }
        function test_the_hoop_fits_every_window_data() { return test_the_darts_cards_fit_every_window_data() }
        function test_the_hoop_fits_every_window(size) {
            var reader = install(), room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            sized(reader, room, size.w, size.h)
            room.setMode("roam"); hoop0(room)
            var hoop = find(room, "hoop"), card = find(room, "hoop.card"), words = find(room, "hoop.words")
            tryVerify(function () { return hoop.awake }, 9000)
            tryCompare(card, "opacity", 1, 3000)
            verify(card.x >= 0 && card.x + card.width <= room.width && card.y + card.height <= room.height - 28)
            var top = hoop.onScreen([0, 1.985, 2.262]), net = hoop.onScreen([0, 1.55, 2.125]); hoop.game = Object.assign({}, hoop.game, { who: 0 })
            verify(top.y > 40 && net.y < card.y, "hoop and net are clear of the card: " + net.y + " " + card.y)
            var ball = hoop.onScreen(hoop.hand); verify(ball.y > net.y - 20 && ball.y < card.y, "and the ball in your hand: " + ball.y)
            var high = card.height
            for (var kind in Comebacks.SAID) if (kind.indexOf("hoop") === 0) Comebacks.SAID[kind].forEach(function (l) { hoop.words = l; verify(words.visible && !words.truncated, l) })
            compare(card.height, high)
        }

        // And she has something to say about it: aloud, and written on the card under the board.
        function test_bagira_answers_your_darts() {
            var reader = install(), room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            room.go("darts")
            var darts = find(room, "darts"), words = find(room, "darts.words")
            tryVerify(function () { return darts.awake }, 9000)
            ownPace(room)
            var spoken = function () { return saidAloud(reader.basecamp.calls) }
            var beat = function (until, secs) { for (var t = 0; t < secs && !until(); t += 0.05) darts.step(0.05); return until() }
            var says = function (kind) { return beat(function () { return Comebacks.SAID[kind].indexOf(darts.words) >= 0 }, 3) }
            var hushed = function () { return beat(function () { return darts.words === "" && !darts.next }, 12) }
            darts.chance = function () { return 0 }          // (she lets nothing pass)
            darts.fresh(301, false)
            darts.fly(0.4, 0, darts.hand, 0.1)
            beat(function () { return false }, 2)
            compare(darts.words, "", "on your own nobody comments")
            darts.fresh(301, true)
            verify(says("start"), "as you begin"); compare(words.text, darts.words)
            tryVerify(function () { return spoken().indexOf(darts.words) >= 0 }, 3000, "said aloud: " + darts.words)
            verify(hushed(), "and then she is silent")
            darts.fly(0.4, 0, darts.hand, 0.1)
            verify(says("youMiss"), "a dart in the wall")
            hushed()
            darts.idle = 0
            beat(function () { return false }, 13); compare(darts.words, "")
            verify(says("slow"), "she waits, but not without a word"); hushed()
            beat(function () { return false }, 20); compare(darts.words, "", "of which there is one in a game")
            darts.game = Object.assign({}, darts.game, { left: [20, 301], begun: 20, turn: [] })
            darts.fly(0, 0.103, darts.hand, 0.1)
            verify(says("youBust"))
            // away from the board she says no more
            darts.hush(); compare(darts.words, "")
            tryVerify(function () { return spoken()[spoken().length - 1] === "" }, 5000, "cut short")
            darts.game = Object.assign({}, darts.game, { who: 0, over: false, bust: false, left: [20, 301], begun: 20, turn: [] })
            darts.wait = 0
            darts.fly(0, 0.134, darts.hand, 0.1)
            verify(says("youWon"))
            room.panel = ""
            compare(darts.words, "")
            verify(darts.next === null)
        }

        // A finished game of 501 asks for your name, and puts it on the board that every reader sees.
        function test_a_name_is_asked_for_after_a_game_of_501() {
            var room = openRoom(install()), lib = room.lib
            tryCompare(room, "fade", 1, 5000)
            room.go("darts")
            var darts = find(room, "darts"), board = find(room, "darts.leaders")
            tryVerify(function () { return darts.awake }, 9000)
            darts.fresh(501, false)
            verify(!board.shown)
            var g = darts.game
            goodGame.split(" ").slice(0, -1).forEach(function (d) {
                var h = d === "0" ? { n: 0, m: 0, value: 0, name: "Miss" } : { n: Number(d.slice(1)), m: 3, value: 3 * Number(d.slice(1)), name: d }
                g = Object.assign({}, g, { left: [g.left[0] - h.value, 501], count: [g.count[0] + 1, 0], all: [g.all[0].concat([h.name === "Miss" ? "0" : h.name]), []] })
            })
            darts.game = Object.assign(g, { begun: g.left[0] })
            compare(darts.game.left[0], 24)
            compare(find(room, "darts.says").text, "D12 finishes it.")
            var a = 2 * Math.PI * 18 / 20       // (the 12)
            darts.fly(0.166 * Math.sin(a), 0.166 * Math.cos(a), darts.hand, 0.1)
            tryVerify(function () { return board.shown && board.opacity === 1 }, 4000, "the board opens")
            var name = find(room, "darts.name")
            verify(name.activeFocus, "and waits for your name")
            keyClick(Qt.Key_Return)
            verify(room.scoreNote !== "" && lib.scores.list.length === 0, "none is not one")
            "Ana B".split("").forEach(function (c) { keyClick(c) })
            compare(name.text, "Ana B")
            keyClick(Qt.Key_Return)
            compare(lib.scores.list.length, 1, room.scoreNote)
            compare(lib.scores.list[0].name + " " + lib.scores.list[0].n, "Ana B 10")
            verify(!room.scoreToPut, "it is asked once")
            tryVerify(function () { return find(room, "darts.line.0") !== null }, 3000)
            compare(darts.chalked[1].lines[0], " 10 Ana B", "and it is chalked on the slate")
            compare(JSON.parse(lib.dartsBest)["501"], 10)
            keyClick(Qt.Key_Escape)
            verify(!darts.boardOpen); compare(room.panel, "darts", "Esc puts the board away first")
            keyClick(Qt.Key_Escape)
            tryCompare(room, "panel", "", 3000)
        }

        // The card under the board and the leaderboard over it, in every window: inside it, and clear of each other.
        function test_the_darts_cards_fit_every_window_data() {
            return [{ tag: "large", w: 1440, h: 860 }, { tag: "usual", w: 1200, h: 760 }, { tag: "small", w: 800, h: 600 }, { tag: "low", w: 1000, h: 480 }, { tag: "narrow", w: 640, h: 700 }]
        }
        function test_the_darts_cards_fit_every_window(size) {
            var reader = install(), room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            sized(reader, room, size.w, size.h)
            room.go("darts")
            var darts = find(room, "darts"), card = find(room, "darts.card"), board = find(room, "darts.leaders")
            tryVerify(function () { return darts.awake }, 9000)
            darts.fresh(501, true)
            for (var k = 0; k < 14; k++) lib(room).scores.list = lib(room).scores.list.concat([{ id: "x" + k, name: "A long name number " + k, darts: "", said: "", n: 20 + k, at: 5, mine: k === 3, secret: "", sentAt: Date.now() }])
            tryCompare(card, "opacity", 1, 3000)
            verify(card.x >= 0 && card.x + card.width <= room.width && card.y > 48 && card.y + card.height <= room.height - 28, "the card is in the window")
            var top = darts.onScreen(0, 0.2255), foot = darts.onScreen(0, -0.2255)
            verify(top.y > 40 && foot.y <= card.y + 1, "the whole board shows: " + top.y + " to " + foot.y + ", the card from " + card.y)
            var pick = ["darts.301", "darts.501", "darts.her", "darts.board", "darts.new"].map(function (n) { var i = find(room, n), at = i.mapToItem(card, 0, 0); return [at.x, at.x + i.width, at.y, at.y + i.height] })
            for (var i = 0; i < pick.length; i++) { verify(pick[i][0] >= 0 && pick[i][1] <= card.width); if (i) verify(pick[i][0] >= pick[i - 1][1], "one beside the other") }
            var third = find(room, "darts.dart.2"), end = third.mapToItem(card, 0, 0)
            verify(pick[0][2] >= end.y + third.height || end.x + third.width <= pick[0][0], "the darts and the buttons do not lie on each other")
            var words = find(room, "darts.words"), high = card.height
            for (var kind in Comebacks.SAID) Comebacks.SAID[kind].forEach(function (l) { darts.words = l; verify(words.visible && !words.truncated, l) })
            compare(card.height, high, "the card stays as it is while she talks")
            darts.words = ""
            darts.boardOpen = true
            tryCompare(board, "opacity", 1, 3000)
            verify(board.x >= 0 && board.x + board.width <= room.width && board.y + board.height <= card.y, "the leaderboard ends above the card: " + (board.y + board.height) + " " + card.y)
        }
        function lib(room) { return room.lib }

        // Before, a take-down that did not get out was forgotten, and the note
        // stayed on everybody else's board for two months.
        function test_take_down_waits_until_it_gets_out() {
            var ana = install(), gallery = ana.shelf.library.gallery
            forget()
            var ben = install(), wall = ben.shelf.library.gallery
            compare(gallery.keep("0.3100001111"), "")
            wait(100)
            compare(wall.list.length, 0)        // kept is not shared
            compare(gallery.share(gallery.list[0].id), "")
            tryVerify(function () { return wall.list.length === 1 && gallery.list[0].sent }, 3000)
            ana.basecamp.sendFails = true
            gallery.remove(gallery.list[0].id)
            compare(gallery.list.length, 0)
            compare(gallery.takenDown.length, 1)
            compare(JSON.parse(gallery.store.takedowns).art.length, 1)      // also after a restart
            compare(wall.list.length, 1)
            ana.basecamp.sendFails = false
            tryVerify(function () { return wall.list.length === 0 }, 3000)
            tryVerify(function () { return gallery.takenDown.length === 0 }, 3000)
        }

        // Asked again at every move of the mouse, an older core had no time for
        // anything else.
        function test_a_core_that_cannot_hold_the_pointer_is_asked_once() {
            var reader = install({ oldCore: true }), lib = reader.shelf.library
            verify(lib.pointerHeld)
            var answers = 0
            lib.holdPointerAt(10, 10, function (ok) { verify(!ok); answers++ })
            tryVerify(function () { return answers === 1 }, 3000)
            compare(lib.pointerHeld, false)
            compare(reader.basecamp.pointerAsks, 1)
        }

        // The bookcases' cards do this where there are bookcases.
        function test_no_book_is_fetched_for_its_cover_in_the_room() {
            var ana = install({ sandboxImagesEnabled: true })
            var before = ana.shelf.library.works.length
            tryVerify(function () { return ana.shelf.library.storageState === "running" && ana.shelf.library.deliveryState === "running" }, 5000)
            ana.shelf.library.share("Farewell to Westphalia", "Jarrad Hope and Peter Ludlow", pdf)
            tryVerify(function () { return !ana.shelf.library.sharing && ana.shelf.library.works.length === before + 1 }, 20000)
            var cid = ana.shelf.library.works[0].cid
            forget()
            var ben = install({ sandboxImagesEnabled: true }), lib = ben.shelf.library
            var room = openRoom(ben)
            verify(room.privacy)
            tryVerify(function () { return ben.shelf.shownOthers.some(function (w) { return w.cid === cid }) }, 10000)
            wait(1000)
            function fetched() { return ben.basecamp.calls.filter(function (c) { return c.method === "downloadToUrl" && c.args[0] === cid }).length }
            compare(fetched(), 0)
            room.privacy = false
            compare(lib.privacy, false, "one switch for the room and the bookcases")
            wait(1000)
            compare(fetched(), 0, "no book is fetched for its cover, whatever the switch says")
            lib.setPrivacy(true)
            verify(room.privacy)
        }

        // A book you sent for comes down the hatch: a card says which one and offers the way there.
        function test_a_book_that_arrives_offers_the_way_to_the_hatch() {
            var ana = install()
            tryVerify(function () { return ana.shelf.library.storageState === "running" && ana.shelf.library.deliveryState === "running" }, 5000)
            ana.shelf.library.share("Farewell to Westphalia", "Jarrad Hope and Peter Ludlow", pdf)
            tryVerify(function () { return !ana.shelf.library.sharing && ana.shelf.library.works.length > 0 }, 20000)
            var cid = ana.shelf.library.works[0].cid
            forget()
            var ben = install(), room = openRoom(ben)
            tryVerify(function () { return ben.shelf.shownOthers.some(function (w) { return w.cid === cid }) }, 10000)
            var card = findChild(room, "arrival"), title = findChild(room, "arrival.title")
            verify(card && title && !card.visible)
            var chimes = ben.basecamp.calls.filter(function (c) { return c.method === "playSound" && c.args[0] === "hatch" }).length
            room.order(ben.shelf.shownOthers.find(function (w) { return w.cid === cid }), false, "read")
            tryVerify(function () { return card.shown && card.opacity > 0.9 }, 20000, "it says so when the book is there")
            compare(title.text, "Farewell to Westphalia")
            compare(ben.basecamp.calls.filter(function (c) { return c.method === "playSound" && c.args[0] === "hatch" }).length, chimes + 1, "and the hatch is heard")
            compare(room.waiting, 1)
            var go = findChild(room, "arrival.go"), at = go.mapToItem(bench, go.width / 2, go.height / 2)
            mouseClick(bench, at.x, at.y)
            tryCompare(room, "panel", "delivery", 8000)
            verify(!card.shown, "at the hatch there is nothing left to offer")
            compare(room.waiting, 1, "the book lies there until you take it")
        }

        // Sent for: it waits in the hatch, offered to nobody, until you have looked inside and chosen.
        function arrived(privately, title) {
            var ana = install()
            tryVerify(function () { return ana.shelf.library.storageState === "running" && ana.shelf.library.deliveryState === "running" }, 5000)
            ana.shelf.library.share(title, "Jarrad Hope and Peter Ludlow", pdf)
            tryVerify(function () { return !ana.shelf.library.sharing && ana.shelf.library.works.length > 0 }, 20000)
            var cid = ana.shelf.library.works[0].cid
            forget()
            var ben = install(), room = openRoom(ben), lib = ben.shelf.library
            tryVerify(function () { return lib.storageState === "running" && ben.shelf.shownOthers.some(function (w) { return w.cid === cid }) }, 10000)
            lib.privateWarmUpMs = 0
            room.order(ben.shelf.shownOthers.find(function (w) { return w.cid === cid }), privately, "read")
            tryVerify(function () { return room.waiting === 1 }, 30000, "it has come")
            room.go("hatch")
            tryCompare(room, "panel", "delivery", 8000)
            tryVerify(function () { var b = find(room, "take.0"); return b && b.visible && b.enabled }, 3000)
            compare(find(room, "take.0").label, "Look inside")
            wait(500)
            press(find(room, "take.0"), "Look inside")
            compare(room.panel, "preview")
            wait(500)
            return { ben: ben, room: room, lib: lib, cid: cid }
        }
        function offers(ben, cid) {              // what Storage was last told about it
            var said = ben.basecamp.calls.filter(function (c) { return c.method === "setAdvertise" && c.args[0] === cid })
            return said.length ? said[said.length - 1].args[1] : undefined
        }
        function test_what_arrives_is_looked_at_first_data() { return [{ tag: "directly", quiet: false }, { tag: "through the mixnet", quiet: true }] }
        function test_what_arrives_is_looked_at_first(way) {
            var a = arrived(way.quiet, "A Book To Keep"), room = a.room, lib = a.lib
            verify(lib.isKept({ cid: a.cid }) && lib.isWaiting(a.cid) && !lib.isOffered(a.cid), "here, and offered to nobody")
            verify(offers(a.ben, a.cid) !== true, "Storage does not offer it either")
            verify(lib.wantedReadvertiseCids().indexOf(a.cid) < 0 && !lib.announcePriority().keptCids[a.cid], "nor does the list")
            compare(find(room, "preview.title").text, "A Book To Keep")
            tryVerify(function () { return !room.previewReading }, 20000)
            verify(find(room, "preview.text").text.length > 0)
            verify(!find(room, "preview.read").visible, "first the choice")
            compare(find(room, "preview.keep").label, way.quiet ? "Keep it" : "Put it on Your Shelf")
            press(find(room, "preview.keep"), "the choice")
            verify(!lib.isWaiting(a.cid) && lib.isKept({ cid: a.cid }))
            compare(lib.isOffered(a.cid), !way.quiet)
            if (!way.quiet) compare(offers(a.ben, a.cid), true, "now it is offered")
            else verify(offers(a.ben, a.cid) !== true)
            compare(room.waiting, 0)
            verify(find(room, "preview.read").visible && !find(room, "preview.discard").visible)
            wait(200)
            press(find(room, "preview.read"), "Read it")
            tryVerify(function () { return a.ben.shelf.reading && a.ben.shelf.reading.cid === a.cid }, 10000)
        }
        function test_a_discarded_book_leaves_nothing_behind() {
            var a = arrived(false, "A Book To Let Go"), room = a.room, lib = a.lib
            var path = lib.destKnownPath(room.previewed.work)
            verify(TestFileBytes.fileSize(path) > 0, path)
            press(find(room, "preview.discard"), "Discard it")
            compare(room.panel, "delivery")
            tryVerify(function () { return TestFileBytes.fileSize(path) <= 0 }, 5000, "the file is deleted")
            verify(!lib.isKept({ cid: a.cid }) && !lib.isWaiting(a.cid) && !lib.downloadedSet()[a.cid])
            compare(offers(a.ben, a.cid), false)
            verify(a.ben.basecamp.calls.some(function (c) { return c.method === "remove" && c.args[0] === a.cid }), "and Storage lets it go")
            compare(room.waiting, 0)
            verify(!find(room, "delivery.0"), "its line is gone")
            verify(a.ben.shelf.shownOthers.some(function (w) { return w.cid === a.cid }), "it still stands on the Parallel Shelf")
        }
        function test_the_look_inside_fits_every_window() {
            var a = arrived(false, "A Book With A Name So Long That It Takes Three Lines Of The Card When It Is Set Out There"), room = a.room
            room.previewText = Array(30).join("A line of the book that says a little more than the one before it. ").slice(0, 900)
            for (var size of [[1280, 760], [1000, 560], [900, 480]]) {
                sized(a.ben, room, size[0], size[1]); wait(300)
                var card = find(room, "preview.close").parent, top = card.mapToItem(room, 0, 0).y
                verify(top >= 44 && top + card.height <= size[1] - 32, size + ": from " + top + " to " + (top + card.height))
                verify(find(room, "preview.view").height >= 40, size + ": some of the text is seen, " + find(room, "preview.view").height)
            }
        }
        function test_a_file_on_the_computer_shows_how_it_begins() {
            var reader = install(), room = openRoom(reader), path = TestFileBytes.stageDest("Night Train.txt"), got = null
            tryCompare(room, "fade", 1, 5000)
            var line = "The night train was late again, and the woman with the green suitcase had counted the lamps along the platform three times before anybody told her why it had stopped at the bridge."
            TestFileBytes.writePiece(path, 0, "NIGHT TRAIN\n\nContents\n\n" + line + "\n\nThen it came.")
            room.pcFile = { path: path, size: 200, title: "Night Train", author: "Nobody", source: "Project Gutenberg" }
            tryCompare(room, "pcBegins", line + "\n\nThen it came.", 5000)
            room.pcFile = null
            compare(room.pcBegins, "")
        }
        function test_what_waits_is_still_there_after_a_restart() {
            var a = arrived(false, "A Book That Waits"), room = a.room
            room.emptyHatch()
            compare(room.waiting, 0)
            room.bringWaiting()
            compare(room.waiting, 1, "it lies in the hatch again")
            room.bringWaiting()
            compare(room.waiting, 1, "once")
        }

        // Two entries of one book, the first out of reach: what an install that knows them sees. New contents each time.
        property int pair: 0
        function twoCopies(near) {
            pair++
            var ana = install()
            tryVerify(function () { return ana.shelf.library.storageState === "running" && ana.shelf.library.deliveryState === "running" }, 5000)
            forget()
            var ben = install({ hangDownloadToUrl: true }), lib = ben.shelf.library
            lib.fetchPollIntervalMs = 60; lib.fetchStallMs = 250
            tryVerify(function () { return lib.storageState === "running" && lib.deliveryState === "running" }, 5000)
            var works = ["The copy nobody online has. " + pair, "The copy that can be read.  " + pair].map(function (text, i) {
                return { kind: "book", id: "room-copy-" + pair + "-" + i, cid: network.put(text), title: "Two Copies", author: "Remote", filename: i + ".txt", size: text.length, at: 1000 + i }
            })
            lib.works = works.concat(lib.works)
            if (near) {                                // fetched before
                ben.basecamp.hangDownloadToUrl = false
                lib.fetch(works[1])
                tryVerify(function () { return lib.isFileHere(works[1]) }, 5000)
                wait(300)
                ben.basecamp.hangDownloadToUrl = true
            }
            return { ben: ben, one: works[0], two: works[1] }
        }
        // A book the room sent for and could not get: the card that tells of arrivals offers its other copy instead.
        function test_a_book_out_of_reach_offers_its_other_copy_data() {
            return [{ tag: "elsewhere", near: false, answer: "Try that copy" }, { tag: "here", near: true, answer: "Open that copy" }]
        }
        function test_a_book_out_of_reach_offers_its_other_copy(d) {
            var t = twoCopies(d.near), room = openRoom(t.ben), card = findChild(room, "arrival"), go = findChild(room, "arrival.go")
            tryCompare(room, "fade", 1, 5000)
            room.order(t.one, false, "read")
            verify(!card.shown, "nothing is offered while it is on its way")
            tryVerify(function () { return card.shown }, 6000)
            verify(room.notice.indexOf("could not be fetched") > 0, room.notice)
            compare(findChild(room, "arrival.kicker").text, "There is another copy")
            compare(findChild(room, "arrival.title").text, "Two Copies")
            compare(go.label, d.answer)
            compare(t.ben.shelf.otherCopy, null, "the reader is left as it was")
            verify(!room.fetchAsk && !t.ben.shelf.reading, "it does not switch by itself")
            keyClick(Qt.Key_5)
            compare(room.arrivals.length, 1, "5 is a place's key, no answer to this"); room.closeCard(); room.go("door")
            t.ben.basecamp.hangDownloadToUrl = false
            keyClick(Qt.Key_Y)
            compare(room.arrivals.length, 0)
            if (d.near) { tryVerify(function () { return t.ben.shelf.reading && t.ben.shelf.reading.cid === t.two.cid }, 8000, "it opens"); return }
            tryVerify(function () { return room.fetchAsk }, 3000, "how to fetch it is asked, as for any book")
            compare(room.fetchAsk.work.cid, t.two.cid)
            room.fetchThe(false)
            tryVerify(function () { return card.shown && !card.offer }, 8000, "and it comes down the hatch")
            compare(findChild(room, "arrival.kicker").text, "A book has arrived")
        }
        function test_two_copies_out_of_reach_offer_nothing_more() {
            var t = twoCopies(false), room = openRoom(t.ben), card = findChild(room, "arrival")
            tryCompare(room, "fade", 1, 5000)
            room.order(t.one, false, "read")
            tryVerify(function () { return card.shown }, 6000)
            room.answerArrival(true)
            tryVerify(function () { return room.fetchAsk }, 3000)
            room.notice = ""
            room.fetchThe(false)
            tryVerify(function () { return room.notice.indexOf("could not be fetched") > 0 }, 6000)
            compare(room.arrivals.length, 0, "both have failed")
            // asked for afresh, they count again; and Later takes the offer away, not a book that has come
            room.read(t.one)
            tryVerify(function () { return room.fetchAsk }, 3000)
            room.arrive("zDvUtopia", "Utopia")
            room.fetchThe(false)
            tryVerify(function () { return card.offer }, 6000)
            room.answerArrival(false)
            compare(room.arrivals.length, 1); compare(findChild(room, "arrival.title").text, "Utopia")
        }

        function test_the_arrival_card_answers_to_keys_and_waits_its_turn() {
            var reader = install(), room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            var card = findChild(room, "arrival"), kicker = findChild(room, "arrival.kicker")
            function come(title) { room.arrive("zDv" + title, title); return card.shown }
            verify(come("Utopia"))
            keyClick(Qt.Key_N)
            verify(!card.shown, "N: later")
            compare(room.panel, "")
            // several at once are one card
            come("Utopia"); come("Leviathan")
            compare(kicker.text, "2 books have arrived")
            compare(findChild(room, "arrival.title").text, "Leviathan")
            keyClick(Qt.Key_Y)
            tryCompare(room, "panel", "delivery", 8000)
            verify(!card.shown)
            verify(!come("Walden"), "not at the open hatch: there you see it")
            compare(room.arrivals.length, 0)
            // over an open card the line at the foot of the window says it, and no card comes
            room.panel = "shelves"
            verify(!come("Walden"), "no card over an open one")
            verify(findChild(room, "footLine").book, "the line at the foot has it")
            keyClick(Qt.Key_N)
            compare(room.arrivals.length, 0, "N answers the line as it answers the card")
            compare(room.panel, "shelves")
            room.panel = ""
            // while the app has something open over the room it waits
            reader.shelf.dashboardOpen = true
            verify(!come("Emma"), "not over what you are at")
            reader.shelf.dashboardOpen = false
            tryVerify(function () { return card.shown }, 3000, "afterwards it is there")
            room.arrivals = []
            // on Bagira's tour one line says it, and the card comes when she is done
            room.setMode("roam"); room.touring = true
            verify(!come("Middlemarch"), "not across her tour")
            verify(room.notice.indexOf("Middlemarch") >= 0, room.notice)
            room.touring = false
            verify(card.shown)
            // a book you have taken is no news any more
            room.arrivals = [{ key: "zDvA", title: "A", work: { title: "A" } }]
            verify(card.shown)
            // on foot you walk there
            keyClick(Qt.Key_Y)
            verify(!card.shown)
            verify(room.goTo || room.glide || room.panel === "delivery", "on the way")
            compare(room.mode, "roam", "on foot")
            tryCompare(room, "panel", "delivery", 15000)
        }

        // What of a part is in sight, in the room's own measure: its box, cut down to every part round it that clips.
        function inSight(room, item) {
            var a = item.mapToItem(room, 0, 0), z = item.mapToItem(room, item.width, item.height)
            var q = { x: Math.min(a.x, z.x), y: Math.min(a.y, z.y), r: Math.max(a.x, z.x), b: Math.max(a.y, z.y) }
            for (var up = item.parent; up && up !== room; up = up.parent) {
                if (!up.clip) continue
                a = up.mapToItem(room, 0, 0); z = up.mapToItem(room, up.width, up.height)
                q.x = Math.max(q.x, Math.min(a.x, z.x)); q.y = Math.max(q.y, Math.min(a.y, z.y)); q.r = Math.min(q.r, Math.max(a.x, z.x)); q.b = Math.min(q.b, Math.max(a.y, z.y))
            }
            return q.r - q.x > 0.5 && q.b - q.y > 0.5 ? q : null
        }
        // Everything on a card that shows and can be pressed or read: its buttons, its Close, its words.
        function shownParts(item, list) {
            list = list || []
            if (!item.visible || item.opacity < 0.05) return list
            if (typeof item.label === "string" && typeof item.outlined === "boolean") { list.push({ item: item, says: item.label }); return list }
            if (typeof item.text === "string" && item.text !== "" && typeof item.contentWidth === "number") list.push({ item: item, says: item.text })
            for (var i = 0; i < item.children.length; i++) shownParts(item.children[i], list)
            return list
        }
        // A press where a part stands in the window, as a hand makes it.
        function pressAt(item, fx, fy) {
            var at = item.mapToItem(bench, item.width * (fx === undefined ? 0.5 : fx), item.height * (fy === undefined ? 0.5 : fy))
            mouseClick(bench, at.x, at.y)
        }

        // With a card open, what comes by itself stands on one line at the foot of the window, where the status line
        // is: a notice first, then the book with its two answers. No card comes over the open one. The line lies inside
        // the window and under everything on the open card that can be pressed or read, whatever is open; its words
        // lie apart; the status line makes way for it and comes back.
        function test_with_a_card_open_one_line_at_the_foot_says_it_data() {
            return [{ tag: "1440x860", w: 1440, h: 860 }, { tag: "1100x720", w: 1100, h: 720 }, { tag: "900x560", w: 900, h: 560 }]
        }
        function test_with_a_card_open_one_line_at_the_foot_says_it(size) {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            room.width = size.w; room.height = size.h
            room.setMode("roam"); room.forceActiveFocus()
            var line = find(room, "footLine"), card = find(room, "arrival"), notice = find(room, "notice"), status = find(room, "statusLine"), keys = find(room, "keysHint")
            verify(line && card && notice && status && keys)
            var said = find(room, "footLine.notice"), parts = ["footLine.kicker", "footLine.title", "footLine.go", "footLine.later"].map(function (n) { return find(room, n) })
            verify(said && parts.indexOf(null) < 0)
            var cards = { shelves: "shelves", mine: "mine", yours: "yours", desk: "desk.card", requests: "notes", favourite: "favourite", collection: "collection", node: "node", pc: "pc" }
            for (var name in cards) {
                var what = name + " at " + size.tag, open = find(room, cards[name])
                verify(open, what)
                room.notice = ""; room.arrivals = []
                room.panel = name
                tryVerify(function () { return open.visible && open.opacity === 1 }, 4000, what + " is open")
                wait(420)
                room.arrive("zDvLong", "A history of the locked room and of those who sat in it")
                tryVerify(function () { return line.book && line.opacity === 1 }, 2000, "the line says a book has come, " + what)
                verify(!card.shown && !card.visible, "no arrival card over " + what)
                var l = inSight(room, line)
                verify(l && l.x >= -0.5 && l.y >= 0 && l.r <= room.width + 0.5 && l.b <= room.height + 0.5, "the line lies inside the window, " + what + ": " + JSON.stringify(l))
                var on = shownParts(open)
                verify(on.length > 3, "the card has its words and buttons, " + what + ": " + on.length)
                for (var i = 0; i < on.length; i++) {
                    var q = inSight(room, on[i].item)
                    if (q) verify(q.b <= l.y + 0.5, "'" + on[i].says + "' on " + what + " ends above the line: " + q.b + " of " + l.y)
                }
                var w = parts.map(function (it) { return inSight(room, it) })
                verify(w.indexOf(null) < 0, "all four parts of the line show, " + what)
                for (i = 0; i < 4; i++) verify(w[i].x >= l.x + 20 && w[i].r <= l.r - 20 && w[i].y >= l.y && w[i].b <= l.b, "inside the line, " + what + ": part " + i)
                for (i = 0; i < 3; i++) verify(w[i].r + 8 <= w[i + 1].x, "the words of the line lie apart, " + what + ": " + w[i].r + " " + w[i + 1].x)
                verify(parts[1].width > 60, "the title has room: " + parts[1].width)
                verify(!status.visible && !keys.visible, "the status line makes way, " + what)
                // a notice goes first, and comes whole
                room.say("\u201cThe Life and Opinions of Tristram Shandy, Gentleman\u201d has arrived. It waits for you in the hatch under the desk.", true)
                verify(line.news && !line.book, "a notice goes first, " + what)
                tryVerify(function () { return said.opacity === 1 && parts[0].parent.opacity === 0 }, 2000, what)
                verify(!notice.visible && !card.visible, "no card for it over " + what)
                verify(!said.truncated && said.fontInfo.pixelSize >= 11, "the notice comes whole and can be read, " + what + ": " + said.fontInfo.pixelSize)
                var n = inSight(room, said)
                verify(n && n.x >= l.x && n.r <= l.r && n.y >= l.y && n.b <= l.b, "inside the line, " + what)
                room.notice = ""
                verify(line.book, "then the book again")
            }
            // gone with what it said, and the status line is back
            room.arrivals = []
            tryVerify(function () { return !line.visible && status.visible && keys.visible }, 3000, "the status line is back")
            room.panel = ""
        }

        // The line's two answers, by a press and by their keys; a press on the line is no press on the room behind it
        // (which shuts an open card at a press), and a book that still waits behind a notice is not answered unseen.
        function test_the_line_at_the_foot_answers_to_a_press_and_to_its_keys() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            room.width = 900; room.height = 560
            room.setMode("roam"); room.forceActiveFocus()
            var line = find(room, "footLine"), go = find(room, "footLine.go"), later = find(room, "footLine.later")
            var at = room.at, privacy = room.privacy
            room.panel = "shelves"
            tryVerify(function () { return find(room, "shelves").opacity === 1 }, 4000)
            room.arrive("zDvUtopia", "Utopia")
            tryVerify(function () { return line.book && line.opacity === 1 }, 2000)
            pressAt(line)                                           // (its middle: no word there)
            compare(room.panel, "shelves", "a press on the line is not a press on the room behind it")
            compare(room.arrivals.length, 1)
            pressAt(later)
            compare(room.arrivals.length, 0, "Later")
            compare([room.panel, room.mode, room.at, room.privacy], ["shelves", "roam", at, privacy], "and nothing else")
            tryCompare(line, "visible", false, 2000)
            pressAt(later)                                          // (the room behind was awake all the while: where the line stood, a press now shuts the open card)
            compare(room.panel, "", "with no line there the room hears the press")
            room.panel = "shelves"
            // by their keys
            room.arrive("zDvWalden", "Walden")
            room.say("Reconnecting to Logos Storage and Logos Messaging\u2026")
            verify(line.news && !line.book)
            keyClick(Qt.Key_N)
            compare(room.arrivals.length, 1, "a book that waits behind a notice is not answered unseen")
            room.notice = ""
            verify(line.book)
            keyClick(Qt.Key_N)
            compare(room.arrivals.length, 0, "N: later")
            compare(room.panel, "shelves")
            room.arrive("zDvEmma", "Emma")
            tryVerify(function () { return line.book && line.opacity === 1 }, 2000)
            pressAt(go)
            compare(room.arrivals.length, 0)
            tryCompare(room, "panel", "delivery", 8000, "Go to the hatch")
            room.panel = "shelves"
            room.arrive("zDvPersuasion", "Persuasion")
            verify(line.book)
            keyClick(Qt.Key_Y)
            tryCompare(room, "panel", "delivery", 8000, "Y: to the hatch")
        }

        // With nothing open the two cards say it, as before: the notice above, the book under it, in the middle of a wide
        // window. On a narrow doorway both stand at the right, beside the doorway's own column and under the menu's row,
        // across neither, their edges in line with the row's end. Their buttons take the press and nothing behind does.
        function test_with_nothing_open_the_cards_say_it_data() {
            return [{ tag: "1440x860", w: 1440, h: 860 }, { tag: "1100x720", w: 1100, h: 720 }, { tag: "900x560", w: 900, h: 560 }]
        }
        function test_with_nothing_open_the_cards_say_it(size) {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            room.width = size.w; room.height = size.h
            room.forceActiveFocus()
            var line = find(room, "footLine"), card = find(room, "arrival"), notice = find(room, "notice"), hero = find(room, "hero"), nav = find(room, "roomNav"), status = find(room, "statusLine")
            var buttons = ["arrival.go", "arrival.go.key", "arrival.later", "arrival.later.key"].map(function (n) { return find(room, n) })
            verify(line && card && notice && hero && nav && status && buttons.indexOf(null) < 0)
            function inside(what) {
                for (var it of [card, notice]) verify(it.x >= 0 && it.y >= 0 && it.x + it.width <= room.width && it.y + it.height <= room.height, "inside the window, " + what)
                verify(card.y >= notice.y + notice.height + 8, "the book under the notice, " + what)
                var b = buttons.map(function (it) { var p = it.mapToItem(card, 0, 0); return { x: p.x, y: p.y, r: p.x + it.width, b: p.y + it.height } })
                for (var q of b) verify(q.x >= 16 && q.y >= 12 && q.r <= card.width - 16 && q.b <= card.height - 12, "the answers inside the card, " + what + ": " + JSON.stringify(q) + " of " + card.width + "x" + card.height)
                for (var i = 0; i < 3; i++) verify(b[i].r + 8 <= b[i + 1].x || b[i].b + 8 <= b[i + 1].y, "the answers and their keys lie apart, " + what)
                var title = find(room, "arrival.title"), t = title.mapToItem(card, 0, 0)
                verify(t.x + title.width <= card.width - 16 && t.y + title.height <= b[0].y, "the title above the answers, " + what)
                verify(!line.visible, "no line at the foot as well, " + what)
                verify(status.visible, "the status line stays, " + what)
            }
            // the doorway
            tryVerify(function () { return hero.visible && hero.opacity > 0.95 }, 8000, "the doorway")
            room.arrive("zDvLong", "A history of the locked room and of those who sat in it")
            room.say("Reconnecting to Logos Storage and Logos Messaging\u2026")
            tryVerify(function () { return card.shown && card.opacity > 0.95 && notice.opacity > 0.95 }, 3000, "both cards, at the doorway")
            wait(300)
            inside("the doorway at " + size.tag)
            if (size.w < 1160) {
                var column = hero.x + hero.width, end = nav.x + nav.width
                verify(card.x >= column + 8 && notice.x >= column + 8, "beside the doorway's column: " + card.x + " " + notice.x + " of " + column)
                verify(notice.y >= nav.y + nav.height, "under the menu's row: " + notice.y)
                compare(card.x + card.width, end, "the card ends where the row ends")
                compare(notice.x + notice.width, end, "and so does the notice")
            } else {
                verify(Math.abs(card.x + card.width / 2 - room.width / 2) <= 1 && Math.abs(notice.x + notice.width / 2 - room.width / 2) <= 1, "in the middle of a wide window")
                verify(notice.y >= nav.y + nav.height, "under the menu's row")
            }
            if (size.w === 900) {                                   // (a press in the window as it is: nothing behind the card may hear it)
                var privacy = room.privacy
                pressAt(card, 0.5, 0.04)
                compare(room.arrivals.length, 1, "a press on the card answers nothing")
                pressAt(notice)
                pressAt(buttons[2])
                compare(room.arrivals.length, 0, "Later")
                compare([room.mode, room.at, room.panel, room.privacy], ["menu", "door", "", privacy], "and nothing else")
                room.arrive("zDvLong", "A history of the locked room and of those who sat in it")
                tryVerify(function () { return card.shown && card.opacity > 0.95 }, 3000)
            }
            // walking about, nothing open
            room.setMode("roam")
            tryVerify(function () { return card.shown && card.opacity > 0.95 && notice.opacity > 0.95 && !hero.visible }, 4000, "both cards, walking about")
            wait(300)
            inside("walking about at " + size.tag)
            verify(Math.abs(card.x + card.width / 2 - room.width / 2) <= 1 && Math.abs(notice.x + notice.width / 2 - room.width / 2) <= 1, "in the middle")
            if (size.w === 900) {
                room.idleT = 50                                     // (the room counts the seconds since it last heard a key or the mouse)
                pressAt(notice); pressAt(card, 0.5, 0.04)
                verify(room.idleT >= 50, "the room behind the cards hears no press on them: " + room.idleT)
                compare([room.mode, room.panel, room.arrivals.length], ["roam", "", 1])
                pressAt(buttons[2])
                compare(room.arrivals.length, 0, "Later")
                verify(room.idleT >= 50 && room.panel === "", "and the room heard nothing of it")
                room.notice = ""
                tryCompare(notice, "visible", false, 2000)
                pressAt(card, 0.5, 0.04)                            // (where the card stood: the room is awake)
                verify(room.idleT < 5, "with no card there the room hears the press")
            }
            room.arrivals = []; room.notice = ""
        }

        // What a part of the room says just now: every word in it that shows.
        function saying(item) {
            if (!item.visible) return ""
            var all = typeof item.text === "string" && item.text !== "" ? [item.text] : []
            for (var i = 0; i < item.children.length; i++) { var more = saying(item.children[i]); if (more) all.push(more) }
            return all.join(" | ")
        }

        // A part of a page once the page has been laid out: in view, and with nothing above it still waiting to be put
        // in its place (a hand cannot be quicker than that, a test can). found: a line of the computer's list.
        function settled(item, what) {
            tryVerify(function () { return item && item.visible }, 5000, what)
            for (var up = item; up; up = up.parent) verify(waitForPolish(up, 5000), what)
            return item
        }
        function found(room, n) {
            var row = null
            tryVerify(function () { row = findChild(room, "pc.row." + n); return row && row.visible && row.y > 0 }, 5000, "line " + n + " of the list: stage '" + room.pcStage + "', tab " + room.pcTab + ", " + room.pcShown.length + " found, " + room.pcStatus)
            return settled(row, "line " + n + " of the list")
        }

        function press(item, what) {
            verify(item && item.visible, what)
            var at = item.mapToItem(bench, item.width / 2, item.height / 2)
            mousePress(bench, at.x, at.y); wait(80); mouseRelease(bench, at.x, at.y)      // (as long as a hand takes)
        }

        // The hatch: a line for every book you sent for. One on its way says how far it is, once; one that has come
        // stands in the gold light, with a button that says what it does; one you have taken goes dark again.
        function test_the_hatch_says_what_has_come_and_what_is_on_its_way() {
            var reader = install({ hangDownloadToUrl: true }), room = openRoom(reader), lib = reader.shelf.library
            tryVerify(function () { return lib.storageState === "running" }, 5000)
            var list = books(3)
            list[1].kind = "audiobook"; list[1].filename = "b1.mp3"
            reader.shelf.shownOthers = list
            room.order(list[2], false, "read"); room.order(list[1], true, "read"); room.order(list[0], false, "keep")       // (the latest stands on top)
            room.go("hatch")
            tryCompare(room, "panel", "delivery", 8000)
            function row(i) { return find(room, "delivery." + i) }
            function glow(i) { return find(room, "delivery.glow." + i) }
            function take(i) { return find(room, "take." + i) }
            function stop(i) { return find(room, "stop." + i) }
            function has(i, part) { return saying(row(i)).split(part).length - 1 }
            tryVerify(function () { return row(2) && row(2).visible }, 3000)
            // all three on their way: no light, nothing to take, and only what comes through the mixnet can be stopped
            for (var i = 0; i < 3; i++) {
                verify(has(i, "Book " + i) > 0, saying(row(i)))
                verify(!glow(i).visible, "no light round book " + i)
                verify(!take(i).visible, "nothing to take yet")
                compare(stop(i).visible, i === 1, "Stop, for book " + i)
            }
            lib.setCidProgress(list[1].cid, 420, 1000)
            tryVerify(function () { return has(1, "42%") > 0 }, 3000, saying(row(1)))
            verify(has(1, "through the mixnet") > 0)
            compare(has(1, "%"), 1, "how far it is stands there once: " + saying(row(1)))
            lib.privateFetches[list[1].cid].aliveMs = Date.now() - 30000
            lib.sayPrivate(list[1].cid)
            tryVerify(function () { return has(1, "The route is slow") === 1 }, 3000, "why it takes long: " + saying(row(1)))
            compare(has(1, "%"), 1, "and still once: " + saying(row(1)))
            // one has come
            room.landed(list[0].cid, "")
            tryVerify(function () { return glow(0).opacity === 1 }, 4000, "the light comes up round it")
            verify(!glow(1).visible && !glow(2).visible, "and round no other")
            verify(has(0, "arrived") === 1 && has(0, "%") === 0, saying(row(0)))
            compare(room.waiting, 1)
            // all have: each button says what happens when you press it
            room.landed(list[1].cid, ""); room.landed(list[2].cid, "")
            compare(room.waiting, 3)
            compare([0, 1, 2].map(function (i) { return take(i).label }), ["Look inside", "Look inside", "Look inside"], "you look before you choose")
            list.forEach(function (w) { lib.setWaiting(w.cid, false) })
            compare([0, 1, 2].map(function (i) { return take(i).label }), ["Take it", "Listen", "Read it"])
            verify(!stop(1).visible, "nothing left to stop")
            compare(has(1, "The route"), 0)
            tryVerify(function () { return glow(1).opacity === 1 && glow(2).opacity === 1 }, 4000)
            for (var k = 0; k < 3; k++) verify(take(k).x >= 100 && take(k).x + take(k).width <= row(k).width, "the button inside its line")
            // taken: its light goes out, the others keep theirs
            press(take(0), "the kept one")
            compare(room.panel, "delivery", "a book to keep opens nothing")
            compare(room.waiting, 2)
            verify(has(0, "taken") === 1 && !take(0).visible, saying(row(0)))
            tryVerify(function () { return !glow(0).visible }, 4000)
            verify(glow(1).opacity === 1 && glow(2).opacity === 1)
        }

        // More than one line in the hatch: the list comes first and the reasons fold away, at every height. Their heading
        // stays and a press on it lays them open and folds them again; the card stays inside the window, clear of the
        // room's name and of the status line, and in a low window the open reasons take the list's place for as long.
        // Shut and opened again, the card is folded as before.
        function test_the_hatch_folds_its_reasons_when_it_holds_more_than_one_book_data() {
            return [{ tag: "1440x860", w: 1440, h: 860 }, { tag: "1100x720", w: 1100, h: 720 }, { tag: "900x560", w: 900, h: 560 }]
        }
        function test_the_hatch_folds_its_reasons_when_it_holds_more_than_one_book(size) {
            var reader = install({ hangDownloadToUrl: true }), room = openRoom(reader), lib = reader.shelf.library
            tryVerify(function () { return lib.storageState === "running" }, 5000)
            tryCompare(room, "fade", 1, 5000)
            room.width = size.w; room.height = size.h
            var list = books(3)
            reader.shelf.shownOthers = list
            room.order(list[0], false, "keep")
            room.setMode("roam"); room.forceActiveFocus()
            room.panel = "delivery"
            var head = find(room, "delivery.why"), text = find(room, "delivery.why.text"), close = find(room, "delivery.close"), name = find(room, "roomName"), status = find(room, "statusLine")
            verify(head && text && close && name && status)
            var pan = close.parent
            function row(i) { return find(room, "delivery." + i) }
            function fits(what) {
                wait(60)                                            // (the card lays itself out again)
                var top = pan.mapToItem(room, 0, 0).y, foot = top + pan.height
                verify(top >= name.y + name.height && foot <= status.y, "the card stands between the room's name and the status line, " + what + ": " + top + " to " + foot + " of " + room.height)
                var t = text.mapToItem(pan, 0, 0)
                if (text.visible) verify(t.y + text.height <= pan.height - 16 && !text.truncated, "the reasons end inside the card, " + what + ": " + (t.y + text.height) + " of " + pan.height)
            }
            tryVerify(function () { return pan.opacity === 1 && row(0) && row(0).visible }, 4000)
            compare(pan.folds, size.h < 680, "one book: folded only where the window is low")
            compare(text.visible, size.h >= 680)
            fits("one book")
            room.order(list[1], false, "keep")
            tryVerify(function () { return row(1) && row(1).visible }, 3000)
            compare(pan.folds, true, "two books: folded at " + size.tag)
            verify(head.visible && !text.visible, "the heading stays, the reasons are folded away")
            var listed = row(0).parent.parent.parent                // (the list itself: what scrolls)
            verify(listed.visible && listed.height >= 100, "and the list has the room: " + listed.height)
            fits("two books, folded")
            wait(400)
            // on request
            if (size.h < 680) pressAt(head); else pan.whyOpen = true        // (in the higher windows the heading stands outside what a test's press reaches)
            verify(text.visible, "a press on the heading lays the reasons open")
            verify(text.height > 40 && text.text.indexOf("Fetching takes a moment") === 0)
            fits("two books, open")
            compare(listed.visible, size.h >= 680, "in a low window the open reasons take the list's place")
            if (size.h < 680) pressAt(head); else pan.whyOpen = false
            verify(!text.visible && listed.visible, "and again folds them")
            // three, opened, shut, opened again: folded
            room.order(list[2], false, "keep")
            pan.whyOpen = true
            fits("three books, open")
            room.panel = ""
            tryCompare(pan, "visible", false, 3000)
            room.panel = "delivery"
            tryVerify(function () { return pan.opacity === 1 }, 3000)
            verify(pan.folds && !text.visible && listed.visible, "opened again, the list comes first")
            room.panel = ""
        }

        // The small cards have the Close of the large ones: the same words in the same face, on the line of the kicker and
        // as far from the card's right edge as the kicker is from its left (which is where a large card has it), inside
        // the card and clear of the kicker. It shuts the card and nothing else; a press on the card itself is no press on
        // the room behind it, which shuts an open card at a press.
        function test_the_small_cards_have_the_close_of_the_large_ones_data() {
            return [{ tag: "1440x860", w: 1440, h: 860 }, { tag: "1100x720", w: 1100, h: 720 }, { tag: "900x560", w: 900, h: 560 }]
        }
        function test_the_small_cards_have_the_close_of_the_large_ones(size) {
            var reader = install({}), room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            sized(reader, room, size.w, size.h)
            room.setMode("roam"); room.forceActiveFocus()
            // where Close stands on a card, against its kicker: [what it has to the card's right edge less what the kicker has to the left, how much lower than the kicker it stands]
            function place(card, close) {
                var kicker = null
                ;(function look(it) { if (it.text === card.kicker && it !== close) kicker = it; for (var i = 0; i < it.children.length && !kicker; i++) look(it.children[i]) })(card)
                verify(kicker, "the kicker of " + card.title)
                var k = kicker.mapToItem(card, 0, 0), c = close.mapToItem(card, 0, 0)
                verify(k.x + kicker.width + 12 <= c.x, "Close stands clear of the kicker on " + card.title + ": " + (k.x + kicker.width) + " " + c.x)
                return [card.width - (c.x + close.width) - k.x, c.y - k.y]
            }
            var large = find(room, "desk.close")
            room.panel = "desk"
            tryVerify(function () { return large.parent.opacity === 1 }, 4000)
            compare(place(large.parent, large), [0, 0], "a large card: Close on the kicker's line, at the kicker's margin")
            var at = room.at, privacy = room.privacy
            for (var name of ["painting", "delivery", "contributors", "collection", "artwork"]) {
                var what = name + " at " + size.tag, close = find(room, name + ".close")
                verify(close, "Close on " + what)
                var pan = close.parent
                room.panel = name
                tryVerify(function () { return pan.opacity === 1 && close.visible }, 4000, what)
                wait(400)
                compare([close.text, close.font.family, close.font.pixelSize, close.font.weight], [large.text, large.font.family, large.font.pixelSize, large.font.weight], "the same Close, " + what)
                compare(place(pan, close), [0, 0], "in the same place, " + what)
                verify(close.x >= 16 && close.y >= 16 && close.x + close.width <= pan.width - 16 && close.y + close.height <= pan.height, "inside the card, " + what)
                var q = inSight(room, pan)
                verify(q && q.x >= 0 && q.y >= 0 && q.r <= room.width && q.b <= room.height, "and the card inside the window, " + what + ": " + JSON.stringify(q))
                if (pan.folds && pan.why !== "") {                   // a low window, its reasons laid open: the card may reach the room's name and the status line, and they make way
                    var bars = [find(room, "roomName"), find(room, "statusLine")]
                    pan.whyOpen = true
                    wait(300)
                    q = inSight(room, pan)
                    verify(q && q.y >= 0 && q.b <= room.height, "with its reasons open the card is inside the window, " + what + ": " + JSON.stringify(q))
                    for (var bar of bars) {
                        var b = inSight(room, bar)
                        verify(!bar.visible || b.b <= q.y || b.y >= q.b, "'" + bar.objectName + "' is clear of the card or gone, " + what + ": " + JSON.stringify(b) + " " + JSON.stringify(q))
                    }
                    pan.whyOpen = false
                    tryVerify(function () { return bars[0].visible && bars[1].visible }, 2000, "folded again, both are there, " + what)
                    wait(300)
                }
                pressAt(pan, 0.02, 0.5)                             // (the card's own margin: nothing to press there)
                compare(room.panel, name, "a press on the card is not a press on the room behind it, " + what)
                pressAt(close)
                compare(room.panel, "", "Close shuts it, " + what)
                compare([room.mode, room.at, room.privacy], ["roam", at, privacy], "and nothing else, " + what)
            }
            // (the room behind was awake all the while: beside the card a press shuts it)
            room.panel = "painting"
            tryVerify(function () { return find(room, "painting.close").parent.opacity === 1 && !find(room, "artwork.close").parent.visible }, 4000)
            mouseClick(bench, 640, 330)
            compare(room.panel, "", "beside the card the room hears the press")
            // from the menu: the same Close, and you stand there on your own feet
            room.go("hatch")
            tryCompare(room, "panel", "delivery", 8000)
            var shut = find(room, "delivery.close")
            tryVerify(function () { return shut.parent.opacity === 1 && !room.glide }, 8000)
            compare(room.mode, "menu")
            pressAt(shut)
            compare([room.panel, room.mode, room.at, room.privacy], ["", "roam", "", privacy], "from the menu: shut, and free to walk")
        }

        // Before a book is fetched the room asks how it should come. The question has the Close of every card in its corner
        // and "Not now" as an outlined button on its last line, beside the note, with Esc after it; neither way's button
        // has an arrow (the book comes to you). Close, "Not now" and Esc each leave it with nothing fetched and the card
        // behind it as it was. A notice that comes meanwhile stands on that last line, and no card comes over the question.
        function test_the_question_before_a_download_has_three_ways_out_data() {
            return [{ tag: "1440x860", w: 1440, h: 860 }, { tag: "1100x720", w: 1100, h: 720 }, { tag: "900x560", w: 900, h: 560 }]
        }
        function test_the_question_before_a_download_has_three_ways_out(size) {
            var reader = install({ hangDownloadToUrl: true }), room = openRoom(reader), lib = reader.shelf.library
            tryVerify(function () { return lib.storageState === "running" }, 5000)
            tryCompare(room, "fade", 1, 5000)
            room.width = size.w; room.height = size.h
            var list = books(3)
            reader.shelf.shownOthers = list
            room.setMode("roam"); room.forceActiveFocus()
            room.panel = "shelves"
            var q = find(room, "how"), card = find(room, "how.card"), close = find(room, "how.close"), cancel = find(room, "how.cancel"), said = find(room, "how.notice")
            var ways = [find(room, "how.private"), find(room, "how.direct")], notice = find(room, "notice"), arrival = find(room, "arrival"), line = find(room, "footLine")
            verify(q && card && close && cancel && said && ways[0] && ways[1])
            function ask() { room.askHow(list[1], "read"); tryCompare(q, "opacity", 1, 3000); wait(60) }
            function left(what) {
                verify(!room.fetchAsk, what + " leaves the question")
                tryCompare(q, "visible", false, 3000)
                compare(room.panel, "shelves", "the card behind it stays, " + what)
                verify(!room.ordered[list[1].cid] && find(room, "delivery.0") === null, "and nothing is fetched, " + what)
            }
            ask()
            // how it looks
            var c = inSight(room, card)
            verify(c && c.x >= 0 && c.y >= 0 && c.r <= room.width && c.b <= room.height, "the question inside the window: " + JSON.stringify(c))
            var kicker = null
            ;(function look(it) { if (it.text === "Before it is fetched") kicker = it; for (var i = 0; i < it.children.length && !kicker; i++) look(it.children[i]) })(card)
            var k = kicker.mapToItem(card, 0, 0)
            compare([card.width - (close.x + close.width) - k.x, close.y - k.y], [0, 0], "Close on the kicker's line, at the kicker's margin, as on every card")
            compare([close.text, close.font.pixelSize], [find(room, "others.close").text, find(room, "others.close").font.pixelSize])
            compare([cancel.label, cancel.outlined, cancel.arrow], ["Not now", true, false], "a button, outlined: it is not what the card is for")
            compare([ways[0].arrow, ways[1].arrow], [false, false], "fetching takes you nowhere: no arrow")
            compare([ways[0].outlined, ways[1].outlined], [!room.privacy, room.privacy], "the one filled button is the way the switch stands on")
            var pressed = [close, cancel, ways[0], ways[1]].map(function (it) { var b = inSight(room, it); verify(b, "in sight"); return b })
            for (var i = 0; i < 4; i++) {
                verify(pressed[i].x >= c.x + 12 && pressed[i].r <= c.r - 12 && pressed[i].y >= c.y + 8 && pressed[i].b <= c.b - 8, "inside the card: " + i + " " + JSON.stringify(pressed[i]) + " of " + JSON.stringify(c))
                for (var j = i + 1; j < 4; j++) verify(pressed[i].r <= pressed[j].x || pressed[j].r <= pressed[i].x || pressed[i].b <= pressed[j].y || pressed[j].b <= pressed[i].y, "apart: " + i + " and " + j)
            }
            var words = shownParts(card).filter(function (w) { return w.item !== cancel && w.says.indexOf("Your answer is for this book only") === 0 })
            compare(words.length, 1, "the note beside it")
            var note = inSight(room, words[0].item)
            verify(note.r + 12 <= pressed[1].x && !words[0].item.truncated, "the note ends before the button and comes whole: " + note.r + " " + pressed[1].x)
            // a notice meanwhile: on the question's own last line, and no card over it
            room.say("Reconnecting to Logos Storage and Logos Messaging\u2026")
            room.arrive("zDvUtopia", "Utopia")
            tryVerify(function () { return said.visible && said.parent.opacity === 1 }, 2000, "the notice stands on the last line")
            verify(!notice.visible && !arrival.visible && !line.visible, "no card and no line over the question")
            var n = inSight(room, said)
            verify(n && n.r + 12 <= pressed[1].x && n.y >= c.y && n.b <= c.b && !said.truncated, "whole, and before the button")
            room.notice = ""; room.arrivals = []
            // the three ways out (a press in the window as it is, where the test's press reaches)
            var reach = size.w === 900
            keyClick(Qt.Key_Escape); left("Esc")
            ask(); if (reach) pressAt(close); else room.fetchAsk = null
            left("Close")
            ask(); if (reach) pressAt(cancel); else room.fetchAsk = null
            left("Not now")
            if (reach) {                                            // and a way in: the book is sent for, the card behind still as it was
                var chosen = find(room, "shelves").chosen
                ask(); pressAt(ways[1])
                verify(!room.fetchAsk && !!room.ordered[list[1].cid], "fetched directly")
                compare(room.panel, "shelves"); compare(find(room, "shelves").chosen, chosen, "the shelf behind heard nothing")
            }
            room.panel = ""
        }

        // What there is to do with her stands on both sides of her, two and two at one height: her tour and the wool left, the
        // hoop and the lessons right (or all four right of her in a narrower window), each by a click, by its key or by the arrow keys, each with one true line under it.
        function doorAt(w, h) {          // the doorway in a window of another size (cleanup puts the bench back)
            var reader = install({}), room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            bench.width = w; bench.height = h
            reader.width = w; reader.height = h; reader.shelf.width = w; reader.shelf.height = h
            room.width = w; room.height = h
            room.forceActiveFocus()
            tryVerify(function () { return room.Window.window.width === w && room.Window.window.height === h }, 3000, "the window of the test is as large as the room")
            return room
        }
        function test_four_things_stand_beside_her_two_and_two_data() {
            return [{ tag: "1440 x 860", w: 1440, h: 860, sides: true }, { tag: "1200 x 760", w: 1200, h: 760, sides: true }, { tag: "1100 x 720", w: 1100, h: 720, sides: true }, { tag: "960 x 680", w: 960, h: 680 }, { tag: "820 x 600", w: 820, h: 600 }]
        }
        function test_four_things_stand_beside_her_two_and_two(size) {
            var room = doorAt(size.w, size.h), away = { x: Math.min(600, size.w * 0.6), y: 90 }          // (a place where nothing answers the hand)
            var her = findChild(room, "hero.tour"), face = findChild(room, "hero.tour.picture"), tour = findChild(room, "hero.tour.way"), col = findChild(room, "hero.tour.words"), door = findChild(room, "hero")
            tryVerify(function () { return face.visible && face.opacity === 1 }, 5000)
            wait(300)          // (she makes way for the buttons)
            compare(her.sides, !!size.sides, "two on each side of her in this window")
            var boxOf = function (it) { var p = it.mapToItem(room, 0, 0); return { x: p.x, y: p.y, r: p.x + it.width, b: p.y + it.height } }
            var t = boxOf(tour), f = boxOf(face), c = boxOf(col), d = boxOf(door)
            verify(tour.visible && t.x >= 0 && t.r <= room.width && t.y >= 0, "her tour is offered, in the window: " + JSON.stringify(t))
            verify(t.y < boxOf(findChild(room, "hero.wool.way")).y, "her tour comes first, over the wool")
            var rows = ["hero.tour.way", "hero.wool.way", "hero.hoop.way", "hero.draw.way"], last = -1, shown = 0
            rows.forEach(function (n) {
                var it = findChild(room, n); verify(it, n + " is there")
                if (!it.visible) return
                verify(shown === rows.indexOf(n), "a row is only left out after those above it: " + n); shown++
                var b = boxOf(it), left = her.sides && shown <= 2
                if (her.sides && shown === 3) { compare(b.y, boxOf(tour).y, "the right side begins as high as the left"); last = -1 }
                verify(b.y > last, "one under the other: " + n); last = b.b
                if (her.sides) verify(left ? b.r < f.x + (f.r - f.x) * 0.2 : b.x > f.x + (f.r - f.x) * 0.8, n + " stands on its side of her: " + JSON.stringify([b, f]))
                if (left) verify(b.x >= d.x + findChild(room, "hero.list").width, "and clear of the menu")
                verify(b.x >= 0 && b.r <= room.width && b.b <= room.height - 40, n + " is in the window, over the foot line: " + JSON.stringify(b))
                var pic = findChild(room, n + ".picture"), p = pic.mapToItem(room, 0, 0)
                tryCompare(pic, "status", Image.Ready, 5000, n + " has its picture")
                verify(pic.visible && pic.width >= 30 && (left ? Math.abs(p.x - b.x) < 1 : Math.abs(p.x + pic.width - b.r) < 1), "at the end away from her")
            })
            verify(shown >= (her.sides ? 4 : 2), "her tour and the wool at the least")
            if (her.sides) {          // the same on both sides: as far from her, and pair by pair at one height
                var l = [boxOf(findChild(room, rows[0])), boxOf(findChild(room, rows[1]))], r = [boxOf(findChild(room, rows[2])), boxOf(findChild(room, rows[3]))], mid = (f.x + f.r) / 2
                for (var s = 0; s < 2; s++) { compare(l[s].y, r[s].y, "pair " + s + " at one height"); verify(Math.abs((mid - l[s].r) - (r[s].x - mid)) <= 2, "as far from her on both sides: " + JSON.stringify([mid, l[s], r[s]])) }
            }
            verify(!findChild(room, "hero.darts.way"), "the darts are in the room, not in the menu")
            if (size.h >= 760) compare(shown, 4, "all four in a window this tall")
            compare(findChild(room, "hero.hoop.way").small, "At her hoop, first to seven")
            compare(findChild(room, "hero.draw.way").small, LessonBook.ALL.length + " lessons, she teaches"); verify(LessonBook.ALL.length >= 10)
            // the arrow keys stop at what is shown, and at nothing else
            mouseMove(bench, away.x, away.y)
            keyClick(Qt.Key_Down); for (var i = 0; i < door.catStop; i++) keyClick(Qt.Key_Down)
            verify(her.hot, "her tour (stop " + door.cur + ")")
            for (var k = 0; k < shown - 1; k++) { keyClick(Qt.Key_Down); compare(door.cur, door.catStop + 1 + k, "the row that is shown") }
            keyClick(Qt.Key_Down); compare(door.cur, 0, "and round: a row that is left out is no stop")
            keyClick(Qt.Key_Up); compare(door.cur, door.catStop + shown - 1, "and back the same way")
            // the hand: one light, on the row it is over
            if (findChild(room, "hero.hoop.way").visible) {
                var spot = findChild(room, "hero.hoop"), at = spot.mapToItem(bench, spot.width / 2, spot.height / 2)
                mouseMove(bench, away.x, away.y); mouseMove(bench, at.x, at.y)
                verify(her.hoopHot && !her.hot && !her.woolHot && !her.drawHot, "one light: on the hoop (stop " + door.cur + ")")
                mouseMove(bench, away.x, away.y); verify(!her.hoopHot, "and it goes with the hand")
            }
            // a row that is left out still has its key
            if (!findChild(room, "hero.draw.way").visible) { keyClick(Qt.Key_L); tryVerify(function () { return room.panel === "studio" }, 15000, "L opens the lessons all the same") }
        }
        // The darts are not in the menu, and D, a walking key, does nothing there.
        function test_d_in_the_doorway_does_nothing() {
            var room = openRoom(install())
            tryVerify(function () { return room.fade === 1 && findChild(room, "hero").opacity === 1 }, 5000, "the doorway is up")
            keyClick(Qt.Key_W); keyClick(Qt.Key_A); keyClick(Qt.Key_S); keyClick(Qt.Key_D)
            compare(room.mode, "menu", "you are still in the doorway"); compare(room.at, "door"); verify(!room.glide)
            keyClick(Qt.Key_D)
            compare(room.mode, "menu", "nor alone"); verify(!room.glide)
        }
        // Her ball lies by the door, and you may ask her for a game before she has offered one: from the ball itself, and by the place's name.
        function test_you_may_ask_bagira_for_basketball_before_she_offers_data() { return [{ tag: "the ball", by: "use" }, { tag: "the place", by: "go" }, { tag: "the place, from the menu", by: "go", from: "menu" }] }
        function test_you_may_ask_bagira_for_basketball_before_she_offers(way) {
            var room = openRoom(install({})), hoop = find(room, "hoop")
            tryCompare(room, "fade", 1, 5000)
            room.setMode(way.from || "roam"); room.forceActiveFocus()
            verify(room.hoopT < room.hoopDue, "she has not offered a game yet"); verify(!hoop.open); compare(room.dunk, 0)
            room[way.by]("hoop")
            tryVerify(function () { return room.dunk === 1 }, 20000, "you have the ball in your hand: " + room.notice)
            verify(room.hoopDue - room.hoopT > 1000, "and she does not offer the same game right after")
        }
        function test_the_doorway_offers_basketball_and_lessons_data() {
            return [{ tag: "basketball, key", what: "hoop", key: Qt.Key_B }, { tag: "basketball, click", what: "hoop" },
                    { tag: "lessons, key", what: "draw", key: Qt.Key_L }, { tag: "lessons, click", what: "draw" }, { tag: "lessons, arrows", what: "draw", arrows: true }]
        }
        function test_the_doorway_offers_basketball_and_lessons(way) {
            var room = openRoom(install()), door = findChild(room, "hero"), hoop = find(room, "hoop"), studio = find(room, "studio")
            tryVerify(function () { return room.fade === 1 && door.opacity === 1 }, 5000, "the doorway is up")
            mouseMove(bench, 600, 90)
            if (way.arrows) { for (var i = 0; i < door.catStop + 4; i++) keyClick(Qt.Key_Down); compare(door.cur, door.catStop + 3, "her lessons are the last stop"); keyClick(Qt.Key_Return) }
            else if (way.key) keyClick(way.key)
            else { var spot = findChild(room, "hero." + way.what); verify(spot && spot.visible); mouseClick(spot, spot.width / 2, spot.height / 2) }
            if (way.what === "hoop") {
                compare(room.mode, "roam")
                tryVerify(function () { return room.dunk >= 1 || hoop.open }, 20000, "you fetch the ball, and the game is on: " + room.dunk)
            } else {
                tryVerify(function () { return room.panel === "studio" }, 15000, "the easel's card comes up")
                tryCompare(studio, "open", "learn", 3000, "with the lessons open")
                room.closeCard()
                room.openStudio(false); compare(studio.open, "", "and the next time the easel opens as it always did")
            }
        }

        // Beside her in the doorway: the game with her wool, by a click on it, by the arrow keys (the stop after her tour), or its key.
        function test_the_doorway_offers_her_wool_data() { return [{ tag: "click" }, { tag: "arrows" }, { tag: "arrows, upwards" }, { tag: "G" }] }
        function test_the_doorway_offers_her_wool(way) {
            var room = openRoom(install())
            tryCompare(room, "fade", 1, 5000)
            var line = findChild(room, "hero.wool.way"), tour = findChild(room, "hero.tour.way"), ball = findChild(room, "hero.wool.way.picture"), spot = findChild(room, "hero.wool"), door = findChild(room, "hero")
            verify(line && tour && ball && spot && door)
            tryVerify(function () { return ball.visible && ball.status === Image.Ready }, 5000)
            verify(saying(line).indexOf("Throw her the wool") >= 0 && saying(line).indexOf("G") >= 0, saying(line))
            mouseMove(bench, 600, 90)
            verify(!line.hot && !tour.hot)
            if (way.tag === "click") {
                var at = spot.mapToItem(bench, spot.width / 2, spot.height / 2)
                mouseMove(bench, at.x, at.y)
                verify(line.hot && !tour.hot, "one light: on the wool, not on the tour")
                tryVerify(function () { return ball.rolled > 8 }, 2000, "the ball rolls a little")
                mouseMove(bench, 600, 90)
                verify(!line.hot, "and the light goes with the hand")
                mouseClick(bench, at.x, at.y)
            } else if (way.tag === "G") keyClick(Qt.Key_G)
            else {
                if (way.tag === "arrows") for (var i = 0; i < door.catStop + 2; i++) keyClick(Qt.Key_Down)      // (the first wakes the light where it rests; her wool comes after the places, the plain lines under them and her tour)
                else for (var up = 0; up < 7 && !line.hot; up++) keyClick(Qt.Key_Up)                          // (upwards: past her lessons, her hoop and her darts)
                verify(line.hot && !tour.hot, "stop " + door.cur)
                compare(door.cur, door.catStop + 1)
                keyClick(Qt.Key_Return)
            }
            compare(room.mode, "roam")
            verify(!room.touring && !room.tourWanted, "not the tour")
            verify(room.goTo || room.touchT < room.touchLen, "on your way to the wool")
            room.visible = false
            for (var n = 0; n < 1500 && room.play !== 3; n++) room.step(1 / 60)
            compare(room.play, 3, "it is in your hand")
            for (n = 0; n < 300 && room.play === 3; n++) room.step(1 / 60)
            verify(room.play > 0, "and thrown")
        }

        // The desk's computer has a tab for the Internet Archive beside Gutenberg's: the same three steps. It says aloud
        // what is different there: the search is asked at archive.org, a book that cannot be had says why, and before a
        // book is fetched the room tells you how large the scan is. What one tab found is never shown under the other.
        function test_bagira_catches_the_mouse() {
            var reader = install({}), room = openRoom(reader), m = room.mus
            tryCompare(room, "fade", 1, 5000); ownPace(room); room.setMode("roam"); room.waiting = 0
            // (in the room's own time, step by step: how fast this machine is just then does not come into it)
            function until(done, seconds, what) { for (var t = 0; t < seconds && !done(); t += 1 / 60) room.step(1 / 60); verify(done(), what) }
            function hides(state, seconds) { until(function () { return m.do === state }, seconds, "he comes to be " + state) }
            compare(m.do, "home"); compare(room.musDo.w, 0, "nothing of him to be drawn")
            var told = []; room.noticeChanged.connect(function () { told.push(room.notice) })
            // (now and then he is off before she can get at him, as a mouse is: then he comes out again)
            for (var tries = 0; tries < 6 && m.do !== "held"; tries++) {
                until(function () { return m.do === "home" && room.hunt === 0 }, 30, "all is quiet"); room.catHush()
                reader.basecamp.calls = []; told = []
                RoomLogic.catPut(room.kitty, "mid", "sit", 9999); room.me.x = 1.2; room.me.z = 1.6
                m.wait = 0
                until(function () { return room.hunt === 7 }, 20, "she has seen him")
                compare(room.musDo.w, 1); verify(room.kitty.game.prey)
                room.kitty.game.miss = false
                wait(120)
                for (var t = 0; t < 20 && m.do !== "held" && m.do !== "home"; t += 1 / 60) room.step(1 / 60)
            }
            compare(m.do, "held", "she has him"); wait(120)          // (the core plays one sound after the other)
            until(function () { return told.join().indexOf("Snowflake") >= 0 }, 1, "you are told: " + told)
            hides("free", 8); wait(120)
            until(function () { return room.catSaid !== "" && room.musWords.indexOf(room.catSaid) >= 0 }, 3, "a word for him: " + room.catSaid)
            compare(m.do, "free", "and he hears it")
            verify(room.glance && !room.glance.back, "and you see it: your eyes are still on the two of them")
            hides("flee", 8); wait(120); hides("home", 14)          // (his last squeak waits for the sound before it)
            compare(reader.basecamp.calls.filter(function (c) { return c.method === "playSound" && /^squeak/.test(c.args[0]) }).map(function (c) { return c.args[0] }), ["squeak1", "squeak2", "squeak3"], "he has no words, only these")
            for (var k = 0; k < 20; k++) { const last = room.musWord; room.musNews("let"); verify(room.musWord !== last, "never the same twice running") }
            room.catHush()
            until(function () { return room.hunt === 0 }, 12, "the hunt is over"); verify(!room.kitty.game && !room.kitty.tour, "her own cat again")
            compare(room.musDo.w, 0); verify(m.wait > 100, "and not again at once: " + m.wait)
        }
        // While the core is still at a footstep, the next footstep is left out, but the mouse is heard after it.
        function test_a_squeak_is_not_lost_behind_a_footstep() {
            var reader = install({}), lib = openRoom(reader).lib
            tryVerify(function () { return !lib.soundAsked }, 3000)
            reader.basecamp.calls = []
            lib.playSound("step1"); lib.playSound("step2"); lib.playSound("squeak1")
            function heard() { return reader.basecamp.calls.filter(function (c) { return c.method === "playSound" }).map(function (c) { return c.args[0] }).join() }
            tryCompare(lib, "soundNext", null, 3000)
            tryVerify(function () { return heard() === "step1,squeak1" }, 3000, heard())
        }
        // your eyes go to him when he puts his nose out, and back; a step or a look of your own ends it at once
        function test_your_eyes_go_to_the_mouse() {
            var room = openRoom(install({})), m = room.mus
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam"); room.waiting = 0
            function run(seconds) { for (var t = 0; t < seconds; t += 0.02) room.step(0.02) }
            function off() { var a = Math.atan2(-(m.x - room.me.x), -(m.z - room.me.z)) - room.me.yaw; return Math.abs(Math.atan2(Math.sin(a), Math.cos(a))) }
            function comes(yaw) { RoomLogic.catPut(room.kitty, "seat", "lie", 9999); room.glanceOff(); m.do = "home"; m.wait = 0; room.me.x = 0.3; room.me.z = 0.9; room.me.yaw = yaw; room.me.pitch = -0.1; room.idleT = 2; room.step(0.02); compare(m.do, "peek"); m.stay = 99 }
            comes(-0.6)
            run(2)
            verify(off() < 0.05, "on him: " + off())
            verify(room.glanceFov > 0 && room.glanceFov < room.eyes, "and closer")
            run(6)
            verify(!room.glance && room.glanceFov === 0, "over in a few seconds")
            fuzzyCompare(room.me.yaw, -0.6, 0.02, "and back where you looked"); fuzzyCompare(room.me.pitch, -0.1, 0.02)
            comes(-0.6); run(1)
            room.me.yaw += 0.1; var mine = room.me.yaw
            run(1)
            verify(!room.glance && room.glanceFov === 0); compare(room.me.yaw, mine, "a look of your own is left alone")
            comes(-0.6); room.held.fwd = true; run(5); room.held.fwd = false
            verify(!room.glance, "nor are you stopped on your way"); fuzzyCompare(room.me.yaw, -0.6, 0.001)
        }
        // your own business with her comes first: she leaves him, and he runs home
        function test_the_mouse_gives_way_to_you() {
            var room = openRoom(install({})), m = room.mus
            tryCompare(room, "fade", 1, 5000); room.setMode("roam"); room.waiting = 0
            RoomLogic.catPut(room.kitty, "mid", "sit", 9999); room.me.x = 1.2; room.me.z = 1.6; m.wait = 0
            tryVerify(function () { return room.hunt === 7 }, 15000, "she has seen him")
            room.endHunt()
            compare(room.hunt, 0); compare(room.kitty.mode, "rest"); verify(!room.kitty.game)
            tryCompare(m, "do", "home", 8000)
        }
        function test_the_computer_fetches_from_the_internet_archive() {
            var files = {}
            files["walden00thor"] = { title: "Walden", pdf: { base64: Qt.btoa("%PDF-1.4\n% Walden, a scan\n%%EOF\n"), size: 48200000 } }
            files["waldenepub"] = { title: "Walden, read by machine", epub: { base64: Qt.btoa("PK the text of a scan"), size: 1200000 } }
            files["printing1910"] = { error: "This book is lending-only on the Internet Archive, so it cannot be downloaded." }
            var reader = install({ archiveFiles: files, iaSearchRows: [
                { id: "walden00thor", title: "Walden", authors: "Thoreau, Henry David", year: 1854, language: "eng", downloads: 9 },
                { id: "waldenepub", title: "Walden, read by machine", authors: "Thoreau, Henry David", year: 1897, language: "eng", downloads: 1 },
                { id: "printing1910", title: "A later printing", authors: "Thoreau, Henry David", year: 1910, language: "eng", downloads: 3 }] })
            var room = openRoom(reader), lib = reader.shelf.library, pc = findChild(room, "pc"), oldest = String(new Date().getFullYear() - 96)
            function asked(method) { return reader.basecamp.calls.filter(function (c) { return c.method === method }) }
            function search(words, found) {
                findChild(room, "pc.search").text = words
                press(settled(findChild(room, "pc.searchButton"), "Search"), "Search")
                tryCompare(room, "pcStatus", found, 5000)
            }
            tryVerify(function () { return lib.storageState === "running" }, 5000)
            // the desk's card names it as a way of its own, and from there the computer opens on its tab
            var desk = findChild(room, "desk.card")
            verify(desk.ways.some(function (w) { return w.key === "archive" }), "a way of its own on the desk's card")
            desk.take("archive")
            compare(room.panel, "pc"); compare(room.pcTab, "archive")
            tryCompare(pc, "opacity", 1, 3000)
            verify(saying(pc).indexOf("sent to archive.org") >= 0 && saying(pc).indexOf(oldest + " or earlier") >= 0, saying(pc))

            search("walden", "2 books found.")
            compare(asked("iaSearch").length, 1); compare(asked("iaSearch")[0].args[0], "walden")
            compare(asked("freeCatalogSearch").length, 0, "Gutenberg's list is not what is searched here")
            var row = found(room, 0)
            verify(saying(row).indexOf("Walden") >= 0 && saying(row).indexOf("1854") >= 0 && saying(row).indexOf("Gutenberg") < 0, saying(row))
            // under Gutenberg's tab the Archive's finds are not there; back again, they are
            press(findChild(room, "pc.tab.books"), "Gutenberg's tab")
            compare(room.pcTab, "books")
            tryVerify(function () { return saying(found(room, 0)).indexOf("Meditations") >= 0 }, 3000, "Gutenberg's own few, and none of the Archive's finds")
            verify(saying(pc).indexOf("never sent to Project Gutenberg") >= 0 && findChild(room, "pc.picks").visible, saying(pc))
            press(findChild(room, "pc.tab.archive"), "the Archive's tab")
            tryVerify(function () { return saying(found(room, 0)).indexOf("Walden") >= 0 && !findChild(room, "pc.picks").visible }, 3000, "its finds again")
            found(room, 1)

            // one that can be had: the room says what is coming, then fetches it; a scan carries its warning to the last step
            reader.basecamp.holdFreeBookCalls = true
            press(found(room, 0), "Walden")
            tryCompare(room, "pcStage", "fetching", 5000)
            verify(room.pcStatus.indexOf("from the Internet Archive: PDF, 48.2 MB. A scan this large") >= 0, room.pcStatus)
            reader.basecamp.holdFreeBookCalls = false; reader.basecamp.flushFreeBookCalls()
            tryCompare(room, "pcStage", "ready", 8000)
            compare(asked("fetchArchiveToDir").length, 1); compare(asked("fetchArchiveToDir")[0].args, ["walden00thor", "auto"])
            var note = findChild(room, "pc.note"), share = settled(findChild(room, "pc.share"), "Put it on Your Shelf")
            verify(note.text.indexOf("first published in " + oldest + " or earlier") >= 0 && note.text.indexOf("read by machine") < 0, note.text)
            verify(share.mapToItem(bench, 0, share.height).y <= note.mapToItem(bench, 0, 0).y, "the button is in view, above the note")
            verify(saying(pc).indexOf("from Internet Archive") >= 0, saying(pc))
            press(settled(share, "Put it on Your Shelf"), "Put it on Your Shelf")
            tryCompare(room, "pcStage", "done", 15000)
            tryVerify(function () { return room.mine.some(function (b) { return b && b.title === "Walden" }) }, 3000, "it stands on Your Shelf")

            // an EPUB made from a scan says so too; let go, it leaves no stage behind
            press(settled(findChild(room, "pc.again"), "Find another"), "Find another")
            press(found(room, 1), "the one read by machine")
            tryCompare(room, "pcStage", "ready", 8000)
            verify(room.pcStatus === "" && note.text.indexOf("can be wrong") >= 0 && note.text.indexOf("read by machine") >= 0, note.text)
            press(settled(findChild(room, "pc.drop"), "Discard it"), "Discard it")
            compare(room.pcStage, "")

            // one that cannot be had says why, and nothing is fetched for it
            search("printing", "1 book found.")
            press(found(room, 0), "the later printing")
            tryVerify(function () { return room.pcStatus.indexOf("lending-only") >= 0 }, 5000, room.pcStatus)
            compare(room.pcStage, ""); compare(asked("fetchArchiveToDir").length, 2)
        }

        // Gutenberg's tab works as before: its list is searched on this machine, and its books carry no scan's warning.
        function test_the_computer_fetches_from_gutenberg() {
            var reader = install({ freeCatalogRows: [{ id: 205, title: "Walden, and On The Duty Of Civil Disobedience", authors: "Thoreau, Henry David", language: "en", issued: "1995-01-01" }],
                                   gutenbergFiles: { "205": { base64: Qt.btoa("PK a book"), filename: "pg205.epub" } } })
            var room = openRoom(reader), lib = reader.shelf.library, pc = findChild(room, "pc")
            function asked(method) { return reader.basecamp.calls.filter(function (c) { return c.method === method }) }
            tryVerify(function () { return lib.storageState === "running" }, 5000)
            room.panel = "pc"
            tryCompare(pc, "opacity", 1, 3000)
            compare(room.pcTab, "books")
            findChild(room, "pc.search").text = "walden"
            press(findChild(room, "pc.searchButton"), "Search")
            tryCompare(room, "pcStatus", "1 book found.", 5000)
            compare(asked("iaSearch").length, 0, "nothing is asked of the Archive from here")
            verify(saying(found(room, 0)).indexOf("on Gutenberg since 1995") >= 0, saying(found(room, 0)))
            press(found(room, 0), "Walden")
            tryCompare(room, "pcStage", "ready", 8000)
            compare(asked("iaFiles").length, 0); compare(asked("fetchGutenbergToDir").length, 1); compare(asked("fetchGutenbergToDir")[0].args, ["205"])
            verify(findChild(room, "pc.note").text.indexOf("can be wrong") < 0 && saying(pc).indexOf("from Project Gutenberg") >= 0, saying(pc))
        }

        // Papers are found by title or author, or named by their DOI. A search is one question to OpenAlex, which counts
        // them; a DOI is a lookup, which it does not. What is found is fetched from its open copy. A paper with no open
        // copy says so and shows where it lives; a day's searches used up, or a core from before the search, say what
        // still works.
        function test_the_computer_finds_papers_by_name_or_by_doi() {
            var papers = {}, files = {}
            papers["10.48550/arxiv.1703.00536"] = { doi: "10.48550/arxiv.1703.00536", title: "The Loopix Anonymity System", authors: "Ania M. Piotrowska, Jamie Hayes, Tariq Elahi et al.", year: 2017, isOa: true,
                                                    pdfUrls: ["https://arxiv.example.org/pdf/1703.00536"], landingUrl: "https://arxiv.example.org/abs/1703.00536" }
            papers["10.1000/closed"] = { doi: "10.1000/closed", title: "A Loopix nobody may read", authors: "Shut, A.", year: 2019, isOa: false, pdfUrls: [], landingUrl: "https://journal.example.org/closed" }
            files["https://arxiv.example.org/pdf/1703.00536"] = { base64: Qt.btoa("%PDF-1.4\n% Loopix\n%%EOF\n"), filename: "loopix.pdf" }
            var refused = "This site does not let programs download its papers. Open the paper's own page in a browser."
            papers["10.1000/two"] = { doi: "10.1000/two", title: "Mixnets in two places", authors: "Twice, B.", year: 2021, isOa: true,
                                      pdfUrls: ["https://publisher.example.org/two.pdf", "https://repository.example.org/two.pdf"], landingUrl: "https://publisher.example.org/two" }
            papers["10.1000/shut"] = { doi: "10.1000/shut", title: "Mixnets behind a door", authors: "Door, C.", year: 2022, isOa: true,
                                       pdfUrls: ["https://publisher.example.org/shut.pdf"], landingUrl: "https://publisher.example.org/shut" }
            files["https://publisher.example.org/two.pdf"] = { error: refused }
            files["https://publisher.example.org/shut.pdf"] = { error: refused }
            files["https://repository.example.org/two.pdf"] = { base64: Qt.btoa("%PDF-1.4\n% two\n%%EOF\n"), filename: "two.pdf" }
            var reader = install({ openAccessDois: papers, pdfUrlFiles: files })
            var room = openRoom(reader), lib = reader.shelf.library, pc = findChild(room, "pc")
            function asked(method) { return reader.basecamp.calls.filter(function (c) { return c.method === method }) }
            function search(words, found) {
                findChild(room, "pc.search").text = words
                press(settled(findChild(room, "pc.searchButton"), "Search"), "Search")
                tryCompare(room, "pcStatus", found, 5000)
            }
            tryVerify(function () { return lib.storageState === "running" }, 5000)
            findChild(room, "desk.card").take("doi")
            compare(room.panel, "pc"); compare(room.pcTab, "doi")
            tryCompare(pc, "opacity", 1, 3000)
            verify(saying(pc).indexOf("goes to OpenAlex") >= 0, saying(pc))
            press(findChild(room, "pc.searchButton"), "Search, with nothing typed")
            compare(room.pcStatus, "Type a title, an author or a DOI."); compare(asked("openAccessSearch").length, 0)

            // by name: one question, and what it brings is enough to fetch the paper
            search("loopix", "1 paper found.")
            compare(asked("openAccessSearch").length, 1); compare(asked("openAccessSearch")[0].args, ["loopix", "20"])
            var row = found(room, 0)
            verify(saying(row).indexOf("The Loopix Anonymity System") >= 0 && saying(row).indexOf("2017") >= 0 && !findChild(room, "pc.picks").visible, saying(row))
            press(row, "the paper")
            tryCompare(room, "pcStage", "ready", 8000)
            compare(asked("openAccessByDoi").length, 0)
            compare(asked("fetchPdfUrlToDir").length, 1); compare(asked("fetchPdfUrlToDir")[0].args[0], "https://arxiv.example.org/pdf/1703.00536")
            verify(findChild(room, "pc.note").text.indexOf("can be wrong") < 0 && saying(pc).indexOf("from OpenAlex (open access)") >= 0, saying(pc))
            compare(findChild(room, "pc.title").text, "The Loopix Anonymity System")
            press(settled(findChild(room, "pc.drop"), "Discard it"), "Discard it")
            compare(room.pcStage, "")

            // by DOI, however it is written: looked up, not searched for
            search("https://doi.org/10.48550/arXiv.1703.00536", "1 paper found.")
            compare(asked("openAccessSearch").length, 1); compare(asked("openAccessByDoi").length, 1)
            verify(saying(found(room, 0)).indexOf("The Loopix Anonymity System") >= 0)
            // one that is not free to read: said, with the page it lives on, and nothing to fetch
            search("10.1000/closed", "No free copy of this paper was found.")
            var landing = findChild(room, "pc.landing")
            verify(landing.visible && landing.text === "https://journal.example.org/closed", landing.text)
            tryVerify(function () { return !findChild(room, "pc.row.0") }, 3000, "nothing to fetch")
            search("10.1000/unknown", "No paper with this DOI was found.")
            verify(!landing.visible)

            // a publisher that turns programs away: the paper's next open copy is tried; with none left it is said, in
            // those words, with the paper's own page to open in a browser, and the list stays to pick another from
            function line(title) {
                var n = found(room, 0) && saying(found(room, 0)).indexOf(title) >= 0 ? 0 : 1
                verify(saying(found(room, n)).indexOf(title) >= 0, title)
                return found(room, n)
            }
            search("mixnets", "2 papers found.")
            var before = asked("fetchPdfUrlToDir").length
            press(line("Mixnets in two places"), "the paper with two copies")
            tryCompare(room, "pcStage", "ready", 8000)
            compare(asked("fetchPdfUrlToDir").slice(before).map(function (c) { return c.args[0] }), ["https://publisher.example.org/two.pdf", "https://repository.example.org/two.pdf"])
            press(settled(findChild(room, "pc.drop"), "Discard it"), "Discard it")
            press(line("Mixnets behind a door"), "the paper whose only copy is refused")
            tryCompare(room, "pcStatus", refused, 8000)
            compare(room.pcStage, "")
            verify(landing.visible && landing.text === "https://publisher.example.org/shut", landing.text)
            line("Mixnets in two places")

            // the day's searches used up, as OpenAlex's own words say it; and a core from before the search by name
            reader.basecamp.paperSearchError = "OpenAlex gives each network about 100 free searches a day, and today's are used up. A paper can still be looked up by its DOI."
            search("loopix", reader.basecamp.paperSearchError)
            reader.basecamp.paperSearchError = ""; reader.basecamp.paperSearch = false
            search("loopix", "Searching papers by name needs a newer Parallel Shelf. A paper's DOI still works.")
            search("doi:10.48550/arxiv.1703.00536", "1 paper found.")
        }

        // Until you search, each source shows a few books or papers to start with. They come with the app, so showing
        // them asks nobody anything. One click fetches one, each by its own source's way; a search takes their place,
        // and the emptied search field brings them back.
        function test_the_computer_recommends_a_few_to_start_with() {
            var papers = {}, files = {}, scans = {}
            papers["10.48550/arxiv.1703.00536"] = { doi: "10.48550/arxiv.1703.00536", title: "The Loopix Anonymity System", authors: "Ania M. Piotrowska et al.", year: 2017, isOa: true,
                                                    pdfUrls: ["https://arxiv.example.org/pdf/1703.00536"], landingUrl: "https://arxiv.example.org/abs/1703.00536" }
            files["https://arxiv.example.org/pdf/1703.00536"] = { base64: Qt.btoa("%PDF-1.4\n% Loopix\n%%EOF\n"), filename: "loopix.pdf" }
            scans["onoriginofspec00darw"] = { title: "On the origin of species", epub: { base64: Qt.btoa("PK the text of a scan"), size: 3300000 } }
            var reader = install({ openAccessDois: papers, pdfUrlFiles: files, archiveFiles: scans, gutenbergFiles: { "2680": { base64: Qt.btoa("PK a book"), filename: "pg2680.epub" } },
                                   freeCatalogRows: [{ id: 205, title: "Walden, and On The Duty Of Civil Disobedience", authors: "Thoreau, Henry David", language: "en", issued: "1995-01-01" }] })
            var room = openRoom(reader), lib = reader.shelf.library, pc = findChild(room, "pc"), picks = findChild(room, "pc.picks")
            var outward = ["freeCatalogUpdate", "freeCatalogSearch", "fetchGutenbergToDir", "iaSearch", "iaFiles", "fetchArchiveToDir", "openAccessSearch", "openAccessByDoi", "fetchPdfUrlToDir"]
            function asked() { return reader.basecamp.calls.filter(function (c) { return outward.indexOf(c.method) >= 0 }).map(function (c) { return c.method + " " + c.args[0] }) }
            function first(title) { tryVerify(function () { return saying(found(room, 0)).indexOf(title) >= 0 }, 3000, title); return found(room, 0) }
            function letGo() { tryCompare(room, "pcStage", "ready", 8000); press(settled(findChild(room, "pc.drop"), "Discard it"), "Discard it"); compare(room.pcStage, "") }
            tryVerify(function () { return lib.storageState === "running" }, 5000)
            // every source has its few, and each of them names what the app needs to fetch it
            var tabs = ["books", "archive", "doi"]
            tabs.forEach(function (tab) {
                var few = room.pcSources[tab].picks
                verify(few.length === 12, tab + " has " + few.length)
                few.forEach(function (b) {
                    verify(!!b.title && !!b.authors && (tab === "doi" ? /^10\.\d{4,9}\/\S+$/.test(b.doi) && b.doi === b.doi.toLowerCase() : tab === "archive" ? /^[A-Za-z0-9._-]{1,100}$/.test(b.id) : b.id > 0), tab + ": " + JSON.stringify(b))
                })
            })
            room.panel = "pc"
            tryCompare(pc, "opacity", 1, 3000)
            verify(picks.visible, "the few to start with")
            first("Meditations")
            compare(asked(), [], "showing them asks nobody anything")

            // Gutenberg's: fetched by its number, so its whole list is not needed for one
            press(first("Meditations"), "Meditations")
            letGo()
            compare(asked(), ["fetchGutenbergToDir 2680"])
            // the Archive's: asked how large first, then fetched
            press(findChild(room, "pc.tab.archive"), "the Archive's tab")
            press(first("On the Origin of Species"), "the Origin of Species")
            letGo()
            compare(asked().slice(1), ["iaFiles onoriginofspec00darw", "fetchArchiveToDir onoriginofspec00darw"])
            // a paper: looked up by its DOI, which is not counted, then fetched from its open copy
            press(findChild(room, "pc.tab.doi"), "the papers' tab")
            press(first("The Loopix Anonymity System"), "Loopix")
            letGo()
            compare(asked().slice(3), ["openAccessByDoi 10.48550/arxiv.1703.00536", "fetchPdfUrlToDir https://arxiv.example.org/pdf/1703.00536"])

            // a search takes their place, and the emptied field brings them back
            press(findChild(room, "pc.tab.books"), "Gutenberg's tab")
            first("Meditations")
            findChild(room, "pc.search").text = "walden"
            press(settled(findChild(room, "pc.searchButton"), "Search"), "Search")
            tryCompare(room, "pcStatus", "1 book found.", 5000)
            verify(!picks.visible && saying(first("Walden")).indexOf("on Gutenberg since 1995") >= 0)
            findChild(room, "pc.search").text = ""
            tryVerify(function () { return picks.visible }, 3000)
            first("Meditations")
            compare(room.pcStatus, "")
        }

        // On a low screen the source's name and description give their room to the list, so that its first lines and its
        // paging show without scrolling; on a taller one both are back. The search stands in the bar over it all, beside the sources. And what
        // to do with a fetched book stays at the foot of the screen, however low: it is never out of sight.
        function test_a_low_screen_of_the_computer_still_shows_the_list() {
            var reader = install({ gutenbergFiles: { "2680": { base64: Qt.btoa("PK a book"), filename: "pg2680.epub" } } })
            var room = openRoom(reader), pc = findChild(room, "pc"), name = findChild(room, "pc.name"), about = findChild(room, "pc.about"), note = findChild(room, "pc.note")
            var tabs = ["books", "archive", "doi"]
            // the bar: the sources, the search, its button and the way out, side by side on one line, none over the next
            function bar(when) {
                settled(findChild(room, "pc.searchButton"), "Search")
                var line = ["pc.tab.books", "pc.tab.archive", "pc.tab.doi", "pc.search", "pc.searchButton", "pc.close"].map(function (n) { return findChild(room, n) })
                line.forEach(function (item, k) {
                    function at(x, y) { return item.mapToItem(pc, x, y) }
                    tryVerify(function () { return item.visible && Math.abs(at(0, item.height / 2).y - line[0].mapToItem(pc, 0, line[0].height / 2).y) < 2 }, 1000, when + ": " + item.objectName + " on the line")
                    if (k > 0) tryVerify(function () { return at(0, 0).x >= line[k - 1].mapToItem(pc, line[k - 1].width, 0).x - 1 }, 1000, when + ": " + item.objectName + " after " + line[k - 1].objectName)
                })
                verify(line[3].width >= 90, when + ": room to type, " + line[3].width)
                verify(line[5].mapToItem(pc, line[5].width, 0).x <= pc.width - 16, when + ": the way out is on the glass")
            }
            tryVerify(function () { return reader.shelf.library.storageState === "running" }, 5000)
            room.width = 900; room.height = 560
            room.panel = "pc"
            tryCompare(pc, "opacity", 1, 3000)
            tryVerify(function () { return pc.low && !name.visible && !about.visible }, 3000, "a low glass: " + pc.height)
            for (var i = 0; i < tabs.length; i++) {
                room.pcTab = tabs[i]
                var second = found(room, 1)
                tryVerify(function () { return second.mapToItem(pc, 0, second.height).y <= note.mapToItem(pc, 0, 0).y }, 3000,
                          tabs[i] + ": the second line ends at " + second.mapToItem(pc, 0, second.height).y + ", the foot line starts at " + note.mapToItem(pc, 0, 0).y)
                bar(tabs[i])
                var paging = settled(findChild(room, "pc.paging"), "the paging")
                verify(paging.visible && paging.parent.mapToItem(pc, 0, paging.parent.height).y <= note.mapToItem(pc, 0, 0).y,
                       tabs[i] + ": the paging shows whole, it ends at " + paging.parent.mapToItem(pc, 0, paging.parent.height).y + " and the foot line starts at " + note.mapToItem(pc, 0, 0).y)
            }
            // a fetched book: both buttons stand over the foot line, in sight, though the page itself has to scroll
            room.pcTab = "books"
            press(found(room, 0), "Meditations")
            tryCompare(room, "pcStage", "ready", 8000)
            var share = settled(findChild(room, "pc.share"), "Put it on Your Shelf"), drop = findChild(room, "pc.drop")
            tryVerify(function () { return share.mapToItem(pc, 0, share.height).y <= note.mapToItem(pc, 0, 0).y && share.mapToItem(pc, 0, 0).y > pc.height / 2 }, 3000,
                      "the button from " + share.mapToItem(pc, 0, 0).y + " to " + share.mapToItem(pc, 0, share.height).y + ", the foot line from " + note.mapToItem(pc, 0, 0).y + ", the glass " + pc.height)
            verify(drop.visible && Math.abs(drop.mapToItem(pc, 0, 0).y - share.mapToItem(pc, 0, 0).y) < 2, "Discard it beside it")
            press(settled(drop, "Discard it"), "Discard it")
            compare(room.pcStage, "")
            room.width = 1200; room.height = 760
            tryVerify(function () { return !pc.low && name.visible && about.visible }, 3000, "a tall glass: " + pc.height)
            bar("on a tall glass")
        }

        function test_a_cover_that_comes_late_is_shown() {
            var reader = install(), room = openRoom(reader), asked = 0
            reader.shelf.shownOthers = [{ cid: "zDvLate", title: "Late", filename: "late.pdf", size: 5, kind: "book", cover: "zDvLateCover" }]
            room.panel = "shelves"
            var screen = find(room, "others.cover")
            while (screen && screen.coverAsk === undefined) screen = screen.parent
            screen.chosen = reader.shelf.shownOthers[0]
            tryVerify(function () { return screen.picked && screen.picked.cid === "zDvLate" }, 3000)
            wait(100)
            asked = screen.coverAsk
            reader.shelf.library.catalogCoverReady("zDvOtherCover")
            compare(screen.coverAsk, asked)
            reader.shelf.library.catalogCoverReady("zDvLateCover")
            compare(screen.coverAsk, asked + 1)
        }

        // The shelf has the picture already: it stands beside the list at once, and does not blink when the large one is there.
        function test_the_cover_beside_the_list_does_not_blink() {
            var reader = install({ sandboxImagesEnabled: true }), room = openRoom(reader)
            painted.requestPaint(); tryVerify(function () { return painted.done }, 3000)
            var thumb = painted.toDataURL("image/jpeg").replace(/^data:image\/jpeg;base64,/, "")
            verify(Catalog.cleanInlineCover(thumb), "a small cover")
            var books = [0, 1].map(function (i) { return { cid: "zDvBlink" + i, title: "Blink " + i, filename: "b" + i + ".pdf", size: 5, kind: "book", coverPng: thumb } })
            reader.shelf.shownOthers = books
            room.panel = "shelves"
            var screen = find(room, "others.cover"), picture = find(room, "others.coverPicture"), changes = 0
            while (screen && screen.coverAsk === undefined) screen = screen.parent
            tryVerify(function () { return books.every(function (b) { return !!screen.covers[b.cid] }) }, 8000, "the covers on the shelf")
            screen.glance(books[0])
            verify(String(picture.source) !== "", "there at once")
            tryCompare(picture, "status", Image.Ready, 3000)
            picture.statusChanged.connect(function () { changes++ })
            tryVerify(function () { return !!screen.cover }, 3000, "the large one is there")
            wait(200)
            compare(changes, 0, "and nothing blinked")
        }

        // A cover that comes for a book in a shelf's list is loaded once. The book takes the cover's shape the moment it
        // is there, and fitting the picture to that must not ask for it again: Qt loads a picture anew when its fill mode
        // changes, so the mode never changes. (A narrow cover on a book whose cloth is the lowest of the four: there the
        // two shapes are furthest apart.)
        function test_a_cover_in_the_list_is_loaded_once() {
            var reader = install(), room = openRoom(reader)
            narrow.requestPaint(); tryVerify(function () { return narrow.done }, 3000)
            var books = []; for (var n = 0; n < 12; n++) books.push({ cid: "zDvOnce" + n, title: "Once " + n, filename: "o" + n + ".pdf", size: 5, kind: "book" })
            reader.shelf.shownOthers = books
            room.panel = "shelves"
            var cell = null
            tryVerify(function () { return !!find(room, "others.5") && !!find(room, "others.5").book }, 5000, "the books in the list")
            for (var i = 0; i < 12 && !cell; i++) { var c = find(room, "others." + i); if (c && c.book && ((c.number >> 3) % 4) === 0) cell = c }
            verify(!!cell, "a book whose cloth is the lowest of the four")
            var screen = cell; while (screen && screen.coversRev === undefined) screen = screen.parent
            var book = cell.book, shapes = []
            compare(book.shape, 0, "in cloth")
            var was = book.width + " x " + book.height
            book.shapeChanged.connect(function () { shapes.push(Math.round(book.shape * 100) / 100) })
            var covers = Object.assign({}, screen.covers); covers[cell.cid] = String(narrow.toDataURL("image/png")); screen.covers = covers; screen.coversRev++
            tryVerify(function () { return book.shape > 0 }, 3000, "the cover is there")
            wait(500)
            compare(JSON.stringify(shapes), "[0.6]", "its shape was set once, and never went back to cloth (in cloth it was " + was + ", now " + book.width + " x " + book.height + ")")
            fuzzyCompare(book.width / book.height, 90 / 150, 0.03, "and the book has the cover's shape")
        }

        function test_a_cover_settles_on_how_it_fits() {
            var room = openRoom(install())
            var picture = find(room, "others.coverPicture"), changes = 0
            verify(picture)
            picture.fillModeChanged.connect(function () { changes++ })
            picture.source = Qt.resolvedUrl("../../src/qml/shelf-icon.png")      // square: shown whole
            tryCompare(picture, "status", Image.Ready, 3000)
            var loads = 0
            picture.statusChanged.connect(function () { loads++ })
            wait(100)
            compare(loads, 0, "the picture is loaded once: fitting it does not ask for it again")
            compare(changes, 0, "and its fill mode never changes (Qt loads a picture anew when it does)")
            // The chosen book takes the shape of its cover: all of the picture is there, and no cloth beside it.
            verify(picture.width > 20 && picture.height > 20)
            fuzzyCompare(picture.width / picture.height, picture.sourceSize.width / picture.sourceSize.height, 0.02)
            verify(changes <= 2, "changed " + changes + " times")
            var settled = changes
            wait(300)
            compare(changes, settled, "and it stays")
        }

        function test_many_messages_change_the_board_once() {
            var ledger = install().shelf.library.ledger
            var changes = 0, bodies = []
            ledger.listChanged.connect(function () { changes++ })
            for (var i = 0; i < 40; i++) bodies.push(note("n" + i, "Wanted " + i, i))
            bodies.push("x".repeat(70000))
            compare(ledger.hear(bodies, true), 40)
            compare(ledger.list.length, 40)
            compare(changes, 1)
        }

        function note(secret, text, age, id) {
            var by = Qt.md5(Qt.md5(secret))
            return JSON.stringify({ kind: "book-request", v: 1, id: id || Qt.md5(by + "|" + text), by: by, text: text, at: Date.now() - age * 1000 })
        }

        function test_only_its_writer_can_change_or_take_down_a_note() {
            var ledger = install().shelf.library.ledger
            function down(secret, id) { return JSON.stringify({ kind: "book-request-done", v: 1, id: id, secret: Qt.md5(secret) }) }
            var real = note("ana", "The Machine Stops", 5), id = JSON.parse(real).id
            compare(ledger.hear([note("eve", "Junk", 1, id)]), 0, "not under the id of another note")
            ledger.hear([real])
            compare(ledger.list.length, 1)
            ledger.hear([down("eve", id), down("eve", Qt.md5("made up"))])
            compare(ledger.list.length, 1)
            compare(ledger.gone.length, 0, "a made-up one is not remembered")
            // Store sends the newest first: the note comes after its take-down.
            var late = note("ben", "Late", 9)
            ledger.hear([down("ana", id), down("ben", JSON.parse(late).id), late], true)
            compare(ledger.list.length, 0)
            ledger.hear([real, late], true)
            compare(ledger.list.length, 0, "and they stay down")

            // Someone who floods the board fills only a part of it: 20 a minute, and one came already.
            var many = []
            for (var i = 0; i < 100; i++) many.push(note("eve" + i, "Flood " + i, i))
            ledger.hear(many)
            compare(ledger.list.length, ledger.liveMax - 1)
        }

        // In a low window the notes board and Bagira's question are as tall as the window. The room's name, the menu's row
        // of places and the status line step aside for them: no name half behind the card's edge, no "Esc" cut through,
        // and nothing of the row under the card (its Close stood on "Walk around": one press did both). Shut, or in a
        // window with the height, all three are there.
        function test_the_two_halves_of_the_bottom_line_never_meet() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            var status = find(room, "statusLine"), keys = find(room, "keysHint"), where = find(room, "whereAmI")
            room.mode = "roam"
            try {
                for (var serbian of [false, true]) for (var w of [1440, 1100, 900, 760, 660]) for (var party of [false, true]) {
                    Lang.serbian = serbian; room.width = w; room.height = 480; room.party = party
                    wait(60)
                    if (!status.visible || !keys.visible) continue
                    verify(status.x + status.width + 12 <= keys.x, w + (serbian ? " Serbian" : "") + (party ? " party" : "") + ": '" + where.text + "' ends at " + Math.round(status.x + status.width) + ", the keys begin at " + Math.round(keys.x))
                    verify(where.text.length > 3, "it still says where you are")
                }
                Lang.serbian = false; room.party = false; room.width = 1440; wait(60)
                verify(where.text.indexOf("parallel-shelf / ") === 0, "with the room for it, in full: " + where.text)
            } finally { Lang.serbian = false; room.party = false }
        }
        function test_a_card_as_tall_as_the_window_has_the_window_to_itself_data() {
            return [{ tag: "requests", panel: "requests", card: "notes" }, { tag: "favourite", panel: "favourite", card: "favourite" }]
        }
        function test_a_card_as_tall_as_the_window_has_the_window_to_itself(which) {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            room.forceActiveFocus()
            var name = find(room, "roomName"), nav = find(room, "roomNav"), status = find(room, "statusLine"), keys = find(room, "keysHint"), card = find(room, which.card), close = find(room, which.card + ".close")
            verify(name && nav && status && keys && card && close)
            function over(it) {                                     // does the card lie on it?
                var c = inSight(room, card), q = inSight(room, it)
                return !!c && !!q && !(q.r <= c.x || c.r <= q.x || q.b <= c.y || c.b <= q.y)
            }
            for (var size of [{ w: 1440, h: 860 }, { w: 1100, h: 720 }]) {
                room.width = size.w; room.height = size.h
                room.go("desk")
                tryCompare(room, "panel", "desk", 8000)
                room.panel = which.panel
                tryVerify(function () { return card.opacity === 1 }, 4000)
                wait(420)
                compare(room.mode, "menu")
                for (var it of [name, nav, status, keys])
                    verify(it.visible && it.opacity === 1 && !over(it), "a window with the height, " + size.w + "x" + size.h + ": '" + it.objectName + "' is there and the card not on it: " + it.visible + " " + it.opacity + " " + JSON.stringify(inSight(room, it)) + " card " + JSON.stringify(inSight(room, card)))
                verify(nav.enabled)
            }
            room.width = 900; room.height = 560
            tryVerify(function () { return !name.visible && !nav.visible && !status.visible && !keys.visible }, 3000, "in a low window they make way")
            compare(nav.enabled, false, "and the row of places takes no press meanwhile")
            verify(inSight(room, card).y < 48, "the card reaches up over where they stood")
            // its Close shuts the card and nothing else: you are still in the menu, at the desk
            pressAt(close)
            compare(room.panel, "", "Close")
            wait(150)
            compare([room.mode, room.at], ["roam", ""], "you are free to walk, and nothing behind it was pressed")
            keyClick(Qt.Key_Escape); compare([room.mode, room.at], ["menu", "door"])
            tryVerify(function () { return name.visible && nav.visible && nav.enabled && status.visible && keys.visible && name.opacity === 1 && nav.opacity === 1 }, 3000, "in the menu they are back")
            pressAt(find(room, "nav.desk"))
            tryCompare(room, "panel", "desk", 8000, "and the row works again")
        }

        // A treat flies where you look: to her when you look at her, else to that place; she fetches it there.
        function test_a_treat_flies_where_you_look() {
            var room = openRoom(install())
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            var me = room.me, cat = room.kitty
            function run(seconds, until) {
                for (var t = 0; t < seconds && !(until && until()); t += 1 / 60) room.step(1 / 60)
                return !until || until()
            }
            function toss(look) {
                // (up on something she may rest for two minutes, and then choose another high place: she is
                // hurried on until she is down)
                verify(run(240, function () { if (cat.mode === "rest" && cat.y > 0) cat.wait = 0; return cat.mode === "rest" && cat.y === 0 }), "she is on the floor")
                room.fedAt = -999
                room.feedCat()
                compare(room.meal, 1)
                verify(run(3, function () { me.x = 0; me.z = 0.4; look(); return room.meal === 2 }), "out of the hand")
                verify(run(4, function () { return room.bit.still || room.meal !== 2 }), "it comes to rest")
                return [room.bit.x, room.bit.z]
            }
            function ends(why) {
                verify(run(40, function () { return room.meal === 0 }), why)
                verify(!cat.tour && !cat.fast && !cat.hurry && !room.mealOwed, "nothing is left set")
            }
            function off(at, x, z) { return Math.hypot(at[0] - x, at[1] - z) }

            var at = toss(function () { me.yaw = Math.PI; me.pitch = -Math.atan2(1.45, 1.2) })       // the floor by the door
            verify(off(at, 0, 1.6) < 0.5, "where you look: " + at)
            ends("she eats it there")

            at = toss(function () {
                me.yaw = Math.atan2(me.x - cat.x, me.z - cat.z)
                me.pitch = Math.atan2(cat.y + 0.2 - 1.45, Math.hypot(cat.x - me.x, cat.z - me.z))
            })
            verify(off(at, cat.x, cat.z) < 0.6 || room.meal > 2, "to her: " + at + " she is at " + [cat.x, cat.z])
            ends("she eats it")

            at = toss(function () { me.yaw = Math.PI; me.pitch = 1.3 })                              // the ceiling
            verify(at[1] > 1.8, "at the foot of the wall: " + at)
            ends("the meal is over all the same")

            // It has rolled where she cannot go.
            toss(function () { me.yaw = Math.PI; me.pitch = -0.9 })
            if (room.meal === 2) { room.bit.x = 2.2; room.bit.z = 0.9 } else skip("she had set off already")
            ends("and she leaves it there")
        }

        // What she says stays written until the voice has finished saying it, however long the voice takes;
        // and the voice is given her name as it is said, and none of her own sounds.
        function test_a_line_waits_for_the_voice() {
            var reader = install({ voiceBusy: true })
            var room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            function run(seconds) { for (var t = 0; t < seconds; t += 0.05) room.step(0.05) }
            room.catTalks(["Mrr. I am Bagira.", "Two."])
            tryVerify(function () { run(0.5); return room.catSaid === "Mrr. I am Bagira." }, 8000)
            compare(reader.basecamp.wordsSpoken[reader.basecamp.wordsSpoken.length - 1], "I am Bagheera.")
            room.catAloud("Rakija? You have had five rakijas."); compare(reader.basecamp.wordsSpoken[reader.basecamp.wordsSpoken.length - 1], "Rakiya? You have had five rakiyas.")
            tryVerify(function () { run(0.3); return room.voiceHeard }, 3000)
            run(room.lineSecs(room.catSaid) + 1.5); wait(60); run(0.5)
            compare(room.catSaid, "Mrr. I am Bagira.", "the voice is still on it")
            reader.basecamp.voiceBusy = false
            tryVerify(function () { run(0.2); return room.catSaid === "Two." }, 3000)
            // A core that cannot say whether the voice is talking: the line keeps its own time.
            tryVerify(function () { run(0.3); return room.catLine < 0 }, 4000)
            var old = install({ oldCore: true })
            var other = openRoom(old)
            tryCompare(other, "fade", 1, 5000)
            other.visible = false
            other.setMode("roam")
            other.catTalks(["One."])
            tryVerify(function () { for (var t = 0; t < 0.5; t += 0.05) other.step(0.05); return other.catSaid === "One." }, 8000)
            for (var k = 0; k < (other.lineSecs("One.") + 0.5) / 0.05; k++) other.step(0.05)
            compare(other.catLine, -1, "said, and over, in the time the words take")
        }

        // Minus and plus make the view turn slower and faster: nine steps, said as you change it, kept by the Shelf,
        // and no key of the easel or of a card is taken for it.
        // Before the first click the room has no keyboard in Basecamp: the window hears its keys for it. The doorway's
        // new keys and the two for the look speed are among them, and mean there what they mean when the room hears them itself.
        function test_the_menu_keys_and_the_look_speed_are_heard_before_the_first_click() {
            var reader = install({}), room = openRoom(reader), lib = reader.shelf.library, studio = find(room, "studio")
            tryCompare(room, "fade", 1, 5000)
            reader.width = bench.width - 40; mouseMove(bench, bench.width - 10, 10); wait(50)          // (the test before may have left the pointer over the room)
            room.forceActiveFocus(); room.keysReal = false; room.pointerCame = false
            verify(room.lending && room.heard, "nobody has clicked yet, and the room is to be seen")
            ;["T", "G", "D", "B", "L", "M", "-", "+", "="].forEach(function (k) { var it = findChild(room, "lent." + k); verify(it && it.on, "the window hears " + k + " for the room") })
            lib.lookStep = 0
            keyClick(Qt.Key_L)                                 // a real key, in a room that is to be seen
            tryCompare(room, "panel", "studio", 15000, "L: to the easel, and the studio opens")
            tryCompare(studio, "open", "learn", 3000, "with the lessons out")
            room.panel = ""; room.setMode("roam"); room.keysReal = false; room.pointerCame = false
            tryVerify(function () { return room.lending }, 3000)
            room.keyLent(Qt.Key_Plus, "+"); compare(room.lookStep, 1, "plus, heard by the window")
            room.keyLent(Qt.Key_Equal, "="); compare(room.lookStep, 2, "and the key it shares on most keyboards")
            room.keyLent(Qt.Key_Minus, "-"); compare(room.lookStep, 1, "minus")
            lib.lookStep = 0
        }

        function test_minus_and_plus_set_how_fast_you_look_around() {
            var reader = install({}), room = openRoom(reader), lib = reader.shelf.library, looker = find(room, "looker")
            tryCompare(room, "fade", 1, 5000)
            var press = function (key, text) { var e = { key: key, text: text, modifiers: 0, isAutoRepeat: false, accepted: false }; room.key(e); return e.accepted }
            lib.lookStep = 0                                   // (the Shelf keeps it: whatever an earlier run left)
            compare(room.lookStep, 0); compare(room.lookPace, 1)
            verify(!press(Qt.Key_Minus, "-"), "in the doorway the keys are nobody's"); compare(room.lookStep, 0)
            ownPace(room); room.setMode("roam")
            var turn0 = looker.turn, yawOf = function () { var a = room.me.yaw; room.held = { turnL: true }; room.step(0.1); room.held = {}; return room.me.yaw - a }, arrows0 = yawOf()
            verify(press(Qt.Key_Minus, "-")); compare(room.lookStep, -1); compare(lib.lookStep, -1, "the Shelf keeps it")
            verify(room.notice.indexOf("speed 4 of 9") >= 0 && room.notice.indexOf("plus is faster") >= 0, "said, with the way back: " + room.notice)
            fuzzyCompare(looker.turn / turn0, 0.8, 1e-9, "the mouse turns you a fifth less")
            verify(press(Qt.Key_Equal, "=")); verify(press(Qt.Key_Plus, "+")); compare(room.lookStep, 1, "= is the plus key without Shift")
            fuzzyCompare(looker.turn / turn0, 1.25, 1e-9)
            fuzzyCompare(yawOf() / arrows0, 1.25, 1e-6, "and the arrow keys follow")
            for (var i = 0; i < 6; i++) press(Qt.Key_Plus, "+")
            compare(room.lookStep, 4); compare(lib.lookStep, 4); verify(room.notice.indexOf("as fast as it goes") >= 0, room.notice)
            verify(!(function () { var e = { key: Qt.Key_Plus, text: "+", modifiers: Qt.ControlModifier, isAutoRepeat: false, accepted: false }; room.key(e); return e.accepted })(), "with Ctrl it is the host's own key")
            room.openStudio(false); compare(room.panel, "studio")
            press(Qt.Key_Minus, "-"); compare(room.lookStep, 4, "at the easel the keys are the easel's")
            room.closeCard()
            lib.lookStep = -3; compare(room.lookStep, -3, "what the Shelf kept is what the room opens with"); fuzzyCompare(room.lookPace, Math.pow(1.25, -3), 1e-12)
            lib.lookStep = 40; compare(room.lookStep, 4, "and a number from nowhere is held to the nine")
            lib.lookStep = 0
        }

        // Left alone in the doorway she says a word: over her picture, clear of everything else on the page, aloud
        // unless she is muted, the way in first, three at the most, and gone when you go.
        function test_in_the_doorway_she_says_a_word_when_nothing_is_done() {
            var reader = install({}), room = openRoom(reader), card = find(room, "hero.cat.says"), idle = room.doorWait
            reader.shelf.library.catMuted = false
            tryCompare(room, "fade", 1, 5000)
            var spoken = function () { return reader.basecamp.wordsSpoken.concat(reader.basecamp.linesSaid).filter(function (w) { return w !== "" }) }, before = spoken().length
            compare(room.doorSaid, ""); verify(!card.visible, "nothing at first"); room.notice = ""
            compare(idle.interval, 7000, "a few seconds, the first time")
            verify(room.doorSpeak(0.5)); compare(room.doorSaid, room.doorLines[0], "the way in comes first")
            verify(/Press T/.test(room.doorSaid) && /Ninety seconds/.test(room.doorSaid), room.doorSaid)
            compare(find(room, "hero.tour.way").small, "90 seconds", "and it is the length the menu gives")
            tryVerify(function () { return card.visible && card.opacity > 0.99 }, 3000)
            compare(spoken().length, before + 1, "said aloud, once"); compare(reader.basecamp.linesSaid[reader.basecamp.linesSaid.length - 1], "en/D01", "in her own voice")
            var boxOf = function (it) { var p = it.mapToItem(room, 0, 0); return { x: p.x, y: p.y, w: it.width, h: it.height } }
            var apart = function (a, b) { return a.x + a.w <= b.x || b.x + b.w <= a.x || a.y + a.h <= b.y || b.y + b.h <= a.y }
            var c = boxOf(card), her = boxOf(find(room, "hero.tour"))
            verify(c.x >= 0 && c.y >= 0 && c.x + c.w <= room.width && c.y + c.h <= room.height, "inside the window")
            var names = ["hero", "roomNav", "hero.room", "hero.tour.words", "hero.tour.words.left", "hero.tour.way", "statusLine", "keysHint", "roomName"]
            for (var i = 0; i < names.length; i++) { var it = find(room, names[i]); if (it.visible) verify(apart(c, boxOf(it)), "clear of " + names[i] + ": " + JSON.stringify(c) + " " + JSON.stringify(boxOf(it))) }
            verify(c.y + c.h <= her.y, "over her head, and over her tour"); verify(c.x < her.x + her.w && her.x < c.x + c.w, "and over her, not somewhere else")
            verify(!room.doorSpeak(0.5), "not a second one over the first")
            verify(!idle.running, "and she does not count the seconds while she talks")
            room.key({ key: Qt.Key_Down, text: "", modifiers: 0, isAutoRepeat: false, accepted: false })
            compare(room.doorSaid, room.doorLines[0], "a key in the menu does not cut her off")
            room.setMode("roam"); compare(room.doorSaid, "", "you walk in: she stops"); tryVerify(function () { return !card.visible }, 3000)
            room.setMode("menu"); room.at = "door"; room.notice = ""; verify(find(room, "hero").shown, "back in the doorway")
            compare(idle.interval, 20000, "after the first she takes her time")
            verify(room.doorSpeak(0)); var second = room.doorLines.indexOf(room.doorSaid); verify(second >= 1, "now one of the others: " + room.doorSaid)
            room.doorHush(); verify(room.doorSpeak(0)); verify(room.doorLines.indexOf(room.doorSaid) >= 1 && room.doorLines.indexOf(room.doorSaid) !== second, "never the same twice running")
            room.doorHush(); room.doorSpoke = 1; for (var li = 1; li < room.doorLines.length; li++) { room.doorSaid = room.doorLines[li]; verify(card.clear(), "there is room for: " + room.doorLines[li] + " (" + card.height + " high)"); room.doorSaid = "" } room.doorSpoke = 3
            verify(!room.doorSpeak(0.3), "three, and that is all for this visit"); compare(room.doorSaid, "")
            for (var j = 0; j < room.doorLines.length; j++) verify(room.doorLines[j].length <= 62, "short enough for the slip: " + room.doorLines[j])
        }
        function test_muted_her_word_in_the_doorway_is_only_written() {
            var reader = install({}), room = openRoom(reader), card = find(room, "hero.cat.says")
            tryCompare(room, "fade", 1, 5000)
            var lib = reader.shelf.library
            lib.catMuted = true; verify(room.catMuted); room.notice = ""
            var n = reader.basecamp.wordsSpoken.concat(reader.basecamp.linesSaid).filter(function (w) { return w !== "" }).length
            verify(room.doorSpeak(0.5)); tryVerify(function () { return card.visible && card.opacity > 0.99 }, 3000)
            compare(reader.basecamp.wordsSpoken.concat(reader.basecamp.linesSaid).filter(function (w) { return w !== "" }).length, n, "nothing heard")
            room.doorHush()
            room.say("A notice."); verify(!room.doorSpeak(0.5), "and she does not talk over a notice")
            lib.catMuted = false
        }
        function test_in_a_narrow_window_she_keeps_her_word_to_herself() {
            var reader = install({}), room = openRoom(reader), card = find(room, "hero.cat.says")
            tryCompare(room, "fade", 1, 5000)
            var w0 = room.width
            room.width = 600; wait(50)
            verify(!room.doorSpeak(0.5) || card.x + card.width <= room.width, "no slip that does not fit")
            if (room.doorSaid === "") compare(room.doorSpoke, 3, "and she does not try again")
            room.width = w0
        }

        // Muted, nothing sounds at all: not her, not the mice, no step, no dart, no hatch, and the party plays no music.
        function test_mute_is_for_every_sound() {
            var reader = install({}), room = openRoom(reader), lib = reader.shelf.library, core = reader.basecamp
            tryCompare(room, "fade", 1, 5000)
            var all = ["chime", "hatch", "purr", "meow", "trill", "chirrup", "step1", "step2", "dart", "squeak1", "squeak2", "notes-up", "notes-down"]
            wait(50); room.muteAll(true); wait(100)
            var had = core.soundsPlayed.length
            all.forEach(function (n) { room.sound(n); wait(5) })
            room.ping(); wait(50)
            compare(core.soundsPlayed.length, had, "muted: " + core.soundsPlayed.slice(had))
            room.party = true; verify(!room.music, "the party goes on without its music"); wait(100)
            verify(core.soundsPlayed.slice(had).indexOf("party") < 0)
            verify(findChild(room, "keysHint.mute").pair[1] === "unmute")
            room.muteAll(false); verify(room.music, "and with it when the sound is on again")
            tryVerify(function () { return core.soundsPlayed.slice(had).indexOf("party") >= 0 }, 3000)
            room.muteAll(true); tryVerify(function () { return core.soundsPlayed[core.soundsPlayed.length - 1] === "party-off" }, 5000, "muted while it plays, it stops")
            room.party = false; room.muteAll(false)
            had = core.soundsPlayed.length; room.sound("squeak1")
            tryVerify(function () { return core.soundsPlayed.length > had }, 2000)
            // the 3D view has the same switch
            room.outsideRoom.hear({ did: "mute", on: true }); verify(room.catMuted && lib.catMuted && room.outsideRoom.muted)
            room.outsideRoom.hear({ did: "mute", on: false }); verify(!room.catMuted && !lib.catMuted)
        }

        // A book saved on this computer is told like one that comes to the hatch: the hatch sounds, and a line says which.
        function test_a_saved_book_is_told() {
            var reader = install({}), room = openRoom(reader), core = reader.basecamp
            tryCompare(room, "fade", 1, 5000)
            var had = core.soundsPlayed.length
            reader.shelf.library.saveReady({ title: "Utopia", cid: "zDvUtopia" }, "/nowhere/utopia.epub")
            compare(room.notice, "\u201cUtopia\u201d is saved on this computer.")
            tryVerify(function () { return core.soundsPlayed.slice(had).indexOf("hatch") >= 0 }, 2000)
        }

        // Inside the room the easel and the pictures by the door are one thing too: one name, and the same page.
        function test_the_easel_and_the_pictures_open_the_same_page_data() { return [{ tag: "easel" }, { tag: "canvases" }] }
        function test_the_easel_and_the_pictures_open_the_same_page(at) {
            var room = openRoom(install()); tryCompare(room, "fade", 1, 5000)
            compare(RoomLogic.NAMES[at.tag], "The Art")
            room.setMode("roam"); room.me.x = 0.56; room.me.z = 1.70
            room.use(at.tag)
            for (var t = 0; t < 12 && room.panel === ""; t += 0.05) { room.step(0.05); wait(5) }
            compare(room.panel, "collection")
            if (at.tag === "easel") compare(room.seat, "easel", "and you sit before the sheet")
            find(room, "easel.studio").clicked(); compare(room.panel, "studio"); compare(find(room, "studio.kicker").text, "The Art")
        }
        // Painting and the collection are one page: the sheet with its tools and colours at the left, every picture at the
        // right, Bagira's lessons under them. The sheet, a tool, a colour and a lesson each sit you down at the easel with it.
        function test_the_art_is_one_page_to_paint_and_to_look_data() { return [{ tag: "1440 x 860", w: 1440, h: 860 }, { tag: "1100 x 720", w: 1100, h: 720 }, { tag: "900 x 560", w: 900, h: 560 }] }
        function test_the_art_is_one_page_to_paint_and_to_look(size) {
            var reader = install(), room = openRoom(reader); tryCompare(room, "fade", 1, 5000); sized(reader, room, size.w, size.h)
            var card = find(room, "collection"), desk = find(room, "desk.close").parent, studio = find(room, "studio"), large = find(room, "collection.large"), body = find(room, "collection.body")
            function open() { room.closeCard(); room.panel = "collection"; wait(60); tryCompare(card, "opacity", 1, 3000) }
            function press(name) { var it = find(room, name); verify(it && it.visible, name); if (name.indexOf("learn") < 0 && name.indexOf("hang") < 0) { body.contentY = 0; body.contentY = Math.max(0, it.mapToItem(body, 0, it.height).y - body.height) } wait(60); pressAt(it) }
            open()
            compare([card.width, card.height], [desk.width, desk.height], "as large as the desk's page")
            verify(!large.visible, "it begins with the sheet, empty")
            // both halves have a name over them, and what is under the names begins on one line
            var heads = [find(room, "collection.head.left"), find(room, "collection.head")], wall = find(room, "collection.wall")
            compare([heads[0].title, heads[1].title], ["The easel", "The collection"]); verify(/yours, and those other readers share/.test(heads[1].words))
            if (card.twoUp) { compare(heads[0].y, heads[1].y); compare(find(room, "easel.sheet").mapToItem(body, 0, 0).y, wall.mapToItem(body, 0, 0).y) }
            for (var hd of heads) { verify(hd.x >= 0 && hd.x + hd.width <= card.bodyWidth + 1); for (var ln of hd.children) verify(!ln.truncated, size.tag + ", whole: " + ln.text) }
            var chalk = find(room, "easel.tool.17").parent; for (var tl of chalk.children) if (tl.children.length && tl.children[0].text) verify(!tl.children[0].truncated, size.tag + ", whole: " + tl.children[0].text)
            if (size.h >= 720) verify(card.tall <= card.bodyHeight + 1, "all of it in sight: " + card.tall + " of " + card.bodyHeight)
            // the Logos picture hangs there from the start: large at a press, to hang in the room's frame, not yours to share
            press("collection.logos"); verify(large.visible && large.art === LessonBook.HOUSE, "the Logos picture, large")
            verify(find(room, "collection.hang").visible && !find(room, "collection.share").visible && !find(room, "collection.like").visible)
            press("collection.hang"); compare(room.hangingArt, LessonBook.HOUSE, "it hangs in the frame"); verify(!find(room, "collection.hang").visible)
            compare(room.pictures.length, 0, "and is no picture of yours"); room.hang("")
            open(); verify(!large.visible, "opened again, the page begins with the sheet")
            press("easel.sheet"); compare(room.panel, "studio"); compare(studio.open, "", "straight to painting")
            open(); press("easel.tool.17"); compare(room.panel, "studio"); compare(room.easelTool, 17, "with the chalk in your hand")
            open(); press("easel.colour.3"); compare(room.panel, "studio"); compare(room.easelInk.toUpperCase(), "#C8452C", "with the red on it")
            open(); press("easel.learn"); compare(room.panel, "studio"); compare(studio.open, "learn", "all her lessons")
            open(); var key = find(room, "easel.lessons").next[0].key
            press("easel.lesson.0"); compare(room.panel, "studio"); compare(room.lessonKey, key, "the lesson has begun")
            room.lessonStop(); room.easelClear()
            // a picture you keep: seen large when you choose it, and the sheet comes back
            room.gallery.keep(LessonBook.artOf(LessonBook.ALL[0])); tryVerify(function () { return room.pictures.length === 1 }, 3000)
            open(); compare(room.picked, "", "it begins with the sheet again")
            press("collection.0"); compare(card.seen.id, room.pictures[0].id); verify(large.visible && large.art === room.pictures[0].art, "large at the left")
            verify(!find(room, "easel.learn").visible && find(room, "collection.hang").visible)
            press("collection.sheet"); compare(card.seen, null, "and your sheet again")
            room.closeCard()
        }

        // Every page the menu or a number brings up: Esc closes it, and you can walk from there at once. So does its Close.
        function test_after_esc_you_are_free_to_walk_data() {
            var out = []
            ;["shelves", "desk", "chair", "easel", "hatch"].forEach(function (p) { ["Esc", "Close"].forEach(function (by) { out.push({ tag: p + ", " + by, place: p, by: by }) }) })
            return out
        }
        function test_after_esc_you_are_free_to_walk(way) {
            var room = openRoom(install()); tryCompare(room, "fade", 1, 5000)
            room.go(way.place)
            tryVerify(function () { return room.panel !== "" && !room.glide }, 9000)
            if (way.by === "Esc") for (var i = 0; i < 3 && room.panel !== ""; i++) keyClick(Qt.Key_Escape)
            else { var name = ({ shelves: "others", hatch: "delivery", chair: "table", easel: "collection" })[way.place] || way.place, close = find(room, name + ".close"); verify(!!close, name); tryVerify(function () { return close.parent.opacity === 1 }, 4000); pressAt(close) }
            compare([room.panel, room.mode], ["", "roam"])
            var at = [room.me.x, room.me.z], far = 0
            for (var k of [Qt.Key_S, Qt.Key_W, Qt.Key_A, Qt.Key_D]) { keyPress(k); wait(350); keyRelease(k); far = Math.max(far, Math.hypot(room.me.x - at[0], room.me.z - at[1])) }
            verify(far > 0.15, "you walked: " + far)
            keyClick(Qt.Key_Escape); compare(room.mode, "menu", "and Esc again is the menu"); compare(room.at, "door")
        }

        // The recommendations: twelve of each source, and a button for every page of them.
        function test_every_page_of_the_recommendations_has_its_number() {
            var room = openRoom(install({})), pc = findChild(room, "pc")
            tryCompare(room, "fade", 1, 5000)
            room.panel = "pc"
            tryCompare(pc, "opacity", 1, 3000)
            ;["books", "archive", "doi"].forEach(function (tab) {
                room.pcTab = tab; wait(50)
                verify(pc.pages > 2, tab + ": more than a first and a last page: " + pc.pages)
                for (var p = pc.pages; p >= 1; p--) {
                    var b = findChild(room, "pc.page." + p)
                    if (!b || !b.visible) continue
                    mouseClick(b); compare(pc.page, p - 1, tab + ", page " + p)
                }
                compare(pc.page, 0)
            })
        }

        // Muted, she still says everything in writing, in its own time, and nothing of her is heard. The Shelf keeps
        // the choice; M or a click on its hint at the foot of the window turns it.
        function test_she_can_be_muted() {
            var reader = install({}), room = openRoom(reader), lib = reader.shelf.library
            tryCompare(room, "fade", 1, 5000)
            var hint = findChild(room, "keysHint.mute")
            verify(hint && hint.visible, "the doorway names the key")
            mouseClick(hint)
            verify(room.catMuted && lib.catMuted, "a click mutes her, and the Shelf keeps it")
            verify(room.notice.indexOf("Press M") >= 0, "how to hear her again: " + room.notice)
            ownPace(room)
            room.setMode("roam")
            var heard = function () { return reader.basecamp.wordsSpoken.concat(reader.basecamp.linesSaid).filter(function (w) { return w !== "" }).length + reader.basecamp.soundsPlayed.filter(function (s) { return /^(meow|trill|chirrup|purr)$/.test(s) }).length }, before = heard()
            room.catTalks(["Mrr. I am Bagira."])
            tryVerify(function () { for (var t = 0; t < 0.5; t += 0.05) room.step(0.05); return room.catSaid === "Mrr. I am Bagira." }, 8000)
            for (var k = 0; k < (room.lineSecs(room.catSaid) + 0.5) / 0.05; k++) room.step(0.05)
            compare(room.catLine, -1, "written for as long as it takes to read")
            room.catVoice("meow")
            compare(heard(), before, "and nothing heard")
            room.key({ key: Qt.Key_M, text: "m", modifiers: 0, isAutoRepeat: false, accepted: false })
            verify(!room.catMuted && !lib.catMuted, "M again, and she is back")
            room.catAloud("Hello.")
            compare(reader.basecamp.wordsSpoken[reader.basecamp.wordsSpoken.length - 1], "Hello.")
        }

        // What nobody can see is not worked out again. With your back to the desk's wall (the window, the screens, the
        // hatch's lamp), Bagira behind you and your hands down, nothing in a still view moves by the clock, and the
        // clock stands: no picture is asked for. Turn round, or let her walk before you, and it runs.
        function test_the_clock_stands_where_nothing_in_the_view_moves() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            function run(seconds) { for (var t = 0; t < seconds; t += 0.05) room.step(0.05) }
            RoomLogic.catPut(room.kitty, "office0", "stand", 9999)
            room.me.x = 0.6; room.me.z = 0.4; room.me.yaw = Math.PI; room.me.pitch = 0          // facing the door's wall
            run(8)
            verify(!room.sees(room.kitty.x, room.kitty.y, room.kitty.z, 0.9, 0.8), "she is behind you")
            verify(!room.lively, "nothing in the view moves by the clock")
            var stood = room.clock, drawn = room.draws
            run(2)
            compare(room.clock, stood, "the clock stands"); compare(room.draws, drawn, "and no picture is asked for")
            room.me.yaw = 0; run(1.5)                                                            // the window and the screens
            verify(room.lively, "the desk's wall is in the view")
            verify(room.draws >= drawn + 3, "and the clock runs again: " + (room.draws - drawn))      // (at least one for the turn and then one every fifth of a second, where a picture is reckoned to take long)
            room.me.yaw = Math.PI; run(1.5)
            verify(!room.lively, "turned away again")
            RoomLogic.catPut(room.kitty, "door", "sit", 9999); run(0.3)
            verify(room.sees(room.kitty.x, room.kitty.y, room.kitty.z, 0.9, 0.8) && room.lively, "with Bagira before you her breath goes with the clock")
        }

        // Behind a card as large as the window the room is not worked out again: half a second after the view has
        // come to rest its clock stands, and it runs on the moment the card is closed. A small card, which leaves
        // the room in sight, does not stop it; and the dot in the middle of the view is there only while you walk.
        function test_the_room_rests_behind_a_card_that_covers_it() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            verify(!findChild(room, "sight.dot").visible, "no dot on the doorway")
            room.go("shelves")
            tryCompare(room, "panel", "shelves", 8000)
            tryVerify(function () { return room.roomHeld }, 8000, "behind the shelves' card the room is held")
            var stood = room.clock
            wait(400)
            compare(room.clock, stood, "and its clock stands")
            room.closeCard()
            tryVerify(function () { return !room.roomHeld && room.clock !== stood }, 5000, "it runs on when the card is closed")
            room.go("hatch")
            tryCompare(room, "panel", "delivery", 8000)
            tryVerify(function () { return !room.glide }, 8000)
            wait(900)
            verify(!room.roomHeld, "a small card leaves the room running")
            room.closeCard()
            room.setMode("roam")
            tryVerify(function () { return findChild(room, "sight.dot").visible }, 5000, "the dot is there when you walk")
        }

        // Storage without its mixnet: the switch never reads a plain "on" while nothing can come privately. The
        // doorway's button, the node's tile, the notice and the status line all say so, and the longer button still
        // stands in the window, clear of her picture, at every size.
        function test_the_switch_says_so_when_the_mixnet_is_off() {
            var reader = install({}), room = openRoom(reader)
            var door = findChild(room, "hero"), button = findChild(room, "hero.privacy"), last = findChild(room, "hero.room"), face = findChild(room, "hero.tour.picture")
            tryCompare(door, "opacity", 1, 5000)
            compare(button.label, "Privacy: on")
            compare(room.switchSays, "on  ·  mixnet first")
            room.lib.mixnetOff = true
            tryCompare(button, "label", "Privacy: on  ·  no mixnet")
            compare(room.switchSays, "on  ·  no mixnet")
            function box(it) { var a = it.mapToItem(room, 0, 0); return [a.x, a.y, a.x + it.width, a.y + it.height] }
            function apart(a, b) { return a[2] <= b[0] || b[2] <= a[0] || a[3] <= b[1] || b[3] <= a[1] }
            var sizes = [[1200, 760], [900, 560], [720, 520]]
            for (var i = 0; i < sizes.length; i++) {
                sized(reader, room, sizes[i][0], sizes[i][1])
                wait(120)
                var b = box(button), l = box(last), at = sizes[i].join("x")
                verify(l[2] <= room.width - 8 && b[0] >= 0, "the three buttons stand in the window at " + at + ": " + l[2] + " of " + room.width)
                verify(apart(b, l), "and do not lie on each other at " + at)
                if (face.visible && face.opacity > 0) verify(apart(b, box(face)) && apart(l, box(face)), "clear of her picture at " + at + ": " + JSON.stringify([b, l, box(face)]))
            }
            sized(reader, room, 1200, 760)
            room.togglePrivacy()
            compare(button.label, "Privacy: off")
            compare(room.switchSays, "off  ·  direct first")
            room.togglePrivacy()
            verify(room.notice.indexOf("the mixnet is off in Logos Storage on this machine") >= 0 && room.notice.indexOf("only be fetched directly") >= 0, room.notice)
            room.setMode("roam")
            tryVerify(function () { var s = findChild(room, "privacyState"); return s.visible && s.text === "privacy on  ·  no mixnet" }, 3000, "in the room the status line says it too")
            room.lib.mixnetOff = false
            tryVerify(function () { return findChild(room, "privacyState").text === "privacy on" }, 3000, "and plain on again once the mixnet is there")
        }

        // Bagira asks for your favourite book and looks for it in the lists this machine has: nothing is asked of
        // the network. She asks now and then, never while you read or are away, and she notices when it turns up.
        // The tape deck does not play. Its card says why in plain words; Bagira has her own account, about the
        // rakija, and it is one of four, never the one she gave last. She keeps it to herself while you read.
        function test_bagira_teases_you_about_the_radio() {
            var reader = install({})
            var room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            function run(seconds) { for (var t = 0; t < seconds; t += 0.05) room.step(0.05) }
            function said() { return room.catLines.length ? room.catLines[0] : "" }
            compare(room.radioJibes.length, 4)
            for (var i = 0; i < 4; i++) verify(/rakija/i.test(room.radioJibes[i]) && /tape deck/.test(room.radioJibes[i]) && !/player/i.test(room.radioJibes[i]), room.radioJibes[i])
            var heard = [], last = ""
            for (var n = 0; n < 12 || heard.length < 4 && n < 40; n++) {               // (she picks by chance: a dozen visits leave one out three times in a hundred)
                room.panel = "walkman"
                verify(room.radioJibes.indexOf(said()) >= 0, "she says one of the four: " + said())
                verify(said() !== last, "never the one she gave last")
                last = said(); if (heard.indexOf(last) < 0) heard.push(last)
                tryVerify(function () { run(0.5); return room.catSaid === last }, 8000, "and it is written where her words go")
                room.panel = ""
                tryVerify(function () { run(1); return room.catLine < 0 && room.radioRest === 0 }, 20000)
            }
            compare(heard.length, 4, "all four are heard")
            room.panel = "walkman"; var now = said()
            room.panel = ""; room.panel = "walkman"
            compare(said(), now, "opened again at once: she does not start over")
            room.panel = ""
            tryVerify(function () { run(1); return room.catLine < 0 && room.radioRest === 0 }, 20000)
            room.touring = true; room.panel = "walkman"
            compare(room.catLine, -1, "on the tour she has her story to tell")
            room.touring = false; room.panel = ""
        }

        function test_bagira_asks_for_your_favourite_book() {
            var reader = install({})
            var room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            reader.shelf.shownMine = [{ cid: "zDvMine", title: "Leviathan", author: "Thomas Hobbes", filename: "a.epub", size: 5, kind: "book" }]
            reader.shelf.shownOthers = [{ cid: "zDv1", title: "A Cypherpunk's Manifesto", author: "Eric Hughes", filename: "b.txt", size: 5, kind: "book" },
                                        { cid: "zDv2", title: "The Power of the Powerless", author: "Václav Havel", filename: "c.epub", size: 5, kind: "book" },
                                        { cid: "zDv3", title: "Peace", author: "Aristophanes", filename: "d.epub", size: 5, kind: "book" },
                                        { cid: "zDv4", title: "Nineteen Eighty-Four", author: "George Orwell", filename: "e.epub", size: 5, kind: "book" },
                                        { cid: "zDv5", title: "Animal Farm", author: "George Orwell", filename: "f.epub", size: 5, kind: "book" }]
            function titles(line) { return room.bookHits(line).map(function (h) { return h.work.title }).sort().join(", ") }
            compare(titles("cypherpunks manifesto"), "A Cypherpunk's Manifesto")
            compare(titles("The power of the powerless by Vaclav Havel"), "The Power of the Powerless")
            compare(titles("orwell"), "Animal Farm, Nineteen Eighty-Four")
            compare(titles("orwell animal farm"), "Animal Farm")
            compare(titles("Leviathn"), "Leviathan", "one letter short")
            compare(titles("War and Peace by Leo Tolstoy"), "", "another book with a word of it is not it")
            compare(titles("it"), "")
            compare(titles("!!"), "")
            // the card: her answer, and where each answer leads
            var card = findChild(room, "favourite"), field = findChild(room, "favourite.field")
            room.openFavourite()
            compare(room.panel, "favourite")
            verify(card.shown)
            room.tellBook("  ")
            compare(room.favourite, "")
            room.tellBook("Leviathan")
            verify(room.bookFound[0].own)
            findChild(room, "favourite.show").clicked()
            compare(room.panel, "mine")
            compare(findChild(room, "mine").picked.cid, "zDvMine")
            room.closeCard()
            compare(room.panel, "favourite", "Esc goes back to her")
            room.tellBook("Orwell")
            findChild(room, "favourite.show").clicked()
            compare(room.panel, "shelves")
            compare(findChild(room, "shelves").list.length, 2, "the shelf, opened on that author")
            room.closeCard()
            room.tellBook("The Master and Margarita")
            compare(room.bookFound.length, 0)
            verify(room.favouriteMissing)
            findChild(room, "favourite.note").clicked()
            compare(room.panel, "requests")
            compare(findChild(room, "ask").text, "The Master and Margarita", "the note is written, and yours to put up")
            room.closeCard(); room.closeCard()
            compare(room.panel, "")
            // now and then
            function run(seconds) { for (var t = 0; t < seconds; t += 0.05) room.step(0.05) }
            function hush() { room.catHush(); room.catWant = "" }
            run(1); hush()
            room.bookTurn = 0; room.bookT = 209.9; room.idleT = 0
            tryVerify(function () { run(0.5); return room.catSaid.indexOf("Master and Margarita") >= 0 }, 5000, "she has not forgotten")
            hush()
            reader.shelf.shownOthers = reader.shelf.shownOthers.concat([{ cid: "zDv6", title: "The Master and Margarita", author: "Mikhail Bulgakov", filename: "g.epub", size: 5, kind: "book" }])
            room.bookTurn = 0; room.bookT = 209.9; room.idleT = 0
            tryVerify(function () { run(0.5); return room.catSaid.indexOf("has turned up") >= 0 }, 5000)
            verify(!room.favouriteMissing)
            hush()
            room.favourite = ""; room.bookTurn = 0; room.bookT = 209.9; room.idleT = 100
            run(1)
            compare(room.catLine, -1, "nobody is there: she does not talk to a chair")
            room.idleT = 0
            tryVerify(function () { run(0.5); return room.bookAsks.indexOf(room.catSaid) >= 0 }, 5000)
            verify(room.bookOffer > 0, "and B answers her")
            hush()
        }

        // A card you came to through another card says so: BACK stands to the left of its CLOSE, on CLOSE's line, and a
        // press on it takes you back to the card you came through, as Esc does. From the room itself there is no BACK
        // and Esc closes. CLOSE shuts them all. Nothing under the card hears the press: the menu's places behind it stay.
        function test_back_stands_beside_close_after_another_card() {
            var reader = install(), room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            threeShelves(reader, room, "zDvBack")
            var was = room.at
            function corner(name, there, what) {
                var close = find(room, name + ".close"), back = find(room, name + ".back")
                verify(!!close && !!back, name + " has CLOSE and BACK, " + what)
                var card = close.parent
                tryCompare(card, "opacity", 1, 3000)
                compare(back.visible, there, "BACK " + (there ? "shows" : "does not show") + ", " + what)
                compare(room.escBack, there, "and Esc is called the same, " + what)
                if (!there) return close
                var c = boxIn(card, close), b = boxIn(card, back)
                verify(b.r < c.x && c.x - b.r <= 40, "to the left of CLOSE and close to it, " + what + ": " + b.r + " and " + c.x)
                fuzzyCompare(b.y, c.y, 0.5, "on CLOSE's line, " + what)
                verify(b.x >= 36 && b.y >= 0 && c.r <= card.width, "inside the card, " + what)
                return back
            }
            function only(panel, what) { compare(room.panel, panel, what); compare(room.mode, "menu", "the menu did not hear it, " + what); compare(room.at, was, "nor its places, " + what) }
            for (var size of [[1440, 860], [1100, 720], [900, 560], [860, 480]]) {
                var tagged = size.join("x")
                sized(reader, room, size[0], size[1])
                room.panel = ""; room.panel = "shelves"
                corner("others", false, "the Parallel Shelf from the room, " + tagged)
                pressAt(find(room, "shelves.mine")); only("mine", "Your Shelf, " + tagged)
                pressAt(corner("mine", true, "Your Shelf through the Parallel Shelf, " + tagged)); only("shelves", "BACK goes back, " + tagged)
                corner("others", false, "at the first card again, " + tagged)
                pressAt(find(room, "shelves.ask")); only("requests", "the notes, " + tagged)
                corner("notes", true, "the notes through the Parallel Shelf, " + tagged)
                keyClick(Qt.Key_Escape); only("shelves", "Esc does what BACK does, " + tagged)
                corner("others", false, "and there Esc is CLOSE again, " + tagged)
                // two cards deep: BACK one at a time
                pressAt(find(room, "shelves.table")); only("yours", tagged); corner("table", true, "what you keep through the Parallel Shelf, " + tagged)
                pressAt(find(room, "table.ask")); only("requests", tagged); compare(room.panelTrail.join(" "), "shelves yours")
                pressAt(corner("notes", true, "the notes, two cards deep, " + tagged)); only("yours", "one card back, " + tagged)
                pressAt(corner("table", true, "and BACK is still there, " + tagged)); only("shelves", "and one more, " + tagged)
                // CLOSE shuts them all
                pressAt(find(room, "shelves.mine")); only("mine", tagged)
                corner("mine", true, "before CLOSE, " + tagged); pressAt(find(room, "mine.close"))      // (the card you just left is still fading over this one: it takes no press)
                only("", "CLOSE shuts them all, " + tagged)
                compare(room.panelTrail.length, 0)
                // the desk, and the screen you open from it
                room.panel = "desk"; corner("desk", false, "the desk from the room, " + tagged)
                pressAt(find(room, "desk.node")); only("node", tagged)
                pressAt(corner("node", true, "the dashboard through the desk, " + tagged)); only("desk", "back at the desk, " + tagged)
                keyClick(Qt.Key_Escape); only("", "from the desk Esc closes, " + tagged)
            }
            // the low notes card turns its pages in its top line: the arrows, BACK and CLOSE stand apart there
            sized(reader, room, 900, 560)
            var notes = []; for (var n = 0; n < 11; n++) notes.push({ id: "n" + n, text: "A book number " + n, at: Date.now() - n * 3600000, mine: false, sent: true })
            room.panel = "shelves"; pressAt(find(room, "shelves.ask")); only("requests", "the notes with pages")
            var board = find(room, "notes"), ledger = reader.shelf.library.ledger, hung = ledger.list
            verify(!!board && !!ledger)
            ledger.list = notes; compare(room.requests.length, 11)
            var turn = find(room, "notes.turn"), count = find(room, "notes.count"), back = find(room, "notes.back"), close = find(room, "notes.close")
            tryCompare(turn, "visible", true, 2000)
            var l = [boxIn(board, turn), boxIn(board, back), boxIn(board, close)]; if (count.visible) l.unshift(boxIn(board, count))
            for (var k = 1; k < l.length; k++) verify(l[k - 1].r + 6 <= l[k].x, "in the top line each stands clear of the next: " + l[k - 1].r + " and " + l[k].x)
            pressAt(find(room, "notes.later")); compare(room.requestPage, 1, "the arrow turns the page"); only("requests", "and nothing else")
            // with few notes this card reaches over the menu's top row: a press on BACK where a place of that row lies under it is BACK's alone
            ledger.list = hung; wait(100)
            var under = 0
            for (var place of ["door", "shelves", "desk", "chair", "easel", "roam"]) {
                var nav = find(room, "nav." + place), n0 = nav.mapToItem(bench, 0, 0), b0 = back.mapToItem(bench, 0, 0)
                var x0 = Math.max(n0.x, b0.x), x1 = Math.min(n0.x + nav.width, b0.x + back.width), y0 = Math.max(n0.y, b0.y), y1 = Math.min(n0.y + nav.height, b0.y + back.height)
                if (!nav.visible || x1 - x0 < 4 || y1 - y0 < 4) continue                // (where the two lie on each other)
                under++
                mouseClick(bench, (x0 + x1) / 2, (y0 + y1) / 2); wait(120)
                only("shelves", "BACK over " + place + " of the top row")
                pressAt(find(room, "shelves.ask")); only("requests", "and to the notes again"); wait(450)
            }
            verify(under > 0, "a place of the top row lies under BACK in this size of window")
            room.panel = ""
        }

        // She has asked, and you simply begin to write: the card opens with it, whatever its first letters do in the room.
        function test_you_simply_write_your_favourite_book_data() {
            return [{ tag: "Meditations" }, { tag: "The Hobbit" }, { tag: "1984" }, { tag: "Emma" }, { tag: "War and Peace" }, { tag: "Dead Souls" }]
        }
        function test_you_simply_write_your_favourite_book(book) {
            var reader = install({}), room = openRoom(reader), i
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            reader.shelf.shownOthers = [{ cid: "zDvWrite", title: book.tag, author: "", filename: "a.epub", size: 5, kind: "book" }]
            room.forceActiveFocus()
            keyClick("m")
            compare(room.panel, "", "not while she has asked nothing")
            room.tip = null; room.bookOffer = 45
            for (i = 0; i < book.tag.length; i++) keyClick(book.tag[i])
            compare(room.panel, "favourite")
            compare(findChild(room, "favourite.field").text, book.tag)
            tryVerify(function () { return room.bookFound.length === 1 }, 6000, "she answers without being pressed")
            compare(findChild(room, "favourite.says").text, room.bookSaid)
        }
        function test_the_keys_of_the_room_still_work_while_she_asks() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            room.forceActiveFocus()
            room.tip = null; room.bookOffer = 45
            keyPress("w")
            verify(room.held.fwd, "you walk at once")
            keyRelease("w")
            keyClick("4")
            tryVerify(function () { return !!room.glide || room.seat === "chair" }, 2000, "a number takes you there, a moment later")
            compare(room.panel, "")
        }

        // Bagira recommends books off these shelves, yours and everybody else's, and none that is not here: with her own
        // line where she has one, never the same twice before the rest, and B opens the very book she means.
        function test_bagira_recommends_a_book() {
            var reader = install({})
            var room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            function run(seconds) { for (var t = 0; t < seconds; t += 0.05) room.step(0.05) }
            // nothing here: nothing to recommend, and she says so when asked
            reader.shelf.shownOthers = []; reader.shelf.shownMine = []
            compare(room.nextTip(), null)
            verify(!room.tellTip())
            room.showTip(room.nextTip())
            compare(room.tip, null)
            compare(room.bookSaid, room.bookNone)
            var twin = { cid: "zDvTwin", title: "The Quiet Net", author: "", filename: "c.epub", size: 5, kind: "book" }
            reader.shelf.shownOthers = [{ cid: "zDvTip", title: "Frankenstein; Or, The Modern Prometheus", author: "Mary Shelley", filename: "a.epub", size: 5, kind: "book" },
                                        { cid: "zDvAny", title: "The Quiet Net", author: "", filename: "b.epub", size: 5, kind: "book" }, twin,
                                        { cid: "zDvBad", title: "", author: "", filename: "d.epub", size: 5, kind: "book" }]
            reader.shelf.shownMine = [{ cid: "zDvOwn", title: "Seaside Notes", author: "Ann Reader", filename: "e.epub", size: 5, kind: "book" }]
            room.tipsTold = []
            var seen = {}
            for (var i = 0; i < 60; i++) {
                if (i % 3 === 0) { room.tipsTold = []; var told = {} }
                var u = room.nextTip()
                verify(["zDvTip", "zDvAny", "zDvTwin", "zDvOwn"].indexOf(u.work.cid) >= 0, "it stands here: " + u.title)
                verify(!told[u.title], "not the same one twice"); told[u.title] = true
                verify(u.words.length > 0)
                if (u.work.cid === "zDvTip") verify(u.words.indexOf("Lord Byron") > 0, "her own line")
                else verify(room.bookRead.concat(u.own ? room.bookOwn : room.bookShared).indexOf(u.words) >= 0, "nothing about what is in it")
                compare(u.own, u.work.cid === "zDvOwn")
                seen[u.title] = true
            }
            compare(Object.keys(seen).length, 3, "all of them have their turn")
            // she says it, the key under her words opens it, and she is not cut off for it
            room.bookTurn = 1; room.bookT = 1199.9; room.idleT = 0; room.tipsTold = []
            tryVerify(function () { run(0.5); return room.tip !== null && room.catSaid.indexOf(room.tip.title) >= 0 }, 5000)
            var spoken = reader.basecamp.wordsSpoken.length + reader.basecamp.linesSaid.length, title = room.tip.title
            verify(room.bookOffer > 0)
            room.openFavourite()
            compare(room.panel, "favourite")
            compare(findChild(room, "favourite.title").text, title)
            compare(room.catLine, -1)
            compare(reader.basecamp.wordsSpoken.length + reader.basecamp.linesSaid.length, spoken, "she goes on, and does not say it twice")
            // of two with one title, the one she means
            room.showTip({ title: "The Quiet Net", author: "", words: "This one.", work: twin, own: false })
            compare(findChild(room, "favourite.book").work.cid, "zDvTwin")
            tryCompare(findChild(room, "favourite.book"), "opacity", 1, 3000)
            compare(String(findChild(room, "favourite.book").cloth), String(findChild(room, "shelves").clothOf(twin)), "and it wears the cloth it has on the shelf")
            verify(findChild(room, "favourite.show").visible || !room.visible)
            findChild(room, "favourite.show").clicked()
            compare(room.panel, "shelves")
            compare(findChild(room, "shelves").picked.cid, "zDvTwin")
            room.closeCard()
            // asked about your own, she drops her recommendation, and a book nobody has leaves its gap
            room.tellBook("Leviathan")
            compare(room.tip, null)
            compare(findChild(room, "favourite.book").work, null)
            room.panel = ""
        }

        // The room waits until its shader is ready, with the window alive; and not for ever where nothing comes of it.
        function test_the_room_waits_for_its_shader_and_not_for_ever() {
            var reader = install({})
            var room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            var asked = 0, done = null
            function again(warmer) { room.warmer = warmer; room.opened = false; room.fade = 0; room.litFrames = 0; room.asking = false; room.warming = false; room.warm = false; room.bootFrames = 0 }
            again(function (url, then) { asked += 1; verify(String(url).indexOf("room.frag.qsb") > 0); done = then; then("working") })
            tryCompare(room, "warming", true, 2000)
            wait(900)
            compare(asked, 1, "it is made once")
            verify(!room.warm && !room.opened, "and the room is not drawn before")
            done("ready")
            tryCompare(room, "opened", true, 3000)
            verify(!room.warming && !room.asking)
            again(null)
            tryCompare(room, "opened", true, 3000)
            room.warmLimit = 600
            again(function (url, then) { done = then; then("alive") })  // the helper is there, and slow
            tryCompare(room, "warmAlive", true, 2000)
            wait(1200)
            verify(!room.warm && !room.opened, "a busy machine is no reason to draw without it")
            done("ready")
            tryCompare(room, "opened", true, 3000)
            again(function () {})                                       // nothing ever comes of it
            tryCompare(room, "opened", true, 4000)
        }

        // The small windows it is made in: gone when it is done, and nothing is asked twice.
        function test_the_shader_is_made_in_windows_of_its_own() {
            var made = createTemporaryObject(warmerMaker, bench), said = []
            made.make(Qt.resolvedUrl("../../src/qml/room/room.frag.qsb"), function (state) { said.push(state) })
            compare(made.windows.length, 2)
            verify(made.windows.every(function (w) { return w.width === 2 && w.height === 2 && (w.flags & Qt.WindowDoesNotAcceptFocus) && (w.flags & Qt.WindowTransparentForInput) }))
            made.over()
            compare(made.windows.length, 0)
            compare(said, ["ready"])
            made.over()
            compare(said, ["ready"])
        }

        // On the tour she is already talking when the view comes to rest at a new place: never a still picture and
        // a silent cat. (Not at the first place: what she says there depends on what her paw has just done.)
        function test_the_tour_talks_as_the_view_arrives() {
            var reader = install({ oldCore: true })
            var room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.privacy = false
            var clock = 0, spoke = [], still = [], off = [], at = -1, said = ""
            room.tourFromDoor()
            while (room.touring && clock < 200) {
                var x = room.me.x, z = room.me.z, yaw = room.me.yaw
                room.step(1 / 30); clock += 1 / 30
                if (room.tourAt < 0) continue
                if (room.tourAt !== at) { at = room.tourAt; spoke[at] = -1; still[at] = -1; said = room.catSaid }
                if (spoke[at] < 0 && room.catSaid !== "" && room.tourStage !== "go") spoke[at] = clock
                if (room.tourStage === "talk") off[at] = Math.hypot(room.me.x - room.tourStops[at].stand[0], room.me.z - room.tourStops[at].stand[1])
                var moving = Math.hypot(room.me.x - x, room.me.z - z) * 30 > 0.12 || Math.abs(room.me.yaw - yaw) * 30 > 0.12
                if (moving && (spoke[at] < 0 || still[at] < 0)) { if (spoke[at] < 0 || clock - spoke[at] < 3) still[at] = -1 }
                else if (!moving && spoke[at] > 0 && still[at] < 0) still[at] = clock
                if (room.tourStage === "ask" && room.catSaid !== "" && room.catLineT > 2) { if (room.tourStops[at].ask === "partyOff") room.party = false; else room.privacy = true }
            }
            verify(!room.touring, "the tour ends")
            verify(clock < 104, "and it is short (a voice is quicker than this reckons, by half a second a line): " + clock.toFixed(0) + " s")
            for (var i = 1; i < room.tourStops.length; i++) {
                var lead = still[i] - spoke[i]
                verify(spoke[i] > 0 && lead > 0.3 && lead < 2.5, "place " + i + ": she starts " + lead.toFixed(2) + " s before the view is still")
                verify(off[i] < 0.1, "place " + i + ": nothing keeps you from your spot, " + off[i].toFixed(2) + " m away")
            }
        }

        // A listed book is not always there any more: its reader's Shelf has to be opened within thirty days. She
        // recommends the ones whose reader was heard lately, never one whose reader has been silent for a month, and
        // says so when you ask her for that one.
        function test_bagira_leaves_books_alone_that_have_run_out() {
            var reader = install({}), lib = reader.shelf.library
            var room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            var day = 86400000, now = Date.now(), pubs = { fresh: "A".repeat(43) + "=", middle: "B".repeat(43) + "=", gone: "C".repeat(43) + "=", passer: "D".repeat(43) + "=" }
            function book(cid, title) { return { id: "id-" + cid, cid: cid, title: title, author: "Ann Reader", filename: cid + ".epub", size: 5, kind: "book", addedAt: now - 90 * day } }
            function row(w, pub) { return { cid: w.cid, seq: 1, sig: "c2ln" + w.cid, id: w.id, addedAt: w.addedAt, pub: pub } }
            function hear(pub, own, passed, daysAgo) {          // as the Store tells it: times in nanoseconds
                lib.applyDeliveryBody(JSON.stringify({ kind: "shelf", cid: "", works: own.concat(passed.map(function (p) { return p[0] })), pub: pub, sig: "x",
                    authored: own.map(function (w) { var r = row(w, pub); delete r.pub; return r }), heard: passed.map(function (p) { return row(p[0], p[1]) }) }), (now - daysAgo * day) * 1e6, "history")
            }
            var fresh = book("zDvFresh", "Fresh Paper"), middle = book("zDvMiddle", "Middle Paper"), gone = book("zDvGone", "Gone Paper"), old = book("zDvOld", "Old Paper")
            hear(pubs.gone, [gone], [], 41)
            hear(pubs.middle, [middle], [], 17)
            // somebody who is there now passes the silent reader's book on: that brings the list, not the file
            hear(pubs.passer, [], [[gone, pubs.gone], [middle, pubs.middle]], 0)
            verify(Math.abs(lib.quietFor("zDvGone") / day - 41) < 0.01, "silent for 41 days: " + lib.quietFor("zDvGone") / day)
            verify(Math.abs(lib.quietFor("zDvMiddle") / day - 17) < 0.01)
            compare(lib.quietFor("zDvOld"), -1, "not signed: nobody can tell")
            reader.shelf.shownMine = []
            function named() { var n = {}; for (var i = 0; i < 40; i++) { room.tipsTold = []; var t = room.nextTip(); if (t) n[t.title] = true; n[room.catBook()] = true } return Object.keys(n).sort() }

            reader.shelf.shownOthers = [gone]
            verify(!room.nextTip(true), "nothing to recommend"); compare(room.nextTip(), null); verify(!room.tellTip())
            reader.shelf.shownOthers = [gone, middle, old]
            compare(named(), ["Middle Paper", "Old Paper"], "never the one that has run out")
            hear(pubs.fresh, [fresh], [], 2)
            reader.shelf.shownOthers = [gone, middle, old, fresh]
            compare(named(), ["Fresh Paper"], "the one that is surely there, as long as there is one")

            room.tellBook("Gone Paper"); verify(room.bookSaid.indexOf("quiet for 41 days") > 0, room.bookSaid)
            room.tellBook("Fresh Paper"); verify(room.bookYes.indexOf(room.bookSaid) >= 0, room.bookSaid)
            room.tellBook("Old Paper"); verify(room.bookYes.indexOf(room.bookSaid) >= 0, "she does not claim what she cannot know: " + room.bookSaid)
            hear(pubs.gone, [gone], [], 0)
            room.tellBook("Gone Paper"); verify(room.bookYes.indexOf(room.bookSaid) >= 0, "its reader is back: " + room.bookSaid)
        }

        // In the doorway her portrait is the way into the tour: a click on her, or the last stop but one of the arrow keys
        // (which are heard before anything has been clicked).
        function test_her_portrait_starts_the_tour_data() { return [{ tag: "click" }, { tag: "keys" }, { tag: "keys, upwards" }] }
        function test_her_portrait_starts_the_tour(way) {
            var room = openRoom(install())
            tryCompare(room, "fade", 1, 5000)
            var her = findChild(room, "hero.tour"), face = findChild(room, "hero.tour.picture"), glow = findChild(room, "hero.tour.glow"), door = findChild(room, "hero")
            verify(her && face && glow && door)
            tryVerify(function () { return face.opacity === 1 && face.visible }, 5000, "she is there")
            tryVerify(function () { return glow.opacity > 0.5 }, 5000, "with the light round her")
            verify(!room.touring && !room.tourWanted)
            mouseMove(bench, 600, 90)
            tryVerify(function () { return !her.hot && glow.opacity < 0.55 }, 3000, "no hand on her")
            if (way.tag === "click") {
                var at = her.mapToItem(bench, face.width / 2, her.height / 2), dim = glow.opacity
                mouseMove(bench, at.x, at.y)
                tryVerify(function () { return her.hot && glow.opacity > dim + 0.2 }, 3000, "she brightens under the hand")
                keyClick(Qt.Key_Up)
                verify(!her.hot && door.cur === door.catStop - 1, "one light on the menu: the arrow keys take it from her, hand or no hand (stop " + door.cur + ")")
                mouseMove(bench, 600, 90); mouseMove(bench, at.x, at.y)
                verify(her.hot, "and the hand gives it back")
                mouseClick(bench, at.x, at.y)
            } else {
                if (way.tag === "keys") for (var i = 0; i < door.catStop + 1; i++) keyClick(Qt.Key_Down)      // (past the places and the plain lines under them)
                else for (var up = 0; up < 8 && !her.hot; up++) keyClick(Qt.Key_Up)      // (upwards past the four things to do with her: she is the stop before them)
                verify(her.hot, "the light of the menu stands on her (stop " + door.cur + ")")
                compare(door.cur, door.catStop)
                keyClick(Qt.Key_Return)
            }
            compare(room.mode, "roam")
            verify(room.touring || room.tourWanted, "her tour is on")
            tryVerify(function () { return her.opacity < 0.01 }, 5000, "and the portrait is gone with the menu")
        }
        // For the days round Christmas she has a hat on, in the room and on her portrait: it goes with the day and leaves nothing
        // behind. On the portrait it lies clear of the words over and beside her, in every window she fits in.
        function test_her_hat_comes_off_data() { return [{ tag: "1490 by 803", w: 1490, h: 803 }, { tag: "900 by 600", w: 900, h: 600 }, { tag: "820 by 560", w: 820, h: 560 }] }
        function test_her_hat_comes_off(size) {
            bench.width = size.w; bench.height = size.h
            var room = openRoom(install())
            tryCompare(room, "fade", 1, 5000)
            var face = findChild(room, "hero.tour.picture"), hat = findChild(room, "hero.tour.hat"), keys = findChild(room, "hero.keys")
            verify(face && hat && keys)
            room.festive = true
            tryVerify(function () { return hat.status === Image.Ready && hat.visible === face.visible }, 5000, "the hat is on her")
            wait(300)
            if (face.visible) {
                var at = hat.mapToItem(room, 0, 0), top = { name: "the hat", x: at.x + hat.width * 0.12, y: at.y + hat.height * 0.09, r: at.x + hat.width, b: at.y + hat.height * 0.8 }
                verify(at.x > face.mapToItem(room, 0, 0).x && top.r < face.mapToItem(room, face.width, 0).x, "between her ears")
                ;["hero.keys", "hero.tour.words", "hero.tour.words.left"].forEach(function (n) { var it = findChild(room, n), b = boxOf(room, it, n); if (it.visible) verify(apart(top, b), "clear of " + n + ": " + JSON.stringify([top, b])) })
            }
            room.showCat(); verify(room.kitty.hat, "and on her in the room")
            room.festive = false
            verify(!hat.visible && String(hat.source) === "", "it is off her portrait, and its picture is let go")
            room.showCat(); verify(!room.kitty.hat, "and off her in the room")
        }
        // Under the tour stands her ball of wool: a click on it, the last stop of the arrow keys, or G takes you into the
        // room, to the ball and into the first throw, which goes the way you were looking.
        function test_her_wool_starts_the_game_data() { return [{ tag: "click" }, { tag: "keys" }, { tag: "letter" }] }
        function test_her_wool_starts_the_game(way) {
            var room = openRoom(install())
            tryCompare(room, "fade", 1, 5000)
            var her = findChild(room, "hero.tour"), wool = findChild(room, "hero.wool"), ball = findChild(room, "hero.wool.way.picture"), door = findChild(room, "hero")
            verify(her && wool && door)
            tryVerify(function () { return ball.status === Image.Ready && ball.visible }, 5000, "the ball is there")
            mouseMove(bench, 600, 90)
            var yaw = room.me.yaw                          // (before the click: after it you turn to the ball and walk there)
            if (way.tag === "click") {
                var at = wool.mapToItem(bench, wool.width / 2, 16)
                mouseMove(bench, at.x, at.y)
                verify(her.woolHot && !her.hot, "one light on the menu, and it is on the wool")
                mouseClick(bench, at.x, at.y)
            } else if (way.tag === "keys") {
                for (var i = 0; i < 7 && !her.woolHot; i++) keyClick(Qt.Key_Up)
                verify(her.woolHot && !her.hot, "the light stands on the wool (stop " + door.cur + ")")
                keyClick(Qt.Key_Return)
            } else keyClick(Qt.Key_G)
            compare(room.mode, "roam")
            verify(!room.touring && !room.tourWanted, "no tour")
            ownPace(room)
            tryVerify(function () { if (room.play !== 3) room.step(0.05); return room.play === 3 }, 8000, "you walk to the wool and pick it up")
            for (var t = 0; t < 2.5 && room.play === 3; t += 0.05) room.step(0.05)
            verify(room.play === 1 || room.play === 4, "and it is thrown")
            verify((-room.ball.vx * Math.sin(yaw) - room.ball.vz * Math.cos(yaw)) / Math.hypot(room.ball.vx, room.ball.vz) > 0.95, "the way you were looking")
        }
        // The light round her on the menu is also round her ball of wool and round the words of her two lines: round
        // the ball as far on every side; round the words one gold line along the letters' outline and a light past it,
        // worked out from the letters themselves; and brighter where the menu's one light stands.
        function test_her_ball_and_her_two_lines_glow() {
            var room = openRoom(install())
            tryCompare(room, "fade", 1, 5000)
            var her = findChild(room, "hero.tour"), ball = findChild(room, "hero.wool.way.picture"), light = findChild(room, "hero.wool.way.light"), hers = findChild(room, "hero.tour.glow")
            verify(her && ball && light && hers)
            tryVerify(function () { return ball.status === Image.Ready && light.status === Image.Ready && light.visible }, 5000, "the ball has its light")
            tryVerify(function () { return hers.rise === 1 }, 5000)
            fuzzyCompare(light.x + light.width / 2, ball.x + ball.width / 2, 0.01)
            fuzzyCompare(light.y + light.height / 2, ball.y + ball.height / 2, 0.01)
            verify(light.width > ball.width * 2 && light.width < ball.width * 2.6, "it reaches about two thirds of the ball past its edge: " + light.width + " round " + ball.width)
            fuzzyCompare(light.opacity, 0.52, 0.01, "as strong as hers")
            var kids = ball.parent.children, order = []
            for (var i = 0; i < kids.length; i++) if (kids[i] === light || kids[i] === ball) order.push(kids[i] === light ? "light" : "ball")
            compare(order.join(" "), "light ball", "the light lies behind the ball")
            var names = ["hero.tour.way", "hero.wool.way", "hero.hoop.way", "hero.draw.way"]
            for (var n = 0; n < names.length; n++) {
                var glow = findChild(room, names[n] + ".glow"), words = findChild(room, names[n] + ".words")
                verify(glow && words, names[n])
                if (!findChild(room, names[n]).visible) continue          // (a row this window has no room for)
                verify(glow.visible && glow.opacity > 0.8, names[n] + " glows: " + glow.opacity)
                verify(glow.status !== ShaderEffect.Error, "its shader is there: " + glow.log)
                var a = glow.mapToItem(bench, 0, 0), b = words.mapToItem(bench, 0, 0)
                verify(a.x <= b.x - glow.reach && a.y <= b.y - glow.reach && a.x + glow.width >= b.x + words.width + glow.reach && a.y + glow.height >= b.y + words.height + glow.reach, "with room for all of it round the words")
                compare(glow.words.sourceItem, words, "and it is worked out from those very words")
                fuzzyCompare(glow.point.x * glow.width, 1, 0.001, "to the point")
                verify(glow.line > 0.4 && glow.line < 1 && glow.reach > 3 * glow.line, "a thin line, and the light past it")
                compare(words.style, Text.Normal, "the letters themselves are as they were")
            }
            var tourGlow = findChild(room, "hero.tour.way.glow"), woolGlow = findChild(room, "hero.wool.way.glow"), wool = findChild(room, "hero.wool")
            var dim = woolGlow.tail, at = wool.mapToItem(bench, wool.width / 2, 16)
            mouseMove(bench, 600, 90); mouseMove(bench, at.x, at.y)
            verify(her.woolHot)
            tryVerify(function () { return woolGlow.tail > dim + 0.2 && woolGlow.opacity > 0.99 && light.opacity > 0.75 }, 3000, "under the hand the wool's line and the ball are brighter")
            fuzzyCompare(tourGlow.tail, dim, 0.02, "and the tour's line is as it was")
            tryVerify(function () { return Math.abs(light.x + light.width / 2 - (ball.x + ball.width / 2)) < 0.01 && ball.rolled > 11 }, 3000, "the light rolls with the ball")
            var top = findChild(room, "hero.tour.way.words").mapToItem(bench, 20, 6)
            mouseMove(bench, top.x, top.y)
            verify(her.hot)
            tryVerify(function () { return tourGlow.tail > dim + 0.2 && Math.abs(woolGlow.tail - dim) < 0.02 }, 3000, "and so with the tour's line")
        }
        // (For the tests of the pages: where a part stands in the window, whether two parts keep apart, every part in
        // view that is of some kind, and the app's name at the top left.)
        function boxOf(room, item, name) { var p = item.mapToItem(room, 0, 0); return { name: name, x: p.x, y: p.y, r: p.x + item.width, b: p.y + item.height } }
        function apart(a, b) { return a.r <= b.x + 0.5 || b.r <= a.x + 0.5 || a.b <= b.y + 0.5 || b.b <= a.y + 0.5 }
        function everyOne(item, test, into) {
            into = into || []
            if (!item.visible) return into
            if (test(item)) into.push(item)
            for (var i = 0; i < item.children.length; i++) everyOne(item.children[i], test, into)
            return into
        }
        function appName(room) { for (var i = 0; i < room.children.length; i++) if (room.children[i].text === "Parallel Shelf") return room.children[i]; return null }

        // What no place of the menu leads to and the doorway does not show (the collection and the contributors are
        // behind you) has a plain line under the list of places: as wide as the list and no wider, inside the window, clear
        // of everything else on the page. The arrow keys reach the two as they reach the places, after them and before
        // Bagira, and Return or a click opens the card each of them always opened.
        function test_the_doorway_lists_what_is_behind_you_data() {
            return [{ tag: "1440 x 860", w: 1440, h: 860 }, { tag: "1100 x 720", w: 1100, h: 720 }, { tag: "900 x 560", w: 900, h: 560 }]
        }
        function test_the_doorway_lists_what_is_behind_you(size) {
            var reader = install({})
            reader.width = size.w; reader.height = size.h
            var room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            var door = findChild(room, "hero")
            tryCompare(door, "opacity", 1, 5000)
            wait(400)          // (Bagira makes way for the buttons)
            compare(room.width, size.w); compare(room.height, size.h)
            var lines = ["contributors"].map(function (n) { return findChild(room, "hero.go." + n) })
            verify(lines.every(function (l) { return l && l.visible }), "a line for the contributors")
            compare(door.unseen, ["contributors"], "the one behind you, and no other")
            lines.unshift(findChild(room, "place.easel")); compare(room.places[room.places.length - 1].key, "easel", "to paint and to see the pictures is one place, the fifth")
            verify(saying(lines[0]).indexOf("The Art") >= 0, saying(lines[0])); compare(saying(lines[1]), "The Contributors | \u2192")
            compare(everyOne(lines[1], function (it) { return it.cap !== undefined }).length, 0, "a plain line: no key on it")

            // under the places, one under the other, in the list's own width
            var list = boxOf(room, findChild(room, "hero.list"), "the list"), last = boxOf(room, findChild(room, "place." + room.places[room.places.length - 2].key), "the place before it")
            var a = boxOf(room, lines[0], "The Art"), b = boxOf(room, lines[1], "The Contributors")
            verify(Math.abs(a.y - last.b) < 0.5 && Math.abs(b.y - a.b) < 0.5, "under the places, one under the other: " + JSON.stringify([last, a, b]))
            verify(a.x === list.x && a.r === list.r && b.x === list.x && b.r === list.r, "from the list's left edge to its right one: " + JSON.stringify([list, a, b]))
            verify(b.b - b.y >= 24, "tall enough to press: " + (b.b - b.y))

            // in the window, and clear of every other part of the page
            var parts = [], names = ["hero.kicker", "hero.heading", "hero.says", "hero.keys", "hero.roam", "hero.privacy", "hero.room", "hero.tour.words", "whereAmI",
                                     "nav.door", "nav.shelves", "nav.desk", "nav.chair", "nav.easel"]
            room.places.slice(0, -1).forEach(function (p) { names.push("place." + p.key) })
            names.forEach(function (n) { var it = findChild(room, n); verify(it, n + " is there"); if (it.visible) parts.push(boxOf(room, it, n)) })
            parts.push(boxOf(room, appName(room), "the app's name"))
            var face = findChild(room, "hero.tour.picture")
            if (face.visible) { var q = face.mapToItem(room, face.width * 0.12, 8); parts.push({ name: "her face", x: q.x, y: q.y, r: q.x + face.width * 0.76, b: room.height }) }
            verify(parts.length >= names.length - 1, "all of it is in view but, in a low window, the paragraph: " + parts.length)
            ;[a, b].forEach(function (line) {
                verify(line.x >= 0 && line.y >= 0 && line.r <= room.width && line.b <= room.height, line.name + " is in the window: " + JSON.stringify(line))
                parts.forEach(function (other) { verify(apart(line, other), line.name + " lies on " + other.name + ": " + JSON.stringify([line, other])) })
            })

            // the arrow keys: the places, then the contributors, then Bagira's four: her tour, her wool, her hoop, her lessons
            compare(door.stops, room.places.length + 5)
            mouseMove(bench, 600, 90)
            keyClick(Qt.Key_Down)          // (the first press wakes the light where it rests)
            verify(door.lead && door.cur === 0)
            for (var i = 0; i < room.places.length - 1; i++) keyClick(Qt.Key_Down)
            verify(!lines[1].on && door.cur === room.places.length - 1, "the light is on The Art (stop " + door.cur + ")")
            keyClick(Qt.Key_Return)
            tryCompare(room, "panel", "collection", 8000, "Return takes you to the collection")
            room.closeCard(); keyClick(Qt.Key_Escape)        // (you stand at the pictures, free to walk: Esc is the menu)
            tryVerify(function () { return door.shown && door.opacity === 1 }, 5000, "back on the doorway")
            verify(!door.lead && door.cur === room.places.length - 1, "the light rests where it was")
            keyClick(Qt.Key_Down); keyClick(Qt.Key_Down)
            verify(lines[1].on, "and goes on to Contributors (stop " + door.cur + ")")
            keyClick(Qt.Key_Return)
            compare(room.panel, "contributors", "Return opens the contributors")
            room.closeCard()
            tryVerify(function () { return door.shown && door.opacity === 1 }, 5000)
            keyClick(Qt.Key_Up); keyClick(Qt.Key_Up)
            compare(door.cur, room.places.length - 1, "Up comes back the same way")
            keyClick(Qt.Key_Down); keyClick(Qt.Key_Down)
            verify(findChild(room, "hero.tour").hot, "after the two lines the light is on Bagira (stop " + door.cur + ")")
            keyClick(Qt.Key_Down)
            verify(findChild(room, "hero.tour").woolHot, "and then on her wool")
            var hers = findChild(room, "hero.tour"), more = [["hero.hoop.way", "hoopHot"], ["hero.draw.way", "drawHot"]]
            for (var m = 0; m < more.length; m++) if (findChild(room, more[m][0]).visible) { keyClick(Qt.Key_Down); verify(hers[more[m][1]], "then " + more[m][0] + " (stop " + door.cur + ")") }
            keyClick(Qt.Key_Down)
            compare(door.cur, 0, "and round to the first place: a row the window has no room for is no stop")

            // the hand: the light follows it, and a click opens the same card
            var at = lines[1].mapToItem(bench, lines[1].width / 2, lines[1].height / 2)
            verify(at.x < bench.width && at.y < bench.height, "the line is in the test's own window")
            mouseMove(bench, at.x, at.y - 2); mouseMove(bench, at.x, at.y)
            verify(lines[1].on && door.lead, "the light is under the hand")
            mouseClick(bench, at.x, at.y)
            compare(room.panel, "contributors")
            verify(!door.enabled, "and while the page fades away under the card, a press on the card is not a press on a line of it")
            at = lines[0].mapToItem(bench, lines[0].width / 2, lines[0].height / 2)
            room.closeCard()
            tryVerify(function () { return door.shown && door.opacity === 1 }, 5000)
            mouseMove(bench, 600, 90); mouseMove(bench, at.x, at.y)
            mouseClick(bench, at.x, at.y)
            tryCompare(room, "panel", "collection", 8000)
        }

        // The doorway in a low window. At 900 x 560 its first line stood under the app's name and its buttons on the status
        // line: below 640 high the paragraph is left out, and the page stands between the name and the status line with as
        // much air over it as under it, more than between two of its own rows. No row touches the next.
        function test_the_doorway_has_room_in_a_low_window_data() {
            return [{ tag: "900 x 560", w: 900, h: 560, says: false }, { tag: "900 x 600", w: 900, h: 600, says: false }, { tag: "1000 x 640", w: 1000, h: 640, says: true },
                    { tag: "1100 x 720", w: 1100, h: 720, says: true }, { tag: "1440 x 860", w: 1440, h: 860, says: true }]
        }
        function test_the_doorway_has_room_in_a_low_window(size) {
            var reader = install({})
            reader.width = size.w; reader.height = size.h
            var room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            var door = findChild(room, "hero")
            tryCompare(door, "opacity", 1, 5000)
            wait(400)
            var rows = []
            for (var i = 0; i < door.children.length; i++) {
                var row = door.children[i]
                if (row.visible && row.width > 0 && row.height > 0) rows.push(boxOf(room, row, row.objectName || "row " + i))
            }
            verify(rows.length >= 4, "the heading, the list, the buttons and what stands over them: " + JSON.stringify(rows))
            compare(saying(door).indexOf("No central shelf to close.") >= 0, size.says, "the paragraph, where the window has the room for it")
            for (i = 1; i < rows.length; i++)
                verify(rows[i].y - rows[i - 1].b >= 12, rows[i].name + " keeps off " + rows[i - 1].name + ": " + JSON.stringify([rows[i - 1], rows[i]]))
            var name = boxOf(room, appName(room), "the app's name"), status = boxOf(room, findChild(room, "whereAmI"), "the status line")
            var gap = rows[1].y - rows[0].b, over = rows[0].y - name.b, under = status.y - rows[rows.length - 1].b
            verify(over >= gap * 1.5 - 1, "air between the app's name and the page, more than between two of its rows (" + gap + "): " + over)
            verify(under >= gap * 1.5 - 1, "and as much between the page and the status line: " + under)
            verify(Math.abs(over - under) <= 2, "as much over the page as under it: " + over + " and " + under)
            // and nothing of the top row or of Bagira's corner on a row of the page
            var others = [status, name]
            ;["nav.door", "nav.shelves", "nav.desk", "nav.chair", "nav.easel", "hero.tour.words"].forEach(function (n) { var it = findChild(room, n); if (it && it.visible) others.push(boxOf(room, it, n)) })
            rows.forEach(function (r) {
                verify(r.x >= 0 && r.y >= 0 && r.r <= room.width && r.b <= room.height, r.name + " is in the window: " + JSON.stringify(r))
                others.forEach(function (o) { verify(apart(r, o), r.name + " lies on " + o.name + ": " + JSON.stringify([r, o])) })
            })
        }

        // Walk around and the state of the privacy switch stand once on the doorway: its own two buttons say them. At a
        // place and in the room, where those buttons are not, the top row and the status line say them; the six places of
        // the top row end where they ended meanwhile (the button's place is kept for it).
        function test_the_doorway_says_nothing_twice() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            var door = findChild(room, "hero")
            tryCompare(door, "opacity", 1, 5000)
            function walks() { return everyOne(room, function (it) { return it.text === "Walk around" }).length }
            function privacies() { return everyOne(room, function (it) { return typeof it.text === "string" && /^privacy[: ]/i.test(it.text) }).map(function (it) { return it.text }) }
            compare(walks(), 1, "Walk around, once on the doorway")
            compare(privacies(), ["Privacy: on"], "and the privacy switch, once")
            verify(findChild(room, "hero.roam").visible && !findChild(room, "nav.roam").visible, "the page's own button is the one")
            verify(findChild(room, "hero.privacy").visible && !findChild(room, "privacyState").visible)
            var first = findChild(room, "nav.door"), hatch = findChild(room, "nav.easel"), roam = findChild(room, "nav.roam")
            function stand() { return [first.mapToItem(room, 0, 0).x, hatch.mapToItem(room, hatch.width, 0).x] }      // (where the six places begin and end)
            var stood = stand()
            verify(stood[0] > 0 && stood[1] < room.width - roam.width, "the place of the top row's button is kept: " + stood[1] + " of " + room.width)
            room.go("shelves")
            tryCompare(room, "panel", "shelves", 8000)
            tryVerify(function () { return findChild(room, "nav.roam").visible && walks() === 1 }, 3000, "at a place the top row has it, once")
            compare(privacies(), ["privacy on"], "and the status line says how the switch stands")
            compare(stand(), stood, "the places of the top row have not moved")
            var gap = roam.mapToItem(room, 0, 0).x - stood[1]
            verify(gap >= 8 && roam.mapToItem(room, roam.width, 0).x <= room.width, "it stands after the last of them, in the window: " + gap)
            room.closeCard(); room.go("door")
            tryVerify(function () { return door.shown && door.opacity === 1 }, 8000, "back on the doorway")
            compare(walks(), 1); compare(privacies(), ["Privacy: on"])
            compare(stand(), stood)
            room.setMode("roam")
            tryVerify(function () { return findChild(room, "privacyState").visible }, 3000, "in the room the status line says it")
        }

        // What she says about a place stands beside her words on a small card, once the view is there, and is gone
        // before she leaves: never over her words. A notice that comes meanwhile stands on the line at the foot of the
        // window, under the card and under her words, and no notice card comes. The book the room was built around is on two.
        function test_the_tour_shows_a_card_of_each_place_data() {
            return [{ tag: "large", w: 1490, h: 803 }, { tag: "just tall enough", w: 940, h: 662 }, { tag: "just too low", w: 940, h: 640 }, { tag: "middle", w: 900, h: 600 }, { tag: "small", w: 700, h: 480 }]
        }
        function test_the_tour_shows_a_card_of_each_place(size) {
            var reader = install({ oldCore: true })
            reader.width = size.w; reader.height = size.h
            var room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            room.privacy = false
            var card = findChild(room, "tour.card"), title = findChild(room, "tour.card.title"), words = findChild(room, "cat.says"), notice = findChild(room, "notice"), line = findChild(room, "footLine")
            verify(card && title && words && notice && line)
            verify(card.opacity < 0.01, "no card before the tour")
            var seen = [], cur = "", tallest = 0
            room.tourFromDoor()
            for (var t = 0; t < 200 && room.touring; t += 0.05) {
                room.step(0.05)
                if (room.tourStage === "ask" && room.catSaid !== "" && room.catLineT > 2) { if (room.tourStops[room.tourAt].ask === "partyOff") room.party = false; else room.privacy = true }
                if (room.tourTells === cur) continue
                cur = room.tourTells
                verify(!card.shown, "the last one goes at once")
                if (cur === "") continue
                tryVerify(function () { return card.shown && card.opacity > 0.95 }, 3000, "a card for " + cur)
                seen.push(cur)
                compare(title.text, room.tourCardOf(cur)[1])
                compare(card.bound, cur === "shelves" || cur === "painting", "the book, at " + cur)
                compare(card.width, Math.min(card.low ? 300 : 404, room.width * 0.44), "one width for all of them")
                compare(card.strip, size.h >= 660 && !card.bound, "pictures at the head of a place's card")
                if (card.strip) { compare(card.height, tallest || card.height, "the places' cards are as tall as each other: " + cur); tallest = card.height }
                var says = findChild(room, "tour.card.line"), view = findChild(room, "tour.card.view")
                verify(card.bound || (says.text.length > 60 && !says.truncated), "and it says what the place is for, all of it: " + says.text)
                var parts = function (name) { return findChild(room, "tour.card.strip").children.filter(function (it) { return it.objectName === name }).length }
                compare(parts("tour.card.screen"), card.strip && cur === "desk" ? 3 : 0)
                compare(parts("tour.card.drawing"), card.strip && cur === "easel" ? 3 : 0, "three drawings from the easel")
                compare(!!view.part, cur === "delivery" || cur === "chair")
                if (view.part && card.strip) tryCompare(view, "status", Image.Ready, 5000)
                room.catSaid = room.catLines[room.catLine]
                room.say("\u201cA book with quite a long name\u201d has arrived at the hatch. Press 6 to go there.")
                tryVerify(function () { return line.news && line.opacity > 0.95 }, 1500, "the line at the foot says it")
                verify(!notice.up && notice.opacity < 0.05, "and no notice card comes over the tour")
                verify(card.y + card.height <= line.y && words.y + words.height <= line.y, "the line lies under the card and under her words: " + line.y)
                verify(card.y + card.height < words.y, "above her words: " + (card.y + card.height) + " " + words.y)
                verify(card.x > 0 && card.x + card.width < room.width / 2 + 60, "at the side")
                room.notice = ""
            }
            compare(seen, ["privacy", "shelves", "desk", "delivery", "chair", "painting", "easel"])
            verify(!card.shown, "and none when it is over")
        }

        // The easel's card shows what readers painted, the newest first; where that is not three pictures, some of the
        // lessons fill the strip, and its words say so.
        function test_the_easels_card_shows_the_newest_pictures() {
            var room = openRoom(install()), art = function (n) { return LessonBook.artOf(LessonBook.ALL[n]) }
            compare(room.tourArtOf().length, 3); verify(/Bagira's lessons/.test(room.tourCardOf("easel")[2]), room.tourCardOf("easel")[2])
            var keep = function (n) { tryVerify(function () { room.gallery.keep(art(n)); return room.pictures.length === n + 1 }, 5000, "kept, as soon as the gallery can"); wait(20) }
            keep(0)
            compare(room.newestArt(), [art(0)])
            compare(room.tourArtOf().length, 3); compare(room.tourArtOf()[0], art(0))
            verify(/^The first one here/.test(room.tourCardOf("easel")[2]))
            keep(1); compare(room.tourArtOf().slice(0, 2).sort(), [art(0), art(1)].sort()); verify(/^The first two here/.test(room.tourCardOf("easel")[2]))
            for (var i = 2; i < 5; i++) keep(i)
            compare(room.tourArtOf(), [art(4), art(3), art(2)], "the newest three, the last one first")
            verify(/^5 pictures hang here/.test(room.tourCardOf("easel")[2]), room.tourCardOf("easel")[2])
        }

        // A key stands before the words it belongs to: on the doorway's rows and on Bagira's two lines there, in the
        // line of the tour and where you look at her. It is lit through for the one thing to do just now and for nothing
        // else. And T has one name for ending her tour, wherever that is said, and one for starting it.
        function isKey(it) { return typeof it.cap === "string" && typeof it.lit === "boolean" && typeof it.hot === "boolean" }      // (the cap itself, not a row that names one)
        function keysOf(bar) {             // each key in view with the words after it: "T End the tour", and "(lit)" if it is
            return everyOne(bar, isKey).map(function (key) {
                var row = key.parent.children, word = null
                for (var i = 0, past = false; i < row.length && !word; i++) {
                    if (row[i] === key) past = true
                    else if (past && row[i].visible && typeof row[i].text === "string" && row[i].text !== "") word = row[i]
                }
                if (!word) return key.cap + " (no word after it)"
                var inRow = typeof key.parent.spacing === "number"          // (a row puts its parts in the order they are written; anywhere else the places say it)
                return key.cap + " " + word.text + (inRow || word.x >= key.x + key.width ? "" : " (the word is not after it)") + (key.lit ? " (lit)" : "")
            })
        }
        function test_a_key_stands_before_its_words() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            var door = findChild(room, "hero")
            tryCompare(door, "opacity", 1, 5000)
            wait(400)
            // the doorway: each place's own number before its name, Bagira's two letters before her two lines; none lit
            // while the light rests
            mouseMove(bench, 600, 90)
            room.places.forEach(function (p) {
                var row = findChild(room, "place." + p.key), key = everyOne(row, isKey)
                compare(key.length, 1, "one key on the row of " + p.key)
                compare(key[0].cap, String(Number(p.no)))
                var words = everyOne(row, function (it) { return it.parent === row && typeof it.text === "string" && it.text !== "" })
                verify(words.length >= 3, "its tense, its name and its arrow: " + saying(row))
                words.forEach(function (w) { verify(w.x >= key[0].x + key[0].width, "\u201c" + w.text + "\u201d stands after the key of " + p.key + ": " + w.x + ", the key ends at " + (key[0].x + key[0].width)) })
            })
            compare(keysOf(findChild(room, "hero.list")), ["2 Past", "3 Present", "4 Future", "5 Making"])
            compare(keysOf(findChild(room, "hero.tour.way")), ["T Tour with Bagira"])
            compare(keysOf(findChild(room, "hero.wool.way")), ["G Throw her the wool"])
            compare(keysOf(findChild(room, "hero.hoop.way")), ["B Basketball"]); compare(keysOf(findChild(room, "hero.draw.way")), ["L Learn to draw"])
            keyClick(Qt.Key_Down); keyClick(Qt.Key_Down); keyClick(Qt.Key_Down)
            compare(keysOf(findChild(room, "hero.list")), ["2 Past", "3 Present", "4 Future (lit)", "5 Making"], "the key of the row the light is on, and no other")
            for (var i = 0; i < door.catStop - 2; i++) keyClick(Qt.Key_Down)
            compare(keysOf(findChild(room, "hero.tour.way")), ["T Tour with Bagira (lit)"])
            compare(keysOf(findChild(room, "hero.list")), ["2 Past", "3 Present", "4 Future", "5 Making"])

            // in the room. (It is hidden so that nothing moves but by the test's own steps: for a look it is shown.)
            ownPace(room)
            room.setMode("roam")
            function run(seconds, until) { for (var t = 0; t < seconds && !(until && until()); t += 0.05) room.step(0.05); return !until || until() }
            function look(bar) { room.visible = true; var got = keysOf(bar); room.visible = false; return got }
            function shows(bar) { room.visible = true; var got = bar.visible; room.visible = false; return got }
            var line = findChild(room, "tour.options"), aim = findChild(room, "aimPrompt")
            run(0.5)
            // you look at her: her name, then what each key does with her; the one that is lit is E
            RoomLogic.catPut(room.kitty, "mid", "sit", 9999)
            room.me.x = room.kitty.x; room.me.z = room.kitty.z + 1.2; room.me.yaw = 0; room.me.pitch = -0.75
            run(0.2)
            compare(room.aimed && room.aimed[0], "cat", "you look at her")
            verify(shows(aim) && !shows(line))
            compare(look(aim), ["E Pet (lit)", "F Treat", "G Throw wool", "T Tour", "B Ask about a book"])
            // her tour, led: the line of the tour
            room.me.pitch = 0
            room.tourFromDoor()
            verify(room.guided && (room.touring || room.tourWanted))
            run(0.2)
            verify(shows(line) && !shows(aim))
            compare(look(line), ["W A S D Walk on your own", "T End the tour"])
            verify(run(40, function () { return room.tourStage === "ask" && room.catSaid !== "" }), "she asks for something (stage " + room.tourStage + ")")
            compare(look(line), [(room.tourAt === 0 ? "E Turn the party off" : "E Turn privacy on") + " (lit)", "W A S D Walk on your own", "T End the tour"], "what she waits for is the lit one")
            if (room.tourStops[room.tourAt].ask === "partyOff") room.party = false; else room.privacy = true
            verify(run(20, function () { return room.tourStage === "talk" && room.catSaid !== "" }), "she talks (stage " + room.tourStage + ")")
            compare(look(line), ["Space Next", "W A S D Walk on your own", "T End the tour"])
            // (your eyes were on the switch she asked for: they go back to her while she talks)
            var past = function () { var a = Math.atan2(-(room.kitty.x - room.me.x), -(room.kitty.z - room.me.z)) - room.me.yaw; return Math.abs(Math.atan2(Math.sin(a), Math.cos(a))) }
            verify(run(3, function () { return past() < 0.1 && !(room.aimed && room.aimed[0] !== "cat") }), "your eyes are on her again: " + past() + ", " + room.aimed)
            compare(room.tourStage, "talk")
            // on your own feet: the notice names T as the line does
            room.freeRoam()
            verify(!room.guided && room.notice.indexOf("T ends the tour.") >= 0, room.notice)
            verify(shows(line) !== shows(aim), "one of the two is there: the tour's line, or hers when it is she you look at")
            compare(look(shows(line) ? line : aim).pop(), "T End the tour")
            // and looking at her meanwhile
            RoomLogic.catPut(room.kitty, "mid", "sit", 9999)
            room.me.x = room.kitty.x; room.me.z = room.kitty.z + 1.2; room.me.yaw = 0; room.me.pitch = -0.75; room.idleT = 0
            room.step(0.05)
            if (room.aimed && room.aimed[0] === "cat" && !room.guided) compare(look(aim).pop(), "T End the tour")
            else verify(room.touring, "(she has moved on: the line of the tour has said it)")
            room.stopTour()
            verify(!room.touring && !room.tourWanted)
        }

        // The party lights are her entrance: she jumps for them, bows, and says what she was after: other music. You look at her
        // while she says so, and then at the switch she wants off.
        function test_she_makes_an_entrance_and_says_what_she_wanted() {
            var room = openRoom(install({})), bowed = 0, aside = 9, t = 0
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            room.tourFromDoor()
            for (; t < 40 && !(room.tourStage === "ask" && room.catSaid !== ""); t += 0.05) { room.step(0.05); if (room.party && room.kitty.bow > bowed) { bowed = room.kitty.bow; var a = Math.atan2(room.me.z - room.kitty.z, room.me.x - room.kitty.x) - room.kitty.a; aside = Math.abs(Math.atan2(Math.sin(a), Math.cos(a))) } }
            verify(room.party, "her paw found the switch")
            verify(bowed > 0.8, "she takes a bow: " + bowed); verify(aside < 0.4, "to you: off by " + aside)
            var asks = room.tourStops[room.tourAt].asks
            verify(asks.indexOf(room.catSaid) >= 0, room.catSaid)
            asks.forEach(function (line) { verify(/my request|I jumped/i.test(line) && /music|song/.test(line) && !/my paw/.test(line), "every one of them says what she was after: " + line) })
            verify(!room.tourSee, "your eyes are on her")
            for (t = 0; t < 9 && !room.tourSee; t += 0.05) room.step(0.05)
            compare(room.tourSee, room.tourStops[room.tourAt].see, "and then on the switch"); verify(room.catSaid !== "", "while she still speaks")
        }
        // She says "press E", and it is enough to press E: wherever you are and whatever you are at, you walk over and press it.
        function test_e_takes_you_to_the_switch_from_anywhere_data() {
            var from = ["across the room", "on your own feet, looking at a shelf", "at the desk", "in the armchair", "at the easel", "a card open", "a hand on her", "on the way to the shelves", "E twice"], rows = []
            from.forEach(function (f, i) { rows.push({ tag: f, from: f, stop: i % 2 }) })
            return rows
        }
        function test_e_takes_you_to_the_switch_from_anywhere(way) {
            var room = asked(way.stop), k = room.kitty, seat = ({ "at the desk": "desk", "in the armchair": "chair", "at the easel": "easel" })[way.from]
            room.me.x = 0.3; room.me.z = -0.6; room.me.yaw = 0.4
            if (way.from === "on your own feet, looking at a shelf") { room.freeRoam(); room.me.x = -1.7; room.me.z = -1.1; room.me.yaw = Math.PI / 2; room.me.pitch = -0.1; room.sync(); room.step(0.02); verify(room.aimed && room.aimed[0] !== "party" && room.aimed[0] !== "privacy", "you look at something else: " + room.aimed) }
            if (seat) { room.seat = seat; room.me.x = RoomLogic.SEATS[seat].x; room.me.z = RoomLogic.SEATS[seat].z; room.step(0.02) }
            if (way.from === "a card open") room.panel = "shelves"
            if (way.from === "a hand on her") { room.me.x = k.x - 0.35; room.me.z = k.z - 0.25; room.petStart(null); room.step(0.05); verify(room.petT < room.petLen) }
            if (way.from === "on the way to the shelves") { room.comeTo([-2.65, 1.15, -1.0], 1.10, [-1.92, -1.0], function () { room.panel = "shelves" }); room.step(0.05); verify(!!room.goTo) }
            compare(room.handOn, way.stop ? "privacy" : "party")
            room.forceActiveFocus(); keyClick(Qt.Key_E)
            if (way.from === "E twice") { for (var i = 0; i < 6; i++) room.step(0.05); keyClick(Qt.Key_E) }
            var turned = 0, was = way.stop ? room.privacy : room.party
            for (var t = 0; t < 12 && room.tourStage === "ask"; t += 0.05) { if (room.glide) wait(50); room.step(0.05); var is = way.stop ? room.privacy : room.party; if (is !== was) { was = is; turned++ } }
            compare(room.tourStage, "talk", "she goes on (after " + t + " s)"); compare(turned, 1, "pressed once")
            if (way.stop) verify(room.privacy, "privacy is on"); else verify(!room.party, "the party is off")
            compare(room.panel, ""); compare(room.seat, "")
            verify(Math.hypot(room.me.x - (way.stop ? -0.80 : 0.80), room.me.z - 2.25) < 0.9, "you stand at it: " + room.me.x + ", " + room.me.z)
            for (t = 0; t < 1.5; t += 0.05) room.step(0.05)
            compare(way.stop ? room.privacy : !room.party, true, "and it stays so")
            compare(room.tourHand, 0); if (room.guided) verify(room.catWatch, "she has your eyes again")
        }
        function test_a_walking_key_calls_the_switch_off() {
            var room = asked(1)
            room.me.x = 0.3; room.me.z = -1.0
            room.forceActiveFocus(); keyClick(Qt.Key_E); room.step(0.05); verify(!!room.goTo && room.tourHand > 0)
            keyClick(Qt.Key_S)
            for (var t = 0; t < 4; t += 0.05) room.step(0.05)
            verify(!room.privacy && !room.goTo && room.tourHand === 0 && room.tourStage === "ask", "you stay where you are, and she waits")
            keyClick(Qt.Key_E)
            for (t = 0; t < 8 && room.tourStage === "ask"; t += 0.05) room.step(0.05)
            verify(room.privacy, "and a second E takes you there after all")
        }
        // On your own feet a click is still a finger on what you look at.
        function test_a_click_on_your_own_feet_is_not_the_switch() {
            var room = asked(1)
            compare(room.clickOn, "privacy"); room.freeRoam()
            RoomLogic.catPut(room.kitty, "switch0", "sit", 9999)
            room.me.x = -1.7; room.me.z = -1.1; room.me.yaw = Math.PI / 2; room.me.pitch = -0.1; room.sync(); room.step(0.02)
            verify(room.aimed && room.clickOn === room.aimed[0] && room.clickOn !== "privacy"); compare(room.handOn, "privacy")
        }
        // The tour's line and the line at the foot stay inside a narrow window, in both languages.
        function test_what_she_asks_for_fits_a_narrow_window_data() {
            var rows = []; [700, 740, 780, 900].forEach(function (w) { [0, 1].forEach(function (stop) { [false, true].forEach(function (sr) { rows.push({ tag: w + (stop ? " privacy" : " party") + (sr ? " sr" : " en"), w: w, stop: stop, sr: sr }) }) }) })
            return rows
        }
        function test_what_she_asks_for_fits_a_narrow_window(way) {
            var room = asked(way.stop), was = Lang.serbian
            try {
                Lang.serbian = way.sr; room.width = way.w; room.visible = true; room.aimed = ["easel", 0]; wait(30)       // (a thing at the foot)
                var bar = findChild(room, "tour.options"), keys = findChild(room, "keysHint"), party = findChild(room, "partyState"), state = findChild(room, "privacyState")
                verify(bar.visible && bar.x >= 0 && bar.width <= way.w - 4, "the tour's line: " + bar.width + " of " + way.w)
                verify(findChild(room, "statusLine").x + state.x + state.width <= keys.x, "privacy beside the keys")
                if (party.visible) verify(findChild(room, "statusLine").x + party.x + party.width <= keys.x, "the party beside the keys")
            } finally { Lang.serbian = was }
        }
        function asked(stop) {              // the tour, at the moment she asks for the switch
            var room = openRoom(install({})), place = stop ? "switch0" : "party0"
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam"); room.privacy = false; room.party = !stop
            room.touring = room.guided = room.catWatch = room.kitty.tour = true
            RoomLogic.catPut(room.kitty, place, "sit", 9999)
            room.tourAt = stop; room.tourHit = !stop
            room.me.x = room.tourStops[stop].stand[0]; room.me.z = room.tourStops[stop].stand[1]
            room.tourBegin(room.tourStops[stop])
            for (var t = 0; t < 0.6; t += 0.05) room.step(0.05)
            compare(room.tourStage, "ask"); room.idleT = 0
            return room
        }
        // While she waits for a switch E is that switch, from the first moment: not her, though it is she you look at.
        function test_e_is_the_switch_she_asks_for_data() {
            var rows = []; [0, 1].forEach(function (stop) { [0, 0.5, 2, 4].forEach(function (after) { rows.push({ tag: (stop ? "privacy" : "party") + " after " + after, stop: stop, after: after }) }) })
            rows.push({ tag: "party, by a look of your own at her", stop: 0, after: 1, own: true })
            return rows
        }
        function test_e_is_the_switch_she_asks_for(way) {
            var room = openRoom(install({})), t = 0
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam"); room.privacy = false
            room.tourFromDoor()
            for (; t < 60 && !(room.tourStage === "ask" && room.tourAt === way.stop); t += 0.05) { room.step(0.05); if (way.stop && room.tourStage === "ask" && room.tourAt === 0) room.party = false }
            verify(room.tourStage === "ask" && room.tourAt === way.stop, "she asks")
            for (t = 0; t < way.after; t += 0.05) room.step(0.05)
            if (way.own) { room.me.yaw += 0.01; room.step(0.05); verify(room.guided && !room.catWatch) }
            verify(room.tourStage === "ask"); compare(room.handOn, way.stop ? "privacy" : "party")
            room.forceActiveFocus(); keyClick(Qt.Key_E)
            for (t = 0; t < 2.5; t += 0.05) { room.step(0.05); compare(room.petT < room.petLen || !!room.petGo, false, "she is not stroked") }
            if (way.stop) verify(room.privacy, "it is on"); else verify(!room.party, "they are off")
            compare(room.tourStage === "ask", false, "and she goes on")
        }
        // At the privacy switch your eyes go to the switch for as long as she speaks of it, whether it is on already or not,
        // and she turns to it and looks up herself before she turns to you.
        function test_at_the_privacy_switch_you_both_look_at_it_data() { return [{ tag: "it is on", on: true }, { tag: "it is off", on: false }] }
        function test_at_the_privacy_switch_you_both_look_at_it(way) {
            var room = openRoom(install({})), up = 0, seen = 0, talked = 0, turned = 0
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam"); room.privacy = way.on
            room.tourFromDoor()
            var off = function (from, yaw) { var a = Math.atan2(-(-0.80 - from.x), -(2.26 - from.z)) - yaw; return Math.abs(Math.atan2(Math.sin(a), Math.cos(a))) }
            for (var t = 0; t < 90 && room.tourAt < 2; t += 0.05) {
                room.step(0.05)
                if (room.tourStage === "ask" && room.catSaid !== "" && room.catLineT > 4) { if (room.tourAt === 0) room.party = false; else room.privacy = true }
                if (room.tourAt !== 1 || room.catSaid === "") continue
                up = Math.max(up, room.kitty.nod)
                var a = Math.atan2(2.27 - room.kitty.z, -0.80 - room.kitty.x) - room.kitty.a; if (Math.abs(Math.atan2(Math.sin(a), Math.cos(a))) < 0.5) turned++
                if (room.tourStage === "talk" && room.catLine === room.catLines.length - 1 && room.catLineT > 1.5) { talked++; if (off(room.me, room.me.yaw) < 0.12 && room.me.pitch > -0.45) seen++ }
            }
            compare(room.tourAt, 2, "she goes on to the shelves")
            verify(up > 0.55, "she looks up at it: " + up); verify(turned > 8, "turned to it: " + turned)
            verify(talked > 40 && seen > talked * 0.95, "and so do you, all the while she tells you about it: " + seen + " of " + talked)
        }

        // The tour sets off the moment it is asked for, and it always ends: with you doing nothing at all
        // (no switch pressed, no step taken) she asks, waits, reminds you aloud, gives up on each switch
        // and goes on. Everything she says goes to the voice, reminders too; she never walks through you.
        function test_the_tour_never_stalls_and_says_everything_aloud() {
            var reader = install({})
            var room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            room.privacy = false
            var nearest = 9, shown = [], last = ""
            function run(seconds) {
                for (var t = 0; t < seconds; t += 0.05) {
                    var x = room.kitty.x, z = room.kitty.z
                    room.step(0.05)
                    if (room.catSaid !== last) { last = room.catSaid; if (last) shown.push(last) }
                    if (room.kitty.y < 1.3 && (x !== room.kitty.x || z !== room.kitty.z))
                        nearest = Math.min(nearest, Math.hypot(room.kitty.x - room.me.x, room.kitty.z - room.me.z))
                }
            }
            run(1)
            room.tourFromDoor()
            verify(room.touring, "she is at rest: the tour is on at once")
            compare(room.tourStage, "go")
            var seconds = 0
            while (room.touring && seconds < 240) { run(1); seconds += 1 }
            verify(!room.touring, "the tour ends by itself, in " + seconds + " s")
            verify(seconds > 60, "and not by skipping what she has to say")
            // (Every line shown is a line of hers that went to the voice: catTalking is the only thing that
            // shows one while she talks. The stand-in core takes one line in 150 real milliseconds, and this
            // test runs faster than the clock, so what was shown is what is counted.)
            var said = shown.join(" | ")
            verify(said.indexOf("The switch. Press E. Your feet know the way.") >= 0, "she reminds you: " + said)
            verify(/the readers are the library/i.test(said), "her last line is said: " + said)
            verify(room.catLine < 0 || room.catLines.length > 0)
            verify(nearest > 0.3, "she came no nearer than " + nearest.toFixed(2) + " m while she moved")
        }

        // In Serbian she gives the whole of her tour in Serbian: every way each line can be put together, the mixnet on or off,
        // and then the tour itself, with you doing nothing and with you doing as she asks. Each line has a recording and that is
        // what is played; the system's English voice is given nothing.
        function test_her_tour_is_in_serbian_to_its_end_data() { return [{ tag: "nothing done", obeys: false }, { tag: "as she asks", obeys: true }] }
        function test_her_tour_is_in_serbian_to_its_end(way) {
            var reader = install({ voiceHere: true }), room = openRoom(reader), lib = reader.shelf.library
            tryCompare(room, "fade", 1, 5000)
            try {
                lib.catMuted = false; lib.setSerbian(true)
                tryCompare(lib, "herVoice", "here", 5000)
                var missing = [], many = function (l) { return !l ? [] : Array.isArray(l) ? l : [l] }
                for (var off of [false, true]) {
                    lib.mixnetOff = off; compare(room.mixnetOff !== "", off)
                    room.tourStops.forEach(function (stop) {
                        var firsts = many(stop.lines[0]), all = many(stop.asks).concat(many(stop.asksOn), many(stop.has), firsts)
                        many(stop.done).concat(many(stop.skip)).forEach(function (lead) { firsts.forEach(function (l) { all.push(lead + " " + l) }) })
                        stop.lines.slice(1).forEach(function (l) { all = all.concat(many(l)) })
                        all.forEach(function (l) { if (HerSerbian.serbian(l) === null || HerSerbian.spoken(HerSerbian.serbian(l)) === null) missing.push(l) })
                    })
                }
                lib.mixnetOff = false
                compare(missing, [], "a Serbian line, and its recording, for each of hers")
                ;["privacy", "shelves", "desk", "delivery", "chair", "painting", "easel"].forEach(function (key) {      // and the cards beside her
                    var c = room.tourCardOf(key); verify(Lang.t(c[0]) !== c[0], c[0])
                    c[2].split(/\. /).forEach(function (part) { part = part.replace(/\.?$/, "."); verify(Lang.t(part) !== part, "in Serbian: " + part) })
                })
                ownPace(room); room.setMode("roam"); room.privacy = false
                var shown = [], last = "", english = reader.basecamp.wordsSpoken.length
                room.tourFromDoor()
                for (var t = 0; t < 240 && room.touring; t += 0.05) {
                    room.step(0.05)
                    if (way.obeys && room.tourStage === "ask" && room.catSaid !== "" && room.catLineT > 2) { if (room.tourStops[room.tourAt].ask === "partyOff") room.party = false; else room.privacy = true }
                    if (room.catSaid !== last) { last = room.catSaid; if (last && room.catLine >= 0) shown.push(last) }      // (what she says, not a purr written small)
                }
                verify(!room.touring, "the tour ends by itself"); verify(shown.length > 10, shown.join(" | "))
                shown.forEach(function (l) { verify(HerSerbian.spoken(l) !== null, "in Serbian, and recorded: " + l) })
                wait(50)
                compare(reader.basecamp.linesSaid.filter(function (l) { return !/^sr\//.test(l) }), [], "and none of the English ones")
                verify(reader.basecamp.linesSaid.length > 0, "her recordings are played: " + reader.basecamp.linesSaid.length)
                compare(reader.basecamp.wordsSpoken.slice(english).filter(function (w) { return w !== "" }), [], "nothing for the English voice")
            } finally { lib.setSerbian(false) }
        }

        // You in her way: she goes round you, saying so at once and then not for a while; where there is no room she asks you to
        // move and waits a moment, and then she has thought of something else. She never just stands before you.
        function test_she_asks_you_to_move() {
            var reader = install({}), room = openRoom(reader), cat = room.kitty, me = room.me
            tryCompare(room, "fade", 1, 5000); ownPace(room); room.setMode("roam"); cat = room.kitty
            function sets(from, to, ahead) {              // she sets out, and you step in front of her
                room.catHush(); me.x = -1.2; me.z = 1.7; RoomLogic.catPut(cat, from, "sit", 9999); verify(RoomLogic.catSend(cat, to, me))
                for (var t = 0; t < 8 && !(cat.mode === "go" && cat.leg && cat.speed > 0.3); t += 0.05) room.step(0.05)
                verify(cat.leg, "on her way"); me.x = cat.x + ahead * Math.cos(cat.a); me.z = cat.z + ahead * Math.sin(cat.a)
            }
            function goes(seconds) { var said = "", still = 0, worst = 0, near = 9; for (var t = 0; t < seconds && cat.mode !== "rest"; t += 0.05) { var x = cat.x, z = cat.z, a = cat.a; room.step(0.05); if (room.catSaid && !said) said = room.catSaid; still = cat.mode === "go" && Math.hypot(cat.x - x, cat.z - z) < 0.002 && Math.abs(cat.a - a) < 0.005 ? still + 0.05 : 0; worst = Math.max(worst, still); near = Math.min(near, Math.hypot(cat.x - me.x, cat.z - me.z)) } return { said: said, worst: worst, near: near } }
            sets("mid", "door", 0.55)
            var w = goes(15)
            verify(room.wayRound.indexOf(w.said) >= 0, "she says so: " + w.said); compare(cat.place, "door", "and goes round you"); verify(w.worst < 1, "without standing there: " + w.worst.toFixed(2)); verify(w.near > 0.24, "and not through you: " + w.near.toFixed(2))
            sets("mid", "door", 0.55); w = goes(15); compare(w.said, "", "not every time"); compare(cat.place, "door")
            room.wayRest = 0; cat.wayRest = 0
            for (var i = 0; i < 12; i++) { room.kitty.inWay = "round"; room.wayRest = 0; room.catHush(); room.step(0.05); verify(room.wayRound.indexOf(room.catLines[0]) >= 0) }
            // no room: you stand on the very spot she is going to
            room.catHush(); cat.wayRest = 0; me.x = -1.2; me.z = 1.7; RoomLogic.catPut(cat, "mid", "sit", 9999); verify(RoomLogic.catSend(cat, "door", me)); var at = RoomLogic.CAT_PLACES.door.at; me.x = at[0]; me.z = at[2]
            w = goes(20); verify(room.wayBarred.indexOf(w.said) >= 0, "she asks: " + w.said); verify(w.worst > 1.5 && w.worst < 7, "and waits for you, not for ever: " + w.worst.toFixed(1)); verify(cat.place !== "door"); verify(cat.wait < 1, "then she goes elsewhere")
            // with a card open, or while she shows you round, she has no words for it
            room.catHush(); room.wayRest = 0; room.panel = "desk"; cat.inWay = "barred"; room.asksWay("barred"); compare(room.catLine, -1); room.panel = ""
        }

        // You come in and put the party on: she puts it out, once, and says so. Put it on again and it stays on.
        function test_she_puts_the_party_out_when_you_have_just_come_in() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000); ownPace(room); room.setMode("roam")
            var cat = room.kitty, me = room.me
            function runs(seconds, until) { for (var t = 0; t < seconds; t += 0.05) { room.step(0.05); if (until && until()) return true } return !until }
            RoomLogic.catPut(cat, "mid", "sit", 9999); me.x = 0.74; me.z = 1.64; me.yaw = Math.PI
            room.toggleParty(); verify(room.party); compare(room.offStage, 1)
            runs(3); verify(room.party, "you stand at the switch yourself: she does not go through you"); verify(Math.hypot(cat.x - me.x, cat.z - me.z) > 0.24)
            me.x = -0.6; me.z = 0.2
            verify(runs(30, function () { return !room.party }), "she jumps at it"); verify(cat.y > 0.8, "with her paw, at the top of her jump: " + cat.y.toFixed(2))
            verify(runs(8, function () { return room.offSays.indexOf(room.catSaid) >= 0 }), "and has a word to say: " + room.catSaid); compare(cat.y, 0)
            verify(runs(20, function () { return room.catLine < 0 }))
            room.toggleParty(); compare(room.offStage, 0); runs(25); verify(room.party, "on again, it stays on"); room.toggleParty()
            // not when you have been here a while, and again the next time you come in
            room.setMode("menu"); room.setMode("roam"); runs(1); room.inFor = 200; room.toggleParty(); compare(room.offStage, 0); room.toggleParty()
            room.setMode("menu"); room.setMode("roam"); room.toggleParty(); compare(room.offStage, 1); room.toggleParty(); compare(room.offStage, 0, "you put it out yourself")
        }

        // Her voice is an extra. Without it she is read, not heard; what she has no Serbian line for she says as before.
        function test_in_serbian_she_is_heard_with_her_own_voice_or_only_read() {
            var reader = install({}), room = openRoom(reader), lib = reader.shelf.library, core = reader.basecamp
            tryCompare(room, "fade", 1, 5000)
            var line = "Mrr. Over here.", heard = function () { return core.wordsSpoken.filter(function (w) { return w !== "" }) }
            try {
                lib.catMuted = false
                compare(lib.herVoice, "", "in English nobody asks for it")
                room.catAloud(room.her(line)); tryCompare(core, "linesSaid", ["en/M04"], 2000); compare(heard(), [], "her English lines are recorded too")
                core.englishVoice = false; core.linesSaid = []          // (a core that has none: the system's voice, as before)
                room.catAloud(room.her(line)); tryVerify(function () { return heard().length === 1 }, 2000); compare(heard()[0], "Over here."); compare(core.linesSaid, [])
                room.catAloud(room.her(line)); room.catAloud(""); wait(80); compare(heard().length, 1, "hushed at once: it does not come after all")
                core.englishVoice = true
                lib.setSerbian(true)
                tryCompare(lib, "herVoice", "none", 5000)
                compare(room.her(line), "Mrr. Ovamo."); compare(room.her("No Serbian for this."), "No Serbian for this.")
                room.catAloud(room.her(line)); wait(60)
                compare(heard().length, 1, "written, and nothing read out by the English voice"); compare(core.linesSaid, [])
                compare(core.wordsSpoken[core.wordsSpoken.length - 1], "", "but what was being said stops")
                core.voiceHere = true; lib.herVoice = "here"
                room.catAloud(room.her(line)); tryVerify(function () { return core.linesSaid.length === 1 }, 2000); compare(core.linesSaid[0], "sr/M04")
                room.catAloud("No Serbian for this."); tryVerify(function () { return heard().length === 2 }, 2000)
                lib.catMuted = true; room.catAloud(room.her(line)); wait(60); compare(core.linesSaid.length, 1, "muted is muted"); lib.catMuted = false
                core.voiceHere = false                    // (the file was taken away meanwhile)
                room.catAloud(room.her(line)); tryCompare(lib, "herVoice", "none", 2000)
                verify(room.lineSecs("Mrr. Ovamo.") >= 1.2, "up for as long as the recording takes")
                // a whole speech in one language: with one line missing she keeps to English
                room.catTalks(["Mrr. Over here.", "No Serbian for this."]); compare(room.catLines, ["Mrr. Over here.", "No Serbian for this."])
                room.catTalks(["Mrr. Over here.", "Mrr. A treat first."]); compare(room.catLines, ["Mrr. Ovamo.", "Mrr. Prvo poslastica."])
            } finally { lib.setSerbian(false); lib.catMuted = false }
        }

        // Put into Serbian without her voice here, the app offers it once, on the card that tells of a book.
        function test_her_voice_is_offered_when_the_app_is_put_into_serbian() {
            var reader = install({}), room = openRoom(reader), lib = reader.shelf.library, core = reader.basecamp
            tryCompare(room, "fade", 1, 5000)
            var card = findChild(room, "arrival"), title = findChild(room, "arrival.title"), go = findChild(room, "arrival.go"), later = findChild(room, "arrival.later"), language = findChild(room, "hero.language")
            var press = function (it) { var at = it.mapToItem(bench, it.width / 2, it.height / 2); mouseClick(bench, at.x, at.y) }
            try {
                lib.setSerbian(false); lib.voiceLater = false; tryVerify(function () { return !card.visible }, 3000)
                language.clicked(); room.catVoice("meow"); compare(room.catSaid, "Mrr. Mjau."); room.catSaid = ""
                tryVerify(function () { return card.shown && card.opacity > 0.95 }, 5000, "offered at once")
                compare(findChild(room, "arrival.kicker").text, "Bagira govori srpski"); compare(title.text, "Njen glas, oko 34\u00a0MB"); compare(go.label, "Preuzmi"); compare(later.label, "Ne sada")
                verify(findChild(room, "arrival.bagira").visible, "with her picture"); compare(room.waiting, 0, "no book")
                verify(go.mapToItem(card, go.width, go.height).x <= card.width && later.mapToItem(card, later.width, later.height).x <= card.width && later.mapToItem(card, 0, later.height).y <= card.height)
                press(later)
                tryVerify(function () { return !card.visible }, 3000); verify(lib.voiceLater); compare(core.calls.filter(function (c) { return c.method === "fetchExtra" }).length, 0, "nothing is fetched")
                room.setMode("roam"); room.setMode("menu"); wait(100); verify(!card.shown, "not asked again")
                language.clicked(); language.clicked()
                tryVerify(function () { return card.shown && card.opacity > 0.95 }, 5000, "chosen again, offered again")
                core.extraError = { voice: "It is not there to download at the moment." }
                press(go)
                tryVerify(function () { return /^Njen glas nije stigao/.test(Lang.t(room.notice)) }, 3000, "says so when there is nowhere to fetch it from: " + room.notice)
                verify(!card.shown && lib.herVoice === "none")
                core.extraError = ({})
                room.notice = ""; language.clicked(); language.clicked()
                tryVerify(function () { return card.shown }, 5000)
                room.key({ key: Qt.Key_Y, text: "y", modifiers: 0, isAutoRepeat: false, accepted: false })
                tryCompare(lib, "herVoice", "here", 3000); compare(Lang.t(room.notice), "Stigao je Bagirin glas na srpskom.")
                tryVerify(function () { return core.linesSaid.length === 1 }, 2000, "and she says a word in it")
                language.clicked(); language.clicked(); wait(100); verify(!card.shown, "it is here: nothing to offer")
            } finally { lib.setSerbian(false); lib.voiceLater = false }
        }
        function test_an_older_core_is_not_asked_for_her_voice_again() {
            var reader = install({ oldCore: true }), room = openRoom(reader), lib = reader.shelf.library, core = reader.basecamp
            tryCompare(room, "fade", 1, 5000)
            try {
                lib.setSerbian(true); wait(300)
                compare(lib.herVoice, ""); verify(!lib.voiceOffer); verify(!lib.voiceAgain.running); verify(!findChild(room, "arrival").shown)
                room.catAloud(room.her("Mrr. Over here.")); compare(core.linesSaid, [])
            } finally { lib.setSerbian(false) }
        }
        // What she says in Serbian fits where the English did: over her picture in the doorway, and over the room.
        function test_her_serbian_lines_fit_data() { return [{ tag: "large", w: 1440, h: 860 }, { tag: "middle", w: 1000, h: 680 }, { tag: "small", w: 700, h: 480 }] }
        function test_her_serbian_lines_fit(size) {
            var reader = install({ voiceHere: true }), room = openRoom(reader)
            reader.width = size.w; reader.height = size.h; bench.width = size.w; bench.height = size.h
            tryCompare(room, "fade", 1, 5000)
            try {
                Lang.serbian = true
                var card = find(room, "hero.cat.says"), english = {}
                room.doorLines.forEach(function (l) { room.doorSaid = l; english[l] = card.clear(); room.doorSaid = room.her(l); verify(room.doorSaid !== l, "in Serbian: " + l); if (english[l]) verify(card.clear(), "room for: " + room.doorSaid) })
                room.doorHush(); room.setMode("roam")
                var says = findChild(room, "cat.says")
                HerSerbian.LINES.forEach(function (l) {
                    room.catSaid = l[3]; var p = says.mapToItem(room, 0, 0)
                    verify(p.x >= 0 && p.y >= 60 && p.x + says.width <= room.width && p.y + says.height <= room.height, l[0] + ": " + [p.x, p.y, says.width, says.height])
                })
                room.catSaid = ""
            } finally { Lang.serbian = false }
        }

        // A book open to read: she stops in the middle of her sentence, says nothing new, makes no sound
        // of her own, and talks again once the book is put down.
        function test_she_keeps_quiet_while_you_read() {
            failOnWarning(/ReaderPanel\.qml.*Unable to assign/)      // (a book with no author named is still a book)
            var reader = install({})
            var room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            function run(seconds) { for (var t = 0; t < seconds; t += 0.05) room.step(0.05) }
            room.catTalks(["One.", "Two."])
            tryVerify(function () { run(0.5); return room.catSaid === "One." }, 8000)
            verify(!room.quiet)
            room.shelf.reading = { title: "A book", filename: "a.txt" }
            verify(room.quiet, "a book is open")
            compare(room.catSaid, "", "she stops at once")
            tryVerify(function () { return reader.basecamp.wordsSpoken[reader.basecamp.wordsSpoken.length - 1] === "" }, 2000, "and so does the voice")   // (the core is told a moment later)
            var sounds = reader.basecamp.soundsPlayed.length
            room.sound("meow"); room.sound("purr")
            compare(reader.basecamp.soundsPlayed.length, sounds, "none of her own sounds")
            verify(room.covered, "the room's clock stands still behind the book")
            room.shelf.reading = null
            verify(!room.quiet)
            run(0.5)
            compare(room.catSaid, "One.", "the line she was cut off in, again")
        }

        // Behind another tab nobody sees the room: its clock stands, she stops in the middle of her line and says it again
        // when you are back. The party's music is the one thing that goes on.
        function test_the_room_waits_behind_another_tab() {
            var reader = install({}), room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            room.setMode("roam")
            var from = room.clock; tryVerify(function () { return room.clock > from }, 3000, "it runs")
            room.catTalks(["One.", "Two."])
            tryCompare(room, "catSaid", "One.", 8000)
            bench.isActiveTab = false
            compare(room.catSaid, "", "she stops at once")
            tryVerify(function () { return reader.basecamp.wordsSpoken[reader.basecamp.wordsSpoken.length - 1] === "" }, 2000, "and so does the voice")   // (the core is told a moment later)
            from = room.clock; wait(400); compare(room.clock, from, "the clock stands")
            bench.isActiveTab = true
            tryCompare(room, "catSaid", "One.", 4000, "the line she was cut off in, again")
            verify(room.clock > from && room.clock < from + 4, "it goes on from where it stood")
            room.party = true; verify(room.music)
            bench.isActiveTab = false; verify(room.music, "the party goes on")
            room.party = false; verify(!room.music)
        }

        // Called off before it began (she was up in the air, you went back to the menu): nothing stays set.
        function test_a_tour_called_off_leaves_her_free() {
            var reader = install({})
            var room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            function run(seconds) { for (var t = 0; t < seconds; t += 0.05) room.step(0.05) }
            run(1)
            room.kitty.mode = "go"; room.kitty.path = []; room.kitty.y = 0.5
            room.kitty.leg = { to: "desk", how: "jump", from: [room.kitty.x, 0.5, room.kitty.z], at: [-1.5, 0.8, -1.56], t: 0, turned: true, quick: false, far: 1, rise: 0.3 }
            room.tourFromDoor()
            compare(room.tourWanted, 1, "she has to land first")
            room.startTour()
            compare(room.tourWanted, 0, "T stops a tour that has not begun, too")
            verify(!room.kitty.tour && !room.kitty.fast && !room.guided)
            room.kitty.mode = "go"; room.kitty.y = 0.5
            room.tourFromDoor()
            if (room.tourWanted) { room.setMode("menu"); room.tourWait(0.6); room.tourWait(0.6); room.tourWait(0.1) }
            verify(!room.tourWanted && !room.kitty.tour && !room.kitty.fast && !room.guided, "back at the menu she is her own cat again")
        }

        // The wool or a treat is still in play and you ask for the tour: that ends, and she sets off.
        function test_the_tour_starts_after_wool_or_a_treat_data() { return [{ tag: "wool" }, { tag: "treat" }] }
        function test_the_tour_starts_after_wool_or_a_treat(what) {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            function run(seconds) { for (var t = 0; t < seconds; t += 0.05) room.step(0.05) }
            run(1)
            compare(room.kitty.mode, "rest")
            if (what.tag === "wool") room.throwWool(); else room.feedCat()
            tryVerify(function () { if (!room.play && !room.meal) run(0.25); return room.play > 0 || room.meal > 0 }, 8000, "you have it in your hand (the wool you fetch first)")
            run(0.3)
            room.kitty.mode = "rest"; room.kitty.path = []; room.kitty.leg = null
            room.startTour()
            verify(room.touring && room.play === 0 && room.meal === 0, "that is over")
            var x = room.kitty.x, z = room.kitty.z
            run(4)
            verify(Math.hypot(room.kitty.x - x, room.kitty.z - z) > 0.3, "she is on her way")
        }

        // At a shelf the arrows go from book to book, by the row up and down, and the shelf comes along.
        function test_arrows_at_a_shelf() {
            var reader = install(), room = openRoom(reader), books = []
            tryCompare(room, "fade", 1, 5000)
            for (var i = 0; i < 23; i++) books.push({ cid: "zDvArrow" + i, title: "Book " + i, filename: "b" + i + ".pdf", size: 5, kind: "book" })
            reader.shelf.shownOthers = books
            room.setMode("roam"); room.panel = "shelves"; room.forceActiveFocus()
            var rows = find(room, "others.rows"), screen = room.shelfUp
            verify(rows); verify(screen); tryCompare(rows, "count", 23, 3000)
            function at() { return screen.picked ? books.findIndex(function (b) { return b.cid === screen.picked.cid }) : -1 }
            var across = rows.across
            keyClick(Qt.Key_Right); compare(at(), 0, "the first book in view")
            keyClick(Qt.Key_Right); compare(at(), 1)
            keyClick(Qt.Key_Left); compare(at(), 0)
            keyClick(Qt.Key_Left); compare(at(), 0, "nothing before the first")
            keyClick(Qt.Key_Down); compare(at(), across)
            keyClick(Qt.Key_Up); compare(at(), 0)
            keyClick(Qt.Key_Up); compare(at(), 0)
            keyClick(Qt.Key_End); compare(at(), 22)
            tryVerify(function () { return Math.round(rows.contentY + rows.height) === Math.round(Math.ceil(23 / across) * rows.cellHeight) }, 2000, "the last row is whole in view")
            keyClick(Qt.Key_Down); compare(at(), 22)
            for (i = 0; i < 23; i++) {
                keyClick(Qt.Key_Left)
                var top = Math.floor(at() / across) * rows.cellHeight
                tryVerify(function () { return top >= rows.contentY - 1 && top + rows.cellHeight <= rows.contentY + rows.height + 1 }, 1000, "book " + at() + " is in view")
            }
            compare(at(), 0); compare(room.panel, "shelves")
            keyClick(Qt.Key_Escape); compare(room.panel, "")
        }

        // A narrow card has room for the list or for the chosen book, and the book lies over the list. The way back stands
        // over the book, at the top left: a press on it, or Esc, brings the list back with the search as it was, and only
        // the next Esc leaves the card. Where the list stays beside the book there is nothing to go back to, and Esc
        // leaves the card, as its corner says.
        function test_a_book_over_the_list_has_its_way_back() {
            var reader = install(), room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            threeShelves(reader, room, "zDvWay")
            var was = room.at, narrow = 0, beside = 0
            for (var size of [[1440, 860], [1100, 720], [900, 560]]) {
                sized(reader, room, size[0], size[1])
                for (var card of [["shelves", "others", "Book 1"], ["mine", "mine", "Own 1"], ["yours", "table", "Kept 0"]]) {
                    var what = card[0] + " at " + size.join("x")
                    room.panel = ""; room.panel = card[0]; room.forceActiveFocus()
                    var screen = room.shelfUp, rows = find(room, card[1] + ".rows"), finder = find(room, card[1] + ".find"), way = find(room, card[1] + ".tolist")
                    verify(!!screen && !!rows && !!finder, what); verify(!!way, "the way back is part of the card, " + what)
                    tryCompare(screen, "opacity", 1, 3000)
                    finder.text = card[2]                              // (a search that leaves one of its books)
                    tryCompare(rows, "count", 1, 2000, "one book by that name, " + what + ": " + screen.all.length + " on it, " + room.mine.length + " and " + room.others.length + " in the room")
                    var choose = function () { pressAt(rows.itemAtIndex(0).book); tryVerify(function () { return !!screen.picked }, 2000, "a press on a book chooses it, " + what) }
                    choose()
                    compare(room.panel, card[0], what); compare(room.mode, "menu", what); compare(room.at, was, what)
                    if (screen.wide) {
                        beside++
                        verify(!way.visible, "beside the list there is nothing to go back to, " + what)
                        verify(rows.visible && finder.visible, "the list and the search stay where they are, " + what)
                        compare(room.escBack, false, what)
                        keyClick(Qt.Key_Escape); compare(room.panel, "", "Esc leaves the card, " + what)
                        continue
                    }
                    narrow++
                    verify(way.visible && !rows.visible && !finder.visible, "the book lies over the list, and the way back shows, " + what)
                    var q = boxIn(screen, way), cover = boxIn(screen, find(room, card[1] + ".cover"))
                    fuzzyCompare(q.x, 36, 0.5, "at the left, where what the card holds begins, " + what)
                    verify(q.y >= 100 && q.b <= cover.y + 0.5, "over the book, " + what + ": " + q.y + " to " + q.b + ", the cover from " + cover.y)
                    verify(q.r <= screen.width - 36 && q.b <= screen.height, "inside the card, " + what)
                    compare(room.escBack, true, "Esc is called back, " + what)
                    pressAt(way)
                    verify(!screen.picked, "a press on it puts the book down, " + what)
                    verify(rows.visible && finder.visible && !way.visible, "and the list is back, " + what)
                    compare(finder.text, card[2], "the search as it was, " + what); compare(rows.count, 1, what)
                    compare(room.panel, card[0], "the card is still open, " + what); compare(room.mode, "menu", what); compare(room.at, was, what)
                    choose()
                    keyClick(Qt.Key_Escape)
                    verify(!screen.picked, "Esc puts the book down first, " + what); compare(room.panel, card[0], what)
                    verify(rows.visible && finder.visible, what); compare(finder.text, card[2], "the search as it was, " + what); compare(rows.count, 1, what)
                    compare(room.escBack, false, what)
                    keyClick(Qt.Key_Escape); compare(room.panel, "", "and the next Esc leaves the card, " + what)
                    compare(room.mode, "menu", what); compare(room.at, was, what)
                }
            }
            compare(narrow, 3, "the three cards at 900x560"); compare(beside, 6)
        }

        // The foot of a shelf's card is the same on all three: at the left what you do here, in one order, at the right
        // the three shelves in one order, each in its own place. The shelf you are at is marked and is no button; the
        // other two take you to their cards. Each card has one filled yellow button: adding a book, or reading the chosen one.
        function test_the_foot_of_a_shelf_card_is_the_same_on_all_three() {
            var reader = install(), room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            threeShelves(reader, room, "zDvFoot")
            var was = room.at, cards = [["shelves", "shelves", "others"], ["mine", "mine", "mine"], ["yours", "table", "table"]]
            var parts = ["add", "pc", "ask", "others", "mine", "table"], says = ["Add a book", "Get books", "Ask for a book", "Parallel Shelf", "Your Shelf", "Reading Shelf"]
            function only(panel, what) { compare(room.panel, panel, what); compare(room.mode, "menu", "the menu did not hear it, " + what); compare(room.at, was, "nor its places, " + what) }
            for (var size of [[1440, 860], [1100, 720], [900, 560]]) {
                sized(reader, room, size[0], size[1])
                var first = null
                for (var c = 0; c < 3; c++) {
                    var what = cards[c][0] + " at " + size.join("x"), tag = cards[c][1]
                    room.panel = ""; room.panel = cards[c][0]
                    var screen = room.shelfUp; tryCompare(screen, "opacity", 1, 3000)
                    var items = parts.map(function (n) { return find(room, tag + "." + n) })
                    verify(items.every(function (it) { return !!it && it.visible }), "its six parts are there, " + what)
                    var boxes = items.map(function (it) { return boxIn(screen, it) })
                    for (var i = 0; i < 6; i++) {
                        compare(items[i].label, says[i], what)
                        verify(boxes[i].x >= 36 - 0.5 && boxes[i].r <= screen.width - 36 + 0.5 && boxes[i].b <= screen.height - 12, says[i] + " is inside the card, " + what)
                        if (i) verify(boxes[i - 1].r + 7.5 <= boxes[i].x, says[i - 1] + " stands before " + says[i] + " and clear of it, " + what)
                    }
                    fuzzyCompare(boxes[0].x, 36, 0.5, "what you do begins at the left margin, " + what)
                    fuzzyCompare(boxes[5].r, screen.width - 36, 0.5, "the shelves end at the right margin, " + what)
                    verify(boxes[3].x - boxes[2].r >= 24, "the two groups stand apart, " + what)
                    verify(boxes[3].y >= boxes[0].y && boxes[3].b <= boxes[0].b + 0.5, "in one line, " + what + ": the shelves " + boxes[3].y + " to " + boxes[3].b + ", the buttons " + boxes[0].y + " to " + boxes[0].b)
                    var at = boxes.map(function (q) { return [q.x, q.r, q.b - screen.height, q.y - screen.height].map(Math.round).join(" ") }).join("; ")
                    if (first === null) first = at; else compare(at, first, "each part where it stands on the first card, " + what)
                    for (i = 3; i < 6; i++) compare(items[i].here, i - 3 === c, says[i] + (i - 3 === c ? " is marked, " : " is not marked, ") + what)
                    for (i = 0; i < 3; i++) verify(items[i].outlined === (i > 0 || tag === "table"), says[i] + (i > 0 || tag === "table" ? " is outlined, " : " is the filled one, ") + what)
                    pressAt(items[3 + c]); wait(60)
                    only(cards[c][0], "a press on the shelf you are at does nothing, " + what); compare(room.panelTrail.length, 0, what)
                    // a book is chosen: reading it is the filled one, and the foot stays as it is
                    var rows = find(room, cards[c][2] + ".rows"); pressAt(rows.itemAtIndex(0).book); tryVerify(function () { return !!screen.picked }, 2000, what)
                    verify(items[0].outlined, "with a book chosen, adding one is outlined, " + what); verify(!find(room, cards[c][2] + ".read").outlined, "and reading it is the filled one, " + what)
                    compare(items.map(function (it) { var q = boxIn(screen, it); return [q.x, q.r, q.b - screen.height, q.y - screen.height].map(Math.round).join(" ") }).join("; "), first, "the foot does not move for it, " + what)
                    screen.chosen = null
                }
                // going: the other shelves, the notes and the desk's computer, and nothing else
                var tagged = size.join("x")
                room.panel = ""; room.panel = "shelves"; tryCompare(find(room, "shelves"), "opacity", 1, 3000)
                pressAt(find(room, "shelves.mine")); only("mine", tagged); tryCompare(find(room, "mine"), "opacity", 1, 3000)
                pressAt(find(room, "mine.table")); only("yours", tagged); tryCompare(find(room, "yours"), "opacity", 1, 3000)
                compare(find(room, "yours").tab, "reading", "it opens on the books you mean to read, " + tagged)
                pressAt(find(room, "table.others")); only("shelves", tagged); tryCompare(find(room, "shelves"), "opacity", 1, 3000)
                pressAt(find(room, "shelves.ask")); only("requests", tagged)
                room.panel = ""; room.panel = "mine"; tryCompare(find(room, "mine"), "opacity", 1, 3000)
                pressAt(find(room, "mine.pc")); only("pc", tagged)
                room.panel = ""
            }
        }

        // The reading corner: its two lists stand at the left over the search in every size of window, and a press on
        // one shows it. The card has no filled yellow button until a book is chosen; then reading it is the one.
        function test_the_reading_corner_has_its_lists_at_the_left_and_no_yellow_before_a_book() {
            var reader = install(), room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            threeShelves(reader, room, "zDvCorner")
            var was = room.at
            function filled(card) {
                var l = []
                var walk = function (it) { if (!it.visible) return; if (it.bright === true && it.label !== undefined) l.push(it.objectName); for (var i = 0; i < it.children.length; i++) walk(it.children[i]) }
                walk(card); return l.sort().join(" ")
            }
            for (var size of [[1440, 860], [1100, 720], [900, 560]]) {
                var what = size.join("x")
                sized(reader, room, size[0], size[1])
                room.panel = ""; room.panel = "chair"
                var screen = room.shelfUp, tabs = find(room, "table.tabs"), finder = find(room, "table.find"), rows = find(room, "table.rows")
                compare(screen.objectName, "yours"); tryCompare(screen, "opacity", 1, 3000)
                compare(screen.tab, "reading", what); tryCompare(rows, "count", 3, 2000)
                var where = function (w) {
                    var t = boxIn(screen, tabs), f = boxIn(screen, finder.parent)
                    verify(tabs.visible && finder.visible, w)
                    fuzzyCompare(t.x, 36, 0.5, "the lists begin at the left margin, " + w); fuzzyCompare(f.x, t.x, 0.5, "where the search begins, " + w)
                    verify(t.b <= f.y + 0.5 && f.y - t.b <= 16, "and stand over it, " + w + ": they end at " + t.b + ", it begins at " + f.y)
                    verify(t.r <= screen.width - 36 && t.y >= 100, "inside the card, under its title, " + w)
                    return [t.x, t.y].map(Math.round).join(" ")
                }
                var at = where("the Reading Shelf, " + what)
                compare(filled(screen), "", "no filled yellow button while no book is chosen, " + what)
                pressAt(rows.itemAtIndex(0).book); tryVerify(function () { return !!screen.picked }, 2000, what)
                compare(filled(screen), "table.read", "a book is chosen: reading it is the one filled button, " + what)
                screen.chosen = null
                pressAt(find(room, "table.tab.audio")); compare(screen.tab, "audio", "a press on a list's name shows it, " + what)
                compare(room.panel, "chair", what); compare(room.mode, "menu", what); compare(room.at, was, what)
                compare(where("the audiobooks, " + what), at, what); compare(filled(screen), "", what)
            }
        }

        // The chosen book has a frame and a light close round it, which end at its board; its cover beside the list
        // stands on a board of its own with lamplight behind it. Words longer than the cover: the board keeps to the cover.
        function test_the_lights_of_a_chosen_book() {
            var reader = install(), room = openRoom(reader), books = []
            tryCompare(room, "fade", 1, 5000)
            for (var i = 0; i < 23; i++) books.push({ cid: "zDvLight" + i, title: i === 1 ? "The Decline and Fall of the Roman Empire, with Notes on Everything That Came After It" : "Book " + i, author: i === 1 ? "Edward Gibbon, and a Great Many Others Besides Who Helped Him With It" : "Someone", filename: "b" + i + ".pdf", size: 5, kind: "book" })
            reader.shelf.shownOthers = books
            room.setMode("roam"); room.panel = "shelves"; room.forceActiveFocus()
            var rows = find(room, "others.rows"), light = find(room, "others.light"), cover = find(room, "others.cover"), board = find(room, "others.coverboard"), lamp = find(room, "others.coverlight"), words = find(room, "others.words"), cut = 0
            tryCompare(rows, "count", 23, 3000)
            verify(!light.visible, "nothing chosen, no light")
            keyClick(Qt.Key_Right); tryCompare(light, "visible", true, 1000)
            function at(item, x, y) { return item.mapToItem(room, x, y) }
            function check(n) {
                var cell = rows.itemAtIndex(n), book = cell.book, foot = at(cell, 0, rows.board).y
                tryVerify(function () { var l = at(light, light.width / 2, 0).x, b = at(book, book.width / 2, 0).x; return Math.abs(l - b) <= 1 }, 1000, "round its own book")
                fuzzyCompare(at(light, 0, light.height).y, foot, 1, "it ends at the board")
                var stand = at(cover, 0, cover.height).y
                fuzzyCompare(at(board, 0, 0).y, stand, 1, "the cover stands on its board")
                fuzzyCompare(at(lamp, 0, lamp.height).y, stand, 1, "and the light comes up from behind it")
                fuzzyCompare(at(lamp, lamp.width / 2, 0).x, at(cover, cover.width / 2, 0).x, 1)
                var clear = at(words, 0, words.height).y <= stand + 1, ends = at(board, board.width, 0).x <= at(words, 0, 0).x + 1
                verify(clear || ends, "no word crosses the board"); verify(ends !== clear, "and it is no shorter than it must be"); if (ends) cut++
            }
            check(0)
            keyClick(Qt.Key_Right); wait(50); check(1)
            keyClick(Qt.Key_Down); wait(300); check(1 + rows.across)
            room.width = 1400; room.height = 820; wait(300); keyClick(Qt.Key_Home); keyClick(Qt.Key_Right); wait(300); check(1)
            verify(cut > 0, "one of them had more words than its cover is high")
        }

        // Three shelves. The Parallel Shelf has every book anybody put there, you among them, and one you take stays in
        // its place; Your Shelf has what this machine passes on, which leaves out what came through the mixnet; the
        // Reading Shelf only what you marked. Putting a book back takes it off Your Shelf and off no other.
        function test_what_stands_on_each_shelf() {
            var reader = install(), room = openRoom(reader), lib = reader.shelf.library
            var on = threeShelves(reader, room, "zDvWhich")
            function names(list) { return list.map(function (w) { return w.title }) }
            compare(names(room.added).sort(), ["Kept 0", "Kept 1", "Own 0", "Own 1", "Own 2"])
            compare(names(room.readingList).sort(), ["Book 3", "Kept 0", "Own 0"])
            var all = names(room.parallel); compare(all.length, 14)
            compare(all.filter(function (t, i) { return all.indexOf(t) !== i }).length, 0, "each book once")
            compare(room.standing, [14, 5, 3, 0]); verify(room.howMany("shelves").indexOf("14 books") > 0 && room.howMany("mine").indexOf("5 books") > 0)
            // a book is taken: the Parallel Shelf stays as it is
            lib.keepWork(on.others[4], "", ""); reader.shelf.refreshNow()
            tryVerify(function () { return room.added.length === 6 }, 3000)
            compare(names(room.parallel), all, "each book where it stood")
            compare(names(room.readingList).sort(), ["Book 3", "Kept 0", "Own 0"], "taking a book marks nothing")
            // one through the mixnet is not passed on
            lib.setPrivate(on.others[5].cid, true); lib.keepWork(on.others[5], "", ""); reader.shelf.refreshNow()
            tryVerify(function () { return room.quietly.length === 1 }, 3000)
            compare(room.added.length, 6, "not on Your Shelf"); compare(names(room.parallel), all); verify(room.isKept(on.others[5]))
            // how the cards mark them
            room.panel = "shelves"; var card = room.shelfUp
            function mark(title) { return card.markOf(room.parallel.filter(function (w) { return w.title === title })[0]) }
            compare(["Own 0", "Kept 0", "Book 4", "Book 5", "Book 6"].map(mark), ["yours", "on your shelf", "on your shelf", "on this machine", ""])
            // and back
            lib.removeKept(on.others[4]); reader.shelf.refreshNow()
            tryVerify(function () { return room.added.length === 5 }, 3000)
            compare(names(room.parallel).sort(), all.slice().sort())
        }

        // The bookcases are as full as the shelves are: a place in the picture the shader reads for every book, none for
        // more, and nothing at all under the Reading Shelf's part when both shelves are bare.
        function test_the_bookcases_hold_the_books_there_are() {
            var reader = install(), room = openRoom(reader), art = find(room, "readingArt")
            room.wanted = "x"; room.warm = true                     // (the lists are only written out where the full room is drawn)
            reader.shelf.shownOthers = []; reader.shelf.shownMine = []
            tryCompare(room, "standing", [0, 0, 0, 0], 3000)
            tryVerify(function () { return room.drawing && art.inCases.length === 0 }, 3000); tryCompare(art, "height", 2048, 3000)
            var on = threeShelves(reader, room, "zDvCase")
            tryVerify(function () { return art.inCases.length === 19 }, 3000)
            compare(art.inCases.filter(function (b) { return b.line === 0 }).map(function (b) { return b.title }), room.parallel.map(function (w) { return w.title }))
            compare(art.inCases.filter(function (b) { return b.line === 2 }).map(function (b) { return b.place }), [0, 1, 2, 3, 4])
            tryCompare(art, "height", 2048 + 64 + 3 * 56, 3000, "set a few at a time, and then all at once in the picture")
            reader.shelf.shownOthers = books(400)
            tryVerify(function () { return art.inCases.filter(function (b) { return b.line < 2 }).length === 240 }, 5000, "as many as the two cases hold")
            verify(art.inCases.every(function (b) { return b.place < 120 && b.thick * 0.2 < 39.5 }), "each in its place, and none wider than it")
        }

        // What you do with a chosen book stands in fixed places. No button moves or changes its size when "Keep" turns
        // into "On its way…", when the book is on its way or in the hatch, or when "Put it back" asks whether
        // you are sure. "Read it" and "Save a copy" stand in one place on every shelf's card. Every button is inside the
        // card, in view and apart from the others, and what takes something away comes last, apart from the rest.
        function test_the_buttons_of_a_chosen_book_keep_their_places() {
            var reader = install(), room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            var on = threeShelves(reader, room, "zDvBtn")
            var names = ["read", "keep", "save", "shelve", "edit", "back2", "done", "stop"], away = ["back2", "done", "stop"]
            function look(pre, what) {              // the buttons that show, each with its box in the card
                var screen = room.shelfUp, block = find(room, pre + ".do"), l = []
                verify(!!block && block.visible, "the place of its buttons, " + what)
                names.forEach(function (n) { var it = find(room, pre + "." + n); verify(!!it, n); if (it.visible) { var q = boxIn(screen, it); q.name = n; q.says = it.label; q.at = boxIn(block, it); l.push(q) } })
                l.forEach(function (q) { verify(q.x >= 36 - 0.5 && q.r <= screen.width - 36 + 0.5 && q.y >= 100 && q.b <= screen.height - 82 + 0.5, q.name + " is inside the card and in view, " + what + ": " + [q.x, q.y, q.r, q.b]) })
                for (var i = 0; i < l.length; i++) for (var j = i + 1; j < l.length; j++)
                    verify(l[i].r + 7.5 <= l[j].x || l[j].r + 7.5 <= l[i].x || l[i].b + 7.5 <= l[j].y || l[j].b + 7.5 <= l[i].y, l[i].name + " and " + l[j].name + " stand apart, " + what)
                var gone = l.filter(function (q) { return away.indexOf(q.name) >= 0 }), rest = l.filter(function (q) { return away.indexOf(q.name) < 0 }), edge = boxIn(screen, block).r
                gone.forEach(function (g) { rest.forEach(function (n) { verify(g.y >= n.b || (Math.abs(g.y - n.y) < 0.5 && g.x >= n.r + 23.5), g.name + " comes after " + n.name + " and apart from it, " + what) }) })
                if (gone.length) fuzzyCompare(Math.max.apply(null, gone.map(function (g) { return g.r })), edge, 0.5, "what takes something away ends the last row, " + what)
                var read = l.filter(function (q) { return q.name === "read" })[0], save = l.filter(function (q) { return q.name === "save" })[0]
                verify(!!read && !!save, what)
                compare([read.at.x, read.at.y, save.at.x, save.at.y].map(Math.round).join(" "), "0 0 0 44", "reading and saving in their places, " + what)
                return l
            }
            function same(a, b, what) {            // the buttons both have stand where they stood, as large as they were
                var both = 0
                a.forEach(function (q) { var p = b.filter(function (o) { return o.name === q.name })[0]; if (!p) return; both++
                    compare([p.x, p.y, p.r, p.b].map(Math.round).join(" "), [q.x, q.y, q.r, q.b].map(Math.round).join(" "), q.name + " (" + q.says + ", then " + p.says + ") stands as it stood, " + what) })
                verify(both >= 2, what)
            }
            function says(l, name) { var q = l.filter(function (o) { return o.name === name })[0]; return q ? q.says : "" }
            function pick(pre, w, what) { var screen = room.shelfUp; screen.chosen = w; tryVerify(function () { return !!screen.picked && screen.picked.cid === w.cid }, 2000, what); wait(40) }
            for (var size of [[1440, 860], [1100, 720], [900, 560]]) {
                var tagged = size.join("x")
                sized(reader, room, size[0], size[1])
                // the Parallel Shelf: Keep, on its way, kept; the book on its way and in the hatch
                room.panel = ""; room.panel = "shelves"; tryCompare(room.shelfUp, "opacity", 1, 3000)
                var far = on.others[2], what = "a book of the Parallel Shelf, " + tagged
                pick("others", far, what)
                var plain = look("others", what); compare(says(plain, "keep"), "Keep"); compare(says(plain, "shelve"), "Add to Reading Shelf"); compare(says(plain, "read"), "Read it")
                compare(plain.map(function (q) { return q.name }).join(" "), "read keep save shelve edit", what)
                var k = {}; k[far.cid] = far.title; room.keepingNow = k
                var coming = look("others", "being kept, " + tagged); compare(says(coming, "keep"), "On its way…"); same(plain, coming, "while it is being kept, " + tagged)
                room.keepingNow = ({})
                room.setComing(far.cid, 0.42); var half = look("others", "on its way, " + tagged); compare(says(half, "read"), "On its way  ·  42%"); same(plain, half, "on its way, " + tagged)
                room.setComing(far.cid, 1); var there = look("others", "in the hatch, " + tagged); compare(says(there, "read"), "At the hatch  ·  Read it"); same(plain, there, "in the hatch, " + tagged)
                room.setComing(far.cid, -1)
                room.shelve(far, true); room.notice = ""
                var shelved = look("others", "put on the Reading Shelf, " + tagged); compare(says(shelved, "shelve"), "On the Reading Shelf  ✓"); same(plain, shelved, "on the Reading Shelf, " + tagged)
                room.shelve(far, false); room.notice = ""
                // a book that is on this machine stands here as well, and can only be opened
                for (var have of [on.own[1], on.kept[1]]) {
                    pick("others", have, tagged)
                    var here = look("others", "a book you have, " + tagged); compare(says(here, "read"), "Open it"); compare(here.map(function (q) { return q.name }).join(" ").replace(" edit", ""), "read save shelve", tagged)
                }
                // Your Shelf: reading has the row, and Stop sharing ends the last one
                room.panel = ""; room.panel = "mine"; tryCompare(room.shelfUp, "opacity", 1, 3000)
                pick("mine", on.own[1], tagged)
                var own = look("mine", "a book of your own, " + tagged); compare(own.map(function (q) { return q.name }).join(" "), "read save shelve edit stop", tagged)
                compare(says(own, "read"), "Open it", tagged)
                // one you took stands there too: Put it back asks once
                pick("mine", on.kept[1], tagged)
                var back = look("mine", "a book you took, " + tagged); compare(says(back, "back2"), "Put it back"); compare(back.map(function (q) { return q.name }).join(" "), "read save shelve back2", tagged)
                pressAt(find(room, "mine.back2"))
                var sure = look("mine", "asked whether you are sure, " + tagged); compare(says(sure, "back2"), "Sure? Put it back"); same(back, sure, "asked whether you are sure, " + tagged)
                verify(room.isKept(on.kept[1]), "asked, not done"); compare(room.panel, "mine"); compare(room.mode, "menu")
                room.shelfUp.sure = false
                // the Reading Shelf's own list: a book is taken off it at the end
                room.panel = ""; room.panel = "chair"; tryCompare(room.shelfUp, "opacity", 1, 3000); compare(room.shelfUp.tab, "reading")
                pick("table", on.others[3], tagged); var r1 = look("table", "a far book on the Reading Shelf, " + tagged); compare(r1.map(function (q) { return q.name }).join(" "), "read keep save edit done", tagged)
                pick("table", on.kept[0], tagged); var r2 = look("table", "a kept book on the Reading Shelf, " + tagged); compare(r2.map(function (q) { return q.name }).join(" "), "read save back2 done", tagged)
                compare(says(r1, "keep"), "Keep"); compare(says(r2, "read"), "Open it", tagged)
                pick("table", on.own[0], tagged); var r3 = look("table", "a book of your own on the Reading Shelf, " + tagged); compare(r3.map(function (q) { return q.name }).join(" "), "read save edit done", tagged)
                room.panel = ""
            }
        }

        // The hand on a book shows it beside the list. The quick way over the others to the buttons does not, nor a hand at rest.
        function test_pointing_at_a_book_shows_it() {
            var reader = install(), room = openRoom(reader), books = []
            tryCompare(room, "fade", 1, 5000)
            for (var i = 0; i < 23; i++) books.push({ cid: "zDvPoint" + i, title: "Book " + i, filename: "b" + i + ".pdf", size: 5, kind: "book" })
            reader.shelf.shownOthers = books
            room.setMode("roam"); room.forceActiveFocus()
            var rows = find(room, "others.rows"), screen = room.shelfUp || findChild(room, "shelves")
            function place(n) { return rows.mapToItem(room, ((n % rows.across) + 0.5) * rows.cellWidth, Math.floor(n / rows.across) * rows.cellHeight + rows.cellHeight * 0.4) }
            function at() { return screen.picked ? books.findIndex(function (b) { return b.cid === screen.picked.cid }) : -1 }
            function glide(from, to, ms) { for (var k = 1, n = Math.round(ms / 10); k <= n; k++) { mouseMove(room, from.x + (to.x - from.x) * k / n, from.y + (to.y - from.y) * k / n); wait(8) } }
            verify(rows); var first = place(0), second = place(1)
            mouseMove(room, second.x, second.y)
            room.panel = "shelves"; tryCompare(screen, "opacity", 1, 3000); tryCompare(rows, "count", 23, 3000); verify(screen.wide)
            first = place(0); second = place(1); var third = place(2)
            wait(400); compare(at(), -1, "a hand that was there already chooses nothing")
            mouseMove(room, second.x + 3, second.y + 3); tryVerify(function () { return at() === 1 }, 2000, "pointed at")
            glide(second, third, 600); tryVerify(function () { return at() === 2 }, 2000, "and the next one")
            glide(third, first, 600); tryVerify(function () { return at() === 0 }, 2000, "and back")
            // quickly over the whole row to the buttons
            var button = find(room, "others.read"), b = button.mapToItem(room, button.width / 2, button.height / 2)
            glide(first, Qt.point(b.x, b.y), 40); wait(300)                 // (a few long steps: on a busy machine many short ones are a slow hand)
            compare(at(), 0, "the book is still there when you come to its buttons")
            // the keys go on from it, and the hand that lies there does not take the shelf back
            mouseMove(room, first.x, first.y); wait(300); compare(at(), 0)
            keyClick(Qt.Key_Right); compare(at(), 1); wait(400); compare(at(), 1, "the keys have it")
            mouseMove(room, first.x + 4, first.y + 4); tryVerify(function () { return at() === 0 }, 2000, "until the hand moves")
            mouseClick(room, third.x, third.y); compare(at(), 2, "a click shows it at once")
        }

        // Basecamp gives a view the keyboard when it hears one of its Shortcuts, but only one it finds among the objects the
        // view owns: what a Repeater makes is not among them. findChild() looks the same way for what is no Item.
        function test_basecamp_finds_the_shortcuts_of_the_room() {
            var reader = install({}), room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            reader.width = bench.width - 40; mouseMove(bench, bench.width - 10, 10); wait(50)
            room.forceActiveFocus(); room.keysReal = false; room.pointerCame = false
            var own = function (name) { var it = findChild(room, name); verify(it && it.sequence !== undefined, name + " is found"); return it }
            for (var n = 1; n <= 6; n++) verify(own("number." + n).enabled, "number " + n + " is heard")
            ;["W", "A", "S", "D", "Up", "Down", "Left", "Right", "E", "F", "G", "T", "B", "M", "Y", "N", "Space", "Return", "L", "-", "+", "=", "Home", "End", "Esc"]
                .forEach(function (k) { compare(own("lent." + k).on, k !== "Up" && k !== "Down" && k !== "Return", k + ": the doorway's menu has its own for three of them") })
        }

        // Behind another tab the room still counts as shown, but the keys are for the app in front. And one press counts
        // once, however often Basecamp runs the Shortcut for it.
        function test_keys_behind_another_tab_and_runs_of_one_press() {
            var reader = install({}), room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            reader.width = bench.width - 40; mouseMove(bench, bench.width - 10, 10); wait(50)
            room.setMode("roam"); room.forceActiveFocus(); room.keysReal = false; room.pointerCame = false
            verify(room.heard && room.lending)
            bench.isActiveTab = false
            verify(!room.heard && !room.lending, "another tab is in front")
            bench.isActiveTab = true
            verify(room.heard && room.lending)
            reader.shelf.library.lookStep = 0
            var plus = findChild(room, "lent.+"), step = room.lookStep
            plus.activated(); plus.activated(); plus.activated()
            compare(room.lookStep, step + 1, "one press, run three times")
            wait(600)
            plus.activated()
            compare(room.lookStep, step + 2, "the next press counts again")
            reader.shelf.library.lookStep = 0
        }

        // Before the first click Basecamp gives a view no keys: Shortcuts hear them for it. A held key is held until its repeats stop.
        function test_keys_before_the_first_click() {
            var reader = install({}), room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            reader.width = bench.width - 40; mouseMove(bench, bench.width - 10, 10); wait(50)          // (the test before may have left the pointer over the room)
            room.setMode("roam"); room.forceActiveFocus(); room.keysReal = false; room.pointerCame = false
            verify(room.lending)
            room.keyLent(Qt.Key_W, "w")
            verify(room.held.fwd, "you walk")
            wait(300); verify(room.held.fwd, "still: a repeat may come")
            for (var i = 0; i < 5; i++) { room.keyLent(Qt.Key_W, "w"); wait(60) }
            verify(room.held.fwd)
            tryVerify(function () { return !room.held.fwd }, 2000, "the repeats have stopped: you stand")
            room.pointerCame = true
            verify(!room.lending, "the pointer is over something else: its keys are not taken")
            room.pointerCame = false; verify(room.lending)
            keyPress(Qt.Key_D); verify(room.held.right)
            keyRelease(Qt.Key_D); verify(!room.held.right); verify(room.keysReal, "a key heard going up: the view has the keyboard")
            verify(!room.lending)
            // W was only lent, and the first the room hears itself is another key going up: W would be held for ever
            room.keysReal = false; room.keyLent(Qt.Key_W, "w"); verify(room.held.fwd)
            keyPress(Qt.Key_D); verify(room.held.right)
            keyRelease(Qt.Key_D); verify(!room.held.fwd && !room.held.right, "you stand")
            // the same key, still held down, goes on until it comes up
            room.keysReal = false; room.keyLent(Qt.Key_W, "w"); room.keysReal = true; keyPress(Qt.Key_W); wait(600); verify(room.held.fwd)
            keyRelease(Qt.Key_W); verify(!room.held.fwd)
        }

        // You walk up to a bookcase with W down, press E, and its card opens while W is still held: with the card open and after
        // it is closed you stand, whether the host marks the repeats of a held key or not, and even if it loses its release.
        function test_a_held_key_does_not_walk_on_behind_a_card_data() {
            var out = []
            ;["shelves", "mine", "yours"].forEach(function (c) {
                [true, false].forEach(function (marked) { [true, false].forEach(function (up) { out.push({ tag: c + (marked ? ", repeats marked" : ", repeats not marked") + (up ? "" : ", release lost"), what: c, marked: marked, up: up }) }) })
            })
            return out
        }
        function test_a_held_key_does_not_walk_on_behind_a_card(way) {
            var room = openRoom(install({})); tryCompare(room, "fade", 1, 5000); ownPace(room); room.setMode("roam")
            function on(s) { for (var t = 0; t < s; t += 0.03) room.step(0.03) }
            function hear(again) { room.beat({ key: Qt.Key_W, isAutoRepeat: again }); room.key({ key: Qt.Key_W, text: "w", modifiers: Qt.NoModifier, isAutoRepeat: again, accepted: false }) }
            hear(false); on(0.4); verify(room.held.fwd, "you walk")
            for (var i = 0; i < 4; i++) { hear(way.marked); on(0.06) }
            room.use(way.what)
            verify(!room.held.fwd, "you are led there now")
            for (i = 0; i < 200 && room.panel === ""; i++) { hear(way.marked); on(0.06) }
            compare(room.panel, way.what, "the same press does not call it off")
            for (i = 0; i < 10; i++) { hear(way.marked); on(0.06) }
            compare(room.panel, way.what, "nor close the card"); verify(!room.held.fwd)
            var at = [room.me.x, room.me.z]
            if (way.up) keyRelease(Qt.Key_W)
            room.closeCard(); on(1.5)
            verify(!room.held.fwd && Math.hypot(room.me.x - at[0], room.me.z - at[1]) < 0.05, "you stand where you stood: " + JSON.stringify([at, room.me.x, room.me.z]))
            wait(750)
            hear(false); on(0.3); verify(room.held.fwd, "and a new press walks")
        }

        // The host can lose the moment a key comes up. Its repeats end then, and so does the walk.
        function test_a_lost_release_ends_the_walk() {
            var room = openRoom(install({})); tryCompare(room, "fade", 1, 5000); ownPace(room); room.setMode("roam")
            function on(s) { for (var t = 0; t < s; t += 0.03) room.step(0.03) }
            function hear(k, again) { room.beat({ key: k, isAutoRepeat: again }); room.key({ key: k, text: "", modifiers: Qt.NoModifier, isAutoRepeat: again, accepted: false }) }
            hear(Qt.Key_W, false); on(3); verify(room.held.fwd, "no repeats at all (they can be switched off): it says nothing")
            for (var i = 0; i < 20; i++) { hear(Qt.Key_W, true); on(0.09) }
            verify(room.held.fwd, "held"); on(1.0); verify(room.held.fwd, "a slow moment")
            on(0.5); verify(!room.held.fwd, "the repeats have ended: you stand")
            // W and then D: only the last key repeats, and W is still down
            hear(Qt.Key_W, false); hear(Qt.Key_W, true); on(0.09); hear(Qt.Key_D, false); hear(Qt.Key_D, true); on(0.09)
            room.beat({ key: Qt.Key_D, isAutoRepeat: false }); room.held.right = false
            on(4); verify(room.held.fwd, "W goes on")
            // a keyboard set to repeat slowly
            room.held = ({}); hear(Qt.Key_W, false)
            for (i = 0; i < 4; i++) { on(1.0); hear(Qt.Key_W, true) }
            on(2.0); verify(room.held.fwd); on(2.6); verify(!room.held.fwd)
        }

        // Your hands: they swing while you walk, they are there when you stand and look down at yourself, and at no other time.
        function test_when_your_hands_show() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            function run(seconds) { for (var t = 0; t < seconds; t += 0.05) room.step(0.05) }
            room.me.x = 0; room.me.z = 1.2; room.me.yaw = 0; room.me.pitch = 0
            run(2)
            compare(room.hands, 0, "standing, looking ahead")
            room.me.pitch = -0.3; run(2)
            compare(room.hands, 0, "looking at the floor before you")
            room.me.pitch = -0.9; run(2)
            compare(room.hands, 1, "looking down at yourself")
            room.me.pitch = 0; run(2)
            compare(room.hands, 0)
            for (var i = 0; i < 40; i++) { room.me.yaw += 0.12; room.step(0.05); verify(room.hands < 0.01, "turning on the spot: " + room.hands) }
            room.me.yaw = 0; room.me.x = 0; room.me.z = 1.4; run(1)
            room.held = { fwd: true }
            run(0.6)
            verify(room.striding > 0.3, "you walk: " + room.striding.toFixed(2)); verify(room.hands > 0.3, "and they swing: " + room.hands.toFixed(2))
            room.held = {}; run(2)
            compare(room.hands, 0, "you have stopped")
            room.use("chair")
            tryVerify(function () { run(0.25); return room.seat === "chair" && !room.glide }, 8000)
            room.panel = ""; room.me.pitch = -1; run(2)
            compare(room.hands, 0, "seated")
        }

        // Seated, your head turns as far as you can look over your shoulder, whoever turns it; and the further
        // round it is the less far down you see: your own hip and back never come into view.
        function test_seated_you_look_no_further_than_your_neck_goes_data() { return [{ tag: "chair" }, { tag: "desk" }, { tag: "easel" }] }
        function test_seated_you_look_no_further_than_your_neck_goes(where) {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            function run(seconds) { for (var t = 0; t < seconds; t += 0.05) room.step(0.05) }
            room.seatNow(where.tag); run(0.2)
            var me = room.me
            compare(room.seat, where.tag); verify(me.seatYaw !== undefined)
            function off() { var d = me.yaw - me.seatYaw; return Math.atan2(Math.sin(d), Math.cos(d)) }
            for (var side = -1; side <= 1; side += 2) {
                for (var i = 0; i < 300; i++) { RoomLogic.look(me, -side * 14, 20); verify(Math.abs(off()) <= RoomLogic.NECK + 1e-6, "the mouse: " + off()) }
                verify(side * off() > RoomLogic.NECK - 0.05, "it does reach that far: " + off())
                verify(me.pitch > -0.55, "turned right round you do not look down at yourself: " + me.pitch)
                for (i = 0; i < 300; i++) RoomLogic.look(me, side * 14, 0)
                me.yaw = me.seatYaw
            }
            for (i = 0; i < 100; i++) RoomLogic.look(me, 0, 20)
            verify(me.pitch < -0.95, "straight ahead you see your lap: " + me.pitch)
            // something behind you: your eyes go toward it and stop where your neck does
            me.pitch = 0
            for (i = 0; i < 200; i++) room.eyesTo([me.x + Math.sin(me.seatYaw + 0.4) * 2, 0.1, me.z + Math.cos(me.seatYaw + 0.4) * 2], 0.05, 3)
            verify(Math.abs(off()) <= RoomLogic.NECK + 1e-6, "eyes that follow: " + off())
            verify(me.pitch >= RoomLogic.lowest(me) - 1e-6, "and down: " + me.pitch)
        }

        // The game: you throw, she goes after it and bats it back to where your hand reaches it, and G throws it again
        // at once; when she has had enough she keeps it, and is her own cat again.
        function test_caught_scratching_the_chair() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            function run(seconds, until) { for (var t = 0; t < seconds && !(until && until()); t += 1 / 60) room.step(1 / 60); return !until || until() }
            function atIt() {
                RoomLogic.catPut(room.kitty, "office0", "stand"); room.kitty.tour = false; room.kitty.urge = 1
                verify(RoomLogic.catSend(room.kitty, "office", room.me))
                return run(20, function () { return room.kitty.clawT > 1 })
            }
            run(0.5)
            room.me.x = 0.75; room.me.z = 0.25; room.me.yaw = 0.42; room.me.pitch = -0.4
            verify(atIt(), "she is at the leather")
            room.petCat()                                       // E: no hand goes to her now
            verify(room.kitty.bout.seen > 0)
            verify(!room.petGo)
            run(0.1); verify(room.clawTold)
            verify(run(5, function () { return room.kitty.clawed }), "one more, and she is done")
            verify(atIt(), "at it again")
            room.ball.x = 0.75; room.ball.y = 0.05; room.ball.z = -0.1; room.ball.still = true
            room.throwWool()
            verify(run(5, function () { return room.play === 3 }), "the wool in your hand")
            verify(run(1.5, function () { return room.kitty.claw === 0 }), "she lets go of the chair for it")
        }
        // You sit at the desk's computers and Bagira comes to your lap. It is said when she lands (under an open card the
        // room is not seen), you hear her purr for as long as she lies there, and she can be stroked from the seat.
        // Muted, she is not heard. You get up, and she keeps the chair.
        function test_at_the_desk_she_comes_to_your_lap_and_purrs() {
            var reader = install({})
            var room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            function run(seconds, until) { for (var t = 0; t < seconds && !(until && until()); t += 1 / 60) room.step(1 / 60); return !until || until() }
            function purrs() { return reader.basecamp.soundsPlayed.filter(function (s) { return s === "purr" }).length }
            run(0.5)
            RoomLogic.catPut(room.kitty, "rug", "sit"); room.kitty.tour = false
            room.seatNow("desk"); room.panel = "pc"                     // at "Get books", its card over the room
            compare(room.seat, "desk")
            var before = purrs()
            room.say("Something a card has to tell you.")
            verify(run(45, function () { return room.kitty.place === "lap" && room.kitty.mode === "rest" }), "she is in your lap: " + room.kitty.place + " " + room.kitty.mode)
            run(0.1)
            verify(room.lapHad)
            compare(room.notice, "Something a card has to tell you.", "what a card is telling you is not cut off")
            room.notice = ""; run(0.1)
            verify(/your lap/.test(room.notice), "it is said as soon as the line is free: " + room.notice)
            // (one sound is asked of the core at a time, and its answer comes with the next turn of the events: in steps, then)
            function live(seconds, until) { for (var t = 0; t < seconds && !(until && until()); t += 0.5) { run(0.5); wait(5) } return !until || until() }
            verify(live(8, function () { return purrs() > before }), "you hear her purr")
            var heard = purrs()
            live(11)
            verify(purrs() >= heard + 2, "and again, for as long as she lies there: " + (purrs() - heard))
            verify(room.kitty.lie > 0.9, "lying across your lap")
            compare(room.seat, "desk")
            // her card away: she is within reach from your seat, and your hand goes to her without your getting up
            room.panel = ""
            run(0.2)
            verify(room.petReach() < 0.9, "within reach: " + room.petReach().toFixed(2))
            room.petCat()
            verify(!room.petGo, "no walking over")
            verify(run(3, function () { return room.petNow > 0 }), "your hand is on her")
            compare(room.seat, "desk", "and you have not got up for it")
            compare(room.kitty.place, "lap")
            live(5)
            compare(room.kitty.place, "lap", "she stays for it")
            // muted, she is not heard
            room.toggleMute(); verify(room.catMuted)
            var quiet = purrs(); live(15)
            compare(purrs(), quiet, "muted: no purr")
            room.toggleMute(); verify(!room.catMuted)
            live(13)
            verify(purrs() > quiet, "and heard again when she may be")
            // you get up: she jumps down first, and you rise only once she is clear of you, never through her
            room.notice = ""
            room.standUp()
            compare(room.seat, "desk", "you wait for her"); verify(room.upThen !== null)
            var through = false, rose = -1
            for (var s = 0; s < 4; s += 1 / 60) {
                room.step(1 / 60)
                if (rose < 0 && room.seat !== "desk") { rose = s; through = room.kitty.x > -0.80 && room.kitty.y > 0.25 }
            }
            verify(rose > 0 && rose < 2.3, "not long: " + rose); verify(!through, "she was beside the chair by then")
            verify(room.kitty.place !== "lap" && room.kitty.y < 0.05, "she is on the floor: " + room.kitty.place + " " + room.kitty.y)
            compare(room.notice, "Bagira gets down first. You were only the furniture.")
            verify(!room.lapHad)
        }
        function test_the_wool_goes_back_and_forth() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            function run(seconds, until) { for (var t = 0; t < seconds && !(until && until()); t += 1 / 60) room.step(1 / 60); return !until || until() }
            // Now and then the wool rolls where no paw reaches. She gives it up, the room says so, and that game is over: then another.
            function lost() { return room.play === 0 && room.notice.indexOf("where Bagira cannot get at it") >= 0 }
            var whole = false
            for (var games = 0; games < 5 && !whole; games++) { room.notice = ""; whole = game() }
            verify(whole, "a game to its end, of " + games)
            verify(RoomLogic.catSend(room.kitty, "door", { x: 9, y: 0, z: 9 }), "and she can go where she likes from there")
            function game() {
                run(0.5)
                RoomLogic.catPut(room.kitty, "mid", "sit")
                room.me.x = 0.1; room.me.z = 1.8; room.me.yaw = 0.15; room.me.pitch = -0.4
                room.ball.x = 0.1; room.ball.y = 0.05; room.ball.z = 1.2; room.ball.still = true
                var bar = findChild(room, "wool.options")
                room.throwWool()
                verify(run(6, function () { return room.play === 4 }), "thrown, and she is after it (" + room.play + ")")
                compare(room.kitty.mode, "play")
                room.throwWool()
                compare(room.play, 4, "it is not yours while she has it")
                for (var n = 1; n <= 3; n++) {
                    var back = run(14, function () { return lost() || room.woolYours && room.ball.still })
                    if (lost()) return false
                    verify(back, "throw " + n + ": it comes back (" + (room.kitty.game ? room.kitty.game.do : "no game") + ")")
                    if (room.backs < n) { room.backs = n }                                     // (she may have let one go by: then it lies where it rolled)
                    verify(room.woolStand(room.ball) !== null, "and your hand reaches it")
                    compare(room.kitty.mode, "play", "she waits for the next one")
                    room.throwWool()
                    verify(run(8, function () { return room.play === 3 }), "in your hand again")
                    verify(run(4, function () { return room.play === 4 }), "and thrown")
                }
                var last = run(14, function () { return lost() || room.woolYours && room.ball.still })
                if (lost()) return false
                verify(last, "it comes back once more")
                room.backs = room.backsMost
                room.throwWool()
                verify(run(8, function () { return room.play === 3 }))
                var kept = false
                verify(run(20, function () { if (room.kitty.game && room.kitty.game.do === "keep") kept = true; return room.play === 0 }), "she has had enough")
                if (!kept) return false                                                    // (she could not get at this one, or did not see where it went)
                compare(room.kitty.mode, "rest")
                verify(!room.kitty.game && !room.kitty.paws && room.kitty.y === 0 && room.kitty.pitch === 0)
                verify(Math.hypot(room.ball.x - room.kitty.x, room.ball.z - room.kitty.z) < 0.3, "it lies between her paws")
                return true
            }
        }
        // G held keeps your arm back, and the wool flies further for it; let go, it leaves your hand.
        function test_g_held_throws_further() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            function run(seconds, until) { for (var t = 0; t < seconds && !(until && until()); t += 1 / 60) room.step(1 / 60); return !until || until() }
            run(0.5)
            var speed = []
            for (var hold of [false, true]) {
                room.endPlay("")
                RoomLogic.catPut(room.kitty, "nook", "sit")
                room.me.x = 0.1; room.me.z = 1.8; room.me.yaw = 0; room.me.pitch = -0.3
                room.ball.x = 0.1; room.ball.y = 0.05; room.ball.z = 1.2; room.ball.still = true
                keyPress(Qt.Key_G)
                if (!hold) keyRelease(Qt.Key_G)
                verify(run(4, function () { return room.play === 3 }))
                if (hold) {
                    run(3)
                    compare(room.play, 3, "held, it stays in your hand")
                    compare(room.woolPower, 1)
                    keyRelease(Qt.Key_G)
                }
                verify(run(3, function () { return room.play !== 3 }), "thrown")
                speed.push(Math.hypot(room.ball.vx, room.ball.vz))
                compare(room.woolPower, 0)
            }
            verify(speed[1] > 1.6 * speed[0], speed.join(" "))
        }
        // The wool flies the way you look, all the way round: the way you looked when you asked for it, or, if you turn your
        // head with it in your hand, the way you look then. From the doorway's menu too.
        function test_the_wool_flies_the_way_you_look_data() {
            var rows = []
            for (var i = 0; i < 6; i++) rows.push({ tag: "looked " + i * 60, yaw: i * Math.PI / 3, turn: 0 })
            for (var t of [1.6, 3.1, -1.6]) rows.push({ tag: "turns by " + t, yaw: 0.4, turn: t })
            return rows.concat([{ tag: "in a game, turns away from her", yaw: 0.4, turn: 2.4, game: true }, { tag: "from the menu", yaw: 2.2, turn: 0, menu: true }])
        }
        function test_the_wool_flies_the_way_you_look(way) {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            function run(seconds, until) { for (var t = 0; t < seconds && !(until && until()); t += 1 / 60) room.step(1 / 60); return !until || until() }
            run(0.5)
            RoomLogic.catPut(room.kitty, "mid", "sit")
            room.me.x = 0.1; room.me.z = 1.5; room.me.yaw = way.yaw; room.me.pitch = -0.3
            room.ball.x = 0.1; room.ball.y = 0.05; room.ball.z = 1.0; room.ball.still = true
            if (way.menu) { room.go("roam"); compare(room.mode, "menu"); room.leftAt = { x: 0.1, z: 1.5, yaw: way.yaw, pitch: -0.3 }; room.woolFromDoor() }
            else {
                if (way.game) { room.throwWool(); verify(run(5, function () { return room.play === 4 })); verify(run(20, function () { return room.woolYours && room.ball.still || !room.play })) }
                room.throwWool()
            }
            verify(run(9, function () { return room.play === 3 }), "in your hand")
            run(0.3)
            for (var i = 0; i < 40 && way.turn; i++) { room.me.yaw += way.turn / 40; room.step(1 / 60); compare(room.play, 3, "it waits while you turn") }
            var to = way.turn ? room.me.yaw : way.yaw                                          // (once it has left your hand your eyes go with it)
            verify(run(4, function () { return room.play !== 3 }), "thrown")
            var off = Math.atan2(-room.ball.vx, -room.ball.vz) - to
            while (off > Math.PI) off -= 2 * Math.PI
            while (off < -Math.PI) off += 2 * Math.PI
            verify(Math.abs(off) < 0.25, "it flies the way you look: off by " + off.toFixed(2))
        }
        // A G tapped while she asks for your favourite book waits a moment, for it may begin a title. By the time it means the
        // wool it is up again: it holds nothing back, or she would stare at your hand for good. And a G whose release
        // nobody heard holds the arm back for four seconds at most.
        function test_a_g_that_is_up_again_does_not_hold_the_wool_back_data() { return [{ tag: "tapped while she asks" }, { tag: "its release is lost" }] }
        function test_a_g_that_is_up_again_does_not_hold_the_wool_back(way) {
            var room = openRoom(install({})), asks = way.tag === "tapped while she asks"
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            function run(seconds, until) { for (var t = 0; t < seconds && !(until && until()); t += 1 / 60) room.step(1 / 60); return !until || until() }
            run(0.5)
            RoomLogic.catPut(room.kitty, "mid", "sit")
            room.me.x = 0.1; room.me.z = 1.8; room.me.yaw = 0; room.me.pitch = -0.3
            room.ball.x = 0.1; room.ball.y = 0.05; room.ball.z = 1.2; room.ball.still = true
            if (asks) { room.tip = null; room.bookOffer = 45 }
            keyPress(Qt.Key_G)
            if (asks) { keyRelease(Qt.Key_G); verify(room.bookKey !== null, "it waits for the rest of a title"); tryVerify(function () { return room.bookKey === null }, 3000) }
            verify(run(4, function () { return room.play === 3 }), "the wool in your hand")
            verify(run(asks ? 3 : 7, function () { return room.play !== 3 }), "it leaves your hand by itself")
            verify(run(20, function () { return !!room.kitty.game && room.kitty.game.has }), "and she has it between her paws")
            if (!asks) keyRelease(Qt.Key_G)
        }
        // The wool in a corner where no arm reaches: she gets it out, to where one does.
        function test_bagira_gets_the_wool_out_of_a_corner() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            function run(seconds) { for (var t = 0; t < seconds; t += 0.05) room.step(0.05) }
            run(1)
            room.me.x = 0; room.me.z = 0.9
            room.ball.y = 0.05; room.ball.still = true; room.ball.z = -1.93
            for (var x = 0.62; x < 1.2; x += 0.02) { room.ball.x = x; if (!room.woolStand(room.ball)) break }
            compare(room.woolStand(room.ball), null, "in front of the reading bookcase, beside the armchair")
            room.throwWool()
            verify(room.play > 0)
            verify(room.notice.indexOf("You cannot reach into that corner") === 0, room.notice)
            tryVerify(function () { run(0.25); return room.woolYours && room.ball.still }, 8000, "she brings it out")
            verify(room.woolStand(room.ball) !== null, "now an arm reaches it: " + room.ball.x.toFixed(2) + " " + room.ball.z.toFixed(2))
        }

        // Every other stroke buys a book, once the hand is off her; and stroking her does not keep her own question away for good.
        function test_bagira_waits_for_your_hand() {
            var reader = install({})
            var room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            reader.shelf.shownOthers = [{ cid: "zDvAny", title: "The Quiet Net", author: "", filename: "b.epub", size: 5, kind: "book" }]
            room.setMode("roam")
            function run(seconds) { for (var t = 0; t < seconds; t += 0.05) room.step(0.05) }
            run(1)
            room.strokes = 1; room.catWant = ""; room.catTalks_ = -9
            room.me.x = room.kitty.x - 0.1; room.me.z = room.kitty.z + 0.45
            room.petStart(function () { room.strokes += 1; if (room.nextTip(true)) room.petTip = "tip" })
            run(room.petLen - 0.3)
            verify(room.petTip === "tip" && room.tip === null, "not while it lies on her")
            run(0.6)
            verify(!room.petTip && room.tip !== null && room.tip.title === "The Quiet Net")
            // one of her lines about books waits for it too
            tryVerify(function () { room.idleT = 0; run(0.5); return room.catLine < 0 }, 8000)
            room.petStart(function () { room.petTip = "line" })
            run(room.petLen - 0.3)
            verify(room.catLine < 0, "nothing said while your hand is on her")
            run(0.6)
            verify(room.catLine === 0 && room.petTip === "", "then she tells you")
            room.catHush()
            tryVerify(function () { room.idleT = 0; run(0.5); return room.catLine < 0 && room.notice === "" }, 8000)
            room.idleT = 0; room.bookTurn = 0; room.bookT = 209.9; room.kitty.mode = "rest"
            run(6)
            verify(room.bookTurn === 1, "she still asks")
        }

        // A switch across the room: you walk up to it, and it changes when your hand is on it, not before.
        function test_you_walk_to_a_switch_and_touch_it() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            function run(seconds) { for (var t = 0; t < seconds; t += 0.05) room.step(0.05) }
            room.me.x = -0.3; room.me.z = -0.6
            var was = room.privacy
            room.use("privacy")
            verify(room.goTo !== null, "you are on your way: " + room.notice)
            compare(room.privacy, was)
            tryVerify(function () { if (room.touchNow === 0) run(0.1); return room.touchNow > 0 }, 8000)
            compare(room.privacy, was, "the hand is not there yet")
            run(1)
            compare(room.privacy, !was)
            verify(Math.hypot(room.me.x + 0.8, room.me.z - 2.25) < 0.9, "and you stand before it")
            room.use("privacy"); run(1)
            compare(room.privacy, was, "from here at once")
        }

        // A room in which you sit at the desk leaves the chair rolled out in the room's logic, which outlives it. The
        // next room has its chair at the desk again, and the floor where the other stood is free to walk.
        function test_a_new_room_has_its_chair_at_the_desk() {
            var first = openRoom(install({}))
            tryCompare(first, "fade", 1, 5000)
            ownPace(first)
            first.setMode("roam")
            first.me.x = -0.5; first.me.z = -0.3
            first.use("pc")
            tryVerify(function () { for (var t = 0; t < 0.5; t += 0.05) first.step(0.05); return first.seat === "desk" && first.chairOut === 1 }, 12000, "you sit at the desk, the chair rolled out")
            verify(!RoomLogic.wayFound(-0.3, -0.6, -0.736, 1.66), "where the chair stands now there is no walking")
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            compare(room.chairOut, 0)
            verify(!!RoomLogic.wayFound(-0.3, -0.6, -0.736, 1.66), "the new room's chair is at the desk, and the floor is free")
        }

        // The easel: a new sheet is white; a mirrored stroke is one move for Undo and Redo.
        function test_a_new_sheet_is_white_and_a_mirrored_stroke_is_one_move() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            room.openStudio(false)
            compare(room.easelPaper, "4")
            compare(room.easelArt, "4")
            room.easelPaper = "1"; room.panel = ""
            room.openStudio(false)
            compare(room.easelPaper, "4", "a paper tried out on an empty sheet does not stay")
            room.easelMirror = 2; room.easelTool = 0
            room.easelDown(100, 100); room.easelMove(200, 160); room.easelMove(300, 120); room.easelUp()
            compare(room.easelStrokes.length, 4)
            room.easelUndo(); compare(room.easelStrokes.length, 0)
            room.easelRedo(); compare(room.easelStrokes.length, 4)
            room.easelMirror = 0; room.easelFill()
            compare(room.easelStrokes.length, 5)
            room.easelUndo(); compare(room.easelStrokes.length, 4)
            room.easelPaper = "1"; room.easelClear()
            compare(room.easelPaper, "4", "and cleared, it is white again")
        }

        // Coming to the easel paints its canvases again (a lost texture would show black), and a tool says its name.
        function test_the_easel_is_painted_again_when_it_comes_into_view_and_names_its_tools() {
            var room = openRoom(install({}))
            var studio = findChild(room, "studio"), undo = findChild(room, "studio.undo")
            studio.open = "paper"
            var before = studio.fresh
            room.openStudio(false)
            compare(studio.open, "", "no drawer is left open")
            tryVerify(function () { return studio.fresh >= before + 3 }, 5000, "painted three times")
            studio.named(undo, "Undo", "Ctrl Z", true)
            compare(studio.over.name, "Undo")
            room.panel = ""
            compare(studio.over, null, "and nothing is named once it is put away")
        }

        // The drawing board is one card, as every menu: the sheet, its two columns and the tools all lie on it, with the room
        // seen round it on every side. The brushes stand there by their names, in one colour, whatever paint and paper you have.
        function test_the_studio_is_one_card_data() {
            return [{ tag: "1440 x 860", w: 1440, h: 860 }, { tag: "1920 x 1000", w: 1920, h: 1000 }, { tag: "1100 x 720", w: 1100, h: 720 }, { tag: "800 x 600", w: 800, h: 600 }, { tag: "900 x 560", w: 900, h: 560 }]
        }
        function test_the_studio_is_one_card(size) {
            var room = studioAt(size.w, size.h), studio = find(room, "studio"), card = boxOf(room, studio, "the card")
            verify(card.x >= 7.5 && card.y >= 7.5 && card.r <= size.w - 7.5 && card.b <= size.h - 7.5, "the room is seen round it: " + JSON.stringify(card))
            verify(Math.abs(card.x - (size.w - card.r)) <= 2 && Math.abs(card.y - (size.h - card.b)) <= 2, "it hangs in the middle")
            ;["studio.kicker", "studio.close", "studio.undo", "studio.large", "studio.tray", "studio.paints", "studio.sheet", "studio.bench", "studio.turn", "studio.hang", "studio.note"].forEach(function (n) {
                var b = boxOf(room, find(room, n), n)
                verify(b.x >= card.x - 0.5 && b.r <= card.r + 0.5 && b.y >= card.y - 0.5 && b.b <= card.b + 0.5, n + " lies on the card: " + JSON.stringify([b, card]))
            })
            var sheet = boxOf(room, find(room, "studio.sheet"), "sheet"), tray = boxOf(room, find(room, "studio.tray"), "tray"), paints = boxOf(room, find(room, "studio.paints"), "paints"), bench = boxOf(room, find(room, "studio.bench"), "bench")
            verify(tray.r < sheet.x && sheet.r < paints.x && sheet.b < bench.y && tray.b <= bench.y && paints.b <= bench.y, "and nothing on it lies on something else")
            verify(sheet.y - card.y < 60, "with no empty band over the sheet: " + (sheet.y - card.y))
            compare(find(room, "studio.tray").color.a, 0, "a column has no ground of its own")
            var held = find(room, "studio.held"), colour = String(held.color)
            room.easelPaint(3); room.easelPaper = "6"
            compare(String(held.color), colour, "another paint and another paper: the brushes stay as they are")
            studio.large = true
            compare(studio.width, size.w); compare(studio.height, size.h)
        }

        // The studio: five tools on the bench, and left of the sheet the brushes, or the shapes while you draw those. A tool
        // brings back what you had last, by pointer and by letter, and everything stands above the bench at every height.
        function test_the_studio_shows_the_brushes_or_the_shapes_data() { return [{ tag: "wide", w: 1200, h: 700 }, { tag: "low", w: 860, h: 480 }] }          // (off-screen, presses below 720 do not arrive)
        function test_the_studio_shows_the_brushes_or_the_shapes(size) {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            room.width = size.w; room.height = size.h
            room.openStudio(false); room.forceActiveFocus()
            var studio = find(room, "studio"), box = find(room, "studio.shapesBox"), bench = find(room, "studio.bench")
            tryCompare(studio, "opacity", 1, 3000)
            function tool(n) { return find(room, "studio.tool." + n) }
            function press(name) { var it = find(room, name); mouseClick(it, it.width / 2, it.height / 2) }
            compare(box.visible, false); compare(tool(0).visible, true); compare(tool(0).on, true, "the brush is in your hand")
            press("studio.tool.17"); compare(room.easelTool, 17); compare(tool(17).on, true); compare(tool(0).on, false)
            var foot = tool(20).mapToItem(studio, 0, tool(20).height).y
            verify(foot <= bench.y, "the last brush stands above the bench: " + foot + " of " + bench.y)
            press("studio.shapes"); compare(room.easelTool, 7, "the shape you had last, filled as you left it"); compare(box.visible, true); compare(tool(17).visible, false)
            press("studio.tool.26"); compare(room.easelTool, 26); compare(tool(26).on, true)
            foot = box.mapToItem(studio, 0, box.height).y
            verify(foot <= bench.y, "and so do the shapes: " + foot + " of " + bench.y)
            press("studio.eraser"); compare(room.easelErasing, true); compare(find(room, "studio.shapes").on, false); compare(box.visible, true, "rubbing out leaves the palette as it is")
            press("studio.draw"); compare(room.easelTool, 17, "the brush you had last"); compare(room.easelErasing, false); compare(box.visible, false)
            keyClick(Qt.Key_U); compare(room.easelTool, 26); keyClick(Qt.Key_T); compare(room.easelTool, 14); compare(box.visible, false)
            room.panel = ""
        }

        // A book that comes while you paint: the board under the tools says it, and its two words work.
        function test_a_book_that_arrives_in_the_studio_is_said_on_its_board() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            room.width = 900; room.height = 560
            room.openStudio(false); room.forceActiveFocus()
            tryCompare(find(room, "studio"), "opacity", 1, 3000)
            tryVerify(function () { return !room.glide }, 8000, "you sit at the easel")
            var line = find(room, "studio.arrival"), note = find(room, "studio.note")
            function press(name) { var it = find(room, name); mouseClick(it, it.width / 2, it.height / 2) }
            room.arrive("zDvUtopia", "Utopia")
            tryCompare(line, "opacity", 1, 2000)
            compare(find(room, "studio.arrival.title").text, "Utopia"); compare(note.opacity, 0); verify(!find(room, "arrival").shown)
            keyClick(Qt.Key_N)
            compare(room.arrivals.length, 1, "N is a tool's key here")
            keyClick(Qt.Key_Y)
            compare(room.panel, "studio", "and Y does not take you from your picture")
            compare(room.arrivals.length, 1)
            var strokes = room.easelStrokes.length
            press("studio.arrival.later")
            compare(room.arrivals.length, 0); compare(room.panel, "studio")
            compare(room.easelStrokes.length, strokes, "a press on the board draws nothing")
            tryCompare(note, "opacity", 1, 2000)
            room.arrive("zDvWalden", "Walden")
            tryCompare(line, "opacity", 1, 2000)
            press("studio.arrival.go")
            tryCompare(room, "panel", "delivery", 8000)
            // taken while you are still on your way to the easel: the offer is not lost, the view turns round
            room.openStudio(false)
            verify(!!room.glide, "on your way to the easel")
            room.arrive("zDvEmma", "Emma")
            room.toHatch()
            compare(room.arrivals.length, 0)
            tryCompare(room, "panel", "delivery", 8000)
            // and half way down into the seat: out of it by its front, as when you get up, not through the chair
            room.openStudio(false)
            tryVerify(function () { return !!room.glide && room.glide.sitK > 0.2 }, 8000, "half way down")
            room.arrive("zDvPersuasion", "Persuasion")
            room.toHatch()
            verify(!!room.glide && room.glide.name === "hatch", "the view turns to the hatch")
            var out = room.glide.way.pts[1], front = RoomLogic.SEATS.easel.up
            verify(Math.abs(out[0] - front.x) < 0.01 && Math.abs(out[1] - front.z) < 0.01, "by the seat's front: " + out)
            tryCompare(room, "panel", "delivery", 8000)
            compare(room.seat, "")
        }

        // Walking about, with the view on its way to a seat: "Go to the hatch" is taken from there too.
        function test_the_way_to_the_hatch_is_taken_while_the_view_moves() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            room.setMode("roam"); room.forceActiveFocus()
            room.sitAt("chair")
            verify(!!room.glide && room.panel === "", "sitting down in the armchair")
            room.arrive("zDvUtopia", "Utopia")
            compare(room.arrivals.length, 1)
            room.toHatch()
            compare(room.arrivals.length, 0)
            tryCompare(room, "panel", "delivery", 8000)
            compare(room.seat, "", "and you did not sit down after all")
        }

        // What the room has to say while you paint stands on the board under the tools, not in a card over them.
        function test_a_notice_in_the_studio_is_said_on_its_board() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            room.width = 900; room.height = 560
            room.openStudio(false); room.forceActiveFocus()
            tryCompare(find(room, "studio"), "opacity", 1, 3000)
            tryVerify(function () { return !room.glide }, 8000, "you sit at the easel")
            var card = find(room, "notice"), note = find(room, "studio.note"), line = find(room, "studio.arrival")
            room.notice = ""; room.arrivals = []; room.easelNote = ""; find(room, "studio").tip = ""
            tryVerify(function () { return !card.visible }, 2000)
            var hint = note.text
            verify(hint.length > 10, hint)
            room.say("Reconnecting to Logos Storage and Logos Messaging…")
            compare(note.text, "Reconnecting to Logos Storage and Logos Messaging…")
            wait(450)
            verify(!card.visible, "no card over the tools")
            verify(!note.truncated, "its words come whole")
            room.arrive("zDvUtopia", "Utopia")
            wait(300)
            compare(line.opacity, 0, "a book that comes waits until the notice has been read")
            room.easelNote = "Paint something first."
            compare(note.text, "Paint something first.", "what the sheet has to say goes first")
            room.easelNote = ""; room.notice = ""
            tryCompare(line, "opacity", 1, 2000)
            room.arrivals = []
            tryCompare(line, "visible", false, 2000)
            compare(note.text, hint)
            // a long one is set smaller before it loses a word
            room.say("“The Life and Opinions of Tristram Shandy, Gentleman” has arrived. It waits for you in the hatch under the desk.", true)
            tryVerify(function () { return note.text.indexOf("Tristram") > 0 && !note.truncated }, 2000, "the long notice fits: " + note.contentWidth + " of " + note.width)
            verify(note.fontInfo.pixelSize >= 10, "and can be read: " + note.fontInfo.pixelSize)
            room.panel = ""
            tryCompare(card, "visible", true, 2000, "out of the studio the card says it")
        }

        // The sheet as it was a few moves ago is kept out of sight, and a stroke taken back is drawn on from there. (An id
        // elsewhere in the file once had the name of one of this copy's functions and hid it: the copy was never made.)
        function test_the_studio_keeps_the_sheet_as_it_was_a_few_moves_ago() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            room.openStudio(false); room.forceActiveFocus()
            tryCompare(find(room, "studio"), "opacity", 1, 3000)
            var sheet = find(room, "studio.sheet"), kept = find(room, "studio.kept")
            verify(sheet && kept)
            room.easelClear()
            for (var i = 0; i < 12; i++) { room.easelDown(100 + i * 60, 200); room.easelMove(120 + i * 60, 400, false); room.easelUp(120 + i * 60, 400) }
            compare(room.easelStrokes.length, 12)
            tryVerify(function () { return sheet.drawn === room.easelArt }, 5000, "the sheet is drawn")
            kept.drawn = ""                                              // (whatever a slow machine made of it meanwhile)
            sheet.took = 60                                              // as a picture that takes its time: one drawn in no time needs no copy
            kept.rest()
            tryVerify(function () { return kept.drawn !== "" }, 5000, "the copy is made")
            verify(kept.holds(room.easelArt), "and it is how the sheet began")
            compare(kept.drawn.split(".").length, room.easelArt.split(".").length - 8, "eight moves back")
            room.easelUndo()
            verify(kept.holds(room.easelArt), "a stroke taken back goes on from the copy")
            tryVerify(function () { return sheet.drawn === room.easelArt }, 5000)
            room.panel = ""
        }

        // The last twelve colours are kept, a row at a time, and the palette still ends beside the sheet in the lowest window;
        // the wheel over the width goes a step at a time from the thinnest line on.
        function test_the_studio_keeps_twelve_colours_and_the_wheel_sets_the_width() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            room.width = 860; room.height = 480
            room.openStudio(false); room.forceActiveFocus()
            tryCompare(find(room, "studio"), "opacity", 1, 3000)
            for (var i = 0; i < 14; i++) {
                room.easelMix("#" + (0x203040 + i * 0x0A0806).toString(16)); room.easelDown(100 + i * 60, 200); room.easelMove(120 + i * 60, 400, false); room.easelUp(120 + i * 60, 400)
                var shown = 0
                for (var j = 0; j < 12; j++) if (find(room, "studio.last." + j).visible) shown++
                compare(shown, Math.min(12, Math.ceil((i + 1) / 3) * 3), "places after " + (i + 1) + " colours")
            }
            compare(room.easelLast.length, 12)
            var last = find(room, "studio.last.11"), paints = find(room, "studio.paints"), bench = find(room, "studio.bench")
            tryVerify(function () { return last.y > find(room, "studio.last.8").y && find(room, "studio.last.8").y > find(room, "studio.last.0").y }, 2000, "four rows, one under the other")
            wait(300)
            verify(last.mapToItem(room.contentItem, 0, last.height).y <= paints.mapToItem(room.contentItem, 0, paints.height).y, "the last row lies in the palette")
            verify(paints.mapToItem(room.contentItem, 0, paints.height).y <= bench.mapToItem(room.contentItem, 0, 0).y, "the palette ends over the bench")
            mouseClick(last, last.width / 2, last.height / 2)
            compare(room.easelInk, room.easelLast[11])
            var width = find(room, "studio.width")
            room.easelBreadth = 1
            mouseWheel(width, width.width / 2, width.height - 8, 0, 120); compare(room.easelBreadth, 2)
            mouseWheel(width, width.width / 2, width.height - 8, 0, 120); compare(room.easelBreadth, 3)
            mouseWheel(width, width.width / 2, width.height - 8, 0, -120); compare(room.easelBreadth, 2)
        }

        // Whatever takes a press, in every place of the menu and on every card: no two of them lie on each other (a press
        // there would be a press on both: one under another still sees it), and none takes a press while it cannot be seen.
        function test_no_two_things_to_press_lie_on_each_other_data() {
            return [{ tag: "1200x760", w: 1200, h: 760 }, { tag: "900x560", w: 900, h: 560 }]
        }
        function test_no_two_things_to_press_lie_on_each_other(size) {
            var reader = install({})
            reader.shelf.shownMine = books(5); reader.shelf.shownOthers = books(12)
            var room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            var W = size.w, H = size.h
            try {
                bench.width = W; bench.height = H; reader.width = W; reader.height = H; reader.shelf.width = W; reader.shelf.height = H; room.width = W; room.height = H
                wait(300)
                function name(it) {
                    var t = ""
                    try { t = it.label || it.words || it.text || it.title || "" } catch (e) {}
                    return (it.objectName || String(it).split("(")[0].replace("QQuick", "").replace(/_QMLTYPE_\d+/, "").replace(/_QML_\d+/, "")) + (t ? " '" + String(t).slice(0, 22) + "'" : "")
                }
                // what of `it` can be pressed: inside the window and inside every ancestor that clips, with its handler's margin
                function inSight(it, m) {
                    var p = it.mapToItem(room, 0, 0), x0 = Math.max(0, p.x - m), y0 = Math.max(0, p.y - m), x1 = Math.min(W, p.x + it.width + m), y1 = Math.min(H, p.y + it.height + m)
                    for (var a = it.parent; a && a !== room; a = a.parent)
                        if (a.clip) { var q = a.mapToItem(room, 0, 0); x0 = Math.max(x0, q.x); y0 = Math.max(y0, q.y); x1 = Math.min(x1, q.x + a.width); y1 = Math.min(y1, q.y + a.height) }
                    return x1 - x0 > 1 && y1 - y0 > 1 ? { x: x0, y: y0, r: x1, b: y1 } : null
                }
                function collect() {
                    var out = []
                    function walk(it, eff, over) {
                        for (var i = 0; i < it.children.length; i++) {
                            var c = it.children[i]
                            if (!c.visible || !c.enabled || c.width <= 0 || c.height <= 0) continue
                            var e = eff * c.opacity, t = null
                            for (var k = 0; k < c.data.length; k++) { var o = c.data[k]; if (o && String(o).indexOf("TapHandler") >= 0 && o.enabled !== false) t = o }
                            var mine = over
                            if (t) { var box = inSight(c, t.margin || 0); if (box) { mine = over.concat([c]); out.push({ item: c, eff: e, over: over, box: box }) } }
                            walk(c, e, mine)
                        }
                    }
                    walk(room, 1, []); return out
                }
                function look(what) {
                    var l = collect(), unseen = l.filter(function (q) { return q.eff < 0.05 })
                    verify(l.length > 0, "something can be pressed, " + what)
                    for (var u = 0; u < unseen.length; u++) wrong.push(what + ": " + name(unseen[u].item) + " takes a press while it cannot be seen")
                    var both = wrong
                    for (var i = 0; i < l.length; i++) for (var j = i + 1; j < l.length; j++) {
                        var a = l[i].box, b = l[j].box
                        if (a.r <= b.x + 1.01 || b.r <= a.x + 1.01 || a.b <= b.y + 1.01 || b.b <= a.y + 1.01) continue
                        both.push(what + ": " + name(l[i].item) + " " + [a.x, a.y, a.r, a.b].map(Math.round) + (l[j].over.indexOf(l[i].item) >= 0 ? " HOLDS " : " and ") + name(l[j].item) + " " + [b.x, b.y, b.r, b.b].map(Math.round))
                    }
                    return l.length
                }
                var n = 0, wrong = []
                for (var p of ["door", "shelves", "desk", "chair", "easel", "hatch"]) {
                    if (room.mode !== "menu") room.setMode("menu")
                    room.go(p); tryVerify(function () { return !room.glide }, 9000); wait(450)
                    n += look("at the place " + p)
                }
                room.go("door"); tryVerify(function () { return !room.glide }, 9000)
                for (p of ["mine", "yours", "pc", "node", "requests", "favourite", "walkman", "collection", "contributors", "artwork", "painting", "delivery", "studio"]) {
                    room.panel = p; wait(450)
                    n += look("on the card " + p)
                }
                compare(wrong, [], "no two things to press lie on each other, and none takes a press unseen")
                verify(n > 250, "all of it was looked at: " + n + " things to press")
            } finally { room.panel = ""; benchBack() }
        }

        // --- The studio, button by button. (The test after these looks at each palette as one box; these look into them.)
        // The window of the test is made as large as the room first, and the app's own page with it: a press outside
        // either reaches nothing, and a button there would seem dead when it is not.
        function studioAt(w, h) {
            var reader = install({})
            var room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            bench.width = w; bench.height = h
            reader.width = w; reader.height = h; reader.shelf.width = w; reader.shelf.height = h
            room.width = w; room.height = h
            room.openStudio(false); room.forceActiveFocus()
            tryCompare(find(room, "studio"), "opacity", 1, 3000)
            tryVerify(function () { return room.Window.window.width === w && room.Window.window.height === h }, 3000, "the window of the test is as large as the room")
            return room
        }
        function benchBack() { bench.width = 1200; bench.height = 760 }
        // what in `box` takes a press, each with the part of the studio a press on it may land in
        function pressables(studio, box) {
            var out = []
            function handler(it) {
                for (var i = 0; i < it.data.length; i++) { var o = it.data[i]; if (o && String(o).indexOf("TapHandler") >= 0 && o.enabled !== false) return o }
                return null
            }
            function walk(it, under) {
                for (var i = 0; i < it.children.length; i++) {
                    var c = it.children[i]
                    if (!c.visible || c.opacity < 0.05 || c.width <= 0 || c.height <= 0) continue
                    var t = handler(c)
                    if (t) { var p = c.mapToItem(studio, 0, 0), m = t.margin || 0
                             out.push({ item: c, under: under, name: c.objectName || "a button with no name", x: p.x, y: p.y, r: p.x + c.width, b: p.y + c.height, w: c.width, h: c.height, m: m }) }
                    walk(c, t ? c : under)
                }
            }
            walk(box, null)
            return out
        }
        // Each has 24 by 24 to press at the least, none reaches into another, and each is inside its box and the window.
        function wellSet(studio, l, B, what) {
            verify(l.length > 0, "there is something to press, " + what)
            for (var i = 0; i < l.length; i++) {
                var q = l[i]
                if (B) verify(q.x >= B.x - 0.5 && q.y >= B.y - 0.5 && q.r <= B.r + 0.5 && q.b <= B.b + 0.5, q.name + " is inside its box, " + what + ": " + [q.x, q.y, q.r, q.b].map(Math.round) + " in " + [B.x, B.y, B.r, B.b].map(Math.round))
                verify(q.x - q.m >= -0.5 && q.y - q.m >= -0.5 && q.r + q.m <= studio.width + 0.5 && q.b + q.m <= studio.height + 0.5, q.name + " is inside the window, " + what + ": " + [q.x, q.y, q.r, q.b].map(Math.round))
                verify(q.w + 2 * q.m >= 24 && q.h + 2 * q.m >= 24, q.name + " takes a press over 24 by 24 at the least, " + what + ": " + (q.w + 2 * q.m) + " by " + (q.h + 2 * q.m))
                for (var j = i + 1; j < l.length; j++) {
                    var o = l[j]
                    if (o.under === q.item || q.under === o.item) continue
                    // (two that share one line, as the halves of a switch do, share that line and no more)
                    verify(q.r + q.m <= o.x - o.m + 1.01 || o.r + o.m <= q.x - q.m + 1.01 || q.b + q.m <= o.y - o.m + 1.01 || o.b + o.m <= q.y - q.m + 1.01,
                           q.name + " and " + o.name + " do not reach into each other, " + what + ": " + [q.x, q.y, q.r, q.b].map(Math.round) + " and " + [o.x, o.y, o.r, o.b].map(Math.round))
                }
            }
        }
        function test_every_button_in_the_palettes_can_be_pressed_data() {
            return [{ tag: "860x480", w: 860, h: 480 }, { tag: "900x560", w: 900, h: 560 }, { tag: "1000x480", w: 1000, h: 480 }, { tag: "1100x720", w: 1100, h: 720 }, { tag: "1200x860", w: 1200, h: 860 }, { tag: "1240x860", w: 1240, h: 860 }, { tag: "1440x860", w: 1440, h: 860 }, { tag: "2100x860", w: 2100, h: 860 }]
        }
        function test_every_button_in_the_palettes_can_be_pressed(size) {
            var room = studioAt(size.w, size.h), studio = find(room, "studio"), pressed = 0
            try {
                room.easelLast = ["#112233", "#223344", "#334455", "#445566", "#556677", "#667788", "#778899", "#8899aa", "#99aabb", "#aabbcc", "#bbccdd", "#ccddee"]
                // A press on `q`, and what it has to do. `out` brings its box out again first (large, a palette goes back when you choose).
                function press(q, what, out) {
                    if (q.name === "studio.words") return                    // (a field to write in)
                    if (out) out()
                    var strokes = room.easelStrokes.length, open = studio.open
                    mouseClick(q.item, q.w / 2, q.h / 2); pressed++
                    if (q.name === "studio.fill") compare(room.easelStrokes.length, strokes + 1, "\"All of it\" fills the sheet, " + what)
                    else if (q.name === "studio.area") compare(room.easelTool, 90, "\"An area\" is the bucket, " + what)
                    else if (q.name === "studio.moreColours") { verify(studio.open !== open, "\"More colours\" brings its box out, or puts it back, " + what); if (!out) studio.open = "" }
                    else if (q.name.indexOf("studio.last.") === 0) compare(String(room.easelInk).toLowerCase(), String(q.item.was).toLowerCase(), q.name + " is the colour in your hand, " + what)
                    else verify(q.item.on === true, q.name + " is on after a press on it, " + what)
                }
                function all(boxName, what, out) {
                    var box = find(room, "studio." + boxName)
                    if (out) out()
                    tryVerify(function () { return box.visible && box.opacity > 0.99 }, 3000, boxName + " is out, " + what)
                    var p = box.mapToItem(studio, 0, 0), l = pressables(studio, box)
                    wellSet(studio, l, { x: p.x, y: p.y, r: p.x + box.width, b: p.y + box.height }, what)
                    for (var i = 0; i < l.length; i++)
                        press(l[i], what, out ? function () { out(); tryVerify(function () { return box.visible }, 3000, boxName + " is out again, " + what) } : null)
                    return l
                }
                for (var large = 0; large < 2; large++) {
                    studio.large = large === 1; studio.open = ""; wait(200)
                    var where = large ? ", large" : ""
                    // the kinds of what is in your hand: brushes, shapes, words, filling
                    var counts = []
                    for (var tool of [0, 26, 14, 90])
                        counts.push(all("tray", "tool " + tool + where, large ? (function (t) { return function () { room.easelPick(t); studio.open = "kinds" } })(tool) : (function (t) { return function () { room.easelPick(t) } })(tool)).length)
                    compare(counts, [10, 23, 3, 2], "ten brushes; two ways to draw a shape, twenty shapes and your own; three hands for words; two ways to fill" + where)
                    studio.open = ""; room.easelPick(0)
                    // the paints: the dropper, twelve to begin with, the way to the others, the twelve used last
                    compare(all("paints", "the paints" + where, large ? function () { studio.open = "paints" } : null).length, 26, "the paints" + where)
                    // the drawers
                    compare(all("coloursBox", "every colour" + where, function () { studio.open = "colours" }).length, 32)
                    compare(all("papersBox", "the papers" + where, function () { studio.open = "paper" }).length, 12)
                    compare(all("helpersBox", "the mirror" + where, function () { studio.open = "helpers" }).length, 5)
                    studio.open = ""
                }
                // a paint also takes a press in the nearer half of the gap to the next one
                studio.large = false; studio.open = ""; wait(200)
                var one = find(room, "studio.first.3"), next = find(room, "studio.first.4"), last = find(room, "studio.last.4")
                mouseClick(next, next.width / 2, next.height / 2); verify(next.on)
                mouseClick(one, one.width + 1, one.height / 2); verify(one.on, "a press just beside a paint is a press on it")
                mouseClick(next, -1, next.height / 2); verify(next.on, "and just before the next one, on that")
                mouseClick(last, last.width / 2, -1); compare(String(room.easelInk).toLowerCase(), String(last.was).toLowerCase(), "a press just over a colour used last is a press on it")
                // the four sizes on the bench, with a brush and with words
                for (var hand of [0, 14]) {
                    room.easelPick(hand); wait(60)
                    var dots = []
                    for (var k = 0; k < 4; k++) { var dot = find(room, "studio.width." + k), dp = dot.mapToItem(studio, 0, 0); dots.push({ item: dot, under: null, name: "studio.width." + k, x: dp.x, y: dp.y, r: dp.x + dot.width, b: dp.y + dot.height, w: dot.width, h: dot.height, m: 0 }) }
                    wellSet(studio, dots, null, "the four sizes, tool " + hand)
                    for (k = 3; k >= 0; k--) { mouseClick(dots[k].item, dots[k].w / 2, dots[k].h / 2); pressed++; verify(dots[k].item.on, "size " + k + " is on after a press on it, tool " + hand) }
                    var number = null, slide = find(room, "studio.width")
                    for (k = 0; k < slide.children.length; k++) if (slide.children[k].text !== undefined && slide.children[k].text === String(Math.round(room.easelBreadth))) number = slide.children[k]
                    verify(!!number, "the number beside the four sizes")
                    verify(dots[3].r <= number.mapToItem(studio, 0, 0).x - 3, "the largest size stands clear of the number, tool " + hand)
                }
                verify(pressed >= 2 * 111 + 8, "every button was pressed: " + pressed)
            } finally { room.panel = ""; benchBack() }
        }

        // The studio lies over the menu. A press on anything in the studio is the studio's alone: it must not also reach the
        // row of places behind it, which would shut the studio and walk you off (handlers under a thing still see a press
        // on it). The whole window is pressed, point by point.
        function test_a_press_in_the_studio_stays_in_the_studio_data() {
            return [{ tag: "860x480", w: 860, h: 480, large: false }, { tag: "860x480 large", w: 860, h: 480, large: true }, { tag: "1440x860", w: 1440, h: 860, large: false }]
        }
        function test_a_press_in_the_studio_stays_in_the_studio(d) {
            var room = studioAt(d.w, d.h), studio = find(room, "studio")
            try {
                compare(room.mode, "menu", "the studio was opened from the menu")
                studio.large = d.large; wait(d.large ? 300 : 60)
                var close = find(room, "studio.close"), hang = find(room, "studio.hang"), n = 0
                function on(it, x, y, m) { if (!it || !it.visible) return false; var p = it.mapToItem(studio, 0, 0); return x >= p.x - m && x <= p.x + it.width + m && y >= p.y - m && y <= p.y + it.height + m }
                for (var y = 6; y < d.h; y += (y < 60 ? 12 : 24)) {
                    for (var x = 6; x < d.w; x += 12) {
                        if (on(close, x, y, 10) || on(hang, x, y, 2)) continue           // (those two do leave, and are meant to)
                        var was = [room.at, room.mode, room.privacy, room.party].join()
                        mouseClick(studio, x, y); n++
                        if (room.panel !== "studio" || [room.at, room.mode, room.privacy, room.party].join() !== was)
                            fail("a press at " + x + ", " + y + " went through the studio: panel '" + room.panel + "', " + was + " became " + [room.at, room.mode, room.privacy, room.party].join())
                        if (studio.open !== "" || studio.turned || studio.large !== d.large) { studio.open = ""; studio.turned = false; studio.large = d.large }
                    }
                }
                verify(n > 1500, "the whole window was pressed: " + n + " points")
            } finally { room.panel = ""; benchBack() }
        }

        // While your pictures stand open, "Pictures" is the one yellow thing on the bench: the tool in your hand is still
        // in your hand, and is put aside.
        function test_one_thing_on_the_bench_is_yellow_while_the_pictures_stand_open() {
            var room = studioAt(1200, 760), studio = find(room, "studio")
            try {
                var yellow = String(room.signal), names = ["draw", "eraser", "tool.90", "shapes", "tool.14"]
                function lit() { return ["turn"].concat(names).filter(function (n) { return String(find(room, "studio." + n).tone) === yellow }) }
                for (var tool of [0, 90, 26, 14]) {
                    room.easelPick(tool); studio.turned = false
                    compare(lit().length, 1, "one tool is yellow, tool " + tool + ": " + lit())
                    var held = lit()[0]
                    studio.turned = true
                    compare(lit(), ["turn"], "only \"Pictures\" is yellow while they stand open, tool " + tool)
                    verify(find(room, "studio." + held).on && find(room, "studio." + held).aside, "the tool in your hand is still on, and put aside, tool " + tool)
                }
                studio.turned = false
                compare(lit(), ["tool.14"], "and yellow again when the pictures go back")
            } finally { room.panel = ""; benchBack() }
        }

        // The buttons under a chosen picture: each in a place of its own, and what takes the picture away apart at the end.
        function test_the_buttons_under_a_picture_keep_their_places_data() {
            return [{ tag: "860x480", w: 860, h: 480 }, { tag: "1100x720", w: 1100, h: 720 }, { tag: "1440x860", w: 1440, h: 860 }]
        }
        function test_the_buttons_under_a_picture_keep_their_places(size) {
            var room = studioAt(size.w, size.h), studio = find(room, "studio")
            try {
                room.easelPick(0); room.easelDown(300, 300); room.easelMove(500, 420, false); room.easelMove(700, 300, false); room.easelUp(700, 300)
                room.keepAndHang()
                tryVerify(function () { return room.myPictures.length === 1 }, 5000, "the picture is kept")
                room.hang("")                                                     // (off the wall again, so that it can be hung from here)
                room.openStudio(true)
                var hall = find(room, "studio.pictures")
                tryVerify(function () { return hall.visible && hall.opacity > 0.99 }, 3000)
                var mine = find(room, "studio.mine.0")
                mouseClick(mine, mine.width / 2, mine.height / 2)
                tryVerify(function () { return !!room.pickedPicture }, 2000, "the picture is chosen")
                function box(name) { var it = find(room, "studio.pick." + name); if (!it.visible) return null; var p = it.mapToItem(hall, 0, 0); return { name: name, x: p.x, y: p.y, r: p.x + it.width, b: p.y + it.height } }
                function places() { return ["work", "hang", "share", "remove"].map(box).filter(function (q) { return !!q }) }
                var l = places(), by = {}
                compare(l.map(function (q) { return q.name }), ["work", "hang", "share", "remove"], "all four are there for a picture of your own that is only here")
                for (var i = 0; i < l.length; i++) {
                    by[l[i].name] = l[i]
                    verify(l[i].x >= 0 && l[i].r <= hall.width + 0.5 && l[i].b <= hall.height + 0.5, l[i].name + " is inside the pictures' board: " + [l[i].x, l[i].y, l[i].r, l[i].b].map(Math.round))
                    for (var j = i + 1; j < l.length; j++)
                        verify(l[i].r <= l[j].x || l[j].r <= l[i].x || l[i].b <= l[j].y || l[j].b <= l[i].y, l[i].name + " and " + l[j].name + " lie apart")
                }
                compare(by.work.y, by.hang.y, "\"Work on it\" and \"Hang it\" are one row")
                compare(by.share.y, by.remove.y, "\"Share with readers\" and what takes it away are the row under it")
                verify(by.share.y >= by.work.b, "the second row is under the first")
                compare(by.work.x, by.share.x, "both rows begin at the same edge")
                var thumbs = find(room, "studio.mine.0").mapToItem(hall, 0, 0)
                compare(Math.round(by.remove.r), Math.round(hall.width - by.work.x), "what takes it away is at the far end, as far from that edge as the first is from this one")
                verify(by.remove.x - by.share.r >= 24, "and stands apart from the button beside it: " + (by.remove.x - by.share.r))
                // one that goes leaves its place empty
                var before = by
                mouseClick(find(room, "studio.pick.hang"), 10, 10)
                tryVerify(function () { return room.hangingArt !== "" }, 2000, "it hangs")
                l = places()
                compare(l.map(function (q) { return q.name }), ["work", "share", "remove"], "\"Hang it\" is gone when it hangs")
                for (i = 0; i < l.length; i++) compare([l[i].x, l[i].y, l[i].r, l[i].b], [before[l[i].name].x, before[l[i].name].y, before[l[i].name].r, before[l[i].name].b], l[i].name + " stays where it was")
            } finally { room.panel = ""; benchBack() }
        }

        // What starts something with Bagira is a gold plate with dark letters, on the darts card and in the studio, and looks
        // like nothing beside it. Once it is on, it is marked as whatever else is on.
        function test_bagiras_buttons_are_gold_plates() {
            var room = studioAt(1200, 760), learn = find(room, "studio.learn"), clear = find(room, "studio.clear"), undo = find(room, "studio.undo")
            try {
                verify(learn.plate && !clear.plate && !undo.plate)
                compare(learn.line, room.ink, "dark letters on it")
                verify(learn.x >= clear.x + clear.width && Math.abs(learn.y - clear.y) < 1, "in line with the others")
                verify(learn.width >= learn.implicitWord + learn.lead + 16, "her head and the words have room")
                room.panel = "darts"
                var her = find(room, "darts.her"), board = find(room, "darts.board"), darts = find(room, "darts")
                darts.fresh(301, false); verify(her.plate && !board.plate)
                compare(her.height, board.height); verify(her.x + her.width <= board.x)
                darts.fresh(301, true); verify(!her.plate && her.on); compare(her.line, room.signal, "chosen, as 301 is")
                var card = find(room, "darts.card")
                for (var serbian of [false, true]) { Lang.serbian = serbian; wait(100); verify(card.wide, "the score and the buttons stay on one line" + (serbian ? ", in Serbian too" : "")) }
                darts.fresh(301, false)
            } finally { Lang.serbian = false; room.panel = ""; benchBack() }
        }

        // Learn to draw: a picture is chosen, each area is filled by following the dot with the brush, and what was on the
        // sheet and in your hand before comes back.
        function test_a_picture_is_learnt_by_following_the_dot() {
            var room = studioAt(1200, 760), studio = find(room, "studio"), board = find(room, "studio.board"), sheet = find(room, "studio.sheet")
            try {
                var k = sheet.width / 1483
                function paint(way) {
                    mousePress(board, way[0] * k, way[1] * k)
                    for (var i = 2; i < way.length; i += 2) mouseMove(board, way[i] * k, way[i + 1] * k)
                    mouseRelease(board, way[way.length - 2] * k, way[way.length - 1] * k)
                }
                room.easelBreadth = 14; room.easelPaint(3); room.easelMirror = 1
                paint([200, 200, 400, 300, 600, 250])
                var before = room.easelArt
                verify(room.easelStrokes.length > 0)
                // the pictures to choose from: fifteen, each inside the box and none on another
                mouseClick(find(room, "studio.learn")); tryCompare(studio, "open", "learn")
                var box = find(room, "studio.learnBox"); tryCompare(box, "opacity", 1, 2000); wait(200)
                var all = pressables(studio, box); compare(all.length, 15 + 2)
                wellSet(studio, all, null, "the pictures to learn")
                mouseClick(find(room, "studio.lesson.boat")); compare(studio.open, ""); compare(room.lessonKey, "boat")
                compare(room.easelStrokes.length, 0); compare(room.easelMirror, 0, "a mirror would paint outside the area")
                compare(room.easelErasing, false); compare(room.easelColour, "2", "the sun's own paint is in your hand")
                tryCompare(box, "opacity", 0, 2000)
                tryVerify(function () { return find(room, "studio.lead").visible }, 3000, "the dot shows the way")
                // half of it is not enough, and Undo takes a stroke back
                var way = room.lessonWays[0]
                paint(way.slice(0, 4)); compare(room.lessonDone, 0); verify(room.lessonShare > 0.05 && room.lessonShare < 0.9, "painted: " + room.lessonShare)
                room.easelUndo(); compare(room.easelStrokes.length, 0); compare(room.lessonShare, 0); compare(room.lessonKey, "boat")
                var areas = room.lesson.areas.length
                paint([20, 20, 60, 40, 100, 30]); var beside = room.easelStrokes.slice()                  // (far outside of the first area)
                for (var n = 0; n < areas; n++) {
                    for (var tries = 0; tries < 60 && room.lessonDone === n; tries++) {
                        var were = room.easelStrokes.slice(), moves = room.easelMoves.length
                        paint(room.lessonWays[0])
                        compare(room.easelMoves.length, moves + 1, "one stroke of yours, and nothing put to it")
                        compare(room.easelStrokes.slice(0, were.length).join(), were.join(), "and what was painted stays as it was")
                    }
                    compare(room.lessonDone, n + 1, "area " + n + " is full")
                }
                compare(room.easelStrokes.slice(0, beside.length).join(), beside.join(), "over the edge as well")
                verify(room.lessonOver); compare(room.lessonsKnown.length, 1)
                verify(find(room, "studio.note").text.indexOf("Finished: Sailing boat") === 0, find(room, "studio.note").text)
                // Undo takes your last stroke back, Redo lays it down again
                room.easelUndo(); compare(room.lessonDone, areas - 1); room.easelRedo(); compare(room.lessonDone, areas); verify(room.lessonOver)
                // another colour is yours to choose, and the one button fills the area for you
                mouseClick(settled(find(room, "studio.lesson.next"), "Another one")); verify(!!room.lesson && room.lessonKey !== "boat", "another one: " + room.lessonKey); compare(room.lessonDone, 0)
                room.easelPaint(9); mouseClick(settled(find(room, "studio.lesson.fill"), "Fill it in for me")); compare(room.lessonDone, 1); compare(room.easelStrokes[1].charAt(0), "9")
                // and out of it again: your brush is as it was, and Undo leads back to the picture from before
                mouseClick(settled(find(room, "studio.lesson.stop"), "Stop")); compare(room.lesson, null); compare(room.easelBreadth, 14); compare(room.easelColour, "3"); compare(room.easelMirror, 1)
                compare(room.easelStrokes.length, 2, "what was filled in stays")
                for (var u = 0; u < 20 && room.easelArt !== before; u++) room.easelUndo()
                compare(room.easelArt, before)
            } finally { benchBack() }
        }

        // In a lesson Bagira looks over the bench, under the paints, and says how each area is painted: on her card,
        // or in the line on the board where the window is too low for it. She walks over to your chair meanwhile.
        function test_bagira_gives_the_drawing_lesson_data() { return [{ tag: "1440x860", w: 1440, h: 860, card: true }, { tag: "800x600", w: 800, h: 600, card: false }] }
        function test_bagira_gives_the_drawing_lesson(size) {
            var room = studioAt(size.w, size.h), studio = find(room, "studio"), her = find(room, "studio.teacher"), card = find(room, "studio.teacher.said"), paints = find(room, "studio.paints"), board = find(room, "studio.bench")
            function spoken() { return saidAloud(room.shelf.parent.basecamp.calls).filter(function (w) { return w !== "" }) }
            try {
                verify(!her.visible, "no lesson, no teacher")
                room.learn("mug"); tryCompare(her, "up", 1, 3000)
                verify(her.visible); compare(card.visible, size.card)
                verify(her.y >= paints.y + paints.height && her.x + her.width <= studio.width, "under the paints, and in the window")
                verify(her.mapToItem(studio, 0, her.height).y <= board.mapToItem(studio, 0, 0).y + 1, "behind the bench")
                if (size.card) verify(card.y >= 0 && card.y + card.height <= her.height - her.tall, "her card is over her ears, whole")
                for (var n = 0; n < room.lesson.areas.length; n++) {
                    compare(room.lessonSaid, LessonBook.SAID.mug[n]); compare(find(room, "studio.teacher.words").text, room.lessonSaid)
                    tryVerify(function () { return spoken().indexOf(room.lessonSaid) >= 0 }, 3000, "and said aloud: " + room.lessonSaid)
                    if (n > 0) compare(find(room, "studio.note").text.indexOf(room.lessonSaid.substr(room.lessonSaid.indexOf(". ") + 2)) > 0, !size.card, find(room, "studio.note").text)
                    room.lessonFull()
                }
                room.easelLast = room.lesson.areas.concat(room.lesson.areas).map(function (a, i) { return "#C8452" + i.toString(16) }); wait(50)
                verify(her.fits && her.up === 1, "a row of paints used last does not push her out"); compare(card.visible, size.card)
                verify(room.lessonOver); compare(room.lessonSaid, LessonBook.SAID.mug[n], "and a word at the end")
                tryCompare(room.kitty, "place", "easel0", 20000, "she has come to your chair")
                tryCompare(room.kitty, "mode", "rest", 5000); verify(room.kitty.wait > 2)
                studio.open = ""; room.lessonStop(); compare(room.lessonSaid, ""); tryCompare(her, "visible", false, 3000)
            } finally { benchBack() }
        }

        // Every size of window, every tool, in the room and large: nothing in the studio is cut off, nothing lies on
        // anything else, and what stands on the bench and over the sheet stays in its place when the tool changes.
        function test_nothing_in_the_studio_is_cut_off_or_jumps_data() {
            return [{ tag: "860x480", w: 860, h: 480 }, { tag: "900x560", w: 900, h: 560 }, { tag: "1000x480", w: 1000, h: 480 }, { tag: "1100x720", w: 1100, h: 720 }, { tag: "1200x860", w: 1200, h: 860 }, { tag: "1240x860", w: 1240, h: 860 }, { tag: "1440x860", w: 1440, h: 860 }, { tag: "2100x860", w: 2100, h: 860 }]
        }
        function test_nothing_in_the_studio_is_cut_off_or_jumps(size) {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            room.width = size.w; room.height = size.h
            room.openStudio(false); room.forceActiveFocus()
            var studio = find(room, "studio"), bench = find(room, "studio.bench"), named = find(room, "studio.named")
            tryCompare(studio, "opacity", 1, 3000)
            var still = ["turn", "draw", "eraser", "tool.90", "shapes", "tool.14", "inkTap", "width", "alpha", "hang", "undo", "redo", "clear", "helpers", "steady", "guidesButton", "papers", "zoomOut", "zoom", "zoomIn", "large", "close"]
            function box(name) {
                var it = find(room, "studio." + name)
                if (!it || !it.visible) return null
                var p = it.mapToItem(studio, 0, 0); return { name: name, item: it, x: p.x, y: p.y, r: p.x + it.width, b: p.y + it.height }
            }
            function within(q, what) { verify(q.x >= -0.5 && q.y >= -0.5 && q.r <= studio.width + 0.5 && q.b <= studio.height + 0.5, q.name + " stands inside, " + what + ": " + [q.x, q.y, q.r, q.b]) }
            function apart(l, what) {
                for (var i = 0; i < l.length; i++) for (var j = i + 1; j < l.length; j++)
                    verify(l[i].r <= l[j].x + 0.5 || l[j].r <= l[i].x + 0.5 || l[i].b <= l[j].y + 0.5 || l[j].b <= l[i].y + 0.5, l[i].name + " and " + l[j].name + " lie apart, " + what)
            }
            room.easelMirror = 4; room.easelSteady = true; room.easelGuides = true; room.easelSpent = 800          // (all there can be on the board under the tools)
            for (var large = 0; large < 2; large++) {
                studio.large = large === 1; wait(200)
                var first = null
                for (var tool of [0, 26, 14, 90, 91]) {
                    var what = "tool " + tool + (large ? ", large" : "")
                    room.easelPick(tool); wait(150)
                    var l = still.map(box).filter(function (q) { return !!q })
                    var at = l.map(function (q) { return q.name + " " + Math.round(q.x) + " " + Math.round(q.y) }).join("; ")
                    if (first === null) first = at; else compare(at, first, "nothing jumps, " + what)
                    var board = ["note", "helped", "fullness"].map(box); compare(board.indexOf(null), -1)
                    l = l.concat(board, [box("paperUnder")], large ? [] : [box("tray"), box("paints")])
                    l.forEach(function (q) { within(q, what) }); apart(l, what)
                    verify(find(room, "studio.note").width > 150, "the hint has room, " + what)
                    if (tool === 0 || tool === 14) { var most = box("width.3"), track = box("width"); verify(most.r + 4 <= track.r - 21, "the four sizes end before the number, " + what + ": " + (track.r - 21 - most.r)) }
                }
                still.forEach(function (n) {                          // and what a button is called lies beside it, inside the window
                    var q = box(n); if (!q) return
                    studio.named(q.item, "Take a colour from the picture", "Ctrl Shift Z", true)
                    var t = box("named"); verify(!!t, n + " is named"); within(t, "the name of " + n); apart([q, t], "the name of " + n)
                    studio.named(q.item, "", "", false)
                })
                for (var drawer of large ? ["kinds", "paints", "paper", "helpers"] : ["colours", "paper", "helpers"]) {
                    studio.open = drawer; wait(250)
                    var d = box(({ kinds: "tray", paints: "paints", colours: "coloursBox", paper: "papersBox", helpers: "helpersBox" })[drawer])
                    verify(!!d, drawer + " is open"); within(d, drawer); verify(d.b <= bench.y + 0.5, drawer + " ends above the bench")
                }
                studio.open = ""
                // a book that comes meanwhile is said on the board under the tools, and only there
                room.easelPick(0); room.easelNote = ""; studio.tip = ""
                room.arrivals = [{ key: "zDvB", title: "Another", work: { title: "Another" } }, { key: "zDvA", title: "A history of the locked room and of those who sat in it", work: { title: "A" } }]
                tryCompare(find(room, "studio.arrival"), "opacity", 1, 2000)
                verify(!find(room, "arrival").shown, "no card over the sheet")
                l = still.map(box).filter(function (q) { return !!q }).concat(["arrival", "helped", "fullness"].map(box))
                l.forEach(function (q) { within(q, "a book has come") }); apart(l, "a book has come")
                l = ["arrival.title", "arrival.go", "arrival.later", "helped"].map(box); apart(l, "the words of the line"); verify(l[0].item.width > 60, "its title has room: " + l[0].item.width)
                studio.say("Something about the sheet"); tryCompare(find(room, "studio.arrival"), "opacity", 0, 2000)
                studio.tip = ""; tryCompare(find(room, "studio.arrival"), "opacity", 1, 2000)
                room.arrivals = []; tryCompare(find(room, "studio.arrival"), "visible", false, 2000)
            }
            room.panel = ""
        }

        // The small bookcase: thick spines fill a board before its 28 places are taken, and none stands past its end.
        function test_the_reading_shelf_never_runs_past_its_boards() {
            var shelf = findChild(openRoom(install({})), "readingArt")
            var titles = []
            for (var i = 0; i < 80; i++) titles.push("Book number " + i)
            var books = shelf.shelved(titles, [])
            verify(books.length > 28 && books.length < 56, "two boards, filled by width: " + books.length)
            books.forEach(function (b) {
                verify(b.at + b.thick * 10 <= shelf.board, b.title + " ends on its board")
                verify(b.from >= 0 && b.to > b.from && b.to <= shelf.board, b.title + " has a stretch of its board")
            })
        }

        // The desk's card leads with what readers come to the desk for. Get books is its first button and its one filled
        // one, and first in the card's words, on its switch and of its two halves; the node's screen and the dashboard
        // come after it, outlined, as do the buttons of the ways themselves. With the node down Reconnect stands before
        // them all and is the filled one: it leads nowhere, so it has no arrow.
        function test_the_desk_card_leads_with_get_books_data() { return [{ tag: "two halves", w: 1200, h: 760 }, { tag: "one at a time", w: 900, h: 560 }] }
        function test_the_desk_card_leads_with_get_books(size) {
            var reader = install({})
            reader.width = size.w; reader.height = size.h
            var room = openRoom(reader), lib = reader.shelf.library
            tryCompare(room, "fade", 1, 5000)
            room.go("desk")
            tryCompare(room, "panel", "desk", 8000)
            var card = findChild(room, "desk.card"), get = findChild(room, "desk.pc"), node = findChild(room, "desk.node"), wiki = findChild(room, "desk.wiki"), every = findChild(room, "desk.dashboard"), again = findChild(room, "desk.retry")
            tryCompare(card, "opacity", 1, 3000)
            function buttons() { return everyOne(card, function (it) { return typeof it.label === "string" && typeof it.outlined === "boolean" }) }
            function filled() { return buttons().filter(function (b) { return !b.outlined }).map(function (b) { return b.label }) }
            function foot() { return buttons().filter(function (b) { return b.parent === get.parent }).sort(function (a, b) { return a.x - b.x }).map(function (b) { return b.label + (b.arrow ? " \u2192" : "") }) }
            compare(foot(), ["Get books \u2192", "Parallel Wiki \u2192", "System \u2192", "List of Books \u2192"], "the foot of the card, from the left")
            compare(get.x, 0, "Get books is the first")
            compare(filled(), ["Get books"], "and the one filled button of the card")
            verify(buttons().length > 3, "(the ways have buttons of their own, and they were counted: " + buttons().length + ")")
            card.ways.forEach(function (w) { card.way = w.key; verify(findChild(room, "desk.go." + w.key).outlined, "the button of \u201c" + w.name + "\u201d leads away: outlined"); compare(filled(), ["Get books"]) })
            // the same order in the card's own words, on its switch and of its halves
            verify(card.sub.indexOf("new books") > 0 && card.sub.indexOf("new books") < card.sub.indexOf("Parallel Wiki") && card.sub.indexOf("Parallel Wiki") < card.sub.indexOf("System"), card.sub)
            var books = findChild(room, "desk.seg.books"), nodes = findChild(room, "desk.seg.node")
            compare(card.two, size.w >= 1000)
            if (card.two) verify(books.visible && nodes.visible && books.x < nodes.x, "where books come from, then the node")
            else {
                compare(card.part, "books", "the half that shows first")
                verify(books.visible && !nodes.visible)
                var tabs = [findChild(room, "desk.part.books"), findChild(room, "desk.part.node")]
                verify(tabs[0].visible && tabs[1].visible && tabs[0].x < tabs[1].x, "and the first on the switch")
                press(tabs[1], "System"); tryVerify(function () { return nodes.visible && !books.visible }, 2000, "the switch shows the other half")
                press(tabs[0], "Where books come from"); tryVerify(function () { return books.visible && !nodes.visible }, 2000)
            }
            var heading = /(\w+) ways a book gets here/.exec(saying(card))
            if (heading) compare(heading[1], ["No", "One", "Two", "Three", "Four", "Five", "Six", "Seven"][card.ways.length], "the heading counts the ways that are listed")
            else verify(card.low, "(a low window has no heading over the ways)")
            // the node is down: Reconnect first, and the filled one
            lib.reconnectNeeded = true
            tryVerify(function () { return again.visible }, 3000, "Reconnect is offered")
            compare(foot(), ["Reconnect", "Get books \u2192", "Parallel Wiki \u2192", "System \u2192", "List of Books \u2192"])
            compare(filled(), ["Reconnect"], "one filled button still")
            var end = every.mapToItem(card, every.width, 0).x
            verify(end <= card.width - 36, "all five stand on the card: the last ends at " + end + " of " + card.width)
            lib.reconnectNeeded = false
            tryVerify(function () { return !again.visible && filled().join() === "Get books" }, 3000)
            // and it opens the computer
            press(settled(get, "Get books"), "Get books")
            tryCompare(room, "panel", "pc", 3000)
            verify(!card.enabled, "the card it left takes no press while it fades away under the computer's screen")
        }

        // The black computer in the middle: you sit down to it, it opens Parallel Wiki, and Esc closes it.
        function test_the_middle_computer_is_the_wiki() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            room.use("wiki")
            tryVerify(function () { room.step(0.05); return room.panel === "wiki" }, 8000, "its screen opens")
            compare(room.seat, "desk", "and you sit at the desk")
            var wiki = findChild(room, "wiki")
            tryCompare(wiki, "opacity", 1, 3000)
            verify(!findChild(room, "pc").shown && !findChild(room, "node").shown, "and no other screen with it")
            // its name on the desk, and its headings close up, are in the room's display face, as "Get books" beside it
            var rest = findChild(room, "wikiRest"), name = null; for (var i = 0; i < rest.children.length; i++) if (rest.children[i].text === "Parallel Wiki") name = rest.children[i]
            verify(name); compare(name.font.family, room.serif); compare(name.font.weight, Font.Normal); verify(name.contentWidth < 880, "it stays on the glass: " + name.contentWidth)
            compare(findChild(room, "wiki.title").font.family, room.serif)
            keyClick(Qt.Key_Escape)
            tryCompare(room, "panel", "", 3000)
        }

        // The middle computer: Parallel Wiki, asked for through the app and its core, a page at a time.
        function test_the_wiki_computer_reads_parallel_wiki() {
            var row = { t: "row", s: "Aba", p: "/wiki/circles/aba", w: "1 Oct 2026, 10:00", x: "in Circles" }
            var reader = install({ wikiPages: { "/": { path: "/", title: "Parallel Wiki", article: false, blocks: [{ t: "p", s: "Hello <b>there</b>" }] }, "/recent": { path: "/recent", title: "Recent changes", article: false, blocks: [row] },
                                                "/wiki/circles/aba": { path: "/wiki/circles/aba", title: "Aba", article: true, blocks: [{ t: "p", s: "A Circle" }] } } })
            var room = openRoom(reader)
            room.panel = "wiki"
            var wiki = find(room, "wiki"); tryCompare(wiki, "opacity", 1, 3000)
            tryVerify(function () { return find(room, "wiki.title").text === "Parallel Wiki" && wiki.changes.length === 1 }, 5000, wiki.error)
            press(settled(findChild(room, "wiki.change.0"), "the edit"), "the edit")
            tryVerify(function () { return find(room, "wiki.title").text === "Aba" }, 5000, wiki.error)
            press(settled(findChild(room, "wiki.close"), "Close"), "Close"); compare(room.panel, "")
        }

        // The right computer shows this machine's own blockchain node: its figures, or that there is none.
        function test_the_right_computer_shows_this_machines_node() {
            var reader = install({})
            var room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            var lib = room.lib, was = lib.bridge || lib.host, node = null, asked = []
            lib.bridge = { callModuleAsync: function (module, method, args, done, ms) {
                if (module !== "blockchain_module") return was.callModuleAsync(module, method, args, done, ms)
                asked.push(method)
                done(node ? node[method] : JSON.stringify({ error: "timeout", module: module, method: method }))
            } }
            room.askChain()
            tryVerify(function () { return asked.length === 1 })
            compare(room.chain, null)
            compare(room.chainSays, "offline")
            // as the node answers (docs: GET /cryptarchia/info and /network/info), once bare and once wrapped
            node = { get_cryptarchia_info: JSON.stringify({ cryptarchia_info: { lib: "aa", tip: "f44d00112233445566778899aabbccdd00112233445566778899aabbccdde2f5", slot: 5218460, height: 184220, state: "Online" }, phase: "Following" }),
                     get_network_info: JSON.stringify({ success: true, value: { n_peers: 41, peer_id: "x" }, error: null }),
                     get_time_info: JSON.stringify(JSON.stringify({ current_slot: 5218470, current_epoch: 12 })) }
            room.askChain()
            tryVerify(function () { return !!room.chain && room.chain.epoch === 12 })
            compare(room.chainSays, "online  ·  block 184,220  ·  41 peers")
            compare(room.chain.slot, 5218470)
            verify(asked.every((m) => ["get_cryptarchia_info", "get_network_info", "get_time_info"].indexOf(m) >= 0), "nothing about a wallet is asked: " + asked)
            // nonsense from another module harms nothing
            for (const odd of ["", "null", "[]", "{\"height\":\"many\"}", "{\"height\":-4}", "{\"value\":{\"value\":{\"value\":{}}}}"]) {
                node = { get_cryptarchia_info: odd, get_network_info: odd, get_time_info: odd }
                room.askChain()
                tryVerify(function () { return room.chain === null }, 2000, "from " + odd)
            }
            lib.bridge = null
        }

        // The System screen steers this machine's blockchain node. A node made up for the test: the module's own
        // method names and answers (0.4.4), its state kept between the calls.
        function madeUpNode(lib) {
            var was = lib.bridge || lib.host
            var n = { here: true, runs: false, online: true, mining: false, auto: true, tickets: 2, vouchers: 1, asked: [], started: [], refuse: ({}), hold: null, config: "/made/up/user_config.yaml",
                      log: ["2026-12-24T17:58:02.1Z  INFO node: started", "2026-12-24T17:58:09.4Z  WARN network: a peer went away", "2026-12-24T17:58:11.0Z ERROR node: something broke"] }
            function id(k) { return (k + 4096).toString(16).padStart(64, "0") }
            function good(v) { return JSON.stringify({ success: true, value: v === undefined ? null : v, error: null }) }
            function wrong(e) { return JSON.stringify({ success: false, value: null, error: e }) }
            var does = {
                start: function (a) { n.started.push(a); if (n.runs) return wrong("The node is already running."); n.runs = true; return good() },
                stop: function () { n.runs = false; return good() },
                get_cryptarchia_info: function () { return good(JSON.stringify({ lib: id(1), lib_slot: 900, tip: id(200), slot: 990, height: 200, mode: n.online ? "Online" : "Bootstrapping" })) },
                get_network_info: function () { return good(JSON.stringify({ n_peers: 7, n_connections: 9 })) },
                get_time_info: function () { return good(JSON.stringify({ genesis_time: "2026-09-28T12:30:00Z", current_slot: 1000, current_epoch: 3, era_timings: { "0": { slot_duration_ms: 1000, slots_per_epoch: 300 } } })) },
                get_chain_id: function () { return good("made-up-net") },
                pow_status: function () { return good(JSON.stringify({ is_mining: n.mining, are_rewards_enabled: true, auto_claim: { is_armed: n.auto, tick: { unit: "seconds", value: 300 }, targets: [{ public_key: id(5), threshold: "2000000000", balance: "5" }] } })) },
                pow_start_mining: function () { n.mining = true; return good() }, pow_stop_mining: function () { n.mining = false; return good() },
                pow_start_auto_claim: function () { n.auto = true; return good() }, pow_stop_auto_claim: function () { n.auto = false; return good() },
                pow_claimable_rewards: function () { return good(JSON.stringify({ claimable_tickets: n.tickets, slots_until_expiry: [] })) },
                pow_claim: function (a) { compare(a.length, 1); compare(a[0], ""); n.tickets = 0; return good(id(9)) },
                leader_claim: function () { n.vouchers = 0; return good(id(8)) },
                wallet_get_claimable_vouchers: function () { var v = []; for (var i = 0; i < n.vouchers; i++) v.push({}); return good(JSON.stringify({ vouchers: v, reward_amount: "500000000", total_claimable: "500000000" })) },
                wallet_get_known_addresses: function () { return good([id(5), id(6)]) },
                wallet_get_balance: function (a) { return good(a[0] === id(5) ? "1000000000" : "250000000") },
                wallet_get_leader_aged_notes: function () { return good(JSON.stringify({ tip: id(200), notes: [{}], total_value: "1000000000" })) },
                get_peer_id: function (a) { compare(a[0], n.config); return good("12D3KooWMadeUpMadeUpMadeUpMadeUpPjty") },
                blend_info: function () { return good(JSON.stringify({ node_id: "x", core_info: null })) },
                get_block: function (a) { var k = parseInt(a[0], 16) - 4096; return good(JSON.stringify({ header: { parent_block: id(k - 1), slot: 990 - (200 - k) * 30 }, transactions: k % 2 ? [] : [{ mantle_tx: { ops: [{}] } }] })) }
            }
            lib.bridge = { callModuleAsync: function (module, method, args, done, ms) {
                if (module === "parallel_shelf_core" && method === "nodeFiles") return done(n.config ? good({ config: n.config, deployment: "" }) : wrong("No node is set up on this machine."))
                if (module === "parallel_shelf_core" && method === "nodeLog") { n.wanted = args[0]; return done(good(n.log.slice(-args[0]))) }
                if (module !== "blockchain_module") return was.callModuleAsync(module, method, args, done, ms)
                n.asked.push(method)
                if (n.hold === method) { n.answer = function () { n.hold = null; done(does[method](args)) }; return }
                if (!n.here) return done(JSON.stringify({ error: "timeout", module: module, method: method }))
                if (n.refuse[method]) return done(wrong(n.refuse[method]))
                if (!n.runs && method !== "start") return done(wrong("The node is not running."))
                done(does[method](args))
            } }
            return n
        }
        function test_the_node_takes_its_orders_from_the_system_screen() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            var lib = room.lib, n = madeUpNode(lib), link = find(room, "chain.link")
            function press(name) { var b = find(room, name); verify(b && b.visible && b.enabled, name + " can be pressed"); b.clicked() }
            function shows(name) { var b = find(room, name); return !!b && b.visible }
            function says(key) { return find(room, "chain.says." + key).text }
            // no module at all: said, with the way to it, and nothing that cannot be done
            n.here = false; room.askChain(); room.panel = "node"
            compare(room.sysTab, "chain", "the node first"); compare(room.nodeTab, "node"); verify(shows("node.stage") && !shows("node.log") && !shows("chain.row.mine"))
            function goTo(tab) { room.nodeTab = tab }
            tryCompare(find(room, "node.stage"), "text", "No node yet"); compare(find(room, "chain.lane").at, -1)
            verify(shows("chain.do.get") && !shows("chain.do.start") && !shows("chain.do.stop") && !shows("chain.do.fund"))
            // (Basecamp is asked to open that app, or to offer it; where it cannot, the way there is said)
            var launched = [], host = lib.host
            lib.host = { request: function (what, args, done) { launched.push([what, args.app]); done({ ok: launched.length === 1, data: null, error: "" }) } }
            press("chain.do.get"); compare(JSON.stringify(launched), '[["basecamp.apps.launch","blockchain_ui"]]'); compare(link.said, ""); verify(!shows("chain.said"))
            press("chain.do.get"); verify(link.said.indexOf("sidebar") > 0); verify(shows("chain.said")); lib.host = host
            // the module without a node running in it
            n.here = true; room.askChain()
            tryCompare(find(room, "node.stage"), "text", "Not started")
            verify(shows("chain.do.start") && !shows("chain.do.stop") && !shows("chain.do.get"))
            // no settings yet: it is not started with nothing
            var config = n.config; n.config = ""
            press("chain.do.start")
            tryVerify(function () { return shows("chain.said") && link.said.indexOf("Blockchain app") > 0 }); compare(n.started.length, 0); compare(link.doing, "")
            n.config = config
            press("chain.do.start")
            tryCompare(find(room, "node.stage"), "text", "Online")
            compare(JSON.stringify(n.started), JSON.stringify([[config, ""]]))
            tryVerify(function () { return link.blocks.length === 12 && !link.waiting }, 5000)
            // the cards, in the Blockchain app's order: name and figure
            var cards = []; for (var i = 0; i < 12; i++) { var d = find(room, "chain.tile." + i).modelData; cards.push(d[0] + " " + d[1]) }
            compare(cards.join(" | "), "Total stake (TestToken) 1 | Balance (TestToken) 1.25 | Blend Edge | Epoch 3 | Ready to Claim 1 | Peers 7 | Peer ID 12D3Ko…Pjty | Mining tickets 2 | Slot 990 | Height 200 | LiB 000000…1001 | TiP 000000…10c8")
            compare(find(room, "chain.lane").at, 5, "a reward waits: it earns")
            compare(link.blocks[0].height, 200); compare(link.blocks[11].height, 189)
            // the same blocks are not fetched twice, nor its name
            var fetched = n.asked.filter(function (m) { return m === "get_block" }).length
            compare(fetched, 12); room.askChain(); tryVerify(function () { return !link.waiting }); compare(n.asked.filter(function (m) { return m === "get_block" }).length, 12)
            compare(n.asked.filter(function (m) { return m === "get_peer_id" }).length, 1)
            // the button at the top mines and stops mining
            press("chain.do.fund"); tryVerify(function () { return n.mining && !link.order && !!link.mining && link.mining.on }); compare(find(room, "chain.do.fund").label, "Stop Mining")
            press("chain.do.fund"); tryVerify(function () { return !n.mining && !link.order && !!link.mining && !link.mining.on }); compare(find(room, "chain.do.fund").label, "Fund")
            // a node told to stop in its first moments can hang: not before ten seconds
            press("chain.do.stop"); verify(shows("chain.sure")); press("chain.sure.yes"); verify(n.runs, "too early"); verify(link.said !== "" && shows("chain.said"))
            link.started = 0
            // mining and rewards on their pages
            goTo("mining"); verify(!shows("node.stage"))
            press("chain.do.mine"); tryVerify(function () { return n.mining && !link.order && says("mine").indexOf("On") === 0 })
            press("chain.do.mine"); tryVerify(function () { return !n.mining && !link.order && says("mine").indexOf("Off") === 0 })
            press("chain.do.auto"); tryVerify(function () { return !n.auto && !link.order && says("auto").indexOf("Off") === 0 })
            press("chain.do.auto"); tryVerify(function () { return n.auto && !link.order && says("auto").indexOf("On") === 0 })
            n.refuse.pow_claim = "Failed to claim PoW rewards: NoClaimTarget"
            press("chain.do.mined"); tryVerify(function () { return link.bad && link.said.indexOf("full") > 0 }); compare(n.tickets, 2)
            n.refuse = ({})
            press("chain.do.mined"); tryVerify(function () { return says("mined") === "Nothing waiting" })
            goTo("rewards"); compare(says("made"), "1 waiting  ·  ≈0.5 TestToken before fees")
            press("chain.do.made"); tryVerify(function () { return says("made").indexOf("Nothing waiting") === 0 }); verify(!shows("chain.do.made"))
            compare(find(room, "chain.lane").at, 4, "an old enough note: it is in the draw")
            // a block's details, and the log
            goTo("explorer"); var h = find(room, "chain.block.1").height
            room.blockOpen = link.blocks[1].id; tryVerify(function () { return find(room, "chain.block.1").height > h })
            tryVerify(function () { return find(room, "node.tray.last").text === "17:58:11  node: something broke" }, 5000); verify(!shows("chain.log")); compare(find(room, "chain.log").count, 0, "folded it reads one line and draws no list")
            compare(n.wanted, 1); var tray = find(room, "node.tray"), folded = tray.height
            press("node.tray.head"); tryCompare(find(room, "chain.log"), "count", 3); compare(n.wanted, 300); tryVerify(function () { return tray.height > 200 && shows("chain.log") }); verify(!shows("node.log") && !shows("node.tray.last"))
            var page = find(room, "chain.page"); verify(page.y + page.height <= tray.y, "the page ends where the tray begins")
            press("chain.log.bad"); tryCompare(find(room, "chain.log"), "count", 2); room.nodeLogBad = false
            press("node.tray.head"); tryCompare(tray, "height", folded); verify(!shows("chain.log.bad"))
            // stopping asks first; "leave it" leaves it
            goTo("node"); press("chain.do.stop"); press("chain.sure.no"); verify(n.runs); verify(!shows("chain.sure"))
            goTo("settings"); press("chain.do.restart"); press("chain.sure.yes"); tryVerify(function () { return n.started.length === 2 && link.stage === "online" })
            link.started = 0; goTo("node")
            press("chain.do.stop"); press("chain.sure.yes"); tryCompare(find(room, "node.stage"), "text", "Not started"); verify(!n.runs); compare(find(room, "chain.lane").at, -1)
            // while it starts it says so, and takes no second order
            n.hold = "start"; press("chain.do.start"); tryCompare(find(room, "node.stage"), "text", "Starting…"); verify(!shows("chain.do.start") && !shows("chain.do.stop") && shows("chain.do.wait")); compare(find(room, "chain.lane").at, 0)
            n.online = false; n.answer(); tryCompare(find(room, "node.stage"), "text", "Bootstrapping…"); compare(find(room, "chain.lane").at, 1)
            // before it is online the questions that wait inside it are not put, nor the orders
            n.asked = []; room.askChain(); tryVerify(function () { return n.asked.length >= 3 && !link.waiting })
            verify(n.asked.every(function (m) { return m.indexOf("pow_") < 0 && m.indexOf("wallet_") < 0 && m !== "leader_claim" }), "" + n.asked)
            verify(!find(room, "chain.do.fund").enabled); goTo("mining"); verify(!shows("chain.do.mined") && !shows("chain.do.mine"))
            // with the screen closed only what everybody can see is asked
            n.online = true; room.panel = ""; n.asked = []; room.askChain(); tryVerify(function () { return n.asked.length === 3 && !link.waiting })
            compare(n.asked.join(" "), "get_cryptarchia_info get_network_info get_time_info")
            // the other tab is the app's own dashboard
            room.panel = "node"; compare(room.nodeTab, "node", "opened again it starts at the front"); room.sysTab = "app"; tryVerify(function () { return shows("node.tile.0") && !shows("node.stage") })
            // its log is in the same tray
            verify(!shows("node.log")); press("node.tray.head"); tryVerify(function () { return shows("node.log") && !shows("chain.log") && !shows("chain.log.bad") }); compare(find(room, "node.log").count, room.logRows.length)
            room.panel = ""; room.panel = "node"; verify(!room.trayOpen, "opened again it is folded")
            lib.bridge = null
        }

        // The dashboard: the books you are reading and what is new, each on a board; pressed, a book opens or is shown.
        function test_the_dashboard_shows_what_you_read_and_what_is_new() {
            var reader = install({})
            var room = openRoom(reader), lib = room.lib
            tryCompare(room, "fade", 1, 5000)
            sized(reader, room, 1200, 800)
            function shows(name) { var b = find(room, name); return !!b && b.visible }
            reader.shelf.shownMine = []; reader.shelf.shownOthers = []
            room.panel = "node"; room.sysTab = "app"
            tryVerify(function () { return shows("node.yours.none") && shows("node.new.none") })
            var mine = books(3), others = books(30).slice(3), asked = []
            mine.forEach(function (w, i) { w.addedAt = 1000 + i }); others.forEach(function (w, i) { w.addedAt = 5000 - i })
            others[4].addedAt = 9000
            reader.shelf.shownMine = mine; reader.shelf.shownOthers = others
            // nothing read yet: your newest first; and the newest of the others'
            tryVerify(function () { return shows("node.yours.0") && shows("node.new.0") && !shows("node.new.none") })
            compare(find(room, "node.yours.0").work.cid, mine[2].cid); compare(find(room, "node.new.0").work.cid, others[4].cid)
            // opened books come first, the last one before the rest
            lib.saveReadingPosition(mine[0].cid, 2, 1); wait(5); lib.saveReadingPosition(mine[1].cid, 1, 1)
            verify(lib.readAt(mine[1].cid) > 1 && lib.readAt(mine[2].cid) === 0)
            tryVerify(function () { var b = find(room, "node.yours.0"); return b && b.work.cid === mine[1].cid }); verify(!find(room, "node.yours.2"))
            // both boards end above the tray, within the card
            var last = find(room, "node.new.0"), at = last.mapToItem(room, 0, last.height), tray = find(room, "node.tray").mapToItem(room, 0, 0)
            verify(at.y <= tray.y, at.y + " above " + tray.y)
            // a new one is shown on its shelf, and nothing is fetched for it
            find(room, "node.new.0").clicked()
            compare(room.panel, "shelves"); compare(room.arriving, "")
            tryVerify(function () { return !find(room, "node.new.0") }, 2000, "closed, the page keeps no books")
            room.panel = ""
        }

        // You look down and about: your body stays, and steps round after you when your head has gone too far.
        // Backwards your legs go backwards. Seated you face as the seat does.
        function test_your_body_has_its_own_direction() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            function run(seconds) { for (var t = 0; t < seconds; t += 0.02) room.step(0.02) }
            room.me.pitch = -1.2; room.me.yaw = 0; room.bodyYaw = 0
            room.me.yaw = 0.5; run(1)
            fuzzyCompare(room.bodyYaw, 0, 0.01, "a look aside leaves your feet where they are")
            room.me.yaw = 1.2; run(1.2)
            fuzzyCompare(room.bodyYaw, 1.2, 0.06, "further round, they follow")
            room.me.pitch = 0; room.me.yaw = 2; run(0.1)
            compare(room.bodyYaw, 2)
            room.me.x = 0; room.me.z = 0.5; room.me.yaw = 0; room.me.pitch = -1.2; run(0.1)
            var was = room.stride
            room.held = { back: true }; run(0.4)
            verify(room.stride < was, "backwards, your legs go backwards")
            was = room.stride
            room.held = { fwd: true }; run(0.4)
            verify(room.stride > was)
            room.held = ({})
        }

        // She hunts the lights of a party again (once a stroke of yours is a while ago).
        function test_she_hunts_the_party_lights() {
            var room = openRoom(install({}))
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            function run(seconds, until) { for (var t = 0; t < seconds && !(until && until()); t += 0.05) room.step(0.05); return !until || until() }
            run(1)
            room.offTold = true                            // (she has put it out once already: this time it stays on)
            room.toggleParty()
            verify(run(40, function () { return room.hunt >= 2 }), "she is after a light")
        }

        // At a party, with you standing still in every way she picks: she does not freeze half-way.
        function test_at_a_party_she_never_freezes() {
            var reader = install({})
            var room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            room.party = true
            var still = 0, worst = 0, x = 0, z = 0
            for (var t = 0; t < 240; t += 0.05) {
                room.step(0.05)
                const waits = room.kitty.mode === "go" && room.kitty.x === x && room.kitty.z === z
                still = waits ? still + 0.05 : 0
                worst = Math.max(worst, still)
                x = room.kitty.x; z = room.kitty.z
            }
            verify(worst < 12, "the longest she stood still on her way: " + worst.toFixed(1) + " s")
        }

        // You were walking over to her and opened something else: you do not set off again after it.
        function test_a_card_ends_the_walk_to_her() {
            var reader = install({})
            var room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            function run(seconds) { for (var t = 0; t < seconds; t += 0.05) room.step(0.05) }
            run(1)
            for (var n = 0; n < 240 && !(room.kitty.mode === "rest" && room.kitty.y < 1.5 && room.petReach() > 0.5); n++) run(0.5)      // (on a slow machine she has had time to go somewhere)
            room.petCat()
            verify(room.petGo !== null, "on your way to her: she is " + room.kitty.mode + " at " + room.kitty.y.toFixed(2))
            room.panel = "shelves"; run(0.1); room.panel = ""
            verify(room.petGo === null)
            var x = room.me.x, z = room.me.z
            run(1.5)
            verify(Math.hypot(room.me.x - x, room.me.z - z) < 0.15, "you stay where you are")
            compare(room.petNow, 0)
        }

        // On your own feet in the middle of the tour, then standing still: she takes you in hand again.
        function test_standing_still_she_leads_you_again() {
            var reader = install({})
            var room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            function run(seconds) { for (var t = 0; t < seconds; t += 0.05) room.step(0.05) }
            run(1)
            room.tourFromDoor()
            verify(room.guided)
            run(2)
            room.freeRoam(); room.idleT = 0
            verify(!room.guided)
            run(5)
            verify(!room.guided, "five seconds is somebody reading a spine")
            run(1.5)
            verify(room.guided, "she leads again")
            room.stopTour()
            verify(!room.touring && !room.guided)
            run(6)
            verify(!room.guided, "no tour, nobody is led")
        }

        // E on her from across the room: you walk over, and only then does your hand come up.
        function test_you_walk_over_to_pet_her() {
            var reader = install({})
            var room = openRoom(reader)
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)
            room.setMode("roam")
            function run(seconds) { for (var t = 0; t < seconds; t += 0.05) room.step(0.05) }
            run(1)
            compare(room.kitty.mode, "rest")
            var far = room.petReach()
            verify(far > 1.2, "she starts across the room: " + far.toFixed(2))
            room.petCat()
            verify(room.petGo !== null, "you set off toward her")
            compare(room.petNow, 0)
            tryVerify(function () { run(0.25); return room.petNow > 0 }, 8000)
            verify(room.petReach() <= 1.1, "at arm's length: " + room.petReach().toFixed(2))
            verify(room.petReach() > 0.45, "and not on top of her")
            verify(room.kitty.purr > 0)
            run(3)
            compare(room.petNow, 0, "the hand goes down again")
        }

        // Moving pictures that take too long on average make the moving view coarser; that is remembered,
        // and a still view is sharp. A late picture now and then (the host's own pacing) changes nothing.
        function test_the_moving_view_keeps_up() {
            var room = openRoom(install())
            tryCompare(room, "fade", 1, 5000)
            ownPace(room)                // no pictures of its own: every step is one of these
            room.windowActive = true            // (nothing a test opens is in front, and the room only judges itself while it is)
            room.awakeFor = 6                   // (and not while it is still loading)
            // She lies asleep where she lies at the start, but for the part about her: what she would do is up to chance.
            function asleep() { ownPace(room); Object.assign(room.kitty, { wait: 1e6, blinkIn: 1e6, voiceIn: 1e6, earIn: 1e6, slowIn: 1e6, washIn: 1e6, glance: 1e6 }) }
            asleep()
            function turn(times, seconds) {
                for (var i = 0; i < times; i++) { room.me.yaw += 0.01; room.step(typeof seconds === "function" ? seconds(i) : seconds) }
            }
            function stand() { for (var i = 0; i < 30; i++) room.step(0.016) }
            room.setMode("roam")
            var first = room.movingScale
            turn(200, 0.016)
            compare(room.movingScale, first)
            turn(300, function (i) { return i % 4 === 0 ? 0.028 : 0.014 })     // one picture in four late, sixty a second all the same
            compare(room.movingScale, first, "a wobble in the pacing is not slowness")
            turn(40, 0.03)
            verify(room.movingScale < first, "coarser when pictures take too long: " + JSON.stringify([first, room.movingScale, room.movingMs, room.fade, room.awakeFor, room.movedFor, room.windowActive, room.stillFor, room.mode, room.panel, room.seat, !!room.glide, room.me.yaw]))
            compare(room.renderScale, room.movingScale)
            turn(200, 0.03)
            compare(room.movingScale, room.leastScale)
            stand()
            compare(room.renderScale, 1)
            room.setMode("menu"); room.setMode("roam")
            compare(room.movingScale, room.leastScale, "remembered")
            room.patience = 1
            turn(100, 0.016); stand()
            verify(room.movingScale > room.leastScale, "tried finer after a good while")
            // She moves while you stand: the view stays sharp for her.
            room.kitty.wait = 0; room.me.x = 0; room.me.z = 1.6; room.me.yaw = 0       // (all the room before you)
            for (var k = 0; k < 40; k++) room.step(0.016)
            var from = room.kitty.x, walked = false
            for (var n = 0; n < 1500; n++) {
                if (room.kitty.mode === "rest" && !walked) room.kitty.wait = 0          // (now and then she would rather stay)
                room.step(0.016)
                if (room.kitty.x !== from) walked = true
                if (room.me.x !== 0 || room.me.z !== 1.6) break                         // (she walked up to you and you made way: now it is you who moves)
                if (room.renderScale !== 1) break
            }
            verify(walked, "she went somewhere")
            if (room.me.x === 0 && room.me.z === 1.6) compare(room.renderScale, 1)
            // A sharp picture that takes long is not asked for twenty times a second. (With her asleep.)
            asleep()
            for (n = 0; n < 200; n++) room.step(0.016)
            room.step(0.04)
            for (var i = 0; i < 40; i++) room.step(0.04)
            var before = room.draws
            for (i = 0; i < 50; i++) room.step(0.04)
            verify(room.draws - before <= 14, "pictures in two seconds: " + (room.draws - before))
        }

        // A core from before the sounds: the room asks once and is quiet.
        function test_an_older_core_has_no_sounds() {
            var lib = install({ oldCore: true }).shelf.library
            lib.playSound("chime")
            lib.speak("Hello.")
            tryVerify(function () { return !lib.soundWorks && !lib.voiceWorks }, 3000)
        }

        // The names come with the package, and a package without them has a board all the same.
        function test_the_board_of_contributors() {
            var room = openRoom(install({})), meta = findChild(room, "contributors.meta")
            tryCompare(room, "fade", 1, 5000)
            room.use("contributors")
            compare(room.panel, "contributors")
            verify(room.contributors.length > 0 && meta.text.indexOf(room.thanked.day) > 0, "the list in the package: " + meta.text)
            room.contributors = []
            compare(meta.text, "")
            compare(findChild(room, "contributor.0"), null)
            room.contributors = ["first-reader", "second-reader"]
            tryVerify(function () { return findChild(room, "contributor.1") !== null }, 2000)
            compare(meta.text.indexOf("2 names"), 0)
        }
    }
}

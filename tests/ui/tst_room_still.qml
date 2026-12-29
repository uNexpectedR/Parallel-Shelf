import QtQuick
import QtCore
import QtTest
import "../../src/qml"
import "../../src/qml/room/logic.mjs" as Logic

// The room opens as a picture. The full room comes when it is asked for, and only then.
Item {
    id: bench
    width: 1280
    height: 720

    FakeNetwork { id: network }
    Component { id: installMaker; Install {} }
    Component { id: memoryMaker; Settings { category: "parallel_shelf_v1" } }

    // The Shelf as Basecamp opens it: straight into the room, while its saved settings are still being read.
    Component {
        id: basecampMaker
        Item {
            id: opened
            property var network
            property alias basecamp: logos
            property alias shelf: shelf
            width: bench.width; height: bench.height
            FakeBasecamp { id: logos; network: opened.network; app: shelf }
            Main { id: shelf; anchors.fill: parent; logosHost: logos; canDrawRoom: true }
        }
    }

    TestCase {
        name: "RoomStill"
        when: windowShown

        function initTestCase() {
            Qt.application.organization = "parallel-shelf-tests"
            Qt.application.domain = "parallel-shelf.test"
        }

        function init() {
            failOnWarning(/room\/\w+\.(qml|mjs):\d+.*(Error|not an lvalue|Unable to assign)/)
            mouseMove(bench, 600, 90)          // (the pointer does not rest where the last test left it)
        }

        function find(item, name) {
            if (!item) return null
            if (item.objectName === name) return item
            for (var i = 0; i < item.children.length; i++) {
                var got = find(item.children[i], name)
                if (got) return got
            }
            return null
        }

        // shader: how it stands when the room asks for it ("ready", or "working" until ready() is called)
        property var waiting: null
        function ready() { verify(waiting !== null); waiting("ready"); waiting = null }
        function start(shader, full) {
            var memory = memoryMaker.createObject(bench)
            memory.setValue("roomFull", !!full)
            memory.setValue("roomWindow", false)
            memory.sync()
            memory.destroy()
            var reader = createTemporaryObject(installMaker, bench, { network: network, width: bench.width, height: bench.height })
            reader.shelf.canDrawRoom = true
            waiting = null
            // (as soon as the room is there. A slow machine is longer than a second and a half at building it, and then it has asked
            // for its shader already, without this: it is to ask again)
            var view = reader.shelf.roomView, given = function () {
                var room = view.item, asked = room.warm || room.asking
                room.warmer = function (url, done) { if (shader === "ready") done("ready"); else { waiting = done; done("working") } }
                if (asked) { room.warm = room.asking = room.warming = false; room.askWarm() }
            }
            view.loaded.connect(given)
            reader.shelf.openRoom()
            tryVerify(function () { return view.item }, 60000)
            tryVerify(function () { return view.item && view.item.mode === "menu" }, 60000)
            return reader
        }

        // Without a graphics card the app is the picture: every way to the drawn room says why it stays, and what was chosen before is kept.
        function test_without_a_graphics_card_the_picture_stays() {
            var memory = memoryMaker.createObject(bench)
            memory.setValue("roomFull", true); memory.setValue("roomWindow", false); memory.sync(); memory.destroy()
            var reader = createTemporaryObject(installMaker, bench, { network: network, width: bench.width, height: bench.height }), shelf = reader.shelf, asked = 0
            shelf.canDrawRoom = false; shelf.openRoom()
            tryVerify(function () { return shelf.roomView.item }, 25000)
            var room = shelf.roomView.item
            room.warmer = function () { asked++ }
            tryVerify(function () { return room.mode === "menu" && room.fade === 1 }, 25000)
            wait(1700)                                              // (the shader would have been asked for by now)
            compare([shelf.roomOpen, room.still, room.wanted, room.drawing, asked], [true, true, "", false, 0])
            compare(room.lib.roomFull, true, "what was chosen is kept")
            verify(!find(room, "hero.roam").visible); verify(!find(room, "hero.keys").visible); verify(!find(room, "hero.room.full")); verify(find(room, "hero.room.still"))
            var ways = [function () { room.go("roam") }, function () { room.tourFromDoor() }, function () { room.woolFromDoor() }, function () { room.hoopFromDoor() }, function () { room.chooseRoom(true) },
                        function () { room.forceActiveFocus(); keyClick(Qt.Key_T) }, function () { keyClick(Qt.Key_G) }, function () { keyClick(Qt.Key_B) }]
            for (var i = 0; i < ways.length; i++) {
                room.notice = ""; ways[i]()
                compare([room.still, room.wanted, room.mode, room.notice], [true, "", "menu", "This needs a graphics card."], "way " + i)
            }
            room.walkOff(); compare(room.mode, "menu")
            compare(room.lib.roomFull, true)
            for (var place of ["shelves", "desk", "chair", "easel"]) { room.go(place); compare(room.at, place); verify(room.panel !== "", place + " opens"); room.go("door") }
            shelf.canDrawRoom = true; verify(find(room, "hero.roam").visible, "with a card nothing is held back")
        }

        // Basecamp can say so only when the room has been asked for already.
        function test_a_graphics_card_found_missing_later_brings_the_picture_back() {
            var reader = start("ready", false), room = reader.shelf.roomView.item
            room.wanted = "menu"; reader.shelf.canDrawRoom = false
            compare([room.wanted, room.still], ["", true]); compare(room.lib.roomFull, false)
        }

        // The room's file takes seconds to read: beside the window's own work, never in it.
        function test_the_window_stays_alive_while_the_room_is_read() {
            var reader = createTemporaryObject(installMaker, bench, { network: network, width: bench.width, height: bench.height }), shelf = reader.shelf
            var coming = findChild(shelf, "shelf.roomComing")
            verify(!coming.visible)
            shelf.canDrawRoom = true
            shelf.openRoom()
            compare(shelf.roomView.status, Loader.Loading); compare(shelf.roomView.item, null, "asking for it does not wait for it")
            verify(coming.visible, "its ground and the name stand there meanwhile"); compare(coming.width, shelf.width); compare(coming.height, shelf.height)
            shelf.roomOpen = false                                   // turned away before it is there: nothing is left behind
            verify(!coming.visible); compare(shelf.roomView.item, null)
            shelf.openRoom()
            tryVerify(function () { return shelf.roomView.item }, 25000)
            compare(shelf.roomView.status, Loader.Ready); verify(!coming.visible)
            compare(shelf.roomView.item.shelf, shelf)
        }

        // The doorway in every window: what can be pressed or read in it stands inside the window, and clear of the rest.
        // What the picture does not show (it is behind you, or this window cuts it off) has a plain line under the list of
        // places, and what it does show has its small lamp: one or the other, and never a line across a lamp.
        function test_the_doorway_keeps_clear_of_itself_data() {
            return [{ tag: "2000 x 1071", w: 2000, h: 1071 }, { tag: "1490 x 803", w: 1490, h: 803 }, { tag: "1200 x 760", w: 1200, h: 760 }, { tag: "1100 x 660", w: 1100, h: 660 },
                    { tag: "1000 x 620", w: 1000, h: 620 }, { tag: "900 x 600", w: 900, h: 600 }, { tag: "760 x 540", w: 760, h: 540 }, { tag: "700 x 480", w: 700, h: 480 }]
        }
        function test_the_doorway_keeps_clear_of_itself(size) {
            var reader = start("ready", false)
            reader.width = size.w; reader.height = size.h
            var room = reader.shelf.roomView.item
            tryVerify(function () { return room.fade === 1 && find(room, "hero").opacity === 1 }, 5000)
            wait(400)          // (she makes way for the buttons)
            tryVerify(function () { return find(room, "hero.go.contributors") }, 3000, "the lines under the places are there")
            var names = ["hero.roam", "hero.privacy", "hero.language", "hero.room", "hero.keys", "hero.tour.words", "hero.tour.words.left", "nav.door", "nav.shelves", "nav.desk", "nav.chair", "nav.easel", "nav.roam",
                         "place.shelves", "place.desk", "place.chair", "place.easel", "hero.go.painting", "hero.go.artwork", "hero.go.contributors"], boxes = []
            for (var i = 0; i < names.length; i++) {
                var it = find(room, names[i])
                if (names[i].indexOf("hero.go.") !== 0) verify(it, names[i] + " is there")          // (those only stand where the picture does not show the thing itself)
                if (it && it.visible) { var p = it.mapToItem(room, 0, 0); boxes.push({ name: names[i], x: p.x, y: p.y, r: p.x + it.width, b: p.y + it.height }) }
            }
            // a lamp or a line for each of the three that no place of the menu leads to, and the lamps clear of the lines
            var still = find(room, "stillView").item, door = find(room, "hero"), list = find(room, "hero.list"), lines = 0
            ;["painting", "artwork", "contributors"].forEach(function (name) {
                var lamp = find(room, "still." + name), line = find(room, "hero.go." + name)
                var lit = !!lamp && lamp.visible, said = !!line && line.visible
                verify(lit !== said, name + ": a lamp in the picture (" + lit + ") or a line under the places (" + said + "), one of the two")
                compare(door.unseen.indexOf(name) >= 0, said, name)
                if (said) { lines++; var at = line.mapToItem(room, 0, 0), edge = list.mapToItem(room, list.width, 0).x
                            verify(at.x + line.width <= edge + 0.5, name + " ends where the list ends: " + (at.x + line.width) + ", " + edge) }
            })
            verify(lines >= 1 && find(room, "hero.go.contributors").visible, "the contributors are behind you in every window")
            still.spots.forEach(function (spot) {
                var lamp = find(room, "still." + spot[0])
                if (!lamp || !lamp.visible) return
                var c = lamp.mapToItem(room, lamp.width / 2, lamp.height / 2)
                boxes.forEach(function (box) {          // (the lamp and its ring, and a little air round them)
                    verify(c.x + 10 <= box.x || c.x - 10 >= box.r || c.y + 10 <= box.y || c.y - 10 >= box.b, "the lamp of " + spot[0] + " touches " + box.name + ": " + JSON.stringify([c, box]))
                })
            })
            var face = find(room, "hero.tour.picture")
            if (face.visible) { var q = face.mapToItem(room, face.width * 0.12, 8); boxes.push({ name: "her face", x: q.x, y: q.y, r: q.x + face.width * 0.76, b: room.height }) }      // (a whisker may pass over a line)
            var over = find(room, "hero.tour.way")                // her tour: one of the rows counted above
            verify(over && over.visible, "her tour is offered in every window")
            verify(find(room, "hero.wool.way").visible, "and her wool")
            for (i = 0; i < boxes.length; i++) {
                var a = boxes[i]
                verify(a.x >= 0 && a.y >= 0 && a.r <= room.width + 0.5 && a.b <= room.height + 0.5, a.name + " is in the window: " + JSON.stringify(a))
                for (var j = 0; j < i; j++) {
                    var b = boxes[j]
                    verify(a.r <= b.x + 0.5 || b.r <= a.x + 0.5 || a.b <= b.y + 0.5 || b.b <= a.y + 0.5, a.name + " lies on " + b.name + ": " + JSON.stringify([a, b]))
                }
            }
        }

        // The choice of views rests folded and faded; under the pointer it opens, and then a row can be pressed.
        function pick(room, kind) {
            var frame = find(room, "hero.room"), head = find(room, "hero.room.head")
            tryVerify(function () { var row = find(room, "hero.room." + kind); return row && (kind === "still" || row.y > 0) }, 5000, "the row is there: the 3D view's comes once the core has said that this computer can have it")
            mouseMove(room, 5, room.height / 2); mouseMove(head, head.width / 2, head.height / 2)
            tryVerify(function () { return frame.lift === 1 }, 3000, "it opens under the pointer")
            mouseClick(find(room, "hero.room." + kind))
        }
        function press(room) {
            tryVerify(function () { return room.fade === 1 && find(room, "hero").opacity === 1 }, 5000)
            var label = find(room, "hero.room").label
            pick(room, room.still && !room.wanted ? "full" : "still")
            verify(find(room, "hero.room").label !== label, "the switch answers: " + label)
        }

        function drawn(room) { return find(room, "roomShader") !== null }

        function test_a_new_reader_gets_the_picture_and_stays_there() {
            var reader = start("ready"), room = reader.shelf.roomView.item
            verify(room.still)
            compare(find(room, "still.picture").status, Image.Ready)
            tryVerify(function () { return room.warm }, 6000, "the shader is made ready meanwhile")
            wait(600)
            verify(room.still, "nobody is moved into the full room")
            verify(!room.drawing && !drawn(room) && !room.loaded, "and nothing of it is made")
        }

        function test_the_places_open_the_same_cards() {
            var reader = start("ready"), room = reader.shelf.roomView.item, still = find(room, "stillView").item
            room.placeKeys.slice(1).forEach(function (name) {
                room.go(name)
                compare(room.panel, Logic.SPOTS[name].show, name)
                room.closeCard()
                compare(room.panel, "")
                compare(room.at, "door")
            })
            var seen = 0
            still.spots.forEach(function (spot) {
                var p = still.onScreen(spot[2])
                if (p.x < 0 || p.x > still.width || p.y > still.height || still.covered(p.x, p.y)) return
                seen++
                verify(find(room, "still." + spot[0]).visible, spot[0])
                mouseMove(still, p.x, p.y)
                verify(still.aim !== "", spot[0])
                mouseClick(still, p.x, p.y)
                verify(room.panel !== "", spot[0])
                room.panel = ""
            })
            verify(seen >= 6, "places in the picture: " + seen)
            tryCompare(find(room, "hero"), "opacity", 1, 3000)
            compare(still.under(100, 250), "", "not through the words")
            verify(room.still)
        }

        // Darts in the still view: the picture of the board, the darts and the chalk over it, and the same game.
        function test_darts_are_played_over_the_picture() {
            var room = start("ready").shelf.roomView.item, darts = find(room, "darts"), view = find(room, "still.view")
            room.go("darts")
            tryCompare(view, "status", Image.Ready, 5000)
            tryVerify(function () { return darts.awake }, 3000)
            verify(view.source.toString().endsWith("/view-darts.jpg"))
            var p = darts.onScreen(0, 0.134), hand = find(room, "darts.hand")
            mousePress(hand, p.x, p.y - hand.y); wait(300); mouseRelease(hand, p.x, p.y - hand.y)
            tryVerify(function () { return darts.game.turn.length === 1 }, 3000)
            compare(darts.stuck.length, 1)
            compare(find(room, "darts.slate.0").now, String(darts.game.left[0]))
            var slate = find(room, "darts.slate.0"), board = darts.onScreen(-0.2255, 0)
            verify(slate.x + slate.width < board.x, "the slate lies beside the board")
            room.closeCard()
            compare(room.panel, ""); compare(room.at, "door"); verify(room.still)
        }

        function test_every_card_opens_and_you_stay_at_the_door() {
            var room = start("ready").shelf.roomView.item, still = find(room, "stillView").item
            var opens = { easel: "collection", canvases: "collection" }, view = find(room, "still.view")
            compare(view.source.toString(), "", "no second picture while no card is open")
            Object.keys(Logic.SPOTS).slice(1).forEach(function (name) {
                if (Logic.SPOTS[name].full) { room.panel = ""; room.go(name); compare(room.panel, "", name + " is for the room you walk in"); return }
                room.go(name)
                verify(view.source.toString().endsWith("/view-" + name + ".jpg"), name)
                tryCompare(view, "status", Image.Ready, 5000)
            })
            room.panel = ""
            still.names.filter(function (n) { return n !== "desk" }).concat(["contributors"]).forEach(function (name) {
                room.use(name)
                compare(room.panel, opens[name] || name)
                room.panel = ""
                compare(room.at, "door")
                compare(view.source.toString(), "")
            })
            room.seatNow("chair")                         // (as when a book opens)
            compare(room.me.z, Logic.SPOTS.door.z)
            compare(room.seat, "")
            var door = find(room, "hero")
            tryVerify(function () { return room.fade === 1 && door.shown && door.opacity === 1 }, 5000, "the doorway is back")
            door.unseen.forEach(function (name) { verify(find(room, "hero.go." + name).visible, name) })
            compare(door.unseen.join(), "contributors", "what is behind you, and is no place of the menu, has a line under the places")
            tryVerify(function () { mouseClick(find(room, "hero.go.contributors")); return room.panel === "contributors" }, 5000)      // (the last card is still fading out)
            room.panel = ""
            tryVerify(function () { return door.shown && door.opacity === 1 }, 5000)
            mouseClick(find(room, "place.easel"))
            tryCompare(room, "panel", "collection", 5000, "and the pictures are a place of it")
        }

        // A card that has just opened lies over the doorway while that fades away under it. A press on the card is a
        // press on the card: no row of the page behind it takes it too.
        function test_a_press_on_a_card_is_not_a_press_on_the_doorway_behind_it() {
            var room = start("ready").shelf.roomView.item, door = find(room, "hero")
            tryVerify(function () { return room.fade === 1 && door.opacity === 1 }, 5000)
            var row = find(room, "place.shelves"), line = find(room, "hero.go.contributors")
            var at = row.mapToItem(bench, row.width / 2, row.height / 2), under = line.mapToItem(bench, line.width / 2, line.height / 2)
            room.go("desk")
            compare(room.panel, "desk")
            var card = find(room, "desk.card"), on = card.mapFromItem(bench, at.x, at.y)
            verify(on.x > 0 && on.y > 0 && on.x < card.width && on.y < card.height, "the card lies over that row: " + JSON.stringify(on))
            verify(door.visible && door.opacity > 0.5, "and the page is still fading away under it")
            mouseClick(bench, at.x, at.y)
            compare(room.panel, "desk", "a press on the card where a place of the menu was")
            compare(room.at, "desk")
            mouseClick(bench, under.x, under.y)
            verify(room.panel !== "contributors", "and one where a line under the places was opens at most what the card has there: " + room.panel)
        }

        function test_nothing_in_the_picture_runs() {
            var room = start("ready").shelf.roomView.item, still = find(room, "stillView").item, before = room.draws
            tryCompare(find(room, "hero"), "opacity", 1, 3000)
            // (a lamp that is to be seen; the armchair's lies under Bagira's rows in some windows, and there the hand is on them)
            var lit = still.spots.filter(function (s) { return still.inView(still.onScreen(s[2])) }), p = still.onScreen(lit[0][2])
            verify(lit.length >= 3, lit.length + " lamps in the picture")
            mouseMove(still, p.x, p.y)
            verify(find(room, "still.name").visible, "the name of " + lit[0][0])
            var hidden = still.spots.filter(function (s) { return s[0] === "chair" })[0], q = still.onScreen(hidden[2])
            if (!still.inView(q)) { compare(still.under(q.x, q.y), "", "under her rows the picture does not answer"); verify(!find(room, "still.chair").visible, "and shows no lamp") }
            wait(1000)
            compare(room.draws, before)
        }

        function test_the_switch_waits_for_the_shader_and_is_remembered() {
            var reader = start("working"), room = reader.shelf.roomView.item, lib = reader.shelf.library
            press(room)
            verify(room.still && room.wanted === "menu" && !room.drawing)
            verify(/getting ready/.test(room.notice), room.notice)
            compare(lib.roomFull, true)
            room.go("shelves")
            compare(room.panel, "shelves", "everything works meanwhile")
            ready()
            tryVerify(function () { return room.warm }, 5000)
            wait(500)
            verify(room.still, "an open card is not taken away")
            room.closeCard()
            tryVerify(function () { return !room.still }, 20000)
            verify(drawn(room))
            compare(room.mode, "menu")
            compare(find(room, "hero.room").label, "Room view")

            press(room)
            verify(room.still)
            compare(lib.roomFull, false)
            tryVerify(function () { return !room.drawing && !drawn(room) }, 4000)
        }

        // Static view, Room view and 3D view: the third one opens the window, keeps the picture here, and is kept.
        function test_the_third_way_is_a_window_of_its_own() {
            var reader = start("ready"), room = reader.shelf.roomView.item, lib = reader.shelf.library, fake = reader.basecamp
            tryVerify(function () { return room.fade === 1 && find(room, "hero").opacity === 1 }, 5000)
            function orders(what) { return fake.windowOrders.filter(function (o) { return o[0] === what }).length }
            compare(room.roomKind, "still")
            pick(room, "window")
            tryVerify(function () { return room.outsideRoom.on }, 3000)
            verify(lib.roomWindow && !lib.roomFull && room.still && room.wanted === "")
            compare(find(room, "hero.room").label, "3D view")
            compare(orders("open"), 1)
            mouseClick(find(room, "hero.roam"))
            tryVerify(function () { return orders("open") === 2 }, 3000, "Walk around goes there")
            verify(room.still && room.wanted === "", "and the room here is not made for it")
            fake.windowOpen = false                       // its window was closed
            tryVerify(function () { return !room.outsideRoom.on }, 3000)
            compare(room.roomKind, "window", "the choice stays")
            pick(room, "still")
            verify(!lib.roomWindow && !lib.roomFull)
            compare(room.roomKind, "still")
        }

        // The three stand on the right, under the index of the places, one width and one height, each with what draws it.
        // What is chosen in the 3D view opens the menu it has here: each of them, one after another.
        function test_every_menu_of_the_3d_view_opens_over_the_picture() {
            var reader = start("ready"), room = reader.shelf.roomView.item
            tryCompare(room, "fade", 1, 5000)
            var card = { easel: "collection", canvases: "collection", liked: "collection" }
            for (var what of room.outsideRoom.menus) {
                if (["privacy", "mixnet", "weblink"].indexOf(what) >= 0) continue
                room.outsideRoom.hear({ did: "open", what: what })
                compare(room.panel, card[what] || what)
                verify(room.still)
            }
            for (var says of ["mixnet", "weblink"]) {
                room.notice = ""
                room.outsideRoom.hear({ did: "open", what: says })
                compare(room.panel, "")
                verify(room.notice !== "", says)
            }
            var was = room.privacy
            room.outsideRoom.hear({ did: "open", what: "privacy" })
            compare(room.privacy, !was)
            // a book left open would lie over the menu
            reader.shelf.reading = { cid: "left-open", title: "Left open" }
            verify(room.covered)
            room.outsideRoom.hear({ did: "open", what: "wiki" })
            verify(!room.covered && !reader.shelf.reading)
            compare(room.panel, "wiki")
        }
        // The numbers along the top belong to the still view: gold lines join them to its button, folded or open, in a wide
        // window and in a narrow one. What you point at lights its way; with another view chosen they lead to that one.
        function test_gold_lines_join_the_numbers_to_the_still_view() {
            var reader = start("ready"), room = reader.shelf.roomView.item
            tryVerify(function () { return room.fade === 1 && find(room, "hero").opacity === 1 }, 5000)
            var still = find(room, "stillView").item, rail = find(room, "door.rail"), frame = find(room, "hero.room"), end = find(room, "door.rail.end"), keys = ["door", "shelves", "desk", "chair", "easel"]
            compare(rail.guides.map(function (g) { return g.key }), keys)
            function joined(what) {
                verify(rail.visible && rail.opacity === 1, what)
                keys.forEach(function (k) { var g = find(room, "door.guide." + k), n = find(room, "nav." + k), at = n.mapToItem(still, n.numberAt, 0); verify(Math.abs(g.head.x - at.x) < 1, what + ": " + k + " hangs from its number"); verify(g.head.x <= rail.turn + 1, what + ": and leads on to the right") })
                var at = frame.mapToItem(still, 0, 0), x = end.x + end.width / 2, y = end.y + end.height / 2
                verify(x >= at.x - 1 && x <= at.x + frame.width && y >= at.y - 1 && y <= at.y + frame.height && (Math.abs(x - at.x) <= 1 || Math.abs(y - at.y) <= 1), what + ": it ends on the button's edge: " + [x, y, at.x, at.y])
            }
            mouseMove(room, 5, room.height / 2)
            tryVerify(function () { return frame.lift === 0 }, 3000); compare(frame.height, frame.folded, "the choice of views is folded")
            compare(find(room, "hero.room.now").text, "Static view")
            joined("folded")
            verify(!find(room, "still.name").visible || find(room, "still.name").opacity === 0, "no name without the pointer")
            var lit = function () { return keys.filter(function (k) { return find(room, "door.guide." + k).lit }).join() }
            compare(lit(), "")
            keys.forEach(function (k) { var n = find(room, "nav." + k); mouseMove(n, n.width / 2, n.height / 2); compare(lit(), k, "at its number"); verify(rail.lit) })
            mouseMove(room, 5, room.height / 2)
            still.aim = "node"; compare(lit(), "desk", "at a thing on the desk"); verify(find(room, "still.name").visible)
            still.aim = ""; compare(lit(), "")
            frame.touched = true; tryCompare(frame, "lift", 1, 3000); joined("open"); frame.touched = false
            var was = reader.width
            reader.width = 1700; wait(50); joined("wide"); verify(rail.beside, "in from the left"); reader.width = was; wait(50)
            room.panel = "contributors"; verify(!rail.visible, "not over a page"); room.panel = ""
            tryVerify(function () { return rail.visible }, 3000)
            reader.shelf.library.roomWindow = true
            compare(room.roomKind, "window"); tryCompare(rail, "row", 2, 2000); joined("the 3D view")
            reader.shelf.library.roomWindow = false
        }
        // From a page of the still view too: Walk around closes it, and you walk.
        function test_walk_around_from_a_page_of_the_still_view_data() { return [2, 3, 4, 5].map(function (n) { return { tag: String(n), key: String(n) } }) }
        function test_walk_around_from_a_page_of_the_still_view(page) {
            var reader = start("ready"), room = reader.shelf.roomView.item
            tryVerify(function () { return room.fade === 1 && find(room, "hero").opacity === 1 }, 5000)
            keyClick(page.key); tryVerify(function () { return room.panel !== "" && room.still }, 3000, "its page is open")
            var walk = find(room, "nav.roam"); tryVerify(function () { return walk.visible && find(room, "roomNav").opacity === 1 }, 3000); wait(300)
            mouseClick(walk)
            tryVerify(function () { return !room.still && room.mode === "roam" }, 10000, "you walk"); compare(room.panel, ""); compare(room.wanted, "")
        }
        // Walking about, the places and the choice of views stand along the top too, with the lines between them. The pointer
        // is hidden there: V opens the choice and lets it go, a number or a press chooses, V, Esc or a press beside it closes.
        function test_the_places_and_the_views_while_you_walk_data() { return [{ tag: "960", w: 960, h: 680 }, { tag: "1280", w: 1280, h: 720 }] }           // (no larger than the test's own window: it presses a row)
        function test_the_places_and_the_views_while_you_walk(way) {
            var reader = start("ready"); reader.width = way.w; reader.height = way.h
            var room = reader.shelf.roomView.item, rail = find(room, "door.rail"), frame = find(room, "hero.room"), nav = find(room, "roomNav"), end = find(room, "door.rail.end"), looker = find(room, "looker")
            tryVerify(function () { return room.fade === 1 && find(room, "hero").opacity === 1 }, 5000)
            room.chooseRoom(true); tryVerify(function () { return !room.still }, 10000)
            tryVerify(function () { return room.fade === 1 && find(room, "hero").opacity === 1 }, 5000); compare(room.roomKind, "full"); verify(rail.visible, "the lines at the doorway of the room view")
            room.go("roam"); compare(room.mode, "roam")
            tryVerify(function () { return nav.opacity === 1 && rail.opacity === 1 && frame.lift === 0 }, 5000)
            verify(rail.visible && frame.visible); compare(find(room, "hero.room.now").text, "Room view"); verify(looker.free)
            var name = find(room, "roomName"); verify(nav.x > name.x + name.implicitWidth + 24, "clear of the app's name")
            var at = frame.mapToItem(room, 0, 0), x = end.x + 4, y = end.y + 4
            verify(Math.abs(x - at.x) <= 1 && y > at.y && y < at.y + frame.height || Math.abs(y - at.y) <= 1 && x > at.x && x < at.x + frame.width, "the lines end on the button: " + [x, y, at.x, at.y])
            verify(!nav.enabled && !frame.enabled, "a click in the room is not a click up there")
            function press(k, t) { room.key({ key: k, text: t, modifiers: Qt.NoModifier, isAutoRepeat: false, accepted: false }) }
            press(Qt.Key_V, "v"); verify(room.viewAsked && !looker.free && nav.enabled && frame.enabled); tryCompare(frame, "lift", 1, 3000)
            press(Qt.Key_Escape, ""); verify(!room.viewAsked); compare(room.mode, "roam", "Esc closed the choice, not the walk"); verify(looker.free)
            press(Qt.Key_V, "v"); press(Qt.Key_V, "v"); verify(!room.viewAsked)
            press(Qt.Key_V, "v"); press(Qt.Key_2, "2"); verify(!room.viewAsked); compare([room.mode, room.roomKind].join(), "roam,full", "the view you have")
            press(Qt.Key_V, "v"); room.panel = "chain"; verify(!room.viewAsked); tryVerify(function () { return !rail.visible }, 3000, "not over a page"); room.panel = ""
            tryVerify(function () { return frame.opacity > 0.8 }, 3000); wait(500)          // (the page has faded away: while it does it still takes a press)
            press(Qt.Key_V, "v"); tryCompare(frame, "lift", 1, 3000); mouseClick(find(room, "hero.room.still"))
            tryCompare(room, "still", true, 5000); compare(room.roomKind, "still"); compare(room.mode, "menu"); verify(!room.viewAsked)
        }
        // Under the places: the words stand over the middle of the button they lead on to, and the buttons end where the rows end.
        function test_the_buttons_line_up_with_the_places_data() { return [{ tag: "960", w: 960, h: 680 }, { tag: "1300", w: 1300, h: 800 }, { tag: "1700", w: 1700, h: 950 }, { tag: "sr", w: 1300, h: 800, sr: true }] }
        function test_the_buttons_line_up_with_the_places(way) {
            var reader = start("ready"), was = Lang.serbian; reader.width = way.w; reader.height = way.h
            try {
                Lang.serbian = !!way.sr
                var room = reader.shelf.roomView.item
                tryVerify(function () { return room.fade === 1 && find(room, "hero").opacity === 1 }, 5000); wait(60)
                function at(name) { var i = find(room, name), p = i.mapToItem(room, 0, 0); return { x: p.x, r: p.x + i.width, y: p.y, b: p.y + i.height, on: i.visible } }
                var list = at("hero.list"), keys = at("hero.keys"), roam = at("hero.roam"), last = at("hero.language").on ? at("hero.language") : at("hero.privacy")
                compare(roam.x, list.x, "the first button begins where the rows begin")
                verify(Math.abs(last.r - list.r) <= 1 || last.r > list.r, "the last ends where they end: " + [last.r, list.r])
                verify(keys.on && keys.b <= roam.y && roam.y - keys.b < 12, "the words are close over the button")
                verify(keys.y - list.b >= roam.y - keys.b, "and further from the rows")
                if (keys.r - keys.x < roam.r - roam.x) verify(Math.abs(keys.x + keys.r - roam.x - roam.r) <= 2, "over its middle")
            } finally { Lang.serbian = was }
        }
        // The two rows left of Bagira are a mirror of the two on her right: keys, words, lines and pictures.
        function test_the_rows_beside_her_are_a_mirror() {
            var reader = start("ready"); reader.width = 1500; reader.height = 900
            var room = reader.shelf.roomView.item
            tryVerify(function () { return room.fade === 1 && find(room, "hero").opacity === 1 }, 5000)
            var left = find(room, "hero.tour.words.left"); tryVerify(function () { return left.visible }, 3000)
            function at(name) { var i = find(room, name), p = i.mapToItem(room, 0, 0); return { x: p.x, r: p.x + i.width, y: p.y, w: i.width } }
            var mid = (at("hero.tour.way").r + at("hero.hoop.way").x) / 2
            ;[["hero.tour.way", "hero.hoop.way"], ["hero.wool.way", "hero.draw.way"]].forEach(function (two) {
                ["", ".key", ".picture"].forEach(function (part) {
                    var l = at(two[0] + part), r = at(two[1] + part)
                    verify(Math.abs((mid - l.r) - (r.x - mid)) < 1, two + part + ": as far from her on both sides: " + [mid - l.r, r.x - mid])
                    verify(Math.abs(l.y - r.y) < 1, two + part + ": as high")
                })
                verify(Math.abs((mid - at(two[0] + ".words").r) - (at(two[1] + ".words").x - mid)) < 1, two + ": the words begin as far from her")
                compare(find(room, two[0]).line, find(room, two[1]).line, "the lines are as long")
            })
            compare(at("hero.tour.way.key").r, at("hero.wool.way.key").r, "the left keys stand one under the other")
        }
        // In the still view nobody walks: a page the menu brought up closes to the doorway, not to a picture you are stuck at.
        function test_a_page_closes_to_the_doorway_data() { return ["shelves", "desk", "chair", "easel"].map(function (p) { return { tag: p } }) }
        function test_a_page_closes_to_the_doorway(way) {
            var room = start("ready").shelf.roomView.item
            tryVerify(function () { return room.fade === 1 && find(room, "hero").opacity === 1 }, 5000)
            room.go(way.tag); tryVerify(function () { return room.panel !== "" }, 9000)
            for (var i = 0; i < 3 && room.panel !== ""; i++) keyClick(Qt.Key_Escape)
            compare(room.panel, ""); compare(room.at, "door"); verify(room.still)
            tryVerify(function () { return find(room, "hero").shown && find(room, "hero").opacity === 1 }, 5000)
        }
        function test_the_three_views_stand_on_the_right() {
            var reader = start("ready"), room = reader.shelf.roomView.item
            tryVerify(function () { return room.fade === 1 && find(room, "hero").opacity === 1 }, 5000)
            tryVerify(function () { var row = find(room, "hero.room.window"); return row && row.y > 0 }, 5000, "the core has said that this computer can have the 3D view")
            var frame = find(room, "hero.room"), nav = find(room, "roomNav"), at = frame.mapToItem(room, 0, 0)
            verify(frame.visible && at.x > room.width / 2 && at.y >= nav.y + nav.height)
            compare(at.x + frame.width, nav.x + nav.width)
            compare(frame.label, "Static view")
            compare(["still", "full", "window"].map(function (k) { return find(room, "hero.room.by." + k).text }).join(), "Picture,QML,Godot, 233 MB")
            for (var key of ["still", "full", "window"]) { var row = find(room, "hero.room." + key); verify(row.width >= row.needs && row.width === frame.width && row.height === find(room, "hero.room.still").height, key) }
            // a head line that says what the three are, a small drawing on each, and the light on the chosen one alone
            compare(find(room, "hero.room.head").text, "View"); verify(find(room, "hero.room.head").visible)
            for (key of ["still", "full", "window"]) { var sign = find(room, "hero.room.sign." + key); verify(sign && sign.width === 22 && sign.height === 22, key + " has its sign") }
            tryVerify(function () { return ["still", "full", "window"].filter(function (k) { return find(room, "hero.room.light." + k).opacity > 0.9 }).join() === "still" }, 2000, "the light is on the static view, and on no other")
            room.panel = "desk"
            tryVerify(function () { return !frame.visible }, 3000, "with a card open it is gone")
        }

        function test_the_window_closes_with_another_choice() {
            var reader = start("ready"), room = reader.shelf.roomView.item, lib = reader.shelf.library, fake = reader.basecamp
            tryVerify(function () { return room.fade === 1 && find(room, "hero").opacity === 1 }, 5000)
            pick(room, "window")
            tryVerify(function () { return room.outsideRoom.on }, 3000)
            pick(room, "full")
            tryVerify(function () { return !fake.windowOpen }, 3000)
            verify(lib.roomFull && !lib.roomWindow)
            tryVerify(function () { return !room.still }, 20000)
            compare(room.roomKind, "full")
        }

        function test_an_install_without_the_window_asks_first() {
            var reader = start("ready"), room = reader.shelf.roomView.item, lib = reader.shelf.library, fake = reader.basecamp
            tryVerify(function () { return room.fade === 1 && find(room, "hero").opacity === 1 }, 5000)
            fake.windowThere = false
            function ask() { pick(room, "window"); tryVerify(function () { return room.getAsk && find(room, "get3d").opacity === 1 }, 3000) }
            function gone(how) { tryVerify(function () { return !room.getAsk && !find(room, "get3d").visible }, 3000, how); compare(fake.windowGets, 0, how + ": nothing is downloaded") }
            ask()
            verify(!room.outsideRoom.on && !room.outsideRoom.starting && !lib.roomWindow)
            compare(find(room, "hero.room").label, "Static view")
            var card = find(room, "get3d.card"), at = card.mapToItem(room, 0, 0)
            verify(at.x >= 0 && at.y >= 0 && at.y + card.height * card.scale <= room.height)
            mouseClick(find(room, "get3d.cancel")); gone("Not now")
            ask(); keyClick(Qt.Key_Escape); gone("Esc")
            ask(); mouseClick(find(room, "get3d.close")); gone("Close")
            compare(room.mode, "menu")
            fake.extraError = { room: "It is not there to download at the moment." }
            ask(); mouseClick(find(room, "get3d.yes"))
            tryCompare(find(room, "get3d.why"), "text", fake.extraError.room, 3000)
            compare(fake.windowGets, 1); verify(room.getAsk && !room.fetching3d)
            fake.extraError = ({})
            mouseClick(find(room, "get3d.yes"))
            tryVerify(function () { return !room.getAsk && room.outsideRoom.on }, 5000, "it opens as soon as it is here")
            compare(fake.windowGets, 2)
        }
        // While it comes: how far it is, on the card and in the row of the views; it goes on behind the card, and stops when told to.
        function test_the_3d_view_says_how_far_it_is() {
            var reader = start("ready"), room = reader.shelf.roomView.item, extra = reader.shelf.library.roomExtra
            tryVerify(function () { return room.fade === 1 && find(room, "hero").opacity === 1 }, 5000)
            tryVerify(function () { return find(room, "hero.room.by.window") }, 5000, "the core has said that this computer can have it")
            var by = find(room, "hero.room.by.window"), far = find(room, "get3d.far"), yes = find(room, "get3d.yes"), stop = find(room, "get3d.cancel")
            room.getAsk = true
            compare([yes.label, stop.label, far.visible], ["Download", "Not now", false])
            extra.busy = true; extra.got = 0.456
            compare([yes.label, stop.label, far.text, by.text], ["Carry on meanwhile", "Stop", "Downloading, 45%", "Downloading, 45%"])
            extra.unpacking = true; compare(far.text, "Unpacking"); extra.unpacking = false
            for (var k of ["yes", "cancel"]) { var b = find(room, "get3d." + k); verify(b.mapToItem(find(room, "get3d.card"), b.width, b.height).x <= find(room, "get3d.card").width) }
            tryVerify(function () { return find(room, "get3d").opacity === 1 }, 3000)
            mouseClick(yes); verify(!room.getAsk && extra.busy, "it goes on")
            pick(room, "window"); verify(room.getAsk, "the row brings the card back"); compare(room.outsideRoom.on, false)
            tryVerify(function () { return find(room, "get3d").opacity === 1 }, 3000)
            mouseClick(stop); verify(!room.getAsk && !extra.busy); compare(by.text, "Godot, 233 MB")
            extra.ended("The download timed out."); verify(room.notice.indexOf("The 3D view did not come") === 0)
            extra.ended(""); verify(room.notice.indexOf("The 3D view is here") === 0)
        }
        function test_where_the_3d_view_cannot_run_it_is_not_offered() {
            var reader = start("ready"), room = reader.shelf.roomView.item, lib = reader.shelf.library, fake = reader.basecamp
            tryVerify(function () { return !!find(room, "hero.room.window") }, 5000)
            fake.windowThere = fake.windowCan = false; lib.lookForWindow()
            tryVerify(function () { return !find(room, "hero.room.window") }, 3000)
            verify(find(room, "hero.room.full") && find(room, "hero.room.still"))
            fake.windowThere = true; lib.lookForWindow()
            tryVerify(function () { return !!find(room, "hero.room.window") }, 3000)
        }

        function test_pressed_again_it_stays_a_picture() {
            var reader = start("working"), room = reader.shelf.roomView.item
            press(room)
            press(room)
            compare(room.wanted, "")
            compare(reader.shelf.library.roomFull, false)
            ready()
            tryVerify(function () { return room.warm }, 5000)
            wait(400)
            verify(room.still)
        }

        function test_whoever_chose_the_full_room_gets_it_behind_the_picture() {
            var room = start("working", true).shelf.roomView.item
            verify(room.still && room.opened, "the picture is there first")
            compare(room.notice, "")
        }

        function test_the_choice_is_there_again_at_the_next_start_data() { return [{ tag: "full", full: true }, { tag: "still", full: false }] }
        function test_the_choice_is_there_again_at_the_next_start(data) {
            var memory = memoryMaker.createObject(bench)
            memory.setValue("roomFull", data.full)
            memory.sync()
            memory.destroy()
            var reader = createTemporaryObject(basecampMaker, bench, { network: network })
            tryVerify(function () { return reader.shelf.roomView.item && reader.shelf.roomView.item.warm }, 25000)
            var room = reader.shelf.roomView.item
            compare(reader.shelf.library.roomFull, data.full)
            if (data.full) tryVerify(function () { return !room.still }, 20000, "the full room comes up by itself")
            else { wait(600); verify(room.still, "it stays a picture"); compare(room.wanted, "") }
            compare(room.mode, "menu")
        }

        // Her wool can only be thrown in the full room: asked for in the picture, the line says that the room is being
        // made ready, the picture stays meanwhile, and then the room opens with you on your way to the wool.
        function test_the_wool_brings_the_full_room() {
            var reader = start("working", false), room = reader.shelf.roomView.item
            tryCompare(room, "fade", 1, 5000)
            verify(room.still)
            var line = find(room, "hero.wool.way"), spot = find(room, "hero.wool")
            verify(line && spot && !line.waits)
            tryVerify(function () { return spot.visible }, 5000)
            mouseClick(spot, spot.width / 2, spot.height / 2)
            verify(line.waits && room.still, "it waits in the picture")
            compare(room.wanted, "wool")
            compare(room.play, 0)
            ready()
            tryVerify(function () { return !room.still && room.mode === "roam" }, 25000)
            verify(!line.waits && !room.touring && !room.tourWanted)
            tryVerify(function () { return room.goTo || room.touchT < room.touchLen || room.play === 3 }, 3000, "on your way to the wool")
        }

        // The hoop needs the room itself, as the wool does: asked for in the picture, the row says that the room
        // is being made ready, and then you are on your way. The lessons do not: the easel's card opens over the picture.
        function test_the_hoop_brings_the_full_room_data() { return [{ tag: "hoop", what: "hoop" }] }
        function test_the_hoop_brings_the_full_room(way) {
            var reader = start("working", false), room = reader.shelf.roomView.item
            tryVerify(function () { return room.fade === 1 && find(room, "hero").opacity === 1 }, 5000)
            verify(room.still)
            var line = find(room, "hero." + way.what + ".way"), spot = find(room, "hero." + way.what)
            verify(line && spot && !line.waits)
            tryVerify(function () { return spot.visible }, 5000)
            mouseClick(spot, spot.width / 2, spot.height / 2)
            verify(line.waits && room.still, "it waits in the picture"); compare(room.wanted, way.what)
            ready()
            tryVerify(function () { return !room.still && room.mode === "roam" }, 25000)
            verify(!line.waits)
            tryVerify(function () { return room.dunk >= 1 || !!room.goTo }, 5000, "on your way to the ball")
        }
        function test_the_lessons_open_over_the_picture() {
            var reader = start("working", false), room = reader.shelf.roomView.item
            tryVerify(function () { return room.fade === 1 && find(room, "hero").opacity === 1 }, 5000)
            verify(room.still)
            var spot = find(room, "hero.draw"), studio = find(room, "studio")
            tryVerify(function () { return spot.visible }, 5000)
            mouseClick(spot, spot.width / 2, spot.height / 2)
            verify(room.still && room.wanted === "", "the picture stays, and nothing is made ready")
            tryCompare(room, "panel", "studio", 3000, "the easel's studio comes up"); tryCompare(studio, "open", "learn", 3000, "with the lessons open")
            verify(room.still, "over the picture")
        }

        // The wool on the still menu: the full room is made ready for it, for this visit, and the game begins by itself.
        function test_the_wool_brings_the_room() {
            var reader = start("working"), room = reader.shelf.roomView.item
            tryVerify(function () { return room.fade === 1 && find(room, "hero").opacity === 1 }, 5000)
            wait(300)
            var words = find(room, "hero.tour.words"), wide = words.width
            mouseClick(find(room, "hero.wool"))
            compare(room.wanted, "wool")
            verify(room.still && find(room, "hero.tour").woolWaits, "it says so where you clicked")
            verify(words.width <= wide && words.width > wide - 6 && find(room, "hero.tour").fits, "nothing moves for it: " + wide + ", " + words.width)
            ready()
            tryVerify(function () { return !room.still && room.mode === "roam" }, 20000)
            verify(room.goTo || room.play, "you are on your way to the wool")
            verify(!/getting ready/.test(room.notice), room.notice)
            compare(reader.shelf.library.roomFull, false)
        }

        function test_walking_is_for_this_visit() {
            var reader = start("ready"), room = reader.shelf.roomView.item
            room.go("roam")
            tryVerify(function () { return !room.still && room.mode === "roam" }, 20000)
            compare(reader.shelf.library.roomFull, false)
        }
    }
}

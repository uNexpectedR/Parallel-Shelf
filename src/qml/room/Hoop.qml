import QtQuick
import "hoop.mjs" as Game
import "comebacks.mjs" as Comebacks
import "logic.mjs" as Logic

// The small hoop on the door, played against Bagira. The ball is hers, and so is the first word: she asks for a game
// (Room.qml), and until she has, the ball lies where it lies. How it flies and what counts is in hoop.mjs; here are
// your hand, whose turn it is, and the way of the ball between you. A game opens with her dunk, off a ball that you throw
// to her from one of three marks: how that goes is in Room.qml (dunkStep), and how she dunks goes by the mark (logic.mjs:
// DUNKS); it is her first ball, and worth a point. Ball, ring and net are drawn by the room
// (room.body.glsl takes ballAt and ballTurn), the card under it is in Room.qml (hoopCard).
Item {
    id: hoop
    objectName: "hoop"
    property var room: null
    property var keeps: null                    // where the aim of her paw is kept from game to game (Darts.qml's best games)
    property bool shown: false                  // you stand before it
    property bool ready: true                   // ... and the view has come to rest
    property bool herReady: true                // Bagira is at your feet
    property real foot: 0                       // how much of the window's foot the card takes
    readonly property bool awake: shown && ready

    // --- the view, from Logic.SPOTS.hoop
    readonly property real fov: 0.44
    readonly property real unit: height / 2 / fov
    readonly property var eye: ({ x: Logic.SPOTS.hoop.x, z: Logic.SPOTS.hoop.z, c: Math.cos(Logic.SPOTS.hoop.pitch), s: Math.sin(Logic.SPOTS.hoop.pitch) })
    function onScreen(p) {                      // a place in the room, in the window
        const e = eye, up = p[1] - Logic.EYE, on = p[2] - e.z, deep = up * e.s + on * e.c
        return Qt.point(width / 2 - unit * (p[0] - e.x) / deep, height / 2 - unit * (up * e.c - on * e.s) / deep)
    }
    function along(x, y, far) { const e = eye, a = (x - width / 2) / unit, b = (height / 2 - y) / unit; return [e.x - a * far, Logic.EYE + (e.s + b * e.c) * far, e.z + (e.c - b * e.s) * far] }     // ... and what lies under a place of the window, so far off
    function pointed(x, y) {                    // where you point: on the ring's own plane, or over it on the board
        const d = along(x, y, 1); let z = Game.RING.z, p = [0, 0]
        for (let i = 0; i < 4; i++) { const k = (z - eye.z) / (d[2] - eye.z); p = [eye.x + (d[0] - eye.x) * k, Logic.EYE + (d[1] - Logic.EYE) * k]; z = Game.aimed(p[0], p[1])[2] }
        return Qt.point(Math.max(-0.9, Math.min(0.9, p[0])), Math.max(1.2, Math.min(2.2, p[1])))
    }

    // --- the game
    property var game: Game.newGame()
    property bool open: false                   // she has asked, and it is not over
    readonly property bool yours: game.who === 0 && game.winner < 0
    property string said: ""
    property real idle: 0
    Banter { id: talk; objectName: "hoop.talk"; room: hoop.room }
    property alias words: talk.words
    property alias chance: talk.chance
    readonly property real herAim: keeps && keeps.best.hoop > 0 ? Math.max(Game.HERS_BEST, Math.min(Game.HERS_LOOSE, keeps.best.hoop)) : Game.HERS_FIRST
    // (how: which of her three dunks opened it, logic.mjs DUNKS: she has a word for each)
    function fresh(how) { game = Game.threw(Game.newGame(), 1); carried = null; loose = null; open = true; said = ""; idle = 0; wait = 0.6; held = -1; ball = null; coming = null; counted = false; place(); talk.begin([how === "chair" ? "hoopChair" : how === "shelf" ? "hoopShelf" : how === "spin" ? "hoopSpin" : "hoopStart", 1]) }

    // --- the ball: in your hand, at her paws, on its way, or coming back
    property var ball: null                     // hoop.mjs keeps it while it flies and bounces
    property bool counted: false                // what it was worth stands on the card
    property var coming: null                   // { from, k }: back to whoever throws next
    property vector4d ballAt: rest
    property vector4d ballTurn: Qt.vector4d(0.18, 0.10, 0.31, 0.93)
    readonly property vector4d rest: Qt.vector4d(Game.HOME[0], Game.HOME[1], Game.HOME[2], 0)
    readonly property bool moving: !!carried || !!loose || shown && (!!coming || (!!ball && speed() > 0.05) || draw > 0 && draw < 1)
    // while she dunks: where the ball is carried, and then the ball itself, coming down through the net
    property var carried: null
    property var loose: null
    property real opens: 0                      // she goes through the ring herself: so wide the net stands open round her
    onCarriedChanged: place()
    function letFall(b) { loose = b; carried = null; show([b.x, b.y, b.z], b.net) }       // (loose first: with neither of the two it would be drawn at its resting place)
    function dunked(slam) { letFall(Game.newBall([Game.RING.x, Game.RING.y + 0.06, Game.RING.z], slam ? Game.SLAM : Game.DROP)); if (room) room.sound("dart") }
    function dropped(at) { opens = 0; letFall(Game.newBall(at, [-0.7, 0.5, -0.5])) }      // (on her feet again she lets go of it, and it rolls away)
    function falls(b, dt) {                     // a step of its way, with what is heard of it
        quietFor += dt; Game.ballStep(b, dt)
        for (const n of b.news.splice(0)) if (room && n[0] !== "net" && n[1] > 0.22 && quietFor > 0.09) { quietFor = 0; room.sound("dart") }
        show([b.x, b.y, b.z], b.net); ballTurn = Qt.vector4d(b.q[0], b.q[1], b.q[2], b.q[3])
    }
    function speed() { return ball ? Math.abs(ball.vx) + Math.abs(ball.vy) + Math.abs(ball.vz) : 0 }
    readonly property var hand: along(width * 0.56, height - foot - 0.052 * unit / 0.62 + 0.03 * unit * draw, 0.62 - 0.05 * draw)
    readonly property var paws: [eye.x + 0.06, 0.24, eye.z + 0.36]          // (where you cannot look while you stand here)
    onHandChanged: place()
    function show(p, net) { ballAt = Qt.vector4d(p[0], p[1], p[2], net) }
    function place() { if (carried) show(carried, 2.4 * opens); else if (loose) return; else if (!shown) ballAt = rest; else if (!ball && !coming) show(yours ? hand : paws, 0) }
    onShownChanged: {
        held = -1; draw = 0; loose = null
        if (!shown) { if (ball && !counted) { for (let i = 0; i < 400 && !Game.settled(ball); i++) Game.ballStep(ball, 1 / 60); count() } keyed = false; talk.hush(); ball = null; coming = null; counted = false; wait = 0.4 }      // (one on its way when you leave gets there)
        place()
    }

    // --- your hand
    property real clock: 0
    property real held: -1                      // for how long you have been holding; -1: not
    property real draw: 0
    property point aim: Qt.point(Game.RING.x, Game.RING.y)
    property bool sighted: false                // you have pointed somewhere
    property bool keyed: false                  // with the keys
    readonly property bool canThrow: awake && open && yours && !ball && !coming
    readonly property real tipsy: room ? 1 + 1.5 * Math.min(1, room.dizzy || 0) : 1
    readonly property point at: { const s = Game.sway(clock); return Qt.point(aim.x + s[0] * tipsy, aim.y + s[1] * tipsy) }
    function press() { if (canThrow && held < 0) held = 0 }
    function letGo() { held = -1 }              // (nothing thrown)
    function release() {
        if (held < 0) return
        const s = Game.strength(held)
        held = -1
        if (canThrow) fly(hand, Game.pushed(Game.throwTo(hand, Game.aimed(at.x, at.y), Game.STEEP), s))
    }
    function fly(from, v) { ball = Game.newBall(from, v); counted = false; said = ""; idle = 0 }

    property real wait: 0
    property real quietFor: 0                   // since the last bounce that was heard
    function count() {
        const you = game.who === 0, v = Game.worth(ball), hit = ball.hit
        counted = true; game = Game.threw(game, v)
        said = you ? v === 2 ? "Clean: two points." : v ? "In: one point." : hit ? "Not in." : "Nothing but air." : v === 2 ? "Bagira: clean, two points." : v ? "Bagira: one point." : "Bagira misses."
        if (you && v) { worth.text = "+" + v; worthShow.restart() }
        if (game.winner >= 0) { said = (game.winner ? "Bagira wins, " : "You win, ") + Math.max(...game.points) + " to " + Math.min(...game.points) + "."; open = false; if (keeps) keeps.keep(Object.assign({}, keeps.best, { hoop: Game.herNext(herAim, game.winner === 0) })) }
        else if (Game.lastBall(game)) said += " Your last ball: you need " + (game.points[1] - game.points[0]) + " to stay in."
        wait = 0.75; talk.comeback(Comebacks.onBall(game, hit), 0.4)
    }
    function step(dt) {
        if (!shown) return
        dt = Math.min(dt, 0.1)
        if (awake) { talk.speaks(dt); clock += dt }
        if (held >= 0) held += dt
        const to = held >= 0 ? 1 : 0
        if (draw !== to) draw = to > draw ? Math.min(1, draw + dt * 6) : Math.max(0, draw - dt * 9)
        if (canThrow && held < 0) { idle += dt; if (idle > 14) talk.comeback(["hoopSlow", 1], 0) }
        if (ball) {
            falls(ball, dt)
            if (!counted) { if (Game.settled(ball)) count(); return }
            if (game.winner >= 0) return                                       // (it rolls until it lies)
            wait -= dt
            if (wait <= 0) { coming = { from: [ball.x, ball.y, ball.z], k: 0 }; ball = null }
        } else if (coming) {
            const k = Math.min(1, coming.k + dt / 0.45), a = coming.from, b = yours ? hand : paws, e = k * k * (3 - 2 * k)
            coming = k < 1 ? { from: a, k: k } : null
            show([a[0] + (b[0] - a[0]) * e, a[1] + (b[1] - a[1]) * e + 0.30 * Math.sin(Math.PI * k), a[2] + (b[2] - a[2]) * e], 0)
            if (k === 1) { wait = 0.5; if (yours && !Game.lastBall(game)) said = "" }
        } else if (awake && open && game.who === 1) {
            if (!herReady) { said = "Bagira is on her way."; return }
            wait -= dt
            if (wait <= 0) fly(paws, Game.herThrow(paws, herAim))
        }
    }
    function key(e) {                           // the arrows aim, the space bar is the hand
        const by = e.modifiers & Qt.ShiftModifier ? 0.003 : 0.010
        const d = e.key === Qt.Key_Left ? [by, 0] : e.key === Qt.Key_Right ? [-by, 0] : e.key === Qt.Key_Up ? [0, by] : e.key === Qt.Key_Down ? [0, -by] : null
        if (d) { keyed = sighted = true; aim = Qt.point(Math.max(-0.9, Math.min(0.9, aim.x + d[0])), Math.max(1.2, Math.min(2.2, aim.y + d[1]))); return true }
        if (e.key === Qt.Key_Space || e.text === " ") { if (!e.isAutoRepeat) { sighted = true; press() } return true }
        return false
    }
    function keyUp(e) { if (e.key !== Qt.Key_Space && e.text !== " ") return false; if (!e.isAutoRepeat) release(); return true }

    Text {                                      // what your ball was worth, said at the ring
        id: worth
        objectName: "hoop.worth"; textFormat: Text.PlainText
        readonly property point at: hoop.onScreen([Game.RING.x, Game.RING.y, Game.RING.z])
        property real rise: 0
        x: Math.round(at.x + 0.14 * hoop.unit / 2); y: Math.round(at.y - height / 2 - rise)
        font.family: hoop.room ? hoop.room.mono : "monospace"; font.pixelSize: 24; font.weight: Font.DemiBold
        color: hoop.room ? hoop.room.signal : "#FFD328"; style: Text.Outline; styleColor: hoop.room ? hoop.room.night : "#0A1210"
        opacity: 0; visible: opacity > 0 && hoop.shown
        ParallelAnimation {
            id: worthShow
            NumberAnimation { target: worth; property: "rise"; from: 0; to: 16; duration: 900; easing.type: Easing.OutCubic }
            SequentialAnimation {
                NumberAnimation { target: worth; property: "opacity"; from: 0; to: 1; duration: 70 }
                PauseAnimation { duration: 480 }
                NumberAnimation { target: worth; property: "opacity"; to: 0; duration: 350 } }
        }
    }
    Item {                                      // the sight, and beside it how hard you throw
        objectName: "hoop.sight"
        readonly property point p: hoop.onScreen(Game.aimed(hoop.at.x, hoop.at.y))
        readonly property color light: hoop.room ? hoop.room.signal : "yellow"
        visible: hoop.canThrow && hoop.sighted
        x: p.x; y: p.y
        Rectangle { anchors.centerIn: parent; width: 26; height: 26; radius: 13; color: "transparent"; border.color: Qt.rgba(0, 0, 0, 0.45); border.width: 4 }
        Rectangle { anchors.centerIn: parent; width: 24; height: 24; radius: 12; color: "transparent"; border.color: parent.light; border.width: 2 }
        Rectangle { anchors.centerIn: parent; width: 4; height: 4; radius: 2; color: parent.light }
        Rectangle {
            id: bar
            objectName: "hoop.bar"
            readonly property real full: hoop.held < 0 ? 0 : Game.strength(hoop.held)
            visible: hoop.held >= 0
            x: 34; y: -60; width: 14; height: 120; color: Qt.rgba(0.04, 0.07, 0.06, 0.82); border.color: Qt.rgba(0.96, 0.96, 0.94, 0.55)
            Rectangle { x: 3; width: 8; height: (bar.height - 6) * bar.full; y: bar.height - 3 - height; color: Math.abs(bar.full - Game.MARK) < 0.045 ? "#8CE0B0" : bar.parent.light }
            Rectangle { x: -5; width: bar.width + 10; height: 3; y: 3 + (bar.height - 6) * (1 - Game.MARK) - 1.5; color: "#F5F5EF" }
        }
    }
    MouseArea {
        objectName: "hoop.hand"
        x: 0; y: 48; width: parent.width; height: Math.max(0, parent.height - 48 - hoop.foot)
        enabled: hoop.shown
        hoverEnabled: true
        cursorShape: hoop.canThrow ? Qt.BlankCursor : Qt.ArrowCursor
        function point(m) { hoop.keyed = false; hoop.sighted = true; hoop.aim = hoop.pointed(m.x + x, m.y + y) }
        onPositionChanged: (m) => point(m)
        onPressed: (m) => { if (hoop.room) hoop.room.forceActiveFocus(); point(m); hoop.press() }
        onReleased: (m) => { point(m); hoop.release() }
        onCanceled: hoop.letGo()
        onExited: if (!hoop.keyed && !pressed) hoop.sighted = false
    }
}

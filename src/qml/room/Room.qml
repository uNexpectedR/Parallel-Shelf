// Shelf Room: the Parallel Shelf room you can walk through, inside Basecamp.
// The room is drawn by one shader (room.frag.qsb, built from shader/room.body.glsl by shader/build.sh): every
// pixel traces a ray into the room, so it is real 3D without Qt Quick 3D, which Basecamp 0.4.2
// does not ship. Walking, collisions and aiming are in logic.mjs.
//
// Menu: the places in the top bar walk you to a spot and open its cards. Walking is first person:
// move the mouse to look (no pointer, no button to hold), W A S D or the arrows to walk, Shift to
// walk slowly, Space to jump, E (or a click) to open what you are looking at, Esc to close or leave.

import QtQuick
import ".."
import ".." as Shelf
import "darts.mjs" as Game
import "../scores.js" as Score
import "claim.mjs" as Claim
import "logic.mjs" as Logic
import "comebacks.mjs" as Comebacks
import "serbian-lines.mjs" as Srpski
import "english-lines.mjs" as English
import "books.mjs" as Read
import "paint.mjs" as Paint
import "lessons.mjs" as Lessons
import "mouse.mjs" as Mouse
import "node.mjs" as Node

Item {
    id: root
    objectName: "shelfRoom"            // lets test tools find the room
    width: 1200
    height: 760
    focus: true
    clip: true

    // --- the Logos look -------------------------------------------------------------------------
    // Built on the Logos Field Guide (logos.co/field-guide/visual), not copied from the website:
    // only its colour tokens, its type roles with their stated fallbacks, a 4 px spacing scale, tight
    // tracking. Its test for anything made for Logos: tools, not toys; manual, not glossy; way-finding,
    // not decoration. So the interface here is an index of places, field-note cards and a status line.
    readonly property color ink: "#152521"         // ground
    readonly property color paper: "#F5F5EF"       // text on ink
    readonly property color signal: "#FFD328"      // the one accent: what you can act on, where you are
    readonly property color fog: "#DBDDD7"         // rules, quiet text
    readonly property color grey: "#848E88"        // metadata
    readonly property color moss: "#616E69"        // subtle fills
    readonly property color slate: "#475651"       // a pressed or hovered ink surface
    readonly property color steel: "#5F797C"       // the secondary colours: cloth, wood, things drawn
    readonly property color tan: "#A18863"
    readonly property color rust: "#6D3D30"
    readonly property color plum: "#48373F"
    readonly property color card: ink                // solid: the desk's screens are bright, and at 0.97 they showed through
    readonly property color rule: Qt.rgba(219 / 255, 221 / 255, 215 / 255, 0.28)
    readonly property color outline: Qt.rgba(245 / 255, 245 / 255, 239 / 255, 0.5)
    readonly property color night: "#0A1210"                                                     // the shade in the room, as the shades behind the words have it
    readonly property color lampHot: Qt.tint(lamp, Qt.rgba(signal.r, signal.g, signal.b, 0.75))  // the same lamp near by: warmer and brighter
    readonly property color lamp: Qt.tint(tan, Qt.rgba(109 / 255, 61 / 255, 48 / 255, 0.4))     // the reading lamps on something dark: tan with rust in it
    function thin(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }                 // one of these, let through: light and shade are made of the same colours
    // Type roles: display = Rhymes Display (fallback Times New Roman), interface = Public Sans,
    // data = Fira Mono / Fira Code (fallback SF Mono, Menlo). A font file named here wins; then an
    // installed copy; then the Field Guide's fallback. Rhymes is licensed, so it is never bundled.
    property url headingFontFile: ""
    property url labelFontFile: ""
    FontLoader { id: headingFont; source: root.headingFontFile }
    FontLoader { id: labelFont; source: root.labelFontFile }
    readonly property var families: Qt.fontFamilies()
    function firstFamily(names, fallback) { for (const n of names) if (families.indexOf(n) >= 0) return n; return fallback }
    readonly property string serif: headingFont.status === FontLoader.Ready ? headingFont.font.family
                                    : firstFamily(["Rhymes Display", "RhymesDisplay", "Times New Roman", "Times", "Liberation Serif", "Nimbus Roman", "Tinos", "TeX Gyre Termes", "FreeSerif"], "serif")
    readonly property string mono: labelFont.status === FontLoader.Ready ? labelFont.font.family
                                   : firstFamily(["Fira Mono", "Fira Code", "SF Mono", "Menlo", "DejaVu Sans Mono", "Liberation Mono"], "monospace")
    readonly property string sans: firstFamily(["Public Sans", "Inter"], "sans-serif")       // Basecamp's theme registers Public Sans
    readonly property int labelWeight: mono.indexOf("Fira") === 0 ? Font.DemiBold : Font.Medium
    // The notes board on the wall by the desk: book requests. A reader writes what they are looking for
    // on a sticky note and every reader with the Shelf sees it hanging there. Inside Parallel Shelf the
    // notes are the app's (its ledger
    // sends them over Logos Messaging and keeps them); on its own the room keeps them until you leave.
    readonly property var ledger: live && lib && lib.ledger ? lib.ledger : null
    // The leaderboard beside the dartboard: who finished 501 with the fewest darts. It is the app's too (lib.scores keeps it
    // and shares it); on its own the room keeps it until you leave.
    readonly property var scoreboard: live && lib && lib.scores ? lib.scores : null
    property var localScores: []
    readonly property var scores: scoreboard ? scoreboard.list : localScores
    property string scoreNote: ""       // why a line was not put up
    readonly property bool scoreToPut: {          // the game just finished would be your line on it
        const g = darts.game, mine = Score.mine(scores)
        return g.from === 501 && g.winner === 0 && g.count[0] <= Score.DARTS_MAX && (!mine || g.count[0] < mine.n)
    }
    onScoreToPutChanged: { scoreNote = ""; if (scoreToPut && atDarts) darts.boardOpen = true }
    function putScore(name) {
        const thrown = Game.thrown(darts.game)
        if (scoreboard) { scoreNote = scoreboard.put(name, thrown); return }
        const as = Score.cleanName(name), old = Score.mine(localScores), had = Score.named(localScores, as), n = Score.count(thrown)
        if (!as || !n) { scoreNote = n ? "Write a name first." : "Only a finished game of 501 goes on the leaderboard."; return }
        if (had && !had.mine && had.n <= n) { scoreNote = had.name + " is on the leaderboard already, with " + had.n + " darts. Take another name."; return }
        const next = Score.withLine(old ? Score.withoutLine(localScores, old.id) : localScores, [], { id: "you" + Date.now(), name: as, darts: thrown, n: n, said: Score.said(as, thrown), at: Date.now(), mine: true, secret: "", sentAt: 0 }, Date.now())
        scoreNote = ""; if (next) localScores = next
    }
    function dropScore(id) { if (scoreboard) scoreboard.takeDown(id); else localScores = Score.withoutLine(localScores, id) }
    // A game won from Bagira can be claimed as an NFT in Logos Pioneers (claim.mjs). Nothing goes out before you ask for it.
    readonly property var claimHost: live && lib && lib.host && typeof lib.host.request === "function" ? lib.host : null
    readonly property bool toClaim: claimHost !== null && Claim.won(darts.game)
    property string claimText: ""       // the game as it is claimed: the same one however often you ask
    property bool claiming: false       // Pioneers has it, and has not answered yet
    property string claimState: ""      // "working": under way there; "landed": it is yours
    property string claimNote: ""       // what Pioneers said
    onToClaimChanged: { claimText = toClaim ? Claim.record(darts.game, Date.now()) : ""; claiming = false; claimState = ""; claimNote = "" }
    function claimWin() {
        if (!toClaim || claiming || claimState === "landed") return
        const text = claimText
        const done = (res) => { if (text !== root.claimText) return; const a = Claim.answer(res); root.claiming = false; root.claimState = a.state; root.claimNote = a.words }
        claiming = true; claimNote = ""
        try { claimHost.request(Claim.INTENT, Claim.params(text), done) } catch (e) { done({ ok: false, error: "failed" }) }
    }
    property var localRequests: {
        const t = Date.now(), h = 3600000
        return [{ id: "a", text: "The Machine Stops, E. M. Forster", at: t - 2 * h, mine: false, sent: true },
                { id: "b", text: "Areopagitica, John Milton", at: t - 50 * h, mine: false, sent: true },
                { id: "c", text: "The Law, Frédéric Bastiat", at: t - 9 * 24 * h, mine: false, sent: true }]
    }
    readonly property var requests: ledger ? ledger.list : localRequests
    readonly property int requestMax: ledger ? ledger.textMax : 120
    property int requestPage: 0
    property string requestNote: ""     // why a note was not put up
    // a note's paper and how it hangs, from its id: the same note looks the same to every reader
    function noteSeed(id) { let h = 7; const t = String(id || ""); for (let i = 0; i < t.length; i++) h = (h * 31 + t.charCodeAt(i)) % 9973; return h }
    property alias askField: ask        // the line you write on (for the test tools)
    function wordsOf(t) { return String(t || "").toLowerCase().replace(/[^a-z0-9\u00c0-\uffff]+/g, " ").trim() }
    function askFor(raw) {
        if (ledger) requestNote = ledger.ask(raw)
        else {
            const t = String(raw || "").replace(/\s+/g, " ").trim().slice(0, requestMax), k = wordsOf(t)
            if (!k) requestNote = "Write a title or an author first."
            else if (localRequests.some((e) => wordsOf(e.text) === k)) requestNote = "That is already on the board."
            else { requestNote = ""; localRequests = [{ id: "you" + Date.now(), text: t, at: Date.now(), mine: true, sent: true }].concat(localRequests) }
        }
        if (!requestNote) { ask.text = ""; requestPage = 0 }
    }
    function crossOut(id) { if (ledger) ledger.crossOut(id); else localRequests = localRequests.filter((e) => e.id !== id) }
    // the book on either shelf that answers a line: its title is in the line, or the line is in its title (whole words)
    readonly property var titles: !pinboard.shown ? [] : others.concat(mine).filter((w) => !!w).map((w) => ({ work: w, title: " " + wordsOf(w.title) + " ", author: " " + wordsOf(w.author) + " " }))
    function heldFor(text) {
        const k = " " + wordsOf(text) + " "
        if (k.length < 5) return null
        const b = titles.find((b) => (b.title.length >= 5 && (k.indexOf(b.title) >= 0 || b.title.indexOf(k) >= 0)) || (b.author.length >= 7 && k.indexOf(b.author) >= 0))
        return b ? b.work : null
    }
    function ago(at) {
        const m = Math.max(0, Math.floor((Date.now() - at) / 60000))
        if (m < 2) return "just now"
        if (m < 60) return m + " min ago"
        if (m < 1440) return Math.floor(m / 60) + " h ago"
        const d = Math.floor(m / 1440)
        return d === 1 ? "yesterday" : d + " days ago"
    }
    // deliveries: a book you asked for is fetched piece by piece from the readers who hold it, then lies in the hatch
    // by the door until you take it (on its own, without the app, the room shows sample data)
    ListModel {
        id: deliveryModel
        ListElement { title: "Utopia"; got: 1.0; readers: 3; collected: false; cid: ""; how: ""; opens: true }
        ListElement { title: "Meditations"; got: 0.42; readers: 2; collected: false; cid: ""; how: ""; opens: true }
    }
    property int waiting: 0                  // books lying in the hatch
    property real hatchPing: 99              // seconds since a book came down it: the lamp on the hatch flares, then settles
    NumberAnimation on hatchPing { id: pingRun; running: false; from: 0; to: 6; duration: 6000 }
    function sound(name) {                                    // (the Shelf's core plays it; on its own the room is silent)
        if (catMuted) return
        if (quiet && /^(meow|trill|chirrup|purr)$/.test(name) || quiet && /^squeak/.test(name)) return
        if (lib && typeof lib.playSound === "function") lib.playSound(name)
    }
    // A book open to read, or something playing: Bagira keeps quiet. No lines, no reminders, none of her
    // own sounds; her tour waits where it is, and she picks up again when you have put it down.
    // (The room's clock stands still behind an open book, so it is only the voice that has to be stopped;
    // the line she was cut off in, she says again.)
    // The same behind another tab of Basecamp: there the whole room waits, and only the party's music plays on.
    readonly property bool atBook: live && !!(shelf.reading || shelf.listening)
    readonly property bool quiet: atBook || !inFront
    onQuietChanged: if (quiet && catLine >= 0) { catAloud(""); catSaid = ""; catLineT = -0.2 }
    // Muted, the Shelf makes no sound at all, here and in the 3D view: not Bagira, not the mice, no steps, no darts, no music,
    // no hatch. She says what she has to say in writing. The Shelf keeps the choice (under the name it had when it was hers alone).
    readonly property bool catMuted: lib && lib.catMuted !== undefined ? lib.catMuted : mutedHere
    property bool mutedHere: false           // (the room on its own has nowhere to keep it)
    // How fast the view turns: minus and plus, nine steps, the fifth as the room was built. The Shelf keeps this too.
    readonly property int lookStep: Logic.lookStep(lib && lib.lookStep !== undefined ? lib.lookStep : lookStepHere)
    property int lookStepHere: 0
    readonly property real lookPace: Logic.lookPace(lookStep)
    function lookFaster(by) {
        const n = Logic.lookStep(lookStep + by)
        if (n === lookStep) { say(by > 0 ? "Looking around is as fast as it goes." : "Looking around is as slow as it goes."); return }
        if (lib && lib.lookStep !== undefined) lib.lookStep = n; else lookStepHere = n
        say("Looking around: speed " + (n + Logic.LOOK_STEPS + 1) + " of " + (2 * Logic.LOOK_STEPS + 1) + ". Minus is slower, plus is faster.")
    }
    function toggleMute() { muteAll(!catMuted) }
    function muteAll(on) {
        if (on === catMuted) return
        if (on) catAloud("")
        if (lib && lib.catMuted !== undefined) lib.catMuted = on; else mutedHere = on
        say(on ? "All sound is off. What Bagira says still comes up in writing. Press M to turn it on again." : "Sound is on again.")
    }
    function ping() { pingRun.restart(); sound("hatch") }
    property string notice: ""               // a line that shows for a few seconds
    property string noticeShown: ""          // (its words stay while it fades out, so the box does not shrink to a dot)
    onNoticeChanged: if (notice !== "") noticeShown = notice
    readonly property bool needsRetry: live && !!lib && (lib.storageState === "down" || lib.deliveryState === "down" || !!lib.reconnectNeeded)
    function retry() {
        if (!live || typeof shelf.retryShelf !== "function") return
        shelf.retryShelf(); say("Reconnecting to Logos Storage and Logos Messaging…", true); retryLook.restart()
    }
    readonly property string networkSays: !lib || !lib.deliveryNetwork ? "not known yet" : lib.deliveryNetwork + (lib.onOtherNetwork ? "  ·  not the Shelf's own" : "")
    Timer { id: retryLook; interval: 9000; onTriggered: root.say(root.needsRetry ? "Still not connected. The Shelf log at the System computer says why."
        : root.lib && root.lib.storageState === "running" && root.lib.deliveryState === "running" && String(root.lib.deliveryConnection) === "Connected" ? "Connected."
        : "Still starting. The Shelf log at the System computer shows how far it is.", true) }
    function say(text, stay) { notice = text; noticeOff.interval = stay ? 9000 : 5000; noticeOff.restart() }
    // privacy: one switch, in two places (on the wall by the door, and on the doorway's menu)
    property bool privacy: false
    property real flip: 9               // seconds since the switch was thrown: the room answers it with a ring of light
    function togglePrivacy() {
        privacy = !privacy; flip = 0; sound(privacy ? "notes-up" : "notes-down")
        say(!live ? "Privacy " + (privacy ? "on" : "off")
            : privacy && mixnetOff ? "Privacy on, but the mixnet is off in Logos Storage on this machine. Until it is on, a book can only be fetched directly, and no cover is fetched."
            : privacy ? "Privacy on. Covers come through the mixnet in small packs, never directly. For each book, the room asks how to fetch it. Book lists still come the direct way." : "Privacy off. Covers are fetched directly: whoever sends one sees your network address. For each book, the room still asks how to fetch it.")
    }
    // the party: a second switch, on the door's other side. On: the lamps go down, the mirror ball turns and throws its spots about
    property bool party: false
    // Its music (the app's core plays it, softly, and lower still while Bagira talks): on with the party, off with it, and off
    // while you read or listen, or are not here to hear it.
    readonly property bool music: party && visible && !atBook && !catMuted
    onMusicChanged: if (lib && typeof lib.music === "function") lib.music(music)
    Component.onDestruction: if (music && lib && typeof lib.music === "function") lib.music(false)
    property real partyLevel: 0         // 0..1: how far it has come up (the lamps fade, the ball gathers speed)
    property real spin: 0               // how far round the ball has turned
    property int stepBeat: 0             // the last footfall heard
    property bool inAir: false
    property bool filming: false        // for pictures of the room: the title and the status line are left off
    function toggleParty() {
        party = !party; say("Party " + (party ? "on" : "off"))
        offStage = 0
        if (party && !offTold && inFor < 90 && mode === "roam" && !still && !panel && !touring && !tourWanted && !play && !meal && !catWant && !dunk) { offTold = true; offStage = 1; offT = 0; offTry = 0 }
    }
    // You have just come in, and the first thing you do is put the party on: she jumps at the switch, as on her tour, puts it out
    // and has a word to say about it. Once each time you come in. Put it on again and it stays on, and she hunts the lights.
    property real inFor: 0              // for how many seconds you have been walking about in here
    property bool offTold: false
    property int offStage: 0            // 1: she is on her way to the switch; 2: it is off, and her word comes when she has landed
    property real offT: 0
    property real offTry: 0
    readonly property var offSays: ["Party lights, in a reading room. Not while I am awake.", "You come in, and that is the switch you find. No.", "Off. Somebody in here is trying to sleep. Me.", "There is a paw print on that switch. Guess whose it is."]
    function offStep(dt) {
        offT += dt
        if (mode !== "roam" || touring || tourWanted || play || meal || catWant || petGo || dunk || quiet || offT > 40) { offStage = 0; kitty.fast = false; return }
        if (offStage === 2) { if (kitty.mode === "rest") { offStage = 0; kitty.fast = false; catTalks_ -= 1; catTalks([catPick(offSays)], true) } return }
        if (kitty.mode !== "rest") {
            if (kitty.y > 0.86 && Math.hypot(kitty.x - 0.80, kitty.z - 2.04) < 0.17) { offStage = 2; offT = 0; party = false; say("Party off") }
            return
        }
        // (you may still be standing at the switch: she looks for a way again and again until you have moved, but not in every picture)
        if (catLine >= 0 || (offTry -= dt) > 0) return
        offTry = 0.4
        if (Logic.catSend(kitty, "party0", me)) kitty.fast = true
        else if (kitty.barred && offT > 5 && kitty.wayRest <= 0) { kitty.wayRest = 60; asksWay("barred") }
    }
    // The rakija on the small table. E takes the nearer glass: your hand brings it up, you tip it back (the
    // view goes back with your head) and it goes down again empty. Then the room asks "One more?": yes pours
    // and you drink again, no pours it for next time. The third one goes to your head for three seconds.
    property int sips: 0                // glasses drunk since your head last cleared
    property real glassFill: 1          // the glass you drink from: 0 just emptied, 1 poured again
    property real sipT: 9               // seconds since you emptied it
    property real dizzyT: 9             // seconds since the third glass
    readonly property real dizzy: dizzyT >= 3 ? 0 : Math.min(1, dizzyT / 0.35) * Math.min(1, (3 - dizzyT) / 1.1)
    readonly property real drinkLen: 1.9      // seconds a glass takes, from the table and back to it
    property real drinkT: 9                   // seconds since you took the glass up
    readonly property real sipNow: drinkT < drinkLen ? drinkT / drinkLen : 0                      // 0..1 through the lift (0: no glass in your hand)
    readonly property real sipTilt: { const p = sipNow; if (p <= 0) return 0                       // your head goes back as you tip it
                                      const a = Math.max(0, Math.min(1, (p - 0.28) / 0.22)), b = Math.max(0, Math.min(1, (p - 0.64) / 0.24))
                                      return 0.30 * a * a * (3 - 2 * a) * (1 - b * b * (3 - 2 * b)) }
    property bool pouring: false              // the bottle is filling the glass again
    property bool again: false                // ... because you said yes, so you drink it when it is full
    property bool askSoon: false              // the question is due, once your head is clear and the cat has finished
    property bool oneMore: false              // "One more?" is up
    property real oneMoreT: 0
    // On your feet you do it with your hands: the bottle's neck while the glass fills, then the glass; and when
    // it is empty the same hand puts it back. glassHeld: it is in your hand, and not on the table.
    property bool glassHeld: false
    readonly property var glassAt: [1.690, 0.760, 0.150]
    readonly property var bottleAt: [1.775, 0.955, 0.180]
    function takeGlass() {
        if (dizzyT < 3 || drinkT < drinkLen || pouring || glassHeld) return
        if (glassFill < 1) {
            oneMore = false; noes = 0; notice = ""
            touchIt(bottleAt, () => { again = false; pouring = true }, 0.75, () => { if (glassFill >= 0.98) takeGlass() })
            return
        }
        touchIt(glassAt, () => { glassHeld = true }, 0, drink)
    }
    function putGlass() {
        if (!glassHeld) return
        if (mode === "roam" && !panel && !seat && !glide && Math.hypot(me.x - glassAt[0], me.z - glassAt[2]) < 1.1) touchIt(glassAt, () => { glassHeld = false })
        else glassHeld = false
    }
    function drink() {
        if (dizzyT < 3 || drinkT < drinkLen || pouring) return
        if (glassFill < 1) { pouring = true; again = true; noes = 0; oneMore = false; return }      // the glass is empty: you pour first
        oneMore = false; askSoon = false
        sips += 1; sipT = 0; rakijas += 1; drinkT = 0
        if (rakijas < 5) say("Živeli")
    }
    function drunk() {                        // it is empty, and goes back on the table
        glassFill = 0
        putGlass()
        if (sips >= 3) { dizzyT = 0; say("That was the third") }
        const busy = catWant || touring                               // she has other business with you just now
        if (!busy && rakijas >= 5 && !flowSaid) { flowSaid = true; catTalks(catFlow()) }
        else if (!busy && rakijas > 5 && catLine < 0) catTalks([catPick(catAsides.filter((l) => rakijas === 6 || !/^Six\b/.test(l)))])
        askSoon = true
    }
    property bool flowSaid: false           // her long speech after the fifth glass has been given
    property int noes: 0                     // how often in a row you have said no to another glass
    function answerOneMore(yes) {
        if (!oneMore) return
        oneMore = false; if (yes) { if (mode === "roam" && !panel && !seat) use("rakija"); else { pouring = true; again = true } }      // (no: it stays as it is, empty)
        noes = yes ? 0 : noes + 1
        if (!yes) say("Enough for now")
    }
    function drinking(dt) {
        if (drinkT < drinkLen) {
            drinkT += dt
            const p = Math.min(1, drinkT / drinkLen)
            glassFill = Math.max(0, Math.min(1, 1 - (p - 0.36) / 0.26))                           // it goes down as you tip it
            if (drinkT >= drinkLen) drunk()
        }
        if (askSoon && catLine < 0 && dizzyT >= 3 && !glassHeld && touchT >= touchLen && mode === "roam" && !panel) { askSoon = false; if (noes < 2) { oneMore = true; oneMoreT = 0 } }       // after every glass, until you have said no twice
        if (oneMore) { oneMoreT += dt; if (oneMoreT > 14 || mode !== "roam" || (aimed && aimed[0] !== "rakija" && oneMoreT > 1.5 && Math.hypot(me.x - glassAt[0], me.z - glassAt[2]) > 1.6)) answerOneMore(false) }
        if (pouring) { glassFill = Math.min(1, glassFill + dt / 0.7); if (glassFill >= 1) { pouring = false; if (again) { again = false; drink() } } }
    }
    property real leap: 0               // 0..1: your arms thrown up for a jump
    Timer { id: noticeOff; interval: 5000; onTriggered: root.notice = "" }
    function countWaiting() { let n = 0; for (let i = 0; i < deliveryModel.count; i++) { const d = deliveryModel.get(i); if (d.got >= 1 && !d.collected) n++ } waiting = n }
    Component.onCompleted: { Logic.setDeskChair(chairOut); countWaiting() }      // (the chair's place is kept in the room's logic, and outlives a room: a new one puts it where its own chair stands)
    Timer {
        interval: 400; repeat: true; running: !root.live
        onTriggered: {
            for (let i = 0; i < deliveryModel.count; i++) {
                const d = deliveryModel.get(i)
                if (d.got >= 1) continue
                const next = Math.min(1, d.got + 0.012 * d.readers * (0.6 + Math.random() * 0.8))
                deliveryModel.setProperty(i, "got", next)
                if (next >= 1) { root.arrive("", d.title) }
            }
        }
    }
    // the three places, read as past, present and future
    readonly property var places: [
        { key: "shelves", no: "02", tense: "Past",    name: "The Shelves",        line: "What was written." },
        { key: "desk",    no: "03", tense: "Present", name: "The Desk",           line: "What your node does." },
        { key: "chair",   no: "04", tense: "Future",  name: "The Corner", line: "What you mean to read." },
        { key: "easel",   no: "05", tense: "Making",  name: "The Art", line: "What you all paint." }
    ]
    // The contributors' board: the people whose commits the Shelf is made of, written into the package by
    // scripts/contributors.mjs. In a package without them its lines stay empty.
    readonly property var thanked: { const c = Qt.createComponent("Contributors.qml"); return c.status === Component.Ready ? c.createObject(root) : null }
    property var contributors: thanked ? thanked.names : []
    // --- the real shelf -----------------------------------------------------------------------------
    // Inside Parallel Shelf the room is another way in to the same library: `shelf` is that app (its
    // Main.qml), and the cards show its books and open its own reader, forms and dashboard. On its
    // own (shelf: null) the room shows sample lines, so it can be looked at without the app.
    // What the app does not have yet (audiobooks, your own art) says UNDER CONSTRUCTION.
    property var shelf: null
    readonly property bool live: !!shelf
    readonly property var lib: live ? shelf.library : null
    readonly property var mine: live && shelf.shownMine ? shelf.shownMine : []           // what is on this machine: added here, fetched, or taken from the Parallel Shelf
    // What only others hold. A book you sent for counts among them until you take it out of the hatch.
    readonly property var others: {
        const base = live && shelf.shownOthers ? shelf.shownOthers : []
        const waitingHere = arriving.split(" ").filter((cid) => ordered[cid] && !base.some((w) => w && w.cid === cid)).map((cid) => ordered[cid])
        return waitingHere.length ? waitingHere.concat(base) : base
    }
    // The Parallel Shelf: every book anybody put there, you among them. One you took stays where it stood: it can then
    // be opened, and not taken again. (In the Shelf's own order: PDFs before EPUBs, then by when each was added.)
    readonly property var parallel: {
        if (!mine.length) return others
        const here = new Set(mine.map((w) => w && w.cid)), list = others.filter((w) => w && !here.has(w.cid)).concat(mine)
        const rows = list.map((w) => ({ w: w, epub: /\.epub$/i.test(w.filename || "") ? 1 : 0, at: Number(w.addedAt) || Infinity }))
        return rows.sort((a, b) => a.epub - b.epub || (a.at !== b.at ? a.at - b.at : a.w.cid < b.w.cid ? -1 : 1)).map((r) => r.w)
    }
    // The Reading Shelf: the small bookcase by the chair. Only the books you put on it yourself stand there
    // (Add to Reading Shelf, on any book): nothing lands on it for being kept, fetched or opened. The Shelf
    // keeps the list, on this machine. (The room on its own keeps one of its sample books, till it is closed.)
    property int shelfRev: 0
    property var localShelf: []
    function onShelf(work) {
        const rev = shelfRev
        if (!work) return false
        if (!live) return localShelf.indexOf(work.title) >= 0
        return !!work.cid && typeof lib.onReadingShelf === "function" && lib.onReadingShelf(work.cid)
    }
    function shelve(work, on) {
        if (!work) return
        const title = work.title || "Untitled"
        if (!live) { const next = localShelf.filter((t) => t !== work.title); if (on) next.unshift(work.title); localShelf = next }
        else if (work.cid && typeof lib.setOnReadingShelf === "function") lib.setOnReadingShelf(work.cid, on)
        else return
        shelfRev++
        say(on ? "“" + title + "” is on your Reading Shelf, by the chair." : "“" + title + "” is off your Reading Shelf. The book stays where it is.")
    }
    readonly property var readingList: {
        const rev = shelfRev
        return live && lib && typeof lib.onReadingShelf === "function" ? listed(lib.readingShelf, (cid) => lib.onReadingShelf(cid)) : []
    }
    // The books of a list the Shelf keeps (newest first), each once and in the list's order. While the list is still
    // empty, or not read yet, `on` is asked instead.
    function listed(list, on) {
        const place = new Map(), found = new Map()
        if (Array.isArray(list)) list.forEach((cid, k) => place.set(String(cid), k))
        for (const w of mine.concat(others)) if (w && w.cid && !found.has(w.cid) && (place.size ? place.has(String(w.cid)) : on(w.cid))) found.set(w.cid, w)
        const at = (w) => place.has(String(w.cid)) ? place.get(String(w.cid)) : 1e9
        return Array.from(found.values()).sort((a, b) => at(a) - at(b))
    }
    // The books you like: a list beside the other, kept the same way, and told to nobody. They stand on the lower
    // board of the small bookcase.
    property var localLiked: []
    function likesBook(work) {
        const rev = shelfRev
        if (!work) return false
        if (!live) return localLiked.indexOf(work.title) >= 0
        return !!work.cid && typeof lib.likesBook === "function" && lib.likesBook(work.cid)
    }
    function likeBook(work, on) {
        if (!work) return
        const title = work.title || "Untitled"
        if (!live) { const next = localLiked.filter((t) => t !== work.title); if (on) next.unshift(work.title); localLiked = next }
        else if (work.cid && typeof lib.setLikesBook === "function") lib.setLikesBook(work.cid, on)
        else return
        shelfRev++
        say(on ? "You like “" + title + "”. It stands with your liked books, in the small bookcase by the chair." : "“" + title + "” is off your liked books. The book stays where it is.")
    }
    readonly property var likedList: {
        const rev = shelfRev
        return live && lib && typeof lib.likesBook === "function" ? listed(lib.likedBooks, (cid) => lib.likesBook(cid)) : []
    }
    readonly property var audiobooks: {
        const seen = new Set()
        return live ? mine.concat(others).filter((w) => w && w.kind === "audiobook" && !seen.has(w.cid) && seen.add(w.cid)) : []
    }
    // Three places for books. The right-hand bookcases are the Parallel Shelf (parallel): all there is. The left one
    // is Your Shelf (added): what this machine passes on, whether you added it, fetched it or took it from the Parallel
    // Shelf. The small one by the chair is the Reading Shelf. So one book can stand on all three. What came through the
    // mixnet is not passed on, and so does not stand on Your Shelf (quietly): you open it from the Parallel Shelf.
    property var stock: null            // (for the tool that takes the still pictures: how many stand on the three shelves, without names)
    function isQuiet(w) { return !!w && !!w.kept && !!lib && typeof lib.isPrivate === "function" && lib.isPrivate(w.cid) }
    readonly property var taken: { const coming = new Set(arriving.split(" ")); return mine.filter((w) => w && w.kept && !coming.has(w.cid)) }
    readonly property var added: { const quiet = new Set(quietly); return mine.filter((w) => w && !w.kept).concat(taken.filter((w) => !quiet.has(w))) }
    readonly property var quietly: taken.filter((w) => isQuiet(w))
    readonly property var standing: { const s = root.stock; return s ? s : live ? [parallel.length, added.length, readingList.length, likedList.length] : [othersScreen.sample.length, mineScreen.sample.length, localShelf.length, localLiked.length] }      // how many there are to see in the bookcases
    function standsAt(cid) { return isQuiet({ cid: cid, kept: true }) ? "is on this machine. Open it from the Parallel Shelf." : "stands on Your Shelf." }
    property var keepingNow: ({})       // cid: title, while a book you chose to keep is on its way
    readonly property var coverShown: ({ others: othersScreen.cover, mine: mineScreen.cover, table: tableScreen.cover })       // (for the test tools)
    // how many there are, beside the name of what you look at
    function howMany(name) {
        const n = !live ? -1 : name === "shelves" ? parallel.length : name === "mine" ? added.length : name === "yours" ? readingList.length : -1
        return n < 0 ? "" : n === 0 ? "  ·  no books yet" : "  ·  " + n + (n === 1 ? " book" : " books")
    }
    function isKept(work) { return live && !!work && typeof shelf.isKept === "function" && shelf.isKept(work) }
    function keep(work, another) {           // another: a second copy of a book that failed; else the copies that failed before count again
        if (!live || !work || !work.cid) return
        if (!another && shelf.failedCopies) shelf.failedCopies = ({})
        const title = work.title || "Untitled"
        if (isKept(work) || (typeof shelf.isOwn === "function" && shelf.isOwn(work))) { say("“" + title + "” is already with you."); return }
        if (keepingNow[work.cid]) { say("“" + title + "” is already on its way."); return }
        if (typeof lib.choosesDownload === "function" && typeof lib.downloadPrivately === "function")
            lib.choosesDownload(work, (mustFetch) => { if (mustFetch) askHow(work, "keep"); else keepGo(work) })
        else keepGo(work)
    }
    // (A book that came privately stays private: nothing here takes its mark off, so it is not asked for in the
    // open, nor offered on. Only "Fetch it directly" does that, see order.)
    function keepGo(work) {          // a book whose file is already on this machine: kept at once, nothing to deliver
        const title = work.title || "Untitled"
        const next = Object.assign({}, keepingNow); next[work.cid] = title; keepingNow = next
        const whole = (typeof lib.filledWork === "function" && lib.filledWork(work)) || work
        lib.fetch(whole)
        say("Keeping “" + title + "”. It will stand on Your Shelf.")
    }
    // What the cable boxes are: the one between the shelves, and the one from the computer to the hatch.
    function linkSays(name) {
        return name === "weblink" ? "Under construction. The computer fetches books straight from the sites that offer them, so those sites see your network address. There is no private way for that yet: the Logos network is still a testnet."
             : mixnetOff ? "Private downloads from other readers, through the Logos mixnet. It is off in Logos Storage on this machine, so for now a book comes directly."
             : "This one works. A book from another reader can come through several relays of the Logos mixnet, so it is hard for anyone, even that reader, to tell that you asked. Choose a book on the Parallel Shelf and fetch it privately."
    }
    // Storage without its mixnet: nothing can be fetched privately, and that is said before you ask for it.
    readonly property string mixnetOff: live && lib && lib.mixnetOff === true ? String(lib.mixnetOffText || "The mixnet is switched off in Logos Storage on this machine.") : ""
    readonly property string privacyState: !privacy ? "off" : mixnetOff ? "on  ·  no mixnet" : "on"       // (the switch never reads plain "on" while nothing can come privately)
    readonly property string switchSays: !privacy ? "off  ·  direct first" : mixnetOff ? "on  ·  no mixnet" : "on  ·  mixnet first"
    // A book that is not on this machine has to be fetched, and there are two ways to fetch it. The room asks
    // which, each time, and says what each one costs. The switch by the door marks one of the two; the answer
    // is for this book alone and does not move it (the switch stands for the covers of all the others too).
    property var fetchAsk: null         // { work, what: "read" or "keep" } while the question stands
    property bool getAsk: false         // the 3D view is not in this install: shall it be downloaded?
    readonly property bool questioned: !!fetchAsk || getAsk
    function askHow(work, what) { held = ({}); fetchAsk = { work: work, what: what } }
    function fetchThe(privately) {
        const a = fetchAsk; fetchAsk = null
        if (!a || !a.work) return
        order(a.work, privately, a.what)
    }
    // A book that was sent for has come, or could not. It comes down the hatch: the lamp there flares, and
    // you are told. (A book that was only kept, its file being here already, goes straight to Your Shelf.)
    function landed(cid, why) {
        const keptTitle = keepingNow[cid]
        if (keptTitle) keepingNow = Logic.without(keepingNow, cid)
        for (let i = 0; i < deliveryModel.count; i++) {
            const d = deliveryModel.get(i)
            if (d.cid !== cid || d.got >= 1 || d.collected) continue
            const title = d.title, opens = d.opens, stopped = /stopped/i.test(why)
            if (why) {
                deliveryModel.remove(i); setComing(cid, -1)
                if (undecided(cid)) lib.setWaiting(cid, false)
                say(stopped ? "“" + title + "” was stopped before it was whole." : "“" + title + "” could not be fetched: " + why, true)
                if (!stopped) offerOther(ordered[cid], opens ? "read" : "keep")
                return
            }
            deliveryModel.setProperty(i, "got", 1); setComing(cid, 1); arrive(cid, title)
            return
        }
        if (keptTitle) say(why ? "Could not keep “" + keptTitle + "”: " + why : "“" + keptTitle + "” " + standsAt(cid))
    }
    // The chime, the lamp, and a card that says which book it is and offers to take you there (arrivalCard). The card waits
    // while you read or listen, and while Bagira shows you round: on her tour one line tells you meanwhile. Nothing is
    // offered to you at the open hatch itself: there you see it lie.
    // A book that could not be fetched while another entry of it stands on the shelf is told the same way: that copy is
    // offered instead (offerOther).
    property var arrivals: []                // what the card has to tell: { key, title, work }, the latest last; with { offer: "here" or "there", what } it is another copy
    readonly property bool arrivalUp: arrivals.length > 0 && !play && !dunk && !covered && !questioned && !touring && tourWanted <= 0 && !oneMore && !filming && mode !== "intro"
    // Where the room says what comes by itself, a notice or a book that has arrived. With nothing open: on the cards at
    // the top of the view (noticeCard, arrivalCard). With a card open, and on Bagira's tour: in one line at the foot of
    // the window (footLine), so that nothing lies over a heading or a button. The studio says it on the board under its
    // bench, and the question before a download on its own last line.
    readonly property string saidAt: fetchAsk ? "question" : panel === "studio" ? "studio" : panel !== "" || touring || tourWanted > 0 ? "line" : "card"
    function arrive(cid, title) {
        countWaiting(); ping()
        if (panel === "delivery") return
        arrivals = arrivals.concat([{ key: cid || title, title: title, work: ordered[cid] || { title: title } }])
        if (touring || tourWanted > 0) say("“" + title + "” has arrived. It waits for you in the hatch under the desk.", true)
    }
    // The Shelf looks for the other copy and remembers which ones have failed, so a second failure brings the next one.
    function offerOther(work, what) {
        if (!live || !work || typeof shelf.findOtherCopy !== "function") return
        const was = shelf.otherCopy || null                             // (the reader has an offer of its own there: it stays as it was)
        shelf.findOtherCopy(work)
        const other = shelf.otherCopy
        shelf.otherCopy = was
        if (other && other.work) arrivals = arrivals.concat([{ key: other.work.cid, title: other.work.title || work.title || "Untitled", work: other.work, offer: other.here ? "here" : "there", what: what }])
    }
    function answerArrival(yes) {            // the two answers of the card and of the lines
        const a = arrivals.length ? arrivals[arrivals.length - 1] : null
        if (!a) return
        if (!a.offer) { if (yes) toHatch(); else arrivals = arrivals.filter((b) => b.offer); return }
        arrivals = arrivals.slice(0, -1)
        if (a.offer === "voice") { answerVoice(yes); return }
        if (!yes) return
        if (a.what === "keep" && a.offer === "there") keep(a.work, true)
        else read(a.work, true)
    }
    function toHatch() {                     // on foot when you are walking about, else as the menu does
        arrivals = arrivals.filter((a) => a.offer)
        if (panel === "delivery") return
        if (mode === "roam" && !panel && !glide) {
            use("delivery")
            if (panel === "delivery" || goTo || glide) return           // you are there, on your way, or getting up for it
        }
        go("hatch")                          // from a card, from the menu, or while the view is still on its way somewhere: it turns to the hatch from where it is
    }
    function sentFor(cid) {                 // is this book on its way: kept, or coming down the hatch?
        if (keepingNow[cid]) return true
        for (let i = 0; i < deliveryModel.count; i++) { const d = deliveryModel.get(i); if (d.cid === cid && d.got < 1 && !d.collected) return true }
        return false
    }
    function landIfHere() {                 // the direct way says nothing when it is done: the book is simply on this machine
        const cids = Object.keys(keepingNow)
        for (let i = 0; i < deliveryModel.count; i++) { const d = deliveryModel.get(i); if (d.cid && d.got < 1 && !d.collected && cids.indexOf(d.cid) < 0) cids.push(d.cid) }
        for (const cid of cids) if (mine.some((w) => w && w.cid === cid) || isKept({ cid: cid })) landed(cid, "")
    }
    Connections {
        target: root.lib; ignoreUnknownSignals: true
        function onFetchFailed(work, why) { if (work && root.sentFor(work.cid)) root.landed(work.cid, String(why || "it could not be fetched")) }
        function onPrivateDone(work, why) { if (work) root.landed(work.cid, why ? String(why) : "") }
        function onKeptRevChanged() { root.landIfHere() }
        function onSaveReady(work) { root.ping(); if (!root.covered) root.say("“" + (work && work.title || "The book") + "” is saved on this computer.") }
    }
    onMineChanged: { bringWaiting(); landIfHere() }
    readonly property var westphalia: live ? byTitle(/westphalia/i) : null              // the book on the wall, if somebody shares it
    // books on their way to you right now: being opened, saved as a copy, or coming through the mixnet
    readonly property var fetching: {
        const out = []
        if (!live || !lib) return out
        if (lib.openingWork) out.push({ title: lib.openingWork.title || "A book", got: lib.fetchProgress || 0, how: "opening" })
        if (lib.saveBusy && shelf.saving) out.push({ title: shelf.saving.title || "A book", got: lib.saveProgress || 0, how: "saving a copy" })
        const rev = lib.privateRev, pf = lib.privateFetches || ({})
        for (const cid of Object.keys(pf)) {
            if (coming[cid] !== undefined) continue                       // asked for from the room: that one has its own line
            out.push({ title: (pf[cid] && pf[cid].work && pf[cid].work.title) || "A book", got: lib.cidPct ? lib.cidPct(cid) : 0, how: "through the mixnet" })
        }
        return out
    }
    onShelfChanged: if (shelf) { emptyHatch(); bringWaiting() }     // the sample lines go
    // The privacy switch is the Shelf's private download. On: a book of somebody else's that is not on this
    // machine yet is fetched through the Logos mixnet and comes down the hatch under the desk, where you take it.
    // Off, or when the book is already here: it opens at once, fetched the direct way if need be.
    property var ordered: ({})          // cid: the book, for what was asked for from the room
    property var coming: ({})           // cid: how far a book you asked to read has come (0 to 1; 1: it is in the hatch)
    readonly property string arriving: Object.keys(coming).sort().join(" ")     // which books are coming: the shelves' lists follow this, not every percent
    function comingOf(work) { const c = work && work.cid ? coming[work.cid] : undefined; return c === undefined ? -1 : c }
    function setComing(cid, v) { if ((coming[cid] === undefined ? -1 : coming[cid]) === v) return; if (v < 0) { coming = Logic.without(coming, cid); return } const n = Object.assign({}, coming); n[cid] = v; coming = n }
    function read(work, another) {
        if (!live || !work) return
        if (!another && shelf.failedCopies) shelf.failedCopies = ({})
        for (let i = 0; i < deliveryModel.count; i++) {              // asked for before: take it if it has come, wait for it if it has not
            const d = deliveryModel.get(i)
            if (d.cid !== work.cid || d.collected) continue
            if (d.got >= 1) { take(i); return }
            say("“" + (work.title || "Untitled") + "” is on its way: " + Math.round(d.got * 100) + "%. It comes down the hatch under the desk.")
            return
        }
        if (!lib || typeof lib.choosesDownload !== "function" || typeof lib.downloadPrivately !== "function") { openSeated(work); return }
        lib.choosesDownload(work, (mustFetch) => { if (mustFetch) askHow(work, "read"); else openSeated(work) })
    }
    // Send for a book: privately (through the mixnet) or directly. Either way it is delivered to the hatch.
    function order(work, privately, what) {
        const title = work.title || "Untitled"
        for (let i = 0; i < deliveryModel.count; i++) {
            const d = deliveryModel.get(i)
            if (d.cid === work.cid && !d.collected) { say(d.got >= 1 ? "“" + title + "” is waiting in the hatch" : "“" + title + "” is already on its way"); return }
        }
        const whole = (typeof lib.filledWork === "function" && lib.filledWork(work)) || work
        const next = Object.assign({}, ordered); next[work.cid] = whole; ordered = next
        deliveryModel.insert(0, { title: title, got: 0, readers: 0, collected: false, cid: work.cid, how: privately ? "through the mixnet" : "directly", opens: what !== "keep" })
        setComing(work.cid, 0)
        if (what === "keep") { const k = Object.assign({}, keepingNow); k[work.cid] = title; keepingNow = k }
        if (typeof lib.setWaiting === "function") lib.setWaiting(work.cid, true)      // you look at it first: until then it is offered to nobody
        if (privately) lib.downloadPrivately(whole, false)          // through the mixnet: slower, and hard to trace back to you
        else { if (typeof lib.setPrivate === "function") lib.setPrivate(work.cid, false); lib.fetch(whole) }    // fetched and kept; nothing opens
        say(privately ? "“" + title + "” is coming through the mixnet. It will come down the hatch under the desk."
                      : "Fetching “" + title + "”. It will come down the hatch under the desk.")
    }
    // What has come waits for your choice: you look inside, and put it on Your Shelf or discard it (previewPanel).
    function undecided(cid) { return live && !!lib && typeof lib.isWaiting === "function" && lib.isWaiting(cid) }
    property var previewed: null             // { cid, work, opens, kept } while you look
    property string previewText: ""
    property bool previewReading: false
    property string previewCover: ""
    function dropPreviewCover() { if (previewCover && live && typeof shelf.releaseSandboxImageUrl === "function") shelf.releaseSandboxImageUrl(previewCover); previewCover = "" }
    function lookInside(index) {
        const d = deliveryModel.get(index), work = ordered[d.cid]
        previewed = { cid: d.cid, work: work, opens: d.opens, kept: false }
        dropPreviewCover()
        previewText = ""; previewReading = false
        panel = "preview"
        const same = () => previewed && previewed.cid === work.cid
        if (work.kind !== "audiobook" && typeof shelf.howItBegins === "function") {
            previewReading = true
            shelf.howItBegins(work, "", (text) => { if (same()) { previewText = text; previewReading = false } })
        }
        if (typeof shelf.coverHere === "function") shelf.coverHere(work, (url) => {
            url = String(url || "")
            if (!url) return
            if (same()) { dropPreviewCover(); previewCover = url } else if (typeof shelf.releaseSandboxImageUrl === "function") shelf.releaseSandboxImageUrl(url)
        })
    }
    function decided(cid) {                  // its line in the hatch, which has done waiting; -1: it has none
        for (let i = 0; i < deliveryModel.count; i++) if (deliveryModel.get(i).cid === cid && !deliveryModel.get(i).collected) {
            deliveryModel.setProperty(i, "collected", true); countWaiting(); setComing(cid, -1)
            return i
        }
        return -1
    }
    function previewKeep() {
        const p = previewed
        if (!p || p.kept) return
        lib.keepWaiting(p.work); decided(p.cid)
        previewed = Object.assign({}, p, { kept: true })
        say("“" + (p.work.title || "Untitled") + "” " + standsAt(p.cid))
    }
    function previewDiscard() {
        const p = previewed
        if (!p || p.kept) return
        const title = p.work.title || "Untitled", i = decided(p.cid)
        if (i >= 0) deliveryModel.remove(i)
        ordered = Logic.without(ordered, p.cid)
        previewed = null; dropPreviewCover()
        panel = "delivery"
        lib.discardWaiting(p.work, (gone) => say(gone ? "“" + title + "” is discarded, and its file is deleted from this machine." : "“" + title + "” is discarded and offered to nobody. Its file could not be deleted from this machine."))
    }
    function emptyHatch() { deliveryModel.clear(); ordered = ({}); coming = ({}); countWaiting() }
    // What came while the room was away, or before the Shelf was started again, still waits in the hatch.
    function bringWaiting() {
        if (!live || !lib || typeof lib.waitingBooks !== "function") return
        for (const b of lib.waitingBooks()) {
            if (ordered[b.work.cid]) continue
            const next = Object.assign({}, ordered); next[b.work.cid] = b.work; ordered = next
            deliveryModel.insert(0, { title: b.work.title || "Untitled", got: b.here ? 1 : 0, readers: 0, collected: false, cid: b.work.cid,
                                      how: typeof lib.isPrivate === "function" && lib.isPrivate(b.work.cid) ? "through the mixnet" : "directly", opens: true })
            setComing(b.work.cid, b.here ? 1 : 0)
        }
        countWaiting()
    }
    function take(index) {
        const d = deliveryModel.get(index), work = ordered[d.cid]
        if (work && undecided(d.cid)) { lookInside(index); return }
        deliveryModel.setProperty(index, "collected", true); countWaiting()
        arrivals = arrivals.filter((a) => a.key !== (d.cid || d.title))
        if (d.cid) setComing(d.cid, -1)
        if (live && work && d.opens) openSeated(work)
        else say("“" + d.title + "” " + (live ? standsAt(d.cid) : "stands on Your Shelf."))
    }
    // A book coming through the mixnet can be stopped on the way, and says how it is getting on.
    function stopOrder(index) {
        const d = deliveryModel.get(index)
        if (!live || !d || !d.cid || d.got >= 1 || typeof lib.cancelPrivate !== "function") return
        lib.cancelPrivate(d.cid)
    }
    function routeNote(cid) {
        const rev = lib ? lib.privateRev : 0
        try { return lib && lib.privateFetches && lib.privateFetches[cid] && typeof lib.privateNote === "function" ? String(lib.privateNote(cid)) : "" } catch (e) { return "" }
    }
    // You read sitting down: a book opens with you in the armchair, an audiobook with you turned to the player.
    function openSeated(work) {
        panel = ""; seatNow("chair", work && work.kind === "audiobook")
        // opened: from now on it is a book you are reading (on the Reading Shelf, if it stands there, it says so)
        if (live && lib && work && work.cid && typeof lib.saveReadingPosition === "function" && typeof lib.savedReadingPosition === "function" && !lib.savedReadingPosition(work.cid))
            lib.saveReadingPosition(work.cid, 0, 0)
        shelf.open(work)
    }
    Timer {                             // how far each ordered book has come
        interval: 400; repeat: true; running: root.live && Object.keys(root.coming).some((cid) => root.coming[cid] < 1)
        onTriggered: {
            for (let i = 0; i < deliveryModel.count; i++) {
                const d = deliveryModel.get(i)
                if (d.cid && d.got < 1 && root.lib.cidPct) { const got = Math.min(0.99, root.lib.cidPct(d.cid)); deliveryModel.setProperty(i, "got", got); root.setComing(d.cid, Math.round(got * 100) / 100) }
            }
        }
    }
    // --- the desk's computer: where the Shelf reaches out for books ---------------------------------
    // The whole of the app's free-books flow, on the computer's own screen: search Project Gutenberg (its
    // list is fetched at most once a week and searched on this machine), the Internet Archive (asked there,
    // each time, for its old scanned books) or OpenAlex (for papers that are free to read, by name or by
    // DOI), fetch one, put it on Your Shelf. Every step is the app's own (its library and core).
    property string pcTab: "books"          // books (Project Gutenberg), archive (the Internet Archive), doi (papers)
    property string pcFrom: ""              // the tab that has searched: pcRows is what it found
    readonly property bool pcMine: pcFrom === pcTab
    readonly property var pcShown: pcMine ? pcRows : pcSrc.picks        // each tab shows what its own search found, and until it has searched, a few to start with
    readonly property int pcOldest: new Date().getFullYear() - 96       // public domain in the USA; the core asks the Archive for nothing newer
    // The three sources share one page: a search, what it found and, until you search, a few to start with.
    // What differs between them stands here. The picks come with the app, so showing them asks nobody
    // anything. Each was checked when it was written down: it is there, the app's own rules let it through,
    // and its file answers a download (many well-known papers do not: their publishers turn programs away).
    readonly property var pcSources: ({
        books: {
            name: "Project Gutenberg", noun: "book", ask: "A title or an author", failed: "Could not search the free book list.",
            about: "A library of more than 70,000 free ebooks, made by volunteers since 1971: mostly older works whose copyright has run out in the USA. Find one here and you can put it on Your Shelf, for every reader to open.",
            hint: "What you search for is never sent to Project Gutenberg.",
            note: "Books from Project Gutenberg, most of them public domain in the USA. Check the law where you live.",
            steps: [["The search stays in this room", "The app keeps Project Gutenberg's whole list of books on this machine: a download of about 6 MB, fetched again at most once a week. Every search runs here, so what you look for is nobody's business but yours."],
                    ["Fetching the book", "When you pick one, the app downloads its EPUB (or plain text, where there is no EPUB) straight from gutenberg.org and checks that it is a valid EPUB or plain text before it is kept."],
                    ["Who sees you here", "Websites answer here, not readers. The one you use sees your network address, what you ask it for, and that Parallel Shelf is asking. The privacy switch does not cover this."],
                    ["Onto Your Shelf", "The book goes into Logos Storage on this machine and is listed for other readers. From then on they can get it from you, whether or not the website is there."]],
            picks: [{ id: 2680, title: "Meditations", authors: "Marcus Aurelius, Emperor of Rome, 121-180", language: "en", issued: "2001" },
                    { id: 205, title: "Walden, and On The Duty Of Civil Disobedience", authors: "Thoreau, Henry David, 1817-1862", language: "en", issued: "1995" },
                    { id: 34901, title: "On Liberty", authors: "Mill, John Stuart, 1806-1873", language: "en", issued: "2011" },
                    { id: 608, title: "Areopagitica: A Speech for the Liberty of Unlicensed Printing", authors: "Milton, John, 1608-1674", language: "en", issued: "2006" },
                    { id: 2130, title: "Utopia", authors: "More, Thomas, Saint, 1478-1535", language: "en", issued: "2000" },
                    { id: 3207, title: "Leviathan", authors: "Hobbes, Thomas, 1588-1679", language: "en", issued: "2002" },
                    { id: 7370, title: "Second Treatise of Government", authors: "Locke, John, 1632-1704", language: "en", issued: "2005" },
                    { id: 46333, title: "The social contract & discourses", authors: "Rousseau, Jean-Jacques, 1712-1778", language: "en", issued: "2014" },
                    { id: 1404, title: "The Federalist Papers", authors: "Hamilton, Alexander; Jay, John; Madison, James", language: "en", issued: "1998" },
                    { id: 4341, title: "Mutual Aid: A Factor of Evolution", authors: "Kropotkin, Peter, 1842-1921", language: "en", issued: "2003" },
                    { id: 1232, title: "The Prince", authors: "Machiavelli, Niccolò, 1469-1527", language: "en", issued: "2006" },
                    { id: 5827, title: "The Problems of Philosophy", authors: "Russell, Bertrand, 1872-1970", language: "en", issued: "2004" }]
        },
        archive: {
            name: "Internet Archive", noun: "book", ask: "A title or an author", failed: "Could not search the Internet Archive.",
            about: "A non-profit library, founded in 1996, that has scanned millions of books. The app looks only among the old ones: listed as published " + root.pcOldest + " or earlier, which would make them public domain in the USA, and free to download. Find one here and you can put it on Your Shelf, for every reader to open.",
            hint: "What you search for is sent to archive.org, and nowhere else.",
            note: "Books from the Internet Archive (archive.org): only those published " + pcOldest + " or earlier that are free to download. Check the law where you live.",
            steps: [["The search leaves this room", "The Internet Archive holds millions of scanned books, far too many to keep a list of on this machine. So your words go to archive.org, which sees your network address and what you look for. The app asks only for books published in " + pcOldest + " or earlier that are free to download."],
                    ["Fetching the book", "When you pick one, the app first asks how large it is. Then it downloads the EPUB (or the PDF, where there is no EPUB) straight from archive.org and checks the file against the Archive's own checksum before it is kept."],
                    ["Scans, read by machine", "Most of these books are photographs of pages. The text of an EPUB was read from them by machine, so small slips happen. The year in the Archive's catalogue can be wrong too: share a book only if you know when it was first published."],
                    ["Who sees you here", "Websites answer here, not readers. The one you use sees your network address, what you ask it for, and that Parallel Shelf is asking. The privacy switch does not cover this."],
                    ["Onto Your Shelf", "The book goes into Logos Storage on this machine and is listed for other readers. From then on they can get it from you, whether or not the website is there."]],
            picks: [{ id: "onoriginofspec00darw", title: "On the Origin of Species", authors: "Darwin, Charles", language: "eng", year: 1859 },
                    { id: "leavesofgrassrhys00whitrich", title: "Leaves of Grass", authors: "Whitman, Walt", language: "eng", year: 1886 },
                    { id: "wealthofnations00smituoft", title: "The Wealth of Nations", authors: "Smith, Adam", language: "eng", year: 1902 },
                    { id: "newsfromnowhere01morr", title: "News from Nowhere", authors: "Morris, William", language: "eng", year: 1893 },
                    { id: "cu31924030360717", title: "The Conquest of Bread", authors: "Kropotkin, Peter", language: "eng", year: 1906 },
                    { id: "artofwaroldestmi00suntuoft", title: "The Art of War", authors: "Sun Tzu; Giles, Lionel", language: "eng", year: 1910 },
                    { id: "waldenlifewoods00thorrich", title: "Walden: or, Life in the woods", authors: "Thoreau, Henry David", language: "eng", year: 1910 },
                    { id: "anarchismotheres00gold", title: "Anarchism and other essays", authors: "Goldman, Emma", language: "eng", year: 1911 },
                    { id: "commonsense00painrich", title: "Common sense", authors: "Paine, Thomas", language: "eng", year: 1920 },
                    { id: "mutualaidfactoro1902krop", title: "Mutual aid; a factor of evolution", authors: "Kropotkin, Peter", language: "eng", year: 1902 },
                    { id: "manifestoofcommu00marx_1", title: "Manifesto of the Communist party", authors: "Marx, Karl; Engels, Friedrich", language: "eng", year: 1898 },
                    { id: "republic00plat_5", title: "The republic", authors: "Plato; Jowett, Benjamin", language: "eng", year: 1901 }]
        },
        doi: {
            name: "Papers", noun: "paper", ask: "A title, an author or a DOI", failed: "Could not search OpenAlex.",
            about: "Research its authors or its journal have made free to read. Search by title or author, or give a paper's DOI, the name it keeps for life. Only a copy that is open to everyone is fetched, never one behind a paywall.",
            hint: "What you type goes to OpenAlex; the paper comes from its own host.",
            note: "Open-access copies only, found through OpenAlex. Free to read is not always free to share.",
            steps: [["Found by name, or by DOI", "Type a title or an author and the app asks OpenAlex, an open index of scholarly work. Or give a paper's DOI, the name it keeps for life: then only that one paper is looked up."],
                    ["About a hundred searches a day", "OpenAlex answers anybody, but it counts searches by name: about a hundred a day for each network address, shared by everyone behind it. Looking a paper up by its DOI is not counted, so that still works when the day's searches are used up."],
                    ["Only what is free to read", "If OpenAlex lists an open-access copy, the app fetches it and checks it. A paper behind a paywall is never fetched: Parallel Shelf does not go round locks."],
                    ["Who sees you here", "Websites answer here, not readers. The one you use sees your network address, what you ask it for, and that Parallel Shelf is asking. The privacy switch does not cover this."],
                    ["Onto Your Shelf", "Put it on Your Shelf only if its licence lets you pass it on: the app cannot check that. Then it is held in Logos Storage on this machine and listed for other readers over Logos Messaging, so the next person can get it from you."]],
            picks: [{ doi: "10.48550/arxiv.1703.00536", title: "The Loopix Anonymity System", authors: "Ania M. Piotrowska, Jamie Hayes, Tariq Elahi et al.", year: 2017 },
                    { doi: "10.48550/arxiv.2207.00038", title: "Waku: A Family of Modular P2P Protocols For Secure & Censorship-Resistant Communication", authors: "Oskar Thoren, Sanaz Taheri Boshrooyeh, Hanno Cornelius", year: 2022 },
                    { doi: "10.48550/arxiv.1407.3561", title: "IPFS - Content Addressed, Versioned, P2P File System", authors: "Juan Benet", year: 2014 },
                    { doi: "10.48550/arxiv.2007.02754", title: "GossipSub: Attack-Resilient Message Propagation in the Filecoin and ETH2.0 Networks", authors: "Dimitris Vyzovitis, Yusef Napora, Dirk McCormick et al.", year: 2020 },
                    { doi: "10.1371/journal.pmed.0020124", title: "Why Most Published Research Findings Are False", authors: "John P. A. Ioannidis", year: 2005 },
                    { doi: "10.48550/arxiv.1706.03762", title: "Attention Is All You Need", authors: "Ashish Vaswani, Noam Shazeer, Niki Parmar et al.", year: 2017 },
                    { doi: "10.48550/arxiv.2207.00116", title: "Privacy-Preserving Spam-Protected Gossip-Based Routing", authors: "Sanaz Taheri-Boshrooyeh, Oskar Thorén, Barry Whitehat et al.", year: 2022 },
                    { doi: "10.48550/arxiv.1805.11060", title: "Dandelion++: Lightweight Cryptocurrency Networking with Formal Anonymity Guarantees", authors: "Giulia Fanti, Shaileshh Bojja Venkatakrishnan, Surya Bakshi et al.", year: 2018 },
                    { doi: "10.48550/arxiv.1905.09274", title: "LazyLedger: A Distributed Data Availability Ledger With Client-Side Smart Contracts", authors: "Mustafa Al-Bassam", year: 2019 },
                    { doi: "10.48550/arxiv.1803.05069", title: "HotStuff: BFT Consensus in the Lens of Blockchain", authors: "Maofan Yin, Dahlia Malkhi, Michael K. Reiter et al.", year: 2018 },
                    { doi: "10.48550/arxiv.1311.0243", title: "Majority is not Enough: Bitcoin Mining is Vulnerable", authors: "Ittay Eyal, Emin Gün Sirer", year: 2013 },
                    { doi: "10.1371/journal.pcbi.1003285", title: "Ten Simple Rules for Reproducible Computational Research", authors: "Geir Kjetil Sandve, Anton Nekrutenko, James Taylor et al.", year: 2013 }]
        }
    })
    readonly property var pcSrc: pcSources[pcTab] || pcSources.books
    property var pcRows: []                 // what the search found
    property int pcPage: 0
    property string pcStatus: ""            // one line under the search
    property bool pcLooking: false          // a search or a lookup is out
    property string pcLanding: ""           // where a paper lives, when its free copy could not be fetched
    property string pcStage: ""             // "" → fetching → ready → sharing → done
    property var pcFile: null               // the fetched file: { path, size, title, author, source }
    property string pcBegins: ""            // and how it begins
    onPcFileChanged: {
        pcBegins = ""
        const file = pcFile
        if (file && live && typeof shelf.howItBegins === "function") shelf.howItBegins(null, file.path, (text) => { if (pcFile === file) pcBegins = text })
    }
    property string pcDone: ""              // the title that went on the shelf
    property int pcGen: 0
    readonly property bool pcBusy: pcLooking || pcStage === "fetching" || pcStage === "sharing"
    readonly property var pcSamples: [{ id: 1, title: "Frankenstein; Or, The Modern Prometheus", authors: "Shelley, Mary Wollstonecraft", language: "en", issued: "1993" },
                                      { id: 2, title: "Leviathan", authors: "Hobbes, Thomas", language: "en", issued: "2002" },
                                      { id: 3, title: "Walden, and On The Duty Of Civil Disobedience", authors: "Thoreau, Henry David", language: "en", issued: "1995" },
                                      { id: 4, title: "The Machine Stops", authors: "Forster, E. M.", language: "en", issued: "2023" }]
    function sizeOf(n) { return !(n > 0) ? "" : n < 1000 ? n + " B" : n < 1000000 ? (Math.round(n / 100) / 10) + " KB" : (Math.round(n / 100000) / 10) + " MB" }
    function pcSearch(raw) {
        const q = String(raw || "").trim(), tab = pcTab, src = pcSrc
        if (pcBusy) return
        if (!q) { pcStatus = "Type " + src.ask.charAt(0).toLowerCase() + src.ask.slice(1) + "."; return }
        pcRows = []; pcPage = 0; pcFrom = tab; pcLanding = ""
        if (!live) {
            pcRows = tab === "doi" ? [] : pcSamples.filter((r) => (r.title + " " + r.authors).toLowerCase().indexOf(q.toLowerCase()) >= 0)
            pcStatus = pcRows.length ? pcRows.length + " found  ·  sample list: the room is running on its own"
                     : tab === "doi" ? "The room is running on its own. Inside Parallel Shelf this asks OpenAlex." : "No free book matches that."
            return
        }
        // (a DOI names one paper: it is looked up, which OpenAlex does not count, and not searched for)
        const doi = tab === "doi" && /^(?:https?:\/\/(?:dx\.)?doi\.org\/|doi:)?\s*10\.\d{4,9}\/\S+$/i.test(q)
        const ask = !lib ? null : tab === "books" ? lib.freeCatalogSearch : tab === "archive" ? lib.iaSearch : doi ? lib.openAccessByDoi : lib.openAccessSearch
        if (typeof ask !== "function") { pcStatus = (tab === "books" ? "Free book search" : tab === "archive" ? "Internet Archive search" : doi ? "DOI lookup" : "Searching papers by name") + " is not available right now."; return }
        const gen = ++pcGen
        const found = (res) => {
            if (gen !== pcGen) return
            pcLooking = false
            if (!res.ok) { pcStatus = res.error || src.failed; return }
            pcRows = res.rows || []
            pcStatus = pcRows.length === 0 ? "No free " + src.noun + " matches that." : pcRows.length === 1 ? "1 " + src.noun + " found." : pcRows.length + " " + src.noun + "s found."
        }
        const run = () => { pcStatus = "Searching…"; lib.freeCatalogSearch(q, 30, found) }
        pcLooking = true
        if (doi) {
            pcStatus = "Asking OpenAlex…"
            lib.openAccessByDoi(q, (res) => {
                const paper = res.ok ? res.paper : null, free = !!paper && paper.pdfUrls.length > 0
                found({ ok: !!paper, rows: free ? [paper] : [], error: res.error || "No paper with this DOI was found." })
                if (gen === pcGen && paper && !free) { pcStatus = "No free copy of this paper was found."; pcLanding = paper.landingUrl || "" }
            })
        }
        else if (tab === "doi") { pcStatus = "Asking OpenAlex…"; lib.openAccessSearch(q, 20, found) }
        else if (tab === "archive") { pcStatus = "Asking the Internet Archive…"; lib.iaSearch(q, 30, found) }
        else if (!lib.freeCatalogChecked && typeof lib.freeCatalogUpdate === "function") {
            pcStatus = "Getting the list of free books from Project Gutenberg (about 6 MB, at most once a week)…"
            lib.freeCatalogUpdate(false, (upd) => {
                if (gen !== pcGen) return
                if (!upd.ok) { pcLooking = false; pcStatus = upd.error || "Could not get the free book list from Project Gutenberg."; return }
                lib.freeCatalogChecked = true
                run()
            })
        } else run()
    }
    // A line of the list, found or recommended: it is of the tab that shows it.
    function pcGet(row) {
        if (pcBusy || !row) return
        if (!live) { pcStatus = "The room is running on its own. Inside Parallel Shelf this fetches " + (pcTab === "doi" ? "the paper." : "the book."); return }
        if (!lib || typeof lib.startFreeBookFetch !== "function" || lib.sharing || lib.fetchingChain) { pcStatus = "The app is busy with another book. Try again in a moment."; return }
        const begin = (words) => { pcStage = "fetching"; pcFile = null; pcLanding = ""; pcStatus = "Fetching “" + row.title + "” " + words }
        if (pcTab === "books") { begin("from Project Gutenberg…"); lib.startFreeBookFetch("gutenberg", String(row.id), row.title || "", row.authors || "", ""); return }
        // Before a fetch that has to ask first. (You walked off meanwhile: nothing is fetched behind your back.)
        const asked = (then) => {
            const gen = ++pcGen
            pcLooking = true
            return (res) => { if (gen !== pcGen) return; pcLooking = false; if (panel !== "pc") pcStatus = ""; else then(res) }
        }
        if (pcTab === "archive") {
            // The Archive's books are scans, and some are very large: ask what is coming, and say so, before it is fetched.
            const fetch = (what) => { begin("from the Internet Archive" + what); lib.startFreeBookFetch("archive", String(row.id), row.title || "", row.authors || "", "", false, "auto") }
            if (typeof lib.iaFiles !== "function") { fetch("…"); return }
            pcStatus = "Asking the Internet Archive about “" + row.title + "”…"
            lib.iaFiles(String(row.id), asked((info) => {
                if (!info.ok || !info.picked) { pcStatus = info.error || info.note || "This book has no EPUB or PDF copy on the Internet Archive."; return }
                const size = info.picked.size
                fetch(": " + [info.picked.format.toUpperCase(), sizeOf(size)].filter((t) => !!t).join(", ") + (size > 20000000 ? ". A scan this large can take a few minutes." : "…"))
            }))
            return
        }
        // A paper found by name brings its open copies along. A recommended one is looked up by its DOI first, which is not counted.
        const fetch = (paper) => { begin("from where its open copy is kept…"); lib.startFreeBookFetch("doi", paper.pdfUrls, row.title || "", row.authors || "", paper.landingUrl || "") }
        if (row.pdfUrls && row.pdfUrls.length) { fetch(row); return }
        if (typeof lib.openAccessByDoi !== "function") { pcStatus = "DOI lookup is not available right now."; return }
        pcStatus = "Asking OpenAlex where “" + row.title + "” is free to read…"
        lib.openAccessByDoi(row.doi, asked((res) => {
            if (!res.ok || !res.paper) { pcStatus = res.error || "No paper with this DOI was found."; return }
            if (!res.paper.pdfUrls.length) { pcStatus = "No free copy of this paper was found."; pcLanding = res.paper.landingUrl || ""; return }
            fetch(res.paper)
        }))
    }
    readonly property string rightsLine: "Only add a work you have the right to share. Every reader can open it, and whoever fetches it sees this machine's network address. You can stop sharing later, but copies already fetched stay with their readers."
    function pcShare(title, author) {
        if (pcStage !== "ready" || !pcFile || !live || !lib) return
        if (!String(title || "").trim()) { pcStatus = "Give it a title."; return }
        pcStage = "sharing"; pcStatus = "Putting it on Your Shelf…"
        lib.share(title, author, pcFile.path, null)
    }
    function pcDrop() {                      // let a fetched file go, or stop a fetch
        if (live && lib && pcStage === "fetching" && typeof lib.cancelChainFetch === "function") lib.cancelChainFetch()
        if (live && (pcStage === "ready" || pcStage === "fetching")) { if (typeof shelf.dropFetched === "function") shelf.dropFetched(); else if (lib && typeof lib.discardFetchedForAdd === "function") lib.discardFetchedForAdd() }
        pcStage = ""; pcFile = null; pcStatus = ""
    }
    function pcAgain() { pcStage = ""; pcFile = null; pcDone = ""; pcStatus = "" }
    Connections {
        target: root.lib; ignoreUnknownSignals: true
        function onFreeBookReady(path, size, title, author, source) {
            if (root.pcStage !== "fetching") return
            root.pcFile = { path: path, size: size, title: title, author: author, source: source }
            root.pcStage = "ready"; root.pcStatus = ""; root.ping()
            if (root.panel !== "pc") root.say("“" + title + "” is here. It waits on the left computer: put it on Your Shelf, or let it go.", true)
            pcTitle.text = title; pcAuthor.text = author
        }
        function onFreeBookFailed(why, landing) {
            if (root.pcStage !== "fetching") return
            root.pcStage = ""; root.pcStatus = why || "Could not fetch it."; root.pcLanding = landing || ""
        }
        function onShared(title, announced) {
            if (root.pcStage !== "sharing") return
            root.pcStage = "done"; root.pcDone = title; root.pcFile = null
            root.pcStatus = announced ? "Other readers can see it now." : "Other readers will see it once Logos Messaging has sent your list."
        }
        function onShareFailed(why) { if (root.pcStage === "sharing") { root.pcStage = "ready"; root.pcStatus = why || "It could not be added." } }
    }
    // --- share your art: the frame on the wall, and the studio where its picture is painted ---------
    // A picture is strokes (paint.mjs). Painting and keeping one stays on this machine; inside the Shelf
    // its gallery keeps them between visits and sends one to other readers only when you share it.
    readonly property var gallery: live && lib && lib.gallery ? lib.gallery : null
    property var localPictures: []          // the room on its own: kept until it is closed
    property string localHung: ""
    readonly property var pictures: gallery ? gallery.list : localPictures
    readonly property string hangingArt: gallery ? gallery.hung : localHung
    property string artAsked: ""           // the picture its page was opened for; opened for none, the page begins with the sheet
    readonly property var myPictures: pictures.filter(p => p.mine)
    readonly property var otherPictures: pictures.filter(p => !p.mine)
    readonly property var newestPictures: pictures.slice().sort((a, b) => (Number(b.at) || 0) - (Number(a.at) || 0))      // everybody's, the newest first
    readonly property int myPicturesMax: gallery ? gallery.mineMax : 12
    // Likes, for the pictures other readers shared (Likes.qml): the one with the most hangs by the door.
    readonly property var likes: live && lib && lib.likes ? lib.likes : null
    readonly property var mostLiked: likes ? (likes.counts, likes.best(pictures)) : null
    readonly property string mostLikedArt: mostLiked ? mostLiked.art : ""
    readonly property int mostLikes: mostLiked ? likesOf(mostLiked) : 0
    function likesOf(p) { return likes && p && likes.counts[p.id] || 0 }
    function likesPicture(p) { return !!likes && !!p && likes.list.some((e) => e.mine && e.art === p.id) }
    function likePicture(p) { const why = likes ? likes.toggle(p) : "Likes need other readers: the room is running on its own here."; say(why || (likesPicture(p) ? "Your like goes out to other readers, without a name. Press the heart again to take it back." : "Your like is taken back.")) }
    function countLikes(n) { return n === 1 ? "1 like" : n + " likes" }
    // the sheet on the easel
    property var easelStrokes: []
    property string easelPaper: Paint.WHITE
    property int easelMirror: 0             // your strokes and their reflections: 0 none, 1 left and right, 2 all four quarters, 3 and 4 turning: six and eight times
    property var easelMoves: []             // how many strokes each move of yours laid down: Undo takes back a move, not a reflection
    property string easelColour: "0"
    property int easelSize: 1               // which of the four widths
    property int easelTool: 0               // which of Paint.TOOLS
    property string easelText: ""           // the words the Words tool sets
    property bool easelGuides: false        // a faint grid over the sheet, to line things up by: never part of the picture
    readonly property bool faceSet: { Paint.setFace(serif); Paint.setFaces(sans, mono); return true }       // words are set in the room's own serif, or in its other two
    readonly property string serifFace: serif
    onSerifFaceChanged: faceRev++
    property int faceRev: 0                 // (pictures with words in them are drawn again when the type is ready)
    // What the first four widths and the box of paints cannot say: any width, any colour, thinner paint. (paint.mjs, "setting")
    property real easelBreadth: 10          // how wide the brush is, on the sheet; for words, how tall they stand
    property real easelAlpha: 1             // how much of it covers what is under it
    property string easelAny: ""            // a colour of your own, "#RRGGBB": while it is set it is used and not the paint in the box
    property bool easelSolid: true          // shapes: filled, or only their edge
    property int easelFace: 0               // words: the room's serif, the plain face, the typed one
    property bool easelSteady: false        // the brush follows your hand a little behind, and its shaking does not show
    property var easelLast: []              // the colours used last, newest first
    property var easelHands: ({})           // every tool's own width and thinness, as you left it
    property var easelBefore: null          // the picture that was on the sheet before it was cleared: Undo brings it back
    property var easelHand: null            // the brush under your hand, as it was when the stroke began
    property int easelBend: 0               // where the straight piece begins that Shift draws (a point of easelLive), 0: none
    property real easelSpent: 0             // what the strokes on the sheet ask of the machine that draws them
    readonly property string easelInk: easelAny || Paint.colourOf(easelColour, easelPaper)
    readonly property int easelWith: easelErasing ? 0 : easelTool               // the eraser is always the round brush
    readonly property string easelWidth: Paint.brushChar(Paint.standIn(easelWith, easelSolid), easelSize)      // tool and width, as a stroke carries them
    readonly property string easelSet: {                                        // and the setting that goes before it; "" when those say it all
        const w = easelWith, want = {}, exact = (w === Paint.WORDS ? Paint.LETTERS : Paint.WIDTHS)[easelSize]
        if (easelAny && !easelErasing) want.colour = easelAny
        if (Math.abs(easelBreadth - exact) > 0.05 || easelAlpha < 0.995) { want.width = easelBreadth; want.alpha = easelAlpha }
        if (w >= Paint.MORE_FROM && w < Paint.BUCKET) { want.tool = w; want.kind = easelSolid && Paint.canBeSolid(w) ? 1 : 0 }
        else if (w === Paint.WORDS && easelFace) { want.tool = w; want.kind = easelFace }
        if (w !== Paint.WORDS && (easelMirror > 2 || (easelMirror && Object.keys(want).length))) { want.turn = easelMirror === 3 ? 6 : easelMirror === 4 ? 8 : easelMirror; want.both = easelMirror > 2 }
        return Paint.setting(want)
    }
    readonly property var easelLook: Paint.lookOf(easelErasing ? Paint.ERASER : easelColour, easelWidth, easelPaper, easelSet ? Paint.readSetting(easelSet) : null)
    readonly property real easelFull: Paint.fullness(easelArt, easelSpent)      // how full the sheet is, 0 to 1
    onEaselSizeChanged: { const l = easelWith === Paint.WORDS ? Paint.LETTERS : Paint.WIDTHS; if (Paint.nearestSize(easelBreadth, l) !== easelSize) easelBreadth = l[easelSize] }
    onEaselBreadthChanged: easelSize = Paint.nearestSize(easelBreadth, easelWith === Paint.WORDS ? Paint.LETTERS : Paint.WIDTHS)
    onEaselColourChanged: easelAny = ""
    // each tool keeps its own width; a pencil is not as wide as the airbrush was
    property string easelKept: "0"
    onEaselToolChanged: easelSwap()
    onEaselErasingChanged: easelSwap()
    function easelSwap() {
        easelBend = 0
        if (easelTool >= Paint.BUCKET && !easelErasing) return
        const now = easelErasing ? "eraser" : Paint.isHand(easelTool) || easelTool === Paint.WORDS ? String(easelTool) : "line"
        if (now === easelKept) return
        const was = Object.assign({}, easelHands); was[easelKept] = [easelBreadth, easelAlpha]; easelHands = was
        easelKept = now
        const h = was[now] || [({ 1: 22, 2: 16, 3: 22, 14: 92, 15: 22, 16: 6, 17: 30, 18: 64, 19: 80, 20: 9, eraser: 36 })[now] || 10, 1]
        easelBreadth = h[0]; easelAlpha = h[1]
        easelSize = Paint.nearestSize(easelBreadth, easelWith === Paint.WORDS ? Paint.LETTERS : Paint.WIDTHS)
    }
    function easelPick(tool) { easelErasing = false; easelNote = ""; easelTool = Paint.shapeOf(tool, easelSolid); studio.tip = "" }
    function easelPaint(i) { easelErasing = false; easelColour = digit(i); easelAny = ""; if (easelTool === Paint.DROPPER) easelTool = studio.handWas }      // a paint out of the box
    function easelMix(hex) {                // any other colour
        easelErasing = false
        for (let i = 0; i < Paint.COLOURS.length; i++) if (Paint.COLOURS[i] === hex) { easelPaint(i); return }
        easelAny = Paint.asWritten(hex)
    }
    function easelFillSolid(on) { easelSolid = on; easelTool = Paint.shapeOf(easelTool, on) }
    property bool easelErasing: false
    property var easelUndone: []            // strokes taken back, newest last: Redo puts them on again
    property var easelLive: []              // the stroke under the brush: x, y, x, y, ... on the sheet
    property int easelLiveN: 0              // how many of its points there are (the list itself is added to in place)
    property string easelNote: ""
    property string picked: ""              // the picture chosen in the lists, by id
    readonly property string easelArt: Paint.join(easelPaper, easelStrokes)
    readonly property int easelPoints: Paint.points(easelArt)
    // The easel in the room shows the picture too. While you are painting, it is behind the card: it is brought up to date when
    // the brush rests, not between two strokes.
    property string easelSeen: easelPaper
    onEaselArtChanged: if (panel === "studio") seenLater.restart(); else easelSeen = easelArt
    Timer { id: seenLater; interval: 900; onTriggered: if (root.easelLiveN) restart(); else root.easelSeen = root.easelArt }
    readonly property var pickedPicture: { for (const p of pictures) if (p.id === picked) return p; return null }
    function digit(i) { return "0123456789abcdefghijklmnopqrstuvwxyz"[i] }
    // the brush: down at a point of the sheet, along, and up
    function easelDown(x, y) {
        easelNote = ""; easelBend = 0
        x = Math.max(0, Math.min(Paint.W, Math.round(x))); y = Math.max(0, Math.min(Paint.H, Math.round(y)))
        if (easelWith === Paint.DROPPER) { easelTake(x, y); return }
        if (easelFull >= 1) { easelNote = easelFullNote; return }
        if (easelWith === Paint.BUCKET) { easelFlood(x, y); return }
        easelHand = easelLook
        if (easelWith === Paint.WORDS) {                     // words: they follow the brush until you let go
            const pts = Paint.wordPoints(x, y, easelText)
            if (pts.length < 3) { easelNote = "Type the words first, in the box on the left. Then press on the sheet where they go."; return }
            easelLive = pts; easelLiveN = 1
            return
        }
        easelLive = [x, y]; easelLiveN = 1
    }
    readonly property string easelFullNote: "The sheet is full. Undo a stroke, or hang this one and start another."
    // (easelLiveN counts the changes to the stroke under the brush; 0 when there is none)
    // (even: Shift is held. A line keeps to the eight directions of the compass, a box stays square, a round a circle. A brush
    // goes straight from where you pressed Shift. A stamp keeps its own shape, and Shift lets you stretch it.)
    function easelMove(x, y, even) {
        const l = easelLive, n = l.length, tool = easelWith
        if (!n) return
        x = Math.max(0, Math.min(Paint.W, Math.round(x))); y = Math.max(0, Math.min(Paint.H, Math.round(y)))
        if (tool === Paint.WORDS) { if (l[0] !== x || l[1] !== y) { l[0] = x; l[1] = y; easelLiveN++ } return }
        const compass = (ax, ay) => {
            const a = Math.round(Math.atan2(y - ay, x - ax) / (Math.PI / 4)) * (Math.PI / 4), r = Math.hypot(x - ax, y - ay) * Math.cos(Math.atan2(y - ay, x - ax) - a)
            let q = 1                                        // (kept on the sheet without leaving its direction)
            if (ax + Math.cos(a) * r < 0) q = Math.min(q, ax / (-Math.cos(a) * r)); if (ax + Math.cos(a) * r > Paint.W) q = Math.min(q, (Paint.W - ax) / (Math.cos(a) * r))
            if (ay + Math.sin(a) * r < 0) q = Math.min(q, ay / (-Math.sin(a) * r)); if (ay + Math.sin(a) * r > Paint.H) q = Math.min(q, (Paint.H - ay) / (Math.sin(a) * r))
            x = Math.round(ax + Math.cos(a) * r * q); y = Math.round(ay + Math.sin(a) * r * q)
        }
        if (Paint.isShape(tool)) {                           // a shape is two points: where it began and where the brush is now
            if (Paint.isLine(tool)) { if (even) compass(l[0], l[1]) }
            else if (even !== Paint.isStamp(tool)) {
                const ex = x - l[0], ey = y - l[1], a = Paint.isStamp(tool) ? Paint.aspectOf(tool) : 1
                let w = Math.max(Math.abs(ex), Math.abs(ey) * a)
                if (!Paint.isStamp(tool)) w = Math.min(Math.abs(ex), Math.abs(ey))
                w = Math.min(w, ex < 0 ? l[0] : Paint.W - l[0], (ey < 0 ? l[1] : Paint.H - l[1]) * a)
                x = Math.round(l[0] + (ex < 0 ? -w : w)); y = Math.round(l[1] + (ey < 0 ? -w : w) / a)
            }
            if (n >= 4 && l[2] === x && l[3] === y) return
            l.length = 2; l.push(x, y); easelLiveN++
            return
        }
        if (even) {                                          // straight on from here
            if (!easelBend) easelBend = n / 2
            const b = easelBend * 2
            compass(l[b - 2], l[b - 1])
            if (n > b && l[b] === x && l[b + 1] === y) return
            l.length = b; if (x !== l[b - 2] || y !== l[b - 1]) l.push(x, y)
            easelLiveN++
            return
        }
        easelBend = 0
        if (easelSteady) { const q = 0.34; x = Math.round(l[n - 2] + (x - l[n - 2]) * q); y = Math.round(l[n - 1] + (y - l[n - 1]) * q) }
        const dx = x - l[n - 2], dy = y - l[n - 1]
        if (dx * dx + dy * dy < 16) return
        if (n / 2 >= Paint.POINTS_MAX || n / 2 > (1 - easelFull) * Paint.POINTS_MAX * 4) return
        l.push(x, y); easelLiveN++
    }
    // (x, y: where you let go, when it is known: a steadied brush catches up with your hand)
    function easelUp(x, y) {
        const tool = easelWith
        let l = easelLive
        if (!l.length) return
        if (x !== undefined && easelSteady && !easelBend && Paint.isHand(tool) && l.length > 2) l = l.concat([Math.max(0, Math.min(Paint.W, Math.round(x))), Math.max(0, Math.min(Paint.H, Math.round(y)))])
        const ink = easelErasing ? Paint.ERASER : easelAny ? Paint.nearestColour(easelAny) : easelColour
        let made = [], ends = false
        if (tool === Paint.WORDS) made = [Paint.wordStroke(ink, easelWidth, l)]
        else {
            if (Paint.isShape(tool) && !Paint.isLine(tool) && (l.length < 4 || Math.hypot(l[2] - l[0], l[3] - l[1]) < 8)) {      // only a press: the shape at a size of its own, about that place
                const a = Paint.aspectOf(tool), h = 150 / Math.sqrt(a), w = h * a, cx = Math.max(w / 2, Math.min(Paint.W - w / 2, l[0])), cy = Math.max(h / 2, Math.min(Paint.H - h / 2, l[1]))
                l = [cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2].map(Math.round)
            }
            else if (Paint.isShape(tool) && !Paint.isLine(tool) && easelSolid && l.length > 3 && (Math.abs(l[2] - l[0]) < 2 || Math.abs(l[3] - l[1]) < 2)) { easelDrop(); return }      // a filled shape without a height is nothing
            if (tool === Paint.CURVE) l = Paint.bend(l)
            else if (Paint.canThin(tool)) l = Paint.thinned(l)
            const form = (p) => (easelSet ? [easelSet] : []).concat((easelSet ? [p] : Paint.mirrored(p, easelMirror)).map((q) => Paint.stroke(ink, easelWidth, q)))
            made = form(l)
            if (Paint.isHand(tool) && tool !== Paint.CUT && !easelFits(made)) {      // the sheet is nearly full: the stroke goes as far as there is room, and is not lost
                let a = 0, b = l.length / 2
                while (b - a > 1) { const m = (a + b) >> 1; if (easelFits(form(l.slice(0, m * 2)))) a = m; else b = m }
                if (a > 1) { made = form(l.slice(0, a * 2)); ends = true }
            }
        }
        if (tool === Paint.WORDS && easelSet) made = [easelSet].concat(made)
        easelLive = []; easelLiveN = 0; easelBend = 0
        if (easelLay(made) && !easelErasing) easelUsed(easelInk)
        if (ends) easelNote = "The sheet is full: the stroke ends here. Undo one, or hang this picture and start another."
    }
    function easelUsed(hex) { if (easelLast[0] !== hex) easelLast = [hex].concat(easelLast.filter((c) => c !== hex)).slice(0, 12) }
    function easelFits(made) {              // is there room for these on the sheet?
        let more = 0, letters = easelArt.length
        for (const s of made) { more += (s.length - 2) / 4; letters += s.length + 1 }
        return easelPoints + more <= Paint.POINTS_MAX && letters <= Paint.ART_MAX && easelSpent + Paint.effort(Paint.join("0", made)) <= Paint.EFFORT_MAX
    }
    function easelLay(made) {               // strokes laid down together: one move
        if (!easelFits(made)) { easelNote = easelFullNote; return false }
        const asks = Paint.effort(Paint.join("0", made))
        easelUndone = []
        easelMoves = easelMoves.concat([made.length])
        easelSpent += asks
        easelStrokes = easelStrokes.concat(made)
        lessonLaid()
        return true
    }
    // --- learning to draw: one of fifteen pictures, painted in area by area (lessons.mjs). How far it has come is read off the strokes.
    property string lessonKey: ""
    readonly property var lesson: Lessons.byKey(lessonKey)
    readonly property int lessonDone: lesson ? Lessons.doneOf(lesson, easelStrokes) : 0
    readonly property var lessonArea: lesson && lessonDone < lesson.areas.length ? lesson.areas[lessonDone] : null       // the one to paint now
    readonly property bool lessonOver: !!lesson && !lessonArea
    readonly property string lessonSaid: lesson ? her(Lessons.SAID[lessonKey][lessonDone]) : ""       // Bagira teaches: what she says about it (studio.teacher)
    onLessonSaidChanged: { if (lessonSaid !== "" && !quiet) catAloud(lessonSaid); else if (lessonSaid === "") catAloud("") }
    property var lessonCells: null          // the squares of the sheet that lie in it,
    property var lessonOn: null             // and those with paint on them: from the strokes laid down,
    property var lessonLive: null           // and with the stroke under the brush
    property int lessonLiveN: 0             // how many of its points are counted in
    property real lessonShare: 0            // how much of the area has paint on it, 0 to 1
    property var lessonWays: []             // a way for the brush through what is still bare
    property var lessonsKnown: []           // the pictures you have finished
    property var lessonHand: null           // what was in your hand before: it comes back afterwards
    function learn(key) {
        if (!lesson) lessonHand = { tool: easelTool, breadth: easelBreadth, alpha: easelAlpha, colour: easelColour, any: easelAny, mirror: easelMirror }
        const hand = lessonHand
        easelClear()                                         // (what was on the sheet comes back with Undo)
        lessonHand = hand; easelErasing = false; easelMirror = 0
        if (!Paint.isHand(easelTool) || easelTool === Paint.CUT) easelTool = 0
        easelPaper = Lessons.byKey(key).paper
        catHush(); endHunt()                                 // she leaves whatever she was at, and comes over to teach
        if (mode === "roam" && !meal && !kitty.tour) Logic.catRedirect(kitty, "easel0", me)
        lessonKey = key
        studio.begun = true
    }
    function lessonStop() {                 // the picture stays on the sheet as far as it has come, and is yours to go on with
        if (!lesson) return
        const h = lessonHand
        lessonKey = ""; lessonHand = null
        if (!h) return
        easelErasing = false; easelTool = h.tool; easelColour = h.colour; easelAny = h.any; easelBreadth = h.breadth; easelAlpha = h.alpha; easelMirror = h.mirror
    }
    onLessonAreaChanged: {
        lessonLive = null; lessonShare = 0
        if (!lessonArea) { lessonCells = null; lessonOn = null; lessonWays = []; if (lesson && lessonsKnown.indexOf(lessonKey) < 0) lessonsKnown = lessonsKnown.concat([lessonKey]); return }
        lessonCells = Lessons.squares(lessonArea.edge)
        easelPaint(lessonArea.paint); easelAlpha = 1; easelBreadth = Lessons.brushFor(lessonCells)       // its paint, and a brush that suits it: both can be changed
        lessonLook()
    }
    // what is painted of the area. When it is enough the next one comes, and your strokes stay as they are
    function lessonLook() {
        if (!lessonCells) return
        lessonOn = Lessons.paint(new Uint8Array(lessonCells.length), easelStrokes.slice(lessonDone ? Lessons.endsOf(lesson, easelStrokes)[lessonDone - 1] : 0), easelPaper)
        lessonLive = null
        lessonShare = Lessons.share(lessonCells, lessonOn)
        lessonWays = Lessons.wayThrough(lessonCells, lessonOn, easelBreadth)
    }
    function lessonFull() {                 // "Fill it in for me": the whole area as one clean shape, on top of what you painted
        if (!lessonArea) return
        const own = easelErasing
        easelLay(Lessons.strokesOf(lessonArea, own ? "" : easelAny ? Paint.nearestColour(easelAny) : easelColour, own ? "" : easelAny))
    }
    function lessonLaid() { if (lessonArea) lessonLook() }
    // while you paint: counted a few times a second, not at every step of the hand
    Timer {
        interval: 90; repeat: true; running: root.easelLiveN > 0 && !!root.lessonCells && Paint.isHand(root.easelWith)
        onTriggered: {
            if (!root.lessonLive) { root.lessonLive = root.lessonOn.slice(); root.lessonLiveN = 0 }
            const n = root.easelLive.length / 2
            Lessons.dab(root.lessonLive, root.easelLive, Lessons.wideOf(root.easelHand), root.easelErasing ? 0 : 1, Math.min(root.lessonLiveN, n)); root.lessonLiveN = n
            root.lessonShare = Lessons.share(root.lessonCells, root.lessonLive)
        }
    }

    // the whole sheet in the colour you hold
    function easelFill() {
        easelNote = ""; easelErasing = false
        const thin = easelAlpha < 0.995 || easelAny ? Paint.setting(Object.assign(easelAny ? { colour: easelAny } : {}, easelAlpha < 0.995 ? { width: 4, alpha: easelAlpha } : {})) : ""
        if (easelLay((thin ? [thin] : []).concat([Paint.stroke(easelAny ? Paint.nearestColour(easelAny) : easelColour, Paint.brushChar(7, 0), [0, 0, Paint.W, Paint.H])]))) easelUsed(easelInk)
    }
    // the area of one colour about a place, in the colour you hold: its edge is found on the picture and written down as a stroke
    function easelFlood(x, y) {
        const at = studio.look(easelArt)
        if (at && easelAlpha > 0.995 && studio.dotAt(at, x, y).toUpperCase() === String(easelInk).toUpperCase()) { easelNote = "It has this colour already."; return }
        const edge = at ? Paint.areaAt(at.data, at.w, at.h, x * at.k, y * at.k, 1 / at.k) : []
        if (edge === "all") { easelFill(); return }
        if (!edge.length) { easelNote = "There is no room to fill there."; return }
        const want = { tool: Paint.AREA }
        if (easelAny) want.colour = easelAny
        if (easelAlpha < 0.995) { want.width = 4; want.alpha = easelAlpha }
        if (easelLay([Paint.setting(want), Paint.areaStroke(easelAny ? Paint.nearestColour(easelAny) : easelColour, Paint.brushChar(0, 0), edge)])) easelUsed(easelInk)
    }
    // the colour at a place of the sheet, into your hand; and the tool you had before
    function easelTake(x, y) {
        const c = studio.colourAt(x, y)
        if (!c) return
        easelMix(c)
        if (easelTool === Paint.DROPPER) easelTool = studio.handWas
    }
    function easelUndo() {
        easelNote = ""
        if (!easelStrokes.length) {         // nothing on it, but there was a picture before it was cleared
            if (!easelBefore) return
            const b = easelBefore; easelBefore = null
            lessonStop()
            easelPaper = b.paper; easelMoves = b.moves; easelStrokes = b.strokes; easelSpent = b.spent; easelUndone = []; easelBefore = b.before
            return
        }
        const n = Math.max(1, Math.min(easelStrokes.length, easelMoves.length ? easelMoves[easelMoves.length - 1] : 1)), gone = easelStrokes.slice(-n)
        easelUndone = easelUndone.concat([gone])
        easelMoves = easelMoves.slice(0, -1)
        easelSpent = Math.max(0, easelSpent - Paint.effort(Paint.join("0", gone)))
        easelStrokes = easelStrokes.slice(0, -n)
        lessonLook()
    }
    function easelRedo() {
        easelNote = ""
        if (!easelUndone.length) return
        const made = easelUndone[easelUndone.length - 1], rest = easelUndone.slice(0, -1)
        easelLay(made)
        easelUndone = rest
    }
    function easelDrop() { easelLive = []; easelLiveN = 0; easelBend = 0 }      // the stroke under the brush is let go: nothing of it is laid down
    function easelKeepBefore() { if (easelStrokes.length) easelBefore = { paper: easelPaper, strokes: easelStrokes, moves: easelMoves, spent: easelSpent, before: lesson ? easelBefore : null } }      // (a lesson goes on top of what was there before it)
    // a new sheet: white, whatever the last one was
    function easelClear() { easelNote = ""; easelKeepBefore(); lessonStop(); easelPaper = Paint.WHITE; easelMoves = []; easelStrokes = []; easelUndone = []; easelSpent = 0; easelDrop() }
    function hang(art) { if (gallery) gallery.hang(art); else localHung = art }
    // keeps what is on the easel and hangs it in the frame
    function keepAndHang() {
        if (!easelStrokes.length) { easelNote = "Paint something first."; return }
        const art = easelArt
        let why = ""
        if (!pictures.some(p => p.art === art)) {
            if (gallery) why = gallery.keep(art)
            else if (localPictures.length >= 12) why = "You have 12 pictures. Delete one first."
            else localPictures = [{ id: "here-" + Date.now(), art: art, at: Date.now(), mine: true, shared: false, sent: false }].concat(localPictures)
        }
        if (why) { easelNote = why; return }
        hang(art)
        for (const p of pictures) if (p.art === art) picked = p.id
        easelNote = gallery ? "A copy hangs in the frame, and it is kept on this machine. The sheet is still here to go on with."
                            : "A copy hangs in the frame until the room is closed: the room is running on its own here."
    }
    function sharePicture(id) {
        if (!gallery) { easelNote = "The room is running on its own here: there is no one to share with."; return }
        easelNote = gallery.share(id) || "It goes out to every reader with no name on it; the node that passes it on can see your network address. It stays in their collection for 30 days."
    }
    function removePicture(id) {
        if (gallery) gallery.remove(id)
        else {
            for (const p of localPictures) if (p.id === id && p.art === localHung) localHung = ""
            localPictures = localPictures.filter(p => p.id !== id)
        }
        if (picked === id) picked = ""
        easelNote = ""
    }
    function workOn(art) { easelKeepBefore(); lessonStop(); easelPaper = Paint.paperOf(art); easelStrokes = Paint.strokesOf(art); easelMoves = Paint.movesOf(easelStrokes); easelSpent = Paint.effort(art); easelUndone = []; easelDrop(); easelNote = ""; studio.turned = false }

    // --- the desk's right computer: the node ---------------------------------------------------------
    // What this machine is doing for the Shelf, from the app's own figures and its own log: nothing here
    // is made up, and what the app does not measure (who is reading, how much was served) is not shown.
    readonly property real heldBytes: { let n = 0; for (const w of mine) n += Number(w && w.size) || 0; return n }
    readonly property real listedBytes: { let n = 0; for (const w of others) n += Number(w && w.size) || 0; return n }
    readonly property var logRows: live && lib && lib.syncLogRows ? lib.syncLogRows
        : [{ id: 1, text: "17:58:02  Logos Storage is running.", details: "" }, { id: 2, text: "18:01:40  Listening for books. Waiting until Connected, then asking Store.", details: "" },
           { id: 3, text: "18:01:44  Connected. Asking Store for the book list.", details: "" }, { id: 4, text: "18:01:45  Store answered with 12 messages (512 ms).", details: "" },
           { id: 5, text: "18:03:10  Shared the shelf list: 3 of yours, 0 from others.", details: "Books sent (3):\n  yours   Leviathan\n  yours   Meditations\n  yours   Utopia" },
           { id: 6, text: "18:04:21  Listening for book requests.", details: "" }]
    property int logOpen: -1                // the log line whose details are shown
    function shortId(t) { t = String(t || ""); return t.length > 16 ? t.slice(0, 8) + "…" + t.slice(-6) : t }
    function peersWord(c) { return c === "Connected" ? "connected" : c === "PartiallyConnected" ? "few peers" : c === "Disconnected" ? "no peers" : String(c) }
    function stateWord(st) { return st === "running" ? "running" : st === "starting" ? "starting" : st === "down" ? "not running" : "unknown" }
    // the desk's second computer: a search of both shelves
    property string findText: ""
    readonly property var found: {
        const q = findText.trim().toLowerCase(), out = []
        if (!q) return out
        for (const w of others.concat(mine)) if (w && ((w.title || "") + " " + (w.author || "") + " " + (w.name || "")).toLowerCase().indexOf(q) >= 0) out.push(w)
        return out
    }
    // one of the app's own windows is open over the room (the reader, a form, the dashboard): the room waits
    readonly property bool covered: live && !!(shelf.adding || shelf.reading || shelf.listening || shelf.editingWork || shelf.stoppingWork || shelf.choosingWork || shelf.dashboardOpen)
    // Something of the Shelf opened over the room (a dialog): if the keys are still with the
    // room, they go to the Shelf, so Esc closes what is on top. They come back when it closes.
    onCoveredChanged: { letGo(); if (!covered && visible) forceActiveFocus(); else if (covered && activeFocus && shelf && typeof shelf.forceActiveFocus === "function") shelf.forceActiveFocus() }
    property alias look: looker          // the mouse look, for the Shelf's tests
    function byTitle(pattern) { for (const w of others.concat(mine)) if (w && pattern.test(w.title || "")) return w; return null }
    Connections { target: root.shelf; ignoreUnknownSignals: true; function onNoticeChanged() { if (root.shelf.notice && !/^Removed /.test(root.shelf.notice)) root.say(root.shelf.notice) } }
    readonly property var whereNames: ({ chair: "corner", delivery: "hatch", cat: "bagira", mine: "your-shelf", yours: "reading-shelf", pc: "get-books", node: "system", canvases: "art", walkman: "audiobooks", artwork: "share-your-art", easel: "art" })
    readonly property var placeNames: ({ door: "doorway", shelves: "shelves", desk: "desk", chair: "corner", hatch: "hatch", easel: "art", darts: "dartboard" })

    // --- where you are ---------------------------------------------------------------------
    property var me: Logic.newPlayer()
    property real px: me.x
    property real py: me.y
    property real pz: me.z
    property real yaw: me.yaw
    property real pitch: me.pitch
    property string mode: "intro"       // intro, menu (buttons), roam (you walk)
    property string at: "door"          // the menu spot you're at or walking to
    readonly property bool narrow: width < 1240      // the bottom line says less, so its two halves never meet
    property string panel: ""           // which panels are open
    // The cards you came through to this one. Esc and E go back one, not out of them all: "Ask for a book"
    // opened from the bookcases' card closes back to the bookcases. (CLOSE × closes the lot.)
    // The card says so itself: BACK stands beside its CLOSE while there is a card to go back to (Back), and Esc
    // does what that corner says, BACK where it stands and CLOSE where it does not. One thing comes before both:
    // a book that lies over its shelf's list (a narrow card) is put down first, by Esc as by the line over it.
    property var panelTrail: []
    property string panelWas: ""
    property bool panelBack: false
    readonly property bool escBack: panelTrail.length > 0 || (!!shelfUp && shelfUp.overList)      // what Esc is called just now: back, or close
    function backCard() {               // to the card you came through; false where there is none
        if (!panelTrail.length) return false
        const t = panelTrail.slice(), to = t.pop()
        panelTrail = t
        if (to === panel) return true
        panelBack = true; panel = to
        return true
    }
    // A card is closed and nothing is under it: you are free to go. At a place the menu took you to you stand on your own feet
    // now, and W A S D walk; in the still view, where nobody walks, it is the doorway again.
    function setFree() {
        if (panel || mode !== "menu" || at === "door") return
        if (still) go("door"); else { setMode("roam"); forceActiveFocus() }
    }
    function shut() { panel = ""; setFree() }
    function closeCard() {
        if (panel === "studio" && studio.backOut()) return
        if (panel === "darts" && darts.boardOpen) { darts.boardOpen = false; root.forceActiveFocus(); return }
        if (shelfUp && shelfUp.backToList()) return
        if (!backCard()) shut()
    }
    property var aimed: null            // [name, id] under the crosshair
    property var glide: null
    property var held: ({})
    property real clock: 0              // the moment the room is drawn for
    property bool lively: true          // something in the view moves by the clock alone
    property real now: 0                // time passing
    property var seen: [0, 0, 0, 0, 0, 0, 0, 0]   // the view the room was last drawn from
    property int draws: 0               // how often the room has been drawn (for the test tools)
    onClockChanged: draws++
    property real frameMs: 16.7         // smoothed, for the test tools and the render scale
    // Standing still the room is drawn sharp. While the view moves it is drawn with fewer pixels: Basecamp
    // waits for every picture before it hears the mouse again, so a slow one is felt at once. When moving
    // pictures take too long on average the moving view gets coarser, and that is remembered. After a good
    // while of quick ones it is tried finer again, less often each time that turns out too much.
    // (On average, not picture by picture: the host hands pictures over a few ms early or late in turn,
    // most of all inside Basecamp. Counting single late ones took the view to its coarsest for nothing.)
    readonly property bool dense: Screen.devicePixelRatio > 1.5
    property real renderScale: 1.0
    property real movingScale: dense ? 0.55 : 1.0       // what this machine manages while the view moves
    readonly property real leastScale: dense ? 0.4 : 0.5
    property real movingMs: 16.7        // what a moving picture takes, averaged over about the last half second of movement
    property real smoothFor: 0          // seconds of movement since the last change
    property real patience: 4
    property real awakeFor: 0           // seconds since the room came up: while everything is still loading, a late picture says nothing about this machine
    property real stillFor: 0
    property int movedFor: 0            // pictures since you began to move
    property real stillMs: 0            // the time one sharp picture takes
    // At the easel, once you sit and the view has come to rest, the picture of the room behind the studio stands still:
    // drawing it once costs many times what a stroke of the brush does, and the stroke would wait for it.
    property real restedFor: 0          // seconds behind a card that covers the room, with the view at rest
    readonly property bool cardOver: ["studio", "desk", "collection", "shelves", "mine", "yours", "chair", "walkman", "wiki", "pc", "node", "requests"].indexOf(panel) >= 0     // (a card as large as the window: nothing behind it shows enough to be drawn 20 times a second)
    property bool roomHeld: false
    property real fade: 0

    function sync() { px = me.x; py = me.y; pz = me.z; yaw = me.yaw; pitch = me.pitch; if (mode === "roam" && !panel) inFist() }
    // What lies in your fist is where the fist is, at once. The view can turn between two steps of the room (the mouse),
    // and a thing left where the fist was a moment ago trails behind the hand: her ball, the wool, a treat.
    function inFist() {
        if (dunk === 1 || dunk === 2) { hoop.carried = hand().at; hoop.place() }
        else if (play === 3 && tossT < tossLen * 0.52) { const h = hand(); ball.x = h.at[0]; ball.y = Math.max(0.05, h.at[1]); ball.z = h.at[2]; showWool() }
        else if (meal === 1 && tossT < tossLen * 0.52) { const h = hand(); bit.x = h.at[0]; bit.y = h.at[1]; bit.z = h.at[2]; treatAt = Qt.vector4d(bit.x, bit.y, bit.z, 1) }
    }
    // --- sitting down ----------------------------------------------------------------------------
    // Three seats: the chair at the easel, the armchair, the chair at the desk. You sit to paint, to read or
    // listen, and to use the computer; your eyes come down and turn to the work. A step in any direction
    // stands you up again.
    property string seat: ""                // where you are sitting ("" on your feet)
    property real sit: 0                    // how far your eyes have come down, in metres
    // The desk's chair stands at the desk. Sit down at the computer and it rolls out for you; get up and it goes
    // back to its place.
    readonly property bool atDesk: seat === "desk" || (!!glide && glide.seat === "desk")
    property real chairOut: atDesk ? 1 : 0
    Behavior on chairOut { NumberAnimation { duration: 560; easing.type: Easing.InOutCubic } }
    onChairOutChanged: Logic.setDeskChair(chairOut)
    function sitAt(name, then, listen) {
        const s = Logic.SEATS[name]
        if (!s || still) { if (then) then(); return }
        const look = listen ? s.listen : null
        if (seat === name && !glide && !look) { if (then) then(); return }
        if (glide && glide.seat === name) return                        // (already on your way to it)
        if (touring && kitty.place && Logic.CAT_PLACES[kitty.place].seat === name) { say("Bagira is sitting there. It is yours when she has finished talking."); return }
        if (seat !== name && offLap(() => sitAt(name, then, listen))) return
        held = ({})
        const g = Logic.glideToSeat(me, s, Date.now(), look)
        if (kitty.place && Logic.CAT_PLACES[kitty.place].seat === name) { g.dur += 900; g.turn += 900; kitty.hurry = true }      // (she is on it: you stand before it a moment, and she gets off)
        g.seat = name; g.then = then || null
        if (seat !== name) seat = ""
        glide = g
    }
    function seatNow(name, listen) {        // at once: for when the view is about to be covered anyway
        if (still) return
        const s = Logic.SEATS[name], look = listen && s.listen ? s.listen : s
        glide = null; held = ({})
        me.x = s.x; me.z = s.z; me.yaw = look.yaw; me.pitch = look.pitch; me.vx = me.vz = 0
        seat = name; sit = s.drop; sync()
    }
    // With Bagira in your lap you do not get up through her: she jumps down first, and you follow once she is clear of you.
    // Says whether you have to wait; `then` is what you were about to do.
    property var upThen: null
    property real upWait: 0
    function offLap(then) {
        if (upThen) { upThen = then; return true }
        if (seat !== "desk" || kitty.place !== "lap" || still) return false
        if (kitty.mode === "rest" && !Logic.catSend(kitty, "desk0", me)) return false
        kitty.hurry = true; kitty.lapIn = 12; upThen = then; upWait = 0
        if (petT < petLen) petT = petLen
        return true
    }
    function offLapStep(dt) {
        upWait += dt
        if (kitty.place === "lap" && kitty.x > -0.86 && upWait < 2.2) return
        const then = upThen; upThen = null; then()
    }
    function standUp(then) { const s = Logic.SEATS[seat]; if (!s) return; if (offLap(() => standUp(then))) return; if (then) { getUp(s); glide.then = then } else getUp(s) }
    function getUp(s) { seat = ""; glide = Logic.glideUp(me, s, Date.now()) }
    property var leftAt: null           // where you stood when you went to the menu: "Walk around" puts you back there
    function setMode(m) {
        if (m === "menu" && mode === "roam" && !seat) leftAt = { x: me.x, z: me.z, yaw: me.yaw, pitch: me.pitch }
        if (m === "roam" && mode !== "roam") { inFor = 0; offTold = false }
        offStage = 0
        mode = m; glide = null; panel = ""
        if (m === "roam") at = ""
        held = ({})
    }
    function go(name) {
        if (still && name === "roam" && inWindow) { outside.open(); return }
        if (still && name === "roam" && cardless()) { wantRoom(name); return }
        if (still && name === "roam") { if (at !== "door" || panel) go("door"); wantRoom("roam"); return }        // (from a page: that closes first, as the room does not come while one is open)
        if (name === "roam") {
            const back = mode === "menu" && at === "door" ? leftAt : null
            setMode(mode === "roam" ? "menu" : "roam")
            if (mode === "menu") go("door")
            else if (back) { me.x = back.x; me.z = back.z; me.yaw = back.yaw; me.pitch = back.pitch }
            return
        }
        const sinking = glide && glide.via && glide.seat && glide.sitK > 0 ? Logic.SEATS[glide.seat].up : null      // half way down into a seat: out by its front, as when you get up
        if (still && Logic.SPOTS[name].full) return
        if (name === "hoop") { if (mode !== "roam") go("roam"); tryHoop(); return }      // (you walk to the ball, on your own feet)
        if (mode !== "menu") setMode("menu")
        if (offLap(() => go(name))) { panel = ""; return }
        panel = ""; at = name
        if (still) { panel = Logic.SPOTS[name].show || ""; return }   // (the picture stays, its card opens)
        if (name !== "door") leftAt = null                            // (you chose a place: you walk on from there)
        if (name === "darts") { toGame(name); return }
        const s = name !== "desk" ? Logic.SEATS[name] : null        // the desk's place is a look at all of it, standing
        if (s && seat === name && !glide) { panel = Logic.SPOTS[name].show; return }
        const up = seat ? Logic.SEATS[seat].up : sinking
        seat = ""
        if (s) { const g = Logic.glideToSeat(me, s, Date.now(), null); g.seat = name; g.show = Logic.SPOTS[name].show; glide = g }
        else glide = Logic.glideTo(me, name, Date.now(), up)
    }
    readonly property var takes: ({
        shelves:  { x: -2.65, y: 1.15, z0: -1.9, z1: -0.5, x0: 0, x1: 0, sx: -1.92 },
        mine:     { x: -2.65, y: 1.15, z0: 0.1, z1: 0.6, x0: 0, x1: 0, sx: -1.92 },
        delivery: { x: -1.18, y: 0.45, z: -1.50, sx: -1.18, sz: -0.62, x0: 0, x1: 0, z0: 0, z1: 0 },
        yours:    { x: 1.0, y: 0.5, z: -1.98, sx: 0.60, sz: -1.05, x0: 0, x1: 0, z0: 0, z1: 0 } })
    function use(name, there) { if (!there && mode === "roam" && !panel && (petGo || petT < petLen || goTo || touchT < touchLen || drinkT < drinkLen || tossT < tossLen || dunk)) return      // (you are on your way to something, or your hand is on it: that first)
        const walks = mode === "roam" && !panel && !there
        if (name === "privacy") { if (walks) press([-0.80, 1.33, 2.25], togglePrivacy); else togglePrivacy() }
        else if (name === "party") { if (walks) press([0.80, 1.33, 2.25], toggleParty); else toggleParty() }
        else if (name === "rakija") { if (walks) comeTo(glassAt, 0.72, [1.20, -0.02], takeGlass); else drink() } else if (name === "cat") petCat(); else if (name === "easel") sitAt("easel", () => { panel = "collection"; held = ({}) }); else if (name === "canvases") { const open = () => { panel = "collection"; held = ({}) }; if (walks) comeTo([2.12, 0.40, 1.80], 0.95, [1.42, 1.76], open); else open() }
        else if (name === "liked") { const open = () => { const p = mostLiked || newestPictures[0]; if (p) picked = artAsked = p.id; panel = "collection"; held = ({}) }; if (walks) comeTo([1.62, 1.85, 2.24], 1.25, [1.42, 1.72], open); else open() }
        else if (name === "darts") { if (walks && !still) toGame("darts"); else go("darts") }
        else if (name === "hoop") tryHoop()
        else if (name === "mixnet" || name === "weblink") say(linkSays(name), true)
        else if (name === "pc" || name === "wiki") sitAt("desk", () => { panel = name; held = ({}) })
        else if (name === "chair") sitAt("chair", () => { panel = "chair"; held = ({}) })
        else if (name === "walkman") sitAt("chair", () => { panel = "walkman"; held = ({}) }, true)
        else if (walks && takes[name]) {                              // looking works from afar; what you take things from, you walk up to
            const t = takes[name], z = Math.max(t.z0, Math.min(t.z1, me.z)), x = Math.max(t.x0, Math.min(t.x1, me.x))
            comeTo([t.x === undefined ? x : t.x, t.y, t.z === undefined ? z : t.z], 1.10, [t.sx === undefined ? x : t.sx, t.sz === undefined ? z : t.sz], () => { panel = name; held = ({}); if (name === "yours") tableScreen.tab = "reading" })
        }
        else if (name) { panel = name; held = ({}); if (name === "yours") tableScreen.tab = "reading" } }      // (the small bookcase holds the Reading Shelf)
    // the studio: at the easel to paint, or turned to the pictures you kept (the canvases by the wall)
    function openStudio(pictures) {
        panel = "studio"; held = ({})
        if (!easelStrokes.length && !lesson) easelPaper = Paint.WHITE              // (nothing on it yet: a fresh white sheet, not the paper tried out last time)
        if (!pictures && seat !== "easel" && !(glide && glide.seat === "easel")) sitAt("easel")
        studio.turned = !!pictures; studio.open = ""
        if (pictures && myPictures.length && !pickedPicture) picked = myPictures[0].id
    }
    onPanelChanged: {
        if (panel) { spend(); me.vx = me.vz = 0 }
        const back = panelBack
        if (panelBack) panelBack = false
        else if (!panel) panelTrail = []
        else if (panelWas) { const i = panelTrail.indexOf(panel); panelTrail = i >= 0 ? panelTrail.slice(0, i) : panelTrail.concat([panelWas]) }   // a card opened from a card
        panelWas = panel
        if (panel === "delivery") arrivals = arrivals.filter((a) => a.offer)            // you are at the hatch: you see what lies in it
        if (panel === "walkman") radioTease()               // you are at the cassette player: she has something to say about that
        if (still && !panel) at = "door"
        if (!panel || back) root.forceActiveFocus()        // typing in a card took the keys: give them back (a card you go back to must hear Esc too)
        else if ((panel === "pc" || panel === "wiki") && seat !== "desk" && !(glide && glide.seat === "desk")) sitAt("desk")        // however the computer was opened, you sit down to it
        else if (panel === "darts" && !still && !glide && !inPlace("darts")) toGame("darts")                               // and the darts are thrown from their line
        if (panel === "collection" && lessonsAsked && Date.now() - lessonsAsked < 20000) Qt.callLater(function () { if (panel === "collection") { openStudio(false); studio.open = "learn" } })      // (the lessons were asked for at the doorway: you are at the easel now, and sit down to them)
        if (panel) lessonsAsked = 0
    }

    // --- keys ----------------------------------------------------------------------------------
    function keyName(k) {
        switch (k) {
        case Qt.Key_W: case Qt.Key_Up: return "fwd"
        case Qt.Key_S: case Qt.Key_Down: return "back"
        case Qt.Key_A: return "left"
        case Qt.Key_D: return "right"
        case Qt.Key_Left: return "turnL"
        case Qt.Key_Right: return "turnR"
        case Qt.Key_Shift: return "slow"
        }
        return ""
    }
    Keys.onPressed: (e) => { beat(e); keysReal = true; lentOver(e.key); key(e) }
    // A key you hold repeats, until it comes up or another key is touched. If the repeats end and neither was heard, the
    // host has lost the release: the key is let go here, or you would walk on for ever.
    property string beatKey: ""         // the key whose repeats are being heard
    property real beatGap: 0            // seconds of drawn time since the last one
    property real beatEvery: 0          // and between the two before
    function beat(e) {
        const name = e.isAutoRepeat ? keyName(e.key) : ""
        beatEvery = name && name === beatKey ? beatGap : 0
        beatKey = name; beatGap = 0
    }
    // Setting off to a thing, or a card that opens, uses up the walking keys that are down: they are let go, and as long as
    // the same press goes on (whether its repeats are marked as repeats or not: not every host marks them) it does nothing
    // more. Else it would call the walk off half way, and you would walk on against the bookcase, or on behind its card.
    property var spent: ({})            // key: when it was last heard since then
    function spend() {
        for (const k of ["fwd", "back", "left", "right"]) if (held[k]) spent[k] = Date.now()
        held = held.wool ? { wool: true } : ({})
    }
    function isSpent(k) {
        if (!spent[k]) return false
        if (Date.now() - spent[k] > 700) { spent[k] = 0; return false }
        spent[k] = Date.now()
        return true
    }
    function beatStep(dt) {
        if (!beatKey) return
        beatGap += dt
        if (beatGap > Math.max(1.2, beatEvery * 4)) { held[beatKey] = false; beatKey = "" }
    }
    function key(e, late) {
        idleT = 0
        if (doorIdle.running) doorIdle.restart()
        if (getAsk) { e.accepted = true; if (e.key === Qt.Key_Escape && !e.isAutoRepeat) get3d.leave(); return }
        if (fetchAsk) { e.accepted = true; if (e.key === Qt.Key_Escape && !e.isAutoRepeat) fetchAsk = null; return }
        if ((arrivalCard.shown || footLine.book) && !e.isAutoRepeat && !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {      // a book has come, and the card or the line at the foot says so: Y takes you to it, N leaves it there
            if (e.key === Qt.Key_Y || (e.text || "").toLowerCase() === "y") { e.accepted = true; answerArrival(true); return }
            if (e.key === Qt.Key_N || (e.text || "").toLowerCase() === "n") { e.accepted = true; answerArrival(false); return }
        }
        if (viewKey(e)) { e.accepted = true; return }
        if (dunk === 1 && mode === "roam" && !panel && !e.isAutoRepeat && !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {      // the ball is in your hand: a mark's number, and you walk to it
            const n = ["1", "2", "3"].indexOf(e.text || "")
            if (n >= 0) { e.accepted = true; dunkAt(dunkMarks[n].how); return }
        }
        if (!late && bookTyping(e)) { e.accepted = true; return }
        if (panel === "darts" && darts.key(e) || panel === "hoop" && hoop.key(e)) { e.accepted = true; return }
        if (panel === "studio" && studio.key(e)) { e.accepted = true; return }        // at the easel the letters are the tools
        if (!e.isAutoRepeat && door.shown && !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {       // the doorway's menu: the keys written beside Bagira
            if (e.key === Qt.Key_G || (e.text || "").toLowerCase() === "g") { e.accepted = true; woolFromDoor(); return }
            if (e.key === Qt.Key_T || (e.text || "").toLowerCase() === "t") { e.accepted = true; tourFromDoor(); return }
            if (e.key === Qt.Key_B || (e.text || "").toLowerCase() === "b") { e.accepted = true; hoopFromDoor(); return }
            if (e.key === Qt.Key_L || (e.text || "").toLowerCase() === "l") { e.accepted = true; drawFromDoor(); return }
        }
        if (!e.isAutoRepeat && !panel && !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) && (e.key === Qt.Key_M || (e.text || "").toLowerCase() === "m")) { e.accepted = true; toggleMute(); return }
        if (!e.isAutoRepeat && mode === "roam" && !panel && !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {      // how fast the view turns (= is the plus key without Shift)
            if (e.key === Qt.Key_Minus || e.text === "-") { e.accepted = true; lookFaster(-1); return }
            if (e.key === Qt.Key_Plus || e.key === Qt.Key_Equal || e.text === "+" || e.text === "=") { e.accepted = true; lookFaster(1); return }
        }
        if (!e.isAutoRepeat && mode === "roam" && !panel && !glide && (e.key === Qt.Key_F || (e.text || "").toLowerCase() === "f")) { e.accepted = true; feedCat(); return }
        if (!e.isAutoRepeat && mode === "roam" && !panel && !glide && (e.key === Qt.Key_G || (e.text || "").toLowerCase() === "g")) { e.accepted = true; held.wool = !late; throwWool(); return }      // (late: the key waited for a title and is up again, so it holds nothing)
        if (!e.isAutoRepeat && mode === "roam" && !panel && aimed && aimed[0] === "cat" && (e.key === Qt.Key_T || (e.text || "").toLowerCase() === "t")) { e.accepted = true; startTour(); return }
        if (!e.isAutoRepeat && mode === "roam" && !panel && !glide && !touring && !tourWanted && !oneMore && !handBusy && (bookOffer > 0 || (aimed && aimed[0] === "cat")) && (e.key === Qt.Key_B || (e.text || "").toLowerCase() === "b")) { e.accepted = true; openFavourite(); return }
        if (dartsOffer > 0 && !e.isAutoRepeat && mode === "roam" && !panel && !glide && !oneMore && !handBusy) {      // a game? Y is yes, N is no
            const a = (e.text || "").toLowerCase()
            if (e.key === Qt.Key_Y || a === "y") { e.accepted = true; if (offerOf === "hoop") invite(); else dartsYes(); return }
            if (e.key === Qt.Key_N || a === "n") { e.accepted = true; dartsOffer = 0; return }
        }
        if (oneMore && !panel && !e.isAutoRepeat) {            // "One more?": Y (or E, as for the glass itself) is yes, N is no
            const a = (e.text || "").toLowerCase()
            if (e.key === Qt.Key_Y || a === "y" || e.key === Qt.Key_E || a === "e" || e.key === Qt.Key_Return) { e.accepted = true; answerOneMore(true); return }
            if (e.key === Qt.Key_N || a === "n") { e.accepted = true; answerOneMore(false); return }
        }
        if (!e.isAutoRepeat && mode === "roam" && !panel && (touring || tourWanted) && (guided || !(aimed && aimed[0] === "cat")) && (e.key === Qt.Key_T || (e.text || "").toLowerCase() === "t")) { e.accepted = true; stopTour(); return }
        if (shelfUp && shelfUp.key(e)) { e.accepted = true; return }                  // at a shelf the arrows go from book to book
        const k = keyName(e.key)
        if (k) { e.accepted = true; if (isSpent(k)) return; if (!e.isAutoRepeat) { held[k] = true; if (k !== "slow") { petGo = null; goTo = null; tourHand = 0 } if (guided && k !== "slow" && mode === "roam") freeRoam() } return }
        if (e.isAutoRepeat) return
        const t = (e.text || "").toLowerCase()       // some keyboards and tools send only the letter
        if ((e.key === Qt.Key_E || e.key === Qt.Key_Return || t === "e") && mode === "roam") { e.accepted = true; const had = panel !== ""; if (had) closeCard(); if (panel) return; if (tourSwitch) tourPress(); else if (!had && handOn) use(handOn) }
        else if (e.key === Qt.Key_Escape) { e.accepted = true; if (panel) closeCard(); else if (mode === "roam") go("roam"); else setFree() }
        else if ((e.key === Qt.Key_Space || t === " ") && mode === "roam" && !panel && guided && touring) { e.accepted = true; if (catLine >= 0 && catSaid !== "" && tourStage === "talk") catLineT = 999      // on the tour: her next line
                                                                                                         else if ((tourStage === "go" || tourStage === "wait") && notice === "") say("She is on her way. Space brings her next line once she talks.") }
        else if ((e.key === Qt.Key_Space || t === " ") && mode === "roam" && !panel) { e.accepted = true; if (seat) standUp(); else if (!glide && !goTo && !petGo && crouch < 0.1 && !handBusy) Logic.jump(me) }      // (not on your heels, and not with something in your hand)
        else if (t.length === 1 && t >= "1" && t <= String(placeKeys.length) && mode !== "intro"
                 && !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) { e.accepted = true; go(placeKeys[Number(t) - 1]) }
    }
    readonly property var shelfUp: othersScreen.shown ? othersScreen : mineScreen.shown ? mineScreen : tableScreen.shown ? tableScreen : null       // the shelf you stand at
    // the number keys take you to the places of the menu, by the numbers written there: 1 the doorway … 5 the pictures
    readonly property var placeKeys: ["door", "shelves", "desk", "chair", "easel"]
    // Basecamp shows an app inside a view that is only given the keyboard once it has been clicked. On the
    // doorway's menu nobody has clicked yet, so a key pressed there never reached the room. A Shortcut is heard
    // by the whole window, clicked or not: the number keys, and Esc for a card of the menu, are heard that way.
    // (Only while the room itself would have the keys: not under the reader, not while you type in a field.)
    // (A view without the keyboard has nothing in it that is active: then it counts what would be.)
    readonly property bool hasKeys: activeFocus || (focus && !focusNow)
    // (Basecamp says which tab is in front. Behind another one a view still counts as shown, and its Shortcuts would
    // take the keys of the app in front.)
    readonly property bool inFront: typeof isActiveTab === "undefined" || isActiveTab
    readonly property bool heard: visible && inFront && Window.visibility !== Window.Hidden
                                  && hasKeys && mode !== "intro" && !covered && !questioned
    // (They come before any key reaches the room itself, so they pass the number on to key(): what it means is said there
    // and nowhere else. With Bagira's ball in your hand 1 to 3 are marks on the floor, and a book's title may begin with one.)
    // One press can run a Shortcut several times: Basecamp ties itself to it again at each change of tab. All those runs
    // come before the next event, so what follows the first of them is not for us.
    property bool keyRan: false
    function keyRanOut() { keyRan = false }
    function firstRun() { if (keyRan) return false; keyRan = true; Qt.callLater(keyRanOut); return true }
    // (For a Shortcut it finds among the objects this one owns, Basecamp also gives the view the keyboard, so the key is
    // heard going up. What a Repeater makes it does not find: these and the lent keys below are made by an Instantiator.)
    Instantiator {
        model: 6
        Shortcut {
            required property int index
            objectName: "number." + (index + 1)
            sequence: String(index + 1); enabled: root.heard
            onActivated: if (root.firstRun()) root.keyLent(Qt.Key_1 + index, String(index + 1))
        }
    }
    Shortcut { sequence: "Esc"; enabled: root.heard && root.mode === "menu" && root.panel !== ""; onActivated: if (root.firstRun()) root.closeCard() }
    // The rest of the keys, until this view has been given the keyboard (a click in it, or a key that came by itself):
    // heard the same way and passed to key(). Such a key is never heard going up, so one you hold is taken as held
    // until its repeats stop, and one you tap until a repeat would have come. Only while the pointer is not over
    // something else: another app beside this one keeps its keys.
    property bool keysReal: false
    readonly property var focusNow: Window.activeFocusItem
    onFocusNowChanged: if (!focusNow) keysReal = false                 // (the keyboard went to another part of Basecamp)
    property bool pointerCame: false
    HoverHandler { id: pointerSeen; onHoveredChanged: if (hovered) root.pointerCame = true }
    PointHandler { acceptedButtons: Qt.AllButtons; onActiveChanged: if (active) root.keysReal = true }
    readonly property bool lending: visible && inFront && Window.visibility !== Window.Hidden && hasKeys && mode !== "intro" && !covered
                                    && !keysReal && (pointerSeen.hovered || !pointerCame)
    property int keyLate: 0
    Timer { id: keyUpLate; onTriggered: root.keysUp() }
    function keysUp() { keyUpLate.stop(); keyLate = 0; held = ({}) }
    // The room hears its keys itself from here on. The ones it was only lent are let go, or nobody would ever hear that
    // they came up, and you would walk on for ever. (This key, still held, goes on: its release will be heard.)
    function lentOver(k) {
        if (!keyUpLate.running) return
        keyUpLate.stop()
        const name = keyName(k), on = !!held[name]
        held = ({})
        if (name && on) held[name] = true
    }
    function keyLent(k, text) {
        const again = keyUpLate.running && keyLate === k
        key({ key: k, text: text, modifiers: Qt.NoModifier, isAutoRepeat: again, accepted: false })
        keyLate = k; keyUpLate.interval = again ? 180 : 480; keyUpLate.restart()
    }
    Instantiator {
        model: [["W", Qt.Key_W], ["A", Qt.Key_A], ["S", Qt.Key_S], ["D", Qt.Key_D], ["Up", Qt.Key_Up], ["Down", Qt.Key_Down], ["Left", Qt.Key_Left], ["Right", Qt.Key_Right],
                ["E", Qt.Key_E], ["F", Qt.Key_F], ["G", Qt.Key_G], ["T", Qt.Key_T], ["B", Qt.Key_B], ["M", Qt.Key_M], ["V", Qt.Key_V], ["Y", Qt.Key_Y], ["N", Qt.Key_N], ["Space", Qt.Key_Space], ["Return", Qt.Key_Return],
                ["L", Qt.Key_L], ["-", Qt.Key_Minus], ["+", Qt.Key_Plus], ["=", Qt.Key_Equal],          // her lessons from the doorway, and how fast you look around
                ["Home", Qt.Key_Home], ["End", Qt.Key_End], ["Esc", Qt.Key_Escape]]
        Shortcut {
            required property var modelData
            readonly property string name: modelData[0]
            readonly property bool on: enabled                     // the window hears this key for the room right now
            objectName: "lent." + name
            sequence: name
            // (one key, one Shortcut: Qt gives a key that two of them ask for to neither. The menu has its own for these.)
            enabled: root.lending && !(name === "Esc" && root.heard && root.mode === "menu" && root.panel !== "")
                     && !(door.shown && root.heard && ["Up", "Down", "Return"].indexOf(name) >= 0)
            onActivated: if (root.firstRun()) root.keyLent(modelData[1], name.length === 1 ? name.toLowerCase() : "")
        }
    }
    Keys.onReleased: (e) => { if (!e.isAutoRepeat) beat(e); if (panel === "darts" && darts.keyUp(e) || panel === "hoop" && hoop.keyUp(e)) { e.accepted = true; return } keysReal = true; if (!e.isAutoRepeat) lentOver(e.key); const k = keyName(e.key); if (k && !e.isAutoRepeat) { held[k] = false; spent[k] = 0; e.accepted = true } if (!e.isAutoRepeat && (e.key === Qt.Key_G || (e.text || "").toLowerCase() === "g")) held.wool = false }
    // a key let go while the room can't hear it (another tab, another app) must not keep you turning or walking
    function letGo() { darts.letGo(); hoop.letGo(); held = ({}); looker.dragging = false; looker.gone() }
    onActiveFocusChanged: if (!activeFocus) letGo()
    onInFrontChanged: if (!inFront) { letGo(); keysReal = false; doorHush() }
    property bool opened: false          // the room has been drawn and shown
    onVisibleChanged: { if (!visible) { letGo(); keysReal = false; pointerCame = false } else sheetsRev++ }
    // (inside Basecamp the room is drawn into a window of its own that is never "the active window":
    // there the app being the one in front is what says you are looking at it)
    property bool windowActive: Window.active || Qt.application.state === Qt.ApplicationActive      // (a test sets it: nothing it opens is ever in front)
    onWindowActiveChanged: if (!windowActive) letGo()

    // --- every frame -------------------------------------------------------------------------------
    FrameAnimation {
        id: ticker
        running: root.visible && root.inFront && !root.covered && root.drawing
        onTriggered: {
            // (three times, and coarse until it is up: a busy graphics card can drop the first large one)
            if (root.still) { if (!root.loaded || !root.wanted) root.behind = root.draws; else if (root.draws - root.behind >= 3 && !root.panel) root.roomDrawn() }
            else if (!root.opened) {                                                                 // (whatever you press meanwhile: the opening words always go)
                if (root.bootFrames < 3) { root.bootFrames += 1; if (root.bootFrames === 3) root.askWarm() }      // the opening words are on the screen
                else if (root.loaded && root.warm && ++root.litFrames >= 4) {                                // and now the room has been drawn
                    root.opened = true; fadeIn.start()
                    if (root.mode === "intro") root.setMode("menu")
                }
            }
            root.step(Math.min(0.05, frameTime))
        }
    }
    // The cat: where she is and how she holds herself, as the shader is told it (see logic.mjs).
    property var kitty: Logic.newCat("back")     // (you come in, and she lies along the back of the armchair)
    property real catAside: 0
    property vector4d catAt: Qt.vector4d(0, -9, 0, 0)
    property bool festive: Logic.hatDay(new Date())      // she has her Christmas hat on, in the room and in her portrait; looked at again each minute, for a room left open over the last night
    Timer { interval: 60000; repeat: true; running: root.festive; onTriggered: root.festive = Logic.hatDay(new Date()) }
    property var catB: Array(12).fill(Qt.matrix4x4())       // her bones, four fours to each (see catBones)
    // After the fifth rakija the cat turns out to speak English, and rather well. While she talks the view
    // turns to her and stays on her; when she has finished it is yours again.
    property int rakijas: 0             // glasses since you came in
    // Bagira. After the fifth rakija she talks: one of several speeches, never the one she gave last, and
    // an aside for every glass after that. They are the funny ones. Once she has started talking she also
    // answers a stroke, and then it is about the books: she has read every one on both shelves. {book} is
    // a title that is really there, when the Shelf has any.
    readonly property var catFlows: [
        ["Five. I was counting, in case you were not.",
         "Yes, I talk. You have had five rakijas, so let us not make it strange.",
         "I have watched you walk into that table twice. I said nothing. I am saying it now.",
         "My name is Bagira. You may go on calling me “pspsps”; I will go on ignoring it.",
         "Now put the glass down and scratch behind my ear. We never spoke."],
        ["The fifth. I had you down for four.",
         "Do not look at the bottle, it will not explain me. I have always talked. It was mostly about dinner, and you said “how sweet”.",
         "I sleep on top of the bookcase. It is warm, and I can see the top of your head. We should discuss that.",
         "You pour for two glasses and drink from one. I sniffed the other. Whoever it is for, they are late.",
         "Go and sit down before the floor does it for you."],
        ["Živeli, as you people say. I do not drink. Somebody here has to stay sharp.",
         "Five glasses, and you are talking to the cat. At six the cat starts to make sense.",
         "I knocked nothing off the desk today. I want that written down somewhere nobody can delete it.",
         "The hatch under the desk lights its lamp when a book comes. I have not once been fed through it. A design flaw.",
         "Tell them the cat talked. You smell of plums. See how far you get."],
        ["You are swaying. Or the room is. One of you should stop.",
         "I am Bagira. I keep this room. You only pay for the lamps.",
         "The privacy switch by the door covers how you fetch a book, not how you drink. That part I keep to myself.",
         "I have nine lives and I would not spend one of them on a sixth rakija.",
         "Now: chin, left side, slowly. You know the place."],
        ["Five? The last one who got to five tried to teach me to shake hands.",
         "Yes, the cat talks. The cat also keeps a list, and your singing is on it.",
         "I have seen what gets painted on that easel. I have seen worse. I have also seen a hairball.",
         "The mirror ball is mine, by the way. Switch it on, and I hunt every one of those little lights.",
         "Sit down and read something. Not aloud, please. You do the voices."],
        ["Since you are listening: there is a mouse. White, small, answers to Snowflake. He lives in the wall, between the last bookcase and my bowls.",
         "I catch him almost every time. When I do not, I was being polite.",
         "I always let him go. If I ate him, who would I catch tomorrow?",
         "He only comes out for the crumbs. They are your crumbs. I am not blaming anybody.",
         "He has never said a word to me. I put it down to respect."]
    ]
    // The tape deck does not play: the Shelf carries no audiobooks yet, and its card says so plainly. Bagira has
    // her own account of what happened to it, and of whose doing it was. One of the four each time you go to it, never
    // the one she gave last.
    readonly property var radioJibes: [
        "The tape deck is dead. Somebody spilled rakija into it. I name no names. I also do not drink.",
        "You gave the tape deck a rakija, and it has not said a word since. You could learn from it.",
        "Audiobooks? Not today. The tape deck drank your rakija and is sleeping it off. You should do the same.",
        "Rakija goes in the glass. The glass goes in you. Nothing goes in the tape deck. You had one rule."
    ]
    property int radioJibe: -1
    property real radioRest: 0          // seconds until she will say it again (turning the card's tabs to and fro is not asking her twice)
    function radioTease() {
        if (mode !== "roam" || quiet || touring || filming || catLine >= 0 || play === 4 || radioRest > 0) return        // (she is not seen, or is busy: then she lets it pass)
        radioRest = 20
        let i = Math.floor(Math.random() * (radioJibe < 0 ? radioJibes.length : radioJibes.length - 1))
        if (radioJibe >= 0 && i >= radioJibe) i += 1
        radioJibe = i
        catTalks([radioJibes[i]], true)
    }
    readonly property var catAsides: [
        "Six. Bold. The bottle does not run out, you know. You do.",
        "I eat moths, and even I would stop here.",
        "Try reading. If there are two of every page, read the left one.",
        "If you tell anyone I talk, I will simply meow at them.",
        "Another? My cousin once ate a whole candle. I am reminded of her.",
        "You have just wished the lamp a good evening. I thought you should know.",
        "I would fetch you water, but fetching is beneath me, and the tap is above me.",
        "Keep going and I get the armchair for the night. So, please, keep going."
    ]
    readonly property var catBookLines: [
        "“{book}”? I read it from the top of the bookcase, over a shoulder. It holds up.",
        "Every book on the Parallel Shelf was put there by a reader. There is no head office that could shut it. I looked for one, to complain about the food.",
        "I have rubbed my chin on “{book}”, so it is mine now. You may still read it.",
        "Fetch a book directly and keep it, and you carry it for the others. I explained it to the mouse, and he had it at once.",
        "Keep a book you fetched directly and your machine passes it on, in plain sight. Fetch it through the mixnet and it does not. I lay on the machine and watched.",
        "Ask me about “{book}” when you are sober. I will not answer, but ask.",
        "A book comes down the hatch in pieces from whoever holds it, and it must match its own fingerprint or it is not the book. I check it again by sitting on it.",
        "Put what you mean to read on your Reading Shelf, by the chair. I sleep next to it, and I know which ones you have not opened."
    ]
    property int catFlowLast: -1
    property int catLineLast: -1
    function catBook() {
        const all = (mine || []).concat(stillHeld(others || [])).filter((w) => w && w.title)
        const fall = ["Leviathan", "Meditations", "A Cypherpunk's Manifesto"]
        return all.length ? all[Math.floor(Math.random() * all.length)].title : fall[Math.floor(Math.random() * fall.length)]
    }
    function catFlow() {
        let n = Math.floor(Math.random() * catFlows.length)
        if (n === catFlowLast) n = (n + 1) % catFlows.length
        catFlowLast = n
        return catFlows[n]
    }
    function catBookLine() {
        let n = Math.floor(Math.random() * catBookLines.length)
        if (n === catLineLast) n = (n + 1) % catBookLines.length
        catLineLast = n
        return herWith(catBookLines[n], "{book}", catBook())
    }
    // Books again: now and then she asks which one is your favourite, and looks whether it is here (B answers
    // her; it also works whenever you look at her). She looks in the lists this machine already has, so nobody
    // is asked and nothing is sent, and what you told her is gone when the app closes. If the book is missing
    // she says whose job that is; and if it turns up later, she has noticed.
    // She is a cat and not an advertisement: the first time after three and a half minutes in the room, then
    // every twenty, and never while you read, play, sit through her tour, or are not there.
    property string favourite: ""
    property bool favouriteMissing: false
    property real bookT: 0
    property int bookTurn: 0
    property real bookOffer: 0          // seconds left in which the key for an answer stands under her words
    readonly property var bookAsks: [
        "What is your favourite book? I will see whether we have it. Do not give me the one you say at parties.",
        "You have been staring at spines for a while. What is your favourite book? I will look for it.",
        "If this room were on fire, and I had already been carried out, which book would you go back for?",
        "My favourite book is Farewell to Westphalia. Which is yours? Tell me, and I will look for it."]
    // (hers is Farewell to Westphalia, books.mjs: you name it, and she says so; and whether it stands here)
    readonly property var bookHersYes: [
        "That is my favourite book, too. It is here, and you may stay.",
        "My favourite, and yours. It is on these shelves. Sit closer. Not that close."]
    readonly property var bookHersNo: [
        "That is my favourite book, and nobody shares it here yet. If you are free to share it, add it.",
        "My favourite. It is not on these shelves yet, and I mind. If it is yours to share, add it."]
    // about a book on the shelves that she has no line for: true of any book, and nothing about what is in it
    readonly property var bookRead: [
        "I know how it ends, and you will not get it out of me. You could try tuna.",
        "I have read it twice, once awake. Your turn.",
        "Most books I forget by dinner. This one I remembered until breakfast.",
        "I sat on this one for a week. I only sit on books that I respect.",
        "Start it tonight. I am up at three anyway, and I could use the company.",
        "I have read it in one sitting. I do everything in one sitting.",
        "One page of it deserves a good scratching. Read it, and tell me which.",
        "You keep walking past this one. I lie in front of it, so that may be why.",
        "I gave up a whole nap for this one, and I do not give up naps."
    ]
    readonly property var bookShared: [          // … that somebody else shared
        "A perfect stranger carried this in for you. I have only ever carried in half a lizard.",
        "A reader put it here and left no name. I sniffed it. A clean house, and a dog."]
    readonly property var bookOwn: [             // … that is on Your Shelf
        "It is on your own shelf, and I have read it. Have you? You looked away just now.",
        "It is your own copy. The only marks in it are from my teeth."]
    readonly property string bookNone: "I know of no book here yet. Add one that is yours to share, or give the other readers a minute to answer. Then ask me again."
    readonly property var bookNudges: [
        "Nobody orders new books for this place. I would, but I have no pockets. Add one that is yours to share.",
        "I would bet my bowl you have a book that is free to share and missing here. Prove me right.",
        "There is room left on these shelves, and I can only sleep on so much. Add one that is yours to share."]
    readonly property var bookLost: [
        "Still no “{book}” on these shelves. I am not saying anything. I am only looking at you.",
        "I looked again for “{book}”. Nothing. If it is free to share, somebody with thumbs should add it."]
    readonly property var bookCame: "“{book}” has turned up. Somebody added it. Fetch it directly and keep it, and it is easier to find. You can stop sighing now."
    readonly property var bookYes: [
        "We have it. I was hoping to say no. I had the face ready.",
        "It is here. Another reader shared it, so that makes two of you with taste.",
        "Found it. Fetch it directly and keep it, and the next one who asks me has better odds."]
    readonly property string bookQuiet: "It is on the list, but the reader who shared it has been quiet for {days} days, and a file here lapses after thirty days unless its reader's app renews it. Try it. If it comes, keep it."
    readonly property var bookYours: [
        "It is on your own shelf already. Did you want me to read it to you?",
        "You hold that one yourself. Let go of it, and I will find out."]
    readonly property var bookNo: [
        "Not here. If it is free to share, one of its readers has been holding out on us.",
        "No. There is a gap on the shelf just that wide. I have been sleeping in it.",
        "We do not have it. I could be polite about that. If it is yours to share, add it."]
    // The books that answer a line: the title itself; the title with its author; a part of a title; an author; or a
    // title written with a slip of the pen. Only the best kind of answer counts.
    function plainOf(t) { let v = String(t || ""); if (v.normalize) v = v.normalize("NFD").replace(/[\u0300-\u036f]/g, ""); return wordsOf(v.replace(/[’']/g, "")) }
    function bareOf(t) { return plainOf(t).replace(/^(?:the|a|an) (?=.)/, "") }
    function bookHits(text) {
        const plain = plainOf, bare = bareOf
        const k = bare(text), line = " " + k + " "
        if (!k) return []
        const rows = (live ? mine : mineScreen.sample).map((w) => [w, true]).concat((live ? others : othersScreen.sample).map((w) => [w, false]))
        let best = 0, out = []
        for (const [w, own] of rows) {
            if (!w) continue
            const t = bare(w.title), a = plain(w.author), T = " " + t + " ", A = " " + a + " "
            let n = 0
            if (t && t === k) n = 5
            else if (t.length >= 3 && line.indexOf(T) >= 0) {                                   // what is left of the line must be its author
                const rest = line.replace(T, " ").trim(), who = rest.replace(/^by /, "").split(" ")
                if (a ? who.every((x) => A.indexOf(" " + x + " ") >= 0) : rest.indexOf("by ") === 0) n = 4
            }
            if (!n && k.length >= 4 && T.indexOf(line) >= 0) n = 3
            if (!n && k.length >= 4 && (A.indexOf(line) >= 0 || (a.length >= 4 && line === A))) n = 2
            if (!n && best < 2 && k.length >= 6 && slips(k, t) <= (k.length >= 12 ? 2 : 1)) n = 1
            if (n > best) { best = n; out = [] }
            if (n && n === best) out.push({ work: w, own: own, author: n === 2 })
        }
        return out
    }
    function slips(a, b) {                       // letters missing, too many or wrong between two lines (3: more than matters)
        if (Math.abs(a.length - b.length) > 2) return 3
        let row = Array.from({ length: b.length + 1 }, (_, i) => i)
        for (let i = 1; i <= a.length; i++) {
            const next = [i]; let least = i
            for (let j = 1; j <= b.length; j++) { next[j] = Math.min(row[j] + 1, next[j - 1] + 1, row[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1)); least = Math.min(least, next[j]) }
            if (least > 2) return 3
            row = next
        }
        return row[b.length]
    }
    function bookStep(dt) {
        if (radioRest > 0) radioRest = Math.max(0, radioRest - dt)
        if (dartsOffer > 0) dartsOffer = panel || glide || touring || tourWanted || play || meal || catWant || oneMore ? 0 : Math.max(0, dartsOffer - dt)
        if (bookOffer > 0) bookOffer = panel || touring || tourWanted || play || meal || catWant ? 0 : Math.max(0, bookOffer - dt)      // (something else has begun: her question can wait)
        if (mode !== "roam" || panel || glide || touring || tourWanted || quiet || catWant || meal || play || hunt || party || offStage || oneMore || filming || handBusy || petGo || goTo || catLine >= 0 || idleT > 45 || dizzyT < 3 || notice !== "" || now - pettedAt < petLen + 5) return      // (nor on top of something you are just being told)
        if (hoopStep(dt)) return
        bookT += dt
        if (bookT < (bookTurn ? 1200 : 210) || kitty.mode !== "rest") return
        bookT = 0; bookTurn += 1; catTalks_ -= 1                                // (a question about you is no story: she wants nothing for it)
        if (bookTurn % 2 === 0 && tellTip()) return
        if (bookTurn % 6 === 3) { dartsOffer = 45; offerOf = "darts"; catTalks([catPick(dartsAsks)], true); return }      // (first when you have been here three quarters of an hour, and then every two hours)
        if (favourite !== "") {
            const here = bookHits(favourite).length > 0
            if (favouriteMissing && here) { favouriteMissing = false; catTalks([herWith(bookCame, "{book}", favourite)], true) }
            else catTalks([favouriteMissing ? herWith(catPick(bookLost), "{book}", favourite) : catPick(bookNudges)], true)
        }
        else if (bookTurn % 4 === 1) { bookOffer = 45; tip = null; catTalks([catPick(bookAsks)], true) }
        else catTalks([live && lib && lib.storageState === "running" && !mine.length ? "Your Shelf is empty. I have slept in fuller boxes. Put a book on it that is yours to share." : catPick(bookNudges)], true)
    }
    // A book she has read and thinks you should, off the shelves in this room: yours and everybody else's, nothing that
    // is not here. For some she has a line of her own (books.mjs); of all others she says only what is true of any
    // book, since she has read them all and gives nothing away. Not the same one twice before she has named the rest.
    property var tip: null              // { title, author, words, work, own } while her recommendation stands
    property var tipsTold: []
    property int strokes: 0
    property string petTip: ""          // what she says once your hand is off her: "tip" a recommendation, "line" one of her book lines
    // She does not send you after a book that is gone. Logos Storage deletes a file after thirty days; a Shelf that is
    // open puts its own in again when they are twenty days old, and says so by sending its list. So a book whose reader
    // was heard in the last ten days is there; one whose reader has been silent for thirty has run out, and she leaves
    // it alone. In between, or when nobody can tell, she names it only if there is no better one. (All of it from what
    // this machine has heard anyway: she asks nobody, so nobody learns what she looked at.)
    readonly property int heldSure: 10
    readonly property int heldLost: 30
    function quietDays(w) { const q = lib && typeof lib.quietFor === "function" && w ? lib.quietFor(w.cid) : -1; return q < 0 ? -1 : q / 86400000 }
    function stillHeld(list) {
        if (!live) return list
        const days = list.map(quietDays), sure = list.filter((w, i) => days[i] >= 0 && days[i] <= heldSure)
        return sure.length ? sure : list.filter((w, i) => days[i] < heldLost)
    }
    function nextTip(ask) {             // ask: only whether there is one
        // (a book is one of hers by its title, or its title and a subtitle, and its author; without an author by a title that is not a common word)
        const known = Read.BOOKS.map((b) => ({ title: b[0], author: b[1], words: b[2], names: [b[0]].concat(b.slice(3)).map(bareOf), who: plainOf(b[1]).split(" ").filter((x) => x.length > 3) })), all = []
        const hers = (w, t) => {
            const T = bareOf(t), A = " " + plainOf(w.author) + " "
            return known.find((b) => b.names.some((n) => (T === n && (A.trim() ? b.who.some((x) => A.indexOf(" " + x + " ") >= 0) : n.length > 8)) || (T.indexOf(n + " ") === 0 && b.who.some((x) => A.indexOf(" " + x + " ") >= 0))))
        }
        const add = (list, own) => { for (const w of list) {
            const t = w ? String(w.title || "").trim() : ""
            if (t.length < 2 || t.length > 90 || !wordsOf(t)) continue
            const b = hers(w, t)
            all.push({ title: b ? b.title : t, author: b ? b.author : String(w.author || "").trim().slice(0, 80), words: b ? b.words : "", work: w, own: own })
        } }
        add(live ? stillHeld(others) : othersScreen.sample, false); add(live ? mine : mineScreen.sample, true)
        if (!all.length || ask) return all.length ? true : null
        let from = all.filter((b) => tipsTold.indexOf(b.title) < 0)
        if (!from.length) { tipsTold = []; from = all }
        // (her favourite first, whenever it stands here and she has not just named it)
        const dear = from.filter((b) => b.title === Read.FAVOURITE)
        const told = from.filter((b) => b.words), own = told.filter((b) => hasHers(b.words)), best = own.length ? own : told, t = dear.length ? dear[0] : catPick(best.length && Math.random() < 0.5 ? best : from)
        if (!t.words) t.words = catPick(t.own ? bookRead.concat(bookOwn, bookOwn) : bookRead.concat(bookShared))
        tipsTold = tipsTold.concat([t.title])
        return t
    }
    function tipLines(t) { return hasHers(t.words) ? ["„" + t.title + "“" + (t.author ? ". " + t.author : "") + ".", her(t.words)] : ["“" + t.title + "”" + (t.author ? ", by " + t.author : "") + ".", t.words] }
    function tellTip() { const t = nextTip(); if (!t) return false; tip = t; bookOffer = 45; bookT = 0; catTalks(tipLines(t), true); return true }
    // Whoever simply begins to write when she has asked is heard too: the card opens with it. A letter or number that does
    // something in the room waits a moment for the next one, and only then does it; W A S D walk at once.
    property string bookTyped: ""
    property var bookKey: null
    Timer { id: bookWait; interval: 400; onTriggered: { const k = root.bookKey; root.bookKey = null; root.bookTyped = ""; if (k) root.key(k, true) } }
    function bookTyping(e) {
        const c = e.text || "", l = c.toLowerCase()
        if (bookOffer <= 0 || tip || mode !== "roam" || panel || glide || handBusy || oneMore || c.length !== 1 || c < " " || l === "b" || (c === " " && !bookKey)
            || e.isAutoRepeat || e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return false
        bookTyped += c; bookWait.restart()
        if ("wasd".indexOf(l) >= 0) return false
        if (!bookKey && "efgtyn0123456789".indexOf(l) >= 0) { bookKey = { key: e.key, text: c, modifiers: e.modifiers, isAutoRepeat: false, accepted: false }; return true }
        const written = bookTyped
        bookWait.stop(); bookKey = null; bookTyped = ""
        openFavourite(); bookField.text = written; bookField.forceActiveFocus()
        return true
    }
    // B: with a recommendation of hers standing, that book; otherwise yours
    function openFavourite() {
        const t = bookOffer > 0 ? tip : null
        if (catLine >= 0) { if (t) { catLine = -1; catSaid = ""; catLines = [] } else catHush() }        // (in the middle of a recommendation she just goes on)
        bookOffer = 0; bookT = 0; held = ({}); panel = "favourite"
        if (t) showTip(t, true)
    }
    function showTip(t, said) {
        tip = t
        if (!t) { bookFound = []; bookSought = ""; bookSaid = her(bookNone); if (!quiet) catAloud(bookSaid); return }
        // (the very book she means, as long as it stands here: two can have the same title)
        const there = (live ? mine : mineScreen.sample).concat(live ? others : othersScreen.sample).indexOf(t.work) >= 0
        bookFound = there ? [{ work: t.work, own: !!t.own, author: false }] : bookHits(t.title + (t.author ? " by " + t.author : "")); bookSought = t.title; bookSaid = her(t.words)
        if (!said && !quiet) { const aloud = hasHers(t.words) ? her(t.words) : tipLines(t).join(" "); catAloud(aloud); Logic.catSpeak(kitty, lineSecs(aloud)) }
    }
    property var bookFound: []          // her answer: the books, her words, and what she looked for
    property string bookSaid: ""
    property string bookSought: ""
    function tellBook(raw) {
        tip = null
        const t = String(raw || "").replace(/\s+/g, " ").trim().slice(0, requestMax)
        bookFound = []; bookSought = ""
        if (!wordsOf(t)) bookSaid = her("Write a title first. I cannot sniff it out of you.")
        else {
            const hits = bookHits(t), none = live && !mine.length && !others.length, hers = bareOf(t).indexOf("westphalia") >= 0
            bookFound = hits; bookSought = t; favourite = t; favouriteMissing = !hits.length && !none; bookT = 0
            if (none) bookSaid = her("I have no list to look in yet: this machine has not heard from the other readers. Ask me again in a minute.")
            else if (!hits.length) bookSaid = her(catPick(hers ? bookHersNo : bookNo))
            else if (hits.length > 1 && hits[0].author) bookSaid = herWith("{n} books by that one. You will be busy. Start with the thin one.", "{n}", hits.length)
            else if (!hits.some((h) => h.own || quietDays(h.work) <= heldSure)) bookSaid = herWith(bookQuiet, "{days}", Math.floor(Math.min(...hits.map((h) => quietDays(h.work)))))
            else bookSaid = her(catPick(hers && bareOf(hits[0].work.title).indexOf("westphalia") >= 0 ? bookHersYes : hits[0].own ? bookYours : bookYes))
        }
        if (!quiet) { catAloud(bookSaid); Logic.catSpeak(kitty, lineSecs(bookSaid)) }
    }
    // Showing you round: T, with her under the middle of your view. She walks to each part of the room in
    // turn, waits there until you have come over, says what it is, and goes on to the next.
    // The tour is one story, told in her voice (the voice of her rakija speeches): a black cat named for
    // the panther of an old book, who was born in a cage and broke its lock. Each place is a piece of one
    // idea: a library nobody keeps, held by the people who read it. She goes once round the room, door wall
    // to bookcases to desk to armchair, and never back through the middle; she ends in her armchair, and
    // shows you the painting and the easel from there.
    // It is short: about a minute and a half from the menu to her last word, with nobody touching a key but
    // for the two switches. A line here is one breath, and says one thing.
    //   place: where she settles (alt: where, if you are sitting in that one). run: she runs there.
    //   hit: what her jump there sets off, and where her paw finds it.
    //   stand: where you are led to, once she has all but got to her place.
    //   ask: what she wants done before she goes on. asks: how she asks (asksOn: if it was on before she
    //   came). see: what your eyes are turned to while she waits. done, skip: a word before her first line
    //   when you did it, or did not. has: her line instead, if it was done already.
    //   checks: what she turns to and looks up at before she tells you about it; both: where the view goes meanwhile, so that
    //   she and it are both in the picture.
    //   look: what your eyes are turned to during single lines (by the line's number).
    //   A line written as a list is one of several: she does not give the same tour twice. (What she tells of
    //   how things work is never in a list: that part is true, and stays as it is.)
    readonly property var tourStops: [
        { place: "party0", run: true, hit: "party", hitAt: [0.80, 2.04], stand: [-0.25, 1.05], see: [0.80, 1.33, 2.27],
          ask: "partyOff",
          done: ["Thank you. I could hear the books complaining.", "Better. My reputation thanks you.", "Good. I had nearly caught one."],
          skip: "Fine. Read under a mirror ball, then.",
          asks: ["Ah. My request to change the music was not fulfilled. Please turn it off: press E.",
                 "I jumped up there to ask for another song. Nobody listened. Please turn it off: press E."],
          asksOn: "Party lights, in a reading room. How brave. Switch them off: press E.",
          lines: [["I am Bagira, named for a panther who broke out of a cage. You may look impressed.",
                   "I am Bagira, named for a panther who broke out of a cage. I am smaller, and better read."]] },
        { place: "switch0", stand: [-0.10, 0.65], see: [-0.80, 1.33, 2.27], checks: [-0.80, 1.33, 2.27], both: [-0.80, 0.60, 2.10],
          look: { "-1": [-0.80, 1.14, 2.25], 0: [-0.80, 1.14, 2.25] },          // (the switch, and she under it)
          ask: "privacyOn", done: ["Clever reader.", "Good. The last one licked it."], skip: "Leave it, then. It is your trail.",
          asks: "Now the switch that matters, privacy: press E.",
          has: mixnetOff ? "The switch is on already, but the mixnet is off in Logos Storage on this machine." : "Privacy is on already. Clever reader.",
          lines: [mixnetOff ? "With it on, the room would offer the Logos mixnet first: several relays, so it is hard to tell who asked. Here that is off in Logos Storage, so for now a book comes directly." : "With it on, the room offers the Logos mixnet first: several relays, so it is hard to tell who asked. I just use soft paws."] },
        { place: "cases", stand: [-1.25, 0.00], lines: [
            "The Parallel Shelf: every book other readers say they share. Nobody owns it. Fetch one directly and keep it, and you carry it for the next.",
            "A book's fingerprint is worked out from the book itself. Change one letter, and it changes. Nobody swaps a page quietly." ] },
        { place: "desk0", stand: [-0.80, -0.15], look: { 0: [-1.65, 1.22, -2.10], 1: [-1.18, 0.48, -1.50] }, lines: [
            "The desk: new books on the left, Parallel Wiki in the middle, your node on the right. The board is for requests. Mine has been up for weeks.",
            "What you send for drops into the hatch under the left one. Never fish. F throws a treat, after the tour." ] },
        { place: "seat", alt: "chair0", stand: [0.55, -0.20], look: { 1: [1.22, 1.85, -2.26], 2: [1.68, 1.22, 0.92] }, lines: [
            ["The armchair is mine. You may warm it. The list on your Reading Shelf beside it never leaves this machine.",
             "The armchair is mine. I have checked. The list on your Reading Shelf beside it never leaves this machine."],
            "The painting is Farewell to Westphalia, my favourite book: never mind the old fences, build beside them. I sit on top of them.",
            ["The easel: paint, and share it with no name on it. I will pose.",
             "The easel: paint, and share it with no name on it. If it is bad, I saw nothing."],
            ["That is the room. Nobody owns it, whatever I may have told you. The readers are the library, and you are one now.",
             "That is the room. The readers are the library: one more, and it is harder to burn. Wipe your feet, you live here now."] ] }
    ]
    // The card of the place she is telling you about: the head of the one that hangs there in the menu, and the
    // key that takes you back to it. It comes with her words, by the line's number, and is gone before they are.
    readonly property var tourShows: ({ switch0: { 0: "privacy" }, cases: { 0: "shelves" }, desk0: { 0: "desk", 1: "delivery" }, seat: { 0: "chair", 1: "painting", 2: "easel" } })
    function tourCardOf(key) {
        const n = (list, one, many) => live && list && list.length ? list.length.toLocaleString(Qt.locale("en_US"), "f", 0) + (list.length === 1 ? one : many) : ""
        return key === "privacy" ? ["By the door", "The privacy switch", "It is " + (privacy ? "on" : "off") + ". "
                    + (!privacy ? "A book is offered straight from a reader who has it: quicker, and they can see your network address."
                       : mixnetOff ? "The mixnet is switched off in Logos Storage on this machine, so for now a book comes directly."
                       : "A book is offered through several relays of the Logos mixnet first, so it is hard to tell who asked.") + " Flip it whenever you like.", "E"]
             : key === "delivery" ? ["What you sent for", "The Hatch", "What you send for comes down here and waits until you take it. The lamp on it lights when a book has arrived."
                    + (waiting > 0 ? waiting === 1 ? " 1 book is waiting now." : " " + waiting + " books are waiting now." : ""), ""]
             : key === "shelves" ? ["02  ·  The right-hand bookcases", "Parallel Shelf", (n(parallel, " book, put there by readers.", " books, put there by readers.") || "Every book other readers have told this machine they share.") + " The one in the light is the book this room was built around" + (!live ? "." : parallel.indexOf(westphalia) >= 0 && !added.some((w) => w.cid === westphalia.cid) ? ", and it stands here too." : westphalia ? ", and you share it." : ". Nobody shares it yet."), "2", true]
             : key === "desk" ? ["03  ·  Your end of the network", "The Desk", "Three computers: where new books are brought in, Parallel Wiki, and your node. The board beside them is for books you are looking for.", "3"]
             : key === "chair" ? ["04  ·  What you mean to read", "The Corner", (n(readingList, " book on your Reading Shelf.", " books on your Reading Shelf.") || "Your Reading Shelf: the books you marked for reading.") + " The list never leaves this machine. Sit down here and read. The tape deck beside you does not work yet.", "4"]
             : key === "painting" ? ["On the wall", "Farewell to Westphalia", "Jarrad Hope and Peter Ludlow. The book this room was built around.", "", true]
             : key === "easel" ? ["05  ·  Made by readers", "The Art", easelTold() + " Paint one of your own and hang it on the wall. A picture stays on this machine until you decide to share it.", "5"] : null
    }
    // What the easel's card shows: the newest pictures of the collection, and where there are not three of them yet, some of
    // those Bagira teaches; and the sentence that says which they are.
    function newestArt() { return newestPictures.filter((p) => p.art && p.art.length < 24000).slice(0, 3).map((p) => p.art) }      // (none that takes long to draw)
    function tourArtOf() {
        const out = newestArt(), from = Math.floor(Math.random() * Lessons.ALL.length)
        for (let i = 0; out.length < 3; i++) out.push(Lessons.artOf(Lessons.ALL[(from + i * 4) % Lessons.ALL.length]))
        return out
    }
    function easelTold() {
        const n = pictures.length, shown = newestArt().length
        return !shown ? "These three are from Bagira's lessons." : shown < 3 ? shown === 1 ? "The first one here was painted by a reader." : "The first two here were painted by readers." : n + " pictures hang here, painted by readers."
    }
    readonly property string tourTells: {               // which place she is telling you about just now
        const stop = touring && tourStage === "talk" && catSaid !== "" && tourAt >= 0 && tourAt < tourStops.length ? tourStops[tourAt] : null
        return stop && tourShows[stop.place] ? tourShows[stop.place][catLine - tourOff] || "" : ""
    }
    property bool touring: false
    property int tourAt: -1             // which stop (-1: none yet)
    property string tourStage: ""       // "talk", "go" (she is on her way), "wait" (she is there, you are not)
    property real tourT: 0
    function startTour() {
        if (touring || tourWanted) { stopTour(); return }
        if (catWant) { catRefuses(); return }
        if (kitty.mode !== "rest") { say("Bagira is on her way somewhere. Try her when she has settled."); return }
        if (play) endPlay("")                                           // (one thing at a time: the wool, a treat or the lights would pull her the other way)
        if (dunk) endDunk()
        if (hunt) endHunt()
        if (meal) mealDone(false)
        touring = true; kitty.tour = true; tourAt = -1; tourStage = "talk"; tourT = 0
    }
    // From the doorway's menu she leads and you are led: your eyes stay on her (or on what she is showing
    // you) and your feet follow her, slowly, from place to place.
    // Walk yourself (W A S D) and you are on your own feet, the tour going on as she waits for you; T ends it.
    property int tourWanted: 0          // 1: asked for, and waiting for her to be free
    property real tourWantedT: 0
    property bool guided: false         // she is leading you
    function tourFromDoor() {
        if (still) { wantRoom("tour"); return }
        if (touring) endTour()
        if (play) endPlay("")
        if (dunk) endDunk()
        if (hunt) endHunt()
        if (meal) mealDone(false)
        catHush(); catWant = ""; tourWanted = 1; tourWantedT = 0
        guided = true; catWatch = true; catSetYaw = null; idleT = 0
        if (mode !== "roam") go("roam")
        catVoice("trill")
        // She sets off for the first place at once, from wherever she is, by the quickest way that does not
        // go through you. (In the air, or up on something, she lands first: tourWait sends her then.)
        kitty.tour = true; kitty.fast = true
        if (Logic.catRedirect(kitty, tourStops[0].place, me)) { tourWanted = 0; touring = true; tourAt = 0; tourStage = "go"; tourT = 0; tourSee = null; tourHit = false; tourBarT = 0 }
    }
    function tourWait(dt) {
        if (mode !== "roam") { if (tourWantedT > 1) tourUnwanted(); tourWantedT += dt; return }
        tourWantedT += dt
        if (kitty.mode !== "rest" && tourWantedT < 14) return
        tourWanted = 0
        if (kitty.mode === "rest") startTour(); else tourUnwanted()
    }
    function tourUnwanted() { tourWanted = 0; guided = false; kitty.fast = false; kitty.tour = !!catWant || play > 0 || meal > 0 }      // called off before it began
    function freeRoam() {
        if (!guided) return
        guided = false
        say("You walk on your own. Bagira goes on with the tour. Stand still a moment and she leads you again. T ends the tour.")
    }
    // On your own feet in the middle of her tour, and then standing still with your hands off the keys: she
    // takes you in hand again. (Not out of a seat, and not while you are reading a card.)
    property real idleT: 0              // seconds since you last touched a key or the mouse
    function leadAgain() {
        if (guided || seat || glide || panel || goTo || mode !== "roam" || !(touring || tourWanted)) return
        guided = true; catWatch = true; catSetYaw = null
        say("Bagira leads the way. W A S D to walk on your own.")
    }
    property real tourBarT: 0           // how long you have been standing in her only way
    property var tourBarAt: null        // [x, z, seconds since]: where you stood when she last looked for a way
    function stopTour() {
        const was = touring || tourWanted > 0
        if (touring && tourHit && party) party = false                     // (it was her paw that put the lights on)
        tourWanted = 0; guided = false; kitty.fast = false
        if (touring) endTour()
        catHush(); kitty.tour = !!catWant
        if (was) say("Bagira flicks her tail. The tour is over.")
    }
    // Your feet, while she leads: to the place you stand for this stop, a moment after she sets off for hers.
    function guideStep(dt) {
        if (seat || glide) { guided = false; return }
        const stop = touring && tourAt >= 0 ? tourStops[tourAt] : null
        const apart = Math.hypot(me.x - kitty.x, me.z - kitty.z)
        const to = stop ? stop.stand : null
        // She goes first: you set off when she is all but there, so she never has to get past you. (The
        // places you stand are off the ways she walks, too.) And never into her.
        const place = stop ? tourPlace(stop) : "", hers = stop ? Logic.CAT_PLACES[place].at : null
        const there = !!stop && (kitty.mode === "rest" ? kitty.place === place : Math.hypot(kitty.x - hers[0], kitty.z - hers[2]) < 1.0)
        const nearer = !!to && Math.hypot(to[0] - kitty.x, to[1] - kitty.z) < apart            // (stepping back from her is always allowed)
        const pace = 1.3 * (nearer ? Math.max(0, Math.min(1, (apart - 0.7) / 0.3)) : 1)
        if (to && kitty.barred && tourStage === "go") Logic.stroll(me, to[0], to[1], dt, 1.3)        // (you are standing in her way: you step out of it)
        else if (to && there) Logic.stroll(me, to[0], to[1], dt, pace)
        else Logic.stroll(me, me.x, me.z, dt, 0)
        if (catLine < 0) catWatching(dt)
    }
    function endTour() { touring = false; guided = false; kitty.tour = !!catWant; kitty.fast = false; tourStage = ""; tourAt = -1; tourSee = null; tourHand = 0; kitty.seesT = kitty.bowT = 0 }
    property var tourSee: null           // what your eyes are turned to just now, when it is not her
    property bool tourHit: false         // her paw set it off (it was not on already)
    property int tourOff: 0              // how many lines she said before this stop's own (for `look`)
    function tourPlace(stop) { return stop.alt && Logic.CAT_PLACES[stop.place].seat && (seat === Logic.CAT_PLACES[stop.place].seat || (glide && glide.seat === Logic.CAT_PLACES[stop.place].seat)) ? stop.alt : stop.place }
    // What E takes: what you look at. But while she waits for a switch it is that switch, as she says and as the tour's
    // line says, wherever you are and whatever you look at. (A click is a finger on what is under it: on your own feet it stays that.)
    readonly property string tourSwitch: touring && tourStage === "ask" && tourAt >= 0 ? (tourStops[tourAt].ask === "partyOff" ? "party" : "privacy") : ""
    readonly property string handOn: tourSwitch || (aimed ? aimed[0] : "")
    readonly property string clickOn: guided ? handOn : aimed ? aimed[0] : ""
    // You have said yes to her: what your hand is at comes to its end, you get up if you sit, walk over, and press it.
    // A walking key calls it off, as with everything you walk up to.
    property int tourHand: 0             // 0: no; otherwise how often you have set off (she may have stood in the way)
    function tourPress() {
        if (!tourSwitch || tourHand) return
        tourHand = 1; petGo = null; goTo = null
        if (petT < petLen * 0.84) petT = petLen * 0.84
        tourHandStep()
    }
    function tourHandStep() {
        if (goTo || glide || panel || handBusy) return
        if (tourHand > 4) { tourHand = 0; return }
        tourHand += 1
        const name = tourSwitch
        press([name === "party" ? 0.80 : -0.80, 1.33, 2.25], () => { if (tourSwitch === name) use(name, true) })
    }
    function tourDone(what) { return what === "partyOff" ? !party : what === "privacyOn" ? privacy : true }
    // what she has to say at this place, once anything she asked for is settled: `lead` goes before her
    // first line, or is a line of its own
    function tourSays(line) { return Array.isArray(line) ? catPick(line) : line || "" }
    function tourTell(stop, lead, own) {
        lead = tourSays(lead)
        const lines = stop.lines.map(tourSays)
        if (lead && own) lines.unshift(lead); else if (lead) lines[0] = lead + " " + lines[0]
        tourSee = null; tourHand = 0; tourOff = lead && own ? 1 : 0; tourStage = "talk"
        tourChecks(stop)
        catTalks(lines)
    }
    // She does not wait for the picture to stand still: as she comes up to her place, and you to yours, she is
    // already talking (about a second before the view has come to rest). Not at the party switch: what she says
    // there depends on what her paw has just done.
    function tourSoon(stop) {
        if (panel || !guided || stop.hit || catLine >= 0) return false
        const hers = Logic.CAT_PLACES[tourPlace(stop)].at
        return !!kitty.leg && kitty.path.length === 0 && Math.hypot(kitty.x - hers[0], kitty.z - hers[2]) < 0.8 && Math.hypot(me.x - stop.stand[0], me.z - stop.stand[1]) < 1.3
    }
    function tourChecks(stop) { if (stop.checks) { kitty.sees = stop.checks; kitty.seesT = 1.9 } }
    function tourBegin(stop) {
        if (!stop.ask) tourTell(stop, "", false)
        else if (tourDone(stop.ask)) tourTell(stop, stop.has || "", true)
        else { tourStage = "ask"; tourT = 0; tourSee = tourHit ? null : stop.see || null; tourChecks(stop); catTalks([tourSays(tourHit || !stop.asksOn ? stop.asks : stop.asksOn)]) }
    }
    function tourStep(dt) {
        if (mode !== "roam") { endTour(); return }
        const stop = tourAt >= 0 && tourAt < tourStops.length ? tourStops[tourAt] : null
        if (tourStage !== "go" && kitty.mode === "rest") kitty.fast = false
        if (tourStage === "talk") {
            if (catLine >= 0) return
            tourAt += 1
            if (tourAt >= tourStops.length) { endTour(); catTalked(); return }
            Logic.catSpeak(kitty, 0)
            tourStage = "go"; tourT = 0; tourSee = null; tourHit = false
        } else if (tourStage === "go") {
            // (her paw finds the switch at the top of her jump)
            if (stop.hit === "party" && !party && kitty.mode !== "rest" && kitty.y > 0.86 && Math.hypot(kitty.x - stop.hitAt[0], kitty.z - stop.hitAt[1]) < 0.17) { party = true; tourHit = true; say("Party on") }
            if (kitty.mode !== "rest") { if (tourSoon(stop)) tourBegin(stop); return }
            const to = tourPlace(stop)
            if (kitty.place === to) {
                kitty.fast = false; tourStage = "wait"; tourT = 0
                if (tourHit) { kitty.bowT = 2.1; catVoice("trill") }          // she did that on purpose, and takes her bow
                return
            }
            // (barred, she looks for a way again when you have moved, or after half a second: not in every picture)
            const again = !tourBarAt || Math.hypot(me.x - tourBarAt[0], me.z - tourBarAt[1]) > 0.05 || (tourBarAt[2] += dt) > 0.5
            if (again && Logic.catSend(kitty, to, me)) { kitty.fast = !!stop.run; tourBarT = 0; tourBarAt = null }
            else if (kitty.barred) {                                          // you are standing in her only way: she never goes through you, she says so
                if (again) tourBarAt = [me.x, me.z, 0]
                tourBarT += dt
                if (tourBarT > 3 && catLine < 0) { tourBarT = -6; catTalks([catPick(wayBarred)], true) }
            }
            else { tourT += dt; if (tourT > 4) { tourStage = "talk" } }       // (no way there from here: she skips it)
        } else if (tourStage === "wait") {
            if (kitty.bowT > 0) return
            // She begins when you are near enough to be shown it. Seven seconds on she begins anyway: it is one
            // room, you hear her from anywhere in it, and a tour that waits for ever is no tour.
            if ((Math.hypot(me.x - kitty.x, me.z - kitty.z) < 2.6 || tourT > 7) && !panel) {
                tourBegin(stop)
                return
            }
            tourT += dt
            if (tourT > 3.5 && tourT - dt <= 3.5 && catLine < 0 && !panel) { kitty.meow = 0.8; sound("meow"); catTalks(["Mrr. Over here."], true) }
        } else if (tourStage === "ask") {                              // she has asked for something: she waits for it, and reminds you
            if (tourDone(stop.ask)) { if (tourHand && guided) { catWatch = true; catSetYaw = null } catHush(); tourTell(stop, stop.done || "", false); return }      // (and your eyes are hers again)
            if (tourHand) { tourHandStep(); return }                    // (you are on your way to it: she waits, and says nothing)
            // (it is she you look at while she says it was her; and then the switch, as she comes to what she wants of you)
            if (!tourSee && stop.see && (catLine < 0 || catSaid !== "" && catLineT > lineSecs(catSaid) * 0.5)) tourSee = stop.see
            if (catLine >= 0) return
            tourT += dt
            if (tourT > 26) { tourTell(stop, stop.skip || "", false); return }
            if (tourT > 11 && Math.floor(tourT / 11) !== Math.floor((tourT - dt) / 11)) { kitty.meow = 0.8; sound("meow"); catTalks(["Mrr. The switch. Press E. Your feet know the way."], true) }
        }
    }
    // After a couple of talks she wants something for it: food, or a scratch. Until she has it she says
    // nothing else, comes to wherever you are, and reminds you.
    property string catWant: ""         // "", "feed", "pet"
    property int catTalks_: 0
    property int catWantAfter: 2
    property real catWantT: 0
    readonly property var catAsks: ({
        feed: ["Enough talk. A treat, and then we may continue.",
               "I have told you a great deal for nothing. There are treats in your pocket. I can smell them.",
               "All this talking, and not one treat. Throw me one."],
        pet: ["My ear itches. Behind the left one. I will wait.",
              "You have had your stories. I will have a scratch. Under the chin.",
              "Hand. Head. Now. You know how this works."] })
    readonly property var catThanks: ({
        feed: ["That was a shrimp one. Where have you been hiding those?", "Good. I saved a crumb for three in the morning.", "That will do. For an hour."],
        pet: ["There. Yes. …Stop. Enough. We go on.", "Lower. Lower. There. You are forgiven.", "You missed a bit. No, I will not say where."] })
    function catPick(list) { if (Lang.serbian) list = Srpski.ofThese(list); return list[Math.floor(Math.random() * list.length)] }
    function catTalked() {             // she has finished saying something
        if (touring || catWant || dunk) return
        catTalks_ += 1
        if (catTalks_ < catWantAfter) return
        catTalks_ = 0; catWantAfter = 2 + Math.floor(Math.random() * 2)
        catWant = Math.random() < 0.5 ? "feed" : "pet"; catWantT = 0; kitty.tour = true
        catTalks([catPick(catAsks[catWant])])
    }
    function catRefuses() {
        catActs(catWant === "feed" ? "pocket" : "push")
        say(catWant === "feed" ? "Bagira looks at you, and then at your pocket. A treat first (F)." : "Bagira pushes her head at your hand. A scratch first (E).")
        if (catLine < 0) catTalks([catWant === "feed" ? "Mrr. A treat first." : "Mrr. A scratch first."], true)
    }
    function catGiven(what) {
        catWant = ""; kitty.tour = touring; catTalks_ = -1
        Logic.catPet(kitty); sound("purr")
        catTalks([catPick(catThanks[what])])
    }
    function catWaits(dt) {
        catWantT += dt
        if (catWantT < 16 || catLine >= 0 || mode !== "roam" || kitty.mode !== "rest") return
        catWantT = 0
        if (Math.hypot(me.x - kitty.x, me.z - kitty.z) > 1.5 && !seat && (kitty.place === "you" ? Logic.catSend(kitty, "mid", me) : Logic.catSend(kitty, "you", me))) return
        kitty.meow = 0.8; sound("meow")
        catTalks([catWant === "feed" ? "Meow. I am still waiting for my treat." : "Meow. I am still waiting for that scratch."], true)
    }
    // The ball of wool: G, with her under the middle of your view. You throw it the way you are facing;
    // when it has stopped she comes down from wherever she is, bats it off again, goes after it, and
    // after a few rounds has had enough.
    property var ball: Logic.newBall()
    property vector4d woolAt: Qt.vector4d(ball.x, ball.y, ball.z, 1)
    property vector4d woolTurn: Qt.vector4d(ball.q[0], ball.q[1], ball.q[2], ball.q[3])
    function showWool() { const p = Logic.woolNow(ball); woolAt = Qt.vector4d(p[0], p[1], p[2], 1); woolTurn = Qt.vector4d(ball.q[0], ball.q[1], ball.q[2], ball.q[3]); woolThread = threads() }
    property var woolThread: threads()                               // its loose end (threadDrawn)
    function threads() { const d = Logic.threadDrawn(ball), m = []; for (let i = 0; i < 32; i += 16) m.push(Qt.matrix4x4(d[i], d[i + 4], d[i + 8], d[i + 12], d[i + 1], d[i + 5], d[i + 9], d[i + 13], d[i + 2], d[i + 6], d[i + 10], d[i + 14], d[i + 3], d[i + 7], d[i + 11], d[i + 15])); return m }
    // play: 0 no game; 3 the wool is in your hand; 1 it has left it, and she is not after it yet; 2 she comes down to it by
    // her own ways; 4 it is between the two of you: she runs, jumps on it and bats it back (kitty.game: see catGame in logic.mjs)
    property int play: 0
    property real playT: 0
    property int backs: 0               // how often she has brought it back in this game
    property int backsMost: 4           // after so many she has had enough, and keeps it
    property bool woolYours: false      // it is on its way back to you, or lies there: your throw
    property bool woolNext: false       // you have asked for it while it still rolled
    property real woolHeld: 0           // your arm is back, and you hold it there: so long
    readonly property real woolPower: Math.max(0, Math.min(1, (woolHeld - 0.12) / 0.9))
    property var woolDone: ({})         // what she does only once in a game
    readonly property real tossLen: 0.78
    property real tossT: 9
    readonly property real tossNow: tossT < tossLen ? tossT / tossLen : 0
    readonly property real tossHeld: 0.15        // your arm with something in the fist that is not thrown yet: this far into the throw, and no further
    function hand() {                  // where the wool is while it is in your right fist: the place in the room that lies behind the fist in your view
        const cp = Math.cos(me.pitch), sp = Math.sin(me.pitch), cy = Math.cos(me.yaw), sy = Math.sin(me.yaw)
        const f = [-sy * cp, sp, -cy * cp], r = [cy, 0, -sy], u = [r[1] * f[2] - r[2] * f[1], r[2] * f[0] - r[0] * f[2], r[0] * f[1] - r[1] * f[0]]
        // the right hand's place in the view: handAt() in the shader, sum for sum; then the fist, a little in from the ends of its fingers
        const ss = (a, b, x) => { const v = Math.max(0, Math.min(1, (x - a) / (b - a))); return v * v * (3 - 2 * v) }
        const mix = (a, b, v) => a + (b - a) * v, asp = width / Math.max(1, height), t = tossNow
        let sw = Math.sin(stride - 0.38); sw *= 1.25 - 0.25 * sw * sw
        let lift = 0.5 + 0.5 * sw; lift = lift * lift * (3 - 2 * lift)
        lift = mix(mix(0.24 + 0.010 * Math.sin(1.35 * clock + 0.5), lift, striding), 0.94, leap)
        const up = ss(0, 0.42, t) * (1 - ss(0.47, 0.60, t)), dip = ss(0.49, 0.62, t) * (1 - ss(0.66, 0.97, t)), am = Math.max(leap, hands, ss(0, 0.10, t))
        lift = mix(lift, 1.45, up) - 0.30 * dip
        const tilt = Math.max(-0.45, Math.min(1.2, me.pitch)) * 0.75 * (1 - leap)
        const down = Math.max(-0.18, mix(0.80, mix(0.56, 0.06, lift), am) + (tilt > 0 ? tilt * (1 - Math.max(up, dip)) : tilt)), ang = -mix(0.16, -0.06 - 0.10 * leap, lift) * am
        const tx = (asp - 0.470 * 1.7778 - 1.08 * asp) * 0.62, ty = (down + 0.37311 - 1.30) * 0.62
        let hx = 1.08 * asp + Math.cos(ang) * tx - Math.sin(ang) * ty + 0.035, hy = 1.30 + Math.sin(ang) * tx + Math.cos(ang) * ty + 0.03, far = 0.68
        // your eyes, bent down as you are; and while the hand comes back from what it picked up, it is on its way from there (the shader's `come`)
        const e = [me.x + leanX * lean, Logic.EYE + me.y - sit - crouch, me.z + leanZ * lean]
        const come = touchT < touchLen ? ss(0, 0.44, touchNow) * (1 - ss(0.58, 1, touchNow)) : 0
        if (come > 0) {
            const o = [touchOn[0] - e[0], touchOn[1] - e[1], touchOn[2] - e[2]], dot = (v) => o[0] * v[0] + o[1] * v[1] + o[2] * v[2], hd = Math.max(dot(f), 0.25)
            hx = mix(hx, 0.5 * asp + 0.5 * dot(r) / (hd * 0.6745), come); hy = mix(hy, 0.5 - 0.5 * dot(u) / (hd * 0.6745), come); far = mix(far, Math.hypot(o[0], o[1], o[2]), come)
        }
        const ax = (2 * hx - asp) * 0.6745, ay = (1 - 2 * hy) * 0.6745
        let d = [f[0] + ax * r[0] + ay * u[0], f[1] + ax * r[1] + ay * u[1], f[2] + ax * r[2] + ay * u[2]]
        const n = Math.hypot(d[0], d[1], d[2])
        return { f: f, at: [e[0] + d[0] / n * far, e[1] + d[1] / n * far, e[2] + d[2] / n * far] }
    }
    function catBreaksOff() { kitty.fast = true; if (kitty.path && kitty.path.length) kitty.path = [] }      // on her way somewhere: she gives that up, and stops at the next place
    function woolStand(ball) {          // where you stand to pick it up: this side of it, and where furniture is in the way, round it (null: nowhere)
        const a = Math.atan2(me.z - ball.z, me.x - ball.x), at = (o, r) => [ball.x + Math.cos(a + o) * r, ball.z + Math.sin(a + o) * r]
        for (const o of [0, 0.5, -0.5, 1, -1, 1.5, -1.5, 2, -2, 2.6, -2.6, 3.14]) for (const r of [0.42, 0.56, 0.70, 0.84]) if (Logic.wayFound(me.x, me.z, at(o, r)[0], at(o, r)[1])) return at(o, r)
        return null
    }
    // In a corner where no arm reaches, she gets it out for you.
    function woolOut() {
        kitty.fast = true; kitty.tour = true; woolYours = false; play = 1; playT = 0
        say("You cannot reach into that corner. Bagira can.")
    }
    // The doorway's other ways in to her: a game of darts, a game at her hoop, a lesson at the easel. As for the wool,
    // whatever she and you were at is over first. The two games need the room itself; the easel's card does not.
    function freeForHer() {
        if (touring) endTour()
        if (tourWanted) tourUnwanted()
        if (play) endPlay("")
        if (dunk) endDunk()
        if (hunt) endHunt()
        if (meal) mealDone(false)
        catHush(); catWant = ""; petT = petLen; touchT = touchLen; touchThen = null; idleT = 0
        if (mode !== "roam") go("roam")
    }
    function hoopFromDoor() {           // (asked from the menu she plays at once: nobody has to wait for her to offer)
        if (still) { wantRoom("hoop"); return }
        freeForHer()
        if (hoop.open) toGame("hoop"); else invite()
    }
    property double lessonsAsked: 0     // when the doorway asked for the lessons: once you are at the easel, the studio opens with their drawer out
    function drawFromDoor() { if (panel === "studio") { studio.open = "learn"; return } lessonsAsked = Date.now(); go("easel") }
    // From the doorway's menu: into the room, to the wool wherever it lies, and the first throw goes where you look.
    function woolFromDoor() {
        if (still) { wantRoom("wool"); return }
        if (touring) endTour()
        if (tourWanted) tourUnwanted()
        if (play) endPlay("")
        if (dunk) endDunk()
        if (hunt) endHunt()
        if (meal) mealDone(false)
        catHush(); catWant = ""; petT = petLen; touchT = touchLen; touchThen = null; idleT = 0      // (whatever your hand was at when you went to the menu is over)
        if (mode !== "roam") go("roam")
        throwWool()
    }
    function throwWool() {
        if (play === 3) return                                         // (it is in your hand)
        if (dunk) { say("Your hand is full."); return }
        if (play && !woolYours) { say("Bagira has the wool at the moment."); return }
        if (play && !ball.still) { woolNext = true; return }           // (it is still rolling back to you: as soon as it lies there)
        if (catWant) { catRefuses(); return }
        if (touring || tourWanted || meal) { say("Bagira has other business right now."); return }
        if (petT < petLen) { say("Your hand is full of cat."); return }
        if (drinkT < drinkLen || touchT < touchLen) { say("Your hand is full."); return }
        if (hunt) endHunt()
        // You go and get it: it lies wherever she left it. Then you turn back the way you were looking, and throw. (In a game
        // your view follows her until you turn it yourself: then it is she you turn to.)
        const back = play && catWatch ? null : [me.yaw, me.pitch], at = [ball.x, 0.05, ball.z], stand = Math.hypot(me.x - ball.x, me.z - ball.z) <= 0.88 ? [me.x, me.z] : woolStand(ball)
        if (!stand) { woolOut(); return }
        comeTo(at, 0.88, stand, () => touchIt([ball.x, 0.05, ball.z], () => {
            turnBack = { at: back, t: 0, set: null }; woolAim = [me.yaw, me.pitch, 1]
            if (!play) { backs = 0; backsMost = 4 + Math.floor(Math.random() * 4); woolDone = ({}); say("You pick up the ball of wool. Bagira's ears come round.") }
            play = 3; tossT = 0; playT = 0; woolHeld = 0; woolYours = false; kitty.tour = true
            Logic.woolReady(kitty, ball)
        }))
    }
    property var turnBack: null         // after bending for the wool: the way you turn to (at null: to her, wherever she is now)
    property var woolAim: [0, 0, 1]     // where you looked a moment ago with the wool in your hand, and for how long your view has been at rest
    function facing(p) {                // is this place in the middle of your view?
        const d = [p[0] - me.x, p[1] - (Logic.EYE + me.y - sit), p[2] - me.z], cp = Math.cos(me.pitch)
        return (-Math.sin(me.yaw) * cp * d[0] + Math.sin(me.pitch) * d[1] - Math.cos(me.yaw) * cp * d[2]) / Math.max(0.01, Math.hypot(d[0], d[1], d[2])) > 0.965
    }
    function endPlay(text) {
        if (play === 3) { ball.vx = 0; ball.vy = 0; ball.vz = 0; ball.still = false }      // (it was in your hand: it drops)
        Logic.woolOver(kitty); showWool()            // (ended in a corner she steps back out of it, and the wool with her)
        play = 0; woolHeld = 0; woolYours = false; woolNext = false; turnBack = null; kitty.tour = !!catWant || touring; kitty.hurry = false; kitty.fast = false; kitty.crouch = 0; kitty.wait = Math.max(kitty.wait, 6); if (text) say(text)
    }
    function playStep(dt) {
        if (mode !== "roam") { endPlay(""); return }
        playT += dt
        if (play === 3) {                                              // in your hand, then out of it
            if (turnBack) {                                            // up again, and round to where you were looking: then the arm goes back
                const b = turnBack, own = b.set && Math.abs(me.yaw - b.set[0]) + Math.abs(me.pitch - b.set[1]) > 1e-3
                b.t += dt
                let yaw, pitch
                if (b.at) { yaw = b.at[0]; pitch = b.at[1] } else { yaw = Math.atan2(me.x - kitty.x, me.z - kitty.z); pitch = Math.atan2(kitty.y + 0.2 - Logic.EYE, Math.max(0.3, Math.hypot(kitty.x - me.x, kitty.z - me.z))) }
                let turn = yaw - me.yaw
                while (turn > Math.PI) turn -= 2 * Math.PI
                while (turn < -Math.PI) turn += 2 * Math.PI
                if (own) turnBack = null                               // (you turn your head yourself: it goes where you look)
                else {
                    const k = 1 - Math.exp(-dt * 7)
                    me.yaw += turn * k; me.pitch += (pitch - me.pitch) * k; b.set = [me.yaw, me.pitch]; woolAim = [me.yaw, me.pitch, 1]
                    tossT = Math.min(tossT, tossHeld)
                    if (Math.abs(turn) < 0.08 && crouch < 0.1 || b.t > 1.4) turnBack = null
                }
            }
            if (!turnBack) {                                           // while you are still turning your arm waits for you, two seconds at most
                const stirs = Math.abs(me.yaw - woolAim[0]) + Math.abs(me.pitch - woolAim[1]) > dt * 0.25
                woolAim = [me.yaw, me.pitch, stirs ? 0 : woolAim[2] + dt]
                if (woolAim[2] < 0.15 && playT < 3.4) tossT = Math.min(tossT, tossLen * 0.42)
            }
            if (!kitty.game && playT > 0.2) Logic.woolReady(kitty, ball)
            // G held: your arm stays back, and the longer, the further it flies. Down there she cannot bear it. (After four
            // seconds it flies anyway: a key whose release was not heard must not leave her staring at your hand.)
            if (held.wool && woolHeld < 4 && tossT > tossLen * 0.42) { tossT = tossLen * 0.42; woolHeld += dt }
            if (kitty.game) kitty.game.eager = woolHeld > 0.1
            const h = hand()
            if (tossT < tossLen * 0.52) {
                // (while the hand that bent for it comes up, the wool comes up with it)
                ball.x = h.at[0]; ball.y = Math.max(0.05, h.at[1]); ball.z = h.at[2]; ball.still = true; showWool()
            } else {
                const floor = kitty.y < 0.02, her = woolPower < 0.12 && facing([kitty.x, kitty.y + 0.2, kitty.z]), up = Math.min(0.5, me.pitch + 0.30 * woolPower), flat = Math.cos(up), done = woolDone, r = Math.random()
                // Thrown to her (you look at her), she takes it out of the air, facing you; once in a good game, going over backwards. And once
                // she only watches it go: it is she who decides.
                let mind = her && floor ? (backs >= 3 && !done.flip && r < 0.6 ? "flip" : "catch") : backs >= 2 && !done.watch && r < 0.16 ? "watch" : ""
                Logic.woolThrow(ball, h.at, [me.x, Logic.EYE + me.y - sit, me.z], [-Math.sin(me.yaw) * flat, Math.sin(up), -Math.cos(me.yaw) * flat], woolPower, her ? kitty : null, mind === "flip")
                playT = 0; woolHeld = 0; play = Logic.woolSeen(kitty, ball, mind) ? 4 : 1
                if (kitty.game) kitty.game.keep = backs >= backsMost
                if (mind === "watch") done.watch = true
                catWatch = true; catSetYaw = null                      // (your eyes go with it, until you turn them somewhere else yourself)
            }
        } else if (play === 1 || play === 2) {                         // she is up on something, or on her way: down to it, and from the floor on she runs
            if (playT > 0.25 && Logic.woolSeen(kitty, ball)) { play = 4; playT = 0; return }
            if (play === 1 && playT > 0.35) {
                if (kitty.mode !== "rest") { catBreaksOff(); if (playT > 9) endPlay(""); return }
                const to = Logic.ballRest(ball)
                if (Logic.catPlay(kitty, to[0], to[1])) { kitty.fast = true; play = 2; playT = 0 }
                else if (playT > 6) endPlay("Bagira watches the wool roll, and stays where she is.")
            } else if (play === 2) {
                if (kitty.mode === "rest" && playT > 1) { play = 1; playT = Math.max(1, playT) }
                else if (playT > 14) endPlay("")
            }
        } else if (play === 4) {
            const g = kitty.game
            if (!g) { endPlay(""); return }
            while (g.news.length) woolNews(g.news.shift())
            woolYours = g.do === "wait" || g.do === "bat" && !!g.gone
            if (woolNext && woolYours && ball.still) { woolNext = false; throwWool() }
            if (g.do === "over") endPlay("")
        }
    }
    function woolNews(what) {
        const pick = (a) => a[Math.floor(Math.random() * a.length)]
        if (what === "back") backs += 1
        else if (what === "slip") { if (Math.random() < 0.25) kitty.voice = "chirrup" }
        else if (what === "flip") { woolDone.flip = true; say("Bagira has never done that before, and will not discuss it.") }
        else if (what === "watch") say("Bagira watches it roll. Somebody should get that.")
        else if (what === "ask") kitty.voice = Math.random() < 0.5 ? "meow" : "trill"
        else if (what === "keep") { kitty.purr = 5; say(pick(["Bagira has caught the wool. She keeps a paw on it, to be sure.", "Bagira has had enough. The wool is hers now, and so is the floor.", "Bagira lies down with the wool, and that is the end of that."])) }
        else if (what === "bored") say("You took too long. Bagira has ended the game.")
        else if (what === "lost") say("The wool has rolled where Bagira cannot get at it.")
    }
    // Snowflake, the mouse who lives in the wall beside the last bookcase: every few minutes he comes out for a crumb, and Bagira drops what she
    // is doing (mouse.mjs, and mouseSeen in logic.mjs). Up high she comes down to him first. One time in ten he is quicker.
    property var mus: Mouse.newMouse()
    property vector4d musAt: Qt.vector4d(-2.80, 0, -0.2, 0)
    property vector4d musDo: Qt.vector4d(0, 0, 0, 0)
    property bool musSeen: false
    property bool musLate: false        // he has moved where you do not look: shown with the next picture
    property bool woolLate: false       // and so has the wool
    function showMus() { musLate = false; musAt = Qt.vector4d(mus.x, 0, mus.z, mus.a); musDo = Qt.vector4d(mus.phase, mus.up, mus.flat, musSeen ? 1 : 0) }
    // Whether something of this size at this place can be in your view (r to each side, up above it).
    function sees(x, y, z, r, up) { return Logic.inView(px, py + Logic.EYE - sit - crouch, pz, yaw, Math.min(1.45, pitch + sipTilt), fov, width / Math.max(1, height), x - r, y - 0.1, z - r, x + r, y + up, z + r, 0.3) }
    function musStep(dt) {                                  // true while there is something to see of him
        const may = mode === "roam" && !panel && !glide && !touring && !tourWanted && !quiet && !catWant && !meal && !play && !hunt && !party && !petGo && !oneMore && !root.dartsCat && !dunk && catLine < 0 && petT >= petLen && !filming && kitty.mode === "rest"
        const wasOut = Mouse.mouseOut(mus), seen = Mouse.mouseStep(mus, dt, may, hunt > 5, Logic.catClear, kitty, me)
        while (mus.news.length) { const w = mus.news.shift(); if (/^squeak/.test(w)) sound(w); if (w === "squeak1") glanceAt(4.5); if (w === "trill") kitty.voice = w }       // (he has no words, only these)
        if (Mouse.mouseLoose(mus) && may) { hunt = 6; huntT = 0; kitty.tour = true; kitty.asleep = false; if (Math.random() < 0.5) kitty.voice = "chirrup" }
        musSeen = seen
        if (seen || wasOut) { if (!seen || sees(mus.x, 0, mus.z, 0.5, 0.4)) showMus(); else musLate = true }
        return seen
    }
    // He is small and quick, and gone before you know it. So your eyes go to him when he puts his nose out, and again when she
    // has him, until she lets him run: closer, and then back to where they were. It is your head, though: move, and they are yours at once.
    property var glance: null            // { left, wait, from: [yaw, pitch] once they have set out, yaw, pitch, back }
    property real glanceFov: 0           // how close they go (0: as always)
    function glanceAt(seconds) {
        if (mode !== "roam" || panel || glide || goTo || petGo || guided || play || dunk || catWant) return
        if (glance) { glance.left = Math.max(glance.left, seconds); glance.back = false } else glance = { left: seconds, wait: 4, from: null, yaw: 0, pitch: 0, back: false }
        if (glance.from) glanceFov = glanceTo()
    }
    function glanceTo() { return Math.max(0.13, Math.min(eyes, 0.50 / Math.max(0.3, Math.hypot(Math.max(mus.x, -2.9) - me.x, mus.z - me.z)))) }
    function glanceOff() { glance = null; glanceFov = 0 }
    function glanceStep(dt, walking) {
        const g = glance
        if (mode !== "roam" || panel || glide || goTo || petGo || play || dunk || !Mouse.mouseOut(mus) && !g.from) { glanceOff(); return }
        if (!g.from) {                   // (in the middle of a step or a look round: a moment, or not at all)
            if (walking || idleT < 0.5) { if ((g.wait -= dt) <= 0) glanceOff(); return }
            g.from = [me.yaw, me.pitch]; glanceFov = glanceTo()
        } else if (walking || Math.abs(me.yaw - g.yaw) > 1e-4 || Math.abs(me.pitch - g.pitch) > 1e-4) { glanceOff(); return }
        if ((g.left -= dt) > 0 && Mouse.mouseOut(mus) && mus.do !== "flee") eyesTo([Math.max(mus.x, -2.98), 0.05, mus.z], dt, 5)
        else {
            if (!g.back) { g.back = true; glanceFov = 0 }
            const turn = Math.atan2(Math.sin(g.from[0] - me.yaw), Math.cos(g.from[0] - me.yaw)), tilt = g.from[1] - me.pitch, k = 1 - Math.exp(-dt * 4)
            if (Math.abs(turn) + Math.abs(tilt) < 0.008) { glance = null; return }
            me.yaw += turn * k; me.pitch += tilt * k
        }
        g.yaw = me.yaw; g.pitch = me.pitch
    }
    function musHunt(dt) {
        huntT += dt
        if (mode !== "roam" || play || meal || touring || tourWanted || catWant || petGo || root.dartsCat || dunk) { endHunt(); return }
        if (hunt === 6) {
            if (!Mouse.mouseLoose(mus)) endHunt()
            else if (Logic.mouseSeen(kitty, mus, Math.random() < 0.10)) hunt = 7
            else if (kitty.mode === "rest") { kitty.fast = true; kitty.hurry = true; Logic.catPlay(kitty, mus.x, mus.z, 0.9) }
            return
        }
        const g = kitty.game
        if (!g) { endHunt(); return }
        while (g.news.length) musNews(g.news.shift())
        if (g.do === "over") endHunt()
    }
    // What she says to him when she lifts her paw. (He listens: mouse.mjs.)
    readonly property var musWords: [
        "Still shaking? I have had you under this paw a hundred times, Snowflake. If I were hungry, you would know.",
        "I took you for wool again. In my defence, Snowflake, you are the right size, and you roll.",
        "Off you go, Snowflake. And turn left at the bowl for once. You always go right, it is embarrassing for both of us."]
    property string musWord: ""
    function musNews(what) {
        const pick = (a) => a[Math.floor(Math.random() * a.length)]
        if (what === "bolt") { sound("squeak2"); Mouse.mouseFlees(mus) }
        else if (what === "caught") { glanceAt(9); sound("squeak2"); say(pick(["Bagira has caught Snowflake. She looks round to see whether you saw.", "Bagira puts one paw down, and Snowflake is under it.", "Snowflake is under Bagira's paw. He has been there before."])) }
        else if (what === "let") {                              // a word for him before he goes, never the last one again
            const from = musWords.filter((l) => l !== musWord)
            musWord = pick(from); catTalks_ -= 1; catTalks([musWord], true)
        }
        else if (what === "missed") say(pick(["Snowflake was quicker. Bagira inspects the hole for faults.", "Snowflake got away. Bagira washes a leg that was clean."]))
    }
    // Party on: the mirror ball throws its spots across the floor, and she cannot leave them alone. She runs
    // to one, gets down, wiggles, pounces on it, looks about for the next. It stops when the party does, or
    // when you have other business with her.
    property int hunt: 0                // 0 not hunting; 1 choosing a spot; 2 on her way; 3 down and wiggling; 4 in the air; 5 a breath before the next; 6 coming down to the mouse; 7 after him (kitty.game)
    property real huntT: 0
    property var huntAt: [0, 0]
    function endHunt() { if (!hunt) return; if (hunt === 7) Logic.woolOver(kitty); if (hunt > 5) Mouse.mouseFlees(mus); hunt = 0; kitty.fast = false; kitty.crouch = 0; kitty.hurry = false; kitty.tour = !!catWant || touring || play > 0; kitty.wait = Math.max(kitty.wait, 4) }
    // A game against her, of darts or at the hoop: she leaves what she is at, comes and sits down at your feet, under your view, and stays
    // there until it is over. (If there is no way to you, she does not keep you waiting for ever.)
    readonly property bool dartsCat: !still && (atDarts && darts.game.her && darts.game.winner < 0 || atHoop && hoop.open)
    property bool dartsThere: false
    property real dartsT: 0
    property real dartsAsk: 0
    onDartsCatChanged: {
        dartsThere = false; dartsT = 0; dartsAsk = 0
        if (dartsCat) { if (play) endPlay(""); endHunt() }
        else { kitty.tour = !!catWant || touring || play > 0 || meal > 0; kitty.hurry = false; kitty.wait = Math.max(kitty.wait, 4) }
    }
    function dartsStep(dt) {
        dartsT += dt; dartsAsk -= dt
        if (meal || touring || tourWanted || hunt || play) return
        kitty.tour = true
        const at = Logic.CAT_PLACES.you.at, near = kitty.place === "you" && Math.hypot(at[0] - me.x, at[2] - me.z) < 0.7
        if (kitty.mode === "rest" && near) { if (kitty.sit > 0.6) dartsThere = true; return }
        dartsThere = false
        if (kitty.mode !== "rest" || dartsAsk > 0) return
        dartsAsk = 0.6; kitty.hurry = true
        Logic.catSend(kitty, kitty.place === "you" ? "mid" : "you", me)
    }
    // Now and then, and not often, she asks for a game herself. The key for a yes stands there for a while.
    property real dartsOffer: 0
    property string offerOf: "darts"            // ... or "hoop"
    readonly property var dartsAsks: [
        "The board is free, and my paws are clean. A game of darts? You throw first. You will need it.",
        "Darts? I play with my eyes half closed, to be fair to you.",
        "I have watched you walk past that dartboard. One game. I will be kind until the last turn."]
    function dartsYes() { dartsOffer = 0; catHush(); if (!darts.game.her || darts.game.winner >= 0) darts.fresh(darts.game.from, true); toGame("darts") }
    // The hoop on the door is hers, ball and all: only when she asks is there a game, and until then the ball lies where it
    // lies; from then on you may ask her, too. She goes to the door for it, first when you have been here for some minutes, then two or three times an hour.
    // Trying the ball yourself gives her the idea.
    property real hoopT: 0
    property real hoopDue: 360
    property real hoopSent: 0
    readonly property var hoopAsks: [
        "You see that ball? It is mine. The hoop also. But I need somebody to beat. Shall we?",
        "First to seven, and I begin, since it is my ball. Throw it to me, and mind your fingers.",
        "I am bored, and you are tall. It will not help you. A game at the hoop?"]
    function hoopStep(dt) {                     // true while she is about it
        hoopT += dt
        if (hoopT < hoopDue || hoop.open || kitty.mode !== "rest") return false
        if (kitty.place !== "door" && hoopT < hoopDue + 25) { if (hoopT - hoopSent > 8) { hoopSent = hoopT; Logic.catSend(kitty, "door", me) } return true }
        hoopT = 0; hoopSent = 0; hoopDue = 1500; dartsOffer = 45; offerOf = "hoop"; catTalks([catPick(hoopAsks)], true)
        return true
    }
    // You take the ball from the floor. Three marks show where it can be thrown from, and you carry it to one of them
    // (or press the mark's number, and you walk there). How she dunks goes by the mark (logic.mjs: DUNKS): with a run-up
    // and one turn in the air; off the painter's chair and through the ring, the ball in her teeth; or from the top of the bookcases, through the air to the ring.
    // She warms up first: she says so, and stretches. Then she goes to where she starts from, you throw the ball to her,
    // she takes it in her mouth and puts it through the ring; and with that a game is open.
    property int dunk: 0                        // 0 no; 1 the ball is in your hand: to a mark with it; 2 she warms up, and goes to where she starts from; 3 your arm; 4 the ball on its way to her; 5 she has it; 6 it is through
    property string dunkHow: ""                 // which of the three it is: the mark you stand on
    property real dunkT: 0
    property real dunkAsk: 0
    property real dunkFar: 1                    // how far the ball has to go to her
    property int dunkWarm: 0                    // her warming up: 0 still to come; 1 she stretches; 2 done
    property real dunkSeen: 0                   // seconds she has been where she warms up, with you on your mark: your eyes are on her by then
    property real dunkSaid: 0                   // seconds since she began
    property var dunkTold: ({})                 // what she has said about warming up (comebacks.mjs: no line twice running)
    // (once she has the ball you look closer, and closest at the long way from the bookcases: she is a small cat in a large room)
    readonly property real dunkFov: dunk < 5 ? 0 : dunkHow === "shelf" ? 0.47 : 0.58
    readonly property var dunkMarks: [          // (numbered as they lie before you when you turn from the door into the room: left to right)
        { how: "spin", cap: "1", name: "With a turn" },
        { how: "shelf", cap: "2", name: "From the bookcases" },
        { how: "chair", cap: "3", name: "Off the chair" }]
    function invite() {
        dartsOffer = 0
        if (dunk) return
        if (play || meal || touring || tourWanted) { say("Bagira has other business right now."); return }
        if (hunt) endHunt()
        comeTo([0.76, 0.045, 2.17], 0.90, [0.50, 1.52], () => touchIt([0.76, 0.045, 2.17], () => { catHush(); toDunk() }))
    }
    // (with the ball you turn to the room, where the marks are; from the hoop, after a game, you walk back to there)
    function toDunk() {
        hoopT = 0; hoopSent = 0; hoopDue = 1500                                      // (you have asked her: her own offer can wait)
        panel = ""; dunk = 1; dunkHow = ""; dunkT = dunkAsk = 0; dunkWarm = 0; tossT = 0; hoop.carried = hand().at; catWatch = false
        glide = Logic.glideTo(me, "dunkPick", Date.now(), null)
        say("Three marks: where you throw the ball from decides how she dunks it.", true)
    }
    readonly property var dunkSays: ({ spin: "With a turn: a run-up, and once round in the air.", chair: "Off the chair: a run, up off the painter's chair, and through the ring with the ball.", shelf: "From the bookcases: she goes up to the top of them first." })
    function dunkAt(how) {                      // you stand on a mark, or have asked to be taken to it
        if (dunk !== 1 || !Logic.DUNKS[how] || goTo || glide && glide.name !== "dunkPick") return
        dunkHow = how; dunk = 2; dunkT = dunkAsk = dunkSeen = dunkSaid = 0; dunkWarm = 0; catWatch = true; catSetYaw = null
        glide = Logic.glideTo(me, Logic.DUNKS[how].spot, Date.now(), null)
        say(dunkSays[how])
    }
    // She says that she is warming up, and does: with no more of a pause than the stretch itself.
    function dunkWord() {
        if (catLine >= 0 || quiet) return
        catLines = [her(Comebacks.pick("hoopWarm", dunkTold, Math.random, hasHers))]; catLine = 0; catLineT = 0; catSaid = ""
    }
    function endDunk() { dunk = 0; dunkHow = ""; dunkWarm = 0; hoop.carried = null; hoop.loose = null; hoop.opens = 0; hoop.place(); kitty.fast = kitty.heeds = false; kitty.leapSpin = 0; kitty.tour = !!catWant || touring; kitty.wait = Math.max(kitty.wait, 4) }
    function dunkStep(dt) {
        if (mode !== "roam" || panel) { endDunk(); return }
        dunkT += dt
        const d = Logic.DUNKS[dunkHow]
        if (dunk === 1) {
            // The ball is in your fist, up where you see it. On a mark you stop, and turn to where she will start from.
            tossT = Math.min(tossT, tossHeld); hoop.carried = hand().at
            if (!glide && !goTo) for (const m of dunkMarks) { const at = Logic.SPOTS[Logic.DUNKS[m.how].spot]; if (Math.hypot(me.x - at.x, me.z - at.z) < 0.30) { dunkAt(m.how); break } }
            if (dunk === 1 && dunkT > 90) { endDunk(); say("You put the ball back.") }
            return
        }
        if (!glide && catLine < 0) catWatching(dt)                                    // (while she speaks, your eyes are on her as it is)
        if (dunk === 2) {
            tossT = Math.min(tossT, tossHeld); hoop.carried = hand().at                       // (you hold the ball for as long as she takes)
            // She goes to where there is room to stretch, says so, and stretches; then to where she takes the ball, and sits.
            // (heeds: wherever she sits she turns to you, and so has the ball coming towards her)
            kitty.tour = kitty.heeds = true; dunkAsk -= dt
            // (not before you are on your mark and have turned to her; and the ball not before she has said it: at most a few seconds)
            const resting = kitty.mode === "rest", to = dunkWarm < 2 ? d.warm || d.wait : d.wait
            dunkSeen = dunkWarm === 0 && resting && kitty.place === to && !glide ? dunkSeen + dt : 0
            if (dunkWarm > 0) dunkSaid += dt
            if (dunkWarm === 0 && dunkSeen > 0.45) { if (Logic.catWarm(kitty)) { dunkWarm = 1; dunkSaid = 0; dunkWord() } }
            else if (dunkWarm === 1 && resting) dunkWarm = 2
            else if (dunkWarm === 2 && resting && kitty.place === to && kitty.sit > 0.6 && !glide && (catLine < 0 || dunkSaid > 5.5)) dunk = 3
            else if (dunkWarm !== 1 && resting && kitty.place !== to && dunkAsk <= 0) { dunkAsk = 0.6; kitty.hurry = kitty.fast = true; Logic.catSend(kitty, to, me) }
            if (dunk === 2 && dunkT > 40) { endDunk(); say("Bagira does not come. You put the ball back.") }
        } else if (dunk === 3) {
            const at = hand().at
            hoop.carried = at
            if (tossT >= tossLen * 0.52) { const to = Logic.catJaws(kitty); dunk = 4; dunkT = 0; dunkFrom = at; dunkFar = Math.hypot(to[0] - at[0], to[1] - at[1], to[2] - at[2]) }
        } else if (dunk === 4) {
            const k = Math.min(1, dunkT / (0.42 + 0.12 * dunkFar)), to = Logic.catJaws(kitty)
            if (k > 0.5 && kitty.meow <= 0) kitty.meow = 0.5                          // (her mouth opens for it)
            hoop.carried = [0, 1, 2].map((i) => dunkFrom[i] + (to[i] - dunkFrom[i]) * k + (i === 1 ? (0.16 + 0.10 * dunkFar) * Math.sin(Math.PI * k) : 0))
            if (k === 1) { kitty.meow = 0; dunk = 5; dunkT = 0; Logic.catDunk(kitty, dunkHow) }
        } else if (dunk === 5) {
            hoop.carried = Logic.catJaws(kitty)
            if (Logic.CAT_PLACES[kitty.place].top) { dunk = 6; dunkT = 0; if (d.dives) sound("dart"); else hoop.dunked(d.slam) }           // (her paws are on the rim: the ball goes in; or it goes through in her teeth, and she after it)
            else if (dunkT > 9) endDunk()                                             // (somebody stood in her way)
        } else {
            if (d.dives && !hoop.loose) { if (!kitty.dunks) hoop.dropped(Logic.catJaws(kitty)) }
            else hoop.falls(hoop.loose, dt)                                                    // (she hangs from the rim, lets go, and lands: logic.mjs)
            if (dunkT > (d.slam ? 2.2 : 1.7)) { const how = dunkHow; endDunk(); hoop.fresh(how); toGame("hoop") }
        }
    }
    property var dunkFrom: [0, 0, 0]
    // (your eyes: on her until she is well on her way, then on the ring)
    function dunkLeap() {
        if (dunk > 5) return dunkHow !== "chair" || dunkT < 0.12                      // (through the ring and down to the floor: your eyes go with her)
        if (dunk !== 5) return false
        const l = Logic.catLeap(kitty)
        return !!l && (dunkHow === "spin" || l.u > (dunkHow === "chair" ? 0.5 : 0.8))
    }
    // Where a place in the room is in the window (and in z how far before you it lies: behind you it is less than nothing).
    function onView(x, y, z) {
        const cp = Math.cos(pitch), sp = Math.sin(pitch), cy = Math.cos(yaw), sy = Math.sin(yaw)
        const f = [-sy * cp, sp, -cy * cp], r = [cy, 0, -sy], u = [r[1] * f[2] - r[2] * f[1], r[2] * f[0] - r[0] * f[2], r[0] * f[1] - r[1] * f[0]]
        const d = [x - px, y - (py + Logic.EYE - sit - crouch), z - pz], deep = d[0] * f[0] + d[1] * f[1] + d[2] * f[2], unit = height / 2 / fov
        return Qt.vector3d(width / 2 + (d[0] * r[0] + d[2] * r[2]) / deep * unit, height / 2 - (d[0] * u[0] + d[1] * u[1] + d[2] * u[2]) / deep * unit, deep)
    }
    function tryHoop() {                        // (you may ask her at any time, whether she has offered a game or not)
        if (hoop.open) toGame("hoop"); else invite()                                 // (open: you went away in the middle of a game)
    }
    function huntStep(dt) {
        if (hunt > 5) { musHunt(dt); return }
        const free = party && !offStage && !dartsCat && !dunk && mode === "roam" && !petGo && now - pettedAt > petLen + 6 && !play && !touring && !catWant && !meal && !tourWanted && catLine < 0
        if (!free) { endHunt(); return }
        huntT += dt
        const there = kitty.mode === "rest" && (kitty.place === "toyA" || kitty.place === "toyB")
        if (hunt === 0) { hunt = 1; huntT = 0; kitty.tour = true }
        else if (hunt === 1) {
            if (kitty.mode !== "rest" || huntT < 0.3) return
            huntAt = [-2.1 + Math.random() * 3.2, -0.9 + Math.random() * 2.6]
            if (Logic.catPlay(kitty, huntAt[0], huntAt[1])) { kitty.fast = true; hunt = 2 }
            huntT = 0
        } else if (hunt === 2) {
            if (there) { kitty.crouch = 0.6; hunt = 3; huntT = 0 }
            else if (huntT > 12 || (kitty.mode === "rest" && huntT > 2)) { hunt = 1; huntT = 0 }
        } else if (hunt === 3) {
            if (huntT > 0.6) { hunt = Logic.catPounce(kitty, huntAt[0], huntAt[1]) ? 4 : 5; huntT = 0 }
        } else if (hunt === 4) {
            if (kitty.mode === "rest" || huntT > 5) { hunt = 5; huntT = 0; if (Math.random() < 0.2) kitty.voice = "chirrup" }
        } else if (huntT > 0.5 + Math.random() * 1.2) { hunt = 1; huntT = 0 }
    }
    // A treat: F, with her under the middle of your view. You take one from your pocket and toss it to her;
    // it lands and skitters, she comes to it at a run, gets down to it and eats it.
    function catActs(what) { if (kitty.mode === "rest" && kitty.actT === 0) kitty.act = what }      // what the words say she does with her head, she does
    // What she has her eye on: the wool, the treat (from the moment it is in your hand), the spot of light.
    function catMark() {
        if (play && ball.y > -1) return [ball.x, ball.y, ball.z]
        if (meal && bit.y > -1) return [bit.x, bit.y, bit.z]
        if (hunt === 6) return [mus.x, 0.03, mus.z]
        return hunt > 1 && hunt < 5 ? [huntAt[0], 0.01, huntAt[1]] : null
    }
    property real fedAt: -999
    property real bowlFood: 0.4         // how full her food bowl is, 0..1: a little less while she is at it
    property int meal: 0                // 0 no; 1 the treat is in your hand; 2 in the air or on the floor; 3 she is coming for it; 4 she is eating
    property real mealT: 0
    property bool mealTold: false       // you have been told that you are in her way
    property bool mealOwed: false       // she asked for this one, and says so when she has eaten it
    property var bit: ({ x: 0, y: -9, z: 0, vx: 0, vy: 0, vz: 0, spin: 0, still: true, r: 0.013, grip: 4.5, bounce: 0.25 })
    property vector4d treatAt: Qt.vector4d(0, -9, 0, 0)
    function feedCat() {
        if (meal) { say("One at a time."); return }
        if (dunk) { say("Your hand is full."); return }
        if (play || tossT < tossLen) { say("Your hand is full of wool."); return }
        if (petT < petLen) { say("Your hand is full of cat."); return }
        if (catWant === "pet") { catActs("away"); say("Bagira turns her head away from the treat. It was a scratch she asked for (E)."); return }
        if (catWant !== "feed" && now - fedAt < 25) { catActs("pocket"); say("Bagira has just had one. She looks at your pocket, then at you, and waits."); return }
        mealOwed = catWant === "feed"
        if (drinkT < drinkLen || touchT < touchLen) { say("Your hand is full."); return }
        const left = touring || tourWanted
        if (touring) endTour()
        if (tourWanted) tourUnwanted()
        if (hunt) endHunt()
        meal = 1; mealT = 0; mealTold = false; tossT = 0; kitty.tour = true
        say(left ? "You take a treat from your pocket. The tour is over: Bagira has other plans." : "You take a treat from your pocket. Bagira is suddenly very attentive.")
    }
    function mealDone(ate) {
        meal = 0; bit.y = -9; bit.still = true; treatAt = Qt.vector4d(0, -9, 0, 0)
        kitty.fast = false; kitty.crouch = 0; kitty.feed = 0; kitty.hurry = false; kitty.tour = !!catWant || touring; kitty.washIn = 3
        if (!ate) { mealOwed = false; return }
        fedAt = now
        if (mealOwed) { mealOwed = false; catGiven("feed") }
        else { Logic.catPet(kitty); sound("purr"); say("Bagira eats it in two bites, and looks at your pocket for the next.") }
    }
    function mealStep(dt) {
        if (mode !== "roam") { mealDone(false); return }
        mealT += dt
        const there = kitty.mode === "rest" && (kitty.place === "toyA" || kitty.place === "toyB")
        if (meal === 1) {
            const h = hand()
            if (tossT < tossLen * 0.52) { bit.x = h.at[0]; bit.y = h.at[1]; bit.z = h.at[2]; bit.still = true; treatAt = Qt.vector4d(bit.x, bit.y, bit.z, 1) }
            else {                                                     // out of your hand, to where you look (to her, if that is her): it lands a little short and skitters on
                Logic.tossTreat(bit, h.at, [me.x, Logic.EYE + me.y - sit, me.z], h.f, kitty)
                meal = 2; mealT = 0
            }
        } else if (meal === 2) {
            if (kitty.mode !== "rest") { catBreaksOff(); mealT = 0; return }
            if (bit.still && Logic.catPlay(kitty, bit.x, bit.z, 0.25)) { kitty.fast = true; meal = 3; mealT = 0 }
            else if (mealT > 9) { mealDone(false); say("The treat has rolled where Bagira will not go. She looks at you as if that were your doing.") }
        } else if (meal === 3) {
            if (there) { kitty.feed = 1; meal = 4; mealT = 0; return }
            if (kitty.barred) { if (!mealTold) { mealTold = true; say("You are standing between Bagira and her treat.") } mealT -= dt * 0.7 }      // (she waits for you to step aside, and not for ever)
            if (mealT > 14 || (kitty.mode === "rest" && mealT > 3)) { mealDone(false); say("Bagira gives up on the treat, and pretends she never wanted it.") }
        } else {
            if (mealT > 1.0 && bit.y > 0) { bit.y = -9; treatAt = Qt.vector4d(0, -9, 0, 0) }      // (her mouth is on it)
            if (mealT > 2.5) mealDone(true)
        }
    }
    property var catLines: []
    property int catLine: -1            // which line she is on; -1: she is not talking
    property real catLineT: 0
    property string catSaid: ""
    property string catSaidShown: ""         // (her words stay while the card fades)
    onCatSaidChanged: if (catSaid !== "") catSaidShown = catSaid
    // In the doorway, when nothing has been done for a while, she says a word: written over her picture, and aloud
    // unless she is muted. The first is the way in; three in a visit at the most, and none of them twice running.
    // (The same in the still view and in the full room: it is her picture that talks, and the room's clock is not asked.)
    readonly property var doorLines: ["Mrr. Press T and I show you round. Ninety seconds.",
                                      "In or out? I can stand in a doorway all day. Can you?",
                                      "The wool is mine. Press G and I may let you throw it.",
                                      "Come in, you are letting the warm out."]
    property string doorSaid: ""
    property string doorSaidShown: ""
    onDoorSaidChanged: if (doorSaid !== "") doorSaidShown = doorSaid
    property int doorSpoke: 0                // how many she has said in this visit
    property int doorLast: -1
    function doorSpeak(random) {
        if (!door.shown || doorSaid !== "" || doorSpoke >= 3 || wanted || covered || arrivals.length || notice !== "") return false
        const r = Math.max(0, Math.min(0.999, random === undefined ? Math.random() : random))
        let i = 0
        if (doorSpoke > 0) { i = 1 + Math.floor(r * (doorLines.length - 1)); if (i === doorLast) i = 1 + i % (doorLines.length - 1) }
        doorSaid = her(doorLines[i])
        if (!doorCard.clear()) { doorSaid = ""; doorSpoke = 3; return false }       // (a window with no room over her: she keeps it to herself)
        doorLast = i; doorSpoke += 1
        doorOff.interval = Math.round(1000 * (lineSecs(doorSaid) + 1.6)); doorOff.restart()
        catAloud(doorSaid)
        return true
    }
    function doorHush() { if (doorSaid === "") return; doorSaid = ""; doorOff.stop(); catAloud("") }
    Timer { id: doorOff; onTriggered: root.doorSaid = "" }
    readonly property alias doorWait: doorIdle       // (how long she waits, and whether she is waiting)
    Timer {
        id: doorIdle
        interval: root.doorSpoke ? 20000 : 7000; repeat: true
        running: door.shown && root.fade > 0.99 && root.visible && root.inFront && !root.covered && root.doorSaid === "" && root.doorSpoke < 3 && Qt.application.state === Qt.ApplicationActive
        onTriggered: if (Date.now() - looker.heard < 2500) restart(); else root.doorSpeak()      // (not into a hand that is on its way somewhere; and again later, if this was no moment for it)
    }
    Connections { target: door; function onShownChanged() { if (!door.shown) root.doorHush() } }
    property bool catWatch: false       // your view is following her face (until you look somewhere else yourself)
    property var catSetYaw: null        // where that following last left your view
    property real catSetPitch: 0
    // How long a line stays up: as long as the voice takes to say it, and a breath. Measured on the system
    // voice at the speed the core asks for: 47 ms a letter, half a second at a full stop or a colon, a fifth
    // at a comma. (Too short, and the next line cut the last words off; before the core cut it, they talked
    // over each other.)
    function lineSecs(l) { const own = Lang.serbian && Srpski.seconds(l) || English.seconds(l); return own ? own + 0.5 : 0.45 + l.length * 0.047 + (l.match(/[.:!?]/g) || []).length * 0.52 + (l.match(/,/g) || []).length * 0.19 }
    function catTalks(lines, aside) {                  // aside: a word in passing (a reminder): your eyes stay where they are
        if (!aside) { catWatch = true; catSetYaw = null }
        if (Lang.serbian) lines = Srpski.allSerbian(lines) || lines
        let secs = 1.5
        for (const l of lines) secs += lineSecs(l) + 0.2
        catPassing = false
        catLines = lines; catLine = 0; catLineT = touring ? -0.05 : -1.2; catSaid = ""     // a moment for her to sit up and for you to turn (on the tour she comes up talking)
        notice = ""
        Logic.catSpeak(kitty, secs + 1.2)
    }
    // You are in her way. She goes round you and says so in passing, not each time; where you leave her no room she asks you to
    // move, and waits a moment for it. (On her tour she has her own way of saying it: tourStep.)
    readonly property var wayRound: ["Mrr. You are standing in my way.", "Mrr. That is my road you are on.", "Mrr. Could you move? No? I will, then."]
    readonly property var wayBarred: ["Mrr. You are standing in my way.", "Mrr. I go round nobody. Move.", "Mrr. Move a little. I have somewhere to be."]
    property bool catPassing: false      // what she is saying she says on her feet
    property real wayRest: 0             // for so many seconds she goes round you without a word
    function asksWay(how) {
        if (touring || tourWanted > 0 || mode !== "roam" || panel || seat || quiet || filming || lesson || play || petGo || petT < petLen || oneMore || catLine >= 0 || how === "round" && wayRest > 0) return
        wayRest = 20
        catTalks_ -= 1                                                   // (no story, and she wants nothing for it)
        catTalks([catPick(how === "round" ? wayRound : wayBarred)], true)
        catLineT = -0.1; catPassing = true; Logic.catSpeak(kitty, 0)     // (at once, and on her feet: said on her way, not a talk she sits down for)
        if (how === "barred") kitty.asked = lineSecs(catLines[0]) + 1.5
    }
    // Her own voice: heard, where the Shelf's core can play it, and written small where a film would put it.
    function catVoice(kind) {
        sound(kind)
        if (catLine >= 0 || play === 4 && !woolYours) return           // (nor over the game: heard, but not written across it)
        catSaid = (kind === "meow" ? "Mrr. Meow." : kind === "chirrup" ? "Meow. Meow." : "Mrrrr.").replace(/Meow/g, Lang.serbian ? "Mjau" : "Meow")    // (as the recordings go)
        catVoiceOff.restart()
    }
    Timer { id: catVoiceOff; interval: 1900; onTriggered: if (root.catLine < 0) root.catSaid = "" }
    function catHush() { if (catLine >= 0) catAloud(""); catLine = -1; catSaid = ""; catLines = []; Logic.catSpeak(kitty, 0) }     // you left the room for its menu: she keeps the rest to herself
    // Said aloud as it is written, but for what the voice gets wrong: her "Mrr" and "Meow" (she has
    // her own voice for those) her name, which it reads right in its English spelling, and rakija, which it reads with an English J. "" stops the voice.
    function catAloud(text) {
        if (catMuted && text) return
        // (a Serbian line is a recording, or it is only read: no English voice is ever given one)
        const own = Lang.serbian && text ? Srpski.spoken(text) : null
        if (own && lib && lib.herVoice === "here") { lib.sayRecorded("sr/" + own.join(" ")); return }
        if (own || /^„/.test(text)) text = ""
        const words = String(text).replace(/\b(?:Mrr+|Meow)\b[.,]?\s*/g, "").replace(/\bBagira\b/g, "Bagheera").replace(/\b([Rr])akija/g, "$1akiya")
        const line = text ? English.spoken(text) : null               // (recorded too, and in the package; what has a title or a number in it is not)
        if (line && lib && typeof lib.sayRecorded === "function") { lib.sayRecorded("en/" + line.join(" "), words); return }
        if (lib && typeof lib.speak === "function") lib.speak(words)
    }
    // What she says in Serbian where the app is in Serbian and she has a line of her own for it (serbian-lines.mjs); the others stay English.
    function her(line) { const own = Lang.serbian ? Srpski.serbian(line) : null; return own === null ? line : own }
    // A line with a title or a number in it: the recorded one does without, since a recording cannot know it.
    function herWith(line, mark, what) { return hasHers(line) ? her(line) : line.replace(mark, what) }
    function hasHers(line) { return Lang.serbian && Srpski.serbian(line) !== null }
    // Her voice for them is an extra (Library.qml: herVoice): offered once, when the app is put into Serbian, on the card that tells of a book.
    readonly property bool voiceOffer: live && !!lib && lib.voiceOffer === true
    onVoiceOfferChanged: {
        arrivals = arrivals.filter((a) => a.offer !== "voice")
        if (voiceOffer) arrivals = arrivals.concat([{ key: "voice", title: Lang.t("Her voice, about 34 MB"), work: { title: "" }, offer: "voice" }])
    }
    function answerVoice(yes) {
        if (yes) say("Her voice is on its way.")
        lib.answerVoice(yes, function (ok, words) {
            say(words, !ok)
            if (ok && catLine < 0 && doorSaid === "" && !quiet) catAloud(her("Let me warm up."))
        })
    }
    // The voice and the written line keep time. Where the Shelf's core can say whether the system's voice is
    // still talking, a line stays up until the voice has finished it and taken a breath, whatever voice and
    // speed this system has. Where it cannot (the room on its own, no voice, an older core) the line stays
    // as long as the measured voice would need.
    property int voiceLine: 0           // counts the lines shown: an answer about an earlier line is dropped
    property bool voiceHeard: false     // the core has said the voice is on this line
    property real voiceEndT: -1         // when it was found to have finished it (in the line's own time)
    property real voiceAskT: 0
    property bool voiceAsked: false
    function voiceAsk() {
        if (voiceAsked || catMuted || !lib || typeof lib.speaking !== "function") return
        const n = voiceLine
        voiceAsked = true
        lib.speaking(function (busy) {
            voiceAsked = false
            if (n !== voiceLine || catSaid === "") return
            if (busy === true) voiceHeard = true
            else if (busy === false && voiceHeard && voiceEndT < 0) voiceEndT = catLineT
        })
    }
    function catTalking(dt) {
        catLineT += dt
        const line = catLines[catLine]
        if (catSaid === "" && (catLineT >= 0 && (Logic.catSettled(kitty) || touring || catPassing || hunt === 7 || dunk === 2) || catLineT > 6)) {     // (six seconds on and still in the middle of a jump: she says it anyway)
            catSaid = line; catLineT = 0; catAloud(line)
            voiceLine += 1; voiceHeard = false; voiceEndT = -1; voiceAskT = 0.35
        } else if (catSaid !== "") {
            const need = lineSecs(line)
            voiceAskT -= dt
            if (voiceAskT <= 0 && voiceEndT < 0 && (voiceHeard ? catLineT > need * 0.45 : catLineT < 2)) { voiceAskT = voiceHeard ? 0.18 : 0.5; voiceAsk() }
            // (a voice slower than the one measured is waited for: up to twice the time and four seconds, no longer)
            if (voiceEndT >= 0 ? catLineT > voiceEndT + 0.3 : catLineT > (voiceHeard ? need * 2 + 4 : need)) {
                if (catLine + 1 < catLines.length) { catLine += 1; catSaid = ""; catLineT = -0.2 }
                else { catLine = -1; catSaid = ""; catLines = []; catTalked() }
            }
        }
        catWatching(dt)
    }
    // The view turns to her face when she starts. It is your head, though: look away and it stays where
    // you put it, and she goes on talking.
    function woolFocus() {              // in the game you look between her and the wool; while it is far from her, at her
        if (kitty.game.do === "hop") return [kitty.x, 0.30 + 0.75 * kitty.y, kitty.z]                 // (up in the air after it: up go your eyes)
        const h = Logic.catFace(kitty), d = Math.hypot(ball.x - kitty.x, ball.z - kitty.z), k = 0.5 * Math.max(0, Math.min(1, (2.6 - d) / 1.2))
        return [h[0] + (ball.x - h[0]) * k, Math.min(h[1], 0.5) * (1 - k) + 0.05 * k, h[2] + (ball.z - h[2]) * k]
    }
    function catWatching(dt) {
        if (panel || glide || !catWatch || glance && glance.from) return
        if (catSetYaw !== null && (Math.abs(me.yaw - catSetYaw) > 1e-4 || Math.abs(me.pitch - catSetPitch) > 1e-4)) { catWatch = false; return }
        // (on the tour she sometimes means you to look at the thing she is talking about, not at her)
        const stop = guided && touring && tourAt >= 0 && tourStage === "talk" ? tourStops[tourAt] : null
        const both = guided && touring && tourAt >= 0 && kitty.seesT > 0 ? tourStops[tourAt].both : null
        const shown = both ? both : guided && tourSee ? tourSee : stop && stop.look && catSaid !== "" ? stop.look[catLine - tourOff] : null
        // (while your hand is on her you look a little over her head, so that hand and head are both in view)
        const f = shown || (dunkLeap() ? [0, 1.45, 2.05] : kitty.game ? woolFocus() : Logic.catFace(kitty)), dx = f[0] - me.x - leanX * lean, dy = f[1] + (petNow > 0 ? 0.13 : 0) - (Logic.EYE + me.y - sit - crouch), dz = f[2] - me.z - leanZ * lean
        let turn = Math.atan2(-dx, -dz) - me.yaw
        while (turn > Math.PI) turn -= 2 * Math.PI
        while (turn < -Math.PI) turn += 2 * Math.PI
        const k = 1 - Math.exp(-dt * (kitty.game && kitty.game.do === "hop" ? 7 : dunk === 5 || dunk === 6 && dunkHow === "chair" ? 9 : 3.2))        // (her leap at the ring is as fast as a leap is: your eyes keep up)
        let tilt = Math.atan2(dy, Math.hypot(dx, dz)) - me.pitch
        // (your throw: the wool at your feet stays in view, above what is written at the foot of it)
        if (woolYours && kitty.game) tilt = Math.min(tilt, Math.atan2(0.05 - (Logic.EYE + me.y - sit - crouch), Math.hypot(ball.x - me.x, ball.z - me.z)) + 0.30 - me.pitch)
        turn = Logic.neck(me, turn)                             // (seated: as far round as your neck goes)
        if (Math.abs(turn) > 0.004) me.yaw += turn * k         // (once it is on her it rests there: a view that never quite arrives is never still)
        if (Math.abs(tilt) > 0.004) me.pitch = Math.max(Math.min(me.pitch, Logic.lowest(me)), me.pitch + tilt * k)
        catSetYaw = me.yaw; catSetPitch = me.pitch
    }
    // How she is just now, handed to the shader: where she stands, and every joint of her.
    function showCat() {
        const k = kitty; k.hat = festive
        const b = Logic.catBones(k, clock), m = []
        for (let i = 0; i < 192; i += 16) m.push(Qt.matrix4x4(b[i], b[i + 4], b[i + 8], b[i + 12], b[i + 1], b[i + 5], b[i + 9], b[i + 13], b[i + 2], b[i + 6], b[i + 10], b[i + 14], b[i + 3], b[i + 7], b[i + 11], b[i + 15]))
        catB = m; catAt = Qt.vector4d(k.x, k.y, k.z, k.a)
        if (dunk > 4 && k.dunks && hoop.carried) { hoop.opens = Logic.catNet(k); hoop.carried = Logic.catJaws(k) }        // (the ball is in her teeth where they are now, not where they were a frame ago)
    }
    // A scratch behind the ear: your right hand comes up to her head and works there (the shader draws it
    // while petNow runs 0 to 1, and her head, ears and tail answer it); your eyes go to her.
    // --- walking up to things, and putting your hand on them ---
    // Nothing in the room is used from across it. You walk up to it, round the furniture, your eyes on it; your
    // hand goes there; and when the finger is on it (half-way through touchNow) it happens. Any key of your own ends it.
    property var goTo: null             // { way, look, reach, then, t, last, slow }
    readonly property real touchLen: 0.85
    property real touchT: 9
    readonly property real touchNow: touchT < touchLen ? touchT / touchLen : 0
    property var touchOn: [0, 0, 0]
    property var touchThen: null
    readonly property bool handBusy: touchT < touchLen || petT < petLen || drinkT < drinkLen || tossT < tossLen || dunk > 0
    function comeTo(look, reach, stand, then) {
        petGo = null
        if (Math.hypot(me.x - look[0], me.z - look[2]) <= reach) { then(); return }
        if (seat) { standUp(() => comeTo(look, reach, stand, then)); return }      // too far to reach from your seat: you get up first
        if (glide) return
        const way = Logic.wayFound(me.x, me.z, stand[0], stand[1])
        if (!way) { say("Something stands in the way."); return }
        spend()
        goTo = { way: way, look: look, reach: reach, then: then, t: 0, last: 99, slow: 0 }
        catWatch = false
    }
    property real touchHold: 0          // how long the hand stays on it, from the middle on
    property var touchEnd: null         // what happens when the hand is back
    function touchIt(on, then, hold, end) { touchOn = on; touchThen = then; touchHold = hold || 0; touchEnd = end || null; touchT = 0 }
    function eyesTo(p, dt, rate) {
        let turn = Math.atan2(-(p[0] - me.x), -(p[2] - me.z)) - me.yaw
        while (turn > Math.PI) turn -= 2 * Math.PI
        while (turn < -Math.PI) turn += 2 * Math.PI
        const k = 1 - Math.exp(-dt * rate), tilt = Math.atan2(p[1] - (Logic.EYE + me.y - sit - crouch), Math.max(0.05, Math.hypot(p[0] - me.x, p[2] - me.z))) - me.pitch
        turn = Logic.neck(me, turn)                             // (seated: as far round as your neck goes)
        if (Math.abs(turn) > 0.004) me.yaw += turn * k
        if (Math.abs(tilt) > 0.004) me.pitch = Math.max(Math.min(me.pitch, Logic.lowest(me)), me.pitch + tilt * k)
        return Math.abs(turn) + Math.abs(tilt)
    }
    function goStep(dt) {
        const g = goTo
        g.t += dt
        const to = g.way[0], last = g.way.length === 1
        Logic.stroll(me, to[0], to[1], dt, 1.9)
        eyesTo(g.look, dt, last ? 5 : 3)
        const left = Math.hypot(me.x - to[0], me.z - to[1])
        g.slow = left > g.last - 0.002 ? g.slow + dt : 0; g.last = left
        if (!last && left < 0.3) { g.way.shift(); g.last = 99; g.slow = 0; return }
        const near = Math.hypot(me.x - g.look[0], me.z - g.look[2]) <= g.reach
        if (left < 0.08 || g.slow > 0.5 || g.t > 8 || (last && near && left < 0.15)) {
            goTo = null
            if (near) g.then(); else say("Something stands in the way.")
        }
    }
    function touchStep(dt) {
        const was = touchT, mid = touchLen * 0.5
        if (was >= mid && touchHold > 0) { touchHold -= dt; return }
        touchT += dt
        if (touchT < mid) eyesTo(touchOn, dt, 7)                         // (once it has happened your eyes are free: she may have something to say)
        if (was < mid && touchT >= mid && touchThen) { const f = touchThen; touchThen = null; f() }
        if (touchT >= touchLen && touchEnd) { const f = touchEnd; touchEnd = null; f() }
    }
    // a switch by the door: up to the wall, and a finger on it
    function press(on, then) { comeTo(on, 0.85, [on[0] * 0.92, 1.66], () => touchIt(on, then)) }
    readonly property real petLen: 3.2
    property real petT: 9
    readonly property real petNow: petT < petLen ? petT / petLen : 0
    // (then: what comes of it, said and heard when the hand is on her and not before)
    property var petThen: null
    property real pettedAt: -99         // when you last put your hand on her (she leaves the lights alone for a while)
    function petStart(then) { petT = 0; pettedAt = now; petGo = null; catWatch = true; catSetYaw = null; petThen = then }
    // To a cat on the floor you go down on your heels; to one in the armchair you bend a little; to one on
    // the desk or the sill you stay as you are. `crouch` is how far your eyes come down for it.
    property real crouch: 0
    readonly property bool petting: petT < petLen * 0.80 && kitty.mode === "rest"
    readonly property real crouchTo: petting ? Math.max(0, Math.min(0.76, Logic.EYE - sit - (kitty.y + 0.30) - 0.40)) : touchT < touchLen * 0.62 && touchOn[1] < 0.3 && !seat ? 0.74 : 0      // (or you bend for something on the floor)
    // What your feet cannot do (she is in the armchair, or on the sill behind the desk) your back does: you lean over to her.
    property real lean: 0
    readonly property real leanTo: petting ? Math.max(0, Math.min(0.42, petReach() - 0.40)) : 0
    property real leanX: 0              // the way you lean: to her
    property real leanZ: 0
    // Too far away to reach her: you walk over first, your eyes on her, and stop at arm's length. (Any key
    // of your own stops the walk; so does her getting up.)
    property var petGo: null            // { x, z, t, last, slow }: where you are walking to, to reach her
    function petReach() { return Math.hypot(me.x - kitty.x, me.z - kitty.z) }      // (across the floor: down to her you bend, up to her you stretch, as far as 1.5 m)
    function petWalk(dt) {
        const g = petGo
        g.t += dt
        if (kitty.mode !== "rest" || seat || glide || panel || g.t > 7) { petGo = null; return }
        const there = Logic.stroll(me, g.x, g.z, dt, 1.5)
        const left = Math.hypot(me.x - g.x, me.z - g.z)
        g.slow = left > g.last - 0.002 ? g.slow + dt : 0; g.last = left          // (furniture in the way: you have got as near as you can)
        catWatching(dt)
        if (there || left < 0.08 || g.slow > 0.5) {
            petGo = null
            if (petReach() <= 1.2) petCat(true); else say("She is out of reach there.")
        }
    }
    property bool clawTold: false           // caught scratching the chair, once an evening it is remarked on
    // In your lap, while you sit at the desk's computers (the cat's own doing: Logic.catStep). What the room adds: you
    // hear her purr, at her own slow pace, for as long as she lies there; and it is said when she lands, since under an
    // open card the room is not seen and she would be a weight out of nowhere.
    property bool lapHad: false             // she is in your lap now
    property real lapFor: 0                 // for how many seconds
    property real lapPurr: 0                // seconds until the next purr is heard
    property bool lapTold: false            // that she keeps the chair when you get up: said once an evening
    property bool lapWord: false            // that she has landed is still to be said
    function petCat(near) {                 // near: you have just walked up to her
        if (Logic.clawSeen(kitty)) return                                // (at the leather: she stops, looks at you, and does one more)
        if (hunt && (kitty.mode === "rest" || hunt === 7)) endHunt()
        if (petGo || petT < petLen) return                              // (already on your way to her, or your hand is on her)
        // A hand reaches what a hand can reach: not the top of the bookcases, and from a seat only what is beside it.
        if (kitty.mode === "rest" && kitty.y > 1.5) { say("Bagira looks down at you from up there. She is out of reach."); return }
        if (kitty.mode === "rest" && !seat && petReach() > 0.50 && !near) {
            const dx = me.x - kitty.x, dz = me.z - kitty.z, d = Math.max(0.01, Math.hypot(dx, dz))
            petGo = { x: kitty.x + dx / d * 0.42, z: kitty.z + dz / d * 0.42, t: 0, last: 9, slow: 0 }
            catWatch = true; catSetYaw = null
            return
        }
        if (kitty.mode === "rest" && petReach() > (seat ? 0.9 : 1.2)) { say(seat ? "Too far to reach her from your seat." : "She is out of reach there."); return }
        if (kitty.mode === "rest" && (tossT < tossLen || meal === 1 || play === 3)) { say("Your hand is full."); return }
        if (kitty.mode === "rest" && catWant === "pet") { petStart(() => catGiven("pet")); return }
        if (kitty.mode === "rest" && catWant === "feed") { catActs("duck"); say("Bagira ducks your hand. It was a treat she asked for (F)."); return }
        if (Logic.catPet(kitty)) {
            petStart(() => {
            sound("purr")
            strokes += 1
            if (!touring && !tourWanted && !quiet && catLine < 0 && strokes % 2 === 0 && nextTip(true)) petTip = "tip"             // every other stroke buys you a book (once your hand is off her: her words would lie over it)
            else if (rakijas >= 5 && catLine < 0) petTip = "line"                       // she has started talking: stroke her and she tells you about the books
            else say(catPick(["Bagira leans into your hand, and her eyes half close.", "Bagira pushes her head up under your fingers.", "Bagira purrs. You can feel it in your wrist.", "Bagira holds still. You get four more strokes, perhaps five."]))
            })
        }
        else if (touring || meal || play) say("Bagira is busy right now.")
        else if (hunt) say(hunt > 5 ? "Bagira has eyes only for Snowflake." : "Bagira has eyes only for the lights.")
        else { if (kitty.path && kitty.path.length) kitty.path = []; say("You say her name. She stops at the next good place, and looks round.") }
    }
    // your head as you walk: it dips as each foot lands and rises over it (twice a stride), and sways over the foot that carries you
    readonly property real bobUp: Math.cos(2 * stride) * 0.019 * striding
    // At the dartboard's line you look at the board alone: the view narrows to it.
    readonly property bool atDarts: panel === "darts" && !glide
    readonly property bool atHoop: panel === "hoop" && !glide
    readonly property real eyes: 0.6745            // tan(34°): a 68° view top to bottom
    property real fov: atDarts || (glide && glide.show === "darts") ? darts.fov : atHoop || (glide && glide.show === "hoop") ? hoop.fov : glanceFov || dunkFov || eyes
    Behavior on fov { enabled: root.opened && !root.still; NumberAnimation { duration: 620; easing.type: Easing.InOutCubic } }
    function toGame(name) {             // to where it is played from, from wherever you are
        const g = Logic.glideTo(me, name, Date.now(), seat ? Logic.SEATS[seat].up : null)
        g.show = name; seat = ""; held = ({}); glide = g
    }
    function inPlace(name) { const s = Logic.SPOTS[name]; return !seat && Math.hypot(px - s.x, pz - s.z) < 0.02 && Math.cos(yaw - s.yaw) > 0.9999 && Math.abs(pitch - s.pitch) < 0.01 }
    readonly property real bobSide: Math.cos(stride - 0.3) * 0.013 * striding
    property real bodyYaw: me.yaw       // which way your body faces (your eyes: me.yaw)
    property bool bodyTurns: false
    property real stride: 0             // where you are in a step, for the slight rise and fall of walking
    property real lastStep: 0
    property real striding: 0           // 0 standing, 1 walking at full pace
    property real hands: 0              // 0..1: how much of your two hands is in the view (one that does something comes by itself)
    property real handsTo: 0            // walking they swing; standing they come with your look down at yourself; seated, or looking ahead as you stand or turn, there are none
    // W (or the up arrow) held for five seconds anywhere but on your feet in the room, on the doorway's menu, seated, or with
    // a card or screen open, means "let me walk": the card closes, you stand up if you sat, and you walk on.
    property real walkHold: 0
    function walkOff() {
        if (cardless()) return
        if (mode !== "roam") setMode("roam")
        panel = ""
        if (seat) standUp()
        held.fwd = true
    }
    function step(dt) {
        now += dt
        if (tossT < tossLen) tossT += dt          // (first: what holds your arm, further down, holds it where it is then drawn. Held first and moved on after, it shook with every frame's length.)
        if (!still) { darts.step(dt); hoop.step(dt) }
        beatStep(dt)
        if (held.fwd && mode !== "intro" && (mode !== "roam" || panel || seat) && !questioned) { walkHold += dt; if (walkHold >= 5) { walkHold = 0; walkOff() } } else walkHold = 0
        frameMs += (dt * 1000 - frameMs) * 0.05
        if (upThen) offLapStep(dt)
        if (goTo && (seat || glide || panel || mode !== "roam")) goTo = null
        if (touchT < touchLen) touchStep(dt)
        if (petGo && (seat || glide || panel || mode !== "roam")) petGo = null      // you turned to something else: you do not set off to her again after it
        if (glide) {
            if (Logic.glideStep(me, glide, Date.now())) {
                const g = glide, s = g.name ? Logic.SPOTS[g.name] : null
                glide = null
                if (g.seat) seat = g.seat
                if (s && s.show) panel = s.show
                if (g.show) panel = g.show
                if (g.then) g.then()
            }
        } else if (mode === "roam" && !panel) {
            if (seat) { if (!upThen && (held.fwd || held.back || held.left || held.right)) standUp() }
            else if (goTo) goStep(dt)
            else if (petGo) petWalk(dt)
            else if (guided && (touring || tourWanted)) guideStep(dt)
            else Logic.walk(me, held, dt, lookPace)
            // the hidden pointer has reached a side of the view: keep turning, but only while the pointer is known to be there
            if (looker.ex !== 0 && (!looker.containsMouse || Date.now() - looker.heard > 4000)) looker.ex = 0
            if (looker.ex !== 0) Logic.look(me, looker.ex * Math.abs(looker.ex) * 640 * dt, 0, looker.turn)
        }
        if (held.fwd || held.back || held.left || held.right) idleT = 0; else idleT += dt
        if (idleT > 6 && !guided && (touring || tourWanted)) leadAgain()
        if (catLine >= 0) { if (mode === "roam") catTalking(dt); else catHush() }
        bookStep(dt)
        if (tourWanted) tourWait(dt)
        if (touring) tourStep(dt)
        if (dartsCat) dartsStep(dt)
        if (dunk) dunkStep(dt)
        if (catWant && !meal) catWaits(dt)
        if (meal) mealStep(dt)
        if (!bit.still && Logic.ballStep(bit, dt)) treatAt = Qt.vector4d(bit.x, bit.y, bit.z, 1)
        if (lean !== leanTo) { lean += (leanTo - lean) * Math.min(1, dt * 5.0); if (Math.abs(leanTo - lean) < 0.002) lean = leanTo }
        if (petting) { const d = Math.max(0.01, petReach()); leanX = (kitty.x - me.x) / d; leanZ = (kitty.z - me.z) / d }
        if (crouch !== crouchTo) { crouch += (crouchTo - crouch) * Math.min(1, dt * 5.5); if (Math.abs(crouchTo - crouch) < 0.002) crouch = crouchTo }
        const walking = held.fwd || held.back || held.left || held.right
        if (petT < petLen + 1.2) {                                       // (your eyes stay on her until you are up again)
            if (petT >= petLen) petT += dt
            if (catLine < 0 && !guided && mode === "roam" && !walking) catWatching(dt)
        }
        if (petTip && petT >= petLen) { const what = petTip; petTip = ""; if (!panel && catLine < 0 && !touring && !tourWanted && !catWant && !play && !meal) { if (what === "tip") tellTip(); else catTalks([catBookLine()]) } }
        if (petThen && petT >= petLen * 0.2) { const f = petThen; petThen = null; if (petT < petLen * 0.8) f() }
        if (petT < petLen) { petT += dt; kitty.purr = Math.max(kitty.purr, 1.2); if ((mode !== "roam" || panel || kitty.mode !== "rest" || petReach() > 1.25 || walking) && petT < petLen * 0.84) petT = petLen * 0.84 }
        if (play) playStep(dt)
        if (mode === "roam") inFor += dt
        if (offStage) offStep(dt)
        if (party || hunt) huntStep(dt)
        const slow = Logic.woolPace(kitty), rolled = Logic.woolRun(ball, dt * slow, play === 1 && playT < 3 ? kitty : null), ballMoved = Logic.threadStep(ball, dt * slow) || rolled
        if (ballMoved) { if (sees(ball.x, ball.y, ball.z, 0.5, 0.5)) showWool(); else woolLate = true }      // (behind your back it is not drawn again for each roll)
        if (play && play !== 3 && !goTo && !petGo && touchT >= touchLen && catLine < 0 && !guided && mode === "roam" && !walking) catWatching(dt)
        if (glance) glanceStep(dt, walking)
        Logic.fall(me, dt)
        const sitTo = glide && glide.seat ? Logic.SEATS[glide.seat].drop * (glide.via ? glide.sitK : 1) : (seat ? Logic.SEATS[seat].drop : 0)
        me.seatYaw = seat && !glide ? Logic.SEATS[seat].yaw : undefined
        if (sit !== sitTo) { sit += (sitTo - sit) * Math.min(1, dt * 5.5); if (Math.abs(sitTo - sit) < 0.002) sit = sitTo }
        me.sit = sit; me.low = crouch; me.cat = kitty
        const pace = Math.hypot(me.vx, me.vz)
        const beat = Math.floor((stride - 1.5708) / Math.PI)                // (a heel comes down each time this goes up by one: see the legs in the shader)
        if (beat !== stepBeat) { stepBeat = beat; if (striding > 0.22 && me.y < 0.001 && !seat && mode === "roam") sound("step" + (1 + ((beat % 4) + 4) % 4)) }
        if (me.y > 0.05) inAir = true; else if (inAir && me.y === 0) { inAir = false; if (mode === "roam") sound("step2") }
        const swing = bodyTurns && pace < 0.15 && !seat ? 0.45 : mode === "roam" && me.y < 0.001 ? Math.min(1, pace / Logic.WALK) : 0
        striding += (swing - striding) * Math.min(1, dt * (swing < striding ? 12 : 7))
        if (swing < 0.02 && striding < 0.02) striding = 0           // come to rest, so a still view stays still
        const down = Math.max(0, Math.min(1, (-0.38 - me.pitch) / 0.28))
        handsTo = mode !== "roam" || seat ? 0 : Math.max(pace < 0.15 ? 0 : swing, down * down * (3 - 2 * down))
        if (hands !== handsTo) { hands += (handsTo - hands) * Math.min(1, dt * 6); if (Math.abs(handsTo - hands) < 0.02) hands = handsTo }
        // Steps come at a walker's rate (a little over two a second at full pace, fewer when you go slowly),
        // not at one for every half metre: the room is crossed quickly, and legs that kept up would blur.
        // (Going backwards they go backwards too.)
        const onward = -(me.vx * Math.sin(bodyYaw) + me.vz * Math.cos(bodyYaw))
        if (pace > 0.03) stride += dt * 7.6 * Math.pow(Math.min(1, pace / Logic.WALK), 0.55) * (onward < -0.3 * pace ? -1 : 1)
        // Your body: seated it faces as the seat does; walking it goes with you; standing it stays while you look
        // about, and steps round after you when your head has gone too far.
        {
            const near = (a) => Math.atan2(Math.sin(a), Math.cos(a))
            const off = near(me.yaw - bodyYaw)
            if (me.pitch > -0.2 && !seat) { bodyYaw = me.yaw; bodyTurns = false }      // (looking ahead you see nothing of yourself: no steps to show)
            else if (seat && !glide) bodyYaw += near(Logic.SEATS[seat].yaw - bodyYaw) * Math.min(1, dt * 8)
            else {
                if (Math.abs(off) > 0.72) bodyTurns = true
                else if (Math.abs(off) < 0.04) bodyTurns = false
                if (bodyTurns || pace > 0.15 || glide || goTo || petGo) { bodyYaw += off * Math.min(1, dt * (pace > 0.15 ? 12 : 7)); if (pace <= 0.15 && Math.abs(off) > 0.12) stride += dt * 6.5 }
            }
        }
        sync()
        // The room is drawn again when the view has moved. While you stand still only slow things change
        // (rain on the glass, the screens, the grain), and twenty pictures a second carry those: a third of the work.
        const up = mode === "roam" && me.y > 0.001 ? 1 : 0          // off the floor: the arms go up with you, and come down as you land
        if (leap !== up) { leap += (up - leap) * Math.min(1, dt * (up ? 16 : 7)); if (Math.abs(up - leap) < 0.004) leap = up }
        if (drinkT < drinkLen || askSoon || oneMore || pouring) drinking(dt)
        if (dizzyT < 3) { dizzyT += dt; if (dizzyT >= 3) sips = 0 }      // (and the bottle is as full as it was: it is that kind of bottle)
        const ringing = flip < 3
        if (ringing) flip += dt
        const partyTo = party ? 1 : 0
        if (partyLevel !== partyTo) { partyLevel += (partyTo - partyLevel) * (1 - Math.exp(-dt * 2.6)); if (Math.abs(partyTo - partyLevel) < 0.003) partyLevel = partyTo }
        if (partyLevel > 0 && !roomHeld) spin = (spin + dt * 0.55 * partyLevel) % (2 * Math.PI)
        if (kitty.place === "bowl" && kitty.eat > 0.7 && !meal && bowlFood > 0.1 && !roomHeld) bowlFood -= dt * 0.004      // (only while her head is down in it)
        if (door.shown && !still && (catAside += dt) > 0.5) {             // the menu lies over the left of the room, and she would sit half behind it: she goes up on the armchair, in plain view, while it is open
            catAside = 0
            if (kitty.mode === "rest" && !kitty.tour) { if (kitty.x < 0.9 && kitty.z < 1) Logic.catSend(kitty, "back", me); else kitty.wait = Math.max(kitty.wait, 3) }
        }
        kitty.mark = catMark(); kitty.petted = petNow
        kitty.called = !!petGo || petT < petLen + 0.6
        kitty.free = !touring && !meal                                    // barred by you, she may give a way up (but not on her tour, and not for a treat)
        kitty.says = catLine >= 0 && catSaid !== ""                      // (her mouth goes with her words, sitting or on her way)
        if (lesson && panel === "studio" && kitty.mode === "rest" && !kitty.tour && !meal) {       // a lesson: she comes to your chair, wherever she was, and stays beside it
            if (kitty.place === "easel0") kitty.wait = Math.max(kitty.wait, 8); else Logic.catSend(kitty, "easel0", me)
        }
        const catMoved = Logic.catStep(kitty, dt * slow, me, glide && glide.seat ? glide.seat : seat)
        if (wayRest > 0) wayRest -= dt
        if (kitty.inWay !== "") { const how = kitty.inWay; kitty.inWay = ""; asksWay(how) }
        if (play === 4) showWool()                                       // (it goes where her paws have it)
        const musMoved = musStep(dt)
        if (kitty.claw > 0.5 && kitty.bout && kitty.bout.seen && !clawTold) { clawTold = true; say("Bagira knows you are watching. One more, then.") }
        if (kitty.voice !== "") { const v = kitty.voice; kitty.voice = ""; catVoice(v) }
        if (kitty.place === "lap" && kitty.mode === "rest" && seat === "desk") {
            if (!lapHad) { lapHad = true; lapFor = 0; lapPurr = 2.6; lapWord = true }
            // (said as soon as the line is free, so that nothing a card is telling you is cut off; after a few seconds it is no news)
            if (lapWord && notice === "") {
                lapWord = false
                say(catPick(["Bagira steps into your lap, looks up at you, and lies down across it. You are furniture now.", "A warm weight settles in your lap: Bagira. She purrs. Carry on, carefully.", "Bagira has taken your lap. The chair was hers anyway."]), true)
            } else if (lapFor > 6) lapWord = false
            // (Her purr is a recording of a little over three seconds. Settling in she purrs breath after breath; later, dozing,
            // every other one. Not over her own words, and not over the purr your hand gets out of her.)
            lapFor += dt; lapPurr -= dt
            if (petT < petLen) lapPurr = Math.max(lapPurr, 3.5)
            if (lapPurr <= 0 && catLine < 0) { sound("purr"); lapPurr = lapFor < 40 ? 3.5 : 7 }
        } else if (lapHad) {
            lapHad = false
            lapWord = false
            if (!lapTold && notice === "") { lapTold = true; say(kitty.place === "office" ? "Bagira stays where it is warm. The chair is hers again." : "Bagira gets down first. You were only the furniture.") }
        }
        // Bagira, the wool and a treat are small things in a still view, and it stays sharp for them. Only when
        // she walks or plays in front of you, and a sharp picture takes this machine too long, is it drawn as if you moved.
        const catSeen = sees(kitty.x, kitty.y, kitty.z, 0.9, 0.8), musNear = (musMoved || musSeen) && sees(mus.x, 0, mus.z, 0.5, 0.4)
        const ahead = catSeen || (ballMoved && sees(ball.x, ball.y, ball.z, 0.5, 0.5))
        const dartMoved = hoop.moving || atDarts && (!!darts.flying || (darts.draw > 0 && darts.draw < 1))
        const stirred = (musMoved && musNear) || dartMoved || ahead && (catMoved || ballMoved || play === 4 || meal > 1)
        // What the clock alone moves: the city in the window, the screens and the hatch's lamp on the desk's wall, Bagira's
        // breath, the mouse, your own hands, the party's lights, a head that swims. With none of them in the view a still
        // picture has nothing to change, and it is not worked out again 20 times a second.
        const W = Logic.LIVE_WALL
        lively = still || wanted !== "" || fade < 0.999 || awakeFor < 6 || partyLevel > 0 || dizzy > 0 || hands > 0.02 || catSeen || musNear || play > 0 || meal > 0
            || Logic.inView(px, py + Logic.EYE - sit - crouch, pz, yaw, Math.min(1.45, pitch + sipTilt), fov, width / Math.max(1, height), W[0], W[1], W[2], W[3], W[4], W[5], 0.3)
        restedFor = cardOver && !touring && !glide && fade > 0.999 && px === seen[0] && py === seen[1] && pz === seen[2] && yaw === seen[3] && pitch === seen[4] && sit === seen[6] ? restedFor + dt : 0
        roomHeld = restedFor > 0.5
        const moved = !roomHeld && ((stirred && stillMs > 25 && (kitty.mode === "go" || ballMoved || (musMoved && musNear) || dartMoved || play > 0)) || play === 3 || tossT < tossLen || petT < petLen || crouch !== crouchTo || lean !== leanTo || hands !== handsTo || touchT < touchLen || px !== seen[0] || py !== seen[1] || pz !== seen[2] || yaw !== seen[3] || pitch !== seen[4] || striding !== seen[5] || sit !== seen[6] || fov !== seen[7] || fade < 0.999 || ringing || partyLevel > 0 || leap > 0 || dizzyT < 3 || pouring || drinkT < drinkLen)
        if (moved) seen = [px, py, pz, yaw, pitch, striding, sit, fov]
        if (stillFor > 0.3 && clock === lastStep) stillMs = dt * 1000       // the last picture was a sharp one: what it took
        lastStep = now
        // (a machine that needs long for a sharp picture draws fewer of them, so it is free when you move;
        // behind another window, four a second are enough)
        if (!roomHeld && (moved || lively && now - clock >= (windowActive ? (stillMs > 19 ? stillMs * (stirred ? 0.002 : 0.004) : stirred ? 0.03 : 0.049) : 0.25))) clock = now
        if (!roomHeld && (catMoved && catSeen || clock === now)) showCat()               // (her breath and the end of her tail go with the room's clock; behind your back she walks unseen)
        if (clock === now) { if (woolLate) { woolLate = false; showWool() } if (musLate) showMus(); if (mode === "roam" && !panel) inFist() }      // (your arm breathes with this clock, and what it holds goes with it)
        if (fade > 0.999 && awakeFor < 6) awakeFor += dt
        if (moved && fade > 0.999) {
            stillFor = 0
            if (++movedFor > 2 && awakeFor >= 6 && windowActive) {      // (the first ones still pay for the sharp picture before them)
                movingMs += (Math.min(dt, 0.1) * 1000 - movingMs) * 0.035; smoothFor += dt
                if (movingMs > 22 && movingScale > leastScale) {            // under 45 a second: too much for this machine
                    movingScale = Math.max(leastScale, movingScale * 0.85)
                    movingMs = 17.5; smoothFor = 0; patience = Math.min(120, patience * 2)
                }
            }
        } else {
            stillFor += dt
            if (stillFor > 0.15 && movedFor) {
                movedFor = 0
                if (smoothFor > patience && movingMs < 18.5 && movingScale < 1) { movingScale = Math.min(1, movingScale / 0.85); movingMs = 17.5; smoothFor = 0 }
            }
        }
        renderScale = stillFor > 0.15 && !still ? 1 : movingScale
        const on = mode === "roam" && !panel ? Logic.pick(me, 0, 0, 1, 0.6745, 3.2) : null      // what the middle of your view is on
        if ((on && on[0]) !== (aimed && aimed[0])) aimed = on
    }

    // --- the room --------------------------------------------------------------------------------------
    Image { id: floorImg;    source: root.drawing ? "tex/floor.jpg" : "";    visible: false; mipmap: true; asynchronous: true }
    // the randomness brick and wood are drawn from: a small picture laid over them again and again
    Image { id: noiseImg; source: "tex/noise.png"; visible: false }
    ShaderEffectSource { id: noiseSrc; sourceItem: noiseImg; textureSize: Qt.size(256, 256); wrapMode: ShaderEffectSource.Repeat; mipmap: true; live: false; visible: false }
    Image { id: leatherImg;  source: root.drawing ? "tex/leather.jpg" : "";  visible: false; mipmap: true; asynchronous: true }
    Image { id: paintingImg; source: root.drawing ? "tex/painting.jpg" : ""; visible: false; mipmap: true; asynchronous: true }
    // --- this machine's blockchain node, if it runs one ----------------------------------------------
    // (All that is asked of it, and every order it takes, is in Chain.qml.)
    Chain {
        id: link
        objectName: "chain.link"
        lib: root.lib; live: root.live
        watching: root.panel === "node" && root.sysTab === "chain"
        logWanted: watching && !root.nodeLogHeld
        logLines: root.trayOpen ? 300 : 1
        near: Math.hypot(root.px - 0.14, root.pz + 1.9) < 2.2
        awake: root.live && root.visible && root.inFront && !root.covered && root.opened
    }
    readonly property var chain: link.chain
    readonly property string chainSays: !chain ? (link.stage === "away" || link.stage === "off" ? "offline" : link.stage) : (chain.state === "Online" ? "online" : "syncing") + "  ·  block " + figure(chain.height) + (chain.peers >= 0 ? "  ·  " + chain.peers + (chain.peers === 1 ? " peer" : " peers") : "")
    function figure(n) { return Node.figure(n) }
    function askChain() { link.ask() }
    property string sysTab: "chain"         // the System screen: "chain" this machine's blockchain node, "app" the Shelf's own dashboard
    property string nodeTab: "node"         // the page of the node's window
    property bool trayOpen: false          // the log at its foot, unfolded
    property string blockOpen: ""           // the block whose details are shown
    property bool nodeLogBad: false         // of that log only what went wrong
    property bool nodeLogHeld: false        // scrolled back in it: it waits until you are at its foot again
    property string nodeAsk: ""             // "stop" or "restart": asked before it is done

    // What the three computers on the desk show, drawn here and laid on their tubes by the room's shader: this
    // machine's blockchain node (the right one), where books come from the web (the left one) and the wiki (the
    // middle one). Three tiles side by side, in that order.
    // (In the room's own colours and lettering, as every card is: labels and data in mono, headings in the display face.)
    component Glass: Text { textFormat: Text.PlainText; font.family: root.mono; font.pixelSize: 34; font.weight: root.labelWeight; color: root.grey }
    component Camp: Text { textFormat: Text.PlainText; font.family: root.sans; font.pixelSize: 34; color: "#969696" }
    component Bit: Image { property real from: 0; property real wide: 160; property real tall: 160; property real down: 0; source: "tex/running.png"; sourceClipRect: Qt.rect(from, down, wide, tall); mipmap: true; onStatusChanged: tubesSrc.scheduleUpdate() }
    Item {
        id: tubes
        width: 3072; height: 768; visible: false
        readonly property var here: root.chain
        readonly property bool up: !!here && here.state === "Online"
        readonly property string words: JSON.stringify(root.chain)
        onWordsChanged: tubesSrc.scheduleUpdate()
        Connections { target: root; function onSerifChanged() { tubesSrc.scheduleUpdate() } function onMonoChanged() { tubesSrc.scheduleUpdate() } }
        Rectangle { anchors.fill: parent; color: Qt.darker(root.ink, 1.35) }
        Item {                                                            // (a small tube seen from across the room: a few things, large)
            width: 1024; height: 768; clip: true
            // Logos Basecamp as it is, drawn small: its side bar (the Logos mark, the camp, the app you are in with the
            // bar beside it, the other one that runs, the three buttons at the foot), its tabs, and in it the
            // Blockchain app. In Basecamp's own colours and lettering, not the room's: it is a picture of that window.
            Rectangle { anchors.fill: parent; color: "#171717" }
            Repeater { model: ["#FF5F57", "#FEBC2E", "#28C840"]; Rectangle { required property string modelData; required property int index; x: 34 + index * 34; y: 32; width: 22; height: 22; radius: 11; color: modelData } }
            Repeater {
                model: [["Blockchain", 176, 330], ["Parallel Shelf", 344, 360]]
                Rectangle {
                    required property var modelData
                    required property int index
                    x: 198 + index * 344; y: 14; width: modelData[2]; height: 62; radius: 16; color: index ? "#1F1F1F" : "#2F2F2F"
                    Bit { x: 18; y: 12; width: 38; height: 38; from: parent.modelData[1] }
                    Camp { x: 74; anchors.verticalCenter: parent.verticalCenter; text: parent.modelData[0]; font.pixelSize: 31; color: parent.index ? "#969696" : "#EBEBEB" }
                }
            }
            Rectangle { id: camp; x: 22; y: 90; width: 154; height: 658; radius: 34; color: "#262626" }
            Repeater { model: [190, 312, 420, 532]; Rectangle { required property int modelData; x: 34; y: modelData; width: 130; height: 3; color: "#434343" } }
            Image { source: "tex/lambda.png"; anchors.horizontalCenter: camp.horizontalCenter; y: 108; height: 66; fillMode: Image.PreserveAspectFit; mipmap: true; onStatusChanged: tubesSrc.scheduleUpdate() }
            Bit { x: 43; y: 202; width: 112; height: 97; from: 0; wide: 168; tall: 146; down: 7 }
            Text { textFormat: Text.PlainText; anchors.horizontalCenter: camp.horizontalCenter; y: 214; text: Lang.t("\u26FA"); font.pixelSize: 48 }
            Rectangle { x: 94; y: 280; width: 10; height: 10; radius: 5; color: "#ED7B58" }
            Rectangle { x: 22; y: 324; width: 8; height: 86; color: "#ED7B58" }
            Bit { x: 59; y: 327; width: 80; height: 80; from: 176 }
            Bit { x: 59; y: 436; width: 80; height: 80; from: 344 }
            Repeater { model: 3; Bit { required property int index; x: 71; y: 546 + index * 64; width: 56; height: 56; from: 512 + index * 128; wide: 120; tall: 120; down: 20 } }
            Rectangle { x: 190; y: 90; width: 812; height: 658; radius: 34; color: "#1C1C1C" }
            Camp { id: nodeSays; x: 232; y: 112; text: Lang.t(tubes.up ? "Online" : tubes.here ? "Syncing" : "Offline"); font.pixelSize: 108; font.weight: Font.Bold; color: "#FFFFFF" }
            Rectangle { x: nodeSays.x + nodeSays.width + 26; y: 172; width: 34; height: 34; radius: 17; color: tubes.up ? "#49F563" : tubes.here ? "#FEBC2E" : "#5C5C5C" }
            Camp { x: 236; y: 244; text: Lang.t(tubes.up ? "Following the chain" : tubes.here ? (Node.settling(root.chain) ? "Up to date, online soon" : "Catching up with the chain") : "The node is not running") }
            Repeater {
                model: [["Height", tubes.here ? root.figure(tubes.here.height) : "–", 232, 312, 728, 208, 118], ["Peers", root.figure(tubes.here ? tubes.here.peers : -1), 232, 540, 356, 178, 78], ["Epoch", root.figure(tubes.here ? tubes.here.epoch : -1), 604, 540, 356, 178, 78]]
                Rectangle {
                    required property var modelData
                    x: modelData[2]; y: modelData[3]; width: modelData[4]; height: modelData[5]; radius: 22; color: "#262626"
                    Camp { x: 26; y: 18; text: Lang.t(parent.modelData[0]) }
                    Camp { x: 24; y: 60; width: parent.width - 44; text: parent.modelData[1]; font.pixelSize: parent.modelData[6]; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 40; font.weight: Font.Bold; color: "#FFFFFF" }
                }
            }
        }
        // The left one is for getting books, off the ordinary web: the web's globe comes up behind an open book
        // and the words stand under it in the serif of every heading here.
        Rectangle {
            id: getBooks
            x: 1024; width: 1024; height: 768; color: root.ink
            Image { anchors.fill: parent; source: root.drawing ? "tex/getbooks.png" : ""; asynchronous: true; onStatusChanged: if (status === Image.Ready) tubesSrc.scheduleUpdate() }
            Text { textFormat: Text.PlainText; anchors.horizontalCenter: parent.horizontalCenter; anchors.baseline: parent.top; anchors.baselineOffset: 732; text: Lang.t("Get books")
                   color: root.paper; font.family: root.serif; font.pixelSize: 168; font.letterSpacing: -3 }
        }
        // The middle one: Parallel Wiki at rest. The Logos lambda, whole and in one colour, and the name under it.
        Item {
            id: wikiRest
            objectName: "wikiRest"
            x: 2048; width: 1024; height: 768; clip: true
            Rectangle { anchors.fill: parent; color: root.ink }
            Image { source: root.drawing ? "tex/lambda.png" : ""; anchors.horizontalCenter: parent.horizontalCenter; y: 66; height: 470; fillMode: Image.PreserveAspectFit; mipmap: true; smooth: true; onStatusChanged: tubesSrc.scheduleUpdate() }
            Text { textFormat: Text.PlainText; anchors.horizontalCenter: parent.horizontalCenter; anchors.baseline: parent.top; anchors.baselineOffset: 706; width: 872; horizontalAlignment: Text.AlignHCenter; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 80; text: Lang.t("Parallel Wiki"); font.family: root.serif; font.pixelSize: 160; font.letterSpacing: -3; color: root.paper }          // (as wide as the glass, whatever face there is)
        }
    }
    ShaderEffectSource { id: tubesSrc; sourceItem: tubes; textureSize: Qt.size(3072, 768); mipmap: true; live: false; visible: false }
    Image { id: woodImg;     source: root.drawing ? "tex/wood.jpg" : "";    visible: false; mipmap: true; asynchronous: true }
    Image { id: spinesImg;   source: root.drawing ? "tex/spines.jpg" : "";    visible: false; mipmap: true; asynchronous: true }
    Image { id: armsImg;     source: root.drawing ? "tex/arms.jpg" : "";      visible: false; mipmap: true; asynchronous: true }   // your arms
    Image { id: catImg;      source: root.drawing ? "tex/cat.jpg" : "";       visible: false; mipmap: true; asynchronous: true }   // the cat's face and fur
    // the light on the walls, floor and ceiling, worked out beforehand with every shadow and the room's own glow
    Image { id: lightImg;    source: root.drawing ? "tex/light.png" : "";     visible: false; mipmap: true; asynchronous: true }
    // The contributors' board's lettering, set from the list above, a millimetre to the dot: red where a letter of gold leaf
    // goes, green where a gold line goes (the shader reads the two differently). It lays them on the oak panel by the door.
    // Everything keeps to one measure, the ruled lines': no text reaches past them, and those that run the whole way end where they do.
    Item {
        id: boardArt
        width: 880; height: 1640; visible: false        // (from 1240 down: the dartboard's numbers and slates, in blue)
        readonly property int n: root.contributors.length
        readonly property int cols: n <= 7 ? 1 : (n <= 18 ? 2 : 3)
        readonly property int rows: Math.max(7, Math.ceil(n / cols))
        readonly property real rowH: Math.min(84, 588 / rows)
        readonly property int side: 130                              // from the panel's edge to the lines' ends
        readonly property int measure: width - 2 * side
        component Rule: Rectangle { color: "#00ff00"; anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined; height: 1 }
        // A line of capitals spread over the measure. (The space after a line's last letter counts as part of it: taken off, so that it is centred to the eye.)
        component Spread: Text {
            id: spread
            property real over: boardArt.measure
            textFormat: Text.PlainText; color: "#ff0000"; anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined; anchors.horizontalCenterOffset: font.letterSpacing / 2
            font.family: root.mono; font.pixelSize: 20; font.weight: root.labelWeight
            font.letterSpacing: Math.max(0, (over - bare.advanceWidth) / Math.max(1, text.length - 1))
            TextMetrics { id: bare; text: spread.text; font.family: spread.font.family; font.pixelSize: spread.font.pixelSize; font.weight: spread.font.weight }
        }
        Rectangle { anchors.fill: parent; color: "black" }
        Rectangle { x: 34; y: 34; width: parent.width - 68; height: 1240 - 68; color: "transparent"; border.color: "#00ff00"; border.width: 3 }
        Rectangle { x: 46; y: 46; width: parent.width - 92; height: 1240 - 92; color: "transparent"; border.color: "#00ff00"; border.width: 1 }
        Spread { y: 112; text: "PARALLEL SHELF"; over: 330; font.pixelSize: 25 }
        Text { textFormat: Text.PlainText; y: 156; anchors.horizontalCenter: parent.horizontalCenter; anchors.horizontalCenterOffset: font.letterSpacing / 2; text: Lang.t("Contributors"); color: "#ff0000"
               font.family: root.serif; font.pixelSize: 118; font.letterSpacing: -2 }
        Rule { y: 318; width: 150; height: 3 }
        Spread { y: 348; text: "THANK YOU FOR BUILDING IT IN THE OPEN" }
        Repeater {                                                   // ruled lines, as on a club's honours board: room left for the names to come
            model: boardArt.rows
            Rule { required property int index; y: Math.round(430 + (index + 1) * boardArt.rowH); width: boardArt.measure }
        }
        Repeater {
            model: root.contributors
            Text { textFormat: Text.PlainText
                required property int index
                required property string modelData
                readonly property int col: Math.floor(index / boardArt.rows)
                x: boardArt.side + col * boardArt.measure / boardArt.cols; width: boardArt.measure / boardArt.cols
                y: 430 + (index % boardArt.rows) * boardArt.rowH; height: boardArt.rowH - 6
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignBottom
                text: modelData; color: "#ff0000"; elide: Text.ElideRight
                font.family: root.serif; font.pixelSize: Math.min(boardArt.rowH * 0.66, boardArt.cols === 1 ? 58 : (boardArt.cols === 2 ? 42 : 30))
            }
        }
        Spread { y: 1048; text: "TO ALL WHO TESTED AND SAID WHAT BROKE" }
        Spread { y: 1081; text: "AND TO EVERY READER WHO KEEPS A BOOK" }
        Text { id: boardFoot; textFormat: Text.PlainText; y: 1122; anchors.horizontalCenter: parent.horizontalCenter; text: Lang.t("Nobody owns this shelf. It stands because you hold it up."); color: "#ff0000"
               font.family: root.serif; font.italic: true; font.pixelSize: 27
               font.letterSpacing: (boardArt.measure - boardFootBare.advanceWidth) / (text.length - 1); anchors.horizontalCenterOffset: font.letterSpacing / 2
               TextMetrics { id: boardFootBare; text: boardFoot.text; font.family: root.serif; font.italic: true; font.pixelSize: 27 } }
        // the dartboard's part: the ring of numbers, 400 to its width, and the two slates
        Repeater {
            model: Game.BEDS
            Text { textFormat: Text.PlainText
                required property int index
                required property int modelData
                readonly property real a: index * Math.PI / 10
                x: 200 + 175 * Math.sin(a) - width / 2; y: 1440 - 175 * Math.cos(a) - height / 2
                rotation: index * 18 + (Math.cos(a) < -0.1 ? 180 : 0)
                text: modelData; color: "#0000ff"; font.family: root.sans; font.pixelSize: 31; font.weight: Font.DemiBold
            }
        }
        Darts.Slate { id: slateYours; x: 420; y: 1240; face: root.mono; name: darts.chalked[0].name; lines: darts.chalked[0].lines; now: darts.chalked[0].now; under: darts.chalked[0].under; turn: darts.chalked[0].turn }
        Darts.Slate { id: slateTheirs; x: 620; y: 1240; face: root.mono; name: darts.chalked[1].name; lines: darts.chalked[1].lines; now: darts.chalked[1].now; under: darts.chalked[1].under; turn: darts.chalked[1].turn; struck: darts.chalked[1].struck !== false }
    }
    // The two framed pictures, for the room's shader, one over the other: the one in your frame, and the one most
    // readers like, which hangs by the door. Clear where nothing hangs. Between them the words on the plate by the door.
    Item {
        id: artArt
        objectName: "artArt"
        width: 1186; height: 1800; visible: false
        Drawing { width: 1186; height: 800; art: root.hangingArt; again: root.sheetsRev; onPainted: artSrc.scheduleUpdate() }
        Text { objectName: "artArt.plate"; textFormat: Text.PlainText; x: 50; y: 850; width: 580; height: 100; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 20; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; color: "black"
               font.family: root.mono; font.pixelSize: 46; font.weight: Font.Bold; font.letterSpacing: 2
               text: Lang.t("MOST LIKED" + (root.mostLiked ? " · " + root.countLikes(root.mostLikes).toUpperCase() : ""))
               onTextChanged: if (artSrc) artSrc.scheduleUpdate() }
        Drawing { y: 1000; width: 1186; height: 800; art: root.mostLikedArt; again: root.sheetsRev; onPainted: artSrc.scheduleUpdate() }
    }
    ShaderEffectSource { id: artSrc; sourceItem: artArt; textureSize: Qt.size(1186, 1800); mipmap: true; live: false; visible: false }
    // The paint station's canvases, four to a sheet: the one on the easel (what you are painting now), then
    // the three newest pictures there are, yours or another reader's, which stand in the stack by the wall.
    // Clear where there is none.
    Item {
        id: stationArt
        width: 1484; height: 1000; visible: false
        Drawing { width: 742; height: 500; art: root.easelSeen; again: root.sheetsRev; onPainted: stationSrc.scheduleUpdate() }      // (the bare paper too: an empty sheet is as flat as a painted one)
        Repeater {
            model: 3
            Drawing {
                required property int index
                x: ((index + 1) % 2) * 742; y: Math.floor((index + 1) / 2) * 500; width: 742; height: 500
                again: root.sheetsRev; art: index < root.newestPictures.length ? root.newestPictures[index].art : ""; onPainted: stationSrc.scheduleUpdate()
            }
        }
    }
    // The pictures the room itself shows (the easel, the canvases in the corner, the frame) are drawn again
    // whenever what was drawn may be gone: the room shown again after it was hidden or covered, a card closed.
    property int sheetsRev: 0
    onModeChanged: sheetsRev++
    Connections { target: root; function onCoveredChanged() { if (!root.covered) root.sheetsRev++ } function onWindowActiveChanged() { if (root.windowActive) root.sheetsRev++ } }
    ShaderEffectSource { id: stationSrc; sourceItem: stationArt; textureSize: Qt.size(1484, 1000); mipmap: true; live: false; visible: false }
    // The notes board's notes, as they hang on the cork in the room: the fifteen newest, each the size of the
    // pad on the desk they were written on (16 cm by 11.2; a dot here is a millimetre).
    // Clear where the cork shows; the room's shader lays it on the board left of the window.
    Item {
        id: notesArt
        width: 590; height: 880; visible: false
        readonly property int most: 15
        readonly property var shownNotes: root.requests.slice(0, most)
        Rectangle {                                                    // a paper label along the top
            x: 150; y: 20; width: 290; height: 62; color: root.paper
            Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: 5; width: 9; height: 9; radius: 5; color: "#152521" }
            Text { textFormat: Text.PlainText; anchors.horizontalCenter: parent.horizontalCenter; y: 15; text: Lang.t("REQUESTS"); color: "#152521"
                   font.family: root.mono; font.pixelSize: 21; font.weight: root.labelWeight; font.letterSpacing: 6 }
            Text { textFormat: Text.PlainText; anchors.horizontalCenter: parent.horizontalCenter; y: 41; text: Lang.t("books readers are looking for"); color: "#152521"; opacity: 0.75
                   font.family: root.mono; font.pixelSize: 11 }
        }
        Repeater {
            model: notesArt.shownNotes
            Note {
                required property var modelData
                required property int index
                readonly property int seed: root.noteSeed(modelData.id)
                x: 33 + (index % 3) * 182 + (seed % 13) - 6
                y: 104 + Math.floor(index / 3) * 148 + (seed % 11) - 5
                width: 160; height: 112
                words: modelData.text; lean: ((seed % 9) - 4) * 0.6; own: !!modelData.mine
            }
        }
        Note {
            visible: root.requests.length === 0
            x: 215; y: 252; width: 160; height: 112; lean: -1.2
            words: "Nothing asked for yet. Leave the first note."
        }
        Rectangle {
            visible: root.requests.length > notesArt.most
            anchors.horizontalCenter: parent.horizontalCenter; y: 850; width: moreText.implicitWidth + 22; height: 24; color: root.paper
            Text { textFormat: Text.PlainText; id: moreText; anchors.centerIn: parent; text: Lang.t("+ " + (root.requests.length - notesArt.most) + " more  ·  E to read them all"); color: "#152521"
                   font.family: root.mono; font.pixelSize: 12; font.weight: root.labelWeight }
        }
    }
    ShaderEffectSource { id: notesSrc; sourceItem: notesArt; textureSize: Qt.size(1770, 2640); mipmap: true; live: false; visible: false }
    onRequestsChanged: notesSrc.scheduleUpdate()
    ShaderEffectSource { id: boardSrc; sourceItem: boardArt; textureSize: Qt.size(1760, 3280); mipmap: true; live: false; visible: false }
    onContributorsChanged: boardSrc.scheduleUpdate()
    Connections { target: darts; function onChalkedChanged() { boardSrc.scheduleUpdate() } }
    Connections { target: Lang; function onSerbianChanged() { boardSrc.scheduleUpdate(); notesSrc.scheduleUpdate(); artSrc.scheduleUpdate(); tubesSrc.scheduleUpdate() } }      // (the words in these are drawn anew in the other language)
    onSerifChanged: { boardSrc.scheduleUpdate(); notesSrc.scheduleUpdate() }
    onMonoChanged: { boardSrc.scheduleUpdate(); notesSrc.scheduleUpdate(); artSrc.scheduleUpdate() }
    // The Reading Shelf as it stands in the small bookcase by the chair: one book for each title on the list,
    // newest first, from the left of the upper board. The lower board has the books you like; while you like none,
    // the list goes on there, until the case is full. A book's
    // look comes from its title alone (lookOf), so it is the same book wherever it stands and whatever
    // stands beside it. The room's shader reads everything from this one picture (room.body.glsl,
    // readingBooks): along the top, the books as numbers in squares of colour; below, a label for each
    // spine, four across, three dots to the millimetre, the title lying on its side.
    Item {
        id: readingArt
        objectName: "readingArt"
        width: 2048; height: 2048 + (set ? 64 + (root.stock ? 0 : 56 * Math.ceil(set / 8)) : 0); visible: false
        // (as one string: it says nothing when a list arrives that leaves the Reading Shelf as it was)
        readonly property string titles: JSON.stringify(root.stock ? Array(root.stock[2]).fill("").map((n, i) => "book 2 " + i) : root.live ? root.readingList.map((w) => String((w && (w.short || w.title)) || "Untitled")) : root.localShelf.map(String))
        readonly property string likedTitles: JSON.stringify(root.stock ? [] : root.live ? root.likedList.map((w) => String((w && (w.short || w.title)) || "Untitled")) : root.localLiked.map(String))
        readonly property var books: shelved(JSON.parse(titles), JSON.parse(likedTitles))
        readonly property int perBoard: 28                 // places on a board (the shader's RB_N)
        readonly property int board: 44300                 // a board's length between the sides, in fiftieths of a millimetre (88.6 cm)
        readonly property var tones: [root.ink, root.plum, root.ink, root.rust, root.ink, root.slate]   // a label's leather
        onBooksChanged: readingSrc.scheduleUpdate()
        // Under all that, the three bookcases on the left wall, which stand as full as they are: a book for each on
        // the Parallel Shelf in the two right-hand ones (240 at the most, a hundred and twenty in each) and for each on Your
        // Shelf in the left-hand one. A case has 24 places on each of its five boards, filled from the left, the board
        // at the height of your eyes first (room.body.glsl, bookcase). For each case a line of numbers, and under
        // them the labels, eight across, a dot and a half to the millimetre. (As one string, as above.)
        readonly property string caseTitles: !root.drawing || root.stock ? "" : JSON.stringify([named(root.live ? root.parallel : othersScreen.sample, 240), named(root.live ? root.added : mineScreen.sample, 120)])
        readonly property var inCases: root.stock ? cased(root.stock.slice(0, 2).map((n) => Array(n).fill(""))) : caseTitles ? cased(JSON.parse(caseTitles)) : []
        // A full wall is a fifth of a second's work, so it is set a few books at a time, and the shader keeps the picture it
        // has until all of them are there.
        property int set: 0                                 // how many books the picture holds
        property int next: 0
        onInCasesChanged: { next = 0; if (inCases.length) setting.restart(); else { setting.stop(); done() } }
        function done() { set = inCases.length; if (setList.count > set) setList.remove(set, setList.count - set); readingSrc.scheduleUpdate() }
        ListModel { id: setList }                           // (as many lines as books: with a mere number for a model, a book more makes all of them anew)
        Timer {
            id: setting
            interval: 16; repeat: true
            onTriggered: {
                const to = Math.min(readingArt.inCases.length, readingArt.next + 12)
                while (setList.count < to) setList.append({ n: 0 })
                for (let i = readingArt.next; i < to; i++) setBooks.itemAt(i).b = readingArt.inCases[i]
                readingArt.next = to
                if (to === readingArt.inCases.length) { stop(); readingArt.done() }
            }
        }
        function named(list, most) { return list.slice(0, most).map((w) => String((w && (w.short || w.title)) || "").replace(/\s+/g, " ").trim() || "Untitled") }
        function cased(lists) {
            const out = []
            lists.forEach((l, yours) => l.forEach((title, i) => {
                const look = lookOf(title || "book " + yours + " " + i)
                out.push({ title: title, line: yours ? 2 : i < 120 ? 0 : 1, place: i % 120, label: title ? out.length : 1023, seed: look.seed, thick: 150 + Math.round((look.thick - 130) * 0.35), tall: look.tall, back: look.back, tone: look.tone })
            }))
            return out
        }
        Repeater {
            id: setBooks
            model: setList
            Item {
                id: cb
                required property int index
                property var b: null
                visible: !!b
                Rectangle { x: cb.b ? cb.b.place * 16 : 0; y: 2052 + (cb.b ? cb.b.line * 16 : 0); width: 8; height: 8
                            color: cb.b ? Qt.rgba((cb.b.label >> 8) / 255, (cb.b.label & 255) / 255, cb.b.thick / 255, 1) : "transparent" }
                Rectangle { x: cb.b ? cb.b.place * 16 + 8 : 0; y: 2052 + (cb.b ? cb.b.line * 16 : 0); width: 8; height: 8
                            color: cb.b ? Qt.rgba(cb.b.tall / 255, cb.b.back / 255, cb.b.seed / 255, 1) : "transparent" }
                Rectangle {
                    id: caseLabel
                    visible: !!cb.b && cb.b.title !== ""
                    x: (cb.index % 8) * 256 + 8; y: 2118 + Math.floor(cb.index / 8) * 56
                    width: 240; height: cb.b ? Math.round((cb.b.thick * 0.2 - 6) * 1.5) : 0
                    color: cb.b ? readingArt.tones[cb.b.tone] : "transparent"
                    Repeater { model: [4, -5]; Rectangle { required property int modelData; x: modelData < 0 ? 240 + modelData : modelData; width: 1; height: caseLabel.height; color: root.tan } }
                    Text {
                        x: 10; width: 220; height: caseLabel.height; textFormat: Text.PlainText; text: cb.b ? cb.b.title : ""; color: root.paper
                        font.family: root.serif; font.pixelSize: Math.round(caseLabel.height * 0.58); fontSizeMode: Text.HorizontalFit; minimumPixelSize: Math.round(caseLabel.height * 0.38)
                        elide: Text.ElideRight; maximumLineCount: 1; wrapMode: Text.NoWrap; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    }
                }
            }
        }
        Connections { target: root; function onSerifChanged() { readingSrc.scheduleUpdate() } }
        // What a book looks like, from its title and nothing else: the number its leather is chosen by, how
        // thick it is (fifths of a millimetre: 26 to 46 mm), how tall (0.4 mm steps above 15 cm: 18 to 23.6 cm),
        // how far its spine stands back from the board's edge (quarter millimetres: up to 22 mm), its label.
        function lookOf(title) {
            let h = 2166136261
            for (let i = 0; i < title.length; i++) { h ^= title.charCodeAt(i); h = Math.imul(h, 16777619) }
            h ^= h >>> 16; h = Math.imul(h, 0x85ebca6b); h ^= h >>> 13; h = Math.imul(h, 0xc2b2ae35); h ^= h >>> 16; h >>>= 0
            return { seed: h & 255, thick: 130 + Math.round(((h >>> 8) & 255) * 100 / 255), tall: 75 + Math.round(((h >>> 16) & 255) * 140 / 255),
                     back: Math.round((h >>> 24) * 88 / 255), tone: (h >>> 5) % 6 }
        }
        // Where each stands: side by side with 2 mm between, the upper board first. What does not fit is left off.
        function shelved(list, liked) { return liked.length ? stood(list, 0, 0).concat(stood(liked, 1, 1)) : stood(list, 0, 1) }
        function stood(list, from, last) {
            const out = []
            let level = from, n = 0, at = 100
            for (let k = 0; k < list.length; k++) {
                const title = String(list[k] === undefined || list[k] === null ? "" : list[k]).replace(/\s+/g, " ").trim() || "Untitled"
                const look = lookOf(title)
                if (root.stock) look.thick = 147
                const w = look.thick * 10
                if (at + w > board - 100 || n >= perBoard) {
                    if (level === last) break
                    level++; n = 0; at = 100
                }
                if (n > 0) out[out.length - 1].to = at - 50                          // (which book a place along the board belongs to: up to the middle of the gap)
                out.push({ title: title, slot: level * perBoard + n, level: level, place: n, at: at, from: n === 0 ? 0 : at - 50, to: board,
                           seed: look.seed, thick: look.thick, tall: look.tall, back: look.back, tone: look.tone })
                at += w + 100; n++
            }
            return out
        }
        Repeater {
            model: readingArt.books
            Item {
                id: book
                required property var modelData
                // its numbers: where it stands and how thick it is; how tall, how far back, its leather
                Rectangle { x: book.modelData.slot * 16; y: 4; width: 8; height: 8
                            color: Qt.rgba((book.modelData.at >> 8) / 255, (book.modelData.at & 255) / 255, book.modelData.thick / 255, 1) }
                Rectangle { x: book.modelData.slot * 16 + 8; y: 4; width: 8; height: 8
                            color: Qt.rgba(book.modelData.tall / 255, book.modelData.back / 255, book.modelData.seed / 255, 1) }
                // the stretch of its board that is this book's
                Rectangle { readonly property int x0: Math.round(book.modelData.from * 2048 / readingArt.board)
                            x: x0; y: 20 + 16 * book.modelData.level; width: Math.round(book.modelData.to * 2048 / readingArt.board) - x0; height: 8
                            color: Qt.rgba((book.modelData.place + 1) / 255, 0, 0, 1) }
                // its label: as long as the book allows (16 cm at most), 3 mm short of each side of the spine
                Item {
                    id: label
                    visible: !root.stock
                    x: (book.modelData.slot % 4) * 512 + 16; y: 71 + Math.floor(book.modelData.slot / 4) * 141
                    width: Math.round(Math.min(160, 100 + book.modelData.tall * 0.4) * 3); height: Math.round((book.modelData.thick * 0.2 - 6) * 3)
                    Rectangle { anchors.fill: parent; color: readingArt.tones[book.modelData.tone] }
                    Repeater {                                                       // fillets at its head and tail
                        model: [7, 12, -9, -13]
                        Rectangle { required property int modelData; required property int index
                                    x: modelData < 0 ? label.width + modelData : modelData; width: index % 2 ? 1 : 2; height: label.height; color: root.tan }
                    }
                    // The lettering is as large as the spine allows; a longer title is set smaller, down to five
                    // eighths of that, and one too long even then is cut short with an ellipsis.
                    TextMetrics { id: full; font.family: root.serif; font.pixelSize: Math.round(label.height * 0.58); text: book.modelData.title }
                    Text {
                        x: 20; width: label.width - 40; height: label.height
                        textFormat: Text.PlainText; text: book.modelData.title; color: root.paper
                        font.family: root.serif
                        font.pixelSize: Math.max(Math.round(label.height * 0.36), Math.floor(full.font.pixelSize * Math.min(1, (width - 4) / Math.max(1, full.advanceWidth))))
                        elide: Text.ElideRight; maximumLineCount: 1; wrapMode: Text.NoWrap
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    }
                }
            }
        }
    }
    ShaderEffectSource { id: readingSrc; sourceItem: readingArt; textureSize: Qt.size(2048, readingArt.height); mipmap: true; live: false; visible: false }
    Image { id: labelImg;    source: root.drawing ? "tex/labels.png" : "";    visible: false; mipmap: true; asynchronous: true }   // the lettering on the privacy switch's plate
    readonly property bool lit: lightImg.status === Image.Ready
    readonly property bool loaded: [floorImg, noiseImg, leatherImg, paintingImg, woodImg, spinesImg, lightImg, labelImg]
                                   .every(i => i.status === Image.Ready)
    // The room's picture is one large shader, and the first time a machine sees a new one it takes some ten
    // seconds to make it ready (after that it is kept, and the room opens at once). Nothing can be drawn
    // meanwhile, so the opening words go up first and say so, and the room fades in only once it has
    // really been drawn.
    // Where the Shelf's core can, it makes that program ready first, in its own process: this window then finds it
    // made, and stays alive meanwhile (nothing freezes, the pointer does not spin). Where it cannot (the room on
    // its own, an older core, another system), or says nothing for four seconds, the room is drawn as it always was.
    property int bootFrames: 0
    property int litFrames: 0
    // --- the still view -------------------------------------------------------------------------------
    // The room can be a picture, seen from the doorway (Still.qml). It opens that way for everybody: the picture is
    // there at once, and while it stands the room is not drawn, its large textures are not loaded, and nothing
    // runs. Whoever chooses the full room (the Shelf keeps the choice) sees it come up over the picture, from the
    // same spot, so nothing jumps. The picture stays under it for the first seconds: a graphics card that is busy
    // can drop a large drawing, and then there is the picture and not an empty window.
    property bool still: true
    property string wanted: ""           // the full room is asked for, and what then: "menu", "roam", "tour", "wool"
    property bool holding: false         // back to the picture: the room stays until that is there
    property int behind: 0               // how often the room had been drawn when its textures were in
    // Without a graphics card (Main.qml says so) the picture is all there is: nothing brings the room, and what the Shelf kept stays
    // as it was. That can become known only after the room has opened.
    function cardless() { return !!shelf && shelf.canDrawRoom === false }
    readonly property bool noCard: cardless()
    onNoCardChanged: if (noCard) toPicture()
    readonly property bool drawing: !still || holding || viewport.opacity > 0.02 || (wanted !== "" && warm)
    // The choice the Shelf kept. It can come after the room: in Basecamp the room opens while the saved settings are still being read.
    readonly property bool fullKept: !!lib && lib.roomFull === true
    onFullKeptChanged: if (fullKept && still && !wanted && !cardless()) { wanted = "menu"; behind = draws; if (opened) askWarm() }
    function stillUp() {                 // the picture is there
        if (!still || opened) return
        opened = true; fadeIn.duration = 350; fadeIn.start()
        if (mode === "intro") setMode("menu")
        if (wanted) askWarm(); else warmSoon.start()
    }
    Timer { id: warmSoon; interval: 1500; onTriggered: root.askWarm() }
    // From the doorway, in the picture and in the full room alike (the full room sees 68 degrees from top to bottom, and
    // so does the picture until a window is wider than it): is the middle of this thing in the window, to be pointed at?
    readonly property real doorUnit: stillView.item ? stillView.item.unit : height / 2 / 0.6745
    function seenFromDoor(name, past) {          // past: and right of this, where the doorway's words end
        const t = Logic.TARGETS.find((t) => t[0] === name), at = t ? Logic.fromDoor(t[2], width, height, doorUnit) : null
        return Logic.inWindow(at, width, height) && at[0] >= (past || 0)
    }
    readonly property string readying: "The full room is getting ready. It opens by itself, and everything works from here meanwhile."
    function wantRoom(then) {
        if (cardless()) { say("This needs a graphics card.", true); return }
        wanted = then; behind = draws
        if (!warm) { askWarm(); if (!warm) say(readying, true) }
    }
    function roomDrawn() {
        const then = wanted
        wanted = ""; still = false; stillFor = -0.8; awakeFor = 0
        if (notice === readying) notice = ""
        if (then === "roam") go("roam"); else if (then === "tour") tourFromDoor(); else if (then === "wool") woolFromDoor()
        else if (then === "hoop") hoopFromDoor()
    }
    // The third way: walking about happens in a window of its own (../RoomWindow.qml), and here the picture stays.
    readonly property bool inWindow: !!lib && lib.roomWindow === true
    readonly property alias outsideRoom: outside
    // While you walk about, the places and the view stand along the top too, joined by the same gold lines. The pointer is
    // hidden then, so the choice of views has a key: V opens it and lets the pointer go, 1 to 3 choose, V or Esc closes it.
    readonly property bool topWalks: mode === "roam" && !panel && !guided && !filming
    property bool viewAsked: false
    onTopWalksChanged: if (!topWalks) viewAsked = false
    function chooseView(kind) {
        viewAsked = false
        if (kind === "window") chooseWindow(); else if (kind === "still") chooseRoom(false); else if (still && !wanted) chooseRoom(true)
    }
    function viewKey(e) {                // true where the key was for the choice of views
        if (!topWalks || e.isAutoRepeat || e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return false
        const t = (e.text || "").toLowerCase()
        if (e.key === Qt.Key_V || t === "v") { viewAsked = !viewAsked; letGo(); return true }
        if (!viewAsked) return false
        if (e.key === Qt.Key_Escape) { viewAsked = false; return true }
        const n = ["1", "2", "3"].indexOf(t)
        if (n >= 0) { if (n < kindList.count) chooseView(kindList.model[n][0]); return true }
        return false
    }
    readonly property string roomKind: wanted ? "full" : !still ? "full" : inWindow ? "window" : "still"
    Shelf.RoomWindow {
        id: outside
        objectName: "outside"
        lib: root.lib
        yours: root.live ? root.added : []; parallel: root.live ? root.parallel : []; reading: root.live ? root.readingList : []; liked: root.live ? root.likedList : []
        names: root.contributors; asked: root.requests; node: root.chain
        art: [root.hangingArt, root.mostLikedArt, root.easelSeen].concat([0, 1, 2].map((k) => root.newestPictures[k] ? root.newestPictures[k].art : "")); painter: forOutside
        plate: root.mostLiked ? root.countLikes(root.mostLikes) : ""; privacy: root.privacyState; muted: root.catMuted; says: root.catBookLines.concat(root.bookNudges)
        best: darts.best; leaders: root.scores
        onPlayed: (b) => darts.keep(b)
        onSpoke: (line) => root.catAloud(line)
        onMute: (on) => root.muteAll(on)
        onTaken: (work) => root.shelf.open(work)
        onMenu: (what) => root.menuFromWindow(what)
        onFailed: (why) => root.say(why + " Walk around opens the room here.", true)
        onMissing: { if (root.lib && root.lib.roomWindow) root.lib.roomWindow = false; get3d.why = ""; root.getAsk = true }
    }
    readonly property var extra: lib && lib.roomExtra ? lib.roomExtra : null           // its download (Extra.qml)
    readonly property bool fetching3d: !!extra && extra.busy
    readonly property string fetched3d: !fetching3d ? "" : extra.unpacking ? Lang.t("Unpacking") : Lang.t("Downloading, " + extra.percent + "%")
    Connections {
        target: root.extra
        function onEnded(why) {
            get3d.why = why
            if (why) { if (!root.getAsk) root.say("The 3D view did not come: " + why, true); return }
            if (root.getAsk) { get3d.leave(); root.chooseWindow() } else root.say("The 3D view is here. Choose it under View.", true)
        }
    }
    Shelf.RoomPictures { id: forOutside }
    // Something chosen in the 3D view: the menu it has here. A book left open would lie over it, so that is closed first
    // (its place is kept); a form you are filling in stays, and the menu is there behind it.
    function menuFromWindow(what) {
        if (live && shelf.reading && typeof shelf.closeReader === "function") shelf.closeReader()
        panel = ""
        use(what)
    }
    function chooseWindow() {
        if (!lib || lib.roomWindow === undefined) return
        if (fetching3d) { getAsk = true; return }
        if (!still || wanted) chooseRoom(false)
        lib.roomFull = false; lib.roomWindow = true
        outside.open()
    }
    function chooseRoom(full) {          // the switch. Walking about, a tour or the wool bring the full room too, but only for this visit
        if (full && cardless()) { wantRoom("menu"); return }
        if (lib && lib.roomFull !== undefined) lib.roomFull = full
        if (lib && lib.roomWindow) lib.roomWindow = false
        outside.close()
        if (full) { if (still) wantRoom("menu"); return }
        toPicture()
    }
    function toPicture() {
        wanted = ""
        if (still) return
        if (panel === "hoop") panel = ""
        if (touring) endTour()
        if (play) endPlay("")
        if (dunk) endDunk()
        if (hunt) endHunt()
        if (meal) mealDone(false)
        catHush(); catWant = ""; tourWanted = 0; party = false
        setMode("menu"); at = "door"; seat = ""; sit = 0; leftAt = null
        me.x = Logic.SPOTS.door.x; me.z = Logic.SPOTS.door.z; me.yaw = Logic.SPOTS.door.yaw; me.pitch = Logic.SPOTS.door.pitch; sync()
        holding = true; still = true
        if (doorway.status === Image.Ready) holding = false
    }
    Image {
        id: doorway
        objectName: "still.picture"
        anchors.fill: parent
        source: root.still || root.awakeFor < 6 ? "tex/doorway.jpg" : ""
        fillMode: Image.PreserveAspectCrop; asynchronous: true
        onStatusChanged: if (status === Image.Ready || status === Image.Error) { root.holding = false; root.stillUp() }
    }
    StillBooks { objectName: "still.books"; anchors.fill: parent; picture: doorway; name: doorway.source != "" ? "doorway" : ""; counts: root.standing }
    property bool warm: false            // the room may be drawn now
    property bool warming: false         // its shader is being made ready, and that takes a while
    property bool asking: false
    property bool warmAlive: false       // the helper's own window is there: from then on it is waited for longer, however busy the graphics chip is
    property int warmLimit: 10000        // (no sign of it at all in this time: drawn without it)
    // warmer(url, done): done("working"), or anything else once there is nothing to wait for. Only macOS makes the drawing wait that long.
    property var warmer: GraphicsInfo.api === GraphicsInfo.Metal ? warmth.make : null
    function askWarm() {
        if (warm || asking || cardless()) return
        if (typeof warmer !== "function") { warm = true; return }
        asking = true; warmAlive = false
        warmer(Qt.resolvedUrl("room.frag.qsb"), function (state) { if (state === "alive") root.warmAlive = true; else if (state === "working") root.warming = !root.warm; else root.warm = true })
    }
    Warmer { id: warmth }
    Timer { interval: root.warming ? 150000 : root.warmAlive ? 45000 : root.warmLimit; running: root.asking && (!root.still || root.wanted !== ""); onTriggered: root.warm = true }      // (not for ever)
    onWarmChanged: if (warm) { asking = false; warming = false }
    NumberAnimation { id: fadeIn; target: root; property: "fade"; from: 0; to: 1; duration: 900; easing.type: Easing.InOutQuad }

    Item {
        id: viewport
        anchors.fill: parent
        visible: root.drawing
        opacity: root.still && !root.holding ? 0.01 : 1       // (not 0: that would not be drawn at all)
        Behavior on opacity { enabled: root.opened; NumberAnimation { duration: 700; easing.type: Easing.InOutQuad } }
        // Drawn into a layer, which is kept: the room is worked out again only when the view changes, not
        // each time something on top of it does (a card, a page turned in the reader, a line being typed).
        layer.enabled: true
        layer.smooth: true
        layer.textureSize: Qt.size(Math.max(1, Math.round(width * root.renderScale * Screen.devicePixelRatio)),
                                   Math.max(1, Math.round(height * root.renderScale * Screen.devicePixelRatio)))
        Loader { anchors.fill: parent; active: root.drawing; sourceComponent: ShaderEffect {
            objectName: "roomShader"
            visible: root.loaded && (root.still || root.opened || root.bootFrames >= 3) && root.warm
            property vector3d cam: Qt.vector3d(root.px + root.leanX * root.lean, root.py + Logic.EYE - root.sit - root.crouch + root.bobUp, root.pz + root.leanZ * root.lean).plus(Qt.vector3d(Math.cos(root.yaw), 0, -Math.sin(root.yaw)).times(root.bobSide))
            property real yaw: root.yaw
            property real bodyYaw: root.bodyYaw
            property real sitLow: root.sit
            property real pitch: Math.min(1.45, root.pitch + root.sipTilt)
            property real aspect: width / Math.max(1, height)
            property real tanFov: root.fov
            property real time: root.clock
            property real shadows: 1
            property real fade: root.fade
            property real aimId: root.aimed ? root.aimed[1] : door.glows
            property real capture: 0
            property real lit: root.lit ? 1 : 0
            property real stride: root.stride
            property real striding: armsImg.status === Image.Ready ? root.striding : 0
            property real hands: armsImg.status === Image.Ready ? root.hands : 0
            property real parcels: Math.min(3, root.waiting)
            property real privacy: !root.privacy ? 0 : root.mixnetOff ? 0.6 : 1        // (0.6: on, but nothing can come privately: the lamps between the shelves stay dark)
            property real flip: root.flip
            property real party: root.partyLevel
            property real partyOn: root.party ? 1 : 0
            property real spin: root.spin
            property real leap: armsImg.status === Image.Ready ? root.leap : 0
            property real dizzy: root.dizzy
            property real sips: root.sips
            property real glass: root.glassFill
            property real chairOut: root.chairOut
            property real hatchPing: root.roomHeld || root.hatchPing >= 6 ? 12 : root.hatchPing        // (12: the lamp has settled, as it has after six seconds)
            property real booksTall: readingArt.height
            property real sip: armsImg.status === Image.Ready ? Math.max(root.sipNow, root.glassHeld ? 0.075 : 0) : 0
            property real bowl: root.bowlFood
            property vector4d wool: root.woolAt
            property vector4d woolTurn: root.woolTurn
            property vector4d hoopBall: hoop.ballAt
            property vector4d hoopTurn: hoop.ballTurn
            property matrix4x4 thr0: root.woolThread[0]
            property matrix4x4 thr1: root.woolThread[1]
            property real toss: armsImg.status === Image.Ready ? (root.petNow > 0 ? 1 + root.petNow : root.tossNow) : 0
            property vector4d dart0: darts.dart0
            property vector4d dart1: darts.dart1
            property vector4d dart2: darts.dart2
            property vector4d mus: root.musAt
            property vector4d musDo: root.musDo
            property vector4d touch: Qt.vector4d(root.touchOn[0], root.touchOn[1], root.touchOn[2], armsImg.status === Image.Ready ? root.touchNow : 0)
            property vector4d treat: root.treatAt
            property vector4d cat: catImg.status === Image.Ready ? root.catAt : Qt.vector4d(0, -9, 0, 0)     // (not before her picture is in)
            property matrix4x4 cb0: root.catB[0]
            property matrix4x4 cb1: root.catB[1]
            property matrix4x4 cb2: root.catB[2]
            property matrix4x4 cb3: root.catB[3]
            property matrix4x4 cb4: root.catB[4]
            property matrix4x4 cb5: root.catB[5]
            property matrix4x4 cb6: root.catB[6]
            property matrix4x4 cb7: root.catB[7]
            property matrix4x4 cb8: root.catB[8]
            property matrix4x4 cb9: root.catB[9]
            property matrix4x4 cb10: root.catB[10]
            property matrix4x4 cb11: root.catB[11]
            property var floorTex: floorImg
            property var noiseTex: noiseSrc
            property var leatherTex: leatherImg
            property var paintingTex: paintingImg
            property var screensTex: tubesSrc
            property var woodTex: woodImg
            property var spinesTex: spinesImg
            property var armsTex: armsImg
            property var catTex: catImg
            property var lightTex: lightImg
            property var labelTex: labelImg
            property var boardTex: boardSrc
            property var notesTex: notesSrc
            property var artTex: artSrc
            property var stationTex: stationSrc
            property var readingTex: readingSrc
            fragmentShader: Qt.resolvedUrl("room.frag.qsb")
        } }
    }

    // The mouse, first person. In free roam moving it turns your view: no pointer, no button to hold.
    // Basecamp apps cannot lock the pointer, so it is hidden instead; turning is quick enough that a full
    // turn fits well inside the view, and if the hidden pointer does reach a side the view keeps turning.
    // In the menu, and while a card is open, the pointer is back and a drag looks around.
    // Leaving the room's frame must do no harm: the pointer shows again at the very rim (so it is never
    // lost over the rest of Basecamp), turning at a side stops by itself if nothing is heard from the
    // mouse for a while, and coming back in somewhere else is not taken for a turn of the head.
    MouseArea {
        id: looker
        objectName: "looker"
        anchors.fill: parent
        Rectangle {             // where the middle of the view is: what it lies on is what E takes
            objectName: "sight.dot"; width: root.aimed ? 5 : 4; height: width; radius: width / 2
            x: Math.round((parent.width - width) / 2); y: Math.round((parent.height - height) / 2)      // (on whole pixels: a dot this small must not smear)
            visible: looker.free && !root.guided && !root.filming && root.fade > 0.99
            color: root.aimed ? root.signal : root.paper; opacity: root.aimed ? 0.9 : 0.5
        }
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        hoverEnabled: true
        readonly property bool free: root.mode === "roam" && !root.panel && !root.viewAsked && !root.glide && !root.covered && !root.questioned
        readonly property real turn: 0.0034 * root.lookPace // radians a pixel: about 5 pixels a degree, at the middle speed
        property bool inside: false                         // over the room, and not on its rim
        readonly property bool hidden: free && inside
        // A host can put its own arrow back whenever the pointer comes in again, so the blank one is set
        // afresh on every change and now and then while you look around.
        function showOrHide() { cursorShape = Qt.ArrowCursor; if (hidden) cursorShape = Qt.BlankCursor }
        onHiddenChanged: showOrHide()
        Timer { interval: 600; repeat: true; running: looker.hidden; onTriggered: looker.showOrHide() }
        property real lx: -1
        property real ly: -1
        property real moved: 0
        property bool dragging: false
        property double heard: 0                            // when the mouse last moved over the room
        readonly property real edge: Math.max(60, Math.min(220, width * 0.15))    // the sides of the view: the nearer the hidden pointer
        property real ex: 0                     // comes to one, the faster the view keeps turning that way (-1 left … 1 right)
        property bool away: false               // in free roam, the pointer has left the room
        // Pointer lock. Inside the Shelf its core can put the pointer back in the middle of the room, so
        // while you look around it never gets out: near a side it is fetched back, and that jump is not
        // taken for a turn of the head. Esc, a card, or leaving the app lets it go. Where the core cannot
        // (the room on its own, a system it has no call for) the sides turn the view as before.
        readonly property bool canHold: root.live && !!root.lib && typeof root.lib.holdPointerAt === "function" && root.lib.pointerHeld
        property bool appActive: Qt.application.state === Qt.ApplicationActive      // the pointer is only ever fetched for the app in front
        readonly property bool locked: free && canHold
        property bool fetching: false           // asked for, not landed yet
        property double fetchedAt: 0
        property int fetches: 0
        function fetchBack() {
            const now = Date.now()
            if (!locked || !appActive) return
            if (fetching && now - fetchedAt < 300) return
            const c = mapToGlobal(width / 2, height / 2)
            fetching = true; fetchedAt = now; fetches++
            root.lib.holdPointerAt(c.x, c.y, function (ok) { if (!ok) looker.fetching = false })
        }
        function gone() { lx = -1; ex = 0; inside = false }
        onFreeChanged: { lx = -1; ex = 0; away = false; fetching = false }
        onEntered: { lx = -1; ex = 0; away = false }
        onExited: { gone(); away = free && !locked; fetchBack() }
        onPressed: (m) => { root.idleT = 0; root.forceActiveFocus(); lx = m.x; ly = m.y; moved = 0; dragging = true }
        onCanceled: dragging = false
        onPositionChanged: (m) => moved_(m.x, m.y)
        function moved_(mx, my) {
            const m = { x: mx, y: my }
            if (Math.abs(mx - lx) + Math.abs(my - ly) > 2 && lx >= 0) root.idleT = 0
            const rim = 10
            inside = m.x > rim && m.y > rim && m.x < width - rim && m.y < height - rim
            if (locked && fetching) {
                // Fetched back, the pointer turns up much nearer the middle than it was: that jump is its
                // landing, not a turn of the head (a hand does not cover that much between two reports).
                const was = lx < 0 ? 1e9 : Math.hypot(lx - width / 2, ly - height / 2), now = Math.hypot(m.x - width / 2, m.y - height / 2)
                if (now < Math.max(56, was * 0.6)) { fetching = false; lx = m.x; ly = m.y; heard = Date.now(); away = false; ex = 0; return }
            }
            const dx = m.x - lx, dy = m.y - ly
            const looking = free || (pressed && dragging && !root.glide && !root.panel && !root.still)
            const leapt = Math.abs(dx) + Math.abs(dy) > 400         // came back in somewhere else
            if (lx >= 0 && looking && !leapt) {
                Logic.look(root.me, dx, dy, free ? turn : 0.0024 * root.lookPace); root.sync()
                if (pressed) moved += Math.abs(dx) + Math.abs(dy)
            }
            lx = m.x; ly = m.y; heard = Date.now(); away = false
            ex = !free || locked ? 0 : m.x < edge ? -(1 - m.x / edge) : m.x > width - edge ? (m.x - (width - edge)) / edge : 0
            if (locked && (m.x < width * 0.24 || m.x > width * 0.76 || m.y < height * 0.24 || m.y > height * 0.76)) fetchBack()
        }
        // two fingers on a trackpad, or the wheel, also turn your head, and never move the pointer
        onWheel: (w) => {
            if (!free) { w.accepted = false; return }
            const px = w.pixelDelta.x || w.pixelDelta.y ? w.pixelDelta : Qt.point(w.angleDelta.x / 4, w.angleDelta.y / 4)
            Logic.look(root.me, -px.x, -px.y, turn * 0.8); root.sync()
        }
        onReleased: {
            const click = dragging && moved < 6
            dragging = false
            if (!click || root.mode !== "roam") return
            if (root.viewAsked) { root.viewAsked = false; return }
            if (root.panel) root.closeCard(); else if (root.guided && root.tourSwitch) root.tourPress(); else if (root.clickOn) root.use(root.clickOn)
        }
    }

    Loader {
        id: stillView
        objectName: "stillView"
        anchors.fill: parent
        active: root.still
        sourceComponent: Still { room: root; picture: doorway; words: door
                              more: [tourWords, leftWords]; moreAt: bagira.x + leftWords.x + leftWords.visible + bagira.y + tourWords.x + tourWords.y + tourWords.width + tourWords.height; glows: door.glows }
    }

    Darts {
        id: darts
        herReady: root.still || root.dartsThere || root.dartsT > 20
        anchors.fill: parent
        room: root; lib: root.lib; still: root.still; leaders: root.scores; foot: dartsCard.height + 40
        picture: stillView.item ? stillView.item.view : null
        shown: root.atDarts && !root.covered
        ready: root.still || (Math.abs(root.fov - fov) < 0.001 && root.inPlace("darts"))
        visible: root.panel === "darts"
    }
    Hoop {
        id: hoop
        herReady: root.dartsThere || root.dartsT > 20
        anchors.fill: parent
        room: root; keeps: darts; foot: hoopCard.height + 40
        shown: root.atHoop && !root.covered
        ready: Math.abs(root.fov - fov) < 0.001 && root.inPlace("hoop")
        visible: root.panel === "hoop"
    }

    // The three marks of the dunk, while the ball is in your hand: over each place a small plate with its number and what
    // she does from there, on a thin stem, and a ring on the floor where you stand. They are signs, not things in the
    // room: they are seen through the furniture, and they are gone the moment you stand on one.
    Repeater {
        model: root.dunk === 1 && root.mode === "roam" && !root.panel && !root.covered && !root.filming ? root.dunkMarks : []
        Item {
            id: mark
            objectName: "dunk.mark." + modelData.how
            required property var modelData
            readonly property var at: Logic.SPOTS[Logic.DUNKS[modelData.how].spot]
            readonly property real far: Math.hypot(root.px - at.x, root.pz - at.z)
            readonly property vector3d head: root.onView(at.x, 0.58 + 0.10 * Math.min(3, far), at.z)        // (the further off, the higher its plate stands: so the three do not hide one another)
            readonly property vector3d foot: root.onView(at.x, 0.01, at.z)
            readonly property real wide: Math.abs(root.onView(at.x + 0.26 * Math.cos(root.yaw), 0.01, at.z - 0.26 * Math.sin(root.yaw)).x - foot.x) * 2
            readonly property real deep: Math.abs(root.onView(at.x - 0.26 * Math.sin(root.yaw), 0.01, at.z - 0.26 * Math.cos(root.yaw)).y - root.onView(at.x + 0.26 * Math.sin(root.yaw), 0.01, at.z + 0.26 * Math.cos(root.yaw)).y)
            readonly property bool before: head.z > 0.3 && foot.z > 0.3
            visible: before && opacity > 0.01
            opacity: root.fade * Math.min(1, Math.max(0, (far - 0.30) / 0.35))
            Rectangle {                                 // the ring on the floor: a circle, as flat as it lies before you
                // (none while it is out of view: right under you its size has no bounds, and a hidden one still takes its room in memory)
                visible: width > 0
                x: mark.foot.x - width / 2; y: mark.foot.y - height / 2; width: mark.before && mark.wide > 6 && mark.wide < 1400 ? mark.wide : 0; height: width; radius: width / 2
                transform: Scale { origin.y: Math.min(mark.wide, 1400) / 2; yScale: Math.max(0.04, Math.min(1, mark.deep / Math.max(1, mark.wide))) }
                color: root.thin(root.signal, 0.10); border.color: root.signal; border.width: 2.5; antialiasing: true
            }
            Rectangle {                                 // the stem
                x: mark.head.x - 0.5; y: mark.head.y; width: 1.5; height: Math.hypot(mark.foot.x - mark.head.x, mark.foot.y - mark.head.y)
                transformOrigin: Item.Top; rotation: -Math.atan2(mark.foot.x - mark.head.x, mark.foot.y - mark.head.y) * 180 / Math.PI
                color: root.signal; opacity: 0.75; antialiasing: true
            }
            Rectangle {                                 // the plate
                id: plate
                x: Math.round(mark.head.x - width / 2); y: Math.round(mark.head.y - height)
                width: plateRow.width + 20; height: 34; color: root.card; border.color: root.signal; border.width: 1
                SmallShade { }
                Row { id: plateRow; x: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 9
                    Key { anchors.verticalCenter: parent.verticalCenter; cap: mark.modelData.cap; lit: true }
                    Label { anchors.verticalCenter: parent.verticalCenter; text: Lang.t(mark.modelData.name); size: 12; font.letterSpacing: 0.8 } }
            }
        }
    }

    // --- on top of the room ---------------------------------------------------------------------------
    // soft shade behind the top bar and the status line, so paper text reads on any part of the room
    Rectangle {
        visible: !root.filming
        width: parent.width; height: 120; opacity: root.fade
        gradient: Gradient { GradientStop { position: 0; color: Qt.rgba(10 / 255, 18 / 255, 16 / 255, 0.82) } GradientStop { position: 0.45; color: Qt.rgba(10 / 255, 18 / 255, 16 / 255, 0.52) } GradientStop { position: 1; color: Qt.rgba(10 / 255, 18 / 255, 16 / 255, 0) } }
    }
    Rectangle {
        visible: !root.filming
        width: parent.width; height: 96; anchors.bottom: parent.bottom; opacity: root.fade      // (dark enough that the line reads over a white computer too)
        gradient: Gradient { GradientStop { position: 0; color: Qt.rgba(10 / 255, 18 / 255, 16 / 255, 0) } GradientStop { position: 0.55; color: Qt.rgba(10 / 255, 18 / 255, 16 / 255, 0.60) } GradientStop { position: 1; color: Qt.rgba(10 / 255, 18 / 255, 16 / 255, 0.88) } }
    }
    // behind the doorway text: the left of the room a little darker
    Rectangle {
        anchors.fill: parent
        opacity: door.opacity
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Qt.rgba(10 / 255, 18 / 255, 16 / 255, 0.93) }
            GradientStop { position: Math.min(0.62, (door.x + door.width * 0.72) / Math.max(1, root.width)); color: Qt.rgba(10 / 255, 18 / 255, 16 / 255, 0.76) }
            GradientStop { position: Math.min(0.72, (door.x + door.width + 40) / Math.max(1, root.width)); color: Qt.rgba(10 / 255, 18 / 255, 16 / 255, 0.34) }
            GradientStop { position: Math.min(0.90, (door.x + door.width + 260) / Math.max(1, root.width)); color: Qt.rgba(10 / 255, 18 / 255, 16 / 255, 0) }
        }
    }

    // Two cards are as tall as a low window, the notes board and Bagira's question, and so is a small card there with
    // its reasons laid open: they reach up over the top bar (the room's name and the menu's row of places, 12 to 48)
    // and down over the status line. Half a name behind a card's edge is worse than none, and a place under the card's
    // Close would be pressed with it: so the bar and the status line step aside for such a card, and the row of places
    // takes no press while it is open.
    function topOf(card) { return card.y + card.height * (1 - card.scale) / 2 }
    function footOf(card) { return card.y + card.height * (1 + card.scale) / 2 }
    readonly property real overTop: Math.max(topOf(pinboard) < 48 ? pinboard.opacity : 0, topOf(bookCard) < 48 ? bookCard.opacity : 0, smallCards.y < 48 ? smallCards.lit : 0)
    readonly property bool topTaken: (pinboard.shown && topOf(pinboard) < 48) || (bookCard.shown && topOf(bookCard) < 48) || (smallCards.open && smallCards.y < 48)
    readonly property real overStatus: Math.max(footOf(pinboard) > height - 44 ? pinboard.opacity : 0, footOf(bookCard) > height - 44 ? bookCard.opacity : 0, dartsCard.opacity, hoopCard.opacity, smallCards.y + smallCards.height > height - 44 ? smallCards.lit : 0)
    // top bar: the name; on the right an index of the places
    Display { id: shelfName; z: 1; objectName: "roomName"; x: 28; y: 16; size: 24; text: Lang.t("Parallel Shelf"); opacity: root.fade * (1 - Math.max(studio.opacity, root.overTop)); visible: !root.filming && opacity > 0.01 }        // (at the easel it goes: it would read as the heading of the brushes)
    Row {
        id: nav
        z: 1
        objectName: "roomNav"
        anchors.right: parent.right; anchors.rightMargin: 28
        y: 12                                    // (12 to 48: clear of a big card, whose top is at 50 or lower)
        spacing: root.width > 1240 ? 28 : 22
        enabled: !studio.shown && !root.topTaken && (root.mode === "menu" || root.viewAsked)     // (the studio, or a card as tall as the window, lies over it: a press on their own buttons would reach these too)
        opacity: (root.mode === "menu" || root.topWalks) && !studio.shown ? root.fade * (1 - root.overTop) : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: 400 } }
        Repeater {
            id: navNumbers
            property int made: 0; onItemAdded: made++                 // (the room is made beside the window: an item can come later than the count of them)
            model: [["door", "01", "Doorway"], ["shelves", "02", "Shelves"], ["desk", "03", "Desk"], ["chair", "04", "Corner"], ["easel", "05", "Art"]]
            delegate: Item {
                required property var modelData
                required property int index
                readonly property bool on: root.at === modelData[0]
                readonly property bool pointed: nh.hovered || (door.shown && door.lead && index > 0 && door.cur === index - 1)
                readonly property real numberAt: number.width / 2          // the middle of its number
                objectName: "nav." + modelData[0]
                width: nr.implicitWidth; height: 36
                Row {
                    id: nr
                    anchors.verticalCenter: parent.verticalCenter; spacing: 8
                    Label { id: number; text: Lang.t(parent.parent.modelData[1]); color: parent.parent.on || parent.parent.pointed || door.shown || root.topWalks ? root.signal : root.grey }
                    Label { text: Lang.t(parent.parent.modelData[2]); visible: root.width >= (root.topWalks ? 900 : 1060) || parent.parent.on; color: parent.parent.on || nh.hovered ? root.paper : root.fog }      // (in a narrow window the numbers do, or they run into the name on the left)
                }
                Rectangle { y: 28; height: 2; color: root.signal; width: parent.on ? parent.width : nh.hovered ? 16 : 0        // it draws itself under the place you are at
                            Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } } }
                HoverHandler { id: nh; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: { root.forceActiveFocus(); root.go(parent.modelData[0]) } }
            }
        }
        // Not on the doorway, which has its own Walk around: there its place stays empty, so that the six places do
        // not move under the hand when one of them is chosen.
        Item {
            width: navRoam.width; height: navRoam.height
            Btn { id: navRoam; objectName: "nav.roam"; visible: !door.shown && root.mode === "menu" && (!root.noCard || root.inWindow); outlined: true; label: Lang.t("Walk around"); onClicked: root.go("roam") }
        }
    }

    Rectangle {
        id: noticeCard
        objectName: "notice"
        z: 100                               // over everything in the view: a notice nobody can see says nothing
        readonly property bool up: root.notice !== "" && root.saidAt === "card"      // (with a card open the line at the foot says it, at the easel the board under the bench: noteLine)
        readonly property bool aside: arrivalCard.aside                              // (the two keep one edge)
        readonly property real rests: !aside && root.topWalks && (root.width + width) / 2 > roomKinds.x - 12 ? roomKinds.y + roomKinds.folded + 12 : 58      // (clear of the choice of views)
        x: aside ? root.width - width - 28 : Math.round((root.width - width) / 2)
        y: rests
        visible: opacity > 0.01; opacity: up ? root.fade : 0
        Behavior on opacity { NumberAnimation { duration: 350 } }
        readonly property real room_: Math.min(root.width - 120, 760, aside ? arrivalCard.most - 46 : 760)
        width: Math.min(noticeLabel.implicitWidth, room_) + 46; height: noticeLabel.height + 15
        color: root.ink; border.color: root.outline
        transform: Translate { y: noticeCard.up ? 0 : -10; Behavior on y { NumberAnimation { duration: 350; easing.type: Easing.OutCubic } } }
        SmallShade { }
        Lamplit { tab: false }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: (w) => { w.accepted = true } }      // (what lies behind the notice is not meant)
        Rectangle { width: 5; height: parent.height; color: root.signal }
        Small { id: noticeLabel; x: 24; y: 7; width: Math.min(implicitWidth, parent.room_); font.pixelSize: 16; lineHeight: 1.3; text: Lang.t(root.noticeShown) }      // (a sentence: the interface face, not capitals)
    }
    // A book has come down the hatch: which one, and the way to it. The card is for when nothing is open; over an open
    // card the line at the foot of the window says the same (footLine).
    Rectangle {
        id: arrivalCard
        objectName: "arrival"
        z: 99                                // under a notice
        readonly property bool shown: root.arrivalUp && root.saidAt === "card"
        property var first: null             // (kept while it fades)
        property int others: 0              // how many came with it, not looked at yet
        readonly property bool offer: !!(first && first.offer)                       // not a book that has come: another copy of one that could not
        readonly property bool here: offer && first.offer === "here"
        readonly property bool voice: offer && first.offer === "voice"               // Bagira's voice, an extra
        readonly property string kicker: voice ? "Bagira speaks Serbian" : offer ? "There is another copy" : others > 0 ? (others + 1) + " books have arrived" : "A book has arrived"
        readonly property string line: voice ? "Recorded lines, kept on this computer. Without them you read what she says." : here ? "A copy with the same title and size is already on this computer." : offer ? "Someone else shares a copy with the same title and size."
                                     : others > 0 ? "They wait for you in the hatch under the desk." : "It waits for you in the hatch under the desk."
        readonly property string later: voice ? "Not now" : "Later"
        readonly property string answer: voice ? "Download" : here ? "Open that copy" : offer ? "Try that copy" : "Go to the hatch"
        readonly property real atSide: root.width - 28 - (door.x + door.width + 12)  // the room between the doorway's own column and the end of the menu's row
        readonly property bool aside: door.shown && root.width < 1160 && atSide >= 240      // on a narrow doorway: at the right, beside that column and not across its heading
        readonly property real most: aside ? atSide : root.width - 32
        readonly property bool short_: root.height < 620
        readonly property real need: (short_ ? 94 : 138) + arrivalDo.wide + 28      // what it takes with the answers beside the book
        readonly property bool stacked: most < need                                  // no room for that: the answers go under the book
        readonly property bool low: short_ || stacked
        readonly property bool keyed: root.hasKeys       // (while you type, the letters are yours)
        readonly property real rests: !aside && root.topWalks && (root.width + width) / 2 > roomKinds.x - 12 ? roomKinds.y + roomKinds.folded + 12 : 58      // (clear of the choice of views)
        x: aside ? root.width - width - 28 : Math.round((root.width - width) / 2)
        y: noticeCard.up ? noticeCard.y + noticeCard.height + 10 : rests
        Behavior on y { enabled: arrivalCard.visible; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        width: Math.min(most, stacked ? Math.max(400, arrivalDo.wide + 36) : Math.max(500, need))
        height: stacked ? arrivalDo.y + arrivalDo.height + 16 : arrivalLines.height + arrivalDo.height + (low ? 40 : 60)
        color: root.card; border.color: root.rule
        visible: opacity > 0.01; opacity: shown ? root.fade : 0
        Behavior on opacity { NumberAnimation { duration: arrivalCard.shown ? 380 : 220; easing.type: Easing.OutCubic } }
        transform: Translate { y: arrivalCard.shown ? 0 : -14; Behavior on y { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } } }
        readonly property var latest: root.arrivals.length ? root.arrivals[root.arrivals.length - 1] : null
        onLatestChanged: if (latest) { first = latest; others = root.arrivals.filter((a) => !a.offer).length - 1; arrivalOff.restart(); if (shown) askCover() }
        onShownChanged: if (shown) askCover()
        onVisibleChanged: if (!visible) { coverAsk++; dropCover() }
        // (not answered: it goes by itself; the lamp on the hatch stays lit)
        Timer { id: arrivalOff; interval: 30000; running: arrivalCard.shown && !arrivalHover.hovered || arrivalLine.shown && !lineHover.hovered || footLine.book && !footHover.hovered; onTriggered: root.arrivals = [] }
        property string cover: ""
        property int coverAsk: 0
        function dropCover() { if (cover && root.live && typeof root.shelf.releaseSandboxImageUrl === "function") root.shelf.releaseSandboxImageUrl(cover); cover = "" }
        function askCover() {                                               // its cover if this machine holds it, else cloth: asking tells nobody
            const ask = ++coverAsk
            dropCover()
            if (!root.live || !first || !first.work.cid || typeof root.shelf.coverHere !== "function") return
            root.shelf.coverHere(first.work, function (url) {
                url = String(url || "")
                if (ask !== arrivalCard.coverAsk) { if (url && typeof root.shelf.releaseSandboxImageUrl === "function") root.shelf.releaseSandboxImageUrl(url); return }
                arrivalCard.cover = url
            })
        }
        Shade { }
        Lamplit { }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: (w) => { w.accepted = true } }      // (what lies behind the card is not meant)
        HoverHandler { id: arrivalHover }
        Item {                                                              // lit as the chosen book on a shelf is
            id: arrivalBook
            x: arrivalCard.low ? 18 : 28; y: arrivalCard.stacked ? 14 : Math.round((parent.height - height) / 2); width: arrivalCard.low ? 58 : 82; height: Math.round(width * 1.4)
            Glow { anchors.fill: parent; reach: arrivalCard.low ? 12 : 18; opacity: arrivalCard.shown ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 1100; easing.type: Easing.InOutQuad } } }
            Image { objectName: "arrival.bagira"; visible: arrivalCard.voice; x: 4; y: 4; width: parent.width - 8; height: parent.height - 8; source: visible ? "tex/bagira.png" : ""; fillMode: Image.PreserveAspectCrop; sourceSize.height: 330; asynchronous: true }
            Bound { visible: !arrivalCard.voice; x: 4; y: 4; width: parent.width - 8; height: parent.height - 8; lit: true; work: arrivalCard.first ? arrivalCard.first.work : ({ title: "" }); cloth: othersScreen.clothOf(work); picture: arrivalCard.cover }
            Chosen { anchors.fill: parent; on: true }
        }
        Column {
            id: arrivalLines
            x: arrivalBook.x + arrivalBook.width + (arrivalCard.low ? 18 : 28); y: arrivalCard.low ? 14 : 22
            width: parent.width - (arrivalCard.stacked ? 18 : 28) - x; spacing: arrivalCard.low ? 4 : 7
            Label { objectName: "arrival.kicker"; width: parent.width; elide: Text.ElideRight; size: 11; text: Lang.t(arrivalCard.kicker); color: root.signal }
            Display { objectName: "arrival.title"; width: parent.width; size: arrivalCard.low ? 22 : 28; maximumLineCount: arrivalCard.short_ && !arrivalCard.stacked ? 1 : 2; elide: Text.ElideRight; text: arrivalCard.first ? arrivalCard.first.title : "" }
            Small { objectName: "arrival.line"; width: parent.width; font.pixelSize: 14; color: root.fog
                    text: Lang.t(arrivalCard.line) }
        }
        Grid {                                                              // the two answers, each with its key after it; one under the other where the card is too narrow for both
            id: arrivalDo
            readonly property real wide: arrivalGo.width + columnSpacing + arrivalLater.width
            x: arrivalCard.stacked ? arrivalBook.x : arrivalLines.x
            y: arrivalCard.stacked ? Math.max(arrivalBook.y + arrivalBook.height, arrivalLines.y + arrivalLines.height) + 14 : arrivalLines.y + arrivalLines.height + (arrivalCard.low ? 12 : 16)
            columns: !arrivalCard.stacked || arrivalCard.width - 36 >= wide ? 2 : 1; columnSpacing: 26; rowSpacing: 10
            Row {
                id: arrivalGo
                spacing: 10
                Btn { objectName: "arrival.go"; label: Lang.t(arrivalCard.answer); onClicked: root.answerArrival(true) }
                Key { objectName: "arrival.go.key"; visible: arrivalCard.keyed; anchors.verticalCenter: parent.verticalCenter; size: 12; cap: "Y"; lit: true }
            }
            Row {
                id: arrivalLater
                spacing: 10
                Btn { objectName: "arrival.later"; outlined: true; arrow: false; label: Lang.t(arrivalCard.later); onClicked: root.answerArrival(false) }
                Key { objectName: "arrival.later.key"; visible: arrivalCard.keyed; anchors.verticalCenter: parent.verticalCenter; size: 12; hot: false; cap: "N" }
            }
        }
    }
    // With a card open, what comes by itself is one line at the foot of the window, where the status line stands: a
    // notice, or a book that has arrived with its two answers. The line is as wide as the window and no taller than
    // the foot a card leaves free, so it lies over no heading and no button, whatever is open; the status line makes
    // way for as long as it is there. A notice goes first, as on the studio's board; the book waits behind it.
    Rectangle {
        id: footLine
        objectName: "footLine"
        z: 100                               // over every card: the two that fill a low window (the notes board, Bagira's question) have their own foot under it
        readonly property bool news: root.saidAt === "line" && root.notice !== ""
        readonly property bool book: root.saidAt === "line" && root.arrivalUp && !news
        readonly property bool shown: news || book
        readonly property bool keyed: root.hasKeys       // (while you type, the letters are yours)
        width: parent.width; height: 32; y: parent.height - height
        color: root.ink
        visible: opacity > 0.01; opacity: shown ? root.fade : 0
        Behavior on opacity { NumberAnimation { duration: footLine.shown ? 260 : 200; easing.type: Easing.OutCubic } }
        transform: Translate { y: footLine.shown ? 0 : 8; Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } } }
        Lamplit { tab: false; anchors.leftMargin: -1 }                      // (the hairline a card has down its left edge falls outside the window)
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: (w) => { w.accepted = true } }      // (what lies behind the line is not meant)
        HoverHandler { id: footHover }
        Rectangle { x: 28; anchors.verticalCenter: parent.verticalCenter; width: 7; height: 7; color: root.signal }
        Small {                                                             // a notice: whole, set smaller or on two lines before it loses a word
            id: footNews
            objectName: "footLine.notice"
            x: 45; y: 1; width: parent.width - x - 28; height: parent.height - 2; verticalAlignment: Text.AlignVCenter
            lineHeight: 1.0; fontSizeMode: Text.Fit; minimumPixelSize: 11; maximumLineCount: 2; elide: Text.ElideRight
            text: Lang.t(root.noticeShown)
            visible: opacity > 0.01; opacity: footLine.news ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 180 } }
        }
        Item {                                                              // a book that has arrived: which one, and the two answers at the right, where the keys of the status line stand
            anchors.fill: parent
            visible: opacity > 0.01; opacity: footLine.book ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 180 } }
            Label { id: footKicker; objectName: "footLine.kicker"; x: 45; anchors.verticalCenter: parent.verticalCenter; size: 11; color: root.signal
                    text: Lang.t(arrivalCard.kicker) }
            Text { textFormat: Text.PlainText
                   objectName: "footLine.title"; x: footKicker.x + footKicker.width + 14; anchors.verticalCenter: parent.verticalCenter
                   width: Math.max(0, Math.min(implicitWidth, footDo.x - 24 - x)); elide: Text.ElideRight
                   font.family: root.sans; font.pixelSize: 13; color: root.paper; text: arrivalCard.first ? arrivalCard.first.title : "" }
            Row {
                id: footDo
                anchors.right: parent.right; anchors.rightMargin: 28; height: parent.height; spacing: 22
                KeyWord { objectName: "footLine.go"; height: parent.height; cap: "Y"; main: true; keyed: footLine.keyed; words: Lang.t(arrivalCard.answer); onTapped: if (footLine.book) root.answerArrival(true) }
                KeyWord { objectName: "footLine.later"; height: parent.height; cap: "N"; keyed: footLine.keyed; words: Lang.t(arrivalCard.later); onTapped: if (footLine.book) root.answerArrival(false) }
            }
        }
    }
    // What the cat says, when she says anything: under the middle of the view, where a film would put it.
    Rectangle {
        id: catCard
        objectName: "cat.says"
        z: 99
        anchors.horizontalCenter: parent.horizontalCenter; y: parent.height - height - 122
        visible: opacity > 0.01; opacity: root.catSaid !== "" && root.mode === "roam" && (root.panel === "" || root.catLine >= 0 && root.panel !== "studio") ? root.fade : 0      // (nor over what you are painting)
        Behavior on opacity { NumberAnimation { duration: 220 } }
        readonly property bool low: root.height < 700                    // (a low window: smaller words on longer lines, so that she is not behind them)
        readonly property real room_: Math.min(root.width - 160, low ? 840 : 720)
        width: Math.min(Math.max(catWords.implicitWidth, catWho.implicitWidth + 14), room_) + 56; height: catWords.height + (low ? 52 : 62)
        color: root.ink; border.color: root.outline
        SmallShade { }
        Lamplit { }
        Rectangle { x: 28; y: 22; width: 7; height: 7; color: root.signal }
        Label { id: catWho; x: 43; y: 18; text: Lang.t("BAGIRA"); font.pixelSize: 11; font.letterSpacing: 1.6; color: root.signal }
        Text { textFormat: Text.PlainText; id: catWords; x: 28; y: 38; width: Math.min(implicitWidth, parent.room_); wrapMode: Text.Wrap; lineHeight: 1.18; lineHeightMode: Text.ProportionalHeight
               font.family: root.serif; font.pixelSize: catCard.low ? 20 : 25; font.letterSpacing: catCard.low ? -0.2 : -0.4; color: root.paper; text: root.catSaidShown }
    }
    // After a glass: the question. Answered with a key, since the mouse is looking about the room.
    Rectangle {
        objectName: "rakija.more"
        z: 99
        anchors.horizontalCenter: parent.horizontalCenter; y: parent.height - height - 122 - (catCard.visible ? catCard.height + 10 : 0)
        visible: opacity > 0.01; opacity: root.oneMore && root.mode === "roam" ? root.fade : 0
        Behavior on opacity { NumberAnimation { duration: 180 } }
        width: moreRow.width + 56; height: 90
        color: root.ink; border.color: root.outline
        SmallShade { }
        Lamplit { }
        Rectangle { x: 28; y: 22; width: 7; height: 7; color: root.signal }
        Label { x: 43; y: 18; text: Lang.t("RAKIJA"); font.pixelSize: 11; font.letterSpacing: 1.6; color: root.signal }
        Row {
            id: moreRow
            x: 28; y: 40; spacing: 26
            Display { text: Lang.t("One more?"); size: 28; wrapMode: Text.NoWrap; anchors.verticalCenter: parent.verticalCenter }
            Row { spacing: 8; anchors.verticalCenter: parent.verticalCenter
                  Key { cap: "Y"; size: 14; lit: true }
                  Label { text: Lang.t("yes"); font.pixelSize: 13; font.capitalization: Font.MixedCase; anchors.verticalCenter: parent.verticalCenter } }
            Row { spacing: 8; anchors.verticalCenter: parent.verticalCenter
                  Key { cap: "N"; size: 14; hot: false }
                  Label { text: Lang.t("no"); font.pixelSize: 13; font.capitalization: Font.MixedCase; anchors.verticalCenter: parent.verticalCenter } }
        }
    }
    // The 3D view was chosen and this install comes without it: what it is and what it takes, before anything is downloaded.
    Item {
        id: get3d
        objectName: "get3d"
        anchors.fill: parent
        z: 96
        readonly property bool low: height < 640
        property string why: ""                   // why the download did not start
        function leave() { root.getAsk = false; root.forceActiveFocus() }
        enabled: root.getAsk
        visible: opacity > 0.01
        opacity: root.getAsk ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 220 } }
        Rectangle { anchors.fill: parent; color: root.ink; opacity: 0.72 }
        MouseArea { anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onWheel: (w) => { w.accepted = true } }
        Rectangle {
            objectName: "get3d.card"
            anchors.centerIn: parent
            width: Math.min(parent.width - 56, 620); height: Math.ceil(getCol.implicitHeight) + (get3d.low ? 36 : 60)
            scale: Math.min(1, (parent.height - 12) / height)
            color: root.ink; border.color: root.rule
            Shade { }
            Lamplit { }
            CardClose { objectName: "get3d.close"; anchors.right: parent.right; anchors.rightMargin: getCol.x; y: getCol.y; onClosed: get3d.leave() }
            Column {
                id: getCol
                x: get3d.low ? 24 : 36; y: get3d.low ? 18 : 30; width: parent.width - x * 2; spacing: get3d.low ? 8 : 12
                Label { text: Lang.t(root.fetching3d ? "On its way" : "Before it is downloaded"); color: root.signal }
                Display { width: parent.width; size: get3d.low ? 28 : 40; text: Lang.t("Get the 3D view?") }
                Small { width: parent.width; font.pixelSize: 15; color: root.fog
                        text: Lang.t("The room in a window of its own, where walking about is smoothest. It is an extra: Static view and Room view work without it.") }
                Item { width: 1; height: 2 }
                Repeater {
                    model: [["To download", roomKinds.getSize + " MB"], ["On your disk", roomKinds.outerSize + " MB"], ["What comes", "Godot, the program that draws it, and the room's pictures and sounds"]]
                    Item {
                        id: getRow
                        required property var modelData
                        required property int index
                        objectName: "get3d.fact." + index
                        width: getCol.width; height: getSays.implicitHeight + 11
                        Rectangle { width: parent.width; height: 1; color: root.rule }
                        Label { y: 10; size: 11; color: root.grey; text: Lang.t(getRow.modelData[0]) }
                        Small { id: getSays; x: 150; y: 9; width: parent.width - x; text: Lang.t(getRow.modelData[1]) }
                    }
                }
                Item {                                             // how far it is
                    objectName: "get3d.bar"
                    visible: root.fetching3d; width: parent.width; height: 34
                    Small { objectName: "get3d.far"; text: root.fetched3d; color: root.paper }
                    Rectangle { y: 26; width: parent.width; height: 4; color: root.rule
                        Rectangle { height: parent.height; width: parent.width * (root.extra ? root.extra.got : 0); color: root.signal } }
                }
                Small { objectName: "get3d.why"; visible: get3d.why !== ""; width: parent.width; color: root.signal; text: Lang.t(get3d.why) }
                Item { width: 1; height: 2 }
                Item {
                    width: parent.width; height: getYes.height
                    Row {
                        anchors.verticalCenter: parent.verticalCenter; spacing: 10
                        Btn { objectName: "get3d.cancel"; outlined: true; arrow: false; label: Lang.t(root.fetching3d ? "Stop" : "Not now"); onClicked: { if (root.fetching3d) root.extra.stop(); get3d.leave() } }
                        Key { visible: !root.fetching3d; anchors.verticalCenter: parent.verticalCenter; size: 12; hot: false; cap: "Esc" }
                    }
                    Btn { id: getYes; objectName: "get3d.yes"; anchors.right: parent.right; arrow: !root.fetching3d; label: Lang.t(root.fetching3d ? "Carry on meanwhile" : "Download")
                          onClicked: { get3d.why = ""; if (root.fetching3d || !root.extra) get3d.leave(); else root.extra.start() } }
                }
            }
        }
    }
    // Before a book is fetched: the two ways it can come, what each costs, and where the switch stands.
    Item {
        id: how
        objectName: "how"
        anchors.fill: parent
        z: 96
        readonly property bool shown: !!root.fetchAsk
        readonly property bool low: height < 790            // a low window: the rows close up, so the card need not be shrunk (a shrunk hairline breaks)
        readonly property bool keeping: !!root.fetchAsk && root.fetchAsk.what === "keep"
        readonly property bool news: root.saidAt === "question" && root.notice !== ""      // the room has something to say meanwhile: the card's last line says it
        function leave() { root.fetchAsk = null; root.forceActiveFocus() }                 // not now: nothing is fetched
        property string title: ""                 // held while the card fades away
        property string wait: ""
        onShownChanged: if (shown) {
            const w = root.fetchAsk.work
            title = w.title || "Untitled"
            wait = root.live && typeof root.shelf.privateWaitFor === "function" ? root.shelf.privateWaitFor(w) : ""
        }
        visible: opacity > 0.01
        opacity: shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 220 } }
        Rectangle { anchors.fill: parent; color: root.ink; opacity: 0.72 }
        MouseArea { anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onWheel: (w) => { w.accepted = true } }    // nothing behind the question answers
        Rectangle {
            objectName: "how.card"
            anchors.centerIn: parent
            width: Math.min(parent.width - 56, 940); height: Math.ceil(howCol.implicitHeight) + (how.low ? 26 : 58)
            scale: Math.min(1, (parent.height - 12) / height)
            color: root.ink; border.color: root.rule
            Shade { }
            Lamplit { }
            CardClose { objectName: "how.close"; anchors.right: parent.right; anchors.rightMargin: howCol.x; y: howCol.y; onClosed: how.leave() }
            Column {
                id: howCol
                x: how.low ? 24 : 36; y: how.low ? 14 : 30; width: parent.width - x * 2; spacing: how.low ? 4 : 10
                Label { text: Lang.t("Before it is fetched"); color: root.signal }
                Display { width: parent.width; size: how.low ? 28 : 46; text: Lang.t("How should it come?") }
                Text { textFormat: Text.PlainText; width: parent.width; wrapMode: Text.Wrap; font.family: root.sans; font.pixelSize: 15; lineHeight: 1.35; lineHeightMode: Text.ProportionalHeight; color: root.fog
                       text: Lang.t("“" + how.title + "” is not on this machine yet. There are two ways to bring it here; they differ in who can see that you asked, and in how long it takes. Either way it comes down the hatch under the desk: its lamp lights, and you are told.") }
                Item { width: 1; height: 2 }
                Row {
                    width: parent.width; spacing: 12
                    Way {
                        id: wayPrivate
                        low: how.low
                        objectName: "how.way.private"
                        width: Math.floor((parent.width - 12) / 2); height: Math.max(wayPrivate.need, wayDirect.need)
                        now: root.privacy; state_: "With privacy on"; name: "Through the mixnet"; go: "Fetch it privately"; key: "private"
                        blocked: root.mixnetOff
                        facts: [["Who can see", "It travels through several relays of the Logos mixnet, so it is hard for anyone, even the reader who sends the book, to tell that you asked."],
                                ["How long", how.wait !== "" ? "It takes longer: " + how.wait + ". You can read other books meanwhile."
                                                             : "It takes longer: tens of seconds for a small book, several minutes for a large one, and it is not ready in the first moments after the node starts. You can read other books meanwhile."],
                                ["Afterwards", "It waits in the hatch until you take it: take it there, or press Read again. From then on you open it from the Parallel Shelf."
                                               + " Your node does not pass this one on, since that would show you have it, and so it does not stand on Your Shelf."]]
                        onChosen: root.fetchThe(true)
                    }
                    Way {
                        id: wayDirect
                        low: how.low
                        objectName: "how.way.direct"
                        width: wayPrivate.width; height: wayPrivate.height
                        now: !root.privacy; state_: "With privacy off"; name: "Directly"; go: "Fetch it directly"; key: "direct"
                        facts: [["Who can see", "Your node asks the network who holds this book and fetches it from them. They, and the nodes asked on the way, can see your network address."],
                                ["How long", "A small book is here in seconds."],
                                ["Afterwards", "It waits in the hatch until you take it" + (how.keeping ? ", then stands on Your Shelf." : ": take it there, or press Read again.") + " Close the app, and it goes to Your Shelf by itself." + " Your node then offers it to other readers, who can see that it does."]]
                        onChosen: root.fetchThe(false)
                    }
                }
                Item { width: 1; height: 2 }
                Item {                                                      // the last line: what your answer is for, and the way out of the question
                    width: parent.width; height: Math.max(howNote.implicitHeight, howLeave.height)
                    Small { id: howNote; anchors.verticalCenter: parent.verticalCenter; width: parent.width - howLeave.width - 24; color: root.grey
                            visible: opacity > 0.01; opacity: how.news ? 0 : 1
                            Behavior on opacity { NumberAnimation { duration: 180 } }
                            text: Lang.t("Your answer is for this book only; the privacy switch by the door stays as it is. Only a fetch through the mixnet is hard to trace: everyone can still see the books you share yourself.") }
                    Item {                                                  // a notice that comes meanwhile stands in its place: the card fills a low window, and nothing may lie over it
                        width: howNote.width; height: parent.height
                        visible: opacity > 0.01; opacity: how.news ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 180 } }
                        Rectangle { y: Math.round((parent.height - height) / 2); width: 7; height: 7; color: root.signal }
                        Small { objectName: "how.notice"; x: 17; width: parent.width - x; height: parent.height; verticalAlignment: Text.AlignVCenter
                                lineHeight: 1.3; fontSizeMode: Text.Fit; minimumPixelSize: 11; elide: Text.ElideRight; text: Lang.t(root.noticeShown) }
                    }
                    Row {
                        id: howLeave
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 10
                        Btn { objectName: "how.cancel"; outlined: true; arrow: false; label: Lang.t("Not now"); onClicked: how.leave() }
                        Key { anchors.verticalCenter: parent.verticalCenter; size: 12; hot: false; cap: "Esc" }
                    }
                }
            }
        }
    }
    // Bagira at the foot of the doorway: she looks up at you over the window's lower edge, lamplight behind her. A click
    // on her starts her tour, one on her ball of wool the game with it. The picture lies over the room, the same in the
    // still view and in the full room, so nothing has to line up with what is behind it. Under the menu, over its shade.
    Item {
        id: bagira
        objectName: "hero.tour"
        readonly property real tall: Math.max(112, root.height * 0.20)                       // how much of her stands over the edge,
        readonly property real seen: 0.9313                                                 // which is this much of the picture: under the edge there is more, for when she rises
        readonly property real wide: tall / seen * 822 / 768
        property real past: door.x + doorButtons.width                                       // where the menu's buttons end (the privacy button has a longer word on it for a while: she makes way)
        Behavior on past { enabled: bagira.opacity === 1; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        readonly property bool tight: root.width < 760                                       // few words
        // What there is to do with her stands on both sides of her, two and two: her tour and the wool left, the hoop and
        // the lessons right, each with its picture on the far side. For that she stands in the middle of the room there is
        // beside the menu. Where the window is too narrow for it all four stand right of her, one under the other, the tour
        // first; where her picture does not fit at all, the rows stand alone. Rows that would rise into the menu's column or
        // into the choice of views are left out, from the bottom: their keys work all the same.
        readonly property real beside: Math.round(wide * 0.86) + 18                           // beside her cheek
        // (her hat stands higher than her ears: where the line of keys under the menu ends over her head she moves on past its end, as far as the rows leave her room)
        readonly property real hatClear: root.festive && doorKeys.visible ? Math.min(door.x + doorKeys.x + doorKeys.width + 8 + wide * 0.08, root.width - 26 - rowsNeed - beside + wide / 2) : 0
        readonly property real midPlain: Math.max(root.width * 0.524, past + 16 + wide / 2, hatClear)
        readonly property real rowsNeed: Math.ceil(Math.max(wayTour.needs, wayWool.needs, wayHoop.needs, wayDraw.needs))
        readonly property real cheek: Math.round(wide * 0.36) + 18                            // from the middle of her to the rows on either side
        readonly property real halfNeed: cheek + rowsNeed + 12                                // (a ball rolls 12 further)
        readonly property real sidesTop: root.height - 49 - 2 * rowH - 26 - pictureMost       // the top of the pictures there: where the menu's list ends lower, they keep clear of the list too
        readonly property real leftFree: 18 + Math.max(past, sidesTop < door.y + doorFoot.y ? door.x + Math.max(doorList.width, doorKeys.visible ? doorKeys.x + doorKeys.width : 0) : 0)
        readonly property real midLeast: Math.max(midPlain, leftFree + halfNeed)
        readonly property bool fitsSides: !tight && midLeast + halfNeed <= root.width - 26
        readonly property real midSides: Math.max(midLeast, Math.min(root.width - 26 - halfNeed, (leftFree + root.width - 26) / 2))
        readonly property bool fits: fitsSides || midPlain - wide / 2 + beside + rowsNeed + 26 <= root.width
        readonly property bool there: fits && herFace.status !== Image.Error                    // (without her the words do it alone)
        readonly property bool sides: there && fitsSides
        readonly property real mid: sides ? midSides : midPlain                               // where the middle of her is
        readonly property real gamesX: sides ? Math.round(wide / 2 + cheek) : beside
        readonly property real colLeft: x + tourWords.x
        readonly property real colTop: {                                                     // no row may stand higher than this
            let top = shelfName.y + shelfName.height + 12
            if (colLeft < door.x + door.width + 12) top = Math.max(top, door.y + doorFoot.y + doorButtons.y)        // (under the menu's rows; its buttons end before her)
            if (roomKinds.visible && colLeft + tourWords.wide + 24 > roomKinds.x) top = Math.max(top, roomKinds.y + roomKinds.folded + 12)
            if (root.still) for (const n of ["darts", "painting", "artwork", "contributors"]) {      // (the picture's lamp on a thing that no place of the menu leads to stays free: the rows end under it)
                const t = Logic.TARGETS.find((t) => t[0] === n), at = t ? Logic.fromDoor(t[2], root.width, root.height, root.doorUnit) : null
                if (at && Logic.inWindow(at, root.width, root.height) && at[0] > colLeft - 16 && at[0] < colLeft + tourWords.wide + 40) top = Math.max(top, at[1] + 18)
            }
            return top
        }
        readonly property real rowH: wayWool.height
        readonly property int rows: Math.max(2, Math.floor((root.height - 49 - colTop + tourWords.gap) / (rowH + tourWords.gap)))
        function shows(slot) { return sides || slot < rows }                                   // (0 her tour, 1 the wool, 2 the hoop, 3 the lessons)
        readonly property bool waits: root.still && root.wanted === "tour"                   // asked for, and the full room is not ready yet
        readonly property bool woolWaits: root.still && root.wanted === "wool"
        readonly property bool hoopWaits: root.still && root.wanted === "hoop"
        readonly property bool hot: door.shown && !waits && door.lead && door.cur === door.catStop      // (one light on the menu: the hand puts it on her, the arrow keys take it away again)
        readonly property bool woolHot: door.shown && !woolWaits && door.lead && door.cur === door.catStop + 1      // (or on her ball of wool)
        readonly property bool hoopHot: door.shown && !hoopWaits && door.lead && door.cur === door.catStop + 2
        readonly property bool drawHot: door.shown && door.lead && door.cur === door.catStop + 3
        readonly property bool told: !tight && root.height >= 640                             // room for a small line under each
        readonly property int pictureMost: !told ? 30 : root.width < 1160 ? 48 : 56           // how large the picture of a row is where two rows stand on each side of her,
        readonly property int picture: told && !sides ? 48 : pictureMost                      // and where they stand one under the other
        x: Math.round(there ? mid - wide / 2 : past)
        anchors.bottom: parent.bottom
        width: tourWords.x + tourWords.width; height: tall
        enabled: door.shown
        visible: opacity > 0.01 && !root.filming; opacity: door.opacity
        // The light behind her: the one round a chosen book, along her own outline. A picture too (tex/bagira-glow.png,
        // from the same script): signal yellow at her fur and lamplight gold further out, as thin yellow turns olive
        // over the brown floor. It rises with her, and is cut by the window's edge.
        Item {
            readonly property real u: bagira.wide / 1932                                      // a point of the photograph; the light reaches 600 of them past it
            x: Math.round(-600 * u); y: Math.round(-640 * u); width: bagira.wide + 1200 * u; height: parent.height - y; clip: true
            Image {
                id: lamplight
                objectName: "hero.tour.glow"
                property real rise: door.shown ? 1 : 0                                       // it comes up when the doorway opens
                Behavior on rise { NumberAnimation { duration: door.shown ? 1200 : 300; easing.type: Easing.InOutQuad } }
                property real glow: bagira.hot ? 0.80 : 0.52
                Behavior on glow { NumberAnimation { duration: 160 } }
                y: herFace.y - 16; width: parent.width; height: 2532 * parent.u
                source: "tex/bagira-glow.png"; asynchronous: true; smooth: true
                visible: bagira.there; opacity: rise * glow * herFace.opacity
            }
        }
        Item {
            y: -16; width: bagira.wide; height: parent.height + 16; clip: true               // (cut by the window's edge, whatever lies under the room)
            Image {
                id: herFace
                objectName: "hero.tour.picture"
                y: 16 - (bagira.hot ? 4 : 0); width: bagira.wide; height: bagira.tall / bagira.seen
                Behavior on y { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                source: "tex/bagira.png"; asynchronous: true; mipmap: true; smooth: true
                visible: bagira.fits; opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 300 } }
                Hat { objectName: "hero.tour.hat" }
            }
        }
        // What there is to do with her. Each has its key right beside her, its words next to it and its picture on
        // the far side, the left a mirror of the right, in lamplight like hers, standing on the row's line. When the light comes to a row its picture
        // comes forward; the ball of wool rolls outwards and pays out more yarn, the basketball rolls too. While the full
        // room is made ready for one of them, it turns on the spot.
        component WayIn: Column {
            id: way
            property string words; property string cap; property string small
            property bool hot: false
            property bool waits: false
            property string pic: ""                                                          // tex/<pic>.png, and its light in tex/<pic>-glow.png
            property bool rolls: false
            property int slot: -1                                                            // which of the four beside her
            readonly property bool mirrored: bagira.sides && slot < 2           // left of her: the picture at the left end, the words up against her
            property int stop: 0                                                             // which of her stops in the doorway's round
            property string tapName: ""
            property real wide: tourWords.wide
            signal chosen()
            readonly property bool keyed: !bagira.tight && !waits                           // (asked of the row, not of the key: a row that is not shown still knows how wide it would be)
            readonly property real needs: Math.max(wayWords.implicitWidth + (keyed ? 12 + wayKey.width : 0) + 12 + bagira.pictureMost, bagira.told ? waySmall.implicitWidth : 0)      // (the small line too: in another language it can be the longer one)
            readonly property real lineY: wayHead.height + spacing
            readonly property real line: width + (rolls ? wayPic.rolled : 0)      // (as long in every row, and longer as a ball rolls: it is its yarn)
            width: wide; spacing: 6; z: 4 - slot                                             // (the light of a picture lies under the row over it)
            x: mirrored ? leftWords.x : tourWords.x
            y: tourWords.y + (bagira.sides ? slot % 2 : slot) * (bagira.rowH + tourWords.gap)
            Item {
                id: wayHead
                width: parent.width; height: Math.max(wayWords.implicitHeight, way.keyed ? wayKey.height : 0)
                Image {
                    objectName: way.objectName + ".light"
                    property real glow: way.hot ? 0.80 : 0.52
                    Behavior on glow { NumberAnimation { duration: 160 } }
                    readonly property real u: wayPic.width / 256                             // a point of the picture; its light has 168 more on every side
                    x: wayPic.x - 168 * u; y: wayPic.y - 168 * u; width: 592 * u; height: width
                    source: "tex/" + way.pic + "-glow.png"; asynchronous: true; smooth: true
                    visible: wayPic.status === Image.Ready; opacity: lamplight.rise * glow
                }
                Image {
                    id: wayPic
                    objectName: way.objectName + ".picture"
                    property real rolled: way.hot && way.rolls ? 12 : 0
                    Behavior on rolled { NumberAnimation { duration: 340; easing.type: Easing.OutBack } }
                    property real turned: 0
                    NumberAnimation on turned { running: way.waits && way.visible && bagira.visible && root.inFront; from: 0; to: 360; duration: 2400; loops: Animation.Infinite; onStopped: wayPic.turned = 0 }
                    width: bagira.picture; height: width
                    x: way.mirrored ? -rolled : way.width - width + rolled; y: way.lineY - height + 1
                    rotation: turned + (way.mirrored ? -1 : 1) * rolled / (width / 2) * 180 / Math.PI
                    scale: way.hot && !way.rolls ? 1.12 : 1; transformOrigin: way.waits ? Item.Center : Item.Bottom
                    Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    source: "tex/" + way.pic + ".png"; asynchronous: true; mipmap: true; smooth: true
                }
                // The light round the words, the one round her and round the pictures: an outer glow. One gold line runs
                // along the letters' own outline, and past it the light falls off as theirs does; the letters stay
                // paper white and sharp, drawn over it as they always were. The light is worked out from a picture of the letters
                // themselves (glow.frag), so it follows them to the point, whatever the words and their face.
                ShaderEffectSource {
                    id: wayShape
                    width: 0; height: 0                                                      // (only its picture is used)
                    sourceItem: wayWords; hideSource: false; smooth: true
                    sourceRect: Qt.rect(-wayLight.pad, -wayLight.pad, wayLight.width, wayLight.height)
                }
                ShaderEffect {
                    id: wayLight
                    objectName: way.objectName + ".glow"
                    readonly property int pad: 8                                             // room for it about the words
                    readonly property real reach: 5                                          // how far it goes from a letter's edge
                    readonly property real line: 0.7                                         // the gold line along the letters' edge: this wide, and full
                    property real tail: way.hot ? 0.75 : 0.42                                // past the line: this strong, falling off to nothing at `reach`
                    Behavior on tail { NumberAnimation { duration: 160 } }
                    property real glow: way.hot ? 1 : 0.88
                    Behavior on glow { NumberAnimation { duration: 160 } }
                    property var words: wayShape
                    property vector2d point: Qt.vector2d(1 / Math.max(1, width), 1 / Math.max(1, height))
                    x: wayWords.x - pad; y: wayWords.y - pad; width: Math.ceil(wayWords.width) + 2 * pad; height: Math.ceil(wayWords.height) + 2 * pad
                    opacity: lamplight.rise * glow
                    fragmentShader: Qt.resolvedUrl("glow.frag.qsb")
                }
                Key { id: wayKey; objectName: way.objectName + ".key"; visible: way.keyed; x: way.mirrored ? way.width - width : 0; anchors.verticalCenter: parent.verticalCenter; cap: way.cap; hot: false; lit: way.hot }
                Label { id: wayWords; objectName: way.objectName + ".words"; readonly property real from: way.keyed ? wayKey.width + 12 : 0; x: way.mirrored ? way.width - from - implicitWidth : from; anchors.verticalCenter: parent.verticalCenter; size: 13; text: Lang.t(way.waits ? (bagira.tight ? "One moment" : "Getting the room ready") : way.words) }
                MouseArea {                                                                  // the row, and what stands at its end
                    objectName: way.tapName
                    x: way.mirrored ? -12 : -8; y: -5; width: way.width + 20; height: way.height + 10
                    hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onContainsMouseChanged: door.light(door.catStop + way.stop, containsMouse)
                    onClicked: { root.forceActiveFocus(); way.chosen() }
                }
            }
            Rectangle {
                x: way.mirrored ? way.width - width : 0; width: way.line; height: 1; color: root.outline
                Rectangle { x: way.mirrored ? parent.width - width : 0; width: way.hot || way.waits ? parent.width : 0; height: 1; color: root.signal; Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } } }
            }
            Label { id: waySmall; x: way.mirrored ? way.width - implicitWidth : 0; visible: bagira.told; size: 11; color: root.fog; text: Lang.t(way.waits ? " " : way.small) }
        }
        Item {                                                                                // where the rows right of her stand (all of them, where there is no room for two sides)
            id: tourWords
            objectName: "hero.tour.words"
            readonly property real wide: bagira.rowsNeed
            readonly property real gap: bagira.sides && bagira.told ? 26 : bagira.told ? 13 : 11
            readonly property int count: bagira.sides ? 2 : Math.min(bagira.rows, 4)
            x: bagira.there ? bagira.gamesX : 18; y: parent.height - 49 - height
            width: wide; height: count * (bagira.rowH + gap) - gap
        }
        Item {                                                                                // and the two left of her
            id: leftWords
            objectName: "hero.tour.words.left"
            visible: bagira.sides
            x: Math.round(bagira.wide / 2 - bagira.cheek) - width; y: tourWords.y; width: tourWords.width; height: tourWords.height
        }
        WayIn { id: wayTour; objectName: "hero.tour.way"; tapName: "hero.tour.tap"; slot: 0; stop: 0; onChosen: root.tourFromDoor()
                words: Lang.t(bagira.tight ? "Bagira's tour" : "Tour with Bagira"); cap: "T"; small: root.noCard ? "Needs a graphics card" : "90 seconds"; pic: "door-compass"; hot: bagira.hot; waits: bagira.waits }
        WayIn { id: wayWool; objectName: "hero.wool.way"; tapName: "hero.wool"; slot: 1; visible: bagira.shows(1); stop: 1; onChosen: root.woolFromDoor()
                words: Lang.t(bagira.tight ? "Throw wool" : "Throw her the wool"); cap: "G"; small: root.noCard ? "Needs a graphics card" : "Until she has had enough"; pic: "wool"; rolls: true; hot: bagira.woolHot; waits: bagira.woolWaits }
        WayIn { id: wayHoop; objectName: "hero.hoop.way"; tapName: "hero.hoop"; slot: 2; visible: bagira.shows(2); stop: 2; onChosen: root.hoopFromDoor()
                words: Lang.t("Basketball"); cap: "B"; small: root.noCard ? "Needs a graphics card" : "At her hoop, first to seven"; pic: "door-ball"; rolls: true; hot: bagira.hoopHot; waits: bagira.hoopWaits }
        WayIn { id: wayDraw; objectName: "hero.draw.way"; tapName: "hero.draw"; slot: 3; visible: bagira.shows(3); stop: 3; onChosen: root.drawFromDoor()
                words: Lang.t("Learn to draw"); cap: "L"; small: Lessons.ALL.length + " lessons, she teaches"; pic: "door-palette"; hot: bagira.drawHot }
        MouseArea {                                                                            // a click on her is her tour, too
            id: paw
            x: bagira.sides ? leftWords.x + leftWords.width + 10 : 0; y: 0; width: bagira.there ? Math.min(bagira.wide, tourWords.x - 10) - x : 0; height: parent.height
            hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onContainsMouseChanged: door.light(door.catStop, containsMouse)
            onClicked: { root.forceActiveFocus(); root.tourFromDoor() }
        }
    }
    // Her word in the doorway (root.doorSpeak): a slip over her head, right of the menu and inside the window.
    Rectangle {
        id: doorCard
        objectName: "hero.cat.says"
        readonly property real from: door.x + door.width + 20                              // right of the menu's column
        readonly property bool besideKinds: roomKinds.visible && over - 14 - 110 < roomKinds.y + roomKinds.folded + 10      // (it would reach up beside the choice of views, three lines of hers do: then it keeps left of it)
        readonly property real upTo: besideKinds ? roomKinds.x - 12 : root.width - 28
        readonly property real most: Math.min(430, upTo - from)
        readonly property real over: bagira.y + Math.min(0, tourWords.y)      // the top of her or of the rows beside her: whichever stands highest
        width: Math.max(doorWho.implicitWidth, doorWords.width) + 44; height: doorWords.height + 52
        x: Math.round(Math.max(from, Math.min(bagira.mid - width / 2, upTo - width)))
        y: Math.round(over - 14 - height)
        visible: opacity > 0.01 && !root.filming; opacity: root.doorSaid !== "" && door.shown ? door.opacity : 0
        Behavior on opacity { NumberAnimation { duration: 220 } }
        color: root.ink; border.color: root.outline
        // Is there room for it: over her, clear of the places' index and the choice of views, and under the room's name?
        function clear() {
            if (!bagira.there || most < 220 || y < shelfName.y + shelfName.height + 12) return false
            for (const it of [nav, roomKinds]) {
                if (!it.visible) continue
                const p = it.mapToItem(root, 0, 0)
                if (x < p.x + it.width + 10 && p.x < x + width + 10 && y < p.y + it.height + 10 && p.y < y + height + 10) return false
            }
            return true
        }
        SmallShade { }
        Lamplit { }
        Rectangle { x: 22; y: 18; width: 7; height: 7; color: root.signal }
        Label { id: doorWho; x: 37; y: 14; text: "BAGIRA"; font.pixelSize: 11; font.letterSpacing: 1.6; color: root.signal }
        Text { textFormat: Text.PlainText; id: doorWords; x: 22; y: 33; width: Math.min(implicitWidth, doorCard.most - 44); wrapMode: Text.Wrap; lineHeight: 1.18; lineHeightMode: Text.ProportionalHeight
               font.family: root.serif; font.pixelSize: 19; font.letterSpacing: -0.2; color: root.paper; text: root.doorSaidShown }
    }
    // the doorway: what this is, and an index of the room read as past, present and future
    Column {
        id: door
        objectName: "hero"
        x: 28
        y: Math.round((bandTop + bandFoot - height) / 2)       // between the app's name and the status line, with as much air above as below
        width: Math.min(parent.width * 0.5, 584)
        spacing: Math.round(13 + 9 * ease)
        readonly property real bandTop: shelfName.y + shelfName.height
        readonly property real bandFoot: statusLine.y
        readonly property real ease: Math.max(0, Math.min(1, (root.height - 640) / 300))      // 0 in a low window, 1 in a tall one: the rows and the gaps between them open up with the room there is
        readonly property bool low: root.height < 720          // a short window: smaller words and buttons
        readonly property bool terse: root.height < 640        // a shorter one: no room for the paragraph, the list and the buttons come first
        readonly property bool least: root.height < 560        // and a very short one: the heading on one line, so the buttons stay in the window
        readonly property bool broad: width >= 576
        // The heading takes the room the window has left: what stands under it has the height it needs, and over the
        // page and under it there is air, half as much again as between two of its own rows.
        readonly property real air: Math.round(spacing * 1.5)
        readonly property real headRoom: bandFoot - bandTop - 2 * air - doorKicker.height - (terse ? 0 : doorSays.height + spacing) - doorList.height - doorFoot.height - 3 * spacing
        FontMetrics { id: headFace; font.family: root.serif; font.pixelSize: 100 }       // (how tall a line of the heading is for its size)
        // One light stands on the list, as on any console: under the hand, or moved with the arrow keys; Return goes
        // there. While you move it, the place itself lights up in the room behind (the glow of what you aim at).
        property int cur: 0
        property bool lead: false          // you have moved it: the room answers
        readonly property real row: Math.round(34 + 23 * ease)
        readonly property real plain: Math.round(24 + 8 * ease)
        // What no place of the list leads to, and what you do not see from the door either (it is behind you, or this
        // window cuts it off): each has a plain line under the places, and opens as it does in the room. (Left of
        // where these words end counts as not seen.)
        readonly property var unseen: ["painting", "artwork", "contributors"].filter((n) => !root.seenFromDoor(n, x + width))
        readonly property string unseenNames: unseen.join()
        onUnseenNamesChanged: if (cur >= root.places.length) { cur = 0; lead = false }        // (a stop below the places is another one now)
        readonly property int catStop: root.places.length + unseen.length        // (the last four stops are Bagira's, at the foot of the page: her tour, the wool, the hoop and the lessons)
        readonly property int stops: catStop + 4
        readonly property int glows: !shown || !lead ? 0 : cur < root.places.length ? ({ shelves: 1, desk: 2, chair: 4, easel: 14 })[root.places[cur].key] || 0
                                   : cur < catStop ? Logic.TARGETS.find((t) => t[0] === unseen[cur - root.places.length])[1] : 0
        onShownChanged: if (!shown) lead = false
        function stopShown(i) { return i < catStop || bagira.shows(i - catStop) }       // (a row of hers that this window has no room for is no stop)
        function lightBy(by) { if (lead) { let n = cur; do n = (n + by + stops) % stops; while (!stopShown(n) && n !== cur); cur = n } lead = true }
        function light(stop, on) { if (on) { cur = stop; lead = true } else if (cur === stop) { cur = 0; lead = false } }      // the hand is on one of those two, or has left it
        function enter() { if (cur < root.places.length) root.go(root.places[cur].key); else if (cur < catStop) root.use(unseen[cur - root.places.length]); else if (cur === catStop) root.tourFromDoor(); else if (cur === catStop + 1) root.woolFromDoor(); else if (cur === catStop + 2) root.hoopFromDoor(); else root.drawFromDoor() }
        Shortcut { sequence: "Up"; enabled: root.heard && door.shown; onActivated: if (root.firstRun()) door.lightBy(-1) }
        Shortcut { sequence: "Down"; enabled: root.heard && door.shown; onActivated: if (root.firstRun()) door.lightBy(1) }
        Shortcut { sequences: ["Return", "Enter"]; enabled: root.heard && door.shown && door.lead; onActivated: if (root.firstRun()) door.enter() }
        readonly property bool shown: root.mode === "menu" && root.at === "door" && !root.panel
        opacity: shown ? root.fade : 0
        visible: opacity > 0.01
        enabled: shown                     // (while it fades away under a card that has just opened, a press on that card is not a press on a row here)
        Behavior on opacity { NumberAnimation { duration: 500; easing.type: Easing.OutCubic } }
        transform: Translate { y: door.shown ? 0 : 12; Behavior on y { NumberAnimation { duration: 500; easing.type: Easing.OutCubic } } }
        Label { id: doorKicker; objectName: "hero.kicker"; text: Lang.t("01  ·  Doorway"); color: root.signal }
        Display { objectName: "hero.heading"; width: door.least ? root.width - 56 : parent.width; text: Lang.t(door.least ? "Keep what you read." : "Keep what\nyou read.")
                  size: Math.round(Math.max(door.least ? 40 : 48, Math.min(98, root.width * 0.065, root.height * (door.low ? 0.098 : 0.107), door.headRoom / ((door.least ? 1 : 2) * headFace.height / 100)))) }
        Small { id: doorSays; objectName: "hero.says"; visible: !door.terse; width: Math.min(parent.width, 470); font.pixelSize: door.low ? 13 : 15; color: root.fog; text: Lang.t("Parallel Shelf is a library held by its readers. Books travel reader to reader over Logos Storage; the list of what is shared, over Logos Messaging. No central shelf to close. Testnet: still experimental.") }
        Column {
            id: doorList
            objectName: "hero.list"
            width: Math.min(parent.width, Math.max(340, root.width / 2 - root.height * 0.29 - 40))          // (up to the left computer, wherever it stands in this window: an arrow must not lie on its screen)
            component RowLight: Rectangle {                           // the light on a row: in from the edge of the window, along the row, out before its end
                property real warm: 0
                x: -door.x; y: 1; width: parent.width + door.x; height: parent.height - 1
                opacity: warm; visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                gradient: Gradient { orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: root.thin(root.signal, 0.42) } GradientStop { position: 0.07; color: root.thin(root.tan, 0.46) }        // (lamplight on a dark board is brass: signal alone would turn it olive)
                    GradientStop { position: 0.55; color: root.thin(root.tan, 0.26) } GradientStop { position: 1; color: root.thin(root.tan, 0) } }
                Rectangle { width: 5; height: parent.height; color: root.signal }
            }
            Repeater {
                model: root.places
                delegate: Item {
                    id: pl
                    required property var modelData
                    required property int index
                    readonly property bool on: door.cur === index
                    objectName: "place." + modelData.key
                    width: parent.width; height: door.row
                    // the rows come in one after the other, from the side the light comes from
                    transform: Translate { x: door.shown ? 0 : -18; Behavior on x { SequentialAnimation { PauseAnimation { duration: pl.index * 45 } NumberAnimation { duration: 420; easing.type: Easing.OutCubic } } } }
                    Rectangle { width: parent.width; height: 1; color: root.rule }
                    RowLight { warm: !pl.on ? 0 : door.lead ? 1 : 0.55 }              // (it rests on the first row until you move it)
                    // The key that takes you there, which is the place's number: before the words, as wherever a key is named.
                    Key { objectName: "place.key." + pl.modelData.key; anchors.verticalCenter: parent.verticalCenter; cap: String(Number(pl.modelData.no)); size: door.low ? 11 : 12; hot: false; lit: pl.on && door.lead }
                    Label { x: 36; anchors.verticalCenter: parent.verticalCenter; text: Lang.t(pl.modelData.tense); color: pl.on ? root.paper : root.grey }
                    Display { x: 106 + (pl.on ? 8 : 0); anchors.verticalCenter: parent.verticalCenter; size: door.low ? 22 : door.broad ? 29 : 25; text: Lang.t(pl.modelData.name); wrapMode: Text.NoWrap
                              Behavior on x { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } } }
                    Text { textFormat: Text.PlainText; x: door.broad ? 332 : 324; anchors.verticalCenter: parent.verticalCenter; visible: pl.width > 520; text: Lang.t(pl.modelData.line); font.family: root.sans; font.pixelSize: door.broad ? 15 : 14; color: pl.on ? root.paper : root.fog }
                    Label { anchors.right: parent.right; anchors.rightMargin: pl.on ? 0 : 5; anchors.verticalCenter: parent.verticalCenter; size: 14; text: "→"; color: pl.on ? root.signal : root.grey
                            Behavior on anchors.rightMargin { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } } }
                    HoverHandler { id: ph; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (hovered) { door.cur = pl.index; door.lead = true } else if (door.cur === pl.index) door.lead = false }
                    TapHandler { onTapped: { root.forceActiveFocus(); root.go(pl.modelData.key) } }
                }
            }
            Repeater {                                                // the plain lines: a name and the arrow, no number and no key
                model: door.unseen
                delegate: Item {
                    id: aside
                    required property string modelData
                    required property int index
                    readonly property int stop: root.places.length + index
                    readonly property bool on: door.cur === stop
                    objectName: "hero.go." + modelData
                    width: parent.width; height: door.plain
                    transform: Translate { x: door.shown ? 0 : -18; Behavior on x { SequentialAnimation { PauseAnimation { duration: aside.stop * 45 } NumberAnimation { duration: 420; easing.type: Easing.OutCubic } } } }
                    Rectangle { width: parent.width; height: 1; color: root.rule }
                    RowLight { warm: !aside.on ? 0 : door.lead ? 1 : 0.55 }
                    Display { x: 106 + (aside.on ? 8 : 0); anchors.verticalCenter: parent.verticalCenter; size: door.low ? 17 : 19; text: Lang.t(Logic.NAMES[aside.modelData]); wrapMode: Text.NoWrap
                              Behavior on x { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } } }
                    Label { anchors.right: parent.right; anchors.rightMargin: aside.on ? 0 : 5; anchors.verticalCenter: parent.verticalCenter; size: 14; text: "→"; color: aside.on ? root.signal : root.grey
                            Behavior on anchors.rightMargin { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } } }
                    HoverHandler { cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (hovered) { door.cur = aside.stop; door.lead = true } else if (door.cur === aside.stop) door.lead = false }
                    TapHandler { onTapped: { root.forceActiveFocus(); root.use(aside.modelData) } }
                }
            }
            Rectangle { width: parent.width; height: 1; color: root.rule }
        }
        Column {                                                             // how you go in: the words, close over the button they lead on to
            id: doorFoot
            spacing: 8
            Label { id: doorKeys; objectName: "hero.keys"; visible: root.height >= 480 && roamBtn.shown                    // over the middle of the button it leads on to (a window lower than that keeps the room for the rows)
                    x: Math.max(0, Math.round((roamBtn.width - implicitWidth) / 2)); size: 11; color: root.signal; text: Lang.t("Use the numbers or") }
            Row {
                id: doorButtons
                spacing: 12
                readonly property var others: [doorPrivacy, doorLanguage].filter((b) => b.shown)
                readonly property real spare: Math.max(0, doorList.width - (roamBtn.shown ? roamBtn.width : -12) - others.reduce((w, b) => w + 12 + b.fit, 0))      // (shared out, so the buttons end where the rows end)
                Btn { id: roamBtn; objectName: "hero.roam"; readonly property bool shown: !root.noCard || root.inWindow; visible: shown; big: !door.low; label: Lang.t("Walk around"); onClicked: root.go("roam")
                      // pressed, and the room is still being made ready: a light runs along the foot of the button you pressed
                      Item { id: roamWait; objectName: "hero.roam.wait"; visible: root.still && root.wanted === "roam"; x: 12; y: parent.height - 7; width: parent.width - 24; height: 3; clip: true
                          Rectangle { width: Math.round(parent.width * 0.45); height: 3
                                      gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: root.thin(root.ink, 0) } GradientStop { position: 0.5; color: root.ink } GradientStop { position: 1; color: root.thin(root.ink, 0) } }
                                      SequentialAnimation on x { running: roamWait.visible && root.visible; loops: Animation.Infinite
                                          NumberAnimation { from: -roamBtn.width * 0.45; to: roamBtn.width; duration: 1500; easing.type: Easing.InOutSine } } } } }
                Btn { id: doorPrivacy; objectName: "hero.privacy"; readonly property bool shown: true; width: fit + doorButtons.spare / doorButtons.others.length; height: roamBtn.height; outlined: true; arrow: false; lamp: true; lit: root.privacy
                      label: Lang.t("Privacy: " + root.privacyState); onClicked: root.togglePrivacy() }
                Btn { id: doorLanguage; objectName: "hero.language"; readonly property bool shown: root.width >= 1060 && !!root.lib && typeof root.lib.setSerbian === "function"; visible: shown; width: fit + doorButtons.spare / doorButtons.others.length; height: roamBtn.height; outlined: true; arrow: false
                      label: Lang.serbian ? "English" : "Srpski"; onClicked: root.lib.setSerbian(!root.lib.serbian) }
            }
        }
    }

    Guides {
        id: doorGuides
        objectName: "door.rail"
        z: 1; anchors.fill: parent; gold: root.signal
        numbers: navNumbers; numbersAt: nav.x * 7.3 + nav.y
        property real row: root.roomKind === "window" ? 2 : root.roomKind === "full" ? 1 : 0          // the chosen view's place in the list of them
        Behavior on row { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        buttonTop: roomKinds.y
        button: Qt.point(roomKinds.x, roomKinds.y + roomKinds.folded * (1 - roomKinds.lift) / 2 + roomKinds.lift * (roomKinds.folded + (row + 0.5) * (door.low ? 42 : 52)))
        aim: stillView.item ? stillView.item.aim : ""
        opacity: roomKinds.there; visible: heads.length > 0 && opacity > 0.01 && !root.panel && !root.filming
    }

    // How the room is shown: the picture, the room here, or the room in a window of its own. One frame on the right under
    // the index of the places, with a word over it for what it chooses; in it three rows of one size: a sign, a name in
    // the page's own letters, and under the name what draws it. The chosen row is lit as a row of the menu is.
    Rectangle {
        id: roomKinds
        objectName: "hero.room"
        readonly property string label: !root.still ? "Room view" : root.wanted ? "Room view, getting ready" : root.inWindow ? "3D view" : "Static view"
        property var asks: root.lib                                                // (whether this computer can have the 3D view)
        onAsksChanged: if (asks && typeof asks.lookForWindow === "function") asks.lookForWindow()
        readonly property int outerSize: 233                                       // MB on the disk: Godot and the room it draws, as sizeOf counts
        readonly property string outer: "Godot, " + outerSize + " MB"
        readonly property int getSize: 141                                         // MB to download: the same, compressed
        anchors.right: nav.right; y: nav.y + nav.height + 12
        // Only its head shows, faded, until the pointer is on it (or a finger has touched the head): then it opens. It also
        // stays open while the view you chose is made ready.
        readonly property real folded: kindHead.height                               // how tall it is at rest: what stands near it keeps clear of that
        property bool touched: false
        readonly property bool open: kindsHover.hovered || kindsLinger.running || touched || !!root.wanted || root.viewAsked
        readonly property real there: Math.max(door.opacity, walks)                  // at the doorway and while you walk about
        property real walks: root.topWalks ? root.fade : 0
        Behavior on walks { NumberAnimation { duration: 300 } }
        property real lift: open ? 1 : 0
        Behavior on lift { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        HoverHandler { id: kindsHover; enabled: roomKinds.enabled; onHoveredChanged: if (hovered) roomKinds.touched = false; else kindsLinger.restart() }
        Timer { id: kindsLinger; interval: 300 }
        Timer { interval: 6000; running: roomKinds.touched; onTriggered: roomKinds.touched = false }
        width: kindRows.width; height: folded + Math.round(kindRows.height * lift); clip: true
        color: root.thin(root.ink, 0.72 + 0.2 * lift); border.color: root.signal
        enabled: door.shown || root.viewAsked; opacity: there * (0.85 + 0.15 * lift); visible: opacity > 0.01 && !root.filming
        Item {
            id: kindHead
            width: parent.width; height: door.low ? 24 : 28
            Label { id: kindTitle; objectName: "hero.room.head"; x: 15; anchors.verticalCenter: parent.verticalCenter; size: 11; text: root.topWalks ? "V  ·  " + Lang.t("View") : Lang.t("View"); color: root.signal }
            Label { id: kindNow; objectName: "hero.room.now"; anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; size: 11; font.capitalization: Font.MixedCase; text: Lang.t(roomKinds.label); color: root.paper; opacity: 1 - roomKinds.lift; visible: opacity > 0.01 }
            TapHandler { onTapped: roomKinds.touched = !roomKinds.touched }
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: root.outline }
        }
        Column {
            id: kindRows
            y: kindHead.height; enabled: roomKinds.lift > 0.5
            width: [0, 1, 2].reduce((w, i) => { const row = kindList.made && i < kindList.count ? kindList.itemAt(i) : null; return row ? Math.max(w, row.needs) : w }, Math.ceil(15 + kindTitle.implicitWidth + 16 + kindNow.implicitWidth + 12))
            Repeater {
                id: kindList
                property int made: 0; onItemAdded: made++
                model: [["still", "Static view", "Picture", "pictures"]].concat(root.noCard ? [] : [["full", "Room view", "QML", "room"]]).concat(root.lib && root.lib.canWindow === false ? [] : [["window", "3D view", "", "window"]])
                Item {
                    id: kind
                    required property var modelData
                    required property int index
                    objectName: "hero.room." + modelData[0]
                    readonly property bool on: root.roomKind === modelData[0]
                    readonly property bool waits: on && (modelData[0] === "full" ? root.still : modelData[0] === "window" && outside.starting)
                    readonly property real needs: kindWords.x + Math.max(kindSays.implicitWidth, kindBy.implicitWidth) + 20
                    width: kindRows.width; height: door.low ? 42 : 52
                    Rectangle { anchors { fill: parent; margins: 1 } color: root.thin(root.paper, kindTap.pressed ? 0.26 : kindHover.hovered && !kind.on ? 0.10 : 0); Behavior on color { ColorAnimation { duration: 110 } } }
                    Rectangle { visible: kind.index > 0; width: parent.width; height: 1; color: root.outline }
                    Rectangle {                                          // the light on the chosen row: brass, in from the frame's edge and out before the row's end
                        objectName: "hero.room.light." + kind.modelData[0]
                        x: 1; y: 1; width: parent.width - 2; height: parent.height - 2
                        opacity: kind.on ? 1 : 0; visible: opacity > 0.01
                        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                        gradient: Gradient { orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: root.thin(root.signal, 0.42) } GradientStop { position: 0.07; color: root.thin(root.tan, 0.46) }
                            GradientStop { position: 0.6; color: root.thin(root.tan, 0.24) } GradientStop { position: 1; color: root.thin(root.tan, 0) } }
                    }
                    Canvas {
                        id: kindSign
                        objectName: "hero.room.sign." + kind.modelData[0]
                        x: 15; width: 22; height: 22; anchors.verticalCenter: parent.verticalCenter
                        property color tone: kind.on ? root.signal : kindHover.hovered ? root.paper : root.fog
                        onToneChanged: requestPaint(); onAvailableChanged: if (available) requestPaint()
                        onPaint: Paint.sign(getContext("2d"), width, height, kind.modelData[3], String(tone))
                    }
                    Column {
                        id: kindWords
                        x: 49; anchors.verticalCenter: parent.verticalCenter; spacing: door.low ? 0 : 2
                        Display { id: kindSays; size: door.low ? 16 : 18; wrapMode: Text.NoWrap; text: Lang.t(kind.modelData[1]); color: kind.on || kindHover.hovered ? root.paper : root.fog }
                        Label { id: kindBy; objectName: "hero.room.by." + kind.modelData[0]; size: 11; font.capitalization: Font.MixedCase; text: kind.modelData[2] ? Lang.t(kind.modelData[2]) : root.fetched3d || Lang.t(roomKinds.outer); color: kind.on ? root.paper : root.fog; opacity: 0.8 }
                    }
                    Rectangle { visible: kind.on; x: 1; y: 1; width: 4; height: parent.height - 2; color: root.signal
                                SequentialAnimation on opacity { running: kind.waits && root.visible; loops: Animation.Infinite; alwaysRunToEnd: true
                                    NumberAnimation { to: 0.2; duration: 600 } NumberAnimation { to: 1; duration: 600 } } }
                    HoverHandler { id: kindHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: kindTap; onTapped: { root.forceActiveFocus()
                        root.chooseView(kind.modelData[0]) } }
                }
            }
        }
    }

    // what you are looking at, and how to open it
    Rectangle {
        objectName: "aimPrompt"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom; anchors.bottomMargin: 64
        visible: !!root.aimed && root.mode === "roam" && !root.panel && !root.viewAsked && !root.filming && !root.guided && !root.tourSwitch && !root.handBusy && !root.goTo && !root.petGo && !woolBar.visible
        width: aimRow.implicitWidth + 28; height: 46
        color: root.ink; border.color: root.outline
        scale: visible ? 1 : 0.94; Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        SmallShade { }
        Lamplit { tab: false }
        Row {
            id: aimRow
            anchors.centerIn: parent; spacing: aimRow.cat ? 20 : 12
            component CatKey: Row {                              // a key and what it does, close together
                property string cap; property string word; property bool lit: false
                anchors.verticalCenter: parent ? parent.verticalCenter : undefined; spacing: 7; visible: aimRow.cat
                Key { anchors.verticalCenter: parent.verticalCenter; cap: parent.cap; size: 13; lit: parent.lit }
                Label { anchors.verticalCenter: parent.verticalCenter; text: Lang.t(parent.word); color: parent.lit ? root.paper : root.fog }
            }
            readonly property bool cat: !!root.aimed && root.aimed[0] === "cat"
            Display { anchors.verticalCenter: parent.verticalCenter; wrapMode: Text.NoWrap; size: 22; visible: aimRow.cat; text: Lang.t(root.catWant === "feed" ? "Bagira wants a treat" : root.catWant === "pet" ? "Bagira wants a scratch" : "Bagira") }
            Key { anchors.verticalCenter: parent.verticalCenter; visible: !aimRow.cat; cap: "E"; size: 14; lit: true }
            CatKey { cap: "E"; word: Lang.t("Pet"); lit: root.catWant !== "feed" && root.bookOffer <= 0 }
            CatKey { cap: "F"; word: Lang.t("Treat"); lit: root.catWant === "feed" && root.bookOffer <= 0 }
            CatKey { cap: "G"; word: Lang.t("Throw wool"); visible: aimRow.cat && !root.touring && !root.tourWanted && !root.catWant }      // (on the tour, or with a wish of her own, she would not play)
            CatKey { cap: "T"; word: Lang.t(root.touring || root.tourWanted ? "End the tour" : "Tour") }      // (her name stands before it: the doorway's "Tour with Bagira", as short as the doorway has it beside her picture)
            CatKey { objectName: "aim.mute"; cap: "M"; word: Lang.t(root.catMuted ? "Unmute" : "Mute"); visible: aimRow.cat && root.width >= 1000 }
            CatKey { cap: "B"; word: Lang.t(root.bookOffer > 0 && root.tip ? "See the book" : root.bookOffer > 0 ? "Tell her" : "Ask about a book"); lit: root.bookOffer > 0; visible: aimRow.cat && !root.touring }
            Display { anchors.verticalCenter: parent.verticalCenter; wrapMode: Text.NoWrap; size: 24; visible: !aimRow.cat; text: Lang.t(!root.aimed ? "" : root.aimed[0] === "privacy" ? "Privacy: " + root.privacyState : root.aimed[0] === "party" ? "Party: " + (root.party ? "on" : "off") : Logic.NAMES[root.aimed[0]] + root.howMany(root.aimed[0])) }
        }
    }

    // She has asked for your favourite book: the key that answers her (where the hint for what you look at stands).
    Rectangle {
        objectName: "book.offer"
        z: 98
        anchors.horizontalCenter: parent.horizontalCenter; y: parent.height - height - 64
        readonly property bool play: root.dartsOffer > 0        // ... or whether you would play darts
        visible: (root.bookOffer > 0 || play) && root.mode === "roam" && !root.panel && !root.aimed && !root.filming
        width: offerRow.implicitWidth + 28; height: 46
        color: root.ink; border.color: root.outline
        SmallShade { }
        Lamplit { tab: false }
        Row {
            id: offerRow
            anchors.centerIn: parent; spacing: 12
            Display { anchors.verticalCenter: parent.verticalCenter; wrapMode: Text.NoWrap; size: 22; text: Lang.t(offerRow.parent.play ? (root.offerOf === "hoop" ? "A game at the hoop" : "A game of darts") : root.tip ? "Bagira recommends" : "Your favourite book") }
            Key { anchors.verticalCenter: parent.verticalCenter; cap: offerRow.parent.play ? "Y" : "B"; size: 14; lit: true }
            Label { anchors.verticalCenter: parent.verticalCenter; text: Lang.t(offerRow.parent.play ? "Play against Bagira" : root.tip ? "See the book" : "Tell her, or just start typing") }
        }
    }

    // On the tour, the place she is telling you about: its card, at the left. It is there for as long as it takes to read
    // twice, away from the middle of the view and from her words. All of them have one width and one edge; those of a
    // place have a strip of pictures at the head and are all as tall as each other, those of the book have the book.
    Rectangle {
        id: tourCard
        objectName: "tour.card"
        z: 97
        property var says: null                                             // (kept while it fades)
        property bool up: false
        readonly property bool shown: up && root.tourTells !== "" && root.mode === "roam" && root.panel === ""
        readonly property bool low: root.height < 620                       // a low window: the head of the card and no more
        readonly property real rests: low ? 58 : Math.round(root.height * 0.15)
        x: root.width < 900 ? 16 : 28
        y: noticeCard.up && noticeCard.x < x + width + 12 ? Math.max(rests, noticeCard.y + noticeCard.height + 10) : rests          // (a notice as wide as that comes first: the card makes room. On the tour itself the line at the foot says it)
        Behavior on y { enabled: tourCard.visible; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        readonly property bool bound: !!says && says[4] === true            // with the book this room was built around on it, in the light
        readonly property string key: !says || bound ? "" : says[5]         // the place whose pictures are at its head
        readonly property bool strip: !bound && root.height >= 660           // (in a lower window it would reach down to her words)
        width: Math.min(low ? 300 : 404, root.width * 0.44); height: Math.max(tourCardLines.height + (strip ? tourStrip.y + tourStrip.height + 32 : low ? 26 : 38), bound || low ? (low ? 67 + 28 : tourBook.height + 48) : 0)
        property var art: []                                                // the drawings on the easel's
        property string cover: ""
        property int coverAsk: 0
        function dropCover() { if (cover && root.live && typeof root.shelf.releaseSandboxImageUrl === "function") root.shelf.releaseSandboxImageUrl(cover); cover = "" }
        function askCover() {                                               // its real cover if this machine holds it already, else cloth: asking tells nobody
            const ask = ++coverAsk
            dropCover()
            if (!bound || !root.live || !root.westphalia || typeof root.shelf.coverHere !== "function") return
            root.shelf.coverHere(root.westphalia, function (url) {
                url = String(url || "")
                if (ask !== tourCard.coverAsk) { if (url && typeof root.shelf.releaseSandboxImageUrl === "function") root.shelf.releaseSandboxImageUrl(url); return }
                tourCard.cover = url
            })
        }
        onVisibleChanged: if (!visible) { coverAsk++; dropCover() }
        visible: opacity > 0.01; opacity: shown ? root.fade : 0
        Behavior on opacity { NumberAnimation { duration: tourCard.shown ? 380 : 260; easing.type: Easing.OutCubic } }
        transform: Translate { x: tourCard.shown ? 0 : -12; Behavior on x { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } } }
        color: root.card; border.color: root.rule
        Connections { target: root; function onTourTellsChanged() { tourCard.up = false; tourCardOff.stop(); if (root.tourTells !== "") tourCardSoon.restart(); else tourCardSoon.stop() } }
        Timer { id: tourCardSoon; interval: 450; onTriggered: { const says = root.tourCardOf(root.tourTells); says[5] = root.tourTells; tourCard.art = root.tourTells === "easel" ? root.tourArtOf() : []; tourCard.says = says; tourCard.askCover(); tourCard.up = true; tourCardOff.interval = tourCard.bound ? 6800 : 7600; tourCardOff.restart() } }      // (once your eyes have come to rest on the place)
        Timer { id: tourCardOff; interval: 5200; onTriggered: tourCard.up = false }
        SmallShade { }
        Lamplit { }
        Item {                                                              // lit as the chosen book on a shelf is; the light comes up once the card stands
            id: tourBook
            objectName: "tour.card.book"
            visible: tourCard.bound
            x: tourCard.low ? 16 : 26; anchors.verticalCenter: parent.verticalCenter; width: tourCard.low ? 48 : 100; height: Math.round(width * 1.4)
            Glow { anchors.fill: parent; reach: tourCard.low ? 12 : 22; opacity: tourCard.shown ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 1100; easing.type: Easing.InOutQuad } } }
            Bound { x: 4; y: 4; width: parent.width - 8; height: parent.height - 8; lit: true; work: ({ title: "Farewell to Westphalia", author: "Jarrad Hope, Peter Ludlow" }); cloth: root.plum; picture: tourCard.cover }
            Chosen { anchors.fill: parent; on: true }
        }
        // The strip at the head of a place's card: what the three computers show just now, three drawings from the easel,
        // the way a book comes, or that part of the room.
        component TourTile: Rectangle {                                     // one of three side by side
            property int nth: 0
            x: nth * (width + 8); width: Math.floor((tourStrip.width - 16) / 3); height: tourStrip.height
            color: root.night
            Rectangle { z: 1; anchors.fill: parent; color: "transparent"; border.color: root.outline }
        }
        Item {
            id: tourStrip
            objectName: "tour.card.strip"
            visible: tourCard.strip
            x: 20; y: 20; width: parent.width - 40; height: Math.round((width - 16) / 3 * 0.72)
            Repeater {
                model: tourCard.strip && tourCard.key === "desk" ? [1, 2, 0] : []       // (where each stands on the sheet of the three screens)
                TourTile {
                    required property int modelData
                    required property int index
                    objectName: "tour.card.screen"
                    nth: index
                    ShaderEffectSource { anchors.fill: parent; sourceItem: tubes; sourceRect: Qt.rect(parent.modelData * 1024, 0, 1024, 768); textureSize: Qt.size(width * 2, height * 2); mipmap: true; smooth: true; live: tourCard.shown }
                }
            }
            Repeater {
                model: tourCard.strip && tourCard.key === "easel" ? tourCard.art : []
                TourTile {
                    required property string modelData
                    required property int index
                    objectName: "tour.card.drawing"
                    nth: index
                    Drawing { anchors.fill: parent; art: parent.modelData }
                }
            }
            Image {
                objectName: "tour.card.view"
                readonly property var part: ({ delivery: ["hatch", 795, 505, 1040], chair: ["chair", 640, 545, 1260] })[tourCard.key] || null       // which picture, and from where in it: left, top, how wide
                visible: !!part; anchors.fill: parent; asynchronous: true; mipmap: true; smooth: true; cache: false
                source: part && tourCard.strip ? "tex/view-" + part[0] + ".jpg" : ""
                sourceClipRect: part ? Qt.rect(part[1], part[2], part[3], Math.round(part[3] * height / width)) : Qt.rect(0, 0, 0, 0)
                Rectangle { anchors.fill: parent; color: "transparent"; border.color: root.outline }
            }
            Rectangle {                                                     // the way a book comes: through the relays, or straight
                objectName: "tour.card.way"
                visible: tourCard.key === "privacy"
                anchors.fill: parent; color: root.night; border.color: root.outline
                readonly property bool relayed: root.privacy && !root.mixnetOff
                id: tourWay
                readonly property real high: Math.round(height * 0.30)
                readonly property real deep: Math.round(height * 0.62)
                readonly property real from: 44
                readonly property real to: width - 44
                Repeater {                                                  // over the relays: up, along, down
                    model: [[0, 1], [1, 2], [2, 3], [3, 4]]
                    Rectangle {
                        required property var modelData
                        function px(i) { return tourWay.from + (tourWay.to - tourWay.from) * i / 4 }
                        function py(i) { return i === 0 || i === 4 ? tourWay.deep : tourWay.high }
                        readonly property real dx: px(modelData[1]) - px(modelData[0])
                        readonly property real dy: py(modelData[1]) - py(modelData[0])
                        x: px(modelData[0]); y: py(modelData[0]) - 1; width: Math.hypot(dx, dy); height: 2; antialiasing: true
                        transformOrigin: Item.Left; rotation: Math.atan2(dy, dx) * 180 / Math.PI
                        color: tourWay.relayed ? root.signal : root.outline
                    }
                }
                Rectangle { x: tourWay.from; y: tourWay.deep - 1; width: tourWay.to - tourWay.from; height: 2; color: tourWay.relayed ? root.outline : root.signal }
                Repeater {
                    model: 3
                    Rectangle { required property int index; x: tourWay.from + (tourWay.to - tourWay.from) * (index + 1) / 4 - 6; y: tourWay.high - 6; width: 12; height: 12; color: tourWay.relayed ? root.signal : root.night; border.color: tourWay.relayed ? root.signal : root.grey }
                }
                Repeater {
                    model: ["You", "Reader"]
                    Rectangle {
                        required property string modelData
                        required property int index
                        x: (index ? tourWay.to : tourWay.from) - 7; y: tourWay.deep - 7; width: 14; height: 14; radius: 7; color: root.paper
                        Label { anchors.horizontalCenter: parent.horizontalCenter; y: 19; size: 10; color: root.fog; text: Lang.t(parent.modelData) }
                    }
                }
                Label { anchors.horizontalCenter: parent.horizontalCenter; y: tourWay.deep + 12; size: 10; color: root.grey; text: Lang.t(tourWay.relayed ? "Logos mixnet" : "Directly") }
            }
        }
        Column {
            id: tourCardLines
            x: tourCard.bound ? tourBook.x + tourBook.width + (tourCard.low ? 18 : 26) : tourCard.low ? 14 : 20
            y: tourCard.strip ? tourStrip.y + tourStrip.height + 14 : Math.round((parent.height - height) / 2)
            width: parent.width - x - (tourCard.low ? 14 : 20); spacing: tourCard.low ? 4 : 7
            Label { objectName: "tour.card.kicker"; width: parent.width; elide: Text.ElideRight; size: 11; text: !tourCard.says ? "" : tourCard.low ? Lang.t(tourCard.says[0]).split("  ·  ").pop() : Lang.t(tourCard.says[0]); color: root.signal }
            Display { objectName: "tour.card.title"; width: parent.width; size: tourCard.low ? 21 : 30; text: tourCard.says ? tourCard.says[4] ? tourCard.says[1] : Lang.t(tourCard.says[1]) : "" }
            Item {                                                          // (three lines' room on every place's card: they are all as tall as each other)
                visible: !tourCard.low || !tourCard.bound
                width: parent.width; height: Math.max(tourLine.implicitHeight, tourCard.strip ? tourLine.font.pixelSize * tourLine.lineHeight * 1.22 * 3 : 0)
                Small { id: tourLine; objectName: "tour.card.line"; width: parent.width; font.pixelSize: tourCard.low ? 12 : 14; color: root.fog; text: tourCard.says ? Lang.t(tourCard.says[2]) : ""
                        maximumLineCount: tourCard.low ? 4 : 6; elide: Text.ElideRight }
            }
            Row {
                visible: !tourCard.low && !!tourCard.says && tourCard.says[3] !== ""; spacing: 8; topPadding: 4
                Key { cap: tourCard.says ? tourCard.says[3] : ""; hot: false }
                Label { height: 24; verticalAlignment: Text.AlignVCenter; size: 11; color: root.grey; text: Lang.t(tourCard.key === "privacy" ? "at the switch, by the door" : "back here after the tour") }
            }
        }
    }
    // While you play with her: whose throw it is. (Held, the key takes your arm further back: the line along its foot.)
    Rectangle {
        id: woolBar
        objectName: "wool.options"
        z: 98
        anchors.horizontalCenter: parent.horizontalCenter; y: parent.height - height - 64
        visible: root.play > 0 && root.mode === "roam" && !root.panel && !root.filming && (root.play === 3 || !root.aimed || root.aimed[0] === "cat")
        width: woolRow.implicitWidth + 28; height: 46
        color: root.ink; border.color: root.outline
        SmallShade { }
        Lamplit { tab: false }
        Row {
            id: woolRow
            readonly property bool yours: root.woolYours || root.play === 3
            anchors.centerIn: parent; spacing: 12
            Display { anchors.verticalCenter: parent.verticalCenter; wrapMode: Text.NoWrap; size: 22; text: Lang.t(woolRow.yours ? "Your throw" : "Bagira's turn") }
            Key { anchors.verticalCenter: parent.verticalCenter; cap: "G"; size: 14; lit: woolRow.yours && root.woolPower <= 0 }      // (one key is lit at a time: held, it is the next one)
            Label { anchors.verticalCenter: parent.verticalCenter; text: Lang.t("Throw"); color: woolRow.yours ? root.paper : root.fog }
            Key { anchors.verticalCenter: parent.verticalCenter; cap: "Hold G"; size: 14; lit: woolRow.yours && root.woolPower > 0 }
            Label { anchors.verticalCenter: parent.verticalCenter; text: Lang.t("Throw further"); color: woolRow.yours ? root.paper : root.fog }
            Label { anchors.verticalCenter: parent.verticalCenter; visible: root.backs > 0; text: Lang.t("Back: " + root.backs); color: root.signal }
        }
        Rectangle { x: 1; anchors.bottom: parent.bottom; anchors.bottomMargin: 1; height: 3; width: (parent.width - 2) * root.woolPower; visible: root.play === 3; color: root.signal }
    }
    // While she shows you round: what you can do about it.
    Rectangle {
        objectName: "tour.options"
        z: 98
        anchors.horizontalCenter: parent.horizontalCenter; y: parent.height - height - 64                  // (where the hint for what you look at stands: one place for both)
        visible: (root.touring || root.tourWanted > 0) && root.mode === "roam" && !root.panel && (root.guided || !root.aimed || root.tourSwitch !== "") && !root.filming
        width: tourRow.implicitWidth + 28; height: 46
        color: root.ink; border.color: root.outline
        SmallShade { }
        Lamplit { tab: false }
        Row {
            id: tourRow
            anchors.centerIn: parent; spacing: 12
            Display { id: tourName; anchors.verticalCenter: parent.verticalCenter; wrapMode: Text.NoWrap; size: 22; text: Lang.t("Tour with Bagira") }
            Key { id: tourAskKey; anchors.verticalCenter: parent.verticalCenter; size: 12; visible: root.tourSwitch !== "" && !root.tourHand; cap: "E"; lit: true }      // (she waits for it: the one key to press)
            Label { id: tourAsk; anchors.verticalCenter: parent.verticalCenter; visible: root.tourSwitch !== "" && !root.tourHand; text: Lang.t(root.tourSwitch === "party" ? "Turn the party off" : "Turn privacy on") }
            Key { id: tourNextKey; anchors.verticalCenter: parent.verticalCenter; size: 12; visible: root.guided && root.tourStage === "talk"; cap: "Space" }
            Label { id: tourNext; anchors.verticalCenter: parent.verticalCenter; visible: root.guided && root.tourStage === "talk"; text: Lang.t("Next") }
            // (no room for all of it: the line at the foot names the walking keys too)
            readonly property real whole: 28 + tourName.width + 24 + tourEndKey.width + tourEnd.width + 24 + tourWalkKey.width + tourWalk.width
                + (root.tourSwitch !== "" && !root.tourHand ? 24 + tourAskKey.width + tourAsk.width : 0) + (root.guided && root.tourStage === "talk" ? 24 + tourNextKey.width + tourNext.width : 0)
            readonly property bool tight: root.width < whole + 4
            Key { id: tourWalkKey; anchors.verticalCenter: parent.verticalCenter; size: 12; visible: root.guided && !tourRow.tight; cap: "W A S D" }
            Label { id: tourWalk; anchors.verticalCenter: parent.verticalCenter; visible: root.guided && !tourRow.tight; text: Lang.t("Walk on your own") }
            Key { id: tourEndKey; anchors.verticalCenter: parent.verticalCenter; size: 12; cap: "T" }
            Label { id: tourEnd; anchors.verticalCenter: parent.verticalCenter; text: Lang.t("End the tour") }                     // (the name T has wherever it ends her tour)
        }
    }
    // status line: where you are, like a prompt; on the right, the keys
    // (it makes way for the line at the foot, and for a card that reaches down over it)
    Row {
        id: statusLine
        z: 1
        objectName: "statusLine"
        x: 28
        anchors.bottom: parent.bottom; anchors.bottomMargin: 22
        spacing: 14
        opacity: root.fade * (1 - Math.max(footLine.opacity, root.overStatus)); visible: !root.filming && opacity > 0.01
        Label { text: "λ"; color: root.signal; font.capitalization: Font.MixedCase }
        Label { id: whereLabel; objectName: "whereAmI"; font.capitalization: Font.MixedCase; color: root.fog
                readonly property string where: root.mode === "roam" ? (root.aimed ? (root.whereNames[root.aimed[0]] || root.aimed[0]) : (root.seat ? "seated" : root.panel ? "standing" : "walking")) : (root.placeNames[root.at] || "doorway")
                // (in a window so narrow that it would meet the keys on the right, the place alone)
                readonly property bool fits: 28 + x + whereInFull.advanceWidth + (door.shown ? 0 : 14 + privacyLabel.implicitWidth) + (root.party ? 14 + partyLabel.implicitWidth : 0) + (root.needsRetry ? 14 + netLabel.implicitWidth : 0) + 18 <= keysHint.x
                text: fits || !keysHint.visible ? whereInFull.text : Lang.t(where)
                TextMetrics { id: whereInFull; font: whereLabel.font; text: Lang.t("parallel-shelf / " + whereLabel.where) } }
        Label { font.capitalization: Font.MixedCase; color: root.grey
                visible: !root.narrow && 28 + whereLabel.x + whereLabel.width + 14 + implicitWidth + (door.shown ? 0 : 14 + privacyLabel.width) + (root.party ? 14 + partyLabel.implicitWidth : 0) + (root.needsRetry ? 14 + netLabel.implicitWidth : 0) + 24 <= keysHint.x
                text: "x " + root.px.toFixed(1) + "  z " + root.pz.toFixed(1) + "  " + (((Math.round(-root.yaw * 180 / Math.PI) % 360) + 360) % 360) + "°" }
        Label { id: privacyLabel; objectName: "privacyState"; visible: !door.shown; font.capitalization: Font.MixedCase; color: root.privacy ? root.signal : root.grey; text: Lang.t("privacy " + root.privacyState) }      // (the doorway has the switch itself, which says it: not twice on one page)
        Label { id: partyLabel; objectName: "partyState"; font.capitalization: Font.MixedCase; color: root.signal; text: Lang.t("party on")
                visible: root.party && (!keysHint.visible || 28 + (door.shown ? whereLabel.x + whereLabel.width : privacyLabel.x + privacyLabel.width) + 14 + implicitWidth + 14 <= keysHint.x) }      // (where it would run into the keys it is left off: the lights say it)
        Label { objectName: "muteState"; visible: root.catMuted && !door.shown && !root.narrow; font.capitalization: Font.MixedCase; color: root.grey; text: Lang.t("Sound off") }
        // Logos Storage or Logos Messaging is down, or the Shelf has lost its peers: said here, on every page, since only the desk's card said it. A click reconnects.
        Label { id: netLabel; objectName: "netState"; visible: root.needsRetry; font.capitalization: Font.MixedCase; color: "#ED7B58"; text: Lang.t("not connected")
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: { root.forceActiveFocus(); root.retry() } } }
    }
    Row {                               // each key in paper, what it does after it in grey: eight pairs, not sixteen equal words
        id: keysHint
        objectName: "keysHint"
        z: 1
        spacing: 18
        anchors.right: parent.right; anchors.rightMargin: 28
        anchors.bottom: parent.bottom; anchors.bottomMargin: 22
        opacity: root.fade * (1 - Math.max(footLine.opacity, root.overStatus)); visible: !root.filming && opacity > 0.01 && !(root.width < 820 && door.shown)      // (in a narrow window Bagira stands there)
        readonly property string says: root.viewAsked ? "1–" + kindList.count + "  choose     Esc  close" : root.panel && root.mode === "roam" ? (root.shelfUp && root.shelfUp.list.length ? "Arrows  choose     Return  read     " : "") + (root.escBack ? "Esc  back" : "Esc  close")
            : looker.away && root.narrow ? "Bring the pointer back to look around"
            : looker.away ? "The pointer has left the room  ·  bring it back to look around"
            : root.mode === "roam" && root.dunk === 1 ? (root.narrow ? "1  turn     2  bookcases     3  chair     Esc  menu" : "1  with a turn     2  from the bookcases     3  off the chair     W A S D  or walk to a mark     Esc  menu")
            : root.mode === "roam" && root.seat ? (root.narrow ? "W A S D  stand up     E  use     Esc  menu" : "Seated     Mouse  look     W A S D  stand up     E  use     1–5  places     Esc  menu")
            : root.mode === "roam" ? (root.narrow ? "W A S D  walk     E  use     " + (root.width < 720 ? "" : "G  wool     ") + "Esc  menu" : "Mouse  look     W A S D  walk     Shift  slow     Space  jump     E  use     F  treat     G  wool     " + (root.width >= 1360 ? muteSays : "") + (root.width >= 1520 ? "− +  look speed     " : "") + "1–5  places     Esc  menu")
            : muteSays + (root.still ? "Click  open     1–5  places" : "Drag  look around     1–5  places")
        readonly property string muteSays: root.catMuted ? "M  unmute     " : "M  mute     "
            Repeater {
            model: keysHint.says.split(/ {5}/)
            Row {
                required property string modelData
                readonly property var pair: modelData.split("  ")
                readonly property bool mutes: pair[0] === "M"                                 // (this one can be clicked too)
                objectName: mutes ? "keysHint.mute" : ""
                spacing: 7
                HoverHandler { enabled: parent.mutes; cursorShape: Qt.PointingHandCursor }
                TapHandler { enabled: parent.mutes; onTapped: { root.forceActiveFocus(); root.toggleMute() } }
                Label { text: Lang.t(parent.pair.length === 2 ? parent.pair[0] : parent.modelData); color: root.paper }
                Label { visible: parent.pair.length === 2; text: Lang.t(visible ? parent.pair[1] : ""); color: root.fog; opacity: 0.72 }
            }
        }
    }

    // the cards: the app's parts, opened at each place
    Row {
        id: smallCards
        x: 28
        anchors.verticalCenter: parent.verticalCenter
        spacing: 12
        readonly property real lit: { let most = 0; for (let i = 0; i < children.length; i++) most = Math.max(most, children[i].opacity); return most }      // how far the one that is open has come up
        readonly property bool open: { for (let i = 0; i < children.length; i++) if (children[i].shown) return true; return false }
        Panel {
            at: "painting"; kicker: "On the wall"; title: Lang.t("Farewell to Westphalia"); sub: "Jarrad Hope and Peter Ludlow. The book this room was built around."
            Row {
                spacing: 24; topPadding: 14
                Item {                                                   // the book of this wall, lit as the chosen one on a shelf is; it opens too
                    width: 124; height: 172
                    readonly property bool opens: root.live && !!root.westphalia
                    Glow { anchors.fill: parent; reach: 20 }             // (as far as the card's edge)
                    Bound { x: 6; y: 6; width: 112; height: 160; lit: true; work: ({ title: "Farewell to Westphalia", author: "Jarrad Hope, Peter Ludlow" }); cloth: root.plum }
                    Chosen { anchors.fill: parent; on: true }
                    HoverHandler { enabled: parent.opens; cursorShape: Qt.PointingHandCursor }
                    TapHandler { enabled: parent.opens; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.read(root.westphalia) }
                }
                Column {
                    anchors.bottom: parent.bottom; spacing: 8; width: 210
                    Btn { visible: !root.live; label: Lang.t("Read it") }
                    Btn { visible: !root.live; label: Lang.t("About"); outlined: true }
                    Btn { objectName: "painting.read"; visible: root.live && !!root.westphalia; label: Lang.t("Read it"); onClicked: root.read(root.westphalia) }
                    Small { visible: root.live && !root.westphalia; width: parent.width; color: root.fog; text: Lang.t("Nobody shares it yet. If you are free to share it, add it here.") }
                    Btn { visible: root.live && !root.westphalia; label: Lang.t("Add a book"); outlined: true; onClicked: { root.panel = ""; root.shelf.openAdd() } }
                }
            }
        }
        Panel {
            id: hatchPanel
            at: "delivery"; kicker: "What you sent for"; title: Lang.t("The Hatch"); sub: "Every book you send for from other readers comes down here, whichever way it comes. Look inside, then keep it or let it go."; width: 400
            why: "Fetching takes a moment, and through the mixnet it can take minutes. So a book is never opened under your hands: it is delivered here when it is whole, the lamp lights, you are told, and you carry on meanwhile. Through the mixnet or directly is your choice each time; the room asks before it fetches."
            full: deliveryModel.count > 1                                    // more than one book in it: the list comes first, and the reasons fold away as in a low window
            Scroll {
            id: hatchView
            readonly property real fits: hatchPanel.room - hatchMeta.height - 12       // the height the window leaves for the list
            visible: deliveryModel.count + root.fetching.length > 0 && !(hatchPanel.folds && hatchPanel.whyOpen && fits < 100)     // (no room for a line beside the reasons laid open: they take its place until they are folded again)
            width: parent.width + gutter; height: Math.min(contentHeight, Math.max(100, hatchPanel.room - hatchMeta.height - 12)); contentHeight: hatchCol.implicitHeight + 6
            Column {
            id: hatchCol
            y: 6; width: hatchView.inner; spacing: 12
            Repeater {
                model: deliveryModel
                delegate: Item {
                    required property int index
                    required property string title
                    required property real got
                    required property int readers
                    required property bool collected
                    required property string how
                    required property string cid
                    objectName: "delivery." + index
                    readonly property bool mixing: root.live && got < 1 && !collected && how === "through the mixnet"
                    readonly property string route: mixing ? root.routeNote(cid).replace(/^Coming through the mixnet: \d+%\.\s*/, "") : ""      // (how far it is stands on the line above)
                    readonly property bool here: got >= 1 && !collected
                    width: parent ? parent.width : 360; height: 100 + (route ? routeText.height + 6 : 0)
                    Rectangle { y: -6; width: parent.width; height: 1; color: root.rule }
                    Rectangle { y: -5; width: parent.width; height: parent.height + 10; visible: parent.here              // the hatch's lamp is on for it
                                gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: root.thin(root.lamp, 0.62) } GradientStop { position: 1; color: root.thin(root.lamp, 0.10) } } }
                    Glow { objectName: "delivery.glow." + parent.index; x: 17; y: 6; width: 64; height: 88; reach: 14; visible: opacity > 0.01; opacity: parent.here ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 1100; easing.type: Easing.InOutQuad } } }     // (it has come: lit as the chosen book on a shelf is)
                    Bound { x: 20; y: 9; width: 58; height: 82; letter: 10; lit: parent.here; work: ({ title: parent.title }); cloth: othersScreen.clothOf({ title: parent.title }); opacity: parent.collected ? 0.55 : 1 }
                    Display { x: 100; y: 11; width: parent.width - 100 - (parent.here ? takeIt.width + 17 : parent.mixing ? stopIt.width + 17 : 8); height: 44; size: 20; maximumLineCount: 2; elide: Text.ElideRight; lineHeight: 1.0; text: parent.title }
                    Text { textFormat: Text.PlainText; x: 100; y: 66; font.family: root.mono; font.pixelSize: 11; color: parent.here ? root.signal : root.fog
                           text: Lang.t(parent.collected ? (!root.isKept({ cid: parent.cid }) ? "taken" : root.isQuiet({ cid: parent.cid, kept: true }) ? "taken  ·  on this machine" : "taken  ·  on Your Shelf") : parent.got >= 1 ? "arrived  ·  in the hatch"
                               : Math.round(parent.got * 100) + "%  ·  " + (root.live ? (parent.how || "on its way") : "from " + parent.readers + (parent.readers === 1 ? " reader" : " readers"))) }
                    Rectangle { x: 100; y: 85; width: parent.width - 108; height: 4; color: root.rule; visible: parent.got < 1
                                Rectangle { width: parent.width * parent.parent.got; height: 4; color: root.signal } }
                    Btn { id: takeIt; anchors.right: parent.right; anchors.rightMargin: 8; y: 13; visible: parent.here
                          objectName: "take." + parent.index; arrow: label !== "Take it" && label !== "Look inside"                                   // (the arrow: it opens, and you go to the armchair with it. A book you only take stays here)
                          label: Lang.t((() => { const d = deliveryModel.get(parent.index), w = root.live && d && d.opens ? root.ordered[parent.cid] : null; return root.undecided(parent.cid) ? "Look inside" : !w ? "Take it" : w.kind === "audiobook" ? "Listen" : "Read it" })())   // (one you sent for to read opens, and you sit down with it)
                          onClicked: root.take(parent.index) }
                    Btn { id: stopIt; anchors.right: parent.right; anchors.rightMargin: 8; y: 13; visible: parent.mixing
                          objectName: "stop." + parent.index; label: Lang.t("Stop"); outlined: true; arrow: false
                          onClicked: root.stopOrder(parent.index) }
                    Small { id: routeText; x: 10; y: 102; width: parent.width - 18; visible: parent.route !== ""; color: root.fog; text: Lang.t(parent.route) }
                }
            }
            Repeater {
                model: root.fetching
                delegate: Item {
                    required property var modelData
                    required property int index
                    objectName: "fetching." + index
                    width: parent ? parent.width : 360; height: 44
                    Rectangle { y: -6; width: parent.width; height: 1; color: root.rule }
                    Text { textFormat: Text.PlainText; y: 2; text: parent.modelData.title; font.family: root.sans; font.pixelSize: 14; color: root.paper; elide: Text.ElideRight; width: parent.width }
                    Text { textFormat: Text.PlainText; y: 22; font.family: root.mono; font.pixelSize: 11; color: root.grey; text: Math.round(parent.modelData.got * 100) + "%  ·  " + parent.modelData.how }
                    Rectangle { y: 40; width: parent.width; height: 2; color: root.rule
                                Rectangle { width: parent.width * Math.max(0, Math.min(1, parent.parent.modelData.got)); height: 2; color: root.signal } }
                }
            }
            }
            }
            Meta { id: hatchMeta; width: parent.width; wrapMode: Text.Wrap
                   text: Lang.t(!root.live ? root.waiting + (root.waiting === 1 ? " book waiting" : " books waiting") + "  ·  fetched over Logos Storage"
                       : root.waiting ? root.waiting + (root.waiting === 1 ? " book waiting" : " books waiting") + "  ·  fetched over Logos Storage"
                       : root.fetching.length || deliveryModel.count ? "Fetched over Logos Storage"
                       : "Nothing on its way. Send for a book from the shelves and it comes down here.") }
        }
        // What has come down the hatch, before it is yours: how it looks, how it begins, and the choice.
        Panel {
            id: previewPanel
            at: "preview"; kicker: "It has arrived"; title: Lang.t("Look inside"); width: 460
            readonly property var p: root.previewed
            readonly property var work: p ? p.work : null
            readonly property bool low: root.height < 620
            readonly property bool quiet: !!p && !!root.lib && typeof root.lib.isPrivate === "function" && root.lib.isPrivate(p.cid)
            Row {
                id: previewHead
                spacing: 20; topPadding: previewPanel.low ? 0 : 6
                Bound { width: previewPanel.low ? 52 : 88; height: Math.round(width * 1.42); lit: true; work: previewPanel.work; cloth: othersScreen.clothOf({ title: previewPanel.work ? previewPanel.work.title : "" }); picture: root.previewCover; pictureName: "preview.cover" }
                Column {
                    width: previewPanel.width - 40 - 20 - (previewPanel.low ? 52 : 88); spacing: previewPanel.low ? 3 : 6
                    Display { objectName: "preview.title"; width: parent.width; size: previewPanel.low ? 19 : 24; maximumLineCount: previewPanel.low ? 2 : 3; elide: Text.ElideRight; text: previewPanel.work ? previewPanel.work.title || Lang.t("Untitled") : "" }
                    Small { width: parent.width; maximumLineCount: 1; wrapMode: Text.NoWrap; elide: Text.ElideRight; color: root.fog; visible: text !== ""; text: previewPanel.work ? previewPanel.work.author || "" : "" }
                    Meta { objectName: "preview.meta"; width: parent.width; elide: Text.ElideRight; font.pixelSize: 11
                           text: previewPanel.work ? [String(previewPanel.work.filename || "").split(".").pop().toUpperCase(), root.sizeOf(Number(previewPanel.work.size) || 0)].filter((t) => !!t).join("  ·  ") : "" }
                }
            }
            Label { id: previewLabel; visible: !previewPanel.low; text: Lang.t("How it begins"); color: root.grey; size: 11; topPadding: 4 }
            Scroll {
                id: previewView
                objectName: "preview.view"
                width: parent.width + gutter; contentHeight: previewLines.implicitHeight
                readonly property real rest: previewHead.height + (previewPanel.low ? 0 : previewLabel.height + 12) + previewNote.height + previewActs.height + 12 * 3      // what the card holds beside it
                height: Math.min(contentHeight, Math.max(46, Math.min(240, previewPanel.room - rest)))
                Text { id: previewLines; objectName: "preview.text"; textFormat: Text.PlainText; width: previewView.inner; wrapMode: Text.Wrap; lineHeight: 1.4; lineHeightMode: Text.ProportionalHeight
                       font.family: root.previewText ? root.serif : root.sans; font.pixelSize: root.previewText ? 16 : 13; color: root.previewText ? root.paper : root.grey
                       text: root.previewText || Lang.t(root.previewReading ? "Opening…" : "This file has no lines to show here.") }
            }
            Small { id: previewNote; objectName: "preview.note"; width: parent.width; color: root.fog
                    text: Lang.t(!previewPanel.p ? "" : previewPanel.p.kept ? (previewPanel.quiet ? "It is kept on this machine, and not offered to other readers." : "It stands on Your Shelf, and other readers can get it from you.")
                        : previewPanel.quiet ? "It came through the mixnet. Keep it and it stays on this machine: it is not offered to other readers."
                        : "So far it is offered to nobody. On Your Shelf, other readers can get it from you too.") }
            Row {
                id: previewActs
                spacing: 8
                Btn { objectName: "preview.keep"; visible: !!previewPanel.p && !previewPanel.p.kept; arrow: false; label: Lang.t(previewPanel.quiet ? "Keep it" : "Put it on Your Shelf"); onClicked: root.previewKeep() }
                Btn { objectName: "preview.discard"; visible: !!previewPanel.p && !previewPanel.p.kept; outlined: true; arrow: false; label: Lang.t("Discard it"); onClicked: root.previewDiscard() }
                Btn { objectName: "preview.read"; visible: !!previewPanel.p && previewPanel.p.kept; label: Lang.t(previewPanel.work && previewPanel.work.kind === "audiobook" ? "Listen" : "Read it"); onClicked: root.openSeated(previewPanel.work) }
                Btn { objectName: "preview.back"; visible: !!previewPanel.p && previewPanel.p.kept; outlined: true; arrow: false; label: Lang.t("Back to the hatch"); onClicked: root.panel = "delivery" }
            }
        }
        Panel {
            id: namesPanel
            at: "contributors"; kicker: "Contributors  ·  with thanks"; title: Lang.t("Thank you"); width: 400
            sub: "To the people who built Parallel Shelf in the open, to everyone who tested it and said what broke, and to every reader who keeps a book: nobody owns this shelf, it stands because you hold it up."
                 + (root.contributors.length ? " Automated accounts are left out." : " This copy came without the list of names, so the lines are empty.")
            Scroll {
                id: namesView
                visible: root.contributors.length > 0
                width: parent.width + gutter; height: Math.min(contentHeight, Math.max(64, namesPanel.room - namesMeta.height - 12)); contentHeight: namesGrid.implicitHeight + 6
                Grid {
                    id: namesGrid
                    y: 6; width: namesView.inner; columns: root.contributors.length > 8 ? 2 : 1; columnSpacing: 12; rowSpacing: 12
                    Repeater { model: root.contributors; Item { required property string modelData; required property int index; objectName: "contributor." + index; width: (namesGrid.width - (namesGrid.columns - 1) * 12) / namesGrid.columns; height: 30
                               Rectangle { y: -6; width: parent.width; height: 1; color: root.rule }
                               Display { anchors.verticalCenter: parent.verticalCenter; width: parent.width; size: namesGrid.columns > 1 ? 18 : 22; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 13; wrapMode: Text.NoWrap; elide: Text.ElideRight; text: parent.modelData } } }
                }
            }
            Meta { id: namesMeta; objectName: "contributors.meta"; width: parent.width; wrapMode: Text.Wrap
                   text: Lang.t(root.contributors.length ? root.contributors.length + (root.contributors.length === 1 ? " name" : " names") + "  ·  ordered by lines of code added" + (root.thanked ? "  ·  " + root.thanked.day : "") : "") }
        }
        Panel {
            at: "artwork"; kicker: "Share Your Art"; title: Lang.t("This frame is yours")
            sub: "Paint a picture and hang it here. It stays on this machine until you choose to share it; then other readers can hang it on their own wall, with no name on it."
            why: "A shared picture carries no name and no key. Its id is the fingerprint of a secret that only this machine has, and showing that secret later is how you, and nobody else, take the picture down again. Other readers' apps remove it when they hear of it; a machine that was away lets it go after 30 days."
            Drawing { objectName: "artwork.now"; visible: root.hangingArt !== "" && root.height >= 760; width: parent.width; height: Math.round(width / 1.484); art: visible ? root.hangingArt : "" }
            Btn { objectName: "artwork.studio"; label: Lang.t("Open the studio"); onClicked: root.panel = "studio" }
            Meta { objectName: "artwork.meta"; width: parent.width; wrapMode: Text.Wrap
                   text: Lang.t((root.hangingArt ? "A picture hangs here" : "Nothing hangs here yet") + "  ·  " + root.myPictures.length + " of yours kept"
                       + (root.otherPictures.length ? "  ·  " + root.otherPictures.length + " from other readers" : "")) }
        }
    }

    // The two bookcases, up close: every book on the shelf, the one you chose beside the list with everything
    // the Shelf can do with it, and how that shelf works.
    // (One shade behind every big card, so going from one to the next the room does not flicker. The name, the
    // places and the status line stand above it: they still work, so they stay lit.)
    Rectangle {
        anchors.fill: parent; gradient: Gradient { GradientStop { position: 0; color: root.thin(root.ink, 0.54) } GradientStop { position: 0.55; color: root.thin(root.ink, 0.64) } GradientStop { position: 1; color: root.thin(root.night, 0.84) } }
        visible: opacity > 0.01; opacity: othersScreen.shown || mineScreen.shown || tableScreen.shown || deskCard.shown || collectionCard.shown || pinboard.shown || pc.shown || node.shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
    }
    // Two of the desk's computers have something to list, so its screen has two segments: the ways a book gets here, and the node this
    // machine runs. Side by side when the window has the room; one at a time, with a switch, when not. Getting
    // books is what readers come to the desk for: it is the first of the two everywhere on the card (its words, the
    // switch, the segments, the buttons), and its button is the filled one.
    Screen {
        tall: deskBody.height
        id: deskCard
        objectName: "desk.card"
        enabled: shown                      // (while it fades away under the screen one of its buttons has opened, a press there is not a press on its rows)
        at: "desk"; name: "desk"; kicker: "03  ·  Your end of the network"; title: Lang.t("The Desk")
        sub: "Three computers. On the left, new books are brought in. In the middle, Parallel Wiki, read live from its website. On the right is System: the node running on this machine, and every book it holds."
        countLine: !root.live ? "Sample figures: the room is running on its own" : ""
        foot: [
            Btn { objectName: "desk.retry"; visible: root.needsRetry; arrow: false; label: Lang.t("Reconnect"); onClicked: root.retry() },        // (while the node is down, that comes first)
            Btn { objectName: "desk.pc"; outlined: root.needsRetry; label: Lang.t("Get books"); onClicked: root.panel = "pc" },
            Btn { objectName: "desk.wiki"; outlined: true; label: Lang.t("Parallel Wiki"); onClicked: root.panel = "wiki" },
            Btn { objectName: "desk.node"; outlined: true; label: Lang.t("System"); onClicked: root.panel = "node" },
            Btn { objectName: "desk.dashboard"; visible: root.live; outlined: true; label: Lang.t("List of Books"); onClicked: { root.panel = ""; root.shelf.setDashboardOpen(true) } }
        ]
        readonly property bool two: width >= 900
        readonly property bool low: bodyHeight < 480         // a short window: the headings alone, no preambles
        property string part: "books"                        // the segment showing, when there is room for one
        property string way: "readers"                       // the way whose route is laid open
        readonly property color ok: root.paper
        readonly property var facts: !root.live
            ? [["Logos Storage", "running", true], ["Logos Messaging", "running  ·  connected", true],
               ["Privacy Switch", root.switchSays, root.privacy]]
            : !root.lib ? [] : [["Logos Storage", root.stateWord(root.lib.storageState), root.lib.storageState === "running"],
               ["Logos Messaging", root.stateWord(root.lib.deliveryState) + (root.lib.deliveryConnection ? "  ·  " + root.peersWord(root.lib.deliveryConnection) : ""), root.lib.deliveryState === "running"],
               ["Network", root.networkSays, !!root.lib.deliveryNetwork && !root.lib.onOtherNetwork],
               ["Requests", root.ledger ? (root.ledger.listening ? "listening" : "not listening yet") : "not in this version", !!root.ledger && root.ledger.listening],
               ["Privacy Switch", root.switchSays, root.privacy]]
        // each way: what it is, the stations a book passes on its way here, what leaves this machine for it
        readonly property var ways: [
            { key: "readers", name: "Other readers", tag: "the Parallel Shelf", go: "Browse the Parallel Shelf",
              route: [["Listed", "Every reader's app sends the list of books it knows of over Logos Messaging."],
                      ["Asked for", "Read or Keep sends for the book from the readers who hold it."],
                      ["Fetched", "It comes out of Logos Storage, found by its CID, the fingerprint of its contents, so it cannot be swapped on the way."],
                      ["Delivered", "It comes down the hatch under the desk, and its lamp lights. From then on it is on this machine."]],
              leaves: "The room asks each time how to fetch it. Through the mixnet it is hard for anyone, even the reader who sends it, to tell who asked; directly, they see your network address. The Privacy switch by the door is " + (!root.privacy ? "off: directly is offered first." : root.mixnetOff ? "on, but the mixnet is off in Logos Storage on this machine: for now a book comes directly." : "on: the mixnet is offered first.") },
            { key: "gutenberg", name: "Project Gutenberg", tag: "free books", go: "Search Project Gutenberg",
              route: [["Searched", "The app keeps Gutenberg's whole list on this machine (a download of about 6 MB, fetched again at most once a week) and searches it here."],
                      ["Fetched", "The book you pick is downloaded as an EPUB, or as plain text where Gutenberg has no EPUB, straight from gutenberg.org."],
                      ["Checked", "It must be a valid EPUB or plain text, or it is not kept."],
                      ["Shelved", "It goes onto Your Shelf: held in Logos Storage and listed for other readers."]],
              leaves: "What leaves this machine: a download of the list at most once a week, then one download for each book. What you search for never does." },
            { key: "archive", name: "The Internet Archive", tag: "old books, scanned", go: "Search the Internet Archive",
              route: [["Searched", "Your words go to archive.org, which looks among its scanned books for those published " + root.pcOldest + " or earlier that are free to download."],
                      ["Fetched", "The book you pick is downloaded as an EPUB, or as a PDF where there is no EPUB, straight from archive.org."],
                      ["Checked", "The file is checked against the Archive's own checksum before it is kept."],
                      ["Shelved", "It goes onto Your Shelf: held in Logos Storage and listed for other readers."]],
              leaves: "What leaves this machine: what you search for, and one download for each book, both to archive.org." },
            { key: "doi", name: "Papers", tag: "open access", go: "Search for a paper",
              route: [["Searched", "You type a title or an author, and the app asks OpenAlex, an open index of scholarly work. Or you give a paper's DOI, the name it keeps for life, and only that one is looked up."],
                      ["Fetched", "If OpenAlex lists an open-access copy, it is downloaded and checked. A paper behind a paywall is never fetched."],
                      ["Shelved", "It goes onto Your Shelf, where the next reader can get it from you."]],
              leaves: "What leaves this machine: what you search for, or the DOI, to OpenAlex, and one download from wherever the open copy lives." },
            { key: "file", name: "A file you already have", tag: "from this machine", go: "Add a book",
              route: [["Chosen", "Pick a book file that is already on this machine."],
                      ["Described", "Give it its title and its author, so that others can find it."],
                      ["Stored", "It goes into Logos Storage, here."],
                      ["Listed", "Your Shelf announces it, and from then on readers can fetch it from you."]],
              leaves: "What leaves this machine: the book's listing, signed by your node. The file itself only when a reader asks for it." }
        ]
        function take(key) {
            if (key === "readers") root.go("shelves")
            else if (key === "gutenberg") { root.pcTab = "books"; root.panel = "pc" }
            else if (key === "archive") { root.pcTab = "archive"; root.panel = "pc" }
            else if (key === "doi") { root.pcTab = "doi"; root.panel = "pc" }
            else if (root.live) { root.panel = ""; root.shelf.openAdd() }
        }
        Column {
        id: deskBody; width: deskCard.bodyWidth; spacing: 12
        Row {                                                // the switch, when only one segment fits
            objectName: "desk.switch"
            visible: !deskCard.two; spacing: 22; height: 26
            Repeater {
                model: [["books", "Where books come from"], ["node", "System"]]
                delegate: Item {
                    id: partTab
                    required property var modelData
                    readonly property bool on: deskCard.part === modelData[0]
                    objectName: "desk.part." + modelData[0]
                    width: partName.implicitWidth; height: 26
                    Label { id: partName; text: Lang.t(partTab.modelData[1]); size: 11; color: partTab.on ? root.signal : (partHover.hovered ? root.paper : root.fog) }
                    Rectangle { y: 21; width: parent.width; height: 1; color: root.signal; visible: partTab.on }
                    HoverHandler { id: partHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: { root.forceActiveFocus(); deskCard.part = partTab.modelData[0] } }
                }
            }
        }
        Row {
            id: segs
            width: parent.width
            // --- where books come from, and how each is fetched ---
            Column {
                id: segBooks
                objectName: "desk.seg.books"
                visible: deskCard.two || deskCard.part === "books"
                width: deskCard.two ? segs.width - segNode.width - 41 : segs.width
                spacing: 10
                Label { visible: deskCard.two; text: Lang.t("Where books come from"); color: root.signal; size: 11 }
                Display { visible: !deskCard.low; width: parent.width; size: 22; text: Lang.t("Five ways a book gets here") }
                Text { textFormat: Text.PlainText; visible: !deskCard.low; width: parent.width; wrapMode: Text.Wrap; font.family: root.sans; font.pixelSize: 13; lineHeight: 1.38; lineHeightMode: Text.ProportionalHeight; color: root.fog
                       text: Lang.t("Every way ends with the book on this machine. All but a book fetched through the mixnet are offered to other readers. Open one to follow its route.") }
                Column {
                    width: parent.width
                    Repeater {
                        model: deskCard.ways
                        delegate: Column {
                            id: wayRow
                            required property var modelData
                            required property int index
                            readonly property bool open: deskCard.way === modelData.key
                            objectName: "desk.way." + modelData.key
                            width: segBooks.width
                            Rectangle { width: parent.width; height: 1; color: root.rule }
                            Item {
                                width: parent.width; height: 34
                                Rectangle { anchors.fill: parent; color: root.paper; opacity: wayHover.hovered && !wayRow.open ? 0.05 : 0 }
                                Label { anchors.verticalCenter: parent.verticalCenter; text: "0" + (wayRow.index + 1); color: wayRow.open ? root.signal : root.grey; size: 11 }
                                Text { textFormat: Text.PlainText; x: 30; anchors.verticalCenter: parent.verticalCenter; text: Lang.t(wayRow.modelData.name); font.family: root.sans; font.pixelSize: 15; color: root.paper }
                                Text { textFormat: Text.PlainText; anchors.right: wayMark.left; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; text: Lang.t(wayRow.modelData.tag); font.family: root.mono; font.pixelSize: 11; color: root.grey }
                                Label { id: wayMark; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: 10; horizontalAlignment: Text.AlignHCenter
                                        text: wayRow.open ? "–" : "+"; color: wayRow.open || wayHover.hovered ? root.signal : root.fog }
                                HoverHandler { id: wayHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: { root.forceActiveFocus(); deskCard.way = wayRow.modelData.key } }
                            }
                            Column {
                                visible: wayRow.open; width: parent.width; spacing: 0; bottomPadding: 14
                                Repeater {                    // the route: a line down the left, a stop for each station
                                    model: wayRow.modelData.route
                                    delegate: Item {
                                        id: stop
                                        required property var modelData
                                        required property int index
                                        readonly property bool last: index === wayRow.modelData.route.length - 1
                                        objectName: "desk.stop." + wayRow.modelData.key + "." + index
                                        width: wayRow.width; height: stopText.implicitHeight + 7
                                        Rectangle { x: 5; y: stop.index === 0 ? 8 : 0; width: 1; height: stop.last ? 8 : parent.height - y; color: root.outline; opacity: 0.6 }
                                        Rectangle { x: 2; y: 5; width: 7; height: 7; radius: 4; color: stop.last ? root.signal : root.ink; border.color: root.signal }
                                        Label { x: 22; y: 2; text: Lang.t(stop.modelData[0]); size: 11; color: root.paper }
                                        Text { textFormat: Text.PlainText; id: stopText; x: 104; width: parent.width - 104; wrapMode: Text.Wrap; text: Lang.t(stop.modelData[1])
                                               font.family: root.sans; font.pixelSize: 12; lineHeight: 1.36; lineHeightMode: Text.ProportionalHeight; color: root.fog }
                                    }
                                }
                                Item { width: 1; height: 8 }
                                Text { textFormat: Text.PlainText; objectName: "desk.leaves." + wayRow.modelData.key; x: 22; width: parent.width - 22; wrapMode: Text.Wrap; text: Lang.t(wayRow.modelData.leaves)
                                       font.family: root.sans; font.pixelSize: 12; lineHeight: 1.4; lineHeightMode: Text.ProportionalHeight; color: root.grey }
                                Item { width: 1; height: 12 }
                                Btn { objectName: "desk.go." + wayRow.modelData.key; x: 22; outlined: true        // (it leads away: the card's one filled button is at its foot)
                                      label: wayRow.modelData.go; onClicked: deskCard.take(wayRow.modelData.key) }
                            }
                        }
                    }
                    Rectangle { width: parent.width; height: 1; color: root.rule }
                }
                Row {
                    spacing: 10; height: 16
                    Rectangle { width: 40; height: 10; anchors.verticalCenter: parent.verticalCenter; clip: true; color: root.signal
                                Repeater { model: 6; Rectangle { required property int index; x: index * 10 - 8; y: -5; width: 4; height: 20; rotation: 35; color: root.ink } } }
                    Label { anchors.verticalCenter: parent.verticalCenter; text: Lang.t("Three sources so far"); color: root.grey; size: 11 }
                }
            }
            Item {
                visible: deskCard.two
                width: 41; height: Math.max(segNode.implicitHeight, segBooks.implicitHeight)
                Rectangle { x: 20; width: 1; height: parent.height; color: root.rule }
            }
            // --- the node, and the dashboard ---
            Column {
                id: segNode
                objectName: "desk.seg.node"
                visible: deskCard.two || deskCard.part === "node"
                width: deskCard.two ? Math.round((segs.width - 41) * 0.43) : segs.width
                spacing: 10
                Label { visible: deskCard.two; text: Lang.t("System"); color: root.signal; size: 11 }
                Display { visible: !deskCard.low; width: parent.width; size: 22; text: Lang.t("What this machine runs") }
                Text { textFormat: Text.PlainText; visible: !deskCard.low; width: parent.width; wrapMode: Text.Wrap; font.family: root.sans; font.pixelSize: 13; lineHeight: 1.38; lineHeightMode: Text.ProportionalHeight; color: root.fog
                       bottomPadding: 6
                       text: Lang.t(root.live ? "Parallel Shelf has no server of its own. This is your end of it: what your node holds and what it is talking to, right now."
                                       : "Sample figures: the room is running on its own. Inside Parallel Shelf this is your own node.") }
                Row {
                    spacing: 8
                    Repeater {
                        model: root.live ? [[String(root.added.length), "on your shelf"], [String(root.others.length), "from others"], [String(root.readingList.length), "to read"]]
                                         : [["3", "on your shelf"], ["1,284", "from others"], ["2", "to read"]]
                        delegate: Rectangle {
                            id: tile
                            required property var modelData
                            required property int index
                            objectName: "desk.tile." + index
                            width: Math.floor((segNode.width - 16) / 3); height: 92; color: root.thin(root.night, 0.45); border.color: root.rule
                            Rectangle { width: parent.width; height: 1; color: root.thin(root.paper, 0.45) }
                            Display { x: 13; y: 10; width: parent.width - 18; height: 46; verticalAlignment: Text.AlignVCenter; size: 44; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 22; wrapMode: Text.NoWrap; text: Lang.t(tile.modelData[0]) }
                            Small { x: 13; y: 64; text: Lang.t(tile.modelData[1]); font.pixelSize: 13; lineHeight: 1.0; color: root.fog }
                        }
                    }
                }
                Column {
                    width: parent.width
                    Repeater {
                        model: deskCard.facts
                        delegate: Item {
                            id: fact
                            required property var modelData
                            required property int index
                            objectName: "desk.fact." + index
                            width: segNode.width; height: 27
                            Rectangle { width: parent.width; height: 1; color: root.rule }
                            Rectangle { y: 11; width: 6; height: 6; radius: 3; color: fact.modelData[2] ? deskCard.ok : "transparent"; border.color: fact.modelData[2] ? deskCard.ok : root.grey }
                            Text { textFormat: Text.PlainText; x: 16; anchors.verticalCenter: parent.verticalCenter; text: Lang.t(fact.modelData[0]); font.family: root.sans; font.pixelSize: 13; color: root.paper }
                            Text { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 130; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
                                   textFormat: Text.PlainText; text: Lang.t(fact.modelData[1]); font.family: root.mono; font.pixelSize: 11; color: root.fog }
                        }
                    }
                    Rectangle { width: parent.width; height: 1; color: root.rule }
                }
                Log { visible: !root.live; t: "18:04"; m: "catalogue from 7xQ…e2 · 48 books" }
                Log { visible: !root.live; t: "18:01"; m: "Logos Storage: 1,912 pieces held" }
                Small { visible: !deskCard.low; width: parent.width; color: root.grey
                        text: Lang.t("Below: the node's own screen, with its state and its log, and the List of Books, which says what this machine does with each one.") }
                Rectangle {
                    visible: root.live
                    width: parent.width; height: 36; color: "transparent"; border.color: find.activeFocus ? root.paper : root.outline
                    TextInput {
                        id: find
                        objectName: "desk.find"
                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
                        verticalAlignment: TextInput.AlignVCenter; clip: true
                        font.family: root.mono; font.pixelSize: 12; color: root.paper; selectionColor: root.moss; selectByMouse: true
                        onTextChanged: root.findText = text
                        Keys.onEscapePressed: { focus = false; root.closeCard() }
                        Text { textFormat: Text.PlainText; anchors.fill: parent; verticalAlignment: Text.AlignVCenter; visible: !find.text && !find.activeFocus
                               text: Lang.t("Search both shelves"); font: find.font; color: root.grey }
                    }
                }
                Repeater { model: root.live ? root.found.slice(0, deskCard.low ? 3 : 4) : []
                           BookLine { required property var modelData; required property int index; objectName: "found." + index; work: modelData } }
                Meta { visible: root.live && root.findText.trim() !== ""
                       text: Lang.t(root.found.length ? root.found.length + " found  ·  click one to read it" : "Nothing by that name on either shelf") }
            }
        }
    }
    }
    ShelfScreen {
        id: othersScreen
        objectName: "shelves"
        at: "shelves"; name: "others"; kicker: "02  ·  The right-hand bookcases"; title: Lang.t("Parallel Shelf")
        sub: "Every book anybody has put here, you among them. There is no library behind it and nobody in charge: each book was shared from the machine of someone who reads."
        books: root.parallel
        sample: [{ title: "Civil Disobedience", author: "Henry David Thoreau", filename: "a.epub", size: 112000 }, { title: "A Cypherpunk's Manifesto", author: "Eric Hughes", filename: "a.txt", size: 9100 }, { title: "Farewell to Westphalia", author: "Jarrad Hope, Peter Ludlow", filename: "a.pdf", size: 2276000 }, { title: "Common Sense", author: "Thomas Paine", filename: "a.epub", size: 188000 }]
        countLine: !root.live ? "1,284 books  ·  37 readers hold them  ·  sample lines"
                 : root.parallel.length ? ((typeof root.shelf.othersNote === "function" && root.shelf.othersNote()) ? String(root.shelf.othersNote()).replace(" Tap to retry.", "") : root.parallel.length + (root.parallel.length === 1 ? " book" : " books") + (root.mine.length ? "  ·  " + root.mine.length + " on this machine" : ""))
                 : (typeof root.shelf.othersEmptyLine === "function" ? root.shelf.othersEmptyLine() : "Nothing from others yet")
        steps: [["Where these books come from", "Every reader's app tells the others which books it knows of: its own, those it keeps and passes on, and those it has heard of. These lists travel over Logos Messaging. What you see here is all of them laid side by side."],
                ["Why there is no library to close", "The files sit on no server of this app. They live in Logos Storage on readers' own machines (a few on the LEZ testnet, marked “on LEZ”) and are found by a fingerprint of their contents (CID), so the file cannot be quietly swapped for another. The title on the spine is what the reader who shared it wrote: look inside before you trust it. No single switch takes the books down. The lists travel through the nodes of the Logos network; while none answers, you see what you already heard."],
                ["What Keep does", "Keep sends for the book from the readers who hold it. It comes down the hatch under the desk. Fetched directly, it then stands on Your Shelf too, and while the app runs you pass it on, in plain sight. Fetched through the mixnet, it is on this machine but not offered, and stands here only. A book lives as long as someone passes it on."],
                ["If you would rather be hard to trace", "Before a book you ask for is fetched the room asks how: directly, or through the mixnet, where it is hard for anyone to tell who asked, even for the reader who sends it. That takes longer. Either way the book is delivered to the hatch, and you are told when it is there."]]
    }
    ShelfScreen {
        id: mineScreen
        objectName: "mine"
        at: "mine"; name: "mine"; own: true; kicker: "The left-hand bookcase"; title: Lang.t("Your Shelf")
        sub: "Every book this machine passes on: those you added or fetched, and those you kept from the Parallel Shelf. You are the one holding them for everybody else."
        books: root.added
        sample: [{ title: "Leviathan", author: "Thomas Hobbes", filename: "a.epub", size: 1310000 }, { title: "On Liberty", author: "John Stuart Mill", filename: "a.epub", size: 310000 }]
        countLine: !root.live ? "12 books  ·  sample lines"
                 : root.added.length ? root.added.length + (root.added.length === 1 ? " book" : " books") + " you pass on"
                 : root.lib && root.lib.storageState !== "running" && typeof root.shelf.mineEmptyLine === "function" ? String(root.shelf.mineEmptyLine()).replace(", then Retry.", ", then press Reconnect.")
                 : "Nothing here yet. Add a book you are free to share, find a free one at the Get books computer, or keep one from the Parallel Shelf."
        steps: [["How a book gets here", "Three ways. Add a file you already have. Sit down at the Get books computer and fetch a free book from Project Gutenberg or the Internet Archive, or a paper that is free to read. Or keep a book from the Parallel Shelf, fetched directly: it stands there and here. One that came through the mixnet is not passed on, and stays off this shelf."],
                ["Where it lives", "On this machine, in Logos Storage. That is why these books open at once, with the network off, on a train, anywhere. Logos Storage lets a file go after 30 days: while the app is open it renews yours in time, and after a longer break, opening the app puts them back from this machine's own files."],
                ["How others come to read it", "While the app is open, your node tells other readers what you hold, signed with a key that was made on this machine: one key for all your books, so anyone can tell that they come from the same shelf. Whoever fetches one of your books gets it from you and sees your network address."],
                ["Changing your mind", "Choose a book to change how its title and author read on this machine, or to stop sharing it. Stop sharing, and it leaves your list; copies already fetched stay with their readers. A book you kept you can put back: this machine stops offering it, and it stays on the Parallel Shelf."]]
    }
    ShelfScreen {
        id: tableScreen
        objectName: "yours"
        at: "yours"; also: ["chair", "walkman"]; name: "table"; table: true
        kicker: "04  ·  What you mean to read"; title: Lang.t("The Corner")
        tabs: [["reading", "Reading Shelf", root.live ? root.readingList.length : root.localShelf.length], ["liked", "Liked books", root.live ? root.likedList.length : root.localLiked.length], ["audio", "Audiobooks", root.audiobooks.length]]
        sub: tab === "audio" ? "Under construction. Parallel Shelf cannot play audiobooks, and only books can be added: PDF, EPUB, TXT, MD."
           : tab === "liked" ? "The books you like, whether you have read them or not. They stand on the lower board of the small bookcase by the chair."
           : "The small bookcase by the chair: the books you marked because you mean to read them, or are reading them now. Nothing stands here that you did not mark."
        books: tab === "audio" ? root.audiobooks : tab === "liked" ? root.likedList : root.readingList
        sample: tab === "audio" ? []
              : tab === "liked" ? othersScreen.sample.concat(mineScreen.sample).filter((w) => root.localLiked.indexOf(w.title) >= 0)
              : [{ title: "Leviathan", author: "Thomas Hobbes", filename: "a.epub", size: 1310000 }, { title: "Meditations", author: "Marcus Aurelius", filename: "a.epub", size: 402000 }]
        countLine: !root.live ? "Sample lines"
                 : tab === "audio" ? (root.audiobooks.length ? root.audiobooks.length + (root.audiobooks.length === 1 ? " audiobook" : " audiobooks") + " on the two shelves" : "No audiobooks: the shelves carry books only.")
                 : tab === "liked" ? (root.likedList.length ? root.likedList.length + (root.likedList.length === 1 ? " book" : " books") + " you like" : "Nothing here yet. Choose a book on any shelf and press the heart beside its cover.")
                 : (root.readingList.length ? root.readingList.length + (root.readingList.length === 1 ? " book" : " books") + " on your Reading Shelf" : "Nothing here yet. Choose a book on either bookcase and press Add to Reading Shelf.")
        steps: tab === "audio" ? [["Under construction", "The sign on the tape deck is honest: it does not play. Parallel Shelf cannot play an audiobook. The app plays the short sounds and the music in this room, but it keeps no place in a book."],
                                  ["What there is", "Nothing to listen to. Only books can be added: PDF, EPUB, TXT, MD. A file of any other kind in a reader's list is left out of the shelves, so no audio file shows here either."]]
             : tab === "liked" ? [["How a book gets here", "Choose it on any shelf and press the heart beside its cover. Press the heart again and it leaves this list. The book itself stays where it is."],
                                  ["Who can see it", "Only you. The list stays on this machine and is not sent to anyone."],
                                  ["Liked, and still to read", "A book can be on both lists. In the small bookcase the upper board has the books you mean to read, the lower one those you like."]]
             : [["How a book gets here", "Choose it on either bookcase and press Add to Reading Shelf. That is the only way: keeping a book, fetching it or opening it puts nothing here."],
                ["Where the list is kept", "On this machine and nowhere else, like your place in each book. Neither is sent to anyone."],
                ["Going on", "Choose a book and press Read: it opens on the page where you stopped, with you in the armchair."],
                ["Taking one off", "Press Take off the shelf and it leaves this list. The book itself stays on its bookcase."]]
        Connections {
            target: root
            function onPanelChanged() { const t = root.panel === "chair" || root.panel === "yours" ? "reading" : root.panel === "walkman" ? "audio" : ""; if (t) tableScreen.tab = t }
        }
        onTabChanged: if (tab === "audio" && shown) root.radioTease()          // (or you turn to the audiobooks here, on the card)
    }

    // The notes board, up close: on the left a note to write on, on the right what hangs there, newest
    // first. In a narrow window the notes come under the one you write.
    Rectangle {
        id: pinboard
        z: 2                                         // (in a low window it reaches over the top line and the status line)
        objectName: "notes"
        readonly property bool shown: root.panel === "requests"
        readonly property bool roomy: root.width >= 1100 && root.height >= 660
        readonly property bool wide: roomy || root.width >= 900      // the notes beside the one you write, not under it
        readonly property bool small: wide && !roomy && root.height < 700          // a low window: smaller notes, two rows of them, and the pages are turned in the head line
        readonly property int cols: roomy || (small && root.width >= 984) ? 3 : 2
        readonly property real cellW: small ? Math.min(184, (root.width - 474) / cols) : 214         // a note is 200 by 140 here, the one you write and the ones that hang alike
        readonly property real noteH: Math.round((cellW - 14) * 0.7)
        readonly property real cellH: noteH + 56
        readonly property int head: small ? 38 : 28                        // from the card's edge line to the cork
        readonly property int turn: pages > 1 && !small ? 52 : 0           // the row that turns the pages, under the cork
        readonly property int rows: roomy ? (root.height >= 840 ? 3 : 2) : wide ? 2 : Math.max(1, Math.min(2, Math.floor((root.height - 150 - writing.height - 150) / cellH)))
        readonly property int perPage: cols * rows
        readonly property int hangs: roomy && pages === 1 ? Math.min(rows, Math.max(2, Math.ceil(root.requests.length / cols))) : rows      // as much cork as the notes need, and room for the next
        readonly property int corkPad: 18         // from the frame to the notes
        readonly property real corkDown: height - 36 - (roomy || !wide ? 0 : smallPrint.height + 12) - turn - hung.y - head      // the board reaches down to the card's foot
        readonly property real corkNeed: hangs * cellH + 2 * corkPad - 22
        readonly property real corkFoot: hung.y + head + corkNeed + turn + 36
        readonly property int pages: Math.max(1, Math.ceil(root.requests.length / perPage))
        readonly property int page: Math.max(0, Math.min(root.requestPage, pages - 1))
        anchors.centerIn: parent
        readonly property real over: (root.height - height * scale) / 2          // above it and below it, when it hangs in the middle
        anchors.verticalCenterOffset: over >= 47 ? Math.max(-6, 50 - over)       // (between the top line, to 50, and the status line, from height - 44, where it fits there)
            : Math.max(-6, Math.min(46 - over, over - 8))                        // (below the top line where the window is low)
        width: wide ? 36 + 300 + 40 + cols * cellW - 14 + 2 * corkPad + 36 : Math.min(36 + cols * cellW - 14 + 2 * corkPad + 36, root.width - 40)      // (the last note has no gap after it: both margins are 36)
        scale: Math.min(1, (root.height - 16) / height)        // never taller than the window
        height: wide ? Math.max(36 + writing.height + (roomy ? 14 + smallPrint.height + 30 : 36), corkFoot + (roomy ? 0 : smallPrint.height + 12)) : corkFoot + smallPrint.height + 20
        color: root.card; border.color: root.rule
        visible: shown || opacity > 0.01
        enabled: shown                          // (while it fades it takes no press: the card that comes after it may lie under it)
        opacity: shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
        transform: Translate { y: pinboard.shown ? 0 : 12; Behavior on y { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } } }
        onShownChanged: if (shown) { root.requestNote = ""; root.requestPage = 0; Qt.callLater(function () { ask.forceActiveFocus() }) }
        Shade { }
        Lamplit { }
        MouseArea { anchors.fill: parent; onPressed: ask.forceActiveFocus() }     // a click on the card is not a click on the room

        // the note you write
        Column {
            id: writing
            x: 36; y: 30; width: pinboard.wide ? 300 : pinboard.width - 72; spacing: 0
            Label { text: Lang.t("The notes board"); color: root.signal }
            Item { width: 1; height: 8 }
            Display { width: parent.width; size: pinboard.roomy ? 40 : 30; text: Lang.t("Requests") }
            Item { width: 1; height: 10 }
            Text { textFormat: Text.PlainText; width: parent.width; wrapMode: Text.Wrap; font.family: root.sans; font.pixelSize: 15; lineHeight: 1.35; lineHeightMode: Text.ProportionalHeight; color: root.fog
                   text: Lang.t("Looking for a book that is on neither shelf? Leave a note. It hangs on the board by the desk for every reader, and whoever is free to share the book can add it.") }
            Item { width: 1; height: pinboard.roomy ? 24 : 14 }
            Item {
                width: Math.min(parent.width, 200); height: width * 0.7
                Note { id: blank; anchors.fill: parent; lean: -1.2; own: true; sizeFor: ask.text !== "" ? ask.text : "Title, author, edition" }
                TextEdit {
                    id: ask
                    objectName: "ask"
                    anchors.fill: parent; anchors.margins: blank.edge; anchors.topMargin: blank.head
                    rotation: blank.lean; clip: true; wrapMode: blank.unbroken ? TextEdit.Wrap : TextEdit.WordWrap; textFormat: TextEdit.PlainText
                    horizontalAlignment: TextEdit.AlignHCenter; verticalAlignment: TextEdit.AlignVCenter
                    font.family: root.serif; font.pixelSize: blank.letter; font.italic: true; color: root.ink
                    selectionColor: root.ink; selectedTextColor: root.signal; selectByMouse: true
                    onTextChanged: {
                        root.requestNote = ""
                        const t = text.replace(/[\n\r\t]+/g, " ")
                        if (t.length > root.requestMax || t !== text) { const at = Math.min(cursorPosition, root.requestMax); text = t.slice(0, root.requestMax); cursorPosition = Math.min(at, text.length) }
                    }
                    Keys.onReturnPressed: root.askFor(text)
                    Keys.onEnterPressed: root.askFor(text)
                    Keys.onEscapePressed: { focus = false; root.closeCard() }
                    TextEdit {
                        id: askHint
                        readonly property rect start: { width; height; contentWidth; contentHeight; return positionToRectangle(0) }
                        anchors.fill: parent; enabled: false; readOnly: true; textFormat: TextEdit.PlainText; horizontalAlignment: TextEdit.AlignHCenter; verticalAlignment: TextEdit.AlignVCenter; visible: !ask.text; wrapMode: TextEdit.WordWrap
                        text: Lang.t("Title, author, edition"); font.family: root.serif; font.pixelSize: blank.letter; font.italic: true; color: Qt.rgba(21 / 255, 37 / 255, 33 / 255, 0.45)
                    }
                    cursorDelegate: Item {
                        id: caret
                        property bool lit: true
                        width: 1
                        Timer { interval: 530; repeat: true; running: ask.activeFocus && pinboard.shown; onTriggered: caret.lit = !caret.lit; onRunningChanged: caret.lit = true }
                        Rectangle { x: ask.text ? 0 : askHint.start.x - ask.cursorRectangle.x - 3; y: ask.text ? 0 : askHint.start.y - ask.cursorRectangle.y
                                    width: 1.5; height: ask.cursorRectangle.height; color: root.ink; visible: ask.activeFocus && caret.lit }
                    }
                }
                Text { textFormat: Text.PlainText; anchors.right: parent.right; anchors.rightMargin: 8; anchors.top: parent.bottom; anchors.topMargin: 6
                       text: ask.text.length + " / " + root.requestMax; font.family: root.mono; font.pixelSize: 11; color: Qt.rgba(21 / 255, 37 / 255, 33 / 255, 0.6) }
            }
            Item { width: 1; height: 18 }
            Btn { objectName: "askButton"; arrow: false; label: Lang.t("Stick it on the board"); onClicked: { root.askFor(ask.text); ask.forceActiveFocus() } }
            Item { width: 1; height: 12 }
            Row {
                objectName: "notes.note"
                height: 18; spacing: 8; opacity: root.requestNote ? 1 : 0
                Rectangle { width: 7; height: 7; anchors.verticalCenter: parent.verticalCenter; color: root.signal }
                Text { textFormat: Text.PlainText; anchors.verticalCenter: parent.verticalCenter; width: writing.width - 15; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                       text: Lang.t(root.requestNote); font.family: root.mono; font.pixelSize: 12; color: root.paper }
            }
        }
        // small print: where a note goes
        Text { textFormat: Text.PlainText
            id: smallPrint
            objectName: "notes.smallPrint"
            x: pinboard.wide && !pinboard.roomy ? hung.x : 36; width: pinboard.roomy ? 300 : pinboard.wide ? hung.width : pinboard.width - 72; wrapMode: Text.Wrap
            y: pinboard.height - height - 30
            font.family: root.sans; font.pixelSize: 12; lineHeight: 1.45; lineHeightMode: Text.ProportionalHeight; color: root.grey
            text: Lang.t(!root.ledger ? "The room is running on its own, so a note stays only until you leave. Inside Parallel Shelf it reaches other readers."
                : root.ledger.listening ? "No name goes on a note; the node that passes it on can see your network address. Readers here get it now, and the network may keep it a while for the rest. It hangs for 60 days. Only you can take yours down. Nobody checks notes."
                : "Logos Messaging is not connected yet. Your note waits here and goes up once it is.")
        }

        // what hangs on the board
        Item {
            id: hung
            x: pinboard.wide ? 36 + 300 + 40 : 36
            y: pinboard.wide ? 30 : writing.y + writing.height + 34
            width: pinboard.width - x - 36
            height: pinboard.head + cork.height + pinboard.turn
            Cork { id: cork; y: pinboard.head; width: parent.width; height: pinboard.wide ? pinboard.corkDown : pinboard.corkNeed }
            Label { id: hungHead; text: Lang.t("On the board"); color: root.fog }
            // (A low card turns its pages in this line, between the count and BACK and CLOSE: the page is said where there is room for it.)
            Text { textFormat: Text.PlainText; id: hungCount; objectName: "notes.count"; anchors.left: hungHead.right; anchors.leftMargin: 14; anchors.baseline: hungHead.baseline; font.family: root.mono; font.pixelSize: 11; color: root.grey
                   visible: !hungTurn.visible || !pinboard.small || x + implicitWidth + 8 <= hungTurn.x                  // (never under the arrows)
                   readonly property string paged: "  ·  page " + (pinboard.page + 1) + " of " + pinboard.pages
                   text: Lang.t(root.requests.length + (root.requests.length === 1 ? " note" : " notes") + (pinboard.small ? (pinboard.pages > 1 && x + hungPaged.implicitWidth + 16 <= hungTurn.x ? paged : "") : root.requests.length > 15 ? "  ·  the newest 15 hang in the room" : "")) }
            Text { textFormat: Text.PlainText; id: hungPaged; visible: false; font: hungCount.font; text: Lang.t(root.requests.length + " notes" + hungCount.paged) }
            Text { textFormat: Text.PlainText; x: pinboard.corkPad + 8; y: pinboard.head + pinboard.corkPad + 14; width: parent.width - 2 * x; visible: root.requests.length === 0; wrapMode: Text.Wrap
                   text: Lang.t("Nothing asked for yet. The first note is yours."); font.family: root.serif; font.pixelSize: 29; lineHeight: 1.1; color: root.paper }
            Repeater {
                model: root.requests.slice(pinboard.page * pinboard.perPage, pinboard.page * pinboard.perPage + pinboard.perPage)
                delegate: Item {
                    id: cell
                    required property var modelData
                    required property int index
                    readonly property var held: pinboard.shown ? root.heldFor(modelData.text) : null
                    readonly property int seed: root.noteSeed(modelData.id)
                    objectName: "request." + index
                    x: pinboard.corkPad + (index % pinboard.cols) * pinboard.cellW; y: pinboard.head + pinboard.corkPad + Math.floor(index / pinboard.cols) * pinboard.cellH
                    width: pinboard.cellW - 14; height: pinboard.cellH
                    Note { width: parent.width; height: width * 0.7; words: cell.modelData.text
                           lean: ((cell.seed % 9) - 4) * 0.5; own: !!cell.modelData.mine }
                    Text { textFormat: Text.PlainText; y: pinboard.noteH + 12; font.family: root.mono; font.pixelSize: 11; color: root.paper
                           visible: !(cell.modelData.mine && cell.held)                              // (there "Take down" stands here. That a note is yours is said by its pale pin and by "Take down")
                           text: Lang.t(cell.modelData.mine && !cell.modelData.sent ? (pinboard.small ? "waiting" : "waiting to go up") : root.ago(cell.modelData.at)) }
                    Rectangle {                                                                     // somebody has it: marked, and a click reads it
                        objectName: "held." + cell.index
                        visible: !!cell.held; anchors.right: parent.right; y: pinboard.noteH + 8; width: heldText.implicitWidth + 10; height: 18; color: root.signal
                        Text { textFormat: Text.PlainText; id: heldText; anchors.centerIn: parent; text: Lang.t(pinboard.small ? "ON THE SHELF" : "ON THE SHELF  →"); font.family: root.mono; font.pixelSize: 11; font.weight: root.labelWeight; color: root.ink }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: { const w = cell.held; root.panel = ""; root.read(w) } }
                    }
                    Text { textFormat: Text.PlainText
                        objectName: "cross." + cell.index
                        visible: cell.modelData.mine; x: cell.held ? 2 : parent.width - width - 14; y: pinboard.noteH + 12
                        text: Lang.t("TAKE DOWN"); font.family: root.mono; font.pixelSize: 11; font.weight: root.labelWeight; font.underline: true; color: crossHover.hovered ? root.signal : root.paper
                        HoverHandler { id: crossHover; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: { const id = cell.modelData.id; ask.forceActiveFocus(); root.crossOut(id) } }
                    }
                }
            }
            Row {                                        // (in the low card's top line: two arrows, left of BACK where that stands, and of CLOSE)
                id: hungTurn
                objectName: "notes.turn"
                x: pinboard.small ? hung.width - notesClose.width - (notesBack.visible ? notesBack.width + 28 + 16 : 31) - width : 0; y: pinboard.small ? -11 : cork.y + cork.height + 16; spacing: 8; visible: pinboard.pages > 1
                Btn { objectName: "notes.earlier"; outlined: true; arrow: false; label: Lang.t(pinboard.small ? "←" : "←  Newer"); opacity: pinboard.page > 0 ? 1 : 0.35
                      onClicked: if (pinboard.page > 0) root.requestPage = pinboard.page - 1 }
                Btn { objectName: "notes.later"; outlined: true; arrow: !pinboard.small; label: Lang.t(pinboard.small ? "→" : "Older"); opacity: pinboard.page + 1 < pinboard.pages ? 1 : 0.35
                      onClicked: if (pinboard.page + 1 < pinboard.pages) root.requestPage = pinboard.page + 1 }
            }
            Text { textFormat: Text.PlainText; visible: pinboard.pages > 1 && !pinboard.small; anchors.right: parent.right; y: cork.y + cork.height + 27
                   text: Lang.t("page " + (pinboard.page + 1) + " of " + pinboard.pages); font.family: root.mono; font.pixelSize: 11; color: root.grey }
        }
        CardClose {
            id: notesClose
            objectName: "notes.close"
            anchors.right: parent.right; anchors.rightMargin: 36; y: 30
            onClosed: root.shut()
            Back { id: notesBack }
        }
    }

    // Your favourite book: you write it down, she looks whether it is here. On the left a place on a shelf, the width
    // of one book: if the Shelf has it, it stands there; if not, the gap stays, with its name in it.
    Rectangle {
        id: bookCard
        z: 2
        objectName: "favourite"
        readonly property bool shown: root.panel === "favourite"
        readonly property bool wide: root.width >= 820
        readonly property var hit: root.bookFound.length ? root.bookFound[0] : null
        readonly property bool gap: root.bookSought !== "" && !hit
        readonly property var shows: hit ? hit.work : gap && root.tip ? root.tip : null
        function stands(h) { return !!h && h.own && (!root.live || root.added.some((w) => w && w.cid === h.work.cid)) }      // on Your Shelf (what came through the mixnet does not)
        readonly property bool bound: !!shows                            // what she recommends always has its cover: the real one if this machine holds it, else a cloth binding
        property string cover: ""
        property int coverAsk: 0
        function dropCover() { if (cover && root.live && typeof root.shelf.releaseSandboxImageUrl === "function") root.shelf.releaseSandboxImageUrl(cover); cover = "" }
        function askCover() {
            const ask = ++coverAsk
            dropCover()
            if (!shown || !hit || !root.live || typeof root.shelf.coverHere !== "function") return        // (coverHere: out of what this machine holds; asking her tells nobody)
            root.shelf.coverHere(hit.work, function (url) {
                url = String(url || "")
                if (ask !== bookCard.coverAsk) { if (url && typeof root.shelf.releaseSandboxImageUrl === "function") root.shelf.releaseSandboxImageUrl(url); return }
                bookCard.cover = url
            })
        }
        onHitChanged: askCover()
        onShownChanged: {
            if (shown) { root.tip = null; root.bookFound = []; root.bookSought = ""; root.bookSaid = ""; bookField.text = ""; Qt.callLater(function () { if (bookCard.shown && !root.tip) bookField.forceActiveFocus() }) }
            else { askCover(); bookField.focus = false; if (root.bookSaid !== "" && root.catLine < 0) root.catAloud("") }
        }
        anchors.centerIn: parent; anchors.verticalCenterOffset: Math.max(-6, Math.min(46 - (root.height - height * scale) / 2, (root.height - height * scale) / 2 - 8))
        width: Math.min(root.width - 56, 900); height: bookSide.y + bookSide.height + 36
        readonly property int least: 512                                    // asking, answering or recommending: the same card, and its buttons stay where they are
        scale: Math.min(1, (root.height - 16) / height)
        color: root.ink; border.color: root.rule
        visible: shown || opacity > 0.01
        opacity: shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: bookCard.shown ? 380 : 180; easing.type: Easing.OutCubic } }
        transform: Translate { y: bookCard.shown ? 0 : 12; Behavior on y { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } } }
        Shade { }
        Lamplit { }
        MouseArea { anchors.fill: parent; onWheel: (w) => { w.accepted = true }; onPressed: if (!root.tip) bookField.forceActiveFocus() }
        Label { x: 36; y: 30; text: Lang.t(root.tip ? "Bagira recommends" : "Bagira asks"); color: root.signal }
        CardClose {
            objectName: "favourite.close"
            anchors.right: parent.right; anchors.rightMargin: 36; y: 30
            onClosed: root.shut()
            Back { }
        }
        Item {
            id: bookPlace
            visible: bookCard.wide
            x: 36; width: 226; height: 325; y: bookCard.height - 36 - height          // its board stands level with the buttons
            Rectangle {                                                  // the gap: as wide as one book
                x: 8; width: 210; height: 318; color: root.thin(root.night, 0.42); border.color: bookCard.gap && !root.tip ? root.signal : root.rule
                Behavior on border.color { ColorAnimation { duration: 260 } }
                Text { textFormat: Text.PlainText; x: 16; y: 18; width: parent.width - 32; height: parent.height - 36; wrapMode: Text.Wrap; elide: Text.ElideRight; fontSizeMode: Text.Fit; minimumPixelSize: 12
                       font.family: root.serif; font.pixelSize: 31; lineHeight: 1.04; font.italic: true; color: root.fog; visible: bookCard.gap && !bookCard.bound; text: root.bookSought }
                Display { anchors.centerIn: parent; size: 150; color: root.moss; text: "?"; visible: !bookCard.gap && !bookCard.bound }
            }
            Glow { x: favBook.x - 6; y: favBook.y - 6; width: favBook.width + 12; height: favBook.height + 8; visible: favBook.visible; opacity: favBook.opacity }
            Bound {
                id: favBook; lit: true
                objectName: "favourite.book"
                x: 8; width: 210; height: 318; work: bookCard.shows; stamped: true; cloth: bookCard.shows ? othersScreen.clothOf(bookCard.shows) : root.steel; picture: bookCard.cover
                visible: opacity > 0.01; opacity: bookCard.bound ? 1 : 0
                y: bookCard.bound ? 0 : -26
                Behavior on y { enabled: bookCard.bound; NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 180 } }
            }
            Rectangle { y: 318; width: parent.width; height: 7; color: root.rust; Rectangle { width: parent.width; height: 1; color: root.tan } }
            Chosen { x: favBook.x - 6; y: favBook.y - 6; width: favBook.width + 12; height: favBook.height + 8; on: bookCard.bound }
        }
        Column {
            id: bookSide
            x: bookCard.wide ? 300 : 36; y: 62; width: bookCard.width - x - 36; spacing: 0
            Display { objectName: "favourite.title"; width: parent.width; size: root.tip && root.tip.title.length > 30 ? 32 : 40; text: Lang.t(root.tip ? root.tip.title : "What is your favourite book?") }
            Item { width: 1; height: 8 }
            Text { textFormat: Text.PlainText; width: parent.width; wrapMode: Text.Wrap; font.family: root.sans; font.pixelSize: 14; lineHeight: 1.38; lineHeightMode: Text.ProportionalHeight; color: root.fog
                   text: Lang.t(root.tip ? (root.tip.author ? "by " + root.tip.author : "The list names no author") : "She looks for it in the lists of books this machine already has. What you write stays on this machine unless you leave a note or search a website for it. She forgets it when the app closes.") }
            Item { width: 1; height: 16; visible: !root.tip }
            Row {
                spacing: 8; visible: !root.tip
                Rectangle {
                    width: bookSide.width - askHer.width - 8; height: 40; color: "transparent"; border.color: bookField.activeFocus ? root.paper : root.outline
                    TextInput {
                        id: bookField
                        objectName: "favourite.field"
                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
                        verticalAlignment: TextInput.AlignVCenter; clip: true; maximumLength: root.requestMax
                        font.family: root.serif; font.pixelSize: 19; color: root.paper; selectionColor: root.moss; selectByMouse: true
                        onAccepted: { bookPause.stop(); root.tellBook(text) }
                        onTextChanged: bookPause.restart()
                        Keys.onEscapePressed: { focus = false; root.closeCard() }
                        // (written, and then nothing more: she answers that too)
                        Timer { id: bookPause; interval: 2500; onTriggered: if (bookCard.shown && !root.tip && root.wordsOf(bookField.text) && bookField.text.trim() !== root.bookSought) root.tellBook(bookField.text) }
                        Text { textFormat: Text.PlainText; anchors.fill: parent; verticalAlignment: Text.AlignVCenter; visible: !bookField.text; text: Lang.t(root.focusNow ? "A title, or a title and its author" : "Click here and write a title"); font: bookField.font; color: root.grey }
                    }
                }
                Btn { id: askHer; objectName: "favourite.ask"; height: 40; arrow: false; label: Lang.t("Ask her"); outlined: root.bookSought !== ""; onClicked: { root.tellBook(bookField.text); bookField.forceActiveFocus() } }
            }
            Item { width: 1; height: 20 }
            Rectangle { width: parent.width; height: 1; color: root.rule }
            Item { width: 1; height: 16 }
            Row { spacing: 8
                  Rectangle { width: 7; height: 7; anchors.verticalCenter: parent.verticalCenter; color: root.signal }
                  Label { text: Lang.t("Bagira"); size: 11; font.letterSpacing: 1.6; color: root.signal } }
            Item { width: 1; height: 6 }
            Item {                                                        // her words with the small line right under them; what is left of the card is air
                width: parent.width; height: Math.max(bookCard.least - 36 - 36 - 14 - bookSide.y - y, bookWords.implicitHeight)
                Column {
                    id: bookWords; width: parent.width
                    Display { objectName: "favourite.says"; width: parent.width; size: 25; lineHeight: 1.16; text: Lang.t(root.bookSaid || "Go on. I judge very quietly. Or ask me, and I will tell you what to read.") }
                    Item { width: 1; height: 8 }
                    Small { objectName: "favourite.where"; width: parent.width; color: root.grey
                            text: Lang.t((() => {
                                const n = root.mine.length + root.others.length, h = bookCard.hit
                                const tail = root.live ? "" : "  ·  sample lists: the room is running on its own"
                                if (h && h.author && root.bookFound.length > 1) return root.bookFound.slice(0, 3).map((b) => b.work.title || "Untitled").join("  ·  ") + (root.bookFound.length > 3 ? "  ·  and more" : "") + tail
                                if (h) return (h.work.title || "Untitled") + (h.work.author ? ", " + h.work.author : "") + "  ·  " + (bookCard.stands(h) ? "on Your Shelf" : "on the Parallel Shelf") + tail
                                if (bookCard.gap && root.tip) return "It has just left these shelves." + tail
                                if (bookCard.gap) return (root.live ? (n ? "Not among the " + (n === 1 ? "one book" : n + " books") + " this machine knows of. Share what you are free to share." : "No books are listed on this machine yet.") : "Not on the lists") + tail
                                return " "
                            })()) }
                }
            }
            Item { width: 1; height: 14 }
            Row {
                spacing: 8; width: parent.width; height: 36
                Btn { objectName: "favourite.show"; visible: !!bookCard.hit; label: Lang.t(bookCard.stands(bookCard.hit) ? "Show it on Your Shelf" : "Show it on the shelf")
                      onClicked: {
                          const h = bookCard.hit, said = root.bookSought
                          if (!h) return
                          const yours = bookCard.stands(h), at = yours ? mineScreen : othersScreen
                          root.panel = yours ? "mine" : "shelves"
                          if (h.author && root.bookFound.length > 1) at.look(h.work.author || said); else at.chosen = h.work
                      } }
                Btn { objectName: "favourite.add"; visible: bookCard.gap && !root.tip; label: Lang.t("Add it"); onClicked: { if (root.live) { root.panel = ""; root.shelf.openAdd() } else root.say("Inside Parallel Shelf this opens the form that adds a book.") } }
                Btn { objectName: "favourite.online"; visible: bookCard.gap && !root.tip; outlined: true; label: Lang.t("Look online"); onClicked: { const t = root.bookSought; root.pcTab = "books"; root.panel = "pc"; pcField.text = t } }
                Btn { objectName: "favourite.note"; visible: bookCard.gap; outlined: true; label: Lang.t("Leave a note"); onClicked: { const t = root.tip ? root.tip.title + (root.tip.author ? ", " + root.tip.author : "") : root.bookSought; root.panel = "requests"; ask.text = t } }
                Btn { objectName: "favourite.tip"; visible: !!root.tip || root.bookSought === ""; outlined: true; arrow: false; label: Lang.t(root.tip ? "Another one" : "Recommend me one"); onClicked: root.showTip(root.nextTip()) }
            }
        }
    }

    // The desk's computer, up close: a cream tube like the two on the desk, and on its glass the sources
    // the Shelf can fetch books from: Project Gutenberg, the Internet Archive and open papers. As on the wiki's computer,
    // the buttons and the search stand in a bar along the top; under it the list, and beside that how it works.
    Rectangle {
        id: pc
        objectName: "pc"
        readonly property bool shown: root.panel === "pc"
        readonly property bool wide: root.width >= 936
        readonly property bool low: height < 560         // a low glass: the source's name and description give their room to the list (the name stands lit in the bar, and How it works says the rest)
        readonly property int line: low ? 46 : 56        // a line of the list; with the height for it, its book stands before it
        // As many lines of the list as the glass has room for, two to six; its paging and a paper's own page are counted in.
        readonly property real listRoom: workView.height - (pcSays.y + pcSays.height + 8 + (pcFew.visible ? pcFew.height : 0)) - (root.pcLanding !== "" ? 56 : 0)
        readonly property int perPage: Math.max(2, Math.min(6, Math.floor((listRoom - (root.pcShown.length * line > listRoom ? 46 : 0)) / line)))
        readonly property int pages: Math.max(1, Math.ceil(root.pcShown.length / perPage))
        readonly property int page: Math.max(0, Math.min(root.pcPage, pages - 1))
        readonly property color glass: root.ink
        readonly property color dim: Qt.rgba(245 / 255, 245 / 255, 239 / 255, 0.14)
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -6
        width: Math.min(wide ? 1040 : 720, root.width - 36); height: Math.min(700, root.height - 110)
        radius: 26; border.color: root.grey                                  // the tube's case, lit from above
        gradient: Gradient { GradientStop { position: 0; color: root.paper } GradientStop { position: 0.10; color: root.fog } GradientStop { position: 1; color: Qt.tint(root.fog, root.thin(root.moss, 0.55)) } }
        Shade { round: 26 }
        visible: shown || opacity > 0.01
        opacity: shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
        transform: Translate { y: pc.shown ? 0 : 12; Behavior on y { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } } }
        onShownChanged: if (shown) Qt.callLater(function () { pcField.forceActiveFocus() })
        MouseArea { anchors.fill: parent }                                                      // a click on the computer is not a click on the room
        Rectangle { anchors.fill: parent; anchors.margins: 1; radius: 25; color: "transparent"; border.color: root.paper }
        Rectangle { x: 28; y: parent.height - 13; width: 46; height: 4; radius: 2; color: root.grey }
        Rectangle { x: parent.width - 44; y: parent.height - 14; width: 6; height: 6; radius: 3; color: root.signal }      // its lamp: on

        Rectangle {
            id: glass
            anchors.fill: parent; anchors.margins: 16; anchors.bottomMargin: 22
            radius: 14; color: pc.glass; border.color: root.slate; clip: true
            // the bar along the top: its name, the sources, the search, and the way out
            Item {
                id: pcBar
                readonly property bool free: !root.pcBusy && root.pcStage === ""      // (a book on its way: first that one)
                x: pc.wide ? 34 : 20; width: parent.width - 2 * x; height: pc.low ? 48 : 58
                Canvas { width: 20; height: 20; anchors.verticalCenter: parent.verticalCenter; onAvailableChanged: if (available) requestPaint(); onVisibleChanged: if (visible) requestPaint()       // an open book, one of the wiki's signs
                         onPaint: { const ctx = getContext("2d"); ctx.reset(); ctx.scale(width / 256, height / 256); ctx.path = wiki.signs.contents; ctx.fillStyle = String(root.signal); ctx.fill() } }
                Text { id: pcName; textFormat: Text.PlainText; x: 28; anchors.verticalCenter: parent.verticalCenter; text: Lang.t("Get books"); font.family: wiki.display; font.pixelSize: 21; font.letterSpacing: -0.4; color: root.paper }
                Row {
                    id: pcTabs
                    x: pcName.x + pcName.width + (pc.wide ? 22 : 10); height: parent.height; spacing: pc.wide ? 4 : 0
                    Repeater {
                        model: [["books", "Project Gutenberg", "Gutenberg"], ["archive", "Internet Archive", "Archive"], ["doi", "Papers", "Papers"]]
                        delegate: Rectangle {
                            id: src
                            required property var modelData
                            readonly property bool on: root.pcTab === modelData[0]
                            objectName: "pc.tab." + modelData[0]
                            anchors.verticalCenter: parent.verticalCenter
                            width: srcWord.implicitWidth + 20; height: 32; opacity: on || pcBar.free ? 1 : 0.4
                            color: on ? root.thin(root.signal, 0.10) : srcHover.hovered ? root.thin(root.paper, 0.05) : "transparent"; border.color: on ? root.signal : "transparent"
                            Text { id: srcWord; textFormat: Text.PlainText; anchors.centerIn: parent; text: Lang.t(src.modelData[pc.wide ? 1 : 2]); font.family: root.sans; font.pixelSize: 14; color: src.on || srcHover.hovered ? root.paper : root.fog }
                            HoverHandler { id: srcHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: if (!root.pcBusy && root.pcStage !== "ready") { root.pcTab = src.modelData[0]; root.pcStatus = ""; root.pcLanding = ""; root.pcPage = 0; pcField.forceActiveFocus() } }
                        }
                    }
                }
                Rectangle {
                    x: pcTabs.x + pcTabs.width + 14; anchors.verticalCenter: parent.verticalCenter; width: pcGo.x - 8 - x; height: 34; opacity: pcBar.free || root.pcLooking ? 1 : 0.4
                    color: "transparent"; border.color: pcField.activeFocus ? root.paper : root.outline
                    TextInput {
                        id: pcField
                        objectName: "pc.search"
                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 10
                        verticalAlignment: TextInput.AlignVCenter; clip: true
                        font.family: root.sans; font.pixelSize: 14; color: root.paper; selectionColor: root.moss; selectByMouse: true
                        onAccepted: pcBar.look()
                        onTextChanged: if (text === "" && root.pcFrom !== "" && !root.pcBusy) { root.pcFrom = ""; root.pcStatus = ""; root.pcLanding = ""; root.pcPage = 0 }      // (emptied: the search is forgotten, and the ones to start with come back)
                        Keys.onEscapePressed: { focus = false; root.closeCard() }
                        Text { textFormat: Text.PlainText; anchors.fill: parent; verticalAlignment: Text.AlignVCenter; visible: !pcField.text; elide: Text.ElideRight
                               text: Lang.t(root.pcSrc.ask); font: pcField.font; color: root.grey }
                    }
                }
                function look() { if (root.pcStage === "") root.pcSearch(pcField.text) }
                Btn { id: pcGo; objectName: "pc.searchButton"; anchors.right: pcShut.left; anchors.rightMargin: pc.wide ? 22 : 12; anchors.verticalCenter: parent.verticalCenter; height: 34; label: Lang.t("Search"); arrow: false; opacity: pcBar.free ? 1 : 0.4; onClicked: { pcBar.look(); pcField.forceActiveFocus() } }
                CardClose {
                    id: pcShut
                    objectName: "pc.close"
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    onClosed: root.shut()
                }
            }
            Rectangle { y: pcBar.height; width: parent.width; height: 1; color: pc.dim }

            // how it works, down the right
            Column {
                id: rail
                property int step: -1           // the one laid open
                Connections { target: root; function onPcTabChanged() { rail.step = -1 } }
                x: parent.width - width - pcBar.x; y: pcBar.height + (pc.low ? 14 : 26); width: pc.wide ? 262 : 206; spacing: 6
                Label { text: Lang.t("How it works"); color: root.grey; size: 11; bottomPadding: 4 }
                Scroll {
                id: railSteps
                width: rail.width + gutter; height: Math.max(40, Math.min(contentHeight, glass.height - rail.y - y - 24)); contentHeight: railStepsCol.implicitHeight
                Column {
                id: railStepsCol
                width: rail.width; spacing: 0
                Repeater {
                    model: root.pcSrc.steps
                    delegate: Fold { required property var modelData; required property int index; n: index + 1; head: modelData[0]; body: modelData[1]; open: rail.step === index; onTurned: rail.step = open ? -1 : index }
                }
                }
                }
            }
            Rectangle { x: rail.x - 22; y: rail.y; width: 1; height: parent.height - y - 24; color: pc.dim }

            // the work
            Item {
                id: work
                x: pcBar.x; y: rail.y - (pc.low ? 0 : 6); width: rail.x - 44 - x; height: parent.height - y - 24

                Scroll {                                          // a page taller than the glass scrolls; the line at the foot stays
                id: workView
                width: work.width + gutter; height: work.height - (workNote.text !== "" ? workNote.height + 10 : 0) - (pcActs.visible && pcActs.height > 0 ? pcActs.height + 12 : 0)
                contentHeight: root.pcStage !== "" ? pgStage.implicitHeight : pgBooks.implicitHeight
                // --- a source: its search, what it found and, until then, a few to start with ---
                Column {
                    id: pgBooks
                    visible: root.pcStage === ""
                    width: work.width; spacing: 0
                    Display { objectName: "pc.name"; visible: !pc.low; width: parent.width; size: 42; text: Lang.t(root.pcSrc.name) }
                    Item { visible: !pc.low; width: 1; height: 8 }
                    Text { textFormat: Text.PlainText; objectName: "pc.about"; visible: !pc.low; width: parent.width; wrapMode: Text.Wrap; font.family: root.sans; font.pixelSize: 14; lineHeight: 1.38; lineHeightMode: Text.ProportionalHeight; color: root.fog
                           text: Lang.t(root.pcSrc.about) }
                    Item { visible: !pc.low; width: 1; height: 12 }
                    Text { id: pcSays; textFormat: Text.PlainText; objectName: "pc.status"; width: parent.width; wrapMode: Text.Wrap; text: Lang.t(root.pcStatus || (root.pcMine ? "" : root.pcSrc.hint))
                           font.family: root.mono; font.pixelSize: 11; color: root.pcStatus ? root.paper : root.grey }
                    Item { width: 1; height: 8 }
                    Label { id: pcFew; objectName: "pc.picks"; visible: !root.pcMine; text: Lang.t("Recommended  ·  to start with"); color: root.signal; size: 11; topPadding: 6; bottomPadding: 8 }
                    Repeater {
                        model: root.pcShown.slice(pc.page * pc.perPage, pc.page * pc.perPage + pc.perPage)
                        delegate: Item {
                            id: hit
                            required property var modelData
                            required property int index
                            objectName: "pc.row." + index
                            width: work.width; height: pc.line
                            readonly property int inset: pc.low ? 0 : 44
                            Rectangle { width: parent.width; height: 1; color: pc.dim }
                            Rectangle { anchors.fill: parent; color: root.paper; opacity: hitHover.hovered ? 0.05 : 0 }
                            Bound { visible: !pc.low; y: 8; width: 28; height: 40; lit: true; letter: 8; cloth: othersScreen.clothOf({ title: String(hit.modelData.title || "") }) }
                            Text { x: hit.inset; y: pc.low ? 7 : 11; width: parent.width - 96 - x; elide: Text.ElideRight; textFormat: Text.PlainText; text: hit.modelData.title; font.family: root.sans; font.pixelSize: 14; color: root.paper }
                            Text { x: hit.inset; y: pc.low ? 27 : 32; width: parent.width - 96 - x; elide: Text.ElideRight; textFormat: Text.PlainText; font.family: root.mono; font.pixelSize: 11; color: root.grey
                                   text: Lang.t([hit.modelData.authors, hit.modelData.language, hit.modelData.issued ? "on Gutenberg since " + String(hit.modelData.issued).slice(0, 4) : hit.modelData.year > 0 ? String(hit.modelData.year) : ""].filter((t) => !!t).join("  ·  ")) }
                            Label { anchors.right: parent.right; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter; text: Lang.t("Get it  →"); color: hitHover.hovered ? root.signal : root.paper; size: 11 }
                            HoverHandler { id: hitHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: root.pcGet(root.pcShown[pc.page * pc.perPage + hit.index]) }      // (the line itself: what the list hands its rows is a copy, and its lists are no Arrays)
                        }
                    }
                    Item { width: 1; height: 8; visible: pc.pages > 1 }
                    Row {
                        visible: pc.pages > 1; spacing: 8
                        Btn { objectName: "pc.earlier"; outlined: true; arrow: false; label: "←"; opacity: pc.page > 0 ? 1 : 0.35; onClicked: if (pc.page > 0) root.pcPage = pc.page - 1 }
                        // a number for every page; where they are many, the ones about the page you are on
                        Repeater {
                            readonly property int most: pc.wide ? 7 : 4
                            readonly property int from: Math.max(0, Math.min(pc.page - Math.floor(most / 2), pc.pages - most))
                            model: Array.from({ length: Math.min(most, pc.pages) }, (x, i) => from + i)
                            Rectangle {
                                required property int modelData
                                readonly property bool on: modelData === pc.page
                                objectName: "pc.page." + (modelData + 1)
                                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                width: 30; height: 30; color: on ? root.signal : pageHover.hovered ? root.thin(root.paper, 0.10) : "transparent"; border.color: on ? root.signal : root.outline
                                Text { textFormat: Text.PlainText; anchors.centerIn: parent; text: String(parent.modelData + 1); font.family: root.mono; font.pixelSize: 12; font.weight: root.labelWeight; color: parent.on ? root.ink : root.paper }
                                HoverHandler { id: pageHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: root.pcPage = parent.modelData }
                            }
                        }
                        Btn { objectName: "pc.more"; outlined: true; arrow: false; label: "→"; opacity: pc.page + 1 < pc.pages ? 1 : 0.35; onClicked: if (pc.page + 1 < pc.pages) root.pcPage = pc.page + 1 }
                        Text { textFormat: Text.PlainText; objectName: "pc.paging"; anchors.verticalCenter: parent.verticalCenter; text: Lang.t("  " + (pc.page * pc.perPage + 1) + " to " + Math.min(root.pcShown.length, (pc.page + 1) * pc.perPage) + " of " + root.pcShown.length)
                               font.family: root.mono; font.pixelSize: 11; color: root.grey }
                    }
                    Item { width: 1; height: 12; visible: root.pcLanding !== "" }
                    Text { textFormat: Text.PlainText; visible: root.pcLanding !== ""; text: Lang.t("The paper's own page, to open in a browser:"); font.family: root.mono; font.pixelSize: 11; color: root.grey }
                    TextInput { objectName: "pc.landing"; visible: root.pcLanding !== ""; width: parent.width; readOnly: true; selectByMouse: true; clip: true; wrapMode: TextInput.WrapAnywhere
                                text: root.pcLanding; font.family: root.mono; font.pixelSize: 12; color: root.paper; selectionColor: root.moss }
                }

                // --- a book on its way, fetched, or on the shelf ---
                Column {
                    id: pgStage
                    visible: root.pcStage !== ""
                    width: work.width; spacing: 0
                    Label { color: root.signal
                            text: Lang.t(root.pcStage === "fetching" ? "Step 2 of 3  ·  fetching" : root.pcStage === "ready" ? "Step 3 of 3  ·  fetched and checked" : root.pcStage === "sharing" ? "Step 3 of 3  ·  going onto Your Shelf" : "Done") }
                    Item { width: 1; height: 10 }
                    Display { width: parent.width; size: 30; maximumLineCount: 2; elide: Text.ElideRight; textFormat: Text.PlainText
                              text: Lang.t(root.pcStage === "done" ? "On Your Shelf" : root.pcStage === "ready" ? "Put it on Your Shelf" : root.pcStage === "sharing" ? "Putting it on Your Shelf" : "Fetching") }
                    Item { width: 1; height: 12 }
                    Text { objectName: "pc.stageStatus"; width: parent.width; wrapMode: Text.Wrap; textFormat: Text.PlainText; font.family: root.sans; font.pixelSize: 14; lineHeight: 1.38; lineHeightMode: Text.ProportionalHeight; color: root.fog
                           text: Lang.t(root.pcStage === "done" ? "“" + root.pcDone + "” is on Your Shelf, in the left-hand bookcase. " + root.pcStatus
                               : root.pcStage === "ready" ? (root.pcStatus || "Check the title and the author: this is how other readers will see it.")
                               : root.pcStatus) }
                    Item { width: 1; height: 16 }
                    Bar { visible: root.pcStage === "fetching" || root.pcStage === "sharing"; width: parent.width
                          value: !root.lib ? 0 : root.pcStage === "sharing" ? (root.lib.shareProgress || 0) : (root.lib.chainFetchProgress || 0) }
                    Column {
                        visible: root.pcStage === "ready"; width: parent.width; spacing: 8
                        Label { text: Lang.t("Title"); color: root.grey; size: 11 }
                        Rectangle { width: parent.width; height: 38; color: "transparent"; border.color: pcTitle.activeFocus ? root.paper : root.outline
                            TextInput { id: pcTitle; objectName: "pc.title"; anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; verticalAlignment: TextInput.AlignVCenter; clip: true; maximumLength: 80
                                        font.family: root.sans; font.pixelSize: 15; color: root.paper; selectionColor: root.moss; selectByMouse: true
                                        Keys.onEscapePressed: { focus = false; root.closeCard() } } }
                        Label { text: Lang.t("Author"); color: root.grey; size: 11; topPadding: 4 }
                        Rectangle { width: parent.width; height: 38; color: "transparent"; border.color: pcAuthor.activeFocus ? root.paper : root.outline
                            TextInput { id: pcAuthor; objectName: "pc.author"; anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; verticalAlignment: TextInput.AlignVCenter; clip: true; maximumLength: 80
                                        font.family: root.sans; font.pixelSize: 15; color: root.paper; selectionColor: root.moss; selectByMouse: true
                                        Keys.onEscapePressed: { focus = false; root.closeCard() } } }
                        Text { textFormat: Text.PlainText; width: parent.width; elide: Text.ElideMiddle; font.family: root.mono; font.pixelSize: 11; color: root.grey; topPadding: 4
                               text: Lang.t(root.pcFile ? [String(root.pcFile.path).split("/").pop(), root.sizeOf(root.pcFile.size), "from " + root.pcFile.source].filter((t) => !!t).join("  ·  ") : "") }
                    }
                    Label { visible: pcBeginning.visible; text: Lang.t("How it begins"); color: root.grey; size: 11; topPadding: 14; bottomPadding: 6 }
                    Text { id: pcBeginning; objectName: "pc.begins"; visible: root.pcStage === "ready" && root.pcBegins !== ""; width: parent.width; textFormat: Text.PlainText; wrapMode: Text.Wrap; text: root.pcBegins
                           font.family: root.serif; font.pixelSize: 16; lineHeight: 1.4; lineHeightMode: Text.ProportionalHeight; color: root.paper }
                    Item { width: 1; height: 12 }
                    Small { objectName: "pc.rights"; width: parent.width; visible: root.pcStage === "ready"; color: root.grey; text: Lang.t(root.rightsLine) }
                    Item { width: 1; height: 12 }
                }

                }
                // What to do with it stays at the foot of the glass, over the line there, however low the glass is: it never scrolls out of sight.
                Row {
                    id: pcActs
                    visible: root.pcStage !== ""; spacing: 8
                    anchors.bottom: workNote.text !== "" ? workNote.top : parent.bottom; anchors.bottomMargin: workNote.text !== "" ? 10 : 0
                    Btn { objectName: "pc.share"; visible: root.pcStage === "ready"; label: Lang.t("Put it on Your Shelf"); arrow: false; onClicked: root.pcShare(pcTitle.text, pcAuthor.text) }
                    Btn { objectName: "pc.drop"; visible: root.pcStage === "ready" || root.pcStage === "fetching"; outlined: true; arrow: false; label: Lang.t(root.pcStage === "fetching" ? "Stop" : "Discard it"); onClicked: root.pcDrop() }
                    Btn { objectName: "pc.read"; visible: root.pcStage === "done"; label: Lang.t("Read it")
                          onClicked: { const t = root.pcDone; const w = root.mine.find((b) => b && b.title === t); root.pcAgain(); if (w) root.openSeated(w) } }
                    Btn { objectName: "pc.again"; visible: root.pcStage === "done"; outlined: true; label: Lang.t("Find another"); arrow: false; onClicked: { root.pcAgain(); pcField.forceActiveFocus() } }
                }
                Text { textFormat: Text.PlainText; id: workNote; objectName: "pc.note"; anchors.bottom: parent.bottom; width: parent.width; wrapMode: Text.Wrap; font.family: root.mono; font.pixelSize: 11
                       // a scan about to go on the shelf: what to check stands here, where it costs the page no room and never scrolls away
                       readonly property bool scan: root.pcStage === "ready" && !!root.pcFile && root.pcFile.source === "Internet Archive"
                       color: scan ? root.paper : root.grey
                       text: Lang.t(scan ? "The Archive's year can be wrong: share this only if you know it was first published in " + root.pcOldest + " or earlier."
                                    + (/\.epub$/i.test(root.pcFile.path) ? " Its text was read by machine, so small slips happen." : "")
                           : root.pcSrc.note) }
            }
        }
    }

    // The studio. No card: the sheet stands in the room, on a bench along the foot of the window, and everything has its
    // place by how often the hand goes there. On the bench the tools, and beside them what the tool in your hand can be
    // set to; along its front, one line that says what to do. Left of the sheet the kinds of what you hold (brushes,
    // shapes, letters), right of it the paints. Over the sheet what belongs to the sheet: undo, the helpers, the paper,
    // how near you look. What is in your hand lies on a slip of your own paper, drawn as it will come out.
    Rectangle {
        id: studio
        z: 2                                                        // (over the room's name and the status line)
        objectName: "studio"
        readonly property bool shown: root.panel === "studio"
        property bool turned: false                                 // your pictures stand open over the left of the sheet
        property bool turnedHere: false                             // and you opened them from the bench: Esc puts them back
        property bool large: false                                  // the sheet as large as the window lets it be, the palettes put away
        property string open: ""                                    // the drawer that is open: "colours", "helpers", "paper"; large also "kinds", "paints"; or none
        property int handWas: 0                                     // the tool before the one that takes a colour or fills
        property int shapeWas: 5                                    // the shape used last
        property int brushWas: 0                                    // and the brush
        readonly property bool shaping: Paint.isShape(root.easelTool) || root.easelTool === Paint.CURVE || root.easelTool === Paint.CUT
        property bool begun: false                                  // something was drawn since the room opened: no first hint any more
        readonly property color dim: Qt.rgba(245 / 255, 245 / 255, 239 / 255, 0.14)
        readonly property color wash: Qt.rgba(245 / 255, 245 / 255, 239 / 255, 0.09)
        readonly property color line: Qt.tint(root.ink, Qt.rgba(245 / 255, 245 / 255, 239 / 255, 0.20))      // round a button: solid, so that two on top of one another are still one line
        readonly property bool wide: root.width >= 1200
        readonly property color clear: Qt.tint(root.fog, root.thin(root.paper, 0.62))         // what is written on the card: nearly as white as what is lit
        readonly property bool low: parent.height < 620
        readonly property bool darkPaper: root.easelPaper === "1" || root.easelPaper === "6" || root.easelPaper === "a"
        readonly property color paperTone: Paint.colourOf(Paint.ERASER, root.easelPaper)
        readonly property var tokens: ({ ink: String(root.ink), paper: String(root.paper), fog: String(root.fog), grey: String(root.grey), moss: String(root.moss), slate: String(root.slate),
                                         steel: String(root.steel), tan: String(root.tan), rust: String(root.rust), plum: String(root.plum) })
        readonly property var onWood: Object.assign({}, tokens, { slate: "rgba(245,245,239,0.20)", grey: String(root.fog), moss: "rgba(245,245,239,0.26)" })           // (the tracks on the bench)
        // Edges lie on whole dots of the screen: `whole` is how many units of this window make a whole number of dots.
        readonly property int whole: { const d = Screen.devicePixelRatio || 1; for (let i = 1; i < 5; i++) if (Math.abs(i * d - Math.round(i * d)) < 0.01) return i; return 1 }
        function down(v) { return Math.floor(v / whole) * whole }
        function near(v) { return Math.round(v / whole) * whole }

        // --- the measures. The sheet takes the height there is; the palettes take what it leaves at its sides, and only when that
        // is less than they need does the sheet give way.
        // One card, like every other in the room: as wide as the sheet and the two columns beside it need, and the window has.
        readonly property real rim: large ? 0 : wide ? 16 : 8        // the room is seen round it
        width: large ? parent.width : near(Math.min(parent.width - 2 * rim, (parent.height - 2 * rim - stripH - foot - below) * shape + 2 * (airIn + broad + airOut)))
        height: large ? parent.height : near(Math.min(parent.height - 2 * rim, stripH + foot + below + (width - 2 * (airOut + slim + airIn)) / shape))
        x: near((parent.width - width) / 2); y: near((parent.height - height) / 2)
        readonly property real below: large ? 6 : low ? 8 : 12       // from the sheet to the tools
        readonly property real ledge: 1                              // the bench: the line over it,
        readonly property real benchH: low ? 42 : 52                 // the tools,
        readonly property real lipH: low ? 21 : 26                   // and under them the line that says what to do
        readonly property real foot: ledge + benchH + lipH
        readonly property real stripH: low ? 40 : 48                 // over the sheet
        readonly property real airOut: wide ? 28 : 12                // from the window's edge to a palette
        readonly property real airIn: low ? 11 : 16                  // from a palette to the sheet
        readonly property real slim: 110                             // a palette's width: this at least,
        readonly property real broad: 136                            // this at most
        readonly property real paletteWidth: Math.round(Math.max(slim, Math.min(broad, (width - sheetBox.width) / 2 - airIn - airOut)))
        // Large, what stands over the sheet stands beside it, if the sheet gains by it.
        readonly property real shape: Paint.W / Paint.H
        readonly property bool beside: large && Math.min(width - 2 * 58, (height - foot - 12) * shape) >= Math.min(width - 16, (height - foot - stripH) * shape)
        readonly property real sheetLeft: easel.x + sheetBox.x
        readonly property real sheetRight: sheetLeft + sheetBox.width
        readonly property real sheetTop: easel.y + sheetBox.y
        readonly property real benchLeft: large ? Math.max(12, sheetLeft - airIn - broad) : sheetLeft - airIn - paletteWidth                // what lies on the bench keeps to the sheet,
        readonly property real benchRight: large ? Math.min(width - 12, sheetRight + airIn + 184) : sheetRight + airIn + paletteWidth       // however wide the window

        // What a canvas holds and what the graphics chip shows of it can differ: a texture may be lost when a surface has just
        // been made, and then it is black until the canvas is painted again. So nothing here waits for a canvas to show the
        // paper, and each canvas is painted again a moment after it comes into view, and twice more within a second.
        property int fresh: 0
        function renew() { renewing.step = 0; renewing.interval = 50; renewing.restart() }
        Timer { id: renewing; property int step: 0; onTriggered: { studio.fresh++; if (++step < 3 && studio.shown) { interval = step === 1 ? 200 : 750; restart() } } }
        property string tip: ""                                     // said for a few seconds when something is switched on or off
        function say(t) { tip = t; tipOff.restart() }
        Timer { id: tipOff; interval: 7000; onTriggered: studio.tip = "" }
        color: root.ink; border.color: large ? "transparent" : root.outline
        visible: shown || opacity > 0.01
        opacity: shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
        transform: Translate { y: studio.shown ? 0 : 12; Behavior on y { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } } }
        onOpenChanged: if (open) renew()
        onTurnedChanged: renew()
        onLargeChanged: renew()
        onShownChanged: { open = ""; over = null; turnedHere = false; if (shown) renew(); if (!shown) { root.easelDrop(); seenLater.stop(); root.easelSeen = root.easelArt } }
        Rectangle { z: -2; visible: !studio.large; x: -studio.x; y: -studio.y - 12; width: studio.parent.width; height: studio.parent.height + 24; color: root.thin(root.night, 0.72) }      // the room behind it, out of the light
        MouseArea { x: -studio.x; y: -studio.y; width: studio.parent.width; height: studio.parent.height; onPressed: studio.open = ""; onWheel: (w) => { w.accepted = true } }
        Shade { visible: !studio.large; z: -1 }
        Lamplit { visible: !studio.large }
        Connections {
            target: root
            function onEaselToolChanged() {
                const t = Paint.familyOf(root.easelTool)
                if (root.easelTool < Paint.BUCKET) studio.handWas = root.easelTool
                if (Paint.isShape(root.easelTool) || root.easelTool === Paint.CURVE) studio.shapeWas = t
                if (Paint.isHand(root.easelTool) && root.easelTool !== Paint.CUT) studio.brushWas = root.easelTool
            }
            function onEaselAnyChanged() { studio.follow() }
            function onEaselColourChanged() { studio.follow() }
        }

        // --- the colour as hue, how full and how light, for the field and the strip
        property real hue: 0
        property real full: 0
        property real light: 0
        property bool mixing: false
        function follow() { if (mixing) return; const q = Paint.hsvOf(root.easelInk); if (q[1] > 0.001 && q[2] > 0.001) hue = q[0]; full = q[1]; light = q[2] }
        function mix() { mixing = true; root.easelMix(Paint.ofHsv(hue, full, light)); mixing = false }
        Component.onCompleted: follow()

        // --- the letters
        // B brush, N brush pen, P pencil, I ink pen, M marker, C chalk, W watercolour, A airbrush, S spray, G glow, E eraser, F fill,
        // K take a colour, O cut-out, T words, L line, R box, V round, U the shapes, H the helpers; [ ] narrower, wider; X mirror, D steady hand; - + 0 zoom
        readonly property var keys: ({ b: 0, n: Paint.PEN, p: Paint.PENCIL, i: 2, m: 1, c: Paint.CHALK, w: Paint.WATER, a: Paint.AIR, s: 3, g: Paint.GLOW, o: Paint.CUT, t: Paint.WORDS, l: 4, r: 5, v: 6, f: Paint.BUCKET, k: Paint.DROPPER })
        function keyOf(tool) { for (const k in keys) if (keys[k] === tool) return k.toUpperCase(); return "" }
        function key(e) {
            const t = (e.text || "").toLowerCase(), hold = (e.modifiers & (Qt.ControlModifier | Qt.MetaModifier)) !== 0
            if (hold && (e.key === Qt.Key_Z || t === "z" || t === "\u001a")) { if (e.modifiers & Qt.ShiftModifier) root.easelRedo(); else root.easelUndo(); return true }
            if (hold && (e.key === Qt.Key_Y || t === "y" || t === "\u0019")) { root.easelRedo(); return true }
            if (hold || (e.modifiers & Qt.AltModifier)) return false
            if (e.key === Qt.Key_BracketLeft || t === "[") { widen(-1); return true }
            if (e.key === Qt.Key_BracketRight || t === "]") { widen(1); return true }
            if (t === "-" || t === "_") { easel.zoomTo(easel.zoom / 1.5); return true }
            if (t === "+" || t === "=") { easel.zoomTo(easel.zoom * 1.5); return true }
            if (t === "0") { easel.zoomTo(1); return true }
            if (e.isAutoRepeat) return t.length === 1 && t >= "a" && t <= "z"
            const k = t.length === 1 && t >= "a" && t <= "z" ? t : e.key >= Qt.Key_A && e.key <= Qt.Key_Z ? String.fromCharCode(97 + e.key - Qt.Key_A) : ""
            if (!k) return false
            if (keys[k] !== undefined) { open = ""; root.easelPick(keys[k]) }
            else if (k === "e") root.easelErasing = !root.easelErasing
            else if (k === "u") { open = ""; root.easelPick(shapeWas) }
            else if (k === "h") draw("helpers")
            else if (k === "x") mirrorTo((root.easelMirror + 1) % 5)
            else if (k === "d") steady()
            return true
        }
        function draw(which) { open = open === which ? "" : which }          // a drawer, out and in
        // Esc: first the stroke in hand, then what is open over the sheet, then the words, the pictures, the whole window; false: the studio itself
        function backOut() {
            if (root.easelLive.length) { root.easelDrop(); return true }
            if (open) { open = ""; return true }
            if (words.activeFocus) { root.forceActiveFocus(); return true }
            if (turned && turnedHere) { turned = false; return true }
            if (large) { large = false; return true }
            return false
        }
        readonly property real widthMin: root.easelWith === Paint.WORDS ? 16 : 1
        readonly property real widthMax: root.easelWith === Paint.WORDS ? 320 : 240
        function widen(by) { const b = root.easelBreadth, d = b < 10 ? 1 : b < 30 ? 2 : b < 80 ? 5 : 10; root.easelBreadth = Math.max(widthMin, Math.min(widthMax, Math.round(b + by * d))) }
        function mirrorTo(n) {
            root.easelMirror = n
            say(["Mirror off.", "Mirror: what you draw on one side appears on the other.", "Mirror: what you draw appears in all four quarters of the sheet.",
                 "Six turns: what you draw goes round the middle of the sheet six times, as in a kaleidoscope.", "Eight turns: what you draw goes round the middle of the sheet eight times, as in a kaleidoscope."][n])
        }
        function steady() { root.easelSteady = !root.easelSteady; say(root.easelSteady ? "Steady hand: the brush follows a little behind, and a shaking hand does not show." : "Steady hand off.") }

        // --- looking at the picture as dots: for filling an area and for taking a colour
        // (a picture's dots are read at the screen's own density; `per` finds out how many there are to a unit of the canvas)
        function look(art) {
            const ctx = probe.getContext("2d"); if (!ctx) return null
            ctx.clearRect(0, 0, probe.width, probe.height); ctx.fillStyle = "#FF0000"; ctx.fillRect(100, 0, 50, 4)
            const row = ctx.getImageData(0, 0, probe.width * 4, 1); if (!row) return null
            let per = 0; for (let i = 0; i < row.width; i++) if (row.data[i * 4 + 3] > 127) { per = i / 100; break }
            if (!per) return null
            const w = Math.round(742 / per), h = Math.round(w * Paint.H / Paint.W)
            Paint.draw(ctx, w, h, art, true)
            const got = ctx.getImageData(0, 0, Math.floor(w * per), Math.floor(h * per)); if (!got) return null
            return { data: got.data, w: got.width, h: got.height, k: w * per / Paint.W }
        }
        function colourAt(x, y) {
            const at = look(root.easelArt)
            return at ? dotAt(at, x, y) : ""
        }
        function dotAt(at, x, y) {
            const i = (Math.min(at.h - 1, Math.floor(y * at.k)) * at.w + Math.min(at.w - 1, Math.floor(x * at.k))) * 4
            return Paint.hexOf(at.data[i], at.data[i + 1], at.data[i + 2])
        }
        Canvas { id: probe; width: 742; height: 501; visible: false; onPaint: {} }
        // How many times larger one canvas has to be asked for to be drawn into another at its own size. It should be 1, but
        // on a dense screen Qt draws it smaller (half as large at 2x), so it is measured, once for each screen. 0: not known.
        readonly property real density: Screen.devicePixelRatio
        property real copyBy: 0
        onDensityChanged: { copyBy = 0; stamp.requestPaint(); kept.drawn = ""; sheet.afresh() }
        function copySize() {
            if (copyBy > 0) return copyBy
            const ctx = probe.getContext("2d"); if (!ctx || !stamp.available) return 0
            const reach = () => { const row = ctx.getImageData(0, 0, 600, 1); let n = 0; while (row && n < row.width && row.data[n * 4 + 3] > 127) n++; return n }
            ctx.clearRect(0, 0, probe.width, probe.height); ctx.fillStyle = "#FF0000"; ctx.fillRect(0, 0, 240, 4); const asked = reach()
            ctx.clearRect(0, 0, probe.width, probe.height); ctx.drawImage(stamp, 0, 0, 240, 4); const came = reach()
            if (asked > 0 && came > 0) copyBy = Math.round(asked / came * 100) / 100
            return copyBy
        }
        Canvas { id: stamp; width: 240; height: 4; visible: false; onAvailableChanged: if (available) requestPaint(); onPaint: { const ctx = getContext("2d"); ctx.fillStyle = "#FF0000"; ctx.fillRect(0, 0, width, height) } }

        // --- what a button is called, beside it while the pointer is on it
        property var over: null                                     // { item, name, key }
        function named(item, name, key, on) { if (on) over = { item: item, name: name, key: key || "" }; else if (over && over.item === item) over = null }

        // --- the bench, at the foot of the card: the tools, and the line under them
        Item {
            id: bench
            objectName: "studio.bench"
            y: studio.height - height; width: studio.width; height: studio.foot
            MouseArea { anchors.fill: parent; onPressed: studio.open = ""; onWheel: (w) => { w.accepted = true } }
            Rectangle { x: 1; width: parent.width - 2; height: parent.height - 1; color: root.thin(root.night, 0.30) }
            Rectangle { width: parent.width; height: 1; color: studio.line }
            Rectangle { y: studio.ledge + studio.benchH; width: parent.width; height: 1; color: studio.dim }
        }
        component BarTool: Item {
            id: tool
            property string mark: ""
            property int shape: -1
            property string words: ""
            property string key: ""
            property bool on: false
            property bool aside: false                               // on, and put aside for now: white, not yellow, so that one thing on the bench is yellow
            property bool brief: false                               // the mark alone
            property string count: ""
            readonly property color tone: on && !aside ? root.signal : on || toolHere.hovered ? root.paper : studio.clear
            signal tapped()
            width: brief ? 38 : toolWord.x + toolWord.implicitWidth + (toolCount.visible ? toolCount.implicitWidth + 7 : 0) + 11; height: studio.benchH
            Rectangle { y: 1; width: parent.width; height: parent.height - 1; color: tool.on ? root.night : root.paper; opacity: tool.on ? (tool.aside ? 0.30 : 0.55) : toolHere.hovered ? 0.07 : 0; Behavior on opacity { NumberAnimation { duration: 120 } } }
            Rectangle { width: parent.width; height: 3; color: tool.aside ? root.fog : root.signal; opacity: tool.aside ? 0.5 : 1; visible: tool.on }
            Canvas {
                x: tool.brief ? (parent.width - width) / 2 : 10; width: tool.shape >= 0 ? 26 : 20; height: 20; anchors.verticalCenter: parent.verticalCenter
                readonly property string all: [tool.mark, tool.shape, tool.tone, root.faceRev, studio.fresh].join()
                onAllChanged: requestPaint()
                onAvailableChanged: if (available) requestPaint()
                onPaint: { const ctx = getContext("2d"); if (tool.shape >= 0) Paint.icon(ctx, width, height, Paint.shapeOf(tool.shape, false), tool.on && !tool.aside ? "2" : "1", false); else Paint.sign(ctx, width, height, tool.mark, String(tool.tone)) }
            }
            Text { id: toolWord; textFormat: Text.PlainText; visible: !tool.brief; x: tool.shape >= 0 ? 39 : 36; anchors.verticalCenter: parent.verticalCenter; font.family: root.sans; font.pixelSize: 13; text: Lang.t(tool.words); color: tool.tone }
            Label { id: toolCount; visible: text !== ""; x: toolWord.x + toolWord.implicitWidth + 7; anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: 1; size: 10; text: tool.count; color: tool.tone; opacity: 0.8 }
            HoverHandler { id: toolHere; cursorShape: Qt.PointingHandCursor; onHoveredChanged: studio.named(tool, tool.brief ? tool.words : "", tool.key, hovered) }
            TapHandler { onTapped: { root.forceActiveFocus(); tool.tapped() } }
        }
        component BarLine: Item { property bool flat: false; width: flat ? 30 : studio.wide ? 17 : 9; height: flat ? 9 : 28; Rectangle { anchors.centerIn: parent; width: parent.flat ? 18 : 1; height: parent.flat ? 1 : 18; color: Qt.rgba(245 / 255, 245 / 255, 239 / 255, 0.24) } }
        // the tools. Large, one that has kinds also opens them.
        function take(tool) { const again = open === "kinds" && !root.easelErasing && root.easelTool === tool; root.easelPick(tool); open = large && !again ? "kinds" : "" }
        BarTool {
            id: pictureSide
            objectName: "studio.turn"
            z: 3                                                        // (over the shade of the pictures standing open)
            x: studio.benchLeft; y: bench.y + studio.ledge; mark: "pictures"; words: Lang.t("Pictures"); count: studio.wide && root.pictures.length ? String(root.pictures.length) : ""; on: studio.turned
            onTapped: { studio.open = ""; studio.turnedHere = true; studio.turned = !studio.turned }
        }
        Row {
            id: kit
            readonly property bool brief: studio.benchRight - studio.benchLeft < (studio.large ? 1000 : 940)      // a short bench: the marks alone, and what the tool is set to keeps its room
            y: bench.y + studio.ledge; z: 3
            x: Math.round(Math.max(pictureSide.x + pictureSide.width + 10, Math.min(studio.sheetLeft, hangIt.x - 16 - 220 - 16 - width)))
            BarTool { objectName: "studio.draw"; brief: kit.brief; aside: studio.turned; mark: "draw"; words: Lang.t("Draw"); key: studio.keyOf(studio.brushWas); on: !root.easelErasing && Paint.isHand(root.easelTool) && root.easelTool !== Paint.CUT; onTapped: studio.take(studio.brushWas) }
            BarTool { objectName: "studio.eraser"; brief: kit.brief; aside: studio.turned; mark: "erase"; words: Lang.t("Erase"); key: "E"; on: root.easelErasing; onTapped: { studio.open = ""; root.easelErasing = !root.easelErasing } }
            BarTool { objectName: "studio.tool.90"; brief: kit.brief; aside: studio.turned; mark: "bucket"; words: Lang.t("Fill"); key: "F"; on: !root.easelErasing && root.easelTool === Paint.BUCKET; onTapped: studio.take(Paint.BUCKET) }
            BarTool { objectName: "studio.shapes"; brief: kit.brief; aside: studio.turned; shape: studio.shapeWas; words: Lang.t("Shapes"); key: "U"; on: !root.easelErasing && studio.shaping; onTapped: studio.take(studio.shapeWas) }
            BarTool { objectName: "studio.tool.14"; brief: kit.brief; aside: studio.turned; shape: Paint.WORDS; words: Lang.t("Words"); key: "T"; on: !root.easelErasing && root.easelTool === Paint.WORDS; onTapped: studio.take(Paint.WORDS) }
        }
        // what the tool in your hand is set to. A setting it does not have is dimmed and keeps its place.
        Row {
            id: dials
            readonly property int inHand: root.easelWith
            readonly property bool lines: inHand < Paint.BUCKET && (Paint.isHand(inHand) && inHand !== Paint.CUT || Paint.isLine(inHand) || inHand === Paint.CURVE || inHand === Paint.WORDS || Paint.canBeSolid(inHand) && !root.easelSolid)      // it draws lines: it has a width
            readonly property real from: kit.x + kit.width + 16
            readonly property real space: Math.min(studio.wide ? 420 : 340, hangIt.x - 18 - from) - (inkTap.visible ? inkTap.width + spacing : 0)
            y: bench.y + studio.ledge + Math.round((studio.benchH - height) / 2) + 1; spacing: studio.wide ? 24 : 16
            x: Math.round(Math.max(from, Math.min(studio.sheetRight - width, hangIt.x - 18 - width)))
            Item {                                                    // large: the paint in your hand, and the way to the others
                id: inkTap
                objectName: "studio.inkTap"
                visible: studio.large; width: 34; height: parent.height
                Rectangle { anchors.centerIn: parent; width: 34; height: 26; color: root.easelInk; Rim { strong: true; on: studio.open === "paints"; dim: Paint.isDim(root.easelInk) } }
                HoverHandler { cursorShape: Qt.PointingHandCursor; onHoveredChanged: studio.named(inkTap, "The paints", "", hovered) }
                TapHandler { onTapped: { root.forceActiveFocus(); studio.draw("paints") } }
            }
            Slide {
                id: widthSlide
                objectName: "studio.width"
                usable: dials.lines
                readonly property real nameRoom: studio.wide ? 42 : 37
                readonly property real each: Math.max(12, Math.min(24, Math.floor((width - numberWide - 6) / 4)))      // what one of the four sizes takes a press over: 24 across, 24 down
                readonly property bool tight: width < nameRoom + 4 * each + 8 + numberWide      // (no room for its name beside the four sizes and the number: they say it)
                width: Math.floor((dials.space - dials.spacing) * 0.56); name: tight && usable ? "" : root.easelWith === Paint.WORDS ? "Size" : "Width"; said: usable ? String(Math.round(root.easelBreadth)) : ""; wedge: true
                // (finer where it is thin)
                at: Math.sqrt(Math.max(0, root.easelBreadth - studio.widthMin) / (studio.widthMax - studio.widthMin))
                onMoved: (v) => root.easelBreadth = Math.round(studio.widthMin + v * v * (studio.widthMax - studio.widthMin))
                steps: true; onStepped: (by) => studio.widen(by)      // (a part of the track is less than one unit at its thin end)
                Row {                                                 // four sizes at once, each as large as it is to the others
                    id: sizes
                    visible: widthSlide.usable
                    readonly property bool letters: root.easelWith === Paint.WORDS
                    x: widthSlide.tight ? 0 : Math.round(Math.max(widthSlide.nameRoom, (parent.width - width) / 2)); y: -6; height: 24
                    Repeater {
                        model: 4
                        Item {
                            id: dot
                            required property int index
                            objectName: "studio.width." + index
                            readonly property real wide: (sizes.letters ? Paint.LETTERS : Paint.WIDTHS)[index]
                            readonly property bool on: Math.abs(root.easelBreadth - wide) < 0.6
                            readonly property color tone: on ? root.signal : dotOver.hovered ? root.paper : root.fog
                            width: widthSlide.each; height: parent.height
                            Rectangle { visible: !sizes.letters; anchors.centerIn: parent; width: [3, 5, 8, 12][dot.index]; height: width; radius: width / 2; color: dot.tone }
                            Text { textFormat: Text.PlainText; visible: sizes.letters; anchors.horizontalCenter: parent.horizontalCenter; y: 17 - baselineOffset; text: "A"; font.family: root.serif; font.pixelSize: [9, 12, 15, 19][dot.index]; color: dot.tone }
                            HoverHandler { id: dotOver; cursorShape: Qt.PointingHandCursor; onHoveredChanged: studio.named(dot, (sizes.letters ? "Size " : "Width ") + dot.wide, "[ ]", hovered) }
                            TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { root.easelSize = dot.index; root.easelBreadth = dot.wide } }
                        }
                    }
                }
            }
            Slide {
                objectName: "studio.alpha"
                usable: root.easelErasing || root.easelTool !== Paint.DROPPER
                width: Math.floor((dials.space - dials.spacing) * 0.44); name: "Opacity"; said: Math.round(root.easelAlpha * 100) + "%"; paint: String(root.easelErasing ? root.grey : root.paper)
                at: (root.easelAlpha - 0.05) / 0.95
                onMoved: (v) => root.easelAlpha = Math.round((0.05 + v * 0.95) * 100) / 100
            }
        }
        Btn { id: hangIt; objectName: "studio.hang"; arrow: false; label: Lang.t(studio.wide ? "Hang it on the wall" : "Hang it"); onClicked: { studio.open = ""; root.keepAndHang() }      // (no arrow: it hangs, and you stay where you are)
              x: studio.benchRight - width; y: bench.y + studio.ledge + Math.round((studio.benchH - height) / 2) + 1 }
        // the line on the board under it: what there is to say
        Text { textFormat: Text.PlainText
            objectName: "studio.note"
            id: noteLine
            x: studio.sheetLeft + 10; width: (lessonDo.visible ? lessonDo.x : helped.x) - 14 - x; y: bench.y + studio.ledge + studio.benchH; height: studio.lipH; verticalAlignment: Text.AlignVCenter
            wrapMode: Text.NoWrap; elide: Text.ElideRight; opacity: 1 - arrivalLine.opacity
            font.family: root.sans; font.pixelSize: studio.low ? 12 : 13
            readonly property bool news: !root.easelNote && root.notice !== ""        // something the room has to say: its words come whole, smaller if the board is short
            fontSizeMode: news ? Text.HorizontalFit : Text.FixedSize; minimumPixelSize: 10
            color: root.easelNote ? root.signal : news ? root.paper : studio.clear
            text: Lang.t(root.easelNote ? root.easelNote
                : news ? root.notice
                : studio.tip ? studio.tip
                : root.lessonOver ? "Finished: " + root.lesson.name + ". Hang it on the wall, or paint on as you like."
                : root.lessonArea ? (root.lessonDone + 1) + " of " + root.lesson.areas.length + "  ·  " + root.lessonArea.name + ". "
                    + (root.lessonShare >= Lessons.FULL ? "That will do: let go." : root.lessonShare > 0.01 ? Math.min(99, Math.round(root.lessonShare / Lessons.FULL * 100)) + "% painted." : root.lessonDone > 0 && !teacher.speaks ? root.lessonSaid.replace(/^[^.]*\. /, "") : "Fill it in and follow the dot. What you paint stays as it is.")
                : root.easelFull > 0.75 ? "The sheet is filling up: room for about " + Math.max(0, Math.round((1 - root.easelFull) * 100)) + "% more."
                : root.easelErasing ? "The eraser takes the paint off and leaves the paper."
                : root.easelTool === Paint.WORDS ? (root.easelText ? "Press on the sheet and drag your words into place." : "Type your words on the left, then press on the sheet where they go.")
                : root.easelTool === Paint.BUCKET ? "Press on an area to fill it with your colour."
                : root.easelTool === Paint.DROPPER ? "Press on the picture to take the colour that is there."
                : root.easelTool === Paint.CUT ? "Draw round something. The line closes by itself" + (root.easelSolid ? ", and the inside is filled." : ".")
                : root.easelTool === Paint.CURVE ? "Draw roughly where the curve goes. It comes out smooth."
                : Paint.isStamp(root.easelTool) ? "Press for one, or drag to the size you want. Shift lets you stretch it."
                : Paint.isLine(root.easelTool) ? "Press where it begins, drag, and let go. Shift keeps it level, upright or at a slant."
                : Paint.isShape(root.easelTool) ? "Press, drag and let go. Shift keeps it even."
                : longNote.advanceWidth < width - 2 ? longNote.text : "Hold the button and draw. Shift draws straight.")
            TextMetrics { id: longNote; font: noteLine.font; text: Lang.t("Hold the button and draw. Shift draws straight. What you paint stays on this machine until you share it.") }
        }
        Row {                                                         // in a lesson: what else you can do
            id: lessonDo
            objectName: "studio.lesson.do"
            x: helped.x - 14 - width; y: noteLine.y; visible: !!root.lesson && !arrivalLine.shown && !noteLine.news
            LineTap { objectName: "studio.lesson.fill"; visible: !!root.lessonArea; words: Lang.t("Fill it in for me"); onTapped: { studio.open = ""; root.easelNote = ""; root.easelDrop(); root.lessonFull() } }
            LineTap { objectName: "studio.lesson.next"; visible: root.lessonOver; words: Lang.t("Another one"); onTapped: { studio.open = ""; root.learn(Lessons.another(root.lessonsKnown, root.lessonKey)) } }
            LineTap { objectName: "studio.lesson.stop"; words: Lang.t("Stop"); onTapped: { studio.open = ""; root.lessonStop(); studio.say("The lesson is over. The picture stays on the sheet, and is yours to go on with.") } }
        }
        // A book that comes while you paint is said on the same board, in the hint's place: nothing over the sheet or the tools.
        // What the sheet itself has to say goes first.
        Item {
            id: arrivalLine
            objectName: "studio.arrival"
            readonly property bool shown: root.arrivalUp && studio.shown && !root.easelNote && !studio.tip && !root.notice
            x: studio.benchLeft; y: noteLine.y; width: helped.x - 14 - x; height: studio.lipH
            visible: opacity > 0.01; opacity: shown ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 220 } }
            HoverHandler { id: lineHover }
            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 7; height: 7; color: root.signal }
            Label { id: lineKicker; x: 17; anchors.verticalCenter: parent.verticalCenter; size: 10; color: root.signal; text: Lang.t(arrivalCard.kicker) }
            Text { textFormat: Text.PlainText
                   id: lineTitle; objectName: "studio.arrival.title"; x: lineKicker.x + lineKicker.width + 12; anchors.verticalCenter: parent.verticalCenter
                   width: Math.min(implicitWidth, parent.width - x - lineDo.width - 10); elide: Text.ElideRight
                   font.family: root.sans; font.pixelSize: noteLine.font.pixelSize; color: root.paper; text: arrivalCard.first ? arrivalCard.first.title : "" }
            Row {
                id: lineDo
                x: lineTitle.x + lineTitle.width + 10
                LineTap { objectName: "studio.arrival.go"; words: Lang.t(arrivalCard.answer); onTapped: root.answerArrival(true) }
                LineTap { objectName: "studio.arrival.later"; words: Lang.t(arrivalCard.later); onTapped: root.answerArrival(false) }
            }
        }
        component LineTap: Item {                                     // words on the board that can be pressed
            id: lineTap
            property string words: ""
            signal tapped()
            width: lineWord.implicitWidth + 20; height: studio.lipH
            Text { id: lineWord; textFormat: Text.PlainText; anchors.centerIn: parent; font.family: root.sans; font.pixelSize: noteLine.font.pixelSize; text: Lang.t(lineTap.words); color: lineHere.hovered ? root.signal : root.paper
                   Rectangle { y: parent.height; width: parent.width; height: 1; color: parent.color; opacity: lineHere.hovered ? 1 : 0.45 } }
            HoverHandler { id: lineHere; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: lineTap.tapped() }
        }
        Label {                                                       // what helps your hand just now
            id: helped
            objectName: "studio.helped"
            x: fullness.x - (fullness.visible && text ? 18 : 0) - width; y: bench.y + studio.ledge + studio.benchH; height: studio.lipH; verticalAlignment: Text.AlignVCenter
            size: 10; color: root.signal
            text: Lang.t([["", "Mirror", "Quarters", "Six turns", "Eight turns"][root.easelMirror], root.easelSteady ? "Steady" : "", root.easelGuides ? "Dots" : ""].filter((t) => !!t).join("  ·  "))
        }
        Item {                                                        // how much is on the sheet: said from half full on
            id: fullness
            objectName: "studio.fullness"
            width: visible ? fullWord.implicitWidth + 58 : 0; height: studio.lipH; visible: root.easelFull >= 0.5
            x: studio.benchRight - width; y: bench.y + studio.ledge + studio.benchH
            Label { id: fullWord; objectName: "studio.count"; anchors.verticalCenter: parent.verticalCenter; size: 10; color: root.easelFull > 0.75 ? root.signal : root.fog; text: Lang.t(Math.min(100, Math.ceil(root.easelFull * 100)) + "% full") }
            Rectangle { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: 48; height: 4; color: root.thin(root.paper, 0.18)
                        Rectangle { width: Math.round(parent.width * Math.min(1, root.easelFull)); height: parent.height; color: fullWord.color } }
        }

        // --- over the sheet: what belongs to the sheet
        Flow {
            id: undoSide
            flow: studio.beside ? Flow.TopToBottom : Flow.LeftToRight
            x: studio.beside ? studio.sheetLeft - 8 - 44 : studio.sheetLeft - 5; y: studio.beside ? studio.sheetTop : Math.round(studio.stripH / 2) - 14
            width: studio.beside ? 44 : 260; height: studio.beside ? 200 : 28
            Tap { objectName: "studio.undo"; width: studio.beside ? 44 : 30; mark: "undo"; name: "Undo"; key: "Ctrl Z"; usable: root.easelStrokes.length > 0 || !!root.easelBefore; onTapped: { studio.tip = ""; root.easelUndo() } }
            Tap { objectName: "studio.redo"; width: studio.beside ? 44 : 30; mark: "redo"; name: "Redo"; key: "Ctrl Shift Z"; usable: root.easelUndone.length > 0; onTapped: root.easelRedo() }
            Tap { objectName: "studio.clear"; width: studio.beside ? 44 : implicitWord + 20; words: Lang.t("Clear"); name: "A new white sheet"; key: ""; usable: root.easelStrokes.length > 0 || root.easelPaper !== Paint.WHITE
                  onTapped: { const had = root.easelStrokes.length > 0; root.easelClear(); if (had) studio.say("A new sheet. Undo brings the last one back.") } }
            Tap { objectName: "studio.learn"; hers: true; mark: studio.beside ? "" : "cat"; lead: studio.beside ? 0 : 22; width: studio.beside ? 44 : implicitWord + 20 + lead; words: Lang.t(studio.beside ? "Learn" : "Learn to draw"); name: studio.beside ? "Learn to draw" : ""; on: !!root.lesson; held: studio.open === "learn"; onTapped: studio.draw("learn") }
        }
        Grid {
            id: sheetSide
            columns: studio.beside ? 1 : 99; horizontalItemAlignment: Grid.AlignHCenter; verticalItemAlignment: Grid.AlignVCenter
            x: studio.beside ? studio.sheetRight + 8 : studio.sheetRight + 6 - width; y: studio.beside ? studio.sheetTop : Math.round(studio.stripH / 2) - 14
            Tap { id: helpTap; objectName: "studio.helpers"; mark: "mirror" + (root.easelMirror || 1); name: "Mirror"; key: "H"; on: root.easelMirror > 0; held: studio.open === "helpers"; onTapped: studio.draw("helpers") }
            Tap { objectName: "studio.steady"; mark: "steady"; name: "Steady hand"; key: "D"; on: root.easelSteady; onTapped: studio.steady() }
            Tap { objectName: "studio.guidesButton"; mark: "guides"; name: "Guide dots"; on: root.easelGuides
                  onTapped: { root.easelGuides = !root.easelGuides
                              studio.say(root.easelGuides ? "Guide dots are on: they help you place things and are never part of the picture." : "Guide dots are off. They were never part of the picture.") } }
            BarLine { flat: studio.beside }
            Tap {
                id: paperTap
                objectName: "studio.papers"; width: 36; name: "The paper"; held: studio.open === "paper"; onTapped: studio.draw("paper")
                PaperBit { anchors.centerIn: parent; width: 20; height: 15; paper: root.easelPaper }
            }
            BarLine { flat: studio.beside }
            Tap { objectName: "studio.zoomOut"; mark: "minus"; name: "Further away"; key: "-"; usable: easel.zoom > 1; onTapped: easel.zoomTo(easel.zoom / 1.5, sheetBox.width / 2, sheetBox.height / 2) }
            Tap { objectName: "studio.zoom"; words: Math.round(easel.zoom * 100) + "%"; width: 44; name: "The whole sheet"; key: "0"; onTapped: easel.zoomTo(1) }
            Tap { objectName: "studio.zoomIn"; mark: "plus"; name: "Closer"; key: "+"; usable: easel.zoom < 8; onTapped: easel.zoomTo(easel.zoom * 1.5, sheetBox.width / 2, sheetBox.height / 2) }
            BarLine { flat: studio.beside }
            Tap { objectName: "studio.large"; mark: studio.large ? "small" : "large"; name: studio.large ? "Back to the room" : "As large as the window"; onTapped: { studio.open = ""; studio.turned = false; studio.large = !studio.large } }
        }
        Label { objectName: "studio.kicker"; visible: !studio.large; x: tray.x + tray.edge; y: Math.round((studio.stripH - height) / 2); size: 10; color: root.signal; text: Lang.t("The Art") }
        CardClose {
            objectName: "studio.close"
            visible: !studio.large
            y: Math.round((studio.stripH - height) / 2); x: paints.x + paints.width - tray.edge - width
            tone: studio.clear; onClosed: root.shut()
        }

        // --- a palette: a column of the card beside the sheet, as tall as what is in it. Large, it is a drawer.
        readonly property color brass: Qt.tint(root.tan, root.thin(root.signal, 0.42))      // the frames and what is written on them: gold in the lamplight
        component Brass: Rectangle { color: "transparent"; border.color: studio.brass }      // the frame round things that belong together
        component Palette: Rectangle {
            id: slab
            property string slot: ""
            readonly property bool out: !studio.large || studio.open === slot
            z: 1
            width: studio.paletteWidth; color: studio.large ? root.ink : "transparent"; border.color: studio.large ? studio.line : "transparent"
            visible: opacity > 0.01; opacity: out ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 130 } }
            Lift { visible: studio.large }
            Rectangle { visible: studio.large; x: 1; y: 1; width: parent.width - 2; height: Math.min(parent.height - 2, 160); gradient: Gradient { GradientStop { position: 0; color: root.thin(root.paper, 0.085) } GradientStop { position: 1; color: root.thin(root.paper, 0) } } }
            Rectangle { visible: studio.large; width: parent.width; height: 1; color: root.thin(root.paper, 0.55) }              // the lamp above catches its upper edge
            MouseArea { anchors.fill: parent; onPressed: if (!studio.large) studio.open = ""; onWheel: (w) => { w.accepted = true } }
        }
        // --- left of the sheet: the kinds of what is in your hand
        Palette {
            id: tray
            objectName: "studio.tray"
            slot: "kinds"
            x: studio.large ? studio.sheetLeft + 12 : studio.sheetLeft - studio.airIn - width; y: studio.large ? studio.sheetTop + sheetBox.height - 14 - height : studio.sheetTop
            readonly property int held: root.easelTool === Paint.DROPPER ? studio.handWas : root.easelTool
            readonly property string side: held === Paint.WORDS ? "words" : held === Paint.BUCKET ? "fill" : Paint.isHand(held) && held !== Paint.CUT ? "brushes" : "shapes"
            readonly property real edge: width < 110 ? 8 : 11            // from its edge to what is in it
            readonly property real inner: width - 2 * edge
            readonly property real headH: studio.low ? 7 : 30
            readonly property real most: sheetBox.height - (studio.large ? 28 : 0)      // never taller than the sheet
            height: side === "brushes" ? brushes.y + brushes.height + 6 : side === "shapes" ? shapes.y + shapes.height + edge - 2 : side === "words" ? wording.y + wording.height + edge : fills.y + fills.height + 5
            Label { visible: !studio.low; x: tray.edge; height: tray.headH; verticalAlignment: Text.AlignVCenter; text: Lang.t(({ brushes: "Brushes", shapes: "Shapes", words: "Words", fill: "Fill" })[tray.side]); size: 10; color: studio.clear }

            // the brushes: each a name and one short stroke of it, in three groups with a brass frame round each
            readonly property var groups: [["Paint", [0, Paint.PEN, Paint.WATER]], ["Lines", [Paint.PENCIL, 2, 1, Paint.CHALK]], ["Spray", [Paint.AIR, 3, Paint.GLOW]]]
            readonly property real famGap: studio.low ? 6 : 10           // between two groups
            readonly property real nameH: studio.low ? 17 : 22           // a group's own name, over its brushes
            readonly property real lineH: Math.max(22, Math.min(30, Math.floor((most - headH - 2 * famGap - 3 * (nameH + 4) - 6) / 10)))
            function groupY(n) { let y = 0; for (let g = 0; g < n; g++) y += groupH(g) + famGap; return y }
            function groupH(n) { return nameH + groups[n][1].length * lineH + 4 }
            function brushY(tool) { for (let g = 0; g < 3; g++) { const i = groups[g][1].indexOf(tool); if (i >= 0) return groupY(g) + nameH + i * lineH } return -1 }
            Item {
                id: brushes
                visible: tray.side === "brushes"
                y: tray.headH; width: tray.width; height: tray.groupY(2) + tray.groupH(2)
                Repeater {
                    model: 3
                    Brass {
                        required property int index
                        x: tray.edge - 5; y: tray.groupY(index); width: tray.inner + 10; height: tray.groupH(index)
                        Label { x: 7; height: tray.nameH; verticalAlignment: Text.AlignVCenter; text: Lang.t(tray.groups[parent.index][0]); size: 10; color: studio.brass }
                    }
                }
                Rectangle {                                            // the one in your hand: its row is lit. (Only the colour box shows your paint.)
                    objectName: "studio.held"
                    visible: !root.easelErasing && y >= 0
                    x: tray.edge - 4; width: tray.inner + 8; y: tray.brushY(tray.held); height: tray.lineH
                    color: Qt.tint(root.ink, root.thin(root.night, 0.62))
                    Rectangle { width: 3; height: parent.height; color: root.signal }
                }
                Repeater {
                    model: [].concat(tray.groups[0][1], tray.groups[1][1], tray.groups[2][1])
                    Item {
                        id: brush
                        required property int modelData
                        objectName: "studio.tool." + modelData
                        readonly property bool on: !root.easelErasing && root.easelTool === modelData
                        readonly property color tone: brushHere.hovered || on ? root.paper : studio.clear
                        x: tray.edge - 4; y: tray.brushY(modelData); width: tray.inner + 8; height: tray.lineH
                        Rectangle { anchors.fill: parent; color: root.paper; opacity: brushHere.hovered && !brush.on ? 0.08 : 0; Behavior on opacity { NumberAnimation { duration: 120 } } }
                        Text { textFormat: Text.PlainText; x: 8; anchors.verticalCenter: parent.verticalCenter; font.family: root.sans; font.pixelSize: tray.nameSize; text: Lang.t(Paint.nameOf(brush.modelData)); color: brush.tone }
                        Canvas {
                            anchors.right: parent.right; anchors.rightMargin: 4; anchors.verticalCenter: parent.verticalCenter; width: tray.width < 125 ? 20 : 34; height: 18
                            readonly property string all: [brush.tone, studio.fresh, width].join()
                            onAllChanged: requestPaint()
                            onAvailableChanged: if (available) requestPaint()
                            onPaint: Paint.mark(getContext("2d"), width, height, brush.modelData, String(brush.tone))
                        }
                        HoverHandler { id: brushHere; cursorShape: Qt.PointingHandCursor; onHoveredChanged: studio.named(brush, "", studio.keyOf(brush.modelData), hovered) }
                        TapHandler { onTapped: { root.forceActiveFocus(); studio.open = ""; root.easelPick(brush.modelData) } }
                    }
                }
            }
            readonly property int nameSize: width < 125 ? 11 : 13

            // the lines, the shapes and the stamps
            readonly property var kinds: [[4, 13, 9, Paint.CURVE], [5, 24, 6, 10, 25, 26, 12, 27], [29, 30, 31, 32, 33, 34, 35, 36]]
            readonly property real cellGap: studio.low ? 5 : 11          // between the kinds
            readonly property real cellH: Math.max(22, Math.min(44, Math.floor((most - headH - edge - 30 - 4 * cellGap) / 11)))
            function cellOf(tool) {                                       // where a shape lies: row, column, and how many kinds are over it
                let row = 0
                for (let g = 0; g < kinds.length; g++) { const i = kinds[g].findIndex((t) => Paint.familyOf(t) === Paint.familyOf(tool)); if (i >= 0) return [row + (i >> 1), i % 2, g]; row += kinds[g].length / 2 }
                return [row, 0, kinds.length]                              // (your own shape: the last, as wide as two)
            }
            function cellX(tool) { return cellOf(tool)[1] * (shapes.width / 2) }
            function cellY(tool) { const c = cellOf(tool); return shapes.grid + c[0] * cellH + c[2] * cellGap }
            Item {
                id: shapes
                objectName: "studio.shapesBox"
                readonly property real grid: 28 + tray.cellGap
                visible: tray.side === "shapes"
                x: tray.edge; y: tray.headH; width: tray.inner; height: grid + 11 * tray.cellH + 3 * tray.cellGap
                Row {                                                  // filled, or only their edge: all of them are shown so
                    spacing: -1
                    readonly property bool can: Paint.canBeSolid(root.easelTool)
                    opacity: can ? 1 : 0.4
                    Tap { objectName: "studio.solid"; boxed: true; height: 28; width: Math.floor(shapes.width / 2) + 1; words: Lang.t(tray.width < 110 ? "" : "Filled"); shape: tray.width < 110 ? 5 : -1; solid: true; name: words ? "" : "Filled"; on: root.easelSolid; onTapped: root.easelFillSolid(true) }
                    Tap { objectName: "studio.outline"; boxed: true; height: 28; width: shapes.width - Math.floor(shapes.width / 2); words: Lang.t(tray.width < 110 ? "" : "Outline"); shape: tray.width < 110 ? 5 : -1; solid: false; name: words ? "" : "Outline"; on: !root.easelSolid; onTapped: root.easelFillSolid(false) }
                }
                Repeater {
                    model: [].concat(...tray.kinds)
                    Tap { required property int modelData; objectName: "studio.tool." + modelData; x: tray.cellX(modelData); y: tray.cellY(modelData); width: shapes.width / 2; height: tray.cellH; shape: modelData; solid: root.easelSolid
                          name: Paint.nameOf(modelData); key: studio.keyOf(modelData)
                          on: !root.easelErasing && Paint.familyOf(root.easelTool) === Paint.familyOf(modelData); onTapped: { studio.open = ""; root.easelPick(modelData) } }
                }
                Repeater {
                    model: tray.kinds
                    Brass { required property var modelData; readonly property real air: Math.max(0, Math.floor((tray.cellGap - 5) / 2)); z: -1
                            x: -5; y: tray.cellY(modelData[0]) - air; width: shapes.width + 10; height: modelData.length / 2 * tray.cellH + 2 * air }
                }
                Pick { id: ownShape; objectName: "studio.tool.21"; y: tray.cellY(Paint.CUT); height: tray.cellH; mark: tray.width < 110 ? "" : "cut"; paint: String(root.fog); words: Lang.t("Your own"); key: "O"; on: !root.easelErasing && root.easelTool === Paint.CUT; onTapped: { studio.open = ""; root.easelPick(Paint.CUT) } }
            }

            // words: what they say, and the three hands they can be set in, each saying it
            Column {
                id: wording
                visible: tray.side === "words"
                x: tray.edge; y: tray.headH; width: tray.inner; spacing: 6
                Rectangle {
                    id: wordsBox
                    width: parent.width; height: words.font.pixelSize * 1.2 * (tray.width < 110 ? 6 : 5) + 12; color: root.thin(root.night, 0.6); border.color: words.activeFocus ? root.signal : studio.line
                    clip: true
                    TextInput {
                        id: words
                        objectName: "studio.words"
                        anchors.fill: parent; anchors.margins: 6; wrapMode: TextInput.Wrap
                        verticalAlignment: TextInput.AlignTop; clip: true; maximumLength: Paint.WORDS_MAX
                        font.family: root.sans; font.pixelSize: tray.width < 110 ? 12 : 14; color: root.paper; selectionColor: root.moss; selectByMouse: true
                        onTextChanged: { root.easelText = text; root.easelNote = "" }
                        Keys.onEscapePressed: root.forceActiveFocus()
                        Keys.onReturnPressed: root.forceActiveFocus()
                        Text { textFormat: Text.PlainText; anchors.fill: parent; visible: !words.text
                               text: Lang.t("Your words"); font.family: root.serif; font.italic: true; font.pixelSize: words.font.pixelSize + 1; color: root.grey }
                    }
                    onVisibleChanged: if (studio.shown) Qt.callLater(function () { if (wordsBox.visible) words.forceActiveFocus(); else root.forceActiveFocus() })
                }
                Item { width: 1; height: 1 }
                Repeater {
                    model: 3
                    Rectangle {
                        id: hand
                        required property int index
                        readonly property bool on: root.easelFace === index
                        objectName: "studio.face." + index
                        width: tray.inner; height: studio.low ? 44 : 54; color: on ? studio.paperTone : handOver.hovered ? studio.wash : "transparent"; border.color: on ? "transparent" : studio.line
                        Lift { visible: hand.on; reach: 9; drop: 3; count: 8; depth: 0.60 }
                        Rectangle { visible: hand.on; width: 4; height: parent.height; color: root.signal }
                        Text { textFormat: Text.PlainText; anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 6; verticalAlignment: Text.AlignVCenter; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight; fontSizeMode: Text.Fit; minimumPixelSize: 9
                               font.family: [root.serif, root.sans, root.mono][hand.index]; font.pixelSize: (root.easelText.length > 8 ? 14 : 18) + (hand.index === 0 ? 2 : 0); lineHeight: 0.95
                               text: Lang.t(root.easelText || "Aa"); color: hand.on ? root.easelInk : handOver.hovered ? root.paper : root.fog; style: hand.on && Paint.isLost(root.easelInk, String(studio.paperTone)) ? Text.Outline : Text.Normal; styleColor: root.grey }
                        HoverHandler { id: handOver; cursorShape: Qt.PointingHandCursor; onHoveredChanged: studio.named(hand, ["With serifs", "Plain", "Typed"][hand.index], "", hovered) }
                        TapHandler { onTapped: { root.easelFace = hand.index; root.forceActiveFocus() } }
                    }
                }
            }

            // filling: an area on the sheet, or all of it at once
            Column {
                id: fills
                visible: tray.side === "fill"
                x: tray.edge; y: tray.headH; width: tray.inner
                Pick { objectName: "studio.area"; height: 34; mark: tray.width < 110 ? "" : "bucket"; paint: String(root.fog); words: Lang.t("An area"); onTapped: root.easelPick(Paint.BUCKET)
                       Rectangle {                                    // (in your hand: on a slip of paper, as a brush is)
                           visible: !root.easelErasing && root.easelTool === Paint.BUCKET
                           x: -tray.edge; width: tray.width + 8; height: parent.height; color: studio.paperTone
                           Lift { reach: 9; drop: 3; count: 8; depth: 0.60 }
                           Rectangle { width: 4; height: parent.height; color: root.signal }
                           Canvas { id: areaMark; visible: tray.width >= 110; x: tray.edge; width: 20; height: 20; anchors.verticalCenter: parent.verticalCenter
                                    readonly property string all: [root.easelInk, studio.darkPaper, studio.fresh, visible].join()
                                    onAllChanged: requestPaint()
                                    onAvailableChanged: if (available) requestPaint()
                                    onPaint: Paint.sign(getContext("2d"), width, height, "bucket", String(studio.darkPaper ? root.paper : root.ink), root.easelInk) }
                           Text { textFormat: Text.PlainText; x: tray.edge + (areaMark.visible ? 29 : 1); anchors.verticalCenter: parent.verticalCenter; text: Lang.t("An area"); font.family: root.sans; font.pixelSize: studio.low ? 12 : 13; color: studio.darkPaper ? root.paper : root.ink }
                           Label { anchors.right: parent.right; anchors.rightMargin: 7; anchors.verticalCenter: parent.verticalCenter; size: 10; text: "F"; color: studio.darkPaper ? root.fog : root.moss }
                       } }
                Pick { objectName: "studio.fill"; height: 34; mark: tray.width < 110 ? "" : "sheet"; paint: String(root.fog); words: Lang.t("All of it"); onTapped: { root.easelFill(); studio.open = "" } }
            }
        }

        // --- right of it: the paints
        Palette {
            id: paints
            objectName: "studio.paints"
            slot: "paints"
            x: studio.large ? Math.round(Math.min(studio.sheetRight - 12 - width, dials.x + 17 - width / 2)) : studio.sheetRight + studio.airIn; y: studio.large ? studio.sheetTop + sheetBox.height - 14 - height : studio.sheetTop
            height: base.y + base.height + 4
            Label { visible: !studio.low; x: tray.edge; height: tray.headH; verticalAlignment: Text.AlignVCenter; text: Lang.t("Colour"); color: studio.clear; size: 10 }
            Brass { x: tray.edge - 5; y: base.y - 5; width: tray.inner + 10; height: base.height + 6 }
            Column {
                id: base
                x: tray.edge; y: studio.low ? tray.edge : tray.headH; width: tray.inner
                Row {                                                 // the colour in your hand, with its number, and the way to take one from the picture
                    spacing: 4
                    Rectangle {
                        id: handInk
                        width: tray.inner - parent.spacing - inks.wide(2); height: studio.low ? 38 : 50; color: was; clip: true
                        property color was: root.easelInk
                        readonly property string now: root.easelInk
                        onNowChanged: { pour.stop(); poured.height = 0; pour.start() }
                        Rectangle { id: poured; anchors.bottom: parent.bottom; width: parent.width; height: 0; color: handInk.now }            // a new one is poured in
                        NumberAnimation { id: pour; target: poured; property: "height"; from: 0; to: handInk.height; duration: 170; easing.type: Easing.OutCubic
                                          onFinished: { handInk.was = handInk.now; poured.height = 0 } }      // (its own signal, not a ScriptAction after it: that one came due after the room had gone, with nothing to run in)
                        Rim { strong: true; dim: Paint.isDim(root.easelInk) }
                        Label { objectName: "studio.colourName"; x: 5; anchors.bottom: parent.bottom; anchors.bottomMargin: 4; text: root.easelInk; size: tray.width < 110 ? 9 : 10; color: Paint.isPale(root.easelInk) ? root.ink : root.paper }
                    }
                    Tap { objectName: "studio.tool.91"; boxed: true; width: inks.wide(2); height: handInk.height; beyond: 1.75; mark: "dropper"; paint: String(root.fog); name: "Take a colour from the picture"; key: "K"
                          on: !root.easelErasing && root.easelTool === Paint.DROPPER; onTapped: { studio.open = ""; root.easelPick(Paint.DROPPER) } }
                }
                Item { width: 1; height: studio.low ? 7 : 10 }
                Grid {                                                // twelve to begin with
                    id: inks
                    columns: 3; spacing: 4
                    readonly property real tall: Math.min(wide(0), 34, studio.low ? 26 : 34)
                    function wide(i) { const c = i % 3, w = tray.inner + spacing; return Math.round((c + 1) * w / 3) - Math.round(c * w / 3) - spacing }
                    Repeater {
                        model: Paint.COLOURS_FIRST
                        Swatch { required property int modelData; required property int index; objectName: "studio.first." + modelData; width: inks.wide(index); height: inks.tall; gap: inks.spacing; paint: Paint.COLOURS[modelData]
                                 on: !root.easelErasing && !root.easelAny && root.easelColour === root.digit(modelData); onTapped: root.easelPaint(modelData) }
                    }
                }
                Item { width: 1; height: studio.low ? 3 : 5 }
                Pick { id: coloursLine; objectName: "studio.moreColours"; height: studio.low ? 26 : 30; words: Lang.t(tray.width < 110 ? "More" : "More colours"); more: true; out: studio.open === "colours"; onTapped: studio.draw("colours") }
                Column {                                              // and what you used last. It is not there before there is something in it
                    width: parent.width; visible: root.easelLast.length > 0 && !(studio.low && root.lesson)      // (nor in a lesson in a low window: Bagira sits there)
                    Rectangle { width: parent.width; height: 1; color: studio.dim }
                    Item { width: 1; height: studio.low ? 6 : 9 }
                    Label { text: Lang.t("Used last"); size: 10; color: studio.clear }
                    Item { width: 1; height: 5 }
                    Grid {
                        id: lastInks
                        columns: 3; spacing: 4; bottomPadding: 5
                        Repeater {
                            model: 12
                            Swatch { required property int index; readonly property string was: root.easelLast[index] || ""; objectName: "studio.last." + index; width: inks.wide(index); height: Math.max(21, Math.round(inks.tall * 0.7)); gap: lastInks.spacing; visible: root.easelLast.length > index - index % 3      // (a row at a time)
                                     empty: !was; paint: was || "transparent"; opacity: was ? 1 : 0; on: false; onTapped: if (was) root.easelMix(was) }
                        }
                    }
                }
            }
        }

        // --- under the paints, in a lesson: Bagira, who gives it. The room behind the sheet stands still meanwhile, so
        // it is her portrait from the doorway that looks over the edge of the bench, with her words above her ears.
        // Where the window is too low for the card, the line on the board says them.
        Item {
            id: teacher
            objectName: "studio.teacher"
            readonly property real under: paints.y + paints.height + (studio.low ? 8 : 14)
            readonly property real tall: Math.round(width * 768 / 822 * 0.9313)              // (as much of the picture as in the doorway)
            readonly property bool fits: !studio.large && height >= tall
            readonly property real most: Math.ceil(70 * herWords.font.pixelSize * 0.48 / (tray.inner - 8)) * herWords.font.pixelSize * 1.25 + (studio.low ? 32 : 38)      // the longest line of hers: the card is there for all of them or for none
            readonly property bool speaks: fits && height >= tall + Math.max(said.height, most) + 10
            x: paints.x; y: under; width: paints.width; height: bench.y - under; clip: true
            visible: up > 0.01
            property real up: root.lesson && fits ? 1 : 0                                    // how far she has risen from behind it
            Behavior on up { NumberAnimation { duration: teacher.up > 0.5 ? 260 : 520; easing.type: Easing.OutCubic } }
            Image {
                objectName: "studio.teacher.picture"
                y: parent.height - teacher.tall * teacher.up; width: parent.width; height: width * 768 / 822
                source: root.lesson || teacher.up > 0 ? "tex/bagira.png" : ""; asynchronous: true; mipmap: true; smooth: true
                Hat { objectName: "studio.teacher.hat" }
            }
            Rectangle {
                id: said
                objectName: "studio.teacher.said"
                x: tray.edge - 5; y: parent.height - teacher.tall - 8 - height; width: tray.inner + 10; height: herWords.y + herWords.height + (studio.low ? 7 : 10)
                visible: teacher.speaks; opacity: Math.max(0, teacher.up * 3 - 2)
                color: root.ink; border.color: studio.brass
                Label { id: herName; x: 9; y: studio.low ? 7 : 10; text: Lang.t("Bagira"); size: 10; color: studio.brass }
                Text { textFormat: Text.PlainText; id: herWords; objectName: "studio.teacher.words"; x: 9; y: herName.y + herName.height + 4; width: tray.inner - 8; wrapMode: Text.Wrap
                       font.family: root.serif; font.pixelSize: studio.low ? 13 : 15; color: root.paper; text: stays
                       property string stays: ""                                             // (they stay while she goes down again)
                       readonly property string now: root.lessonSaid
                       onNowChanged: if (now !== "") stays = now }
            }
        }
        // --- the sheet
        Item {
            id: easel
            readonly property real calm: studio.low ? 12 : 18             // how far its shadow reaches
            x: !studio.large ? studio.airOut + studio.slim + studio.airIn : studio.beside ? 58 : 8
            y: studio.beside ? 12 : studio.stripH
            width: studio.width - 2 * x; height: studio.height - studio.foot - studio.below - y
            readonly property real fit: Math.max(0.1, Math.min(width / Paint.W, height / Paint.H))
            // Looking closer: `zoom` times as large, and the place of the sheet at the top left corner
            property real zoom: 1
            property real ox: 0
            property real oy: 0
            readonly property real k: fit * zoom                          // dots for one unit of the sheet
            function lookAt(z, x, y) {
                z = Math.max(1, Math.min(8, z)); if (z < 1.02) z = 1
                zoom = z; ox = Math.max(0, Math.min(Paint.W * (1 - 1 / z), x)); oy = Math.max(0, Math.min(Paint.H * (1 - 1 / z), y))
            }
            // (px, py: the place that stays where it is, on the board; the middle if none is given)
            function zoomTo(z, px, py) {
                z = Math.max(1, Math.min(8, z))
                if (px === undefined) { px = brushAt.over ? brushAt.px : sheetBox.width / 2; py = brushAt.over ? brushAt.py : sheetBox.height / 2 }
                const u = ox + px / k, v = oy + py / k
                lookAt(z, u - px / (fit * z), v - py / (fit * z))
            }
            onZoomChanged: { sheet.moved(); guides.requestPaint() }
            onOxChanged: { sheet.moved(); guides.requestPaint() }
            onOyChanged: { sheet.moved(); guides.requestPaint() }

            Item { x: sheetBox.x - 40; y: sheetBox.y - 40; width: sheetBox.width + 80; height: bench.y + studio.ledge - easel.y - y; z: -1; clip: true          // its shadow on the card: dark where it touches, gone a finger's breadth away
                   Item { x: 40; y: 40; width: sheetBox.width; height: sheetBox.height
                          Halo { tone: "#000000"; round: 1; drop: easel.calm / 4; rings: { const out = []; for (let i = 0; i < 14; i++) out.push([easel.calm * (1 - i / 14), 1.08 * (i + 0.5) / 196]); return out } } } }
            Item {
                id: sheetBox
                width: studio.down(Paint.W * easel.fit); height: studio.down(Paint.H * easel.fit)
                x: studio.near(easel.x + (easel.width - width) / 2) - easel.x; y: studio.near(easel.y + easel.height - height) - easel.y          // (it hangs over the tools)
                clip: true
                Rectangle {                                           // the paper itself: there before a single stroke is drawn, whatever the canvas is doing
                    objectName: "studio.paperUnder"
                    anchors.fill: parent; color: Paint.colourOf(Paint.ERASER, root.easelPaper)
                }
                Canvas {
                    id: sheet
                    objectName: "studio.sheet"
                    property string drawn: ""                         // the picture as it stands on the sheet now
                    property real z0: 1                               // and from where it was looked at when it was drawn
                    property real zx: 0
                    property real zy: 0
                    property real took: 0                             // how long the whole picture took to draw
                    property real began: 0
                    readonly property string art: root.easelArt
                    readonly property bool open: studio.shown
                    // (an empty sheet is the paper under this, and no canvas at all)
                    visible: root.easelStrokes.length > 0 || Paint.printed(root.easelPaper)
                    onVisibleChanged: if (visible) { afresh(); studio.renew() }
                    property bool nudged: false                       // painted again as it is: only the texture is new
                    readonly property int fresh: studio.fresh
                    onFreshChanged: if (visible) { nudged = true; requestPaint() }
                    width: sheetBox.width; height: sheetBox.height
                    // While you zoom or move about, what is drawn is only shifted and stretched; then it is drawn anew, sharp.
                    transform: [ Scale { xScale: easel.zoom / sheet.z0; yScale: easel.zoom / sheet.z0 }, Translate { x: (sheet.zx - easel.ox) * easel.k; y: (sheet.zy - easel.oy) * easel.k } ]
                    function moved() { if (z0 === easel.zoom && zx === easel.ox && zy === easel.oy) return; if (took < 14) afresh(); else settle.restart() }
                    Timer { id: settle; interval: 70; onTriggered: sheet.afresh() }
                    // Whenever the canvas may have lost what was on it (a new size, a new surface, the studio opened
                    // again), the whole picture is drawn afresh: never a stroke added to a sheet that is not there.
                    function afresh() { drawn = ""; requestPaint() }
                    onArtChanged: requestPaint()
                    onWidthChanged: afresh()
                    onHeightChanged: afresh()
                    onCanvasSizeChanged: afresh()
                    onAvailableChanged: if (available) afresh()
                    onOpenChanged: if (open) afresh()
                    onPaint: {
                        const ctx = getContext("2d")
                        if (nudged) { nudged = false; if (drawn && drawn === art) { Paint.touch(ctx); return } }
                        if (!open && drawn) return                    // (closed: it is drawn afresh when it is opened)
                        // a stroke more than before: lay it over what is there. Anything else: the whole picture again.
                        const more = drawn && art.length > drawn.length && art.charAt(drawn.length) === "." && art.slice(0, drawn.length) === drawn
                        if (!more) { z0 = easel.zoom; zx = easel.ox; zy = easel.oy; began = Date.now() } else began = 0
                        const k = easel.fit * z0, by = !more && kept.holds(art) ? studio.copySize() : 0, back = by > 0
                        if (back) { ctx.clearRect(0, 0, width, height); ctx.drawImage(kept, 0, 0, width * by, height * by) }        // a stroke taken back: from the picture a few moves ago
                        Paint.shifted(ctx, -zx * k, -zy * k, () => {
                            if (more || back) { const had = more ? drawn.length : kept.drawn.length; if (art.length > had) Paint.drawMore(ctx, height * z0, art, had, width * z0) }
                            else Paint.draw(ctx, width * z0, height * z0, art)
                        })
                        drawn = art
                        if (back) began = 0
                        keepLater.restart()
                    }
                    onPainted: if (began) { took = Date.now() - began; began = 0 }
                }
                // The picture as it was a few moves ago, out of sight: Undo goes on from there, and not from the bare paper.
                Canvas {
                    id: kept
                    objectName: "studio.kept"
                    visible: false; width: sheetBox.width; height: sheetBox.height
                    property string drawn: ""
                    property string want: ""
                    property var seenFrom: [1, 0, 0]
                    function same() { return seenFrom[0] === easel.zoom && seenFrom[1] === easel.ox && seenFrom[2] === easel.oy }
                    function holds(art) { return drawn !== "" && kept.same() && art.slice(0, drawn.length) === drawn && (art.length === drawn.length || art.charAt(drawn.length) === ".") }
                    onWidthChanged: drawn = ""
                    onHeightChanged: drawn = ""
                    onCanvasSizeChanged: drawn = ""
                    onPaint: {
                        if (!want || want === drawn && kept.same()) return
                        const ctx = getContext("2d"), z = easel.zoom, k = easel.k, on = kept.holds(want)
                        Paint.shifted(ctx, -easel.ox * k, -easel.oy * k, () => { if (on) Paint.drawMore(ctx, height * z, want, drawn.length, width * z); else Paint.draw(ctx, width * z, height * z, want) })
                        drawn = want; seenFrom = [z, easel.ox, easel.oy]
                    }
                    // eight moves back when it is brought up to date, and left there until sixteen lie between
                    function rest() {
                        const m = root.easelMoves, all = root.easelStrokes; let since = 0
                        if (sheet.took < 30 || !studio.shown) return             // (a picture that is drawn in no time needs none of this)
                        if (kept.holds(root.easelArt)) { const n = Paint.strokesOf(drawn).length; let at = 0; for (let i = 0; i < m.length; i++) { at += m[i]; if (at > n) since++ } if (since > 0 && since <= 16) return }
                        let n = all.length; for (let i = 0; i < 8 && i < m.length; i++) n -= m[m.length - 1 - i]
                        if (n < 1) return
                        want = Paint.join(root.easelPaper, all.slice(0, n)); requestPaint()
                    }
                }
                Timer { id: keepLater; interval: 350; onTriggered: if (root.easelLiveN) restart(); else kept.rest() }
                Canvas {                                              // the stroke under the brush, on a clear sheet of its own
                    id: wet
                    objectName: "studio.wet"
                    anchors.fill: parent
                    readonly property int liveN: root.easelLiveN
                    property int had: 0                               // how many of its points are drawn
                    visible: liveN > 0
                    onVisibleChanged: if (visible) studio.renew()
                    property bool nudged: false
                    readonly property int fresh: studio.fresh
                    onFreshChanged: if (visible) { nudged = true; requestPaint() }
                    onLiveNChanged: { if (!liveN) had = 0; requestPaint() }
                    opacity: root.easelHand && liveN ? Paint.sheer(root.easelHand) : 1
                    onPaint: {
                        const ctx = getContext("2d")
                        if (!root.easelLive.length || !root.easelHand) { ctx.clearRect(0, 0, width, height); had = 0; return }
                        if (nudged) { nudged = false; if (had && had === root.easelLive.length / 2) { Paint.touch(ctx); return } }
                        Paint.shifted(ctx, -easel.ox * easel.k, -easel.oy * easel.k, () => { had = Paint.drawLive(ctx, width * easel.zoom, height * easel.zoom, root.easelPaper, root.easelHand, root.easelLive, had) })
                    }
                }
                Canvas {                                              // guides: a dot at every twelfth of the sheet, a cross at its middle. Not part of the picture
                    id: guides
                    objectName: "studio.guides"
                    anchors.fill: parent; visible: root.easelGuides
                    readonly property string paper: root.easelPaper
                    onPaperChanged: requestPaint()
                    onVisibleChanged: if (visible) { requestPaint(); studio.renew() }
                    readonly property int fresh: studio.fresh
                    onFreshChanged: requestPaint()
                    onPaint: {
                        if (!visible) return
                        const ctx = getContext("2d"), step = width * easel.zoom / 12, x0 = -easel.ox * easel.k, y0 = -easel.oy * easel.k, w = width * easel.zoom, h = height * easel.zoom
                        ctx.clearRect(0, 0, width, height)
                        ctx.fillStyle = root.easelPaper === "1" || root.easelPaper === "6" || root.easelPaper === "a" ? "rgba(245,245,239,0.40)" : "rgba(21,37,33,0.34)"
                        for (let gx = step; gx < w - 1; gx += step) for (let gy = step; gy < h - 1; gy += step) ctx.fillRect(Math.round(x0 + gx) - 1, Math.round(y0 + gy) - 1, 2, 2)
                        ctx.fillRect(Math.round(x0 + w / 2) - 8, Math.round(y0 + h / 2), 17, 1); ctx.fillRect(Math.round(x0 + w / 2), Math.round(y0 + h / 2) - 8, 1, 17)
                    }
                }
                Canvas {                                              // a lesson: the edge of the area to paint now, and faintly those to come. Not part of the picture
                    id: areas
                    objectName: "studio.areas"
                    anchors.fill: parent; visible: !!root.lessonArea
                    readonly property string all: [root.lessonKey, root.lessonDone, root.easelInk, studio.darkPaper, studio.fresh, easel.zoom, easel.ox, easel.oy, visible].join()
                    onAllChanged: requestPaint()
                    onVisibleChanged: if (visible) studio.renew()
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    onAvailableChanged: if (available) requestPaint()
                    onPaint: {
                        const ctx = getContext("2d"), l = root.lesson, k = easel.k
                        ctx.clearRect(0, 0, width, height)
                        if (!l || !root.lessonArea) return
                        const trace = (e) => {
                            ctx.beginPath()
                            for (let i = 0, start = true; i < e.length; i += 2) {
                                if (e[i] > Paint.W) { ctx.closePath(); start = true; continue }
                                const x = (e[i] - easel.ox) * k, y = (e[i + 1] - easel.oy) * k
                                if (start) ctx.moveTo(x, y); else ctx.lineTo(x, y)
                                start = false
                            }
                            ctx.closePath()
                        }
                        ctx.lineJoin = "round"; ctx.lineWidth = 1; ctx.strokeStyle = studio.darkPaper ? "rgba(245,245,239,0.34)" : "rgba(97,110,105,0.55)"
                        for (let i = root.lessonDone + 1; i < l.areas.length; i++) { trace(l.areas[i].edge); ctx.stroke() }
                        // (a breath of its own paint: where that is laid on, it does not show)
                        trace(root.lessonArea.edge)
                        ctx.globalAlpha = 0.24; ctx.fillStyle = root.easelErasing ? Paint.COLOURS[root.lessonArea.paint] : root.easelInk; ctx.fill(); ctx.globalAlpha = 1
                        ctx.lineWidth = 4.5; ctx.strokeStyle = String(root.paper); ctx.stroke()
                        ctx.lineWidth = 2; ctx.strokeStyle = String(root.ink); ctx.stroke()
                    }
                }
                Item {                                                // and the dot that shows the way through it: three times, then it waits for you
                    id: wayDot
                    objectName: "studio.lead"
                    property var legs: []
                    function plot() {                                 // [x, y, x, y, painting, from, to]: a rest at the start of each way, and quickly on to the next
                        const out = []; let at = 0, last = null
                        const leg = (a, b, c, d, down, whole) => { out.push([a, b, c, d, down, at, at + whole]); at += whole }
                        for (const w of root.lessonWays) {
                            if (last) leg(last[0], last[1], w[0], w[1], false, 60 + Math.hypot(w[0] - last[0], w[1] - last[1]) / 3)
                            leg(w[0], w[1], w[0], w[1], true, 190)
                            for (let i = 2; i < w.length; i += 2) leg(w[i - 2], w[i - 1], w[i], w[i + 1], true, Math.max(1, Math.hypot(w[i] - w[i - 2], w[i + 1] - w[i - 1])))
                            last = [w[w.length - 2], w[w.length - 1]]
                        }
                        legs = out
                        if (leading.running) leading.restart()
                    }
                    Connections { target: root; function onLessonWaysChanged() { wayDot.plot() } }
                    readonly property real whole: legs.length ? legs[legs.length - 1][6] : 0
                    property real gone: 0
                    readonly property var at: { for (const l of legs) if (gone < l[6]) { const t = (gone - l[5]) / (l[6] - l[5]); return [l[0] + (l[2] - l[0]) * t, l[1] + (l[3] - l[1]) * t, l[4]] } return null }
                    readonly property bool leads: !!root.lessonArea && studio.shown && !root.easelLiveN && !studio.open && !studio.turned && whole > 0
                    readonly property real d: Math.max(9, root.easelBreadth * easel.k)
                    visible: leads && !!at && at[2]
                    x: (at ? (at[0] - easel.ox) * easel.k : 0) - d / 2; y: (at ? (at[1] - easel.oy) * easel.k : 0) - d / 2; width: d; height: d
                    Rectangle { anchors.fill: parent; radius: width / 2; color: root.thin(root.signal, 0.55); border.color: root.ink; border.width: 1.5 }
                    SequentialAnimation {
                        id: leading
                        running: wayDot.leads; loops: 3
                        onStopped: wayDot.gone = wayDot.whole
                        PauseAnimation { duration: 350 }
                        NumberAnimation { target: wayDot; property: "gone"; from: 0; to: wayDot.whole; duration: Math.max(500, wayDot.whole / 0.85) }
                        PauseAnimation { duration: 900 }
                    }
                }
                Text { textFormat: Text.PlainText                    // the first time only
                    objectName: "studio.first"
                    visible: opacity > 0.01; opacity: !studio.begun && !root.lesson && !root.easelStrokes.length && !root.easelLiveN ? 0.8 : 0
                    Behavior on opacity { NumberAnimation { duration: 160 } }
                    anchors.centerIn: parent; text: Lang.t(root.easelWith === Paint.WORDS ? "Type your words, then press here." : "Press here and draw."); font.family: root.serif; font.italic: true; font.pixelSize: Math.max(20, sheetBox.height * 0.045); color: root.easelPaper === "1" || root.easelPaper === "6" || root.easelPaper === "a" ? root.fog : root.grey
                }
                Rectangle {                                           // while you set the width: as wide as that, on the sheet
                    objectName: "studio.asWide"
                    anchors.centerIn: parent; width: Math.max(1, root.easelBreadth * easel.k * (root.easelWith === 1 ? 1.5 : root.easelWith === 3 ? 3.4 : 1)); height: width; radius: width / 2
                    color: root.easelErasing ? root.grey : root.easelInk; border.color: Paint.isDim(root.easelInk) === (root.easelPaper === "1" || root.easelPaper === "6" || root.easelPaper === "a") ? root.fog : "transparent"
                    visible: opacity > 0.01; opacity: widthSlide.pulling && root.easelWith !== Paint.WORDS ? root.easelAlpha : 0
                    Behavior on opacity { NumberAnimation { duration: 140 } }
                }
                Item {                                                // the brush itself, as large as it is, where the pointer is
                    id: ring
                    readonly property real d: Math.max(3, root.easelBreadth * easel.k * (root.easelWith === 1 ? 1.5 : root.easelWith === 3 ? 3.4 : 1))
                    visible: brushAt.over && Paint.isHand(root.easelWith) && root.easelWith !== Paint.CUT && d > 7
                    x: brushAt.px - d / 2; y: brushAt.py - d / 2; width: d; height: d
                    Rectangle { anchors.fill: parent; radius: width / 2; color: "transparent"; border.color: root.paper; opacity: 0.75 }
                    Rectangle { anchors.fill: parent; anchors.margins: 1; radius: width / 2; color: "transparent"; border.color: root.ink; opacity: 0.75 }
                }
                MouseArea {
                    id: brushAt
                    objectName: "studio.board"
                    property real px: 0
                    property real py: 0
                    property bool over: containsMouse
                    property var dragged: null                        // the sheet is being pushed about: where that began
                    anchors.fill: parent; hoverEnabled: true; preventStealing: true; acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    cursorShape: dragged ? Qt.ClosedHandCursor : root.easelWith === Paint.WORDS ? Qt.IBeamCursor : root.easelWith >= Paint.BUCKET ? Qt.PointingHandCursor : Qt.CrossCursor
                    onPressed: m => {
                        px = m.x; py = m.y; studio.open = ""; studio.turned = false; root.forceActiveFocus()
                        if (m.button !== Qt.LeftButton) { dragged = [m.x, m.y, easel.ox, easel.oy]; return }
                        if (root.easelWith === Paint.WORDS && !/\S/.test(root.easelText)) { root.easelNote = "Type the words first, in the box on the left. Then press on the sheet where they go."; if (studio.large) studio.open = "kinds"; words.forceActiveFocus(); return }
                        const x = easel.ox + m.x / easel.k, y = easel.oy + m.y / easel.k
                        if (m.modifiers & Qt.AltModifier) { root.easelTake(Math.round(x), Math.round(y)); return }
                        root.easelDown(x, y); if (root.easelLive.length) studio.begun = true
                    }
                    onPositionChanged: m => {
                        px = m.x; py = m.y
                        if (dragged) { easel.lookAt(easel.zoom, dragged[2] - (m.x - dragged[0]) / easel.k, dragged[3] - (m.y - dragged[1]) / easel.k); return }
                        if (pressed) root.easelMove(easel.ox + m.x / easel.k, easel.oy + m.y / easel.k, (m.modifiers & Qt.ShiftModifier) !== 0)
                    }
                    onReleased: m => { if (dragged) { dragged = null; return } root.easelUp(easel.ox + m.x / easel.k, easel.oy + m.y / easel.k) }
                    onCanceled: { dragged = null; root.easelUp() }
                    // two fingers push the sheet about; with Ctrl or Cmd, and with a mouse's wheel, it comes closer
                    onWheel: (w) => {
                        w.accepted = true
                        const touch = w.pixelDelta.x !== 0 || w.pixelDelta.y !== 0
                        if ((w.modifiers & (Qt.ControlModifier | Qt.MetaModifier)) || !touch) easel.zoomTo(easel.zoom * Math.pow(1.0018, touch ? w.pixelDelta.y * 2 : w.angleDelta.y), w.x, w.y)
                        else if (easel.zoom > 1) easel.lookAt(easel.zoom, easel.ox - w.pixelDelta.x / easel.k, easel.oy - w.pixelDelta.y / easel.k)
                    }
                }
                PinchHandler { target: null; property real from: 1; onActiveChanged: if (active) from = easel.zoom; onActiveScaleChanged: if (active) easel.zoomTo(from * activeScale, centroid.position.x, centroid.position.y) }
                Rectangle { anchors.fill: parent; color: "transparent"; border.color: Qt.rgba(245 / 255, 245 / 255, 239 / 255, 0.16); visible: root.easelPaper === "1" || root.easelPaper === "6" }      // (dark paper on the dark table: the light on its edge)
            }
        }

        // --- your pictures, and other readers': they stand on the bench over the left of the sheet, and go back when you draw
        Rectangle {
            id: hall
            objectName: "studio.pictures"
            z: 2
            visible: opacity > 0.01; opacity: studio.turned ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 130 } }
            x: studio.benchLeft; y: studio.sheetTop; width: studio.wide ? 392 : 340; height: sheetBox.height
            color: root.ink; border.color: studio.line
            Lift {}
            Rectangle { width: parent.width; height: 1; color: root.thin(root.paper, 0.55) }
            MouseArea { anchors.fill: parent; onPressed: studio.open = ""; onWheel: (w) => { w.accepted = true } }
            readonly property real edge: studio.low ? 14 : 18
            readonly property real each: Math.floor((width - 2 * edge - 2 * 8) / 3)
            Display { x: hall.edge - 1; y: studio.low ? 10 : 14; size: studio.low ? 21 : 26; text: Lang.t("Pictures") }
            Tap { objectName: "studio.turnBack"; anchors.right: parent.right; anchors.rightMargin: hall.edge - 10; y: studio.low ? 9 : 15; words: Lang.t("Back to the sheet"); onTapped: studio.turned = false }
            Row {                                                     // what hangs (a frame of four boards when something does, else only its place)
                id: inFrame
                x: hall.edge; y: studio.low ? 44 : 60; spacing: 14
                Rectangle {
                    id: onWall
                    width: hall.each; height: Math.round(width / 1.483); color: root.hangingArt !== "" ? root.tan : "transparent"
                    border.color: studio.line; border.width: root.hangingArt !== "" ? 0 : 1
                    Repeater {                                        // the mitre at each corner
                        model: root.hangingArt !== "" ? 4 : 0
                        Rectangle { required property int index; readonly property bool east: index % 2 === 1; readonly property bool south: index > 1
                                    x: (east ? onWall.width - 2.5 : 2.5) - width / 2; y: (south ? onWall.height - 2.5 : 2.5) - height / 2; width: 7.1; height: 0.75; antialiasing: true; rotation: east === south ? 45 : -45; color: root.ink; opacity: 0.6 }
                    }
                    Rectangle { anchors.fill: parent; anchors.margins: 5; color: root.ink; visible: root.hangingArt !== "" }
                    Drawing { anchors.fill: parent; anchors.margins: 6; art: root.hangingArt; visible: root.hangingArt !== "" }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter; spacing: 5
                    Label { text: Lang.t("In the frame"); color: root.grey; size: 10 }
                    Text { textFormat: Text.PlainText; visible: root.hangingArt === ""; width: hall.width - 2 * hall.edge - onWall.width - 14; wrapMode: Text.Wrap; font.family: root.sans; font.pixelSize: 13; color: root.fog; text: Lang.t("Nothing hangs on the wall yet.") }
                    Tap { objectName: "studio.unhang"; visible: root.hangingArt !== ""; boxed: true; words: Lang.t("Take it off the wall"); onTapped: root.hang("") }
                }
            }
            Scroll {
                id: rolls
                x: hall.edge; y: inFrame.y + onWall.height + (studio.low ? 12 : 20); width: hall.width - 2 * hall.edge + gutter; height: parent.height - y - (picks.visible ? picks.height + 22 : 8); gutter: 10
                contentHeight: rollsCol.implicitHeight + 8
                Column {
                    id: rollsCol
                    width: rolls.inner; spacing: 8
                    Label { text: Lang.t("Yours  ·  " + root.myPictures.length + " of " + root.myPicturesMax); color: root.grey; size: 10 }
                    Text { textFormat: Text.PlainText; visible: root.myPictures.length === 0; width: parent.width; wrapMode: Text.Wrap; font.family: root.sans; font.pixelSize: 13; lineHeight: 1.35; lineHeightMode: Text.ProportionalHeight; color: root.fog
                           text: Lang.t("Nothing kept yet. Paint on the sheet and hang it.") }
                    Grid {
                        columns: 3; spacing: 8
                        Repeater {
                            model: root.myPictures
                            Thumb { required property var modelData; required property int index; objectName: "studio.mine." + index; keeps: true; picture: modelData; width: onWall.width; height: onWall.height }
                        }
                    }
                    Item { width: 1; height: 6 }
                    Label { text: Lang.t("From other readers  ·  " + root.otherPictures.length); color: root.grey; size: 10 }
                    Text { textFormat: Text.PlainText; visible: root.otherPictures.length === 0; width: parent.width; wrapMode: Text.Wrap; font.family: root.sans; font.pixelSize: 13; lineHeight: 1.35; lineHeightMode: Text.ProportionalHeight; color: root.fog
                           text: Lang.t(!root.gallery ? "Inside Parallel Shelf, pictures other readers share show up here."
                               : root.gallery.listening ? "No one has shared a picture yet." : "Not listening yet: Logos Messaging is still starting.") }
                    Grid {
                        columns: 3; spacing: 8
                        Repeater {
                            model: root.otherPictures
                            Thumb { required property var modelData; required property int index; objectName: "studio.other." + index; keeps: true; picture: modelData; width: onWall.width; height: onWall.height }
                        }
                    }
                }
            }
            Column {
                id: picks
                x: hall.edge; anchors.bottom: parent.bottom; anchors.bottomMargin: studio.low ? 12 : 16; width: hall.width - 2 * hall.edge; spacing: 9
                visible: !!root.pickedPicture
                Rectangle { width: parent.width; height: 1; color: studio.dim }
                Meta { width: parent.width; wrapMode: Text.Wrap; font.pixelSize: 11
                       text: Lang.t(!root.pickedPicture ? "" : (root.pickedPicture.mine ? "Yours" : "From another reader") + " · " + root.ago(root.pickedPicture.at)
                           + (root.pickedPicture.mine ? (root.pickedPicture.sent ? " · shared" : root.pickedPicture.shared ? " · waiting to be sent" : " · only here") : "")) }
                // Two rows, each thing in a place of its own: what you do with the picture here; then what sends it to other
                // readers and, apart at the far end, what takes it away. One that is not there leaves its place empty, and
                // the others stay where they are.
                Row {
                    spacing: 6
                    Btn { objectName: "studio.pick.work"; outlined: true; label: Lang.t("Work on it"); onClicked: root.workOn(root.pickedPicture.art) }
                    Btn { objectName: "studio.pick.hang"; outlined: true; arrow: false; label: Lang.t("Hang it"); visible: !!root.pickedPicture && root.pickedPicture.art !== root.hangingArt; onClicked: root.hang(root.pickedPicture.art) }
                }
                Item {
                    width: parent.width; height: pickRemove.height
                    Btn { objectName: "studio.pick.share"; outlined: true; arrow: false; label: Lang.t("Share with readers")
                          visible: !!root.pickedPicture && root.pickedPicture.mine && !root.pickedPicture.shared; onClicked: root.sharePicture(root.picked) }
                    Btn { id: pickRemove; objectName: "studio.pick.remove"; anchors.right: parent.right; outlined: true; arrow: false
                          label: Lang.t(!root.pickedPicture ? "" : !root.pickedPicture.mine ? "Hide it" : root.pickedPicture.shared ? "Take it down" : "Delete")
                          onClicked: root.removePicture(root.picked) }
                }
            }
        }

        // --- the drawers. Each comes out beside what opens it, and goes back when you draw, press Esc or press that again.
        Drawer {                                                      // every colour: the whole box, any other, and its number
            objectName: "studio.coloursBox"
            kind: "colours"
            width: 268; height: allCol.implicitHeight + 28
            x: paints.x - 8 - width; y: Math.max(8, Math.min(paints.y, bench.y - 10 - height))
            Column {
                id: allCol
                x: 14; y: 14; width: parent.width - 28; spacing: studio.low ? 9 : 13
                Grid {                                                // the box of paints
                    id: box
                    columns: 8; spacing: 3
                    readonly property int tall: studio.low ? 22 : 27
                    function wide(i) { const c = i % 8, w = allCol.width + spacing; return Math.round((c + 1) * w / 8) - Math.round(c * w / 8) - spacing }
                    Repeater {
                        model: Paint.COLOURS_SHOWN
                        Swatch { required property int modelData; required property int index; objectName: "studio.colour." + modelData; width: box.wide(index); height: box.tall; gap: box.spacing; paint: Paint.COLOURS[modelData]
                                 on: !root.easelErasing && !root.easelAny && root.easelColour === root.digit(modelData); onTapped: root.easelPaint(modelData) }
                    }
                }
                Item {                                                // any colour: how full across, how light down
                    objectName: "studio.field"
                    width: allCol.width; height: studio.low ? 110 : 150
                    Rectangle { anchors.fill: parent; gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: "#FFFFFF" } GradientStop { position: 1; color: Qt.hsva(studio.hue, 1, 1, 1) } } }
                    Rectangle { anchors.fill: parent; gradient: Gradient { GradientStop { position: 0; color: "#00000000" } GradientStop { position: 1; color: "#FF000000" } } }
                    Rectangle { x: studio.full * (parent.width - 1) - 6; y: (1 - studio.light) * (parent.height - 1) - 6; width: 13; height: 13; radius: 7; color: "transparent"; border.color: root.ink; border.width: 3
                                Rectangle { anchors.fill: parent; anchors.margins: 1; radius: width / 2; color: "transparent"; border.color: root.paper; border.width: 1.5 } }
                    MouseArea { anchors.fill: parent; preventStealing: true; cursorShape: Qt.CrossCursor
                                function at(m) { studio.full = Math.max(0, Math.min(1, m.x / width)); studio.light = Math.max(0, Math.min(1, 1 - m.y / height)); studio.mix() }
                                onPressed: m => { root.forceActiveFocus(); at(m) } onPositionChanged: m => at(m) }
                }
                Item {                                                // the hue under it
                    objectName: "studio.hue"
                    width: allCol.width; height: 14
                    Rectangle { anchors.fill: parent; gradient: Gradient { orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: "#FF0000" } GradientStop { position: 1 / 6; color: "#FFFF00" } GradientStop { position: 2 / 6; color: "#00FF00" } GradientStop { position: 3 / 6; color: "#00FFFF" }
                                GradientStop { position: 4 / 6; color: "#0000FF" } GradientStop { position: 5 / 6; color: "#FF00FF" } GradientStop { position: 1; color: "#FF0000" } } }
                    Rectangle { x: Math.round(studio.hue * (parent.width - 1)) - 3; y: -2; width: 7; height: parent.height + 4; color: "transparent"; border.color: root.ink; border.width: 2
                                Rectangle { anchors.fill: parent; anchors.margins: 1; color: "transparent"; border.color: root.paper } }
                    MouseArea { anchors.fill: parent; anchors.margins: -3; preventStealing: true; cursorShape: Qt.PointingHandCursor
                                function at(m) { studio.hue = Math.max(0, Math.min(0.9999, (m.x - 3) / allCol.width)); if (studio.full < 0.05) studio.full = 0.8; if (studio.light < 0.1) studio.light = 0.8; studio.mix() }
                                onPressed: m => { root.forceActiveFocus(); at(m) } onPositionChanged: m => at(m) }
                }
                Item {                                                // its number, to type one
                    width: allCol.width; height: 28
                    Label { anchors.verticalCenter: parent.verticalCenter; text: Lang.t("Number"); size: 10; color: root.grey }
                    Rectangle {
                        anchors.right: parent.right; width: 92; height: 28; color: "transparent"; border.color: hex.activeFocus ? root.signal : studio.line
                        TextInput {
                            id: hex
                            objectName: "studio.hex"
                            anchors.fill: parent; anchors.leftMargin: 9; verticalAlignment: TextInput.AlignVCenter; clip: true; maximumLength: 7; selectByMouse: true
                            font.family: root.mono; font.pixelSize: 12; font.capitalization: Font.AllUppercase; color: root.paper; selectionColor: root.moss
                            readonly property string now: root.easelInk
                            onNowChanged: if (!activeFocus) text = now
                            Component.onCompleted: text = now
                            onTextEdited: { const m = /^#?([0-9a-fA-F]{6})$/.exec(text); if (m) root.easelMix("#" + m[1].toUpperCase()) }
                            onActiveFocusChanged: if (!activeFocus) text = now
                            Keys.onReturnPressed: root.forceActiveFocus()
                            Keys.onEscapePressed: root.forceActiveFocus()
                        }
                    }
                }
            }
        }
        Drawer {                                                      // the mirror: what you draw comes out twice, four, six or eight times
            objectName: "studio.helpersBox"
            kind: "helpers"; under: !studio.beside
            width: 252; height: 86
            x: studio.beside ? sheetSide.x - 8 - width : Math.min(studio.sheetRight - width, sheetSide.x + helpTap.x - 10); y: studio.beside ? studio.sheetTop : studio.stripH - 2
            Column {
                id: helpCol
                x: 13; y: 13; width: parent.width - 26; spacing: 9
                Item { width: parent.width; height: 14
                       Label { text: Lang.t("Mirror"); size: 10; color: root.grey }
                       Label { anchors.right: parent.right; text: Lang.t(["Off", "Left and right", "Four quarters", "Six turns", "Eight turns"][root.easelMirror]); size: 10; color: root.easelMirror ? root.signal : root.fog } }
                Row {
                    spacing: -1
                    function wide(i) { return Math.round((i + 1) * (helpCol.width - 1) / 5) - Math.round(i * (helpCol.width - 1) / 5) + 1 }
                    Repeater {
                        model: 5
                        Tap { required property int index; objectName: index === (root.easelMirror + 1) % 5 ? "studio.mirror" : "studio.mirror." + index; boxed: true; width: parent.wide(index); height: 36; mark: index ? "mirror" + index : ""; words: Lang.t(index ? "" : "Off"); on: root.easelMirror === index
                              key: index === (root.easelMirror + 1) % 5 ? "X" : ""; name: ["No mirror", "Left and right", "Four quarters", "Six turns", "Eight turns"][index]; onTapped: studio.mirrorTo(index) }
                    }
                }
            }
        }
        Drawer {                                                      // learn to draw: the pictures, over the sheet; those with the lambda stand in the last row
            id: learnBox
            objectName: "studio.learnBox"
            kind: "learn"; under: true
            x: studio.sheetLeft; y: studio.sheetTop; width: sheetBox.width; height: sheetBox.height
            readonly property real edge: studio.low ? 14 : 24
            readonly property int rows: Math.ceil(Lessons.ALL.length / 5)
            readonly property real nameH: studio.low ? 17 : 24
            readonly property real roomFor: learnFoot.y - learnSay.y - learnSay.height - (studio.low ? 12 : 28)          // for the rows, between what is said and the foot
            readonly property real each: Math.floor(Math.min((width - 2 * edge - 4 * 10) / 5, ((roomFor - (rows - 1) * learnGrid.rowSpacing) / rows - nameH) * 1.483))
            Display { id: learnHead; x: learnBox.edge - 1; y: studio.low ? 9 : 18; size: studio.low ? 21 : 30; text: Lang.t("Learn to draw") }
            Tap { objectName: "studio.learn.back"; anchors.right: parent.right; anchors.rightMargin: learnBox.edge - 10; y: studio.low ? 9 : 20; words: Lang.t("Back to the sheet"); onTapped: studio.open = "" }
            Text { textFormat: Text.PlainText; id: learnSay; x: learnBox.edge; y: learnHead.y + learnHead.height + (studio.low ? 2 : 6); width: parent.width - 2 * x; wrapMode: Text.Wrap; font.family: root.sans; font.pixelSize: studio.low ? 12 : 14; color: root.fog
                   text: Lang.t("Easy mode. Fill one area at a time and follow the dot. What you paint stays as it is.") }
            Grid {
                id: learnGrid
                x: Math.round((learnBox.width - 5 * learnBox.each - 4 * columnSpacing) / 2); y: Math.round(learnSay.y + learnSay.height + Math.max(6, (learnFoot.y - learnSay.y - learnSay.height - height) / 2))
                columns: 5; columnSpacing: Math.min(24, (learnBox.width - 2 * learnBox.edge - 5 * learnBox.each) / 4); rowSpacing: studio.low ? 3 : 12
                Repeater {
                    model: learnBox.visible ? Lessons.ALL.length : 0
                    Item {
                        id: lessonOf
                        required property int index
                        readonly property var it: Lessons.ALL[index]
                        readonly property bool known: root.lessonsKnown.indexOf(it.key) >= 0
                        objectName: "studio.lesson." + it.key
                        width: learnBox.each; height: lessonPic.height + learnBox.nameH
                        Drawing { id: lessonPic; width: parent.width; height: Math.round(width / 1.483); art: Lessons.artOf(lessonOf.it) }
                        Rectangle { anchors.fill: lessonPic; color: "transparent"; border.color: root.lessonKey === lessonOf.it.key || lessonHere.hovered ? root.signal : studio.line; border.width: root.lessonKey === lessonOf.it.key ? 2 : 1 }
                        Rectangle { visible: lessonOf.known; width: knownWord.implicitWidth + 8; height: 13; anchors.bottom: lessonPic.bottom; color: root.ink
                                    Text { textFormat: Text.PlainText; id: knownWord; anchors.centerIn: parent; font.family: root.mono; font.pixelSize: 8; font.weight: root.labelWeight; color: root.signal; text: Lang.t("DONE") } }
                        Text { textFormat: Text.PlainText; y: lessonPic.height + (studio.low ? 2 : 5); width: parent.width; elide: Text.ElideRight; font.family: root.sans; font.pixelSize: studio.low ? 11 : 13; color: lessonHere.hovered ? root.paper : root.fog; text: Lang.t(lessonOf.it.name) }
                        HoverHandler { id: lessonHere; cursorShape: Qt.PointingHandCursor }
                        TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { root.forceActiveFocus(); studio.open = ""; root.learn(lessonOf.it.key) } }
                    }
                }
            }
            Item {
                id: learnFoot
                x: learnBox.edge; width: parent.width - 2 * x; height: anyOne.height; anchors.bottom: parent.bottom; anchors.bottomMargin: studio.low ? 10 : 20
                Btn { id: anyOne; objectName: "studio.learn.any"; arrow: false; outlined: true; label: Lang.t("Pick one for me"); onClicked: { studio.open = ""; root.learn(Lessons.another(root.lessonsKnown, root.lessonKey)) } }
                Text { textFormat: Text.PlainText; anchors.left: anyOne.right; anchors.leftMargin: 14; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; font.family: root.sans; font.pixelSize: 12; color: root.grey
                       text: Lang.t(root.easelStrokes.length ? "What is on the sheet now comes back with Undo." : root.lessonsKnown.length ? root.lessonsKnown.length + " of " + Lessons.ALL.length + " done." : "") }
            }
        }
        Drawer {                                                      // the papers
            objectName: "studio.papersBox"
            kind: "paper"; under: !studio.beside
            width: papersCol.implicitWidth + 28; height: papersCol.implicitHeight + 28
            x: studio.beside ? sheetSide.x - 8 - width : Math.min(studio.sheetRight - width, sheetSide.x + paperTap.x - 10); y: studio.beside ? studio.sheetTop : studio.stripH - 2
            Grid {
                id: papersCol
                x: 14; y: 14; columns: 4; spacing: 6
                Repeater {
                    model: Paint.PAPERS_SHOWN
                    PaperBit {
                        id: sheetOf
                        required property int modelData
                        objectName: "studio.paper." + modelData
                        width: 62; height: 42; paper: root.digit(modelData); on: root.easelPaper === paper
                        HoverHandler { cursorShape: Qt.PointingHandCursor; onHoveredChanged: studio.named(sheetOf, Paint.PAPER_NAMES[sheetOf.modelData], "", hovered) }
                        TapHandler { onTapped: root.easelPaper = sheetOf.paper }
                    }
                }
            }
        }
        Rectangle {                                                   // the name of what the pointer is on
            objectName: "studio.named"
            z: 4
            readonly property var of: studio.over && studio.over.item.visible ? studio.over : null
            visible: !!of && !root.easelLiveN && (of.name !== "" || of.key !== "")
            width: nameRow.implicitWidth + 18 - (of && of.key ? (of.name ? 5 : 10) : 0); height: 28; color: root.ink; border.color: root.outline
            readonly property var at: {
                if (!of) return [0, 0]
                const p = of.item.mapToItem(studio, 0, 0), w = of.item.width, h = of.item.height, mid = p.y + h / 2 - height / 2
                if (p.y >= bench.y) return [Math.max(6, Math.min(studio.width - width - 6, p.x + w / 2 - width / 2)), bench.y - height - 4]
                if (p.y >= studio.sheetTop && p.x < tray.x + tray.width && tray.visible) return [Math.max(p.x + w, tray.x + tray.width + 8) + 5, mid]
                if (paints.visible && p.y >= paints.y && p.x >= paints.x && p.x + w <= paints.x + paints.width || studio.beside && p.x >= studio.sheetRight) return [Math.min(p.x, p.x >= studio.sheetRight && studio.beside ? p.x : paints.x) - width - 6, mid]
                if (studio.beside && p.x + w <= studio.sheetLeft) return [p.x + w + 6, mid]
                return [Math.max(6, Math.min(studio.width - width - 6, p.x + w / 2 - width / 2)), p.y + h + 5]
            }
            x: Math.round(at[0]); y: Math.round(at[1])
            Row { id: nameRow; x: parent.of && !parent.of.name ? 4 : 9; anchors.verticalCenter: parent.verticalCenter; spacing: 10
                  Text { textFormat: Text.PlainText; anchors.verticalCenter: parent.verticalCenter; visible: text !== ""; text: studio.over ? studio.over.name : ""; font.family: root.sans; font.pixelSize: 12; color: root.paper }
                  Key { anchors.verticalCenter: parent.verticalCenter; visible: cap !== ""; cap: studio.over ? studio.over.key : "" } }
        }
    }

    // The art collection: you paint here, and here is every picture there is, yours and what other readers have shared. At the
    // left the sheet on the easel, with the tools and the colours under it (each of them sits you down with it in your hand);
    // a picture you choose at the right is seen large in its place. The easel, the canvases by the door and the most liked
    // picture all open this page.
    Screen {
        id: collectionCard
        objectName: "collection"
        at: "collection"; name: "collection"; kicker: "05  ·  Made by readers"; title: Lang.t("The Art")
        sub: "Yours stay on this machine until you share them. Shared, they carry no name, but the node that passes them on can see your network address. Nobody checks what others share: hide what you do not like."
        countLine: root.pictures.length === 0 ? "" : root.myPictures.length + (root.myPictures.length === 1 ? " picture is" : " pictures are") + " yours  ·  " + root.otherPictures.length + " from other readers"
        readonly property var house: ({ id: "logos", art: Lessons.HOUSE, at: 0, mine: false, house: true })          // the one that hangs here from the start
        readonly property var seen: root.pickedPicture || (root.picked === house.id ? house : null)
        readonly property bool twoUp: bodyWidth >= 640          // both halves side by side, else one under the other
        readonly property bool roomy: bodyHeight >= 440
        // both halves have a name over them, and begin on one line under it (told by the page's width alone: the sheet's size goes by it)
        readonly property int headLines: twoUp && bodyWidth < 740 || bodyWidth < 460 ? 2 : 1
        readonly property real headTall: 30 + headLines * 17 + 8
        function paint(tool, colour) { root.openStudio(false); if (tool >= 0) root.easelPick(tool); if (colour >= 0) root.easelPaint(colour) }
        onShownChanged: if (shown && root.picked && root.picked !== root.artAsked) root.picked = ""; else if (!shown) root.artAsked = ""
        foot: [
            Btn { objectName: "easel.studio"; label: Lang.t("Sit down at the easel"); onClicked: collectionCard.paint(-1, -1) },
            Btn { objectName: "easel.learn"; outlined: true; arrow: false; visible: !collectionCard.seen; label: Lang.t("Learn to draw"); onClicked: { root.openStudio(false); studio.open = "learn" } },
            Btn { objectName: "easel.pictures"; outlined: true; arrow: false; visible: !collectionCard.seen && root.myPictures.length > 0 && collectionCard.wide; label: Lang.t("Your pictures"); onClicked: root.openStudio(true) },
            Btn { objectName: "collection.hang"; outlined: true; arrow: false; label: Lang.t("Hang it in the frame"); visible: !!collectionCard.seen && collectionCard.seen.art !== root.hangingArt; onClicked: root.hang(collectionCard.seen.art) },
            Btn { objectName: "collection.share"; outlined: true; arrow: false; label: Lang.t("Share with readers"); visible: root.live && !!collectionCard.seen && collectionCard.seen.mine && !collectionCard.seen.shared; onClicked: { root.sharePicture(collectionCard.seen.id); root.say(root.easelNote) } }
        ]
        tall: Math.max(artLeft.y + artLeft.height, herStrip.y + herStrip.height)

        ArtHead {
            objectName: "collection.head.left"; width: collectionLarge.width; lines: collectionCard.headLines
            title: Lang.t(collectionCard.seen ? "The picture you chose" : "The easel")
            words: Lang.t(!collectionCard.seen ? "Yours alone until you share it."
                 : !collectionLike.visible || collectionLike.still ? "Press it again to put it back."
                 : collectionLike.on ? "You like it, and the count shows it." : "Do you like it? Press the heart.")
        }
        ArtHead {
            objectName: "collection.head"; x: artRight.x; y: artRight.y; width: artRight.width; lines: collectionCard.headLines
            title: Lang.t("The collection")
            words: Lang.t(root.live && root.likes && root.otherPictures.length ? "Give a like to those you enjoy: the most liked one hangs by the door."
                 : "Every picture there is: yours, and those other readers share.")
        }
        Item {
            id: artLeft
            y: collectionCard.headTall
            width: collectionLarge.width; height: collectionCard.seen ? collectionLarge.height + 34 : artColours.y + artColours.height + 4
            // the sheet as it stands on the easel, or the picture you chose
            Rectangle {
                id: collectionLarge
                objectName: "easel.sheet"
                readonly property real under: 14 + 2 * artTools.tall + 6 + 14 + 24 + 6           // what stands below it
                width: collectionCard.twoUp ? Math.round(Math.max(collectionCard.bodyWidth * (collectionCard.wide ? collectionCard.roomy ? 0.34 : 0.28 : 0.41), Math.min(collectionCard.bodyWidth * 0.48, (collectionCard.bodyHeight - collectionCard.headTall - under) * 1.484))) : Math.min(collectionCard.bodyWidth, 460)
                height: Math.round(width / 1.484); color: root.paper; border.color: sheetHere.hovered && !collectionCard.seen ? root.signal : root.outline
                SmallShade { }
                Drawing { objectName: "collection.large"; anchors.fill: parent; anchors.margins: 1; visible: art !== ""
                          art: !collectionCard.visible ? "" : collectionCard.seen ? collectionCard.seen.art : root.easelStrokes.length ? root.easelArt : "" }
                Column {
                    anchors.centerIn: parent; spacing: 4; visible: !collectionCard.seen && !root.easelStrokes.length
                    Display { anchors.horizontalCenter: parent.horizontalCenter; size: 34; color: root.ink; text: Lang.t("Paint something") }
                    Small { anchors.horizontalCenter: parent.horizontalCenter; font.pixelSize: 14; color: root.moss; text: Lang.t("Press the sheet, a tool or a colour.") }
                }
                HoverHandler { id: sheetHere; enabled: !collectionCard.seen; cursorShape: Qt.PointingHandCursor }
                TapHandler { enabled: !collectionCard.seen; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: collectionCard.paint(-1, -1) }
            Like { id: collectionLike; objectName: "collection.like"; y: parent.height + 6; anchors.right: parent.right
                   readonly property int n: root.likesOf(collectionCard.seen)
                   still: !!collectionCard.seen && (collectionCard.seen.mine || !!collectionCard.seen.house); visible: root.live && !!root.likes && !!collectionCard.seen && (!still || n > 0)
                   on: root.likesPicture(collectionCard.seen); words: Lang.t(n ? root.countLikes(n) : "Like"); onTapped: root.likePicture(collectionCard.seen) }
                Meta { visible: !!collectionCard.seen; y: parent.height + 12; width: parent.width - (collectionLike.visible ? collectionLike.width + 20 : 0); maximumLineCount: 1; elide: Text.ElideRight
                       text: Lang.t(!collectionCard.seen ? "" : collectionCard.seen.house ? "Hangs here from the start" + (collectionCard.seen.art === root.hangingArt ? "  ·  hangs in the frame" : "") : (root.mostLiked && collectionCard.seen.id === root.mostLiked.id ? "Hangs by the door  ·  " : "") + (collectionCard.seen.mine ? "Yours" : "From another reader") + "  ·  " + root.ago(collectionCard.seen.at)
                           + (collectionCard.seen.art === root.hangingArt ? "  ·  hangs in the frame" : "")
                           + (collectionCard.seen.mine ? (collectionCard.seen.sent ? "  ·  shared" : collectionCard.seen.shared ? "  ·  waiting to be sent" : "  ·  only on this machine") : "")) }
            }
            Grid {                                                   // what lies in the box: eight of the tools, each with a stroke of its own
                id: artTools
                readonly property real tall: collectionCard.roomy ? 38 : 30
                visible: !collectionCard.seen; y: collectionLarge.height + 14; columns: 4; spacing: 6
                Repeater {
                    model: [0, Paint.PENCIL, 2, 1, Paint.CHALK, Paint.WATER, 3, Paint.WORDS]
                    Rectangle {
                        id: oneTool
                        required property int modelData
                        objectName: "easel.tool." + modelData
                        readonly property color tone: toolHere.hovered ? root.signal : root.paper
                        width: Math.floor((collectionLarge.width - 18) / 4); height: artTools.tall; color: root.thin(root.night, 0.45); border.color: toolHere.hovered ? root.signal : root.rule
                        Text { textFormat: Text.PlainText; x: parent.width < 72 ? 5 : parent.width < 84 ? 6 : 9; width: parent.width - x - (parent.width < 72 ? 2 : 5) - (toolMark.visible ? toolMark.width : 0); anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                               font.family: root.sans; font.pixelSize: collectionLarge.width < 300 ? 10 : collectionLarge.width < 360 ? 11 : 12; color: oneTool.tone; text: Lang.t(Paint.nameOf(oneTool.modelData)) }
                        Canvas {
                            id: toolMark
                            visible: oneTool.width >= 112
                            anchors.right: parent.right; anchors.rightMargin: 5; anchors.verticalCenter: parent.verticalCenter; width: 26; height: 18
                            readonly property string tone: String(oneTool.tone)
                            onToneChanged: requestPaint()
                            onAvailableChanged: if (available) requestPaint()
                            onPaint: if (oneTool.modelData === Paint.WORDS) Paint.icon(getContext("2d"), width, height, oneTool.modelData, "1", false); else Paint.mark(getContext("2d"), width, height, oneTool.modelData, tone)
                        }
                        HoverHandler { id: toolHere; cursorShape: Qt.PointingHandCursor }
                        TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: collectionCard.paint(oneTool.modelData, -1) }
                    }
                }
            }
            Row {                                                    // and the twelve colours that lie open
                id: artColours
                visible: !collectionCard.seen; y: artTools.y + 2 * artTools.tall + 6 + 14; spacing: 6; height: 24
                Repeater {
                    model: Paint.COLOURS_FIRST
                    Rectangle {
                        id: oneColour
                        required property int modelData
                        objectName: "easel.colour." + modelData
                        width: (collectionLarge.width - 66) / 12; height: 24; color: Paint.COLOURS[modelData]; border.color: colourHere.hovered ? root.signal : root.outline; border.width: colourHere.hovered ? 2 : 1
                        HoverHandler { id: colourHere; cursorShape: Qt.PointingHandCursor }
                        TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: collectionCard.paint(-1, oneColour.modelData) }
                    }
                }
            }
        }

        Item { id: artRight; x: collectionCard.twoUp ? artLeft.width + (collectionCard.wide ? 36 : 24) : 0; y: collectionCard.twoUp ? 0 : artLeft.y + artLeft.height + 26; width: collectionCard.bodyWidth - x }
        Flow {
            id: collectionWall
            objectName: "collection.wall"
            x: artRight.x; y: artRight.y + collectionCard.headTall; width: artRight.width; spacing: 10
            // (as large as they all fit over the lessons, two across at the most; where they do not, small and many)
            readonly property int most: Math.max(2, Math.floor((width + 10) / 150))
            readonly property real room_: Math.max(collectionCard.bodyHeight, artLeft.y + artLeft.height) - collectionCard.headTall - herStrip.height - 28 - (root.pictures.length ? 0 : bareWords.height + 6)
            readonly property int across: { const n = root.pictures.length + 2; for (let a = 2; a < most; a++) if (Math.ceil(n / a) * (tallOf(a) + 10) - 10 <= room_) return a; return most }
            readonly property real each: wideOf(across)
            function wideOf(a) { return Math.floor((width - (a - 1) * 10) / a) }
            function tallOf(a) { return Math.round(wideOf(a) / 1.484) }
            Rectangle {                                              // the first is the sheet on your easel: it puts it back at the left
                objectName: "collection.sheet"
                readonly property bool on: !collectionCard.seen
                width: collectionWall.each; height: Math.round(width / 1.484); color: root.paper
                Drawing { anchors.fill: parent; art: collectionCard.visible && root.easelStrokes.length ? root.easelArt : ""; visible: art !== "" }
                Column {
                    anchors.centerIn: parent; spacing: 0; visible: !root.easelStrokes.length
                    Display { anchors.horizontalCenter: parent.horizontalCenter; size: collectionWall.each > 180 ? 30 : 22; color: root.ink; text: "+" }
                    Small { anchors.horizontalCenter: parent.horizontalCenter; font.pixelSize: 12; color: root.moss; text: Lang.t("Your sheet") }
                }
                Rim { on: parent.on }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.picked = "" }
            }
            Rectangle {                                              // the Logos picture, in a frame of wood
                objectName: "collection.logos"
                readonly property int bar: Math.max(5, Math.round(width * 0.034))
                width: collectionWall.each; height: Math.round(width / 1.484); color: Qt.tint(root.rust, root.thin(root.tan, 0.45))
                Rectangle { width: parent.width; height: 1; color: root.thin(root.paper, 0.35) }
                Rectangle { anchors.fill: parent; anchors.margins: parent.bar - 1; color: root.night }
                Drawing { anchors.fill: parent; anchors.margins: parent.bar; art: collectionCard.visible ? Lessons.HOUSE : "" }
                Rim { on: !!collectionCard.seen && !!collectionCard.seen.house }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.picked = root.picked === "logos" ? "" : "logos" }
            }
            Repeater {
                model: root.newestPictures
                Thumb { required property var modelData; required property int index; objectName: "collection." + index; picture: modelData; width: collectionWall.each; height: Math.round(width / 1.484) }
            }
        }
        Column {
            id: bareWords
            visible: !root.pictures.length; x: artRight.x; y: collectionWall.y + collectionWall.height + 14; width: artRight.width; spacing: 4
            Display { width: parent.width; size: 26; text: Lang.t("The rest of the wall is free.") }
            Small { width: parent.width; font.pixelSize: 14; color: root.fog
                    text: Lang.t(!root.gallery ? "Paint one at the easel and it stands here. Inside Parallel Shelf, pictures other readers share stand here too."
                        : root.gallery.listening ? "No one has shared a picture yet. Paint one at the easel, and it is the first." : "Not listening yet: Logos Messaging is still starting. Pictures other readers share will stand here.") }
        }
        // Bagira teaches, for whoever wants it: the next of her lessons, at the foot of the page
        Item {
            id: herStrip
            objectName: "easel.lessons"
            readonly property real least: root.pictures.length ? collectionWall.y + collectionWall.height + 24 : bareWords.y + bareWords.height + 16
            readonly property var next: Lessons.ALL.filter((l) => root.lessonsKnown.indexOf(l.key) < 0).concat(Lessons.ALL.filter((l) => root.lessonsKnown.indexOf(l.key) >= 0))
            readonly property int fits: Math.max(1, Math.min(4, Math.floor((width - stripFace.width - 14 - 168) / 98)))
            x: artRight.x; width: artRight.width; height: 86; y: collectionCard.twoUp ? Math.max(least, Math.max(collectionCard.bodyHeight, artLeft.y + artLeft.height) - height - 4) : least
            Rectangle { width: parent.width; height: 1; color: root.rule }
            Image { id: stripFace; objectName: "easel.bagira"; y: 14; height: 72; width: height * 822 / 768; source: "tex/bagira.png"; asynchronous: true; mipmap: true; smooth: true
                    Hat { } }
            Column {
                x: stripFace.width + 14; width: herLessons.x - x - 12; anchors.verticalCenter: stripFace.verticalCenter; spacing: 1
                Display { width: parent.width; size: 23; text: Lang.t("Draw with Bagira") }
                Small { width: parent.width; font.pixelSize: 12; color: root.fog; text: Lang.t("One area at a time.") }
            }
            Row {
                id: herLessons
                anchors.right: parent.right; y: 20; spacing: 8
                Repeater {
                    model: collectionCard.visible ? herStrip.fits : 0
                    Item {
                        id: hersOne
                        required property int index
                        readonly property var it: herStrip.next[index]
                        objectName: "easel.lesson." + index
                        width: 90; height: 61
                        Drawing { anchors.fill: parent; art: Lessons.artOf(hersOne.it) }
                        Rectangle { anchors.fill: parent; color: "transparent"; border.color: hersHere.hovered ? root.signal : root.outline; border.width: hersHere.hovered ? 2 : 1 }
                        HoverHandler { id: hersHere; cursorShape: Qt.PointingHandCursor }
                        TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { const key = hersOne.it.key; root.openStudio(false); root.learn(key) } }
                    }
                }
            }
        }
    }

    component HerWords: Item {             // what Bagira says about a game (its place is kept while she is silent)
        property alias text: hers.text
        readonly property bool truncated: hers.truncated
        height: 20
        Rectangle { visible: hers.visible; y: 7; width: 7; height: 7; color: root.signal }
        Label { id: hersWho; visible: hers.visible; x: 15; anchors.baseline: hers.baseline; text: Lang.t("BAGIRA"); font.pixelSize: 11; font.letterSpacing: 1.6; color: root.signal }
        Text { id: hers; visible: text !== ""; x: hersWho.width + 27; width: parent.width - x; textFormat: Text.PlainText; elide: Text.ElideRight; font.family: root.serif; font.pixelSize: 17; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 11; color: root.paper }          // (a long line in a narrow window: smaller, not cut)
    }
    // Under the hoop: the points, what Bagira says, and what to do.
    Rectangle {
        id: hoopCard
        objectName: "hoop.card"
        readonly property bool shown: root.atHoop
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom; anchors.bottomMargin: 40
        width: Math.min(640, root.width - 32); height: hoopWords.y + hoopWords.height + (dartsCard.low ? 12 : 16)
        color: root.card; border.color: root.rule
        opacity: shown ? 1 : 0; visible: opacity > 0.01; enabled: shown
        Behavior on opacity { NumberAnimation { duration: hoopCard.shown ? 380 : 180; easing.type: Easing.OutCubic } }
        Shade { }
        Lamplit { }
        MouseArea { anchors.fill: parent; onPressed: root.forceActiveFocus(); onWheel: (w) => { w.accepted = true } }
        CardClose { objectName: "hoop.close"; anchors.right: parent.right; anchors.rightMargin: 20; y: hoopWords.y; onClosed: root.shut(); Back { } }
        Column {
            id: hoopWords
            x: 20; y: dartsCard.low ? 12 : 16; width: parent.width - 40; spacing: dartsCard.low ? 6 : 10
            Label { color: root.signal; text: Lang.t("Hoop  ·  first to seven" + (hoopCard.width > 520 ? "  ·  a clean one counts two" : "")) }
            Item {
                width: parent.width; height: hoopScore.height
                Row { id: hoopScore; spacing: 26
                    Score { game: "hoop"; who: "you"; rest: hoop.game.points[0]; on: hoop.game.who === 0 }
                    Score { game: "hoop"; who: "Bagira"; rest: hoop.game.points[1]; on: hoop.game.who === 1 } }
                Btn { objectName: "hoop.new"; visible: !hoop.open; anchors.right: parent.right; anchors.bottom: parent.bottom; arrow: false; label: Lang.t("Play again"); onClicked: { root.forceActiveFocus(); root.toDunk() } }
            }
            HerWords { objectName: "hoop.words"; visible: !dartsCard.tight || hoop.words !== ""; width: parent.width; text: hoop.words }
            Small {
                visible: !dartsCard.tight || hoop.words === ""
                objectName: "hoop.says"; width: parent.width; height: 20; font.pixelSize: 14; color: root.fog; wrapMode: Text.NoWrap; elide: Text.ElideRight
                text: Lang.t(hoop.said !== "" ? hoop.said : !hoop.yours ? "Bagira's ball."
                    : hoop.keyed ? "Arrows aim. Hold Space, and let go when the bar meets the mark."
                    : "Point at the ring and hold. Let go when the bar meets the mark.")
            }
        }
    }

    // Under the dartboard: what is left, the turn's darts, and which game it is.
    Rectangle {
        id: dartsCard
        objectName: "darts.card"
        readonly property var g: darts.game
        readonly property bool shown: root.atDarts
        readonly property bool wide: width - 40 >= dartsLeft.width + 24 + dartsPick.width
        readonly property bool low: root.height < 560
        readonly property bool tight: root.height < 660             // (no line to spare: Bagira's words take the place of the other while she talks)
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom; anchors.bottomMargin: 40          // (the line at the foot of the window says what has come meanwhile)
        width: Math.min(Math.max(920, Math.ceil(dartsLeft.width + 24 + dartsPick.width) + 40), root.width - 32); height: dartsWords.y + dartsWords.height + (low ? 12 : 16)         // (920, or what one line of the score and the buttons takes)
        color: root.card; border.color: root.rule
        opacity: shown ? 1 : 0; visible: opacity > 0.01; enabled: shown
        Behavior on opacity { NumberAnimation { duration: dartsCard.shown ? 380 : 180; easing.type: Easing.OutCubic } }
        Shade { }
        Lamplit { }
        MouseArea { anchors.fill: parent; onPressed: root.forceActiveFocus(); onWheel: (w) => { w.accepted = true } }
        CardClose { objectName: "darts.close"; anchors.right: parent.right; anchors.rightMargin: 20; y: dartsWords.y; onClosed: root.shut(); Back { } }
        component Score: Row {                 // whose it is, and what is left
            id: score
            property string who
            property int rest
            property bool on: true
            property string game: "darts"
            spacing: 10; opacity: on ? 1 : 0.55
            Display { id: scoreLeft; objectName: score.game + ".left." + score.who; size: dartsCard.low ? 34 : 46; wrapMode: Text.NoWrap; text: score.rest; color: score.on ? root.paper : root.fog }
            Label { anchors.baseline: scoreLeft.baseline; text: Lang.t(score.who); color: score.on ? root.signal : root.grey }
        }
        Column {
            id: dartsWords
            x: 20; y: dartsCard.low ? 12 : 16; width: parent.width - 40; spacing: dartsCard.low ? 6 : 10
            Label { objectName: "darts.kicker"; color: root.signal; text: Lang.t("Darts  ·  " + dartsCard.g.from + (dartsCard.wide ? dartsCard.g.double ? "  ·  the last dart a double" : "  ·  down to nothing" : "")) }
            Item {
                width: parent.width; height: dartsCard.wide ? Math.max(dartsLeft.height, dartsPick.height) : dartsLeft.height + 8 + dartsPick.height
                Row {
                    id: dartsLeft
                    spacing: 22
                    Score { who: "you"; rest: dartsCard.g.left[0]; on: dartsCard.g.who === 0 }
                    Score { visible: dartsCard.g.her; who: "Bagira"; rest: dartsCard.g.left[1]; on: dartsCard.g.who === 1 }
                    Row {                          // the three darts of this turn
                        anchors.verticalCenter: parent.verticalCenter; spacing: 5
                        Repeater {
                            model: 3
                            Rectangle {
                                required property int index
                                readonly property var h: dartsCard.g.turn[index]
                                objectName: "darts.dart." + index
                                width: 46; height: 28; color: "transparent"; border.color: h ? root.outline : root.rule
                                Label { anchors.centerIn: parent; font.capitalization: Font.MixedCase; text: Lang.t(parent.h ? parent.h.name : ""); color: parent.h && parent.h.value ? root.paper : root.grey; size: text.length > 3 ? 11 : 12 }
                            }
                        }
                    }
                }
                Row {
                    id: dartsPick
                    anchors.right: parent.right; anchors.bottom: parent.bottom; spacing: 6
                    Tap { objectName: "darts.301"; anchors.verticalCenter: parent.verticalCenter; boxed: true; words: "301"; on: dartsCard.g.from === 301; onTapped: if (!on) darts.fresh(301, dartsCard.g.her) }
                    Tap { objectName: "darts.501"; anchors.verticalCenter: parent.verticalCenter; boxed: true; words: "501"; on: dartsCard.g.from === 501; onTapped: if (!on) darts.fresh(501, dartsCard.g.her) }
                    Item { width: 6; height: 1 }
                    Tap { objectName: "darts.her"; anchors.verticalCenter: parent.verticalCenter; boxed: true; hers: true; mark: "cat"; lead: 22; words: Lang.t("Against Bagira"); on: dartsCard.g.her; onTapped: darts.fresh(dartsCard.g.from, !dartsCard.g.her) }
                    Tap { objectName: "darts.board"; anchors.verticalCenter: parent.verticalCenter; boxed: true; words: Lang.t("Leaderboard"); on: darts.boardOpen; onTapped: { root.forceActiveFocus(); darts.boardOpen = !darts.boardOpen } }
                    Item { width: 6; height: 1 }
                    Btn { objectName: "darts.new"; arrow: false; outlined: dartsCard.g.winner < 0; label: Lang.t("New game"); onClicked: { root.forceActiveFocus(); darts.fresh(dartsCard.g.from, dartsCard.g.her) } }
                }
            }
            HerWords { objectName: "darts.words"; visible: dartsCard.g.her && (!dartsCard.tight || darts.words !== ""); width: parent.width; text: darts.words }
            Small {
                visible: !dartsCard.tight || !dartsCard.g.her || darts.words === ""
                objectName: "darts.says"; width: parent.width; height: 20; font.pixelSize: 14; color: root.fog; wrapMode: Text.NoWrap; elide: Text.ElideRight
                text: Lang.t(darts.said !== "" ? darts.said
                    : darts.way ? darts.way.map((h) => h.name).join(", then ") + (darts.way.length === 1 && darts.way[0].name !== "Bull" && darts.way[0].m === 1 ? ", and you are done." : " finishes it.")
                    : darts.keyed ? "Arrows aim. Hold Space until the ring is small, then let go."
                    : "Press and hold until the ring is small, then let go.")
            }
            Item {                                 // you beat her: the NFT for it
                visible: root.toClaim; width: parent.width; height: Math.max(claimBtn.height, claimSays.height)
                Btn {
                    id: claimBtn
                    objectName: "darts.claim"; anchors.verticalCenter: parent.verticalCenter; arrow: false; outlined: true
                    visible: root.claimState !== "landed"; enabled: !root.claiming; opacity: enabled ? 1 : 0.55
                    room: ["Claim an NFT", "In Logos Pioneers…", "See how it stands"].map((s) => Lang.t(s))
                    label: Lang.t(root.claiming ? "In Logos Pioneers…" : root.claimState === "working" ? "See how it stands" : "Claim an NFT")
                    onClicked: { root.forceActiveFocus(); root.claimWin() }
                }
                Small {
                    id: claimSays
                    objectName: "darts.claim.says"; anchors.verticalCenter: parent.verticalCenter
                    x: claimBtn.visible ? claimBtn.width + 14 : 0; width: parent.width - x; color: root.fog; wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight
                    text: Lang.t(root.claimNote || "You beat Bagira. Logos Pioneers shows what it costs before anything is paid. Your darts and the time become public on LEZ.")
                }
            }
        }
    }

    // The leaderboard of 501, over the dartboard: the fewest darts first, and the line for your name when you have finished
    // a game that belongs on it.
    Rectangle {
        id: dartsBoard
        objectName: "darts.leaders"
        readonly property bool shown: root.atDarts && darts.boardOpen
        readonly property var mine: Score.mine(root.scores)
        readonly property real rowH: 27
        readonly property int rows: Math.max(2, Math.min(10, Math.floor((dartsCard.y - 12 - y - leadersList.y - leadersFoot.height - 34) / rowH)))
        anchors.horizontalCenter: parent.horizontalCenter
        y: 56; width: Math.min(500, root.width - 32); height: leadersFoot.y + leadersFoot.height + 18
        color: root.card; border.color: root.rule
        opacity: shown ? 1 : 0; visible: opacity > 0.01; enabled: shown
        Behavior on opacity { NumberAnimation { duration: dartsBoard.shown ? 380 : 180; easing.type: Easing.OutCubic } }
        onShownChanged: if (shown) { root.scoreNote = ""; if (root.scoreToPut) { playerName.text = root.scoreboard ? root.scoreboard.name : dartsBoard.mine ? dartsBoard.mine.name : ""; playerName.forceActiveFocus(); playerName.selectAll() } }
        Shade { }
        Lamplit { }
        MouseArea { anchors.fill: parent; onPressed: root.forceActiveFocus(); onWheel: (w) => { w.accepted = true } }
        CardClose { objectName: "darts.leaders.close"; anchors.right: parent.right; anchors.rightMargin: 20; y: 18; onClosed: root.closeCard() }
        Column {
            id: leadersHead
            x: 20; y: 18; width: parent.width - 40; spacing: 8
            Label { text: Lang.t("501  ·  the fewest darts"); color: root.signal }
            Display { width: parent.width; size: 32; visible: !root.scoreToPut || dartsCard.y > 480; text: Lang.t(root.scoreToPut ? "Finished in " + darts.game.count[0] + "." : "Leaderboard") }
            Row {                                  // your name, for the game just finished
                visible: root.scoreToPut; spacing: 12
                Rectangle {
                    width: leadersHead.width - putUp.width - 12; height: 36; color: Qt.rgba(245 / 255, 245 / 255, 239 / 255, 0.07); border.color: playerName.activeFocus ? root.signal : root.outline
                    TextInput {
                        id: playerName
                        objectName: "darts.name"
                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; verticalAlignment: TextInput.AlignVCenter; clip: true
                        font.family: root.sans; font.pixelSize: 15; color: root.paper; selectionColor: root.signal; selectedTextColor: root.ink; selectByMouse: true; maximumLength: Score.NAME_MAX
                        onTextEdited: root.scoreNote = ""
                        onAccepted: dartsBoard.put()
                        Keys.onEscapePressed: { focus = false; root.closeCard() }
                        Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; visible: playerName.text === ""; textFormat: Text.PlainText; text: Lang.t("A name for the leaderboard"); font: playerName.font; color: root.grey }
                    }
                }
                Btn { id: putUp; objectName: "darts.put"; arrow: false; label: Lang.t("Put it up"); onClicked: dartsBoard.put() }
            }
            Small { objectName: "darts.leaders.why"; visible: text !== ""; width: parent.width; text: Lang.t(root.scoreNote); color: root.signal }
        }
        function put() { root.putScore(playerName.text); if (!root.scoreNote) root.forceActiveFocus() }
        Column {
            id: leadersList
            x: 20; y: leadersHead.y + leadersHead.height + 10; width: parent.width - 40
            Repeater {
                model: dartsBoard.shown || dartsBoard.visible ? root.scores.slice(0, dartsBoard.rows) : []
                Item {
                    id: leader
                    required property var modelData
                    required property int index
                    objectName: "darts.line." + index
                    width: leadersList.width; height: dartsBoard.rowH
                    Rectangle { width: parent.width; height: 1; color: root.rule }
                    Label { anchors.verticalCenter: parent.verticalCenter; text: leader.index + 1; color: leader.index === 0 ? root.signal : root.grey }
                    Text { x: 34; width: parent.width - 34 - 190; anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; elide: Text.ElideRight; text: leader.modelData.name; font.family: root.sans; font.pixelSize: 15; color: leader.modelData.mine ? root.signal : root.paper }
                    Label { anchors.right: parent.right; anchors.rightMargin: 118; anchors.verticalCenter: parent.verticalCenter; font.capitalization: Font.MixedCase; text: Lang.t(leader.modelData.n + " darts") }
                    Label { anchors.right: parent.right; anchors.rightMargin: 26; anchors.verticalCenter: parent.verticalCenter; size: 11; color: root.grey; font.capitalization: Font.MixedCase; text: Lang.t(root.ago(leader.modelData.at)) }
                    Label {                        // yours: taken down everywhere; another's: hidden here
                        objectName: "darts.drop." + leader.index
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; size: 14; text: "×"; color: dropOver.hovered ? root.signal : root.grey; opacity: leader.modelData.mine || lineOver.hovered ? 1 : 0
                        HoverHandler { id: dropOver; margin: 6; cursorShape: Qt.PointingHandCursor }
                        TapHandler { margin: 6; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.dropScore(leader.modelData.id) }
                    }
                    HoverHandler { id: lineOver }
                }
            }
            Small { visible: !root.scores.length; topPadding: 4; width: parent.width; color: root.fog; text: Lang.t("Nobody yet. Finish a game of 501, and yours is the first name on it.") }
        }
        Small {
            id: leadersFoot
            objectName: "darts.leaders.foot"
            x: 20; y: leadersList.y + leadersList.height + 10; width: parent.width - 40; color: root.grey; font.pixelSize: 12
            text: Lang.t(!root.scoreboard ? "The room is running on its own, so the leaderboard lasts until you leave. Inside Parallel Shelf every reader sees it."
                : root.scoreToPut ? "The name you write goes to every reader, with your darts and the time; the node that passes it on can see your network address. Each name stands here once, with its best game."
                : !root.scoreboard.listening ? "Not listening yet: Logos Messaging is still starting. Other readers' games come in when it has."
                : "Every reader's app adds up a game's darts for itself. Who threw them, nobody checks.")
        }
    }

    // The desk's middle computer, the black one, up close: Parallel Wiki, whole and live (Wiki.qml).
    Wiki { id: wiki; room: root; lib: root.live ? root.lib : null; shown: root.panel === "wiki"; onClosed: root.shut() }

    // The desk's right computer, up close: the system. What this machine holds and is connected to, and the
    // app's own log, line by line.
    Rectangle {
        id: node
        objectName: "node"
        readonly property bool shown: root.panel === "node"
        readonly property bool wide: root.width >= 936
        readonly property color dim: Qt.rgba(245 / 255, 245 / 255, 239 / 255, 0.14)
        readonly property color ok: root.paper
        readonly property bool low: height < 560           // a short window: no preamble
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -6
        width: Math.min(wide ? 1040 : 720, root.width - 36); height: Math.min(700, root.height - 110)
        radius: 26; border.color: root.grey
        gradient: Gradient { GradientStop { position: 0; color: root.paper } GradientStop { position: 0.10; color: root.fog } GradientStop { position: 1; color: Qt.tint(root.fog, root.thin(root.moss, 0.55)) } }
        Shade { round: 26 }
        visible: shown || opacity > 0.01
        enabled: shown                          // (while it fades it takes no press: the card that comes after it may lie under it)
        opacity: shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
        transform: Translate { y: node.shown ? 0 : 12; Behavior on y { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } } }
        onShownChanged: if (shown) { root.logOpen = -1; root.nodeTab = "node"; root.trayOpen = false; root.blockOpen = ""; root.nodeAsk = "" }
        MouseArea { anchors.fill: parent }
        Rectangle { anchors.fill: parent; anchors.margins: 1; radius: 25; color: "transparent"; border.color: root.paper }
        Rectangle { x: 28; y: parent.height - 13; width: 46; height: 4; radius: 2; color: root.grey }
        Rectangle { x: parent.width - 44; y: parent.height - 14; width: 6; height: 6; radius: 3; color: node.ok }
        Rectangle {
            anchors.fill: parent; anchors.margins: 16; anchors.bottomMargin: 22
            radius: 14; color: root.ink; border.color: root.slate; clip: true
            Label { id: sysName; x: 24; y: 18; text: Lang.t("System"); color: root.signal }
            Row {                                                // the node, or the app
                x: sysName.x + sysName.implicitWidth + 28; y: 16; height: 26; spacing: 22
                Repeater {
                    model: [["chain", "Blockchain node"], ["app", "Shelf dashboard"]]
                    delegate: Item {
                        id: sysPart
                        required property var modelData
                        readonly property bool on: root.sysTab === modelData[0]
                        objectName: "node.tab." + modelData[0]
                        width: sysPartName.implicitWidth; height: 26
                        Label { id: sysPartName; y: 3; text: Lang.t(sysPart.modelData[1]); size: 11; color: sysPart.on ? root.paper : (sysPartHover.hovered ? root.paper : root.grey) }
                        Rectangle { y: 23; width: parent.width; height: 1; color: root.signal; visible: sysPart.on }
                        HoverHandler { id: sysPartHover; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: { root.forceActiveFocus(); root.sysTab = sysPart.modelData[0] } }
                    }
                }
            }
            CardClose {
                objectName: "node.close"
                anchors.right: parent.right; anchors.rightMargin: 22; y: 18
                onClosed: root.shut()
                Back { }
            }
            Rectangle { x: 24; y: 46; width: parent.width - 48; height: 1; color: node.dim }

            Item {                                               // the app itself: what it holds, and its own log
            id: appPart; visible: root.sysTab === "app"; anchors.fill: parent
            // what it holds, and beside it what it is connected to
            Scroll {
                id: dashView
                x: 24; y: 62; width: parent.width - 48 + gutter; height: sysTray.y - y - 10; contentHeight: dashRow.y + dashRow.height
            Column {
                id: dash
                width: Math.floor((dashView.inner - 40) / 2); spacing: 0
                Display { width: parent.width; size: 36; text: Lang.t("Parallel Shelf") }
                Item { width: 1; height: 6 }
                Text { textFormat: Text.PlainText; visible: !node.low; width: parent.width; wrapMode: Text.Wrap; font.family: root.sans; font.pixelSize: 13; lineHeight: 1.38; lineHeightMode: Text.ProportionalHeight; color: root.fog
                       text: Lang.t(root.live ? "This machine is one of Parallel Shelf's shelves. This is what it holds and what it is connected to, as the app reports it right now."
                                       : "Sample figures: the room is running on its own. Inside Parallel Shelf this screen shows your own node.") }
                Item { width: 1; height: 16 }
                Label { text: Lang.t("What it holds"); color: root.grey; size: 11; bottomPadding: 8 }
                Grid {
                    columns: 3; spacing: 8
                    Repeater {
                        model: !root.live ? [["3", "on your shelf"], ["2.0 MB", "held here"], ["2", "to read"], ["1,284", "from others"], ["3.1 GB", "listed by them"], [String(root.requests.length), "notes on the board"]]
                            : [[String(root.added.length), "on your shelf"], [root.sizeOf(root.heldBytes) || "0", "held here"], [String(root.readingList.length), "to read"],
                               [String(root.others.length), "from others"], [root.sizeOf(root.listedBytes) || "0", "listed by them"], [String(root.requests.length), "notes on the board"]]
                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            objectName: "node.tile." + index
                            width: (dash.width - 16) / 3; height: 84; color: root.thin(root.night, 0.55); border.color: node.dim
                            Rectangle { width: parent.width; height: 1; color: root.thin(root.paper, 0.4) }
                            Display { x: 11; y: 9; width: parent.width - 16; height: 42; verticalAlignment: Text.AlignVCenter; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 18; wrapMode: Text.NoWrap; size: 36; text: parent.modelData[0] }
                            Small { x: 11; y: 57; width: parent.width - 16; wrapMode: Text.NoWrap; elide: Text.ElideRight; text: Lang.t(parent.modelData[1]); font.pixelSize: 12; color: root.fog }
                        }
                    }
                }
            }
            Rectangle { x: dash.width + 20; width: 1; height: dashView.contentHeight; color: node.dim }
            Column {
                id: dashFacts
                x: dash.width + 40; width: dash.width; topPadding: 6
                Label { text: Lang.t("What it is connected to"); color: root.grey; size: 11; bottomPadding: 10 }
                Repeater {
                    model: !root.live ? [["Logos Storage", "running", true], ["Logos Messaging", "running  ·  Connected", true], ["Network", "logos.test", true], ["Privacy Switch", root.switchSays, root.privacy]]
                        : !root.lib ? [] : [["Logos Storage", root.stateWord(root.lib.storageState), root.lib.storageState === "running"],
                           ["Logos Messaging", root.stateWord(root.lib.deliveryState) + (root.lib.deliveryConnection ? "  ·  " + root.peersWord(root.lib.deliveryConnection) : ""), root.lib.deliveryState === "running"],
                           ["Network", root.networkSays, !!root.lib.deliveryNetwork && !root.lib.onOtherNetwork],
                           ["Delivery node", root.lib.deliveryVersion || "not known yet", !!root.lib.deliveryVersion],
                           ["Its Peer ID", root.shortId(root.lib.deliveryPeerId) || "not known yet", !!root.lib.deliveryPeerId],
                           ["Requests", root.ledger ? (root.ledger.listening ? "listening" : "not listening yet") : "not in this version", !!root.ledger && root.ledger.listening],
                           ["Logos Blockchain", root.chainSays, !!root.chain],
                           ["Privacy Switch", root.switchSays, root.privacy]]
                    delegate: Item {
                        required property var modelData
                        required property int index
                        objectName: "node.fact." + index
                        width: dash.width; height: 27
                        Rectangle { width: parent.width; height: 1; color: node.dim }
                        Rectangle { y: 11; width: 6; height: 6; radius: 3; color: modelData[2] ? node.ok : "transparent"; border.color: modelData[2] ? node.ok : root.grey }
                        Text { textFormat: Text.PlainText; x: 16; anchors.verticalCenter: parent.verticalCenter; text: Lang.t(modelData[0]); font.family: root.sans; font.pixelSize: 13; color: root.paper }
                        Text { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 150; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
                               textFormat: Text.PlainText; text: Lang.t(modelData[1]); font.family: root.mono; font.pixelSize: 11; color: root.fog }
                    }
                }
                Item { width: 1; height: 14 }
                Btn { objectName: "node.dashboard"; visible: root.live; outlined: true; label: Lang.t("List of Books"); onClicked: { root.panel = ""; root.shelf.setDashboardOpen(true) } }
            }
            // Below, on two boards: the books you are reading (or, before you have opened one, the newest of your own),
            // and what has come to the Parallel Shelf of late.
            Item {
                id: dashRow
                readonly property bool shown: node.shown && root.sysTab === "app"
                readonly property var opened: shown && root.live && typeof root.lib.readAt === "function"
                    ? root.mine.concat(root.others).map((w) => ({ work: w, at: w && w.cid ? root.lib.readAt(w.cid) : 0 })).filter((b) => b.at > 0).sort((a, b) => b.at - a.at) : []
                function newest(list) { return list.filter((w) => !!w).map((w) => ({ work: w, at: Number(w.addedAt) || 0 })).sort((a, b) => b.at - a.at) }
                function samples(from) { return ["Meditations", "Walden", "Emma", "Dracula", "The Time Machine", "Frankenstein"].slice(from, from + 3).map((t) => ({ work: { title: t, author: "Sample" }, at: 0 })) }
                y: Math.max(dash.implicitHeight, dashFacts.implicitHeight) + 20; width: dashView.inner; height: 214
                Standing {
                    name: "node.yours"; width: dash.width; reads: !root.live || dashRow.opened.length > 0
                    head: reads ? "Pick up where you left off" : "Newest on Your Shelf"
                    none: "Your Shelf is still empty. The books you add or fetch stand here."
                    books: !dashRow.shown ? [] : !root.live ? dashRow.samples(0) : dashRow.opened.length ? dashRow.opened : dashRow.newest(root.added)
                }
                Standing {
                    name: "node.new"; x: dash.width + 40; width: dash.width
                    head: "New on Parallel Shelf"
                    none: "No books from other readers yet. They show here as their lists arrive."
                    books: !dashRow.shown ? [] : !root.live ? dashRow.samples(3) : dashRow.newest(root.others)
                }
            }
            }
            }
            // This machine's blockchain node, laid out as the Logos Blockchain app lays out its own window, in that
            // window's colours: its name with the two buttons, its tabs, how far the node has come, and the cards.
            Rectangle {
                id: chainPart
                objectName: "chain.page"
                visible: root.sysTab === "chain"
                x: 14; y: 54; width: parent.width - 28; height: sysTray.y - y - 8
                radius: 10; color: "#171717"; clip: true
                // on its own the room shows sample figures
                readonly property var it: root.live ? link : sampleNode
                readonly property var c: it.chain
                readonly property string stage: it.stage
                readonly property bool on: stage === "online"
                readonly property bool runs: on || stage === "syncing"
                readonly property bool settles: root.live && stage === "syncing" && Node.settling(c)
                readonly property int minutes: { const asked = link.asked; return settles ? Node.settlesIn(link.settledAt, Date.now()) : 0 }
                readonly property bool free: !it.order                 // (one order at a time)
                readonly property int inner: width - 28
                readonly property bool snug: height < 440 && inner >= 600          // (a low window: name, tabs and buttons in one line, and so the steps)
                readonly property color tone: on ? "#49F563" : stage === "off" || stage === "away" ? "#A4A4A4" : "#FEBC2E"
                function order(f) { if (root.live) f(); else link.tell("Sample figures: inside Parallel Shelf this controls your own node.", false) }
                QtObject {
                    id: sampleNode
                    readonly property var chain: ({ state: "Online", height: 184220, slot: 5218470, tipSlot: 5218460, final: 5203100, lib: "09b2a600112233445566778899aabbccdd00112233445566778899aabbcc0585", now: 5218470, epoch: 144, peers: 41, links: 58, tip: "f44d00112233445566778899aabbccdd00112233445566778899aabbccdde2f5", genesis: Date.now() - 5218470000, tick: 1000 })
                    readonly property string stage: "online"
                    readonly property string order: ""
                    readonly property var mining: ({ on: false, paid: true, auto: true, accounts: 1 })
                    readonly property int mined: 3
                    readonly property var rewards: ({ waiting: 2, total: "500000000" })
                    readonly property string funds: "1250000000"
                    readonly property var stake: ({ total: "1000000000", notes: 1 })
                    readonly property string network: "Logos testnet"
                    readonly property string part: "Edge"
                    readonly property string peerId: "12D3KooWSampleSampleSampleSampleSampleSamplePjty"
                    readonly property var blocks: [0, 1, 2, 3, 4, 5].map((i) => ({ id: "f44d00112233445566778899aabbccdd00112233445566778899aabbccdde2f" + i, height: 184220 - i, slot: 5218460 - i * 31, parent: "f44d00112233445566778899aabbccdd00112233445566778899aabbccdde2f" + (i + 1), deals: [2, 0, 1, 4, 0, 1][i], steps: [3, 0, 1, 6, 0, 1][i] }))
                    readonly property var lines: ["2026-12-24T17:58:02.1Z INFO logos_blockchain_node: Sample line: the node has started", "2026-12-24T17:58:09.4Z WARN network: Sample line: a peer went away"]
                    readonly property string logSays: ""
                }
                component NodePlain: Text { textFormat: Text.PlainText; font.family: root.sans; font.pixelSize: 12; color: "#A4A4A4" }
                component NodeKey: Rectangle {                       // a button of that window
                    id: key
                    property string label: ""
                    property bool strong: false
                    signal clicked()
                    width: Math.ceil(keySays.implicitWidth) + (chainPart.inner < 330 ? 18 : 28); height: 32; radius: 16; opacity: enabled ? 1 : 0.4
                    color: strong ? (keyHover.hovered && enabled ? "#F55702" : "#ED7B58") : keyHover.hovered && enabled ? "#434343" : "#2F2F2F"
                    border.color: strong ? "transparent" : "#434343"
                    NodePlain { id: keySays; anchors.centerIn: parent; text: Lang.t(key.label); font.weight: Font.DemiBold; color: "#FFFFFF" }
                    HoverHandler { id: keyHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { root.forceActiveFocus(); key.clicked() } }
                }
                component NodeCard: Rectangle {                  // one figure: [name, figure, what is said of it, its colour]
                    id: card
                    required property var modelData
                    required property int index
                    readonly property bool tall: height >= 92
                    radius: 8; color: "#232323"
                    NodePlain { x: 12; y: card.tall ? 13 : 7; width: parent.width - 20; elide: Text.ElideRight; font.pixelSize: card.tall ? 12 : 11; text: Lang.t(card.modelData[0]) }
                    NodePlain { x: 12; y: card.tall ? Math.round(card.height / 2) - 15 : 23; width: parent.width - 20; height: card.tall ? 30 : 22; verticalAlignment: Text.AlignVCenter; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 10; font.pixelSize: card.tall ? 24 : 17; font.weight: Font.Bold; color: card.modelData[3] || "#FFFFFF"; text: Lang.t(card.modelData[1]) }
                    NodePlain { x: 12; y: parent.height - implicitHeight - (card.tall ? 12 : 7); width: parent.width - 20; elide: Text.ElideRight; font.pixelSize: card.tall ? 12 : 11; color: "#969696"; text: Lang.t(card.modelData[2] || "") }
                }
                component NodeRule: Rectangle {                      // a thing it can be told, with its button at the right
                    id: rule
                    property string key: ""
                    property string title: ""
                    property string says: ""
                    property string does: ""
                    property bool may: true
                    signal told()
                    objectName: "chain.row." + key
                    width: parent.width; height: Math.max(56, ruleSays.y + ruleSays.implicitHeight + 11); radius: 8; color: "#232323"
                    NodePlain { x: 12; y: 11; width: parent.width - 24 - (ruleDoes.visible ? ruleDoes.width + 12 : 0); elide: Text.ElideRight; font.pixelSize: 13; font.weight: Font.DemiBold; color: "#FFFFFF"; text: rule.title }
                    NodePlain { id: ruleSays; objectName: "chain.says." + rule.key; x: 12; y: 30; width: parent.width - 24 - (ruleDoes.visible ? ruleDoes.width + 12 : 0); wrapMode: Text.WordWrap; text: Lang.t(rule.says) }
                    NodeKey { id: ruleDoes; objectName: "chain.do." + rule.key; anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; visible: rule.does !== ""; enabled: rule.may; label: rule.does; onClicked: rule.told() }
                }

                // its name, and the two buttons
                Item {
                    id: chainHead
                    x: 14; y: 12; width: chainPart.inner; height: 32
                    NodePlain { id: chainMark; anchors.verticalCenter: parent.verticalCenter; text: "λ"; font.pixelSize: 24; color: "#FFFFFF" }
                    NodePlain { id: chainName; x: chainMark.width + 10; width: Math.min(implicitWidth, chainKeys.x - x - 8); height: parent.height; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight; font.pixelSize: chainPart.snug ? 17 : 20; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 11; font.weight: Font.Bold; color: "#FFFFFF"; text: Lang.t("Blockchain Node") }
                    Row {
                        id: chainKeys
                        anchors.right: parent.right; spacing: 8
                        NodeKey { objectName: "chain.do.fund"; visible: chainPart.runs; enabled: chainPart.on && chainPart.free && !!chainPart.it.mining; label: Lang.t(chainPart.it.mining && chainPart.it.mining.on ? "Stop Mining" : "Fund")
                              onClicked: chainPart.order(() => link.mine(!link.mining.on)) }
                        NodeKey { objectName: "chain.do.start"; visible: chainPart.stage === "off"; strong: true; label: Lang.t("Start Node"); onClicked: chainPart.order(() => link.start()) }
                        NodeKey { objectName: "chain.do.stop"; visible: chainPart.runs; enabled: chainPart.free; strong: true; label: Lang.t("Stop Node"); onClicked: chainPart.order(() => root.nodeAsk = "stop") }
                        NodeKey { objectName: "chain.do.wait"; visible: chainPart.stage === "starting" || chainPart.stage === "stopping"; enabled: false; strong: true; label: Lang.t(chainPart.stage === "starting" ? "Starting…" : "Stopping…") }
                        NodeKey { objectName: "chain.do.get"; visible: chainPart.stage === "away"; strong: true; label: Lang.t("Get the Blockchain app"); onClicked: chainPart.order(() => link.openApp()) }
                    }
                }
                Row {                                            // its tabs, all as wide as each other's gaps
                    id: chainTabs
                    x: chainPart.snug ? 14 + chainName.x + chainName.width + 14 : 14; y: chainPart.snug ? 15 : 54; width: chainPart.snug ? chainKeys.x + 14 - x - 14 : chainPart.inner; height: 28
                    readonly property var all: [["node", "Node"], ["rewards", "Rewards"], ["explorer", "Explorer"], ["mining", "Mining"], ["settings", "Settings"]]
                    Repeater {
                        model: chainTabs.all
                        delegate: Item {
                            id: chainTab
                            required property var modelData
                            readonly property bool on: root.nodeTab === modelData[0]
                            objectName: "chain.tab." + modelData[0]
                            width: Math.floor(chainTabs.width / chainTabs.all.length); height: 28
                            NodePlain { anchors.horizontalCenter: parent.horizontalCenter; y: 5; font.pixelSize: chainPart.snug || chainPart.inner < 330 ? 11 : 12; text: Lang.t(chainTab.modelData[1]); color: chainTab.on ? "#ED7B58" : chainTabHover.hovered ? "#FFFFFF" : "#A4A4A4" }
                            Rectangle { y: 27; width: parent.width; height: chainTab.on ? 2 : 1; color: chainTab.on ? "#ED7B58" : "#343434" }
                            HoverHandler { id: chainTabHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: { root.forceActiveFocus(); root.nodeTab = chainTab.modelData[0] } }
                        }
                    }
                }
                // asked again before it stops (other apps may be using it), and what came of the last order
                Rectangle {
                    id: chainNote
                    readonly property bool asks: root.nodeAsk !== "" && chainPart.runs
                    readonly property string says: asks ? (root.nodeAsk === "stop" ? "Stop the node?" : "Restart the node?") + " Mining stops with it, and other apps that use it wait until it is back." : chainPart.it.order ? "Asking the node…" : link.said
                    x: 14; y: chainPart.snug ? 54 : 92; width: chainPart.inner; height: says === "" ? 0 : chainNoteSays.implicitHeight + 22 + (asks ? 42 : 0); visible: height > 0
                    radius: 8; color: "#141414"; border.color: !asks && link.bad ? "#FB3748" : "#434343"
                    NodePlain { id: chainNoteSays; objectName: "chain.said"; x: 12; y: 11; width: parent.width - 24; wrapMode: Text.WordWrap; color: "#FFFFFF"; text: Lang.t(chainNote.says) }
                    Row { objectName: "chain.sure"; visible: chainNote.asks; x: 12; y: parent.height - 43; spacing: 8
                        NodeKey { objectName: "chain.sure.yes"; strong: true; label: Lang.t(root.nodeAsk === "stop" ? "Stop Node" : "Restart Node"); onClicked: { const again = root.nodeAsk === "restart"; root.nodeAsk = ""; link.stop(again) } }
                        NodeKey { objectName: "chain.sure.no"; label: Lang.t("Leave it running"); onClicked: root.nodeAsk = "" } }
                }
                Scroll {
                    id: chainView
                    objectName: "chain.view"
                    x: 14; y: chainNote.y + (chainNote.visible ? chainNote.height + 10 : 0); width: chainPart.inner + 10; gutter: 10; height: parent.height - y - 8; contentHeight: chainBody.implicitHeight
                    readonly property string tab: root.nodeTab
                    onTabChanged: contentY = 0
                    Column {
                        id: chainBody
                        width: chainView.inner; spacing: chainPart.snug ? 8 : 10

                        // --- Node ---
                        Rectangle {
                            id: chainWay
                            readonly property bool lined: chainPart.snug && chainLane.at >= 0
                            visible: root.nodeTab === "node"
                            width: parent.width; height: lined ? 44 : chainLane.y + 36 + (chainLane.tight && chainLane.at >= 0 && !lined ? 18 : 0); radius: 10; color: "#232323"
                            NodePlain { id: chainStage; objectName: "node.stage"; x: 12; y: chainWay.lined ? 10 : 9; font.pixelSize: 20; font.weight: Font.Bold; color: chainPart.tone
                                    text: Lang.t(({ online: "Online", syncing: "Bootstrapping…", starting: "Starting…", stopping: "Stopping…", off: "Not started", away: "No node yet" })[chainPart.stage]) }
                            NodePlain { id: chainStageSays
                                    readonly property bool beside: chainPart.inner > 400 && (chainPart.on || chainPart.stage === "syncing" || chainPart.stage === "stopping")
                                    visible: !chainWay.lined; x: beside ? chainStage.x + chainStage.width + 12 : 12; y: beside ? 16 : 37; width: parent.width - x - 12; wrapMode: Text.WordWrap; horizontalAlignment: beside ? Text.AlignRight : Text.AlignLeft
                                    text: Lang.t(!root.live ? "Sample figures" : ({ online: "Following the chain" + (chainPart.it.network ? "  ·  " + chainPart.it.network : ""), syncing: chainPart.settles ? "It has every block. For up to an hour more it only listens, then it goes online: leave it running." + (chainPart.minutes > 0 && chainPart.minutes < 60 ? "  ·  about " + chainPart.minutes + " min" : "") : "Syncing with the chain" + (chainPart.c && chainPart.c.now > 0 && chainPart.c.tipSlot >= 0 ? "  ·  " + Math.floor(100 * Math.min(1, chainPart.c.tipSlot / chainPart.c.now)) + "%" : ""),
                                        starting: "It goes through what it has stored first. That can take a few minutes.", stopping: "It saves its state first.",
                                        off: "The node is not running. Start Node turns it on.", away: "The Blockchain app comes with a node and sets it up. After that you turn it on and off here." })[chainPart.stage]) }
                            Canvas {                             // how far it has come, step by step
                                id: chainLane
                                objectName: "chain.lane"
                                readonly property var steps: [["Started", "Starting"], ["Online", "Syncing…"], ["Funded", chainPart.it.mining && chainPart.it.mining.on ? "Funding" : "Fund it"], ["Aged", "Aging"], ["Proposing", "Waiting"], ["Earning", "Earning"]]
                                readonly property int at: Node.laneOf(chainPart.stage, chainPart.it.funds, chainPart.it.stake, chainPart.it.rewards)
                                x: chainWay.lined ? chainStage.x + chainStage.width + 16 : 12; y: chainWay.lined ? 10 : chainStageSays.beside ? 44 : chainStageSays.y + chainStageSays.implicitHeight + 10; width: parent.width - x - 12; height: 24
                                readonly property real one: (width + 5 * 6) / 6
                                readonly property bool tight: one < 62          // (too narrow for six names: the step it is on, under them)
                                NodePlain { objectName: "chain.lane.step"; visible: chainLane.tight && chainLane.at >= 0 && !chainWay.lined; y: 30; font.pixelSize: 11; color: chainLane.at === 5 ? "#49F563" : "#FEBC2E"
                                            text: Lang.t(chainLane.at < 0 ? "" : "Step " + (chainLane.at + 1) + " of 6  ·  " + chainLane.steps[chainLane.at][1]) }
                                onAtChanged: requestPaint(); onWidthChanged: requestPaint(); onVisibleChanged: if (visible) requestPaint()
                                onPaint: {
                                    const g = getContext("2d"), n = 8
                                    g.reset()
                                    for (let i = 0; i < 6; i++) {
                                        const a = i * (one - 6), b = a + one
                                        g.beginPath(); g.moveTo(a, 0); g.lineTo(i < 5 ? b - n : b, 0); g.lineTo(b, i < 5 ? 12 : 0); g.lineTo(i < 5 ? b - n : b, 24); g.lineTo(a, 24); if (i) g.lineTo(a + n, 12); g.closePath()
                                        g.fillStyle = i < at ? "#343434" : i > at ? "#1F1F1F" : at === 5 ? "#1F4D28" : "#5A4518"; g.fill()
                                    }
                                }
                                Repeater {
                                    model: chainLane.tight ? 0 : 6
                                    NodePlain { required property int index
                                            x: index * (chainLane.one - 6) + (index ? 9 : 4); width: chainLane.one - (index ? 17 : 12); height: 24; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                            fontSizeMode: Text.HorizontalFit; minimumPixelSize: 7; font.pixelSize: 11; color: index === chainLane.at ? (chainLane.at === 5 ? "#49F563" : "#FEBC2E") : index < chainLane.at ? "#FFFFFF" : "#808080"
                                            text: Lang.t(chainLane.steps[index][index === chainLane.at ? 1 : 0]) }
                                }
                            }
                        }
                        Grid {
                            id: chainCards
                            visible: root.nodeTab === "node"
                            columns: Math.max(2, Math.min(4, Math.floor((width + 10) / 138))); spacing: chainBody.spacing; width: parent.width
                            readonly property int down: Math.ceil(12 / columns)
                            readonly property int each: Math.max(66, Math.min(124, Math.floor((chainView.height - chainWay.height - down * spacing) / down)))
                            Repeater {
                                model: { const c = chainPart.c, it = chainPart.it, no = "—", f = (n) => n >= 0 ? Node.figure(n) : no
                                         return [["Total stake (TestToken)", it.stake ? Node.tokens(it.stake.total) || no : no, it.stake ? it.stake.notes ? Lang.t("stake: " + it.stake.notes + (it.stake.notes === 1 ? " note" : " notes")).replace("stake: ", "") : "Nothing has aged yet" : ""],
                                                 ["Balance (TestToken)", Node.tokens(it.funds) || no, ""],
                                                 ["Blend", it.part || no, it.part === "Core" ? "Mixing your proposals" : it.part === "Edge" ? "Mixed by the core network" : "", it.part === "Core" ? "#EEF083" : it.part === "Edge" ? "#4A90E2" : ""],
                                                 ["Epoch", c ? f(c.epoch) : no, ""],
                                                 ["Ready to Claim", it.rewards ? f(it.rewards.waiting) : no, it.rewards && it.rewards.waiting && Node.tokens(it.rewards.total) ? "≈" + Node.tokens(it.rewards.total) + " TestToken before fees" : ""],
                                                 ["Peers", c ? f(c.peers) : no, c && c.links >= 0 ? c.links + (c.links === 1 ? " connection" : " connections") : "", c && c.peers === 0 ? "#FB3748" : ""],
                                                 ["Peer ID", it.peerId ? Node.short(it.peerId, 6, 4) : no, ""],
                                                 ["Mining tickets", it.mined >= 0 ? f(it.mined) : no, it.mining ? it.mining.on ? "Mining" : "Not mining" : ""],
                                                 ["Slot", c ? f(c.tipSlot) : no, "", c ? "#49F563" : ""],
                                                 ["Height", c ? f(c.height) : no, c && chainPart.on && c.now > 0 && c.tipSlot >= 0 ? Node.ago(Math.max(0, c.now - c.tipSlot) * c.tick) : "", c ? "#49F563" : ""],
                                                 ["LiB", c && c.lib ? Node.short(c.lib, 6, 4) : no, c && c.final >= 0 ? "slot " + Node.figure(c.final) : ""],
                                                 ["TiP", c && c.tip ? Node.short(c.tip, 6, 4) : no, ""]] }
                                delegate: NodeCard { objectName: "chain.tile." + index; width: Math.floor((chainCards.width - (chainCards.columns - 1) * chainCards.spacing) / chainCards.columns); height: chainCards.each }
                            }
                        }
                        // --- Rewards ---
                        NodeRule { visible: root.nodeTab === "rewards"; key: "made"; title: Lang.t("Ready to claim")
                               says: !chainPart.on ? "Shown once the node is online." : !chainPart.it.rewards ? "One moment." : !chainPart.it.rewards.waiting ? "Nothing waiting. Your node earns when it proposes a block."
                                     : chainPart.it.rewards.waiting + " waiting" + (Node.tokens(chainPart.it.rewards.total) ? "  ·  ≈" + Node.tokens(chainPart.it.rewards.total) + " TestToken before fees" : "")
                               does: chainPart.on && chainPart.it.rewards && chainPart.it.rewards.waiting ? "Claim" : ""; may: chainPart.free; onTold: chainPart.order(() => link.collectMade()) }
                        NodePlain { visible: root.nodeTab === "rewards"; width: parent.width; wrapMode: Text.WordWrap; text: Lang.t("Rewards for blocks your node proposed, in TestToken on the Logos testnet. One claim redeems one reward.") }

                        // --- Mining ---
                        NodeRule { visible: root.nodeTab === "mining"; key: "mine"; title: Lang.t("Mining")
                               says: !chainPart.on ? "Possible once the node is online." : !chainPart.it.mining ? "One moment." : chainPart.it.mining.on ? "On. It runs until you stop it, on your processor." : "Off. Mining searches for tickets that pay in TestToken."
                               does: chainPart.on && chainPart.it.mining ? chainPart.it.mining.on ? "Stop Mining" : "Start Mining" : ""; may: chainPart.free; onTold: chainPart.order(() => link.mine(!link.mining.on)) }
                        NodeRule { visible: root.nodeTab === "mining"; key: "auto"; title: Lang.t("Auto-claim")
                               says: !chainPart.on ? "Possible once the node is online." : !chainPart.it.mining ? "One moment." : chainPart.it.mining.auto ? "On. Tickets are claimed by themselves." : chainPart.it.mining.accounts ? "Off. Tickets wait for you, and expire." : "No account chosen yet: the Blockchain app has the list."
                               does: chainPart.on && chainPart.it.mining && (chainPart.it.mining.auto || chainPart.it.mining.accounts) ? chainPart.it.mining.auto ? "Turn off" : "Turn on" : ""; may: chainPart.free; onTold: chainPart.order(() => link.collectAlone(!link.mining.auto)) }
                        NodeRule { visible: root.nodeTab === "mining"; key: "mined"; title: Lang.t("Manual claim")
                               says: !chainPart.on ? "Possible once the node is online." : chainPart.it.mined < 0 ? "One moment." : chainPart.it.mined === 0 ? "Nothing waiting" : chainPart.it.mined + (chainPart.it.mined === 1 ? " ticket" : " tickets") + " waiting"
                               does: chainPart.on && chainPart.it.mined > 0 ? "Claim" : ""; may: chainPart.free; onTold: chainPart.order(() => link.collectMined()) }

                        // --- Settings ---
                        NodeRule { visible: root.nodeTab === "settings"; key: "restart"; title: Lang.t("Restart"); says: chainPart.runs ? "Stops the node and starts it again." : "Possible while the node runs."
                               does: chainPart.runs ? "Restart Node" : ""; may: chainPart.free; onTold: chainPart.order(() => root.nodeAsk = "restart") }
                        NodeRule { visible: root.nodeTab === "settings" && chainPart.it.network !== ""; key: "net"; title: Lang.t("Chain ID"); says: chainPart.it.network }
                        NodeRule { visible: root.nodeTab === "settings"; key: "app"; title: Lang.t("Wallet, keys and setup"); says: "Sending tokens, backing up keys and changing the setup are in the Blockchain app."
                               does: "Open it"; onTold: chainPart.order(() => link.openApp()) }

                        // --- Explorer ---
                        NodePlain { visible: root.nodeTab === "explorer" && !chainPart.it.blocks.length; width: parent.width; wrapMode: Text.WordWrap
                                text: Lang.t(chainPart.on ? "One moment." : "The newest blocks show here once the node is online.") }
                        Repeater {
                            model: chainPart.it.blocks
                            delegate: Rectangle {
                                id: blockRow
                                required property var modelData
                                required property int index
                                readonly property bool open: root.blockOpen === modelData.id
                                readonly property string when: { const c = chainPart.c; return c && c.genesis && modelData.slot >= 0 ? Node.ago(Math.max(0, c.now - modelData.slot) * c.tick) : "" }
                                visible: root.nodeTab === "explorer"
                                objectName: "chain.block." + index
                                width: chainBody.width; height: 34 + (open ? blockMore.implicitHeight + 12 : 0); radius: 8; color: blockHover.hovered ? "#2F2F2F" : "#232323"
                                NodePlain { x: 12; y: 9; font.weight: Font.DemiBold; color: "#FFFFFF"; text: Node.figure(blockRow.modelData.height) }
                                NodePlain { x: 86; y: 9; width: parent.width - 86 - 104; elide: Text.ElideRight; text: Lang.t(blockRow.modelData.deals === 0 ? "No transactions" : blockRow.modelData.deals + (blockRow.modelData.deals === 1 ? " transaction" : " transactions")) }
                                NodePlain { anchors.right: parent.right; anchors.rightMargin: 28; y: 9; text: blockRow.when }
                                NodePlain { anchors.right: parent.right; anchors.rightMargin: 12; y: 9; color: "#ED7B58"; text: blockRow.open ? "–" : "+" }
                                NodePlain { id: blockMore; visible: blockRow.open; x: 12; y: 33; width: parent.width - 24; wrapMode: Text.WrapAnywhere; font.family: root.mono; font.pixelSize: 11; lineHeight: 1.3
                                        text: Lang.t("Block   " + blockRow.modelData.id + "\nParent  " + blockRow.modelData.parent + "\nSlot    " + Node.figure(blockRow.modelData.slot) + (blockRow.modelData.steps ? "\nOperations in its transactions: " + blockRow.modelData.steps : "")) }
                                HoverHandler { id: blockHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: root.blockOpen = blockRow.open ? "" : blockRow.modelData.id }
                            }
                        }
                    }
                }

            }
            // The log of the tab you are on, in a tray along the foot: folded, its newest line; a press unfolds it.
            Rectangle {
                id: sysTray
                objectName: "node.tray"
                readonly property bool open: root.trayOpen
                readonly property bool ofNode: root.sysTab === "chain"
                readonly property var newest: ofNode ? nodeLines.newest : root.logRows.length ? appLine(root.logRows[root.logRows.length - 1]) : null
                readonly property string none: ofNode ? chainPart.it.logSays || (chainPart.it.lines.length ? "No warnings and no errors in its last lines." : "One moment.") : "Nothing yet."
                function appLine(row) { const t = String(row.text || ""), i = t.indexOf("  "), cut = i > 0 && i <= 20; return { at: cut ? t.slice(0, i).slice(-8) : "", says: cut ? t.slice(i + 2) : t, grade: "" } }
                x: 14; width: parent.width - 28; height: open ? Math.round((parent.height - 66) * 0.62) : 36; y: parent.height - height - 12
                Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                radius: 10; color: root.night; border.color: node.dim; clip: true
                Item {
                    id: sysTrayHead
                    objectName: "node.tray.head"
                    signal clicked()
                    onClicked: { root.nodeLogHeld = false; root.trayOpen = !root.trayOpen }
                    width: parent.width - (sysTrayBad.visible ? sysTrayBad.width + 14 : 0); height: 36
                    Label { id: sysTrayMark; x: 14; y: 11; size: 11; color: root.signal; text: sysTray.open ? "▾" : "▴" }
                    Label { id: sysTrayName; x: 34; y: 11; size: 11; color: sysTrayHover.hovered ? root.signal : root.paper; text: Lang.t(sysTray.ofNode ? "Node log" : "Shelf log") }
                    Rectangle { visible: sysTrayLast.visible && !!sysTray.newest && sysTray.newest.grade !== ""; x: sysTrayLast.x - 13; y: 15; width: 6; height: 6; radius: 3; color: sysTray.newest && sysTray.newest.grade === "error" ? "#FB3748" : "#FEBC2E" }
                    Text { id: sysTrayLast; objectName: "node.tray.last"; textFormat: Text.PlainText; visible: !sysTray.open; x: sysTrayName.x + sysTrayName.implicitWidth + 30; y: 11; width: parent.width - x - 14; elide: Text.ElideRight; maximumLineCount: 1
                           font.family: root.mono; font.pixelSize: 11; color: root.fog; text: sysTray.newest ? (sysTray.newest.at ? sysTray.newest.at + "  " : "") + sysTray.newest.says.replace(/\s+/g, " ") : sysTray.none }
                    HoverHandler { id: sysTrayHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: { root.forceActiveFocus(); sysTrayHead.clicked() } }
                }
                Label {
                    id: sysTrayBad
                    objectName: "chain.log.bad"
                    signal clicked()
                    onClicked: root.nodeLogBad = !root.nodeLogBad
                    visible: sysTray.open && sysTray.ofNode; anchors.right: parent.right; anchors.rightMargin: 14; y: 11; size: 11
                    text: Lang.t(root.nodeLogBad ? "Show every line" : "Only warnings and errors"); color: sysTrayBadHover.hovered ? root.signal : root.grey
                    HoverHandler { id: sysTrayBadHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: { root.forceActiveFocus(); sysTrayBad.clicked() } }
                }
                Rectangle { visible: sysTray.height > 40; y: 36; width: parent.width; height: 1; color: node.dim }
                Text { textFormat: Text.PlainText; visible: sysTray.open && !(sysTray.ofNode ? nodeLines.count : logList.count); x: 14; y: 48; width: parent.width - 28; wrapMode: Text.Wrap; font.family: root.sans; font.pixelSize: 13; color: root.fog; text: Lang.t(sysTray.none) }
                // the node's (the newest at the bottom; the times in it are world time)
                ListView {
                    id: nodeLines
                    objectName: "chain.log"
                    readonly property var newest: chainPart.it.lines.length ? Node.logLine(chainPart.it.lines[chainPart.it.lines.length - 1]) : null
                    visible: sysTray.ofNode && sysTray.height > 40
                    x: 14; y: 42; width: parent.width - 24; height: parent.height - 48; clip: true; boundsBehavior: Flickable.StopAtBounds
                    model: sysTray.open && sysTray.ofNode ? chainPart.it.lines.map(Node.logLine).filter((l) => !root.nodeLogBad || l.grade !== "") : []
                    onMovementEnded: root.nodeLogHeld = !atYEnd
                    onModelChanged: { root.nodeLogHeld = false; Qt.callLater(positionViewAtEnd) }
                    onHeightChanged: if (!root.nodeLogHeld) positionViewAtEnd()
                    delegate: Item {
                        id: nodeLine
                        required property var modelData
                        width: ListView.view.width; height: nodeLineSays.implicitHeight + 7
                        Text { textFormat: Text.PlainText; y: 3; font.family: root.mono; font.pixelSize: 11; color: root.grey; text: Lang.t(nodeLine.modelData.at) }
                        Rectangle { visible: nodeLine.modelData.grade !== ""; x: 62; y: 8; width: 6; height: 6; radius: 3; color: nodeLine.modelData.grade === "error" ? "#FB3748" : "#FEBC2E" }
                        Text { id: nodeLineSays; textFormat: Text.PlainText; x: 76; y: 3; width: parent.width - 86; wrapMode: Text.Wrap; font.family: root.mono; font.pixelSize: 11; color: nodeLine.modelData.grade ? root.paper : root.fog; text: Lang.t(nodeLine.modelData.says) }
                    }
                }
                // the app's own; a line with a + has details
                ListView {
                    id: logList
                    objectName: "node.log"
                    visible: !sysTray.ofNode && sysTray.height > 40
                    x: 14; y: 42; width: parent.width - 24; height: parent.height - 48; clip: true; boundsBehavior: Flickable.StopAtBounds
                    model: root.logRows
                    property bool foot: true
                    onMovementEnded: foot = atYEnd
                    onCountChanged: if (foot) Qt.callLater(positionViewAtEnd)
                    onHeightChanged: if (foot) positionViewAtEnd()
                    onVisibleChanged: if (visible) { foot = true; positionViewAtEnd() }
                    delegate: Item {
                        id: logRow
                        required property var modelData
                        required property int index
                        readonly property bool open: root.logOpen === modelData.id && !!modelData.details
                        readonly property var line: sysTray.appLine(modelData)
                        width: logList.width; height: logLine.implicitHeight + 10 + (open ? logMore.implicitHeight + 8 : 0)
                        Rectangle { anchors.fill: parent; color: root.paper; opacity: logHover.hovered && logRow.modelData.details ? 0.05 : 0 }
                        Text { textFormat: Text.PlainText; y: 5; text: logRow.line.at; font.family: root.mono; font.pixelSize: 11; color: root.grey }
                        Text { id: logLine; x: 76; y: 5; width: parent.width - 106; wrapMode: Text.Wrap; textFormat: Text.PlainText; text: logRow.line.says
                               font.family: root.mono; font.pixelSize: 11; lineHeight: 1.35; lineHeightMode: Text.ProportionalHeight; color: root.paper }
                        Text { textFormat: Text.PlainText; visible: !!logRow.modelData.details; anchors.right: parent.right; anchors.rightMargin: 14; y: 5; text: logRow.open ? "–" : "+"; font.family: root.mono; font.pixelSize: 11; color: root.signal }
                        Text { id: logMore; visible: logRow.open; x: 76; y: logLine.implicitHeight + 10; width: parent.width - 106; wrapMode: Text.Wrap; textFormat: Text.PlainText
                               text: logRow.modelData.details || ""; font.family: root.mono; font.pixelSize: 11; lineHeight: 1.35; lineHeightMode: Text.ProportionalHeight; color: root.grey }
                        HoverHandler { id: logHover; cursorShape: logRow.modelData.details ? Qt.PointingHandCursor : Qt.ArrowCursor }
                        TapHandler { onTapped: root.logOpen = logRow.open ? -1 : logRow.modelData.id }
                    }
                }
            }
        }
    }

    // ink at the start, then the room fades in
    Rectangle {
        anchors.fill: parent
        color: root.ink
        opacity: 1 - root.fade
        visible: opacity > 0.01
        Column {
            anchors.centerIn: parent
            spacing: 18
            Display { anchors.horizontalCenter: parent.horizontalCenter; size: 64; text: Lang.t("Parallel Shelf") }
            Label { anchors.horizontalCenter: parent.horizontalCenter; text: Lang.t("Opening the door"); color: root.grey }
            // while that takes a while: a light that goes along the board
            Item {
                anchors.horizontalCenter: parent.horizontalCenter; width: 280; height: 6
                Rectangle { visible: root.warming; y: 2; width: parent.width; height: 3; color: root.rust; clip: true
                    Rectangle { id: warmLight; width: 120; height: 3
                                gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: root.thin(root.signal, 0) } GradientStop { position: 0.5; color: root.signal } GradientStop { position: 1; color: root.thin(root.signal, 0) } }
                                SequentialAnimation on x { running: root.warming && root.visible; loops: Animation.Infinite
                                    NumberAnimation { from: -120; to: 280; duration: 2600; easing.type: Easing.InOutSine } } } }
            }
            Small { anchors.horizontalCenter: parent.horizontalCenter; horizontalAlignment: Text.AlignHCenter; color: root.grey
                    text: Lang.t(root.warming ? "This machine is learning to draw the room. Half a minute or so, once after an update.\nAfter that it opens at once."
                                       : "The first time after an update the room takes a few seconds to light.\nAfter that it opens at once.") }
        }
    }

    // --- small parts ------------------------------------------------------------------------------------
    // a title: the display serif, regular weight, set tight (-3%, -4% when large)
    component Display: Text { textFormat: Text.PlainText
        property real size: 28
        font.family: root.serif; font.pixelSize: size; font.weight: Font.Normal
        font.letterSpacing: -size * (size >= 60 ? 0.04 : 0.03)
        lineHeight: size >= 60 ? 0.98 : 1.0; lineHeightMode: Text.ProportionalHeight
        wrapMode: Text.Wrap; color: root.paper
    }
    // a label: small uppercase mono
    // Her Christmas hat, on her portrait (where it lies on the picture's 822 by 768 points).
    component Hat: Image {
        x: parent.width * 252 / 822; y: parent.height * -30 / 768; width: parent.width * 478 / 822; height: parent.height * 270 / 768
        source: root.festive ? "tex/bagira-hat.png" : ""; asynchronous: true; mipmap: true; smooth: true
        visible: root.festive && parent.status === Image.Ready
    }
    component Label: Text { textFormat: Text.PlainText
        property real size: 12
        font.family: root.mono; font.pixelSize: size; font.weight: root.labelWeight
        font.capitalization: Font.AllUppercase; color: root.paper
    }
    // small running text: the interface face, sentence case (mono is for labels and data)
    component Small: Text { textFormat: Text.PlainText
        font.family: root.sans; font.pixelSize: 13; lineHeight: 1.4; lineHeightMode: Text.ProportionalHeight
        wrapMode: Text.Wrap; color: root.paper
    }
    // The name over a half of the art page, and a line about it.
    component ArtHead: Item {
        property string title: ""
        property string words: ""
        property int lines: 1
        height: 30 + lines * 17
        Display { width: parent.width; size: 23; maximumLineCount: 1; elide: Text.ElideRight; text: parent.title }
        Small { y: 30; width: parent.width; font.pixelSize: 12; color: root.fog; maximumLineCount: parent.lines; elide: Text.ElideRight; text: parent.words }
    }
    component Meta: Text { textFormat: Text.PlainText; font.family: root.mono; font.pixelSize: 12; color: root.grey }
    // A column that can be taller than the room it is given: then it scrolls, and the thin mark the lists
    // have says where you are. What stands in it is `gutter` narrower (`inner`), so the mark is never over words.
    component Dusk: Rectangle {
        property real under: 99                          // how much is hidden below: a line that is all but there is not darkened
        height: 18; visible: under > 2; opacity: Math.min(1, under / 40)
        gradient: Gradient { GradientStop { position: 0; color: root.thin(root.ink, 0) } GradientStop { position: 1; color: root.ink } }
    }
    component Scroll: Flickable {
        id: scroll
        property real gutter: 12
        readonly property real inner: width - gutter
        readonly property bool more: contentHeight > height + 1
        clip: true; boundsBehavior: Flickable.StopAtBounds; contentWidth: width; interactive: more
        onContentHeightChanged: if (contentY > Math.max(0, contentHeight - height)) contentY = Math.max(0, contentHeight - height)
        Dusk { parent: scroll; z: 1; width: scroll.inner; y: scroll.height - height; under: scroll.contentHeight - scroll.contentY - scroll.height }
        Rectangle {
            parent: scroll; z: 1                            // on the frame, not on what scrolls
            visible: scroll.more; x: scroll.width - 3; width: 3; color: root.grey; opacity: 0.6
            y: scroll.height * scroll.visibleArea.yPosition; height: Math.max(24, scroll.height * scroll.visibleArea.heightRatio)
        }
    }
    // a picture, drawn from its strokes at whatever size it is given
    component Drawing: Canvas {
        id: drawing
        property string art: ""
        property string drawn: ""          // what is on it now: a picture with a stroke more costs that stroke, not all of it again
        readonly property int faceRev: root.faceRev
        property int again: 0              // drawn anew each time this changes
        function afresh() { drawn = ""; requestPaint() }
        // (a new texture a moment after it comes into view: see studio.renew. The picture itself is not drawn again)
        property bool nudged: false
        Timer { running: drawing.visible && drawing.available; repeat: true; property int step: 0; interval: [50, 200, 750, 750][step]
                onRunningChanged: step = 0
                onTriggered: if (step < 3) { step++; drawing.nudged = true; drawing.requestPaint() } else stop() }
        onAgainChanged: afresh()
        onFaceRevChanged: afresh()
        onCanvasSizeChanged: afresh()
        onAvailableChanged: if (available) afresh()
        onVisibleChanged: if (visible) afresh()
        onArtChanged: requestPaint()
        onWidthChanged: afresh()
        onHeightChanged: afresh()
        onPaint: {
            const ctx = getContext("2d")
            if (nudged) { nudged = false; if (drawn && drawn === art) { Paint.touch(ctx); return } }
            if (drawn && art.length > drawn.length && art.charAt(drawn.length) === "." && art.slice(0, drawn.length) === drawn) Paint.drawMore(ctx, height, art, drawn.length, width)
            else Paint.draw(ctx, width, height, art)
            drawn = art
        }
    }
    // one picture in the studio's lists: a click chooses it
    component Thumb: Rectangle {
        id: thumb
        property var picture: null
        property bool keeps: false         // a second press does not put it back
        readonly property bool on: !!picture && root.picked === picture.id
        width: 84; height: 59; color: "transparent"
        Drawing { width: Math.floor(parent.width); height: Math.floor(parent.height); art: thumb.picture ? thumb.picture.art : "" }
        Rim { on: thumb.on }
        Rectangle {
            visible: mark.text !== ""; x: thumb.on ? 4 : 0; y: Math.floor(parent.height) - height - (thumb.on ? 4 : 0); width: mark.implicitWidth + 8; height: 13; color: root.ink
            Text { textFormat: Text.PlainText; id: mark; anchors.centerIn: parent; font.family: root.mono; font.pixelSize: 8; font.weight: root.labelWeight; color: root.signal
                   text: Lang.t(!thumb.picture ? "" : thumb.picture.art === root.hangingArt ? "HANGING" : root.mostLiked && thumb.picture.id === root.mostLiked.id ? "MOST LIKED" : thumb.picture.mine && thumb.picture.sent ? "SHARED" : thumb.picture.mine && thumb.picture.shared ? "SENDING" : "") }
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: { root.easelNote = ""; root.picked = thumb.on && !thumb.keeps ? "" : thumb.picture.id } }
    }
    // A heart and a word: what you like. The heart is filled once you do. (Without a hand to press it, `still`, it only tells.)
    component Like: Item {
        id: like
        property bool on: false
        property bool still: false
        property string words: ""
        signal tapped()
        implicitWidth: likeHeart.width + 8 + likeWords.implicitWidth; implicitHeight: 24
        Canvas {
            id: likeHeart
            readonly property color tone: like.on ? root.signal : likeOver.hovered ? root.paper : root.fog
            readonly property bool full: like.on
            width: 18; height: 17; anchors.verticalCenter: parent.verticalCenter
            onToneChanged: requestPaint()
            onFullChanged: requestPaint()
            onPaint: {
                const c = getContext("2d")
                c.reset(); c.beginPath(); c.moveTo(9, 15.5)
                c.bezierCurveTo(4.5, 12, 1.2, 9.2, 1.2, 5.8); c.bezierCurveTo(1.2, 3.2, 3.1, 1.5, 5.3, 1.5); c.bezierCurveTo(6.9, 1.5, 8.2, 2.4, 9, 3.8)
                c.bezierCurveTo(9.8, 2.4, 11.1, 1.5, 12.7, 1.5); c.bezierCurveTo(14.9, 1.5, 16.8, 3.2, 16.8, 5.8); c.bezierCurveTo(16.8, 9.2, 13.5, 12, 9, 15.5); c.closePath()
                if (full) { c.fillStyle = tone; c.fill() }
                c.lineWidth = 1.5; c.strokeStyle = tone; c.stroke()
            }
        }
        Label { id: likeWords; x: likeHeart.width + 8; anchors.verticalCenter: parent.verticalCenter; size: 12; text: Lang.t(like.words); color: likeHeart.tone }
        HoverHandler { id: likeOver; enabled: !like.still; margin: 6; cursorShape: Qt.PointingHandCursor }
        TapHandler { enabled: !like.still; margin: 6; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { root.forceActiveFocus(); like.tapped() } }
    }
    // a key of the keyboard, drawn the same wherever one is named: on the list by the door, under the middle
    // of the view, in a question. Hot: the one to press now.
    component Key: Rectangle {
        id: key
        property string cap
        property bool hot: true
        property bool lit: false            // the one key to press here: it is lit through, as a key of a console is
        property real size: 11
        width: Math.max(height, keyCap.implicitWidth + size); height: size + 11; radius: 4
        color: lit ? root.signal : root.thin(root.ink, 0.9); border.color: lit || hot ? root.signal : root.outline
        Behavior on color { ColorAnimation { duration: 110 } }
        Rectangle { x: 2; y: parent.height - 3; width: parent.width - 4; height: 2; color: key.lit ? root.thin(root.ink, 0.34) : root.thin(root.paper, 0.20) }      // it stands off the board: the front of the cap
        Label { id: keyCap; anchors.centerIn: parent; anchors.verticalCenterOffset: -1; size: key.size; text: key.cap; color: key.lit ? root.ink : key.hot ? root.signal : root.paper }
    }
    // A word in a line that can be pressed, with its key before it (a key stands after a button, and before a word).
    // Main: the answer the line is there for; its key is lit.
    component KeyWord: Item {
        id: keyWord
        property string cap: ""
        property string words: ""
        property bool main: false
        property bool keyed: true          // false while the letters are not the room's: no key is shown
        readonly property bool capped: keyed && cap !== ""
        signal tapped()
        implicitWidth: (capped ? wordKey.width + 8 : 0) + wordText.implicitWidth; implicitHeight: 22
        Key { id: wordKey; visible: keyWord.capped; anchors.verticalCenter: parent.verticalCenter; cap: keyWord.cap; hot: false; lit: keyWord.main }
        Text { id: wordText; textFormat: Text.PlainText; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; font.family: root.sans; font.pixelSize: 13; text: Lang.t(keyWord.words); color: wordOver.hovered ? root.signal : root.paper
               Rectangle { y: parent.height; width: parent.width; height: 1; color: parent.color; opacity: wordOver.hovered ? 1 : 0.45 } }
        HoverHandler { id: wordOver; cursorShape: Qt.PointingHandCursor }
        TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { root.forceActiveFocus(); keyWord.tapped() } }
    }
    // Close, as every card has it: in its upper right corner, on the line of its kicker. It keeps the press to itself,
    // so nothing under the card hears it too. (The words stand in an Item that takes the press: a Text refuses a press
    // it has no link for, and what lies under it would then take the press away from the handler.)
    component CardClose: Item {
        id: cardClose
        signal closed()
        property color tone: root.fog
        property alias text: closeWords.text
        property alias font: closeWords.font
        implicitWidth: closeWords.implicitWidth; implicitHeight: closeWords.implicitHeight
        Text { id: closeWords; textFormat: Text.PlainText; text: Lang.t("CLOSE  ×"); font.family: root.mono; font.pixelSize: 11; font.weight: root.labelWeight; color: cardCloseOver.hovered ? root.signal : cardClose.tone }
        HoverHandler { id: cardCloseOver; margin: 9; cursorShape: Qt.PointingHandCursor }
        TapHandler { margin: 9; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: cardClose.closed() }
    }
    // BACK, to the left of a card's CLOSE, in CLOSE's own letters: there while you came to this card through another
    // one, and a press takes you back to that one (root.backCard). It is written into the card's CLOSE, as its child,
    // so it stands, fades and is named with it: "desk.close" has "desk.back". (The word lies in an Item that takes the
    // press: a Text that held the press itself would hand it on to what lies under the card.)
    component Back: Item {
        readonly property bool there: root.panelTrail.length > 0
        objectName: parent ? String(parent.objectName || "").replace(/close$/, "back") : ""
        visible: there
        width: backWord.implicitWidth; height: backWord.implicitHeight
        anchors.right: parent ? parent.left : undefined; anchors.rightMargin: 28
        Text { id: backWord; textFormat: Text.PlainText; text: Lang.t("←  BACK"); font.family: root.mono; font.pixelSize: 11; font.weight: root.labelWeight; color: backOver.hovered ? root.signal : root.fog }
        HoverHandler { id: backOver; cursorShape: Qt.PointingHandCursor }
        TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { root.forceActiveFocus(); root.backCard() } }      // (as a button: it keeps the click to itself)
    }
    // light round something lit, or the shade under something that stands off the room: rings, each a little
    // wider and as thin as breath. Only the rings are drawn, so what they lie round costs nothing.
    component Halo: Item {
        id: halo
        property color tone: root.signal
        property var rings: [[3, 0.16], [7, 0.10], [12, 0.06], [18, 0.035]]
        property real round: 12
        property real drop: 0               // how far below it the shade falls
        anchors.fill: parent; z: -1
        Repeater { model: halo.rings
                   Rectangle { required property var modelData; readonly property real out: modelData[0]
                               x: -out; y: -out + halo.drop; width: halo.width + out * 2; height: halo.height + out * 2; radius: halo.round + out; color: "transparent"
                               border.width: out + halo.drop; border.color: root.thin(halo.tone, modelData[1]) } }
    }
    // --- the studio's own small parts
    // The shade of something that stands off what is behind it, soft enough for white paper: the further out, the lower it falls.
    component Lift: Item {
        id: lift
        property real reach: 26
        property real drop: 7
        property int count: 24
        property real depth: 0.46
        anchors.fill: parent; z: -1
        Repeater { model: root.fall(lift.reach, lift.count, lift.depth)
                   Rectangle { required property var modelData; readonly property real out: modelData[0]; readonly property real low: lift.drop * out / lift.reach
                               x: -out; y: -out + low; width: lift.width + out * 2; height: lift.height + out * 2; radius: out; color: "transparent"
                               border.width: out + low; border.color: root.thin(root.night, modelData[1]) } }
    }
    // The edge of something with a colour of its own: a line of light laid over the colour, not beside it, so that nothing
    // shows between the two. What is chosen has a yellow line round it, and a dark one within.
    component Rim: Item {
        property bool on: false
        property bool strong: false
        property bool dim: false           // a paint as dark as the card: more light on its edge, or it is lost
        property real out: 0               // how far outside it the yellow line lies
        width: parent ? Math.floor(parent.width) : 0; height: parent ? Math.floor(parent.height) : 0
        Rectangle { visible: !parent.on; anchors.fill: parent; color: "transparent"; border.color: Qt.rgba(1, 1, 1, parent.dim ? (parent.strong ? 0.62 : 0.40) : parent.strong ? 0.28 : 0.16) }
        Rectangle { visible: parent.on && parent.dim; anchors.fill: parent; anchors.margins: 4 - parent.out; color: "transparent"; border.color: Qt.rgba(1, 1, 1, 0.40) }
        Rectangle { visible: parent.on; anchors.fill: parent; anchors.margins: -parent.out; color: "transparent"; border.color: root.signal; border.width: 2
                    Rectangle { anchors.fill: parent; anchors.margins: 2; color: "transparent"; border.color: root.ink; border.width: 2 } }
    }
    // A drawer of the studio: it slides out of the column it belongs to, over the table.
    component Drawer: Rectangle {
        id: drawer
        property string kind: ""
        property bool under: false         // it comes down from a line over the sheet, not out of a column
        readonly property bool out: studio.open === kind
        z: 3; color: root.ink; border.color: studio.line        // (solid: it hangs over white paper and over the dark wall)
        visible: opacity > 0.01; opacity: out ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 130 } }
        transform: Translate { x: drawer.out || drawer.under ? 0 : 10; y: drawer.out || !drawer.under ? 0 : -10
                               Behavior on x { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } } Behavior on y { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } } }
        Lift {}
        MouseArea { anchors.fill: parent; onWheel: (w) => { w.accepted = true } }
    }
    // A line you press: a mark, a name, what it stands at, and an arrow where a drawer opens. Yellow is what is in your hand.
    component Pick: Item {
        id: pickLine
        property string mark: ""           // a sign (Paint.sign),
        property int shape: -1             // or a tool's mark (Paint.icon)
        property bool solid: true
        property string paint: ""
        property string words: ""
        property string said: ""
        property bool lit: false           // what is said is said in yellow
        property bool on: false
        property bool more: false          // it opens something,
        property bool out: false           // and that is open
        property string key: ""
        signal tapped()
        width: parent ? parent.width : 0; height: 30
        readonly property color line: on ? root.signal : lineOver.hovered || out ? root.paper : studio.clear
        Rectangle { anchors.fill: parent; anchors.leftMargin: -7; anchors.rightMargin: -7; color: root.paper; opacity: pickLine.out ? 0.09 : lineOver.hovered ? 0.06 : 0; Behavior on opacity { NumberAnimation { duration: 110 } } }
        Canvas {
            id: lineMark
            visible: pickLine.mark !== "" || pickLine.shape >= 0
            width: pickLine.shape >= 0 ? 26 : 20; height: 20; x: pickLine.shape >= 0 ? -3 : 0; anchors.verticalCenter: parent.verticalCenter
            readonly property string all: [pickLine.mark, pickLine.shape, pickLine.solid, pickLine.paint, pickLine.line, root.faceRev, studio.fresh].join()
            onAllChanged: requestPaint()
            onAvailableChanged: if (available) requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            onPaint: { const ctx = getContext("2d"); if (pickLine.shape >= 0) Paint.icon(ctx, width, height, Paint.shapeOf(pickLine.shape, pickLine.solid), pickLine.on ? "2" : "1", pickLine.solid); else if (pickLine.mark) Paint.sign(ctx, width, height, pickLine.mark, String(pickLine.line), pickLine.paint) }
        }
        Text { textFormat: Text.PlainText; x: lineMark.visible ? 29 : 0; width: lineArrow.x - x - (lineSaid.text ? lineSaid.implicitWidth + 8 : 0); elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter
               text: Lang.t(pickLine.words); font.family: root.sans; font.pixelSize: studio.low ? 12 : 13; color: pickLine.line }
        Label { id: lineSaid; anchors.right: lineArrow.left; anchors.rightMargin: pickLine.more ? 5 : 0; anchors.verticalCenter: parent.verticalCenter; text: Lang.t(pickLine.said); size: 10; color: pickLine.lit ? root.signal : root.grey }
        Canvas {
            id: lineArrow
            width: pickLine.more ? 14 : 0; height: 14; anchors.right: parent.right; anchors.rightMargin: pickLine.more ? -3 : 0; anchors.verticalCenter: parent.verticalCenter; visible: pickLine.more
            rotation: pickLine.out ? 180 : 0
            readonly property string all: [pickLine.line, studio.fresh].join()
            onAllChanged: requestPaint()
            onAvailableChanged: if (available) requestPaint()
            onPaint: if (width > 0) Paint.sign(getContext("2d"), width, height, "more", String(pickLine.line))
        }
        HoverHandler { id: lineOver; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (pickLine.key) studio.named(pickLine, "", pickLine.key, hovered) }
        TapHandler { onTapped: { root.forceActiveFocus(); pickLine.tapped() } }
    }
    // a small button: a sign, a shape's mark, or a word. Yellow is what is on.
    component Tap: Rectangle {
        id: tap
        property string mark: ""           // a sign (Paint.sign),
        property int shape: -1             // or a tool's mark (Paint.icon),
        property string words: ""          // or a word
        property string face: ""           // (set in this type, not as a label)
        property bool solid: true
        property string paint: ""          // the colour the sign shows
        property real lead: 0              // room before the word
        property bool slim: false
        property bool boxed: false
        property bool hers: false          // Bagira's: a gold plate with dark letters, until it is on
        readonly property bool plate: hers && !on
        property bool on: false
        property bool usable: true
        property bool held: false          // what it opens is open
        property string name: ""
        property string key: ""
        property real beyond: 0            // it takes a press this far beyond its edge (a narrow one, with room beside it)
        readonly property real implicitWord: word.implicitWidth
        signal tapped()
        width: words !== "" ? word.implicitWidth + (slim ? 16 : 20) + lead : 30; height: boxed ? 30 : 28
        color: on && boxed ? Qt.rgba(1, 0.83, 0.16, 0.10) : (tapOver.hovered || held) && usable ? Qt.rgba(245 / 255, 245 / 255, 239 / 255, 0.09) : "transparent"
        border.width: boxed || hers || (on && slim) ? 1 : 0; border.color: on ? root.signal : plate ? root.signal : studio.line
        opacity: usable || boxed ? 1 : 0.35; z: on ? 1 : 0
        readonly property color line: on ? root.signal : plate ? root.ink : tapOver.hovered ? root.paper : studio.clear
        Rectangle {
            visible: tap.plate; anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.tint(root.signal, root.thin(root.paper, tapOver.hovered || tap.held ? 0.55 : 0.25)) }
                GradientStop { position: 1; color: Qt.tint(root.tan, root.thin(root.signal, tapOver.hovered || tap.held ? 0.90 : 0.58)) }
            }
            border.color: root.signal
            Halo { round: 0; opacity: tapOver.hovered || tap.held ? 1 : 0.45; Behavior on opacity { NumberAnimation { duration: 160 } } }
            Rectangle { x: 1; y: 1; width: parent.width - 2; height: 1; color: root.thin(root.paper, 0.75) }      // the lamp above catches its upper edge
        }
        Text { textFormat: Text.PlainText; id: word; visible: tap.words !== ""; anchors.centerIn: parent; anchors.horizontalCenterOffset: tap.lead / 2; text: Lang.t(tap.words); color: tap.line
               font.family: tap.face || root.mono; font.pixelSize: tap.face ? 15 : 10; font.weight: tap.face ? Font.Normal : root.labelWeight; font.capitalization: tap.face ? Font.MixedCase : Font.AllUppercase }
        Canvas {
            id: tapMark
            visible: tap.mark !== "" || tap.shape >= 0
            readonly property real s: Math.min(24, Math.min(tap.width, tap.height) - 6)
            opacity: tap.usable ? 1 : 0.35
            anchors.centerIn: parent; anchors.horizontalCenterOffset: tap.hers && tap.words !== "" ? 18 - tap.width / 2 : 0; width: tap.shape >= 0 ? Math.round(tap.width - 6) : s; height: tap.shape >= 0 ? Math.round(tap.height - 6) : s
            readonly property string all: [tap.mark, tap.shape, tap.solid, tap.paint, tap.line, root.faceRev, studio.fresh].join()
            onAllChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onAvailableChanged: if (available) requestPaint()
            onPaint: { const ctx = getContext("2d"); if (tap.shape >= 0) Paint.icon(ctx, width, height, Paint.shapeOf(tap.shape, tap.solid), tap.on ? "2" : "1", tap.solid); else if (tap.mark) Paint.sign(ctx, width, height, tap.mark, String(tap.line), tap.hers ? String(tap.on ? root.ink : root.signal) : tap.paint) }
        }
        HoverHandler { id: tapOver; margin: tap.beyond; cursorShape: tap.usable ? Qt.PointingHandCursor : Qt.ArrowCursor; onHoveredChanged: if (tap.name || tap.key) studio.named(tap, tap.name, tap.key, hovered) }
        TapHandler { enabled: tap.usable; margin: tap.beyond; onTapped: { root.forceActiveFocus(); tap.tapped() } }
    }
    // a paint: square, as in a box
    component Swatch: Item {
        id: swatch
        property color paint: "transparent"
        property bool on: false
        property bool empty: false
        property string name: ""
        property real gap: 0               // to the next one: a press in its nearer half is a press on this (never the very middle, which is nobody's)
        readonly property real beyond: Math.max(0, (gap - 0.5) / 2)
        signal tapped()
        Rectangle { anchors.fill: parent; color: swatch.paint }
        Rim { on: swatch.on; out: 2; strong: swatchOver.hovered; dim: !swatch.empty && Paint.isDim(String(swatch.paint)); opacity: swatch.empty ? 0.75 : 1 }
        HoverHandler { id: swatchOver; enabled: !swatch.empty; margin: swatch.beyond; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (swatch.name) studio.named(swatch, swatch.name, "", hovered) }
        TapHandler { enabled: !swatch.empty; margin: swatch.beyond; onTapped: { root.forceActiveFocus(); swatch.tapped() } }
    }
    // a sheet of paper, small, with what is printed on it
    component PaperBit: Rectangle {
        id: bitOf
        property string paper: "4"
        property bool on: false
        color: Paint.colourOf(Paint.ERASER, paper)
        Canvas { id: bitPrint; anchors.fill: parent; visible: Paint.printed(bitOf.paper); readonly property int fresh: studio.fresh; onFreshChanged: requestPaint(); onVisibleChanged: if (visible) requestPaint(); onPaint: Paint.paperBit(getContext("2d"), width, height, bitOf.paper)
                 readonly property string paper: bitOf.paper
                 onPaperChanged: requestPaint()
                 onAvailableChanged: if (available) requestPaint() }
        Rim { on: bitOf.on; strong: true }
    }
    // how much of something: a name, a number, and a track to pull along
    component Slide: Item {
        id: slide
        property string name: ""
        property string said: ""
        property real at: 0                // 0 to 1
        property bool wedge: false         // the track grows from thin to wide
        property string paint: ""          // or goes from clear to this colour
        property bool usable: true
        readonly property alias pulling: slideArea.pressed
        property bool steps: false         // the wheel goes by steps of its own, not by a part of the track
        signal moved(real v)
        signal stepped(int by)
        height: studio.low ? 34 : 42; enabled: usable; opacity: usable ? 1 : 0.35
        readonly property real numberWide: slideNumber.implicitWidth
        Label { text: Lang.t(slide.name); size: 10; color: root.fog; opacity: 0.8 }
        Label { id: slideNumber; anchors.right: parent.right; text: Lang.t(slide.said); size: 11; color: root.fog }
        Canvas {
            id: track
            width: parent.width; height: 14; anchors.bottom: parent.bottom; anchors.bottomMargin: 2
            readonly property string all: [slide.at.toFixed(4), slide.paint, width, studio.fresh].join()
            onAllChanged: requestPaint()
            onAvailableChanged: if (available) requestPaint()
            onPaint: Paint.track(getContext("2d"), width, height, slide.at, slide.wedge, slide.paint, studio.onWood)
        }
        Rectangle { x: Math.round(Math.max(0, Math.min(1, slide.at)) * (parent.width - 4)) - 2; anchors.verticalCenter: track.verticalCenter; width: 8; height: studio.low ? 16 : 20; color: slideArea.containsMouse || slideArea.pressed ? root.paper : root.fog; border.color: root.ink; border.width: 2 }
        MouseArea {
            id: slideArea
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; height: 24; hoverEnabled: true; preventStealing: true; cursorShape: Qt.PointingHandCursor
            function go(m) { slide.moved(Math.max(0, Math.min(1, (m.x - 2) / (width - 4)))) }
            onPressed: m => { root.forceActiveFocus(); go(m) }
            onPositionChanged: m => { if (pressed) go(m) }
            onWheel: (w) => { w.accepted = true; if (slide.steps) slide.stepped(w.angleDelta.y > 0 ? 1 : -1); else slide.moved(Math.max(0, Math.min(1, slide.at + (w.angleDelta.y > 0 ? 0.02 : -0.02)))) }
        }
    }
    // The shade a card throws on the room, and the lamp's light on it: a warm fall from above, the upper and the
    // left edge catch it, and the tab at the corner is where it is brightest. Two gradients and two hairlines.
    component Shade: Halo { tone: root.night; round: 0; drop: 14; rings: root.fall(72, 18, 0.62) }
    component Lamplit: Item {
        id: lam
        property bool tab: true
        anchors.fill: parent
        Rectangle { x: 1; y: 1; width: parent.width - 2; height: Math.min(parent.height - 2, 320)
                    gradient: Gradient { GradientStop { position: 0; color: root.thin(root.lamp, 0.30) } GradientStop { position: 0.35; color: root.thin(root.lamp, 0.12) } GradientStop { position: 1; color: root.thin(root.lamp, 0) } } }
        Rectangle { width: parent.width; height: 1
                    gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: root.paper } GradientStop { position: 0.5; color: root.thin(root.paper, 0.62) } GradientStop { position: 1; color: root.thin(root.paper, 0.30) } } }
        Rectangle { width: 1; height: parent.height
                    gradient: Gradient { GradientStop { position: 0; color: root.thin(root.paper, 0.85) } GradientStop { position: 0.6; color: root.thin(root.paper, 0.18) } GradientStop { position: 1; color: root.thin(root.paper, 0) } } }
        Rectangle { visible: lam.tab; width: 44; height: 3; color: root.signal }              // a tab at the corner: this card is live
    }
    // Rings that fall off without a step: how far, in how many, and how dark at the edge itself.
    function fall(reach, count, depth) { const l = []; for (let i = 1; i <= count; i++) l.push([reach * Math.pow(i / count, 1.35), depth * 2 / count * (1 - (i - 0.5) / count)]); return l }
    // The figures of a line such as "1,284 books  ·  37 readers hold them", set as figures; what is no figure stays words.
    function lineFigures(line) { return String(line).split("  ·  ").map((p) => /^(\d[\d,.]*)\s+(.+)$/.exec(p)).filter((m) => !!m).map((m) => [m[1], m[2]]) }
    function lineWords(line) { return String(line).split("  ·  ").filter((p) => !/^(\d[\d,.]*)\s+(.+)$/.test(p)).join("  ·  ") }
    component Figures: Row {
        id: figs
        property string line
        property real size: 52
        spacing: 34
        Repeater { model: root.lineFigures(figs.line)
                   Column { required property var modelData; spacing: 3
                            Display { anchors.right: parent.right; size: figs.size; lineHeight: 0.92; text: parent.modelData[0]; wrapMode: Text.NoWrap }
                            Small { anchors.right: parent.right; font.pixelSize: 13; lineHeight: 1.0; color: root.fog; text: parent.modelData[1]; wrapMode: Text.NoWrap } } }
    }
    component SmallShade: Halo { tone: root.night; round: 0; drop: 7; rings: root.fall(30, 10, 0.60) }      // for the slips that hang close to you
    // A button. Filled: the one thing to do here, lit in signal, and its light grows under the hand. Outlined:
    // everything else. The arrow leans the way you are about to go, and a press goes down.
    component Btn: Rectangle {
        id: btn
        property string label
        property bool outlined: false
        property bool arrow: true
        signal clicked()
        property bool onPaper: false       // on paper: ink where it would be paper
        property bool lamp: false          // a small square before the label,
        property bool lit: false           // signal yellow while lit
        property bool big: false           // the one thing to do in a whole view
        // Where its label changes ("Keep", then "On its way…"): every label it comes to carry. It is as wide as the longest of them
        // from the start, and what it says stands in the middle, so nothing beside it moves. (roomArrow: the longest has the arrow.)
        // fit is the width it needs; rows that end in one line give a button more than that (the chosen book's, on a shelf's card).
        property var room: []
        property bool roomArrow: false
        readonly property bool bright: !outlined && !onPaper
        readonly property color says: bright ? root.ink : outlined !== onPaper ? root.paper : onPaper && outlined ? root.ink : root.paper
        readonly property real pad: big ? 20 : 14
        readonly property real carries: (lamp ? 16 : 0) + bl.implicitWidth + (arrow ? 10 + ba.implicitWidth : 0)
        readonly property real lead: Math.round((width - carries) / 2)      // (no wider than its label: its padding)
        readonly property real fit: Math.ceil(pad * 2 + Math.max(carries, room.length ? (lamp ? 16 : 0) + bw.implicitWidth + (roomArrow ? 10 + ba.implicitWidth : 0) : 0))
        width: fit; height: big ? 48 : 36
        radius: outlined ? 0 : 12
        color: onPaper ? (outlined ? (bh.hovered ? root.thin(root.ink, 0.09) : "transparent") : (bh.hovered ? root.slate : root.ink))
             : outlined ? root.thin(root.paper, bt.pressed ? 0.26 : bh.hovered ? 0.12 : 0)
                        : (bt.pressed ? Qt.tint(root.signal, root.thin(root.ink, 0.16)) : bh.hovered ? Qt.tint(root.signal, root.thin(root.paper, 0.42)) : root.signal)
        border.color: !outlined ? "transparent" : onPaper ? root.thin(root.ink, 0.55) : bh.hovered ? root.paper : root.outline
        Behavior on color { ColorAnimation { duration: 110 } }
        Behavior on border.color { ColorAnimation { duration: 110 } }
        transform: Translate { y: bt.pressed ? 1 : 0 }
        Halo { visible: btn.bright; opacity: bt.pressed ? 0.3 : bh.hovered ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 160 } } }
        Rectangle { visible: btn.bright; x: 10; y: 1; width: parent.width - 20; height: 1; color: root.thin(root.paper, 0.75) }                 // the lamp above catches its upper edge
        Rectangle { visible: btn.lamp; x: btn.lead; anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8
                    color: btn.lit ? root.signal : "transparent"; border.color: btn.lit ? root.signal : root.grey
                    Halo { visible: btn.lit; round: 0; rings: [[2, 0.30], [5, 0.16], [9, 0.08]] } }
        Label { id: bl; x: btn.lead + (btn.lamp ? 16 : 0); anchors.verticalCenter: parent.verticalCenter; size: btn.big ? 14 : 12; text: Lang.t(btn.label); color: btn.says }
        Label { id: bw; visible: false; size: bl.size; text: Lang.t(btn.room.join("\n")) }
        Label { id: ba; visible: btn.arrow; x: bl.x + bl.implicitWidth + 10 + (bh.hovered ? 4 : 0); anchors.verticalCenter: parent.verticalCenter; size: bl.size; text: "→"; color: btn.says
                Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } } }
        HoverHandler { id: bh; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: bt; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { root.forceActiveFocus(); btn.clicked() } }      // (it keeps the click to itself: nothing under the card it stands on hears it too)
    }
    // A sticky note. There is one kind in the room: a sheet off the yellow pad on the desk, ink lettering,
    // a pin. The note you write on, the notes in the card and the notes on the board are this same thing at
    // different sizes, so what you write is what hangs. Everything on it is measured from its width.
    // The cork the notes hang on, in the frame it has on the wall: grain drawn once from the wood colours, the lamp from above.
    component Cork: Rectangle {
        id: corkBoard
        color: Qt.tint(Qt.tint(root.tan, root.thin(root.rust, 0.62)), root.thin(root.ink, 0.30)); border.width: 7; border.color: Qt.tint(root.rust, root.thin(root.ink, 0.38))
        Canvas {
            anchors.fill: parent; anchors.margins: 7
            onPaint: {
                const c = getContext("2d"), tones = [root.night, root.tan, root.rust, root.ink, root.tan]
                let seed = 11; const next = () => (seed = (seed * 16807) % 2147483647) / 2147483647
                c.reset()
                for (let i = 0, n = Math.round(width * height / 70); i < n; i++) {
                    c.fillStyle = root.thin(tones[i % 5], 0.12 + 0.30 * next())
                    c.beginPath(); c.ellipse(next() * width, next() * height, 1 + 3.4 * next(), 1 + 2.0 * next()); c.fill()
                }
            }
        }
        Rectangle { anchors.fill: parent; anchors.margins: 7                                    // lit from above, and the frame's shade along its top and left
                    gradient: Gradient { GradientStop { position: 0; color: root.thin(root.tan, 0.26) } GradientStop { position: 0.5; color: root.thin(root.tan, 0) } GradientStop { position: 1; color: root.thin(root.night, 0.42) } } }
        Rectangle { x: 7; y: 7; width: parent.width - 14; height: 7; gradient: Gradient { GradientStop { position: 0; color: root.thin(root.night, 0.6) } GradientStop { position: 1; color: root.thin(root.night, 0) } } }
        Rectangle { x: 7; y: 7; width: 5; height: parent.height - 14; gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: root.thin(root.night, 0.45) } GradientStop { position: 1; color: root.thin(root.night, 0) } } }
        Rectangle { width: parent.width; height: 1; color: root.thin(root.tan, 0.75) }          // the frame's upper edge catches the lamp
    }
    component Note: Item {
        id: note
        property string words: ""
        property real lean: 0              // degrees it hangs askew
        property bool own: false           // yours: a pale pin
        property string sizeFor: ""        // a blank note that is written on: the words its lettering is sized for
        readonly property real edge: width * 0.045                // from the paper's edge to the lettering
        readonly property real head: height * 0.125               // under the pin
        // The lettering is as big as the words allow: a few words fill the note, many are set smaller, and a
        // word is never broken to make it fit. The pad you write on asks the same question of the same paper,
        // so a note reads the same on the pad and on the board.
        readonly property real letter: lettering.fontInfo.pixelSize
        readonly property bool unbroken: /\S{30,}/.test(lettering.text)     // (only then: an ordinary word is never broken)
        rotation: lean
        Rectangle { x: note.width * 0.016; y: note.width * 0.024; width: parent.width; height: parent.height; color: root.ink; opacity: 0.3 }       // its shadow
        Rectangle { anchors.fill: parent; color: root.signal }
        Rectangle { width: parent.width; height: parent.height * 0.17; color: root.ink; opacity: 0.045 }             // the strip that sticks
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: parent.height * 0.10; color: root.paper; opacity: 0.10 }   // the free edge lifts a little
        Text {
            id: lettering
            anchors.fill: parent; anchors.margins: note.edge; anchors.topMargin: note.head
            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
            textFormat: Text.PlainText; text: note.words !== "" ? note.words : note.sizeFor; opacity: note.words !== "" ? 1 : 0
            wrapMode: note.unbroken ? Text.Wrap : Text.WordWrap; elide: Text.ElideRight
            fontSizeMode: Text.Fit; minimumPixelSize: Math.max(5, Math.round(note.width * 0.062))
            font.family: root.serif; font.italic: true; lineHeight: 0.96; color: root.ink
            font.pixelSize: Math.round(note.width * 0.20)
        }
        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: note.width * 0.03; width: note.width * 0.052; height: width; radius: width / 2
                    color: note.own ? root.paper : root.ink; border.color: root.ink; border.width: note.own ? Math.max(1, width * 0.15) : 0
                    Rectangle { x: parent.width * 0.22; y: parent.height * 0.2; width: parent.width * 0.26; height: width; radius: width / 2; color: root.paper; opacity: note.own ? 0 : 0.5 } }
    }
    // What is picked, wherever something can be picked in the room's cards: one closed yellow line round it, clear of
    // what it holds, with lamplight in it where there is a box to fill (`warm`), or round it (Glow, for a book).
    // Under the hand, the same line, thin and pale.
    component Chosen: Rectangle {
        id: chosen
        property bool on: false
        property bool hot: false
        property bool warm: false
        property bool down: false                  // the light comes from above, not from the left
        color: "transparent"; border.width: on ? 2 : 1; border.color: on ? root.signal : root.outline
        opacity: on || hot ? 1 : 0; visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: 180 } }
        Rectangle { visible: parent.on && parent.warm; anchors.fill: parent; anchors.margins: 2
                    gradient: Gradient { orientation: chosen.down ? Gradient.Vertical : Gradient.Horizontal
                        GradientStop { position: 0; color: root.thin(root.lamp, 0.62) } GradientStop { position: 0.45; color: root.thin(root.lamp, 0.27) } GradientStop { position: 1; color: root.thin(root.lamp, 0.10) } } }
    }
    // Light round something, the same on every side and gone after `reach`: a fall of light along each side and a quarter
    // of a round one at each corner, with the same steps, so every point is painted once and its yellow stays yellow.
    component Fall: Gradient {
        property var at: (t) => "transparent"                                          // the light at t, 0 at its lamp and 1 at its end
        property bool back: false                                                      // the lamp is at the far end
        GradientStop { position: 0; color: at(back ? 1 : 0) }
        GradientStop { position: 0.2; color: at(back ? 0.8 : 0.2) }
        GradientStop { position: 0.4; color: at(back ? 0.6 : 0.4) }
        GradientStop { position: 0.6; color: at(back ? 0.4 : 0.6) }
        GradientStop { position: 0.8; color: at(back ? 0.2 : 0.8) }
        GradientStop { position: 1; color: at(back ? 0 : 1) }
    }
    // A shelf board, its edge lit, its shade under it.
    component Board: Item {
        height: 24
        Rectangle { width: parent.width; height: 7; color: root.rust; Rectangle { width: parent.width; height: 1; color: root.tan } Rectangle { y: 5; width: parent.width; height: 2; color: root.thin(root.night, 0.4) } }
        Rectangle { y: 7; width: parent.width; height: 12; gradient: Gradient { GradientStop { position: 0; color: root.thin(root.night, 0.6) } GradientStop { position: 1; color: root.thin(root.night, 0) } } }
    }
    // Lamplight that stands up from behind a board: strongest at the board, gone at its top, soft at its sides.
    component Uplight: Canvas {
        property int soft: 9
        onWidthChanged: requestPaint(); onHeightChanged: requestPaint()
        onPaint: {
            const c = getContext("2d"), foot = root.lampHot, w = width, h = height, side = Math.min(0.5, soft / Math.max(1, w))
            c.reset()
            const g = c.createLinearGradient(0, 0, 0, h)
            g.addColorStop(0, root.thin(foot, 0)); g.addColorStop(0.18, root.thin(foot, 0.22)); g.addColorStop(0.6, root.thin(foot, 0.62)); g.addColorStop(1, foot)
            c.fillStyle = g; c.fillRect(0, 0, w, h)
            const e = c.createLinearGradient(0, 0, w, 0)
            e.addColorStop(0, "rgba(0,0,0,0)"); e.addColorStop(side, "rgba(0,0,0,1)"); e.addColorStop(1 - side, "rgba(0,0,0,1)"); e.addColorStop(1, "rgba(0,0,0,0)")
            c.globalCompositeOperation = "destination-in"; c.fillStyle = e; c.fillRect(0, 0, w, h)
        }
    }
    component Glow: Item {
        id: halo
        property int reach: 30
        property color light: root.signal
        property real strength: 0.5
        function at(t) { return root.thin(light, strength * (1 - t) * (1 - t)) }          // t: how far out, 0 to 1
        Rectangle { anchors.fill: parent; color: halo.at(0) }
        Rectangle { x: -halo.reach; width: halo.reach; height: parent.height; gradient: Fall { at: halo.at; orientation: Gradient.Horizontal; back: true } }
        Rectangle { x: parent.width; width: halo.reach; height: parent.height; gradient: Fall { at: halo.at; orientation: Gradient.Horizontal } }
        Rectangle { y: -halo.reach; width: parent.width; height: halo.reach; gradient: Fall { at: halo.at; back: true } }
        Rectangle { y: parent.height; width: parent.width; height: halo.reach; gradient: Fall { at: halo.at } }
        Repeater {
            model: 4
            Canvas {
                required property int index
                readonly property bool right_: index % 2 === 1
                readonly property bool low: index > 1
                x: right_ ? halo.width : -halo.reach; y: low ? halo.height : -halo.reach; width: halo.reach; height: halo.reach
                onPaint: {
                    const c = getContext("2d"), r = halo.reach, cx = right_ ? 0 : r, cy = low ? 0 : r
                    c.reset()
                    const g = c.createRadialGradient(cx, cy, 0, cx, cy, r)
                    for (const t of [0, 0.2, 0.4, 0.6, 0.8, 1]) g.addColorStop(t, halo.at(t))
                    c.fillStyle = g; c.fillRect(0, 0, r, r)
                }
            }
        }
    }
    // A book as the Shelf binds it, seen from the front: cloth in one of the colours above, a blind line, its title,
    // or its real cover; the lamp stands to the left, so the hinge catches it and the shade falls to the right.
    component Bound: Item {
        // the shape of its real cover, once it is there: a shelf lets the book take it (0: bound in cloth)
        readonly property real shape: bdPic.status === Image.Ready && bdPic.sourceSize.height > 0 ? bdPic.sourceSize.width / bdPic.sourceSize.height : 0
        id: bd
        property var work: null
        property color cloth: root.rust
        property string picture: ""
        property string pictureName: ""
        property real letter: width * 0.152
        property bool stamped: false                                       // a mark pressed into the cloth under the title, one of five, by the title
        readonly property int stamp: { const t = work ? String(work.title || "") : ""; let n = 0; for (let i = 0; i < t.length; i++) n = (n * 31 + t.charCodeAt(i)) % 9973; return n % 5 }
        readonly property bool pale: Qt.colorEqual(cloth, root.tan)          // (the one light cloth: ink lettering)
        property bool lit: false                                           // light all round it: no shadow
        Rectangle { visible: !bd.lit; x: parent.width; y: parent.height * 0.05; width: parent.width * 0.13; height: parent.height * 0.95
                    gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: root.thin(root.night, 0.62) } GradientStop { position: 1; color: root.thin(root.night, 0) } } }
        Rectangle {
            anchors.fill: parent; color: bd.cloth; clip: true
            Rectangle { x: bd.width * 0.155; y: bd.width * 0.055; width: parent.width - x - y; height: parent.height - y * 2; color: "transparent"; border.color: bd.pale ? root.ink : root.tan; opacity: bd.pale ? 0.45 : 0.8; visible: !bdPic.visible }
            Item {
                id: press
                readonly property color line: bd.pale ? root.ink : root.tan
                readonly property real u: bd.width / 160
                x: bd.width * 0.215; y: bd.height * 0.60; width: 64 * u; height: 44 * u
                visible: bd.stamped && !bdPic.visible && bdTitle.y + bdTitle.contentHeight < y - 8 * u; opacity: 0.85
                Repeater { model: bd.stamp === 0 ? 5 : 0; Rectangle { required property int index; y: index * 10 * press.u; width: press.width; height: Math.max(1, 1.5 * press.u); color: press.line } }                                   // parallels
                Repeater { model: bd.stamp === 1 ? 4 : 0; Rectangle { required property int index; x: index * 6 * press.u; y: index * 6 * press.u; width: 44 * press.u - 2 * x; height: width; radius: width / 2; antialiasing: true; color: "transparent"; border.width: Math.max(1, 1.5 * press.u); border.color: press.line } }          // rings
                Repeater { model: bd.stamp === 2 ? 24 : 0; Rectangle { required property int index; x: (index % 6) * 11 * press.u; y: Math.floor(index / 6) * 11 * press.u; width: 4 * press.u; height: width; radius: width / 2; antialiasing: true; color: press.line } }                                                  // a net of points
                Repeater { model: bd.stamp === 3 ? 7 : 0; Rectangle { required property int index; x: index * 9 * press.u; y: press.height - height; width: 4 * press.u; height: (14 + [18, 26, 8, 30, 14, 22, 4][index]) * press.u; color: press.line } }                                                             // spines on a board
                Repeater { model: bd.stamp === 4 ? 4 : 0; Rectangle { required property int index; x: index * 9 * press.u; y: (3 - index) * 5 * press.u; z: -index; width: 30 * press.u; height: 28 * press.u; color: bd.cloth; border.width: Math.max(1, 1.5 * press.u); border.color: press.line } }                         // leaves
            }
            Text { id: bdTitle; visible: !bdPic.visible; x: bd.width * 0.215; y: bd.width * 0.15; width: parent.width - x - bd.width * 0.115; height: parent.height * 0.66; wrapMode: Text.WordWrap; elide: Text.ElideRight; textFormat: Text.PlainText      // (a word is never broken: a long one is set smaller)
                   fontSizeMode: Text.Fit; minimumPixelSize: 8
                   text: Lang.t(bd.work ? (bd.work.short || bd.work.title || "Untitled") : ""); font.family: root.serif; font.pixelSize: Math.round(bd.letter); lineHeight: 1.0; color: bd.pale ? root.ink : root.paper }
            Text { x: bd.width * 0.215; anchors.bottom: parent.bottom; anchors.bottomMargin: bd.width * 0.12; width: parent.width - x - bd.width * 0.09; elide: Text.ElideRight; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 9; textFormat: Text.PlainText
                   visible: bd.width > 120 && !bdPic.visible; text: bd.work ? (bd.work.author || "") : ""; font.family: root.sans; font.pixelSize: 12; color: bd.pale ? root.ink : root.fog }
            Image {
                id: bdPic
                objectName: bd.pictureName
                // The picture is asked for once, and never again for the way it is fitted: Qt loads a picture anew when its
                // fill mode changes, and a book on a shelf takes its cover's shape the moment the cover is there. So the mode
                // stays, and the picture's own size does the fitting. Near the shape of its place it covers the place, a
                // little of its edge cut off (the cloth clips it); far from it, it is shown whole, with the cloth beside it.
                readonly property real ratio: sourceSize.height > 0 ? sourceSize.width / sourceSize.height : 0
                readonly property bool whole: ratio > 0 && parent.height > 0 && Math.abs(ratio / (parent.width / parent.height) - 1) > 0.08
                anchors.centerIn: parent
                width: ratio > 0 && !whole ? Math.max(parent.width, parent.height * ratio) : parent.width
                height: ratio > 0 && !whole ? Math.max(parent.height, parent.width / ratio) : parent.height
                source: bd.picture; asynchronous: true; cache: false; mipmap: true
                fillMode: Image.PreserveAspectFit
                visible: status === Image.Ready
            }
            Rectangle { anchors.fill: parent; visible: bdPic.visible && bdPic.whole; z: -1; color: bd.cloth }
            Rectangle {                                                          // over cloth and over a real cover alike: it makes a picture a book
                anchors.fill: parent
                gradient: Gradient { orientation: Gradient.Horizontal
                    GradientStop { position: 0.00; color: root.thin(root.paper, 0.30) } GradientStop { position: 0.035; color: root.thin(root.paper, 0.05) }
                    GradientStop { position: 0.095; color: root.thin(root.night, 0.42) } GradientStop { position: 0.13; color: root.thin(root.paper, 0.24) }
                    GradientStop { position: 0.34; color: root.thin(root.paper, 0.05) } GradientStop { position: 0.80; color: root.thin(root.night, 0.03) } GradientStop { position: 1.00; color: root.thin(root.night, 0.24) } }
            }
            Rectangle { width: parent.width; height: 1; color: root.thin(root.paper, 0.5) }
        }
    }
    // A few books on one board, as many as it has room for: [{ work, at }], at being when. Pressed, a book opens (reads),
    // or is shown on the shelf it stands on. Covers come out of what this machine holds: nothing is fetched for them.
    component Standing: Item {
        id: st
        property string name
        property string head
        property string none
        property bool reads: false
        property var books: []
        readonly property int most: Math.max(1, Math.floor((width + 12) / 96))
        readonly property real each: width / most
        property var pics: ({})                // cid: its cover; "": asked for, and none here yet
        property int picsRev: 0
        function giveBack(url) { if (url && root.shelf && typeof root.shelf.releaseSandboxImageUrl === "function") root.shelf.releaseSandboxImageUrl(url) }
        function ask(w) {
            if (!w || !w.cid || !root.live || pics[w.cid] !== undefined || typeof root.shelf.coverHere !== "function") return
            const asked = pics
            asked[w.cid] = ""
            root.shelf.coverHere(w, (url) => { url = String(url || ""); if (asked !== st.pics) st.giveBack(url); else if (url) { st.giveBack(asked[w.cid]); asked[w.cid] = url; st.picsRev++ } })
        }
        function again(is) { for (const b of books.slice(0, most)) if (is(b.work) && pics[b.work.cid] === "") { pics[b.work.cid] = undefined; ask(b.work) } }
        function drop() { const had = pics; pics = ({}); picsRev++; for (const cid in had) giveBack(had[cid]) }
        onBooksChanged: if (!books.length) drop()
        Component.onDestruction: drop()
        Connections {
            target: root.lib; ignoreUnknownSignals: true
            function onDrawnCoverSaved(cid) { st.again((w) => w.cid === cid) }
            function onCatalogCoverReady(cover) { st.again((w) => !!cover && w.cover === cover) }
        }
        height: 214
        Label { text: Lang.t(st.head); color: root.grey; size: 11 }
        Small { objectName: st.name + ".none"; visible: !st.books.length; y: 62; width: Math.min(360, parent.width - 24); text: Lang.t(st.none); color: root.fog }
        Uplight { y: 30; width: Math.min(st.books.length, st.most) * st.each; height: 122; opacity: 0.8; visible: st.books.length > 0 }
        Board { y: 152; width: parent.width }
        Repeater {
            model: st.books.slice(0, st.most)
            delegate: Item {
                id: stood
                required property var modelData
                required property int index
                readonly property var work: modelData.work
                objectName: st.name + "." + index
                signal clicked()
                onClicked: {
                    if (!root.live) root.say("Inside Parallel Shelf this shows your own books.")
                    else if (st.reads) root.read(work)
                    else { const w = work, yours = root.added.indexOf(w) >= 0, at = yours ? mineScreen : othersScreen; root.panel = yours ? "mine" : "shelves"; at.chosen = w }      // (this book is gone with the page)
                }
                Timer { interval: 60 + 60 * stood.index; running: true; onTriggered: st.ask(stood.work) }
                x: index * st.each; y: 24; width: st.each; height: 190
                Bound {
                    x: Math.round((parent.width - width) / 2); y: 128 - height
                    width: Math.round(shape > 0 ? Math.min(80, 116 * shape) : 76); height: shape > 0 ? Math.round(width / shape) : 106 + stood.index % 3 * 4
                    work: stood.work; cloth: othersScreen.clothOf(stood.work); letter: 12; lit: stoodOver.hovered; picture: st.picsRev >= 0 && stood.work.cid ? String(st.pics[stood.work.cid] || "") : ""
                }
                Text { id: stoodName; textFormat: Text.PlainText; x: 4; y: 142; width: parent.width - 8; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                       text: Lang.t(stood.work.short || stood.work.title || "Untitled"); font.family: root.sans; font.pixelSize: 12; color: stoodOver.hovered ? root.signal : root.paper }
                Text { textFormat: Text.PlainText; x: 4; y: 159; width: parent.width - 8; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                       text: Lang.t(stood.modelData.at > 1 ? root.ago(stood.modelData.at) : stood.work.author || ""); font.family: root.sans; font.pixelSize: 11; color: root.grey }
                HoverHandler { id: stoodOver; cursorShape: Qt.PointingHandCursor }
                TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: stood.clicked() }
            }
        }
    }
    // one step of a "how it works" that opens under the hand: closed it is one quiet line
    component Fold: Item {
        id: fold
        property int n: 1
        property string head
        property string body
        property bool open: false
        signal turned()
        width: parent ? parent.width : 280; height: 42 + (open ? foldBody.implicitHeight + 14 : 0)
        Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        clip: true
        Rectangle { width: parent.width; height: 1; color: root.rule }
        Rectangle { y: 1; width: parent.width; height: 41; color: root.paper; opacity: foldHover.hovered ? 0.06 : 0 }
        Label { x: 0; y: 14; size: 12; text: String(fold.n); color: root.signal }
        Text { textFormat: Text.PlainText; x: 24; y: 12; width: parent.width - 52; elide: Text.ElideRight; text: Lang.t(fold.head); font.family: root.sans; font.pixelSize: 14; color: fold.open || foldHover.hovered ? root.paper : root.fog }
        Label { anchors.right: parent.right; anchors.rightMargin: 4; y: 13; size: 13; text: fold.open ? "–" : "+"; color: fold.open || foldHover.hovered ? root.signal : root.grey }
        Text { textFormat: Text.PlainText; id: foldBody; x: 24; y: 42; width: parent.width - 32; visible: fold.height > 44; wrapMode: Text.Wrap; text: Lang.t(fold.body)
               font.family: root.sans; font.pixelSize: 14; lineHeight: 1.4; lineHeightMode: Text.ProportionalHeight; color: root.fog }
        Item { width: parent.width; height: 42; HoverHandler { id: foldHover; cursorShape: Qt.PointingHandCursor } TapHandler { onTapped: { root.forceActiveFocus(); fold.turned() } } }
    }
    // A bookcase up close. Every book on it in one list you can search; choose one and it stands beside the
    // list with its details and the Shelf's own actions: read, save a copy, and for your own, edit and stop
    // sharing. With nothing chosen, that side says how the shelf works.
    component ShelfScreen: Rectangle {
        id: sc
        property string at
        property string name                   // "others" or "mine": names its rows
        property bool own: false               // Your Shelf
        property bool table: false             // the reading corner
        property string cover: ""              // the chosen book's cover picture, when the Shelf has one
        property int coverAsk: 0
        property bool sure: false              // asked once whether to put a kept book back
        readonly property string pickedKey: picked ? String(picked.cid || picked.title || "") : ""
        function dropCover() { if (cover && root.live && typeof root.shelf.releaseSandboxImageUrl === "function") root.shelf.releaseSandboxImageUrl(cover); cover = "" }
        function askCover() {
            const ask = ++coverAsk, w = picked
            dropCover(); sure = false
            if (!shown || !root.live || !w || typeof root.shelf.coverHere !== "function") return
            root.shelf.coverHere(w, function (url) {
                url = String(url || "")
                if (ask !== sc.coverAsk) { if (url && typeof root.shelf.releaseSandboxImageUrl === "function") root.shelf.releaseSandboxImageUrl(url); return }
                sc.cover = url
            })
        }
        Connections {                           // a cover drawn or fetched after the book was chosen: show it now
            target: root.lib; ignoreUnknownSignals: true
            function onDrawnCoverSaved(cid) { sc.againCover(cid); if (sc.shown && sc.picked && sc.picked.cid === cid && !sc.cover) sc.askCover() }
            function onCatalogCoverReady(cover) { const w = sc.showsCovers ? sc.list.find((x) => x.cover === cover) : null; if (w) sc.againCover(w.cid); if (sc.shown && sc.picked && sc.picked.cover === cover && !sc.cover) sc.askCover() }
        }
        onPickedKeyChanged: { right.contentY = 0; if (byKey) { coverAsk++; dropCover(); sure = false; coverSoon.restart() } else { coverSoon.stop(); askCover() } }
        readonly property var cloths: [root.rust, root.steel, root.tan, root.slate, root.plum, root.moss]
        function numberOf(w) { const t = String((w && (w.title || w.cid)) || ""); let h = 7; for (let i = 0; i < t.length; i++) h = (h * 31 + t.charCodeAt(i)) >>> 0; return h }
        function clothOf(w) { return cloths[numberOf(w) % cloths.length] }           // by its title, so a book keeps its cloth however the shelf is searched
        // The covers of the books in view, out of what this machine holds: coverHere fetches nothing, so looking along a
        // shelf tells nobody what you look at. One at a time, the latest in view first, a moment after it came into view
        // (a shelf that flies past asks for nothing); all are given back when the card closes. undefined: not asked yet.
        property var covers: ({})
        property var coversHeld: []
        property var coversWanted: []
        property bool coverBusy: false
        property int coversRev: 0
        readonly property bool showsCovers: shown && root.live && !!root.shelf && typeof root.shelf.coverHere === "function"
        property var coversSmall: ({})                                                          // asked again once a pack has brought the small one
        function lacksCover(w) { return !!w && !!w.cid && (covers[w.cid] === undefined || (covers[w.cid] === "" && !!w.coverPng && !coversSmall[w.cid])) }
        function wantCover(w) { if (showsCovers && lacksCover(w)) { covers[w.cid] = ""; coversSmall[w.cid] = !!w.coverPng; coversWanted.push(w); nextCover.start() } }
        function leaveCover(cid) { const i = coversWanted.findIndex((w) => w.cid === cid); if (i >= 0) { coversWanted.splice(i, 1); covers[cid] = undefined } }
        function againCover(cid) { if (cid && covers[cid] === "") { covers[cid] = undefined; coversRev++ } }
        function giveBack(url) { if (url && root.shelf && typeof root.shelf.releaseSandboxImageUrl === "function") root.shelf.releaseSandboxImageUrl(url) }
        function dropCovers() { for (const c of coversHeld) giveBack(covers[c]); covers = ({}); coversHeld = []; coversWanted = []; coversSmall = ({}); coversRev++ }
        Timer {
            id: nextCover; interval: 60
            onTriggered: {
                if (sc.coverBusy || !sc.showsCovers || !sc.coversWanted.length) return
                const w = sc.coversWanted.pop(); sc.coverBusy = true
                root.shelf.coverHere(w, function (url) {
                    url = String(url || ""); sc.coverBusy = false
                    if (!sc.shown || sc.covers[w.cid] === undefined) sc.giveBack(url)
                    else if (url) {
                        sc.covers[w.cid] = url; sc.coversHeld.push(w.cid)
                        if (sc.coversHeld.length > 120) { const old = sc.coversHeld.shift(); sc.giveBack(sc.covers[old]); sc.covers[old] = undefined }
                        sc.coversRev++
                    }
                    if (sc.coversWanted.length) nextCover.start()
                })
            }
        }
        property string kicker
        property string title
        property string sub
        property string countLine
        property var books: []
        property var sample: []                // the room on its own: lines that show the shape of it
        property var steps: []
        property string query: ""
        property var chosen: null
        property var also: []                  // other panels that open this same screen
        property var tabs: []                  // [key, label, count]: the reading corner has three lists
        property string tab: ""
        function look(text) { finder.text = text }                     // open on these words
        readonly property bool corner: tabs.length > 0
        readonly property string tag: name === "others" ? "shelves" : name        // what the parts of its head and foot are named by: shelves, mine, table
        // The three shelves, in the one order the foot of each of their cards has them in: the card it opens, its part's name, its words.
        readonly property var shelves: [["shelves", "others", "Parallel Shelf"], ["mine", "mine", "Your Shelf"], ["yours", "table", "Reading Shelf"]]
        // A narrow card has room for the list or for the chosen book, not for both: the book lies over the list. The way
        // back is the line over the book, and Esc (root.closeCard asks here first).
        readonly property bool overList: !wide && !!picked
        function backToList() { if (!overList) return false; chosen = null; return true }
        onOverListChanged: if (overList && finder.activeFocus) root.forceActiveFocus()      // (the search is out of sight: it does not go on taking what you type)
        onTabChanged: { finder.text = ""; chosen = null; rows.positionViewAtBeginning() }
        readonly property bool shown: root.panel === at || also.indexOf(root.panel) >= 0
        readonly property bool pickedAudio: !!picked && picked.kind === "audiobook"
        // the chosen book is on this machine: yours, or kept
        readonly property bool pickedHere: !!picked && (own || (table && !corner) || (root.live && (root.isKept(picked) || (typeof root.shelf.isOwn === "function" && root.shelf.isOwn(picked)) || (!!root.lib && typeof root.lib.destLooksReady === "function" && root.lib.destLooksReady(picked)))))
        readonly property bool wide: width >= 900
        readonly property var all: root.live ? books : sample
        readonly property var list: {
            const q = query.trim().toLowerCase()
            if (!q) return all
            return all.filter((b) => b && ((b.title || "") + " " + (b.author || "") + " " + (b.name || "") + " " + sc.kindOf(b)).toLowerCase().indexOf(q) >= 0)
        }
        readonly property var picked: {         // the chosen book as the shelf has it now; gone from the shelf, nothing is chosen
            if (!chosen) return null
            for (let i = 0; i < all.length; i++)
                if (all[i] && (chosen.cid ? all[i].cid === chosen.cid : all[i].title === chosen.title)) return all[i]
            return null
        }
        function same(a, b) { return !!a && !!b && (a.cid ? a.cid === b.cid : a.title === b.title) }
        // The keys at a shelf: the arrows go from book to book and from row to row, Home and End to the first and the
        // last, Return opens the chosen one. The shelf comes along. (Its cover is asked for once you stop on it.)
        property bool byKey: false
        function key(e) {
            const n = list.length, across = rows.across
            if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && picked) { if (!e.isAutoRepeat) root.read(picked); return true }
            const was = picked ? list.findIndex((w) => same(w, picked)) : -1
            let to = was
            switch (e.key) {
            case Qt.Key_Left: to = was - 1; break
            case Qt.Key_Right: to = was + 1; break
            case Qt.Key_Up: to = was - across >= 0 ? was - across : was; break
            case Qt.Key_Down: to = was + across < n ? was + across : Math.floor(was / across) < Math.floor((n - 1) / across) ? n - 1 : was; break
            case Qt.Key_Home: to = 0; break
            case Qt.Key_End: to = n - 1; break
            default: return false
            }
            if (!n) return true
            if (was < 0 && e.key !== Qt.Key_Home && e.key !== Qt.Key_End) to = Math.round(rows.contentY / rows.cellHeight) * across      // nothing chosen yet: the first book in view
            to = Math.max(0, Math.min(n - 1, to))
            restAt = pointerSeen.point.position
            if (to !== was) glance(list[to])
            rows.bring(to)
            return true
        }
        Timer { id: coverSoon; interval: 140; onTriggered: sc.askCover() }
        function glance(w) { byKey = true; chosen = w; byKey = false }
        // The hand on a book is enough to see it beside the list. On its way over the other books to the buttons there it
        // is quick, and that changes nothing; nor does a hand at rest, when the card opens or the keys move the shelf.
        property point restAt
        Timer {
            id: looking
            property point was
            readonly property point now: pointerSeen.point.position
            interval: 90; repeat: true
            running: sc.shown && sc.wide && !root.covered && !!rows.hotCell && rows.hotCell !== rows.chosenCell && !rows.moving && !settle.running && (now.x !== sc.restAt.x || now.y !== sc.restAt.y)
            onRunningChanged: was = now
            onTriggered: { const far = Math.hypot(now.x - was.x, now.y - was.y); was = now; if (far < 30) sc.glance(rows.hotCell.modelData) }
        }
        function kindOf(w) { const f = String((w && w.filename) || ""), i = f.lastIndexOf("."); return i > 0 ? f.slice(i + 1).toUpperCase() : "" }
        function added(at) {
            let t = Number(at) || 0
            if (t <= 0) return ""
            if (t < 1e11) t *= 1000
            const d = Math.floor((Date.now() - t) / 86400000)
            return d <= 0 ? "today" : d === 1 ? "yesterday" : d < 60 ? d + " days ago" : new Date(t).toISOString().slice(0, 10)
        }
        function markOf(w) {
            if (!w) return ""
            const byYou = root.live && typeof root.shelf.isOwn === "function" && root.shelf.isOwn(w), kept = root.isKept(w)
            if (sc.tab === "reading") return !root.live ? "" : typeof root.lib.savedReadingPosition === "function" && root.lib.savedReadingPosition(w.cid) ? "reading" : "to read"
            if (sc.corner) return !root.live ? "" : byYou ? "yours" : kept ? "on this machine" : "on the parallel shelf"
            const chain = w.chain ? "  ·  on LEZ" : ""
            if (sc.own) return (kept ? "kept from the parallel shelf" : "added by you") + chain
            if (byYou || kept) return (byYou ? "yours" : root.isQuiet({ cid: w.cid, kept: true }) ? "on this machine" : "on your shelf") + chain
            if (w.edited) return "edited here"
            if (chain) return "on LEZ"
            return root.live && root.keepingNow[w.cid] ? "on its way" : ""
        }
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -4
        width: Math.min(root.width - 56, 1180); height: Math.min(root.height - 108, 780)
        color: root.ink; border.color: root.rule
        visible: shown || opacity > 0.01
        enabled: shown                          // (while it fades it takes no press: the card that comes after it may lie under it)
        opacity: shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: sc.shown ? 380 : 180; easing.type: Easing.OutCubic } }
        scale: shown ? 1 : 0.985; Behavior on scale { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
        transform: Translate { y: sc.shown ? 0 : 18; Behavior on y { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } } }
        onShownChanged: { finder.focus = false; if (shown) { finder.text = ""; chosen = null; restAt = pointerSeen.point.position; rows.positionViewAtBeginning(); openStep = all.length ? -1 : 0 } else { coverAsk++; dropCover(); dropCovers() } }
        readonly property bool low: height < 540                                   // a short window: the cover is smaller
        readonly property bool brief: height < 620                                 // the books come first: the preamble steps aside, and two whole rows have room
        readonly property size coverSize: low ? Qt.size(104, 148) : Qt.size(150, 214)
        property int openStep: -1               // of "how it works", the one laid open
        readonly property real side: Math.max(width >= 1080 ? 400 : 336, scDo.need)      // the chosen book's side of the card: never narrower than the rows of its buttons
        Shade { }
        Lamplit { }
        MouseArea { anchors.fill: parent; onWheel: (w) => { w.accepted = true } }            // a click here is not a click on the room
        Label { x: 36; y: 30; text: Lang.t(sc.kicker); color: root.signal }
        Figures { id: scFigs; visible: sc.wide && sc.height >= 620 && root.lineFigures(sc.countLine).length > 0; anchors.right: parent.right; anchors.rightMargin: 36; y: 58; line: Lang.t(sc.countLine) }
        CardClose {
            objectName: sc.name + ".close"
            anchors.right: parent.right; anchors.rightMargin: 36; y: 30
            onClosed: root.shut()
            Back { }
        }
        Display { id: scTitle; x: 36; y: 54; size: sc.height >= 620 ? 46 : 30; text: sc.title }
        Text { textFormat: Text.PlainText; id: scSub; visible: !sc.brief; x: 36; y: sc.height >= 620 ? 109 : 93; width: parent.width - 72 - (scFigs.visible ? scFigs.width + 56 : 0); wrapMode: Text.Wrap; maximumLineCount: scFigs.visible ? 3 : 2; elide: Text.ElideRight; text: Lang.t(sc.sub); font.family: root.sans; font.pixelSize: 15; lineHeight: 1.35; lineHeightMode: Text.ProportionalHeight; color: root.fog }
        // How many books there are, or how the list stands: on the title's line, at the right, where the large figures are in
        // a tall card (there it says what the line has besides them). The foot of the card belongs to the shelves. A shelf
        // with nothing on it says so where its books would stand. While there is no connection, the word that asks for it
        // again stands with it, on every shelf's card.
        readonly property real headEnd: scFigs.visible ? scFigs.x - 28 : width - 36
        Item {
            id: scRetry
            objectName: sc.tag + ".retry"
            visible: root.needsRetry
            x: sc.headEnd - width; width: retryWord.implicitWidth; height: retryWord.implicitHeight; baselineOffset: retryWord.baselineOffset; anchors.baseline: scTitle.baseline
            Text { id: retryWord; textFormat: Text.PlainText; text: Lang.t("RECONNECT"); font.family: root.mono; font.pixelSize: 11; font.weight: root.labelWeight; font.underline: true; color: retryOver.hovered ? root.signal : root.paper }
            HoverHandler { id: retryOver; cursorShape: Qt.PointingHandCursor }
            TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { root.forceActiveFocus(); root.retry() } }
        }
        Meta {
            objectName: sc.tag + ".count"
            readonly property real end: scRetry.visible ? scRetry.x - 16 : sc.headEnd
            x: end - width; width: Math.max(0, Math.min(implicitWidth, end - scTitle.x - scTitle.contentWidth - 32)); anchors.baseline: scTitle.baseline
            elide: Text.ElideRight; visible: text !== "" && width > 40
            text: Lang.t(scFigs.visible ? root.lineWords(sc.countLine) : sc.all.length > 0 ? sc.countLine : "")
        }
        Rectangle { x: 36; y: body.y - 16; width: parent.width - 72; height: 1; color: root.rule }

        Item {
            id: body
            // (the reading corner's three lists say one line or two about themselves: room for two, so the lists do not move from one to the next)
            x: 36; y: sc.brief ? 112 : 164 + scSub.height / Math.max(1, scSub.lineCount) * (Math.max(scSub.lineCount, sc.corner ? 2 : 1) - 1); width: parent.width - 72; height: parent.height - y - sc.footRoom
            // the list
            Item {
                id: left
                width: sc.wide ? parent.width - sc.side - 44 : parent.width; height: parent.height
                visible: sc.wide || !sc.picked
                readonly property real lead: sc.corner ? 44 : 0
                Row {                                                                         // the corner's three lists: over the search, at the left, in every size of window
                    objectName: sc.name + ".tabs"
                    visible: sc.corner; spacing: 28; height: 32
                    Repeater {
                        model: sc.tabs
                        delegate: Item {
                            id: tabItem
                            required property var modelData
                            readonly property bool on: sc.tab === modelData[0]
                            objectName: sc.name + ".tab." + modelData[0]
                            width: tabName.implicitWidth + tabCount.implicitWidth + 8; height: 32
                            Label { id: tabName; y: 5; text: Lang.t(tabItem.modelData[1]); size: 12; color: tabItem.on ? root.signal : (tabHover.hovered ? root.paper : root.fog) }
                            Label { id: tabCount; x: tabName.implicitWidth + 8; y: 7; text: root.live ? String(tabItem.modelData[2]) : ""; size: 11; color: root.grey }
                            Rectangle { y: 28; width: parent.width; height: 1; color: root.signal; visible: tabItem.on }
                            HoverHandler { id: tabHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: { root.forceActiveFocus(); sc.tab = tabItem.modelData[0] } }
                        }
                    }
                }
                Rectangle {
                    y: left.lead
                    width: parent.width; height: 38; color: "transparent"; border.color: finder.activeFocus ? root.paper : root.outline
                    TextInput {
                        id: finder
                        objectName: sc.name + ".find"
                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 96
                        verticalAlignment: TextInput.AlignVCenter; clip: true
                        font.family: root.mono; font.pixelSize: 12; color: root.paper; selectionColor: root.moss; selectByMouse: true
                        onTextChanged: sc.query = text
                        Keys.onEscapePressed: { focus = false; root.closeCard() }
                        Keys.onDownPressed: onward()
                        Keys.onReturnPressed: onward()
                        function onward() { if (!sc.list.length) return; root.forceActiveFocus(); if (!sc.picked || !sc.list.some((w) => sc.same(w, sc.picked))) sc.key({ key: Qt.Key_Home }) }      // from the words to the books they found
                        Text { textFormat: Text.PlainText; anchors.fill: parent; verticalAlignment: Text.AlignVCenter; visible: !finder.text && !finder.activeFocus
                               text: Lang.t("Search this shelf by title or author"); font: finder.font; color: root.grey }
                    }
                    Label { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; size: 11; color: root.grey
                            text: Lang.t(sc.query.trim() ? sc.list.length + " of " + sc.all.length : sc.all.length + (sc.all.length === 1 ? " book" : " books")) }
                }
                Item {                                                            // the boards the books stand on, as in the room; they go with the books when the shelf is moved
                    x: rows.x; y: rows.y; width: rows.run; height: rows.height; clip: true
                    Repeater {
                        model: Math.ceil(rows.height / rows.cellHeight) + 1
                        Board {
                            required property int index
                            y: index * rows.cellHeight - rows.contentY % rows.cellHeight + rows.board; width: parent ? parent.width : 0
                        }
                    }
                }
                Item {                                                            // the light round the chosen book, a frame close about it, and fainter round the one under the hand: behind the books, and it ends at the board
                    x: rows.x; y: rows.y - rim; width: rows.width; height: rows.height + rim; clip: true
                    readonly property int rim: 14                                 // the light of the top row reaches above it
                    Repeater {
                        model: 2
                        Item {
                            id: up
                            required property int index
                            readonly property Item cell: index === 0 ? rows.chosenCell : rows.hotCell !== rows.chosenCell ? rows.hotCell : null
                            readonly property Item book: cell ? cell.book : null
                            objectName: sc.name + (index === 0 ? ".light" : ".lighthover")
                            property real power: index === 0 ? 1 : 0.4
                            visible: !!cell; width: rows.cellWidth - 2 + 80; height: rows.board + parent.rim; clip: true
                            x: cell ? cell.x + cell.mid - Math.round(width / 2) : 0; y: cell ? cell.y - rows.contentY : 0
                            onCellChanged: if (cell) upIn.restart()
                            NumberAnimation { id: upIn; target: up; property: "opacity"; from: 0; to: up.power; duration: 180 }
                            Glow { reach: 18; x: ring.x; y: ring.y; width: ring.width; height: ring.height }
                            Rectangle {
                                id: ring
                                color: "transparent"; border.width: 2; border.color: root.signal
                                width: up.book ? up.book.width + 10 : 0; height: up.book ? up.book.height + 12 : 0
                                x: Math.round(up.width / 2 - width / 2); y: up.book ? up.parent.rim + up.book.y - 5 : 0
                            }
                        }
                    }
                }
                GridView {
                    id: rows
                    objectName: sc.name + ".rows"
                    property Item chosenCell: null
                    property Item hotCell: null                                               // under the hand
                    // As many whole rows as have room, and it comes to rest on a whole row: nothing is ever cut in the last one.
                    readonly property real room_: parent.height - y
                    readonly property int down: Math.max(1, Math.floor(room_ / 160))
                    y: left.lead + 52; width: parent.width; height: down * cellHeight
                    readonly property int across: Math.max(2, Math.floor((width - 12) / 120))
                    readonly property bool more: Math.ceil(count / across) > down                          // (counted, not measured: what follows from it moves nothing it is made of)
                    readonly property real run: more ? width - 12 : width                                  // the boards: as long as the field above them, shorter only where the list has its bar
                    cellWidth: Math.floor(run / across); cellHeight: Math.max(120, Math.min(218, Math.floor(room_ / down)))
                    readonly property int board: cellHeight - 60                              // where a book's foot is, down its cell: under it a name of two lines, and who wrote it
                    readonly property real small: Math.min(1, board / 150)                    // in a low row the books shrink with it: never cut off above their board
                    readonly property bool between: Math.abs(contentY / cellHeight - Math.round(contentY / cellHeight)) > 0.02
                    onMovementEnded: if (between) { settle.to = Math.min(contentHeight - height, Math.round(contentY / cellHeight) * cellHeight); settle.restart() }
                    onMovementStarted: settle.stop()
                    function bring(i) {                                                       // its row into view, a whole row at a time
                        const top = Math.floor(i / across) * cellHeight, at = settle.running ? settle.to : contentY
                        const to = top < at ? top : top + cellHeight > at + height ? top + cellHeight - height : at
                        if (to !== at) { settle.stop(); settle.to = to; settle.start() }
                    }
                    NumberAnimation { id: settle; target: rows; property: "contentY"; duration: 180; easing.type: Easing.OutCubic }
                    clip: true; boundsBehavior: Flickable.StopAtBounds; model: sc.list
                    delegate: Item {
                        id: rw
                        required property var modelData
                        required property int index
                        readonly property bool on: sc.same(sc.picked, modelData)
                        readonly property Item book: rwBook
                        onOnChanged: if (on) rows.chosenCell = rw; else if (rows.chosenCell === rw) rows.chosenCell = null
                        Component.onCompleted: if (on) rows.chosenCell = rw
                        readonly property int number: sc.numberOf(modelData)
                        readonly property string cid: String((modelData && modelData.cid) || "")
                        objectName: sc.name + "." + index
                        z: on ? 3 : 2
                        width: rows.cellWidth; height: rows.cellHeight
                        readonly property int column: index % rows.across
                        readonly property real mid: Math.round((column + 0.5) * rows.run / rows.across) - column * rows.cellWidth      // the middle of its share of the board: as much room left of the first book as right of the last
                        readonly property bool inView: y + height > rows.contentY && y < rows.contentY + rows.height
                        onInViewChanged: if (!inView) sc.leaveCover(cid)
                        Timer { interval: 180; running: sc.showsCovers && rw.inView && (sc.coversRev, sc.lacksCover(rw.modelData)); onTriggered: sc.wantCover(rw.modelData) }
                        Bound {
                            id: rwBook
                            // in cloth 94 wide; with its real cover it takes the cover's shape, as large as its place allows
                            x: Math.round(rw.mid - width / 2); width: Math.round((shape > 0 ? Math.min(94, 138 * shape) : 94) * rows.small)
                            height: shape > 0 ? Math.round(width / shape) : Math.round((126 + (rw.number >> 3) % 4 * 4) * rows.small); y: rows.board - height
                            work: rw.modelData; cloth: sc.clothOf(rw.modelData); letter: Math.max(11, 15 * rows.small); lit: rw.on || rwHover.hovered
                            picture: sc.coversRev >= 0 && rw.cid ? String(sc.covers[rw.cid] || "") : ""
                        }
                        Text { id: rwTitle; x: rw.mid - width / 2; y: rows.board + 12; width: 2 * Math.floor(parent.width / 2) - 10; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; lineHeight: 0.92; textFormat: Text.PlainText
                               text: Lang.t(rw.modelData ? (rw.modelData.short || rw.modelData.title || "Untitled") : ""); font.family: root.sans; font.pixelSize: 13; color: root.paper }
                        Text { x: rwTitle.x; y: rwTitle.y + rwTitle.height + 2; width: rwTitle.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; textFormat: Text.PlainText; font.family: root.sans; font.pixelSize: 12; color: rw.on ? root.fog : root.grey
                               visible: !(root.live && rwHover.hovered)
                               text: !rw.modelData ? "" : [rw.modelData.author || "", sc.own ? sc.markOf(rw.modelData).replace(/^added by you(  ·  )?/, "") : sc.markOf(rw.modelData)].filter((t) => !!t).join("  ·  ") }
                        HoverHandler { id: rwHover; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (hovered) rows.hotCell = rw; else if (rows.hotCell === rw) rows.hotCell = null }
                        // (the word under a book you point at belongs to the book: one thing to press, and a press on that word opens it)
                        TapHandler { onTapped: (at) => { sc.chosen = rw.modelData; if (rwGo.visible && at.position.y >= rwGo.y - 2 && at.position.y <= rwGo.y + rwGo.height + 2 && at.position.x >= rwGo.x - 6 && at.position.x <= rwGo.x + rwGo.width + 6) root.read(rw.modelData) }
                                     onDoubleTapped: root.read(rw.modelData) }
                        Label {
                            id: rwGo; objectName: sc.name + "." + rw.index + ".read"
                            x: Math.round(rw.mid - width / 2); y: rwTitle.y + rwTitle.height + 3; size: 11
                            visible: root.live && rwHover.hovered; text: Lang.t(rw.modelData && rw.modelData.kind === "audiobook" ? "Listen  →" : "Read  →"); color: root.signal
                        }
                    }
                }
                Dusk { x: rows.x; width: rows.run; y: rows.y + rows.height - height; under: rows.between ? rows.contentHeight - rows.contentY - rows.height : 0 }      // (only while it moves: at rest the last row is whole)
                Rectangle {                                                                   // where you are on the shelf
                    visible: rows.visible && rows.contentHeight > rows.height
                    anchors.right: parent.right; width: 3; color: root.grey; opacity: 0.6
                    y: rows.y + rows.height * rows.visibleArea.yPosition; height: Math.max(24, rows.height * rows.visibleArea.heightRatio)
                }
                Text { textFormat: Text.PlainText; y: left.lead + 52 + rows.board - height - 16; x: 12; width: Math.min(420, parent.width - 40); visible: sc.list.length === 0; wrapMode: Text.Wrap
                       text: Lang.t(sc.query.trim() ? "Nothing by that name on this shelf." : sc.countLine); font.family: root.serif; font.pixelSize: 22; lineHeight: 1.1; color: root.fog }
            }
            Rectangle { visible: sc.wide; x: parent.width - sc.side - 24; width: 1; height: parent.height; color: root.rule }
            // A narrow card has room for the list or for the book: the book lies over the list, and the way back to the list
            // stands here, over the book, where it is seen without looking for it. Esc does the same, and its key says so.
            Row {
                id: scBack
                objectName: sc.name + ".tolist"
                visible: sc.overList; spacing: 8; height: 22
                Key { cap: "Esc"; hot: false }
                Label { anchors.verticalCenter: parent.verticalCenter; size: 11; text: Lang.t("Back to the list"); color: toListOver.hovered ? root.paper : root.fog }
                HoverHandler { id: toListOver; cursorShape: Qt.PointingHandCursor }
                TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { root.forceActiveFocus(); sc.backToList() } }
            }
            // the book you chose, or how this shelf works
            Item {                                                       // its cover stands on a board too, lamplight behind it: behind the column, which would cut it off at its edge
                x: right.x - 24; y: right.y - 15; width: right.width + 24; height: right.height + 15; clip: true; visible: right.visible && !!sc.picked
                readonly property real foot: 15 + scCover.y + scCover.height - right.contentY
                Board { objectName: sc.name + ".coverboard"; x: 10; y: parent.foot; width: scWords.height <= scCover.y + scCover.height ? right.inner + 14 : sc.coverSize.width + 32 }     // (words that run on below the cover: the board keeps to the cover)
                Uplight { objectName: sc.name + ".coverlight"; x: 24 + scCover.x - 18; y: parent.foot - height; width: scCover.width + 36; height: scCover.height + 15 }
            }
            Scroll {
                id: right
                x: sc.wide ? parent.width - sc.side : 0; y: sc.overList ? 32 : 0; width: (sc.wide ? sc.side : parent.width) + gutter; height: parent.height - y
                visible: sc.wide || !!sc.picked
                contentHeight: sc.picked ? scDetail.implicitHeight : scHow.implicitHeight
                Column {
                    id: scDetail
                    objectName: sc.name + ".detail"
                    visible: !!sc.picked; width: right.inner; spacing: 0
                    Item {                                                   // the book: its cover and its name; in a narrow card, what you do with it stands beside them
                        id: scHead
                        width: right.inner; height: Math.max(sc.coverSize.height + 12, scWords.height, scDo.beside ? scDo.y + scDo.height : 0)
                        Item { width: sc.coverSize.width + 12; height: sc.coverSize.height + 12
                            Bound { id: scCover; lit: true; x: 6; y: parent.height - 6 - height; objectName: sc.name + ".cover"; width: shape > 0 ? Math.round(Math.min(sc.coverSize.width, sc.coverSize.height * shape)) : sc.coverSize.width; height: shape > 0 ? Math.round(width / shape) : sc.coverSize.height; work: sc.picked; cloth: sc.picked ? sc.clothOf(sc.picked) : root.rust; picture: sc.cover || (sc.coversRev >= 0 && sc.picked && sc.covers[sc.picked.cid]) || ""; pictureName: sc.name + ".coverPicture" }
                        }
                        Column {
                            id: scWords; objectName: sc.name + ".words"
                            x: sc.coverSize.width + 36; width: right.inner - x - (scDo.beside ? scDo.width + 24 : 0); spacing: 9
                            Label { size: 11; color: root.signal; text: Lang.t(sc.markOf(sc.picked) || "parallel shelf") }
                            Display { width: parent.width; size: sc.side >= 400 ? 29 : 24; maximumLineCount: 5; elide: Text.ElideRight; textFormat: Text.PlainText; text: Lang.t(sc.picked ? (sc.picked.title || "Untitled") : "") }
                            Text { width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; textFormat: Text.PlainText
                                   text: Lang.t(sc.picked ? (sc.picked.author || "Author unknown") : ""); font.family: root.sans; font.pixelSize: 14; color: root.fog }
                            Like { objectName: sc.name + ".like"; visible: !sc.pickedAudio; on: root.likesBook(sc.picked); words: Lang.t(on ? "You like it" : "Like"); onTapped: root.likeBook(sc.picked, !on) }
                        }
                    }
                    Item { width: 1; height: 18 }
                    // What you do with the chosen book, each thing in a place of its own: reading and keeping it in the first row, a
                    // copy and the Reading Shelf in the second, its details in the third, and at that row's far end, apart, what takes
                    // something away. The rows begin and end in one line. A button whose words change is as wide as its longest
                    // from the start (Btn.room), so nothing moves when "Keep" turns into "On its way…" or "Put it back" asks whether you are
                    // sure. Where a book has nothing for the second place of a row (a book that is here is not taken again, the Reading Shelf's
                    // own list does not add to itself), the first has the row. Beside the list they stand under the book; in a
                    // narrow card, where the book has the whole width, beside its name.
                    Item {
                        id: scUnder
                        width: parent.width; height: root.live && !scDo.beside ? scDo.height : 0
                        Item {
                            id: scDo
                            objectName: sc.name + ".do"
                            // A book that is on this machine is not taken again, only opened: reading it has the row. Every other book has
                            // "Keep" there, then "On its way…" in the same place.
                            readonly property bool have: root.live && !!sc.picked && (root.isKept(sc.picked) || (typeof root.shelf.isOwn === "function" && root.shelf.isOwn(sc.picked)))
                            readonly property bool keeps: !sc.own && !have
                            readonly property bool takesOff: sc.corner && sc.tab === "reading"            // the Reading Shelf's own list: a book is taken off it here
                            readonly property bool shelves: !sc.pickedAudio && !takesOff
                            readonly property real need: Math.max(scRead.fit + (sc.own ? 0 : 8 + scKeep.fit), scSave.fit + 8 + scShelve.fit, scEdit.fit + 24 + Math.max(scStop.fit, scDone.fit), scPutBack.fit + 8 + scDone.fit)      // (of the card, not of the book: the list beside it does not move from book to book)
                            readonly property bool beside: root.live && !sc.wide && right.inner - sc.coverSize.width - 36 - need - 24 >= 180
                            parent: beside ? scHead : scUnder
                            visible: root.live
                            x: beside ? scHead.width - width : 0; y: beside ? 6 : 0; width: beside ? need : scUnder.width; height: 124
                            Btn { id: scRead; objectName: sc.name + ".read"; width: parent.width - (scDo.keeps ? 8 + scKeep.width : 0)
                                  readonly property real got: root.comingOf(sc.picked)             // below 0: not asked for; 1: it is in the hatch
                                  readonly property string verb: sc.pickedAudio ? "Listen" : scDo.have ? "Open it" : "Read it"
                                  label: Lang.t(got < 0 ? verb : got >= 1 ? "At the hatch  ·  " + verb : "On its way  ·  " + Math.round(got * 100) + "%")
                                  room: ["At the hatch  ·  Read it", "At the hatch  ·  Open it", "At the hatch  ·  Listen", "On its way  ·  100%"]; roomArrow: true
                                  arrow: got < 0 || got >= 1; opacity: got >= 0 && got < 1 ? 0.6 : 1
                                  onClicked: root.read(sc.picked) }
                            Btn { id: scKeep; objectName: sc.name + ".keep"; x: parent.width - width; visible: scDo.keeps; outlined: true; arrow: false
                                  readonly property bool coming: !!sc.picked && !!root.keepingNow[sc.picked.cid]
                                  label: Lang.t(coming ? "On its way…" : "Keep"); room: ["Keep", "On its way…"]; opacity: coming ? 0.55 : 1
                                  onClicked: if (!coming) root.keep(sc.picked) }
                            Btn { id: scSave; objectName: sc.name + ".save"; y: 44; width: parent.width - (scDo.shelves ? 8 + scShelve.width : 0); outlined: true; arrow: false; label: Lang.t("Save a copy")      // (it is saved from where you are: no arrow)
                                  onClicked: if (sc.picked && typeof root.shelf.askDownload === "function") root.shelf.askDownload(sc.picked) }
                            Btn { id: scShelve; objectName: sc.name + ".shelve"; x: parent.width - width; y: 44; visible: scDo.shelves; outlined: true; arrow: false
                                  readonly property bool on_: root.onShelf(sc.picked)
                                  label: Lang.t(on_ ? "On the Reading Shelf  ✓" : "Add to Reading Shelf"); room: ["Add to Reading Shelf", "On the Reading Shelf  ✓"]; opacity: on_ ? 0.55 : 1
                                  onClicked: if (!on_) root.shelve(sc.picked, true) }
                            Btn { id: scEdit; objectName: sc.name + ".edit"; y: 88; outlined: true; arrow: false; label: Lang.t("Edit details")       // (the form opens over this card, and you are back at it afterwards)
                                  visible: root.live && !!sc.picked && typeof root.shelf.isOwn === "function" && (root.shelf.isOwn(sc.picked) || (!sc.own && !root.isKept(sc.picked)))
                                  onClicked: root.shelf.openEdit(sc.picked) }
                            // what takes something away, from the far end inwards: the card's own first (off the Reading Shelf, off what you share), then a kept book's way back
                            Btn { id: scDone; objectName: sc.name + ".done"; x: parent.width - width; y: 88; visible: scDo.takesOff; outlined: true; arrow: false; label: Lang.t("Take off the shelf")
                                  onClicked: root.shelve(sc.picked, false) }
                            Btn { id: scStop; objectName: sc.name + ".stop"; x: parent.width - width; y: 88; outlined: true; arrow: false; label: Lang.t("Stop sharing")
                                  visible: sc.own && !!sc.picked && !!root.shelf && typeof root.shelf.isOwn === "function" && root.shelf.isOwn(sc.picked)
                                  onClicked: root.shelf.openStopSharing(sc.picked) }
                            Btn { id: scPutBack; objectName: sc.name + ".back2"; x: parent.width - width - (scDo.takesOff ? scDone.width + 8 : 0); y: 88; visible: root.isKept(sc.picked) && (sc.own || sc.table || root.isQuiet({ cid: sc.picked.cid, kept: true })); outlined: true; arrow: false
                                  label: Lang.t(sc.sure ? "Sure? Put it back" : "Put it back"); room: ["Put it back", "Sure? Put it back"]
                                  onClicked: { if (!sc.sure) { sc.sure = true; return }
                                               sc.sure = false; const w = sc.picked
                                               if (w && root.lib && typeof root.lib.removeKept === "function") root.lib.removeKept(w, function () {})
                                               if (w) root.say("“" + (w.title || "Untitled") + "” is put back: this machine no longer offers it. It stays on the Parallel Shelf, and its file on this machine.") } }
                        }
                    }
                    Item { width: 1; height: root.live && !scDo.beside ? 20 : 0 }
                    Line { ruleY: 0; a: "Format"; b: sc.kindOf(sc.picked) || "–" }
                    Line { ruleY: 0; a: "Size"; b: sc.picked ? root.sizeOf(Number(sc.picked.size) || 0) || "–" : "" }
                    Line { ruleY: 0; a: "Added"; b: sc.picked ? sc.added(sc.picked.addedAt) || "–" : "" }
                    Line { ruleY: 0; a: "Held"; b: !sc.picked ? "" : sc.pickedHere ? "on this machine" : "by other readers" }
                    Line { ruleY: 0; a: "On LEZ"; visible: !!sc.picked && !!sc.picked.chain; b: "its file is on the Logos Execution Zone testnet: Stop sharing takes it off the list; the file itself stays on LEZ for as long as this testnet lasts" }
                    Line { ruleY: 0; a: "Details"; visible: !!sc.picked && !!sc.picked.edited; b: "title or author changed by you, on this machine" }
                    Line { ruleY: 0; a: "Fingerprint (CID)"; b: sc.picked && sc.picked.cid ? String(sc.picked.cid).slice(0, 6) + "…" + String(sc.picked.cid).slice(-6) : "–" }
                    Rectangle { width: parent.width; height: 1; color: root.rule }
                    Item { width: 1; height: 14 }
                    Small { width: parent.width; color: root.grey
                            text: Lang.t(!root.live ? "Inside Parallel Shelf this book opens in the reader."
                                : root.comingOf(sc.picked) >= 1 ? "It has arrived and waits in the hatch under the desk. Read it from here, or take it there."
                                : root.comingOf(sc.picked) >= 0 ? "It is on its way. When it is whole it comes down the hatch under the desk: the lamp there lights, and you are told."
                                : sc.pickedHere ? "It opens from this machine, with no network at all."
                                : "This machine does not hold it yet. Press Read or Keep and the room asks how to fetch it: through the mixnet, or directly. Either way it comes down the hatch under the desk.") }
                    Item { width: 1; height: sc.wide ? 16 : 0 }
                    Label {                                                  // beside the list: what stood here before a book was chosen. (It changes this side of the card and takes you nowhere: no arrow.)
                        objectName: sc.name + ".showhow"
                        visible: sc.wide
                        size: 11; text: Lang.t("How this shelf works"); font.underline: true; color: backHover.hovered ? root.paper : root.fog
                        HoverHandler { id: backHover; cursorShape: Qt.PointingHandCursor }
                        TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: sc.chosen = null }
                    }
                }
                Column {
                    id: scHow
                    objectName: sc.name + ".how"
                    visible: !sc.picked; width: right.inner; spacing: 0
                    Row {
                        spacing: 24; visible: sc.all.length > 0; bottomPadding: 30
                        Item { width: sc.coverSize.width; height: sc.coverSize.height                                             // the place where the book you choose will stand
                               Rectangle { anchors.fill: parent; color: root.thin(root.paper, 0.03); border.color: root.rule }
                               Rectangle { y: parent.height; width: parent.width + 24 + parent.parent.children[1].width; height: 5; color: root.rust; Rectangle { width: parent.width; height: 1; color: root.tan } } }
                        Display { width: right.inner - sc.coverSize.width - 24; height: sc.coverSize.height - 14; verticalAlignment: Text.AlignBottom; size: 22; lineHeight: 1.08; color: root.fog; text: Lang.t("Point at a book on the left to see it here.") }
                    }
                    Label { text: Lang.t("How it works"); color: root.grey; size: 11; bottomPadding: 12 }
                    Repeater { model: sc.steps
                               Fold { required property var modelData; required property int index; n: index + 1; head: modelData[0]; body: modelData[1]; open: sc.openStep === index; onTurned: sc.openStep = open ? -1 : index } }
                    Rectangle { width: parent.width; height: 1; color: root.rule }
                }
            }
        }
        // The foot, the same on every shelf's card. At the left what you do here, in one order. At the right the three shelves, in
        // one order and each in its own place: the one you are at is marked, as the list you are on is among the reading
        // corner's three, and it is no button (it would take you where you are). In a card too narrow for both in one line
        // the shelves stand under the buttons.
        readonly property bool footTwo: footRow.width + 24 + shelfRow.width > width - 72
        readonly property real footRoom: footTwo ? 122 : 82
        Rectangle { x: 36; y: parent.height - sc.footRoom + 14; width: parent.width - 72; height: 1; color: root.rule }
        Row {
            id: footRow; x: 36; y: parent.height - sc.footRoom + 30; spacing: 8
            Btn { objectName: sc.tag + ".add"; outlined: sc.corner || (root.live && !!sc.picked); label: Lang.t("Add a book"); onClicked: if (root.live) { root.panel = ""; root.shelf.openAdd() } }      // (the reading corner has no yellow until a book is chosen: adding one is not what it is for)
            Btn { objectName: sc.tag + ".pc"; outlined: true; label: Lang.t("Get books"); onClicked: root.panel = "pc" }
            Btn { objectName: sc.tag + ".ask"; outlined: true; label: Lang.t("Ask for a book"); onClicked: root.panel = "requests" }
        }
        Row {
            id: shelfRow
            objectName: sc.tag + ".places"
            x: sc.footTwo ? 36 : parent.width - 36 - width; y: parent.height - 46; spacing: 28; height: 30      // (its words on the buttons' middle line, its foot on theirs)
            Repeater {
                model: sc.shelves
                delegate: Item {
                    id: shelfItem
                    required property var modelData
                    readonly property bool here: sc.at === modelData[0]
                    readonly property string label: modelData[2]
                    objectName: sc.tag + "." + modelData[1]
                    width: shelfName.implicitWidth; height: 30
                    Label { id: shelfName; y: 5; text: Lang.t(shelfItem.label); size: 12; color: shelfItem.here ? root.signal : (shelfOver.hovered ? root.paper : root.fog) }
                    Rectangle { y: 28; width: parent.width; height: 1; color: root.signal; visible: shelfItem.here }
                    HoverHandler { id: shelfOver; enabled: !shelfItem.here; cursorShape: Qt.PointingHandCursor }
                    TapHandler { enabled: !shelfItem.here; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { root.forceActiveFocus(); root.panel = shelfItem.modelData[0] } }
                }
            }
        }
    }
    // a field-note card: square, ruled, one place of the room
    // A big screen: the frame the shelf screens stand in, for a place whose own content is not a list of books.
    // The same size, margins, heading and footer row, so every place of the room opens alike.
    component Screen: Rectangle {
        id: scr
        property string at
        property string name
        property string kicker
        property string title
        property string sub
        property string countLine
        default property alias content: scrBody.flickableData
        property alias foot: scrFoot.data
        readonly property bool shown: root.panel === at
        readonly property bool wide: width >= 900
        readonly property real bodyHeight: scrBody.height
        readonly property real bodyWidth: scrBody.inner
        property real tall: 0               // how tall its content is (the content says so itself): past the body's height it scrolls
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -4
        width: Math.min(root.width - 56, 1180); height: Math.min(root.height - 108, 780)
        color: root.ink; border.color: root.rule
        visible: shown || opacity > 0.01
        enabled: shown                          // (while it fades it takes no press: the card that comes after it may lie under it)
        opacity: shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: scr.shown ? 380 : 180; easing.type: Easing.OutCubic } }
        scale: shown ? 1 : 0.985; Behavior on scale { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
        transform: Translate { y: scr.shown ? 0 : 18; Behavior on y { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } } }
        Shade { }
        Lamplit { }
        MouseArea { anchors.fill: parent; onWheel: (w) => { w.accepted = true } }            // a click here is not a click on the room
        Label { x: 36; y: 30; text: Lang.t(scr.kicker); color: root.signal }
        Figures { id: scrFigs; visible: scr.wide && scr.height >= 620 && root.lineFigures(scr.countLine).length > 0; anchors.right: parent.right; anchors.rightMargin: 36; y: 58; line: Lang.t(scr.countLine) }
        CardClose {
            objectName: scr.name + ".close"
            anchors.right: parent.right; anchors.rightMargin: 36; y: 30
            onClosed: root.shut()
            Back { }
        }
        Display { x: 36; y: 54; size: scr.height >= 620 ? 46 : 30; text: scr.title }
        Text { textFormat: Text.PlainText; id: scrSub; x: 36; y: scr.height >= 620 ? 109 : 93; width: parent.width - 72 - (scrFigs.visible ? scrFigs.width + 56 : 0); wrapMode: Text.Wrap; maximumLineCount: scrFigs.visible ? 3 : 2; elide: Text.ElideRight; text: Lang.t(scr.sub); font.family: root.sans; font.pixelSize: 15; lineHeight: 1.35; lineHeightMode: Text.ProportionalHeight; color: root.fog }
        Rectangle { x: 36; y: scrBody.y - 16; width: parent.width - 72; height: 1; color: root.rule }
        Scroll { id: scrBody; objectName: scr.name + ".body"; x: 36; y: (scr.height >= 620 ? 164 : 138) + scrSub.height * (scrSub.lineCount - 1) / Math.max(1, scrSub.lineCount); width: parent.width - 72 + gutter; height: parent.height - y - 82
                 contentHeight: scr.tall }
        Rectangle { x: 36; y: parent.height - 68; width: parent.width - 72; height: 1; color: root.rule }
        Row { id: scrFoot; x: 36; y: parent.height - 52; spacing: 8 }
        Meta { anchors.right: parent.right; anchors.rightMargin: 36; y: parent.height - 41 - (height - height / Math.max(1, lineCount)) / 2; width: Math.max(0, parent.width - 72 - scrFoot.width - 24)
               horizontalAlignment: Text.AlignRight; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; visible: scr.wide; text: Lang.t(scrFigs.visible ? root.lineWords(scr.countLine) : scr.countLine) }
    }
    component Panel: Rectangle {
        id: pan
        property string at
        property string kicker
        property string title
        property string sub
        property bool building: false       // not wired up yet: says so, and its buttons do nothing
        property string why: ""             // a few plain sentences on why this part works the way it does
        property string beside: ""          // at a stop of the menu, this card stands beside that place's own
        property bool full: false           // the card has more to show than it has room for: its reasons fold away at any height
        readonly property bool folds: root.height < 680 || full
        property bool whyOpen: false        // folded: its reasons are laid open
        onShownChanged: if (!shown) whyOpen = false                          // (each time it opens, what it is for comes first)
        default property alias content: body.data
        readonly property real room: Math.max(80, root.height - 116 - 40 - body.y - (why !== "" ? panWhy.height + 8 : 0))     // the height its own lines may take before the card outgrows the window
        readonly property bool shown: root.panel === at || (beside !== "" && root.panel === beside && root.mode === "menu")
        visible: opacity > 0.01
        enabled: shown                      // (while it fades out it takes no press: that is meant for what stands there now)
        opacity: shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: pan.shown ? 380 : 180; easing.type: Easing.OutCubic } }
        transform: Translate { y: pan.shown ? 0 : 10; Behavior on y { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } } }
        width: 400
        height: col.implicitHeight + 40
        color: root.card
        border.color: root.rule
        Shade { }                                                            // it hangs before the room, not in it
        Lamplit { }
        MouseArea { anchors.fill: parent; onPressed: root.forceActiveFocus(); onWheel: (w) => { w.accepted = true } }      // a click here is not a click on the room
        CardClose { objectName: pan.at + ".close"; anchors.right: parent.right; anchors.rightMargin: col.x; y: col.y; onClosed: root.shut() }
        Column {
            id: col
            x: 20; y: 20
            width: pan.width - 40
            spacing: 8
            Label { text: Lang.t(pan.kicker); color: root.signal }
            Row {                                                    // warning stripes and the words, as on the cards in the room
                visible: pan.building; spacing: 10; height: 16
                Rectangle {
                    width: 54; height: 12; anchors.verticalCenter: parent.verticalCenter; clip: true; color: root.signal
                    Repeater { model: 7; Rectangle { required property int index; x: index * 11 - 9; y: -5; width: 5; height: 22; rotation: 35; color: root.ink } }
                }
                Label { anchors.verticalCenter: parent.verticalCenter; text: Lang.t("Under construction"); color: root.signal }
            }
            Display { width: parent.width; size: 40; text: pan.title }
            Text { textFormat: Text.PlainText; width: parent.width; visible: text !== ""; text: Lang.t(pan.sub); wrapMode: Text.Wrap; font.family: root.sans; font.pixelSize: 15; lineHeight: 1.35; lineHeightMode: Text.ProportionalHeight; color: root.fog; bottomPadding: 6 }
            Column { id: body; width: parent.width; spacing: 12 }
            Column {
                id: panWhy
                visible: pan.why !== ""; width: parent.width; spacing: 7; topPadding: 8
                Rectangle { width: parent.width; height: 1; color: root.rule }
                Item {
                    width: parent.width; height: whyHead.height
                    Label { id: whyHead; objectName: pan.at + ".why"; text: Lang.t("Why it works this way"); color: whyHover.hovered && pan.folds ? root.paper : root.grey; size: 11; topPadding: 4 }
                    Label { visible: pan.folds; anchors.right: parent.right; topPadding: 4; size: 13; text: pan.whyOpen ? "–" : "+"; color: whyHover.hovered ? root.signal : root.grey }
                    HoverHandler { id: whyHover; enabled: pan.folds; cursorShape: Qt.PointingHandCursor }
                    TapHandler { enabled: pan.folds; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: pan.whyOpen = !pan.whyOpen }
                }
                Text { textFormat: Text.PlainText; objectName: pan.at + ".why.text"; visible: !pan.folds || pan.whyOpen; width: parent.width; text: Lang.t(pan.why); wrapMode: Text.Wrap; font.family: root.sans; font.pixelSize: 14; lineHeight: 1.38; lineHeightMode: Text.ProportionalHeight; color: root.fog }
            }
        }
    }
    component Way: Rectangle {
        id: way
        property bool now: false            // the switch by the door stands on this one
        property string state_
        property string name
        property string go
        property string key
        property bool low: false
        property var facts: []
        property string blocked: ""         // why this way is not to be had just now; then there is nothing to press
        signal chosen()
        readonly property real need: Math.ceil(wayCol.implicitHeight) + (low ? 24 + 46 : 36 + 66)
        color: now ? "transparent" : root.thin(root.night, 0.30)
        border.color: root.rule
        Chosen { anchors.fill: parent; on: way.now; warm: true; down: true }                    // the way the switch stands on
        Column {
            id: wayCol
            x: 18; y: way.low ? 12 : 18; width: parent.width - 36; spacing: way.low ? 5 : 9
            Item {
                width: parent.width; height: 14
                Rectangle { y: 3; width: 7; height: 7; color: way.now ? root.signal : "transparent"; border.color: way.now ? root.signal : root.grey }
                Label { x: 16; text: Lang.t(way.blocked ? "Not possible right now" : way.state_); size: 11; color: way.now ? root.signal : root.fog }
                Label { anchors.right: parent.right; visible: way.now; text: Lang.t("the switch is here"); size: 11; color: root.fog; y: 1 }
            }
            Display { width: parent.width; size: way.low ? 24 : 32; text: Lang.t(way.name) }
            Repeater {
                model: way.blocked ? [["Why", way.blocked]] : way.facts
                delegate: Column {
                    required property var modelData
                    width: wayCol.width; spacing: 3; topPadding: 3
                    Label { text: parent.modelData[0]; size: 11; color: way.now ? root.fog : root.grey }
                    Text { textFormat: Text.PlainText; width: parent.width; wrapMode: Text.Wrap; text: parent.modelData[1]
                           font.family: root.sans; font.pixelSize: way.low ? 13 : 14; lineHeight: 1.36; lineHeightMode: Text.ProportionalHeight; color: root.fog }
                }
            }
        }
        Btn { objectName: "how." + way.key; big: way.now && !way.low; visible: !way.blocked; x: 18; y: parent.height - height - (way.low ? 12 : 18); outlined: !way.now; arrow: false; label: way.go; onClicked: way.chosen() }      // (no arrow: the book comes to you, you stay where you are)
    }
    component Line: Item {
        property string a
        property string b
        property real ruleY: -6            // where its rule lies: in the gap above it (rows set apart), or on its own top edge (rows set close)
        width: parent ? parent.width : 280; height: Math.max(26, lineB.contentHeight + 11)
        Rectangle { y: parent.ruleY; width: parent.width; height: 1; color: root.rule }
        Text { textFormat: Text.PlainText; id: lineA; anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, parent.b === "" ? parent.width : parent.width * 0.5); elide: Text.ElideRight
               text: Lang.t(parent.a); font.family: root.sans; font.pixelSize: 14; color: parent.b === "" ? root.paper : root.grey }        // with a value beside it, a line's name is the quiet half
        Text { textFormat: Text.PlainText; id: lineB; anchors.verticalCenter: parent.verticalCenter; anchors.right: parent.right; width: Math.max(0, parent.width - lineA.width - 16)
               horizontalAlignment: Text.AlignRight; wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight; text: Lang.t(parent.b); font.family: root.mono; font.pixelSize: 12; color: root.fog }
    }
    // one step of a "how it works": its number, what happens, and a sentence about it
    component Step: Item {
        property int n: 1
        property int px: 13                 // (12 in a narrow column)
        property string head
        property string body
        width: parent ? parent.width : 280; height: stepBody.implicitHeight + (px < 13 ? 24 : 30)
        Label { text: String(parent.n); color: root.signal; size: 11 }
        Text { textFormat: Text.PlainText; x: 18; y: -1; text: Lang.t(parent.head); font.family: root.sans; font.pixelSize: parent.px + 1; color: root.paper }
        Text { textFormat: Text.PlainText; id: stepBody; x: 18; y: 20; width: parent.width - 18; wrapMode: Text.Wrap; text: Lang.t(parent.body)
               font.family: root.sans; font.pixelSize: parent.px; lineHeight: 1.38; lineHeightMode: Text.ProportionalHeight; color: root.fog; opacity: 0.82 }
    }
    // a book of the real shelf: its title and author (or a note); a click opens it in the app's reader
    component BookLine: Item {
        id: bkl
        property var work
        property string note: ""
        width: parent ? parent.width : 280; height: 26
        Rectangle { y: -6; width: parent.width; height: 1; color: root.rule }
        Rectangle { anchors.fill: parent; anchors.topMargin: -5; anchors.bottomMargin: -5; color: root.paper; opacity: bkh.hovered ? 0.07 : 0 }
        Text { textFormat: Text.PlainText; anchors.verticalCenter: parent.verticalCenter; width: parent.width * 0.62; elide: Text.ElideRight
               text: Lang.t(bkl.work ? (bkl.work.title || "Untitled") : ""); font.family: root.sans; font.pixelSize: 14; color: root.paper }
        Text { textFormat: Text.PlainText; anchors.verticalCenter: parent.verticalCenter; anchors.right: parent.right; width: parent.width * 0.34; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
               text: bkl.note !== "" ? bkl.note : (bkl.work ? (bkl.work.author || "") : ""); font.family: root.mono; font.pixelSize: 12; color: root.grey }
        HoverHandler { id: bkh; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: root.read(bkl.work) }
    }
    component Bar: Rectangle {
        property real value
        width: parent ? parent.width : 280; height: 2; color: root.rule
        Rectangle { width: parent.width * parent.value; height: 2; color: root.signal }
    }
    component Log: Row {
        property string t
        property string m
        spacing: 14
        Text { textFormat: Text.PlainText; text: Lang.t(parent.t); font.family: root.mono; font.pixelSize: 12; color: root.grey }
        Text { textFormat: Text.PlainText; text: Lang.t(parent.m); font.family: root.mono; font.pixelSize: 12; color: root.fog }
    }
}

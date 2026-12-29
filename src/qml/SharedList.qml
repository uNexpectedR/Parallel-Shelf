import QtQuick 2.15

// What readers share beside the book lists: the notes of the requests board
// (Requests.qml), the pictures of the wall frame (Gallery.qml), likes for them (Likes.qml) and the darts
// leaderboard (Scores.qml). Each has its own Delivery topic and its own rules (requests.js, art.js, likes.js, scores.js); keeping,
// sending, hearing and taking down work the same and are written here once.
// An entry's id is made of a secret only its maker has and of what it says:
// nobody else can put other words under it, and showing the secret later takes
// it down everywhere. Library.qml owns them: it says when
// Delivery listens and passes on what it hears. Every call goes out through
// Library.call and answers later; nothing waits.
QtObject {
    id: shared

    property var library: null      // Library.qml
    property var store: null        // its Settings
    property var list: []           // newest first
    property var gone: []           // ids taken down, so an old copy never comes back
    property var takenDown: []      // { id, secret }: yours, and other readers still have to be told
    property bool loaded: false
    property bool listening: false
    property bool subscribing: false
    property int subscribeTries: 0
    property bool historyBusy: false
    property double historyAt: 0
    property var sending: []        // ids on their way out: never sent twice at once
    property var doneTexts: ({})    // id -> its takedown, as sent
    property int sendFails: 0
    property string spareSecret: "" // for the next entry, from the core's secure random source
    property bool askingSecret: false
    property int retryMs: 30000
    // Delivery stopped or is starting again: the next start subscribes afresh.
    readonly property bool up: !!library && library.deliveryState === "running"
    onUpChanged: if (!up) { listening = false; subscribing = false }
    Component.onCompleted: Qt.callLater(load)

    // Which list this is; Requests.qml, Gallery.qml, Likes.qml and Scores.qml say.
    property string topic: ""
    property string key: ""         // its name in the Settings
    property string what: ""        // "book request": for the log
    property string says: "text"    // where an entry has its words, or its picture
    property int historyMax: 50
    property int liveMax: 20        // new entries of others in a minute; the rest is left to Store
    property double minuteAt: 0
    property int minuteCount: 0
    readonly property int bodyMax: 60000        // a longer message is neither, and is not read
    function readStore(now) {}                  // sets list and gone
    function storeText() { return "" }
    function readBody(body) { return null }     // an entry, or { done, id, secret }
    function withHeard(entries, ids, m, now) { return null }    // the new list, or null
    function without(entries, id) { return entries }
    function withGone(ids, id) { return ids }
    function freshList(now) { return list }
    function waits(e) { return false }          // yours, and not sent yet
    function documentOf(e) { return "" }
    function doneDocument(id, secret) { return "" }
    function withSent(id) { return list }
    function dropped(e) {}                      // another reader took this one down

    function idBy(by, said) { return Qt.md5(by + "|" + said) }
    function idOf(secret, said) { return idBy(Qt.md5(secret), said) }

    property Timer saver: Timer { interval: 1000; onTriggered: shared.save() }
    property Timer sendAgain: Timer { onTriggered: shared.sendWaiting() }

    function note(line) {
        if (library && typeof library.stampLog === "function") library.stampLog(line)
    }

    function find(id) {
        for (var i = 0; i < list.length; i++)
            if (list[i].id === id) return list[i]
        return null
    }

    function load() {
        if (loaded || !store) return
        loaded = true
        readStore(Date.now())
        var kept = null
        try { kept = JSON.parse(String(store.takedowns || "{}"))[key] } catch (e) { kept = null }
        if (Array.isArray(kept)) takenDown = kept.filter(function (t) { return t && t.id && t.secret })
        prepareSecret()
    }

    function save() {
        saver.stop()
        if (store) store[key] = storeText()
    }

    function saveTakenDown(next) {
        takenDown = next
        if (!store) return
        var all = {}
        try { all = JSON.parse(String(store.takedowns || "{}")) || {} } catch (e) { all = {} }
        all[key] = next
        store.takedowns = JSON.stringify(all)
    }

    // One secret is kept ready, so a new entry never waits for the core.
    function prepareSecret() {
        if (spareSecret || askingSecret || !library) return
        askingSecret = true
        library.call("parallel_shelf_core", "newSeed", [], function (r) {
            shared.askingSecret = false
            var seed = r && r.ok ? String(r.value || "") : ""
            if (seed.length >= 40) shared.spareSecret = Qt.md5(seed)
        }, 10000)
    }

    // "" while the core has not given one yet.
    function takeSecret() {
        var s = spareSecret
        spareSecret = ""
        prepareSecret()
        return s
    }

    // Taken down here, and everywhere if it is yours and went out.
    function takeDown(id) {
        load()
        var e = find(id)
        if (!e) return null
        list = without(list, id)
        gone = withGone(gone, id)
        if (e.mine && (e.sent || sending.indexOf(id) >= 0))
            saveTakenDown(takenDown.concat([{ id: id, secret: e.secret }]))
        save()
        sendWaiting()
        return e
    }

    function sendWaiting() {
        // On another network than the Shelf's own they would reach none of its
        // readers and count as sent: they wait for the next start.
        if (!listening || !library || !library.deliveryNetwork || library.onOtherNetwork) return
        takenDown.forEach(function (t) {
            doneTexts[t.id] = doneDocument(t.id, t.secret)
            send(t.id, doneTexts[t.id], function () {
                shared.saveTakenDown(shared.takenDown.filter(function (o) { return o.id !== t.id }))
            })
        })
        list.forEach(function (e) {
            if (waits(e)) send(e.id, documentOf(e), function () {
                if (shared.find(e.id)) {
                    shared.list = shared.withSent(e.id)
                    shared.save()
                } else shared.sendWaiting()     // taken down while it was on its way out
            })
        })
    }

    function send(id, text, done) {
        if (sending.indexOf(id) >= 0) return
        sending = sending.concat([id])
        library.call("delivery_module", "send", [topic, text], function (sent) {
            shared.sending = shared.sending.filter(function (o) { return o !== id })
            if (!sent.ok) {
                shared.note("A " + shared.what + " could not be sent yet. " + String(sent.error || ""))
                if (!shared.sendAgain.running && ++shared.sendFails <= 5) {
                    shared.sendAgain.interval = shared.retryMs * shared.sendFails
                    shared.sendAgain.start()
                }
                return
            }
            shared.sendFails = 0
            // (Sent again if it got nowhere; but an entry taken down meanwhile must not come after its takedown.)
            var hash = shared.library.keepSent(sent.value, shared.topic, text, function () {
                return !!shared.find(id) || text === shared.doneTexts[id]
            })
            if (hash) shared.library.rememberSeenMessage(hash)
            done()
        }, 20000)
    }

    // Library.qml: Delivery is running and the book lists are subscribed.
    function listen() {
        load()
        prepareSecret()
        if (listening || subscribing || !library) return
        subscribing = true
        library.call("delivery_module", "subscribe", [topic], function (subscribed) {
            shared.subscribing = false
            if (!shared.up) return
            if (!subscribed.ok && !shared.library.alreadySubscribed(subscribed.error)) {
                shared.note("Could not listen for " + shared.what + "s. " + String(subscribed.error || ""))
                if (++shared.subscribeTries <= 5)
                    shared.library.afterMs(15000, function () { shared.listen() })
                return
            }
            shared.subscribeTries = 0
            shared.sendFails = 0
            shared.listening = true
            shared.note("Listening for " + shared.what + "s.")
            var kept = shared.freshList(Date.now())
            if (kept !== shared.list) {
                shared.list = kept
                shared.save()
            }
            shared.sendWaiting()
        })
    }

    // Messages from the topic; `old` when they come from Store. However many
    // there are, the list changes once and is written once. Returns how many
    // were ours to read.
    function hear(bodies, old) {
        load()
        var now = Date.now(), entries = list, ids = gone, n = 0, downs = []
        if (now - minuteAt > 60000) {
            minuteAt = now
            minuteCount = 0
        }
        for (var i = 0; i < bodies.length; i++) {
            if (String(bodies[i] || "").length > bodyMax) continue
            var m = readBody(bodies[i])
            if (!m || !m.done && m.id !== idBy(m.by, m[says])) continue
            n++
            if (m.done) downs.push(m)
            else if (old || minuteCount < liveMax) {
                var more = withHeard(entries, ids, m, now)
                if (!more) continue
                entries = more
                if (!old) minuteCount++
            }
        }
        // After the entries: Store sends the newest first. Only what is here can
        // be taken down, so made-up ones do not push real ones off `gone`.
        downs.forEach(function (d) {
            var e = entries.find(function (o) { return o.id === d.id })
            if (!e || idOf(d.secret, e[says]) !== d.id) return
            ids = withGone(ids, d.id)
            dropped(e)
            entries = without(entries, d.id)
        })
        if (entries === list && ids === gone) return n
        gone = ids
        if (entries !== list) list = entries
        saver.start()
        return n
    }

    // Library.qml, after Store answered for the book lists: ask the same
    // Store what was shared while this reader was away.
    function readHistory(peer) {
        if (!listening || historyBusy || !library || !peer) return
        var t0 = Date.now()
        if (historyAt && t0 - historyAt < 300000) return
        historyBusy = true
        var query = JSON.stringify({
            requestId: "parallel-shelf-" + key + "-" + t0,
            includeData: true,
            paginationForward: false,
            contentTopics: [topic],
            paginationLimit: historyMax
        })
        library.call("delivery_module", "storeQuery", [query, peer, 15000], function (answer) {
            shared.historyBusy = false
            if (!answer || !answer.ok) {
                shared.note("Store did not answer for " + shared.what + "s. " + String(answer && answer.error ? answer.error : ""))
                return
            }
            shared.historyAt = Date.now()
            var page = shared.library.storePage(answer.value)
            // (No more than was asked for: whoever answers is a stranger too.)
            var n = shared.hear((page && Array.isArray(page.messages) ? page.messages : []).slice(0, shared.historyMax).map(function (m) {
                return m && m.message ? m.message.payload : m ? m.payload : ""
            }), true)
            shared.note("Store answered with " + n + " " + shared.what + (n === 1 ? "" : "s") + ".")
        }, 20000)
    }
}

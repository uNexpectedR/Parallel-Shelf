import QtQuick 2.15
import QtTest 1.2
import "../../src/qml"

// What strangers can send to the lists that readers share (SharedList.qml),
// here the darts leaderboard: live, or in an answer of Store.
Item {
    id: bench
    width: 100
    height: 100

    QtObject {
        id: basecamp
        property string deliveryState: "running"
        property string deliveryNetwork: "logos.test"
        property bool onOtherNetwork: false
        function keepSent(value, topic, text) { return "" }
        property var page: null                 // what Store answers
        function stampLog(line) {}
        function afterMs(ms, fn) {}
        function storePage(value) { return value }
        function alreadySubscribed(error) { return false }
        function extractMessageHash(value) { return "" }
        function rememberSeenMessage(hash) {}
        function call(module, method, args, done) {
            if (method === "storeQuery") done({ ok: true, value: page })
            else done({ ok: true, value: "" })
        }
    }
    QtObject {
        id: kept
        property string scores: ""
        property string takedowns: "{}"
        property string topicOverride: ""
    }
    Component { id: maker; Scores { library: basecamp; store: kept } }

    TestCase {
        name: "SharedList"
        readonly property string nine: "T20 T20 T20 T20 T20 T20 T20 T19 D12"
        property var scores: null

        function init() {
            kept.scores = ""
            basecamp.page = null
            scores = maker.createObject(bench)
            scores.load()
            scores.listening = true
        }
        function cleanup() { scores.destroy() }

        function line(k, name) {
            var by = Qt.md5(Qt.md5("secret " + k))
            return JSON.stringify({ kind: "darts-501", v: 1, id: Qt.md5(by + "|" + name + "|" + nine), by: by, name: name, darts: nine, at: 1000 + k })
        }
        function down(k, name) {
            return JSON.stringify({ kind: "darts-501-done", v: 1, id: JSON.parse(line(k, name)).id, secret: Qt.md5("secret " + k) })
        }

        function test_an_answer_of_store_that_makes_no_sense_is_no_answer_data() {
            return [{ tag: "nothing", page: null }, { tag: "a number", page: 7 }, { tag: "messages is text", page: { messages: "abc" } },
                    { tag: "messages is an object", page: { messages: { length: 3 } } },
                    { tag: "odd messages", page: { messages: [null, 5, "x", {}, { message: 4 }, { message: { payload: { a: 1 } } }, { payload: [1] }] } }]
        }
        function test_an_answer_of_store_that_makes_no_sense_is_no_answer(row) {
            basecamp.page = row.page
            scores.readHistory("peer")
            compare(scores.historyBusy, false)
            compare(scores.list.length, 0)
            verify(scores.historyAt > 0)
            scores.hear([line(1, "Ada")])
            compare(scores.list.length, 1, "and the next line is heard")
        }

        // It was asked for historyMax messages; no more than that are read.
        function test_store_cannot_send_more_than_was_asked_for() {
            var read = 0, many = []
            for (var i = 0; i < 3000; i++) many.push({ message: { get payload() { read++; return "{}" } } })
            basecamp.page = { messages: many }
            scores.readHistory("peer")
            compare(read, scores.historyMax)
        }

        function test_strangers_cannot_forge_flood_or_bring_back() {
            var forged = JSON.parse(line(1, "Ada"))
            forged.name = "Eve"
            compare(scores.hear([JSON.stringify(forged)]), 0, "not under the id of another line")
            compare(scores.hear([line(2, "Bob") + new Array(60001).join(" ")]), 0, "too long to be a line")
            compare(scores.hear(["", null, "{", "[]", "[[[[", "null", "{\"kind\":\"darts-501\"}", "\u0000"]), 0)
            var flood = []
            for (var i = 0; i < 500; i++) flood.push(line(100 + i, "Player " + i))
            scores.hear(flood)
            compare(scores.list.length, scores.liveMax, "so many in a minute")
            var gone = scores.gone.length
            scores.hear([JSON.stringify({ kind: "darts-501-done", v: 1, id: scores.list[0].id, secret: Qt.md5("guess") }), down(9999, "Nobody")])
            compare(scores.list.length, scores.liveMax, "nobody else takes a line down")
            compare(scores.gone.length, gone)
            scores.hear([down(100, "Player 0")])
            compare(scores.list.length, scores.liveMax - 1)
            scores.hear([line(100, "Player 0")], true)
            compare(scores.list.length, scores.liveMax - 1, "taken down stays down")
            scores.hear(flood, true)
            verify(scores.list.length <= 60, "a full board stays a board")
        }
    }
}

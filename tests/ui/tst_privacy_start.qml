import QtCore
import QtQuick 2.15
import QtTest 1.2
import "../../src/qml"

// The privacy switch on the first start, and after an update from a version that had it on from the start.
Item {
    id: bench
    width: 960
    height: 680

    Component { id: networkMaker; FakeNetwork { } }
    Component { id: installMaker; Install { network: bench.network; privacy: undefined } }
    // As in Basecamp: the Shelf finds the bridge in its scope, once everything in it is there.
    Component {
        id: foundMaker
        Item {
            property alias shelf: found
            width: 960; height: 680
            FakeBasecamp { id: logos; network: bench.network; app: found }
            Main { id: found; startInRoom: false }
        }
    }
    Component { id: memoryMaker; Settings { category: "parallel_shelf_v1" } }
    property var network: null

    TestCase {
        name: "PrivacyStart"
        when: windowShown
        property var memory: null
        function initTestCase() {
            Qt.application.organization = "parallel-shelf-tests"
            Qt.application.domain = "parallel-shelf.test"
            memory = memoryMaker.createObject(bench)
        }
        function init() { network = createTemporaryObject(networkMaker, bench) }
        function lastStart(epoch, privacy, settled) {                 // what the last start left on this computer
            ["catalog", "shelf", "locals", "kept", "readingPositions"].forEach(function (k) { memory.setValue(k, "") })
            memory.setValue("epoch", epoch); memory.setValue("privacy", privacy); memory.setValue("privacySettled", settled); memory.sync()
        }
        function test_where_the_switch_begins_data() {
            const starts = [
                { tag: "the first start", epoch: "", was: undefined, settled: false, on: false },
                { tag: "used before, never touched", epoch: "abc", was: undefined, settled: false, on: true },
                { tag: "used before, switched off", epoch: "abc", was: false, settled: false, on: false },
                { tag: "used before, switched on", epoch: "abc", was: true, settled: false, on: true },
                { tag: "the second start, never touched", epoch: "abc", was: undefined, settled: true, on: false }
            ]
            return starts.concat(starts.map(function (s) { return Object.assign({}, s, { tag: s.tag + ", bridge in scope", found: true }) }))
        }
        function test_where_the_switch_begins(start) {
            lastStart(start.epoch, start.was, start.settled)
            var one = createTemporaryObject(start.found ? foundMaker : installMaker, bench)
            compare(one.shelf.library.privacy, start.on)
            one.shelf.roomOpen = true
            tryVerify(function () { return one.shelf.roomView && one.shelf.roomView.item }, 60000)
            compare(one.shelf.roomView.item.privacy, start.on, "and the switch in the room with it")
            compare(one.shelf.library.privacy, start.on, "which does not change it")
        }
    }
}

import QtQuick 2.15
import QtTest 1.2
import QtCore
import "../../src/qml"

// Behaviour changed by the UI review (ui-ux, 2026-12-19): the words and
// controls a reader sees, against the same stand-ins as tst_shelf.qml.
Item {
    id: bench
    width: 960
    height: 680

    Component { id: networkMaker; FakeNetwork {} }
    Component { id: installMaker; Install {} }
    Component { id: memoryMaker; Settings { category: "parallel_shelf_v1" } }

    TestCase {
        id: check
        name: "UiReview"
        when: windowShown
        property var network: null

        function forget() {
            var m = memoryMaker.createObject(bench)
            var k = ["catalog", "shelf", "locals", "holds", "epoch", "downloaded", "readingPositions",
                     "overrides", "withdrawn", "kept"]
            for (var i = 0; i < k.length; i++) m.setValue(k[i], "")
            m.sync()
        }

        function init() {
            forget()
            network = createTemporaryObject(networkMaker, bench)
        }

        function install(options) {
            var made = createTemporaryObject(installMaker, bench, { network: network })
            for (var name in options || {}) made.basecamp[name] = options[name]
            return made
        }

        function running(p) {
            tryVerify(function () {
                return p.shelf.library.storageState === "running" && p.shelf.library.deliveryState === "running"
            }, 5000, "Storage and Delivery start")
        }

        function test_status_line_has_no_raw_tokens() {
            var a = install()
            running(a)
            var lib = a.shelf.library
            lib.deliveryNetwork = "logos.dev"
            lib.deliveryConnection = "nosuchmethod"
            compare(a.shelf.networkLine(), "Logos Storage: running · Logos Delivery: running")
            lib.deliveryConnection = "Connected"
            compare(a.shelf.networkLine(), "Logos Storage: running · Logos Delivery: running")
            lib.deliveryConnection = "PartiallyConnected"
            compare(a.shelf.networkLine(), "Logos Storage: running · Logos Delivery: running · few peers")
        }
    }
}

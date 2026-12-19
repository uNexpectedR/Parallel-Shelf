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

        function test_your_shelf_empty_offers_add_not_retry() {
            var a = install()
            running(a)
            var mine = a.shelf.findNamed(a.shelf, "leftCase")
            verify(mine)
            // Delivery trouble is not a reason to retry Your Shelf.
            a.shelf.library.reconnectNeeded = true
            compare(mine.canRetry, false)
            compare(mine.actionText, "Add a book")
            var btn = a.shelf.findNamed(mine, "shelfActionButton")
            verify(btn && btn.visible)
            mouseClick(btn)
            verify(a.shelf.adding, "the action opens Add to the shelf")
        }

        function test_your_shelf_says_when_storage_is_down() {
            var a = install({ storageInstalled: false })
            tryVerify(function () { return a.shelf.library.storageState === "down" }, 8000)
            var mine = a.shelf.findNamed(a.shelf, "leftCase")
            verify(a.shelf.mineEmptyLine().indexOf("Logos Storage is not running") === 0)
            compare(mine.canRetry, true)
            compare(mine.actionText, "", "no Add while Storage is down")
        }

        function test_status_links_stay_on_screen_when_narrow() {
            var a = install()
            a.width = 390
            running(a)
            // Let the first Store answer land (it clears the reconnect state), then
            // stay Disconnected so nothing clears the state this test sets.
            tryVerify(function () {
                return a.shelf.library.historyStoreStarted && !a.shelf.library.historyStoreBusy
            }, 5000, "first Store answer")
            a.basecamp.connectionStatus = "Disconnected"
            a.shelf.library.reconnectNeeded = true
            wait(50)
            var dash = a.shelf.findNamed(a.shelf, "shelf.dashboardToggle")
            var retry = a.shelf.findNamed(a.shelf, "shelf.retry")
            verify(dash && retry && retry.visible)
            var r = retry.mapToItem(a.shelf, 0, 0)
            verify(r.x + retry.width <= a.shelf.width, "Retry is inside the window at 390 px")
            var d = dash.mapToItem(a.shelf, 0, 0)
            verify(d.x >= 0 && d.x + dash.width <= a.shelf.width, "Dashboard is inside the window")
            a.shelf.dashClickReadyAt = 0   // the view ignores Dashboard clicks for 5 s after start
            mouseClick(dash)
            verify(a.shelf.dashboardOpen, "Dashboard opens from the narrow layout")
        }

        function test_dashboard_titles_keep_their_width_when_narrow() {
            var a = install()
            a.width = 390
            running(a)
            a.shelf.dashYours = [{ title: "Farewell to Westphalia", author: "Jarrad Hope, Peter Ludlow",
                                   state: "sharing", canStop: true,
                                   work: { cid: "zTest", title: "Farewell to Westphalia" } }]
            a.shelf.dashboardOpen = true
            wait(50)
            // Cross the breakpoint at runtime too, as a resized window does.
            a.width = 960
            wait(50)
            a.width = 390
            wait(50)
            var texts = a.shelf.findNamed(a.shelf, "shelf.dashboard.rowTexts")
            var panel = a.shelf.findNamed(a.shelf, "shelf.dashboard.panel")
            verify(texts && panel)
            verify(texts.width > panel.width * 0.8, "title uses the row width, not what the buttons leave")
            var stop = a.shelf.findNamed(a.shelf, "shelf.dashboard.stop")
            verify(stop.mapToItem(a.shelf, 0, 0).x + stop.width <= a.shelf.width, "Stop sharing is on screen")
            verify(stop.mapToItem(texts, 0, 0).y >= texts.height, "buttons sit under the title, not over it")
        }

        function test_add_folds_path_and_lns_until_asked() {
            var a = install()
            running(a)
            a.shelf.openAdd()
            var up = a.shelf.uploadPanel
            wait(50)
            verify(!up.pathInput.visible, "path field folded on open")
            verify(!up.chainInput.visible, "LNS field folded on open")
            var more = a.shelf.findNamed(up, "shelf.add.moreWays")
            verify(more && more.visible)
            mouseClick(more)
            verify(up.pathInput.visible && up.chainInput.visible, "More ways shows both")
            up.reset()
            verify(!up.pathInput.visible, "folded again after reset")
            up.chainInput.text = "some-name"
            verify(up.chainInput.visible, "a field in use stays shown")
        }
    }
}

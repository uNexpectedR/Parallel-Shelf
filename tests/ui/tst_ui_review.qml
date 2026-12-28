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
        property var memory: null

        function initTestCase() {
            Qt.application.organization = "parallel-shelf-tests"
            Qt.application.domain = "parallel-shelf.test"
            memory = memoryMaker.createObject(bench)
        }

        function forget() {
            var k = ["catalog", "shelf", "locals", "holds", "epoch", "downloaded", "readingPositions",
                     "overrides", "withdrawn", "hiddenCards", "kept", "dests", "drawnCovers",
                     "topicOverride"]
            for (var i = 0; i < k.length; i++) memory.setValue(k[i], "")
            memory.setValue("textFontSize", 17)
            memory.sync()
        }

        function init() {
            forget()
            network = createTemporaryObject(networkMaker, bench)
        }

        function cleanup() {
            compare(network.mistakes, [], "calls the real modules would refuse")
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

        // The settings a node could have name every network; its own ID names the one it is on.
        function test_network_name_comes_from_the_node_id_data() {
            return [
                { tag: "no ID yet", enr: "", network: "logos.test" },
                { tag: "logos.dev", enr: "enr:-AKCaWSCdjSCcnOFAAMCAAE", network: "logos.dev" },
                { tag: "logos.test", enr: "enr:-AKCaWSCdjSCcnOFAAICAAE", network: "logos.test" }
            ]
        }

        function test_network_name_comes_from_the_node_id(data) {
            var a = install({ nodeEnr: data.enr })
            running(a)
            var lib = a.shelf.library
            tryVerify(function () { return lib.syncLogText.indexOf("Network: ") >= 0 }, 20000, "the node has answered")
            compare(lib.deliveryNetwork, data.network)
            verify(lib.syncLogText.indexOf("Network: " + data.network + ".") >= 0, "the log says the same")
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
            // The empty shelf re-lays out as it settles; a click sent before
            // the button is drawn in its place misses it.
            waitForItemPolished(btn)
            waitForRendering(btn)
            mouseClick(btn)
            verify(a.shelf.adding, "the action opens Add to the shelf")
        }

        function test_parallel_empty_shows_retry_when_store_cannot_load() {
            var a = install()
            running(a)
            tryVerify(function () {
                return a.shelf.library.historyStoreStarted && !a.shelf.library.historyStoreBusy
            }, 5000, "first Store answer")
            a.shelf.library.reconnectNeeded = true
            wait(50)
            var mine = a.shelf.findNamed(a.shelf, "leftCase")
            var others = a.shelf.findNamed(a.shelf, "rightCase")
            compare(mine.canRetry, false)
            compare(others.canRetry, true)
            var pill = a.shelf.findNamed(others, "shelfRetryButton")
            verify(pill && pill.visible, "Retry is on empty Parallel Shelf")
            var add = a.shelf.findNamed(mine, "shelfActionButton")
            verify(add && add.visible, "Your Shelf still offers Add a book")
            var status = a.shelf.findNamed(a.shelf, "shelf.retry")
            verify(status && status.visible)
            compare(a.shelf.othersEmptyLine(), "Could not load books from others.")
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
            waitForRendering(dash)
            mouseClick(dash)
            verify(a.shelf.dashboardOpen, "Dashboard opens from the narrow layout")
        }

        // Lists of books that never reach the shelf (it is full, or they were taken down) are not remembered for ever.
        function test_books_heard_but_not_shown_are_forgotten() {
            var a = install()
            running(a)
            var lib = a.shelf.library
            lib.heardMax = 40
            function hear(from, n) {
                var list = []
                for (var i = from; i < from + n; i++)
                    list.push({ id: "h-" + i, cid: "zHeard" + (1000 + i), title: "Heard " + i, author: "Author " + i, filename: "h-" + i + ".pdf", size: 1000 + i })
                lib.applyCatalogList(list, "zList" + from, Date.now())
            }
            hear(0, 10)
            compare(lib.works.length, 10)
            for (var i = 0; i < 60; i++) lib.heardCids.set("zNowhere" + i, true)
            hear(10, 5)
            compare(lib.works.length, 15)
            verify(lib.heardCids.size <= 15, "kept " + lib.heardCids.size)
            for (i = 0; i < 15; i++) verify(lib.heardCids.has("zHeard" + (1000 + i)), "a book on the shelf is still known as heard")
        }

        // The Dashboard has a row for every book of others: they are made when it opens, not at every change of the shelf.
        function test_a_closed_dashboard_makes_no_rows() {
            var a = install()
            running(a)
            var lib = a.shelf.library, others = a.shelf.findNamed(a.shelf, "shelf.dashboard.others")
            function made(item) {
                if (item.objectName === "shelf.dashboard.rowTexts") return 1
                var n = 0
                for (var i = 0; i < item.children.length; i++) n += made(item.children[i])
                return n
            }
            function heard(from, n) {
                var list = []
                for (var i = from; i < from + n; i++)
                    list.push({ id: "row-" + i, cid: "zRow" + (1000 + i), title: "Row " + i, author: "Author " + i, filename: "row-" + i + ".pdf", size: 1000 + i })
                lib.applyCatalogList(list, "zRows" + from, Date.now())
                a.shelf.refreshNow()
            }
            heard(0, 30)
            compare(a.shelf.shownOthers.length, 30)
            compare(made(others), 0, "closed: none")
            a.shelf.setDashboardOpen(true)
            tryVerify(function () { return made(others) === 30 }, 2000, "open: one for each")
            heard(30, 5)
            tryVerify(function () { return made(others) === 35 }, 2000, "and it follows the shelf while it is open")

            // A long list is made as you scroll to it.
            heard(35, 365)
            tryVerify(function () { return made(others) >= 40 }, 2000)
            verify(made(others) <= 80, "made " + made(others) + " of 400")
            var view = others
            while (view.contentY === undefined) view = view.parent
            for (var i = 0; i < 40; i++) { view.contentY = view.contentHeight - view.height; wait(10) }
            compare(made(others), 400, "all are there at the end")
            compare(view.contentY, view.contentHeight - view.height)
            view.contentY = 0
            a.shelf.setDashboardOpen(false)
            tryVerify(function () { return made(others) === 0 }, 2000, "closed again: they are let go")
        }

        // The buttons along the top of the List of Books: each shows its own part, and they stay on the page however narrow it is.
        function test_the_list_of_books_has_its_buttons_along_the_top() {
            var a = install()
            running(a)
            function named(n) { return a.shelf.findNamed(a.shelf, "shelf.dashboard." + n) }
            a.shelf.dashYours = [{ cid: "zA", title: "Walden", author: "Henry David Thoreau", state: "sharing", canStop: true, work: { cid: "zA", title: "Walden" } }]
            a.shelf.dashOthers = [{ cid: "zB", title: "Utopia", author: "Thomas More", state: "Living on Parallel Shelf", work: { cid: "zB", title: "Utopia" } }]
            a.shelf.dashboardOpen = true
            wait(50)
            compare(named("name").text, "List of Books")
            var panel = named("panel"), tabs = ["dashboard", "yours", "others", "setup", "logs"]
            compare(panel.tab, "dashboard")
            //              Walden, Utopia, privacy, log, search
            var shows = { dashboard: [true, true, false, false, true], yours: [true, false, false, false, true], others: [false, true, false, false, true],
                          setup: [false, false, true, false, false], logs: [false, false, false, true, true] }
            var sizes = [960, 390]
            for (var s = 0; s < sizes.length; s++) {
                a.width = sizes[s]
                wait(50)
                tabs.forEach(function (tab) {
                    var button = named("tab." + tab), at = button.mapToItem(panel, 0, 0)
                    verify(at.x >= 0 && at.x + button.width <= panel.width, sizes[s] + ": " + tab + " is on the page")
                    verify(at.y + button.height < named("search").mapToItem(panel, 0, 0).y || tab === "setup" || panel.tab === "setup", sizes[s] + ": " + tab + " is over the search")
                    mouseClick(button, button.width / 2, button.height / 2)
                    compare(panel.tab, tab)
                    compare([named("yours").visible, named("others").visible, named("privacyText").visible, named("logsPage").visible, named("search").visible], shows[tab], sizes[s] + ": " + tab)
                })
                panel.setTab("dashboard")
            }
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

        function downloadedCover(person, coverCid) {
            var calls = person.basecamp.calls
            var i
            for (i = 0; i < calls.length; i++) {
                if (calls[i].module === "storage_module" && calls[i].method === "downloadToUrl"
                        && String(calls[i].args[0]) === coverCid)
                    return true
            }
            return false
        }

        function destRasterCalls(person) {
            var n = 0
            var i
            for (i = 0; i < person.basecamp.calls.length; i++) {
                if (person.basecamp.calls[i].module === "parallel_shelf_core"
                        && (person.basecamp.calls[i].method === "renderPage"
                            || person.basecamp.calls[i].method === "renderPageDataUrl"))
                    n++
            }
            return n
        }

        function test_catalog_cover_fetches_cid_even_with_inline() {
            var a = install({ sandboxImagesEnabled: true })
            running(a)
            // Screen tests use HOME under /tmp, which destRoot refuses. Point
            // covers at a real data dir so fetchCatalogCover can download.
            a.shelf.library.files.coreDataDir = "/home/ubuntu/ps-cover-data"
            verify(String(a.shelf.library.destRoot()).indexOf("/home/ubuntu/ps-cover-data") === 0)
            verify(a.shelf.hasSandboxImagesApi())
            var pngB64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
            var png = Qt.atob(pngB64)
            var coverCid = "zDvCoverFetchCid0123456789abcdefghijklmnop"
            var bookCid = "zDvBookNoDestCid0123456789abcdefghijklmnop"
            var nextFiles = {}
            var k
            for (k in network.files) nextFiles[k] = network.files[k]
            nextFiles[coverCid] = png
            network.files = nextFiles
            var work = {
                id: "pride-cover-test",
                title: "Pride and Prejudice",
                author: "Jane Austen",
                filename: "pride.pdf",
                kind: "book",
                cid: bookCid,
                cover: coverCid,
                coverPng: pngB64,
                addedAt: 1,
                size: 100
            }
            compare(a.shelf.library.destLooksReady(work), false)
            a.shelf.requestCatalogCover(work, function () {})
            tryVerify(function () { return downloadedCover(a, coverCid) }, 8000,
                      "cover CID is fetched from Storage even when coverPng is present")
            var others = a.shelf.findNamed(a.shelf, "rightCase")
            verify(others)
            others.requestCoverUrl(work, function () {})
            wait(200)
            compare(destRasterCalls(a), 0)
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
            waitForRendering(more)
            mouseClick(more)
            verify(up.pathInput.visible && up.chainInput.visible, "More ways shows both")
            up.reset()
            verify(!up.pathInput.visible, "folded again after reset")
            up.chainInput.text = "some-name"
            verify(up.chainInput.visible, "a field in use stays shown")
        }
    }
}

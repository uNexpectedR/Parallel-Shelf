import QtQuick 2.15
import QtTest 1.2
import QtCore
import "../../src/qml"
import "../../src/qml/catalog.js" as Catalog
import "../../src/qml/sandbox_images.js" as SandboxImg

// QML screen tests for the shelf Spine view ("Covers | Spines").
// Run with tests/run-ui.sh (or bash .job/tests.sh focus Spines::...).
Item {
    id: bench
    width: 960
    height: 680

    Component { id: networkMaker; FakeNetwork {} }
    Component { id: installMaker; Install {} }
    Component { id: memoryMaker; Settings { category: "parallel_shelf_v1" } }

    TestCase {
        id: check
        name: "Spines"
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
                     "blankSmall", "smallChecked", "topicOverride"]
            for (var i = 0; i < k.length; i++) memory.setValue(k[i], "")
            memory.setValue("textFontSize", 17)
            memory.setValue("shelfView", "covers")
            memory.sync()
        }

        function init() {
            forget()
            mouseMove(bench, 2, 2)
            network = createTemporaryObject(networkMaker, bench)
        }

        function cleanup() {
            mouseMove(bench, 2, 2)
            forget()
            compare(network.mistakes, [], "calls the real modules would refuse")
        }

        function install(options) {
            var made = createTemporaryObject(installMaker, bench, { network: network })
            for (var name in options || {}) made.basecamp[name] = options[name]
            return made
        }

        function running(p) {
            tryVerify(function () {
                return p.shelf.library.storageState === "running"
                    && p.shelf.library.deliveryState === "running"
            }, 5000, "Storage and Delivery start")
        }

        function findAllNamed(node, name, out) {
            out = out || []
            if (!node) return out
            if (node.objectName === name) out.push(node)
            var kids = node.children || []
            for (var i = 0; i < kids.length; i++)
                findAllNamed(kids[i], name, out)
            return out
        }

        function coverRequestCount(person) {
            var n = 0
            var calls = person.basecamp.calls || []
            for (var i = 0; i < calls.length; i++) {
                var c = calls[i]
                if (c.module === "parallel_shelf_core"
                        && (c.method === "renderPage" || c.method === "renderPageDataUrl"
                            || c.method === "epubInfo"))
                    n++
                if (c.module === "storage_module" && c.method === "downloadToUrl")
                    n++
            }
            return n
        }

        function sampleWorks() {
            return [
                {
                    id: "sp-own-1",
                    cid: "zDvSpineOwnBook0000000000000000000000000001",
                    title: "Pride and Prejudice",
                    author: "Jane Austen",
                    filename: "pride.epub",
                    kind: "book",
                    size: 420000,
                    cover: "zDvSpineCoverCid00000000000000000000000001",
                    addedAt: 1001,
                    mine: true
                },
                {
                    id: "sp-own-2",
                    cid: "zDvSpineOwnBook0000000000000000000000000002",
                    title: "Moby-Dick; or, The Whale",
                    author: "Herman Melville",
                    filename: "moby.pdf",
                    kind: "book",
                    size: 6200000,
                    cover: "zDvSpineCoverCid00000000000000000000000002",
                    addedAt: 1002,
                    mine: true
                },
                {
                    id: "sp-other-1",
                    cid: "zDvSpineOtherBook0000000000000000000000001",
                    title: "The Odyssey",
                    author: "Homer",
                    filename: "odyssey.epub",
                    kind: "book",
                    size: 180000,
                    cover: "zDvSpineCoverCid00000000000000000000000003",
                    addedAt: 1003
                },
                {
                    id: "sp-other-2",
                    cid: "zDvSpineOtherBook0000000000000000000000002",
                    title: "Frankenstein",
                    author: "Mary Wollstonecraft Shelley",
                    filename: "frankenstein.pdf",
                    kind: "book",
                    size: 1500000,
                    cover: "zDvSpineCoverCid00000000000000000000000004",
                    addedAt: 1004
                }
            ]
        }

        function seedBooks(person, works) {
            person.shelf.library.works = works
            person.shelf.refreshNow()
        }

        function rectIn(item, ref) {
            var p = item.mapToItem(ref, 0, 0)
            return { x: p.x, y: p.y, w: item.width, h: item.height, r: p.x + item.width, b: p.y + item.height }
        }

        function rectsOverlap(a, b) {
            return a.x < b.r && a.r > b.x && a.y < b.b && a.b > b.y
        }

        function test_switch_toggles_both_shelves_and_settings_round_trip() {
            var a = install({ sandboxImagesEnabled: true })
            running(a)

            var sw = a.shelf.findNamed(a.shelf, "shelf.viewSwitch")
            var coversBtn = a.shelf.findNamed(a.shelf, "shelf.view.covers")
            var spinesBtn = a.shelf.findNamed(a.shelf, "shelf.view.spines")
            var left = a.shelf.findNamed(a.shelf, "leftCase")
            var right = a.shelf.findNamed(a.shelf, "rightCase")
            verify(sw && sw.visible, "Covers | Spines switch is visible")
            verify(coversBtn && spinesBtn, "both segmented buttons exist")
            compare(a.shelf.shelfView, "covers", "default view is covers")
            compare(left.viewMode, "covers")
            compare(right.viewMode, "covers")

            // Click Spines -> both shelves switch at once and Settings remembers "spines".
            waitForRendering(spinesBtn)
            mouseClick(spinesBtn)
            compare(a.shelf.shelfView, "spines")
            compare(left.viewMode, "spines")
            compare(right.viewMode, "spines")
            compare(a.shelf.library.savedShelfView(), "spines")

            // Fresh Install reads "spines" back from Settings right at start.
            var b = install({ sandboxImagesEnabled: true })
            running(b)
            compare(b.shelf.shelfView, "spines", "new instance restores spines from Settings")
            compare(b.shelf.findNamed(b.shelf, "leftCase").viewMode, "spines")
            compare(b.shelf.findNamed(b.shelf, "rightCase").viewMode, "spines")

            // Switch back to Covers -> remembered as "covers".
            var bCovers = b.shelf.findNamed(b.shelf, "shelf.view.covers")
            waitForRendering(bCovers)
            mouseClick(bCovers)
            compare(b.shelf.shelfView, "covers")
            compare(b.shelf.library.savedShelfView(), "covers")
        }

        function test_spines_show_immediately_without_cover_requests_and_keep_stable_geometry() {
            memory.setValue("shelfView", "spines")
            memory.sync()

            var a = install({ sandboxImagesEnabled: true })
            running(a)
            compare(a.shelf.shelfView, "spines")

            // Point covers at a writable data dir so any cover request WOULD have fired.
            a.shelf.library.files.coreDataDir = "/home/ubuntu/ps-spines-test"
            var beforeCalls = coverRequestCount(a)
            seedBooks(a, sampleWorks())

            var left = a.shelf.findNamed(a.shelf, "leftCase")
            var right = a.shelf.findNamed(a.shelf, "rightCase")
            tryVerify(function () {
                return findAllNamed(left, "bookSpine").length === 2
                    && findAllNamed(right, "bookSpine").length === 2
            }, 3000, "all spines show at once in both shelves without waiting for covers")

            // No loading placeholder while spines are shown.
            var leftEmpty = a.shelf.findNamed(left, "shelfEmptyBlock")
            var rightEmpty = a.shelf.findNamed(right, "shelfEmptyBlock")
            verify(!leftEmpty.visible, "Your Shelf shows spines immediately, not Loading")
            verify(!rightEmpty.visible, "Parallel Shelf shows spines immediately, not Loading")

            // Wait briefly and verify ZERO cover downloads or renders started.
            wait(250)
            compare(coverRequestCount(a), beforeCalls, "Spines must not start cover downloads or renders")

            // Inspect spine geometry, packing, bottom alignment, fonts, rotation, and stability.
            var leftSpines = findAllNamed(left, "bookSpine")
            compare(leftSpines.length, 2)
            var s0 = leftSpines[0]
            var s1 = leftSpines[1]
            verify(s0.width >= 30 && s0.width <= 52, "spine 0 width in 30..52")
            verify(s1.width >= 30 && s1.width <= 52, "spine 1 width in 30..52")
            verify(s0.heightRatio >= 0.88 && s0.heightRatio <= 1.0, "height ratio in 0.88..1.0")
            compare(s0.height, 268, "spine row height matches cover grid cellHeight 268")

            // Bottoms aligned at same resting line (row bottom - 32).
            var b0 = s0.body.y + s0.body.height
            var b1 = s1.body.y + s1.body.height
            compare(b0, 268 - 32, "spine 0 bottom aligned with cover cards")
            compare(b1, 268 - 32, "spine 1 bottom aligned with cover cards")

            // Packed tightly left with small gap (2 px), no big even gaps.
            var gap = s1.x - (s0.x + s0.width)
            verify(gap >= 0 && gap <= 4, "spines packed tightly with small gap: " + gap)

            // Accessible.name contains title + author (PDFs stand first, then EPUBs).
            var pride = s0.workCid === "zDvSpineOwnBook0000000000000000000000000001" ? s0 : s1
            verify(pride.Accessible.name.indexOf("Pride and Prejudice") >= 0)
            verify(pride.Accessible.name.indexOf("Jane Austen") >= 0)

            // Title font >= 12 px, author font >= 10 px.
            var t0 = a.shelf.findNamed(pride, "spineTitle")
            var au0 = a.shelf.findNamed(pride, "spineAuthor")
            verify(t0 && t0.font.pixelSize >= 12, "spine title font >= 12 px")
            verify(au0 && au0.font.pixelSize >= 10, "spine author font >= 10 px")
            compare(au0.text, "Austen")

            // Same book gets the exact same width and colour in a second instance.
            var w0 = pride.width
            var c0 = String(pride.clothHex)
            var h0 = pride.spineHeightPx
            var b = install({ sandboxImagesEnabled: true })
            running(b)
            seedBooks(b, sampleWorks())
            var bLeft = b.shelf.findNamed(b.shelf, "leftCase")
            tryVerify(function () { return findAllNamed(bLeft, "bookSpine").length === 2 }, 3000)
            var bSpines = findAllNamed(bLeft, "bookSpine")
            var bPride = bSpines[0].workCid === pride.workCid ? bSpines[0] : bSpines[1]
            compare(bPride.width, w0, "same book gets the same width twice")
            compare(String(bPride.clothHex), c0, "same book gets the same cloth colour twice")
            compare(bPride.spineHeightPx, h0, "same book gets the same height twice")
        }

        function test_hover_lifts_spine_shows_tooltip_and_uses_cached_cover_only() {
            memory.setValue("shelfView", "spines")
            memory.sync()

            var a = install({ sandboxImagesEnabled: true })
            running(a)
            a.shelf.library.files.coreDataDir = "/home/ubuntu/ps-spines-hover"
            seedBooks(a, sampleWorks())

            var left = a.shelf.findNamed(a.shelf, "leftCase")
            tryVerify(function () { return findAllNamed(left, "bookSpine").length === 2 }, 3000)
            var spines = findAllNamed(left, "bookSpine")
            var s0 = spines[0].workCid === "zDvSpineOwnBook0000000000000000000000000001" ? spines[0] : spines[1]
            var restY = s0.body.y
            var beforeCalls = coverRequestCount(a)

            // Hover spine 0 (cover not cached): lifts up, tooltip shows full title + author, no cover, zero requests.
            waitForRendering(s0)
            mouseMove(s0, Math.floor(s0.width / 2), Math.floor(s0.height / 2))
            tryVerify(function () { return s0.hovered }, 2000, "spine registers hover")
            verify(s0.body.y < restY, "hovering a spine lifts it up")

            var tip = a.shelf.findNamed(left, "spineHoverTooltip")
            var tipTitle = a.shelf.findNamed(left, "spineTooltipTitle")
            var tipAuthor = a.shelf.findNamed(left, "spineTooltipAuthor")
            var tipCover = a.shelf.findNamed(left, "spineTooltipCover")
            verify(tip && tip.visible, "hover tooltip is visible")
            compare(tipTitle.text, "Pride and Prejudice")
            compare(tipAuthor.text, "Jane Austen")
            verify(!tipCover.visible, "uncached book shows no cover in tooltip")
            compare(coverRequestCount(a), beforeCalls, "tooltip hover starts zero cover downloads")

            // Move away -> tooltip hides and spine returns to resting baseline.
            mouseMove(a.shelf, 2, 2)
            tryVerify(function () { return !s0.hovered }, 2000)
            compare(s0.body.y, restY, "spine returns to resting y")
            verify(!tip.visible, "tooltip hides when pointer leaves")

            // Put a cover into the app's cover cache (sandboxImageRegistry), then hover again.
            var pngB64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
            var api = a.shelf.sandboxImagesApi()
            verify(api !== null)
            var cachedUrl = api.sourceFor("data:image/png;base64," + pngB64)
            var reg = a.shelf.ensureSandboxRegistry()
            SandboxImg.registerSandboxImage(reg, "cover:zDvSpineCoverCid00000000000000000000000001", cachedUrl)
            a.shelf.retainSandboxImageUrl(cachedUrl)

            var callsBeforeCachedHover = coverRequestCount(a)
            mouseMove(s0, Math.floor(s0.width / 2), Math.floor(s0.height / 2))
            tryVerify(function () { return tip.visible && tipCover.visible }, 2000,
                      "tooltip shows small cover when cover is already cached")
            compare(coverRequestCount(a), callsBeforeCachedHover,
                    "cached cover tooltip still starts zero new downloads")
        }

        function test_click_spine_opens_same_handler_and_search_filters_spines() {
            memory.setValue("shelfView", "spines")
            memory.sync()

            var a = install({ sandboxImagesEnabled: true })
            running(a)
            seedBooks(a, sampleWorks())

            var left = a.shelf.findNamed(a.shelf, "leftCase")
            var right = a.shelf.findNamed(a.shelf, "rightCase")
            tryVerify(function () {
                return findAllNamed(left, "bookSpine").length === 2
                    && findAllNamed(right, "bookSpine").length === 2
            }, 3000)

            // Search filtering works in Spines on both shelves.
            var search = a.shelf.findNamed(a.shelf, "shelf.search")
            verify(search)
            search.text = "Odyssey"
            a.shelf.refreshNow()
            tryVerify(function () {
                return findAllNamed(left, "bookSpine").length === 0
                    && findAllNamed(right, "bookSpine").length === 1
            }, 3000, "search filters spines on both shelves")

            // Click the filtered spine -> opens the exact same open() handler / reader as cover cards.
            var odysseySpine = findAllNamed(right, "bookSpine")[0]
            verify(odysseySpine)
            waitForRendering(odysseySpine)
            mouseClick(odysseySpine, Math.floor(odysseySpine.width / 2), Math.floor(odysseySpine.height / 2))
            tryVerify(function () {
                return a.shelf.reading !== null && a.shelf.reading.title === "The Odyssey"
            }, 3000, "clicking a spine opens the book via the same handler as a cover card")
            a.shelf.closeReader()

            // Clearing search restores all spines.
            search.text = ""
            a.shelf.refreshNow()
            tryVerify(function () {
                return findAllNamed(left, "bookSpine").length === 2
                    && findAllNamed(right, "bookSpine").length === 2
            }, 3000)
        }

        function test_switching_back_to_covers_restores_cover_grid_and_reveal() {
            memory.setValue("shelfView", "spines")
            memory.sync()

            var a = install({ sandboxImagesEnabled: true })
            running(a)
            var left = a.shelf.findNamed(a.shelf, "leftCase")
            left.revealGraceMs = 150
            seedBooks(a, sampleWorks())

            tryVerify(function () { return findAllNamed(left, "bookSpine").length === 2 }, 3000)
            compare(left.grid.visible, false, "cover grid hidden in Spines")
            compare(left.grid.count, 0, "cover grid had no revealed cards while in Spines")

            // Switch back to Covers -> cover grid becomes visible and reveals cards with its reveal pacing.
            var coversBtn = a.shelf.findNamed(a.shelf, "shelf.view.covers")
            waitForRendering(coversBtn)
            mouseClick(coversBtn)
            compare(a.shelf.shelfView, "covers")
            compare(left.grid.visible, true, "cover grid restored in Covers")
            tryVerify(function () {
                return left.grid.count === 2 && findAllNamed(left, "cardFace").length === 2
            }, 4000, "cover cards reveal after switching back to Covers")
        }

        function test_switch_does_not_overlap_search_buttons_or_bookcases_at_any_width() {
            var a = install()
            running(a)
            var widths = [960, 720, 640, 390]
            var sw = a.shelf.findNamed(a.shelf, "shelf.viewSwitch")
            var search = a.shelf.findNamed(a.shelf, "shelf.search")
            var addBtn = a.shelf.findNamed(a.shelf, "shelf.add")
            var pubBtn = a.shelf.findNamed(a.shelf, "shelf.gutenberg")
            var left = a.shelf.findNamed(a.shelf, "leftCase")
            var right = a.shelf.findNamed(a.shelf, "rightCase")
            verify(sw && search && addBtn && pubBtn && left && right)

            for (var i = 0; i < widths.length; i++) {
                a.width = widths[i]
                wait(40)
                var rSw = rectIn(sw, a.shelf)
                var rSearch = rectIn(search, a.shelf)
                var rAdd = rectIn(addBtn, a.shelf)
                var rPub = rectIn(pubBtn, a.shelf)
                var rLeft = rectIn(left, a.shelf)
                var rRight = rectIn(right, a.shelf)
                verify(rSw.x >= 0 && rSw.r <= a.shelf.width,
                       "switch stays inside window at width " + widths[i])
                verify(rSearch.w >= 100,
                       "search keeps usable width (" + rSearch.w + ") at width " + widths[i])
                verify(!rectsOverlap(rSw, rSearch), "switch does not overlap search at " + widths[i])
                verify(!rectsOverlap(rSw, rAdd), "switch does not overlap Add a book at " + widths[i])
                verify(!rectsOverlap(rSw, rPub), "switch does not overlap Public Domain Books at " + widths[i])
                verify(!rectsOverlap(rSw, rLeft), "switch does not overlap Your Shelf at " + widths[i])
                verify(!rectsOverlap(rSw, rRight), "switch does not overlap Parallel Shelf at " + widths[i])
            }
        }

        function test_spines_scroll_keeps_plank_row_spacing() {
            memory.setValue("shelfView", "spines")
            memory.sync()

            var a = install({ sandboxImagesEnabled: true })
            running(a)
            var many = []
            for (var i = 0; i < 45; i++) {
                many.push({
                    id: "sp-scroll-" + i,
                    cid: "zDvSpineScrollCid00000000000000000000" + (1000 + i),
                    title: "Volume " + (i + 1),
                    author: "Author " + (i + 1),
                    filename: "vol-" + i + ".epub",
                    kind: "book",
                    size: 100000 + i * 250000,
                    addedAt: 2000 + i,
                    mine: true
                })
            }
            seedBooks(a, many)
            var left = a.shelf.findNamed(a.shelf, "leftCase")
            tryVerify(function () { return left.spineRows.length >= 3 }, 3000,
                      "many spines wrap across multiple shelf rows")
            compare(left.grid.cellHeight, 268)
            compare(left.spineView.contentHeight, left.spineRows.length * 268,
                    "each spine row uses exact 268 px plank spacing")
            verify(left.scrollByKey(1), "Down arrow scrolls spine bookcase")
            verify(left.spineView.contentY > 0, "spineView scrolled down")
        }
    }
}

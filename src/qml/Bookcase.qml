import QtQuick 2.15
import "catalog.js" as Catalog
import "palette.js" as Palette

Item {
    id: bay
    property var pal
    property var app
    property var library
    property var works: []
    property string viewMode: "covers"
    readonly property bool isSpines: viewMode === "spines"
    property var spineRows: []
    property var hoveredSpineItem: null
    property var hoveredSpineWork: null
    property string hoveredTooltipCover: ""
    property real hoveredSpineX: 0
    property real hoveredSpineY: 0
    property real hoveredSpineW: 0
    property string heading: ""
    property string emptyLine: ""
    property bool syncing: false
    property bool canRetry: false
    // What a shelf that already shows books is still waiting for (emptyLine
    // is for an empty one). It lies over the foot of the shelf, so no card
    // moves when it comes and goes. With canRetry, a tap retries.
    property string note: ""
    property bool noteWaits: true       // something is under way: the note has the spinner
    signal retryRequested()
    // Retry shows it was heard: "Retrying…" (disabled) until the shelf is
    // reachable again or retryWaitMs passes, then a line says how it went.
    property bool retrying: false
    property string retryNote: ""
    property int retryWaitMs: 20000
    // Up/Down arrow keys: one step is a third of a shelf row.
    readonly property bool pointerInside: caseHover.hovered
    function scrollByKey(dir) {
        var view = bay.isSpines ? spineList : grid
        var maxY = Math.max(0, view.contentHeight - view.height)
        if (maxY <= 0) return false
        var step = Math.max(40, Math.round(grid.cellHeight / 3))
        view.contentY = Math.max(0, Math.min(maxY, view.contentY + dir * step))
        return true
    }

    function openWork(work) {
        if (!bay.app || !work) return
        var filled = (bay.library && typeof bay.library.filledWork === "function")
            ? (bay.library.filledWork(work) || work)
            : work
        bay.app.open(filled)
    }

    function rebuildSpineRows() {
        if (!bay.isSpines) {
            bay.spineRows = []
            return
        }
        var avail = Math.max(60, Math.floor(bays.width) - 24)
        bay.spineRows = Catalog.packSpineRows(bay.works || [], avail, 2)
    }

    function setTooltipCoverUrl(nextUrl) {
        nextUrl = String(nextUrl || "")
        var prev = bay.hoveredTooltipCover
        if (prev === nextUrl) return
        if (nextUrl && bay.app && typeof bay.app.retainSandboxImageUrl === "function")
            bay.app.retainSandboxImageUrl(nextUrl)
        bay.hoveredTooltipCover = nextUrl
        if (prev && bay.app && typeof bay.app.releaseSandboxImageUrl === "function")
            bay.app.releaseSandboxImageUrl(prev)
    }

    function setHoveredSpine(item, work) {
        if (!bay.isSpines || !item || !work) {
            bay.clearHoveredSpine(null)
            return
        }
        bay.hoveredSpineItem = item
        bay.hoveredSpineWork = work
        var pos = item.mapToItem(bay, 0, 0)
        bay.hoveredSpineX = pos.x
        bay.hoveredSpineY = pos.y + (item.body ? item.body.y : 0)
        bay.hoveredSpineW = item.width
        var cached = (bay.app && typeof bay.app.cachedCoverUrlForWork === "function")
            ? String(bay.app.cachedCoverUrlForWork(work) || "")
            : ""
        bay.setTooltipCoverUrl(cached)
    }

    function clearHoveredSpine(item) {
        if (item && bay.hoveredSpineItem !== item) return
        bay.hoveredSpineItem = null
        bay.hoveredSpineWork = null
        bay.setTooltipCoverUrl("")
    }

    function workOpenReady(work) {
        if (!bay.library || !work) return false
        var _d = bay.library.downloadedRev
        var _k = bay.library.keptRev
        var _dest = bay.library.destById
        // As on a card: a private download's file may be there in part.
        if (bay.library.isPrivate(work.cid) && !bay.library.isKept(work))
            return false
        return bay.library.isOpenReady(work)
    }

    // The books on screen now (Availability.qml looks for these first).
    function cidsInView() {
        var view = isSpines ? spineList : grid, out = []
        var from = Math.floor(Math.max(0, view.contentY) / grid.cellHeight), to = Math.ceil((view.contentY + view.height) / grid.cellHeight)
        if (isSpines) {
            for (var r = from; r < Math.min(to, spineRows.length); r++) spineRows[r].forEach(function (one) { out.push(String(one.cid)) })
            return out
        }
        var across = Math.max(1, Math.floor(grid.width / grid.cellWidth))
        for (var i = from * across; i < Math.min(to * across, workModel.count); i++) out.push(workModel.get(i).cid)
        return out
    }

    // Can it be opened now? "" while the switch "Available" is off (Availability.qml).
    readonly property bool showReach: !!(library && library.showReach)
    function workReach(work) {
        if (!showReach || !work) return ""
        var _r = library.reach.rev, _d = library.downloadedRev, _k = library.keptRev
        return library.reach.of(work) || "unknown"
    }

    function workFetchPending(cid) {
        var lib = bay.library
        cid = String(cid || "")
        if (!lib || !cid) return false
        var open = lib.openingWork
        if (open && String(open.cid || "") === cid
                && (lib.holdLoading || lib.fetchProgress < 1))
            return true
        var j = lib.job
        if (j && String(j.cid || "") === cid && j.kind !== "catalog")
            return true
        if (String(lib.bgManifestCid || "") === cid)
            return true
        var rw = lib.retryWorks
        if (rw && rw[cid])
            return true
        var pending = lib.activeDestFetches
        if ((pending && pending[cid]) || lib.privateFetches[cid])
            return true
        return false
    }

    function workLoadPct(cid) {
        var lib = bay.library
        var _rev = lib ? lib.cidProgressRev : 0
        cid = String(cid || "")
        if (!lib || !cid || typeof lib.cidPct !== "function" || !bay.workFetchPending(cid))
            return 0
        var book = lib.cidPct(cid)
        if (book > 0) return book
        var open = lib.openingWork
        if (open && String(open.cid || "") === cid && lib.fetchProgress > 0)
            return lib.fetchProgress
        return 0
    }

    HoverHandler { id: caseHover }

    function startRetry() {
        if (bay.retrying) return
        bay.retrying = true
        bay.retryNote = "Reconnecting…"
        retryWatch.restart()
        bay.retryRequested()
    }
    onCanRetryChanged: {
        if (!bay.canRetry && bay.retrying) {
            retryWatch.stop()
            bay.retrying = false
            bay.retryNote = "Connected."
            retryNoteClear.restart()
        }
    }
    Timer {
        id: retryWatch
        interval: bay.retryWaitMs
        onTriggered: {
            bay.retrying = false
            bay.retryNote = bay.canRetry
                ? "Still not connected. The log in List of Books says what failed."
                : "Connected."
            retryNoteClear.restart()
        }
    }
    Timer {
        id: retryNoteClear
        interval: 8000
        onTriggered: bay.retryNote = ""
    }
    /// One way forward from an empty bay ("Add a book"); empty = none.
    property string actionText: ""
    signal actionRequested()
    property alias grid: grid
    property alias spineView: spineList
    property int post: 18
    property int rail: 16

    // Reveal pacing. As soon as covers finish loading off the grid, up to
    // revealBatch of them are appended, revealStaggerMs apart so each fade
    // starts just after the previous one.
    property int revealBatch: 3
    property int revealStaggerMs: 70
    // Covers decode at card size (2x for Retina), off the GUI thread in the
    // preload. Preload and card must request the same size so the card gets
    // the decoded pixmap from the cache instead of decoding again.
    readonly property size coverDecodeSize: Qt.size(276, 392)
    property int warmAhead: 9
    property int warmGiveUpMs: 30000
    // Cards go up only with their cover ready, so the shelf shows pictures,
    // not plain faces filling in. After this long, books whose cover is
    // still on its way go up anyway (plain face, picture when it arrives).
    property int revealGraceMs: 6000
    // One line from the start until the first books show.
    property string loadingLine: "Loading books…"
    property int revealBigBatch: 48
    // Cards that have faded in. Until the first one shows, the bay keeps
    // its spinner and a line, so loading never looks like an empty shelf.
    property int fadedCount: 0
    property bool graceOver: false
    Timer {
        id: graceTimer
        interval: bay.revealGraceMs
        onTriggered: {
            bay.graceOver = true
            bay.revealNow()
        }
    }

    // The grid model only ever grows at the end (or drops a CID that left
    // the shelf). A placed card is never moved, reinserted or rebuilt.
    ListModel { id: workModel }
    // Covers load here, off the grid. A card is appended only once its
    // cover is Ready, so its own Image comes from the warm cache.
    ListModel { id: warmModel }

    // A card's loading circle; a card builds one only while it loads.
    Component { id: cardSpinner; Spinner {} }

    // cid -> card delegate, kept by the cards themselves (added when built,
    // removed when destroyed). A cover refresh for one book reaches only its
    // card, instead of a Connections in every card hearing every refresh.
    // A Map: this table adds and deletes keys all the time (see sandbox_images.js).
    property var cardByCid: new Map()
    function registerCard(cid, card) {
        if (cid) bay.cardByCid.set(cid, card)
    }
    function unregisterCard(cid, card) {
        if (cid && bay.cardByCid.get(cid) === card) bay.cardByCid.delete(cid)
    }
    function refreshCover(cid) {
        var card = bay.cardByCid.get(String(cid || ""))
        if (card) card.refreshCover()
    }
    Connections {
        target: bay.library
        ignoreUnknownSignals: true
        function onCidProgressTouched(cid) {
            var card = bay.cardByCid.get(String(cid || ""))
            if (card) card.progressRev++
        }
    }

    property var revealed: ({})
    property var warmReady: ({})
    property var warmUrls: ({})
    property var cardReady: ({})
    property var warmFailed: ({})
    property var staggerQueue: []

    function workCidAt(list, i) {
        var w = list && list[i]
        return w && w.cid ? String(w.cid) : ""
    }

    // Rebuilt once per works change (in syncWorkModel, before the model is
    // touched) so card bindings and reveal steps do not rescan the list.
    property var workIndex: ({ byCid: {}, order: [] })

    function buildWorkIndex() {
        var list = bay.works || []
        var map = {}
        var order = []
        var i
        for (i = 0; i < list.length; i++) {
            var cid = bay.workCidAt(list, i)
            if (!cid || map[cid]) continue
            map[cid] = list[i]
            order.push(cid)
        }
        bay.workIndex = { byCid: map, order: order }
    }

    function canDrawCover(work) {
        if (!library || !work)
            return false
        if (typeof library.canDrawCover === "function")
            return library.canDrawCover(work)
        return typeof library.destLooksReady === "function" && library.destLooksReady(work)
    }

    function workByCid(cid) {
        cid = String(cid || "")
        return cid ? (bay.workIndex.byCid[cid] || null) : null
    }

    function cidOrder() {
        return bay.workIndex.order
    }

    function syncWorkModel() {
        bay.buildWorkIndex()
        var order = bay.cidOrder()
        var live = {}
        var i
        for (i = 0; i < order.length; i++)
            live[order[i]] = true
        for (i = workModel.count - 1; i >= 0; i--) {
            var cid = String(workModel.get(i).cid || "")
            if (!live[cid]) {
                workModel.remove(i)
                bay.revealed[cid] = false
                bay.cardReady[cid] = false
                bay.warmReady[cid] = false
            }
        }
        var keepQueue = []
        for (i = 0; i < bay.staggerQueue.length; i++) {
            if (live[bay.staggerQueue[i]])
                keepQueue.push(bay.staggerQueue[i])
            else
                bay.revealed[bay.staggerQueue[i]] = false
        }
        bay.staggerQueue = keepQueue
        for (var k in bay.warmReady) {
            if (!live[k]) bay.warmReady[k] = false
        }
        if (bay.isSpines) {
            bay.clearHoveredSpine(null)
            staggerTimer.stop()
            bay.pumpWarm()
            bay.rebuildSpineRows()
            return
        }
        bay.pumpWarm()
        Qt.callLater(bay.revealNow)
    }

    function pumpWarm() {
        if (bay.isSpines) {
            while (warmModel.count > 0)
                warmModel.remove(warmModel.count - 1)
            return
        }
        var want = Catalog.warmCids(bay.cidOrder(), bay.revealed, bay.cardReady,
                                    bay.warmFailed, bay.warmAhead, bay.warmAhead)
        var wantSet = {}
        var haveSet = {}
        var i
        for (i = 0; i < want.length; i++)
            wantSet[want[i]] = true
        for (i = warmModel.count - 1; i >= 0; i--) {
            var cid = String(warmModel.get(i).cid || "")
            if (!wantSet[cid])
                warmModel.remove(i)
            else
                haveSet[cid] = true
        }
        for (i = 0; i < want.length; i++) {
            if (!haveSet[want[i]])
                warmModel.append({ cid: want[i] })
        }
    }

    function revealReady() {
        var ready = {}
        var k
        for (k in bay.warmReady) {
            if (bay.warmReady[k]) ready[k] = true
        }
        // A cover that never arrives still gets a grid slot (plain face).
        for (k in bay.warmFailed) {
            if (bay.warmFailed[k]) ready[k] = true
        }
        if (bay.graceOver) {
            var order = bay.cidOrder()
            for (var j = 0; j < order.length; j++) ready[order[j]] = true
        }
        return ready
    }

    function revealNow() {
        if (bay.isSpines || bay.staggerQueue.length || staggerTimer.running)
            return
        // Cards stand in list order (PDFs, then EPUBs): only the ready run
        // at the front of what is not yet placed may go up. A card whose
        // cover is quick must not jump ahead, since placed cards never move.
        var order = bay.cidOrder()
        var ready = bay.revealReady()
        var inOrder = {}
        for (var oi = 0; oi < order.length; oi++) {
            var oc = order[oi]
            if (bay.revealed[oc]) continue
            if (!ready[oc]) break
            inOrder[oc] = true
        }
        // After the first screen, place cards in big steps: a big shelf must
        // not take minutes to fill one card at a time.
        var batch = Catalog.revealBatch(order, bay.revealed, inOrder,
                                        {}, bay.graceOver ? bay.revealBigBatch : bay.revealBatch, true)
        if (!batch.length)
            return
        var i
        for (i = 0; i < batch.length; i++)
            bay.revealed[batch[i]] = true
        bay.staggerQueue = batch
        staggerTimer.start()
        bay.pumpWarm()
    }

    function noteWarmReady(cid, url) {
        cid = String(cid || "")
        if (!cid) return
        if (url) bay.warmUrls[cid] = String(url)
        bay.warmReady[cid] = true
        Qt.callLater(bay.revealNow)
    }

    function warmUrlFor(cid) {
        return String(bay.warmUrls[String(cid || "")] || "")
    }

    function forgetWarmUrl(cid, url) {
        cid = String(cid || "")
        if (cid && bay.warmUrls[cid] === url) bay.warmUrls[cid] = ""
    }

    function noteWarmFailed(cid) {
        cid = String(cid || "")
        if (!cid || bay.warmReady[cid] || bay.revealed[cid]) return
        bay.warmFailed[cid] = true
        Qt.callLater(bay.pumpWarm)      // not from in here: the next one may fail at once too
        Qt.callLater(bay.revealNow)
    }

    function noteCardReady(cid) {
        cid = String(cid || "")
        if (!cid || bay.cardReady[cid]) return
        bay.cardReady[cid] = true
        Qt.callLater(bay.pumpWarm)
    }

    // One log line per book whose card ends up with no picture, with what
    // the shelf list gave for it, so a missing cover can be traced.
    property var coverlessLogged: ({})
    function noteCoverless(work, why) {
        var cid = work && work.cid ? String(work.cid) : ""
        if (!cid || coverlessLogged[cid]) return
        coverlessLogged[cid] = true
        console.log("parallel-shelf: card without cover \"" + Catalog.cleanText(work.title || work.filename, 60)
                    + "\" file=" + Catalog.cleanText(work.filename, 80) + " size=" + (Number(work.size) || 0)
                    + " kind=" + (work.kind || "") + " cover=" + (work.cover ? "yes" : "no")
                    + " small=" + (work.coverPng ? String(work.coverPng).length : 0) + ": " + why)
    }

    // A cover saved here (drawn at card size by the core) is read first,
    // before any core render: for a book with no published cover, and for
    // your own books, whose published cover is only the small thumbnail
    // made for sharing. Both shelves then show from disk at start.
    function drawnCoverFirst(work) {
        var lib = bay.library
        if (!work || work.kind === "audiobook" || !lib || typeof lib.hasDrawnCover !== "function"
                || !lib.hasDrawnCover(work.cid))
            return false
        return !Catalog.cleanText(work.cover, 200)
            || (typeof lib.isMine === "function" && lib.isMine(work))
    }

    // Raster from a local copy (dest, hold or own shared file). Parallel cards
    // without a dest fetch work.cover from Storage; inline coverPng is last.
    function requestCoverUrl(work, done) {
        var app = bay.app
        if (!work || !app) {
            done("")
            return
        }
        var ext = Catalog.extensionOf(work.filename)
        var isBook = work.kind !== "audiobook"
        function tryCatalog() {
            var coverCid = Catalog.cleanText(work.cover, 200)
            var inline = Catalog.cleanInlineCover(work.coverPng)
            if ((coverCid || inline) && typeof app.requestCatalogCover === "function") {
                app.requestCatalogCover(work, function (res) {
                    done(res && res.ok && res.source ? String(res.source) : "")
                })
                return
            }
            done("")
        }
        if (isBook && bay.drawnCoverFirst(work) && typeof app.requestDrawnCover === "function"
                && !work._skipDrawn) {
            app.requestDrawnCover(work, function (res) {
                var url = res && res.ok && res.source ? String(res.source) : ""
                if (url) { done(url); return }
                var again = Object.assign({}, work)
                again._skipDrawn = true
                requestCoverUrl(again, done)
            })
            return
        }
        if (isBook && (ext === "pdf" || ext === "epub")
                && ((library && typeof library.destLooksReady === "function"
                    && (library.destLooksReady(work)
                        // Your own book is here (core finds it by CID): draw its
                        // cover from the file, not the small shared thumbnail.
                        || (typeof library.isMine === "function" && library.isMine(work))
                        || (ext === "epub" && typeof library.destKnownPath === "function"
                            && String(library.destKnownPath(work) || "").charAt(0) === "/")))
                    // A kept or held copy found on disk (no shared cover) draws too.
                    || bay.canDrawCover(work))
                && typeof app.requestShelfCover === "function") {
            app.requestShelfCover(work, ext, function (res) {
                var url = res && res.ok && res.source ? String(res.source) : ""
                if (url) done(url)
                else tryCatalog()
            })
            return
        }
        tryCatalog()
    }

    // The wait for covers starts when the first books arrive, not when the
    // bay is made: Parallel books come seconds after the Store answers, and a
    // grace that ran out before them put every card up as a plain face.
    onWorksChanged: {
        bay.syncWorkModel()
        if (!bay.isSpines && !bay.graceOver && !graceTimer.running && (bay.works || []).length > 0)
            graceTimer.start()
    }
    onIsSpinesChanged: {
        bay.clearHoveredSpine(null)
        if (bay.isSpines) {
            staggerTimer.stop()
            graceTimer.stop()
            bay.pumpWarm()
            bay.rebuildSpineRows()
        } else {
            bay.spineRows = []
            bay.syncWorkModel()
            if (bay.staggerQueue.length) staggerTimer.start()
            if (!bay.graceOver && !graceTimer.running && (bay.works || []).length > 0)
                graceTimer.start()
        }
    }
    Component.onCompleted: {
        bay.syncWorkModel()
        if (!bay.isSpines && (bay.works || []).length > 0)
            graceTimer.start()
    }
    Component.onDestruction: {
        bay.clearHoveredSpine(null)
    }

    Timer {
        id: staggerTimer
        interval: bay.revealStaggerMs
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!bay.staggerQueue.length) {
                stop()
                return
            }
            var q = bay.staggerQueue.slice()
            // First screen: one card a tick (each fades after the previous).
            // Later: a row's worth or more a tick.
            var take = bay.fadedCount >= 6 ? Math.min(q.length, 12) : 1
            for (var t = 0; t < take; t++) {
                var cid = q.shift()
                if (bay.workByCid(cid))
                    workModel.append({ cid: cid })
            }
            bay.staggerQueue = q
            if (!q.length) {
                stop()
                Qt.callLater(bay.revealNow)
            }
        }
    }

    Timer {
        interval: 60000
        repeat: true
        running: !bay.isSpines
        onTriggered: {
            bay.warmFailed = ({})
            bay.pumpWarm()
        }
    }

    Item {
        visible: false
        width: 0
        height: 0

        Repeater {
            model: warmModel
            delegate: Item {
                id: warm
                required property string cid
                property string src: ""
                property string sandboxUrl: ""
                property bool gone: false
                property int tries: 0
                width: 0
                height: 0

                Image {
                    id: warmImg
                    width: 1
                    height: 1
                    visible: false
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: bay.coverDecodeSize
                    asynchronous: !!warm.sandboxUrl
                    // Legacy page-*.png is rewritten in place and retried by
                    // name, so only sandbox URLs (immutable) use the cache.
                    cache: !!warm.sandboxUrl
                    source: warm.src
                    onStatusChanged: {
                        if (status === Image.Ready) {
                            giveUp.stop()
                            bay.noteWarmReady(warm.cid, warm.sandboxUrl)
                        } else if (status === Image.Error && !warm.sandboxUrl) {
                            if (!retry.running) retry.start()
                        }
                    }
                }

                function arm() {
                    var w = bay.workByCid(warm.cid)
                    if (!w) {
                        bay.noteWarmFailed(warm.cid)
                        return
                    }
                    if (!(bay.app && bay.app.sandboxImagesActive)) {
                        var key = Catalog.holdName(w.cid)
                        if (!key || w.kind === "audiobook" || Catalog.extensionOf(w.filename) !== "pdf") {
                            bay.noteWarmFailed(warm.cid)
                            return
                        }
                        if (bay.app && typeof bay.app.paintCover === "function")
                            bay.app.paintCover(w.cid)
                        warm.src = "page-" + key + "-0.png"
                        return
                    }
                    bay.requestCoverUrl(w, function (url) {
                        if (warm.gone) {
                            if (url && bay.app && typeof bay.app.releaseSandboxImageUrl === "function")
                                bay.app.releaseSandboxImageUrl(url)
                            return
                        }
                        if (!url) {
                            bay.noteWarmFailed(warm.cid)
                            return
                        }
                        warm.sandboxUrl = url
                        warm.src = url
                    })
                }

                Timer {
                    id: retry
                    interval: 500
                    onTriggered: {
                        if (warm.gone || warmImg.status === Image.Ready) return
                        if (++warm.tries > 60) {
                            bay.noteWarmFailed(warm.cid)
                            return
                        }
                        var name = warm.src
                        warm.src = ""
                        warm.src = name
                    }
                }

                Timer {
                    id: giveUp
                    interval: bay.warmGiveUpMs
                    running: true
                    onTriggered: {
                        if (warmImg.status !== Image.Ready)
                            bay.noteWarmFailed(warm.cid)
                    }
                }

                Component.onCompleted: arm()
                Component.onDestruction: {
                    warm.gone = true
                    if (!warm.sandboxUrl) return
                    bay.forgetWarmUrl(warm.cid, warm.sandboxUrl)
                    if (bay.app && typeof bay.app.releaseSandboxImageUrl === "function")
                        bay.app.releaseSandboxImageUrl(warm.sandboxUrl)
                }
            }
        }
    }

    Image {
        anchors.fill: parent
        source: "wood-wall.png"
        fillMode: Image.Tile
        asynchronous: false
        cache: false
    }

    Rectangle {
        anchors.fill: parent
        color: "#22000000"
    }

    Image {
        id: crown
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: bay.rail
        source: "wood-plank.png"
        fillMode: Image.Tile
        asynchronous: false
        cache: false
        z: 5
    }

    Image {
        id: foot
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: bay.rail
        source: "wood-plank.png"
        fillMode: Image.Tile
        asynchronous: false
        cache: false
        z: 5
    }

    Image {
        id: leftPost
        anchors.left: parent.left
        anchors.top: crown.bottom
        anchors.bottom: foot.top
        width: bay.post
        source: "wood-wall.png"
        fillMode: Image.Tile
        asynchronous: false
        cache: false
        z: 5
    }

    Rectangle {
        anchors.top: leftPost.top
        anchors.bottom: leftPost.bottom
        anchors.right: leftPost.right
        width: 2
        color: "#2a160c"
        z: 6
    }

    Image {
        id: rightPost
        anchors.right: parent.right
        anchors.top: crown.bottom
        anchors.bottom: foot.top
        width: bay.post
        source: "wood-wall.png"
        fillMode: Image.Tile
        asynchronous: false
        cache: false
        z: 5
    }

    Rectangle {
        anchors.top: rightPost.top
        anchors.bottom: rightPost.bottom
        anchors.left: rightPost.left
        width: 2
        color: "#2a160c"
        z: 6
    }

    Rectangle {
        anchors.left: leftPost.right
        anchors.right: rightPost.left
        anchors.top: crown.bottom
        anchors.bottom: foot.top
        color: "#7a100806"
    }

    Rectangle {
        id: notePill
        objectName: "shelfNote"
        visible: bay.note.length > 0 && bay.works.length > 0 && (bay.fadedCount > 0 || !bay.noteWaits)
        anchors.bottom: foot.top
        anchors.bottomMargin: 8
        anchors.horizontalCenter: parent.horizontalCenter
        width: noteText.width + 24 + (noteSpin.active ? noteSpin.width + 8 : 0)
        height: noteText.height + 14
        radius: 8
        color: "#ee071018"
        border.width: 1
        border.color: "#66f5fbff"
        z: 7

        Loader {
            id: noteSpin
            anchors.left: parent.left
            anchors.leftMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            width: 14
            height: 14
            active: notePill.visible && bay.noteWaits && (bay.syncing || !bay.canRetry)
            sourceComponent: cardSpinner
        }

        Text {
            id: noteText
            objectName: "shelfNoteText"
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, bay.width - 2 * bay.post - 62)
            wrapMode: Text.WordWrap
            color: "#f5fbff"
            font.pixelSize: 12
            font.family: "Public Sans"
            text: Lang.t(bay.note)
        }

        MouseArea {
            anchors.fill: parent
            enabled: bay.canRetry && !bay.retrying
            cursorShape: Qt.PointingHandCursor
            onClicked: bay.startRetry()
        }
    }

    Text {
        id: cap
        anchors.top: crown.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: 6
        color: "#f5fbff"
        font.pixelSize: 16
        font.family: "Georgia"
        font.letterSpacing: 1.4
        width: Math.min(implicitWidth, bay.width - 24)
        elide: Text.ElideRight
        style: Text.Outline
        styleColor: "#071018"
        text: Lang.t(bay.heading)
        z: 6
    }

    Item {
        id: bays
        anchors.top: cap.bottom
        anchors.topMargin: 4
        anchors.left: leftPost.right
        anchors.right: rightPost.left
        anchors.bottom: foot.top
        clip: true
        readonly property real activeContentY: bay.isSpines ? spineList.contentY : grid.contentY
        onWidthChanged: if (bay.isSpines) bay.rebuildSpineRows()

        Repeater {
            model: Math.max(3, Math.ceil(bays.height / Math.max(1, grid.cellHeight)) + 1)
            Item {
                width: bays.width
                height: grid.cellHeight
                y: index * grid.cellHeight - (grid.cellHeight > 0 ? (Math.max(0, bays.activeContentY) % grid.cellHeight) : 0)

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 22
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "#44000000" }
                        GradientStop { position: 1.0; color: "#00000000" }
                    }
                }

                Image {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 22
                    source: "wood-plank.png"
                    fillMode: Image.Tile
                    asynchronous: false
                    cache: false
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 4
                    color: "#140c08"
                    opacity: 0.65
                }
            }
        }

        GridView {
            id: grid
            objectName: "shelfGrid"
            anchors.fill: parent
            visible: !bay.isSpines
            cellWidth: Math.max(168, Math.floor(width / Math.max(1, Math.floor(width / 188))))
            cellHeight: 268
            clip: false
            model: workModel
            interactive: true
            flickableDirection: Flickable.VerticalFlick
            boundsBehavior: Flickable.StopAtBounds
            // About 2-3 screens of cards above and below stay built; cards
            // further away are recycled and look up their cover again (from
            // the image cache) when they scroll back in. Do not toggle this:
            // assigning cacheBuffer rebuilds the pool.
            cacheBuffer: 2000
            highlight: Item {}
            highlightFollowsCurrentItem: false

            delegate: Item {
                id: card
                required property int index
                required property string cid
                width: grid.cellWidth
                height: grid.cellHeight
                // Look up by cid, not index. A catalog insert rewrites
                // bay.works before ListModel catches up; works[index] would
                // briefly be the new book and armCover would clear this
                // card's Ready cover.
                readonly property var modelData: bay.workByCid(card.cid)
                readonly property string cardCid: cid || (card.modelData ? String(card.modelData.cid || "") : "")
                // Fade 0 -> 1 exactly once, when this card's own picture is
                // Ready. Never back to 0: no title-on-cloth flash.
                // Set after creation finishes: QML does not run Behaviors for
                // changes made while a delegate is still being built, so a
                // cached cover would otherwise pop in at full opacity.
                property bool fadedIn: false
                property bool built: false
                readonly property bool coverShown: coverArt.everReady
                opacity: fadedIn ? 1 : 0
                enabled: fadedIn
                onFadedInChanged: if (card.fadedIn) bay.fadedCount++
                function fadeInLater() {
                    if (card.fadedIn) return
                    if (!card.coverShown) return
                    Qt.callLater(function () {
                        if (card) card.fadedIn = true
                    })
                }
                onCoverShownChanged: if (card.built) card.fadeInLater()
                property string registeredCid: ""
                function register() {
                    if (card.registeredCid === card.cardCid) return
                    bay.unregisterCard(card.registeredCid, card)
                    card.registeredCid = card.cardCid
                    bay.registerCard(card.registeredCid, card)
                }
                onCardCidChanged: if (card.built) card.register()
                // A cover for this book may be ready now (Main.paintCover).
                function refreshCover() {
                    if (bay.app && bay.app.benchStats) bay.app.benchStats.coverHandlerCalls++
                    if (coverArt.coverDestroyed || !coverArt.useSandboxImages) return
                    if (coverArt.holdReadyCover()) return
                    if (!card.modelData) return
                    coverArt.armCover()
                }
                Component.onCompleted: {
                    card.built = true
                    card.register()
                    card.fadeInLater()
                    if (bay.app && bay.app.benchStats) bay.app.benchStats.liveCards++
                }
                Component.onDestruction: {
                    bay.unregisterCard(card.registeredCid, card)
                    if (bay.app && bay.app.benchStats) bay.app.benchStats.liveCards--
                }
                // Do not stay at opacity 0 forever when no cover paints.
                Timer {
                    interval: 1200
                    running: card.built && !card.fadedIn
                    onTriggered: if (card && !card.fadedIn) card.fadedIn = true
                }
                Behavior on opacity {
                    NumberAnimation { duration: 600; easing.type: Easing.OutCubic }
                }
                onModelDataChanged: if (card.built && bay.app && bay.app.benchStats) bay.app.benchStats.cardDataChanges++
                readonly property bool openReady: {
                    if (bay.app && bay.app.benchStats) bay.app.benchStats.openReadyEvals++
                    if (!bay.library || !card.modelData)
                        return false
                    var _d = bay.library.downloadedRev
                    var _k = bay.library.keptRev
                    var _dest = bay.library.destById
                    // Its file may be there in part: on the way, or stopped.
                    if (bay.library.isPrivate(card.cardCid) && !bay.library.isKept(card.modelData))
                        return false
                    return bay.library.isOpenReady(card.modelData)
                }
                readonly property bool fetchPending: {
                    var lib = bay.library
                    var cid = card.cardCid
                    if (!lib || !cid)
                        return false
                    var open = lib.openingWork
                    if (open && String(open.cid || "") === cid
                            && (lib.holdLoading || lib.fetchProgress < 1))
                        return true
                    var j = lib.job
                    if (j && String(j.cid || "") === cid && j.kind !== "catalog")
                        return true
                    if (String(lib.bgManifestCid || "") === cid)
                        return true
                    var rw = lib.retryWorks
                    if (rw && rw[cid])
                        return true
                    var pending = lib.activeDestFetches
                    if ((pending && pending[cid]) || lib.privateFetches[cid])
                        return true
                    return false
                }
                readonly property bool cardLoading: card.fetchPending && !card.openReady
                readonly property string reach: bay.workReach(card.modelData)
                // Bumped by Bookcase when this book's progress changes, so
                // a progress tick re-evaluates only this card's loadPct.
                property int progressRev: 0
                readonly property real loadPct: {
                    var lib = bay.library
                    var _rev = card.progressRev
                    if (!lib || typeof lib.cidPct !== "function" || !card.fetchPending)
                        return 0
                    var book = lib.cidPct(card.cardCid)
                    if (book > 0)
                        return book
                    var open = lib.openingWork
                    if (open && String(open.cid || "") === card.cardCid
                            && lib.fetchProgress > 0)
                        return lib.fetchProgress
                    return 0
                }

                Rectangle {
                    id: sitShadow
                    width: face.width + 8
                    height: 12
                    radius: 6
                    color: "#88000000"
                    anchors.horizontalCenter: face.horizontalCenter
                    anchors.top: face.bottom
                    anchors.topMargin: -4
                    transform: Scale {
                        origin.x: sitShadow.width / 2
                        origin.y: sitShadow.height / 2
                        xScale: hover.containsMouse ? 0.92 : 1
                        yScale: 0.5
                    }
                }

                Item {
                    id: face
                    objectName: "cardFace"
                    width: 164
                    height: 196
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: hover.containsMouse ? 38 : 32

                    Rectangle {
                        id: spine
                        width: 14
                        height: parent.height
                        color: spine.cloth
                        property color cloth: {
                            var list = bay.pal && bay.pal.cloth
                            if (!list || !list.length || !(card.index >= 0)) return "#6b4f3a"
                            return list[card.index % list.length]
                        }
                    }

                    Rectangle {
                        id: cover
                        objectName: "cardCover"
                        anchors.left: spine.right
                        width: 138
                        height: parent.height
                        color: Qt.darker(spine.cloth, 1.1)
                        clip: true

                        Image {
                            id: coverArt
                            objectName: "cardCoverImage"
                            anchors.centerIn: parent
                            // Fill the face when the picture's shape is close to it;
                            // a much wider or taller picture is shown whole on the
                            // cloth instead of losing its title or edges to the crop.
                            // By its size: another fillMode would decode it once more.
                            readonly property real faceRatio: parent.width / parent.height
                            readonly property real picRatio: (implicitWidth > 0 && implicitHeight > 0)
                                                             ? implicitWidth / implicitHeight : faceRatio
                            readonly property bool showWhole: Math.abs(picRatio / faceRatio - 1) > 0.08
                            width: showWhole ? Math.min(parent.width, parent.height * picRatio) : parent.width
                            height: showWhole ? Math.min(parent.height, parent.width / picRatio) : parent.height
                            fillMode: Image.PreserveAspectCrop
                            sourceSize: bay.coverDecodeSize
                            // Synchronous on purpose: the preload already put
                            // this pixmap in the cache, so the card is Ready in
                            // the same frame and never shows an empty face.
                            asynchronous: false
                            cache: coverArt.useSandboxImages
                            visible: status === Image.Ready || (everReady && coverSrc !== "")
                            readonly property bool useSandboxImages: !!(bay.app && bay.app.sandboxImagesActive)
                            property string coverRel: {
                                var cid = card.modelData ? card.modelData.cid : ""
                                var key = Catalog.holdName(cid)
                                if (!key || !card.modelData || card.modelData.kind === "audiobook")
                                    return ""
                                if (Catalog.extensionOf(card.modelData.filename) !== "pdf")
                                    return ""
                                return "page-" + key + "-0.png"
                            }
                            property string coverCidKey: card.modelData
                                ? (String(card.modelData.cid || "") + ":"
                                   + String(card.modelData.filename || "")) : ""
                            property string coverSrc: ""
                            property string coverSandboxUrl: ""
                            property string armedCid: ""
                            property int coverGen: 0
                            property bool coverDestroyed: false
                            property bool coverWait: false
                            property bool triedCatalogCover: false
                            property string triedDrawnCid: ""
                            property bool everReady: false
                            property int coverTries: 0
                            property int maxCoverTries: 250  // 120 ms a try = 30 s
                            source: coverSrc
                            function holdReadyCover() {
                                return !coverArt.coverDestroyed
                                    && !!coverArt.coverSrc
                                    && (coverArt.status === Image.Ready || coverArt.everReady)
                            }
                            function setCoverSrc(next) {
                                next = String(next || "")
                                if (coverArt.coverSrc === next)
                                    return
                                if (coverArt.holdReadyCover() && next === "")
                                    return
                                coverArt.coverSrc = next
                            }
                            function releaseCoverSandbox() {
                                if (coverArt.holdReadyCover())
                                    return
                                var prev = coverArt.coverSandboxUrl
                                coverArt.coverSandboxUrl = ""
                                coverArt.armedCid = ""
                                if (prev && coverArt.coverSrc === prev)
                                    coverArt.setCoverSrc("")
                                if (prev && bay.app && typeof bay.app.releaseSandboxImageUrl === "function")
                                    bay.app.releaseSandboxImageUrl(prev)
                            }
                            function armCover() {
                                if (bay.isSpines)
                                    return
                                var scid = card.modelData ? Catalog.cleanText(card.modelData.cid, 200) : ""
                                // Never clear a cover that already arrived. Add/announce,
                                // catalog inserts, and coverRel flicker used to rewrite
                                // source (or mint a new sandbox URL) and the Image went
                                // Loading with cache:false — that was the remaining blink.
                                if (coverArt.holdReadyCover()
                                        && (!scid || !coverArt.armedCid || coverArt.armedCid === scid)) {
                                    coverWait = false
                                    return
                                }
                                coverRetry.stop()
                                coverTries = 0
                                coverWait = false
                                var gen = ++coverArt.coverGen
                                if (coverArt.useSandboxImages) {
                                    // The preload already holds a Ready URL for this
                                    // book. Take our own retain on it so the card never
                                    // waits on a second request.
                                    var warmed = scid ? bay.warmUrlFor(scid) : ""
                                    if (warmed && coverArt.coverSandboxUrl === warmed) {
                                        coverArt.armedCid = scid
                                        coverArt.setCoverSrc(warmed)
                                        return
                                    }
                                    if (warmed && bay.app && typeof bay.app.retainSandboxImageUrl === "function") {
                                        bay.app.retainSandboxImageUrl(warmed)
                                        var was = coverArt.coverSandboxUrl
                                        coverArt.armedCid = scid
                                        coverArt.coverSandboxUrl = warmed
                                        coverArt.setCoverSrc(warmed)
                                        if (was && was !== warmed
                                                && typeof bay.app.releaseSandboxImageUrl === "function")
                                            bay.app.releaseSandboxImageUrl(was)
                                        return
                                    }
                                    var ext = card.modelData ? Catalog.extensionOf(card.modelData.filename) : ""
                                    var isPdf = !!(scid && card.modelData && card.modelData.kind !== "audiobook"
                                                   && ext === "pdf")
                                    var isEpub = !!(scid && card.modelData && card.modelData.kind !== "audiobook"
                                                    && ext === "epub")
                                    var catalogCover = card.modelData
                                        ? Catalog.cleanText(card.modelData.cover, 200) : ""
                                    var inlineCover = card.modelData
                                        ? Catalog.cleanInlineCover(card.modelData.coverPng) : ""
                                    // A blank white thumbnail is no cover.
                                    if (inlineCover && Catalog.inlineCoverLooksBlank(inlineCover))
                                        inlineCover = ""
                                    var onCoverDone = function (res) {
                                        var gotUrl = (res && res.ok && res.source) ? String(res.source) : ""
                                        if (coverArt.coverDestroyed || gen !== coverArt.coverGen) {
                                            if (gotUrl && bay.app && typeof bay.app.releaseSandboxImageUrl === "function")
                                                bay.app.releaseSandboxImageUrl(gotUrl)
                                            return
                                        }
                                        coverWait = false
                                        if (gotUrl) {
                                            if (coverArt.holdReadyCover()) {
                                                coverArt.armedCid = scid || coverArt.armedCid
                                                if (gotUrl !== coverArt.coverSrc && bay.app
                                                        && typeof bay.app.releaseSandboxImageUrl === "function")
                                                    bay.app.releaseSandboxImageUrl(gotUrl)
                                                return
                                            }
                                            var prev = coverArt.coverSandboxUrl
                                            coverArt.armedCid = scid
                                            coverArt.coverSandboxUrl = gotUrl
                                            coverArt.setCoverSrc(gotUrl)
                                            if (prev && prev !== gotUrl && bay.app
                                                    && typeof bay.app.releaseSandboxImageUrl === "function")
                                                bay.app.releaseSandboxImageUrl(prev)
                                            return
                                        }
                                        if (coverArt.holdReadyCover())
                                            return
                                        if (coverArt.triedCatalogCover) {
                                            if (useDrawnCover())
                                                return
                                            bay.noteCoverless(card.modelData, "no cover found")
                                            coverArt.releaseCoverSandbox()
                                            return
                                        }
                                        coverArt.triedCatalogCover = true
                                        if (useCatalogCover())
                                            return
                                        if (useDrawnCover())
                                            return
                                        bay.noteCoverless(card.modelData, "no cover found")
                                        coverArt.releaseCoverSandbox()
                                    }
                                    // The cover saved on disk the last time this book was
                                    // drawn here. Every other route failing (EPUB no longer
                                    // found by core, cover CID unfetchable) still shows it.
                                    function useDrawnCover() {
                                        if (!(bay.app && typeof bay.app.requestDrawnCover === "function"
                                              && library && typeof library.hasDrawnCover === "function"
                                              && library.hasDrawnCover(scid) && coverArt.triedDrawnCid !== scid))
                                            return false
                                        coverArt.triedDrawnCid = scid
                                        coverWait = true
                                        bay.app.requestDrawnCover(card.modelData, function (res) {
                                            if (res && res.ok && res.source) {
                                                onCoverDone(res)
                                                return
                                            }
                                            if (coverArt.coverDestroyed || gen !== coverArt.coverGen)
                                                return
                                            coverWait = false
                                            coverArt.releaseCoverSandbox()
                                        })
                                        return true
                                    }
                                    function useCatalogCover() {
                                        if ((catalogCover || inlineCover) && bay.app
                                                && typeof bay.app.requestCatalogCover === "function") {
                                            coverWait = true
                                            bay.app.requestCatalogCover(card.modelData, onCoverDone)
                                            return true
                                        }
                                        return false
                                    }
                                    coverArt.triedCatalogCover = false
                                    // A cover already drawn here comes first: it is on disk,
                                    // so it needs no page render in core and no Storage.
                                    // Last resort only: reading it back is many core calls.
                                    // EPUBs use it first: the saved picture is small, parsing
                                    // the EPUB in core is not.
                                    // A saved cover comes first (bay.drawnCoverFirst):
                                    // reading a small file beats a page render or EPUB
                                    // parse in core.
                                    if (bay.drawnCoverFirst(card.modelData)
                                            && bay.app && typeof bay.app.requestDrawnCover === "function"
                                            && coverArt.triedDrawnCid !== scid) {
                                        coverWait = true
                                        bay.app.requestDrawnCover(card.modelData, function (res) {
                                            coverArt.triedDrawnCid = scid
                                            if (res && res.ok && res.source) {
                                                onCoverDone(res)
                                                return
                                            }
                                            if (coverArt.coverDestroyed || gen !== coverArt.coverGen)
                                                return
                                            coverWait = false
                                            coverArt.armCover()
                                        })
                                        return
                                    }
                                    // Draw from the book's own file when one is here (dest, hold or shared copy).
                                    // Parallel cards without a dest fetch work.cover instead.
                                    // A book of your own is on disk (shared from here) even
                                    // without a downloaded copy: core finds it by CID.
                                    if ((isPdf || isEpub)
                                            && ((library && typeof library.destLooksReady === "function"
                                                && (library.destLooksReady(card.modelData)
                                                    || (typeof library.isMine === "function"
                                                        && library.isMine(card.modelData))
                                                    // A known path is only a guess that the file is here:
                                                    // a book with its own shared cover uses that first.
                                                    || (isEpub && !catalogCover && typeof library.destKnownPath === "function"
                                                        && String(library.destKnownPath(card.modelData) || "").charAt(0) === "/")))
                                                // A kept or held copy found on disk (no shared cover) draws too.
                                                || bay.canDrawCover(card.modelData))
                                            && bay.app && typeof bay.app.requestShelfCover === "function") {
                                        coverWait = true
                                        bay.app.requestShelfCover(card.modelData, isPdf ? "pdf" : "epub", onCoverDone)
                                        return
                                    }
                                    if (useCatalogCover())
                                        return
                                    if (coverArt.holdReadyCover())
                                        return
                                    bay.noteCoverless(card.modelData, "no cover found")
                                    coverArt.releaseCoverSandbox()
                                    coverArt.setCoverSrc("")
                                    coverWait = false
                                    return
                                }
                                coverArt.releaseCoverSandbox()
                                if (!coverRel) bay.noteCoverless(card.modelData, "no image path in this Basecamp")
                                var cid = card.modelData ? card.modelData.cid : ""
                                coverArt.setCoverSrc(coverRel)
                                if (coverRel && status !== Image.Ready) {
                                    if (cid && bay.app)
                                        bay.app.paintCover(cid)
                                    coverRetry.restart()
                                }
                            }
                            Component.onCompleted: armCover()
                            // A cover saved for this book after the card settled on its
                            // plain face (background EPUB fetch): show it now.
                            Connections {
                                target: bay
                                function onIsSpinesChanged() {
                                    if (!bay.isSpines && !coverArt.holdReadyCover())
                                        coverArt.armCover()
                                }
                            }
                            Connections {
                                target: bay.library
                                ignoreUnknownSignals: true
                                function onDrawnCoverSaved(savedCid) {
                                    if (bay.isSpines || savedCid !== card.cardCid || coverArt.everReady || coverArt.coverWait)
                                        return
                                    coverArt.triedDrawnCid = ""
                                    coverArt.armCover()
                                }
                            }
                            Component.onDestruction: {
                                coverArt.coverDestroyed = true
                                coverArt.coverGen++
                                coverRetry.stop()
                                coverArt.releaseCoverSandbox()
                            }
                            onCoverRelChanged: armCover()
                            onCoverCidKeyChanged: armCover()
                            onUseSandboxImagesChanged: armCover()
                            onStatusChanged: {
                                var name = String(coverSrc || (coverArt.useSandboxImages ? "" : coverRel) || "")
                                if (status === Image.Ready) {
                                    coverArt.everReady = true
                                    coverRetry.stop()
                                    console.log("parallel-shelf: cover ready " + card.cardCid)
                                    bay.noteCardReady(card.cardCid)
                                    if (bay.app && typeof bay.app.noteCoverReady === "function")
                                        bay.app.noteCoverReady(card.cardCid)
                                    return
                                }
                                if (coverArt.useSandboxImages) return
                                if (!name || name.indexOf("page-") !== 0) return
                                if (coverTries >= maxCoverTries) {
                                    coverRetry.stop()
                                    return
                                }
                                if (!coverRetry.running)
                                    coverRetry.restart()
                            }
                        }

                        // Look again later for a cover that is not here yet:
                        // 20 s, then twice as long each time, at most 5 min.
                        Timer {
                            id: coverLater
                            objectName: "coverLaterTimer"
                            property int waits: 0
                            interval: Math.min(300000, 20000 * Math.pow(2, Math.min(4, waits)))
                            repeat: true
                            running: !bay.isSpines
                                     && !!(card.modelData && card.modelData.cid)
                                     && coverArt.useSandboxImages
                                     && coverArt.status !== Image.Ready
                                     && !coverArt.everReady
                                     && !coverArt.coverWait
                                     && !(bay.library && bay.library.shareActive)
                            onTriggered: {
                                if (bay.isSpines || (bay.library && bay.library.shareActive)) return
                                waits++
                                coverArt.armCover()
                            }
                        }

                        Timer {
                            id: coverRetry
                            objectName: "coverRetryTimer"
                            interval: 120
                            repeat: true
                            running: false
                            onTriggered: {
                                if (coverArt.status === Image.Ready || coverArt.everReady) {
                                    stop()
                                    return
                                }
                                var cid = card.modelData ? card.modelData.cid : ""
                                var name = coverArt.coverRel
                                if (!name || name.indexOf("page-") !== 0) {
                                    stop()
                                    return
                                }
                                if (coverArt.coverTries >= coverArt.maxCoverTries) {
                                    stop()
                                    coverArt.setCoverSrc("")
                                    return
                                }
                                coverArt.coverTries++
                                coverArt.setCoverSrc("")
                                Qt.callLater(function () {
                                    if (!coverArt) return
                                    if (coverArt.coverRel === name
                                            && coverArt.coverTries <= coverArt.maxCoverTries
                                            && coverArt.status !== Image.Ready
                                            && !coverArt.everReady)
                                        coverArt.setCoverSrc(name)
                                })
                            }
                        }

                        Column {
                            objectName: "cardCoverFallback"
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 6
                            visible: coverArt.status !== Image.Ready && !coverArt.everReady

                            Text {
                                width: parent.width
                                wrapMode: Text.WordWrap
                                maximumLineCount: 4
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                                color: "#f5fbff"
                                font.pixelSize: 13
                                font.family: "Georgia"
                                font.bold: true
                                text: card.modelData ? (card.modelData.short || card.modelData.title || "") : ""
                            }

                            Text {
                                width: parent.width
                                wrapMode: Text.WordWrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                                color: "#e0e8ee"
                                font.pixelSize: 11
                                font.family: "Public Sans"
                                text: card.modelData ? (card.modelData.author || "") : ""
                            }

                            Text {
                                objectName: "cardAudioNotice"
                                width: parent.width
                                wrapMode: Text.WordWrap
                                textFormat: Text.PlainText
                                visible: !!(card.modelData && card.modelData.kind === "audiobook")
                                color: "#ffe7b3"
                                font.pixelSize: 10
                                font.family: "Public Sans"
                                text: Lang.t("Audio playback is not available in this Basecamp. Open it and use Download.")
                            }
                        }
                    }

                    // Over the cover picture (its shading), under the marks.
                    Image {
                        objectName: "cardStatic"
                        x: 0
                        y: 0
                        z: 1
                        width: 170
                        height: 196
                        source: "card-static.png"
                        sourceSize: Qt.size(340, 392)
                        asynchronous: false
                        cache: true
                        smooth: true
                    }

                    Rectangle {
                        id: lezMark
                        objectName: "cardLezMark"
                        z: 3
                        visible: !!(card.modelData && card.modelData.chain)
                        // Bottom right: at top left it covered the start of the title.
                        anchors.bottom: cover.bottom
                        anchors.right: cover.right
                        anchors.bottomMargin: 10
                        anchors.rightMargin: 6
                        width: lezMarkText.implicitWidth + 8
                        height: lezMarkText.implicitHeight + 4
                        radius: 3
                        color: "#cc1b4f5a"
                        border.width: 1
                        border.color: "#88a8dce6"

                        Text {
                            id: lezMarkText
                            objectName: "cardLezMarkText"
                            anchors.centerIn: parent
                            text: Lang.t("on LEZ")
                            textFormat: Text.PlainText
                            color: "#f5fbff"
                            font.pixelSize: 9
                            font.family: "Public Sans"
                        }
                    }

                    Rectangle {
                        id: editedMark
                        objectName: "cardEditedMark"
                        z: 3
                        visible: !!(card.modelData && card.modelData.edited && !card.modelData.kept)
                        anchors.top: cover.top
                        anchors.right: cover.right
                        anchors.topMargin: 5
                        anchors.rightMargin: 5
                        width: editedMarkText.implicitWidth + 8
                        height: editedMarkText.implicitHeight + 4
                        radius: 3
                        color: "#cc071018"

                        Text {
                            id: editedMarkText
                            anchors.centerIn: parent
                            text: Lang.t("edited")
                            textFormat: Text.PlainText
                            color: "#f5fbff"
                            font.pixelSize: 9
                            font.family: "Public Sans"
                        }
                    }

                    Rectangle {
                        id: keptMark
                        objectName: "cardKeptMark"
                        z: 3
                        visible: !!(card.modelData && card.modelData.kept)
                        anchors.top: cover.top
                        anchors.right: cover.right
                        anchors.topMargin: 5
                        anchors.rightMargin: 5
                        width: keptMarkText.implicitWidth + 8
                        height: keptMarkText.implicitHeight + 4
                        radius: 3
                        color: "#cc2d5a46"
                        border.width: 1
                        border.color: "#88a8e6c8"

                        Text {
                            id: keptMarkText
                            objectName: "cardKeptMarkText"
                            anchors.centerIn: parent
                            text: Lang.t("kept")
                            textFormat: Text.PlainText
                            color: "#f5fbff"
                            font.pixelSize: 9
                            font.family: "Public Sans"
                        }
                    }

                    // A book nobody can send right now stands back.
                    Rectangle {
                        objectName: "cardReachShade"
                        z: 2
                        anchors.fill: parent
                        visible: card.reach === "no"
                        color: "#80100a07"
                    }

                    Rectangle {
                        objectName: "cardReachMark"
                        z: 3
                        visible: card.reach !== "" && !cardFetchBar.visible && !cardSaveBar.visible
                        anchors.bottom: cover.bottom
                        anchors.left: cover.left
                        anchors.bottomMargin: 10
                        anchors.leftMargin: 6
                        width: reachRow.width + 10
                        height: reachRow.height + 4
                        radius: 3
                        color: "#e0071018"

                        Row {
                            id: reachRow
                            anchors.centerIn: parent
                            spacing: 4
                            Rectangle {
                                width: 6; height: 6; radius: 3
                                anchors.verticalCenter: parent.verticalCenter
                                color: Palette.reachColor(card.reach)
                            }
                            Text {
                                objectName: "cardReachText"
                                text: Lang.t(card.reach === "here" ? "on your computer" : card.reach === "yes" ? "available"
                                             : card.reach === "no" ? "not available" : card.reach === "maybe" ? "not found yet" : "not known")
                                textFormat: Text.PlainText
                                color: "#f5fbff"
                                font.pixelSize: 10
                                font.family: "Public Sans"
                            }
                        }
                    }

                    Loader {
                        id: cardLoad
                        objectName: "cardLoadCircle"
                        width: 28
                        height: 28
                        anchors.horizontalCenter: cover.horizontalCenter
                        anchors.verticalCenter: cover.verticalCenter
                        z: 5
                        active: card.cardLoading && card.loadPct < 0.04
                        visible: active
                        sourceComponent: cardSpinner
                    }

                    Rectangle {
                        id: cardFetchBar
                        objectName: "cardFetchBar"
                        z: 4
                        anchors.left: cover.left
                        anchors.right: cover.right
                        anchors.bottom: cover.bottom
                        anchors.bottomMargin: 8
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        height: 8
                        radius: 3
                        color: "#99071018"
                        visible: !card.openReady && card.fetchPending && !cardSaveBar.visible

                        Rectangle {
                            objectName: "cardFetchFill"
                            width: parent.width * Math.max(0.03, Math.min(1, card.loadPct))
                            height: parent.height
                            radius: 3
                            color: "#7ec8c4"
                            Behavior on width {
                                NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                            }
                        }

                        Text {
                            objectName: "cardFetchPct"
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.top
                            anchors.bottomMargin: 3
                            visible: card.loadPct > 0
                            text: Math.round(Math.max(0, Math.min(1, card.loadPct)) * 100) + "%"
                            textFormat: Text.PlainText
                            color: "#ffffff"
                            style: Text.Outline
                            styleColor: "#000000"
                            font.pixelSize: 11
                            font.family: "Public Sans"
                            font.weight: Font.DemiBold
                        }
                    }

                    Rectangle {
                        id: cardSaveBar
                        objectName: "cardSaveBar"
                        z: 2
                        anchors.left: cover.left
                        anchors.right: cover.right
                        anchors.bottom: cover.bottom
                        anchors.bottomMargin: 8
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        height: 6
                        radius: 2
                        color: "#66ffffff"
                        visible: bay.library && bay.library.saveBusy && bay.app
                                 && bay.app.saving && card.modelData
                                 && bay.app.saving.id === card.modelData.id

                        Rectangle {
                            objectName: "cardSaveFill"
                            width: parent.width * Math.max(0.03, Math.min(1, bay.library.saveProgress))
                            height: parent.height
                            radius: 2
                            color: bay.pal.teal
                            Behavior on width {
                                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                            }
                        }
                    }
                }

                Rectangle {
                    id: hoverLabel
                    objectName: "cardHoverLabel"
                    visible: hover.containsMouse
                    z: 12
                    anchors.left: face.left
                    anchors.right: face.right
                    anchors.top: face.top
                    height: hoverCol.height + 12
                    color: "#f2071018"
                    radius: 2

                    Column {
                        id: hoverCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.leftMargin: 6
                        anchors.rightMargin: 6
                        anchors.topMargin: 6
                        spacing: 2

                        Text {
                            objectName: "cardHoverTitle"
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            textFormat: Text.PlainText
                            color: "#ffffff"
                            style: Text.Outline
                            styleColor: "#000000"
                            font.pixelSize: 14
                            font.family: "Public Sans"
                            font.weight: Font.DemiBold
                            text: card.modelData ? (card.modelData.short || card.modelData.title || "") : ""
                        }

                        Text {
                            objectName: "cardHoverAuthor"
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            textFormat: Text.PlainText
                            color: "#ffffff"
                            style: Text.Outline
                            styleColor: "#000000"
                            font.pixelSize: 14
                            font.family: "Public Sans"
                            text: card.modelData ? (card.modelData.author || "") : ""
                        }
                    }
                }

                MouseArea {
                    id: hover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    z: 20
                    onClicked: bay.openWork(card.modelData)
                }

                // Opening a book fetches it the normal way, so the private
                // way is offered here, before that.
                Loader {
                    z: 21
                    anchors.horizontalCenter: face.horizontalCenter
                    anchors.bottom: face.bottom
                    anchors.bottomMargin: 26
                    active: hover.containsMouse && !card.openReady && !!bay.app
                            && (!card.fetchPending || !!bay.library.privateFetches[card.cardCid])
                    sourceComponent: MouseArea {
                        objectName: "cardPrivateButton"
                        width: 128
                        height: 44
                        cursorShape: Qt.PointingHandCursor
                        onClicked: bay.app.askDownload(card.modelData)

                        Rectangle {
                            anchors.centerIn: parent
                            width: parent.width
                            height: 26
                            radius: 13
                            color: "#f2071018"
                            border.color: "#7ec8c4"

                            Text {
                                anchors.centerIn: parent
                                text: Lang.t("Private download")
                                textFormat: Text.PlainText
                                color: "#ffffff"
                                font.pixelSize: 12
                                font.family: "Public Sans"
                            }
                        }
                    }
                }

                ShelfText {
                    objectName: "cardSize"
                    visible: false
                    text: card.modelData ? Catalog.sizeLabel(card.modelData.size) : ""
                }
            }
        }

        ListView {
            id: spineList
            objectName: "shelfSpines"
            anchors.fill: parent
            visible: bay.isSpines
            clip: false
            model: bay.spineRows
            interactive: true
            flickableDirection: Flickable.VerticalFlick
            boundsBehavior: Flickable.StopAtBounds
            cacheBuffer: 536
            onMovingChanged: if (moving) bay.clearHoveredSpine(null)

            delegate: Item {
                id: spineRowItem
                objectName: "spineRow"
                required property var modelData
                width: spineList.width
                height: grid.cellHeight

                Row {
                    id: spinePack
                    objectName: "spineRowPack"
                    x: 12
                    height: parent.height
                    spacing: 2

                    Repeater {
                        model: spineRowItem.modelData || []
                        delegate: BookSpine {
                            id: spineItem
                            required property var modelData
                            readonly property var liveWork: bay.workByCid(modelData.cid) || modelData.work
                            work: liveWork
                            pal: bay.pal
                            shelfRowHeight: grid.cellHeight
                            openReady: bay.workOpenReady(liveWork)
                            fetchPending: bay.workFetchPending(modelData.cid)
                            loadPct: bay.workLoadPct(modelData.cid)
                            saving: !!(bay.library && bay.library.saveBusy && bay.app
                                       && bay.app.saving && liveWork
                                       && bay.app.saving.id === liveWork.id)
                            saveProgress: bay.library ? bay.library.saveProgress : 0
                            reach: bay.workReach(liveWork)
                            onClicked: bay.openWork(liveWork)
                            onHoverChanged: function (isHovered) {
                                if (isHovered)
                                    bay.setHoveredSpine(spineItem, liveWork)
                                else
                                    bay.clearHoveredSpine(spineItem)
                            }
                        }
                    }
                }
            }
        }

        Column {
            objectName: "shelfEmptyBlock"
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.max(0, parent.width - 24)
            y: Math.max(0, (Math.min(parent.height, grid.cellHeight - 22) - height) / 2)
            spacing: 12
            readonly property bool holding: !bay.isSpines && bay.works.length > 0 && bay.fadedCount === 0
            visible: holding
                     || (bay.works.length === 0 && (bay.emptyLine.length > 0 || bay.syncing || bay.canRetry
                                                    || bay.actionText.length > 0))
            z: 2

            Spinner {
                objectName: "shelfLoadCircle"
                anchors.horizontalCenter: parent.horizontalCenter
                visible: bay.syncing || parent.holding
            }

            Text {
                objectName: "shelfEmptyLine"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                visible: parent.holding || (bay.works.length === 0 && bay.emptyLine.length > 0)
                color: "#f5fbff"
                style: Text.Outline
                styleColor: "#071018"
                font.pixelSize: 14
                font.family: "Public Sans"
                text: Lang.t(parent.holding ? bay.loadingLine : bay.emptyLine)
            }

            ShelfButton {
                objectName: "shelfActionButton"
                visible: bay.works.length === 0 && bay.actionText.length > 0 && !bay.canRetry
                anchors.horizontalCenter: parent.horizontalCenter
                pal: bay.app ? bay.app.roomPal : bay.pal
                primary: true
                text: Lang.t(bay.actionText)
                onClicked: bay.actionRequested()
            }

            Rectangle {
                objectName: "shelfRetryButton"
                visible: bay.works.length === 0 && bay.canRetry
                width: Math.max(72, retryLabel.implicitWidth + 22)
                height: 28
                radius: 6
                color: "#f5fbff"
                opacity: bay.retrying ? 0.6 : 1
                anchors.horizontalCenter: parent.horizontalCenter

                Text {
                    id: retryLabel
                    anchors.centerIn: parent
                    text: Lang.t(bay.retrying ? "Retrying…" : "Retry")
                    color: "#1c120c"
                    font.pixelSize: 13
                    font.family: "Public Sans"
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: !bay.retrying
                    cursorShape: bay.retrying ? Qt.BusyCursor : Qt.PointingHandCursor
                    onClicked: bay.startRetry()
                }
            }

            Text {
                objectName: "shelfRetryNote"
                visible: bay.retryNote.length > 0 && (bay.canRetry || bay.retryNote === "Connected.")
                text: Lang.t(bay.retryNote)
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                color: "#f5fbff"
                font.pixelSize: 12
                font.family: "Public Sans"
            }
        }
    }

    Rectangle {
        id: spineTooltip
        objectName: "spineHoverTooltip"
        z: 25
        visible: bay.isSpines && bay.hoveredSpineWork !== null
        readonly property bool hasCover: bay.hoveredTooltipCover.length > 0 && tooltipCover.status === Image.Ready
        readonly property int maxTipW: Math.max(120, Math.min(260, bay.width - 16))
        readonly property int textMaxW: Math.max(80, maxTipW - 20 - (hasCover ? (tooltipCover.width + 10) : 0))
        width: Math.min(maxTipW, tooltipRow.implicitWidth + 20)
        height: tooltipRow.implicitHeight + 16
        x: Math.max(8, Math.min(Math.max(8, bay.width - width - 8),
                                bay.hoveredSpineX + (bay.hoveredSpineW - width) / 2))
        y: {
            var above = bay.hoveredSpineY - height - 8
            if (above >= 8)
                return above
            var below = bay.hoveredSpineY + 12
            return Math.max(8, Math.min(Math.max(8, bay.height - height - 8), below))
        }
        radius: 6
        color: "#f2120d0a"
        border.width: 1
        border.color: "#99c49a62"

        TextMetrics {
            id: tipTitleMetrics
            font.pixelSize: 13
            font.family: "Public Sans"
            font.weight: Font.DemiBold
            text: tooltipTitle.text
        }

        TextMetrics {
            id: tipAuthorMetrics
            font.pixelSize: 12
            font.family: "Public Sans"
            text: tooltipAuthor.text
        }

        Row {
            id: tooltipRow
            anchors.centerIn: parent
            spacing: 10

            Image {
                id: tooltipCover
                objectName: "spineTooltipCover"
                width: 42
                height: 58
                visible: spineTooltip.hasCover
                fillMode: Image.PreserveAspectFit
                sourceSize: Qt.size(84, 116)
                asynchronous: false
                cache: true
                source: bay.hoveredTooltipCover
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3
                width: Math.max(40, Math.min(spineTooltip.textMaxW,
                                             Math.ceil(Math.max(tipTitleMetrics.width, tipAuthorMetrics.width)) + 2))

                ShelfText {
                    id: tooltipTitle
                    objectName: "spineTooltipTitle"
                    width: parent.width
                    wrapMode: Text.WordWrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    color: "#f5fbff"
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    text: bay.hoveredSpineWork ? Catalog.cleanText(bay.hoveredSpineWork.title || bay.hoveredSpineWork.filename, Catalog.TITLE_MAX) : ""
                }

                ShelfText {
                    id: tooltipAuthor
                    objectName: "spineTooltipAuthor"
                    width: parent.width
                    visible: text.length > 0
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    color: "#d0dce4"
                    font.pixelSize: 12
                    text: bay.hoveredSpineWork ? Catalog.cleanText(bay.hoveredSpineWork.author, Catalog.AUTHOR_MAX) : ""
                }
            }
        }
    }
}

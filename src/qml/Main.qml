import QtQuick 2.15
import "palette.js" as Palette
import "catalog.js" as Catalog
import "sandbox_images.js" as SandboxImg

// The shelf screen. Everything that touches Logos is in Library.qml.
Item {
    id: root
    anchors.fill: parent
    implicitWidth: 960
    implicitHeight: 680
    clip: true
    focus: true

    // The Logos fonts, for every text in the app. Headings use Georgia: the
    // Logos heading font (Rhymes) needs a paid license to ship.
    FontLoader { source: "fonts/PublicSans-Regular.ttf" }
    FontLoader { source: "fonts/PublicSans-Medium.ttf" }
    FontLoader { source: "fonts/PublicSans-Bold.ttf" }
    FontLoader { source: "fonts/FiraCode.ttf" }

    property var pal: Palette.tokens()
    readonly property var roomPal: ({
        paper: "#2a1c14",
        paperDeep: "#1c120c",
        ink: "#f5fbff",
        mute: "#c5d0d8",
        teal: "#f5fbff",
        tealDeep: "#d0e4f0",
        line: "#8a9aa4",
        white: "#1c120c",
        wood: "#1c100a",
        woodLip: "#f5fbff",
        cloth: pal.cloth
    })
    // The reader and the forms opened from the room, by the Logos Field Guide, wear the dark of the room's screens:
    // paper on ink, one yellow signal, grey rules, square corners. Titles in the display serif, labels in the data face
    // in capitals. The book itself lies in it as a light sheet (sheet), in a reading serif: it is read for hours.
    readonly property var readerFamilies: Qt.fontFamilies()
    readonly property var readerPal: ({
        white: "#152521", paper: "#1E302B", paperDeep: "#475651",
        ink: "#F5F5EF", mute: "#A5ADA8", teal: "#FFD328", tealDeep: "#FFD328", line: "#616E69",
        signal: sheetPal.signal, signalLit: sheetPal.signalLit, signalDown: sheetPal.signalDown, onSignal: "#152521",
        warn: "#E8A48F",
        square: true, caps: true, labelFamily: sheetPal.labelFamily, display: sheetPal.display,
        wood: pal.wood, woodLip: pal.woodLip, cloth: pal.cloth, sheet: sheetPal, night: nightPal
    })
    // The page at night: the screen itself, and letters a little softer than the paper white of its buttons.
    readonly property var nightPal: Object.assign({}, sheetPal, {
        white: "#152521", paper: "#1E302B", paperDeep: "#475651",
        ink: "#DBDDD7", mute: "#A5ADA8", teal: "#FFD328", tealDeep: "#FFD328", line: "#616E69", onSignal: "#152521", warn: "#E8A48F"
    })
    readonly property var formPal: roomOpen || reading ? readerPal : pal           // opened from the room or from the reader, a form wears the same dark look
    readonly property var sheetPal: ({
        white: "#F5F5EF", paper: Qt.tint("#F5F5EF", Qt.rgba(219 / 255, 221 / 255, 215 / 255, 0.45)), paperDeep: "#DBDDD7",
        ink: "#152521", mute: "#475651", teal: "#152521", tealDeep: "#152521", line: "#848E88",
        signal: "#FFD328", signalLit: Qt.tint("#FFD328", Qt.rgba(245 / 255, 245 / 255, 239 / 255, 0.42)), signalDown: Qt.tint("#FFD328", Qt.rgba(21 / 255, 37 / 255, 33 / 255, 0.16)),
        warn: "#6D3D30",
        square: true, caps: true,
        labelFamily: readerFamilies.indexOf("Fira Mono") >= 0 ? "Fira Mono" : "Fira Code",
        display: ["Rhymes Display", "Times New Roman", "Liberation Serif", "Nimbus Roman", "Tinos", "TeX Gyre Termes", "FreeSerif"].filter(function (f) { return readerFamilies.indexOf(f) >= 0 })[0] || "Georgia",
        wood: pal.wood, woodLip: pal.woodLip, cloth: pal.cloth
    })
    property string query: ""
    property string shelfView: library ? library.savedViewMode : "covers"
    property var shown: []
    property var shownMine: []
    property var coverShown: ({})
    property var shownOthers: []
    // Shelf reveal pacing (both bookcases): ready covers are appended a few
    // at a time as soon as they load.
    property int shelfRevealBatch: 3
    property string notice: ""

    property bool adding: false
    // The Add form was opened by Public Domain Books: closing the search without a book closes it too.
    property bool addingFromSearch: false
    // Below this width the two bookcases stack and the header wraps.
    readonly property bool narrow: width < 700
    property var saving: null
    property string readerSaveNote: ""
    property var reading: null
    property var readingPages: []
    property string readingNote: ""
    property string readingPdf: ""
    property string readingPdfUrl: ""
    property string readingPath: ""
    property bool readingEpub: false
    property var readingEpubInfo: null
    property int readingChapter: 0
    // True while the next EPUB chapter is read from disk. The previous
    // chapter is still on screen then, so page turns and position saves wait:
    // a second Next would otherwise skip a whole chapter.
    property bool epubChapterLoading: false
    // Pages per EPUB chapter at the reader's current layout (-1 = not yet),
    // so the reader can number pages across the whole book. Counted one
    // chapter per tick in the background; counted again when the font or
    // reader size changes.
    property var epubPageCounts: []
    property int epubCountGen: 0
    property bool epubCountAsking: false
    property bool epubCountFailed: false
    property double epubCountStarted: 0
    // The layout the counts were made for. A size that flickers (a note
    // shown while a chapter loads) and settles back keeps them.
    property string epubCountKey: ""
    property var readingChapterCache: ({})
    property int epubLoadGen: 0
    property bool readingTextMode: false
    // PDF/text page memory: false while pages load, so the reader's reset
    // to page 0 never overwrites the saved page.
    property bool readingPosReady: false
    property bool readingFailed: false
    property var otherCopy: null       // another entry of a book that could not be fetched: { work, here }
    property var failedCopies: ({})    // cid -> true, for the book in the reader
    property bool closingReader: false
    property var pdfTextCache: ({})
    property int pdfTextGen: 0
    property int textFontSize: 17
    property var listening: null
    property string listeningNote: ""
    property string listeningPath: ""
    property var editingWork: null
    property var stoppingWork: null
    property var choosingWork: null    // the book the Download popup is about
    // Bagira's voice is offered here in the bookcases; the room does it on a card of its own. Not over a book or another question.
    readonly property bool offersVoice: library.voiceOffer && canDrawRoom && !roomOpen && !reading && !editingWork && !stoppingWork && !choosingWork
    property string privateNotice: ""  // what `notice` last said about a private download
    property bool stopFinished: false
    property string stopResultText: ""
    property bool stopResultOk: true
    property bool dashboardOpen: false
    property var dashYours: []
    property var dashOthers: []
    property double dashClickReadyAt: 0

    // The room (room/Room.qml) is the app: the Shelf opens in it, and everything
    // else opens inside it. Where there is no graphics card it stays a picture
    // (Static view). The two bookcases, the first shape of this app, are
    // never shown to a reader: startInRoom false starts on them, for the app's
    // own tests.
    property bool startInRoom: true
    property bool roomOpen: startInRoom
    property bool canDrawRoom: GraphicsInfo.api !== GraphicsInfo.Software
    property alias roomView: room3d
    function openRoom() { root.notice = ""; root.roomOpen = true }
    // Closing the reader or a dialog hands the keys back to this screen: pass
    // them on to the room while it is the one in view.
    onActiveFocusChanged: {
        if (activeFocus && roomOpen && room3d.item && !room3d.item.covered)
            room3d.item.forceActiveFocus()
    }

    readonly property var player: null
    property alias library: library
    property alias addButton: add
    property alias gutenbergButton: gutenberg
    property alias uploadPanel: upload
    property alias readerPanel: reader
    property alias fetchBar: reader.fetchBar
    property alias editDialog: editDialog
    property alias stopDialog: stopDialog

    function findNamed(node, name) {
        if (!node)
            return null
        if (node.objectName === name)
            return node
        var kids = node.children || []
        var i
        for (i = 0; i < kids.length; i++) {
            var hit = findNamed(kids[i], name)
            if (hit)
                return hit
        }
        return null
    }

    function downloadButton() {
        return findNamed(room, "downloadButton")
    }

    // Basecamp 0.3.2 injects `logos`. Tests pass logosHost. File bytes come
    // from parallel_shelf_core via logos.callModuleAsync. nativeFilesSource is
    // tests-only and must stay empty in the Share proof.
    property var logosHost: null
    property var sandboxImagesHost: null
    property url nativeFilesSource: ""
    property var sandboxImageRegistry: null
    property var sandboxImageInFlight: null
    property string activeReaderSandboxUrl: ""
    property var _refreshPinnedCovers: []
    // Shelf covers rendered from the book file (PDF page 0 / EPUB cover).
    // A few at a time so core is not flooded; every slot frees on reply or
    // on coverJobTimeoutMs, so the queue always drains.
    property var coverJobs: []
    property int coverJobsActive: 0
    readonly property int coverJobsMax: 2
    property int pdfJobsActive: 0
    property real shelfOpenedAt: 0
    property bool epubRecheckArmed: false
    property int epubHoldMinMs: 1500
    property int epubHoldMaxMs: 15000
    property int coverJobTimeoutMs: 35000
    readonly property bool sandboxImagesActive: {
        var _h = root.sandboxImagesHost
        var _l = root.logosHost
        var _s = _l ? _l.sandboxImages : null
        return root.hasSandboxImagesApi()
    }

    Timer {
        id: refreshPinRelease
        interval: 800
        repeat: false
        onTriggered: root.releaseRefreshPins()
    }

    // A cover for `cid` may be ready: only that book's card looks again.
    function refreshCardCover(cid) {
        root.benchStats.coverEmits++
        leftCase.refreshCover(cid)
        rightCase.refreshCover(cid)
    }

    // Counters for the scale bench (tests/bench). Plain fields on one object:
    // bumping them notifies nothing, so they cost nothing to keep.
    property var benchStats: ({ refreshes: 0, lastRefreshMs: 0, maxRefreshMs: 0,
                                coverEmits: 0, coverHandlerCalls: 0, liveCards: 0,
                                cardDataChanges: 0, openReadyEvals: 0, destSets: 0,
                                coverDataUrlBytes: 0 })

    function sandboxImagesApi() {
        var api = root.sandboxImagesHost
        if (!api && root.logosHost && root.logosHost.sandboxImages)
            api = root.logosHost.sandboxImages
        if (!api) {
            try {
                if (typeof SandboxImages !== "undefined" && SandboxImages !== null)
                    api = SandboxImages
            } catch (e) {}
        }
        return SandboxImg.hasSandboxImagesApi(api) ? api : null
    }

    function hasSandboxImagesApi() {
        return root.sandboxImagesApi() !== null
    }

    function ensureSandboxRegistry() {
        if (!root.sandboxImageRegistry)
            root.sandboxImageRegistry = SandboxImg.createSandboxImageRegistry()
        if (!root.sandboxImageInFlight)
            root.sandboxImageInFlight = SandboxImg.createSafeMap()
        return root.sandboxImageRegistry
    }

    function retainSandboxImageUrl(sandboxUrl) {
        if (!SandboxImg.isSandboxImageUrl(sandboxUrl)) return 0
        return SandboxImg.retainSandboxImage(root.ensureSandboxRegistry(), sandboxUrl)
    }

    function releaseSandboxImageUrl(sandboxUrl) {
        if (!SandboxImg.isSandboxImageUrl(sandboxUrl)) return false
        if (!root.sandboxImageRegistry) return false
        return SandboxImg.releaseSandboxImage(root.sandboxImageRegistry, sandboxUrl, function (urlToFree) {
            var api = root.sandboxImagesApi()
            if (api) {
                try { api.release(urlToFree) } catch (e) {}
            }
        })
    }

    function releaseRefreshPins() {
        var list = root._refreshPinnedCovers || []
        root._refreshPinnedCovers = []
        var i
        for (i = 0; i < list.length; i++) {
            if (list[i] && list[i].url)
                root.releaseSandboxImageUrl(list[i].url)
        }
    }

    function releaseAllSandboxImages() {
        refreshPinRelease.stop()
        root._refreshPinnedCovers = []
        root.activeReaderSandboxUrl = ""
        root.pageAheadUrl = ""
        root.sandboxImageInFlight = SandboxImg.createSafeMap()
        if (!root.sandboxImageRegistry) return 0
        return SandboxImg.releaseAllSandboxImages(root.sandboxImageRegistry, function (urlToFree) {
            var api = root.sandboxImagesApi()
            if (api) {
                try { api.release(urlToFree) } catch (e) {}
            }
        })
    }

    function clearReaderPdfUrl() {
        var prev = root.activeReaderSandboxUrl
        root.activeReaderSandboxUrl = ""
        root.readingPdfUrl = ""
        if (prev)
            root.releaseSandboxImageUrl(prev)
    }

    function noImage(reason) {
        return { ok: false, source: "", code: "error", reason: reason }
    }

    // One request for the picture `key`, shared by everyone who asks while it
    // runs. Null when there is nothing to do: the picture is here already
    // (onDone has it), or a request is on its way. Every onDone that gets a
    // picture holds one use of it. The caller must end the request with
    // deliver(), or with take(), which hands back who asked.
    function imageRequest(key, onDone) {
        var reg = root.ensureSandboxRegistry()
        var asked = typeof onDone === "function" ? [onDone] : []
        function cached() {
            var url = SandboxImg.lookupCachedSandboxImage(reg, key)
            return url ? { ok: true, source: url, code: "ok", reason: "" } : null
        }
        function waiting() {
            return SandboxImg.safeMapGet(root.sandboxImageInFlight, key) || asked
        }
        function take() {
            var list = waiting()
            SandboxImg.safeMapDelete(root.sandboxImageInFlight, key)
            return list
        }
        function deliver(result) {
            var list = take()
            var url = result && result.ok ? result.source : ""
            var i
            for (i = 0; url && i < list.length; i++)
                root.retainSandboxImageUrl(url)
            for (i = 0; i < list.length; i++) {
                try {
                    list[i](result)
                } catch (e) {
                    if (url) root.releaseSandboxImageUrl(url)
                }
            }
        }
        // The result for these picture bytes; `why` is the reason without them.
        function resolve(dataUrl, why) {
            var api = root.sandboxImagesApi()
            var hit = api ? cached() : null
            if (hit) return hit
            if (!api || !dataUrl || !waiting().length)
                return root.noImage(String(why || "cover unavailable"))
            var result = SandboxImg.resolveSandboxDataUrl(dataUrl, function (u) { return api.sourceFor(u) })
            if (result.ok && result.source)
                SandboxImg.registerSandboxImage(reg, key, result.source)
            return result
        }
        var here = cached()
        if (here) {
            if (asked.length) {
                root.retainSandboxImageUrl(here.source)
                onDone(here)
            }
            return null
        }
        var flight = SandboxImg.safeMapGet(root.sandboxImageInFlight, key)
        if (flight) {
            if (asked.length) flight.push(onDone)
            return null
        }
        SandboxImg.safeMapSet(root.sandboxImageInFlight, key, asked)
        return { take: take, deliver: deliver, resolve: resolve }
    }

    // A cover core drew is kept on disk, so its card still has it once the
    // book leaves Your Shelf. Core may have saved it already.
    function keepDrawnCover(cid, dataUrl, saved) {
        if (!library) return
        if (saved && typeof library.noteDrawnCoverSaved === "function")
            library.noteDrawnCoverSaved(cid)
        else if (typeof library.rememberDrawnCover === "function")
            library.rememberDrawnCover(cid, dataUrl)
    }

    function requestSandboxPage(cid, page, width, onDone) {
        cid = Catalog.cleanText(cid, 200)
        var n = Math.max(0, Math.floor(Number(page) || 0))
        var w = Math.max(400, Math.min(2400, Math.floor(Number(width) || 640)))
        if (!cid || !root.sandboxImagesApi()) {
            if (typeof onDone === "function") onDone(root.noImage("Could not draw this page."))
            return
        }
        var request = root.imageRequest(SandboxImg.pageCacheKey(cid, n, w), onDone)
        if (!request) return
        disk.renderPageDataUrl(cid, n, w, function (dataUrl, err) {
            if (dataUrl) root.benchStats.coverDataUrlBytes += dataUrl.length
            // Page 1 at card size is this book's cover: keep it on disk so the
            // card never needs this render again (restart, Remove, no Storage).
            if (dataUrl && n === 0 && w <= 800 && dataUrl.length <= 2000000)
                root.keepDrawnCover(cid, dataUrl, false)
            request.deliver(request.resolve(dataUrl, err || "Could not draw this page."))
        })
    }

    // A cover saved by library.rememberDrawnCover, read straight from disk.
    function requestDrawnCover(work, onDone) {
        var cid = Catalog.cleanText(work && work.cid, 200)
        var path = cid && library && typeof library.hasDrawnCover === "function" && library.hasDrawnCover(cid)
            ? library.drawnCoverPath(cid) : ""
        if (!path || !root.sandboxImagesApi() || !disk || typeof disk.readPicture !== "function") {
            if (typeof onDone === "function") onDone(root.noImage("no drawn cover"))
            return
        }
        // One read per file however many cards ask.
        var request = root.imageRequest("drawn:" + cid, onDone)
        if (!request) return
        disk.readPicture(path, function (dataUrl) {
            // A failed read is often core still starting, not a missing file:
            // keep the record and let the card use its other routes.
            // Old saves were full-size page renders; past 1.5 MB drawing the
            // cover again is cheaper than reading it at every start.
            if (dataUrl && dataUrl.length > 2048 * 1024) {
                if (typeof library.forgetDrawnCover === "function")
                    library.forgetDrawnCover(cid)
                dataUrl = ""
            }
            request.deliver(request.resolve(dataUrl, "no drawn cover"))
        })
    }

    // A cover the book file could not give (file not here, no picture in
    // it) is not asked for again for a while: each try is core work.
    property var shelfCoverMissUntil: ({})
    readonly property int shelfCoverMissMs: 300000

    // The file arrived: its cover can be read now.
    function forgetShelfCoverMiss(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        root.shelfCoverMissUntil["pdf:" + cid] = 0
        root.shelfCoverMissUntil["epub:" + cid] = 0
    }

    function requestShelfCover(work, kind, onDone) {
        var cid = Catalog.cleanText(work && work.cid, 200)
        var api = root.sandboxImagesApi()
        if (!cid || !api || (kind !== "pdf" && kind !== "epub")) {
            if (typeof onDone === "function")
                onDone(root.noImage("cover unavailable"))
            return
        }
        if (Number(root.shelfCoverMissUntil[kind + ":" + cid] || 0) > Date.now()) {
            if (typeof onDone === "function")
                onDone({ ok: false, source: "", code: "not_found", reason: "cover not in the file (tried lately)" })
            return
        }
        var reg = root.ensureSandboxRegistry()
        var cacheKey = root.coverCacheKey(cid, kind)
        if (SandboxImg.lookupCachedSandboxImage(reg, cacheKey)
                || SandboxImg.safeMapGet(root.sandboxImageInFlight, cacheKey)) {
            root.startShelfCover(cid, kind, onDone)
            return
        }
        var jobs = (root.coverJobs || []).slice()
        var i
        for (i = 0; i < jobs.length; i++) {
            if (jobs[i].cid === cid && jobs[i].kind === kind) {
                if (typeof onDone === "function")
                    jobs[i].waiters.push(onDone)
                return
            }
        }
        jobs.push({ cid: cid, kind: kind, work: work, waiters: typeof onDone === "function" ? [onDone] : [] })
        root.coverJobs = jobs
        root.pumpShelfCovers()
    }

    // PDF covers first. An EPUB cover is dug out of the book file by core,
    // which is slow and blocks core for everything else, so EPUBs wait until
    // no PDF cover is rendering or downloading (at most epubHoldMaxMs after
    // the shelf opens).
    function pdfCoversBusy() {
        var now = Date.now()
        if (!root.shelfOpenedAt) root.shelfOpenedAt = now
        if (now - root.shelfOpenedAt >= root.epubHoldMaxMs) return false
        if (now - root.shelfOpenedAt < root.epubHoldMinMs) return true
        if (root.pdfJobsActive > 0) return true
        var jobs = root.coverJobs || []
        for (var i = 0; i < jobs.length; i++) {
            if (jobs[i].kind === "pdf") return true
        }
        if (library && library.coverFetches) {
            for (var k in library.coverFetches) return true
        }
        return false
    }

    function pumpShelfCovers() {
        if (library && library.shareActive) return
        while (root.coverJobsActive < root.coverJobsMax && (root.coverJobs || []).length) {
            var jobs = root.coverJobs.slice()
            var pick = -1
            var i
            for (i = 0; i < jobs.length; i++) {
                if (jobs[i].kind === "pdf") { pick = i; break }
            }
            if (pick < 0) {
                if (root.pdfCoversBusy()) {
                    if (library && typeof library.afterMs === "function" && !root.epubRecheckArmed) {
                        root.epubRecheckArmed = true
                        library.afterMs(500, function () {
                            root.epubRecheckArmed = false
                            root.pumpShelfCovers()
                        })
                    }
                    return
                }
                pick = 0
            }
            var job = jobs.splice(pick, 1)[0]
            root.coverJobs = jobs
            root.runShelfCover(job)
        }
    }

    function runShelfCover(job) {
        root.coverJobsActive++
        if (job.kind === "pdf") root.pdfJobsActive++
        var settled = false
        function settle(res) {
            if (settled) return
            settled = true
            root.coverJobsActive = Math.max(0, root.coverJobsActive - 1)
            if (job.kind === "pdf") root.pdfJobsActive = Math.max(0, root.pdfJobsActive - 1)
            if (res && res.code === "not_found")
                root.shelfCoverMissUntil[job.kind + ":" + job.cid] = Date.now() + root.shelfCoverMissMs
            var i
            for (i = 0; i < job.waiters.length; i++) {
                try {
                    job.waiters[i](res)
                } catch (e) {}
            }
            Qt.callLater(root.pumpShelfCovers)
        }
        if (library && typeof library.afterMs === "function")
            library.afterMs(root.coverJobTimeoutMs, function () {
                settle({ ok: false, source: "", code: "timeout", reason: "cover timed out" })
            })
        function render() {
            if (settled) return
            root.startShelfCover(job.cid, job.kind, function (res) {
                if (settled) {
                    if (res && res.ok && res.source)
                        root.releaseSandboxImageUrl(res.source)
                    return
                }
                // startShelfCover retained the URL once; one retain per waiter.
                var ok = !!(res && res.ok && res.source)
                var i
                for (i = 1; ok && i < job.waiters.length; i++)
                    root.retainSandboxImageUrl(res.source)
                if (ok && !job.waiters.length)
                    root.releaseSandboxImageUrl(res.source)
                settle(res)
            })
        }
        if (library && typeof library.bindCoverSource === "function")
            library.bindCoverSource(job.work, render)
        else
            render()
    }

    function startShelfCover(cid, kind, onDone) {
        if (kind === "pdf")
            root.requestSandboxPdfCover(cid, onDone)
        else
            root.requestSandboxEpubCover(cid, onDone)
    }

    // The width a card decodes its cover at (Bookcase.coverDecodeSize).
    readonly property int coverDrawWidth: 276

    function coverCacheKey(cid, kind) {
        return kind === "pdf" ? SandboxImg.pdfCoverCacheKey(cid) : SandboxImg.epubCoverCacheKey(cid)
    }

    // Core's drawCover failed in a way the old route cannot fix either.
    function coverMissFinal(err) {
        err = String(err || "")
        return err.indexOf("No local copy") >= 0 || err.indexOf("No cover picture") >= 0
            || err.indexOf("Not a PDF or EPUB") >= 0 || err.indexOf("takes too long") >= 0
            || err.indexOf("Still drawing") >= 0
    }

    // Page 1 of a PDF at card size, drawn and saved on disk by core
    // (drawCover). An older core, or a failure the reader-page route might
    // not have, falls back to that route (requestSandboxPage).
    function requestSandboxPdfCover(cid, onDone) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || !root.sandboxImagesApi() || typeof disk.drawCover !== "function") {
            root.requestSandboxPage(cid, 0, 640, onDone)
            return
        }
        var request = root.imageRequest(SandboxImg.pdfCoverCacheKey(cid), onDone)
        if (!request) return
        var dest = (library && typeof library.drawnCoverPath === "function") ? library.drawnCoverPath(cid) : ""
        disk.drawCover(cid, root.coverDrawWidth, dest, function (cover, err) {
            if (!cover && root.coverMissFinal(err)) {
                request.deliver(root.noImage(String(err || "")))
                return
            }
            if (!cover) {
                // Hand the waiters to the reader-page route.
                request.take().forEach(function (asker) {
                    root.requestSandboxPage(cid, 0, 640, asker)
                })
                return
            }
            root.benchStats.coverDataUrlBytes += cover.dataUrl.length
            root.keepDrawnCover(cid, cover.dataUrl, cover.saved)
            request.deliver(request.resolve(cover.dataUrl))
        })
    }

    // The cover picture of one book, for a view that shows a single book (the
    // room's shelf screens): the same routes a bookcase card takes, in the
    // same order. done(url): "" when there is none. A url handed out is held
    // once; give it back with releaseSandboxImageUrl. held: only out of what this
    // machine holds already; nothing is fetched (coverHere).
    function coverFor(work, done, held) {
        if (typeof done !== "function") return
        if (!work || !work.cid || work.kind === "audiobook" || !root.sandboxImagesApi()) { done(""); return }
        var ext = Catalog.extensionOf(work.filename)
        function urlOf(res) { return res && res.ok && res.source ? String(res.source) : "" }
        function fromCatalog() {
            if (Catalog.cleanText(work.cover, 200) || Catalog.cleanInlineCover(work.coverPng))
                root.requestCatalogCover(work, function (res) { done(urlOf(res)) }, held)
            else done("")
        }
        function fromFile() {
            var here = library && ((typeof library.isMine === "function" && library.isMine(work))
                || (typeof library.destLooksReady === "function" && library.destLooksReady(work))
                // An EPUB whose place on disk is known: the bookcase's cards try that file too.
                || (ext === "epub" && typeof library.destKnownPath === "function"
                    && String(library.destKnownPath(work) || "").charAt(0) === "/"))
            if ((ext === "pdf" || ext === "epub") && here)
                root.requestShelfCover(work, ext, function (res) { var u = urlOf(res); if (u) done(u); else fromCatalog() })
            else fromCatalog()
        }
        if (library && typeof library.hasDrawnCover === "function" && library.hasDrawnCover(work.cid))
            root.requestDrawnCover(work, function (res) { var u = urlOf(res); if (u) done(u); else fromFile() })
        else fromFile()
    }

    // How a book on this machine begins, for the room's look inside: done(text), "" when it has no lines to
    // show. A file that is not a shelf's book yet is read by its path, under a name of its own.
    property int lookGen: 0
    function howItBegins(work, path, done) {
        var gen = ++lookGen, ext = Catalog.extensionOf(path || work.filename)
        var cid = path ? "look-inside" : work.cid
        function answer(blocks) { if (gen === lookGen) done(Catalog.beginningOf(blocks, 900)) }
        function readIt(file) {
            if (gen !== lookGen) return
            if (ext === "epub") disk.epubChapters(cid, 0, 8, function (data) {
                answer((data && data.chapters || []).reduce(function (all, c) { return all.concat(c.blocks || []) }, []))
            })
            else if (ext === "pdf") disk.pdfText(cid, function (data) { answer(data && data.blocks) })
            else if (Catalog.isText("x." + ext) && file) disk.readPiece(file, 0, 6000, function (raw) {
                answer(Catalog.utf8decode(raw).replace(/\ufffd+$/, "").split(/\r?\n\s*\r?\n/).map(function (t) { return { text: t.replace(/</g, "&lt;") } }))
            })
            else answer([])
        }
        if (path) disk.rememberSource(cid, path, function () { readIt(path) })
        else readIt(library.destKnownPath(work))
    }

    // For the room's shelves: looking along them asks nobody for anything.
    function coverHere(work, done) { root.coverFor(work, done, true) }

    // The bookcases' cards fetch and draw the covers this machine lacks. In the
    // room there are no cards. The covers of your own books are drawn here, one at a
    // time, each once, leaving the core free in between; those of others come in packs.
    property var roomCoverSeen: ({})
    readonly property var roomCoverList: roomOpen ? shownMine : []
    onRoomCoverListChanged: if (roomCoverList.length) roomCovers.start()
    Timer {
        id: roomCovers
        interval: 1500
        repeat: true
        onTriggered: {
            if (!library || library.storageState !== "running") return
            if (!root.fillNextCover()) stop()
        }
    }
    // The switch in the room and the one in the Dashboard are the same.
    Connections {
        target: room3d.item
        ignoreUnknownSignals: true
        function onPrivacyChanged() { library.setPrivacy(room3d.item.privacy) }
    }
    Connections {
        target: library
        function onPrivacyChanged() {
            if (room3d.item) room3d.item.privacy = library.privacy
            if (library.privacy) return
            root.roomCoverSeen = ({})
            if (root.roomCoverList.length) roomCovers.start()
        }
    }
    function fillNextCover() {
        var work = roomCoverList.find(function (w) {
            return w && w.cid && w.kind !== "audiobook" && !root.roomCoverSeen[w.cid]
                && !(library.hasDrawnCover(w.cid) && !w.cover)
        })
        if (!work) return false
        root.roomCoverSeen[work.cid] = true
        if (Catalog.cleanText(work.cover, 200))
            library.fetchCatalogCover(work.cover, function () {})
        else root.drawRoomCover(work)
        return true
    }
    // Drawing a cover also saves it: the room then shows it from disk.
    function drawRoomCover(work) {
        root.coverFor(work, function (url) {
            if (url) root.releaseSandboxImageUrl(url)
        })
    }

    function requestCatalogCover(work, onDone, held) {
        var coverCid = Catalog.cleanText(work && work.cover, 200)
        var inlinePng = Catalog.cleanInlineCover(work && work.coverPng)
        // Some sharers attach an all-white thumbnail. A title card reads
        // better than a white page.
        if (inlinePng && Catalog.inlineCoverLooksBlank(inlinePng)) inlinePng = ""
        var api = root.sandboxImagesApi()
        if ((!coverCid && !inlinePng) || !api) {
            if (typeof onDone === "function")
                onDone(root.noImage("cover unavailable"))
            return
        }
        var reg = root.ensureSandboxRegistry()
        function resolveInline(images) {
            if (!inlinePng || !images) return null
            var inlineKey = Catalog.inlineCoverKey(inlinePng)
            var inlineHit = SandboxImg.lookupCachedSandboxImage(reg, inlineKey)
            if (inlineHit)
                return { ok: true, source: inlineHit, code: "ok", reason: "", small: true }
            var dataUrl = Catalog.inlineCoverDataUrl(inlinePng)
            var inlineRes = SandboxImg.resolveSandboxDataUrl(dataUrl, function (u) {
                return images.sourceFor(u)
            })
            console.log("parallel-shelf: inline cover \"" + Catalog.cleanText(work && work.title, 60)
                + "\" " + Catalog.inlineCoverInfo(inlinePng)
                + " -> " + (inlineRes.ok ? "ok" : ("failed " + (inlineRes.reason || inlineRes.code || ""))))
            if (inlineRes.ok && inlineRes.source) {
                SandboxImg.registerSandboxImage(reg, inlineKey, inlineRes.source)
                return { ok: true, source: inlineRes.source, code: "ok", reason: "", small: true }
            }
            return null
        }
        // Inline thumbnails must not skip fetchCatalogCover when work.cover
        // is set. Use them only when there is no CID, or after that fetch fails.
        if (!coverCid || !library || typeof library.fetchCatalogCover !== "function") {
            var inline = resolveInline(api)
            if (inline) root.retainSandboxImageUrl(inline.source)
            if (typeof onDone === "function") onDone(inline || root.noImage("cover unavailable"))
            return
        }
        var request = root.imageRequest((held ? "held:" : "cover:") + coverCid, onDone)
        if (!request) return
        function finish(dataUrl) {
            var result = request.resolve(dataUrl)
            request.deliver(result.ok ? result : resolveInline(root.sandboxImagesApi() || api) || root.noImage("cover unavailable"))
        }
        function read(path) {
            if (path && disk && typeof disk.readPicture === "function") disk.readPicture(path, finish)
            else finish("")
        }
        if (held) library.heldCover(coverCid, read)
        else library.fetchCatalogCover(coverCid, read)
    }

    function requestSandboxEpubCover(cid, onDone) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || !root.sandboxImagesApi()) {
            if (typeof onDone === "function") onDone(root.noImage("cover unavailable"))
            return
        }
        var request = root.imageRequest(SandboxImg.epubCoverCacheKey(cid), onDone)
        if (!request) return

        // A book removed from Your Shelf loses its hold record, so core no
        // longer finds the EPUB by CID even though the downloaded copy is
        // still here. Point core at that copy once, then ask again.
        function relinkDownloaded(then) {
            var work = library && typeof library.workByCid === "function" ? library.workByCid(cid) : null
            var path = work && typeof library.destKnownPath === "function" ? String(library.destKnownPath(work) || "") : ""
            if (!path || path.charAt(0) !== "/" || typeof disk.caller !== "function") {
                then(false)
                return
            }
            disk.caller("parallel_shelf_core", "writeHold", [cid, path], function (r) {
                then(!!(r && r.ok))
            }, 15000)
        }
        var relinked = false
        function onInfo(info, err) {
            if (!(info && info.coverDataUrl) && !relinked) {
                relinked = true
                relinkDownloaded(function (ok) {
                    if (ok) askCore(onInfo)
                    else onInfo(info, err)
                })
                return
            }
            var dataUrl = (info && typeof info.coverDataUrl === "string") ? info.coverDataUrl : ""
            var result = request.resolve(dataUrl, err)
            if (dataUrl && result.ok) root.keepDrawnCover(cid, dataUrl, info.coverSaved)
            // Not asked for again for a while (shelfCoverMissUntil).
            if (!dataUrl && !result.ok) result.code = "not_found"
            request.deliver(result)
        }
        // Only the cover picture, saved by core (drawCover); an older core
        // or another failure falls back to reading the whole book (epubInfo).
        function askCore(then) {
            if (typeof disk.drawCover !== "function") {
                disk.epubInfo(cid, then)
                return
            }
            var dest = (library && typeof library.drawnCoverPath === "function") ? library.drawnCoverPath(cid) : ""
            disk.drawCover(cid, root.coverDrawWidth, dest, function (cover, err) {
                if (cover) {
                    root.benchStats.coverDataUrlBytes += cover.dataUrl.length
                    then({ coverDataUrl: cover.dataUrl, coverSaved: !!cover.saved }, "")
                    return
                }
                if (String(err || "").indexOf("No local copy") >= 0
                        || String(err || "").indexOf("No cover picture") >= 0) {
                    then(null, err)
                    return
                }
                disk.epubInfo(cid, then)
            })
        }
        askCore(onInfo)
    }

    Component.onCompleted: {
        if (!root.logosHost) {
            try { root.logosHost = logos } catch (e) {}
        }
        if (library && typeof library.savedTextFontSize === "function")
            root.textFontSize = library.savedTextFontSize()
        root.dashClickReadyAt = Date.now() + 5000
    }

    Component.onDestruction: {
        root.readingPdfUrl = ""
        root.releaseAllSandboxImages()
    }

    // Up/Down arrow keys scroll: the Dashboard when it is open, otherwise
    // the shelf under the pointer (Your Shelf if neither). The reader takes
    // its own arrow keys while a book is open.
    Keys.onPressed: function (event) {
        if (event.key !== Qt.Key_Up && event.key !== Qt.Key_Down)
            return
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return
        if (reading || editingWork || stoppingWork || choosingWork || offersVoice)
            return
        var dir = event.key === Qt.Key_Down ? 1 : -1
        if (dashboardOpen) {
            dashboardPanel.scrollByKey(dir)
        } else {
            var target = rightCase.pointerInside ? rightCase : leftCase
            target.scrollByKey(dir)
        }
        event.accepted = true
    }

    Keys.onEscapePressed: {
        if (editingWork) {
            closeEdit()
        } else if (stoppingWork) {
            if (!library.stoppingShare) closeStopSharing()
        } else if (choosingWork) {
            closeDownload()
        } else if (offersVoice) {
            library.answerVoice(false)
        } else if (reading) {
            if (reader.confirmingRemoveKept) {
                reader.confirmingRemoveKept = false
                reader.focusReader()
            } else if (reader.chaptersOpen) {
                reader.chaptersOpen = false
                reader.focusReader()
            } else if (reader.fullScreen) {
                reader.fullScreen = false
                reader.focusReader()
            } else {
                closeReader()
            }
        } else if (dashboardOpen) {
            // The dashboard is a screen like the room's own, and those close on Esc.
            setDashboardOpen(false)
        } else if (saveBrowse.picking) {
            saveBrowse.close()
            saving = null
        } else if (adding && upload.picking) {
            if (upload.picker) upload.picker.close()
        } else if (adding && !library.formSharing && !library.fetchingChain) adding = false
    }

    // Basecamp PluginLoader used to call this. ui_qml Mac 0.3.2 delivers
    // Storage events on logos.moduleEventReceived instead. Share does not
    // need them (callVia answers). Open does.
    function onModuleEvent(moduleName, eventName, data) {
        library.handleEvent(moduleName, eventName, data)
    }

    Connections {
        target: root.logosHost
        ignoreUnknownSignals: true
        function onModuleEventReceived(moduleName, eventName, data) {
            library.handleEvent(moduleName, eventName, data)
        }
    }

    function pathFor(name) {
        return Catalog.viewPngPath(name, Qt.resolvedUrl(String(name || "")))
    }

    function paintCover(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || !disk)
            return
        if (root.hasSandboxImagesApi()) {
            root.refreshCardCover(cid)
            return
        }
        if (typeof disk.renderPage !== "function")
            return
        var key = Catalog.holdName(cid)
        if (key)
            console.log("parallel-shelf: cover wanted " + key)
        disk.renderPage(cid, 0, 640, function () {}, { pathFor: root.pathFor })
    }

    function setShelfView(mode) {
        var next = Catalog.normalizeShelfView(mode)
        if (library && typeof library.setSavedShelfView === "function")
            library.setSavedShelfView(next)
        if (root.shelfView !== next) {
            root.shelfView = next
            if (next === "covers")
                root.paintAllCovers()
        }
    }

    // Books already on the shelf at the last refresh. Their cards look for
    // their own covers (when built, on their retry timers, and when a cover
    // source arrives), so a refresh paints only books that are new since.
    property var paintedCids: new Map()
    function paintAllCovers() {
        var seen = new Map()
        // Locals: reading a QML property in a 10,000-book loop costs.
        var list = library.works || []
        var painted = root.paintedCids
        var shownCovers = root.coverShown || {}
        var i
        for (i = 0; i < list.length; i++) {
            var w = list[i]
            if (!w || !w.cid) continue
            var cid = String(w.cid)          // shelf cids are already clean
            seen.set(cid, true)
            if (painted.has(cid))
                continue
            if (shownCovers[cid])
                continue
            var ext = Catalog.extensionOf(w.filename)
            if (ext === "pdf" || (ext === "epub" && root.hasSandboxImagesApi()))
                root.paintCover(w.cid)
        }
        root.paintedCids = seen
    }

    function isOwn(work) {
        return !!(library && library.isMine(work))
    }

    function isKept(work) {
        return !!(library && library.isKept(work))
    }

    function sameWorkItem(a, b) {
        return Catalog.sameCard(a, b)
    }

    function sameWorkList(a, b) {
        if (a === b) return true
        if (!a || !b || a.length !== b.length) return false
        var i
        for (i = 0; i < a.length; i++) {
            if (!root.sameWorkItem(a[i], b[i])) return false
        }
        return true
    }

    function cachedCoverUrlsForWork(work) {
        var urls = []
        var seen = {}
        function add(u) {
            u = String(u || "")
            if (!u || seen[u]) return
            seen[u] = true
            urls.push(u)
        }
        if (!work || !work.cid || work.kind === "audiobook") return urls
        if (!root.sandboxImageRegistry || !root.hasSandboxImagesApi()) return urls
        var cid = Catalog.cleanText(work.cid, 200)
        if (!cid) return urls
        var ext = Catalog.extensionOf(work.filename)
        var key = ""
        if (ext === "pdf") key = SandboxImg.pdfCoverCacheKey(cid)
        else if (ext === "epub") key = SandboxImg.epubCoverCacheKey(cid)
        if (key)
            add(SandboxImg.lookupCachedSandboxImage(root.sandboxImageRegistry, key))
        // Page 1 as the reader drew it (older covers were that page).
        if (ext === "pdf")
            add(SandboxImg.lookupCachedSandboxImage(root.sandboxImageRegistry, SandboxImg.pageCacheKey(cid, 0, 640)))
        add(SandboxImg.lookupCachedSandboxImage(root.sandboxImageRegistry, "drawn:" + cid))
        var coverCid = Catalog.cleanText(work.cover, 200)
        if (coverCid)
            add(SandboxImg.lookupCachedSandboxImage(root.sandboxImageRegistry, "cover:" + coverCid))
        var inlinePng = Catalog.cleanInlineCover(work.coverPng)
        if (inlinePng && Catalog.inlineCoverLooksBlank(inlinePng)) inlinePng = ""
        if (inlinePng)
            add(SandboxImg.lookupCachedSandboxImage(root.sandboxImageRegistry,
                Catalog.inlineCoverKey(inlinePng)))
        return urls
    }

    // The first cached cover picture for a book, or "" (the spine tooltip).
    function cachedCoverUrlForWork(work) {
        var urls = root.cachedCoverUrlsForWork(work)
        return urls.length ? urls[0] : ""
    }

    // A card stays invisible until its cover picture has arrived. Do not
    // rebuild the shelf model here: that remounts every card and the covers
    // that already loaded flash off. The delegate already binds opacity to
    // coverShown / Image.Ready.
    function noteCoverReady(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || root.coverShown[cid]) return
        // Read imperatively only (paintAllCovers); no binding needs a notify.
        root.coverShown[cid] = true
    }

    // Lists arrive from many people, covers land, files get checked: each
    // used to rebuild both shelves on the spot. Changes now gather for a
    // moment and the shelves rebuild once. The first build is immediate.
    property int refreshCount: 0
    Timer {
        id: refreshSoon
        interval: 150
        onTriggered: root.refreshNow()
    }

    // A change shows at once; more changes within refreshSoon.interval of it
    // are merged into one rebuild at the end (catalog bursts on big shelves).
    property double lastRefreshAt: 0
    function refresh() {
        if (!refreshSoon.running && Date.now() - root.lastRefreshAt >= refreshSoon.interval) {
            root.refreshNow()
            return
        }
        if (!refreshSoon.running) refreshSoon.start()
    }

    function refreshNow() {
        root.refreshCount++
        refreshSoon.stop()
        var t0 = Date.now()
        root.lastRefreshAt = t0
        root.refreshBody()
        var took = Date.now() - t0
        root.benchStats.refreshes++
        root.benchStats.lastRefreshMs = took
        if (took > root.benchStats.maxRefreshMs) root.benchStats.maxRefreshMs = took
        if (took >= 100)
            console.log("parallel-shelf: shelf rebuild " + took + "ms for "
                + (library.works || []).length + " books")
    }

    property var bigTestWorks: []

    // Made-up Parallel books for the local scale test (see saved.bigShelfTest).
    // Two in three borrow a real book's thumbnail; the rest have no cover, so
    // the file checks for cover-less books are exercised too.
    function bigShelfTestWorks(real) {
        var n = typeof library.bigShelfTestCount === "function" ? library.bigShelfTestCount() : 0
        if (!(n > 0)) return []
        if (root.bigTestWorks.length === n) return root.bigTestWorks
        var thumbs = []
        for (var r = 0; r < (real || []).length; r++) {
            var inl = Catalog.cleanInlineCover(real[r].coverPng)
            if (inl && !Catalog.inlineCoverLooksBlank(inl)) thumbs.push(real[r].coverPng)
        }
        var out = []
        for (var i = 0; i < n; i++) {
            out.push({
                cid: "zBigShelfTest" + String(100000 + i),
                title: "Scale test book " + (i + 1),
                author: "Test author " + (i % 97),
                filename: "scale-test-" + i + ".pdf",
                size: 100000 + i,
                addedAt: 1790000000000 + i,
                publisher: "scale-test",
                coverPng: (i % 3 !== 2 && thumbs.length) ? thumbs[i % thumbs.length] : ""
            })
        }
        root.bigTestWorks = out
        console.log("parallel-shelf: scale test with " + n + " made-up books")
        return out
    }

    function refreshBody() {
        var listedWorks = Catalog.filterWithdrawn(library.works, library.savedWithdrawn)
        listedWorks = listedWorks.concat(root.bigShelfTestWorks(listedWorks))
        // Every listed book is shown. One with no cover source shows its title
        // card; once on screen it can get its cover from the file (the card's
        // last-resort fetch). Hiding it (0.3.9) hid real books for good.
        if (typeof library.checkCoverFiles === "function")
            library.checkCoverFiles(listedWorks)
        // Titles and authors edited here, without a sort: the shelf is sorted
        // once below (uniqueCards), after own and kept books are known.
        var visibleWorks = (typeof library.overridesMap === "function")
            ? Catalog.applyOverridesParsed(listedWorks, library.overridesMap())
            : library.displayWorks(listedWorks)
        var ownMine = []
        var keptMine = []
        var others = []
        var i
        var view = (typeof library.ownershipView === "function") ? library.ownershipView() : null
        var q = query
        for (i = 0; i < visibleWorks.length; i++) {
            var w = visibleWorks[i]
            if (!Catalog.matches(w, q))
                continue
            if (view ? view.isMine(w) : root.isOwn(w)) {
                if (w.kept) {
                    var ownCopy = Object.assign({}, w)
                    delete ownCopy.kept
                    ownMine.push(ownCopy)
                } else {
                    ownMine.push(w)
                }
            } else if (view ? view.isKept(w) : root.isKept(w)) {
                var keptCopy = Object.assign({}, w)
                keptCopy.kept = true
                keptMine.push(keptCopy)
            } else {
                others.push(w)
            }
        }
        // Own books always win over kept books for the same CID, and a book
        // you shared or kept that also comes back from catalog history stands
        // on Your Shelf only.
        var mine = ownMine.concat(keptMine)
        var mineCids = {}
        for (i = 0; i < mine.length; i++)
            if (mine[i] && mine[i].cid) mineCids[String(mine[i].cid)] = true
        others = others.filter(function (o) { return !(o && o.cid && mineCids[String(o.cid)]) })
        // Cards on Your Shelf count as held here (own or kept), so a Parallel
        // copy of the same book (same title, or same file under an old CID)
        // stays off Parallel Shelf.
        function heldHere(w) {
            return !!(w && w.cid && mineCids[String(w.cid)])
        }
        var combined = Catalog.uniqueCards(Catalog.dropSameFile(mine.concat(others), heldHere, library.sharerOf), heldHere)
        var nextMine = []
        var nextOthers = []
        for (i = 0; i < combined.length; i++) {
            var card = combined[i]
            var cardCid = card && card.cid ? String(card.cid) : ""
            if (cardCid && mineCids[cardCid]) nextMine.push(card)
            else nextOthers.push(card)
        }
        // EPUBs stand after the PDFs (each group keeps its order): their
        // covers come last, so the first rows fill in quickly.
        nextMine = Catalog.freezeWorkList(shownMine, Catalog.epubsLast(nextMine))
        nextOthers = Catalog.freezeWorkList(shownOthers, Catalog.epubsLast(nextOthers))
        var nextShown = nextMine.concat(nextOthers)
        var mineChanged = !root.sameWorkList(shownMine, nextMine)
        var othersChanged = !root.sameWorkList(shownOthers, nextOthers)

        // Shelf cids are already clean (merge cleaned them).
        var survivingCids = {}
        for (i = 0; i < nextMine.length; i++) {
            if (nextMine[i] && nextMine[i].cid)
                survivingCids[String(nextMine[i].cid)] = true
        }
        for (i = 0; i < nextOthers.length; i++) {
            if (nextOthers[i] && nextOthers[i].cid)
                survivingCids[String(nextOthers[i].cid)] = true
        }

        // Release any prior temporary cover pins for cards no longer shown.
        var keptPins = []
        var pinnedUrlSet = {}
        var priorPins = root._refreshPinnedCovers || []
        for (i = 0; i < priorPins.length; i++) {
            var pin = priorPins[i]
            if (!pin || !pin.url) continue
            if (pin.cid && survivingCids[pin.cid]) {
                keptPins.push(pin)
                pinnedUrlSet[pin.url] = true
            } else {
                root.releaseSandboxImageUrl(pin.url)
            }
        }

        // Pin cached cover URLs for surviving cards across a GridView model
        // reset so delegate teardown cannot drop refcount to 0 and evict a
        // cached sandbox URL before the replacement delegate mounts.
        if ((mineChanged || othersChanged) && root.hasSandboxImagesApi() && root.sandboxImageRegistry) {
            var resetting = []
            if (mineChanged) resetting = resetting.concat(nextMine)
            if (othersChanged) resetting = resetting.concat(nextOthers)
            for (i = 0; i < resetting.length; i++) {
                var rw = resetting[i]
                var pinned = root.cachedCoverUrlsForWork(rw)
                var p
                for (p = 0; p < pinned.length; p++) {
                    var url = pinned[p]
                    if (url && !pinnedUrlSet[url]) {
                        root.retainSandboxImageUrl(url)
                        pinnedUrlSet[url] = true
                        keptPins.push({ cid: Catalog.cleanText(rw.cid, 200), url: url })
                    }
                }
            }
        }
        root._refreshPinnedCovers = keptPins
        if (keptPins.length === 0)
            refreshPinRelease.stop()
        else if (mineChanged || othersChanged || !refreshPinRelease.running)
            refreshPinRelease.restart()

        if (mineChanged)
            shownMine = nextMine
        if (othersChanged)
            shownOthers = nextOthers
        if (mineChanged || othersChanged || !root.sameWorkList(shown, nextShown))
            shown = nextShown
        if (mineChanged || othersChanged) library.reach.books = nextMine.concat(nextOthers)
        if (!library.reach.inView) library.reach.inView = function () { return leftCase.cidsInView().concat(rightCase.cidsInView()) }
        // The dashboard lists the two shelves and the hidden cards: rebuild
        // it only while it is open (opening it does it too), when one of them
        // (or an edited title) changed, and once at the end when many books
        // are stopped.
        var dashInputs = [shownMine, shownOthers,
                          typeof library.hiddenCardsText === "function" ? library.hiddenCardsText() : "",
                          library.overridesRev]
        var lastInputs = root._dashInputs
        if (root.dashboardOpen && !library.stopTotal
                && (!lastInputs || lastInputs[0] !== dashInputs[0] || lastInputs[1] !== dashInputs[1]
                    || lastInputs[2] !== dashInputs[2] || lastInputs[3] !== dashInputs[3])) {
            root._dashInputs = dashInputs
            root.rebuildDashboard()
        }
        if (root.shelfView !== "spines")
            root.paintAllCovers()
    }

    property var _dashInputs: null

    // overrides: library.overridesMap(), read once by rebuildDashboard.
    function dashRowFor(work, state, canStop, overrides) {
        var shownWork = overrides
            ? (Catalog.applyOverrideParsed(work, overrides) || work)
            : ((library && typeof library.displayWork === "function")
               ? (library.displayWork(work) || work) : work)
        return {
            cid: shownWork && shownWork.cid ? String(shownWork.cid) : "",
            title: shownWork && shownWork.title ? String(shownWork.title) : "",
            author: shownWork && shownWork.author ? String(shownWork.author) : "",
            state: state,
            kept: !!(shownWork && shownWork.kept),
            canStop: !!canStop,
            work: shownWork
        }
    }

    function sameDashList(a, b) {
        if (a === b) return true
        if (!a || !b || a.length !== b.length) return false
        var i
        for (i = 0; i < a.length; i++) {
            if (!a[i] || !b[i]) return false
            if (String(a[i].cid || "") !== String(b[i].cid || "")) return false
            if (String(a[i].title || "") !== String(b[i].title || "")) return false
            if (String(a[i].author || "") !== String(b[i].author || "")) return false
            if (String(a[i].state || "") !== String(b[i].state || "")) return false
            if (!!a[i].kept !== !!b[i].kept) return false
            if (!!a[i].canStop !== !!b[i].canStop) return false
        }
        return true
    }

    function rebuildDashboard() {
        var yours = []
        var others = []
        var seen = {}
        var i
        var view = (library && typeof library.ownershipView === "function") ? library.ownershipView() : null
        var overrides = (library && typeof library.overridesMap === "function") ? library.overridesMap() : null
        var quiet = library ? library.privateCids() : []        // downloaded privately: this computer does not share them
        var mine = shownMine || []
        for (i = 0; i < mine.length; i++) {
            var w = mine[i]
            if (!w || !w.cid) continue
            var cid = String(w.cid)
            seen[cid] = true
            var held = view ? (view.isMine(w) || view.isKept(w)) : (root.isOwn(w) || root.isKept(w))
            if (held)
                yours.push(root.dashRowFor(w, root.isOwn(w) || quiet.indexOf(cid) < 0 ? "sharing" : "not shared", true, overrides))
            else
                yours.push(root.dashRowFor(w, "Living on Parallel Shelf", false, overrides))
        }
        var hidden = (library && typeof library.hiddenCardList === "function")
            ? library.hiddenCardList() : []
        for (i = 0; i < hidden.length; i++) {
            var h = hidden[i]
            if (!h || !h.cid || seen[String(h.cid)]) continue
            seen[String(h.cid)] = true
            yours.push(root.dashRowFor(h, "hidden here", false, overrides))
        }
        var para = shownOthers || []
        for (i = 0; i < para.length; i++) {
            var o = para[i]
            if (!o || !o.cid || seen[String(o.cid)]) continue
            others.push(root.dashRowFor(o, "Living on Parallel Shelf", false, overrides))
        }
        if (!root.sameDashList(dashYours, yours))
            dashYours = yours
        if (!root.sameDashList(dashOthers, others))
            dashOthers = others
    }

    function networkLine() {
        var words = { starting: "starting", running: "running", down: "not running" }
        var prefix = root.narrow ? "" : "Logos "
        var del = prefix + "Delivery: " + words[library.deliveryState]
        // Only words a reader understands. The network id and any raw
        // status token (an enum name, or an error such as "nosuchmethod")
        // belong in the Dashboard log, not in the always-on status line.
        if (library.deliveryConnection) {
            var conn = root.connectionWords(library.deliveryConnection)
            if (conn) del += " · " + conn
        } else if (library.historyWaitingConnected) {
            del += " · waiting for peers"
        }
        return prefix + "Storage: " + words[library.storageState] + " · " + del
    }

    function connectionWords(state) {
        // "Connected" adds nothing to "running"; unknown values are dropped.
        if (state === "PartiallyConnected") return "few peers"
        if (state === "Disconnected") return "no peers"
        return ""
    }

    function mineEmptyLine() {
        if (root.query) return "Nothing of yours matches that search."
        if (library.storageState === "down")
            return "Logos Storage is not running, so you cannot add a book yet. Check it is installed in Basecamp, then Retry."
        if (library.storageState === "starting") return "Starting Logos Storage…"
        return "Books you share or keep stand here. Everyone with Parallel Shelf can open what you share."
    }

    /// Your Shelf's own way forward while it is empty and Storage is up.
    function mineEmptyAction() {
        if (root.query || root.shownMine.length > 0) return ""
        return library.storageState === "running" ? "Add a book" : ""
    }

    function openAdd() {
        upload.note = ""
        upload.incomingNote = ""
        root.addingFromSearch = false
        root.adding = true
    }

    function openGutenberg() {
        if (root.adding && (library.formSharing || library.fetchingChain)) return
        root.openAdd()
        root.addingFromSearch = true
        upload.openFreeBooks()
    }

    // The room's computer fetched a file itself (Library.startFreeBookFetch) and lets it go again.
    function dropFetched() {
        library.discardFetchedForAdd()
        upload.reset()
    }

    function othersEmptyLine() {
        if (root.query) return "Nothing from others matches that search."
        if (library.deliveryState === "starting" || root.othersSyncing()) return "Looking for books from others…"
        if (library.deliveryState === "down") return "Logos Delivery is not running, so no books from others can arrive."
        if (library.onOtherNetwork) return root.otherNetworkLine
        if (library.reconnectNeeded) return "Could not load books from others."
        return "No books from others yet."
    }

    readonly property string otherNetworkLine: "Basecamp is on another network, so books on the Shelf's own network cannot arrive. Quit Basecamp and open Parallel Shelf first."

    // Parallel Shelf shows last session's books at once. Until the Store has
    // answered in this one, say what new books are still waiting for.
    function othersNote() {
        if (library && library.onOtherNetwork && library.deliveryState === "running") return root.otherNetworkLine
        if (!library || library.historyAnswered) return ""
        if (library.deliveryState === "down")
            return "Delivery is not running. Showing last time's books. Tap to retry."
        if (library.reconnectNeeded && library.deliveryState !== "starting")
            return "Could not get new books. Showing last time's. Tap to retry."
        if (!library.deliveryConnected)
            return "Waiting for Delivery… Showing last time's books."
        return "Delivery is connected. Getting new books…"
    }

    function retryShelf() {
        if (library && typeof library.reconnectNow === "function")
            library.reconnectNow(true)
    }

    // Lists keep arriving for a while after the first Store answer; the
    // bay stays "looking" through that instead of flashing "no books".
    property bool othersWarmup: true
    Timer {
        running: library && (library.historyAnswered || library.reconnectNeeded) && root.othersWarmup
        interval: 12000
        onTriggered: root.othersWarmup = false
    }
    Timer {
        // Never spin forever.
        running: root.othersWarmup
        interval: 45000
        onTriggered: root.othersWarmup = false
    }

    function othersSyncing() {
        if (!library)
            return false
        if (library.deliveryState === "starting")
            return true
        if (library.deliveryState === "down")
            return false
        if (root.othersWarmup && !library.reconnectNeeded && !library.onOtherNetwork && (root.shownOthers || []).length === 0)
            return true
        var j = library.job
        if (j && j.kind === "catalog")
            return true
        var q = library.queue
        if (!q || !q.length)
            return false
        var i
        for (i = 0; i < q.length; i++) {
            if (q[i] && q[i].kind === "catalog")
                return true
        }
        return false
    }

    function bookCountLine() {
        var count = (root.shownMine || []).length + (root.shownOthers || []).length
        return count + (count === 1 ? " book" : " books")
    }

    // Says what the marks on the books add up to, while the switch "Available" is on.
    function reachLine() {
        if (!library.showReach) return ""
        var n = library.reach.counts
        var parts = []
        if (n.here) parts.push(Lang.t(n.here + " on your computer"))
        parts.push(Lang.t(n.yes + " available"))
        if (n.no) parts.push(Lang.t(n.no + " not available"))
        if (n.maybe) parts.push(Lang.t(n.maybe + " not found yet"))
        if (n.unknown && !root.narrow) parts.push(Lang.t(n.unknown + (library.reach.looking ? " being checked" : " not known")))
        return parts.join(root.narrow ? " · " : "  ·  ")
    }

    property int paintGen: 0
    property int paintTimeoutMs: 30000
    // Scrolling PDF reader: true once core has a file to draw this book's
    // pages from (a book that came from memory is saved to a hold first).
    property bool readerSourceReady: false

    // Someone else's book that is still "Opening…" after a while: say why it
    // may be slow (Storage keeps looking for up to 30 s before it gives up).
    property int openSlowHintMs: 8000
    readonly property string openSlowNote: "Opening… still looking for this book. The person who shared it may be offline right now."
    Timer {
        id: openSlowHint
        property var work: null
        interval: root.openSlowHintMs
        repeat: false
        onTriggered: {
            var w = openSlowHint.work
            if (!w || !root.isOpen(root.reading, w) || root.isOwn(w))
                return
            // A private download says what the mixnet is doing instead.
            if (library.privateFetches[w.cid] || library.isPrivate(w.cid))
                return
            if (root.readingNote !== "Opening…" || (Number(library.fetchProgress) || 0) > 0)
                return
            root.readingNote = root.openSlowNote
        }
    }

    function readerScrolls() {
        return !!(reader && reader.scrollPdf)
    }

    // The file core draws from: the saved hold first (written from bytes
    // that were checked), then the download, then the book's own source file.
    function readerPaintPath(work) {
        var hold = (library && typeof library.cardHold === "function") ? (library.cardHold(work) || "") : ""
        if (hold)
            return hold
        var dest = (library && typeof library.destPath === "function") ? (library.destPath(work) || "") : ""
        if (dest)
            return dest
        var cid = work && Catalog.cleanText(work.cid, 200)
        var staged = cid && library && library.lastShareFile ? (library.lastShareFile[cid] || "") : ""
        if (staged)
            return staged
        return (library && typeof library.cardSource === "function") ? (library.cardSource(work) || "") : ""
    }

    // PdfScroll.qml asks for each page it is about to show.
    function requestReaderPage(index, width, done) {
        var work = root.reading
        if (typeof done !== "function")
            return
        if (!work || !Catalog.isPdf(root.readingPdf)) {
            done(root.noImage("Could not draw this page."))
            return
        }
        disk.paintPdfCid = work.cid || ""
        disk.paintPdfPath = root.readerPaintPath(work)
        // One page is drawn at a time, as in the one-page view: PdfScroll asks
        // for one page and then for the one nearest the reader, so pages
        // scrolled or skipped past are never drawn.
        root.pageDrawing = true
        root.requestSandboxPage(work.cid, index, width, function (res) {
            root.pageDrawing = false
            var after = root.pageAfter
            root.pageAfter = null
            if (after) Qt.callLater(after)
            done(res)
        })
    }
    property bool paintFailed: false

    Timer {
        id: paintWatch
        interval: 30000
        repeat: false
        property int gen: 0
        onTriggered: {
            if (paintWatch.gen !== root.paintGen) return
            var url = String(root.readingPdfUrl)
            var item = root.readerPanel && root.readerPanel.pdfEngine
                       && root.readerPanel.pdfEngine.item
            var validUrl = root.hasSandboxImagesApi()
                    ? SandboxImg.isSandboxImageUrl(url)
                    : (url.indexOf("page-") === 0
                       && url.indexOf(".png") > 0
                       && url.indexOf(":") < 0
                       && url.indexOf("/") < 0)
            var ready = validUrl && item && item.status === Image.Ready
            if (ready)
                return
            root.paintFailed = true
            root.readingNote = "Could not draw this page."
        }
    }

    Timer {
        id: paintWait
        interval: 50
        repeat: true
        property int gen: 0
        property var work: null
        property int page: 0
        property int tries: 0
        onTriggered: {
            if (paintWait.gen !== root.paintGen) {
                stop()
                return
            }
            var engine = root.readerPanel ? root.readerPanel.pdfEngine : null
            var item = engine && engine.status === Loader.Ready ? engine.item : null
            paintWait.tries++
            if (item || paintWait.tries > 20) {
                stop()
                root.startCorePaint(paintWait.work, paintWait.page, paintWait.gen, item)
            }
        }
    }

    // One reader page is drawn at a time. Turned on meanwhile: the page the
    // reader is on then comes next, and those skipped are never drawn.
    property bool pageDrawing: false
    property var pageAfter: null
    // The page after the one shown, drawn ahead and held: Next has it at once.
    property string pageAheadUrl: ""

    function holdPageAhead(url) {
        var old = root.pageAheadUrl
        root.pageAheadUrl = url
        if (old) root.releaseSandboxImageUrl(old)
    }

    // then(url, why): url is "" when the page could not be drawn.
    function drawReaderPage(work, page, then) {
        root.pageDrawing = true
        root.requestSandboxPage(work.cid, page, 640, function (res) {
            root.pageDrawing = false
            var after = root.pageAfter
            root.pageAfter = null
            if (after) Qt.callLater(after)
            var url = res && res.ok ? String(res.source || "") : ""
            if (SandboxImg.isSandboxImageUrl(url) && !root.isOpen(root.reading, work)) {
                root.releaseSandboxImageUrl(url)
                return
            }
            then(SandboxImg.isSandboxImageUrl(url) ? url : "", String((res && res.reason) || ""))
        })
    }

    function startCorePaint(work, page, gen, item) {
        if (gen !== root.paintGen) return
        if (!work || !root.isOpen(root.reading, work)) return
        disk.paintPdfCid = work.cid || ""
        disk.paintPdfPath = ""
        if (library && typeof library.destPath === "function")
            disk.paintPdfPath = library.destPath(work) || ""
        if (!disk.paintPdfPath && library && typeof library.cardHold === "function")
            disk.paintPdfPath = library.cardHold(work) || ""
        if (root.hasSandboxImagesApi()) {
            if (root.pageDrawing) {
                root.pageAfter = function () { root.startCorePaint(work, page, gen, item) }
                return
            }
            root.drawReaderPage(work, page, function (url, why) {
                if (gen !== root.paintGen) {
                    if (url) root.releaseSandboxImageUrl(url)
                    return
                }
                if (url) {
                    var prev = root.activeReaderSandboxUrl
                    root.activeReaderSandboxUrl = url
                    root.readingNote = ""
                    root.readingPdfUrl = url
                    if (prev) root.releaseSandboxImageUrl(prev)
                    if (page + 1 < root.readingPages.length)
                        root.drawReaderPage(work, page + 1, root.holdPageAhead)
                    else
                        root.holdPageAhead("")
                    return
                }
                if (Catalog.isTimeoutError(why) && paintWatch.running)
                    return
                root.pageNotDrawn(why)
            })
            return
        }
        disk.renderPage(work.cid, page, 640, function (url, err) {
            if (gen !== root.paintGen) return
            if (!root || !root.isOpen(root.reading, work)) return
            var v = url
            if (typeof v === "string" && v.charAt(0) === "{") {
                try { var p = JSON.parse(v); v = (p && p.value) ? p.value : "" } catch (e) {}
            }
            if (v && v.indexOf("page-") === 0 && v.indexOf(".png") > 0
                    && v.indexOf(":") < 0 && v.indexOf("/") < 0
                    && v.indexOf("file") !== 0 && v.indexOf("data") !== 0) {
                root.readingNote = ""
                // Interceptor canonicalizes only an existing PNG. Clear first
                // so Image retries the relative name after core QFile-wrote it.
                root.readingPdfUrl = ""
                Qt.callLater(function () {
                    if (gen !== root.paintGen) return
                    root.readingPdfUrl = v
                })
                return
            }
            var msg = String(err || "")
            if (Catalog.isTimeoutError(msg) && paintWatch.running)
                return
            root.pageNotDrawn(msg)
        }, item, function (coreErr) {
            if (gen !== root.paintGen) return
            if (!root || !root.isOpen(root.reading, work)) return
            var msg = String(coreErr || "")
            if (!msg || Catalog.isTimeoutError(msg))
                return
            var curItem = root.readerPanel && root.readerPanel.pdfEngine
                          && root.readerPanel.pdfEngine.item
            if (curItem && curItem.status === Image.Ready)
                return
            root.pageNotDrawn(msg)
        })
    }

    function pageNotDrawn(msg) {
        paintWatch.stop()
        root.paintFailed = true
        if (msg.indexOf("Could not draw") !== 0)
            msg = "Could not draw this page." + (msg && msg.indexOf("No local copy") < 0 ? " " + msg : "")
        root.readingNote = msg
    }

    function paintCorePage(work, page) {
        if (!work || !Catalog.isPdf(root.readingPdf)) return
        // The scrolling reader asks core for its own pages.
        if (root.readerScrolls()) {
            paintWatch.stop()
            paintWait.stop()
            return
        }
        var gen = ++root.paintGen
        root.paintFailed = false
        if (String(root.readingNote).indexOf("Could not draw") === 0)
            root.readingNote = ""
        if (root.hasSandboxImagesApi())
            root.clearReaderPdfUrl()
        paintWatch.gen = gen
        paintWatch.interval = Math.max(400, root.paintTimeoutMs)
        paintWatch.restart()
        paintWait.stop()
        paintWait.gen = gen
        paintWait.work = work
        paintWait.page = page
        paintWait.tries = 0
        var engine = root.readerPanel ? root.readerPanel.pdfEngine : null
        var item = engine && engine.status === Loader.Ready ? engine.item : null
        if (item || root.hasSandboxImagesApi()) {
            root.startCorePaint(work, page, gen, item)
            return
        }
        paintWait.start()
    }

    function loadEpubBook(work) {
        if (!work || !root.isOpen(root.reading, work)) return
        var gen = ++root.epubLoadGen
        root.readingNote = "Opening…"
        disk.epubInfo(work.cid, function (info, err) {
            if (gen !== root.epubLoadGen || !root.isOpen(root.reading, work))
                return
            if (!info || !info.chapters || !info.chapters.length) {
                root.readingNote = !err || String(err).indexOf("not found") >= 0 ? "Could not open this EPUB." : err
                return
            }
            root.readingEpubInfo = info
            root.restartEpubPageCount()
            if (info.coverDataUrl && root.hasSandboxImagesApi())
                root.paintCover(work.cid)
            // Every book opens on page 1.
            root.loadEpubChapter(work, 0, 0, false, 0, 0, 0)
        })
    }

    // After the layout settles: count again only if pages split differently.
    function maybeRecountEpubPages() {
        if (!root.readingEpub || !root.readingEpubInfo) return
        if (reader.textLayoutKey === root.epubCountKey && (root.epubPageCounts || []).length)
            return
        root.restartEpubPageCount()
    }

    function restartEpubPageCount() {
        root.epubCountKey = reader.textLayoutKey
        root.epubCountGen++
        root.epubCountAsking = false
        root.epubCountFailed = false
        root.epubCountStarted = Date.now()
        var n = (root.readingEpub && root.readingEpubInfo && root.readingEpubInfo.chapters)
            ? root.readingEpubInfo.chapters.length : 0
        var counts = []
        for (var i = 0; i < n; i++) counts.push(-1)
        root.epubPageCounts = counts
        if (n) {
            console.log("parallel-shelf: counting book pages: " + n + " chapters at " + reader.textLayoutKey)
            epubCountTick.restart()
        } else {
            epubCountTick.stop()
        }
    }

    // One chapter is counted per tick (layout runs on this thread). Chapters
    // not read yet come from the core in groups (epubChapters: one parse of
    // the book per group), one request at a time, and only while the core has
    // nothing else waiting, so covers, opening and sharing never queue behind.
    function countNextEpubChapter() {
        var work = root.reading
        if (!work || !root.readingEpub || !root.readingEpubInfo) return
        var counts = root.epubPageCounts || []
        var i
        var missing = -1
        // Count chapters already read for about 12 ms per tick, then yield
        // so scrolling and page turns stay smooth.
        var next = null
        var t0 = Date.now()
        for (i = 0; i < counts.length; i++) {
            if ((next ? next[i] : counts[i]) >= 0) continue
            var blocks = root.readingChapterCache[i]
            if (blocks && blocks.length) {
                if (Date.now() - t0 > 12) {
                    if (next) root.epubPageCounts = next
                    epubCountTick.restart()
                    return
                }
                var n = reader.countTextScreens(blocks)
                if (n < 0) {           // the reader has no size yet
                    if (next) root.epubPageCounts = next
                    epubCountTick.restart()
                    return
                }
                if (!next) next = counts.slice()
                next[i] = n
                continue
            }
            if (missing < 0) missing = i
        }
        if (next) {
            root.epubPageCounts = next
            if (next.indexOf(-1) < 0) {
                var total = 0
                for (var t = 0; t < next.length; t++) total += next[t]
                console.log("parallel-shelf: counted book pages: " + total + " in " + next.length
                            + " chapters, " + (Date.now() - root.epubCountStarted) + " ms")
                return
            }
        }
        if (missing < 0 || root.epubCountAsking || root.epubCountFailed) return
        var coreBusy = library.coreInFlight > 0
            || library.coreQueueFast.length > 0 || library.coreQueueSlow.length > 0
        if (coreBusy) {
            epubCountIdle.restart()
            return
        }
        askEpubChaptersForCount(work, missing)
    }

    function askEpubChaptersForCount(work, first) {
        var gen = root.epubCountGen
        root.epubCountAsking = true
        disk.epubChapters(work.cid, first, 200, function (group, err) {
            if (gen !== root.epubCountGen || !root.isOpen(root.reading, work))
                return
            root.epubCountAsking = false
            var list = group && group.chapters ? group.chapters : []
            if (!list.length) {
                // An older core, or a book it cannot read: keep the
                // per-chapter page label instead.
                root.epubCountFailed = true
                console.log("parallel-shelf: counting pages stopped: " + (err || "no chapters"))
                return
            }
            var cache = root.readingChapterCache || ({})
            var zero = (root.epubPageCounts || []).slice()
            var zeroed = false
            for (var k = 0; k < list.length; k++) {
                var ch = list[k]
                var idx = Math.floor(Number(ch && ch.index))
                if (!(idx >= 0)) continue
                var blocks = ch.blocks || []
                if (blocks.length) {
                    if (!cache[idx]) cache[idx] = blocks
                } else if (idx < zero.length) {
                    zero[idx] = 0    // a picture-only chapter has no text pages
                    zeroed = true
                }
            }
            root.readingChapterCache = cache
            if (zeroed) root.epubPageCounts = zero
            epubCountTick.restart()
        })
    }

    Timer { id: epubCountIdle; interval: 700; repeat: false; onTriggered: root.countNextEpubChapter() }
    Timer { id: epubCountTick; interval: 40; repeat: false; onTriggered: root.countNextEpubChapter() }
    Timer { id: epubRecountSoon; interval: 400; repeat: false; onTriggered: root.maybeRecountEpubPages() }

    function loadEpubChapter(work, chapterIdx, targetBlock, goToEnd, targetPart, targetScreen, targetWidth) {
        if (!work || !root.isOpen(root.reading, work) || !root.readingEpubInfo) return
        var chapters = root.readingEpubInfo.chapters || []
        if (chapterIdx < 0 || chapterIdx >= chapters.length) return
        var gen = ++root.epubLoadGen
        var shownChapter = root.readingChapter
        root.readingChapter = chapterIdx
        var cached = root.readingChapterCache[chapterIdx]
        if (cached && cached.length) {
            root.epubChapterLoading = false
            root.readingNote = ""
            reader.setTextBlocks(cached, targetBlock || 0, !!goToEnd, targetPart || 0, targetScreen, targetWidth)
            return
        }
        root.epubChapterLoading = true
        root.readingNote = "Loading chapter…"
        disk.epubChapter(work.cid, chapterIdx, function (ch, err) {
            if (gen !== root.epubLoadGen || !root.isOpen(root.reading, work))
                return
            root.epubChapterLoading = false
            if (!ch || !ch.blocks || !ch.blocks.length) {
                // The old chapter is still on screen: count it as the
                // current one again, so Next asks for the same chapter.
                root.readingChapter = shownChapter
                root.readingNote = err || "Could not load this chapter."
                return
            }
            var nextCache = root.readingChapterCache || ({})
            nextCache[chapterIdx] = ch.blocks
            root.readingChapterCache = nextCache
            root.readingNote = ""
            reader.setTextBlocks(ch.blocks, targetBlock || 0, !!goToEnd, targetPart || 0, targetScreen, targetWidth)
        })
    }

    function togglePdfTextMode(enabled) {
        var work = root.reading
        if (!work || !Catalog.isPdf(root.readingPdf)) return
        if (!enabled) {
            var cachedBack = root.pdfTextCache && root.pdfTextCache[work.cid]
            if (cachedBack && cachedBack.pageBlocks && cachedBack.pageBlocks.length) {
                var mapped = Catalog.blockToPdfPage(cachedBack.pageBlocks, reader.currentTextBlock())
                mapped = Math.max(0, Math.min(root.readingPages.length - 1, mapped))
                if (reader.page !== mapped)
                    reader.page = mapped
            }
            root.readingTextMode = false
            root.readingNote = ""
            root.paintCorePage(work, reader.page)
            return
        }
        root.readingTextMode = true
        var pdfPage = reader.page
        var cached = root.pdfTextCache && root.pdfTextCache[work.cid]
        if (cached && cached.blocks && cached.blocks.length) {
            var targetBlock = Catalog.pdfPageToBlock(cached.pageBlocks, pdfPage)
            root.readingNote = ""
            reader.setTextBlocks(cached.blocks, targetBlock, false)
            return
        }
        var gen = ++root.pdfTextGen
        reader.setTextBlocks([], 0, false)
        root.readingNote = "Loading text…"
        disk.pdfText(work.cid, function (data, err) {
            if (gen !== root.pdfTextGen || !root.isOpen(root.reading, work) || !root.readingTextMode)
                return
            if (!data || !data.blocks || !data.blocks.length) {
                root.readingNote = err || "Could not extract text from this PDF."
                return
            }
            var nextCache = root.pdfTextCache || ({})
            nextCache[work.cid] = data
            root.pdfTextCache = nextCache
            root.readingNote = ""
            var target = Catalog.pdfPageToBlock(data.pageBlocks, reader.page)
            reader.setTextBlocks(data.blocks, target, false)
        })
    }

    // PDFs and text files remember their page (EPUBs keep chapter + block).
    function setReadingPages(work, pages) {
        root.readingPosReady = false
        root.readingPages = pages
        if (!work || !root.isOpen(root.reading, work) || root.readingEpub) return
        var n = root.readingPages.length
        if (!n) return
        // Every book opens on page 1.
        if (reader.page !== 0)
            reader.page = 0
        root.readingPosReady = true
    }

    function savePagePosition(page) {
        if (!root.readingPosReady || !root.reading || !root.reading.cid || root.readingEpub) return
        if (!root.readingPages.length) return
        library.saveReadingPosition(root.reading.cid, Math.max(0, page), 0)
    }

    function open(work) {
        root.notice = ""
        if (library && typeof library.filledWork === "function")
            work = library.filledWork(work) || work
        if (library && typeof library.displayWork === "function")
            work = library.displayWork(work) || work
        if (work.kind === "audiobook") {
            listening = work
            listeningPath = ""
            listeningNote = "Audio playback is not available in this Basecamp. Use Download to save it."
            return
        } else {
            paintWatch.stop()
            paintWait.stop()
            paintGen++
            paintFailed = false
            epubLoadGen++
            epubCountGen++
            epubPageCounts = []
            pdfTextGen++
            otherCopy = null
            if (!Catalog.sameCopy(reading, work)) failedCopies = ({})
            reading = work
            readingPages = []
            readingNote = "Opening…"
            openSlowHint.work = work
            openSlowHint.restart()
            readingFailed = false
            readingPdf = ""
            readerSourceReady = false
            root.clearReaderPdfUrl()
            root.holdPageAhead("")
            readingPath = ""
            readingEpub = Catalog.isEpub(work.filename)
            readingPosReady = false
            readerSaveNote = ""
            readingEpubInfo = null
            readingChapter = 0
            epubChapterLoading = false
            readingChapterCache = ({})
            readingTextMode = false
            pdfTextCache = ({})
            if (library && typeof library.savedTextFontSize === "function")
                root.textFontSize = library.savedTextFontSize()
            if (reader) {
                reader.chaptersOpen = false
                reader.setTextBlocks([], 0, false)
            }
        }
        library.fetch(work)
    }

    // A book got privately is not asked for again the normal way: then only a copy that is here.
    function findOtherCopy(work) {
        failedCopies[work.cid] = true
        otherCopy = Catalog.otherCopy(Catalog.applyOverridesParsed(Catalog.filterWithdrawn(library.works, library.savedWithdrawn), library.overridesMap()),
                                      work, failedCopies, library.isFileHere, !library.isPrivate(work.cid))
    }

    function download(work) {
        if (!work) return
        if (library && typeof library.filledWork === "function")
            work = library.filledWork(work) || work
        if (library && typeof library.displayWork === "function")
            work = library.displayWork(work) || work
        saving = work
        library.saveCopy(work)
    }

    // The Download buttons: a book that has to be fetched first can come
    // the normal way or privately.
    function askDownload(work) {
        if (!work) return
        work = library.filledWork(work) || work
        work = library.displayWork(work) || work
        library.choosesDownload(work, function (choose) {
            if (choose) choosingWork = work
            else download(work)
        })
    }

    // For the room, which asks the same question in its own card: how long the long way round takes.
    function privateWaitFor(work) { return Catalog.privateWait(work ? work.size : 0) }

    function closeDownload() {
        choosingWork = null
        if (reading && reader) reader.focusReader()
        else root.forceActiveFocus()
    }

    function downloadNormally() {
        var work = choosingWork
        closeDownload()
        library.setPrivate(work.cid, false)
        download(work)
    }

    function downloadPrivately() {
        var work = choosingWork
        closeDownload()
        library.downloadPrivately(work, true)
        sayPrivate(work, library.privateNote(work.cid))
    }

    function sayPrivate(work, note) { notice = privateNotice = "“" + work.title + "”: " + note }

    function openEdit(work) {
        if (!work) return
        var target = (library && typeof library.filledWork === "function")
            ? (library.filledWork(work) || work)
            : work
        if (library && typeof library.displayWork === "function")
            target = library.displayWork(target) || target
        if (!target || !target.cid || (!root.isOwn(target) && root.isKept(target))) return
        editingWork = target
        editDialog.openFor(target)
    }

    function closeEdit() {
        editingWork = null
        if (reading && reader) reader.focusReader()
        else root.forceActiveFocus()
    }

    function openStopSharing(work) {
        if (!work) return
        if (library.stopTotal) {
            root.notice = "Wait until the books you selected are stopped."
            return
        }
        var target = (library && typeof library.filledWork === "function")
            ? (library.filledWork(work) || work)
            : work
        if (library && typeof library.displayWork === "function")
            target = library.displayWork(target) || target
        if (!target || !target.cid) return
        if (!root.isOwn(target) && !root.isKept(target)) return
        stoppingWork = target
        stopFinished = false
        stopResultText = ""
        stopResultOk = true
    }

    function closeStopSharing() {
        if (library.stoppingShare) return
        stoppingWork = null
        stopFinished = false
        stopResultText = ""
        stopResultOk = true
        if (reading && reader) reader.focusReader()
        else root.forceActiveFocus()
    }

    function closeReader() {
        openSlowHint.stop()
        if (reading && reading.cid && readingEpub && reader
                && reader.textReader.screenCount > 0
                && reader.textReader.layoutReady
                && !(reader.textReader.restoring && reader.textReader._pendingScreen >= 0)) {
            library.saveReadingPosition(
                reading.cid,
                readingChapter,
                reader.currentTextBlock(),
                reader.currentTextPart(),
                reader.currentTextScreen(),
                reader.currentLayoutWidth()
            )
        }
        root.closingReader = true
        paintWatch.stop()
        paintWait.stop()
        paintGen++
        paintFailed = false
        epubLoadGen++
        epubCountGen++
        epubPageCounts = []
        pdfTextGen++
        otherCopy = null
        failedCopies = ({})
        reading = null
        readingEpub = false
        readingPages = []
        readingPdf = ""
        readerSourceReady = false
        root.clearReaderPdfUrl()
        root.holdPageAhead("")
        readingPath = ""
        readingNote = ""
        readingFailed = false
        readingEpubInfo = null
        readingChapter = 0
        epubChapterLoading = false
        readingChapterCache = ({})
        readingTextMode = false
        pdfTextCache = ({})
        reader.fullScreen = false
        reader.chaptersOpen = false
        reader.setTextBlocks([], 0, false)
        root.closingReader = false
        root.forceActiveFocus()
    }

    function closePlayer() {
        if (player) player.stop()
        listening = null
    }

    function isOpen(current, work) {
        return current !== null && current.id === work.id
    }

    FileBytes {
        id: disk
        sandboxMode: root.sandboxImagesActive
        caller: function (module, method, args, done, timeoutMs) {
            library.call(module, method, args, done, timeoutMs)
        }
        onPageRendered: function (cid, page, rel) {
            if (root.hasSandboxImagesApi()) return
            if (!root.reading || String(root.reading.cid) !== String(cid)) return
            if (!root.readerPanel || root.readerPanel.page !== page) return
            var item = root.readerPanel.pdfEngine && root.readerPanel.pdfEngine.item
            if (item && item.status === Image.Ready) return
            root.paintFailed = false
            if (String(root.readingNote).indexOf("Could not draw") === 0)
                root.readingNote = ""
            var gen = root.paintGen
            root.readingPdfUrl = ""
            Qt.callLater(function () {
                if (gen !== root.paintGen) return
                if (root.reading && String(root.reading.cid) === String(cid)
                        && root.readerPanel && root.readerPanel.page === page)
                    root.readingPdfUrl = rel
            })
        }
    }

    Loader {
        id: nativeFiles
        active: String(root.nativeFilesSource).length > 0
        source: root.nativeFilesSource
        onStatusChanged: if (status === Loader.Error)
            console.log("parallel-shelf: test FileBytes plugin not loaded from " + source)
    }

    Library {
        id: library
        host: root.logosHost
        files: disk
        viewVisible: root.visible
        cardsShown: !root.roomOpen
        addFormOpen: root.adding
        sandboxSourceFor: function (url) {
            var api = root.sandboxImagesApi()
            if (!api || typeof api.sourceFor !== "function")
                return url
            try {
                var s = String(api.sourceFor(url) || "")
                return s || url
            } catch (e) {
                return url
            }
        }
        sandboxRelease: function (url) {
            var api = root.sandboxImagesApi()
            if (api && typeof api.release === "function") {
                try { api.release(url) } catch (e) {}
            }
        }

        onWorksChanged: root.refresh()
        onDestByIdChanged: root.benchStats.destSets++
        onCoverFileRevChanged: root.refresh()

        onCatalogCoverReady: function (coverCid) {
            coverCid = Catalog.cleanText(coverCid, 200)
            if (!coverCid)
                return
            // Just downloaded: a picture made from an older file no longer counts.
            if (root.sandboxImageRegistry)
                SandboxImg.safeMapDelete(root.sandboxImageRegistry.byKey, "cover:" + coverCid)
            var listed = library.works || []
            var i
            for (i = 0; i < listed.length; i++) {
                if (listed[i] && Catalog.cleanText(listed[i].cover, 200) === coverCid
                        && listed[i].cid)
                    root.refreshCardCover(String(listed[i].cid))
            }
        }

        onShelfOwnedChanged: {
            root.refresh()
            if (root.reading && root.reading.cid)
                root.reading = library.displayWork(library.filledWork(root.reading) || root.reading)
            if (root.listening && root.listening.cid)
                root.listening = library.displayWork(library.filledWork(root.listening) || root.listening)
        }

        onOverridesRevChanged: {
            root.refresh()
            if (root.reading && root.reading.cid)
                root.reading = library.displayWork(library.filledWork(root.reading) || root.reading)
            if (root.listening && root.listening.cid)
                root.listening = library.displayWork(library.filledWork(root.listening) || root.listening)
        }

        onKeptRevChanged: {
            root.refresh()
            if (root.reading && root.reading.cid)
                root.reading = library.displayWork(library.filledWork(root.reading) || root.reading)
            if (root.listening && root.listening.cid)
                root.listening = library.displayWork(library.filledWork(root.listening) || root.listening)
        }

        onKeptRemoved: function (cid, title) {
            if (root.reading && root.reading.cid && String(root.reading.cid) === String(cid))
                root.closeReader()
            if (root.listening && root.listening.cid && String(root.listening.cid) === String(cid))
                root.closePlayer()
            root.notice = "Removed “" + title + "” from Your Shelf."
            root.refresh()
        }

        onStopManyDone: function (count, asked) {
            root.notice = "Stopped sharing " + (count === asked ? count : count + " of " + asked)
                + (asked === 1 ? " book." : " books.")
            root.refresh()
        }

        onStopShareDone: function (cid, title, ok, message) {
            if (root.reading && root.reading.cid && String(root.reading.cid) === String(cid))
                root.closeReader()
            if (root.listening && root.listening.cid && String(root.listening.cid) === String(cid))
                root.closePlayer()
            if (library.stopTotal) {        // one of many: the Dashboard shows how far it is
                root.refresh()
                return
            }
            root.stopFinished = true
            root.stopResultOk = ok
            root.stopResultText = message
            root.notice = message
            root.refresh()
        }

        onShared: function (title, announced) {
            root.adding = false
            upload.reset()
            root.notice = announced
                ? "“" + title + "” is on the shelf."
                : "“" + title + "” is on your shelf. Other people will see it once Logos Delivery is running and the list has been sent."
        }

        onShareFailed: function (why) {
            upload.note = why
        }

        onIdentityFailed: function (why) {
            upload.note = why
        }

        onShareActiveChanged: {
            if (!library.shareActive) root.pumpShelfCovers()
        }

        onChainFetchReady: function (stagedPath, size, chainCid, lnsName, sourceLabel) {
            upload.applyChainFile(stagedPath, size, chainCid, lnsName, sourceLabel)
        }

        onChainFetchFailed: function (why) {
            if (library.batchFreeBookGetting) return
            upload.note = why
        }

        onFreeBookReady: function (stagedPath, size, title, author, sourceLabel) {
            if (library.batchFreeBookGetting) return
            root.addingFromSearch = false
            if (upload.picker && upload.picker.picking) upload.picker.close()
            upload.applyChainFile(stagedPath, size, "", "", sourceLabel)
            var cleanTitle = Catalog.cleanText(title, Catalog.TITLE_MAX)
            var cleanAuthor = Catalog.cleanText(author, Catalog.AUTHOR_MAX)
            upload._fillingMeta = true
            if (cleanTitle) upload.titleInput.text = cleanTitle
            if (cleanAuthor) upload.authorInput.text = cleanAuthor
            upload._fillingMeta = false
            upload.titleAuto = false
            upload.authorAuto = false
            upload.autoFilled = false
        }

        onBatchRowStarted: function (rowIndex, stepNum, total) {
            upload.updateBatchRow(rowIndex, "sharing", "")
        }

        onBatchRowFinished: function (rowIndex, ok, error) {
            upload.updateBatchRow(rowIndex, Catalog.batchRowStatusFor(ok, error), ok ? "" : error)
        }

        onBatchShareFinished: function (sharedCount, failedCount, announced, alreadyCount) {
            var already = Number(alreadyCount) || 0
            var alreadyMsg = already === 0 ? ""
                : (already === 1 ? "1 was already on your shelf." : (already + " were already on your shelf."))
            if (failedCount === 0 && sharedCount > 0) {
                upload.batchNote = (sharedCount === 1 ? "1 book shared." : (sharedCount + " books shared."))
                    + (alreadyMsg ? " " + alreadyMsg : "")
                root.notice = announced
                    ? (sharedCount === 1 ? "1 book is on the shelf." : (sharedCount + " books are on the shelf."))
                    : (sharedCount === 1
                       ? "1 book is on your shelf. Other people will see it once Logos Delivery is running and the list has been sent."
                       : (sharedCount + " books are on your shelf. Other people will see them once Logos Delivery is running and the list has been sent."))
            } else if (failedCount === 0 && already > 0) {
                upload.batchNote = already === 1
                    ? "That book is already on your shelf."
                    : ("These " + already + " books are already on your shelf.")
            } else if (failedCount > 0) {
                var failMsg = failedCount === 1
                    ? "1 book could not be shared. Press Try again to retry it."
                    : (failedCount + " books could not be shared. Press Try again to retry them.")
                upload.batchNote = (sharedCount > 0 ? (sharedCount + " shared. ") : "") + failMsg
                    + (alreadyMsg ? " " + alreadyMsg : "")
                if (sharedCount > 0) {
                    root.notice = sharedCount === 1 ? "1 book is on the shelf." : (sharedCount + " books are on the shelf.")
                }
            }
        }

        onIncomingItemReady: function (source, title) {
            if (root.adding) {
                library.deferIncoming(source, title)
                return
            }
            upload.applyIncoming(source, title)
            root.adding = true
            library.fetchForAdd(source)
        }

        onFetchStatusChanged: function (work, note) {
            if (root.isOpen(root.reading, work))
                root.readingNote = note + library.privateFact(work.cid)
            // A Save waiting for Storage says so too.
            if (root.saving && work && root.saving.id === work.id)
                root.notice = note
            // Kept up to date until something else is said here.
            else if (work && library.privateFetches[work.cid] && root.notice && root.notice === root.privateNotice
                     && root.notice.indexOf("“" + work.title + "”: ") === 0)
                root.sayPrivate(work, note)
        }

        onTextReady: function (work, text) {
            if (!root.isOpen(root.reading, work)) return
            root.setReadingPages(work, Catalog.paginate(text, Catalog.PAGE_CHARS))
            root.readingNote = root.readingPages.length ? "" : "This file is empty."
        }

        onBytesReady: function (work, bytes) {
            if (!root.isOpen(root.reading, work)) return
            var pdf = String(bytes || "")
            if (!pdf.length) {
                root.readingNote = "This file is empty."
                return
            }
            root.readingPdf = pdf
            root.setReadingPages(work, Catalog.isPdf(pdf) ? Catalog.pdfPages(pdf) : Catalog.paginate(pdf, Catalog.PAGE_CHARS))
            if (!root.readingPages.length) {
                root.readingNote = Catalog.UNREADABLE_BOOK
                return
            }
            root.readingNote = ""
            if (!Catalog.isPdf(pdf)) return
            if (root.readerScrolls()) {
                // Only your own books and kept ones get a hold (as in keepWork).
                var from = String(library.lastFetchFrom || "")
                var fromMemory = from === "lastShare" || from === "ram" || from === "memory"
                var needHold = !Catalog.isPageStub(pdf)
                        && (library.isMine(work) || (fromMemory && library.isKept(work)))
                if (needHold && typeof disk.persistHold === "function") {
                    var existingHold = (library && typeof library.cardHold === "function")
                            ? (library.cardHold(work) || "") : ""
                    var hint = library && library.lastShareFile ? library.lastShareFile[work.cid] : ""
                    var fallbackSource = root.readerPaintPath(work)
                    var hasDrawSource = !!(existingHold || (fallbackSource
                            && fallbackSource.charAt(0) === "/"
                            && !Catalog.isGlobalTmp(fallbackSource)
                            && fallbackSource.indexOf("/Downloads/") < 0))
                    function runPersistHold() {
                        disk.persistHold(work.cid, pdf, function (ok, holdPath) {
                            if (ok && holdPath && !library.isMine(work) && !library.isKept(work)) {
                                // Removed while the copy was made: as in keepWork,
                                // a late hold must not bring its record back.
                                if (typeof disk.forgetHold === "function")
                                    disk.forgetHold(work.cid, function () {})
                            } else if (ok && holdPath) {
                                library.rememberHold(work.cid, holdPath)
                                library.dropCachedBytes(work.cid)
                            } else {
                                console.log("parallel-shelf: reader could not save " + work.cid + " for drawing")
                            }
                            if (root.isOpen(root.reading, work)) {
                                if (!root.readerSourceReady)
                                    root.readerSourceReady = true
                                else if (ok && holdPath && root.readerPanel && root.readerPanel.pdfScroll
                                         && root.readerPanel.pdfScroll.item
                                         && typeof root.readerPanel.pdfScroll.item.sourceUpdated === "function")
                                    root.readerPanel.pdfScroll.item.sourceUpdated()
                            }
                        }, hint)
                    }
                    if (existingHold) {
                        // This book already has a hold recorded: if it is on disk, draw at
                        // once without copying again. If its file is missing/truncated on
                        // disk, repair the hold first so core never tries to draw the broken
                        // hold path.
                        if (typeof disk.fileSize === "function" && disk.fileSize(existingHold) > 4) {
                            root.readerSourceReady = true
                            library.dropCachedBytes(work.cid)
                        } else if (typeof disk.probe === "function") {
                            root.readerSourceReady = false
                            disk.probe(existingHold, function (n) {
                                if (n > 4) {
                                    library.dropCachedBytes(work.cid)
                                    if (root.isOpen(root.reading, work))
                                        root.readerSourceReady = true
                                } else {
                                    runPersistHold()
                                }
                            })
                        } else {
                            root.readerSourceReady = false
                            runPersistHold()
                        }
                    } else if (library.isMine(work)) {
                        // No hold yet for an own PDF: draw from the source file while
                        // the copy runs, then switch to the hold once it lands.
                        root.readerSourceReady = true
                        runPersistHold()
                    } else {
                        root.readerSourceReady = hasDrawSource
                        runPersistHold()
                    }
                } else {
                    root.readerSourceReady = true
                }
                if (root.hasSandboxImagesApi())
                    root.paintCover(work.cid)
                return
            }
            // Core copyFile of the Choose/stage PDF into the hold, then
            // QFile-writes page-<cid>-N.png to PdfPages.pathFor (this Loader
            // document). Image.source is that relative name. Never file://,
            // never data:, never a QML XHR PUT. Never a guessed qml dir.
            if (library.isMine(work) && !Catalog.isPageStub(pdf)) {
                var staged = library && library.lastShareFile
                             ? library.lastShareFile[work.cid] : ""
                disk.persistHold(work.cid, pdf, function (ok, holdPath) {
                    if (ok && holdPath) {
                        library.rememberHold(work.cid, holdPath)
                        library.dropCachedBytes(work.cid)
                    }
                    // Repaint after hold only when the first paint failed.
                    if (root.isOpen(root.reading, work) && root.paintFailed)
                        root.paintCorePage(work, root.readerPanel ? root.readerPanel.page : 0)
                }, staged)
            }
            root.paintCorePage(work, root.readerPanel ? root.readerPanel.page : 0)
            if (root.hasSandboxImagesApi())
                root.paintCover(work.cid)
        }

        onEpubReady: function (work, path) {
            root.forgetShelfCoverMiss(work && work.cid)
            if (!root.isOpen(root.reading, work)) return
            root.readingPath = path || ""
            root.readingEpub = true
            root.loadEpubBook(work)
        }

        onFileReady: function (work, path) {
            root.forgetShelfCoverMiss(work && work.cid)
            if (root.isOpen(root.listening, work)) {
                root.listeningPath = path
                if (root.player) {
                    root.listeningNote = ""
                    root.player.load("file://" + path)
                } else {
                    root.listeningNote = "Saved to " + path + ". This Basecamp cannot play audio inside the app."
                }
            } else if (root.isOpen(root.reading, work)) {
                root.readingPath = path
                if (root.readingEpub) return
                if (root.readingPages.length) return
                if (String(root.readingPdf).indexOf("%PDF-") === 0) {
                    root.setReadingPages(work, Catalog.pdfPages(root.readingPdf))
                    root.readingNote = root.readingPages.length ? ""
                        : Catalog.UNREADABLE_BOOK
                    return
                }
                root.readingNote = Catalog.UNREADABLE_BOOK
            }
        }

        onFetchFailed: function (work, why) {
            var note = String(why || "")
            if (root.isOpen(root.reading, work)) {
                root.readingFailed = true
                root.findOtherCopy(root.reading)
            }
            if (library.isMine(work) && note.indexOf("Choose file") >= 0) {
                if (root.isOpen(root.listening, work)) root.listeningNote = Catalog.CHOOSE_AGAIN
                else if (root.isOpen(root.reading, work)) root.readingNote = Catalog.CHOOSE_AGAIN
                return
            }
            if (note === Catalog.OFFLINE_BOOK || note === Catalog.CHAIN_MODULES_MISSING) {
                if (root.isOpen(root.listening, work)) root.listeningNote = note
                else if (root.isOpen(root.reading, work)) root.readingNote = note
                return
            }
            if (root.isOpen(root.listening, work)) root.listeningNote = "Could not fetch this audiobook. " + why
            else if (root.isOpen(root.reading, work)) root.readingNote = "Could not fetch this book. " + why
        }

        onWorkAvailable: function (work) {
            root.forgetShelfCoverMiss(work && work.cid)
            if (!work) return
            var shownWork = library.displayWork(work) || work
            if (root.isOpen(root.reading, work) && !(reader && reader.hasActiveContent)) {
                root.open(shownWork)
                return
            }
            root.notice = "“" + shownWork.title + "” is available now."
        }

        onFileChosen: function (path) {
            if (path) upload.setSource(path)
        }

        onSaveReady: function (work, path) {
            root.forgetShelfCoverMiss(work && work.cid)
            root.saving = null
            var name = Catalog.fileNameOf(path) || Catalog.saveName(work)
            var msg = "Saved to Downloads/Parallel Shelf/" + name
            root.notice = msg
            if (root.listening && work && root.listening.id === work.id)
                root.listeningNote = msg
            if (root.reading && work && root.reading.id === work.id)
                root.readerSaveNote = msg
        }

        onPrivateDone: function (work, why) {
            if (root.choosingWork && root.isOpen(root.choosingWork, work)) root.closeDownload()
            if (root.isOpen(root.reading, work)) {
                if (!why) {
                    if (!reader.hasActiveContent) root.open(work)
                    return
                }
                root.readingFailed = true
                root.readingNote = why
            }
            if (!why) return
            if (root.isOpen(root.saving, work)) root.saving = null
            root.notice = "“" + work.title + "”: " + why
        }

        onSaveFailed: function (work, why) {
            root.saving = null
            root.notice = why
            if (root.reading && work && root.reading.id === work.id)
                root.readerSaveNote = why
        }
    }

    Item {
        id: room
        objectName: "readingRoom"
        anchors.fill: parent
        clip: true
        visible: !root.roomOpen

        Image {
            anchors.fill: parent
            source: "wood-wall.png"
            fillMode: Image.Tile
            asynchronous: false
            cache: false
        }

        Rectangle {
            anchors.fill: parent
            color: "#3a080604"
        }

        Image {
            id: floor
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 56
            source: "wood-floor.png"
            fillMode: Image.Tile
            asynchronous: false
            cache: false
            z: 1
        }

        Text {
            id: statusText
            objectName: "shelf.status"
            z: 8
            anchors.left: parent.left
            anchors.leftMargin: 18
            anchors.bottom: parent.bottom
            anchors.bottomMargin: root.narrow ? 10 : 16
            width: root.narrow
                   ? Math.max(0, parent.width - 36)
                   : Math.min(implicitWidth, Math.max(0, parent.width - 36 - countText.implicitWidth - 84))
            elide: Text.ElideRight
            color: "#f5fbff"
            font.pixelSize: 12
            font.family: "Public Sans"
            style: Text.Outline
            styleColor: "#071018"
            text: Lang.t(root.networkLine())
        }

        Text {
            id: dashboardToggle
            objectName: "shelf.dashboardToggle"
            z: 8
            // Narrow: the status line fills the width, so Dashboard and
            // Retry move up to the book-count line instead of running off
            // the right edge.
            anchors.left: root.narrow ? parent.left : statusText.right
            anchors.leftMargin: root.narrow ? 18 : 10
            anchors.bottom: root.narrow ? countText.bottom : statusText.bottom
            color: "#d0e4f0"
            font.pixelSize: 12
            font.family: "Public Sans"
            font.underline: true
            style: Text.Outline
            styleColor: "#071018"
            text: Lang.t("List of Books")
            MouseArea {
                anchors.fill: parent
                anchors.margins: -12
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (Date.now() < root.dashClickReadyAt)
                        return
                    root.setDashboardOpen(!root.dashboardOpen)
                }
            }
        }

        Text {
            id: retryToggle
            objectName: "shelf.retry"
            z: 8
            visible: library.storageState === "down" || library.deliveryState === "down" || library.reconnectNeeded
            anchors.left: dashboardToggle.right
            anchors.leftMargin: root.narrow ? 16 : 10
            anchors.bottom: dashboardToggle.bottom
            color: "#d0e4f0"
            font.pixelSize: 12
            font.family: "Public Sans"
            font.underline: true
            style: Text.Outline
            styleColor: "#071018"
            text: Lang.t("Retry")
            MouseArea {
                anchors.fill: parent
                anchors.margins: -12
                cursorShape: Qt.PointingHandCursor
                onClicked: root.retryShelf()
            }
        }

        Text {
            id: roomToggle
            objectName: "shelf.roomToggle"
            z: 8
            anchors.left: retryToggle.visible ? retryToggle.right : dashboardToggle.right
            anchors.leftMargin: root.narrow ? 16 : 10
            anchors.bottom: dashboardToggle.bottom
            color: "#d0e4f0"
            font.pixelSize: 12
            font.family: "Public Sans"
            font.underline: true
            style: Text.Outline
            styleColor: "#071018"
            text: Lang.t("Walk in")
            visible: root.canDrawRoom
            MouseArea {
                anchors.fill: parent
                anchors.margins: -12
                cursorShape: Qt.PointingHandCursor
                onClicked: root.openRoom()
            }
        }
        Text {
            objectName: "shelf.languageToggle"
            z: 8
            anchors.left: roomToggle.visible ? roomToggle.right : roomToggle.left
            anchors.leftMargin: roomToggle.visible ? (root.narrow ? 16 : 10) : 0
            anchors.bottom: dashboardToggle.bottom
            color: "#d0e4f0"
            font.pixelSize: 12
            font.family: "Public Sans"
            font.underline: true
            style: Text.Outline
            styleColor: "#071018"
            text: Lang.serbian ? "English" : "Srpski"
            MouseArea {
                anchors.fill: parent
                anchors.margins: -12
                cursorShape: Qt.PointingHandCursor
                onClicked: library.setSerbian(!library.serbian)
            }
        }

        Text {
            id: countText
            objectName: "shelf.count"
            z: 8
            anchors.right: parent.right
            anchors.rightMargin: 18
            anchors.bottom: parent.bottom
            anchors.bottomMargin: root.narrow ? Math.max(32, statusText.height + 14) : 16
            color: "#f5fbff"
            font.pixelSize: 12
            font.family: "Public Sans"
            style: Text.Outline
            styleColor: "#071018"
            horizontalAlignment: Text.AlignRight
            text: (library.showReach ? root.reachLine() + "\n" : "") + Lang.t(root.bookCountLine())
        }

        Bookcase {
            id: leftCase
            objectName: "leftCase"
            pal: root.pal
            app: root
            library: root.library
            // Behind the room nobody sees it: no cards are built and no covers loaded.
            works: root.roomOpen ? [] : root.shownMine
            viewMode: root.shelfView
            revealBatch: root.shelfRevealBatch
            heading: "Your Shelf"
            loadingLine: "Loading your books…"
            emptyLine: root.mineEmptyLine()
            // Your Shelf is local: only Storage being down is a reason to
            // retry here. Delivery trouble belongs to the Parallel side.
            canRetry: library.storageState === "down" && root.shownMine.length === 0
            onRetryRequested: root.retryShelf()
            actionText: root.mineEmptyAction()
            onActionRequested: root.openAdd()
            // Plain geometry, no anchors: switching anchors on and off at
            // runtime left stale sizes when the window crossed 700 px.
            x: 18
            y: root.narrow ? search.y + search.height + 12 : 148
            width: root.narrow ? parent.width - 36 : (parent.width - 168) / 2
            height: root.narrow ? Math.max(0, (floor.y - y - 20) / 2) : Math.max(0, floor.y - y)
            z: 2
        }

        Bookcase {
            id: rightCase
            objectName: "rightCase"
            pal: root.pal
            app: root
            library: root.library
            works: root.roomOpen ? [] : root.shownOthers
            viewMode: root.shelfView
            revealBatch: root.shelfRevealBatch
            heading: "Parallel Shelf"
            loadingLine: "Looking for books from others…"
            emptyLine: root.othersEmptyLine()
            note: root.othersNote()
            syncing: root.othersSyncing()
            canRetry: library.storageState === "down" || library.deliveryState === "down" || library.reconnectNeeded
            noteWaits: !library.onOtherNetwork
            onRetryRequested: root.retryShelf()
            x: parent.width - 18 - width
            y: root.narrow ? leftCase.y + leftCase.height + 8 : 148
            width: leftCase.width
            height: Math.max(0, floor.y - y - (root.narrow ? 12 : 0))
            z: 2
        }

        Item {
            id: neon
            objectName: "neonLight"
            visible: !root.narrow
            property bool lit: false
            width: 92
            height: 14
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: leftCase.top
            anchors.topMargin: 12
            z: 4

            Rectangle {
                visible: neon.lit
                anchors.centerIn: tube
                width: tube.width + 6
                height: 7
                radius: 3
                color: "#8830a0ff"
            }

            Canvas {
                id: cone
                visible: neon.lit
                z: -1
                width: Math.max(320, height * 0.95)
                height: Math.max(120, floor.y - neon.y)
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: tube.top
                onVisibleChanged: if (visible) requestPaint()
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onPaint: {
                    var ctx = getContext("2d")
                    if (!ctx || width < 4 || height < 4)
                        return
                    ctx.clearRect(0, 0, width, height)
                    var cx = width / 2
                    var halfPipe = tube.width / 2
                    var topY = tube.height / 2
                    var spread = (height - topY) * 0.325
                    ctx.beginPath()
                    ctx.moveTo(cx - halfPipe, topY)
                    ctx.lineTo(cx + halfPipe, topY)
                    ctx.lineTo(cx + halfPipe + spread, height)
                    ctx.lineTo(cx - halfPipe - spread, height)
                    ctx.closePath()
                    var g = ctx.createLinearGradient(cx, topY, cx, height)
                    g.addColorStop(0.0, "rgba(48, 150, 255, 0.62)")
                    g.addColorStop(0.22, "rgba(32, 120, 255, 0.38)")
                    g.addColorStop(0.62, "rgba(20, 100, 255, 0.18)")
                    g.addColorStop(1.0, "rgba(16, 80, 255, 0.0)")
                    ctx.fillStyle = g
                    ctx.fill()
                }
            }

            Rectangle {
                id: tube
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 20
                height: 3
                radius: 1
                color: neon.lit ? "#f2f8ff" : "#8a9298"
                border.width: 1
                border.color: neon.lit ? "#c8dcff" : "#6a7278"
            }

            Rectangle {
                width: 6
                height: 8
                radius: 1
                color: "#b8c0c4"
                border.color: "#6a7278"
                border.width: 1
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: 2
            }

            Rectangle {
                width: 6
                height: 8
                radius: 1
                color: "#b8c0c4"
                border.color: "#6a7278"
                border.width: 1
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                anchors.rightMargin: 2
            }

            MouseArea {
                anchors.fill: parent
                anchors.margins: -8
                cursorShape: Qt.PointingHandCursor
                onClicked: neon.lit = !neon.lit
            }
        }

        ShelfButton {
            id: add
            objectName: "shelf.add"
            z: 9
            width: Math.max(implicitWidth, gutenberg.implicitWidth)
            x: parent.width - 18 - width
            y: root.narrow ? heading.y + heading.height + 8 : 16
            pal: root.roomPal
            primary: true
            text: Lang.t("Add a book")
            onClicked: root.openAdd()
        }

        ShelfButton {
            id: gutenberg
            objectName: "shelf.gutenberg"
            z: 9
            width: add.width
            x: add.x
            y: add.y + add.height
            pal: root.roomPal
            primary: true
            text: Lang.t("Public Domain Books")
            onClicked: root.openGutenberg()
        }

        Row {
            id: heading
            z: 9
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.topMargin: 12
            anchors.leftMargin: 18
            width: root.narrow ? parent.width - 36 : add.x - 12 - 18
            spacing: 12

            Image {
                id: brand
                objectName: "shelfIcon"
                width: 48
                height: 48
                fillMode: Image.PreserveAspectFit
                asynchronous: false
                cache: false
                source: "shelf-icon.png"
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                width: heading.width - brand.width - heading.spacing

                Text {
                    text: Lang.t("Parallel Shelf")
                    color: "#f5fbff"
                    font.pixelSize: 26
                    font.family: "Georgia"
                    font.letterSpacing: 0.4
                    style: Text.Outline
                    styleColor: "#071018"
                }

                Text {
                    width: parent.width
                    wrapMode: Text.WordWrap
                    color: "#f5fbff"
                    font.pixelSize: 14
                    font.family: "Public Sans"
                    style: Text.Outline
                    styleColor: "#071018"
                    text: Lang.t("A public library where anyone can add books.")
                }
            }
        }

        Text {
            id: noticeText
            objectName: "shelf.notice"
            z: 9
            x: 18
            y: root.narrow ? gutenberg.y + gutenberg.height + 6 : heading.y + heading.height + 6
            width: root.narrow ? parent.width - 36 : add.x - 18
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            color: "#f5fbff"
            font.pixelSize: 12
            font.family: "Public Sans"
            style: Text.Outline
            styleColor: "#071018"
            visible: root.notice.length > 0
            text: Lang.t(root.notice)
        }

        ShelfField {
            id: search
            objectName: "shelf.search"
            z: 9
            anchors.left: parent.left
            anchors.right: viewSwitch.left
            y: root.narrow ? (noticeText.visible ? noticeText.y + noticeText.height : gutenberg.y + gutenberg.height) + 10
                           : Math.max(96, gutenberg.y + gutenberg.height + 6,
                                      noticeText.visible ? noticeText.y + noticeText.height + 6 : 0)
            anchors.leftMargin: 18
            anchors.rightMargin: 8
            pal: root.roomPal
            placeholder: Lang.t("Search titles and authors")
            onTextChanged: {
                root.query = text
                root.refresh()
            }
        }

        // Covers | Spines, as two of the Logos buttons (the one shown is active).
        Row {
            id: viewSwitch
            objectName: "shelf.viewSwitch"
            z: 9
            anchors.right: parent.right
            anchors.rightMargin: 18
            y: search.y
            height: search.height
            spacing: 4

            ShelfButton {
                objectName: "shelf.view.available"
                height: viewSwitch.height
                pal: root.roomPal
                compact: true
                active: library.showReach
                text: Lang.t("Available")
                Accessible.role: Accessible.Button
                Accessible.name: "Show which books are available"
                onClicked: library.showReach = !library.showReach
            }

            ShelfButton {
                id: coversBtn
                objectName: "shelf.view.covers"
                height: viewSwitch.height
                pal: root.roomPal
                compact: true
                active: root.shelfView !== "spines"
                text: Lang.t("Covers")
                Accessible.role: Accessible.Button
                Accessible.name: "Covers"
                onClicked: root.setShelfView("covers")
            }

            ShelfButton {
                id: spinesBtn
                objectName: "shelf.view.spines"
                height: viewSwitch.height
                pal: root.roomPal
                compact: true
                active: root.shelfView === "spines"
                text: Lang.t("Spines")
                Accessible.role: Accessible.Button
                Accessible.name: "Spines"
                onClicked: root.setShelfView("spines")
            }
        }

        PlayerBar {
            id: playerBar
            z: 9
            anchors.bottom: parent.bottom
            width: parent.width
            visible: root.listening !== null
            pal: root.pal
            work: root.listening
            player: root.player
            note: root.listeningNote
            fetching: root.listeningPath ? 0 : library.fetchProgress
            saving: !!(library.saveBusy && root.saving && root.listening && root.saving.id === root.listening.id)
            onDownloadRequested: function (w) { root.askDownload(w) }
            onClosed: root.closePlayer()
        }
    }

    // The room, over the two bookcases and under every panel: the reader, the
    // Add form, the dialogs and the Dashboard open on top of it unchanged.
    Loader {
        id: room3d
        objectName: "shelf.room"
        anchors.fill: parent
        active: root.roomOpen
        // Reading the room's file takes seconds, at every opening where compiled files are not kept: not in this window's own
        // time, or it stands still meanwhile and the pointer spins.
        asynchronous: true
        source: "room/Room.qml"
        onLoaded: {
            item.privacy = library.privacy
            item.shelf = root
            item.forceActiveFocus()
        }
    }

    // Until the room is there: its ground, and the name. If its file cannot be read, what to do about it.
    Rectangle {
        objectName: "shelf.roomComing"
        anchors.fill: parent
        visible: room3d.active && (room3d.status === Loader.Loading || failed)
        readonly property bool failed: room3d.status === Loader.Error
        color: "#152521"
        MouseArea { anchors.fill: parent }
        Text { id: comingName; anchors.centerIn: parent; text: "Parallel Shelf"; color: "#F5F5EF"; font.family: "Georgia"; font.pixelSize: 30 }
        Column {
            visible: parent.failed
            anchors.horizontalCenter: parent.horizontalCenter; anchors.top: comingName.bottom; anchors.topMargin: 20; spacing: 18
            Text { width: Math.min(440, root.width - 40); wrapMode: Text.Wrap; horizontalAlignment: Text.AlignHCenter; color: "#B8BDB8"; font.family: "Public Sans"; font.pixelSize: 15
                   text: Lang.t("Parallel Shelf could not open. A file is missing or damaged. Your books are safe. Try again, or install it anew in Basecamp.") }
            ShelfButton { objectName: "shelf.roomAgain"; anchors.horizontalCenter: parent.horizontalCenter; pal: root.readerPal; primary: true; text: Lang.t("Try again")
                          onClicked: { root.roomOpen = false; Qt.callLater(function () { root.roomOpen = true }) } }
        }
    }

    // Dims the shelf behind a panel. A click outside the panel closes it.
    Rectangle {
        anchors.fill: parent
        color: "#aa1c2321"
        visible: root.adding || root.reading !== null || saveBrowse.picking

        MouseArea {
            anchors.fill: parent
            onWheel: function (wheel) { wheel.accepted = true }
            onClicked: {
                if (root.reading) root.closeReader()
                else if (saveBrowse.picking) {
                    saveBrowse.close()
                    root.saving = null
                } else if (!library.formSharing && !library.fetchingChain) root.adding = false
            }
        }
    }

    UploadPanel {
        id: upload
        onPickingChanged: {
            if (picking || !root.addingFromSearch) return
            root.addingFromSearch = false
            // A batch of free books opens its review list here: keep the Add form open for it.
            if (!chosen && !batchMode && !library.formSharing && !library.fetchingChain) {
                library.discardFetchedForAdd()
                root.adding = false
                reset()
            }
        }
        anchors.centerIn: parent
        visible: root.adding
        pal: root.formPal
        listFolder: function (path, done) { library.listFolder(path, done) }
        files: disk
        library: library
        busy: library.formSharing
        shareStage: library.shareStage
        progress: library.shareProgress
        batchSharing: library.batchSharing
        batchShareIndex: library.batchShareIndex
        batchShareTotal: library.batchShareTotal
        fetchingChain: library.fetchingChain
        chainStatus: library.chainFetchStatus
        chainProgress: library.chainFetchProgress
        onFetchChainRequested: function (query) {
            note = ""
            library.fetchForAdd(query)
        }
        onShare: function (title, author, source) {
            note = ""
            var meta = (upload.chainCid || upload.chainName)
                ? { chain: upload.chainCid, name: upload.chainName }
                : null
            library.share(title, author, source, meta)
        }
        onShareBatch: function (jobs) {
            library.startBatchShare(jobs)
        }
        onRemoveBatchItem: function (stagedPath) {
            library.discardStagedPath(stagedPath)
        }
        onCancel: {
            if (library.batchSharing) library.cancelBatchShare()
            if (library.formSharing) library.cancelShare()
            if (library.fetchingChain) library.cancelChainFetch()
            if (upload.batchMode)
                library.discardStagedPaths(Catalog.unsharedStagedPaths(upload.batchItems))
            library.discardFetchedForAdd()
            root.addingFromSearch = false
            root.adding = false
            // Never keep a picked file around for the next Add.
            upload.reset()
        }
        onPickRequested: {
            if (upload.hasDialog) {
                upload.openPicker()
                return
            }
            upload.showMoreWays = true      // the path field
            note = "Paste the full path above, or drop a file on this form."
        }
    }

    Browse {
        id: saveBrowse
        anchors.centerIn: parent
        width: Math.min(parent.width - 32, 460)
        height: Math.min(parent.height - 32, 520)
        pal: root.formPal
        saveFolder: true
        onFolderChosen: function (path) {
            var work = root.saving
            if (!work) return
            library.saveCopy(work)
        }
    }

    ReaderPanel {
        id: reader
        anchors.centerIn: parent
        anchors.verticalCenterOffset: framed ? -3 : 0       // the casing's foot is deeper than its rim
        visible: root.reading !== null
        pal: root.readerPal
        files: disk
        work: root.reading
        pages: root.readingPages
        note: root.readingNote
        pdfBytes: root.readingPdf
        progress: library.fetchProgress
        pdfUrl: root.readingPdfUrl
        pageHost: root
        pageSourceReady: root.readerSourceReady
        showingEpub: root.readingEpub
        textMode: root.readingTextMode
        textChapters: (root.readingEpubInfo && root.readingEpubInfo.chapters) ? root.readingEpubInfo.chapters : []
        textChapter: root.readingChapter
        chapterLoading: root.epubChapterLoading
        chapterPageCounts: root.epubPageCounts
        pageCountFailed: root.epubCountFailed
        onTextLayoutKeyChanged: if (root.readingEpub && root.readingEpubInfo) epubRecountSoon.restart()
        onChapterScreenRequested: function (chapterIndex, screenIndex, layoutWidth) {
            if (root.reading && root.readingEpub)
                root.loadEpubChapter(root.reading, chapterIndex, 0, false, 0, screenIndex, layoutWidth)
        }
        textFontSize: root.textFontSize
        nightPage: library.nightPage
        onNightPageRequested: function (on) { library.setNightPage(on) }
        isKept: (library.keptRev >= 0) && root.reading !== null && !root.isOwn(root.reading) && root.isKept(root.reading)
        canEdit: (library.keptRev >= 0) && root.reading !== null && (root.isOwn(root.reading) || !root.isKept(root.reading))
        canStopSharing: root.reading !== null && root.isOwn(root.reading)
        canRetry: root.readingFailed
        otherCopy: root.otherCopy
        stoppingShare: library.stoppingShare
        onClosed: root.closeReader()
        onRetryRequested: function (w) { if (w) root.open(w) }
        onEditRequested: function (w) { root.openEdit(w) }
        onRemoveFromShelfRequested: function (w) { if (w) library.removeKept(w) }
        onDownloadRequested: function (w) {
            root.readerSaveNote = ""
            root.askDownload(w)
        }
        saving: !!(root.saving && root.reading && root.saving.id === root.reading.id)
        saveBusy: library.saveBusy
        saveNote: root.readerSaveNote
        onStopSharingRequested: function (w) { root.openStopSharing(w) }
        onPdfPageReady: {
            paintWatch.stop()
            root.paintFailed = false
            if (String(root.readingNote).indexOf("Could not draw") === 0)
                root.readingNote = ""
        }
        onPageChanged: {
            if (!root.readingTextMode)
                root.savePagePosition(reader.page)
            if (root.reading && Catalog.isPdf(root.readingPdf) && !root.readingTextMode)
                root.paintCorePage(root.reading, reader.page)
        }
        onTextModeToggled: function (enabled) {
            root.togglePdfTextMode(enabled)
        }
        onFontSizeChangeRequested: function (newSize) {
            root.textFontSize = Catalog.clampFontSize(newSize)
            library.setSavedTextFontSize(root.textFontSize)
        }
        onChapterRequested: function (chapterIndex, goToEnd) {
            if (root.reading && root.readingEpub)
                root.loadEpubChapter(root.reading, chapterIndex, 0, goToEnd)
        }
        onTextPositionChanged: function (chapterIndex, blockIndex, blockPart, screenIndex, layoutWidth) {
            if (root.closingReader)
                return
            if (root.reading && root.reading.cid && root.readingEpub) {
                library.saveReadingPosition(root.reading.cid, chapterIndex, blockIndex, blockPart, screenIndex, layoutWidth)
            } else if (root.reading && root.readingTextMode && Catalog.isPdf(root.readingPdf)) {
                var cachedText = root.pdfTextCache && root.pdfTextCache[root.reading.cid]
                if (cachedText && cachedText.pageBlocks && cachedText.pageBlocks.length)
                    root.savePagePosition(Catalog.blockToPdfPage(cachedText.pageBlocks, blockIndex))
            }
        }
    }

    Rectangle {
        z: 25
        anchors.fill: parent
        color: "#aa1c2321"
        visible: root.editingWork !== null || root.stoppingWork !== null || root.choosingWork !== null || root.offersVoice

        MouseArea {
            anchors.fill: parent
            onWheel: function (wheel) { wheel.accepted = true }
            onClicked: {
                if (root.editingWork) root.closeEdit()
                else if (root.choosingWork) root.closeDownload()
                else if (root.stoppingWork && !library.stoppingShare) root.closeStopSharing()
                else if (root.offersVoice) library.answerVoice(false)
            }
        }
    }

    EditWorkDialog {
        id: editDialog
        z: 30
        anchors.centerIn: parent
        visible: root.editingWork !== null
        pal: root.formPal
        onSaveRequested: function (cid, title, author) {
            if (library.saveOverride(cid, title, author))
                root.closeEdit()
        }
        onUseOriginalRequested: function (cid) {
            library.clearOverride(cid)
            root.closeEdit()
        }
        onCancelRequested: root.closeEdit()
    }

    DownloadDialog {
        z: 30
        anchors.centerIn: parent
        visible: root.choosingWork !== null
        pal: root.formPal
        work: root.choosingWork
        privacy: library.privacy
        mixnetOffText: library.mixnetOff ? library.mixnetOffText : ""
        status: {
            var _rev = library.privateRev
            var cid = work ? work.cid : ""
            return library.privateFetches[cid] ? library.privateNote(cid) + library.privateFact(cid) : ""
        }
        onNormalRequested: root.downloadNormally()
        onPrivateRequested: root.downloadPrivately()
        onStopRequested: {
            library.cancelPrivate(work.cid)
            root.closeDownload()
        }
        onCloseRequested: root.closeDownload()
    }

    VoiceDialog {
        z: 30
        anchors.centerIn: parent
        visible: root.offersVoice
        pal: root.pal
        onCloseRequested: library.answerVoice(false)
        onDownloadRequested: { root.notice = "Her voice is on its way."; library.answerVoice(true, function (ok, words) { root.notice = words }) }
    }

    StopSharingDialog {
        id: stopDialog
        z: 30
        anchors.centerIn: parent
        visible: root.stoppingWork !== null
        pal: root.formPal
        work: root.stoppingWork
        busy: library.stoppingShare
        finished: root.stopFinished
        resultText: root.stopResultText
        resultOk: root.stopResultOk
        onConfirmRequested: function (w) {
            library.stopSharing(w)
        }
        onCancelRequested: root.closeStopSharing()
        onCloseRequested: root.closeStopSharing()
    }

    function setDashboardOpen(on) {
        if (on) {
            root.rebuildDashboard()
            if (!root.dashboardOpen && library && typeof library.stampLog === "function") {
                var hiddenN = 0
                var hr
                for (hr = 0; hr < (root.dashYours || []).length; hr++) {
                    if (root.dashYours[hr] && root.dashYours[hr].state === "hidden here") hiddenN++
                }
                var y = (root.dashYours ? root.dashYours.length : 0) - hiddenN
                var p = root.dashOthers ? root.dashOthers.length : 0
                var keptN = 0
                var r
                for (r = 0; r < (root.dashYours || []).length; r++) {
                    if (root.dashYours[r] && root.dashYours[r].kept)
                        keptN++
                }
                library.stampLog("Opened List of Books: " + y + " of yours"
                                 + (keptN ? (" (" + keptN + " kept)") : "")
                                 + (hiddenN ? (", " + hiddenN + " hidden here") : "")
                                 + ", " + p + " on Parallel Shelf.")
            }
            root.dashboardOpen = true
        } else {
            root.dashboardOpen = false
            root.dashYours = []             // (a row for every book: made anew when it opens)
            root.dashOthers = []
        }
    }

    Rectangle {
        z: 40
        anchors.fill: parent
        color: "#aa1c2321"
        visible: root.dashboardOpen
        MouseArea {
            anchors.fill: parent
            onWheel: function (wheel) { wheel.accepted = true }
            onClicked: root.setDashboardOpen(false)
        }
    }

    // The room's node computer, up close.
    Casing {
        id: dashboardWindow
        objectName: "shelf.dashboard.window"
        z: 41
        visible: root.dashboardOpen
        anchors.centerIn: parent
        width: Math.min(parent.width - 20, 900)
        height: Math.min(parent.height - 20, 680)

        DashboardPanel {
            id: dashboardPanel
            anchors.fill: dashboardWindow.glass
            pal: root.pal
            titleFont: room3d.item && room3d.item.serif ? room3d.item.serif : "Georgia"
            labelFont: room3d.item && room3d.item.mono ? room3d.item.mono : "Fira Code"
            labelWeight: room3d.item && room3d.item.labelWeight ? room3d.item.labelWeight : Font.DemiBold
            yours: root.dashYours
            others: root.dashOthers
            drop: library.dropFolder
            lib: library
            logText: library.syncLogText
            logRows: library.syncLogRows
            logCopyText: library.syncLogRows.length ? library.syncLogCopyText() : ""
            onCloseRequested: root.setDashboardOpen(false)
            onOpenRequested: function (w) {
                root.setDashboardOpen(false)
                root.open(w)
            }
            onDownloadRequested: function (w) {
                root.setDashboardOpen(false)
                root.askDownload(w)
            }
            onStopRequested: function (w) { root.openStopSharing(w) }
        }
    }

}

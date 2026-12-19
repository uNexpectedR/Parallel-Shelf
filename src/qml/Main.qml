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
    property string query: ""
    property var shown: []
    property var shownMine: []
    property var coverShown: ({})
    property var shownOthers: []
    property string notice: ""

    property bool adding: false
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
    property var readingChapterCache: ({})
    property int epubLoadGen: 0
    property bool readingTextMode: false
    // PDF/text page memory: false while pages load, so the reader's reset
    // to page 0 never overwrites the saved page.
    property bool readingPosReady: false
    property bool readingFailed: false
    property bool closingReader: false
    property var pdfTextCache: ({})
    property int pdfTextGen: 0
    property int textFontSize: 17
    property var listening: null
    property string listeningNote: ""
    property string listeningPath: ""
    property var editingWork: null
    property var stoppingWork: null
    property bool stopFinished: false
    property string stopResultText: ""
    property bool stopResultOk: true
    property bool dashboardOpen: false
    property var dashYours: []
    property var dashOthers: []
    property double dashClickReadyAt: 0

    readonly property var player: null
    property alias library: library
    property alias addButton: add
    property alias uploadPanel: upload
    property alias savePicker: saveBrowse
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

    function cardBar() {
        return findNamed(room, "cardSaveBar")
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

    signal coverRefreshRequested(string cid)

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

    function requestSandboxPage(cid, page, width, onDone) {
        cid = Catalog.cleanText(cid, 200)
        var n = Math.max(0, Math.floor(Number(page) || 0))
        var w = Math.max(400, Math.min(2400, Math.floor(Number(width) || 640)))
        var api = root.sandboxImagesApi()
        if (!cid || !api) {
            if (typeof onDone === "function")
                onDone({ ok: false, source: "", code: "error", reason: "Could not draw this page." })
            return
        }
        var reg = root.ensureSandboxRegistry()
        var key = SandboxImg.pageCacheKey(cid, n, w)
        var cached = SandboxImg.lookupCachedSandboxImage(reg, key)
        if (cached) {
            root.retainSandboxImageUrl(cached)
            if (typeof onDone === "function")
                onDone({ ok: true, source: cached, code: "ok", reason: "" })
            return
        }
        var existing = SandboxImg.safeMapGet(root.sandboxImageInFlight, key)
        if (existing) {
            if (typeof onDone === "function")
                existing.push(onDone)
            return
        }
        var waiters = typeof onDone === "function" ? [onDone] : []
        SandboxImg.safeMapSet(root.sandboxImageInFlight, key, waiters)

        function deliver(resolved) {
            var list = SandboxImg.safeMapGet(root.sandboxImageInFlight, key) || waiters
            SandboxImg.safeMapDelete(root.sandboxImageInFlight, key)
            if (!list.length) return
            if (resolved && resolved.ok && resolved.source) {
                var r
                for (r = 0; r < list.length; r++)
                    root.retainSandboxImageUrl(resolved.source)
            }
            var i
            for (i = 0; i < list.length; i++) {
                try {
                    list[i](resolved)
                } catch (e) {
                    if (resolved && resolved.ok && resolved.source)
                        root.releaseSandboxImageUrl(resolved.source)
                }
            }
        }

        disk.renderPageDataUrl(cid, n, w, function (dataUrl, err) {
            var liveApi = root.sandboxImagesApi()
            if (!liveApi) {
                deliver({ ok: false, source: "", code: "error", reason: "Could not draw this page." })
                return
            }
            var hit = SandboxImg.lookupCachedSandboxImage(reg, key)
            if (hit) {
                deliver({ ok: true, source: hit, code: "ok", reason: "" })
                return
            }
            if (!dataUrl) {
                deliver({ ok: false, source: "", code: "error", reason: String(err || "") })
                return
            }
            var curList = SandboxImg.safeMapGet(root.sandboxImageInFlight, key) || waiters
            if (!curList.length) {
                SandboxImg.safeMapDelete(root.sandboxImageInFlight, key)
                return
            }
            var res = SandboxImg.resolveSandboxDataUrl(dataUrl, function (u) {
                return liveApi.sourceFor(u)
            })
            if (res.ok && res.source)
                SandboxImg.registerSandboxImage(reg, key, res.source)
            deliver(res)
        })
    }

    function requestShelfCover(work, kind, onDone) {
        var cid = Catalog.cleanText(work && work.cid, 200)
        var api = root.sandboxImagesApi()
        if (!cid || !api || (kind !== "pdf" && kind !== "epub")) {
            if (typeof onDone === "function")
                onDone({ ok: false, source: "", code: "error", reason: "cover unavailable" })
            return
        }
        var reg = root.ensureSandboxRegistry()
        var cacheKey = kind === "pdf" ? SandboxImg.pageCacheKey(cid, 0, 640) : SandboxImg.epubCoverCacheKey(cid)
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

    function pumpShelfCovers() {
        while (root.coverJobsActive < root.coverJobsMax && (root.coverJobs || []).length) {
            var jobs = root.coverJobs.slice()
            var job = jobs.shift()
            root.coverJobs = jobs
            root.runShelfCover(job)
        }
    }

    function runShelfCover(job) {
        root.coverJobsActive++
        var settled = false
        function settle(res) {
            if (settled) return
            settled = true
            root.coverJobsActive = Math.max(0, root.coverJobsActive - 1)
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
            root.requestSandboxPage(cid, 0, 640, onDone)
        else
            root.requestSandboxEpubCover(cid, onDone)
    }

    function requestCatalogCover(work, onDone) {
        var coverCid = Catalog.cleanText(work && work.cover, 200)
        var inlinePng = Catalog.cleanInlineCover(work && work.coverPng)
        var api = root.sandboxImagesApi()
        if ((!coverCid && !inlinePng) || !api) {
            if (typeof onDone === "function")
                onDone({ ok: false, source: "", code: "error", reason: "cover unavailable" })
            return
        }
        var reg = root.ensureSandboxRegistry()
        if (inlinePng) {
            var inlineKey = "coverpng:" + inlinePng.substring(0, 48)
            var inlineHit = SandboxImg.lookupCachedSandboxImage(reg, inlineKey)
            if (inlineHit) {
                root.retainSandboxImageUrl(inlineHit)
                if (typeof onDone === "function")
                    onDone({ ok: true, source: inlineHit, code: "ok", reason: "" })
                return
            }
            var dataUrl = Catalog.inlineCoverDataUrl(inlinePng)
            var inlineRes = SandboxImg.resolveSandboxDataUrl(dataUrl, function (u) {
                return api.sourceFor(u)
            })
            if (inlineRes.ok && inlineRes.source) {
                SandboxImg.registerSandboxImage(reg, inlineKey, inlineRes.source)
                root.retainSandboxImageUrl(inlineRes.source)
                if (typeof onDone === "function")
                    onDone({ ok: true, source: inlineRes.source, code: "ok", reason: "" })
                return
            }
        }
        if (!coverCid || !library || typeof library.fetchCatalogCover !== "function") {
            if (typeof onDone === "function")
                onDone({ ok: false, source: "", code: "error", reason: "cover unavailable" })
            return
        }
        var key = "cover:" + coverCid
        var cached = SandboxImg.lookupCachedSandboxImage(reg, key)
        if (cached) {
            root.retainSandboxImageUrl(cached)
            if (typeof onDone === "function")
                onDone({ ok: true, source: cached, code: "ok", reason: "" })
            return
        }
        var existing = SandboxImg.safeMapGet(root.sandboxImageInFlight, key)
        if (existing) {
            if (typeof onDone === "function")
                existing.push(onDone)
            return
        }
        var waiters = typeof onDone === "function" ? [onDone] : []
        SandboxImg.safeMapSet(root.sandboxImageInFlight, key, waiters)

        function deliver(resolved) {
            var list = SandboxImg.safeMapGet(root.sandboxImageInFlight, key) || waiters
            SandboxImg.safeMapDelete(root.sandboxImageInFlight, key)
            if (!list.length) return
            if (resolved && resolved.ok && resolved.source) {
                var r
                for (r = 0; r < list.length; r++)
                    root.retainSandboxImageUrl(resolved.source)
            }
            var i
            for (i = 0; i < list.length; i++) {
                try {
                    list[i](resolved)
                } catch (e) {
                    if (resolved && resolved.ok && resolved.source)
                        root.releaseSandboxImageUrl(resolved.source)
                }
            }
        }

        library.fetchCatalogCover(coverCid, function (path) {
            var liveApi = root.sandboxImagesApi()
            if (!liveApi || !path) {
                deliver({ ok: false, source: "", code: "error", reason: "cover unavailable" })
                return
            }
            var hit = SandboxImg.lookupCachedSandboxImage(reg, key)
            if (hit) {
                deliver({ ok: true, source: hit, code: "ok", reason: "" })
                return
            }
            if (!disk || typeof disk.readAll !== "function") {
                deliver({ ok: false, source: "", code: "error", reason: "cover unavailable" })
                return
            }
            disk.readAll(path, 0, function () {}, function (bytes) {
                var dataUrl = ""
                if (Catalog.isPng(bytes))
                    dataUrl = "data:image/png;base64," + Catalog.b64encode(bytes)
                else if (Catalog.isJpeg(bytes))
                    dataUrl = "data:image/jpeg;base64," + Catalog.b64encode(bytes)
                if (!dataUrl) {
                    deliver({ ok: false, source: "", code: "error", reason: "cover unavailable" })
                    return
                }
                var res = SandboxImg.resolveSandboxDataUrl(dataUrl, function (u) {
                    return liveApi.sourceFor(u)
                })
                if (res.ok && res.source)
                    SandboxImg.registerSandboxImage(reg, key, res.source)
                deliver(res)
            })
        })
    }

    function requestSandboxEpubCover(cid, onDone) {
        cid = Catalog.cleanText(cid, 200)
        var api = root.sandboxImagesApi()
        if (!cid || !api) {
            if (typeof onDone === "function")
                onDone({ ok: false, source: "", code: "error", reason: "cover unavailable" })
            return
        }
        var reg = root.ensureSandboxRegistry()
        var key = SandboxImg.epubCoverCacheKey(cid)
        var cached = SandboxImg.lookupCachedSandboxImage(reg, key)
        if (cached) {
            root.retainSandboxImageUrl(cached)
            if (typeof onDone === "function")
                onDone({ ok: true, source: cached, code: "ok", reason: "" })
            return
        }
        var existing = SandboxImg.safeMapGet(root.sandboxImageInFlight, key)
        if (existing) {
            if (typeof onDone === "function")
                existing.push(onDone)
            return
        }
        var waiters = typeof onDone === "function" ? [onDone] : []
        SandboxImg.safeMapSet(root.sandboxImageInFlight, key, waiters)

        function deliver(resolved) {
            var list = SandboxImg.safeMapGet(root.sandboxImageInFlight, key) || waiters
            SandboxImg.safeMapDelete(root.sandboxImageInFlight, key)
            if (!list.length) return
            if (resolved && resolved.ok && resolved.source) {
                var r
                for (r = 0; r < list.length; r++)
                    root.retainSandboxImageUrl(resolved.source)
            }
            var i
            for (i = 0; i < list.length; i++) {
                try {
                    list[i](resolved)
                } catch (e) {
                    if (resolved && resolved.ok && resolved.source)
                        root.releaseSandboxImageUrl(resolved.source)
                }
            }
        }

        disk.epubInfo(cid, function (info, err) {
            var liveApi = root.sandboxImagesApi()
            if (!liveApi) {
                deliver({ ok: false, source: "", code: "error", reason: "cover unavailable" })
                return
            }
            var hit = SandboxImg.lookupCachedSandboxImage(reg, key)
            if (hit) {
                deliver({ ok: true, source: hit, code: "ok", reason: "" })
                return
            }
            var dataUrl = (info && typeof info.coverDataUrl === "string") ? info.coverDataUrl : ""
            if (!dataUrl) {
                deliver({ ok: false, source: "", code: "not_found", reason: String(err || "") })
                return
            }
            var curList = SandboxImg.safeMapGet(root.sandboxImageInFlight, key) || waiters
            if (!curList.length) {
                SandboxImg.safeMapDelete(root.sandboxImageInFlight, key)
                return
            }
            var res = SandboxImg.resolveSandboxDataUrl(dataUrl, function (u) {
                return liveApi.sourceFor(u)
            })
            if (res.ok && res.source)
                SandboxImg.registerSandboxImage(reg, key, res.source)
            deliver(res)
        })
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

    Keys.onEscapePressed: {
        if (editingWork) {
            closeEdit()
        } else if (stoppingWork) {
            if (!library.stoppingShare) closeStopSharing()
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
        } else if (saveBrowse.picking) {
            saveBrowse.close()
            saving = null
        } else if (adding && upload.picking) {
            if (upload.picker) upload.picker.close()
        } else if (adding && !library.sharing && !library.fetchingChain) adding = false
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
        name = String(name || "")
        if (!name || name.indexOf("/") >= 0 || name.indexOf(":") >= 0
                || name.indexOf("..") >= 0 || name.indexOf("file") === 0
                || name.indexOf("data") === 0)
            return ""
        var u = String(Qt.resolvedUrl(name) || "")
        if (u.indexOf("file:") === 0) {
            u = u.replace(/^file:\/\//i, "")
            if (u.indexOf("localhost/") === 0)
                u = u.substring("localhost".length)
            try { u = decodeURIComponent(u) } catch (e) {}
        }
        if (u.charAt(0) === "/" && u.indexOf(".png") > 0 && u.indexOf(":") < 0)
            return u
        return ""
    }

    function paintCover(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || !disk)
            return
        if (root.hasSandboxImagesApi()) {
            root.coverRefreshRequested(cid)
            return
        }
        if (typeof disk.renderPage !== "function")
            return
        var key = Catalog.holdName(cid)
        if (key)
            console.log("parallel-shelf: cover wanted " + key)
        disk.renderPage(cid, 0, 640, function () {}, { pathFor: root.pathFor })
    }

    function paintAllCovers() {
        var i
        for (i = 0; i < library.works.length; i++) {
            var w = library.works[i]
            if (!w || !w.cid) continue
            var ext = Catalog.extensionOf(w.filename)
            if (ext === "pdf" || (ext === "epub" && root.hasSandboxImagesApi()))
                root.paintCover(w.cid)
        }
    }

    function isOwn(work) {
        return !!(library && library.isMine(work))
    }

    function isKept(work) {
        return !!(library && library.isKept(work))
    }

    function sameWorkItem(a, b) {
        if (a === b) return true
        if (!a || !b) return false
        return String(a.id || "") === String(b.id || "")
            && String(a.cid || "") === String(b.cid || "")
            && String(a.title || "") === String(b.title || "")
            && String(a.author || "") === String(b.author || "")
            && String(a.origTitle || "") === String(b.origTitle || "")
            && String(a.origAuthor || "") === String(b.origAuthor || "")
            && String(a.filename || "") === String(b.filename || "")
            && String(a.kind || "") === String(b.kind || "")
            && Number(a.size || 0) === Number(b.size || 0)
            && Number(a.addedAt || 0) === Number(b.addedAt || 0)
            && String(a.chain || "") === String(b.chain || "")
            && String(a.name || "") === String(b.name || "")
            && !!a.mine === !!b.mine
            && !!a.kept === !!b.kept
            && !!a.edited === !!b.edited
            && String(a.source || "") === String(b.source || "")
            && String(a.holdPath || "") === String(b.holdPath || "")
            && String(a.cover || "") === String(b.cover || "")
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
        if (ext === "pdf") key = SandboxImg.pageCacheKey(cid, 0, 640)
        else if (ext === "epub") key = SandboxImg.epubCoverCacheKey(cid)
        if (key)
            add(SandboxImg.lookupCachedSandboxImage(root.sandboxImageRegistry, key))
        var coverCid = Catalog.cleanText(work.cover, 200)
        if (coverCid)
            add(SandboxImg.lookupCachedSandboxImage(root.sandboxImageRegistry, "cover:" + coverCid))
        var inlinePng = Catalog.cleanInlineCover(work.coverPng)
        if (inlinePng)
            add(SandboxImg.lookupCachedSandboxImage(root.sandboxImageRegistry,
                "coverpng:" + inlinePng.substring(0, 48)))
        return urls
    }

    function cachedCoverUrlForWork(work) {
        var urls = root.cachedCoverUrlsForWork(work)
        return urls.length ? urls[0] : ""
    }

    // A card stays invisible until its cover picture has arrived. Cards still
    // waiting go last, so they read as empty shelf space instead of gaps.
    function noteCoverReady(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || root.coverShown[cid]) return
        var next = {}
        var k
        for (k in root.coverShown) next[k] = true
        next[cid] = true
        root.coverShown = next
        Qt.callLater(root.refresh)
    }

    function coverReadyFirst(list) {
        var ready = []
        var waiting = []
        var i
        for (i = 0; i < list.length; i++) {
            var cid = Catalog.cleanText(list[i] && list[i].cid, 200)
            if (cid && root.coverShown[cid]) ready.push(list[i])
            else waiting.push(list[i])
        }
        return ready.concat(waiting)
    }

    function refresh() {
        var listedWorks = Catalog.filterWithdrawn(library.works, library.savedWithdrawn)
        // A book with nothing to draw a cover from stays off both shelves.
        if (typeof library.checkCoverFiles === "function") {
            library.checkCoverFiles(listedWorks)
            listedWorks = listedWorks.filter(function (w) { return library.hasPreview(w) })
        }
        var visibleWorks = library.displayWorks(listedWorks)
        var ownMine = []
        var keptMine = []
        var others = []
        var i
        for (i = 0; i < visibleWorks.length; i++) {
            var w = visibleWorks[i]
            if (!Catalog.matches(w, query))
                continue
            if (root.isOwn(w)) {
                if (w.kept) {
                    var ownCopy = {}
                    var ok
                    for (ok in w) ownCopy[ok] = w[ok]
                    delete ownCopy.kept
                    ownMine.push(ownCopy)
                } else {
                    ownMine.push(w)
                }
            } else if (root.isKept(w)) {
                var keptCopy = {}
                var k
                for (k in w) keptCopy[k] = w[k]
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
        var combined = Catalog.uniqueCards(mine.concat(others))
        var nextMine = []
        var nextOthers = []
        for (i = 0; i < combined.length; i++) {
            var card = combined[i]
            var cardCid = card && card.cid ? String(card.cid) : ""
            if (cardCid && mineCids[cardCid]) nextMine.push(card)
            else nextOthers.push(card)
        }
        nextMine = root.coverReadyFirst(Catalog.byAddTime(nextMine))
        nextOthers = root.coverReadyFirst(Catalog.byAddTime(nextOthers))
        var nextShown = nextMine.concat(nextOthers)
        var mineChanged = !root.sameWorkList(shownMine, nextMine)
        var othersChanged = !root.sameWorkList(shownOthers, nextOthers)

        var survivingCids = {}
        for (i = 0; i < nextMine.length; i++) {
            if (nextMine[i] && nextMine[i].cid)
                survivingCids[Catalog.cleanText(nextMine[i].cid, 200)] = true
        }
        for (i = 0; i < nextOthers.length; i++) {
            if (nextOthers[i] && nextOthers[i].cid)
                survivingCids[Catalog.cleanText(nextOthers[i].cid, 200)] = true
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
        root.rebuildDashboard()
        root.paintAllCovers()
    }

    function dashRowFor(work, state, canStop) {
        var shownWork = (library && typeof library.displayWork === "function")
            ? (library.displayWork(work) || work) : work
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
        var mine = shownMine || []
        for (i = 0; i < mine.length; i++) {
            var w = mine[i]
            if (!w || !w.cid) continue
            var cid = String(w.cid)
            seen[cid] = true
            if (root.isOwn(w) || root.isKept(w))
                yours.push(root.dashRowFor(w, "sharing", true))
            else
                yours.push(root.dashRowFor(w, "Living on Parallel Shelf", false))
        }
        var hidden = (library && typeof library.hiddenCardList === "function")
            ? library.hiddenCardList() : []
        for (i = 0; i < hidden.length; i++) {
            var h = hidden[i]
            if (!h || !h.cid || seen[String(h.cid)]) continue
            seen[String(h.cid)] = true
            yours.push(root.dashRowFor(h, "hidden here", false))
        }
        var para = shownOthers || []
        for (i = 0; i < para.length; i++) {
            var o = para[i]
            if (!o || !o.cid || seen[String(o.cid)]) continue
            others.push(root.dashRowFor(o, "Living on Parallel Shelf", false))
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
        if (library.deliveryNetwork)
            del += " · " + library.deliveryNetwork
        if (library.deliveryConnection)
            del += " · " + library.deliveryConnection
        else if (library.historyWaitingConnected)
            del += " · waiting"
        return prefix + "Storage: " + words[library.storageState] + " · " + del
    }

    function mineEmptyLine() {
        if (root.query) return "Nothing of yours matches that search."
        return "Nothing here yet. Use Add to the shelf to share a book."
    }

    function othersEmptyLine() {
        if (root.query) return "Nothing from others matches that search."
        if (library.deliveryState === "starting") return "Looking for books from others…"
        if (library.deliveryState === "down") return "Logos Delivery is not running, so books from others cannot load."
        if (library.reconnectNeeded) return "Could not load books from others."
        return "No books from others yet."
    }

    function shelfNeedsRetry() {
        if (!library)
            return false
        if (library.storageState === "down" || library.deliveryState === "down")
            return true
        if (library.reconnectNeeded)
            return true
        return false
    }

    function retryShelf() {
        if (library && typeof library.reconnectNow === "function")
            library.reconnectNow(true)
    }

    function othersSyncing() {
        if (!library)
            return false
        if (library.deliveryState === "starting")
            return true
        if (library.deliveryState === "down")
            return false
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
        var count = library.works.length
        return count + (count === 1 ? " book" : " books")
    }

    function emptyTitle() {
        if (library.works.length) return "Nothing matches that search"
        if (library.storageState === "starting" || library.deliveryState === "starting") return "Looking for the shelf…"
        if (library.storageState === "down" && library.deliveryState === "down") return "The shelf cannot be reached"
        return "Nothing on the shelf yet"
    }

    function emptyBody() {
        if (library.works.length) return "Try another title or author."
        if (library.storageState === "starting" || library.deliveryState === "starting")
            return "Starting Logos Storage and Logos Delivery."
        if (library.storageState === "down" && library.deliveryState === "down")
            return "Logos Storage and Logos Delivery are not running. Parallel Shelf needs both, and it will not show made-up titles in their place."
        if (library.deliveryState === "down")
            return "Logos Delivery is not running. Use Retry."
        if (library.storageState === "down")
            return "Logos Storage is not running, so a file cannot be Shared. Use Retry."
        if (library.reconnectNeeded)
            return "The shelf did not load. Use Retry, or wait for the next reconnect."
        return "Choose a file to add a book. Books you Share stand on Your Shelf. Books other people Share stand on Parallel Shelf."
    }

    property int paintGen: 0
    property int paintTimeoutMs: 30000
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
            root.requestSandboxPage(work.cid, page, 640, function (res) {
                var gotUrl = (res && res.ok && res.source) ? String(res.source) : ""
                if (gen !== root.paintGen || !root || !root.isOpen(root.reading, work)) {
                    if (gotUrl)
                        root.releaseSandboxImageUrl(gotUrl)
                    return
                }
                if (gotUrl && SandboxImg.isSandboxImageUrl(gotUrl)) {
                    var prev = root.activeReaderSandboxUrl
                    root.activeReaderSandboxUrl = gotUrl
                    root.readingNote = ""
                    root.readingPdfUrl = gotUrl
                    if (prev)
                        root.releaseSandboxImageUrl(prev)
                    return
                }
                var msg = String((res && res.reason) || "")
                if (Catalog.isTimeoutError(msg) && paintWatch.running)
                    return
                paintWatch.stop()
                root.paintFailed = true
                if (msg.indexOf("Could not draw") === 0)
                    root.readingNote = msg
                else if (msg.indexOf("No local copy") >= 0)
                    root.readingNote = "Could not draw this page."
                else if (msg)
                    root.readingNote = "Could not draw this page. " + msg
                else
                    root.readingNote = "Could not draw this page."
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
            paintWatch.stop()
            root.paintFailed = true
            if (msg.indexOf("Could not draw") === 0)
                root.readingNote = msg
            else if (msg.indexOf("No local copy") >= 0)
                root.readingNote = "Could not draw this page."
            else if (msg)
                root.readingNote = "Could not draw this page. " + msg
            else
                root.readingNote = "Could not draw this page."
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
            paintWatch.stop()
            root.paintFailed = true
            if (msg.indexOf("Could not draw") === 0)
                root.readingNote = msg
            else if (msg.indexOf("No local copy") >= 0)
                root.readingNote = "Could not draw this page."
            else
                root.readingNote = "Could not draw this page. " + msg
        })
    }

    function paintCorePage(work, page) {
        if (!work || !Catalog.isPdf(root.readingPdf)) return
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
                root.readingNote = err || "Could not open this EPUB."
                return
            }
            root.readingEpubInfo = info
            if (info.coverDataUrl && root.hasSandboxImagesApi())
                root.paintCover(work.cid)
            var savedPos = library.savedReadingPosition(work.cid)
            var startChapter = savedPos
                ? Math.max(0, Math.min(info.chapters.length - 1, savedPos.chapter))
                : 0
            var startBlock = savedPos ? Math.max(0, savedPos.block) : 0
            var startPart = savedPos ? Math.max(0, savedPos.part || 0) : 0
            var startScreen = (savedPos && savedPos.screen !== undefined && savedPos.width > 0)
                ? Math.max(0, savedPos.screen) : -1
            var startWidth = (savedPos && savedPos.width > 0) ? savedPos.width : 0
            root.loadEpubChapter(work, startChapter, startBlock, false, startPart, startScreen, startWidth)
        })
    }

    function loadEpubChapter(work, chapterIdx, targetBlock, goToEnd, targetPart, targetScreen, targetWidth) {
        if (!work || !root.isOpen(root.reading, work) || !root.readingEpubInfo) return
        var chapters = root.readingEpubInfo.chapters || []
        if (chapterIdx < 0 || chapterIdx >= chapters.length) return
        var gen = ++root.epubLoadGen
        root.readingChapter = chapterIdx
        var cached = root.readingChapterCache[chapterIdx]
        if (cached && cached.length) {
            root.readingNote = ""
            reader.setTextBlocks(cached, targetBlock || 0, !!goToEnd, targetPart || 0, targetScreen, targetWidth)
            return
        }
        root.readingNote = "Loading chapter…"
        disk.epubChapter(work.cid, chapterIdx, function (ch, err) {
            if (gen !== root.epubLoadGen || !root.isOpen(root.reading, work))
                return
            if (!ch || !ch.blocks || !ch.blocks.length) {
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
        var saved = library.savedReadingPosition(work.cid)
        var target = saved ? Math.max(0, Math.min(n - 1, saved.chapter)) : 0
        if (target > 0 && reader.page !== target)
            reader.page = target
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
            pdfTextGen++
            reading = work
            readingPages = []
            readingNote = "Opening…"
            readingFailed = false
            readingPdf = ""
            root.clearReaderPdfUrl()
            readingPath = ""
            readingEpub = Catalog.isEpub(work.filename)
            readingPosReady = false
            readerSaveNote = ""
            readingEpubInfo = null
            readingChapter = 0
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

    function download(work) {
        if (!work) return
        if (library && typeof library.filledWork === "function")
            work = library.filledWork(work) || work
        if (library && typeof library.displayWork === "function")
            work = library.displayWork(work) || work
        saving = work
        library.saveCopy(work)
    }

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
        pdfTextGen++
        reading = null
        readingEpub = false
        readingPages = []
        readingPdf = ""
        root.clearReaderPdfUrl()
        readingPath = ""
        readingNote = ""
        readingFailed = false
        readingEpubInfo = null
        readingChapter = 0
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
        onCoverFileRevChanged: root.refresh()

        onCatalogCoverReady: function (coverCid) {
            coverCid = Catalog.cleanText(coverCid, 200)
            if (!coverCid)
                return
            var listed = library.works || []
            var i
            for (i = 0; i < listed.length; i++) {
                if (listed[i] && Catalog.cleanText(listed[i].cover, 200) === coverCid
                        && listed[i].cid)
                    root.coverRefreshRequested(String(listed[i].cid))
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

        onStopShareDone: function (cid, title, ok, message) {
            if (root.reading && root.reading.cid && String(root.reading.cid) === String(cid))
                root.closeReader()
            if (root.listening && root.listening.cid && String(root.listening.cid) === String(cid))
                root.closePlayer()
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

        onChainFetchReady: function (stagedPath, size, chainCid, lnsName, sourceLabel) {
            upload.applyChainFile(stagedPath, size, chainCid, lnsName, sourceLabel)
        }

        onChainFetchFailed: function (why) {
            upload.note = why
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
                root.readingNote = note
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
                root.readingNote = "Could not fetch this book. Logos Storage returned an empty file."
                return
            }
            root.readingPdf = pdf
            root.setReadingPages(work, Catalog.isPdf(pdf) ? Catalog.pdfPages(pdf) : Catalog.paginate(pdf, Catalog.PAGE_CHARS))
            if (!root.readingPages.length) {
                root.readingNote = "Could not fetch this book. Logos Storage returned an empty file."
                return
            }
            root.readingNote = ""
            if (!Catalog.isPdf(pdf)) return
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
            if (!root.isOpen(root.reading, work)) return
            root.readingPath = path || ""
            root.readingEpub = true
            root.loadEpubBook(work)
        }

        onFileReady: function (work, path) {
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
                        : "Could not fetch this book. Logos Storage returned an empty file."
                    return
                }
                root.readingNote = "Could not fetch this book. Logos Storage returned an empty file."
            }
        }

        onFetchFailed: function (work, why) {
            var note = String(why || "")
            if (root.isOpen(root.reading, work))
                root.readingFailed = true
            if (library.isMine(work) && note.indexOf("Choose file") >= 0) {
                if (root.isOpen(root.listening, work)) root.listeningNote = Catalog.CHOOSE_AGAIN
                else if (root.isOpen(root.reading, work)) root.readingNote = Catalog.CHOOSE_AGAIN
                return
            }
            if (note === Catalog.OFFLINE_BOOK || note === Catalog.STALLED_BOOK || note === Catalog.CHAIN_MODULES_MISSING) {
                if (root.isOpen(root.listening, work)) root.listeningNote = note
                else if (root.isOpen(root.reading, work)) root.readingNote = note
                return
            }
            if (root.isOpen(root.listening, work)) root.listeningNote = "Could not fetch this audiobook. " + why
            else if (root.isOpen(root.reading, work)) root.readingNote = "Could not fetch this book. " + why
        }

        onWorkAvailable: function (work) {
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
            root.saving = null
            var name = Catalog.fileNameOf(path) || Catalog.saveName(work)
            var msg = "Saved to Downloads/Parallel Shelf/" + name
            root.notice = msg
            if (root.listening && work && root.listening.id === work.id)
                root.listeningNote = msg
            if (root.reading && work && root.reading.id === work.id)
                root.readerSaveNote = msg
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
                   ? Math.max(0, parent.width - 36 - 72)
                   : Math.min(implicitWidth, Math.max(0, parent.width - 36 - countText.implicitWidth - 84))
            elide: Text.ElideRight
            color: "#f5fbff"
            font.pixelSize: 12
            font.family: "Avenir Next"
            style: Text.Outline
            styleColor: "#071018"
            text: root.networkLine()
        }

        Text {
            id: dashboardToggle
            objectName: "shelf.dashboardToggle"
            z: 8
            anchors.left: statusText.right
            anchors.leftMargin: 10
            anchors.bottom: statusText.bottom
            color: "#d0e4f0"
            font.pixelSize: 12
            font.family: "Avenir Next"
            font.underline: true
            style: Text.Outline
            styleColor: "#071018"
            text: "Dashboard"
            MouseArea {
                anchors.fill: parent
                anchors.margins: -6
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
            anchors.leftMargin: 10
            anchors.bottom: statusText.bottom
            color: "#d0e4f0"
            font.pixelSize: 12
            font.family: "Avenir Next"
            font.underline: true
            style: Text.Outline
            styleColor: "#071018"
            text: "Retry"
            MouseArea {
                anchors.fill: parent
                anchors.margins: -6
                cursorShape: Qt.PointingHandCursor
                onClicked: root.retryShelf()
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
            font.family: "Avenir Next"
            style: Text.Outline
            styleColor: "#071018"
            text: root.bookCountLine()
        }

        Bookcase {
            id: leftCase
            objectName: "leftCase"
            pal: root.pal
            app: root
            library: root.library
            works: root.shownMine
            heading: "Your Shelf"
            emptyLine: root.mineEmptyLine()
            canRetry: (library.storageState === "down" || library.deliveryState === "down" || library.reconnectNeeded) && root.shownMine.length === 0
            onRetryRequested: root.retryShelf()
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
            works: root.shownOthers
            heading: "Parallel Shelf"
            emptyLine: root.othersEmptyLine()
            syncing: root.othersSyncing()
            canRetry: library.storageState === "down" || library.deliveryState === "down" || library.reconnectNeeded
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
            x: root.narrow ? 18 : parent.width - 18 - width
            y: root.narrow ? heading.y + heading.height + 8 : 16
            pal: root.roomPal
            primary: true
            text: "Add to the shelf"
            onClicked: {
                upload.note = ""
                upload.incomingNote = ""
                root.adding = true
            }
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
                    text: "Parallel Shelf"
                    color: "#f5fbff"
                    font.pixelSize: 26
                    font.family: "Avenir Next"
                    font.letterSpacing: 0.4
                    style: Text.Outline
                    styleColor: "#071018"
                }

                Text {
                    width: parent.width
                    wrapMode: Text.WordWrap
                    color: "#f5fbff"
                    font.pixelSize: 14
                    font.family: "Avenir Next"
                    style: Text.Outline
                    styleColor: "#071018"
                    text: "A public library where anyone can add books."
                }
            }
        }

        Text {
            id: noticeText
            objectName: "shelf.notice"
            z: 9
            x: 18
            y: root.narrow ? add.y + add.height + 6 : heading.y + heading.height + 2
            width: root.narrow ? parent.width - 36 : add.x - 18
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            color: "#f5fbff"
            font.pixelSize: 12
            font.family: "Avenir Next"
            style: Text.Outline
            styleColor: "#071018"
            visible: root.notice.length > 0
            text: root.notice
        }

        ShelfField {
            id: search
            objectName: "shelf.search"
            z: 9
            anchors.left: parent.left
            anchors.right: parent.right
            y: root.narrow ? (noticeText.visible ? noticeText.y + noticeText.height : add.y + add.height) + 10 : 96
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            pal: root.roomPal
            placeholder: "Search titles and authors"
            onTextChanged: {
                root.query = text
                root.refresh()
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
            onDownloadRequested: function (w) { if (w) root.download(w) }
            onClosed: root.closePlayer()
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
                } else if (!library.sharing && !library.fetchingChain) root.adding = false
            }
        }
    }

    UploadPanel {
        id: upload
        anchors.centerIn: parent
        visible: root.adding
        pal: root.pal
        listFolder: function (path, done) { library.listFolder(path, done) }
        files: disk
        homeDir: library.homeDir
        busy: library.sharing
        progress: library.shareProgress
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
        onCancel: {
            if (library.sharing) library.cancelShare()
            if (library.fetchingChain) library.cancelChainFetch()
            root.adding = false
            // Never keep a picked file around for the next Add.
            upload.reset()
        }
        onPickRequested: {
            if (upload.hasDialog) {
                upload.openPicker()
                return
            }
            note = "Paste the full path below, or drop a file on this form."
        }
    }

    Browse {
        id: saveBrowse
        anchors.centerIn: parent
        width: Math.min(parent.width - 32, 460)
        height: Math.min(parent.height - 32, 520)
        pal: root.pal
        saveFolder: true
        onFolderChosen: function (path) {
            var work = root.saving
            if (!work) return
            library.saveCopy(work, path)
        }
    }

    ReaderPanel {
        id: reader
        anchors.centerIn: parent
        visible: root.reading !== null
        pal: root.pal
        files: disk
        work: root.reading
        pages: root.readingPages
        note: root.readingNote
        pdfBytes: root.readingPdf
        progress: library.fetchProgress
        pdfUrl: root.readingPdfUrl
        showingEpub: root.readingEpub
        textMode: root.readingTextMode
        textChapters: (root.readingEpubInfo && root.readingEpubInfo.chapters) ? root.readingEpubInfo.chapters : []
        textChapter: root.readingChapter
        textFontSize: root.textFontSize
        isKept: (library.keptRev >= 0) && root.reading !== null && !root.isOwn(root.reading) && root.isKept(root.reading)
        canEdit: (library.keptRev >= 0) && root.reading !== null && (root.isOwn(root.reading) || !root.isKept(root.reading))
        canStopSharing: root.reading !== null && root.isOwn(root.reading)
        canRetry: root.readingFailed
        stoppingShare: library.stoppingShare
        onClosed: root.closeReader()
        onRetryRequested: function (w) { if (w) root.open(w) }
        onEditRequested: function (w) { root.openEdit(w) }
        onRemoveFromShelfRequested: function (w) { if (w) library.removeKept(w) }
        onDownloadRequested: function (w) {
            root.readerSaveNote = ""
            if (w) root.download(w)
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
        visible: root.editingWork !== null || root.stoppingWork !== null

        MouseArea {
            anchors.fill: parent
            onWheel: function (wheel) { wheel.accepted = true }
            onClicked: {
                if (root.editingWork) root.closeEdit()
                else if (root.stoppingWork && !library.stoppingShare) root.closeStopSharing()
            }
        }
    }

    EditWorkDialog {
        id: editDialog
        z: 30
        anchors.centerIn: parent
        visible: root.editingWork !== null
        pal: root.pal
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

    StopSharingDialog {
        id: stopDialog
        z: 30
        anchors.centerIn: parent
        visible: root.stoppingWork !== null
        pal: root.pal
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
                var y = root.dashYours ? root.dashYours.length : 0
                var p = root.dashOthers ? root.dashOthers.length : 0
                var keptN = 0
                var r
                for (r = 0; r < (root.dashYours || []).length; r++) {
                    if (root.dashYours[r] && root.dashYours[r].kept)
                        keptN++
                }
                library.stampLog("Opened Dashboard: " + y + " of yours"
                                 + (keptN ? (" (" + keptN + " kept)") : "")
                                 + ", " + p + " on Parallel Shelf.")
            }
            root.dashboardOpen = true
        } else {
            root.dashboardOpen = false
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

    Rectangle {
        id: dashboardWindow
        objectName: "shelf.dashboard.window"
        z: 41
        visible: root.dashboardOpen
        anchors.centerIn: parent
        width: Math.min(parent.width - 20, 760)
        height: Math.min(parent.height - 20, 600)
        radius: 10
        color: root.pal.paper
        border.color: root.pal.line
        border.width: 1

        MouseArea {
            anchors.fill: parent
            onClicked: {}
        }

        DashboardPanel {
            anchors.fill: parent
            pal: root.pal
            yours: root.dashYours
            others: root.dashOthers
            logText: library.syncLogText
            onCloseRequested: root.setDashboardOpen(false)
            onOpenRequested: function (w) {
                root.setDashboardOpen(false)
                root.open(w)
            }
            onDownloadRequested: function (w) {
                root.setDashboardOpen(false)
                root.download(w)
            }
            onStopRequested: function (w) { root.openStopSharing(w) }
        }
    }

}

import QtQuick 2.15
import QtCore
import "catalog.js" as Catalog

// The Logos side of Parallel Shelf. Nothing in here draws anything.
//
// How this view talks to Logos is copied from backpack's Basecamp view:
// every call goes through callVia → logos.callModuleAsync, never a blocking
// logos.callModule, never logos.module() on this view. Storage and Delivery
// are real modules, so that call is allowed.
//
// Sizes come from FolderListModel in this view. Bytes come from
// parallel_shelf_core (type:core, separate Logos host process) through
// logos.callModuleAsync, the same path backpack_ui uses for backpack_core.
// QmlSandbox cannot QFile; type:ui QQuickWidget crashed open; Storage
// cannot uploadUrl of ~/Downloads. Share/Open do not run in the Logos
// Execution Zone (LEZ is a zkVM program, not a Basecamp app). This view
// is ui_qml like backpack: logos.callModuleAsync to storage_module and
// parallel_shelf_core (muster uses lp_invoke from its Nim plugin; the
// QML equivalent is callModuleAsync, never logos.module on this view).
// Share is muster's fileshare_share: parallel_shelf_core reads the
// Choose file in 65536-byte chunks into AppData (swarmWorkDir) and
// storage_module.uploadUrl(staged, 65536, true) waits on
// storageUploadDone. If core cannot copy ~/Downloads (Mac TCC), Share
// still uploadUrl's the original path Storage can QFile-open — never
// a copy-failed error. During Share the view reads those same bytes
// into lastShare (a JS string map keyed by CID in this QML process).
// Open and Download use lastShare first. Mac logoscore does not share
// a QHash with this view, so Open must not depend on core remembering
// a path across the click. Core pdftoppm writes AppData page-N.png
// and the view writes it next to PdfPages.qml as page-<cid>-N.png. Never a
// Downloads path (Mac TCC), never file:// Image, never data: Image,
// never PdfPageView, never Qt Pdf in the core dylib, and never the
// title-card cover when the PDF has pages.
// Your Shelf is books this install Shared. Parallel Shelf is books
// other people Shared, from Logos Delivery catalogs. Settings stay
// parallel_shelf_v1 / 1.0.0 so this install’s shelf is not wiped.
// persistShelf stores only mine. Incoming catalogs merge without
// mine. Open of others fetches from Storage. Page count is a relative
// count-<cid>.png (width = pages), never file:// listing.
// The card CID is storageUploadDone's; manifests() never replaces it.
// Two CIDs stay two cards. Dest write is optional. A fetch that
// finishes with 0 bytes is a failure, not an empty reader. Empty dest
// still opens from the held bytes. Never downloadCancel. Never /tmp
// or /var/tmp. Do not call exists.
// Treat "Context already initialized" as success on every Storage method.
Item {
    id: lib
    visible: false

    property var works: []
    onWorksChanged: saveShelf.restart()
    property string storageState: "starting"   // starting, running or down
    property string deliveryState: "starting"  // starting, running or down
    property bool sharing: false
    property real shareProgress: 0
    property real fetchProgress: 0
    property real saveProgress: 0
    property bool saveBusy: false
    property string lastFetchFrom: ""
    property var saveAfter: null
    property string lastLocalMiss: ""
    property var shelfOwned: ({})
    property int overridesRev: 0
    property int keptRev: 0
    property bool stoppingShare: false
    property string stoppingCid: ""
    property int stopShareGen: 0
    property int stopRemoveTimeoutMs: 60000
    property string stopRemoveError: ""
    property var _stopFinish: null
    property var _stopPublishDone: null
    property bool fetchingChain: false
    property string chainFetchStatus: ""
    property real chainFetchProgress: 0
    property int chainFetchGen: 0
    property int chainReadGen: 0
    property int chainFallbackMs: 20000
    property bool viewVisible: true
    property bool addFormOpen: false
    property int incomingPollMs: Catalog.INCOMING_POLL_MS
    property var _incomingPoller: null

    signal shared(string title, bool announced)
    signal shareFailed(string why)
    signal textReady(var work, string text)
    signal fileReady(var work, string path)
    signal bytesReady(var work, string bytes)
    signal epubReady(var work, string path)
    signal fetchFailed(var work, string why)
    signal fetchStatusChanged(var work, string note)
    signal fileChosen(string path)
    signal saveReady(var work, string path)
    signal saveFailed(var work, string why)
    signal workAvailable(var work)
    signal stopShareDone(string cid, string title, bool ok, string message)
    signal keptRemoved(string cid, string title)
    signal chainFetchReady(string stagedPath, int size, string chainCid, string lnsName, string sourceLabel)
    signal chainFetchFailed(string why)
    signal incomingItemReady(string source, string title)

    onViewVisibleChanged: {
        if (viewVisible && bridge) pollIncoming()
    }
    onVisibleChanged: {
        if (visible && bridge) pollIncoming()
    }
    onAddFormOpenChanged: {
        if (!addFormOpen && (viewVisible || visible) && bridge && _incomingPoller && _incomingPoller.hasDeferred())
            pollIncoming()
    }

    onFetchFailed: {
        openWatch.stop()
        openingWork = null
        holdLoading = false
    }

    property var host: null                 // the logos object, from Main or Basecamp
    property var bridge: null
    property int bridgeTries: 0
    readonly property int callTimeoutMs: 30000
    readonly property string homeDir: ""
    property bool fileDone: false

    property int deliveryTries: 0
    property bool deliveryStartPending: false
    property bool deliverySubscribed: false
    property bool deliveryHistoryReceived: false
    property int historyFallbackMs: 2000
    property string lastDeliveryError: ""
    property int deliveryProbeTries: 0
    property int deliveryProbeMax: 40
    property bool deliveryProbeBusy: false
    property int deliveryStartGen: 0
    property int storePeer: 0
    readonly property int seenCap: 2000
    property var seenMessages: ({})
    property var seenMessageOrder: []
    property string unannounced: ""
    property string lastAnnounceCid: ""
    property string lastAnnounceHash: ""
    property int announceBackoffStep: 0
    property int announceGen: 0
    property var announceBackoffMs: [5000, 30000, 120000, 600000]
    property int periodicAnnounceMs: 900000
    property bool announcePending: false
    readonly property bool hasOwnWorks: {
        var list = lib.works || []
        var owned = lib.shelfOwned || {}
        var i
        for (i = 0; i < list.length; i++) {
            var w = list[i]
            if (!w) continue
            if (w.mine || (w.cid && owned[w.cid]) || lib.isMine(w))
                return true
        }
        return false
    }

    property var queue: []
    property var job: null
    property string jobBytes: ""
    property int jobWant: 0
    property int jobSeen: 0
    property int jobDiskBytes: 0
    property bool jobPollInFlight: false
    property int jobProgressBytes: 0
    property int fetchPollIntervalMs: 2000
    property int fetchStallMs: 90000
    property var activeDestFetches: ({})
    property int fileProgressBytes: 0
    property int storageStartPolls: 0
    property bool ignoreStandardPaths: false
    property var retryWorks: ({})
    property var retryCatalogs: ({})
    property string bgManifestCid: ""
    property string lastCall: ""
    property string lastCallError: ""
    property bool lastStorageNoise: false
    property var fetchedCatalogs: ({})
    property var fetchedCatalogOrder: []
    property int largestCatalog: 0
    property string lastEventKey: ""

    property var draft: null
    property string fileSession: ""
    property var files: null                 // FileBytes.qml: FolderListModel sizes, core readPiece
    property string fileDisk: ""
    property string fileSource: ""
    property string filePending: ""
    property int fileAt: 0
    property int fileLen: 0
    property int fileChunk: 65536
    property int fileGen: 0
    property string fileHold: ""
    property var fileParts: []
    property var shareHold: ({})
    property var lastShare: ({})
    property var lastShareFile: ({})
    property string lastShareCid: ""
    property string lastShareBytes: ""
    property string pendingShareBytes: ""
    property string sharePullCid: ""
    property string sharePullBytes: ""
    property var sharePullFinish: null
    property var byCid: ({})
    property var destById: ({})
    readonly property string shelfEpoch: "1.0.0"
    property var openingWork: null
    property var pendingUpload: null
    property bool holdLoading: false
    property bool freezePersist: false

    property bool catalogBusy: false
    property bool catalogStale: false
    property bool catalogStaleAllowEmpty: false
    property string catalogSession: ""
    property var catalogParts: []
    property int catalogPart: 0
    property int catalogCount: 0
    property int catalogFailures: 0
    property int catalogGen: 0
    property int catalogChunkGen: 0
    property int catalogShareGen: 0
    property int catalogChunkTimeoutMs: 30000
    property int catalogTimeoutMs: 30000
    property int shareGen: 0
    property int sharePublishGen: 0
    property string shareStage: ""
    property int shareTimeoutMs: 60000

    // The logos.dev store nodes, copied from logos-delivery
    // logos_delivery/waku/factory/networks_config.nim, LogosDevConf.storeNodes,
    // at the revision Delivery 0.4.0 pins (686d3b78). The peer ids change when
    // the fleet is redeployed: copy them again on every Delivery bump.
    readonly property var storePeers: [
        "/dns4/delivery-01.do-ams3.logos.dev.status.im/tcp/30303/p2p/16Uiu2HAmQabBHENv6kgCHAT8Cic517WQqE6RRtrmKVRCDVfazVNj",
        "/dns4/delivery-02.do-ams3.logos.dev.status.im/tcp/30303/p2p/16Uiu2HAmHCgyhHbfhoSdWcsU1ka7Dpx9ZEXfi2qDqSGL2RwnNv4t",
        "/dns4/delivery-01.gc-us-central1-a.logos.dev.status.im/tcp/30303/p2p/16Uiu2HAkwEoBh8ALMQDQbK2augCbpc4Ex8mt4e2JWpP9xnSPetoi",
        "/dns4/delivery-02.gc-us-central1-a.logos.dev.status.im/tcp/30303/p2p/16Uiu2HAm9FDUrL2iGDsEFYntjLAFrZEoENgEYjHvPvM14acFCZ3Z",
        "/dns4/delivery-01.ac-cn-hongkong-c.logos.dev.status.im/tcp/30303/p2p/16Uiu2HAmGrh92YTu2UpCHeY8tWAfUhwCkzt48zcX2jjrimQrbEbq",
        "/dns4/delivery-02.ac-cn-hongkong-c.logos.dev.status.im/tcp/30303/p2p/16Uiu2HAm4e3iRT5XumvXDGy2Xa2XybTJsLtqkTiEQacjs2zq661K"
    ]

    Settings {
        id: saved
        category: "parallel_shelf_v1"
        property string catalog: ""
        property string shelf: ""
        property string locals: ""
        property string holds: ""
        property string epoch: ""
        property string downloaded: ""
        property int textFontSize: 17
        property string readingPositions: ""
        property string overrides: ""
        property string withdrawn: ""
        property string kept: ""
        // Test runs set this to a /parallel-shelf-test/... topic (Catalog.topicFor).
        property string topicOverride: ""
    }

    readonly property string catalogTopic: Catalog.topicFor(saved.topicOverride)
    readonly property alias savedOverrides: saved.overrides
    readonly property alias savedWithdrawn: saved.withdrawn
    readonly property alias savedKept: saved.kept

    function savedTextFontSize() {
        return Catalog.clampFontSize(saved.textFontSize)
    }

    function setSavedTextFontSize(px) {
        saved.textFontSize = Catalog.clampFontSize(px)
    }

    function savedReadingPosition(cid) {
        return Catalog.positionFor(saved.readingPositions, cid)
    }

    function saveReadingPosition(cid, chapter, block, part, screen, width) {
        saved.readingPositions = Catalog.savePosition(saved.readingPositions, cid, chapter, block, undefined, part, screen, width)
    }

    function forgetReadingPosition(cid) {
        saved.readingPositions = Catalog.removePosition(saved.readingPositions, cid)
    }

    function readOverridesMap() {
        return Catalog.readOverrides(saved.overrides)
    }

    function displayWork(work) {
        if (!work) return work
        return Catalog.applyOverride(work, saved.overrides)
    }

    function displayWorks(list) {
        return Catalog.applyOverrides(list || [], saved.overrides)
    }

    function hasOverride(cid) {
        var key = Catalog.cleanText(cid, 200)
        if (!key) return false
        var map = readOverridesMap()
        return Object.prototype.hasOwnProperty.call(map, key)
    }

    function saveOverride(cid, title, author) {
        var key = Catalog.cleanText(cid, 200)
        var t = Catalog.cleanText(title, Catalog.TITLE_MAX)
        var a = Catalog.cleanText(author, Catalog.AUTHOR_MAX)
        if (!key || !t) return false
        saved.overrides = Catalog.setOverride(saved.overrides, key, t, a)
        overridesRev++
        return true
    }

    function clearOverride(cid) {
        var key = Catalog.cleanText(cid, 200)
        if (!key) return
        saved.overrides = Catalog.removeOverride(saved.overrides, key)
        overridesRev++
    }

    function isWithdrawnCid(cid) {
        return Catalog.isWithdrawn(saved.withdrawn, cid)
    }

    function rememberWithdrawn(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        saved.withdrawn = Catalog.addWithdrawn(saved.withdrawn, cid)
    }

    function forgetWithdrawn(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        if (isWithdrawnCid(cid))
            saved.withdrawn = Catalog.removeWithdrawn(saved.withdrawn, cid)
    }

    onHostChanged: if (lib.host && !lib.bridge) lib.findBridge()

    Timer { id: bridgeSearch; interval: 100; running: true; repeat: true; onTriggered: lib.findBridge() }
    Timer { id: giveUp; interval: 25000; onTriggered: lib.stopWaiting() }
    Timer { id: storageStartPoll; interval: 1000; repeat: true; onTriggered: lib.pollStorageStart() }
    Timer { id: deliveryRetry; interval: 1500; onTriggered: lib.startDelivery() }
    Timer { id: deliveryProbe; interval: 1500; repeat: true; onTriggered: lib.probeDelivery() }
    Timer { id: historyFallback; interval: lib.historyFallbackMs; repeat: false; onTriggered: lib.onHistoryFallback() }
    Timer { id: announceRetry; repeat: false; onTriggered: lib.retryAnnounce() }
    Timer {
        id: periodicAnnounce
        interval: Math.max(100, lib.periodicAnnounceMs)
        repeat: true
        running: lib.deliveryState === "running" && lib.hasOwnWorks
        onTriggered: lib.reannounceOwn()
    }
    Timer { id: catalogChunkWatch; interval: lib.catalogChunkTimeoutMs; repeat: false; onTriggered: lib.catalogChunkTimedOut() }
    Timer { id: catalogWatch; interval: lib.catalogTimeoutMs; repeat: false; onTriggered: lib.catalogStepTimedOut() }
    Timer { id: shareWatch; interval: lib.shareTimeoutMs; repeat: false; onTriggered: lib.shareTimedOut() }
    Timer { id: sharePullWatch; interval: 15000; repeat: false; onTriggered: lib.sharePullTimedOut() }
    Timer { id: stopRemoveWatch; interval: Math.max(50, lib.stopRemoveTimeoutMs); repeat: false; onTriggered: lib.onStopRemoveTimeout() }
    Timer { id: jobWatch; interval: Math.max(50, lib.fetchStallMs); onTriggered: lib.jobTimedOut() }
    Timer { id: jobPoll; interval: Math.max(20, lib.fetchPollIntervalMs); repeat: true; onTriggered: lib.pollJob() }
    Timer { id: jobGrace; interval: 800; onTriggered: lib.jobStreamClosed() }
    Timer { id: bgRetry; interval: 20000; repeat: true; onTriggered: lib.runBgRetry() }
    Timer { id: republish; onTriggered: if (!lib.sharing && !lib.stoppingShare && lib.works.length > lib.largestCatalog) lib.publishCatalog() }
    Timer { id: saveShelf; interval: 500; onTriggered: lib.persistShelf() }
    Timer { id: openWatch; interval: 1800; onTriggered: lib.openTimedOut() }
    Timer { id: chainFallbackWatch; interval: Math.max(50, lib.chainFallbackMs); repeat: false; onTriggered: lib.onChainFallbackTimeout() }
    Timer { id: incomingPoll; interval: Math.max(50, lib.incomingPollMs); repeat: true; running: (lib.viewVisible || lib.visible) && !lib.addFormOpen && lib.bridge !== null; onTriggered: lib.pollIncoming() }

    function log(line) {
        console.log("parallel-shelf: " + line)
    }

    // ---- Talking to Basecamp (backpack callVia) --------------------------

    function _deliver(cb, raw) {
        if (!cb) return
        try { cb(raw === undefined || raw === null ? "" : raw) } catch (e) { log(String(e)) }
    }

    // The only way this view talks to a module. Copied from backpack_ui
    // Main.qml: logos.callModuleAsync, and if that is missing, a deferred
    // logos.callModule so the current frame still paints.
    function callVia(module, method, args, cb, timeoutMs) {
        var a = args || []
        var ms = timeoutMs || lib.callTimeoutMs
        var label = module + "." + method
        var api = lib.bridge || lib.host
        function fail(why) {
            lib._deliver(cb, JSON.stringify({ success: false, value: null, error: label + ": " + why }))
        }
        function wrap(raw) {
            if (raw === undefined || raw === null || raw === "") {
                fail("no answer")
                return
            }
            lib._deliver(cb, raw)
        }
        if (!api) {
            Qt.callLater(function () { fail("no Logos bridge") })
            return
        }
        if (typeof api.callModuleAsync === "function") {
            try {
                api.callModuleAsync(module, method, a, wrap, ms)
            } catch (e) {
                Qt.callLater(function () { fail(String(e)) })
            }
            return
        }
        Qt.callLater(function () {
            var raw = ""
            try { raw = api.callModule(module, method, a) } catch (e) {
                fail(String(e))
                return
            }
            wrap(raw)
        })
    }

    function missingDestStat(msg) {
        var s = String(msg || "").toLowerCase()
        if (s.indexOf("not found") < 0) return false
        return s.indexOf("filesize") >= 0 || s.indexOf("file not found") >= 0
    }

    function setLastCallError(msg) {
        if (Catalog.alreadyInitialized(msg) || Catalog.storageNoise({ error: msg }, msg))
            return
        if (missingDestStat(msg))
            return
        var s = String(msg || "")
        if (s.indexOf("no writable dest") >= 0 || s.indexOf("fetchDest") >= 0)
            return
        if (s.indexOf("downloadCancel") >= 0)
            return
        if (s.indexOf("parallel_shelf_core.renderPage") === 0
                || s.indexOf("parallel_shelf_core.pdfPageCount") === 0
                || s.indexOf("parallel_shelf_core.setLegacyViewWrite") === 0
                || s.indexOf("parallel_shelf_core.epubInfo") === 0
                || s.indexOf("parallel_shelf_core.epubChapter") === 0
                || s.indexOf("parallel_shelf_core.pdfText") === 0
                || s.indexOf("parallel_shelf_core.fileMeta") === 0
                || s.indexOf("parallel_shelf_core.forgetHold") === 0
                || s.indexOf("parallel_shelf_core.stageDest") === 0
                || s.indexOf("parallel_shelf_core.writeBase64Piece") === 0
                || s.indexOf("parallel_shelf_core.sha256File") === 0
                || s.indexOf("parallel_shelf_core.commitVerifiedFile") === 0
                || s.indexOf("parallel_shelf_core.takeIncoming") === 0
                || s.indexOf("parallel_shelf_core.queueIncoming") === 0
                || s.indexOf("names.") === 0
                || s.indexOf("lns_browser_core.") === 0)
            return
        lastCallError = msg
    }

    function readerWhy(why) {
        var s = String(why || "")
        if (!s)
            return Catalog.OFFLINE_BOOK
        if (s === Catalog.OFFLINE_BOOK || s === Catalog.STALLED_BOOK || s === Catalog.CHOOSE_AGAIN)
            return s
        var low = s.toLowerCase()
        if (s.indexOf("no writable dest") >= 0 || s.indexOf("fetchDest") >= 0
                || s.indexOf("no file at") >= 0 || s.indexOf("downloadCancel") >= 0
                || s.indexOf("cannot open") >= 0 || s.indexOf("Failed to stream") >= 0
                || s.indexOf("/Users/") >= 0 || s.indexOf("/Library/") >= 0
                || s.indexOf("/home/") >= 0
                || low.indexOf("manifest") >= 0 || low.indexOf("not found") >= 0
                || low.indexOf("failed to start download") >= 0
                || low.indexOf("failed to start chunk") >= 0
                || low.indexOf("timeout") >= 0 || low.indexOf("timed out") >= 0
                || low.indexOf("could not find") >= 0
                || low.indexOf("did not answer") >= 0
                || low.indexOf("no answer") >= 0
                || low.indexOf("empty file") >= 0)
            return Catalog.OFFLINE_BOOK
        return s
    }

    function call(module, method, args, done, timeoutMs) {
        if (module === "parallel_shelf") {
            done({ ok: false, value: null, error: "view modules must be called via logos.module()" })
            return
        }
        var label = module + "." + method
        lastCall = label
        lastStorageNoise = false
        lib.callVia(module, method, args, function (raw) {
            var r = Catalog.readResult(raw)
            if (module === "storage_module" && Catalog.storageNoise(r, raw)) {
                lastStorageNoise = true
                log(label + ": context already initialized (ignored)")
                done({ ok: true, value: r.value, error: "" })
                return
            }
            if (!r.ok && r.error) {
                var labeled = r.error.indexOf(label) === 0 ? r.error : (label + ": " + r.error)
                if (Catalog.alreadyInitialized(labeled)) {
                    lastStorageNoise = true
                    done({ ok: true, value: r.value, error: "" })
                    return
                }
                if (labeled.indexOf("No hold") >= 0 || labeled.indexOf("No source") >= 0
                        || labeled.indexOf("No local copy") >= 0) {
                    done(r)
                    return
                }
                if (!missingDestStat(labeled)) {
                    setLastCallError(labeled)
                    log(labeled)
                }
            }
            done(r)
        }, timeoutMs)
    }

    function findBridge() {
        var found = lib.host
        try {
            if (!found && typeof logos !== "undefined") found = logos
        } catch (e) {
        }
        if (!found) {
            if (bridge) return
            if (++bridgeTries > 30) {
                bridgeSearch.stop()
                storageState = "down"
                deliveryState = "down"
                log("no Logos bridge, so this is not running inside Basecamp")
            }
            return
        }
        if (bridge) return
        try {
            if (found.callModuleAsync || found.callModule) bridge = found
        } catch (e) {
            log("bridge: " + e)
        }
        if (bridge) {
            bridgeSearch.stop()
            restoreShelf()
            listen()
            giveUp.start()
            startStorage()
            startDelivery()
            if (lib.viewVisible || lib.visible) pollIncoming()
            return
        }
        if (++bridgeTries > 30) {
            bridgeSearch.stop()
            storageState = "down"
            deliveryState = "down"
            log("no Logos bridge, so this is not running inside Basecamp")
        }
    }

    function listFolder(path, done) {
        var start = path || ""
        if (!start) {
            var os = Qt.platform.os
            start = (os === "osx" || os === "macos") ? "/Users" : (os === "linux" ? "/home" : "/")
        }
        done(start, [])
    }

    function listen() {
        var events = {
            "storage_module": ["storageStart", "storageUploadProgress", "storageUploadDone",
                               "storageDownloadProgress", "storageDownloadDone",
                               "storageDownloadManifestDone", "storageRemoveDone"],
            "delivery_module": ["messageReceived", "nodeStarted", "messageError"]
        }
        var module
        for (module in events) {
            var i
            for (i = 0; i < events[module].length; i++)
                watchModule(module, events[module][i])
        }
    }

    // Mac Basecamp delivers Storage events on logos.watch / moduleEventReceived,
    // not by calling the view's onModuleEvent. Share never needed that (each
    // uploadChunk is a callVia answer). Open pieces come the other way.
    function watchModule(module, event) {
        var api = lib.bridge || lib.host
        if (!api) return
        if (typeof api.onModuleEvent === "function") {
            try {
                if (api.onModuleEvent(module, event) !== true)
                    log("could not listen for " + module + "." + event)
            } catch (e) {
                log("onModuleEvent " + module + "." + event + ": " + e)
            }
        }
        if (typeof api.watch === "function") {
            try {
                api.watch(module, event, function (data) {
                    lib.handleEvent(module, event, data)
                })
            } catch (e) {
            }
        }
    }

    function handleEvent(module, event, data) {
        var rawKey = ""
        if (data && data.length !== undefined && typeof data !== "string") {
            rawKey = String(data[0])
            if (data.length > 1) rawKey += ":" + String(data[1])
        } else if (data && typeof data === "object") {
            try { rawKey = JSON.stringify(data) } catch (e) { rawKey = String(data) }
        } else {
            rawKey = String(data)
        }
        var key = module + "." + event + ":" + rawKey
        if (key && key === lastEventKey) return
        lastEventKey = key
        Qt.callLater(function () {
            if (lastEventKey === key) lastEventKey = ""
        })
        if (module === "storage_module") {
            var payload = Catalog.eventPayload(data)
            if (payload) onStorage(event, payload)
        } else if (module === "delivery_module") {
            if (event === "messageReceived") {
                onMessage(part(data, 0), part(data, 1), part(data, 2), part(data, 4), part(data, 3))
            } else if (event === "nodeStarted") {
                onNodeStarted(data)
            } else if (event === "messageError") {
                onMessageError(data)
            }
        }
    }

    function part(data, index) {
        try {
            var value = data[index]
            return value === null || value === undefined ? "" : String(value)
        } catch (e) {
            return ""
        }
    }

    function stopWaiting() {
        if (storageState === "starting") storageState = "down"
        if (deliveryState === "starting" && !deliveryStartPending) deliveryState = "down"
    }

    // ---- Logos Storage ----------------------------------------------------

    function ensureStorageNetwork(raw) {
        var text = typeof raw === "string" ? raw : JSON.stringify(raw)
        try {
            var obj = JSON.parse(text)
            if (obj && typeof obj === "object" && !Array.isArray(obj)) {
                var hasBootstrap = obj["bootstrap-node"] && obj["bootstrap-node"].length > 0
                if (!obj["network"] && !hasBootstrap) {
                    obj["network"] = "logos.test"
                    text = JSON.stringify(obj)
                }
            }
        } catch (e) {
        }
        return text
    }

    function pollStorageStart() {
        if (storageState === "running") {
            storageStartPoll.stop()
            return
        }
        if (++storageStartPolls > 20) {
            storageStartPoll.stop()
            if (storageState === "starting") storageState = "down"
            return
        }
        call("storage_module", "isRunning", [], function (running) {
            if (running.ok && running.value === true) {
                storageStartPoll.stop()
                storageReady()
            }
        })
    }

    function dispatchStorageStart() {
        call("storage_module", "start", [], function (started) {
            if (storageState === "running") return
            if (started.ok || Catalog.alreadyDone(started.error)) {
                storageStartPolls = 0
                storageStartPoll.start()
                return
            }
            // In storage_module 3.1.0, start() returns bare bool false when
            // the node is busy starting (e.g. another app started it).
            call("storage_module", "isRunning", [], function (running) {
                if (running.ok && running.value === true) {
                    storageReady()
                    return
                }
                if (!started.error) {
                    storageStartPolls = 0
                    storageStartPoll.start()
                    return
                }
                log("storage start: " + started.error)
                storageState = "down"
            })
        })
    }

    function startStorage() {
        call("storage_module", "isRunning", [], function (running) {
            if (running.ok && running.value === true) {
                storageReady()
                return
            }
            call("storage_module", "loadConfigOrDefault", [], function (config) {
                if (!config.ok || !config.value) {
                    log("storage config: " + config.error)
                    storageState = "down"
                    return
                }
                var text = ensureStorageNetwork(config.value)
                call("storage_module", "init", [text], function (inited) {
                    if (inited.ok || Catalog.alreadyDone(inited.error)) {
                        dispatchStorageStart()
                        return
                    }
                    // In storage_module 3.1.0, init() returns bare bool false
                    // when another app already initialized the context. Check
                    // isRunning() and try start() before marking down.
                    call("storage_module", "isRunning", [], function (nowRunning) {
                        if (nowRunning.ok && nowRunning.value === true) {
                            storageReady()
                            return
                        }
                        if (!inited.error) {
                            dispatchStorageStart()
                            return
                        }
                        log("storage init: " + inited.error)
                        storageState = "down"
                    })
                })
            })
        })
    }

    function readDownloaded() {
        try {
            var arr = JSON.parse(saved.downloaded || "[]")
            return arr && arr.length !== undefined && typeof arr !== "string" ? arr : []
        } catch (e) {
            return []
        }
    }

    function rememberDownloaded(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        var list = readDownloaded()
        if (list.indexOf(cid) >= 0) return
        list.push(cid)
        if (list.length > 500) list = list.slice(list.length - 500)
        saved.downloaded = JSON.stringify(list)
    }

    function forgetDownloaded(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        var list = readDownloaded()
        var next = []
        var i
        for (i = 0; i < list.length; i++) {
            if (Catalog.cleanText(list[i], 200) !== cid)
                next.push(list[i])
        }
        saved.downloaded = JSON.stringify(next)
    }

    function wantedReadvertiseCids() {
        var set = {}
        var out = []
        function add(cid) {
            cid = Catalog.cleanText(cid, 200)
            if (!cid || set[cid] || isWithdrawnCid(cid)) return
            set[cid] = true
            out.push(cid)
        }
        var mine = onlyMine(works)
        var i
        for (i = 0; i < mine.length; i++) add(mine[i].cid)
        var keptList = readKeptList()
        for (i = 0; i < keptList.length; i++) add(keptList[i].cid)
        var dl = readDownloaded()
        for (i = 0; i < dl.length; i++) add(dl[i])
        if (saved.catalog) add(saved.catalog)
        return out
    }

    function readvertiseLocalCids() {
        var wanted = wantedReadvertiseCids()
        if (!wanted.length) return
        var wantSet = {}
        var i
        for (i = 0; i < wanted.length; i++) wantSet[wanted[i]] = true
        call("storage_module", "manifests", [], function (listed) {
            if (!listed || !listed.ok) return
            var found = Catalog.listedCids(listed.value)
            var seen = {}
            for (i = 0; i < found.length; i++) {
                var cid = Catalog.cleanText(found[i].cid, 200)
                if (!cid || !wantSet[cid] || seen[cid]) continue
                seen[cid] = true
                call("storage_module", "setAdvertise", [cid, true], function () {})
            }
        })
    }

    function storageReady() {
        storageStartPoll.stop()
        if (storageState === "running") return
        storageState = "running"
        restoreShelf()
        readvertiseLocalCids()
        if (saved.catalog && readDownloaded().indexOf(saved.catalog) >= 0)
            wantCatalog(saved.catalog)
        next()
    }

    readonly property alias savedEpoch: saved.epoch
    readonly property alias savedShelf: saved.shelf

    function persistShelf() {
        if (freezePersist) return
        saved.epoch = shelfEpoch
        var mine = Catalog.uniqueCid(onlyMine(works))
        if (!mine.length) {
            saved.shelf = ""
            return
        }
        saved.shelf = Catalog.shelfDocument(mine)
    }

    function forgetOldShelf() {
        if (saved.epoch === shelfEpoch) return
        saved.catalog = ""
        saved.shelf = ""
        saved.locals = ""
        saved.holds = ""
        saved.kept = ""
        saved.epoch = shelfEpoch
        announceRetry.stop()
        lastAnnounceCid = ""
        lastAnnounceHash = ""
        announceBackoffStep = 0
        announcePending = false
    }

    function readKeptList() {
        return Catalog.readKept(saved.kept)
    }

    function isKept(work) {
        if (!work || !work.cid) return false
        if (isMine(work)) return false
        return Catalog.isKeptCid(saved.kept, work.cid)
    }

    function keepWork(work, localPath, rawBytes) {
        if (!work || !work.cid || isMine(work)) return
        var cid = Catalog.cleanText(work.cid, 200)
        if (!cid || isWithdrawnCid(cid)) return
        var resolvedPath = Catalog.safeSource(localPath)
        saved.kept = Catalog.addKept(saved.kept, work)
        rememberDownloaded(cid)
        if (resolvedPath) {
            rememberHold(cid, resolvedPath)
            if (files && typeof files.bindHold === "function") {
                files.bindHold(cid, resolvedPath, function (ok, stored) {
                    if (ok && stored) rememberHold(cid, stored)
                })
            }
            if (files && typeof files.rememberSource === "function"
                    && (Catalog.extensionOf(work.filename) === "pdf" || Catalog.isEpub(work.filename))) {
                files.rememberSource(cid, resolvedPath, function () {})
            }
        } else if (rawBytes && rawBytes.length && !Catalog.isPageStub(rawBytes)
                && files && typeof files.persistHold === "function") {
            files.persistHold(cid, rawBytes, function (ok, holdPath) {
                if (ok && holdPath) rememberHold(cid, holdPath)
            })
        }
        keptRev++
    }

    function removeKept(work, done) {
        var cid = work ? Catalog.cleanText(work.cid, 200) : ""
        if (!work || !cid || !isKept(work)) {
            if (typeof done === "function") done(false)
            return
        }
        var shownWork = displayWork(work) || work
        var title = shownWork && shownWork.title ? String(shownWork.title) : ""
        var oldHold = cardHold(work)
        var oldDest = destPath(work)

        dropCachedBytes(cid)
        var k
        var nextFiles = {}
        for (k in lastShareFile) if (String(k) !== cid) nextFiles[k] = lastShareFile[k]
        lastShareFile = nextFiles
        var nextByCid = {}
        for (k in byCid) if (String(k) !== cid) nextByCid[k] = byCid[k]
        byCid = nextByCid
        var nextDest = {}
        var workDestKey = destKey(work)
        for (k in destById) {
            if (String(k) !== cid && String(k) !== workDestKey)
                nextDest[k] = destById[k]
        }
        destById = nextDest
        clearRetryWork(cid)
        forgetHoldSetting(cid)
        forgetDownloaded(cid)
        if (files && typeof files.forgetSize === "function") {
            if (oldHold) files.forgetSize(oldHold)
            if (oldDest) files.forgetSize(oldDest)
        }
        saved.kept = Catalog.removeKept(saved.kept, cid)
        keptRev++

        function finish() {
            keptRemoved(cid, title)
            if (typeof done === "function") done(true)
        }
        if (files && typeof files.forgetHold === "function") {
            files.forgetHold(cid, function () { finish() })
            return
        }
        finish()
    }

    function readLocals() {
        try {
            var obj = JSON.parse(saved.locals || "{}")
            return obj && typeof obj === "object" ? obj : {}
        } catch (e) {
            return {}
        }
    }

    function rememberLocal(cid, path) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        var map = readLocals()
        var prev = Catalog.safeSource(map[cid])
        var next = Catalog.safeSource(path)
        if (next && next.indexOf(".missing") < 0)
            map[cid] = next
        else if (map[cid] === undefined)
            map[cid] = prev || ""
        saved.locals = JSON.stringify(map)
    }

    function forgetLocal(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        var map = readLocals()
        delete map[cid]
        saved.locals = JSON.stringify(map)
        var next = {}
        var k
        var rec
        for (k in byCid) {
            if (String(k) === cid) {
                rec = byCid[k] || {}
                next[k] = { source: "", holdPath: rec.holdPath || "" }
            } else {
                next[k] = byCid[k]
            }
        }
        byCid = next
    }

    function localPath(cid) {
        return Catalog.safeSource(readLocals()[cid])
    }

    function readHolds() {
        try {
            var obj = JSON.parse(saved.holds || "{}")
            return obj && typeof obj === "object" ? obj : {}
        } catch (e) {
            return {}
        }
    }

    function rememberHold(cid, path) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        var map = readHolds()
        var next = Catalog.safeSource(path)
        if (next) map[cid] = next
        saved.holds = JSON.stringify(map)
    }

    function forgetHoldSetting(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        var map = readHolds()
        if (Object.prototype.hasOwnProperty.call(map, cid)) {
            delete map[cid]
            saved.holds = JSON.stringify(map)
        }
    }

    function holdSaved(cid) {
        return Catalog.safeSource(readHolds()[cid])
    }

    function stampHoldPath(cid, path) {
        path = Catalog.safeSource(path)
        cid = Catalog.cleanText(cid, 200)
        if (!cid || !path) return
        rememberHold(cid, path)
        var next = []
        var i
        var changed = false
        for (i = 0; i < works.length; i++) {
            var w = works[i]
            if (w && String(w.cid) === String(cid) && w.holdPath !== path) {
                var item = {}
                var k
                for (k in w) item[k] = w[k]
                item.holdPath = path
                item.mine = true
                next.push(item)
                changed = true
            } else {
                next.push(w)
            }
        }
        if (changed) works = next
        persistShelf()
    }

    function isMine(work) {
        if (!work) return false
        if (work.mine) return true
        var cid = Catalog.cleanText(work.cid, 200)
        if (!cid) return false
        if (shelfOwned[cid]) return true
        if (localPath(cid)) return true
        return false
    }

    function ownCid(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        var next = {}
        var k
        for (k in shelfOwned) next[k] = shelfOwned[k]
        next[cid] = true
        shelfOwned = next
    }

    function onLocalShelf(work) {
        if (isMine(work)) return true
        return !!(work && work.cid && shelfOwned[work.cid])
    }

    function stampLocals(list) {
        var locals = readLocals()
        var i
        for (i = 0; i < (list || []).length; i++) {
            var w = list[i]
            if (!w || !w.cid) continue
            var cid = Catalog.cleanText(w.cid, 200)
            if (!cid) continue
            if (shelfOwned[cid] || w.mine || Catalog.safeSource(locals[cid])) {
                w.mine = true
                if (w.kept) delete w.kept
                if (!shelfOwned[cid]) ownCid(cid)
            }
        }
        return list
    }

    function onlyMine(list) {
        var next = []
        var i
        for (i = 0; i < (list || []).length; i++) {
            var w = list[i]
            if (!w || !w.cid) continue
            if (!(w.mine || shelfOwned[w.cid] || localPath(w.cid)))
                continue
            w.mine = true
            ownCid(w.cid)
            var src = localPath(w.cid)
            if (src && !Catalog.safeSource(w.source))
                w.source = src
            next.push(w)
        }
        return next
    }

    function restoreShelf() {
        forgetOldShelf()
        var keptList = Catalog.filterWithdrawn(readKeptList(), saved.withdrawn)
        if (works.length) {
            var owned = 0
            var i
            for (i = 0; i < works.length; i++) {
                if (isMine(works[i])) owned++
            }
            if (!owned && saved.shelf)
                restoreMine()
            if (keptList.length) {
                var merged = Catalog.filterWithdrawn(Catalog.merge(works, keptList), saved.withdrawn)
                if (merged.length !== works.length)
                    works = stampLocals(merged)
            }
            return
        }
        var listed = Catalog.filterWithdrawn(onlyMine(Catalog.readCatalog(saved.shelf, true) || []), saved.withdrawn)
        var combined = keptList.length
            ? Catalog.filterWithdrawn(Catalog.merge(listed, keptList), saved.withdrawn)
            : listed
        if (combined.length) {
            works = stampLocals(combined)
            persistShelf()
        }
    }

    function destPdfReady(n) {
        n = Number(n) || 0
        if (n < 1000) return false
        if (!job || (job.kind !== "file" && !job.wantOpen) || !job.path) return false
        var w = job.openWork || job.work
        if (!(w && Catalog.extensionOf(w.filename) === "pdf"))
            return false
        var want = jobWant || (w.size > 0 ? w.size : 0)
        if (want > 0) return n >= want
        return n > 1000
    }

    function destEpubReady(n) {
        n = Number(n) || 0
        if (n < 22) return false
        if (!job || (job.kind !== "file" && !job.wantOpen) || !job.path) return false
        var w = job.openWork || job.work
        if (!(w && Catalog.isEpub(w.filename)))
            return false
        var want = jobWant || (w.size > 0 ? w.size : 0)
        if (want > 0) return n >= want
        return n >= 22
    }

    function fetchedEnough() {
        if (destPdfReady(jobDiskBytes) || destEpubReady(jobDiskBytes)) return true
        if (!job || !jobBytes.length) return false
        if (job.kind === "catalog") return false
        var w = job.openWork || job.work
        if ((job.kind === "file" || job.wantOpen) && w && Catalog.extensionOf(w.filename) === "pdf"
                && !Catalog.isPdf(jobBytes))
            return false
        if ((job.kind === "file" || job.wantOpen) && w && Catalog.isEpub(w.filename)
                && !Catalog.isEpubBytes(jobBytes))
            return false
        if (!job.streamDone && jobWant > 0 && jobBytes.length < jobWant) return false
        return true
    }

    function liveSizeOf(path, done) {
        if (typeof done !== "function") return
        if (files && typeof files.liveFileSize === "function") {
            files.liveFileSize(path, done)
            return
        }
        if (files && typeof files.stat === "function") {
            files.stat(path, done)
            return
        }
        done(-1)
    }

    function onDownloadDone(p) {
        if (!job || (p.sessionId && p.sessionId !== job.cid)) return
        if (job.kind === "catalog") {
            if (p.success === false && !Catalog.alreadyInitialized(p.error))
                finishJob(false, p.error || "The catalog could not be read.")
            else
                finishJob(!!jobBytes.length, jobBytes.length ? "" : "The catalog was empty.")
            return
        }
        if (job.kind === "save" || job.kind === "add") {
            if (p.success === false && !Catalog.alreadyInitialized(p.error)) {
                finishJob(false, p.error || Catalog.OFFLINE_BOOK)
                return
            }
            job.streamDone = true
            if (job.path) {
                var started = job
                liveSizeOf(started.path, function (n) {
                    if (job !== started) return
                    if (n > jobDiskBytes) jobDiskBytes = n
                    finishJob(n > 0, n > 0 ? "" : Catalog.OFFLINE_BOOK)
                })
                return
            }
            finishJob(true, "")
            return
        }
        if (p.success === false && !Catalog.alreadyInitialized(p.error)) {
            if (fetchedEnough()) finishJob(true, "")
            else openHoldThenFinish(job, p.error || Catalog.OFFLINE_BOOK)
            return
        }
        job.streamDone = true
        if (fetchedEnough()) finishJob(true, "")
        else openIfDestReady(job, function () {
            if (!job) return
            if (fetchedEnough()) finishJob(true, "")
            else openHoldThenFinish(job, "")
        })
    }

    function jobStreamClosed() {
        if (!job) return
        if (fetchedEnough()) finishJob(true, "")
        else if (retryWithoutLocal(job))
            return
        else if (!jobBytes.length)
            finishJob(false, "Logos Storage returned an empty file.")
    }

    function retryWithoutLocal(started) {
        if (!started || job !== started) return false
        if (started.kind === "catalog") return false
        if (started.triedNetwork) return false
        if (fetchedEnough()) return false
        started.triedNetwork = true
        started.local = false
        started.asked = false
        started.pulled = false
        lastEventKey = ""
        jobGrace.stop()
        jobWatch.restart()
        log("fetch local miss, retry downloadChunks local=false cid=" + started.cid)
        startDownload(started)
        return true
    }

    function onStorage(event, p) {
        if (event === "storageStart") {
            if (p.success === true) storageReady()
            else storageState = "down"
        } else if (event === "storageUploadProgress") {
            if (catalogSession && p.sessionId === catalogSession) catalogProgress(p)
            else if (fileSession && p.sessionId === fileSession) fileProgress(p)
        } else if (event === "storageUploadDone") {
            if (fileSession && p.sessionId === fileSession)
                onFileUploadDone(p)
            else if (sharing && !fileDone && !fileSession)
                pendingUpload = p
        } else if (event === "storageDownloadProgress") {
            if (sharePullCid && p.sessionId === sharePullCid) {
                if (p.chunk) sharePullBytes += Catalog.b64decode(p.chunk)
                return
            }
            jobProgress(p)
        } else if (event === "storageDownloadDone") {
            if (sharePullCid && p.sessionId === sharePullCid) {
                finishSharePull(sharePullBytes)
                return
            }
            onDownloadDone(p)
        } else if (event === "storageDownloadManifestDone") {
            onManifest(p)
        } else if (event === "storageRemoveDone") {
            onRemoveDone(p)
        }
    }

    // ---- Logos Delivery ---------------------------------------------------

    function rememberSeenMessage(hash) {
        if (!hash || seenMessages[hash]) return
        seenMessages[hash] = true
        seenMessageOrder.push(hash)
        while (seenMessageOrder.length > seenCap) {
            var oldest = seenMessageOrder.shift()
            delete seenMessages[oldest]
        }
    }

    function rememberFetchedCatalog(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || fetchedCatalogs[cid]) return
        fetchedCatalogs[cid] = true
        fetchedCatalogOrder.push(cid)
        while (fetchedCatalogOrder.length > seenCap) {
            var oldest = fetchedCatalogOrder.shift()
            delete fetchedCatalogs[oldest]
        }
    }

    function forgetFetchedCatalog(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || !fetchedCatalogs[cid]) return
        delete fetchedCatalogs[cid]
        var idx = fetchedCatalogOrder.indexOf(cid)
        if (idx >= 0) fetchedCatalogOrder.splice(idx, 1)
    }

    // Delivery 0.4.0: createNode is synchronous; start() only dispatches and
    // reports through nodeStarted. The node is shared by every app, so
    // createNode may answer "already initialized" and start() "already
    // running" or "a start is in progress". All of those mean "wait": the
    // probe below asks subscribe() until it stops saying "not started".
    function startDelivery() {
        if (deliveryState === "running") return
        deliverySubscribed = false
        deliveryHistoryReceived = false
        historyFallback.stop()
        deliveryState = "starting"
        deliveryProbe.stop()
        deliveryStartPending = false
        var startGen = ++deliveryStartGen
        call("delivery_module", "createNode",
             ['{"mode":"Edge","preset":"logos.dev","messagingOverrides":{"backfillEnabled":true}}'],
             function (created) {
            if (startGen !== deliveryStartGen) return
            if (!created.ok && !Catalog.alreadyDone(created.error))
                return deliveryFailed("createNode", created.error)
            deliveryStartPending = true
            call("delivery_module", "start", [], function (started) {
                if (startGen !== deliveryStartGen || deliveryState === "running") return
                if (started.ok || Catalog.alreadyDone(started.error)
                        || Catalog.startInProgress(started.error)) {
                    startDeliveryProbe()
                    return
                }
                deliveryStartPending = false
                deliveryFailed("start", started.error)
            })
        })
    }

    function startDeliveryProbe() {
        deliveryProbeTries = 0
        deliveryProbe.restart()
    }

    function probeDelivery() {
        if (deliveryState !== "starting" || deliverySubscribed || deliveryProbeBusy) return
        if (++deliveryProbeTries > deliveryProbeMax) {
            deliveryProbe.stop()
            deliveryStartPending = false
            return deliveryFailed("start", "the node did not start in time")
        }
        subscribeCatalog()
    }

    function onNodeStarted(data) {
        if (typeof data === "string") {
            var unwrapped = Catalog.unwrapJson(data)
            if (unwrapped !== null && unwrapped !== undefined) data = unwrapped
        }
        var ok = false
        var msg = ""
        if (data && data.length !== undefined && typeof data !== "string") {
            ok = data[0] === true || String(data[0]).toLowerCase() === "true"
            msg = part(data, 1)
        } else {
            var p = Catalog.eventPayload(data)
            if (p) {
                ok = p.success === true || String(p.success).toLowerCase() === "true"
                msg = p.message ? String(p.message) : ""
            } else {
                ok = data === true || String(data).toLowerCase() === "true"
            }
        }
        if (deliveryState === "running") return
        if (ok) {
            // Keep deliveryStartPending until subscribe succeeds: a probe
            // subscribe already in flight may still answer "not started".
            onDeliveryStarted()
            if (deliveryStartPending && !deliveryProbe.running) startDeliveryProbe()
        } else {
            deliveryFailed("nodeStarted", msg || "node failed to start")
        }
    }

    function onMessageError(data) {
        if (typeof data === "string") {
            var unwrapped = Catalog.unwrapJson(data)
            if (unwrapped !== null && unwrapped !== undefined) data = unwrapped
        }
        var hash = ""
        var kind = ""
        var err = ""
        if (data && data.length !== undefined && typeof data !== "string") {
            hash = part(data, 0)
            kind = part(data, 1)
            err = part(data, 2)
        } else {
            var p = Catalog.eventPayload(data)
            if (!p && data && typeof data === "object") p = data
            if (p) {
                hash = p.messageHash ? String(p.messageHash) : (p.hash ? String(p.hash) : "")
                kind = p.kind ? String(p.kind) : ""
                err = p.error ? String(p.error) : ""
            }
        }
        var line = "delivery messageError" + (hash ? (" hash=" + hash) : "")
            + (kind ? (" kind=" + kind) : "")
            + (err ? (" error=" + err) : "")
        lastDeliveryError = line
        log(line)
        if (hash && lastAnnounceHash && hash === lastAnnounceHash
                && (lastAnnounceCid || hasOwnWorks)) {
            if (lastAnnounceCid) unannounced = lastAnnounceCid
            announcePending = true
            scheduleAnnounceRetry()
        }
    }

    function onDeliveryStarted() {
        subscribeCatalog()
    }

    function subscribeCatalog() {
        if (deliveryState === "running" || deliverySubscribed || deliveryProbeBusy) return
        deliveryProbeBusy = true
        call("delivery_module", "subscribe", [lib.catalogTopic], function (subscribed) {
            deliveryProbeBusy = false
            if (deliveryState === "running" || deliverySubscribed) return
            if (!subscribed.ok && !Catalog.alreadyDone(subscribed.error)) {
                if (Catalog.notStartedYet(subscribed.error) && deliveryStartPending) {
                    if (!deliveryProbe.running) startDeliveryProbe()
                    return
                }
                return deliveryFailed("subscribe", subscribed.error)
            }
            deliveryProbe.stop()
            deliveryStartPending = false
            deliverySubscribed = true
            deliveryTries = 0
            deliveryState = "running"
            storePeer = 0
            historyFallback.restart()
            if (unannounced) announce(true)
            else if (hasOwnWorks) reannounceOwn()
        })
    }

    function onHistoryFallback() {
        if (deliveryState !== "running") return
        readHistory()
    }

    function deliveryFailed(step, why) {
        deliveryProbe.stop()
        deliveryStartPending = false
        deliveryStartGen++
        log("delivery " + step + ": " + why)
        if (deliveryTries < 2) {
            deliveryTries++
            deliveryRetry.restart()
        } else {
            deliveryState = "down"
        }
    }

    function dropQueuedCatalog(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || !queue.length) return
        var kept = []
        var i
        var changed = false
        for (i = 0; i < queue.length; i++) {
            if (queue[i] && queue[i].kind === "catalog" && queue[i].cid === cid) {
                changed = true
                continue
            }
            kept.push(queue[i])
        }
        if (changed) queue = kept
    }

    function applyDeliveryBody(body, timestamp) {
        var ann = Catalog.readAnnouncement(body)
        if (!ann) return
        if (ann.works && ann.works.length) {
            if (ann.cid) {
                rememberFetchedCatalog(ann.cid)
                clearRetryCatalog(ann.cid)
                dropQueuedCatalog(ann.cid)
                if (job && job.kind === "catalog" && job.cid === ann.cid)
                    job.inlineApplied = true
            }
            applyCatalogList(ann.works, ann.cid, timestamp)
            if (storageState === "running" && !job && !queue.length)
                shelfSettled()
            return
        }
        if (ann.cid)
            wantCatalog(ann.cid, timestamp)
    }

    function onMessage(hash, topic, body, timestamp, source) {
        if (topic && topic !== lib.catalogTopic) return
        if (source === "history") {
            deliveryHistoryReceived = true
        }
        if (hash) {
            if (seenMessages[hash]) return
            rememberSeenMessage(hash)
        }
        applyDeliveryBody(body, timestamp)
    }

    function readHistory() {
        if (storePeer >= storePeers.length) return
        var query = JSON.stringify({
            requestId: "parallel-shelf-" + storePeer,
            includeData: true,
            paginationForward: false,
            contentTopics: [lib.catalogTopic],
            paginationLimit: 50
        })
        call("delivery_module", "storeQuery", [query, storePeers[storePeer], 15000], function (answer) {
            var page = typeof answer.value === "string" ? Catalog.readJson(answer.value) : answer.value
            var messages = page && page.messages ? page.messages : []
            if (!answer.ok || !messages.length) {
                storePeer++
                readHistory()
                return
            }
            var i
            for (i = 0; i < messages.length; i++) {
                var hash = messages[i] && messages[i].messageHash ? String(messages[i].messageHash) : ""
                if (hash) {
                    if (seenMessages[hash]) continue
                    rememberSeenMessage(hash)
                }
                var message = messages[i] && messages[i].message ? messages[i].message : messages[i]
                applyDeliveryBody(message ? message.payload : "", message ? message.timestamp : 0)
            }
        }, 20000)
    }

    function extractMessageHash(value) {
        if (value === null || value === undefined) return ""
        var v = value
        if (typeof v === "string") {
            var unwrapped = Catalog.unwrapJson(v)
            if (unwrapped !== null && unwrapped !== undefined) v = unwrapped
        }
        if (typeof v === "string")
            return Catalog.cleanText(v, 200)
        if (v && typeof v === "object") {
            var h = v.messageHash || v.hash || v.id || ""
            return Catalog.cleanText(h, 200)
        }
        return ""
    }

    function announcePriority() {
        var ownMap = {}
        var keptMap = {}
        var list = works || []
        var i
        for (i = 0; i < list.length; i++) {
            var w = list[i]
            var cid = w && Catalog.cleanText(w.cid, 200)
            if (!cid) continue
            if (isMine(w)) ownMap[cid] = true
            else if (isKept(w)) keptMap[cid] = true
        }
        return { ownCids: ownMap, keptCids: keptMap }
    }

    function scheduleAnnounceRetry() {
        if (deliveryState !== "running") return
        var steps = (announceBackoffMs && announceBackoffMs.length)
            ? announceBackoffMs : [5000, 30000, 120000, 600000]
        var idx = Math.min(Math.max(0, announceBackoffStep), steps.length - 1)
        var delay = Math.max(10, Number(steps[idx]) || 5000)
        announceBackoffStep = Math.min(announceBackoffStep + 1, steps.length - 1)
        announceRetry.interval = delay
        announceRetry.restart()
    }

    function retryAnnounce() {
        if (deliveryState !== "running") return
        if (!unannounced && lastAnnounceCid) unannounced = lastAnnounceCid
        announcePending = true
        announce(false)
    }

    function reannounceOwn() {
        if (deliveryState !== "running" || !hasOwnWorks) return
        if (!unannounced) {
            var cid = lastAnnounceCid || Catalog.cleanText(saved.catalog, 200)
            if (cid) unannounced = cid
        }
        announcePending = true
        announce(true)
    }

    function announce(resetBackoff) {
        if (deliveryState !== "running") return
        var cid = unannounced || (announcePending ? (lastAnnounceCid || Catalog.cleanText(saved.catalog, 200)) : "")
        if (!cid && !(announcePending && hasOwnWorks)) return
        if (resetBackoff) {
            announceBackoffStep = 0
            announceRetry.stop()
        }
        var gen = ++announceGen
        lastAnnounceCid = cid
        var payload = Catalog.catalogPointer(cid, works, announcePriority())
        call("delivery_module", "send", [lib.catalogTopic, payload], function (sent) {
            if (gen !== announceGen) return
            if (!sent.ok) {
                log("announce: " + sent.error)
                if (!unannounced && cid) unannounced = cid
                announcePending = true
                scheduleAnnounceRetry()
                return
            }
            var hash = extractMessageHash(sent.value)
            if (hash) {
                lastAnnounceHash = hash
                rememberSeenMessage(hash)
            }
            if (unannounced === cid) unannounced = ""
            announcePending = false
        }, Math.max(200, Math.min(15000, lib.shareTimeoutMs)))
    }

    // ---- Fetching from Storage --------------------------------------------

    function wantCatalog(cid, deliveredAt) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || fetchedCatalogs[cid] || queue.length >= Catalog.QUEUE_MAX) return
        rememberFetchedCatalog(cid)
        log("want catalog " + cid)
        queue = queue.concat([{
            cid: cid,
            kind: "catalog",
            work: null,
            path: "",
            limit: Catalog.CATALOG_BYTES_MAX,
            deliveredAt: Catalog.stampAddedAt(deliveredAt)
        }])
        next()
    }

    function applyCatalogList(listed, cid, deliveredAt) {
        if (!listed) return
        listed = Catalog.filterWithdrawn(listed, saved.withdrawn)
        if (listed.length >= largestCatalog) {
            largestCatalog = listed.length
            if (cid) saved.catalog = cid
        }
        var at = Catalog.stampAddedAt(deliveredAt)
        var i
        if (at) {
            for (i = 0; i < listed.length; i++) {
                if (listed[i] && !Catalog.stampAddedAt(listed[i].addedAt))
                    listed[i].addedAt = at
            }
        }
        var before = works.length
        works = stampLocals(Catalog.filterWithdrawn(Catalog.merge(works, listed), saved.withdrawn))
        var names = []
        for (i = 0; i < listed.length; i++) {
            if (listed[i] && listed[i].title)
                names.push(listed[i].title)
        }
        log("catalog " + (cid || "") + " listed=" + listed.length
            + " shelf=" + works.length + " added=" + (works.length - before)
            + (names.length ? (" titles=" + names.join(", ")) : ""))
    }

    function ingestCatalog(text, cid, announce) {
        var listed = Catalog.readCatalog(text)
        if (!listed) {
            log("catalog ingest failed")
            return 0
        }
        if (cid) rememberFetchedCatalog(cid)
        applyCatalogList(listed, cid || "", 0)
        if (announce === false)
            largestCatalog = Math.max(largestCatalog, works.length)
        return listed.length
    }

    function isForbiddenWritePath(path) {
        if (files && typeof files.isForbiddenWritePath === "function")
            return files.isForbiddenWritePath(path)
        var viewDir = Catalog.folderOf(Catalog.pathOf(Qt.resolvedUrl("Library.qml")))
        return Catalog.isForbiddenWritePath(path, viewDir)
    }

    function tryLocation(loc) {
        if (ignoreStandardPaths) return ""
        try {
            var root = Catalog.pathOf(StandardPaths.writableLocation(loc)).replace(/\/+$/, "")
            if (root && root.charAt(0) === "/" && !Catalog.isGlobalTmp(root)
                    && !isForbiddenWritePath(root))
                return root
        } catch (e) {
        }
        return ""
    }

    function destRoot() {
        // When StandardPaths gives nothing, use core's module_data folder
        // (via files.holdRoot() / coreDataDir), never anything derived from
        // the QML file's location (Catalog.installRootFromQml is not used as
        // a writable fallback).
        if (!ignoreStandardPaths) {
            // Muster swarmWorkDir is instance persistence / AppData, not Cache.
            var keys = []
            try { keys.push(StandardPaths.AppDataLocation) } catch (e) {}
            try { keys.push(StandardPaths.AppLocalDataLocation) } catch (e) {}
            try { keys.push(StandardPaths.GenericDataLocation) } catch (e) {}
            try { keys.push(StandardPaths.CacheLocation) } catch (e) {}
            try { keys.push(StandardPaths.GenericCacheLocation) } catch (e) {}
            try { keys.push(StandardPaths.TempLocation) } catch (e) {}
            try { keys.push(StandardPaths.DocumentsLocation) } catch (e) {}
            try { keys.push(StandardPaths.DesktopLocation) } catch (e) {}
            try { keys.push(StandardPaths.HomeLocation) } catch (e) {}
            var i, root
            for (i = 0; i < keys.length; i++) {
                root = tryLocation(keys[i])
                if (root) return root
            }
        }
        if (files && typeof files.holdRoot === "function") {
            var held = files.holdRoot() || ""
            if (held && held.charAt(0) === "/" && !Catalog.isGlobalTmp(held)
                    && !isForbiddenWritePath(held))
                return held
        }
        return ""
    }

    function destKey(work) {
        if (!work) return ""
        return Catalog.safeId(work.id) || Catalog.cleanText(work.cid, 200) || ""
    }

    function rememberDest(work, path) {
        var key = destKey(work)
        path = Catalog.pathOf(path)
        if (!key || !path || path.charAt(0) !== "/") return
        var next = {}
        var k
        for (k in destById) next[k] = destById[k]
        next[key] = path
        destById = next
    }

    function destPath(work) {
        var key = destKey(work)
        if (key && destById[key])
            return destById[key]
        if (files && typeof files.caller === "function")
            return ""
        return Catalog.destPath(work, destRoot())
    }

    function downloadsDir() {
        var root = ""
        if (!ignoreStandardPaths) {
            try {
                root = Catalog.pathOf(StandardPaths.writableLocation(StandardPaths.DownloadLocation))
            } catch (e) {
                root = ""
            }
        }
        root = root.replace(/\/+$/, "")
        if (root && root.charAt(0) === "/" && !Catalog.isGlobalTmp(root)
                && !isForbiddenWritePath(root)) {
            if (root.indexOf("/Downloads") >= 0) return root
            return root + "/Downloads"
        }
        if (!ignoreStandardPaths) {
            try {
                root = Catalog.pathOf(StandardPaths.writableLocation(StandardPaths.HomeLocation))
            } catch (e2) {
                root = ""
            }
        }
        root = root.replace(/\/+$/, "")
        if (root && root.charAt(0) === "/" && !Catalog.isGlobalTmp(root)
                && !isForbiddenWritePath(root + "/Downloads"))
            return root + "/Downloads"
        if (homeDir) {
            var hd = String(homeDir).replace(/\/+$/, "") + "/Downloads"
            if (!isForbiddenWritePath(hd))
                return hd
        }
        return ""
    }

    function paintPathOf(path) {
        path = Catalog.safeSource(path)
        if (!path || path.charAt(0) !== "/") return ""
        if (Catalog.isGlobalTmp(path)) return ""
        if (path.indexOf("/Downloads/") >= 0 || path.indexOf("/Downloads") === path.length - 10)
            return ""
        return path
    }

    function keepLastShare(cid, bytes, path, own) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || !bytes || !bytes.length) return
        var copy = ["", bytes].join("")
        var next = {}
        var k
        var cur = lastShare
        for (k in cur) next[k] = cur[k]
        next[cid] = copy
        lastShare = next
        lastShareCid = cid
        lastShareBytes = copy
        // PdfDocument must not open ~/Downloads (Mac TCC). Prefer the
        // staged AppData copy this view still holds.
        path = paintPathOf(path) || paintPathOf(fileDisk) || paintPathOf(fileSource)
        if (path) {
            var filesNext = {}
            var curFiles = lastShareFile
            for (k in curFiles) filesNext[k] = curFiles[k]
            filesNext[cid] = path
            lastShareFile = filesNext
        }
        if (own !== false)
            ownCid(cid)
    }

    // PdfDocument URL from this view (not logoscore). file:// of the
    // staged AppData copy, never ~/Downloads. Open must not ask core.
    function viewPaintUrl(work) {
        var cid = work && Catalog.cleanText(work.cid, 200)
        var path = paintPathOf(cid && lastShareFile && lastShareFile[cid])
        if (path) return "file://" + path
        return ""
    }

    // Called once the hold file is on disk (Main.qml persistHold): Open and
    // Download read that file from then on, so the whole-file copies kept in
    // this QML process can go.
    function dropCachedBytes(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        var k
        var next = {}
        for (k in lastShare) if (k !== cid) next[k] = lastShare[k]
        lastShare = next
        if (lastShareCid === cid) lastShareBytes = ""
        if (shareHold && shareHold[cid] !== undefined) {
            var held = {}
            for (k in shareHold) if (k !== cid) held[k] = shareHold[k]
            shareHold = held
        }
    }

    function lastShareOf(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || !lastShare) return ""
        return lastShare[cid] || ""
    }

    // Bytes this QML view already holds. Open/Download use this first.
    // lastShare is not cleared here, on Open, or on Close.
    function viewBytes(work) {
        var cid = work && work.cid
        var want = work && work.size > 0 ? work.size : 0
        var filename = work && work.filename
        var cached = lastShareOf(cid)
        if (Catalog.shareHit(cached, want, filename)) return cached
        if (cid && cid === lastShareCid && Catalog.shareHit(lastShareBytes, want, filename))
            return lastShareBytes
        cached = heldShared(cid, want, filename)
        if (cached) return cached
        return ""
    }

    function holdShared(cid, bytes, skipDisk) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || !bytes || !bytes.length) return
        if (Catalog.isPageStub(bytes)) return
        keepLastShare(cid, bytes)
        var next = {}
        var k
        var cur = shareHold
        for (k in cur) next[k] = cur[k]
        next[cid] = lastShareOf(cid)
        shareHold = next
        if (files && typeof files.writeAll === "function")
            files.writeAll("memory:" + cid, bytes, function () {})
        if (!skipDisk && files && typeof files.persistHold === "function") {
            files.persistHold(cid, bytes, function () {})
        }
    }

    function heldShared(cid, want, filename) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return ""
        var bytes = lastShareOf(cid)
        if (!bytes && cid === lastShareCid) bytes = lastShareBytes
        if (!bytes) bytes = (shareHold && shareHold[cid]) || ""
        if (Catalog.shareHit(bytes, want, filename)) return bytes
        return ""
    }

    function workByCid(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return null
        var i
        for (i = 0; i < works.length; i++) {
            if (works[i] && Catalog.cleanText(works[i].cid, 200) === cid)
                return works[i]
        }
        return null
    }

    function rememberCard(cid, source, holdPath) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        var rec = {
            source: Catalog.safeSource(source),
            holdPath: Catalog.safeSource(holdPath)
        }
        var next = {}
        var k
        for (k in byCid) next[k] = byCid[k]
        next[cid] = rec
        byCid = next
        rememberLocal(cid, rec.source)
        if (rec.holdPath) rememberHold(cid, rec.holdPath)
        ownCid(cid)
    }

    function cardSource(work) {
        var cid = work && work.cid
        var rec = byCid[cid]
        return Catalog.safeSource(work && work.source)
            || localPath(cid)
            || (rec && rec.source)
            || ""
    }

    function cardHold(work) {
        var cid = work && work.cid
        var rec = byCid[cid]
        return Catalog.safeSource(work && work.holdPath)
            || holdSaved(cid)
            || (rec && rec.holdPath)
            || ""
    }

    function filledWork(work) {
        if (!work) return work
        var found = workByCid(work.cid)
        var view = {}
        var k
        var src = found || work
        for (k in src) view[k] = src[k]
        for (k in work) {
            if (view[k] === undefined) view[k] = work[k]
        }
        if (isMine(view)) {
            var source = cardSource(view)
            var hold = cardHold(view)
            if (source) view.source = source
            if (hold) view.holdPath = hold
            view.mine = true
        } else if (isKept(view)) {
            var keptHold = cardHold(view)
            if (keptHold) view.holdPath = keptHold
            view.kept = true
        }
        return view
    }

    // Proof only: treat a CID as a Parallel Shelf copy (not mine) without
    // rewriting saved.shelf. Fetch then downloadToUrl the CID.
    function unownCid(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        freezePersist = true
        forgetLocal(cid)
        var nextOwned = {}
        var k
        for (k in shelfOwned) {
            if (String(k) !== cid) nextOwned[k] = shelfOwned[k]
        }
        shelfOwned = nextOwned
        var list = []
        var i
        for (i = 0; i < works.length; i++) {
            var w = works[i]
            if (!w) continue
            var item = {}
            for (k in w) item[k] = w[k]
            if (String(item.cid) === cid) {
                delete item.mine
                delete item.source
                delete item.holdPath
            }
            list.push(item)
        }
        works = list
        log("unown cid=" + cid)
    }

    // Books this install Shared (saved.shelf / locals) are mine again.
    // Catalog extras stay not-mine. In-memory un-own from proofs is undone
    // without wiping persist.
    function restoreMine() {
        freezePersist = false
        var listed = Catalog.filterWithdrawn(onlyMine(Catalog.readCatalog(saved.shelf, true) || []), saved.withdrawn)
        var i, k
        for (i = 0; i < listed.length; i++) {
            if (listed[i] && listed[i].cid)
                ownCid(listed[i].cid)
        }
        var owned = {}
        for (i = 0; i < listed.length; i++) {
            if (listed[i] && listed[i].cid)
                owned[listed[i].cid] = listed[i]
        }
        var list = []
        var seen = {}
        for (i = 0; i < works.length; i++) {
            var w = works[i]
            if (!w || !w.cid) continue
            var cid = String(w.cid)
            var item = {}
            for (k in w) item[k] = w[k]
            var savedWork = owned[cid]
            if (savedWork || shelfOwned[cid] || localPath(cid)) {
                item.mine = true
                if (savedWork) {
                    if (savedWork.source) item.source = savedWork.source
                    if (savedWork.holdPath) item.holdPath = savedWork.holdPath
                    if (savedWork.addedAt && (!item.addedAt || savedWork.addedAt < item.addedAt))
                        item.addedAt = savedWork.addedAt
                }
                var src = localPath(cid)
                if (src && !Catalog.safeSource(item.source))
                    item.source = src
                ownCid(cid)
            } else {
                delete item.mine
                delete item.source
                delete item.holdPath
            }
            list.push(item)
            seen[cid] = true
        }
        for (i = 0; i < listed.length; i++) {
            var mine = listed[i]
            if (!mine || !mine.cid || seen[mine.cid]) continue
            mine.mine = true
            ownCid(mine.cid)
            list.push(mine)
        }
        works = Catalog.byAddTime(stampLocals(Catalog.filterWithdrawn(list, saved.withdrawn)))
        persistShelf()
        log("restore mine n=" + onlyMine(works).length + " shelf=" + works.length)
        return onlyMine(works).length
    }

    function stampByCid(list) {
        var i
        for (i = 0; i < (list || []).length; i++) {
            var w = list[i]
            if (!w || !w.cid) continue
            var rec = byCid[w.cid]
            if (!rec) continue
            if (!Catalog.safeSource(w.source) && rec.source) w.source = rec.source
            if (!Catalog.safeSource(w.holdPath) && rec.holdPath) w.holdPath = rec.holdPath
            w.mine = true
        }
        return list
    }

    function openEpubFromDisk(work, path, origin) {
        holdLoading = false
        openWatch.stop()
        openingWork = null
        lastFetchFrom = origin || "hold"
        fetchProgress = 1
        dropJob()
        function ready(resolvedPath) {
            epubReady(work, resolvedPath || path || "")
            if (resolvedPath || path)
                fileReady(work, resolvedPath || path)
            next()
        }
        var usable = paintPathOf(path)
        if (usable && files && typeof files.rememberSource === "function") {
            files.rememberSource(work.cid, usable, function () { ready(usable) })
            return
        }
        ready(path)
    }

    function openFromHold(work, bytes) {
        openWatch.stop()
        openingWork = null
        fetchProgress = 1
        log("open bytes cid=" + work.cid + " bytes=" + bytes.length)
        if (Catalog.isText(work.filename)) {
            textReady(work, Catalog.utf8decode(bytes))
            return
        }
        if (Catalog.isEpub(work.filename)) {
            var staged = paintPathOf(lastShareFile && lastShareFile[work.cid])
                || paintPathOf(cardHold(work))
            if (staged) {
                openEpubFromDisk(work, staged, lastFetchFrom || "lastShare")
                return
            }
            if (files && typeof files.persistHold === "function") {
                files.persistHold(work.cid, bytes, function (ok, holdPath) {
                    if (ok && holdPath) {
                        rememberHold(work.cid, holdPath)
                        openEpubFromDisk(work, holdPath, lastFetchFrom || "hold")
                    } else {
                        epubReady(work, "")
                    }
                }, cardSource(work))
                return
            }
            epubReady(work, "")
            return
        }
        if (work.kind === "audiobook") {
            destFor(work, function (audioDest) {
                if (audioDest && audioDest.charAt(0) === "/" && !Catalog.isGlobalTmp(audioDest)
                        && files && typeof files.writeAll === "function") {
                    files.ensureDir(audioDest, function () {
                        files.writeAll(audioDest, bytes, function (ok) {
                            if (ok) fileReady(work, audioDest)
                            else fetchFailed(work, Catalog.CHOOSE_AGAIN)
                        })
                    })
                    return
                }
                fetchFailed(work, Catalog.CHOOSE_AGAIN)
            })
            return
        }
        bytesReady(work, bytes)
        // Count stubs and Storage dest PDFs must not be overwritten.
        if (lastFetchFrom === "downloadToUrl" || lastFetchFrom === "hold")
            return
        if (Catalog.isPageStub(bytes))
            return
        destFor(work, function (dest) {
            if (dest && dest.charAt(0) === "/" && !Catalog.isGlobalTmp(dest)
                    && files && typeof files.writeAll === "function") {
                files.ensureDir(dest, function () {
                    files.writeAll(dest, bytes, function (ok) {
                        if (ok) fileReady(work, dest)
                    })
                })
            }
        })
    }

    function destFor(work, done) {
        if (typeof done !== "function") return
        var key = destKey(work)
        if (key && destById[key]) {
            log("destFor cid=" + (work && work.cid) + " dest=" + destById[key])
            done(destById[key])
            return
        }
        // Ask parallel_shelf_core for a path inside its own app folder instead
        // of building a view-local StandardPaths path under ~/Library.
        if (files && typeof files.fetchDest === "function" && typeof files.caller === "function") {
            var id = Catalog.safeId(work && work.id) || "book"
            var ext = Catalog.extensionOf(work && work.filename) || "pdf"
            files.fetchDest(id, ext, function (dest) {
                log("destFor cid=" + (work && work.cid) + " dest=" + dest)
                if (dest && dest.charAt(0) === "/" && !Catalog.isGlobalTmp(dest)
                        && !isForbiddenWritePath(dest)) {
                    rememberDest(work, dest)
                    done(dest)
                    return
                }
                done("")
            })
            return
        }
        var root = destRoot()
        var fallback = Catalog.destPath(work, root)
        log("destFor cid=" + (work && work.cid) + " dest=" + fallback)
        if (isForbiddenWritePath(fallback)) {
            done("")
            return
        }
        if (fallback && fallback.charAt(0) === "/" && !Catalog.isGlobalTmp(fallback)
                && root && fallback.indexOf(root + "/") === 0)
            done(fallback)
        else
            done("")
    }

    function findInFlightJob(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return null
        if (job && job.kind !== "catalog" && job.cid === cid)
            return job
        var i
        for (i = 0; i < queue.length; i++) {
            if (queue[i] && queue[i].kind !== "catalog" && queue[i].cid === cid)
                return queue[i]
        }
        return null
    }

    function joinOpenJob(existing, work) {
        if (!existing || !work) return
        existing.wantOpen = true
        existing.openWork = work
        if (!existing.work) existing.work = work
        openingWork = work
        holdLoading = false
        openWatch.stop()
        fetchProgress = Math.max(fetchProgress, existing.progress || 0)
        log("fetch join in-flight cid=" + existing.cid)
    }

    function joinSaveJob(existing, work, dest) {
        if (!existing || !work || !dest) return
        existing.wantSave = true
        if (!existing.saveWaiters) existing.saveWaiters = []
        var i
        var seen = false
        for (i = 0; i < existing.saveWaiters.length; i++) {
            if (existing.saveWaiters[i].dest === dest) {
                seen = true
                break
            }
        }
        if (!seen)
            existing.saveWaiters.push({ work: work, dest: dest })
        saveProgress = Math.max(saveProgress, existing.progress || fetchProgress || 0)
        log("save join in-flight cid=" + existing.cid)
    }

    function dropJob() {
        if (job && job.kind === "catalog" && job.cid && !job.inlineApplied) {
            var cid = job.cid
            var i, queued = false
            for (i = 0; i < queue.length; i++) {
                if (queue[i] && queue[i].kind === "catalog" && queue[i].cid === cid)
                    queued = true
            }
            if (!queued) {
                rememberFetchedCatalog(cid)
                queue = [{ cid: cid, kind: "catalog", work: null, path: "",
                           limit: Catalog.CATALOG_BYTES_MAX,
                           deliveredAt: job.deliveredAt || 0 }].concat(queue)
            }
        }
        jobWatch.stop()
        jobPoll.stop()
        jobGrace.stop()
        chainFallbackWatch.stop()
        job = null
        jobBytes = ""
        jobWant = 0
        jobSeen = 0
        jobDiskBytes = 0
        jobPollInFlight = false
        jobProgressBytes = 0
    }

    function retrieveFromStorage(work) {
        if (storageState === "down" && work && Catalog.validChainCid(work.chain)) {
            fetchFromChain(work, "open", "")
            return
        }
        var cid = work ? Catalog.cleanText(work.cid, 200) : ""
        if (cid) {
            var existing = findInFlightJob(cid)
            if (existing) {
                joinOpenJob(existing, work)
                return
            }
            var pending = activeDestFetches[cid]
            if (pending) {
                pending.work = work
                pending.wantOpen = true
                openingWork = work
                holdLoading = false
                openWatch.stop()
                return
            }
            activeDestFetches[cid] = { work: work, wantOpen: true, saveWaiters: [] }
        }
        destFor(work, function (dest) {
            var entry = cid ? activeDestFetches[cid] : null
            if (cid && activeDestFetches[cid] === entry)
                delete activeDestFetches[cid]
            var targetWork = (entry && entry.work) ? entry.work : work
            var waiters = (entry && entry.saveWaiters) ? entry.saveWaiters : []
            var stillOpening = !!(openingWork && targetWork && openingWork.cid === targetWork.cid)
            if (!stillOpening && !waiters.length) return
            var nowRunning = cid ? findInFlightJob(cid) : null
            if (nowRunning) {
                if (stillOpening) joinOpenJob(nowRunning, targetWork)
                var wi
                for (wi = 0; wi < waiters.length; wi++)
                    joinSaveJob(nowRunning, waiters[wi].work, waiters[wi].dest)
                return
            }
            if (dest && dest.charAt(0) === "/" && !Catalog.isGlobalTmp(dest)) {
                log("open dest cid=" + targetWork.cid + " path=" + dest)
                if (stillOpening) {
                    fetchFromStorage(targetWork, dest, waiters)
                } else if (waiters.length) {
                    saveAfter = { work: waiters[0].work, dest: waiters[0].dest, stage: dest }
                    queueSaveFetch(waiters[0].work, dest, waiters)
                }
                return
            }
            if (waiters.length) {
                saveBusy = false
                saveProgress = 0
                var si
                for (si = 0; si < waiters.length; si++)
                    saveFailed(waiters[si].work, "Could not write the file.")
            }
            if (!stillOpening) return
            if (Catalog.validChainCid(targetWork.chain)) {
                fetchFromChain(targetWork, "open", "")
                return
            }
            if (!isMine(targetWork)) scheduleRetryWork(targetWork)
            fetchFailed(targetWork, isMine(targetWork) ? Catalog.CHOOSE_AGAIN : Catalog.OFFLINE_BOOK)
        })
    }

    function fetch(work) {
        lastLocalMiss = ""
        lastFetchFrom = ""
        chainReadGen++
        chainFallbackWatch.stop()
        if (!work || !work.cid) {
            holdLoading = false
            openingWork = work
            fetchFailed(work, isMine(work) ? Catalog.CHOOSE_AGAIN : Catalog.OFFLINE_BOOK)
            return
        }
        var inflight = findInFlightJob(work.cid)
        if (inflight) {
            joinOpenJob(inflight, work)
            return
        }
        var pendingDest = activeDestFetches[Catalog.cleanText(work.cid, 200)]
        if (pendingDest) {
            pendingDest.work = work
            pendingDest.wantOpen = true
            openingWork = work
            holdLoading = false
            openWatch.stop()
            return
        }
        holdLoading = true
        openingWork = work
        openWatch.restart()
        fetchProgress = 0
        var cached = (isMine(work) || isKept(work)) ? viewBytes(work) : ""
        if (cached) {
            lastFetchFrom = "lastShare"
            fetchProgress = 1
            log("fetch lastShare cid=" + work.cid + " bytes=" + cached.length)
            dropJob()
            openFromHold(work, cached)
            next()
            return
        }

        function beginDisk(path, origin) {
            function openDisk(n) {
                n = Number(n) || 0
                // Miss (0) must not become 1 page: that hides Prev/Next
                // and "Page X of Y". Wait for the sidecar count marker.
                if (n < 1)
                    return
                holdLoading = false
                var stub = "%PDF-1.4\n"
                var i
                for (i = 0; i < n; i++) stub += "/Type/Page\n"
                lastFetchFrom = origin || "hold"
                fetchProgress = 1
                log("fetch disk cid=" + work.cid + " path=" + path + " pages=" + n)
                keepLastShare(work.cid, stub, path, isMine(work))
                dropJob()
                openFromHold(work, stub)
                next()
            }
            holdLoading = true
            if (files && typeof files.readPageCount === "function")
                files.readPageCount(work.cid, path, openDisk)
            else {
                holdLoading = false
                openDisk(1)
            }
        }

        function beginStorage() {
            if (!openingWork || openingWork.cid !== work.cid) return
            log("open start cid=" + work.cid + " downloadToUrl")
            retrieveFromStorage(work)
        }

        var triedCoreHold = false
        var triedCoreSource = false

        function askCoreSource() {
            if (triedCoreSource || !isMine(work) || !files || typeof files.caller !== "function") {
                beginStorage()
                return
            }
            triedCoreSource = true
            files.caller("parallel_shelf_core", "readSource", [work.cid], function (sr) {
                if (!openingWork || openingWork.cid !== work.cid) return
                var spath = Catalog.pathOf(sr && sr.value)
                if (sr && sr.ok && spath && spath.charAt(0) === "/") {
                    considerPath(spath, beginStorage, "source")
                    return
                }
                beginStorage()
            })
        }

        function askCoreHold() {
            var canCheckHold = isMine(work) || isKept(work) || !!(work && Catalog.validChainCid(work.chain))
            if (triedCoreHold || !canCheckHold || !files || typeof files.caller !== "function") {
                askCoreSource()
                return
            }
            triedCoreHold = true
            files.caller("parallel_shelf_core", "readHold", [work.cid], function (hr) {
                if (!openingWork || openingWork.cid !== work.cid) return
                var hpath = Catalog.pathOf(hr && hr.value)
                if (hr && hr.ok && hpath && hpath.charAt(0) === "/") {
                    considerPath(hpath, askCoreSource, "hold")
                    return
                }
                askCoreSource()
            })
        }

        function considerPath(path, onMiss, origin) {
            if (!path || path.charAt(0) !== "/") {
                onMiss()
                return
            }
            if (!files || typeof files.probe !== "function") {
                beginDisk(path, origin)
                return
            }
            files.probe(path, function (n) {
                if (!openingWork || openingWork.cid !== work.cid) return
                if (Catalog.isText(work.filename)) {
                    if (n > 0 && typeof files.readAll === "function") {
                        files.readAll(path, 0, function (p) {
                            if (p > fetchProgress && p < 1) fetchProgress = p
                        }, function (bytes) {
                            if (!openingWork || openingWork.cid !== work.cid) return
                            if (bytes && bytes.length) {
                                lastFetchFrom = origin || "hold"
                                dropJob()
                                openFromHold(work, bytes)
                                next()
                                return
                            }
                            onMiss()
                        })
                        return
                    }
                    log("open miss local cid=" + work.cid + " path=" + path + " n=" + n)
                    onMiss()
                    return
                }
                if (Catalog.isEpub(work.filename)) {
                    if (n >= 22) {
                        openEpubFromDisk(work, path, origin)
                        return
                    }
                    log("open miss local cid=" + work.cid + " path=" + path + " n=" + n)
                    onMiss()
                    return
                }
                if (n > 1000)
                    beginDisk(path, origin)
                else if (n > 0 && Catalog.extensionOf(work.filename) === "pdf"
                        && typeof files.readAll === "function") {
                    files.readAll(path, 0, function (p) {
                        if (p > fetchProgress && p < 1) fetchProgress = p
                    }, function (bytes) {
                        if (!openingWork || openingWork.cid !== work.cid) return
                        if (bytes && Catalog.isPdf(bytes)) {
                            lastFetchFrom = origin || "hold"
                            dropJob()
                            openFromHold(work, bytes)
                            next()
                            return
                        }
                        onMiss()
                    })
                } else {
                    log("open miss local cid=" + work.cid + " path=" + path + " n=" + n)
                    onMiss()
                }
            })
        }

        var filled = filledWork(work)
        var disk = ""
        var diskOrigin = "hold"
        var hasChain = !!(work && Catalog.validChainCid(work.chain))
        // Others never stream a catalog dest/source. Kept works and works with
        // `chain` try the local hold first, then Logos Storage, then LEZ.
        if (isMine(work)) {
            disk = cardHold(filled) || ""
            if (!disk) {
                disk = cardSource(filled) || ""
                if (disk) diskOrigin = "source"
            }
        } else if (isKept(work) || hasChain) {
            disk = cardHold(filled) || ""
        }
        if (disk)
            considerPath(disk, askCoreHold, diskOrigin)
        else if (isMine(work) || isKept(work) || hasChain)
            askCoreHold()
        else
            beginStorage()
    }

    function openHoldOrFail(work) {
        var want = work && work.size > 0 ? work.size : 0
        if (!(isMine(work) || isKept(work)) || !files || typeof files.loadHold !== "function") {
            if (!isMine(work)) scheduleRetryWork(work)
            fetchFailed(work, isMine(work) ? Catalog.CHOOSE_AGAIN : Catalog.OFFLINE_BOOK)
            return
        }
        files.loadHold(work.cid, want, function (bytes) {
            if (Catalog.shareHit(bytes, want, work.filename)) {
                lastFetchFrom = "hold"
                log("fetch hold cid=" + work.cid + " bytes=" + bytes.length)
                lastLocalMiss = ""
                openFromHold(work, bytes)
                return
            }
            fetchFailed(work, isMine(work) ? Catalog.CHOOSE_AGAIN : Catalog.OFFLINE_BOOK)
        }, function (p) {
            if (p > fetchProgress && p < 1) fetchProgress = p
        })
    }

    function openTimedOut() {
        var work = openingWork
        if (!work) return
        if (job && job.work && job.work.cid === work.cid) return
        log("open timeout cid=" + work.cid)
        var dest = destPath(work)
        // Counting a dest PDF takes longer than 1.8s. Do not restart the
        // count job — that wipes count-<cid>.png loads and never finishes.
        if (files && files.countJob && files.countJob.cid === work.cid) {
            log("open timeout wait count cid=" + work.cid
                + " tries=" + files.countJob.tries)
            openWatch.interval = 12000
            openWatch.restart()
            return
        }
        // Core fileSize often returns -1 for a dest that is already on
        // this machine. Only try that for our own shared work; remote works
        // wait on Storage's jobWatch instead.
        if (isMine(work) && dest && dest.charAt(0) === "/" && !Catalog.isGlobalTmp(dest)) {
            log("open timeout dest try cid=" + work.cid)
            if (Catalog.isEpub(work.filename)) {
                if (files && typeof files.probe === "function") {
                    files.probe(dest, function (n) {
                        if (!openingWork || openingWork.cid !== work.cid) return
                        if (n >= 22) openEpubFromDisk(work, dest, "downloadToUrl")
                        else fetchFailed(work, Catalog.CHOOSE_AGAIN)
                    })
                    return
                }
            } else {
                openFromDest(work, dest)
                return
            }
        }
        if (holdLoading) return
        if (!isMine(work)) scheduleRetryWork(work)
        fetchFailed(work, isMine(work) ? Catalog.CHOOSE_AGAIN : Catalog.OFFLINE_BOOK)
    }

    function readLocal(work, want, done, onProgress) {
        if (typeof done !== "function") return
        var cached = lastShareOf(work.cid)
        if (Catalog.shareHit(cached, want, work.filename)) {
            lastFetchFrom = "lastShare"
            log("fetch lastShare cid=" + work.cid + " bytes=" + cached.length)
            done(cached)
            return
        }
        cached = heldShared(work.cid, want, work.filename)
        if (cached) {
            lastFetchFrom = "ram"
            log("fetch ram cid=" + work.cid + " bytes=" + cached.length)
            done(cached)
            return
        }
        function tryRam() {
            cached = heldShared(work.cid, want, work.filename)
            if (cached) {
                lastFetchFrom = "ram"
                log("fetch ram cid=" + work.cid + " bytes=" + cached.length)
                done(cached)
                return
            }
            var mem = "memory:" + work.cid
            var n = files && typeof files.fileSize === "function" ? files.fileSize(mem) : -1
            if (n > 0 && (want <= 0 || n >= want) && files && typeof files.readPiece === "function") {
                files.readPiece(mem, 0, n, function (bytes) {
                    if (Catalog.shareHit(bytes, want, work.filename)) {
                        lastFetchFrom = "memory"
                        log("fetch memory cid=" + work.cid + " bytes=" + bytes.length)
                        holdShared(work.cid, bytes, true)
                        done(bytes)
                        return
                    }
                    done("")
                })
                return
            }
            done("")
        }
        function trySource() {
            var path = cardSource(work)
            if (!path || !files || typeof files.readAll !== "function") {
                tryRam()
                return
            }
            files.readAll(path, want, onProgress, function (bytes) {
                if (Catalog.shareHit(bytes, want, work.filename)
                        || Catalog.shareHit(bytes, bytes.length, work.filename)) {
                    lastFetchFrom = "source"
                    log("fetch source cid=" + work.cid + " bytes=" + bytes.length)
                    lastLocalMiss = ""
                    keepLastShare(work.cid, bytes)
                    holdShared(work.cid, bytes, true)
                    done(bytes)
                    return
                }
                tryRam()
            })
        }
        if (files && typeof files.loadHold === "function") {
            files.loadHold(work.cid, want, function (bytes) {
                if (Catalog.shareHit(bytes, want, work.filename)) {
                    lastFetchFrom = "hold"
                    log("fetch hold cid=" + work.cid + " bytes=" + bytes.length)
                    lastLocalMiss = ""
                    holdShared(work.cid, bytes, true)
                    done(bytes)
                    return
                }
                trySource()
            }, onProgress)
            return
        }
        trySource()
    }

    function takeBytes(work, done, onProgress) {
        if (typeof done !== "function") return
        var want = work && work.size > 0 ? work.size : 0
        if (!work || !work.cid) {
            done("")
            return
        }
        var cached = viewBytes(work)
        if (cached) {
            lastFetchFrom = "lastShare"
            if (typeof onProgress === "function") onProgress(1)
            done(cached)
            return
        }
        if (!files) {
            done("")
            return
        }
        function fromDest() {
            destFor(work, function (dest) {
                if (!dest || !files || typeof files.readAll !== "function") {
                    done("")
                    return
                }
                files.readAll(dest, want, onProgress, function (bytes) {
                    if (Catalog.shareHit(bytes, want, work.filename)) {
                        lastFetchFrom = "downloadToUrl"
                        done(bytes)
                        return
                    }
                    done("")
                })
            })
        }
        function fromQml() {
            var path = cardSource(filledWork(work))
            if (!path || typeof files.readAll !== "function") {
                fromDest()
                return
            }
            files.readAll(path, want, onProgress, function (bytes) {
                if (Catalog.shareHit(bytes, want, work.filename)) {
                    lastFetchFrom = "source"
                    done(bytes)
                    return
                }
                fromDest()
            })
        }
        function fromSource() {
            if (typeof files.loadSource !== "function") {
                fromQml()
                return
            }
            files.loadSource(work.cid, want, function (bytes) {
                if (Catalog.shareHit(bytes, want, work.filename)) {
                    lastFetchFrom = "source"
                    done(bytes)
                    return
                }
                fromQml()
            }, onProgress)
        }
        if (typeof files.loadHold !== "function") {
            fromSource()
            return
        }
        files.loadHold(work.cid, want, function (bytes) {
            if (Catalog.shareHit(bytes, want, work.filename)) {
                lastFetchFrom = "hold"
                done(bytes)
                return
            }
            fromSource()
        }, onProgress)
    }

    // Saves a copy into ~/Downloads/Parallel Shelf/<name> (auto-creating the
    // folder and appending " (2)" etc. so existing files are never overwritten).
    function saveCopy(work, dir) {
        if (!work) {
            saveFailed(work, "Could not write the file.")
            return
        }
        saveBusy = true
        saveProgress = 0.03
        function fail(why) {
            saveAfter = null
            saveBusy = false
            saveProgress = 0
            saveFailed(work, why)
        }
        if (!files || typeof files.downloadDest !== "function") {
            fail("Could not write the file.")
            return
        }
        var shownWork = displayWork(work) || work
        files.downloadDest(Catalog.saveName(shownWork), function (dest) {
            if (!dest || dest.charAt(0) !== "/") {
                fail("Could not write the file.")
                return
            }
            function finishOk() {
                saveBusy = false
                saveProgress = 1
                saveReady(work, dest)
            }
            function copyPath(path, next) {
                if (!path || !files || typeof files.copyFile !== "function") {
                    next()
                    return
                }
                files.copyFile(path, dest, function (ok) {
                    if (!ok) {
                        next()
                        return
                    }
                    var n = files.fileSize(dest)
                    var want = work && work.size > 0 ? work.size : 0
                    if (want > 0 && !(n >= want)) {
                        next()
                        return
                    }
                    if (!isMine(work))
                        keepWork(work, path, "")
                    finishOk()
                })
            }
            function writeViaCache(bytes) {
                if (!files || typeof files.writeAll !== "function") {
                    fail("Could not write the file.")
                    return
                }
                destFor(work, function (stagePath) {
                    if (!stagePath) {
                        fail("Could not write the file.")
                        return
                    }
                    files.ensureDir(stagePath, function () {
                        files.writeAll(stagePath, bytes, function (ok) {
                            if (!ok) {
                                fail("Could not write the file.")
                                return
                            }
                            files.copyFile(stagePath, dest, function (copied) {
                                if (copied) finishOk()
                                else fail("Could not write the file.")
                            })
                        }, function (p) { saveProgress = Math.min(0.9, p * 0.9) })
                    })
                })
            }
            function fromStorage() {
                if (!work || !work.cid) {
                    fail(isMine(work) ? Catalog.CHOOSE_AGAIN : Catalog.OFFLINE_BOOK)
                    return
                }
                var cid = Catalog.cleanText(work.cid, 200)
                var existing = findInFlightJob(cid)
                if (existing) {
                    joinSaveJob(existing, work, dest)
                    return
                }
                var pending = activeDestFetches[cid]
                if (pending) {
                    if (!pending.saveWaiters) pending.saveWaiters = []
                    pending.saveWaiters.push({ work: work, dest: dest })
                    return
                }
                if (storageState !== "running") {
                    if (Catalog.validChainCid(work.chain)) {
                        fetchFromChain(work, "save", dest)
                        return
                    }
                    fail(storageState === "starting"
                         ? "Logos Storage is still starting. Try again in a moment."
                         : "Logos Storage is not running, so this file cannot be downloaded.")
                    return
                }
                destFor(work, function (stagePath) {
                    var nowRunning = findInFlightJob(cid)
                    if (nowRunning) {
                        joinSaveJob(nowRunning, work, dest)
                        return
                    }
                    if (!stagePath || stagePath.charAt(0) !== "/" || Catalog.isGlobalTmp(stagePath)) {
                        fail("Could not write the file.")
                        return
                    }
                    if (files && typeof files.ensureDir === "function") {
                        try { files.ensureDir(stagePath, function () {}) } catch (e) {}
                    }
                    saveAfter = { work: work, dest: dest, stage: stagePath }
                    queueSaveFetch(work, stagePath, [{ work: work, dest: dest }])
                })
            }
            function fromDest() {
                destFor(work, function (stored) {
                    copyPath(stored, function () {
                        if (!isMine(work)) {
                            fromStorage()
                            return
                        }
                        takeBytes(work, function (bytes) {
                            if (Catalog.shareHit(bytes, work && work.size > 0 ? work.size : 0, work.filename)) {
                                writeViaCache(bytes)
                                return
                            }
                            fromStorage()
                        }, function (p) { saveProgress = Math.min(0.45, p * 0.45) })
                    })
                })
            }
            function fromSource() {
                if (!files || typeof files.caller !== "function") {
                    fromDest()
                    return
                }
                files.caller("parallel_shelf_core", "readSource", [work.cid], function (r) {
                    copyPath(Catalog.pathOf(r && r.value), fromDest)
                })
            }
            var saveCid = work ? Catalog.cleanText(work.cid, 200) : ""
            if (saveCid && (findInFlightJob(saveCid) || activeDestFetches[saveCid])) {
                fromStorage()
                return
            }
            if ((isMine(work) || isKept(work) || Catalog.validChainCid(work.chain))
                    && files && typeof files.caller === "function") {
                files.caller("parallel_shelf_core", "readHold", [work.cid], function (r) {
                    copyPath(Catalog.pathOf(r && r.value), isMine(work) ? fromSource : fromDest)
                })
                return
            }
            fromDest()
        })
    }

    function openFromDest(work, dest, origin) {
        dest = Catalog.safeSource(dest)
        if (!work || !dest || dest.charAt(0) !== "/") {
            fetchFailed(work, Catalog.CHOOSE_AGAIN)
            return
        }
        function openDisk(n) {
            n = Number(n) || 0
            if (n < 1)
                return
            holdLoading = false
            openWatch.interval = 1800
            var stub = "%PDF-1.4\n"
            var i
            for (i = 0; i < n; i++) stub += "/Type/Page\n"
            lastFetchFrom = origin || "downloadToUrl"
            fetchProgress = 1
            log("fetch disk cid=" + work.cid + " path=" + dest + " pages=" + n)
            keepLastShare(work.cid, stub, dest, isMine(work))
            dropJob()
            openFromHold(work, stub)
        }
        holdLoading = true
        openingWork = work
        openWatch.interval = 12000
        openWatch.restart()
        if (files && files.countJob && files.countJob.cid === work.cid
                && files.countJob.disk === dest) {
            log("open dest count wait cid=" + work.cid)
            return
        }
        if (files && typeof files.remember === "function" && work.size > 1000)
            files.remember(dest, work.size)
        if (files && typeof files.rememberSource === "function")
            files.rememberSource(work.cid, dest, function () {})
        if (files && typeof files.readPageCount === "function")
            files.readPageCount(work.cid, dest, openDisk)
        else {
            holdLoading = false
            openDisk(1)
        }
    }

    function fetchFromStorage(work, dest, saveWaiters) {
        if (!dest || dest.charAt(0) !== "/" || Catalog.isGlobalTmp(dest)) {
            openHoldOrFail(work)
            return
        }
        // Do not wait on hung QtRO mkdir. downloadToUrl writes the dest
        // file. If that dest is already a PDF, skip Storage and open it.
        if (files && typeof files.ensureDir === "function") {
            try { files.ensureDir(dest, function () {}) } catch (e) {}
        }
        if (files && typeof files.probe === "function") {
            files.probe(dest, function (n) {
                if (!openingWork || openingWork.cid !== work.cid) return
                // Others always downloadToUrl the CID. Mine and kept works open a
                // dest already cached on this machine when present.
                if ((isMine(work) || isKept(work)) && Catalog.isEpub(work.filename) && n >= 22) {
                    log("open dest already cid=" + work.cid + " n=" + n)
                    openEpubFromDisk(work, dest, "downloadToUrl")
                    return
                }
                if ((isMine(work) || isKept(work)) && n > 1000) {
                    log("open dest already cid=" + work.cid + " n=" + n)
                    openFromDest(work, dest)
                    return
                }
                if (!(n > 1000))
                    log("open dest missing cid=" + work.cid + " n=" + n)
                queueMusterFetch(work, dest, saveWaiters)
            })
            return
        }
        if (isMine(work)) {
            openFromDest(work, dest)
            return
        }
        queueMusterFetch(work, dest, saveWaiters)
    }

    function queueMusterFetch(work, dest, saveWaiters) {
        holdLoading = false
        openWatch.stop()
        var existing = findInFlightJob(work.cid)
        if (existing) {
            joinOpenJob(existing, work)
            var wi
            for (wi = 0; wi < (saveWaiters || []).length; wi++)
                joinSaveJob(existing, saveWaiters[wi].work, saveWaiters[wi].dest)
            return
        }
        var isText = Catalog.isText(work.filename)
        var waiters = (saveWaiters || []).slice(0)
        var wanted = {
            cid: work.cid, kind: isText ? "text" : "file", work: work, path: dest,
            local: false,
            limit: isText ? Catalog.TEXT_BYTES_MAX : Catalog.FILE_BYTES_MAX,
            wantOpen: true,
            openWork: work,
            wantSave: waiters.length > 0,
            saveWaiters: waiters,
            progress: 0
        }
        queue = [wanted].concat(queue)
        if (storageState !== "running" && work && Catalog.validChainCid(work.chain)) {
            chainFallbackWatch.interval = Math.max(50, lib.chainFallbackMs)
            chainFallbackWatch.restart()
        }
        next()
    }

    function queueSaveFetch(work, dest, saveWaiters) {
        var waiters = (saveWaiters && saveWaiters.length)
            ? saveWaiters.slice(0)
            : ((saveAfter && saveAfter.dest) ? [{ work: work, dest: saveAfter.dest }] : [])
        var existing = findInFlightJob(work.cid)
        if (existing) {
            var wi
            for (wi = 0; wi < waiters.length; wi++)
                joinSaveJob(existing, waiters[wi].work, waiters[wi].dest)
            return
        }
        var wanted = {
            cid: work.cid, kind: "save", work: work, path: dest,
            local: false,
            limit: Catalog.FILE_BYTES_MAX,
            wantOpen: false,
            openWork: null,
            wantSave: true,
            saveWaiters: waiters,
            progress: 0
        }
        queue = [wanted].concat(queue)
        next()
    }

    function queueFetch(work, path) {
        var existing = findInFlightJob(work.cid)
        if (existing) {
            joinOpenJob(existing, work)
            return
        }
        var isText = Catalog.isText(work.filename)
        var wanted = {
            cid: work.cid, kind: isText ? "text" : "file", work: work, path: path,
            local: false,
            limit: isText ? Catalog.TEXT_BYTES_MAX : Catalog.FILE_BYTES_MAX,
            wantOpen: true,
            openWork: work,
            wantSave: false,
            saveWaiters: [],
            progress: 0
        }
        queue = [wanted].concat(queue)
        next()
    }

    // Open of a dest file is downloadChunks + core writePiece. exists
    // is not called. "Context already initialized" is success on every
    // Storage method. "no answer" must not look like still-running.
    function stillGoing(answer) {
        if (!answer || answer.ok) return true
        if (Catalog.storageNoise(answer, answer.error)) return true
        var e = String(answer.error || "").toLowerCase()
        return e === "" || e === "no answer" || e.indexOf("timeout") >= 0
    }

    function openIfDestReady(started, notYet) {
        if (fetchedEnough()) {
            finishJob(true, "")
            return
        }
        if (!started.path) {
            notYet()
            return
        }
        liveSizeOf(started.path, function (n) {
            if (job !== started) return
            if (n > jobDiskBytes) jobDiskBytes = n
            if (n > jobSeen) jobSeen = n
            var want = jobWant || (started.work && started.work.size > 0 ? started.work.size : 0)
            if (n > 0 && (started.streamDone || want <= 0 || n >= want)) {
                if (destPdfReady(n) || destEpubReady(n)) {
                    finishJob(true, "")
                    return
                }
                readDestIntoJob(started, n, notYet)
            } else notYet()
        })
    }

    function readDestIntoJob(started, n, notYet) {
        if (!files || typeof files.readAll !== "function") {
            if (typeof notYet === "function") notYet()
            return
        }
        files.readAll(started.path, n, function (p) {
            if (p > fetchProgress && p < 1) fetchProgress = p
        }, function (held) {
            if (job !== started) return
            if (held && held.length) {
                jobBytes = held
                if (fetchedEnough()) {
                    lastFetchFrom = "downloadToUrl"
                    finishJob(true, "")
                    return
                }
            }
            if (typeof notYet === "function") notYet()
        })
    }

    function next() {
        if (storageState !== "running" || job) return
        if (!queue.length) {
            shelfSettled()
            return
        }
        var started = queue[0]
        queue = queue.slice(1)
        if ((started.kind === "file" || started.kind === "text" || started.kind === "save")
                && Catalog.isChainOnlyWork(started.work)) {
            // The file lives on LEZ only (it was added from LEZ); Logos Storage has no copy.
            var chainDest = (started.kind === "save" && saveAfter && saveAfter.dest) ? saveAfter.dest : ""
            if (started.kind === "save") saveAfter = null
            log("work is on LEZ only, fetch from LEZ cid=" + started.cid)
            fetchFromChain(started.work, started.kind === "save" ? "save" : "open", chainDest)
            return
        }
        job = started
        jobBytes = ""
        jobWant = (started.work && started.work.size > 0) ? started.work.size : 0
        jobSeen = 0
        jobDiskBytes = 0
        jobPollInFlight = false
        jobProgressBytes = 0
        if (started.wantOpen || started.kind === "file" || started.kind === "text")
            fetchProgress = 0
        started.asked = false
        if (started.local === undefined)
            started.local = started.kind === "file" || started.kind === "text"
        lastCallError = ""
        jobWatch.interval = fileJobTimeout(started)
        jobWatch.restart()
        if ((started.kind === "file" || started.kind === "text" || started.kind === "save")
                && started.work && Catalog.validChainCid(started.work.chain)) {
            chainFallbackWatch.interval = Math.max(50, lib.chainFallbackMs)
            chainFallbackWatch.restart()
        } else {
            chainFallbackWatch.stop()
        }
        if (started.path) {
            jobPoll.interval = Math.max(20, lib.fetchPollIntervalMs)
            jobPoll.restart()
        } else {
            jobPoll.stop()
        }
        log("fetch " + started.kind + " cid=" + started.cid
            + (started.path ? (" path=" + started.path) : "")
            + (started.kind === "catalog" ? " downloadChunks" : " downloadToUrl"))
        startDownload(started)
    }

    function fileJobTimeout(started) {
        if (started && started.kind === "catalog")
            return 60000
        return Math.max(50, lib.fetchStallMs)
    }

    function startDownload(started) {
        if (job !== started || started.asked) return
        if (started.kind === "catalog") {
            started.asked = true
            started.local = false
            log("fetch catalog cid=" + started.cid + " downloadChunks advertise=true")
            // storage_module_plugin.h:374 — downloadChunks(cid, local, chunkSize, isPrivate, advertise)
            call("storage_module", "downloadChunks",
                 [started.cid, false, Catalog.BLOCK, false, true], function (accepted) {
                if (job !== started) return
                if (accepted && accepted.ok) return
                if (lastStorageNoise || Catalog.storageNoise(accepted, accepted && accepted.error))
                    return
                if (stillGoing(accepted)) return
                finishJob(false, (accepted && accepted.error) || "The catalog could not be read.")
            }, 65000)
            return
        }
        if (!started.path || started.path.charAt(0) !== "/" || Catalog.isGlobalTmp(started.path)) {
            openHoldThenFinish(started, "no dest")
            return
        }
        started.asked = true
        function asked(accepted) {
            if (job !== started) return
            // storage_module_plugin.h:350-356 — downloadToUrl is asynchronous;
            // ok means the download was dispatched. Completion arrives via
            // storageDownloadDone (or jobPoll if events are dropped).
            if (accepted && accepted.ok) return
            openIfDestReady(started, function () {
                if (job !== started) return
                if (lastStorageNoise || Catalog.storageNoise(accepted, accepted && accepted.error))
                    return
                if (stillGoing(accepted)) return
                if (started.kind === "save" || started.kind === "add") {
                    finishJob(false, Catalog.OFFLINE_BOOK)
                    return
                }
                openHoldThenFinish(started, lastCallError || (accepted && accepted.error)
                                   || Catalog.OFFLINE_BOOK)
            })
        }
        log("fetch downloadToUrl local=false advertise=true " + started.path)
        // storage_module_plugin.h:355 — downloadToUrl(cid, filePath, local, chunkSize, isPrivate, advertise)
        call("storage_module", "downloadToUrl",
             [started.cid, started.path, false, Catalog.BLOCK, false, true], asked, 65000)
    }

    function openHoldThenFinish(started, why) {
        if (!started || job !== started) return
        if (started.kind === "catalog") {
            finishJob(false, why || "The catalog could not be read.")
            return
        }
        if (started.kind === "save" || started.kind === "add") {
            finishJob(false, readerWhy(why) || Catalog.OFFLINE_BOOK)
            return
        }
        var miss = readerWhy(why) || Catalog.OFFLINE_BOOK
        if (started.triedHold) {
            finishJob(false, isMine(started.work) ? Catalog.CHOOSE_AGAIN : miss)
            return
        }
        started.triedHold = true
        var work = started.work
        if (!(isMine(work) || isKept(work)) || !work || !files || typeof files.loadHold !== "function") {
            finishJob(false, isMine(work) ? Catalog.CHOOSE_AGAIN : miss)
            return
        }
        var want = work.size > 0 ? work.size : 0
        files.loadHold(work.cid, want, function (bytes) {
            if (job !== started) return
            if (Catalog.shareHit(bytes, want, work.filename)) {
                lastFetchFrom = "hold"
                log("fetch hold cid=" + work.cid + " bytes=" + bytes.length)
                jobBytes = bytes
                finishJob(true, "")
                return
            }
            finishJob(false, isMine(work) ? Catalog.CHOOSE_AGAIN : miss)
        }, function (p) {
            if (p > fetchProgress && p < 1) fetchProgress = p
        })
    }

    function scheduleRetryWork(work) {
        if (!work || !work.cid) return
        if (Catalog.isChainOnlyWork(work)) return
        var cid = Catalog.cleanText(work.cid, 200)
        if (!cid) return
        var keys = Object.keys(retryWorks)
        if (!retryWorks[cid] && keys.length >= 20) return
        var next = {}
        var k
        for (k in retryWorks) next[k] = retryWorks[k]
        var prev = next[cid]
        next[cid] = { work: work, tries: prev ? prev.tries : 0 }
        retryWorks = next
        if (!bgRetry.running) bgRetry.start()
    }

    function scheduleRetryCatalog(cid, deliveredAt) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        var keys = Object.keys(retryCatalogs)
        if (!retryCatalogs[cid] && keys.length >= 10) return
        var next = {}
        var k
        for (k in retryCatalogs) next[k] = retryCatalogs[k]
        var prev = next[cid]
        next[cid] = { deliveredAt: deliveredAt || 0, tries: prev ? prev.tries : 0 }
        retryCatalogs = next
        if (!bgRetry.running) bgRetry.start()
    }

    function clearRetryWork(cid) {
        if (!cid || !retryWorks[cid]) return
        var next = {}
        var k
        for (k in retryWorks) {
            if (k !== cid) next[k] = retryWorks[k]
        }
        retryWorks = next
        maybeStopBgRetry()
    }

    function clearRetryCatalog(cid) {
        if (!cid || !retryCatalogs[cid]) return
        var next = {}
        var k
        for (k in retryCatalogs) {
            if (k !== cid) next[k] = retryCatalogs[k]
        }
        retryCatalogs = next
        maybeStopBgRetry()
    }

    function maybeStopBgRetry() {
        if (!Object.keys(retryWorks).length && !Object.keys(retryCatalogs).length)
            bgRetry.stop()
    }

    function runBgRetry() {
        if (storageState !== "running" || job || bgManifestCid) return
        var catKeys = Object.keys(retryCatalogs)
        if (catKeys.length) {
            var catCid = catKeys[0]
            var catRec = retryCatalogs[catCid]
            if (!catRec || catRec.tries >= 6) {
                clearRetryCatalog(catCid)
                return
            }
            catRec.tries++
            forgetFetchedCatalog(catCid)
            wantCatalog(catCid, catRec.deliveredAt)
            return
        }
        var workKeys = Object.keys(retryWorks)
        if (!workKeys.length) {
            bgRetry.stop()
            return
        }
        var cid = workKeys[0]
        var rec = retryWorks[cid]
        if (!rec || rec.tries >= 12) {
            clearRetryWork(cid)
            return
        }
        rec.tries++
        bgManifestCid = cid
        log("bg retry downloadManifest cid=" + cid + " try=" + rec.tries)
        // storage_module_plugin.h:510 — downloadManifest(cid, isPrivate, advertise)
        call("storage_module", "downloadManifest", [cid, false, true], function (dispatched) {
            if (!dispatched || !dispatched.ok) {
                if (bgManifestCid === cid) bgManifestCid = ""
            }
        }, 15000)
    }

    function onManifest(p) {
        if (bgManifestCid && p.cid === bgManifestCid) {
            var cid = bgManifestCid
            bgManifestCid = ""
            var rec = retryWorks[cid]
            if (p.success === true && rec) {
                log("bg retry manifest found cid=" + cid + ", fetching in background")
                clearRetryWork(cid)
                // storage_module_plugin.h:405 — fetch(cid, isPrivate, advertise)
                call("storage_module", "fetch", [cid, false, true], function () {}, 35000)
                rememberDownloaded(cid)
                workAvailable(rec.work)
            }
            return
        }
        if (!job || (p.cid && p.cid !== job.cid)) return
        if (p.success === false) {
            if (Catalog.alreadyInitialized(p.error)) return
            finishJob(false, p.error || Catalog.OFFLINE_BOOK)
            return
        }
        if (p.manifest && p.manifest.datasetSize > 0)
            jobWant = p.manifest.datasetSize
        startDownload(job)
    }

    function pollJob() {
        if (!job || !job.path || jobPollInFlight) return
        if (fetchedEnough()) {
            finishJob(true, "")
            return
        }
        var started = job
        jobPollInFlight = true
        liveSizeOf(started.path, function (n) {
            jobPollInFlight = false
            if (job !== started) return
            n = Number(n) || 0
            var want = jobWant || (started.work && started.work.size > 0 ? started.work.size : 0)
            if (n > jobDiskBytes) {
                jobDiskBytes = n
                if (n > jobSeen) jobSeen = n
                jobWatch.restart()
                if (chainFallbackWatch.running) chainFallbackWatch.restart()
            }
            if (want > 0 && n > 0) {
                var ratio = Math.min(1, n / want)
                started.progress = Math.max(started.progress || 0, ratio)
                if (started.wantSave || started.kind === "save")
                    saveProgress = Math.max(saveProgress, ratio)
                if (started.kind === "add")
                    chainFetchProgress = Math.max(chainFetchProgress, 0.15 + ratio * 0.75)
                if (started.wantOpen || started.kind === "file" || started.kind === "text")
                    fetchProgress = Math.max(fetchProgress, ratio)
            }
            if (want <= 0 && n > 0 && !started.pulled) {
                pullPieces(started)
                return
            }
            if (fetchedEnough()) {
                finishJob(true, "")
                return
            }
            if (n > 0 && ((want > 0 && n >= want) || (want <= 0 && (started.streamDone || started.pulledDone)))) {
                if (started.kind === "save" || started.kind === "add") {
                    finishJob(true, "")
                    return
                }
                if (destPdfReady(n) || destEpubReady(n)) {
                    finishJob(true, "")
                    return
                }
                readDestIntoJob(started, n, function () {})
            }
        })
    }

    function jobProgress(p) {
        if (!job || (p.sessionId && p.sessionId !== job.cid)) return
        if (p.success === false) {
            if (!fetchedEnough()) retryWithoutLocal(job)
            return
        }
        var delta = Number(p.bytes) || 0
        if (p.chunk || delta > 0) {
            jobWatch.restart()
            if (chainFallbackWatch.running)
                chainFallbackWatch.restart()
        }
        var size = 0
        if (p.chunk) {
            var piece = Catalog.b64decode(p.chunk)
            var at = jobBytes.length
            jobBytes += piece
            size = jobBytes.length
            var dest = job.path ? job.path : ("memory:" + job.cid)
            if (files && typeof files.writePiece === "function" && piece.length)
                files.writePiece(dest, at, piece, function () {})
            if (jobWant > 0) {
                var chunkPct = Math.min(1, size / jobWant)
                job.progress = Math.max(job.progress || 0, chunkPct)
                fetchProgress = Math.max(fetchProgress, chunkPct)
            }
            if (size > jobSeen) jobSeen = size
            if (fetchedEnough()) {
                finishJob(true, "")
                return
            }
        } else if (p.bytes || p.total) {
            size = p.total > 0 ? p.total : 0
            // storage_module_plugin.cpp:193-206 emits incremental delta bytes per event.
            jobProgressBytes += delta
            if (size > 0 && jobProgressBytes > size) jobProgressBytes = size
            if (size > 0) {
                var pct = Math.min(1, jobProgressBytes / size)
                job.progress = Math.max(job.progress || 0, pct)
                if (job.wantSave || job.kind === "save")
                    saveProgress = Math.max(saveProgress, pct)
                if (job.kind === "add")
                    chainFetchProgress = Math.max(chainFetchProgress, 0.15 + pct * 0.75)
                if (job.wantOpen || job.kind === "file" || job.kind === "text")
                    fetchProgress = Math.max(fetchProgress, pct)
            }
            if (jobProgressBytes > jobSeen) jobSeen = jobProgressBytes
            if (p.total > jobWant) jobWant = p.total
        }
        if (!job) return
        if (size > job.limit)
            finishJob(false, "It is larger than Parallel Shelf will open.")
    }

    // Reverse of Share's sendFilePart: size from manifests(), pieces into
    // jobBytes / memory:<cid>. downloadChunks may already be streaming;
    // this fills jobWant so Open can finish without downloadCancel.
    function pullPieces(started) {
        if (!started || started.kind === "catalog" || started.pulled) return
        started.pulled = true
        call("storage_module", "manifests", [], function (listed) {
            if (job !== started) return
            var found = Catalog.listedCids(listed && listed.value)
            var size = started.work && started.work.size > 0 ? started.work.size : 0
            var i
            for (i = 0; i < found.length; i++) {
                if (found[i].cid === started.cid && found[i].size > 0)
                    size = found[i].size
            }
            if (size > 0) jobWant = size
            started.pulledDone = true
            if (fetchedEnough()) finishJob(true, "")
            else if (started.path && jobDiskBytes > 0 && (jobWant <= 0 || jobDiskBytes >= jobWant))
                pollJob()
        })
    }

    function jobTimedOut() {
        if (!job) return
        var started = job
        if (fetchedEnough()) {
            finishJob(true, "")
            return
        }
        if (jobBytes.length > jobSeen) {
            jobSeen = jobBytes.length
            jobWatch.restart()
            return
        }
        if (jobBytes.length > 0 && Catalog.isPdf(jobBytes)) {
            finishJob(true, "")
            return
        }
        var stallMsg = started.kind === "catalog"
            ? (lastCallError || "The catalog could not be read.")
            : Catalog.STALLED_BOOK
        if (started.path) {
            liveSizeOf(started.path, function (n) {
                if (job !== started) return
                n = Number(n) || 0
                var want = jobWant || (started.work && started.work.size > 0 ? started.work.size : 0)
                if (n > jobDiskBytes) {
                    jobDiskBytes = n
                    if (n > jobSeen) jobSeen = n
                    if (n > 0 && want > 0 && n >= want) {
                        if (started.kind === "save" || started.kind === "add") {
                            finishJob(true, "")
                            return
                        }
                        if (destPdfReady(n) || destEpubReady(n)) {
                            finishJob(true, "")
                            return
                        }
                        readDestIntoJob(started, n, function () {
                            if (job !== started) return
                            openHoldThenFinish(started, stallMsg)
                        })
                        return
                    }
                    jobWatch.restart()
                    return
                }
                if (n > 0 && (want <= 0 || n >= want)) {
                    if (started.kind === "save" || started.kind === "add") {
                        finishJob(true, "")
                        return
                    }
                    if (destPdfReady(n) || destEpubReady(n)) {
                        finishJob(true, "")
                        return
                    }
                    readDestIntoJob(started, n, function () {
                        if (job !== started) return
                        openHoldThenFinish(started, stallMsg)
                    })
                    return
                }
                openHoldThenFinish(started, stallMsg)
            })
            return
        }
        openHoldThenFinish(started, stallMsg)
    }

    function deliverJoinedSaves(done, ok, failWhy) {
        var waiters = (done.saveWaiters || []).slice(0)
        if (saveAfter && saveAfter.dest && done.work && saveAfter.work && saveAfter.work.id === done.work.id) {
            var already = false
            var j
            for (j = 0; j < waiters.length; j++) {
                if (waiters[j].dest === saveAfter.dest) { already = true; break }
            }
            if (!already)
                waiters.push({ work: saveAfter.work, dest: saveAfter.dest })
            saveAfter = null
        }
        if (!waiters.length) return false
        if (!ok) {
            saveBusy = false
            saveProgress = 0
            var fi
            for (fi = 0; fi < waiters.length; fi++)
                saveFailed(waiters[fi].work, failWhy)
            return true
        }
        var remaining = waiters.length
        function copyOne(w) {
            if (w.dest && done.path && w.dest !== done.path
                    && files && typeof files.copyFile === "function") {
                files.copyFile(done.path, w.dest, function (copied) {
                    remaining--
                    if (remaining <= 0) saveBusy = false
                    if (copied) {
                        saveProgress = 1
                        saveReady(w.work, w.dest)
                    } else {
                        saveProgress = 0
                        saveFailed(w.work, "Could not write the file.")
                    }
                })
                return
            }
            remaining--
            if (remaining <= 0) saveBusy = false
            saveProgress = 1
            saveReady(w.work, w.dest || done.path)
        }
        var i
        for (i = 0; i < waiters.length; i++)
            copyOne(waiters[i])
        return true
    }

    function openJoinedFromDisk(openWork, path) {
        if (!openWork || !path) return
        if (Catalog.isText(openWork.filename)) {
            if (files && typeof files.readAll === "function") {
                files.readAll(path, 0, function () {}, function (bytes) {
                    if (bytes && bytes.length)
                        textReady(openWork, Catalog.utf8decode(bytes))
                    else
                        fetchFailed(openWork, Catalog.OFFLINE_BOOK)
                })
            } else {
                fetchFailed(openWork, Catalog.OFFLINE_BOOK)
            }
            return
        }
        if (Catalog.isEpub(openWork.filename)) {
            openEpubFromDisk(openWork, path, "downloadToUrl")
            return
        }
        if (Catalog.extensionOf(openWork.filename) === "pdf") {
            openFromDest(openWork, path)
            return
        }
        fileReady(openWork, path)
    }

    function finishJob(ok, why) {
        if (!job) return
        if (!ok && job.kind !== "catalog" && job.kind !== "save" && job.kind !== "add" && !job.triedHold) {
            openHoldThenFinish(job, why)
            return
        }
        var done = job
        var bytes = jobBytes
        job = null
        jobBytes = ""
        jobWant = 0
        jobSeen = 0
        jobDiskBytes = 0
        jobPollInFlight = false
        jobProgressBytes = 0
        jobWatch.stop()
        jobPoll.stop()
        jobGrace.stop()
        chainFallbackWatch.stop()

        var openWork = done.openWork || done.work

        if (done.kind === "catalog") {
            var listed = ok ? Catalog.readCatalog(Catalog.utf8decode(bytes)) : null
            if (listed) {
                clearRetryCatalog(done.cid)
                rememberDownloaded(done.cid)
                applyCatalogList(listed, done.cid, done.deliveredAt)
            } else {
                log("catalog " + done.cid + " could not be read: " + (why || "empty"))
                if (done.cid && !done.inlineApplied) {
                    forgetFetchedCatalog(done.cid)
                    scheduleRetryCatalog(done.cid, done.deliveredAt)
                }
            }
        } else if (done.kind === "add") {
            if (done.addGen !== chainFetchGen || !fetchingChain) {
                next()
                return
            }
            if (!ok) {
                failAddFetch(readerWhy(why) || Catalog.OFFLINE_BOOK)
                next()
                return
            }
            finishStorageAdd(done.addGen, done.path, done.addName || "")
            next()
            return
        } else if (done.kind === "save") {
            var targetDest = (saveAfter && saveAfter.dest) ? saveAfter.dest
                : ((done.saveWaiters && done.saveWaiters.length) ? done.saveWaiters[0].dest : "")
            if (ok) {
                clearRetryWork(done.cid)
                rememberDownloaded(done.cid)
                if (done.work && !isMine(done.work))
                    keepWork(done.work, done.path, bytes)
                deliverJoinedSaves(done, true, "")
                if (done.wantOpen && openWork && done.path)
                    openJoinedFromDisk(openWork, done.path)
            } else if (done.work && Catalog.validChainCid(done.work.chain)) {
                saveAfter = null
                fetchFromChain(done.work, "save", targetDest)
                return
            } else {
                if (done.work && !isMine(done.work))
                    scheduleRetryWork(done.work)
                var errMsg = (done.work && isMine(done.work))
                    ? Catalog.CHOOSE_AGAIN
                    : (Catalog.alreadyInitialized(why) ? Catalog.OFFLINE_BOOK : (readerWhy(why) || Catalog.OFFLINE_BOOK))
                deliverJoinedSaves(done, false, errMsg)
                if (done.wantOpen && openWork)
                    fetchFailed(openWork, errMsg)
            }
        } else if (ok && !bytes.length && done.path && openWork && Catalog.extensionOf(openWork.filename) === "pdf") {
            clearRetryWork(done.cid)
            rememberDownloaded(done.cid)
            if (!isMine(openWork))
                keepWork(openWork, done.path, "")
            deliverJoinedSaves(done, true, "")
            openFromDest(openWork, done.path)
            next()
            return
        } else if (ok && done.path && openWork && Catalog.isEpub(openWork.filename)) {
            clearRetryWork(done.cid)
            rememberDownloaded(done.cid)
            if (!isMine(openWork))
                keepWork(openWork, done.path, "")
            deliverJoinedSaves(done, true, "")
            openEpubFromDisk(openWork, done.path, "downloadToUrl")
            return
        } else if (!ok) {
            if (openWork && Catalog.validChainCid(openWork.chain)) {
                var savedTarget = (saveAfter && saveAfter.work && saveAfter.work.id === openWork.id)
                    ? saveAfter.dest : ""
                if (savedTarget) saveAfter = null
                fetchFromChain(openWork, savedTarget ? "save" : "open", savedTarget)
                return
            }
            var failWhy = (openWork && isMine(openWork))
                ? Catalog.CHOOSE_AGAIN
                : (Catalog.alreadyInitialized(why) ? Catalog.OFFLINE_BOOK : (readerWhy(why) || Catalog.OFFLINE_BOOK))
            if (openWork && !isMine(openWork))
                scheduleRetryWork(openWork)
            var hadSaves = deliverJoinedSaves(done, false, failWhy)
            if (done.wantOpen || !hadSaves)
                fetchFailed(openWork, failWhy)
        } else if (done.kind === "text") {
            if (!bytes.length) {
                if (openWork && !isMine(openWork)) scheduleRetryWork(openWork)
                deliverJoinedSaves(done, false, Catalog.OFFLINE_BOOK)
                fetchFailed(openWork, Catalog.OFFLINE_BOOK)
            } else {
                clearRetryWork(done.cid)
                rememberDownloaded(done.cid)
                if (!isMine(openWork))
                    keepWork(openWork, done.path, bytes)
                deliverJoinedSaves(done, true, "")
                textReady(openWork, Catalog.utf8decode(bytes))
            }
        } else if (bytes.length && (Catalog.extensionOf(openWork && openWork.filename) !== "pdf"
                || Catalog.isPdf(bytes))) {
            clearRetryWork(done.cid)
            rememberDownloaded(done.cid)
            if (!isMine(openWork))
                keepWork(openWork, done.path, bytes)
            deliverJoinedSaves(done, true, "")
            if (isMine(openWork))
                holdShared(openWork.cid, bytes)
            if (!lastFetchFrom)
                lastFetchFrom = done.path ? "downloadToUrl" : "hold"
            bytesReady(openWork, bytes)
            if (done.path) fileReady(openWork, done.path)
        } else {
            if (openWork && !isMine(openWork)) scheduleRetryWork(openWork)
            deliverJoinedSaves(done, false, Catalog.OFFLINE_BOOK)
            fetchFailed(openWork, Catalog.OFFLINE_BOOK)
        }
        next()
    }

    function saveFetchedBytes(done, bytes) {
        function opened() {
            bytesReady(done.work, bytes)
            next()
        }
        if (!done.path || !files || typeof files.writeAll !== "function") {
            opened()
            return
        }
        files.writeAll(done.path, bytes, function (ok) {
            if (ok) fileReady(done.work, done.path)
            opened()
        })
    }

    function confirmFetchedFile(done) {
        if (!files || typeof files.stat !== "function") {
            fileReady(done.work, done.path)
            next()
            return
        }
        files.stat(done.path, function (n) {
            var want = done.work && done.work.size > 0 ? done.work.size : 0
            if (n > 0 && (want <= 0 || n >= want))
                fileReady(done.work, done.path)
            else
                fetchFailed(done.work, "Logos Storage could not find it.")
            next()
        })
    }

    function shelfSettled() {
        if (!sharing && !stoppingShare && works.length > largestCatalog && !catalogBusy && !republish.running && catalogFailures < 5) {
            republish.interval = 2000 + Math.floor(Math.random() * 4000)
            republish.start()
        }
    }

    // ---- LEZ chain & LNS name fetches -------------------------------------

    function onChainFallbackTimeout() {
        if (job) {
            if (fetchedEnough()) {
                finishJob(true, "")
                return
            }
            if (job.work && Catalog.validChainCid(job.work.chain)) {
                var stalled = job
                var targetDest = (stalled.kind === "save" && saveAfter && saveAfter.dest)
                    ? saveAfter.dest : ""
                if (stalled.kind === "save") saveAfter = null
                log("storage no progress for " + lib.chainFallbackMs + "ms, falling back to LEZ cid=" + stalled.cid)
                dropJob()
                fetchFromChain(stalled.work, stalled.kind === "save" ? "save" : "open", targetDest)
            }
            return
        }
        if (queue.length > 0 && queue[0] && queue[0].work && Catalog.validChainCid(queue[0].work.chain)) {
            var queued = queue[0]
            queue = queue.slice(1)
            var qDest = (queued.kind === "save" && saveAfter && saveAfter.dest) ? saveAfter.dest : ""
            if (queued.kind === "save") saveAfter = null
            log("storage not ready in " + lib.chainFallbackMs + "ms, falling back to LEZ cid=" + queued.cid)
            fetchFromChain(queued.work, queued.kind === "save" ? "save" : "open", qDest)
        }
    }

    function fetchFromChain(work, mode, saveDest) {
        var chainCid = work ? (Catalog.validChainCid(work.chain) || Catalog.validChainCid(work.cid)) : ""
        if (!work || !chainCid) {
            if (mode === "save") {
                saveBusy = false
                saveProgress = 0
                saveFailed(work, Catalog.OFFLINE_BOOK)
            } else {
                fetchFailed(work, Catalog.OFFLINE_BOOK)
            }
            next()
            return
        }
        var gen = ++chainReadGen
        chainFallbackWatch.stop()
        openWatch.stop()
        holdLoading = false
        if (mode === "save") {
            saveProgress = Math.max(saveProgress, 0.15)
        } else {
            fetchProgress = 0.15
            fetchStatusChanged(work, "Fetching from LEZ… (verified piece by piece)")
        }

        function stale() {
            if (gen !== chainReadGen) return true
            if (mode === "open" && (!openingWork || openingWork.cid !== work.cid)) return true
            return false
        }

        function failChain(why) {
            if (stale()) return
            var msg = String(why || Catalog.OFFLINE_BOOK)
            if (mode === "save") {
                saveBusy = false
                saveProgress = 0
                saveFailed(work, msg)
            } else {
                if (!isMine(work)) scheduleRetryWork(work)
                fetchFailed(work, msg)
            }
            next()
        }

        log("fetch from LEZ cid=" + work.cid + " chain=" + chainCid + " mode=" + mode)
        call("lns_browser_core", "fetch_cid_blob",
             [chainCid, "", String(Catalog.FILE_BYTES_MAX), ""], function (r) {
            if (stale()) return
            var blob = Catalog.readCidBlob(r)
            if (!blob.ok) {
                failChain(Catalog.readerChainError(blob.error))
                return
            }
            if (!Catalog.isSha256Hex(blob.sha256)) {
                failChain("The copy on LEZ did not include a valid SHA-256 checksum.")
                return
            }
            if (!files || typeof files.stageDest !== "function"
                    || typeof files.writeBase64All !== "function"
                    || typeof files.commitVerifiedFile !== "function"
                    || typeof files.caller !== "function") {
                failChain("Could not save the file from LEZ.")
                return
            }
            var stageName = Catalog.destFileName(work)
            files.stageDest(stageName, function (tempPath) {
                if (stale()) return
                if (!tempPath) {
                    failChain("Could not save the file from LEZ.")
                    return
                }
                files.writeBase64All(tempPath, blob.base64, function (wrote, byteLen) {
                    if (stale()) return
                    if (!wrote || !(byteLen > 0)) {
                        failChain("Could not decode the file from LEZ.")
                        return
                    }
                    if (byteLen > Catalog.FILE_BYTES_MAX) {
                        failChain("It is larger than Parallel Shelf will open.")
                        return
                    }
                    files.caller("parallel_shelf_core", "holdFile", [work.cid], function (hr) {
                        if (stale()) return
                        var holdPath = Catalog.pathOf(hr && hr.value)
                        if (!(hr && hr.ok && holdPath && holdPath.charAt(0) === "/"
                                && !Catalog.isGlobalTmp(holdPath)
                                && holdPath.indexOf("/Downloads/") < 0
                                && !isForbiddenWritePath(holdPath))) {
                            failChain("Could not keep the file from LEZ.")
                            return
                        }
                        if (typeof files.rememberCoreDataDir === "function")
                            files.rememberCoreDataDir(holdPath)
                        files.commitVerifiedFile(tempPath, holdPath, blob.sha256, function (verifiedHold, vErr) {
                            if (stale()) return
                            if (!verifiedHold) {
                                failChain(vErr || "This file failed its SHA-256 check.")
                                return
                            }
                            files.remember(verifiedHold, byteLen)
                            function finishWithHold(finalHold) {
                                if (stale()) return
                                rememberHold(work.cid, finalHold)
                                clearRetryWork(work.cid)
                                if (!isMine(work))
                                    keepWork(work, finalHold, "")
                                lastFetchFrom = "lez"
                                if (mode === "save") {
                                    if (!saveDest || typeof files.copyFile !== "function") {
                                        failChain("Could not write the file.")
                                        return
                                    }
                                    files.copyFile(finalHold, saveDest, function (copied) {
                                        saveBusy = false
                                        saveProgress = copied ? 1 : 0
                                        if (copied) saveReady(work, saveDest)
                                        else saveFailed(work, "Could not write the file.")
                                        next()
                                    })
                                    return
                                }
                                fetchProgress = 1
                                if (Catalog.isText(work.filename)) {
                                    files.readAll(finalHold, byteLen, function () {}, function (bytes) {
                                        if (stale()) return
                                        if (bytes && bytes.length) {
                                            openFromHold(work, bytes)
                                            next()
                                        } else {
                                            failChain("Could not read the file from LEZ.")
                                        }
                                    })
                                    return
                                }
                                if (Catalog.isEpub(work.filename)) {
                                    openEpubFromDisk(work, finalHold, "lez")
                                    return
                                }
                                if (Catalog.extensionOf(work.filename) === "pdf") {
                                    openFromDest(work, finalHold, "lez")
                                    next()
                                    return
                                }
                                fileReady(work, finalHold)
                                next()
                            }
                            if (typeof files.bindHold === "function") {
                                files.bindHold(work.cid, verifiedHold, function (boundOk, boundPath) {
                                    finishWithHold((boundOk && boundPath) ? boundPath : verifiedHold)
                                })
                                return
                            }
                            finishWithHold(verifiedHold)
                        })
                    }, 15000)
                }, function (p) {
                    if (stale()) return
                    if (mode === "save") saveProgress = Math.max(saveProgress, 0.25 + p * 0.6)
                    else fetchProgress = Math.max(fetchProgress, 0.25 + p * 0.6)
                })
            })
        }, 120000)
    }

    function failAddFetch(why) {
        fetchingChain = false
        chainFetchStatus = ""
        chainFetchProgress = 0
        chainFetchFailed(String(why || "Could not fetch that book."))
    }

    function cancelChainFetch() {
        chainFetchGen++
        fetchingChain = false
        chainFetchStatus = ""
        chainFetchProgress = 0
        if (job && job.kind === "add") {
            dropJob()
            next()
        }
    }

    function finishStorageAdd(gen, tempPath, lnsName) {
        if (gen !== chainFetchGen || !fetchingChain) return
        if (!tempPath || !files || typeof files.probe !== "function"
                || typeof files.readPiece !== "function"
                || typeof files.stageDest !== "function"
                || typeof files.copyFile !== "function") {
            failAddFetch("Could not prepare the downloaded file.")
            return
        }
        files.probe(tempPath, function (byteLen) {
            if (gen !== chainFetchGen || !fetchingChain) return
            if (!(byteLen > 0)) {
                failAddFetch("Logos Storage returned an empty file.")
                return
            }
            if (byteLen > Catalog.FILE_BYTES_MAX) {
                failAddFetch("It is larger than Parallel Shelf will open.")
                return
            }
            files.readPiece(tempPath, 0, Math.min(512, byteLen), function (head) {
                if (gen !== chainFetchGen || !fetchingChain) return
                var ext = Catalog.sniffExtension(head)
                if (!ext) {
                    failAddFetch("That file type is not supported. Use txt, md, pdf, epub, mp3, m4a or ogg.")
                    return
                }
                var stem = Catalog.isValidLnsName(lnsName) ? lnsName : "book"
                files.stageDest(stem + "." + ext, function (stagedPath) {
                    if (gen !== chainFetchGen || !fetchingChain) return
                    if (!stagedPath) {
                        failAddFetch("Could not prepare a staging file.")
                        return
                    }
                    files.copyFile(tempPath, stagedPath, function (copied) {
                        if (gen !== chainFetchGen || !fetchingChain) return
                        if (!copied) {
                            failAddFetch("Could not prepare a staging file.")
                            return
                        }
                        files.remember(stagedPath, byteLen)
                        fetchingChain = false
                        chainFetchStatus = ""
                        chainFetchProgress = 1
                        chainFetchReady(stagedPath, byteLen, "", lnsName || "", "Logos Storage")
                    })
                })
            })
        })
    }

    function fetchStorageForAdd(gen, storageCid, lnsName) {
        if (gen !== chainFetchGen || !fetchingChain) return
        chainFetchStatus = "Fetching from Logos Storage…"
        chainFetchProgress = 0.15
        if (storageState === "starting") {
            failAddFetch("Logos Storage is still starting. Try again in a moment.")
            return
        }
        if (storageState !== "running") {
            failAddFetch("Logos Storage is not running, so that CID cannot be fetched.")
            return
        }
        if (!files || typeof files.fetchDest !== "function") {
            failAddFetch("Could not prepare a staging file.")
            return
        }
        files.fetchDest("add-" + Catalog.newId(), "pdf", function (tempPath) {
            if (gen !== chainFetchGen || !fetchingChain) return
            if (!tempPath) {
                failAddFetch("Could not prepare a staging file.")
                return
            }
            if (typeof files.ensureDir === "function") {
                try { files.ensureDir(tempPath, function () {}) } catch (e) {}
            }
            var wanted = {
                cid: storageCid,
                kind: "add",
                work: null,
                path: tempPath,
                local: false,
                limit: Catalog.FILE_BYTES_MAX,
                addGen: gen,
                addName: lnsName || ""
            }
            queue = [wanted].concat(queue)
            next()
        })
    }

    // Basecamp starts lns_browser_core only with the LNS Browser app; a call to it before then never
    // answers, and a busy core during startup can also time out. Probe up to chainProbeAttempts times.
    property int chainProbeTimeoutMs: 6000
    property int chainProbeAttempts: 3
    function probeBrowserCore(done) {
        var gen = chainFetchGen
        var maxAttempts = Math.max(1, Number(chainProbeAttempts) || 1)
        function attempt(n) {
            if (gen !== chainFetchGen || !fetchingChain) return
            call("lns_browser_core", "config_get", [], function (r) {
                if (gen !== chainFetchGen || !fetchingChain) return
                var err = r && !r.ok ? String(r.error || "") : ""
                if (Catalog.isModuleMissingError(err)) {
                    done(Catalog.CHAIN_MODULES_MISSING)
                    return
                }
                if (Catalog.isNoAnswerError(err)) {
                    if (n < maxAttempts) {
                        chainFetchStatus = "Waiting for the LNS Browser to answer…"
                        attempt(n + 1)
                    } else {
                        done(Catalog.BROWSER_NOT_OPEN)
                    }
                    return
                }
                done("")
            }, chainProbeTimeoutMs)
        }
        attempt(1)
    }

    function fetchLezForAdd(gen, lezCid, lnsName) {
        if (gen !== chainFetchGen || !fetchingChain) return
        chainFetchStatus = "Checking the LNS Browser…"
        chainFetchProgress = 0.1
        probeBrowserCore(function (problem) {
            if (gen !== chainFetchGen || !fetchingChain) return
            if (problem) {
                failAddFetch(problem)
                return
            }
            fetchLezForAddNow(gen, lezCid, lnsName)
        })
    }

    function fetchLezForAddNow(gen, lezCid, lnsName) {
        if (gen !== chainFetchGen || !fetchingChain) return
        chainFetchStatus = "Fetching from LEZ… (verified piece by piece)"
        chainFetchProgress = 0.2
        call("lns_browser_core", "fetch_cid_blob",
             [lezCid, "", String(Catalog.FILE_BYTES_MAX), ""], function (r) {
            if (gen !== chainFetchGen || !fetchingChain) return
            var blob = Catalog.readCidBlob(r)
            if (!blob.ok) {
                failAddFetch(blob.error)
                return
            }
            var resolvedName = Catalog.resolveFetchedFilename(blob.filename, blob.contentType, lnsName)
            if (!resolvedName) {
                failAddFetch("That file type is not supported. Use txt, md, pdf, epub, mp3, m4a or ogg.")
                return
            }
            if (!Catalog.isSha256Hex(blob.sha256)) {
                failAddFetch("The file from LEZ is missing a valid SHA-256 checksum.")
                return
            }
            if (!files || typeof files.stageDest !== "function"
                    || typeof files.writeBase64All !== "function"
                    || typeof files.commitVerifiedFile !== "function") {
                failAddFetch("Could not prepare a staging file.")
                return
            }
            chainFetchProgress = 0.5
            files.stageDest(resolvedName, function (stagedPath) {
                if (gen !== chainFetchGen || !fetchingChain) return
                if (!stagedPath) {
                    failAddFetch("Could not prepare a staging file.")
                    return
                }
                files.writeBase64All(stagedPath, blob.base64, function (wrote, byteLen) {
                    if (gen !== chainFetchGen || !fetchingChain) return
                    if (!wrote || !(byteLen > 0)) {
                        failAddFetch("Could not decode the file from LEZ.")
                        return
                    }
                    if (byteLen > Catalog.FILE_BYTES_MAX) {
                        failAddFetch("It is larger than Parallel Shelf will open.")
                        return
                    }
                    files.commitVerifiedFile(stagedPath, stagedPath, blob.sha256, function (verifiedPath, vErr) {
                        if (gen !== chainFetchGen || !fetchingChain) return
                        if (!verifiedPath) {
                            failAddFetch(vErr || "This file failed its SHA-256 check.")
                            return
                        }
                        files.remember(verifiedPath, byteLen)
                        fetchingChain = false
                        chainFetchStatus = ""
                        chainFetchProgress = 1
                        chainFetchReady(verifiedPath, byteLen, lezCid, lnsName || "", blob.source || "LEZ")
                    })
                }, function (p) {
                    if (gen !== chainFetchGen || !fetchingChain) return
                    chainFetchProgress = Math.max(chainFetchProgress, 0.5 + p * 0.45)
                })
            })
        }, 120000)
    }

    function fetchForAdd(rawInput) {
        if (sharing || fetchingChain) return
        var parsed = Catalog.classifyAddInput(rawInput)
        if (parsed.kind === "empty") {
            chainFetchFailed("Enter an LNS name or a chain CID.")
            return
        }
        if (parsed.kind === "invalid") {
            chainFetchFailed("Enter a valid LNS name (lowercase letters, digits, hyphens) or CID.")
            return
        }
        var gen = ++chainFetchGen
        fetchingChain = true
        chainFetchProgress = 0.05
        if (parsed.kind === "lez") {
            fetchLezForAdd(gen, parsed.cid, "")
            return
        }
        if (parsed.kind === "storage") {
            fetchStorageForAdd(gen, parsed.cid, "")
            return
        }
        chainFetchStatus = "Looking up name…"
        lookupNameForAdd(gen, parsed.name, 1)
    }

    // The Names module answers "still reading this name" while it fetches a name it has not
    // cached yet; ask again every 5 s (8 tries) instead of failing the add.
    property int _nameRetryGen: 0
    property string _nameRetryName: ""
    property int _nameRetryTry: 0
    Timer { id: nameRetry; interval: 5000; repeat: false; onTriggered: lib.lookupNameForAdd(lib._nameRetryGen, lib._nameRetryName, lib._nameRetryTry) }

    function lookupNameForAdd(gen, name, tryNo) {
        if (gen !== chainFetchGen || !fetchingChain) return
        call("names", "resolve", [name], function (r) {
            if (gen !== chainFetchGen || !fetchingChain) return
            var resolved = Catalog.readNameResolve(r, name)
            if (!resolved.ok) {
                if (Catalog.isNameStillLoading(resolved.error) && tryNo < 8) {
                    chainFetchStatus = "Looking up name… (still reading it from LEZ)"
                    _nameRetryGen = gen
                    _nameRetryName = name
                    _nameRetryTry = tryNo + 1
                    nameRetry.restart()
                    return
                }
                failAddFetch(resolved.error)
                return
            }
            if (Catalog.lezChunkHashFromCid(resolved.cid)) {
                fetchLezForAdd(gen, resolved.cid, name)
                return
            }
            fetchStorageForAdd(gen, resolved.cid, name)
        }, 15000)
    }

    // ---- Inbox polling (hand-off from LNS Browser) ------------------------

    function ensureIncomingPoller() {
        if (_incomingPoller) return _incomingPoller
        _incomingPoller = Catalog.createIncomingPoller({
            isVisible: function () { return lib.viewVisible || lib.visible },
            isFormOpen: function () { return lib.addFormOpen },
            callTake: function (done) {
                if (!lib.bridge) {
                    done({ ok: false, value: null, error: "no bridge" })
                    return
                }
                // "Save to my shelf" items wait in the LNS Browser's core (it runs while the
                // browser is in use). Asked quietly: when the browser is not running the call
                // just times out and nothing is shown.
                lib.callVia("lns_browser_core", "shelf_inbox_take", [], function (raw) {
                    done(Catalog.readResult(raw))
                }, 4000)
            },
            onItem: function (item) {
                if (!item || !item.source) return
                lib.incomingItemReady(item.source, item.title || "")
            }
        })
        return _incomingPoller
    }

    function pollIncoming() {
        if (!bridge) return
        ensureIncomingPoller().poll()
    }

    function deferIncoming(source, title) {
        ensureIncomingPoller().defer({ source: source, title: title })
    }

    // ---- Adding a work ----------------------------------------------------

    function armShareWatch(stage) {
        if (!sharing) return
        if (stage) shareStage = stage
        shareWatch.interval = Math.max(200, lib.shareTimeoutMs)
        shareWatch.restart()
    }

    function plainShareError(why, fallback) {
        var s = String(why || "")
        if (Catalog.isTimeoutError(s))
            return "Logos Storage did not answer. Try again."
        return s || fallback || "The upload failed."
    }

    function shareTimedOut() {
        if (!sharing) return
        var stage = shareStage
        log("share timeout stage=" + stage)
        if (fileSession) call("storage_module", "uploadCancel", [fileSession], function () {})
        if (catalogBusy && catalogShareGen > 0 && catalogShareGen === shareGen) {
            if (catalogSession) call("storage_module", "uploadCancel", [catalogSession], function () {})
            catalogBusy = false
            catalogSession = ""
            catalogGen++
            catalogChunkGen = 0
            catalogShareGen = 0
            catalogWatch.stop()
            catalogChunkWatch.stop()
        }
        var msg = (stage === "stage" || stage === "stat")
                  ? "Could not prepare the file in time. Try again."
                  : "Logos Storage did not answer. Try again."
        failShare(msg)
    }

    function sharePullTimedOut() {
        if (!sharePullCid) return
        log("share pull timeout cid=" + sharePullCid)
        finishSharePull("")
    }

    function share(title, author, source, chainInfo) {
        if (sharing) return
        // Apple Books keeps an EPUB as a folder; a picked or pasted folder
        // path may end in "/". The core packs such a folder into one .epub.
        var path = Catalog.pathOf(source).replace(/\/+$/, "")
        var filename = Catalog.fileNameOf(path)
        var problem = ""
        if (!Catalog.cleanText(title, Catalog.TITLE_MAX)) problem = "Give it a title."
        else if (!path) problem = "Choose a file."
        else if (path.charAt(0) !== "/") problem = "Use the full path to the file, starting with /."
        else if (!Catalog.kindOf(filename)) problem = "That file type is not supported. Use txt, md, pdf, epub, mp3, m4a or ogg."
        else if (works.length >= Catalog.WORKS_MAX) problem = "The shelf is full."
        else if (storageState === "starting") problem = "Logos Storage is still starting. Try again in a moment."
        else if (storageState !== "running") problem = "Logos Storage is not running, so nothing can be added."
        if (problem) {
            shareFailed(problem)
            return
        }

        var gen = ++shareGen
        var chainCid = chainInfo && chainInfo.chain ? Catalog.validChainCid(chainInfo.chain) : ""
        var lnsName = (chainInfo && chainInfo.name && Catalog.isValidLnsName(chainInfo.name))
            ? chainInfo.name : ""
        draft = {
            title: Catalog.cleanText(title, Catalog.TITLE_MAX),
            author: author,
            filename: filename,
            size: 0,
            chain: chainCid,
            name: lnsName
        }
        republish.stop()
        sharing = true
        sharePublishGen = 0
        shareProgress = 0.03
        fileProgressBytes = 0
        fileSession = ""
        fileSource = path
        fileDisk = path
        filePending = "share-" + Catalog.newId()
        fileAt = 0
        fileLen = 0
        fileChunk = Catalog.IPC_PIECE
        fileGen = 0
        fileHold = ""
        fileParts = []
        fileDone = false
        pendingShareBytes = ""
        armShareWatch("stage")

        function shareUsable(staged) {
            return staged && staged.charAt(0) === "/" && !Catalog.isGlobalTmp(staged)
                    && staged.indexOf("/Downloads/") < 0
        }

        function stashFrom(from, n, then) {
            if (gen !== shareGen || !sharing) return
            if (!from || !files || typeof files.readAll !== "function") {
                then()
                return
            }
            armShareWatch("stage")
            files.readAll(from, n, function (p) {
                if (gen !== shareGen || !sharing) return
                armShareWatch("stage")
                if (p > shareProgress && p < 0.45)
                    shareProgress = Math.min(0.45, 0.05 + p * 0.4)
            }, function (bytes) {
                if (gen !== shareGen || !sharing) return
                if (Catalog.shareHit(bytes, n, filename))
                    pendingShareBytes = bytes
                then()
            })
        }

        function shareUpload(disk) {
            if (gen !== shareGen || !sharing) return
            function begin(n) {
                if (gen !== shareGen || !sharing) return
                if (!(n > 0)) {
                    failShare("File not found: " + path)
                    return
                }
                fileDisk = disk
                filePending = disk
                fileLen = n
                draft.size = n
                shareProgress = 0.05
                if (draft.chain) {
                    // Already on LEZ: list it by its chain CID instead of uploading a second copy.
                    log("share from LEZ cid=" + draft.chain + ", no Storage upload")
                    fileUploaded({ success: true, cid: draft.chain, size: n })
                    return
                }
                function go() {
                    if (gen !== shareGen || !sharing) return
                    startUploadUrl(disk)
                }
                stashFrom(disk, n, function () {
                    if (gen !== shareGen || !sharing) return
                    if (pendingShareBytes.length || disk === path) {
                        go()
                        return
                    }
                    stashFrom(path, n, go)
                })
            }
            var n = files && typeof files.fileSize === "function" ? files.fileSize(disk) : 0
            if (n > 0) begin(n)
            else if (files && typeof files.stat === "function") {
                armShareWatch("stat")
                files.stat(disk, begin)
            } else begin(0)
        }

        if (files && typeof files.stageShare === "function") {
            files.stageShare(path, function (staged) {
                if (gen !== shareGen || !sharing) return
                shareUpload(shareUsable(staged) ? staged : path)
            })
            return
        }
        shareUpload(path)
    }

    function startUploadUrl(staged) {
        var gen = shareGen
        pendingUpload = null
        armShareWatch("upload")
        call("storage_module", "uploadUrl", [staged, Catalog.BLOCK, true], function (opened) {
            if (gen !== shareGen || !sharing) return
            if (!opened.ok || !opened.value) {
                failShare(plainShareError(opened.error, "Logos Storage did not open an upload."))
                return
            }
            fileSession = String(opened.value)
            armShareWatch("upload")
            if (pendingUpload && pendingUpload.sessionId === fileSession) {
                var p = pendingUpload
                pendingUpload = null
                onFileUploadDone(p)
            }
        }, Math.max(200, lib.shareTimeoutMs))
    }

    function onFileUploadDone(p) {
        if (!sharing || fileDone) return
        if (p.success === false || !p.cid) {
            failShare(plainShareError(p.error, "The upload failed."))
            return
        }
        fileUploaded({ success: true, cid: String(p.cid), size: fileLen || (draft ? draft.size : 0) })
    }

    function fileProgress(p) {
        if (!sharing || fileDone) return
        if (p.success === false) {
            failShare(plainShareError(p.error, "The upload failed."))
            return
        }
        var total = fileLen || (draft ? draft.size : p.total)
        // storage_module_plugin.cpp:193-206 emits incremental delta bytes per event.
        var delta = Number(p.bytes) || 0
        if (delta > 0) armShareWatch("upload")
        fileProgressBytes += delta
        if (total > 0) {
            if (fileProgressBytes > total) fileProgressBytes = total
            var next = Math.min(1, fileProgressBytes / total)
            if (next > shareProgress) shareProgress = next
        }
    }

    function fileUploaded(p) {
        if (!sharing || !draft || fileDone) return
        if (p.success === false || !p.cid) {
            failShare(plainShareError(p.error, "The upload failed."))
            return
        }
        var gen = shareGen
        fileDone = true
        fileSession = ""
        shareProgress = 1
        armShareWatch("finish")
        if (p.size) draft.size = p.size
        var cid = Catalog.cleanText(String(p.cid), 200)
        ownCid(cid)
        var staged = fileDisk
        var source = fileSource || staged
        function stagedUsable(path) {
            return path && path.charAt(0) === "/" && !Catalog.isGlobalTmp(path)
                    && path.indexOf("/Downloads/") < 0
        }
        function keepView(bytes) {
            if (Catalog.shareHit(bytes, draft.size, draft.filename))
                keepLastShare(cid, bytes, stagedUsable(staged) ? staged : "")
        }
        function putCard() {
            if (gen !== shareGen || !sharing) return
            forgetWithdrawn(cid)
            if (Catalog.isKeptCid(saved.kept, cid)) {
                saved.kept = Catalog.removeKept(saved.kept, cid)
                keptRev++
            }
            ownCid(cid)
            var sharedWork = {
                id: Catalog.newId(),
                title: draft.title,
                author: draft.author,
                filename: draft.filename,
                cid: cid,
                size: draft.size,
                addedAt: Date.now(),
                mine: true
            }
            if (draft.chain) sharedWork.chain = draft.chain
            if (draft.name) sharedWork.name = draft.name
            works = stampLocals(Catalog.keepShare(works, sharedWork))
            persistShelf()
            sharePublishGen = gen
            publishCatalog()
        }
        function afterHold(ok, holdPath) {
            if (gen !== shareGen || !sharing) return
            if (ok) rememberHold(cid, holdPath)
            rememberCard(cid, source, ok ? holdPath : "")
            putCard()
        }
        function afterView() {
            if (gen !== shareGen || !sharing) return
            keepView(pendingShareBytes)
            bindStaged()
        }
        function bindStaged() {
            if (gen !== shareGen || !sharing) return
            function go() {
                if (gen !== shareGen || !sharing) return
                if (stagedUsable(staged) && files && typeof files.bindHold === "function") {
                    files.bindHold(cid, staged, afterHold)
                    return
                }
                if (!files || typeof files.caller !== "function") {
                    afterHold(false, "")
                    return
                }
                files.caller("parallel_shelf_core", "holdFile", [cid], function (r) {
                    if (gen !== shareGen || !sharing) return
                    var holdPath = Catalog.pathOf(r && r.value)
                    if (!holdPath || holdPath.charAt(0) !== "/" || Catalog.isGlobalTmp(holdPath)
                            || holdPath.indexOf("/Downloads/") >= 0
                            || isForbiddenWritePath(holdPath)) {
                        afterHold(false, "")
                        return
                    }
                    if (typeof files.rememberCoreDataDir === "function")
                        files.rememberCoreDataDir(holdPath)
                    files.ensureDir(holdPath, function () {
                        if (gen !== shareGen || !sharing) return
                        call("storage_module", "downloadToUrl",
                             [cid, holdPath, false, Catalog.BLOCK, false, true], function () {
                            if (gen !== shareGen || !sharing) return
                            function waitReady(left) {
                                if (gen !== shareGen || !sharing) return
                                files.probe(holdPath, function (n) {
                                    if (gen !== shareGen || !sharing) return
                                    if (n > 0) {
                                        files.bindHold(cid, holdPath, afterHold)
                                        return
                                    }
                                    if (left <= 0) {
                                        afterHold(false, "")
                                        return
                                    }
                                    Qt.callLater(function () { waitReady(left - 1) })
                                })
                            }
                            waitReady(10)
                        }, Math.max(200, Math.min(30000, lib.shareTimeoutMs)))
                    })
                }, 15000)
            }
            if (files && typeof files.rememberSource === "function" && source) {
                files.rememberSource(cid, source, go)
                return
            }
            go()
        }
        if (Catalog.shareHit(pendingShareBytes, draft.size, draft.filename)) {
            afterView()
            return
        }
        pullShareIntoView(cid, draft.size, function (bytes) {
            if (gen !== shareGen || !sharing) return
            if (Catalog.shareHit(bytes, draft.size, draft.filename))
                pendingShareBytes = bytes
            afterView()
        })
    }

    function finishSharePull(bytes) {
        sharePullWatch.stop()
        var cb = sharePullFinish
        sharePullCid = ""
        sharePullBytes = ""
        sharePullFinish = null
        if (typeof cb === "function") cb(bytes || "")
    }

    function pullShareIntoView(cid, want, done) {
        if (typeof done !== "function") return
        cid = Catalog.cleanText(cid, 200)
        if (!cid) {
            done("")
            return
        }
        sharePullCid = cid
        sharePullBytes = ""
        sharePullFinish = done
        var pullTimeout = Math.max(200, Math.min(15000, lib.shareTimeoutMs))
        sharePullWatch.interval = pullTimeout
        sharePullWatch.restart()
        // storage_module_plugin.h:374 — downloadChunks(cid, local, chunkSize, isPrivate, advertise)
        call("storage_module", "downloadChunks",
             [cid, false, Catalog.BLOCK, false, true], function (accepted) {
            if (!accepted || !accepted.ok) {
                if (sharePullCid === cid) finishSharePull("")
            }
        }, pullTimeout)
    }

    function cancelShare() {
        if (fileSession) call("storage_module", "uploadCancel", [fileSession], function () {})
        if (catalogBusy && catalogShareGen > 0 && catalogShareGen === shareGen) {
            if (catalogSession) call("storage_module", "uploadCancel", [catalogSession], function () {})
            catalogBusy = false
            catalogSession = ""
            catalogGen++
            catalogChunkGen = 0
            catalogShareGen = 0
            catalogWatch.stop()
            catalogChunkWatch.stop()
        }
        shareProgress = 0
        endShare()
    }

    function failShare(why) {
        if (!sharing) return
        shareProgress = 0
        endShare()
        shareFailed(plainShareError(why))
    }

    function endShare() {
        shareWatch.stop()
        sharePullWatch.stop()
        shareGen++
        sharePublishGen = 0
        shareStage = ""
        sharing = false
        fileSession = ""
        fileProgressBytes = 0
        fileDisk = ""
        fileSource = ""
        filePending = ""
        fileAt = 0
        fileLen = 0
        fileGen = 0
        fileHold = ""
        fileParts = []
        pendingUpload = null
        draft = null
        fileDone = false
        pendingShareBytes = ""
        sharePullCid = ""
        sharePullBytes = ""
        sharePullFinish = null
    }

    function publishCatalog(allowEmpty) {
        var forThisShare = sharing && sharePublishGen > 0 && sharePublishGen === shareGen
        if (storageState !== "running" || (!works.length && !allowEmpty)) {
            if (forThisShare)
                failShare("Logos Storage is not running, so nothing can be added.")
            var stopCb = _stopPublishDone
            _stopPublishDone = null
            if (typeof stopCb === "function") stopCb(false)
            return
        }
        if (catalogBusy) {
            catalogStale = true
            if (allowEmpty) catalogStaleAllowEmpty = true
            if (forThisShare) armShareWatch("catalog")
            return
        }
        catalogBusy = true
        catalogStale = false
        catalogStaleAllowEmpty = false
        catalogShareGen = forThisShare ? shareGen : 0
        catalogCount = works.length
        catalogParts = Catalog.split(Catalog.catalogDocument(works), 60000)
        catalogPart = 0
        var initGen = ++catalogGen
        var stepMs = Math.max(200, forThisShare ? lib.shareTimeoutMs : lib.catalogTimeoutMs)
        catalogWatch.interval = stepMs
        catalogWatch.restart()
        if (forThisShare) armShareWatch("catalog")
        call("storage_module", "uploadInit", ["parallel-shelf.json", Catalog.BLOCK, true], function (opened) {
            if (initGen !== catalogGen || !catalogBusy) return
            catalogWatch.stop()
            if (!opened.ok || !opened.value) {
                var err = opened.error || ""
                catalogFailed(err || "Logos Storage did not open an upload.", Catalog.isTimeoutError(err))
                return
            }
            catalogSession = String(opened.value)
            sendCatalogPart()
        }, stepMs)
    }

    function sendCatalogPart() {
        if (!catalogBusy || catalogPart >= catalogParts.length) return
        var gen = ++catalogGen
        var forThisShare = sharing && catalogShareGen > 0 && catalogShareGen === shareGen
        // Arm before the call: the progress event can beat the RPC answer.
        catalogChunkGen = gen
        var chunkMs = Math.max(200, forThisShare ? lib.shareTimeoutMs : lib.catalogChunkTimeoutMs)
        catalogChunkWatch.interval = chunkMs
        catalogChunkWatch.restart()
        if (forThisShare) armShareWatch("catalog")
        call("storage_module", "uploadChunk", [catalogSession, catalogParts[catalogPart]], function (sent) {
            if (gen !== catalogGen || !catalogBusy) return
            if (!sent.ok) {
                catalogFailed(sent.error, Catalog.isTimeoutError(sent.error))
                return
            }
            // Storage 3.1.0: uploadChunk is asynchronous and reports with
            // storageUploadProgress (armed above); commitCatalogPart waits.
        }, chunkMs)
    }

    function catalogProgress(p) {
        if (!catalogBusy || !catalogChunkGen) return
        var gen = catalogChunkGen
        catalogChunkGen = 0
        catalogChunkWatch.stop()
        if (p.success === false) {
            catalogFailed(p.error || "A piece of the catalog did not upload.", Catalog.isTimeoutError(p.error))
            return
        }
        commitCatalogPart(gen)
    }

    function catalogStepTimedOut() {
        if (!catalogBusy) return
        if (catalogSession) call("storage_module", "uploadCancel", [catalogSession], function () {})
        catalogFailed("Logos Storage did not answer. Try again.", true)
    }

    function catalogChunkTimedOut() {
        if (!catalogBusy || !catalogChunkGen) return
        catalogChunkGen = 0
        if (catalogSession) call("storage_module", "uploadCancel", [catalogSession], function () {})
        catalogFailed("Logos Storage did not answer. Try again.", true)
    }

    function commitCatalogPart(gen) {
        if (gen !== catalogGen || !catalogBusy) return
        catalogGen++
        catalogPart++
        if (catalogPart < catalogParts.length) sendCatalogPart()
        else finalizeCatalog()
    }

    function finalizeCatalog() {
        var session = catalogSession
        catalogSession = ""
        var finGen = ++catalogGen
        var forThisShare = sharing && catalogShareGen > 0 && catalogShareGen === shareGen
        var stepMs = Math.max(200, forThisShare ? lib.shareTimeoutMs : lib.catalogTimeoutMs)
        catalogWatch.interval = stepMs
        catalogWatch.restart()
        if (forThisShare) armShareWatch("catalog")
        call("storage_module", "uploadFinalize", [session], function (finished) {
            if (finGen !== catalogGen || !catalogBusy) return
            catalogWatch.stop()
            if (!finished.ok || !finished.value) {
                var err = finished.error || ""
                catalogFailed(err || "Logos Storage did not return an address.", Catalog.isTimeoutError(err))
                return
            }
            catalogPublished(String(finished.value))
        }, stepMs)
    }

    function catalogPublished(cid) {
        catalogWatch.stop()
        catalogChunkWatch.stop()
        catalogFailures = 0
        catalogBusy = false
        catalogGen++
        var forThisShare = sharing && catalogShareGen > 0 && catalogShareGen === shareGen
        catalogShareGen = 0
        rememberFetchedCatalog(cid)
        largestCatalog = Math.max(largestCatalog, catalogCount)
        saved.catalog = cid
        announceRetry.stop()
        announceBackoffStep = 0
        lastAnnounceCid = cid
        unannounced = cid
        announcePending = true
        announce(true)
        if (forThisShare) {
            var title = draft ? draft.title : ""
            endShare()
            shared(title, deliveryState === "running")
        }
        if (catalogStale) {
            var allow = catalogStaleAllowEmpty
            catalogStaleAllowEmpty = false
            publishCatalog(allow)
            return
        }
        var stopCb = _stopPublishDone
        _stopPublishDone = null
        if (typeof stopCb === "function") stopCb(true)
    }

    function catalogFailed(why, timedOut) {
        if (!catalogBusy) return
        log("catalog upload: " + why)
        catalogFailures++
        catalogBusy = false
        catalogSession = ""
        catalogGen++
        catalogChunkGen = 0
        var forThisShare = sharing && catalogShareGen > 0 && catalogShareGen === shareGen
        var retryForShare = !forThisShare && sharing && sharePublishGen > 0 && sharePublishGen === shareGen
        var retryAllow = catalogStaleAllowEmpty
        catalogShareGen = 0
        catalogStale = false
        catalogStaleAllowEmpty = false
        catalogWatch.stop()
        catalogChunkWatch.stop()
        if (forThisShare) {
            if (timedOut || Catalog.isTimeoutError(why)) {
                failShare("Logos Storage did not answer. Try again.")
            } else {
                var title = draft ? draft.title : ""
                endShare()
                shared(title, false)
            }
        } else if (retryForShare) {
            publishCatalog(retryAllow)
            return
        }
        var stopCb = _stopPublishDone
        _stopPublishDone = null
        if (typeof stopCb === "function") stopCb(false)
        next()
    }

    // ---- Stopping a share -------------------------------------------------

    function onRemoveDone(p) {
        if (!stoppingShare || !stoppingCid) return
        var evCid = p && p.cid ? Catalog.cleanText(String(p.cid), 200) : ""
        if (evCid && evCid !== stoppingCid) return
        stopRemoveWatch.stop()
        if (p && p.success === false && !Catalog.alreadyInitialized(p.error))
            stopRemoveError = "Could not remove the stored copy"
        var cb = _stopFinish
        _stopFinish = null
        if (typeof cb === "function") cb()
    }

    function onStopRemoveTimeout() {
        if (!stoppingShare || !_stopFinish) return
        log("stopSharing remove timeout cid=" + stoppingCid)
        stopRemoveError = "Could not remove the stored copy"
        var cb = _stopFinish
        _stopFinish = null
        if (typeof cb === "function") cb()
    }

    function stopSharing(work) {
        if (stoppingShare) return
        var cid = work ? Catalog.cleanText(work.cid, 200) : ""
        var shownWork = work ? (displayWork(work) || work) : null
        var title = shownWork && shownWork.title ? String(shownWork.title) : ""
        if (!work || !cid || !isMine(work)) {
            stopShareDone(cid, title, false, "Only books you shared can be stopped.")
            return
        }
        var gen = ++stopShareGen
        stoppingShare = true
        stoppingCid = cid
        stopRemoveError = ""
        _stopFinish = null
        _stopPublishDone = null

        function finishLocalAndAnnounce() {
            if (gen !== stopShareGen) return
            // Step 3: remove from shelf & local settings, persist, re-announce.
            // Step 4: add CID to local withdrawn list (capped at 500).
            dropCachedBytes(cid)
            var k
            var nextFiles = {}
            for (k in lastShareFile) if (String(k) !== cid) nextFiles[k] = lastShareFile[k]
            lastShareFile = nextFiles
            var nextOwned = {}
            for (k in shelfOwned) if (String(k) !== cid) nextOwned[k] = shelfOwned[k]
            shelfOwned = nextOwned
            forgetLocal(cid)
            var nextByCid = {}
            for (k in byCid) if (String(k) !== cid) nextByCid[k] = byCid[k]
            byCid = nextByCid
            var nextDest = {}
            var workDestKey = destKey(work)
            for (k in destById) {
                if (String(k) !== cid && String(k) !== workDestKey)
                    nextDest[k] = destById[k]
            }
            destById = nextDest
            clearRetryWork(cid)
            forgetHoldSetting(cid)
            forgetDownloaded(cid)
            forgetReadingPosition(cid)

            var kept = []
            var i
            for (i = 0; i < works.length; i++) {
                var w = works[i]
                if (!w) continue
                if (Catalog.cleanText(w.cid, 200) === cid) continue
                kept.push(w)
            }
            rememberWithdrawn(cid)
            works = kept
            persistShelf()

            var doneAll = function (published) {
                if (gen !== stopShareGen) return
                var remErr = stopRemoveError
                stoppingShare = false
                stoppingCid = ""
                stopRemoveError = ""
                _stopFinish = null
                _stopPublishDone = null
                var ok = !remErr
                var msg = remErr
                    ? (remErr + ". Removed from your shelf.")
                    : (published
                       ? ("Stopped sharing “" + title + "”.")
                       : ("Stopped sharing “" + title + "”. Removed from your shelf."))
                stopShareDone(cid, title, ok, msg)
            }
            _stopPublishDone = doneAll
            publishCatalog(true)
        }

        function afterStorageRemove() {
            if (gen !== stopShareGen) return
            // Step 2: core forgetHold(cid) deletes hold/stage files & source record.
            if (files && typeof files.forgetHold === "function") {
                files.forgetHold(cid, function () {
                    finishLocalAndAnnounce()
                })
                return
            }
            finishLocalAndAnnounce()
        }

        // A work on LEZ only has no Storage copy to remove.
        if (Catalog.validChainCid(cid)) {
            afterStorageRemove()
            return
        }
        // Step 1: setAdvertise(cid, false), then remove(cid), wait on storageRemoveDone.
        if (storageState !== "running") {
            stopRemoveError = "Could not remove the stored copy"
            afterStorageRemove()
            return
        }
        call("storage_module", "setAdvertise", [cid, false], function () {
            if (gen !== stopShareGen) return
            _stopFinish = afterStorageRemove
            stopRemoveWatch.interval = Math.max(50, lib.stopRemoveTimeoutMs)
            stopRemoveWatch.restart()
            call("storage_module", "remove", [cid], function (rm) {
                if (gen !== stopShareGen) return
                if (rm && !rm.ok && !Catalog.alreadyInitialized(rm.error) && _stopFinish) {
                    stopRemoveWatch.stop()
                    stopRemoveError = "Could not remove the stored copy"
                    var cb = _stopFinish
                    _stopFinish = null
                    cb()
                }
            }, Math.max(200, lib.stopRemoveTimeoutMs))
        })
    }
}

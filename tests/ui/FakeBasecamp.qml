import QtQuick 2.15
import TestFileBytes 1.0
import "bytes.js" as Bytes
import "../../src/qml/catalog.js" as Catalog

// Stands in for the `logos` object Basecamp hands an app, with Logos Storage
// and Logos Delivery behind it.
//
// It follows the published interfaces of logos-storage-module v3.1.0 and
// logos-delivery-module v0.4.0: the same methods, the same arguments, the
// same events. When the app calls one in a way the real module would not
// accept, that is recorded on the network as a mistake and the test fails.
Item {
    id: fake

    property var network
    property var app                          // the screen that receives events
    property bool storageInstalled: true
    property bool deliveryInstalled: true
    property bool noHatch: false        // a core from before the hatch had a sound of its own
    property int soundsTooSoon: 0       // so many sounds are refused as too soon
    property bool noMusic: false                    // a core from before the party had music
    property bool oldCore: false                    // a core from before the room: it cannot hold the pointer
    property int pointerAsks: 0
    property bool sendFails: false                  // Delivery runs, but a message does not get out
    property bool errands: true                     // false: a core from before them, which waits for the web itself
    property var errandAnswers: new Map()
    property int errandsCancelled: 0
    property bool namesInstalled: true
    property bool lnsBrowserCoreInstalled: true
    property var lnsRecords: ({})                   // optional test map: name -> resolve object or null
    property var lezBlobs: ({})                     // optional test map: cid -> { path?, base64?, sha256?, contentType?, content_type?, filename, source?, error? }
    property bool silentConnectionStatus: false     // getConnectionStatus never calls back (a stuck Delivery)
    property int downloadsLosingPieces: 0           // the next downloadToUrl calls leave out the middle of the file
    property bool downloadInParts: false            // downloadToUrl writes the file in two parts, 600 ms apart
    property bool hangDownloadToUrl: false          // downloadToUrl returns ok but never sends progress/done
    property string lastDownloadToUrlDest: ""       // dest path of the most recent downloadToUrl call
    property bool holdChainCalls: false             // hold names.resolve / fetchLezToDir until flushChainCalls()
    property var heldChainSteps: []
    property bool holdFreeBookCalls: false          // hold free-books core methods until flushFreeBookCalls()
    property var heldFreeBookSteps: []
    property var freeCatalogStatusResult: ({ have: false, rows: 0, fetchedAt: 0 })
    property var freeCatalogUpdateResult: ({ rows: 3, fetchedAt: 1734600000 })
    property var freeCatalogRows: []
    property string freeCatalogSearchError: ""      // freeCatalogSearch fails with this error
    property var gutenbergFiles: ({})
    property var openAccessDois: ({})
    property bool paperSearch: true                 // openAccessSearch is there: it looks through openAccessDois, all words must match
    property var wikiPages: ({})                    // wikiRead: path -> a page as the core gives one; not there: no such page
    property string paperSearchError: ""            // openAccessSearch fails with this error
    // movePointer(): where the pointer was put; false means this system cannot.
    property var pointerMoves: []
    // playSound() / speak(): what the room asked to be heard. voiceBusy: what speaking() answers.
    property bool voiceBusy: false
    property var windowOrders: []        // roomWindow(): what was asked of the room's own window; what it tells next; whether this install has one
    property var windowNews: []
    property bool windowOpen: false
    property bool windowThere: true
    property bool windowCan: true        // it can be downloaded for this computer
    property int windowGets: 0           // orders to download it
    property var extraError: ({})        // fetchExtra(): why "room" or "voice" does not come
    property var extraGot: ({})          // how much of each has come, for the bar
    property var soundsPlayed: []
    property var wordsSpoken: []
    // voiceFile() / sayRecorded(): whether her recorded voice is on this machine, whether it lies in Downloads, and the lines asked for.
    property bool voiceHere: false
    property bool voiceFound: false
    property bool englishVoice: true     // her English lines come with the core
    property var linesSaid: []
    property bool pointerSupported: true
    property var pdfUrlFiles: ({})
    property var iaSearchRows: []                   // Internet Archive rows iaSearch answers (all words must match)
    property string iaSearchError: ""               // iaSearch fails with this error
    property var archiveFiles: ({})                 // id -> { title?, error?, epub?: { path|base64, filename?, sha256?, error? }, pdf?: {...} }
    property string iaCoverBase64: ""               // iaCover answers this JPEG; fails when empty
    readonly property string defaultPdfChainCid: "zz3MgqSM57Y167qWgdmpmtomg2zAiBd3uhVXBfaiUNC3NKHyZLjC2"
    readonly property string defaultEpubChainCid: Catalog.cidFromLezChunkHash("cb0d439ee71c4a14f18249759ad5bf1f753b201a298ccb0b10b53536bf5818b6")
    property bool resultBeforeAnswer: false   // events overtake the answer to the call
    property string connectionStatus: "Connected"   // getConnectionStatus answer once Delivery runs
    property string nodeEnr: ""                       // getNodeInfo "ENR"
    property bool nodeMadeByAnother: false            // another app made the node: createNode says so
    property var createNodeArgs: []
    property bool sendsLost: false                    // sends are taken and go nowhere, as with no RLN membership
    property int lostSends: 0
    property bool base64Messages: false       // message bodies arrive base64 encoded
    property bool uploadEvents: true          // Basecamp 0.3 sometimes drops these
    property bool downloadEvents: true        // one Basecamp build dropped Storage done events
    property bool existsAnswers: true         // exists can miss a CID that upload already stored
    property string existsError: ""           // real Storage error; Open must not call exists
    property string firstDownloadError: ""    // one-shot downloadToUrl error, then the real write
    property bool contextAlreadyInitialized: false  // Mac Storage 3.0.2: every retrieve method returns this
    property bool mkdirEmpty: false                 // Mac Offscreen: core mkdir("") returns empty
    property bool hostEventsViaReceived: false      // Mac ui_qml: events on moduleEventReceived
    property bool downloadDoneBeforeChunks: false   // Mac: storageDownloadDone overtakes chunks
    property bool downloadEmptyDone: false          // Done with no chunk events
    property bool writeDestFails: false             // dest file stays empty; Open uses jobBytes
    property bool localChunksMiss: false            // downloadChunks local=true misses; local=false hits
    property var held: ({})                         // core memory:<cid> buffer
    // Same rules as core/src/file_read.h: mirrors (memory:<cid>) are never
    // refused and kept under heldBudgetBytes, least recently used dropped
    // first; partial downloads (memory:partial:<cid>) capped at heldInFlightCap.
    property real heldBudgetBytes: 600 * 1024 * 1024
    property int heldInFlightCap: 4
    property var heldUsed: ({})
    property int heldTick: 0
    property var heldNotes: []
    property var holdMap: ({})                      // core cid → holdPath, next to the hold
    property var sourceMap: ({})                    // core cid → Choose-file path
    property bool readPieceFails: false             // disk readPiece fails; Open must not hang
    property bool stageShareFails: false            // Mac: core cannot copy ~/Downloads
    property var stagedAgain: ({})                  // paths stageAs gave
    property var discardCalls: []                   // paths passed to parallel_shelf_core.discardStaged
    property bool hangRenderPage: false             // Mac 0.41.0: renderPage never returns
    property bool holdRenderPage: false             // hold renderPage until flushRenderPage()
    property var heldRenderSteps: []
    property string renderPageError: ""             // force renderPage error reply
    property bool hangUploadDone: false             // uploadUrl opens session, storageUploadDone never arrives
    property bool holdUploadDone: false             // hold storageUploadDone until flushUploadDone()
    property var heldUploadDoneSteps: []
    property bool holdUploadUrl: false              // hold uploadUrl RPC reply until flushUploadUrl()
    property var heldUploadUrlSteps: []
    property int failNextUploadUrls: 0              // fail next N uploadUrl calls with timeout
    property bool hangDownloadManifest: false       // downloadManifest returns ok but never emits done
    property bool timeoutDownloadManifest: false    // downloadManifest RPC fails with timeout
    property int routesLost: 0                      // so many lookups through the mixnet find nobody
    property var routesFound: ({})                  // cid: found through the mixnet; not before, downloadToUrl gives up
    property bool hangCatalogInit: false            // catalog uploadInit never replies
    property bool hangRemoveDone: false             // remove() never emits storageRemoveDone
    property bool failRemoveDone: false             // remove() emits storageRemoveDone { success: false }
    property bool holdFileMeta: false               // hold fileMeta replies until flushFileMeta()
    property var heldFileMetaSteps: []
    property bool holdCopyFile: false               // hold copyFile replies until flushCopyFile()
    property var heldCopyFileSteps: []
    property bool holdIaFiles: false                // hold iaFiles replies until flushIaFiles()
    property var heldIaFilesSteps: []
    property bool copyFileFails: false              // make core copyFile fail
    property var fileMetaMap: ({})                  // optional test map: path -> {title, author, source}
    property int fileMetaTimeouts: 0                // fail first N core fileMeta calls with timeout
    property int fileSizeTimeouts: 0                // fail first N core fileSize calls with timeout
    property var watchers: ({})
    property bool sandboxImagesEnabled: false       // Basecamp 0.4.1+ SandboxImages QML API
    property bool legacyViewWrite: false            // per-install core legacy view-dir write flag

    QtObject {
        id: fakeSandboxImages
        property int sourceForCount: 0
        property int releaseCount: 0
        property var activeUrls: ({})
        property var releasedUrls: []
        property string lastDataUrl: ""
        property bool failSourceFor: false

        function sourceFor(dataUrl) {
            sourceForCount++
            lastDataUrl = String(dataUrl || "")
            if (failSourceFor)
                return ""
            var url = TestFileBytes.sandboxSourceFor(lastDataUrl)
            if (url && url.indexOf("image://sandbox-media/") === 0) {
                var next = {}
                var k
                for (k in activeUrls) next[k] = activeUrls[k]
                next[url] = true
                activeUrls = next
            }
            return url
        }

        function release(url) {
            url = String(url || "")
            releaseCount++
            releasedUrls = releasedUrls.concat([url])
            var next = {}
            var k
            for (k in activeUrls) {
                if (k !== url) next[k] = activeUrls[k]
            }
            activeUrls = next
            TestFileBytes.sandboxRelease(url)
        }

        function activeCount() {
            return Object.keys(activeUrls).length
        }
    }

    readonly property var sandboxImages: sandboxImagesEnabled ? fakeSandboxImages : null

    signal moduleEventReceived(string moduleName, string eventName, var data)

    Component.onDestruction: {
        if (network && typeof network.unsubscribe === "function")
            network.unsubscribe(fake)
    }

    property var listening: ({})
    property var pending: []
    property bool storageCreated: false
    property bool storageRunning: false
    property bool mixnetOff: false        // Storage set up without the mixnet
    property bool deliveryRunning: false
    property bool storageStartEvent: true
    property var advertised: ({})
    property var topics: []
    property var uploads: ({})
    property var cancelled: ({})
    property int sessions: 0
    property int downloads: 0

    signal viewModuleReadyChanged(string moduleName, bool isReady)

    property var calls: []
    property bool pickFileCalled: false
    property string firstFileChunk: ""

    Timer {
        interval: 2
        repeat: true
        running: fake.pending.length > 0
        onTriggered: {
            var step = fake.pending[0]
            fake.pending = fake.pending.slice(1)
            step()
        }
    }

    // ---- What Basecamp gives the app --------------------------------------

    function onModuleEvent(module, event) {
        listening[module + "." + event] = true
        return true
    }

    function watch(module, event, cb) {
        var key = module + "." + event
        listening[key] = true
        if (typeof cb === "function") {
            var list = fake.watchers[key] || []
            fake.watchers[key] = list.concat([cb])
        }
        return true
    }

    function flushUploadDone(count) {
        if (count === undefined || count <= 0 || count >= heldUploadDoneSteps.length) {
            var all = heldUploadDoneSteps
            heldUploadDoneSteps = []
            pending = pending.concat(all)
            return
        }
        var take = heldUploadDoneSteps.slice(0, count)
        heldUploadDoneSteps = heldUploadDoneSteps.slice(count)
        pending = pending.concat(take)
    }

    function flushUploadUrl(count) {
        if (count === undefined || count <= 0 || count >= heldUploadUrlSteps.length) {
            var all = heldUploadUrlSteps
            heldUploadUrlSteps = []
            pending = pending.concat(all)
            return
        }
        var take = heldUploadUrlSteps.slice(0, count)
        heldUploadUrlSteps = heldUploadUrlSteps.slice(count)
        pending = pending.concat(take)
    }

    function flushRenderPage() {
        var queued = heldRenderSteps
        heldRenderSteps = []
        pending = pending.concat(queued)
    }

    function flushCopyFile() {
        var queued = heldCopyFileSteps
        heldCopyFileSteps = []
        pending = pending.concat(queued)
    }

    function flushFileMeta(count) {
        if (count === undefined || count <= 0 || count >= heldFileMetaSteps.length) {
            var all = heldFileMetaSteps
            heldFileMetaSteps = []
            pending = pending.concat(all)
            return
        }
        var take = heldFileMetaSteps.slice(0, count)
        heldFileMetaSteps = heldFileMetaSteps.slice(count)
        pending = pending.concat(take)
    }

    function flushIaFiles(count) {
        if (count === undefined || count <= 0 || count >= heldIaFilesSteps.length) {
            var all = heldIaFilesSteps
            heldIaFilesSteps = []
            pending = pending.concat(all)
            return
        }
        var take = heldIaFilesSteps.slice(0, count)
        heldIaFilesSteps = heldIaFilesSteps.slice(count)
        pending = pending.concat(take)
    }

    function flushChainCalls(count) {
        if (count === undefined || count <= 0 || count >= heldChainSteps.length) {
            var all = heldChainSteps
            heldChainSteps = []
            pending = pending.concat(all)
            return
        }
        var take = heldChainSteps.slice(0, count)
        heldChainSteps = heldChainSteps.slice(count)
        pending = pending.concat(take)
    }

    function flushFreeBookCalls(count) {
        if (count === undefined || count <= 0 || count >= heldFreeBookSteps.length) {
            var all = heldFreeBookSteps
            heldFreeBookSteps = []
            pending = pending.concat(all)
            return
        }
        var take = heldFreeBookSteps.slice(0, count)
        heldFreeBookSteps = heldFreeBookSteps.slice(count)
        pending = pending.concat(take)
    }

    function heldName(key) {
        return String(key).replace(/^memory:(partial:)?/, "").substring(0, 16)
    }
    function noteHeld(line) {
        fake.heldNotes = fake.heldNotes.concat([line]).slice(-50)
    }
    function touchHeld(key) {
        fake.heldUsed[key] = ++fake.heldTick
    }
    function inFlightHeld() {
        var n = 0
        for (var k in fake.held)
            if (k.indexOf("memory:partial:") === 0) n++
        return n
    }
    function dropHeld(key) {
        fake.held = Catalog.without(fake.held, key)
        fake.heldUsed = Catalog.without(fake.heldUsed, key)
    }

    function evictHeld(keep) {
        while (true) {
            var total = 0
            var oldest = ""
            for (var k in fake.held) {
                if (k.indexOf("memory:partial:") === 0) continue
                total += String(fake.held[k]).length
                if (k !== keep && (!oldest || (fake.heldUsed[k] || 0) < (fake.heldUsed[oldest] || 0)))
                    oldest = k
            }
            if (total <= fake.heldBudgetBytes || !oldest) return
            noteHeld("Freed the memory copy of " + heldName(oldest) + " to stay under the budget.")
            dropHeld(oldest)
        }
    }

    function callModuleAsync(module, method, args, callback, timeoutMs) {
        // The call inside counts as made when it is started.
        if (module === "parallel_shelf_core" && method === "fromWeb" && fake.errands) {
            if (wrong(method, args, ["string", "string", "string"])) return
            var ticket = args[0]
            if (args[1] === "cancel") {
                errandsCancelled++
                pending = pending.concat([function () { callback(JSON.stringify(ok(true))) }])
                return
            }
            if (!errandAnswers.has(ticket)) {
                errandAnswers.set(ticket, "")
                callModuleAsync(module, args[1], JSON.parse(args[2]), function (raw) { errandAnswers.set(ticket, raw) }, timeoutMs)
            }
            pending = pending.concat([function () {
                var raw = errandAnswers.get(ticket)
                if (raw) errandAnswers.delete(ticket)
                callback(JSON.stringify(ok(raw ? { answer: raw } : {})))
            }])
            return
        }
        calls = calls.concat([{ module: module, method: method, args: args }])
        if (module === "delivery_module" && method === "getConnectionStatus" && fake.silentConnectionStatus)
            return
        if (((module === "names") || (module === "parallel_shelf_core" && method === "fetchLezToDir"))
                && fake.holdChainCalls) {
            heldChainSteps = heldChainSteps.concat([function () {
                var ans
                if (module === "names" && namesInstalled) ans = namesModule(method, args)
                else if (module === "parallel_shelf_core") ans = shelfCore(method, args)
                else ans = failed("module not loaded: " + module)
                callback(JSON.stringify(ans))
            }])
            return
        }
        if (module === "parallel_shelf_core"
                && (method === "freeCatalogStatus" || method === "freeCatalogUpdate"
                    || method === "freeCatalogSearch" || method === "fetchGutenbergToDir"
                    || method === "openAccessByDoi" || method === "openAccessSearch" || method === "fetchPdfUrlToDir"
                    || method === "iaSearch" || method === "fetchArchiveToDir")
                && fake.holdFreeBookCalls) {
            heldFreeBookSteps = heldFreeBookSteps.concat([function () {
                var ans = shelfCore(method, args)
                callback(JSON.stringify(ans))
            }])
            return
        }
        if (module === "parallel_shelf_core" && method === "iaFiles" && fake.holdIaFiles) {
            heldIaFilesSteps = heldIaFilesSteps.concat([function () {
                var ans = shelfCore(method, args)
                callback(JSON.stringify(ans))
            }])
            return
        }
        if (module === "parallel_shelf_core" && method === "copyFile" && fake.holdCopyFile) {
            heldCopyFileSteps = heldCopyFileSteps.concat([function () {
                var ans = shelfCore(method, args)
                callback(JSON.stringify(ans))
            }])
            return
        }
        if (module === "parallel_shelf_core" && method === "fileMeta" && fake.holdFileMeta) {
            heldFileMetaSteps = heldFileMetaSteps.concat([function () {
                var ans = shelfCore(method, args)
                callback(JSON.stringify(ans))
            }])
            return
        }
        var isRender = (module === "parallel_shelf_core"
                        && (method === "renderPage" || method === "renderPageDataUrl"
                            || method === "drawCover"))
        if (isRender && fake.hangRenderPage)
            return
        if (isRender && fake.holdRenderPage) {
            heldRenderSteps = heldRenderSteps.concat([function () {
                var ans = shelfCore(method, args)
                callback(JSON.stringify(ans))
            }])
            return
        }
        if (module === "storage_module" && method === "uploadInit" && fake.hangCatalogInit)
            return
        if (module === "storage_module" && method === "uploadUrl" && fake.holdUploadUrl && storageInstalled) {
            heldUploadUrlSteps = heldUploadUrlSteps.concat([function () {
                var uEvents = []
                var uAns = storage(method, args, uEvents)
                var uSteps = [function () { callback(JSON.stringify(uAns)) }]
                uSteps = resultBeforeAnswer ? uEvents.concat(uSteps) : uSteps.concat(uEvents)
                pending = pending.concat(uSteps)
            }])
            return
        }
        var events = []
        var answer
        if (module === "parallel_shelf")
            answer = failed("view modules must be called via logos.module()")
        else if (module === "parallel_shelf_core") answer = shelfCore(method, args)
        else if (module === "storage_module" && storageInstalled) answer = storage(method, args, events)
        else if (module === "delivery_module" && deliveryInstalled) answer = delivery(method, args, events)
        else if (module === "names" && namesInstalled) answer = namesModule(method, args)
        else if (module === "lns_browser_core" && lnsBrowserCoreInstalled) answer = lnsBrowserCore(method, args)
        else answer = failed("module not loaded: " + module)

        var steps = [function () { callback(JSON.stringify(answer)) }]
        steps = resultBeforeAnswer ? events.concat(steps) : steps.concat(events)
        pending = pending.concat(steps)
    }

    // ---- Helpers ----------------------------------------------------------

    property int fakeSeedCount: 0
    property bool fakeSeedFails: false
    property var discarded: []

    function ok(value) {
        return { success: true, value: value === undefined ? null : value, error: "" }
    }

    function failed(why) {
        return { success: false, value: null, error: why }
    }

    function wrong(method, args, types) {
        var fine = args && args.length === types.length
        var i
        for (i = 0; fine && i < types.length; i++) fine = typeof args[i] === types[i]
        if (!fine) network.mistake(method + " takes (" + types.join(", ") + "), got " + JSON.stringify(args))
        return !fine
    }

    function emit(module, event, data) {
        var key = module + "." + event
        if (fake.hostEventsViaReceived) {
            moduleEventReceived(module, event, data)
            return
        }
        var cbs = fake.watchers[key]
        if (cbs && cbs.length) {
            var i
            for (i = 0; i < cbs.length; i++) cbs[i](data)
            return
        }
        if (listening[key]) app.onModuleEvent(module, event, data)
    }

    function storageEvent(event, payload) {
        emit("storage_module", event, [JSON.stringify(payload)])
    }

    // parallel_shelf_core: QFile in a Logos host process. This stand-in uses
    // the same QFile helper the core module ships (tests/TestFileBytes). The
    // view never imports that plugin; it only calls callModuleAsync.
    function shelfCore(method, args) {
        if (method === "fromWeb") return failed("no such method")          // (errands: false)
        if (method === "snapshot") return ok('{"version":"0.4.0"}')
        // The real core reads QRandomGenerator::system(). Tests need distinct,
        // well-formed seeds, not secret ones: 32 bytes counted up per call.
        if (method === "newSeed") {
            if (fakeSeedFails) return failed("no seed")
            // Every install counts from a place of its own: no two get the same.
            if (!fakeSeedCount && network) fakeSeedCount = 17 * network.seedStarts++
            fakeSeedCount++
            var raw = ""
            var i
            for (i = 0; i < 32; i++) raw += String.fromCharCode((fakeSeedCount * 31 + i * 7) & 127)
            return ok(Qt.btoa(raw))
        }
        if (method === "discardPending") {
            discarded.push(String(args[0] || ""))
            var dk = String(args[0] || "").replace(/^memory:/, "")
            var freed = 0
            var keys = ["memory:" + dk, "memory:partial:" + dk]
            for (var di = 0; di < keys.length; di++) {
                if (fake.held[keys[di]] !== undefined) {
                    freed += String(fake.held[keys[di]]).length
                    dropHeld(keys[di])
                }
            }
            return ok(freed)
        }
        if (method === "takeHeldNotes") {
            var out = fake.heldNotes
            fake.heldNotes = []
            return ok(out)
        }
        if (method === "fetchDest") {
            if (wrong(method, args, ["string", "string"])) return failed("bad arguments")
            var dest = TestFileBytes.fetchDest(args[0], args[1])
            if (!dest) return failed("No writable dest.")
            return ok(dest)
        }
        if (method === "downloadDest") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            var dl = TestFileBytes.downloadDest(args[0])
            if (!dl || dl.charAt(0) !== "/") return failed("Could not write the file.")
            return ok(dl)
        }
        if (method === "fileSize") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            if (fake.fileSizeTimeouts > 0) {
                fake.fileSizeTimeouts--
                return failed("timeout")
            }
            var path = String(args[0] || "")
            if (path.indexOf("memory:") === 0) {
                var held = String(fake.held[path] || "")
                if (!(held.length > 0)) return failed("File not found.")
                touchHeld(path)
                return ok(held.length)
            }
            var n = TestFileBytes.fileSize(args[0])
            if (!(n > 0)) return failed("File not found.")
            return ok(n)
        }
        if (method === "readPiece") {
            if (wrong(method, args, ["string", "number", "number"])) return failed("bad arguments")
            var from = String(args[0] || "")
            var piece
            if (from.indexOf("memory:") === 0) {
                piece = String(fake.held[from] || "").substring(args[1], args[1] + args[2])
                if (piece.length) touchHeld(from)
            } else if (fake.readPieceFails) {
                return failed("Could not read the file.")
            } else {
                piece = TestFileBytes.readPiece(args[0], args[1], args[2])
            }
            if (!piece.length && args[2] > 0) return failed("Could not read the file.")
            if (!fake.firstFileChunk && piece.length)
                fake.firstFileChunk = piece.substring(0, 5)
            return ok(piece)
        }
        if (method === "writePiece") {
            if (wrong(method, args, ["string", "number", "string"])) return failed("bad arguments")
            var dest = String(args[0] || "")
            if (dest.indexOf("memory:") === 0) {
                var at = args[1]
                var chunk = String(args[2] || "")
                var partial = dest.indexOf("memory:partial:") === 0
                if (partial && fake.held[dest] === undefined && inFlightHeld() >= fake.heldInFlightCap) {
                    noteHeld("Refused to hold " + heldName(dest) + " in memory: "
                             + fake.heldInFlightCap + " downloads or shares already are.")
                    return failed("Too many downloads or shares are in memory at once. Wait for one to finish.")
                }
                var cur = String(fake.held[dest] || "")
                if (at === 0) cur = chunk
                else cur = cur.substring(0, at) + chunk
                fake.held[dest] = cur
                touchHeld(dest)
                if (!partial) evictHeld(dest)
                return ok(at + chunk.length)
            }
            if (fake.writeDestFails)
                return failed("Could not write the file.")
            if (!TestFileBytes.writePiece(args[0], args[1], args[2]))
                return failed("Could not write the file.")
            return ok(args[1] + args[2].length)
        }
        if (method === "mkdir") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            if (fake.mkdirEmpty) return ok("")
            var dir = TestFileBytes.mkdir(args[0])
            if (!dir || dir.charAt(0) !== "/")
                dir = TestFileBytes.mkdir(TestFileBytes.fetchDest("book", "pdf"))
            return ok(dir)
        }
        if (method === "holdFile") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            var hold = TestFileBytes.holdFile(args[0])
            if (!hold || hold.charAt(0) !== "/") return failed("No hold path.")
            return ok(hold)
        }
        if (method === "writeHold") {
            if (wrong(method, args, ["string", "string"])) return failed("bad arguments")
            if (!TestFileBytes.writeHold(args[0], args[1]))
                return failed("Could not remember the hold.")
            var stored = TestFileBytes.readHold(args[0])
            if (!stored) stored = String(args[1] || TestFileBytes.holdFile(args[0]))
            fake.holdMap[args[0]] = stored
            return ok(stored)
        }
        if (method === "readHold") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            var found = TestFileBytes.readHold(args[0])
            if (!found) found = fake.holdMap[args[0]] || ""
            if (!found) return failed("No hold.")
            return ok(found)
        }
        if (method === "rememberSource") {
            if (wrong(method, args, ["string", "string"])) return failed("bad arguments")
            if (!TestFileBytes.rememberSource(args[0], args[1]))
                return failed("Could not remember the source.")
            var remembered = TestFileBytes.readSource(args[0])
            if (!remembered) remembered = String(args[1] || "")
            fake.sourceMap[args[0]] = remembered
            return ok(remembered)
        }
        if (method === "readSource") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            var source = TestFileBytes.readSource(args[0])
            if (!source) source = fake.sourceMap[args[0]] || ""
            if (!source) return failed("No source.")
            return ok(source)
        }
        if (method === "copyFile") {
            if (wrong(method, args, ["string", "string"])) return failed("bad arguments")
            if (fake.readPieceFails || fake.copyFileFails)
                return failed("Could not copy the file.")
            TestFileBytes.setLegacyViewWrite(fake.legacyViewWrite)
            if (!TestFileBytes.copyFile(args[0], args[1]))
                return failed("Could not copy the file.")
            return ok(args[1])
        }
        if (method === "holdRead") {
            if (wrong(method, args, ["string", "number", "number", "string"]))
                return failed("bad arguments")
            var held
            if (fake.readPieceFails)
                return failed("Could not read the file.")
            held = TestFileBytes.holdRead(args[0], args[1], args[2], args[3])
            if (!held.length && args[2] > 0) return failed("Could not read the file.")
            if (!fake.firstFileChunk && held.length)
                fake.firstFileChunk = held.substring(0, 5)
            return ok(held)
        }
        if (method === "keepHold") {
            if (wrong(method, args, ["string", "string"])) return failed("bad arguments")
            var kept = TestFileBytes.keepHold(args[0], args[1])
            if (!kept || kept.charAt(0) !== "/") return failed("Could not keep the hold.")
            fake.holdMap[args[1]] = kept
            return ok(kept)
        }
        if (method === "stageShare") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            if (fake.stageShareFails)
                return failed("Could not copy the file.")
            var staged = TestFileBytes.stageShare(args[0])
            if (!staged || staged.charAt(0) !== "/" || staged.indexOf("/Downloads/") >= 0)
                return failed("Could not copy the file.")
            return ok(staged)
        }
        if (method === "stageAs") {
            if (wrong(method, args, ["string", "string"])) return failed("bad arguments")
            var again = TestFileBytes.stageAs(args[0], args[1])
            if (!again) return failed("Could not prepare the file.")
            fake.stagedAgain[again] = true
            return ok(again)
        }
        if (method === "discardFetched") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            return TestFileBytes.discardFetched(args[0]) ? ok(true) : failed("Not a fetched book.")
        }
        if (method === "discardStaged") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            fake.discardCalls = fake.discardCalls.concat([args[0]])
            if (fake.stagedAgain[args[0]]) return ok(TestFileBytes.discardStaged(args[0]))
            return ok(true)
        }
        if (method === "stageDest") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            var sdest = TestFileBytes.stageDest(args[0])
            if (!sdest || sdest.charAt(0) !== "/" || sdest.indexOf("/Downloads/") >= 0)
                return failed("Could not prepare a staging file.")
            return ok(sdest)
        }
        if (method === "writeBase64Piece") {
            if (wrong(method, args, ["string", "number", "string"])) return failed("bad arguments")
            var endPos = TestFileBytes.writeBase64Piece(args[0], args[1], args[2])
            if (endPos < 0) return failed("Could not write the file.")
            return ok(endPos)
        }
        if (method === "sha256File") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            var hex = TestFileBytes.sha256File(args[0])
            if (!hex) return failed("Could not read the file.")
            return ok(hex)
        }
        if (method === "commitVerifiedFile") {
            if (wrong(method, args, ["string", "string", "string"])) return failed("bad arguments")
            return JSON.parse(TestFileBytes.commitVerifiedFile(args[0], args[1], args[2]))
        }
        if (method === "renderPage") {
            if (wrong(method, args, ["string", "number", "number", "string"])) return failed("bad arguments")
            if (fake.renderPageError)
                return failed(fake.renderPageError)
            TestFileBytes.setLegacyViewWrite(fake.legacyViewWrite)
            var dest = String(args[3] || "")
            var png = TestFileBytes.renderPage(args[0], args[1], args[2], dest)
            if (!png || png.charAt(0) !== "/" || png.indexOf(".png") < 0
                    || png.indexOf("/Downloads/") >= 0)
                return failed("Could not draw this page.")
            return ok(png)
        }
        if (method === "renderPageDataUrl") {
            if (wrong(method, args, ["string", "number", "number"])) return failed("bad arguments")
            if (fake.renderPageError)
                return failed(fake.renderPageError)
            TestFileBytes.setLegacyViewWrite(false)
            var dataUrl = TestFileBytes.renderPageDataUrl(args[0], args[1], args[2])
            if (!dataUrl || dataUrl.indexOf("data:image/png;base64,") !== 0)
                return failed("Could not draw this page.")
            return ok(dataUrl)
        }
        if (method === "drawCover") {
            if (wrong(method, args, ["string", "number", "string"])) return failed("bad arguments")
            if (fake.renderPageError)
                return failed(fake.renderPageError)
            var cover = JSON.parse(TestFileBytes.drawCover(args[0], args[1], args[2]) || "{}")
            if (!cover.dataUrl)
                return failed(cover.error || "Could not draw this cover.")
            return ok(cover)
        }
        if (method === "pictureDataUrl") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            var picture = TestFileBytes.pictureDataUrl(args[0])
            return picture ? ok(picture) : failed("Could not read this picture.")
        }
        if (method === "pdfPageCount") {
            if (wrong(method, args, ["string", "string"])) return failed("bad arguments")
            var pages = TestFileBytes.pdfPageCount(args[0], args[1])
            if (!(pages > 0))
                return failed("Could not count pages.")
            return ok(pages)
        }
        if (method === "epubInfo") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            return JSON.parse(TestFileBytes.epubInfo(args[0]))
        }
        if (method === "epubChapter") {
            if (wrong(method, args, ["string", "number"])) return failed("bad arguments")
            return JSON.parse(TestFileBytes.epubChapter(args[0], args[1]))
        }
        if (method === "epubChapters") {
            if (wrong(method, args, ["string", "number", "number"])) return failed("bad arguments")
            return JSON.parse(TestFileBytes.epubChapters(args[0], args[1], args[2]))
        }
        if (method === "pdfText") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            return JSON.parse(TestFileBytes.pdfText(args[0]))
        }
        if (method === "fileMeta") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            if (fake.fileMetaTimeouts > 0) {
                fake.fileMetaTimeouts--
                return failed("timeout")
            }
            var metaPath = String(args[0] || "")
            if (fake.fileMetaMap && fake.fileMetaMap[metaPath])
                return ok(fake.fileMetaMap[metaPath])
            return JSON.parse(TestFileBytes.fileMeta(metaPath))
        }
        if (method === "forgetHold") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            var fcid = String(args[0] || "")
            fake.holdMap = Catalog.without(fake.holdMap, fcid)
            fake.sourceMap = Catalog.without(fake.sourceMap, fcid)
            dropHeld("memory:" + fcid)
            return JSON.parse(TestFileBytes.forgetHold(fcid))
        }
        if (method === "setLegacyViewWrite") {
            if (wrong(method, args, ["boolean"])) return failed("bad arguments")
            fake.legacyViewWrite = args[0]
            TestFileBytes.setLegacyViewWrite(fake.legacyViewWrite)
            return ok(fake.legacyViewWrite)
        }
        if (method === "queueIncoming") {
            if (wrong(method, args, ["string", "string"])) return failed("bad arguments")
            return JSON.parse(TestFileBytes.queueIncoming(String(args[0] || ""), String(args[1] || "")))
        }
        if (method === "takeIncoming") {
            if (wrong(method, args, [])) return failed("bad arguments")
            return JSON.parse(TestFileBytes.takeIncoming())
        }
        if (method === "fetchLezToDir") {
            if (wrong(method, args, ["string", "string", "number"])) return failed("bad arguments")
            var lezCid = String(args[0] || "")
            var expectedSha = String(args[1] || "").replace(/^\s+|\s+$/g, "").toLowerCase()
            var maxBytes = Number(args[2])
            if (!Catalog.lezChunkHashFromCid(lezCid))
                return failed("This file failed its check on LEZ: invalid lez-chunk CID")
            var entry = Object.prototype.hasOwnProperty.call(fake.lezBlobs || {}, lezCid)
                ? fake.lezBlobs[lezCid]
                : defaultLezBlob(lezCid)
            if (!entry) return failed("This file failed its check on LEZ: transaction not found on LEZ")
            if (entry.error) return failed(String(entry.error))
            var ct = String(entry.contentType || entry.content_type || "")
            var stageName = Catalog.resolveFetchedFilename(entry.filename || "", ct, "") || "lez-fetch.pdf"
            var staged = TestFileBytes.stageDest(stageName)
            if (!staged || staged.charAt(0) !== "/") return failed("Could not prepare a staging file.")
            if (typeof entry.base64 === "string") {
                var wroteEnd = TestFileBytes.writeBase64Piece(staged, 0, entry.base64)
                if (!(wroteEnd > 0)) return failed("Could not write the file from LEZ.")
            } else if (entry.path) {
                if (!TestFileBytes.copyFile(entry.path, staged))
                    return failed("Could not stage test file for " + lezCid)
            } else {
                return failed("could not read test blob for " + lezCid)
            }
            var sz = TestFileBytes.fileSize(staged)
            if (!(sz > 0)) return failed("Could not read staged LEZ file.")
            if (maxBytes > 0 && sz > maxBytes)
                return failed("This file failed its check on LEZ: file size (" + sz + " bytes) exceeds the " + maxBytes + "-byte limit")
            var sha = entry.sha256 ? String(entry.sha256).toLowerCase() : TestFileBytes.sha256File(staged)
            if (expectedSha && sha !== expectedSha)
                return failed("This file failed its check on LEZ: file SHA-256 mismatch")
            return ok({
                path: staged,
                size: sz,
                sha256: sha,
                filename: String(entry.filename || ""),
                contentType: ct,
                source: String(entry.source || "LEZ")
            })
        }
        if (method === "freeCatalogStatus") {
            if (wrong(method, args, [])) return failed("bad arguments")
            return ok(fake.freeCatalogStatusResult || { have: false, rows: 0, fetchedAt: 0 })
        }
        if (method === "freeCatalogUpdate") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            var upd = fake.freeCatalogUpdateResult || { rows: 0, fetchedAt: 1734600000 }
            if (upd.error) return failed(String(upd.error))
            return ok({ rows: Number(upd.rows || 0), fetchedAt: Number(upd.fetchedAt || 1734600000) })
        }
        if (method === "freeCatalogSearch") {
            if (wrong(method, args, ["string", "string"])) return failed("bad arguments")
            if (fake.freeCatalogSearchError) return failed(String(fake.freeCatalogSearchError))
            var q = String(args[0] || "").toLowerCase().replace(/^\s+|\s+$/g, "")
            var lim = Math.min(100, Math.max(1, parseInt(args[1], 10) || 30))
            var words = q ? q.split(/\s+/) : []
            var pool = fake.freeCatalogRows || []
            var hits = []
            var si, wi
            for (si = 0; si < pool.length && hits.length < lim; si++) {
                var row = pool[si]
                var hay = (String(row.title || "") + " " + String(row.authors || "")).toLowerCase()
                var matched = words.length > 0
                for (wi = 0; matched && wi < words.length; wi++) {
                    if (hay.indexOf(words[wi]) < 0) matched = false
                }
                if (matched) hits.push(row)
            }
            return ok(hits)
        }
        if (method === "fetchGutenbergToDir") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            var pgId = String(args[0] || "").replace(/^\s+|\s+$/g, "")
            var pgEntry = fake.gutenbergFiles ? fake.gutenbergFiles[pgId] : null
            if (!pgEntry) return failed("No readable copy of this book was found on Project Gutenberg.")
            if (pgEntry.error) return failed(String(pgEntry.error))
            var pgCt = String(pgEntry.contentType || "application/epub+zip")
            var pgName = String(pgEntry.filename || ("pg" + pgId + ".epub"))
            var pgStaged = TestFileBytes.stageDest(pgName)
            if (!pgStaged || pgStaged.charAt(0) !== "/") return failed("Could not prepare a staging file.")
            if (typeof pgEntry.base64 === "string") {
                if (!(TestFileBytes.writeBase64Piece(pgStaged, 0, pgEntry.base64) > 0))
                    return failed("Could not write the downloaded file.")
            } else if (pgEntry.path) {
                if (!TestFileBytes.copyFile(pgEntry.path, pgStaged))
                    return failed("Could not stage test Gutenberg file.")
            } else {
                return failed("No test file configured for Gutenberg #" + pgId)
            }
            var pgSize = TestFileBytes.fileSize(pgStaged)
            var pgSha = pgEntry.sha256 ? String(pgEntry.sha256).toLowerCase() : TestFileBytes.sha256File(pgStaged)
            return ok({
                path: pgStaged,
                size: pgSize,
                bytes: pgSize,
                sha256: pgSha,
                filename: pgName,
                contentType: pgCt,
                source: String(pgEntry.source || "Project Gutenberg")
            })
        }
        if (method === "playSound" || method === "speak") {
            if (fake.oldCore) return failed("Method not found")
        }
        if (method === "playSound") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            if (["chime", "purr", "meow", "trill", "chirrup", "step1", "step2", "step3", "step4", "dart", "squeak1", "squeak2", "squeak3", "notes-up", "notes-down", "party", "party-off"].concat(fake.noHatch ? [] : ["hatch"]).indexOf(args[0]) < 0) return failed("There is no such sound.")
            if (fake.noMusic && /^(party|notes)/.test(args[0])) return failed("There is no such sound.")
            if (fake.soundsTooSoon > 0) { fake.soundsTooSoon--; return failed("Asked too soon after the last time.") }
            fake.soundsPlayed = fake.soundsPlayed.concat([args[0]])
            return ok(true)
        }
        if (method === "speak") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            fake.wordsSpoken = fake.wordsSpoken.concat([args[0]])
            return ok(true)
        }
        if (method === "voiceFile") {
            if (fake.oldCore) return failed("Method not found")
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            if (args[0] === "add" && !fake.voiceFound) return failed("The voice was not found.")
            if (args[0] === "add") fake.voiceHere = true
            else if (args[0] !== "here") return failed("There is no such order.")
            return ok({ here: fake.voiceHere, name: "bagira-serbian-voice.zip", size: 33974119, got: fake.extraGot.voice || 0 })
        }
        if (method === "fetchExtra") {          // the 3D view or her voice, from the releases
            if (fake.oldCore) return failed("Method not found")
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            if (args[0] === "room") fake.windowGets++
            if (fake.extraError[args[0]]) return failed(fake.extraError[args[0]])
            if (args[0] === "room") fake.windowThere = true; else fake.voiceHere = true
            return ok(true)
        }
        if (method === "sayRecorded") {
            if (fake.oldCore) return failed("Method not found")
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            if (/^en\//.test(args[0]) && !fake.englishVoice) return failed("There is no such line.")
            if (/^sr\//.test(args[0]) && !fake.voiceHere) return failed("Her voice is not on this machine.")
            if (!/^(?:en|sr)\/[A-Za-z0-9-]{1,24}( [A-Za-z0-9-]{1,24}){0,3}$/.test(args[0])) return failed("There is no such line.")
            fake.linesSaid = fake.linesSaid.concat([args[0]])
            return ok(true)
        }
        if (method === "roomWindow") {          // the room in a window of its own
            if (fake.oldCore) return failed("Method not found")
            if (wrong(method, args, ["string", "string"])) return failed("bad arguments")
            fake.windowOrders = fake.windowOrders.concat([[args[0], args[1]]])
            if (args[0] === "open") { if (!fake.windowThere) return failed("The room's window is not part of this install."); fake.windowOpen = true }
            if (args[0] === "close") fake.windowOpen = false
            if (args[0] === "here") return ok({ here: fake.windowThere, can: fake.windowCan, got: fake.extraGot.room || 0, size: 141010496 })
            var told = fake.windowNews; fake.windowNews = []
            return ok({ running: fake.windowOpen, news: told, told: args[0] === "tell" && fake.windowOpen })
        }
        if (method === "speaking") {            // whether its voice is still talking: as the test says
            if (fake.oldCore) return failed("Method not found")
            return ok(fake.voiceBusy)
        }
        if (method === "movePointer") {
            fake.pointerAsks++
            if (fake.oldCore) return failed("Method not found")
            if (wrong(method, args, ["number", "number"])) return failed("bad arguments")
            if (!fake.pointerSupported) return failed("The pointer cannot be held on this machine.")
            fake.pointerMoves = fake.pointerMoves.concat([[args[0], args[1]]])
            return ok(true)
        }
        if (method === "openAccessByDoi") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            var normDoi = Catalog.normalizeDoiInput(args[0])
            if (!normDoi) return failed("Enter a valid DOI (for example, 10.1038/nature12373).")
            var paper = fake.openAccessDois ? fake.openAccessDois[normDoi] : null
            if (!paper) return failed("No paper with this DOI was found.")
            if (paper.error) return failed(String(paper.error))
            return ok(paper)
        }
        if (method === "wikiRead") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            var wikiPage = fake.wikiPages ? fake.wikiPages[String(args[0])] : null
            return wikiPage ? ok(wikiPage) : failed("There is no such page on Parallel Wiki.")
        }
        if (method === "openAccessSearch") {
            if (!fake.paperSearch) return failed("no such method")          // (a core from before the search by name)
            if (wrong(method, args, ["string", "string"])) return failed("bad arguments")
            if (fake.paperSearchError) return failed(String(fake.paperSearchError))
            var paperWords = String(args[0] || "").toLowerCase().replace(/^\s+|\s+$/g, "")
            if (!paperWords) return failed("Type a title or author to search.")
            var paperHits = [], paperPool = fake.openAccessDois || {}
            for (var paperDoi in paperPool) {
                var onePaper = paperPool[paperDoi], paperHay = (String(onePaper.title || "") + " " + String(onePaper.authors || "")).toLowerCase()
                if (!onePaper.error && paperWords.split(/\s+/).every(function (w) { return paperHay.indexOf(w) >= 0 })) paperHits.push(onePaper)
            }
            return ok(paperHits)
        }
        if (method === "fetchPdfUrlToDir") {
            if (wrong(method, args, ["string", "string"])) return failed("bad arguments")
            var pdfUrl = String(args[0] || "")
            var pdfTitle = String(args[1] || "")
            var pdfEntry = fake.pdfUrlFiles ? fake.pdfUrlFiles[pdfUrl] : null
            if (!pdfEntry) return failed("Could not download the PDF.")
            if (pdfEntry.error) {
                return {
                    success: false,
                    value: pdfEntry.landingUrl ? { landingUrl: String(pdfEntry.landingUrl) } : null,
                    error: String(pdfEntry.error)
                }
            }
            var pdfName = String(pdfEntry.filename || ((pdfTitle || "paper") + ".pdf"))
            var pdfStaged = TestFileBytes.stageDest(pdfName)
            if (!pdfStaged || pdfStaged.charAt(0) !== "/") return failed("Could not prepare a staging file.")
            if (typeof pdfEntry.base64 === "string") {
                if (!(TestFileBytes.writeBase64Piece(pdfStaged, 0, pdfEntry.base64) > 0))
                    return failed("Could not write the downloaded file.")
            } else if (pdfEntry.path) {
                if (!TestFileBytes.copyFile(pdfEntry.path, pdfStaged))
                    return failed("Could not stage test PDF file.")
            } else {
                return failed("No test file configured for " + pdfUrl)
            }
            var pdfSize = TestFileBytes.fileSize(pdfStaged)
            var pdfSha = pdfEntry.sha256 ? String(pdfEntry.sha256).toLowerCase() : TestFileBytes.sha256File(pdfStaged)
            return ok({
                path: pdfStaged,
                size: pdfSize,
                bytes: pdfSize,
                sha256: pdfSha,
                filename: pdfName,
                contentType: "application/pdf",
                source: String(pdfEntry.source || "OpenAlex (open access)")
            })
        }
        if (method === "iaSearch") {
            if (wrong(method, args, ["string", "string"])) return failed("bad arguments")
            if (fake.iaSearchError) return failed(String(fake.iaSearchError))
            var iq = String(args[0] || "").toLowerCase().replace(/^\s+|\s+$/g, "")
            var ilim = Math.min(50, Math.max(1, parseInt(args[1], 10) || 30))
            var iwords = iq ? iq.split(/\s+/) : []
            var ipool = fake.iaSearchRows || []
            var ihits = []
            var ii, iw
            for (ii = 0; ii < ipool.length && ihits.length < ilim; ii++) {
                var irow = ipool[ii]
                var ihay = (String(irow.title || "") + " " + String(irow.authors || "")).toLowerCase()
                var imatched = iwords.length > 0
                for (iw = 0; imatched && iw < iwords.length; iw++) {
                    if (ihay.indexOf(iwords[iw]) < 0) imatched = false
                }
                if (imatched) ihits.push(irow)
            }
            return ok(ihits)
        }
        if (method === "iaFiles" || method === "fetchArchiveToDir") {
            var archiveSizeOf = function (entry) {
                if (!entry) return 0
                if (typeof entry.size === "number" && entry.size > 0) return entry.size
                if (typeof entry.base64 === "string") return Math.max(1, Math.floor(entry.base64.length * 3 / 4))
                if (entry.path) return Math.max(1, TestFileBytes.fileSize(entry.path))
                return 1
            }
            var pickArchiveEntry = function (aid, aentry) {
                var maxBytes = Catalog.FREE_BOOK_BYTES_MAX
                var epubPref = 60000000
                var epub = null
                var pdf = null
                var smallestOver = 0
                if (aentry.epub && !aentry.epub.private && !aentry.epub.lcp) {
                    var esz = archiveSizeOf(aentry.epub)
                    if (esz > maxBytes) {
                        if (!smallestOver || esz < smallestOver) smallestOver = esz
                    } else {
                        epub = { format: "epub", name: String(aentry.epub.name || (aid + ".epub")), size: esz, entry: aentry.epub }
                    }
                }
                if (aentry.pdf && !aentry.pdf.private) {
                    var psz = archiveSizeOf(aentry.pdf)
                    if (psz > maxBytes) {
                        if (!smallestOver || psz < smallestOver) smallestOver = psz
                    } else {
                        pdf = { format: "pdf", name: String(aentry.pdf.name || (aid + ".pdf")), size: psz, entry: aentry.pdf }
                    }
                }
                var picked = null
                if (epub && pdf) {
                    if (epub.size > epubPref && pdf.size > 0 && pdf.size < epub.size)
                        picked = pdf
                    else
                        picked = epub
                } else if (epub) {
                    picked = epub
                } else if (pdf) {
                    picked = pdf
                }
                var tooBig = !picked && smallestOver > 0
                var note = ""
                if (tooBig)
                    note = "This book is too big to get (" + Math.max(1, Math.round(smallestOver / 1000000)) + " MB)."
                else if (!picked)
                    note = "This book has no EPUB or PDF copy on the Internet Archive."
                else if (!epub)
                    note = "This book has no EPUB copy on the Internet Archive."
                else if (!pdf)
                    note = "This book has no PDF copy on the Internet Archive."
                return { epub: epub, pdf: pdf, picked: picked, tooBig: tooBig, oversizedBytes: smallestOver, note: note }
            }
            if (method === "iaFiles") {
                if (wrong(method, args, ["string"])) return failed("bad arguments")
                var fid = String(args[0] || "")
                if (!Catalog.isArchiveId(fid)) return failed("That is not a valid Internet Archive identifier.")
                var fentry = fake.archiveFiles ? fake.archiveFiles[fid] : null
                if (!fentry) return failed("No book with this identifier was found on the Internet Archive.")
                if (fentry.iaFilesError) return failed(String(fentry.iaFilesError))
                if (fentry.error) return failed(String(fentry.error))
                var fpick = pickArchiveEntry(fid, fentry)
                var finfo = {
                    id: fid,
                    title: String(fentry.title || fid),
                    authors: String(fentry.authors || ""),
                    year: Number(fentry.year || 0),
                    note: fpick.note
                }
                if (fpick.epub) finfo.epub = { name: fpick.epub.name, size: fpick.epub.size, md5: "", sha1: "" }
                if (fpick.pdf) finfo.pdf = { name: fpick.pdf.name, size: fpick.pdf.size, md5: "", sha1: "" }
                if (fpick.picked) finfo.picked = { format: fpick.picked.format, name: fpick.picked.name, size: fpick.picked.size, md5: "", sha1: "" }
                if (fpick.tooBig) {
                    finfo.tooBig = true
                    finfo.oversizedBytes = fpick.oversizedBytes
                }
                return ok(finfo)
            }
            if (wrong(method, args, ["string", "string"])) return failed("bad arguments")
            var aid = String(args[0] || "")
            var afmt = String(args[1] || "").toLowerCase()
            if (!Catalog.isArchiveId(aid)) return failed("That is not a valid Internet Archive identifier.")
            var isAuto = (afmt === "" || afmt === "auto")
            if (!isAuto && afmt !== "epub" && afmt !== "pdf") return failed("Choose EPUB or PDF.")
            var aentry = fake.archiveFiles ? fake.archiveFiles[aid] : null
            if (!aentry) return failed("No book with this identifier was found on the Internet Archive.")
            if (aentry.error) return failed(String(aentry.error))
            var apick = pickArchiveEntry(aid, aentry)
            var chosenFmt = ""
            var afile = null
            if (isAuto) {
                if (!apick.picked) return failed(apick.note || "This book has no EPUB or PDF copy on the Internet Archive.")
                chosenFmt = apick.picked.format
                afile = apick.picked.entry
            } else {
                chosenFmt = afmt
                var chosenCand = afmt === "epub" ? apick.epub : apick.pdf
                if (!chosenCand) {
                    if (apick.tooBig) return failed(apick.note)
                    return failed(afmt === "epub"
                        ? "This book has no EPUB copy on the Internet Archive."
                        : "This book has no PDF copy on the Internet Archive.")
                }
                afile = chosenCand.entry
            }
            if (afile.error) return failed(String(afile.error))
            var aName = String(afile.filename || (String(aentry.title || aid) + " - " + aid + "." + chosenFmt))
            var aStaged = TestFileBytes.stageDest(aName)
            if (!aStaged || aStaged.charAt(0) !== "/") return failed("Could not prepare a staging file.")
            if (typeof afile.base64 === "string") {
                if (!(TestFileBytes.writeBase64Piece(aStaged, 0, afile.base64) > 0))
                    return failed("Could not write the downloaded file.")
            } else if (afile.path) {
                if (!TestFileBytes.copyFile(afile.path, aStaged))
                    return failed("Could not stage test Internet Archive file.")
            } else {
                return failed("No test file configured for " + aid + " " + chosenFmt)
            }
            var aSize = TestFileBytes.fileSize(aStaged)
            var aSha = afile.sha256 ? String(afile.sha256).toLowerCase() : TestFileBytes.sha256File(aStaged)
            return ok({
                path: aStaged,
                size: aSize,
                bytes: aSize,
                sha256: aSha,
                filename: aName,
                contentType: chosenFmt === "pdf" ? "application/pdf" : "application/epub+zip",
                source: "Internet Archive",
                id: aid,
                format: chosenFmt
            })
        }
        if (method === "iaCover") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            if (!Catalog.isArchiveId(String(args[0] || ""))) return failed("That is not a valid Internet Archive identifier.")
            if (!fake.iaCoverBase64) return failed("The Internet Archive sent no cover picture.")
            return ok({ dataUrl: "data:image/jpeg;base64," + fake.iaCoverBase64 })
        }
        // this computer's blockchain node: none is set up here
        if (method === "nodeFiles") return failed("No node is set up on this machine.")
        if (method === "nodeLog") {
            if (wrong(method, args, ["number"])) return failed("bad arguments")
            return failed("The node has written no log yet.")
        }
        network.mistake("parallel_shelf_core has no method " + method)
        return failed("no such method")
    }

    // ---- Logos Storage ----------------------------------------------------

    function storage(method, args, events) {
        if (method === "isRunning") {
            if (wrong(method, args, [])) return false
            return storageRunning
        }
        if (method === "debug") {
            if (wrong(method, args, [])) return failed("bad arguments")
            return ok(JSON.stringify({ id: "16Uiu2HAmTest", addrs: [], mixPubKey: mixnetOff ? null : "02ab" }))
        }
        if (method === "loadConfigOrDefault") {
            if (wrong(method, args, [])) return failed("bad arguments")
            return ok('{"network":"logos.test","config-version":6}')
        }
        if (method === "init") {
            if (wrong(method, args, ["string"])) return false
            try {
                JSON.parse(args[0])
            } catch (e) {
                network.mistake("init needs JSON, got " + args[0])
                return false
            }
            if (storageCreated) {
                return false
            }
            storageCreated = true
            return true
        }
        if (method === "start") {
            if (wrong(method, args, [])) return false
            if (!storageCreated) {
                network.mistake("start before init")
                return false
            }
            events.push(function () {
                storageRunning = true
                if (fake.storageStartEvent)
                    storageEvent("storageStart", { success: true, message: "" })
            })
            return true
        }

        if (!storageRunning) {
            network.mistake(method + " before the node is running")
            return failed("node is not running")
        }
        if (method === "uploadUrl") {
            if (fake.failNextUploadUrls > 0) {
                fake.failNextUploadUrls--
                return failed("timeout")
            }
            return uploadUrl(method, args, events)
        }
        if (method === "manifests") {
            if (wrong(method, args, [])) return failed("bad arguments")
            return ok(JSON.stringify(listedManifests()))
        }
        if (method === "uploadInit") {
            if (wrong(method, args, ["string", "number", "boolean"])) return failed("bad arguments")
            var opened = "session-" + (++sessions)
            uploads[opened] = ""
            return ok(opened)
        }
        if (method === "uploadChunk") return uploadChunk(method, args, events)
        if (method === "uploadFinalize") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            if (uploads[args[0]] === undefined) return failed("no such session")
            var cid = network.put(uploads[args[0]])
            uploads = Catalog.without(uploads, args[0])
            return ok(cid)
        }
        if (method === "uploadCancel" || method === "downloadCancel") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            cancelled[args[0]] = true
            return ok()
        }
        if (method === "exists") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            if (fake.contextAlreadyInitialized) return failed("Context already initialized")
            if (fake.existsError) return failed(fake.existsError)
            if (!fake.existsAnswers) return ok(false)
            return ok(network.files[args[0]] !== undefined)
        }
        if (method === "downloadManifest") {
            if (wrong(method, args, ["string", "boolean", "boolean"])) return failed("bad arguments")
            if (fake.contextAlreadyInitialized) return failed("Context already initialized")
            if (fake.timeoutDownloadManifest) return failed("timeout")
            if (fake.hangDownloadManifest) return ok()
            if (args[1] && fake.routesLost > 0) {
                fake.routesLost--
                events.push(function () {
                    storageEvent("storageDownloadManifestDone", { success: false, cid: args[0], error: "All Mix lookup proxies failed" })
                })
                return ok()
            }
            if (args[1]) routesFound[args[0]] = network.files[args[0]] !== undefined
            return downloadManifest(args[0], events)
        }
        if (method === "downloadChunks") {
            if (wrong(method, args, ["string", "boolean", "number", "boolean", "boolean"])) return failed("bad arguments")
            if (args[4]) advertised[args[0]] = true
            if (fake.contextAlreadyInitialized) {
                downloadChunks(args[0], args[2], events, args[1])
                return failed("Context already initialized")
            }
            return downloadChunks(args[0], args[2], events, args[1])
        }
        if (method === "downloadToUrl") {
            if (wrong(method, args, ["string", "string", "boolean", "number", "boolean", "boolean"]))
                return failed("bad arguments")
            if (args[5]) advertised[args[0]] = true
            if (args[4] && !routesFound[args[0]]) return failed("Failed to start download.")
            return downloadToUrl(args[0], args[1], events)
        }
        if (method === "fetch") {
            if (wrong(method, args, ["string", "boolean", "boolean"])) return failed("bad arguments")
            if (network.files[args[0]] === undefined) return failed("manifest not found")
            if (args[2]) advertised[args[0]] = true
            return ok()
        }
        if (method === "getAdvertise") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            return ok(!!advertised[args[0]])
        }
        if (method === "setAdvertise") {
            if (wrong(method, args, ["string", "boolean"])) return failed("bad arguments")
            advertised[args[0]] = args[1]
            return ok()
        }
        if (method === "remove") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            var rcid = args[0]
            advertised[rcid] = false
            if (!fake.failRemoveDone && network && network.files)
                network.files = Catalog.without(network.files, rcid)
            if (!fake.hangRemoveDone) {
                events.push(function () {
                    storageEvent("storageRemoveDone", {
                        success: !fake.failRemoveDone,
                        cid: rcid,
                        error: fake.failRemoveDone ? "remove failed" : ""
                    })
                })
            }
            return ok()
        }
        network.mistake("storage_module has no method " + method)
        return failed("no such method")
    }

    function listedManifests() {
        var list = []
        var cid
        for (cid in network.files) {
            list.push({ cid: cid, datasetSize: network.files[cid].length, filename: network.names[cid] || "" })
        }
        return list
    }

    function uploadUrl(method, args, events) {
        if (wrong(method, args, ["string", "number", "boolean"])) return failed("bad arguments")
        var path = args[0]
        if (path.charAt(0) !== "/") {
            network.mistake("uploadUrl needs an absolute path, got " + path)
            return failed("not an absolute path")
        }
        // Muster uploadUrl of a path Storage can QFile-open. Prefer the
        // work-dir copy; when core cannot copy ~/Downloads, the original
        // path is handed to Storage the same way muster_module opens src.
        var n = TestFileBytes.fileSize(path)
        var bytes = n > 0 ? TestFileBytes.readPiece(path, 0, n) : ""
        // Real Storage reads with QFile. Fall back to file:// XHR in tests.
        if (!bytes || !bytes.length) bytes = Bytes.readFile(path)
        if (bytes === null) bytes = "file-at:" + path
        if (bytes && bytes.length && !fake.firstFileChunk)
            fake.firstFileChunk = bytes.substring(0, 5)

        var session = "session-" + (++sessions)
        var cid = network.put(bytes, path.substring(path.lastIndexOf("/") + 1))
        if (args[2]) advertised[cid] = true
        if (fake.uploadEvents) {
            var half = Math.floor(bytes.length / 2)
            events.push(function () {
                storageEvent("storageUploadProgress",
                             { success: true, sessionId: session, bytes: half, total: bytes.length })
            })
            events.push(function () {
                storageEvent("storageUploadProgress",
                             { success: true, sessionId: session, bytes: bytes.length - half, total: bytes.length })
            })
        }
        // Muster waits on storageUploadDone for the CID. Real Storage always
        // emits it, even when Basecamp drops progress events.
        if (!fake.hangUploadDone) {
            var doneStep = function () {
                if (cancelled[session]) return
                storageEvent("storageUploadDone", { success: true, sessionId: session, cid: cid })
            }
            if (fake.holdUploadDone)
                heldUploadDoneSteps = heldUploadDoneSteps.concat([doneStep])
            else
                events.push(doneStep)
        }
        return ok(session)
    }

    function uploadChunk(method, args, events) {
        if (wrong(method, args, ["string", "string"])) return failed("bad arguments")
        var session = args[0]
        if (uploads[session] === undefined) return failed("no such session")
        // The real module takes the chunk as raw bytes (NimFfiBytes from
        // data/size). The view sends one character per byte. A 512 KiB
        // piece is what stuck Share on a 2 MB PDF (QML IPC of that size).
        if (args[1] && args[1].length > 70000)
            network.mistake("uploadChunk piece is " + args[1].length + " bytes; keep pieces small")
        uploads[session] += args[1]
        var sent = uploads[session].length
        events.push(function () {
            storageEvent("storageUploadProgress", { success: true, sessionId: session, bytes: sent, total: sent })
        })
        return ok()
    }

    function downloadChunks(cid, chunkSize, events, local) {
        downloads++
        var bytes = network.files[cid]
        cancelled[cid] = false
        if (fake.localChunksMiss && local === true) {
            events.push(function () {
                storageEvent("storageDownloadDone",
                             { success: false, sessionId: cid, error: "not found on the network" })
            })
            return ok(cid)
        }
        if (bytes === undefined) {
            events.push(function () {
                storageEvent("storageDownloadDone", { success: false, sessionId: cid, error: "not found on the network" })
            })
            return ok(cid)
        }
        if (fake.downloadEmptyDone) {
            events.push(function () {
                storageEvent("storageDownloadDone", { success: true, sessionId: cid })
            })
            return ok(cid)
        }
        if (fake.downloadDoneBeforeChunks) {
            events.push(function () {
                if (!cancelled[cid])
                    storageEvent("storageDownloadDone", { success: true, sessionId: cid })
            })
        }
        var at
        for (at = 0; at < bytes.length; at += chunkSize) events.push(chunkEvent(cid, bytes.substring(at, at + chunkSize)))
        if (fake.downloadEvents && !fake.downloadDoneBeforeChunks) {
            events.push(function () {
                if (!cancelled[cid]) storageEvent("storageDownloadDone", { success: true, sessionId: cid })
            })
        }
        return ok(cid)
    }

    function chunkEvent(cid, bytes) {
        return function () {
            if (!cancelled[cid])
                storageEvent("storageDownloadProgress", { success: true, sessionId: cid, chunk: Bytes.base64(bytes) })
        }
    }

    function downloadManifest(cid, events) {
        var bytes = network.files[cid]
        if (!fake.downloadEvents) return bytes === undefined ? failed("not found on the network") : ok()
        events.push(function () {
            if (bytes === undefined) {
                storageEvent("storageDownloadManifestDone",
                             { success: false, cid: cid, error: "not found on the network" })
                return
            }
            storageEvent("storageDownloadManifestDone", {
                success: true,
                cid: cid,
                manifest: { datasetSize: bytes.length, blockSize: 65536, filename: "", mimetype: "" }
            })
        })
        return ok()
    }

    Timer {
        id: partSoon
        property var rest: null
        interval: 600
        onTriggered: rest()
    }

    function downloadToUrl(cid, path, events) {
        var bytes = network.files[cid]
        cancelled[cid] = false
        if (path.charAt(0) !== "/") {
            network.mistake("downloadToUrl needs an absolute path, got " + path)
            return failed("not an absolute path")
        }
        if (/^\/(private\/)?tmp\/parallel-shelf-[^/]+$/.test(path)
                || path.indexOf("/var/tmp/") === 0
                || path.indexOf("/private/var/tmp/") === 0
                || path.indexOf("/tmp/parallel-shelf/") === 0
                || path.indexOf("/private/tmp/parallel-shelf/") === 0) {
            network.mistake("downloadToUrl dest is a global tmp path Storage cannot write on Mac")
            return failed("cannot write path")
        }
        if (fake.hangDownloadToUrl) {
            fake.lastDownloadToUrlDest = path
            return ok(cid)
        }
        fake.lastDownloadToUrlDest = path
        if (bytes === undefined) return failed("manifest not found")
        if (fake.downloadEmptyDone) {
            events.push(function () {
                if (!cancelled[cid])
                    storageEvent("storageDownloadDone", { success: true, sessionId: cid })
            })
            return ok(cid)
        }
        if (fake.contextAlreadyInitialized) {
            TestFileBytes.writePiece(path, 0, bytes)
            return failed("Context already initialized")
        }
        if (fake.firstDownloadError) {
            var err = fake.firstDownloadError
            fake.firstDownloadError = ""
            return failed(err)
        }
        if (!fake.downloadEvents) {
            events.push(function () { TestFileBytes.writePiece(path, 0, bytes) })
            return ok(cid)
        }
        var half = Math.floor(bytes.length / 2)
        events.push(function () {
            storageEvent("storageDownloadProgress",
                         { success: true, sessionId: cid, bytes: half, total: bytes.length })
        })
        var third = Math.floor(bytes.length / 3)
        var written = bytes
        if (fake.downloadsLosingPieces > 0) {
            fake.downloadsLosingPieces--
            written = bytes.slice(0, third) + bytes.slice(2 * third)
        }
        if (fake.downloadInParts) {
            events.push(function () {
                TestFileBytes.writePiece(path, 0, bytes.slice(0, third))
                partSoon.rest = function () {
                    TestFileBytes.writePiece(path, third, bytes.slice(third))
                    storageEvent("storageDownloadDone", { success: true, sessionId: cid })
                }
                partSoon.start()
            })
            return ok(cid)
        }
        events.push(function () {
            TestFileBytes.writePiece(path, 0, written)
            if (cancelled[cid]) return
            storageEvent("storageDownloadProgress",
                         { success: true, sessionId: cid, bytes: bytes.length - half, total: bytes.length })
            storageEvent("storageDownloadDone", { success: true, sessionId: cid })
        })
        return ok(cid)
    }

    // ---- Logos Delivery ---------------------------------------------------

    function delivery(method, args, events) {
        if (method === "createNode") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            try {
                JSON.parse(args[0])
            } catch (e) {
                network.mistake("createNode needs JSON, got " + args[0])
                return failed("bad config")
            }
            createNodeArgs = createNodeArgs.concat([JSON.parse(args[0])])
            if (nodeMadeByAnother) return failed("Context already initialized")
            return ok()
        }
        if (method === "start") {
            if (wrong(method, args, [])) return failed("bad arguments")
            deliveryRunning = true
            events.push(function () {
                emit("delivery_module", "nodeStarted", [true, ""])
            })
            return ok()
        }
        // Optional status probes on a real Delivery node. Stub them so tests
        // do not treat inspect/poll as contract mistakes. After start, report
        // Connected so late joiners can read Store history.
        if (method === "getConnectionStatus") {
            if (!deliveryRunning)
                return failed("node is not started")
            return ok(connectionStatus)
        }
        if (method === "getNodeInfo")
            return ok(args[0] === "ENR" ? nodeEnr : "")
        // The settings createNode knows, not the ones this node runs with.
        if (method === "getAvailableConfigs")
            return ok([{ name: "preset", description: "logos.test, logos.dev or twn" }])

        if (!deliveryRunning) {
            network.mistake(method + " before Delivery is started")
            return failed("node is not started")
        }
        if (method === "subscribe") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            topics = topics.concat([args[0]])
            if (network.subscribers.indexOf(fake) < 0) network.subscribers = network.subscribers.concat([fake])
            return ok()
        }
        if (method === "send") {
            if (wrong(method, args, ["string", "string"])) return failed("bad arguments")
            if (fake.sendFails) return failed("not connected")
            if (sendsLost) {
                var lost = "0xlost" + (++lostSends)
                events.push(function () { emit("delivery_module", "messageError", [lost, "NotPropagated", "Unable to send within the delivery window"]) })
                return ok(lost)
            }
            var msgHash = network.send(fake, args[0], args[1])
            return ok(msgHash || "")
        }
        if (method === "storeQuery") {
            if (wrong(method, args, ["string", "string", "number"])) return failed("bad arguments")
            var peer = String(args[1] || "")
            if (!peer) {
                network.mistake("storeQuery empty peer")
                return failed("no peer address given")
            }
            network.storeQueryPeers = (network.storeQueryPeers || []).concat([peer])
            if (network.storeDialFail && peer.indexOf(network.storeDialFail) >= 0)
                return failed("PEER_DIAL_FAILURE")
            return ok(JSON.stringify({ messages: storedMessages(JSON.parse(args[0])) }))
        }
        network.mistake("delivery_module has no method " + method)
        return failed("no such method")
    }

    function storedMessages(query) {
        network.historyReads++
        var found = []
        var i
        for (i = 0; i < network.history.length; i++) {
            var message = network.history[i]
            if (query.contentTopics.indexOf(message.topic) < 0) continue
            found.push({
                messageHash: message.hash,
                message: { contentTopic: message.topic, payload: Bytes.base64(Bytes.utf8(message.body)) }
            })
        }
        return found
    }

    // Called by the network when someone else sends a message.
    function receive(message) {
        if (topics.indexOf(message.topic) < 0) return
        var body = base64Messages ? Bytes.base64(Bytes.utf8(message.body)) : message.body
        pending = pending.concat([function () {
            emit("delivery_module", "messageReceived", [message.hash, message.topic, body, "relay"])
        }])
    }

    // ---- Names (LNS) & LNS Browser Core -----------------------------------

    function defaultLnsRecord(name) {
        if (name === "farewell-to-westphalia-foss-ed") {
            return {
                name: name,
                display: name,
                owner_tag: "01",
                expires: null,
                never: true,
                lapsed: false,
                deposit: "1000",
                account: "00",
                npk: "00",
                vpk: "00",
                forward: null,
                texts: { cid: fake.defaultPdfChainCid }
            }
        }
        if (name === "pride-and-prejudice-epub") {
            return {
                name: name,
                display: name,
                owner_tag: "02",
                expires: null,
                never: true,
                lapsed: false,
                deposit: "1000",
                account: "00",
                npk: "00",
                vpk: "00",
                forward: null,
                texts: { cid: fake.defaultEpubChainCid }
            }
        }
        return null
    }

    function defaultLezBlob(cid) {
        if (cid === fake.defaultPdfChainCid) {
            return {
                path: "/tmp/parallel-shelf-tests/farewell-to-westphalia-foss-edition.pdf",
                content_type: "application/pdf",
                filename: "farewell-to-westphalia-foss-edition.pdf",
                source: "LEZ"
            }
        }
        if (cid === fake.defaultEpubChainCid) {
            return {
                path: "/tmp/parallel-shelf-tests/pride-and-prejudice-pg1342-noimages.epub",
                content_type: "application/epub+zip",
                filename: "pride-and-prejudice-pg1342-noimages.epub",
                source: "LEZ"
            }
        }
        return null
    }

    function namesModule(method, args) {
        if (method === "resolve") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            var qname = String(args[0] || "")
            var rec = Object.prototype.hasOwnProperty.call(fake.lnsRecords || {}, qname)
                ? fake.lnsRecords[qname]
                : defaultLnsRecord(qname)
            return ok(JSON.stringify(rec === undefined ? null : rec))
        }
        network.mistake("names has no method " + method)
        return failed("no such method")
    }

    function lnsBrowserCore(method, args) {
        if (method === "shelf_inbox_take") {
            if (wrong(method, args, [])) return failed("bad arguments")
            return ok(JSON.stringify({ empty: true }))
        }
        network.mistake("lns_browser_core has no method " + method)
        return failed("no such method")
    }
}

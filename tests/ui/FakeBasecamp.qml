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
    property bool namesInstalled: true
    property bool lnsBrowserCoreInstalled: true
    property var lnsRecords: ({})                   // optional test map: name -> resolve object or null
    property var lezBlobs: ({})                     // optional test map: cid -> { path?, base64?, sha256?, contentType?, content_type?, filename, source?, error? }
    property bool hangDownloadToUrl: false          // downloadToUrl returns ok but never sends progress/done
    property string lastDownloadToUrlDest: ""       // dest path of the most recent downloadToUrl call
    property bool holdChainCalls: false             // hold names.resolve / fetchLezToDir until flushChainCalls()
    property var heldChainSteps: []
    readonly property string defaultPdfChainCid: "zz3MgqSM57Y167qWgdmpmtomg2zAiBd3uhVXBfaiUNC3NKHyZLjC2"
    readonly property string defaultEpubChainCid: Catalog.cidFromLezChunkHash("cb0d439ee71c4a14f18249759ad5bf1f753b201a298ccb0b10b53536bf5818b6")
    property bool resultBeforeAnswer: false   // events overtake the answer to the call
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
    property var holdMap: ({})                      // core cid → holdPath, next to the hold
    property var sourceMap: ({})                    // core cid → Choose-file path
    property bool readPieceFails: false             // disk readPiece fails; Open must not hang
    property bool stageShareFails: false            // Mac: core cannot copy ~/Downloads
    property bool hangRenderPage: false             // Mac 0.41.0: renderPage never returns
    property bool holdRenderPage: false             // hold renderPage until flushRenderPage()
    property var heldRenderSteps: []
    property string renderPageError: ""             // force renderPage error reply
    property bool hangUploadDone: false             // uploadUrl opens session, storageUploadDone never arrives
    property bool holdUploadDone: false             // hold storageUploadDone until flushUploadDone()
    property var heldUploadDoneSteps: []
    property bool hangCatalogInit: false            // catalog uploadInit never replies
    property bool hangRemoveDone: false             // remove() never emits storageRemoveDone
    property bool failRemoveDone: false             // remove() emits storageRemoveDone { success: false }
    property bool holdFileMeta: false               // hold fileMeta replies until flushFileMeta()
    property var heldFileMetaSteps: []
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

    function flushRenderPage() {
        var queued = heldRenderSteps
        heldRenderSteps = []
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

    function callModuleAsync(module, method, args, callback, timeoutMs) {
        calls = calls.concat([{ module: module, method: method, args: args }])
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
        if (module === "parallel_shelf_core" && method === "fileMeta" && fake.holdFileMeta) {
            heldFileMetaSteps = heldFileMetaSteps.concat([function () {
                var ans = shelfCore(method, args)
                callback(JSON.stringify(ans))
            }])
            return
        }
        var isRender = (module === "parallel_shelf_core"
                        && (method === "renderPage" || method === "renderPageDataUrl"))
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
        if (method === "snapshot") return ok('{"version":"0.2.0"}')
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
                var cur = String(fake.held[dest] || "")
                if (at === 0) cur = chunk
                else cur = cur.substring(0, at) + chunk
                fake.held[dest] = cur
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
            if (fake.readPieceFails)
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
            delete fake.holdMap[fcid]
            delete fake.sourceMap[fcid]
            delete fake.held["memory:" + fcid]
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
        network.mistake("parallel_shelf_core has no method " + method)
        return failed("no such method")
    }

    // ---- Logos Storage ----------------------------------------------------

    function storage(method, args, events) {
        if (method === "isRunning") {
            if (wrong(method, args, [])) return false
            return storageRunning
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
        if (method === "uploadUrl") return uploadUrl(method, args, events)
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
            delete uploads[args[0]]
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
            delete advertised[rcid]
            if (!fake.failRemoveDone && network && network.files)
                delete network.files[rcid]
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
            list.push({ cid: cid, datasetSize: network.files[cid].length })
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
        var cid = network.put(bytes)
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
        delete cancelled[cid]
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

    function downloadToUrl(cid, path, events) {
        var bytes = network.files[cid]
        delete cancelled[cid]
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
        events.push(function () {
            TestFileBytes.writePiece(path, 0, bytes)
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
        // 0.3.6 reconnect probes these before and after start.
        if (method === "getConnectionStatus") {
            if (wrong(method, args, [])) return failed("bad arguments")
            return ok(deliveryRunning ? "Connected" : "")
        }
        if (method === "getNodeInfo") {
            if (wrong(method, args, ["string"])) return failed("bad arguments")
            var field = String(args[0] || "")
            if (field === "Version") return ok("0.4.0-test")
            if (field === "PeerId") return ok("16Uiu2TestPeerId")
            return ok("")
        }
        if (method === "rlnState") {
            if (wrong(method, args, [])) return failed("bad arguments")
            return ok("")
        }
        if (method === "getAvailableConfigs") {
            if (wrong(method, args, [])) return failed("bad arguments")
            return ok("[]")
        }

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
            var msgHash = network.send(fake, args[0], args[1])
            return ok(msgHash || "")
        }
        if (method === "storeQuery") {
            if (wrong(method, args, ["string", "string", "number"])) return failed("bad arguments")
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

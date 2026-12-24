import QtQuick 2.15
import Qt.labs.folderlistmodel 2.15
import QtCore
import "catalog.js" as Catalog

// Sizes from FolderListModel (the view can list ~/Downloads). Share copies
// into AppData then uploadUrl; if that copy fails, uploadUrl of the original
// Choose path. The view keeps those bytes in lastShare (this QML process).
// Open rasterizes in core and QFile-writes the PNG to PdfPages.pathFor
// (the Loader document Image actually uses) as "page-<cid>-N.png". Never a
// QML XHR PUT, never file://, never data:, never a guessed host qml
// path, never ~/Downloads. Download copies lastShare.
// Core hold/source maps are fallback only; Mac core and view do not share
// a QHash across the Open click.
Item {
    id: files
    objectName: "shelfFileBytes"
    visible: false

    property var caller: null
    readonly property var nativeImpl: null
    property var sizes: ({})
    property var pending: null
    property string listDir: ""
    property int paintGen: 0
    property bool hideViewDir: false
    property bool ignoreStandardPaths: false
    property bool sandboxMode: false
    property bool _legacyViewWriteSent: false
    property var renderInFlight: ({})

    // One timer for every render's time limit. Each render used to make
    // (Qt.createQmlObject) and destroy a Timer of its own.
    Timer {
        id: renderDeadlines
        interval: 200
        repeat: true
        onTriggered: files.expireRenders()
    }

    property var watchedRenders: []
    function watchRender(entry, timeoutMs, onTimeout) {
        entry.deadline = Date.now() + Math.max(1, Number(timeoutMs) || 1)
        entry.onTimeout = onTimeout
        files.watchedRenders.push(entry)
        if (!renderDeadlines.running)
            renderDeadlines.start()
    }

    function expireRenders() {
        var now = Date.now()
        var due = []
        var still = []
        var i
        for (i = 0; i < files.watchedRenders.length; i++) {
            var e = files.watchedRenders[i]
            if (!e || e.done || !e.deadline) continue        // settled: forget it
            if (e.deadline <= now) due.push(e)
            else still.push(e)
        }
        files.watchedRenders = still
        for (i = 0; i < due.length; i++) {
            var cb = due[i].onTimeout
            due[i].deadline = 0
            due[i].onTimeout = null
            if (typeof cb === "function") {
                try { cb() } catch (err) {}
            }
        }
        // A time-limit callback may have started another render.
        if (!files.watchedRenders.length)
            renderDeadlines.stop()
    }

    property int renderTimeoutMs: 30000
    property string paintPdfCid: ""
    property int scanTimeoutMs: 5000
    property string coreDataDir: ""

    onSandboxModeChanged: {
        if (sandboxMode)
            files._legacyViewWriteSent = false
    }

    signal pageRendered(string cid, int page, string rel)

    function _rawViewDir() {
        var p = Catalog.pathOf(Qt.resolvedUrl("PdfPages.qml"))
        if (p) p = Catalog.folderOf(p) || String(p).replace(/\/+$/, "")
        if (p && p.charAt(0) === "/" && p.indexOf(".qml") < 0)
            return p.replace(/\/+$/, "")
        return ""
    }

    // Single write guard shared by every QML write.
    function isForbiddenWritePath(path) {
        return Catalog.isForbiddenWritePath(path, files._rawViewDir())
    }

    function rememberCoreDataDir(path, isDir) {
        var clean = Catalog.pathOf(path).replace(/\/+$/, "")
        var dir = Catalog.dataDirOf(isDir ? clean : (Catalog.folderOf(clean) || clean))
        if (!dir || dir.charAt(0) !== "/" || Catalog.isGlobalTmp(dir)
                || files.isForbiddenWritePath(dir))
            return
        files.coreDataDir = dir
    }

    function ensureLegacyViewWrite() {
        if (files.sandboxMode || files._legacyViewWriteSent)
            return
        if (typeof files.caller !== "function")
            return
        files._legacyViewWriteSent = true
        files.caller("parallel_shelf_core", "setLegacyViewWrite", [true], function () {}, 8000)
    }

    function coreFileSize(path, done, timeoutMs) {
        if (typeof done !== "function") return
        path = Catalog.pathOf(path)
        if (!path || typeof files.caller !== "function") {
            done({ ok: false, value: -1, error: "" })
            return
        }
        var ms = timeoutMs || 8000
        function ask(attempt) {
            files.caller("parallel_shelf_core", "fileSize", [path], function (r) {
                if (!(r && r.ok) && attempt === 0 && Catalog.isTimeoutError(r && r.error)) {
                    ask(1)
                    return
                }
                done(r)
            }, ms)
        }
        ask(0)
    }

    function fileSize(path) {
        path = Catalog.pathOf(path)
        if (files.sizes[path] > 0) return files.sizes[path]
        return -1
    }

    function forgetSize(path) {
        path = Catalog.pathOf(path)
        if (!path || !files.sizes || files.sizes[path] === undefined) return
        var next = {}
        var k
        for (k in files.sizes) {
            if (k !== path) next[k] = files.sizes[k]
        }
        files.sizes = next
    }

    // Uncached live file size from core, used while polling an in-flight
    // downloadToUrl so a growing file on disk is never masked by a stale
    // partial size cached earlier in files.sizes.
    function liveFileSize(path, done) {
        if (typeof done !== "function") return
        path = Catalog.pathOf(path)
        if (!path || path.charAt(0) !== "/") {
            done(-1)
            return
        }
        if (typeof files.caller !== "function") {
            done(files.fileSize(path))
            return
        }
        files.coreFileSize(path, function (r) {
            if (Catalog.alreadyInitialized(r && r.error)) {
                done(files.fileSize(path) > 0 ? files.fileSize(path) : -1)
                return
            }
            var got = Number(r && r.ok ? r.value : -1)
            if (got > 0) {
                files.remember(path, got)
                done(got)
                return
            }
            done(0)
        }, 8000)
    }

    function fetchDest(id, ext, done) {
        if (typeof done !== "function") return
        if (typeof files.caller !== "function") {
            done("")
            return
        }
        files.caller("parallel_shelf_core", "fetchDest",
                     [String(id || ""), String(ext || "")], function (r) {
            var p = Catalog.pathOf(r && r.value)
            if (r && r.ok && p && p.charAt(0) === "/" && !Catalog.isGlobalTmp(p)
                    && !files.isForbiddenWritePath(p)) {
                files.rememberCoreDataDir(p)
                done(p)
                return
            }
            done("")
        }, 15000)
    }

    function downloadDest(filename, done) {
        if (typeof done !== "function") return
        if (typeof files.caller !== "function") {
            done("")
            return
        }
        files.caller("parallel_shelf_core", "downloadDest",
                     [String(filename || "")], function (r) {
            var p = Catalog.pathOf(r && r.value)
            if (r && r.ok && p && p.charAt(0) === "/" && !files.isForbiddenWritePath(p)) {
                done(p)
                return
            }
            done("")
        }, 15000)
    }

    function ensureDir(path, done) {
        path = Catalog.pathOf(path)
        var dir = Catalog.folderOf(path)
        if (!dir) dir = path
        if (!dir || files.isForbiddenWritePath(dir) || (path && files.isForbiddenWritePath(path))) {
            if (typeof done === "function") done("")
            return
        }
        function finish(got) {
            var out = got || dir || ""
            if (String(out).charAt(0) !== "/" || files.isForbiddenWritePath(out)) out = ""
            if (out) files.rememberCoreDataDir(out, true)
            if (typeof done === "function") done(out)
        }
        if (typeof files.caller !== "function") {
            finish(dir)
            return
        }
        files.caller("parallel_shelf_core", "mkdir", [dir], function (r) {
            var got = r && r.value ? String(r.value) : ""
            if (got && got.charAt(0) === "/" && !files.isForbiddenWritePath(got)) {
                finish(got)
                return
            }
            files.caller("parallel_shelf_core", "writePiece", [path, 0, ""], function () {
                finish(dir)
            }, 15000)
        }, 15000)
    }

    function writePiece(path, offset, piece, done) {
        var memory = String(path || "").indexOf("memory:") === 0
        path = Catalog.pathOf(path)
        if (!memory && files.isForbiddenWritePath(path)) {
            if (typeof done === "function") done(false)
            return
        }
        if (typeof files.caller !== "function") {
            if (typeof done === "function") done(false)
            return
        }
        files.caller("parallel_shelf_core", "writePiece", [path, offset, piece || ""], function (r) {
            if (r && r.ok && String(piece || "").length) {
                var n = Number(r.value)
                files.remember(path, n > 0 ? n : offset + String(piece).length)
            }
            if (typeof done === "function") done(!!(r && r.ok))
        }, 60000)
    }

    function cacheRoot() {
        return files.holdRoot()
    }

    function tryLocation(loc) {
        if (files.ignoreStandardPaths)
            return ""
        var root = ""
        try {
            root = Catalog.pathOf(StandardPaths.writableLocation(loc)).replace(/\/+$/, "")
        } catch (e) {
            root = ""
        }
        if (root && root.charAt(0) === "/" && !Catalog.isGlobalTmp(root)
                && !files.isForbiddenWritePath(root))
            return root
        return ""
    }

    // AppData first: Mac Cache is wiped across Basecamp restarts. The hold
    // is a real file core writeAll wrote. Core remembers cid → holdPath
    // next to that file; QML Settings does not store the path.
    // When StandardPaths gives nothing, use core's module_data folder, never
    // anything derived from the QML file's location.
    function holdRoot() {
        var keys = []
        try { keys.push(StandardPaths.AppDataLocation) } catch (e) {}
        try { keys.push(StandardPaths.AppLocalDataLocation) } catch (e2) {}
        try { keys.push(StandardPaths.GenericDataLocation) } catch (e3) {}
        try { keys.push(StandardPaths.CacheLocation) } catch (e4) {}
        try { keys.push(StandardPaths.HomeLocation) } catch (e5) {}
        var i
        var root
        for (i = 0; i < keys.length; i++) {
            root = files.tryLocation(keys[i])
            if (root) return root
        }
        if (files.coreDataDir && !Catalog.isGlobalTmp(files.coreDataDir)
                && !files.isForbiddenWritePath(files.coreDataDir))
            return files.coreDataDir
        return ""
    }

    function holdPath(cid) {
        return Catalog.holdFile(cid, files.holdRoot())
    }

    // Core fileSize only. A missing path must not FolderListModel-scan the
    // parent directory — that hang left Open on Opening… on the Mac.
    function probe(path, done) {
        if (typeof done !== "function") return
        path = Catalog.pathOf(path)
        if (!path || path.charAt(0) !== "/") {
            done(-1)
            return
        }
        var known = files.fileSize(path)
        if (known > 0) {
            done(known)
            return
        }
        if (typeof files.caller !== "function") {
            done(-1)
            return
        }
        files.coreFileSize(path, function (r) {
            if (Catalog.alreadyInitialized(r && r.error)) {
                done(files.fileSize(path) > 0 ? files.fileSize(path) : -1)
                return
            }
            var got = Number(r && r.ok ? r.value : -1)
            if (got > 0) {
                files.remember(path, got)
                done(got)
                return
            }
            done(-1)
        }, 8000)
    }

    function holdRead(path, offset, size, key, done) {
        path = Catalog.pathOf(path)
        if (typeof done !== "function") return
        if (typeof files.caller !== "function") {
            done("")
            return
        }
        files.caller("parallel_shelf_core", "holdRead",
                     [path, offset, size, String(key || "")], function (r) {
            var ok = r && r.ok && r.value !== undefined && r.value !== null
            if (!ok && key)
                files.discardPending(key)
            done(ok ? String(r.value) : "")
        }, 60000)
    }

    // Frees what the core holds in RAM under `key` (a Share's pending
    // buffer, or memory:<key>). Call it on every cancel and error.
    function discardPending(key, done) {
        key = String(key || "")
        if (!key || typeof files.caller !== "function") {
            if (typeof done === "function") done(0)
            return
        }
        files.caller("parallel_shelf_core", "discardPending", [key], function (r) {
            if (typeof done === "function") done(Number(r && r.ok ? r.value : 0) || 0)
        }, 15000)
    }

    function keepHold(key, cid, done) {
        function fail() {
            if (typeof done === "function") done(false, "")
        }
        cid = Catalog.cleanText(cid, 200)
        key = String(key || "")
        if (!cid || !key || typeof files.caller !== "function") {
            fail()
            return
        }
        files.caller("parallel_shelf_core", "keepHold", [key, cid], function (r) {
            var path = Catalog.pathOf(r && r.value)
            if (!(r && r.ok && path && path.charAt(0) === "/" && !Catalog.isGlobalTmp(path)
                    && !files.isForbiddenWritePath(path))) {
                fail()
                return
            }
            files.rememberCoreDataDir(path)
            files.coreFileSize(path, function (sz) {
                var n = Number(sz && sz.ok ? sz.value : 0)
                if (n > 0) files.remember(path, n)
                if (typeof done === "function") done(true, path)
            }, 8000)
        }, 60000)
    }

    // Muster sealFile: 64 KiB copy of the Choose file into AppData, a path
    // Storage can QFile-open. Dest under ~/Downloads is refused; src may be.
    function stageShare(path, done) {
        function fail() {
            if (typeof done === "function") done("")
        }
        path = Catalog.pathOf(path)
        if (!path || path.charAt(0) !== "/" || typeof files.caller !== "function") {
            fail()
            return
        }
        files.caller("parallel_shelf_core", "stageShare", [path], function (r) {
            var dest = Catalog.pathOf(r && r.value)
            if (!(r && r.ok && dest && dest.charAt(0) === "/" && !Catalog.isGlobalTmp(dest)
                    && dest.indexOf("/Downloads/") < 0 && !files.isForbiddenWritePath(dest))) {
                fail()
                return
            }
            files.rememberCoreDataDir(dest)
            files.coreFileSize(dest, function (sz) {
                var n = Number(sz && sz.ok ? sz.value : 0)
                if (n > 0) files.remember(dest, n)
                if (typeof done === "function") done(n > 0 ? dest : "")
            }, 8000)
        }, 60000)
    }

    function stageDest(filename, done) {
        if (typeof done !== "function") return
        if (typeof files.caller !== "function") {
            done("")
            return
        }
        files.caller("parallel_shelf_core", "stageDest", [String(filename || "")], function (r) {
            var p = Catalog.pathOf(r && r.value)
            if (r && r.ok && p && p.charAt(0) === "/" && !Catalog.isGlobalTmp(p)
                    && p.indexOf("/Downloads/") < 0 && !files.isForbiddenWritePath(p)) {
                files.rememberCoreDataDir(p)
                done(p)
                return
            }
            done("")
        }, 15000)
    }

    function sha256File(path, done) {
        if (typeof done !== "function") return
        path = Catalog.pathOf(path)
        if (!path || path.charAt(0) !== "/" || typeof files.caller !== "function") {
            done("")
            return
        }
        files.caller("parallel_shelf_core", "sha256File", [path], function (r) {
            var hex = (r && r.ok && typeof r.value === "string") ? r.value.toLowerCase() : ""
            done(Catalog.isSha256Hex(hex) ? hex : "")
        }, 30000)
    }

    function commitVerifiedFile(src, dest, expectedSha256, done) {
        if (typeof done !== "function") return
        src = Catalog.pathOf(src)
        dest = Catalog.pathOf(dest)
        if (!src || !dest || src.charAt(0) !== "/" || dest.charAt(0) !== "/"
                || files.isForbiddenWritePath(dest)
                || typeof files.caller !== "function") {
            done("", "Could not verify the file.")
            return
        }
        files.caller("parallel_shelf_core", "commitVerifiedFile",
                     [src, dest, String(expectedSha256 || "")], function (r) {
            var p = Catalog.pathOf(r && r.value)
            if (r && r.ok && p && p.charAt(0) === "/" && !Catalog.isGlobalTmp(p)
                    && !files.isForbiddenWritePath(p)) {
                files.rememberCoreDataDir(p)
                done(p, "")
                return
            }
            done("", (r && r.error) ? String(r.error) : "This file failed its SHA-256 check.")
        }, 30000)
    }

    function rememberSource(cid, path, done) {
        function fail() {
            if (typeof done === "function") done(false, "")
        }
        cid = Catalog.cleanText(cid, 200)
        path = Catalog.pathOf(path)
        if (!cid || typeof files.caller !== "function") {
            fail()
            return
        }
        files.caller("parallel_shelf_core", "rememberSource", [cid, path || ""], function (r) {
            var stored = Catalog.pathOf(r && r.value)
            if (!(r && r.ok)) {
                fail()
                return
            }
            if (typeof done === "function") done(true, stored)
        }, 15000)
    }

    function loadSource(cid, want, done, onProgress) {
        if (typeof done !== "function") return
        cid = Catalog.cleanText(cid, 200)
        if (!cid || typeof files.caller !== "function") {
            done("")
            return
        }
        files.caller("parallel_shelf_core", "readSource", [cid], function (r) {
            var path = Catalog.pathOf(r && r.value)
            if (!path || path.charAt(0) !== "/") {
                done("")
                return
            }
            files.readAll(path, want, onProgress, done)
        })
    }

    function copyFile(src, dest, done) {
        function fail() {
            if (typeof done === "function") done(false)
        }
        src = Catalog.pathOf(src)
        dest = Catalog.pathOf(dest)
        if (!src || !dest || src.charAt(0) !== "/" || dest.charAt(0) !== "/"
                || files.isForbiddenWritePath(dest)
                || typeof files.caller !== "function") {
            fail()
            return
        }
        files.caller("parallel_shelf_core", "copyFile", [src, dest], function (r) {
            if (r && r.ok) {
                files.probe(dest, function (n) {
                    if (n > 0) files.remember(dest, n)
                    if (typeof done === "function") done(true)
                })
                return
            }
            fail()
        }, 60000)
    }

    function bindHold(cid, path, done) {
        function fail() {
            if (typeof done === "function") done(false, "")
        }
        cid = Catalog.cleanText(cid, 200)
        path = Catalog.pathOf(path)
        if (!cid || !path || path.charAt(0) !== "/" || typeof files.caller !== "function") {
            fail()
            return
        }
        if (Catalog.isGlobalTmp(path)) {
            files.readAll(path, 0, function () {}, function (bytes) {
                if (!(bytes && bytes.length)) {
                    fail()
                    return
                }
                files.persistHold(cid, bytes, done)
            })
            return
        }
        files.caller("parallel_shelf_core", "writeHold", [cid, path], function (r) {
            var stored = Catalog.pathOf(r && r.value)
            if (!(r && r.ok && stored && stored.charAt(0) === "/" && !Catalog.isGlobalTmp(stored)
                    && !files.isForbiddenWritePath(stored))) {
                fail()
                return
            }
            files.rememberCoreDataDir(stored)
            files.coreFileSize(stored, function (sz) {
                var n = Number(sz && sz.ok ? sz.value : 0)
                if (n > 0) files.remember(stored, n)
                if (typeof done === "function") done(true, stored)
            }, 8000)
        }, 60000)
    }

    function viewDir() {
        if (files.hideViewDir || files.sandboxMode)
            return ""
        var p = files._rawViewDir()
        if (p && p.charAt(0) === "/" && !Catalog.isGlobalTmp(p)
                && p.indexOf(".qml") < 0)
            return p
        return ""
    }

    function countRel(cid) {
        var key = Catalog.holdName(cid)
        if (!key) return ""
        return "count-" + key + ".png"
    }

    property var countJob: null

    Image {
        id: countMark
        visible: false
        asynchronous: false
        cache: false
        width: 1
        height: 1
        onStatusChanged: files._countReady()
        onSourceSizeChanged: files._countReady()
    }

    function finishCount(n, via) {
        var job = files.countJob
        n = Math.floor(Number(n) || 0)
        if (!job) return
        if (n < 1) {
            console.log("parallel-shelf: pageCount 0 cid=" + job.cid
                        + " via=" + (via || "marker") + " rel=" + job.rel)
            return
        }
        files.countJob = null
        countPoll.stop()
        countMark.source = ""
        console.log("parallel-shelf: pageCount " + n + " cid=" + job.cid
                    + " via=" + (via || "marker") + " rel=" + job.rel)
        if (typeof job.done === "function")
            job.done(n)
    }

    // Dest PDF is already on disk. Count /Type /Page in each readPiece so
    // Open does not wait forever for a sidecar count-<cid>.png and does not
    // concatenate the whole file in QML.
    function countPdfOnDisk(path, done) {
        if (typeof done !== "function") return
        path = Catalog.pathOf(path)
        if (!path || path.charAt(0) !== "/") {
            done(0)
            return
        }
        var known = files.fileSize(path)
        var at = 0
        var pages = 0
        var tail = ""
        var take = Catalog.BLOCK
        var first = true
        function finish() {
            done(pages)
        }
        function step() {
            var n = known > 0 ? Math.min(take, known - at) : take
            if (known > 0 && at >= known) {
                finish()
                return
            }
            if (!(n > 0)) {
                finish()
                return
            }
            files.readPiece(path, at, n, function (piece) {
                if (!piece || !piece.length) {
                    finish()
                    return
                }
                if (first) {
                    first = false
                    if (String(piece).indexOf("%PDF-") !== 0) {
                        done(0)
                        return
                    }
                }
                var s = tail + piece
                var total = Catalog.pdfPageTokens(s)
                var old = Catalog.pdfPageTokens(tail)
                pages += Math.max(0, total - old)
                tail = s.substring(Math.max(0, s.length - 24))
                at += piece.length
                if (at > 0 && at % (Catalog.BLOCK * 8) === 0)
                    console.log("parallel-shelf: dest count at=" + at
                                + " pages=" + pages + " path=" + path)
                if (at > Catalog.FILE_BYTES_MAX) {
                    finish()
                    return
                }
                step()
            })
        }
        step()
    }

    function readPageCount(cid, disk, done) {
        var key = Catalog.holdName(cid)
        if (files.sandboxMode) {
            console.log("parallel-shelf: count via core " + key + " " + (disk || ""))
            files.countJob = { cid: cid, key: key, disk: disk || "", done: done, rel: "", tries: 0, diskAsked: false }
            countPoll.stop()
            countMark.source = ""
            function fallbackDisk() {
                if (disk) {
                    files.countPdfOnDisk(disk, function (n) {
                        if (n > 0) files.finishCount(n, "dest")
                    })
                }
            }
            if (typeof files.caller === "function") {
                files.caller("parallel_shelf_core", "pdfPageCount",
                             [String(cid || ""), String(disk || "")], function (r) {
                    var n = Math.floor(Number(r && r.ok ? r.value : 0) || 0)
                    if (n > 0) {
                        files.finishCount(n, "core")
                        return
                    }
                    fallbackDisk()
                }, 15000)
                return
            }
            fallbackDisk()
            return
        }
        var rel = files.countRel(cid)
        console.log("parallel-shelf: count wanted " + key + " " + (disk || "") + " rel=" + rel)
        files.countJob = { cid: cid, key: key, disk: disk || "", done: done, rel: rel, tries: 0, diskAsked: false }
        countMark.source = ""
        if (disk)
            files.countPdfOnDisk(disk, function (n) { files.finishCount(n, "dest") })
        countPoll.restart()
    }

    function _countReady() {
        var job = files.countJob
        if (!job) return
        if (countMark.status !== Image.Ready) return
        var n = Math.floor(Number(countMark.sourceSize.width) || Number(countMark.implicitWidth) || 0)
        files.finishCount(n)
    }

    Timer {
        id: countPoll
        interval: 120
        repeat: false
        onTriggered: {
            var job = files.countJob
            if (!job) return
            job.tries++
            if (job.tries > 0 && job.tries % 40 === 0)
                console.log("parallel-shelf: pageCount wait cid=" + job.cid + " tries=" + job.tries)
            if (job.disk && !job.diskAsked && job.tries >= 4) {
                job.diskAsked = true
                files.countPdfOnDisk(job.disk, function (n) { files.finishCount(n, "dest") })
            }
            var rel = job.rel
            if (!rel || rel.indexOf("count-") !== 0) {
                countPoll.restart()
                return
            }
            countMark.source = ""
            Qt.callLater(function () {
                if (files.countJob !== job) return
                countMark.source = rel
            })
            countPoll.restart()
        }
    }

    function pageRel(cid, page) {
        var n = Math.max(0, Math.floor(Number(page) || 0))
        var key = Catalog.holdName(cid)
        if (!key) key = "book"
        files.paintGen = (files.paintGen || 0) + 1
        return "page-" + key + "-" + n + ".png"
    }

    // Dest PDF this Open downloaded (AppData), not ~/Downloads. Core
    // pdftoppm looks up the CID in rememberSource; without this, inner
    // pages stay on Rendering… when the sidecar is down.
    property string paintPdfPath: ""

    // A book's cover from core at card size: done(cover, err) with cover
    // { dataUrl, saved, kind, width }. With `dest`, core saves the picture
    // there itself (no base64 back through this view to write it).
    // Calls for the same book and width share one core call.
    property var coverInFlight: ({})
    function drawCover(cid, width, dest, done) {
        cid = Catalog.cleanText(cid, 200)
        var w = Math.max(120, Math.min(800, Math.floor(Number(width) || 276)))
        if (!cid || typeof files.caller !== "function") {
            if (typeof done === "function") done(null, "Could not draw this cover.")
            return
        }
        var key = cid + ":" + w
        var waiting = files.coverInFlight[key]
        if (waiting) {
            if (typeof done === "function") waiting.push(done)
            return
        }
        var list = typeof done === "function" ? [done] : []
        files.coverInFlight[key] = list
        files.askForCover(key, [cid, w, String(dest || "")], list, Date.now())
    }

    // The core does not wait for a slow page: it says so, and is asked again.
    Component { id: coverAgain; Timer { property var ask; interval: 500; running: true; onTriggered: { ask(); destroy() } } }
    function askForCover(key, args, list, since) {
        files.caller("parallel_shelf_core", "drawCover", args, function (r) {
            if (r && String(r.error || "").indexOf("Still drawing") >= 0 && Date.now() - since < 60000) {
                coverAgain.createObject(files, { ask: function () { files.askForCover(key, args, list, since) } })
                return
            }
            var mine = files.coverInFlight[key] || list
            files.coverInFlight = Catalog.without(files.coverInFlight, key)
            var cover = (r && r.ok && r.value && typeof r.value === "object"
                         && typeof r.value.dataUrl === "string") ? r.value : null
            var err = cover ? "" : ((r && r.error) ? String(r.error) : "Could not draw this cover.")
            var i
            for (i = 0; i < mine.length; i++) {
                try { mine[i](cover, err) } catch (e) {}
            }
        }, Math.max(400, files.renderTimeoutMs))
    }

    function epubInfo(cid, done) {
        if (typeof done !== "function") return
        cid = Catalog.cleanText(cid, 200)
        if (!cid || typeof files.caller !== "function") {
            done(null, "Could not read EPUB.")
            return
        }
        files.caller("parallel_shelf_core", "epubInfo", [cid], function (r) {
            if (r && r.ok && r.value && typeof r.value === "object") {
                done(r.value, "")
                return
            }
            done(null, (r && r.error) ? String(r.error) : "Could not read EPUB.")
        }, 30000)
    }

    function epubChapter(cid, index, done) {
        if (typeof done !== "function") return
        cid = Catalog.cleanText(cid, 200)
        var idx = Math.max(0, Math.floor(Number(index) || 0))
        if (!cid || typeof files.caller !== "function") {
            done(null, "Could not read chapter.")
            return
        }
        files.caller("parallel_shelf_core", "epubChapter", [cid, idx], function (r) {
            if (r && r.ok && r.value && typeof r.value === "object") {
                done(r.value, "")
                return
            }
            done(null, (r && r.error) ? String(r.error) : "Could not read chapter.")
        }, 30000)
    }

    // Several chapters from one parse of the book (the core caps the size):
    // { first, total, next (-1 at the end), chapters: [{ index, title, blocks }] }.
    function epubChapters(cid, first, maxCount, done) {
        if (typeof done !== "function") return
        cid = Catalog.cleanText(cid, 200)
        var from = Math.max(0, Math.floor(Number(first) || 0))
        var count = Math.max(1, Math.floor(Number(maxCount) || 1))
        if (!cid || typeof files.caller !== "function") {
            done(null, "Could not read chapters.")
            return
        }
        files.caller("parallel_shelf_core", "epubChapters", [cid, from, count], function (r) {
            if (r && r.ok && r.value && typeof r.value === "object") {
                done(r.value, "")
                return
            }
            done(null, (r && r.error) ? String(r.error) : "Could not read chapters.")
        }, 60000)
    }

    function pdfText(cid, done) {
        if (typeof done !== "function") return
        cid = Catalog.cleanText(cid, 200)
        if (!cid || typeof files.caller !== "function") {
            done(null, "Could not extract PDF text.")
            return
        }
        files.caller("parallel_shelf_core", "pdfText", [cid], function (r) {
            if (r && r.ok && r.value && typeof r.value === "object") {
                done(r.value, "")
                return
            }
            done(null, (r && r.error) ? String(r.error) : "Could not extract PDF text.")
        }, 30000)
    }

    function fileMeta(path, done) {
        if (typeof done !== "function") return
        var clean = Catalog.pathOf(path).replace(/\/+$/, "")
        if (!clean || clean.charAt(0) !== "/" || typeof files.caller !== "function") {
            done(null, "Could not read file metadata.")
            return
        }
        files.caller("parallel_shelf_core", "fileMeta", [clean], function (r) {
            if (r && r.ok && r.value && typeof r.value === "object") {
                var title = Catalog.cleanText(r.value.title, Catalog.TITLE_MAX)
                var author = Catalog.cleanText(r.value.author, Catalog.AUTHOR_MAX)
                var source = String(r.value.source || "")
                if (!title) {
                    title = Catalog.titleFromFilename(clean)
                    if (!source) source = "filename"
                }
                done({ title: title, author: author, source: source || "filename", link: r.value.link }, "")
                return
            }
            done(null, (r && r.error) ? String(r.error) : "Could not read file metadata.")
        }, 10000)
    }

    function forgetHold(cid, done) {
        if (typeof done !== "function") return
        cid = Catalog.cleanText(cid, 200)
        if (!cid || typeof files.caller !== "function") {
            done(null, "Could not remove local copy.")
            return
        }
        files.caller("parallel_shelf_core", "forgetHold", [cid], function (r) {
            if (r && r.ok && r.value && typeof r.value === "object") {
                done(r.value, "")
                return
            }
            done(null, (r && r.error) ? String(r.error) : "Could not remove local copy.")
        }, 15000)
    }

    // Tells core which file this book's pages come from, then calls then().
    function bindPaintPdf(cid, then) {
        var pdf = (files.paintPdfCid && files.paintPdfCid !== cid)
                  ? ""
                  : Catalog.safeSource(files.paintPdfPath)
        if (!pdf || pdf.charAt(0) !== "/" || Catalog.isGlobalTmp(pdf)
                || pdf.indexOf("/Downloads/") >= 0) {
            then()
            return
        }
        files.rememberSource(cid, pdf, function () { then() })
    }

    function renderPageDataUrl(cid, page, width, done) {
        function fail(err) {
            if (typeof done === "function") done("", err || "")
        }
        cid = Catalog.cleanText(cid, 200)
        var n = Math.max(0, Math.floor(Number(page) || 0))
        var w = Math.max(400, Math.min(2400, Math.floor(Number(width) || 640)))
        if (!cid || typeof files.caller !== "function") {
            fail("Could not draw this page.")
            return
        }
        var key = "data:" + cid + ":" + n + ":" + w
        var existing = files.renderInFlight[key]
        if (existing && !existing.done) {
            if (typeof done === "function")
                existing.waiters.push(done)
            return
        }
        var timeoutMs = Math.max(400, files.renderTimeoutMs)
        var entry = {
            key: key,
            cid: cid,
            page: n,
            width: w,
            done: false,
            waiters: typeof done === "function" ? [done] : [],
            deadline: 0,
            onTimeout: null
        }
        files.renderInFlight[key] = entry

        function settleEntry(dataUrl, err) {
            if (entry.done) return
            entry.done = true
            entry.deadline = 0
            if (files.renderInFlight[key] === entry)
                files.renderInFlight = Catalog.without(files.renderInFlight, key)
            var waiters = entry.waiters.slice(0)
            entry.waiters = []
            var i
            for (i = 0; i < waiters.length; i++) {
                try { waiters[i](dataUrl || "", err || "") } catch (e) {}
            }
        }

        function onCoreReply(r) {
            var val = (r && r.ok && typeof r.value === "string") ? r.value : ""
            if (val.indexOf("data:image/png;base64,") === 0) {
                settleEntry(val, "")
                return
            }
            var err = r && r.error ? String(r.error) : "Could not draw this page."
            if (err.indexOf("No local copy") < 0)
                console.log("parallel-shelf: renderPageDataUrl core fail " + err)
            settleEntry("", err)
        }

        function fireCore() {
            if (entry.done) return
            try {
                files.caller("parallel_shelf_core", "renderPageDataUrl", [cid, n, w],
                             onCoreReply, timeoutMs)
            } catch (e) {
                settleEntry("", String(e))
            }
        }

        files.watchRender(entry, timeoutMs, function () {
            settleEntry("", "Could not draw this page.")
        })

        files.bindPaintPdf(cid, fireCore)
    }

    function renderPage(cid, page, width, done, pagesItem, onError) {
        function fail(err) {
            if (typeof done === "function") done("", err || "")
        }
        if (files.sandboxMode) {
            fail("SandboxImages mode does not write pages into the view dir.")
            return
        }
        cid = Catalog.cleanText(cid, 200)
        var n = Math.max(0, Math.floor(Number(page) || 0))
        var w = Math.max(400, Math.min(640, Math.floor(Number(width) || 640)))
        if (!cid || typeof files.caller !== "function") {
            fail()
            return
        }
        if (files.hideViewDir) {
            fail("Could not find the view qml dir.")
            return
        }
        var rel = files.pageRel(cid, n)
        if (rel.indexOf("/") >= 0 || rel.indexOf(":") >= 0 || rel.indexOf("..") >= 0) {
            fail("Could not find the view qml dir.")
            return
        }
        var rawDest = ""
        if (pagesItem && typeof pagesItem.pathFor === "function")
            rawDest = pagesItem.pathFor(rel)
        console.log("parallel-shelf: pathFor dest=" + rawDest + " rel=" + rel)
        if (!rawDest && pagesItem) {
            fail("Could not find the view qml dir.")
            return
        }
        var blockedBasecampDest = !!(rawDest && Catalog.isForbiddenWritePath(rawDest, ""))
        var dest = blockedBasecampDest ? "" : rawDest
        var key = cid + ":" + n + ":" + w
        var existing = files.renderInFlight[key]
        if (existing && !existing.done) {
            if (dest && !existing.dest)
                existing.dest = dest
            if (typeof onError === "function")
                existing.errorListeners.push(onError)
            if (dest) {
                if (typeof done === "function") done(existing.rel, "")
            } else if (typeof done === "function") {
                existing.waiters.push(done)
            }
            return
        }
        var timeoutMs = Math.max(400, files.renderTimeoutMs)
        var entry = {
            key: key,
            cid: cid,
            page: n,
            width: w,
            rel: rel,
            dest: dest,
            redirectedToData: blockedBasecampDest,
            done: false,
            waiters: [],
            errorListeners: [],
            deadline: 0,
            onTimeout: null
        }
        if (typeof onError === "function")
            entry.errorListeners.push(onError)
        if (!dest && typeof done === "function")
            entry.waiters.push(done)
        files.renderInFlight[key] = entry

        function settleEntry(url, err) {
            if (entry.done) return
            entry.done = true
            entry.deadline = 0
            if (files.renderInFlight[key] === entry)
                files.renderInFlight = Catalog.without(files.renderInFlight, key)
            var waiters = entry.waiters.slice(0)
            entry.waiters = []
            var i
            for (i = 0; i < waiters.length; i++) {
                try { waiters[i](url || "", err || "") } catch (e) {}
            }
            if (!url && err && !Catalog.isTimeoutError(err)) {
                var errs = entry.errorListeners.slice(0)
                entry.errorListeners = []
                for (i = 0; i < errs.length; i++) {
                    try { errs[i](err) } catch (e2) {}
                }
            } else {
                entry.errorListeners = []
            }
        }

        function onCoreReply(r) {
            var path = Catalog.pathOf(r && r.value)
            if (!(r && r.ok && path && path.charAt(0) === "/" && path.indexOf(".png") > 0
                    && path.indexOf("/Downloads/") < 0)) {
                var err = r && r.error ? String(r.error) : ""
                if (err)
                    console.log("parallel-shelf: renderPage core fail " + err)
                settleEntry("", err)
                return
            }
            console.log("parallel-shelf: renderPage core=" + path + " dest=" + entry.dest)
            if (!entry.dest) {
                if (entry.redirectedToData && !files.isForbiddenWritePath(path)) {
                    files.rememberCoreDataDir(path)
                    settleEntry(path, "")
                } else {
                    settleEntry("", "")
                }
                return
            }
            if (path === entry.dest
                    || path.substring(path.length - rel.length - 1) === "/" + rel) {
                files.pageRendered(cid, n, rel)
                settleEntry(rel, "")
                return
            }
            files.copyFile(path, entry.dest, function (ok) {
                if (ok) {
                    files.pageRendered(cid, n, rel)
                    settleEntry(rel, "")
                    return
                }
                settleEntry("", "Could not write this page into the view.")
            })
        }

        function fireCore() {
            if (entry.done) return
            try {
                if (entry.dest)
                    files.ensureLegacyViewWrite()
                files.caller("parallel_shelf_core", "renderPage", [cid, n, w, entry.dest],
                             onCoreReply, timeoutMs)
            } catch (e) {
                settleEntry("", String(e))
            }
        }

        files.watchRender(entry, timeoutMs, function () {
            settleEntry("", entry.dest ? "timeout" : "Could not draw this page.")
        })

        files.bindPaintPdf(cid, fireCore)
        if (dest) {
            // Do not wait on hung QtRO. Return the relative name so Image
            // retries until the PNG exists or the 30 s budget expires.
            console.log("parallel-shelf: dest skip core " + dest + " rel=" + rel)
            if (typeof done === "function") done(rel, "")
        }
    }

    // Open needs a real PDF file in this core process. writeAll of lastShare
    // through QML IPC drops NUL bytes, so pdftoppm never sees Farewell.
    // copyFile the Choose/stage path (Downloads src is allowed; dest is not).
    function persistHold(cid, bytes, done, srcHint) {
        function fail() {
            if (typeof done === "function") done(false, "")
        }
        cid = Catalog.cleanText(cid, 200)
        if (!cid || !bytes || !bytes.length || Catalog.isPageStub(bytes)) {
            fail()
            return
        }
        if (typeof files.caller !== "function") {
            fail()
            return
        }
        function bind(path) {
            files.caller("parallel_shelf_core", "writeHold", [cid, path], function (saved) {
                if (saved && saved.ok) files.remember(path, bytes.length)
                if (typeof done === "function")
                    done(!!(saved && saved.ok), saved && saved.ok ? path : "")
            })
        }
        files.caller("parallel_shelf_core", "holdFile", [cid], function (r) {
            var dest = Catalog.pathOf(r && r.value)
            if (!dest || dest.charAt(0) !== "/" || Catalog.isGlobalTmp(dest)
                    || dest.indexOf("/Downloads/") >= 0 || files.isForbiddenWritePath(dest)) {
                fail()
                return
            }
            files.rememberCoreDataDir(dest)
            files.caller("parallel_shelf_core", "readSource", [cid], function (srcR) {
                var list = []
                function add(p) {
                    p = Catalog.pathOf(p)
                    if (!p || p.charAt(0) !== "/" || Catalog.isGlobalTmp(p))
                        return
                    var i
                    for (i = 0; i < list.length; i++)
                        if (list[i] === p) return
                    list.push(p)
                }
                add(srcHint)
                add(srcR && srcR.value)
                function copied(ok) {
                    if (ok) {
                        bind(dest)
                        return
                    }
                    if (Catalog.isPdf(bytes)) {
                        fail()
                        return
                    }
                    files.ensureDir(Catalog.folderOf(dest) || dest, function () {
                        files.writeAll(dest, bytes, function (wrote) {
                            if (!wrote) {
                                fail()
                                return
                            }
                            bind(dest)
                        })
                    })
                }
                function next(i) {
                    if (i >= list.length) {
                        copied(false)
                        return
                    }
                    var src = list[i]
                    files.probe(src, function (n) {
                        if (n > 1000) {
                            files.copyFile(src, dest, function (ok) {
                                if (ok) copied(true)
                                else next(i + 1)
                            })
                            return
                        }
                        next(i + 1)
                    })
                }
                next(0)
            })
        })
    }

    function loadHold(cid, want, done, onProgress) {
        if (typeof done !== "function") return
        cid = Catalog.cleanText(cid, 200)
        if (!cid) {
            done("")
            return
        }
        if (typeof files.caller !== "function") {
            done("")
            return
        }
        files.caller("parallel_shelf_core", "readHold", [cid], function (r) {
            var path = Catalog.pathOf(r && r.value)
            if (!path || path.charAt(0) !== "/") {
                done("")
                return
            }
            files.readAll(path, want, onProgress, done)
        })
    }

    function writeAll(path, bytes, done, onProgress) {
        var memory = String(path || "").indexOf("memory:") === 0
        path = Catalog.pathOf(path)
        if (typeof done !== "function") return
        if (!memory && files.isForbiddenWritePath(path)) {
            done(false)
            return
        }
        if (!bytes || !bytes.length || (!memory && Catalog.isPageStub(bytes))) {
            done(false)
            return
        }
        if (typeof files.caller !== "function") {
            done(false)
            return
        }
        var at = 0
        var size = Catalog.IPC_PIECE
        function tick() {
            if (typeof onProgress === "function")
                onProgress(bytes.length ? at / bytes.length : 1)
        }
        function step() {
            if (at >= bytes.length) {
                files.remember(path, bytes.length)
                tick()
                done(true)
                return
            }
            var piece = Catalog.chunkOf(bytes, at, size)
            files.caller("parallel_shelf_core", "writePiece", [path, at, piece], function (r) {
                if (!r || !r.ok) {
                    done(false)
                    return
                }
                at += piece.length
                tick()
                step()
            }, 60000)
        }
        if (typeof onProgress === "function") onProgress(0.03)
        step()
    }

    function readAll(path, want, onProgress, done, pieceSize) {
        if (typeof done !== "function") return
        path = Catalog.pathOf(path)
        if (!path || path.charAt(0) !== "/") {
            done("")
            return
        }
        function go(n) {
            if (!(n > 0) || (want > 0 && n < want)) {
                done("")
                return
            }
            var at = 0
            var parts = []
            // Covers and other small files pass Catalog.BLOCK: 8x fewer core calls.
            var size = Math.max(Catalog.IPC_PIECE, Math.min(Catalog.BLOCK, Number(pieceSize) || 0))
            if (/\/parallel-shelf-(cover|drawn|inline|card)-[^\/]*$/.test(path))
                size = Catalog.BLOCK
            function tick() {
                if (typeof onProgress === "function")
                    onProgress(n > 0 ? Math.max(0.03, at / n) : 1)
            }
            function step() {
                if (at >= n) {
                    done(parts.join(""))
                    return
                }
                var take = Math.min(size, n - at)
                files.readPiece(path, at, take, function (piece) {
                    if (!piece || !piece.length) {
                        done("")
                        return
                    }
                    parts.push(piece)
                    at += piece.length
                    tick()
                    step()
                })
            }
            tick()
            step()
        }
        files.probe(path, function (n) {
            if (n > 0) go(n)
            else if (want > 0) go(want)
            else done("")
        })
    }

    // A saved cover picture as a data URL ("" when it cannot be read): one
    // core call. An older core, or one that could not answer, is asked for
    // the bytes instead.
    function readPicture(path, done) {
        path = Catalog.pathOf(path)
        function fromBytes() {
            files.readAll(path, 0, function () {}, function (bytes) {
                var mime = Catalog.isPng(bytes) ? "image/png" : (Catalog.isJpeg(bytes) ? "image/jpeg" : "")
                done(mime ? "data:" + mime + ";base64," + Catalog.b64encode(bytes) : "")
            })
        }
        if (!path || typeof files.caller !== "function") {
            fromBytes()
            return
        }
        files.caller("parallel_shelf_core", "pictureDataUrl", [path], function (r) {
            var url = r && r.ok && typeof r.value === "string" ? r.value : ""
            if (url.indexOf("data:image/") === 0) done(url)
            else fromBytes()
        }, 60000)
    }

    function readPiece(path, offset, size, done) {
        path = Catalog.pathOf(path)
        if (typeof done !== "function") return ""
        if (typeof files.caller !== "function") {
            done("")
            return
        }
        files.caller("parallel_shelf_core", "readPiece", [path, offset, size], function (r) {
            done(r && r.ok && r.value !== undefined && r.value !== null ? String(r.value) : "")
        }, 60000)
    }

    function remember(path, bytes) {
        path = Catalog.pathOf(path)
        var n = Number(bytes)
        if (path && n > 0) {
            var next = files.sizes
            next[path] = n
            files.sizes = next
        }
    }

    function stat(path, done) {
        path = Catalog.pathOf(path)
        var n = files.fileSize(path)
        if (n > 0) {
            done(n)
            return
        }
        if (!path) {
            done(-1)
            return
        }
        if (typeof files.caller === "function") {
            files.coreFileSize(path, function (r) {
                var got = Number(r && r.ok ? r.value : -1)
                if (got > 0) {
                    files.remember(path, got)
                    done(got)
                    return
                }
                if (String(path).indexOf("/parallel-shelf/") >= 0) {
                    done(0)
                    return
                }
                files._scan(path, done)
            }, 8000)
            return
        }
        files._scan(path, done)
    }

    Timer {
        id: scanWatch
        interval: files.scanTimeoutMs
        repeat: false
        onTriggered: {
            var job = files.pending
            if (!job) return
            files.pending = null
            scan.active = false
            job.done(files.fileSize(job.path))
        }
    }

    function _scan(path, done) {
        var prev = files.pending
        if (prev && typeof prev.done === "function") {
            files.pending = null
            prev.done(files.fileSize(prev.path))
        }
        files.pending = { path: path, name: Catalog.fileNameOf(path), done: done }
        files.listDir = Catalog.folderOf(path)
        scan.active = false
        scan.sourceComponent = folderComp
        scan.active = true
        scanWatch.interval = Math.max(200, files.scanTimeoutMs)
        scanWatch.restart()
    }

    function _listed() {
        var listing = scan.item
        if (!listing) return
        if (listing.status === FolderListModel.Loading || listing.status === FolderListModel.Null)
            return
        scanWatch.stop()
        var job = files.pending
        if (listing.status === FolderListModel.Ready) {
            var i
            for (i = 0; i < listing.count; i++) {
                var p = listing.get(i, "filePath")
                var n = listing.get(i, "fileSize")
                if (p) files.remember(p, n)
                var name = listing.get(i, "fileName")
                if (job && (name === job.name || String(p).indexOf("/" + job.name) >= 0))
                    files.remember(job.path, n)
            }
        }
        if (!job) return
        files.pending = null
        job.done(files.fileSize(job.path))
    }

    Component {
        id: folderComp
        FolderListModel {
            showFiles: true
            showDirs: false
            showDotAndDotDot: false
            folder: "file://" + files.listDir
            onStatusChanged: files._listed()
        }
    }

    Loader { id: scan }
}

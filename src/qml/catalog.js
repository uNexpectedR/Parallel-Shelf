var TOPIC = "/parallel-shelf/1/catalog/json"
// Test runs only: a Settings override moves the catalog to a separate topic so
// test shelves never reach real users. Anything else falls back to TOPIC.
var TEST_TOPIC_RE = /^\/parallel-shelf-test\/[a-z0-9-]{1,40}\/catalog\/json$/
function topicFor(override) {
    var t = String(override || "")
    return TEST_TOPIC_RE.test(t) ? t : TOPIC
}
var TITLE_MAX = 80
var AUTHOR_MAX = 80
var WORKS_MAX = 2000
var DAY_MS = 86400000
var CATALOG_BYTES_MAX = 2000000
var TEXT_BYTES_MAX = 4000000
var FILE_BYTES_MAX = 2000000000
var QUEUE_MAX = 20
var PAGE_CHARS = 5000
var DELIVERY_WORKS_MAX = 50
var DELIVERY_BYTES_MAX = 32768
var BOOK_EXT = ["txt", "md", "pdf", "epub"]
var AUDIO_EXT = ["mp3", "m4a", "ogg"]
var TEXT_FONT_MIN = 12
var TEXT_FONT_MAX = 28
var TEXT_FONT_DEFAULT = 17
var POSITIONS_MAX = 500
var OVERRIDES_MAX = 500
var WITHDRAWN_MAX = 500
var KEPT_MAX = 500
var LNS_NAME_MAX = 64
var LNS_NAME_RE = /^[a-z0-9](?:[a-z0-9-]{0,62}[a-z0-9])?$/
var SHA256_RE = /^[0-9a-f]{64}$/
var B58_ALPHABET = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz"
// lez-chunk CIDv1 prefix: varint(1) || varint(0x300c01) || sha2-256 (0x12, 0x20)
var LEZ_CHUNK_CID_PREFIX = [0x01, 0x81, 0x98, 0xc0, 0x01, 0x12, 0x20]
var CHAIN_MODULES_MISSING = "Adding from a name or CID needs the Names and LNS Browser apps in Basecamp."
var BROWSER_NOT_OPEN = "The LNS Browser did not answer. If it is closed, open the LNS Browser app once in Basecamp; if it is still starting, wait a moment. Then press Fetch again."
var BROWSER_SLOW = "The LNS Browser did not answer in time. Press Fetch again."
var BOOK_NEEDS_BROWSER = "This book is on LEZ. Open the LNS Browser app once in Basecamp, then open the book again."
var NAMES_NOT_OPEN = "Looking up a name goes through Names Wallet. Open Names Wallet once in Basecamp, then press Fetch again."
var INCOMING_POLL_MS = 5000
var INCOMING_TITLE_MAX = 200
var INCOMING_STATUS = "Sent from LNS Browser"

/// A call to an app module that is installed but not started never answers: Basecamp starts a module
/// only with its own app. Such calls end in our timeout.
function isNoAnswerError(error) {
    var s = String(error === null || error === undefined ? "" : error).toLowerCase()
    return s.indexOf("timeout") >= 0 || s.indexOf("timed out") >= 0 || s.indexOf("no answer") >= 0
}

function cleanText(raw, max) {
    if (raw === null || raw === undefined) return ""
    var s = String(raw).replace(/^\s+|\s+$/g, "").replace(/\s+/g, " ")
    var out = ""
    var i
    for (i = 0; i < s.length && out.length < max; i++) {
        if (s.charCodeAt(i) < 32) continue
        out += s.charAt(i)
    }
    return out.replace(/^\s+|\s+$/g, "")
}

function extensionOf(name) {
    var s = String(name || "")
    var dot = s.lastIndexOf(".")
    if (dot < 0) return ""
    return s.substring(dot + 1).toLowerCase()
}

function kindOf(filename) {
    var ext = extensionOf(filename)
    if (AUDIO_EXT.indexOf(ext) >= 0) return "audiobook"
    if (BOOK_EXT.indexOf(ext) >= 0) return "book"
    return ""
}

// A file dialog hands back a file:// address. Storage wants an absolute path.
// Qt on a Mac sometimes gives file:///Users/… and sometimes file://user/Downloads/…
function pathOf(url) {
    var s = String(url || "").replace(/^\s+|\s+$/g, "")
    if (s.indexOf("file:") === 0) {
        s = s.replace(/^file:\/\//i, "")
        if (s.indexOf("localhost/") === 0) s = s.substring("localhost".length)
        else if (s.charAt(0) !== "/") {
            var slash = s.indexOf("/")
            if (slash > 0) {
                var host = s.substring(0, slash)
                var rest = s.substring(slash)
                if (rest.indexOf("/Users/") === 0 || rest.indexOf("/home/") === 0 || rest.indexOf("/tmp/") === 0)
                    s = rest
                else s = "/Users/" + host + rest
            }
        }
        try {
            s = decodeURIComponent(s)
        } catch (e) {
        }
    }
    return s
}

function folderOf(url) {
    var s = pathOf(url)
    if (!s || s.charAt(0) !== "/") return ""
    if (s.length > 1 && s.charAt(s.length - 1) === "/") s = s.substring(0, s.length - 1)
    var slash = s.lastIndexOf("/")
    if (slash <= 0) return s
    var last = s.substring(slash + 1)
    if (last.indexOf(".") > 0) return s.substring(0, slash)
    return s
}

function fileNameOf(url) {
    var s = pathOf(url).replace(/\\/g, "/")
    var slash = s.lastIndexOf("/")
    if (slash >= 0) s = s.substring(slash + 1)
    return s
}

function safeId(raw) {
    return String(raw === null || raw === undefined ? "" : raw).toLowerCase().replace(/[^a-z0-9-]/g, "").substring(0, 48)
}

// Filename only: <id>.<ext>. The directory is owned by parallel_shelf_core
// (fetchDest).
function destFileName(work) {
    var id = safeId(work && work.id) || "book"
    var ext = extensionOf(work && work.filename)
    if (AUDIO_EXT.indexOf(ext) < 0 && BOOK_EXT.indexOf(ext) < 0) ext = "pdf"
    return id + "." + ext
}

// Mac Storage cannot write global tmp. Dest must be AppData/Home (or a
// host-process cacheDir), never /tmp or /var/tmp.
function isGlobalTmp(path) {
    var s = String(path || "").replace(/\/+$/, "")
    if (!s) return false
    if (s === "/tmp" || s === "/private/tmp" || s === "/var/tmp" || s === "/private/var/tmp")
        return true
    if (s.indexOf("/tmp/") === 0 || s.indexOf("/private/tmp/") === 0)
        return true
    if (s.indexOf("/var/tmp/") === 0 || s.indexOf("/private/var/tmp/") === 0)
        return true
    return false
}

function isPdf(bytes) {
    return String(bytes || "").indexOf("%PDF-") === 0
}

function isEpub(filename) {
    return extensionOf(filename) === "epub"
}

function isEpubBytes(bytes) {
    var s = String(bytes || "")
    return s.length >= 22
        && s.charCodeAt(0) === 0x50 && s.charCodeAt(1) === 0x4b
        && s.charCodeAt(2) === 0x03 && s.charCodeAt(3) === 0x04
}

// The page-count placeholder Library builds to open a book from disk:
// "%PDF-1.4\n" then "/Type/Page\n" once per page. It is not the book and
// must never be written to a file, held, or saved.
var PAGE_STUB_HEAD = "%PDF-1.4\n"
var PAGE_STUB_LINE = "/Type/Page\n"
function isPageStub(bytes) {
    var s = String(bytes || "")
    if (s.indexOf(PAGE_STUB_HEAD) !== 0) return false
    var body = s.length - PAGE_STUB_HEAD.length
    if (body <= 0 || body % PAGE_STUB_LINE.length !== 0) return false
    var i
    for (i = PAGE_STUB_HEAD.length; i < s.length; i += PAGE_STUB_LINE.length)
        if (s.substr(i, PAGE_STUB_LINE.length) !== PAGE_STUB_LINE) return false
    return true
}

function pdfPageTokens(bytes) {
    var s = String(bytes || "")
    var n = 0
    var i = 0
    while (i < s.length) {
        var at = s.indexOf("/Type", i)
        if (at < 0) break
        var j = at + 5
        while (j < s.length) {
            var ch = s.charAt(j)
            if (ch !== " " && ch !== "\t" && ch !== "\n" && ch !== "\r")
                break
            j++
        }
        if (s.charAt(j) !== "/") {
            i = at + 5
            continue
        }
        j++
        if (s.substring(j, j + 5) === "Pages") {
            i = j + 5
            continue
        }
        if (s.substring(j, j + 4) === "Page") {
            n++
            i = j + 4
            continue
        }
        i = at + 5
    }
    return n
}

function pdfPageCount(bytes) {
    var s = String(bytes || "")
    if (!isPdf(s)) return 0
    // 0 means unknown — callers must not treat it as a 1-page book.
    return pdfPageTokens(s)
}

function pdfPages(bytes) {
    var count = pdfPageCount(bytes)
    if (count < 1 && isPdf(bytes)) count = 1
    var pages = []
    var i
    for (i = 0; i < count; i++) pages.push("")
    return pages
}

function pdfDataUrl(bytes) {
    if (!isPdf(bytes)) return ""
    return "data:application/pdf;base64," + b64encode(bytes)
}

function safeSource(raw) {
    var s = pathOf(raw)
    if (!s || s.charAt(0) !== "/") return ""
    return s
}

function destPath(work, appData) {
    var root = String(appData || "").replace(/\/+$/, "")
    if (!root || root.charAt(0) !== "/" || isGlobalTmp(root))
        return ""
    return root + "/parallel-shelf/" + destFileName(work)
}

// AppData of THIS install, from a QML file URL. Only returns the Basecamp
// root when the URL is explicitly under "/plugins/" + "parallel_shelf";
// never falls back to the QML file's own folder (which IS the install dir).
function installRootFromQml(qmlPath) {
    var s = pathOf(qmlPath)
    if (!s || s.charAt(0) !== "/" || isGlobalTmp(s))
        return ""
    var needle = "/plugins/" + "parallel_shelf"
    var at = s.indexOf(needle)
    if (at > 0)
        return s.substring(0, at)
    return ""
}

function normalizeWritePath(raw) {
    var s = pathOf(raw).replace(/\\/g, "/")
    if (!s || s.charAt(0) !== "/")
        return ""
    var parts = s.split("/")
    var stack = []
    var i
    for (i = 0; i < parts.length; i++) {
        var seg = parts[i]
        if (!seg || seg === ".")
            continue
        if (seg === "..") {
            if (stack.length > 0) stack.pop()
            continue
        }
        stack.push(seg)
    }
    return "/" + stack.join("/")
}

function isAppImageMount(normPath) {
    if (!normPath) return false
    return normPath.indexOf("/tmp/.mount_") === 0
        || normPath.indexOf("/private/tmp/.mount_") === 0
}

function isBasecampInstallSubpath(normPath) {
    if (!normPath || normPath.charAt(0) !== "/") return false
    var parts = normPath.substring(1).split("/")
    var i
    for (i = 0; i < parts.length; i++) {
        var seg = parts[i].toLowerCase()
        if (seg !== "plugins" && seg !== "modules")
            continue
        if (i === 0) continue
        var prev = parts[i - 1].toLowerCase()
        var prev2 = i >= 2 ? parts[i - 2].toLowerCase() : ""
        if (prev.indexOf("basecamp") >= 0 || prev === "logos"
                || prev2.indexOf("basecamp") >= 0 || prev2 === "logos")
            return true
        var prefix = "/" + parts.slice(0, i).join("/")
        if (prefix.indexOf("/.local/share/") >= 0 || prefix.indexOf("/.local/share") === prefix.length - 13
                || prefix.indexOf("/Library/Application Support/") >= 0
                || prefix.indexOf("/Library/Application Support") === prefix.length - 28
                || prefix.indexOf("/AppData/") >= 0
                || prefix.indexOf("/usr/") === 0 || prefix === "/usr"
                || prefix.indexOf("/opt/") === 0 || prefix === "/opt"
                || prefix.indexOf("/Applications/") === 0)
            return true
    }
    return false
}

// Single write guard shared by every QML write: refuses any path inside the
// view's own folder (and its parent plugin dir when ending in /qml), under
// /plugins/ or /modules/ below a Basecamp user/install dir, or under a
// /tmp/.mount_ AppImage mount.
function isForbiddenWritePath(rawPath, viewDir) {
    var norm = normalizeWritePath(rawPath)
    if (!norm || norm.charAt(0) !== "/")
        return true
    if (isAppImageMount(norm))
        return true
    if (isBasecampInstallSubpath(norm))
        return true
    var vd = normalizeWritePath(viewDir)
    if (vd && vd !== "/") {
        if (norm === vd || norm.indexOf(vd + "/") === 0)
            return true
        if (vd.length > 4 && vd.substring(vd.length - 4) === "/qml") {
            var plug = vd.substring(0, vd.length - 4)
            if (plug && plug !== "/" && (norm === plug || norm.indexOf(plug + "/") === 0))
                return true
        }
    }
    return false
}

function holdName(cid) {
    return String(cid || "").replace(/[^A-Za-z0-9_-]/g, "").substring(0, 200)
}

// AppData (then Cache/Home) file named for the CID. Share writeAll copies
// the Choose file here and the local shelf stores that holdPath, so a
// restart can Open without the original Downloads path.
function holdFile(cid, cacheRoot) {
    var root = String(cacheRoot || "").replace(/\/+$/, "")
    var name = holdName(cid)
    if (!root || root.charAt(0) !== "/" || isGlobalTmp(root) || !name)
        return ""
    return root + "/parallel-shelf-hold-" + name + ".bin"
}

function saveName(work) {
    if (work && work.edited && work.title) {
        var ext = extensionOf(work.filename)
        if (AUDIO_EXT.indexOf(ext) < 0 && BOOK_EXT.indexOf(ext) < 0) ext = "pdf"
        var stem = cleanText(work.title, TITLE_MAX)
            .replace(/[\/\\:*?"<>|]/g, " ")
            .replace(/^\.+/, "")
            .replace(/\s+/g, " ")
            .replace(/^\s+|\s+$/g, "")
        if (stem && stem !== "." && stem !== "..")
            return stem + "." + ext
    }
    var name = fileNameOf(work && work.filename)
    if (!name || name.indexOf("/") >= 0 || name === "." || name === "..")
        return destFileName(work)
    return name
}

function localName(work) {
    return destFileName(work)
}

function localPath(work) {
    return destPath(work, "")
}

function newId() {
    return Date.now().toString(36) + "-" + Math.floor(Math.random() * 1e9).toString(36)
}

function workNameKey(work) {
    var title = cleanText(work && work.title, TITLE_MAX).toLowerCase()
    var author = cleanText(work && work.author, AUTHOR_MAX).toLowerCase()
    var kind = kindOf(work && work.filename)
    if (!title || !kind) return ""
    return "name:" + title + "|" + author + "|" + kind
}

// Catalog addedAt, or a Delivery announce time. Waku timestamps may be ns/us.
// Never Date.now() here — that would be when this install first saw the book.
function stampAddedAt(value) {
    if (value === null || value === undefined || value === "") return 0
    var n = typeof value === "number" ? value : Number(value)
    if (n !== n || n < 0) return 0
    if (n > 1e16) n = Math.floor(n / 1e6)
    else if (n > 1e14) n = Math.floor(n / 1e3)
    if (n >= Date.now() + DAY_MS) return 0
    return n
}

function takeWork(map, order, work, keepSource) {
    if (!work || typeof work !== "object") return
    var title = cleanText(work.title, TITLE_MAX)
    var filename = cleanText(work.filename, 180)
    var cid = cleanText(work.cid, 200)
    var kind = kindOf(filename)
    var id = safeId(work.id)
    if (!title || !cid || !kind || !id) return
    var addedAt = stampAddedAt(work.addedAt)
    var existing = map[id] || map["cid:" + cid]
    if (existing) {
        if (addedAt > 0 && (!existing.addedAt || addedAt < existing.addedAt))
            existing.addedAt = addedAt
        if (keepSource) {
            var exSource = safeSource(work.source)
            if (exSource && !existing.source) existing.source = exSource
            var exHold = safeSource(work.holdPath)
            if (exHold && !existing.holdPath) existing.holdPath = exHold
            if (work.mine || exSource || exHold) {
                existing.mine = true
                delete existing.kept
            }
        }
        return
    }
    if (order.length >= WORKS_MAX) return
    var size = typeof work.size === "number" && work.size >= 0 ? work.size : 0
    var item = {
        id: id,
        title: title,
        author: cleanText(work.author, AUTHOR_MAX) || "Unknown author",
        kind: kind,
        filename: filename,
        cid: cid,
        size: size,
        addedAt: addedAt
    }
    var chain = validChainCid(work.chain)
    if (chain) item.chain = chain
    var name = isValidLnsName(work.name) ? work.name : ""
    if (name) item.name = name
    if (keepSource) {
        var source = safeSource(work.source)
        if (source) item.source = source
        var holdPath = safeSource(work.holdPath)
        if (holdPath) item.holdPath = holdPath
        if (work.mine || source || holdPath) item.mine = true
    }
    map[id] = item
    map["cid:" + cid] = item
    order.push(id)
}

// Union of two shelves. A work that is already listed keeps its first entry,
// so a later catalog cannot rewrite or point an existing title somewhere else.
// Local ownership (`mine`, `source`, `holdPath`) on `works` is never cleared by
// merging incoming catalogs (when `extra` is null and `keepSource` is false,
// `merge(raw, null, false)` acts as a sanitizer for untrusted catalog JSON).
function merge(works, extra, keepSource) {
    var map = {}
    var order = []
    var i
    var hasExtra = extra !== null && extra !== undefined
    var keepFirst = (keepSource === undefined || hasExtra) ? true : !!keepSource
    if (works) {
        for (i = 0; i < works.length; i++) takeWork(map, order, works[i], keepFirst)
    }
    if (hasExtra) {
        if (extra.length !== undefined) {
            for (i = 0; i < extra.length; i++) takeWork(map, order, extra[i], !!keepSource)
        } else {
            takeWork(map, order, extra, keepSource === undefined ? true : !!keepSource)
        }
    }
    var next = []
    for (i = 0; i < order.length; i++) next.push(map[order[i]])
    return byAddTime(next)
}

// One card per CID. Same title with two CIDs stays two cards.
function uniqueCid(list) {
    var seen = {}
    var next = []
    var i
    for (i = 0; i < (list || []).length; i++) {
        var w = list[i]
        if (!w) continue
        var cid = cleanText(w.cid, 200)
        if (!cid || seen[cid]) continue
        seen[cid] = true
        next.push(w)
    }
    return next
}

// Oldest original add time first (catalog addedAt / Delivery announce).
// Missing times stay after dated cards and keep their relative order —
// not the order this install first fetched them.
function byAddTime(list) {
    var rows = []
    var i
    for (i = 0; i < (list || []).length; i++) {
        if (list[i]) rows.push({ w: list[i], i: i })
    }
    rows.sort(function (a, b) {
        var aa = stampAddedAt(a.w.addedAt)
        var bb = stampAddedAt(b.w.addedAt)
        if (aa && bb && aa !== bb) return aa - bb
        if (aa && !bb) return -1
        if (!aa && bb) return 1
        return a.i - b.i
    })
    var next = []
    for (i = 0; i < rows.length; i++) next.push(rows[i].w)
    return next
}

// A local Share's uploadFinalize CID is what Storage actually holds.
// Catalog.merge keeps the first CID so a stranger's list cannot rewrite
// a card. Two different CIDs stay two cards. Same CID (or the same
// local id) updates that one card.
function keepShare(works, shared) {
    if (!shared || typeof shared !== "object") return merge(works, null)
    var cid = cleanText(shared.cid, 200)
    var filename = cleanText(shared.filename, 180)
    var kind = kindOf(filename)
    if (!cid || !kind) return merge(works, shared)
    var i
    var next = []
    var replaced = false
    for (i = 0; i < (works || []).length; i++) {
        var w = works[i]
        var same = w && (cleanText(w.cid, 200) === cid || (shared.id && safeId(w.id) === safeId(shared.id)))
        if (!replaced && same) {
            var kept = {
                id: w.id,
                title: w.title,
                author: w.author,
                kind: w.kind,
                filename: filename || w.filename,
                cid: cid,
                size: typeof shared.size === "number" && shared.size >= 0 ? shared.size : w.size,
                addedAt: w.addedAt
            }
            var chain = validChainCid(shared.chain) || validChainCid(w.chain)
            if (chain) kept.chain = chain
            var name = (isValidLnsName(shared.name) ? shared.name : "")
                || (isValidLnsName(w.name) ? w.name : "")
            if (name) kept.name = name
            var source = safeSource(shared.source) || safeSource(w.source)
            if (source) kept.source = source
            var holdPath = safeSource(shared.holdPath) || safeSource(w.holdPath)
            if (holdPath) kept.holdPath = holdPath
            kept.mine = true
            next.push(kept)
            replaced = true
        } else {
            next.push(w)
        }
    }
    if (!replaced) return merge(works, shared, true)
    return merge(next, null, true)
}

// If the card CID is not in local manifests, use the stored CID with the
// same dataset size (the one Share actually wrote).
function adoptStoredCid(work, found) {
    if (!work || !found || !found.length) return work
    var cid = cleanText(work.cid, 200)
    var i
    for (i = 0; i < found.length; i++) {
        if (found[i].cid === cid) return work
    }
    var want = typeof work.size === "number" ? work.size : 0
    if (want <= 0) return work
    var picked = ""
    for (i = 0; i < found.length; i++) {
        if (found[i].size === want) {
            picked = found[i].cid
            break
        }
    }
    if (!picked || picked === cid) return work
    var next = {}
    var key
    for (key in work) next[key] = work[key]
    next.cid = picked
    return next
}

function shareHit(bytes, want, filename) {
    var s = String(bytes || "")
    if (!s.length) return false
    var ext = extensionOf(filename)
    if (ext === "pdf") {
        if (!isPdf(s)) return false
        if (want > 0 && s.length < want) return false
        return true
    }
    if (ext === "epub") {
        if (!isEpubBytes(s)) return false
        if (want > 0 && s.length < want) return false
        return true
    }
    if (want > 0 && s.length !== want) return false
    return true
}

function matches(work, query) {
    var q = cleanText(query, 80).toLowerCase()
    if (!q) return true
    var blob = (work.title + " " + work.author + " " + work.kind
                + (work.name ? (" " + work.name) : "")).toLowerCase()
    return blob.indexOf(q) >= 0
}

// The catalog is written as plain ASCII, so one character is one byte and it
// can be cut into upload pieces anywhere.
function catalogDocument(works) {
    var list = []
    var i
    for (i = 0; i < (works || []).length; i++) {
        var w = works[i]
        if (!w) continue
        // Delivery never carries dest, source, holdPath, or mine.
        var item = {
            id: w.id,
            title: w.title,
            author: w.author,
            kind: w.kind,
            filename: fileNameOf(w.filename) || w.filename,
            cid: w.cid,
            size: w.size,
            addedAt: w.addedAt
        }
        var chain = validChainCid(w.chain)
        if (chain) item.chain = chain
        var name = isValidLnsName(w.name) ? w.name : ""
        if (name) item.name = name
        list.push(item)
    }
    var text = JSON.stringify({ kind: "parallel-shelf", version: 1, works: list })
    return text.replace(/[\u007f-\uffff]/g, function (ch) {
        return "\\u" + ("0000" + ch.charCodeAt(0).toString(16)).slice(-4)
    })
}

function shelfDocument(works) {
    var list = []
    var i
    for (i = 0; i < (works || []).length; i++) {
        var w = works[i]
        if (!w) continue
        var item = {
            id: w.id,
            title: w.title,
            author: w.author,
            kind: w.kind,
            filename: w.filename,
            cid: w.cid,
            size: w.size,
            addedAt: w.addedAt
        }
        var chain = validChainCid(w.chain)
        if (chain) item.chain = chain
        var name = isValidLnsName(w.name) ? w.name : ""
        if (name) item.name = name
        if (w.mine) item.mine = true
        list.push(item)
    }
    var text = JSON.stringify({ kind: "parallel-shelf", version: 1, works: list })
    return text.replace(/[\u007f-\uffff]/g, function (ch) {
        return "\\u" + ("0000" + ch.charCodeAt(0).toString(16)).slice(-4)
    })
}

function split(text, size) {
    var parts = []
    var i
    for (i = 0; i < text.length; i += size) parts.push(text.substring(i, i + size))
    if (!parts.length) parts.push("")
    return parts
}

// Codex block size (uploadInit). Backpack uses 512 KiB over 128 KiB on HTTP;
// QML IPC cannot carry that as one string, so pieces stay IPC_PIECE.
var BLOCK = 65536
var BIG_BLOCK = 524288
var IPC_PIECE = 8192

function blockSizeFor(n) {
    return n > 131072 ? BIG_BLOCK : BLOCK
}

// Basecamp does not set QML_XHR_ALLOW_FILE_READ. An async file:// GET then
// never reaches readyState 4, which left Share stuck on the first bar.
function fileXhrAllowed() {
    try {
        var req = new XMLHttpRequest()
        req.open("GET", "file:///tmp/parallel-shelf-xhr-probe", false)
        req.send()
        // send() itself does not throw when file:// GET is disabled. Reading
        // the body does (Invalid state). Async GET then never reaches
        // readyState 4, which is the Share hang at the first bar.
        return req.readyState === 4 && req.responseText !== undefined
    } catch (e) {
        return false
    }
}

// One IPC piece of a Uint8Array (or a one-character-per-byte string), as the
// raw string uploadChunk takes.
function chunkOf(view, start, size) {
    if (!view) return ""
    var n = view.length
    if (start >= n) return ""
    var end = start + size
    if (end > n) end = n
    var parts = []
    var i
    for (i = start; i < end; i++) {
        var b = view.charCodeAt ? view.charCodeAt(i) : view[i]
        parts.push(String.fromCharCode(b & 255))
    }
    return parts.join("")
}

// Tests can read the file this way when QML_XHR_ALLOW_FILE_READ is set.
// Basecamp does not set it, so loadFile never reaches readyState 4 there.
function loadFile(path, done) {
    var req = new XMLHttpRequest()
    req.onreadystatechange = function () {
        if (req.readyState !== 4) return
        var view = null
        try {
            if (req.response && req.response.byteLength !== undefined)
                view = new Uint8Array(req.response)
        } catch (e) {
        }
        if (!view) {
            var text = req.responseText
            if (text) {
                view = new Uint8Array(text.length)
                var i
                for (i = 0; i < text.length; i++) view[i] = text.charCodeAt(i) & 255
            }
        }
        // A missing file:// often answers 0 with no bytes. A real empty file
        // is not something we can add, so both are "not found".
        if ((req.status !== 200 && req.status !== 0) || !view || view.length === 0) {
            done(null)
            return
        }
        done(view)
    }
    try {
        req.open("GET", "file://" + path, true)
        try { req.responseType = "arraybuffer" } catch (e2) {}
        try { if (req.overrideMimeType) req.overrideMimeType("text/plain; charset=x-user-defined") } catch (e3) {}
        req.send()
    } catch (e) {
        done(null)
    }
}

// Cuts a book into screens of text, at a line break where there is one.
function paginate(text, size) {
    var s = String(text || "").replace(/\r\n?/g, "\n")
    var pages = []
    var at = 0
    while (at < s.length) {
        var end = Math.min(at + size, s.length)
        if (end < s.length) {
            var brk = s.lastIndexOf("\n", end - 1)
            if (brk > at + size / 2) end = brk + 1
            else {
                var space = s.lastIndexOf(" ", end - 1)
                if (space > at + size / 2) end = space + 1
            }
        }
        pages.push(s.substring(at, end))
        at = end
    }
    return pages
}

function escapeAscii(text) {
    return text.replace(/[\u007f-\uffff]/g, function (ch) {
        return "\\u" + ("0000" + ch.charCodeAt(0).toString(16)).slice(-4)
    })
}

function publicWork(w) {
    if (!w) return null
    var title = cleanText(w.title, TITLE_MAX)
    var filename = fileNameOf(w.filename) || cleanText(w.filename, 180)
    var cid = cleanText(w.cid, 200)
    var kind = kindOf(filename)
    var id = safeId(w.id)
    if (!title || !cid || !kind || !id) return null
    var item = {
        id: id,
        title: title,
        author: cleanText(w.author, AUTHOR_MAX) || "Unknown author",
        kind: kind,
        filename: filename,
        cid: cid,
        size: typeof w.size === "number" && w.size >= 0 ? w.size : 0,
        addedAt: stampAddedAt(w.addedAt)
    }
    var chain = validChainCid(w.chain)
    if (chain) item.chain = chain
    var name = isValidLnsName(w.name) ? w.name : ""
    if (name) item.name = name
    return item
}

function cidSetOf(spec) {
    var set = {}
    if (!spec) return set
    if (Array.isArray(spec)) {
        var i
        for (i = 0; i < spec.length; i++) {
            var c = cleanText(spec[i], 200)
            if (c) set[c] = true
        }
        return set
    }
    if (typeof spec === "object") {
        var k
        for (k in spec) {
            if (Object.prototype.hasOwnProperty.call(spec, k) && spec[k]) {
                var clean = cleanText(k, 200)
                if (clean) set[clean] = true
            }
        }
    }
    return set
}

// Builds a Delivery message announcing the catalog CID and (optionally) a
// capped set of works inline. Keeps kind:"shelf" and cid at the top level so
// 0.1.x installs still parse it; 0.2.0 fills the shelf even when the catalog
// CID cannot be fetched from Storage.
// Delivery max message size is 150 KiB on logos.dev / logos.test; we cap at
// DELIVERY_WORKS_MAX entries and DELIVERY_BYTES_MAX bytes (32 KiB) for margin.
// Priority order within the cap: own shared works first, F9 kept works second,
// then others (newest-first within each tier).
function catalogPointer(cid, works, priority) {
    cid = cleanText(cid, 200)
    if (!works || !works.length) {
        return JSON.stringify({ kind: "shelf", cid: cid })
    }
    var ownSet = cidSetOf(priority && priority.ownCids)
    var keptSet = cidSetOf(priority && priority.keptCids)
    var deduped = uniqueCid(works)
    var own = []
    var kept = []
    var other = []
    var i
    for (i = 0; i < deduped.length; i++) {
        var w = deduped[i]
        if (!w) continue
        var wcid = cleanText(w.cid, 200)
        if (w.mine === true || (wcid && ownSet[wcid])) own.push(w)
        else if (w.kept === true || (wcid && keptSet[wcid])) kept.push(w)
        else other.push(w)
    }
    var tiers = [byAddTime(own), byAddTime(kept), byAddTime(other)]
    var picked = []
    var base = escapeAscii(JSON.stringify({ kind: "shelf", cid: cid, works: [] }))
    var used = base.length
    var t
    for (t = 0; t < tiers.length && picked.length < DELIVERY_WORKS_MAX; t++) {
        var list = tiers[t]
        for (i = list.length - 1; i >= 0 && picked.length < DELIVERY_WORKS_MAX; i--) {
            var entry = publicWork(list[i])
            if (!entry) continue
            var encoded = escapeAscii(JSON.stringify(entry))
            var addLen = encoded.length + (picked.length > 0 ? 1 : 0)
            if (used + addLen > DELIVERY_BYTES_MAX) continue
            picked.push(entry)
            used += addLen
        }
    }
    if (!picked.length) {
        return JSON.stringify({ kind: "shelf", cid: cid })
    }
    picked = byAddTime(picked)
    return escapeAscii(JSON.stringify({ kind: "shelf", cid: cid, works: picked }))
}

function readJson(text) {
    if (!text || typeof text !== "string") return null
    try {
        var obj = JSON.parse(text)
        return obj && typeof obj === "object" ? obj : null
    } catch (e) {
        return null
    }
}

// Parses a Delivery announcement (0.2.0 pointer+works or 0.1.x pointer-only),
// from plain JSON or base64. Returns { cid, works } or null.
function readAnnouncement(body) {
    var obj = readJson(body) || readJson(b64decode(body))
    if (!obj || obj.kind !== "shelf" || typeof obj.cid !== "string") return null
    var cid = cleanText(obj.cid, 200)
    var listed = []
    if (Array.isArray(obj.works)) {
        listed = merge(obj.works, null, false)
    }
    if (!cid && !listed.length) return null
    return { cid: cid, works: listed }
}

// The address in a "the catalog is here" message, or "" if it is not one.
// Delivery hands the body over as text or as base64, depending on the path.
function readPointer(body) {
    var ann = readAnnouncement(body)
    return ann ? ann.cid : ""
}

// The works in a catalog document, cleaned, or null if it is not one.
function readCatalog(text, keepSource) {
    var obj = readJson(text)
    if (!obj || obj.kind !== "parallel-shelf" || !obj.works || obj.works.length === undefined) return null
    return merge(obj.works, null, !!keepSource)
}

function isText(filename) {
    var ext = extensionOf(filename)
    return ext === "txt" || ext === "md"
}

// A module call answers with { success, value, error }, with a bare true or
// false, or with a bare value. This turns all three into { ok, value, error }.
function readResult(payload) {
    var r = readResultOnce(payload)
    // Basecamp 0.4.1 hands parallel_shelf_core's reply() JSON back as the
    // value, in or out of an envelope: peel it, or every core path reads as
    // '{"error":…}' and holds, Open and page pictures all fail.
    var inner = r.ok ? coreReply(r.value) : null
    return inner || r
}

function readResultOnce(payload) {
    if (payload === null || payload === undefined) return { ok: false, value: null, error: "no answer" }
    var text = payload
    if (typeof payload !== "string") {
        try {
            text = JSON.stringify(payload)
        } catch (e) {
            text = String(payload)
        }
    }
    var parsed
    try {
        parsed = JSON.parse(text)
    } catch (e2) {
        return { ok: text.length > 0, value: text, error: text.length ? "" : "no answer" }
    }
    if (parsed && typeof parsed === "object" && (typeof parsed.success === "boolean" || parsed.error)) {
        return {
            ok: parsed.success === true,
            value: parsed.value !== undefined ? parsed.value : null,
            error: parsed.error ? String(parsed.error) : ""
        }
    }
    if (parsed === false) return { ok: false, value: false, error: "" }
    return { ok: true, value: parsed, error: "" }
}

// The exact shape parallel_shelf_core's reply() writes, or null.
function coreReply(value) {
    var k
    for (k = 0; k < 2 && typeof value === "string" && value.charAt(0) === '"'; k++) {
        try { value = JSON.parse(value) } catch (e0) { return null }
    }
    if (typeof value !== "string" || value.charAt(0) !== "{") return null
    var o
    try { o = JSON.parse(value) } catch (e) { return null }
    if (!o || typeof o !== "object" || typeof o.success !== "boolean"
            || !("value" in o) || !("error" in o)) return null
    return { ok: o.success === true, value: o.value !== undefined ? o.value : null,
             error: o.error ? String(o.error) : "" }
}

// Basecamp sometimes JSON-quotes a result once or twice. Peel those layers.
function unwrapJson(raw) {
    var v = raw
    var i
    for (i = 0; i < 3; i++) {
        if (v === null || v === undefined) return null
        if (typeof v !== "string") break
        var s = v.replace(/^\s+|\s+$/g, "")
        if (!s) return null
        try { v = JSON.parse(s) } catch (e) { return v }
    }
    return v
}

// Logos Storage manifests(): an array of { cid, datasetSize, … }, sometimes
// wrapped in a result object or quoted. Used to see that an upload finished
// when the storageUploadDone event never arrives.
// Mac Basecamp 0.3.2 ui_qml delivers Storage events as a JSON string, a
// one-element list, or the object itself. Share never needed this: each
// uploadChunk is a callVia answer. Open pieces arrive here.
function eventPayload(data) {
    if (data === null || data === undefined) return null
    if (typeof data === "string") return unwrapJson(data)
    if (typeof data === "object") {
        if (data.chunk || data.sessionId || data.manifest
                || data.success !== undefined || data.cid || data.bytes !== undefined
                || data.messageHash !== undefined || data.error !== undefined)
            return data
        if (data.length !== undefined && data.length > 0) {
            var first = data[0]
            if (typeof first === "string") return unwrapJson(first)
            if (first && typeof first === "object") return first
        }
    }
    return null
}

function listedCids(raw) {
    var v = unwrapJson(raw)
    if (v && typeof v === "object" && v.value !== undefined) v = unwrapJson(v.value)
    var arr = []
    if (v && v.length !== undefined && typeof v !== "string") arr = v
    else if (v && v.manifests && v.manifests.length !== undefined) arr = v.manifests
    var out = []
    var i
    for (i = 0; i < arr.length; i++) {
        var m = arr[i]
        var cid = ""
        var size = 0
        if (typeof m === "string") cid = m
        else if (m && typeof m === "object") {
            cid = m.cid || m.manifestCid || m.id || ""
            size = m.datasetSize || m.size || 0
        }
        if (cid) out.push({ cid: String(cid), size: size })
    }
    return out
}

// "Already started" and the like are not failures for us.
function alreadyDone(error) {
    var s = String(error || "").toLowerCase()
    return s.indexOf("already") >= 0 || s.indexOf("exist") >= 0 || s.indexOf("running") >= 0
}

// Delivery 0.4.0: start() while another start of the shared node runs.
function startInProgress(error) {
    return String(error || "").toLowerCase().indexOf("in progress") >= 0
}

// Delivery 0.4.0: subscribe/send before the node has finished starting.
function notStartedYet(error) {
    return String(error || "").toLowerCase().indexOf("not started") >= 0
}

function isTimeoutError(error) {
    var s = String(error || "").toLowerCase()
    return s.indexOf("timeout") >= 0 || s.indexOf("timed out") >= 0
}

// Mac Storage 3.0.2 returns this from exists, downloadToUrl, downloadChunks
// and downloadManifest when the node is already up. Never a fetch failure.
function alreadyInitialized(error) {
    if (error === null || error === undefined) return false
    var s = String(error)
    if (typeof error === "object") {
        try { s = JSON.stringify(error) } catch (e) { s = String(error) }
    }
    s = s.toLowerCase().replace(/\s+/g, " ")
    if (s.indexOf("already initialized") >= 0) return true
    if (s.indexOf("context already") >= 0) return true
    return s.indexOf("initialized") >= 0 && s.indexOf("already") >= 0
}

function storageNoise(result, raw) {
    if (alreadyInitialized(raw)) return true
    if (!result || typeof result !== "object") return alreadyInitialized(result)
    return alreadyInitialized(result.error) || alreadyInitialized(result.value)
        || alreadyInitialized(result.message)
}

// Base64 to a string of raw bytes, one character per byte.
var B64 = null

function b64table() {
    var chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    var table = []
    var i
    for (i = 0; i < 128; i++) table.push(-1)
    for (i = 0; i < chars.length; i++) table[chars.charCodeAt(i)] = i
    return table
}

function b64encode(bytes) {
    var chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    var s = String(bytes || "")
    var out = ""
    var parts = []
    var i
    for (i = 0; i < s.length; i += 3) {
        var a = s.charCodeAt(i) & 255
        var b = i + 1 < s.length ? (s.charCodeAt(i + 1) & 255) : 0
        var c = i + 2 < s.length ? (s.charCodeAt(i + 2) & 255) : 0
        out += chars.charAt(a >> 2)
        out += chars.charAt(((a & 3) << 4) | (b >> 4))
        out += i + 1 < s.length ? chars.charAt(((b & 15) << 2) | (c >> 6)) : "="
        out += i + 2 < s.length ? chars.charAt(c & 63) : "="
        if (out.length > 8192) {
            parts.push(out)
            out = ""
        }
    }
    parts.push(out)
    return parts.join("")
}

function b64decode(input) {
    if (!B64) B64 = b64table()
    var s = String(input || "").replace(/[^A-Za-z0-9+/]/g, "")
    var parts = []
    var out = ""
    var i
    for (i = 0; i + 1 < s.length; i += 4) {
        var a = B64[s.charCodeAt(i)]
        var b = B64[s.charCodeAt(i + 1)]
        var c = i + 2 < s.length ? B64[s.charCodeAt(i + 2)] : -1
        var d = i + 3 < s.length ? B64[s.charCodeAt(i + 3)] : -1
        out += String.fromCharCode((a << 2) | (b >> 4))
        if (c >= 0) out += String.fromCharCode(((b & 15) << 4) | (c >> 2))
        if (d >= 0) out += String.fromCharCode(((c & 3) << 6) | d)
        if (out.length > 8192) {
            parts.push(out)
            out = ""
        }
    }
    parts.push(out)
    return parts.join("")
}

// Raw bytes to text. Storage hands back bytes; books and titles are UTF-8.
function utf8decode(bytes) {
    var s = String(bytes || "")
    var out = ""
    var i = 0
    if (s.charCodeAt(0) === 0xef && s.charCodeAt(1) === 0xbb && s.charCodeAt(2) === 0xbf) i = 3
    while (i < s.length) {
        var b0 = s.charCodeAt(i) & 255
        var need = b0 < 0x80 ? 0 : b0 >= 0xc2 && b0 < 0xe0 ? 1 : b0 >= 0xe0 && b0 < 0xf0 ? 2 : b0 >= 0xf0 && b0 < 0xf5 ? 3 : -1
        if (need < 0 || i + need >= s.length) {
            out += "\ufffd"
            i++
            continue
        }
        var code = need === 0 ? b0 : need === 1 ? b0 & 0x1f : need === 2 ? b0 & 0x0f : b0 & 0x07
        var k
        var bad = false
        for (k = 1; k <= need; k++) {
            var bk = s.charCodeAt(i + k) & 255
            if ((bk & 0xc0) !== 0x80) {
                bad = true
                break
            }
            code = (code << 6) | (bk & 0x3f)
        }
        if (bad) {
            out += "\ufffd"
            i++
            continue
        }
        i += need + 1
        if (code > 0xffff) {
            code -= 0x10000
            out += String.fromCharCode(0xd800 + (code >> 10), 0xdc00 + (code & 0x3ff))
        } else {
            out += String.fromCharCode(code)
        }
    }
    return out
}

var CHOOSE_AGAIN = "This file is no longer on this computer. Choose file again to add it."
var OFFLINE_BOOK = "Nobody who has this book is online right now. Try again later."
var STALLED_BOOK = "No one who has this book is reachable right now. Try again later."

function sizeLabel(bytes) {
    if (typeof bytes !== "number" || bytes !== bytes || bytes <= 0) return ""
    if (bytes < 1000) return bytes + " B"
    if (bytes < 1000000) return (Math.round(bytes / 100) / 10) + " KB"
    return (Math.round(bytes / 100000) / 10) + " MB"
}

function clock(ms) {
    if (typeof ms !== "number" || ms !== ms || ms < 0) ms = 0
    var total = Math.floor(ms / 1000)
    var h = Math.floor(total / 3600)
    var m = Math.floor((total % 3600) / 60)
    var s = total % 60
    var mm = h && m < 10 ? "0" + m : String(m)
    return (h ? h + ":" : "") + mm + ":" + (s < 10 ? "0" + s : s)
}

var RECENT_MAX = 30
var SHORT_MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                    "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

function kindLabel(filename) {
    var k = kindOf(filename)
    if (k === "audiobook") return "Audiobook"
    if (k === "book") return "Book"
    return ""
}

function modifiedMs(value) {
    if (value === null || value === undefined || value === "") return 0
    if (typeof value === "number") {
        if (value !== value || value <= 0) return 0
        return value < 1e11 ? Math.floor(value * 1000) : Math.floor(value)
    }
    if (typeof value === "object" && typeof value.getTime === "function") {
        var t = value.getTime()
        return (t !== t || t <= 0) ? 0 : Math.floor(t)
    }
    var parsed = Date.parse(String(value))
    if (parsed !== parsed || parsed <= 0) return 0
    return Math.floor(parsed)
}

function pad2(n) {
    return n < 10 ? "0" + n : String(n)
}

function formatFileDate(value, nowMs) {
    var ms = modifiedMs(value)
    if (!ms) return ""
    var d = new Date(ms)
    if (d.getTime() !== d.getTime()) return ""
    var now = (nowMs !== undefined && nowMs !== null) ? new Date(nowMs) : new Date()
    var y = d.getFullYear()
    var m = d.getMonth()
    var day = d.getDate()
    if (y === now.getFullYear() && m === now.getMonth() && day === now.getDate()) {
        var h24 = d.getHours()
        var ampm = h24 >= 12 ? "PM" : "AM"
        var h12 = h24 % 12
        if (h12 === 0) h12 = 12
        return "Today " + h12 + ":" + pad2(d.getMinutes()) + " " + ampm
    }
    if (y === now.getFullYear()) {
        return SHORT_MONTHS[m] + " " + day
    }
    return y + "-" + pad2(m + 1) + "-" + pad2(day)
}

function compareNames(a, b) {
    var an = String(a || "").toLowerCase()
    var bn = String(b || "").toLowerCase()
    if (an < bn) return -1
    if (an > bn) return 1
    var ar = String(a || "")
    var br = String(b || "")
    if (ar < br) return -1
    if (ar > br) return 1
    return 0
}

function comparePickerFiles(a, b) {
    var am = a.modifiedMs || 0
    var bm = b.modifiedMs || 0
    if (am > 0 && bm > 0 && am !== bm) return bm - am
    if (am > 0 && !bm) return -1
    if (!am && bm > 0) return 1
    return compareNames(a.name, b.name)
}

function pickerSearchTerm(query) {
    return String(query === null || query === undefined ? "" : query).replace(/^\s+|\s+$/g, "")
}

function pickerEmptyText(query, waiting) {
    if (waiting) return "Looking for files\u2026"
    var q = pickerSearchTerm(query)
    if (q) return "Nothing here matches \u201c" + q + "\u201d"
    return "Nothing to choose here."
}

function normalizePickerEntry(raw, nowMs) {
    if (!raw || typeof raw !== "object") return null
    var name = String(raw.name || "")
    if (!name) return null
    var isDir = !!raw.dir
    var path = pathOf(raw.path || "")
    if (!path) return null
    // Apple Books stores each EPUB as a folder named *.epub: list it as a book.
    if (isDir && isEpub(name)) isDir = false
    if (isDir) {
        return {
            rowType: "folder",
            name: name,
            path: path,
            dir: true,
            size: 0,
            modifiedMs: 0,
            kind: "",
            sizeText: "",
            dateText: "",
            folderLabel: ""
        }
    }
    var kind = kindLabel(name)
    if (!kind) return null
    var size = (typeof raw.size === "number" && raw.size === raw.size && raw.size > 0) ? raw.size : 0
    var modRaw = raw.modified !== undefined ? raw.modified : (raw.mtime !== undefined ? raw.mtime : raw.modifiedMs)
    var mod = modifiedMs(modRaw)
    var folderLabel = String(raw.folderLabel || "")
    return {
        rowType: "file",
        name: name,
        path: path,
        dir: false,
        size: size,
        modifiedMs: mod,
        kind: kind,
        sizeText: sizeLabel(size),
        dateText: formatFileDate(mod, nowMs),
        folderLabel: folderLabel
    }
}

// Picker rows for a single folder: supported files first (newest first, or A-Z
// when dates are absent), then a quiet "Folders" heading and folders A-Z.
// Unsupported file types stay hidden.
function pickerRows(entries, query, nowMs) {
    var q = pickerSearchTerm(query).toLowerCase()
    var files = []
    var folders = []
    var i
    for (i = 0; i < (entries || []).length; i++) {
        var row = normalizePickerEntry(entries[i], nowMs)
        if (!row) continue
        if (q && row.name.toLowerCase().indexOf(q) < 0) continue
        if (row.rowType === "folder") folders.push(row)
        else files.push(row)
    }
    files.sort(comparePickerFiles)
    folders.sort(function (a, b) { return compareNames(a.name, b.name) })
    var out = files.slice(0)
    if (folders.length > 0) {
        out.push({
            rowType: "heading",
            name: "Folders",
            path: "",
            dir: false,
            size: 0,
            modifiedMs: 0,
            kind: "",
            sizeText: "",
            dateText: "",
            folderLabel: ""
        })
        for (i = 0; i < folders.length; i++) out.push(folders[i])
    }
    return out
}

// Picker rows for Recent books: up to `limit` (default 30) newest supported
// files across Downloads, Desktop and Documents, deduped by path.
function recentPickerRows(entries, query, limit, nowMs) {
    var cap = (typeof limit === "number" && limit > 0) ? Math.floor(limit) : RECENT_MAX
    var q = pickerSearchTerm(query).toLowerCase()
    var seen = {}
    var files = []
    var i
    for (i = 0; i < (entries || []).length; i++) {
        var row = normalizePickerEntry(entries[i], nowMs)
        if (!row || row.rowType !== "file") continue
        if (seen[row.path]) continue
        seen[row.path] = true
        if (!row.folderLabel) {
            var slash = row.path.lastIndexOf("/")
            var parentDir = slash > 0 ? row.path.substring(0, slash) : ""
            row.folderLabel = parentDir ? fileNameOf(parentDir) : ""
        }
        files.push(row)
    }
    files.sort(comparePickerFiles)
    if (files.length > cap) files = files.slice(0, cap)
    if (!q) return files
    var filtered = []
    for (i = 0; i < files.length; i++) {
        if (files[i].name.toLowerCase().indexOf(q) >= 0)
            filtered.push(files[i])
    }
    return filtered
}

// Moves selection index by +1 or -1, skipping non-selectable heading rows.
function nextSelectableRow(rows, current, delta) {
    var list = rows || []
    var n = list.length
    if (!n) return -1
    var step = delta < 0 ? -1 : 1
    var i
    if (current < 0 || current >= n) {
        i = step > 0 ? 0 : n - 1
    } else {
        i = current + step
    }
    while (i >= 0 && i < n) {
        if (list[i] && list[i].rowType !== "heading") return i
        i += step
    }
    if (current >= 0 && current < n && list[current] && list[current].rowType !== "heading")
        return current
    return -1
}

function clampFontSize(px) {
    var n = Math.round(Number(px))
    if (n !== n || n <= 0) return TEXT_FONT_DEFAULT
    if (n < TEXT_FONT_MIN) return TEXT_FONT_MIN
    if (n > TEXT_FONT_MAX) return TEXT_FONT_MAX
    return n
}

function readPositions(raw) {
    var obj = readJson(String(raw || ""))
    if (!obj || typeof obj !== "object" || Array.isArray(obj)) return {}
    var out = {}
    var keys = Object.keys(obj)
    var i
    for (i = 0; i < keys.length; i++) {
        var cid = cleanText(keys[i], 200)
        var rec = obj[keys[i]]
        if (!cid || !rec || typeof rec !== "object") continue
        var ch = Math.max(0, Math.floor(Number(rec.chapter) || 0))
        var blk = Math.max(0, Math.floor(Number(rec.block) || 0))
        var part = Math.max(0, Math.floor(Number(rec.part) || 0))
        var at = Math.max(0, Math.floor(Number(rec.updatedAt) || 0))
        var entry = { chapter: ch, block: blk, updatedAt: at }
        if (part > 0) entry.part = part
        var w = Math.max(0, Math.round(Number(rec.width) || 0))
        if (w > 0 && rec.screen !== undefined && rec.screen !== null && Number(rec.screen) >= 0) {
            entry.screen = Math.max(0, Math.floor(Number(rec.screen) || 0))
            entry.width = w
        }
        out[cid] = entry
    }
    return out
}

function positionFor(raw, cid) {
    var key = cleanText(cid, 200)
    if (!key) return null
    var map = readPositions(raw)
    if (!Object.prototype.hasOwnProperty.call(map, key)) return null
    var pos = { chapter: map[key].chapter, block: map[key].block }
    if (map[key].part > 0) pos.part = map[key].part
    if (map[key].width > 0 && map[key].screen !== undefined) {
        pos.screen = map[key].screen
        pos.width = map[key].width
    }
    return pos
}

function savePosition(raw, cid, chapter, block, nowMs, part, screen, width) {
    var key = cleanText(cid, 200)
    var map = readPositions(raw)
    if (!key) return JSON.stringify(map)
    var ch = Math.max(0, Math.floor(Number(chapter) || 0))
    var blk = Math.max(0, Math.floor(Number(block) || 0))
    var p = Math.max(0, Math.floor(Number(part) || 0))
    var ts = (nowMs !== undefined && nowMs !== null) ? Math.floor(Number(nowMs) || 0) : Date.now()
    var rec = { chapter: ch, block: blk, updatedAt: ts }
    if (p > 0) rec.part = p
    var w = (width !== undefined && width !== null) ? Math.max(0, Math.round(Number(width) || 0)) : 0
    if (w > 0 && screen !== undefined && screen !== null && Number(screen) >= 0) {
        rec.screen = Math.max(0, Math.floor(Number(screen) || 0))
        rec.width = w
    }
    map[key] = rec
    var keys = Object.keys(map)
    if (keys.length > POSITIONS_MAX) {
        keys.sort(function (a, b) {
            return (map[a].updatedAt || 0) - (map[b].updatedAt || 0)
        })
        var drop = keys.length - POSITIONS_MAX
        var i
        for (i = 0; i < drop; i++) delete map[keys[i]]
    }
    return JSON.stringify(map)
}

function removePosition(raw, cid) {
    var key = cleanText(cid, 200)
    var map = readPositions(raw)
    if (key && Object.prototype.hasOwnProperty.call(map, key))
        delete map[key]
    return JSON.stringify(map)
}

// Filename fallback for the Add form: drop extension, turn _ / - runs into
// spaces, drop Project Gutenberg noise (pg1342, noimages, images, trailing
// numeric ids), collapse spaces, and Title Case only if the result is all
// lower case (keeping small words lower except the first word).
function titleFromFilename(raw) {
    var base = fileNameOf(String(raw === null || raw === undefined ? "" : raw).replace(/\/+$/, ""))
    if (!base) return ""
    var dot = base.lastIndexOf(".")
    if (dot > 0) base = base.substring(0, dot)
    base = base.replace(/[_-]+/g, " ")
    var rawTokens = cleanText(base, 400).split(" ")
    var tokens = []
    var i
    for (i = 0; i < rawTokens.length; i++) {
        var tok = rawTokens[i]
        if (!tok) continue
        var low = tok.toLowerCase()
        if (low === "noimages" || low === "images") continue
        if (/^pg\d+$/.test(low)) continue
        tokens.push(tok)
    }
    while (tokens.length > 1 && /^\d+$/.test(tokens[tokens.length - 1]))
        tokens.pop()
    var joined = tokens.join(" ")
    if (!joined) return ""
    if (joined === joined.toLowerCase() && joined !== joined.toUpperCase()) {
        var small = { "and": true, "of": true, "the": true, "a": true, "to": true, "in": true }
        for (i = 0; i < tokens.length; i++) {
            var w = tokens[i]
            if (i > 0 && small[w]) continue
            if (w.length > 0)
                tokens[i] = w.charAt(0).toUpperCase() + w.substring(1)
        }
        joined = tokens.join(" ")
    }
    return cleanText(joined, TITLE_MAX)
}

function readOverrides(raw) {
    var obj = typeof raw === "string" ? readJson(raw) : raw
    if (!obj || typeof obj !== "object" || Array.isArray(obj)) return {}
    var keys = Object.keys(obj)
    var out = {}
    var i
    for (i = 0; i < keys.length; i++) {
        var cid = cleanText(keys[i], 200)
        var rec = obj[keys[i]]
        if (!cid || !rec || typeof rec !== "object") continue
        var hasTitle = rec.title !== undefined && rec.title !== null
        var hasAuthor = rec.author !== undefined && rec.author !== null
        var title = hasTitle ? cleanText(rec.title, TITLE_MAX) : ""
        var author = hasAuthor ? cleanText(rec.author, AUTHOR_MAX) : ""
        if (!title && !author) continue
        var entry = {}
        if (title) entry.title = title
        if (hasAuthor) entry.author = author
        out[cid] = entry
    }
    var outKeys = Object.keys(out)
    if (outKeys.length > OVERRIDES_MAX) {
        var drop = outKeys.length - OVERRIDES_MAX
        for (i = 0; i < drop; i++) delete out[outKeys[i]]
    }
    return out
}

function setOverride(raw, cid, title, author) {
    var key = cleanText(cid, 200)
    var map = readOverrides(raw)
    if (!key) return JSON.stringify(map)
    var t = cleanText(title, TITLE_MAX)
    var a = cleanText(author, AUTHOR_MAX)
    if (Object.prototype.hasOwnProperty.call(map, key))
        delete map[key]
    if (!t && !a)
        return JSON.stringify(map)
    map[key] = { title: t, author: a }
    var keys = Object.keys(map)
    if (keys.length > OVERRIDES_MAX) {
        var drop = keys.length - OVERRIDES_MAX
        var i
        for (i = 0; i < drop; i++) delete map[keys[i]]
    }
    return JSON.stringify(map)
}

function removeOverride(raw, cid) {
    var key = cleanText(cid, 200)
    var map = readOverrides(raw)
    if (key && Object.prototype.hasOwnProperty.call(map, key))
        delete map[key]
    return JSON.stringify(map)
}

function _applyOverrideMap(work, map) {
    if (!work || typeof work !== "object" || !work.cid) return work
    var key = cleanText(work.cid, 200)
    if (!key || !Object.prototype.hasOwnProperty.call(map, key)) return work
    var ov = map[key]
    if (!ov || (!ov.title && !ov.author)) return work
    var copy = {}
    var k
    for (k in work) copy[k] = work[k]
    copy.originalTitle = work.originalTitle || work.title
    copy.originalAuthor = work.originalAuthor || work.author
    if (ov.title) copy.title = ov.title
    if (ov.author !== undefined) copy.author = ov.author || "Unknown author"
    copy.edited = true
    return copy
}

function applyOverride(work, rawOrMap) {
    if (!work || typeof work !== "object" || !work.cid) return work
    return _applyOverrideMap(work, readOverrides(rawOrMap))
}

function applyOverrides(works, rawOrMap) {
    var list = works || []
    var map = readOverrides(rawOrMap)
    if (!Object.keys(map).length) return list.slice(0)
    var out = []
    var i
    for (i = 0; i < list.length; i++)
        out.push(_applyOverrideMap(list[i], map))
    return out
}

function readWithdrawn(raw) {
    var arr = Array.isArray(raw) ? raw : readJson(String(raw || ""))
    if (!Array.isArray(arr)) return []
    var out = []
    var seen = {}
    var i
    for (i = 0; i < arr.length; i++) {
        var cid = cleanText(arr[i], 200)
        if (!cid || seen[cid]) continue
        seen[cid] = true
        out.push(cid)
    }
    if (out.length > WITHDRAWN_MAX)
        out = out.slice(out.length - WITHDRAWN_MAX)
    return out
}

function addWithdrawn(raw, cid) {
    var key = cleanText(cid, 200)
    var list = readWithdrawn(raw)
    if (!key) return JSON.stringify(list)
    var idx = list.indexOf(key)
    if (idx >= 0) list.splice(idx, 1)
    list.push(key)
    if (list.length > WITHDRAWN_MAX)
        list = list.slice(list.length - WITHDRAWN_MAX)
    return JSON.stringify(list)
}

function removeWithdrawn(raw, cid) {
    var key = cleanText(cid, 200)
    var list = readWithdrawn(raw)
    if (!key) return JSON.stringify(list)
    var out = []
    var i
    for (i = 0; i < list.length; i++) {
        if (list[i] !== key) out.push(list[i])
    }
    return JSON.stringify(out)
}

function isWithdrawn(rawOrList, cid) {
    var key = cleanText(cid, 200)
    if (!key) return false
    var list = readWithdrawn(rawOrList)
    return list.indexOf(key) >= 0
}

function filterWithdrawn(works, rawOrList) {
    var list = works || []
    var dropped = readWithdrawn(rawOrList)
    if (!dropped.length) return list.slice(0)
    var set = {}
    var i
    for (i = 0; i < dropped.length; i++) set[dropped[i]] = true
    var out = []
    for (i = 0; i < list.length; i++) {
        var w = list[i]
        if (!w) continue
        var cid = cleanText(w.cid, 200)
        if (cid && set[cid]) continue
        out.push(w)
    }
    return out
}

function readKept(raw) {
    var arr = Array.isArray(raw) ? raw : readJson(String(raw || ""))
    if (!Array.isArray(arr)) return []
    var out = []
    var seen = {}
    var i
    for (i = 0; i < arr.length; i++) {
        var item = publicWork(arr[i])
        if (!item || seen[item.cid]) continue
        seen[item.cid] = true
        out.push(item)
    }
    if (out.length > KEPT_MAX)
        out = out.slice(out.length - KEPT_MAX)
    return out
}

function addKept(raw, work) {
    var item = publicWork(work)
    var list = readKept(raw)
    if (!item) return JSON.stringify(list)
    var i
    var found = -1
    for (i = 0; i < list.length; i++) {
        if (list[i].cid === item.cid) {
            found = i
            break
        }
    }
    if (found >= 0) {
        var prev = list[found]
        if (prev.addedAt > 0 && (!item.addedAt || prev.addedAt < item.addedAt))
            item.addedAt = prev.addedAt
        list.splice(found, 1)
    }
    list.push(item)
    if (list.length > KEPT_MAX)
        list = list.slice(list.length - KEPT_MAX)
    return JSON.stringify(list)
}

function removeKept(raw, cid) {
    var key = cleanText(cid, 200)
    var list = readKept(raw)
    if (!key) return JSON.stringify(list)
    var out = []
    var i
    for (i = 0; i < list.length; i++) {
        if (list[i].cid !== key)
            out.push(list[i])
    }
    return JSON.stringify(out)
}

function isKeptCid(rawOrList, cid) {
    var key = cleanText(cid, 200)
    if (!key) return false
    var list = readKept(rawOrList)
    var i
    for (i = 0; i < list.length; i++) {
        if (list[i].cid === key) return true
    }
    return false
}

// Map a PDF page index (0-based) to the corresponding block index in pageBlocks.
function pdfPageToBlock(pageBlocks, page) {
    if (!pageBlocks || !pageBlocks.length) return 0
    var p = Math.max(0, Math.min(pageBlocks.length - 1, Math.floor(Number(page) || 0)))
    return Math.max(0, Math.floor(Number(pageBlocks[p]) || 0))
}

// Map a block index back to the PDF page index (0-based) whose range contains it.
function blockToPdfPage(pageBlocks, blockIndex) {
    if (!pageBlocks || !pageBlocks.length) return 0
    var b = Math.max(0, Math.floor(Number(blockIndex) || 0))
    var page = 0
    var i
    for (i = 0; i < pageBlocks.length; i++) {
        if (Number(pageBlocks[i]) <= b) page = i
        else break
    }
    return page
}

// ---- LEZ chain CID & LNS name helpers -------------------------------------

function base58Bytes(text) {
    if (typeof text !== "string" || !text.length) return null
    var bytes = []
    var i, j
    for (i = 0; i < text.length; i++) {
        var carry = B58_ALPHABET.indexOf(text.charAt(i))
        if (carry < 0) return null
        for (j = 0; j < bytes.length; j++) {
            carry += bytes[j] * 58
            bytes[j] = carry & 0xff
            carry >>= 8
        }
        while (carry > 0) {
            bytes.push(carry & 0xff)
            carry >>= 8
        }
    }
    for (i = 0; i < text.length && text.charAt(i) === "1"; i++) bytes.push(0)
    bytes.reverse()
    return bytes
}

function base58Encode(bytes) {
    if (!bytes || !bytes.length) return ""
    var zeros = 0
    while (zeros < bytes.length && bytes[zeros] === 0) zeros++
    var digits = [0]
    var i, j
    for (i = zeros; i < bytes.length; i++) {
        var carry = bytes[i] & 0xff
        for (j = 0; j < digits.length; j++) {
            carry += digits[j] << 8
            digits[j] = carry % 58
            carry = (carry - digits[j]) / 58
        }
        while (carry > 0) {
            digits.push(carry % 58)
            carry = Math.floor(carry / 58)
        }
    }
    var out = ""
    for (i = 0; i < zeros; i++) out += "1"
    var start = digits.length - 1
    while (start > 0 && digits[start] === 0) start--
    if (zeros < bytes.length) {
        for (i = start; i >= 0; i--) out += B58_ALPHABET.charAt(digits[i])
    }
    return out
}

// The manifest transaction hash (64 lowercase hex) inside a lez-chunk CID
// (CIDv1, multicodec 0x300c01, sha2-256 multihash, base58btc "z..."), or "".
function lezChunkHashFromCid(cid) {
    if (typeof cid !== "string" || cid.length < 2 || cid.length > 80 || cid.charAt(0) !== "z")
        return ""
    var raw = base58Bytes(cid.slice(1))
    if (!raw || raw.length !== LEZ_CHUNK_CID_PREFIX.length + 32) return ""
    var i
    for (i = 0; i < LEZ_CHUNK_CID_PREFIX.length; i++) {
        if (raw[i] !== LEZ_CHUNK_CID_PREFIX[i]) return ""
    }
    var hex = ""
    for (i = LEZ_CHUNK_CID_PREFIX.length; i < raw.length; i++)
        hex += (raw[i] < 16 ? "0" : "") + raw[i].toString(16)
    return hex
}

// Encodes a 64-hex lez-chunk manifest tx hash into its canonical CIDv1 ("z...").
function cidFromLezChunkHash(hex) {
    var h = String(hex === null || hex === undefined ? "" : hex).replace(/^\s+|\s+$/g, "").toLowerCase()
    if (!SHA256_RE.test(h)) return ""
    var bytes = LEZ_CHUNK_CID_PREFIX.slice()
    var i
    for (i = 0; i < 64; i += 2) {
        bytes.push(parseInt(h.slice(i, i + 2), 16))
    }
    return "z" + base58Encode(bytes)
}

function validChainCid(raw) {
    if (typeof raw !== "string") return ""
    return lezChunkHashFromCid(raw) ? raw : ""
}

// A work whose CID is itself a LEZ chunk CID lives on LEZ only (shared from
// LEZ without a Logos Storage upload); fetch it through the LNS Browser core.
function isChainOnlyWork(work) {
    return !!(work && typeof work === "object" && validChainCid(work.cid))
}

function isValidLnsName(raw) {
    if (typeof raw !== "string") return false
    if (!raw.length || raw.length > LNS_NAME_MAX) return false
    return LNS_NAME_RE.test(raw)
}

function normalizeLnsName(raw) {
    if (typeof raw !== "string") return ""
    var s = raw.replace(/^\s+|\s+$/g, "").toLowerCase()
    if (s.indexOf("lns://") === 0) s = s.substring(6)
    if (s.length > 4 && s.substring(s.length - 4) === ".lns")
        s = s.substring(0, s.length - 4)
    return isValidLnsName(s) ? s : ""
}

function looksLikeStorageCid(raw) {
    if (typeof raw !== "string") return false
    var s = raw.replace(/^\s+|\s+$/g, "")
    if (!s || lezChunkHashFromCid(s)) return false
    if (/^zDv[A-Za-z0-9]{2,197}$/.test(s)) return true
    if (/^z[1-9A-HJ-NP-Za-km-z]{30,199}$/.test(s)) return true
    if (/^Qm[1-9A-HJ-NP-Za-km-z]{44}$/.test(s)) return true
    if (/^baf[a-z2-7]{30,197}$/.test(s)) return true
    return false
}

function classifyAddInput(raw) {
    var s = String(raw === null || raw === undefined ? "" : raw).replace(/^\s+|\s+$/g, "")
    if (!s) return { kind: "empty", value: "" }
    if (lezChunkHashFromCid(s)) return { kind: "lez", cid: s }
    if (looksLikeStorageCid(s)) return { kind: "storage", cid: s }
    var name = normalizeLnsName(s)
    if (name) return { kind: "name", name: name }
    return { kind: "invalid", value: s }
}

function isSha256Hex(raw) {
    if (typeof raw !== "string") return false
    return SHA256_RE.test(raw.replace(/^\s+|\s+$/g, "").toLowerCase())
}

function isModuleMissingError(error) {
    var s = String(error === null || error === undefined ? "" : error).toLowerCase()
    if (!s) return false
    return s.indexOf("module not loaded") >= 0
        || s.indexOf("module is not loaded") >= 0
        || s.indexOf("module not found") >= 0
        || s.indexOf("unknown module") >= 0
        || s.indexOf("no such module") >= 0
        || s.indexOf("not installed") >= 0
        || s.indexOf("not running") >= 0
        || s.indexOf("not loaded") >= 0
        || s.indexOf("not available") >= 0
        || s.indexOf("cannot find module") >= 0
        || s.indexOf("no logos bridge") >= 0
}

function extensionForContentType(contentType) {
    var ct = String(contentType || "").toLowerCase().split(";")[0].replace(/^\s+|\s+$/g, "")
    if (ct === "application/pdf") return "pdf"
    if (ct === "application/epub+zip") return "epub"
    if (ct === "text/plain") return "txt"
    if (ct === "text/markdown" || ct === "text/x-markdown") return "md"
    if (ct === "audio/mpeg" || ct === "audio/mp3") return "mp3"
    if (ct === "audio/mp4" || ct === "audio/x-m4a" || ct === "audio/m4a" || ct === "audio/aac") return "m4a"
    if (ct === "audio/ogg" || ct === "application/ogg") return "ogg"
    return ""
}

function resolveFetchedFilename(filename, contentType, fallbackStem) {
    var base = fileNameOf(cleanText(filename, 180))
    if (base && base !== "." && base !== "..") {
        base = base.replace(/[\/\\:*?"<>|]/g, "_").replace(/^\.+/, "").replace(/^\s+|\s+$/g, "")
    } else {
        base = ""
    }
    if (base && kindOf(base))
        return base
    var mimeExt = extensionForContentType(contentType)
    if (!mimeExt) return ""
    var stem = base
    if (stem) {
        var dot = stem.lastIndexOf(".")
        if (dot > 0) stem = stem.substring(0, dot)
    }
    if (!stem) {
        var fb = cleanText(fallbackStem, 80).replace(/[\/\\:*?"<>|]/g, "_")
            .replace(/^\.+/, "").replace(/^\s+|\s+$/g, "")
        stem = fb || "book"
    }
    return stem + "." + mimeExt
}

function sniffExtension(bytes) {
    var s = String(bytes || "")
    if (!s.length) return ""
    if (isPdf(s)) return "pdf"
    if (s.length >= 4 && s.charCodeAt(0) === 0x50 && s.charCodeAt(1) === 0x4b
            && s.charCodeAt(2) === 0x03 && s.charCodeAt(3) === 0x04)
        return "epub"
    if (s.length >= 3 && s.substring(0, 3) === "ID3") return "mp3"
    if (s.length >= 2 && (s.charCodeAt(0) & 0xff) === 0xff && ((s.charCodeAt(1) & 0xe0) === 0xe0))
        return "mp3"
    if (s.length >= 8 && s.substring(4, 8) === "ftyp") return "m4a"
    if (s.length >= 4 && s.substring(0, 4) === "OggS") return "ogg"
    var i, bad = 0, limit = Math.min(s.length, 512)
    for (i = 0; i < limit; i++) {
        var code = s.charCodeAt(i) & 0xff
        if (code === 0) return ""
        if (code < 32 && code !== 9 && code !== 10 && code !== 13) bad++
    }
    if (bad > limit * 0.1) return ""
    return "txt"
}

function readNameResolve(result, name) {
    var label = name ? ("“" + name + "”") : "That name"
    if (!result || !result.ok) {
        var err = result && result.error ? String(result.error) : ""
        if (isModuleMissingError(err))
            return { ok: false, error: CHAIN_MODULES_MISSING }
        if (isNoAnswerError(err))
            return { ok: false, error: NAMES_NOT_OPEN }
        return { ok: false, error: err ? ("Could not look up " + label + ". " + err) : ("Could not look up " + label + ".") }
    }
    var val = unwrapJson(result.value)
    if (val === null || val === undefined || val === "")
        return { ok: false, error: label + " is not registered." }
    if (typeof val !== "object")
        return { ok: false, error: "Could not read the record for " + label + "." }
    if (val.error && !val.name) {
        if (isModuleMissingError(val.error))
            return { ok: false, error: CHAIN_MODULES_MISSING }
        return { ok: false, error: String(val.error) }
    }
    if (val.lapsed === true)
        return { ok: false, error: label + " has lapsed." }
    var texts = val.texts
    var cid = (texts && typeof texts === "object" && typeof texts.cid === "string")
        ? cleanText(texts.cid, 200) : ""
    if (!cid)
        return { ok: false, error: label + " has no cid record." }
    return { ok: true, cid: cid, name: name || "", record: val }
}

// The Names module's answer while it is still fetching a name it has not cached yet.
function isNameStillLoading(err) {
    var t = String(err || "").toLowerCase()
    return t.indexOf("still reading") >= 0 || t.indexOf("updates in a moment") >= 0
}

// A reader opening a book that lives on LEZ: the "Fetch" wording of the Add
// form does not apply, so a missing or silent LNS Browser gets one plain line.
function readerChainError(error) {
    var e = String(error || "")
    if (e === CHAIN_MODULES_MISSING || e === BROWSER_SLOW || e === BROWSER_NOT_OPEN)
        return BOOK_NEEDS_BROWSER
    return e
}

// LNS Browser core 0.4.10+ fetch_cid_to_dir: the verified file is already on disk.
// final: true means do not retry with fetch_cid_blob (no answer, or no LNS Browser).
function readCidFile(result) {
    if (!result || !result.ok) {
        var err = result && result.error ? String(result.error) : ""
        if (isModuleMissingError(err))
            return { ok: false, final: true, error: CHAIN_MODULES_MISSING }
        if (isNoAnswerError(err))
            return { ok: false, final: true, error: BROWSER_SLOW }
        return { ok: false, final: false, error: err || "fetch_cid_to_dir failed" }
    }
    var val = unwrapJson(result.value)
    var sha = val && typeof val === "object" ? String(val.sha256 || "").replace(/^\s+|\s+$/g, "").toLowerCase() : ""
    var path = val && typeof val === "object" && typeof val.path === "string" ? val.path : ""
    var size = val && typeof val === "object" ? Number(val.size) : 0
    if (!path || path.charAt(0) !== "/" || path.indexOf("/../") >= 0 || !isSha256Hex(sha) || !(size > 0))
        return { ok: false, final: false, error: "fetch_cid_to_dir gave no file" }
    return {
        ok: true,
        path: path,
        size: size,
        sha256: sha,
        contentType: String(val.content_type || "").replace(/^\s+|\s+$/g, ""),
        filename: String(val.filename || "").replace(/^\s+|\s+$/g, ""),
        source: String(val.source || "LEZ").replace(/^\s+|\s+$/g, "")
    }
}

function readCidBlob(result) {
    if (!result || !result.ok) {
        var err = result && result.error ? String(result.error) : ""
        if (isModuleMissingError(err))
            return { ok: false, error: CHAIN_MODULES_MISSING }
        if (isNoAnswerError(err))
            return { ok: false, error: BROWSER_SLOW }
        return { ok: false, error: err || "Could not fetch from LEZ." }
    }
    var val = unwrapJson(result.value)
    if (!val || typeof val !== "object")
        return { ok: false, error: "Could not fetch from LEZ: empty reply." }
    if (val.ok === false || (val.error && typeof val.base64 !== "string")) {
        if (isModuleMissingError(val.error))
            return { ok: false, error: CHAIN_MODULES_MISSING }
        return { ok: false, error: String(val.error || "Could not fetch from LEZ.") }
    }
    if (typeof val.base64 !== "string" || !val.base64.length)
        return { ok: false, error: "Could not fetch from LEZ: empty reply." }
    return {
        ok: true,
        base64: val.base64,
        sha256: String(val.sha256 || "").replace(/^\s+|\s+$/g, "").toLowerCase(),
        contentType: String(val.content_type || "").replace(/^\s+|\s+$/g, ""),
        filename: String(val.filename || "").replace(/^\s+|\s+$/g, ""),
        source: String(val.source || "LEZ").replace(/^\s+|\s+$/g, "")
    }
}

// ---- Incoming inbox (hand-off from LNS Browser) ---------------------------

// Validates a takeIncoming() reply using the same rules as classifyAddInput.
// Returns { ok, empty, invalid, item } where item is { source, title, kind, queued_at }.
function readIncomingItem(result) {
    if (!result || !result.ok)
        return { ok: false, empty: false, invalid: false, item: null }
    var val = unwrapJson(result.value)
    if (!val || typeof val !== "object")
        return { ok: false, empty: true, invalid: false, item: null }
    if (val.empty === true)
        return { ok: true, empty: true, invalid: false, item: null }
    var parsed = classifyAddInput(val.source)
    if (parsed.kind !== "lez" && parsed.kind !== "storage" && parsed.kind !== "name")
        return { ok: false, empty: false, invalid: true, item: null }
    var canonicalSource = parsed.kind === "name" ? ("lns://" + parsed.name) : parsed.cid
    var cleanTitle = cleanText(val.title, TITLE_MAX)
    var ts = Number(val.queued_at)
    return {
        ok: true,
        empty: false,
        invalid: false,
        item: {
            source: canonicalSource,
            title: cleanTitle,
            kind: parsed.kind,
            queued_at: (isFinite(ts) && ts > 0) ? ts : 0
        }
    }
}

// State machine for Library.qml's inbox polling:
// - Never polls while hidden or while the Add form is open.
// - If the Add form opens while a takeIncoming call is in flight, keeps the
//   item deferred instead of dropping it, and delivers it once the form closes.
// - Bad/invalid items are ignored without opening the form.
function createIncomingPoller(opts) {
    var o = opts || {}
    var inFlight = false
    var deferred = null

    function isVisible() {
        return typeof o.isVisible === "function" ? !!o.isVisible() : true
    }

    function isFormOpen() {
        return typeof o.isFormOpen === "function" ? !!o.isFormOpen() : false
    }

    function deliver(item) {
        if (!item) return false
        if (isFormOpen() || !isVisible()) {
            deferred = item
            return false
        }
        if (typeof o.onItem === "function")
            o.onItem(item)
        return true
    }

    function poll() {
        if (!isVisible() || isFormOpen())
            return false
        if (deferred !== null) {
            var next = deferred
            deferred = null
            return deliver(next)
        }
        if (inFlight || typeof o.callTake !== "function")
            return false
        inFlight = true
        o.callTake(function (result) {
            inFlight = false
            var parsed = readIncomingItem(result)
            if (!parsed.ok || parsed.empty || parsed.invalid || !parsed.item)
                return
            deliver(parsed.item)
        })
        return true
    }

    function defer(item) {
        if (!item || typeof item !== "object") return
        var parsed = readIncomingItem({ ok: true, value: item })
        if (parsed.ok && parsed.item)
            deferred = parsed.item
    }

    return {
        poll: poll,
        defer: defer,
        hasDeferred: function () { return deferred !== null },
        isInFlight: function () { return inFlight },
        peekDeferred: function () { return deferred }
    }
}

.import "sign.js" as Sign
var TOPIC = "/parallel-shelf/3/catalog/json"
// 0.2.x cleaned catalog (6 keepers including Farewell). 0.3.0 starts
// empty: do not seed or merge this CID. New Delivery topic so 0.2.x
// announcements never arrive.
// 0.3.7 signs announce/retract on this same topic. Extra JSON fields are
// ignored by 0.3.6; kind "shelf-retract" is ignored by 0.3.6. Epoch stays
// 0.3.0 so a new epoch does not empty the shelf.
var CLEAN_CATALOG_CID = "zDvZRwzm9nEbZSUGB9hkYJ3ZVffew3yvjhJpK6o2RqU9m7gzEnYL"
// Test runs only: a Settings override moves the catalog to a separate topic so
// test shelves never reach real users. Anything else falls back to TOPIC.
var TEST_TOPIC_RE = /^\/parallel-shelf-test\/[a-z0-9-]{1,40}\/catalog\/json$/
function topicFor(override) {
    var t = String(override || "")
    return TEST_TOPIC_RE.test(t) ? t : TOPIC
}
var TITLE_MAX = 80
var AUTHOR_MAX = 80
// Books on one shelf (yours and everyone else's together). The shelf merges,
// reuses and indexes books instead of rebuilding them (0.3.16), so 20,000 is cheap.
var WORKS_MAX = 20000
var LIST_WORKS_MAX = 5000    // the newest of one list from others
var DAY_MS = 86400000
var CATALOG_BYTES_MAX = 2000000
var TEXT_BYTES_MAX = 4000000
var FILE_BYTES_MAX = 2000000000
var QUEUE_MAX = 20
var PAGE_CHARS = 5000
var DELIVERY_WORKS_MAX = 50
var DELIVERY_BYTES_MAX = 49152
// A message longer than twice that (or with more take-backs or signed titles than fit in one) did not
// come from Parallel Shelf.
var MESSAGE_CHARS_MAX = 100000
var MESSAGE_ITEMS_MAX = 200
// Other people's signed claims: passed on in one message, and kept on disk.
var HEARD_SENT_MAX = 15
var HEARD_KEPT_MAX = 2000
var COVER_INLINE_MAX = 16000
var COVER_PNG_MAX = 12000
var BOOK_EXT = ["pdf", "epub", "txt", "md"]
var AUDIO_EXT = ["mp3", "m4a", "ogg"]
var SUPPORTED_FILES = "That file type is not supported. Use pdf, epub, txt or md."
var ALREADY_ON_SHELF = "This book is already on the shelf."
var TAKEN_OFF = "You took this book off your shelf before."
var LINK_FILE = "It is a shortcut to another place. Put the book itself here."
var TEXT_FONT_MIN = 12
var TEXT_FONT_MAX = 28
var TEXT_FONT_DEFAULT = 17
var POSITIONS_MAX = 500
var OVERRIDES_MAX = 500
var WITHDRAWN_MAX = 5000      // ids of books you stopped sharing
var HIDDEN_CARDS_MAX = 500    // the last of them, shown in the Dashboard
var KEPT_MAX = 500
var PUBLISHERS_MAX = 500
var RETRACTED_MAX = 500
var IDENTITY_KIND = "parallel-shelf-identity"
var IDENTITY_FILE = "publisher.json"
var SIGN_STATE_FILE = "catalog-sign.json"
var RETRACT_KIND = "shelf-retract"
var SIGN_WORK = "parallel-shelf.work.v1"
var SIGN_ANNOUNCE = "parallel-shelf.announce.v1"
var SIGN_RETRACT = "parallel-shelf.retract.v1"
var LNS_NAME_MAX = 64
var LNS_NAME_RE = /^[a-z0-9](?:[a-z0-9-]{0,62}[a-z0-9])?$/
var SHA256_RE = /^[0-9a-f]{64}$/
var B58_ALPHABET = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz"
// lez-chunk CIDv1 prefix: varint(1) || varint(0x300c01) || sha2-256 (0x12, 0x20)
var LEZ_CHUNK_CID_PREFIX = [0x01, 0x81, 0x98, 0xc0, 0x01, 0x12, 0x20]
var CHAIN_MODULES_MISSING = "Looking up a name needs the Names Wallet app in Basecamp."
var NAMES_NOT_OPEN = "Looking up a name goes through Names Wallet. Open Names Wallet once in Basecamp, then press Fetch again."
var LEZ_SLOW = "LEZ did not answer in time. Try again."
var INCOMING_POLL_MS = 5000
var INCOMING_STATUS = "Sent from LNS Browser"

/// A call to an app module that is installed but not started never answers: Basecamp starts a module
/// only with its own app. Such calls end in our timeout.
function isNoAnswerError(error) {
    var s = String(error === null || error === undefined ? "" : error).toLowerCase()
    return s.indexOf("timeout") >= 0 || s.indexOf("timed out") >= 0 || s.indexOf("no answer") >= 0
}

/// An older core that does not know the call.
function isNoSuchMethodError(error) {
    return /no ?such ?method|method not found|^not a call to the web\.?$/i.test(String(error || ""))
}

/// The same, with the words of an older Basecamp in it. Those also come when the core goes away in the middle of
/// a call: good for what is told to the reader, not for giving something up until the next start.
function isOlderCoreError(error) {
    return isNoSuchMethodError(error) || /^invalid response$/i.test(String(error || ""))
}

// Already clean text (no control characters, no whitespace other than
// single inner spaces) is returned as it is, without the per-character
// rebuild below: cids and titles are cleaned again and again on a big shelf.
var _notClean = /[\x00-\x1f\x7f-\x9f\u00ad\u200b\u200e\u200f\u202a-\u202e\u2060-\u2069]|[^\S ]|  |^ | $/
// Signs nobody sees: they make two different texts look the same, or turn the
// letters around. (Joiners stay, some languages are written with them.)
var _unseen = /[\x7f-\x9f\u00ad\u200b\u200e\u200f\u202a-\u202e\u2060-\u2069]/g
var _joiner = /[\u200c\u200d]/g
function cleanText(raw, max) {
    if (raw === null || raw === undefined) return ""
    var t = typeof raw === "string" ? raw : String(raw)
    if (t.length <= max && !_notClean.test(t)) return t
    // trim(), and cut before the rest: /^\s+|\s+$/ looks at a long run of spaces again from every
    // one of them, which took a minute for a title of 200,000.
    var s = t.trim().substring(0, max * 8 + 200).replace(_unseen, "").replace(/\s+/g, " ")
    var out = ""
    var i
    for (i = 0; i < s.length && out.length < max; i++) {
        if (s.charCodeAt(i) < 32) continue
        out += s.charAt(i)
    }
    return out.trim()
}

function extensionOf(name) {
    var s = String(name || "")
    var dot = s.lastIndexOf(".")
    if (dot < 0) return ""
    return s.substring(dot + 1).toLowerCase()
}

function kindOf(filename) {
    var ext = extensionOf(filename)
    if (BOOK_EXT.indexOf(ext) >= 0) return "book"
    return ""
}

// A file dialog hands back a file:// address. Storage wants an absolute path.
// Qt on a Mac sometimes gives file:///Users/… and sometimes file://user/Downloads/…
function pathOf(url) {
    var s = String(url || "").trim()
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

// Downloads (LEZ, Project Gutenberg, OpenAlex) are staged one level down in
// parallel-shelf-stage-<ms>-<n>/. That folder is not the core's data folder:
// remembering it as one moved the settings INI into the staging folder.
function dataDirOf(dir) {
    var s = pathOf(dir)
    if (s.length > 1 && s.charAt(s.length - 1) === "/") s = s.substring(0, s.length - 1)
    var slash = s.lastIndexOf("/")
    if (slash > 0 && /^parallel-shelf-stage-/.test(s.substring(slash + 1)))
        return s.substring(0, slash)
    return s
}

function safeId(raw) {
    return String(raw === null || raw === undefined ? "" : raw).toLowerCase().replace(/[^a-z0-9-]/g, "").substring(0, 48)
}

// Last 12 CID characters, for a colliding id only. Dest file names stay
// <id>.<ext> (0.3.8–0.3.9). Do not fold this into destFileName.
function cidTag(cid) {
    var c = String(cid || "").replace(/[^A-Za-z0-9]/g, "")
    return c.substring(Math.max(0, c.length - 12)).toLowerCase()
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

function safeSource(raw) {
    var s = pathOf(raw)
    if (!s || s.charAt(0) !== "/") return ""
    return s
}

function destPath(work, appData) {
    var root = String(appData || "").replace(/\/+$/, "")
    if (!root || root.charAt(0) !== "/" || isGlobalTmp(root))
        return ""
    if (fileNameOf(root) === "parallel-shelf")
        return root + "/" + destFileName(work)
    return root + "/parallel-shelf/" + destFileName(work)
}

function destFolderPath(appData) {
    var dummy = destPath({ id: "pub", filename: "x.pdf" }, appData)
    if (!dummy) return ""
    var slash = dummy.lastIndexOf("/")
    if (slash <= 0) return ""
    return dummy.substring(0, slash)
}

function identityFilePath(appData, viewDir) {
    var folder = destFolderPath(appData)
    if (!folder) return ""
    var path = folder + "/" + IDENTITY_FILE
    if (isForbiddenWritePath(path, viewDir)) return ""
    return path
}

function signStateFilePath(appData, viewDir) {
    var folder = destFolderPath(appData)
    if (!folder) return ""
    var path = folder + "/" + SIGN_STATE_FILE
    if (isForbiddenWritePath(path, viewDir)) return ""
    return path
}

function cryptoSign(seed, text) {
    try {
        if (typeof Sign !== "undefined" && typeof Sign.signMessage === "function")
            return Sign.signMessage(seed, text)
    } catch (e) {
    }
    if (typeof signMessage === "function")
        return signMessage(seed, text)
    return ""
}

function cryptoVerify(pub, text, sig) {
    try {
        if (typeof Sign !== "undefined" && typeof Sign.verifyMessage === "function")
            return Sign.verifyMessage(pub, text, sig) === true
    } catch (e2) {
    }
    if (typeof verifyMessage === "function")
        return verifyMessage(pub, text, sig) === true
    return false
}

function cryptoPubFromSeed(seed) {
    try {
        if (typeof Sign !== "undefined" && typeof Sign.pubFromSeed === "function")
            return Sign.pubFromSeed(seed)
    } catch (e3) {
    }
    if (typeof pubFromSeed === "function")
        return pubFromSeed(seed)
    return ""
}

function cryptoSignedSnapshot(max) {
    try {
        if (typeof Sign !== "undefined" && typeof Sign.signedSnapshot === "function")
            return Sign.signedSnapshot(max)
    } catch (e5) {
    }
    if (typeof signedSnapshot === "function")
        return signedSnapshot(max)
    return {}
}

function cryptoRememberSigned(map) {
    try {
        if (typeof Sign !== "undefined" && typeof Sign.rememberSignedMap === "function")
            return Sign.rememberSignedMap(map)
    } catch (e6) {
    }
    if (typeof rememberSignedMap === "function")
        return rememberSignedMap(map)
    return 0
}

function cryptoHasSigned(seed, text) {
    try {
        if (typeof Sign !== "undefined" && typeof Sign.hasSigned === "function")
            return Sign.hasSigned(seed, text)
    } catch (e8) {
    }
    if (typeof hasSigned === "function")
        return hasSigned(seed, text)
    return false
}

function cryptoTakeSignedDirty() {
    try {
        if (typeof Sign !== "undefined" && typeof Sign.takeSignedDirty === "function")
            return Sign.takeSignedDirty()
    } catch (e7) {
    }
    if (typeof takeSignedDirty === "function")
        return takeSignedDirty()
    return false
}

// A signing seed is 32 bytes, base64. New ones come only from the core's
// newSeed() (the operating system's random source); the view never makes one.
function seedIsWellFormed(seed) {
    var text = String(seed === null || seed === undefined ? "" : seed)
    return /^[A-Za-z0-9+/]{43}=$/.test(text)
}

function workSignText(pub, cid, id, addedAt, seq) {
    return SIGN_WORK + "\n" + pub + "\n" + cid + "\n" + id + "\n"
        + String(stampAddedAt(addedAt)) + "\n" + String(seq)
}

function announceSignText(pub, catalogCid, workCids) {
    var cids = (workCids || []).slice()
    cids.sort()
    return SIGN_ANNOUNCE + "\n" + pub + "\n" + catalogCid + "\n" + cids.join("\n")
}

function retractSignText(pub, cid, seq, ts) {
    return SIGN_RETRACT + "\n" + pub + "\n" + cid + "\n" + String(seq) + "\n"
        + String(stampAddedAt(ts))
}

function readOwnedMap(src) {
    var owned = {}
    if (src && typeof src === "object" && !Array.isArray(src)) {
        var k
        for (k in src) {
            var cid = cleanText(k, 200)
            var seq = Math.max(1, Math.floor(Number(src[k] && src[k].seq !== undefined
                ? src[k].seq : src[k]) || 1))
            if (cid) owned[cid] = { seq: seq }
        }
    }
    return owned
}

// Keys this install used before, kept only to sign retracts for the books
// they announced: other apps remember the first key that signed each book.
var RETIRED_KEYS_MAX = 4

function readRetiredKeys(list) {
    var out = []
    if (!Array.isArray(list)) return out
    var i
    for (i = 0; i < list.length && out.length < RETIRED_KEYS_MAX; i++) {
        var r = list[i]
        if (!r || typeof r !== "object") continue
        var pub = cleanText(r.pub, 88)
        var seed = cleanText(r.seed, 88)
        if (!pub || !seed || cryptoPubFromSeed(seed) !== pub) continue
        out.push({ pub: pub, seed: seed, owned: readOwnedMap(r.owned) })
    }
    return out
}

function makeIdentity(pub, seed, createdAt, owned, secure, retired) {
    return {
        kind: IDENTITY_KIND,
        version: 1,
        pub: pub,
        seed: seed,
        createdAt: createdAt || 0,
        owned: owned || {},
        secure: !!secure,
        retired: retired || []
    }
}

function readIdentity(raw) {
    var obj = typeof raw === "string" ? readJson(raw) : raw
    if (!obj || typeof obj !== "object" || obj.kind !== IDENTITY_KIND)
        return null
    var pub = cleanText(obj.pub, 88)
    var seed = cleanText(obj.seed, 88)
    if (!pub || !seed || cryptoPubFromSeed(seed) !== pub)
        return null
    return makeIdentity(pub, seed, stampAddedAt(obj.createdAt) || 0, readOwnedMap(obj.owned),
        obj.secure === true, readRetiredKeys(obj.retired))
}

function identityDocument(id) {
    var ident = readIdentity(id)
    if (!ident) return ""
    var doc = {
        kind: IDENTITY_KIND,
        version: 1,
        pub: ident.pub,
        seed: ident.seed,
        createdAt: ident.createdAt,
        owned: ident.owned
    }
    if (ident.secure) doc.secure = true
    if (ident.retired.length) doc.retired = ident.retired
    return JSON.stringify(doc)
}

// `seed` must come from the core's newSeed(). Anything else is refused, so a
// failed core call can never quietly fall back to a guessable key.
function newIdentity(seed, retired) {
    if (!seedIsWellFormed(seed)) return null
    var pub = cryptoPubFromSeed(seed)
    if (!pub) return null
    return makeIdentity(pub, seed, Date.now(), {}, true, readRetiredKeys(retired || []))
}

// Keys made before the core gave seeds came from a clock-and-Math.random hash.
function identityNeedsNewKey(identity) {
    var ident = readIdentity(identity)
    return !!ident && !ident.secure
}

// A fresh secure identity that keeps the old key (and the keys it retired)
// for retracts only. Books are claimed again under the new key afterwards.
function replaceIdentityKey(identity, seed) {
    var old = readIdentity(identity)
    if (!old) return newIdentity(seed)
    var retired = [{ pub: old.pub, seed: old.seed, owned: old.owned }].concat(old.retired)
    return newIdentity(seed, retired)
}

function identityFromSeed(seed) {
    seed = cleanText(seed, 88)
    var pub = cryptoPubFromSeed(seed)
    if (!seed || !pub) return null
    return makeIdentity(pub, seed, 0, {}, false, [])
}

function identityOwns(identity, cid) {
    var ident = readIdentity(identity)
    cid = cleanText(cid, 200)
    if (!ident || !cid || !ident.owned) return false
    return !!ident.owned[cid]
}

// cid: one, or a list of them.
function ownPublished(identity, cid, seq) {
    var ident = readIdentity(identity)
    var cids = [].concat(cid).map(function (c) { return cleanText(c, 200) }).filter(Boolean)
    if (!ident || !cids.length) return ident
    var nextOwned = Object.assign({}, ident.owned)
    cids.forEach(function (c) { nextOwned[c] = { seq: Math.max(1, Math.floor(Number(seq) || 1)) } })
    return makeIdentity(ident.pub, ident.seed, ident.createdAt, nextOwned, ident.secure, ident.retired)
}

function mergeOwnedIdentities(a, b) {
    var left = readIdentity(a)
    var right = readIdentity(b)
    if (!left) return right
    if (!right) return left
    if (left.pub !== right.pub || left.seed !== right.seed) return left
    var cid
    var next = left
    for (cid in right.owned) {
        var seq = ownedSeq(right, cid)
        if (!identityOwns(next, cid) || seq > ownedSeq(next, cid))
            next = ownPublished(next, cid, seq)
    }
    return next
}

function ownedSeq(identity, cid) {
    var ident = readIdentity(identity)
    cid = cleanText(cid, 200)
    if (!ident || !cid || !ident.owned || !ident.owned[cid]) return 0
    return Math.max(1, Math.floor(Number(ident.owned[cid].seq) || 1))
}

function readRetract(obj) {
    if (!obj || typeof obj !== "object") return null
    if (obj.kind && obj.kind !== RETRACT_KIND) return null
    var cid = cleanText(obj.cid, 200)
    var pub = cleanText(obj.pub, 88)
    var sig = cleanText(obj.sig, 128)
    var seq = Math.floor(Number(obj.seq) || 0)
    var ts = stampAddedAt(obj.ts)
    if (!cid || !pub || !sig || seq < 1) return null
    return { kind: RETRACT_KIND, cid: cid, pub: pub, seq: seq, ts: ts, sig: sig }
}

function publicRetract(event) {
    var ev = readRetract(event)
    if (!ev) return null
    return {
        kind: RETRACT_KIND,
        cid: ev.cid,
        pub: ev.pub,
        seq: ev.seq,
        ts: ev.ts,
        sig: ev.sig
    }
}

function retractEvent(identity, cid, seq, ts) {
    var ident = readIdentity(identity)
    cid = cleanText(cid, 200)
    if (!ident || !cid) return null
    seq = Math.max(1, Math.floor(Number(seq) || 1))
    ts = stampAddedAt(ts) || Date.now()
    var sig = cryptoSign(ident.seed, retractSignText(ident.pub, cid, seq, ts))
    if (!sig) return null
    return {
        kind: RETRACT_KIND,
        cid: cid,
        pub: ident.pub,
        seq: seq,
        ts: ts,
        sig: sig
    }
}

// Does a retired key of this install own `cid`? Then Stop sharing still
// signs a retract with it, for apps that learned that key for the book.
function retiredOwns(identity, cid) {
    var ident = readIdentity(identity)
    cid = cleanText(cid, 200)
    if (!ident || !cid) return false
    var i
    for (i = 0; i < ident.retired.length; i++)
        if (ident.retired[i].owned[cid]) return true
    return false
}

// One retract per retired key that announced `cid`, oldest key last. They
// ride next to the current key's retract; each app accepts the one signed
// by the key it remembers for the book and ignores the others.
function retiredRetracts(identity, cid, ts) {
    var ident = readIdentity(identity)
    cid = cleanText(cid, 200)
    var out = []
    if (!ident || !cid) return out
    ts = stampAddedAt(ts) || Date.now()
    var i
    for (i = 0; i < ident.retired.length; i++) {
        var r = ident.retired[i]
        if (!r.owned[cid]) continue
        var old = makeIdentity(r.pub, r.seed, 0, r.owned, false, [])
        var ev = retractEvent(old, cid, ownedSeq(old, cid) + 1, ts)
        if (ev) out.push(ev)
    }
    return out
}

function retractDocument(event) {
    var ev = publicRetract(event)
    if (!ev) return ""
    return escapeAscii(JSON.stringify(ev))
}

// `max`: how many to read. `pub` is there when somebody passes on the claim
// of another.
function readAuthored(raw, max) {
    if (!Array.isArray(raw)) return []
    var out = []
    var i
    for (i = 0; i < raw.length && i < (max || MESSAGE_ITEMS_MAX); i++) {
        var item = raw[i]
        if (!item || typeof item !== "object") continue
        var cid = cleanText(item.cid, 200)
        var sig = cleanText(item.sig, 128)
        var seq = Math.max(1, Math.floor(Number(item.seq) || 1))
        if (!cid || !sig) continue
        var row = { cid: cid, seq: seq, sig: sig }
        if (item.pub) row.pub = cleanText(item.pub, 88)
        var id = safeId(item.id)
        if (id) {
            row.id = id
            row.addedAt = stampAddedAt(item.addedAt)
        }
        out.push(row)
    }
    return out
}

// Unverified "pub authored cid" claims in an announcement, as
// { cid, pub, seq, id, addedAt, text, sig }.
function authoredClaims(ann) {
    var out = []
    if (!ann || typeof ann !== "object") return out
    var authored = ann.authored || []
    var byCid = {}
    var i
    var listed = ann.works || []
    for (i = 0; i < listed.length; i++) {
        var w = listed[i]
        var cid = cleanText(w && w.cid, 200)
        if (cid) byCid[cid] = w
    }
    for (i = 0; i < authored.length; i++) {
        var a = authored[i]
        // What was signed comes with the claim; the card listed next to it
        // may have changed since.
        var work = a.id ? a : byCid[a.cid]
        var pub = a.pub || cleanText(ann.pub, 88)
        var id = safeId(work && work.id)
        if (!pub || !id) continue
        out.push({ cid: a.cid, pub: pub, seq: a.seq, sig: a.sig, id: id, addedAt: stampAddedAt(work.addedAt),
                   text: workSignText(pub, a.cid, id, work.addedAt, a.seq) })
    }
    return out
}

// The claims heard for these books, newest book first, to keep or to pass on:
// a sharer who is offline is known all the same. `heard(cid)`: those that count.
function heardClaims(works, heard, max) {
    var out = []
    var i
    for (i = (works || []).length - 1; i >= 0 && out.length < max; i--) {
        heard(cleanText(works[i] && works[i].cid, 200)).slice(0, 2).forEach(function (c) {
            out.push({ cid: c.cid, pub: c.pub, seq: c.seq, sig: c.sig, id: c.id, addedAt: c.addedAt })
        })
    }
    return out
}

function readPublishers(raw) {
    var obj = typeof raw === "string" ? readJson(raw) : raw
    if (!obj || typeof obj !== "object" || Array.isArray(obj)) return {}
    var out = {}
    var keys = Object.keys(obj)
    var i
    for (i = 0; i < keys.length; i++) {
        var cid = cleanText(keys[i], 200)
        var pub = cleanText(obj[keys[i]], 88)
        if (cid && pub) out[cid] = pub
    }
    return out
}

// A copy of `table` without `key`. A table that is kept never uses `delete`:
// Qt 6.8 and 6.9 (Basecamp ships 6.9.2) crash in QV4::Object::insertMember
// when about nine or more keys keep going and coming back. Small tables are
// copied with this; in big ones the entry is set to "nothing" (null, 0, "").
function without(table, key) {
    var next = {}
    for (var k in table) if (k !== key) next[k] = table[k]
    return next
}

// The table with only the last `max` of `keys`.
function lastKeys(table, keys, max) {
    if (keys.length <= max) return table
    var next = {}
    keys.slice(-max).forEach(function (k) { next[k] = table[k] })
    return next
}

// cid: one, or a list of them.
function rememberPublisher(raw, cid, pub) {
    pub = cleanText(pub, 88)
    var map = readPublishers(raw)
    var fresh = [].concat(cid).map(function (c) { return cleanText(c, 200) }).filter(function (c) { return c && !map[c] })
    if (!fresh.length || !pub) return JSON.stringify(map)
    fresh.forEach(function (c) { map[c] = pub })
    return JSON.stringify(lastKeys(map, Object.keys(map), PUBLISHERS_MAX))
}

// Take-backs ("Stop sharing"), one per book and key, the newest last. `up`: the
// book is on the shelf all the same, because somebody else shares it too.
function readRetracted(raw) {
    var arr = Array.isArray(raw) ? raw : readJson(String(raw || ""))
    var last = new Map()
    ;(Array.isArray(arr) ? arr : []).forEach(function (one) {
        var ev = readRetract(one)
        if (!ev) return
        if (one.up) ev.up = true
        last.delete(ev.cid + " " + ev.pub)
        last.set(ev.cid + " " + ev.pub, ev)
    })
    return Array.from(last.values()).slice(-RETRACTED_MAX)
}

function addRetracted(raw, events) {
    return JSON.stringify(readRetracted(readRetracted(raw).concat(events)))
}

function retractedCidSet(raw) {
    var set = {}
    readRetracted(raw).forEach(function (ev) { if (!ev.up) set[ev.cid] = true })
    return set
}

function filterRetracted(works, raw, keepCids) {
    var list = works || []
    var dropped = retractedCidSet(raw)
    if (!Object.keys(dropped).length) return list.slice(0)
    var keep = cidSetOf(keepCids)
    var out = []
    var i
    for (i = 0; i < list.length; i++) {
        var w = list[i]
        if (!w) continue
        var cid = cleanText(w.cid, 200)
        if (cid && dropped[cid] && !keep[cid]) continue
        out.push(w)
    }
    return out
}

// The number of the take-back `pub` signed for `cid`; 0 without one. A share
// counts when its number is higher.
function takenBackAt(taken, cid, pub) {
    var i
    for (i = 0; i < taken.length; i++)
        if (taken[i].cid === cid && taken[i].pub === pub) return taken[i].seq
    return 0
}

// What a take-back does. It withdraws only what its own key shared: anybody
// can sign for any book, so the book goes only when nobody else who signed for
// it is left. `claims`: what was heard for this book; `knownPub`: whose it is
// known to be; `good(signed)`: is that signature real (undefined: ask later).
// "goes", "stays" (`other` shares it too), "old", "bad", "later", or "wait":
// nothing heard yet says this key shared it.
function settleRetract(ev, claims, taken, knownPub, good) {
    function live(c) { return takenBackAt(taken, ev.cid, c.pub) < c.seq }
    if (takenBackAt(taken, ev.cid, ev.pub) >= ev.seq) return { does: "old" }
    var its = claims.filter(function (c) { return c.pub === ev.pub })
    if (!its.length && knownPub !== ev.pub) return { does: "wait" }
    var shared = knownPub === ev.pub
    var other = knownPub && !shared && !takenBackAt(taken, ev.cid, knownPub) ? knownPub : ""
    var i
    for (i = 0; i < its.length; i++) {
        // An older one needs no check: the take-back itself is signed by the same key.
        if (its[i].seq < ev.seq) { shared = true; continue }
        if (good(its[i]) === undefined) return { does: "later" }
        if (good(its[i])) return { does: "old" }     // shared again since
    }
    if (!shared) return { does: "wait" }
    for (i = 0; i < claims.length && !other; i++) {
        if (claims[i].pub === ev.pub || !live(claims[i])) continue
        if (good(claims[i]) === undefined) return { does: "later" }
        if (good(claims[i])) other = claims[i].pub
    }
    var signed = good({ pub: ev.pub, text: retractSignText(ev.pub, ev.cid, ev.seq, ev.ts), sig: ev.sig })
    if (signed === undefined) return { does: "later" }
    return { does: !signed ? "bad" : other ? "stays" : "goes", other: other }
}

// The key that brings a book back that was taken off the shelf: its own again,
// with a higher number, or another. "" for none, undefined: ask later.
function sharedAgainBy(cid, claims, taken, good) {
    var i
    for (i = 0; i < claims.length; i++) {
        if (takenBackAt(taken, cid, claims[i].pub) >= claims[i].seq) continue
        if (good(claims[i]) === undefined) return undefined
        if (good(claims[i])) return claims[i].pub
    }
    return ""
}

// `cid` is shared by `pub`: its take-back is over, and others do not count.
function bringBack(raw, cid, pub) {
    var next = []
    readRetracted(raw).forEach(function (ev) {
        if (ev.cid === cid && ev.pub === pub) return
        if (ev.cid === cid) ev.up = true
        next.push(ev)
    })
    return JSON.stringify(next)
}

function signStateDocument(publishers, retracted, pending, signed) {
    var doc = {
        kind: "parallel-shelf-sign-state",
        version: 1,
        publishers: readPublishers(publishers),
        retracted: readRetracted(retracted),
        pending: readRetracted(pending)
    }
    if (signed && typeof signed === "object" && Object.keys(signed).length)
        doc.signed = signed
    return JSON.stringify(doc)
}

function readSignState(raw) {
    var obj = typeof raw === "string" ? readJson(raw) : raw
    if (!obj || typeof obj !== "object")
        return { publishers: "{}", retracted: "[]", pending: "[]", signed: {} }
    var signed = obj.signed && typeof obj.signed === "object" && !Array.isArray(obj.signed)
        ? obj.signed : {}
    return {
        publishers: JSON.stringify(readPublishers(obj.publishers)),
        retracted: JSON.stringify(readRetracted(obj.retracted)),
        pending: JSON.stringify(readRetracted(obj.pending)),
        signed: signed
    }
}

function cidOnShelf(works, cid) {
    cid = cleanText(cid, 200)
    if (!cid) return false
    var i
    for (i = 0; i < (works || []).length; i++) {
        if (cleanText(works[i] && works[i].cid, 200) === cid)
            return true
    }
    return false
}

function titleKey(title) {
    return cleanText(title, TITLE_MAX).toLowerCase().replace(_joiner, "")
}

function authorKey(author) {
    var key = cleanText(author, AUTHOR_MAX).toLowerCase().replace(_joiner, "")
    if (!key || key === "unknown author")
        return ""
    return key
}

function titleOnShelf(works, title) {
    var key = titleKey(title)
    if (!key) return false
    var i
    for (i = 0; i < (works || []).length; i++) {
        var w = works[i]
        if (!w) continue
        if (titleKey(w.title) === key)
            return true
        if (authorKey(w.author) === key)
            return true
    }
    return false
}

function writerIsListedTitle(works, author) {
    var key = authorKey(author)
    if (!key) return false
    var i
    for (i = 0; i < (works || []).length; i++) {
        if (titleKey(works[i] && works[i].title) === key)
            return true
    }
    return false
}

function nameOnShelf(works, title, author) {
    return titleOnShelf(works, title) || writerIsListedTitle(works, author)
}

function isTransientDest(path) {
    var s = pathOf(path)
    if (!s) return true
    if (s.indexOf("parallel-shelf-stage-") >= 0) return true
    if (s.indexOf("/Downloads/") >= 0) return true
    if (isGlobalTmp(s)) return true
    return false
}

function destsDocument(map) {
    var obj = {}
    var k
    if (!map || typeof map !== "object") return "{}"
    for (k in map) {
        var p = pathOf(map[k])
        if (!k || !p || p.charAt(0) !== "/") continue
        obj[String(k)] = p
    }
    try { return JSON.stringify(obj) } catch (e) { return "{}" }
}

function readDests(raw) {
    try {
        var obj = JSON.parse(raw || "{}")
        return obj && typeof obj === "object" && !Array.isArray(obj) ? obj : {}
    } catch (e) {
        return {}
    }
}

function isPng(bytes) {
    var s = String(bytes || "")
    return s.length >= 8
        && s.charCodeAt(0) === 137
        && s.charCodeAt(1) === 80
        && s.charCodeAt(2) === 78
        && s.charCodeAt(3) === 71
}

function isJpeg(bytes) {
    var s = String(bytes || "")
    return s.length >= 3
        && s.charCodeAt(0) === 0xff
        && s.charCodeAt(1) === 0xd8
        && s.charCodeAt(2) === 0xff
}

function pngFromDataUrl(dataUrl) {
    var s = String(dataUrl || "")
    var prefix = "data:image/png;base64,"
    if (s.indexOf(prefix) !== 0) return ""
    var bytes = b64decode(s.substring(prefix.length))
    return isPng(bytes) ? bytes : ""
}

function rasterFromDataUrl(dataUrl) {
    var s = String(dataUrl || "")
    var png = "data:image/png;base64,"
    var jpg = "data:image/jpeg;base64,"
    var b64 = ""
    if (s.indexOf(png) === 0)
        b64 = s.substring(png.length)
    else if (s.indexOf(jpg) === 0)
        b64 = s.substring(jpg.length)
    else
        return ""
    var bytes = b64decode(b64)
    if (isPng(bytes) || isJpeg(bytes))
        return bytes
    return ""
}

function inlineCoverDataUrl(raw) {
    var b64 = cleanInlineCover(raw)
    if (!b64)
        return ""
    var bytes = b64decode(b64)
    if (isJpeg(bytes))
        return "data:image/jpeg;base64," + b64
    if (isPng(bytes))
        return "data:image/png;base64," + b64
    return ""
}

// Cache key for an inline cover picture. It must cover the whole picture: the
// first bytes of a PNG or JPEG are only its header and size, so every PDF page
// rendered at the same width looked like one picture and showed one cover.
// FNV-1a over all of it, plus its length.
// Remembered per picture text: the hash walks every character, and it runs
// for every card on a shelf rebuild (cover pins, cached cover lookups).
function inlineCoverKey(raw) {
    if (!raw) return ""
    var text = typeof raw === "string" ? raw : String(raw)
    var hit = _coverKeyMemo.get(text)
    if (hit !== undefined) return hit
    var out = inlineCoverKeyUncached(text)
    if (_coverKeyMemo.size >= MEMO_MAX) _coverKeyMemo.clear()
    _coverKeyMemo.set(text, out)
    return out
}

function inlineCoverKeyUncached(raw) {
    var b64 = cleanInlineCover(raw)
    if (!b64)
        return ""
    var h = 0x811c9dc5
    var i
    for (i = 0; i < b64.length; i++) {
        h ^= b64.charCodeAt(i)
        h = (h * 0x01000193) >>> 0
    }
    return "coverpng:" + b64.length + ":" + h.toString(16)
}

// "png 120x180 4321 bytes" for a log line; the size comes from the header only.
function inlineCoverInfo(raw) {
    var b64 = cleanInlineCover(raw)
    if (!b64) return "none"
    var digits = b64.replace(/[^A-Za-z0-9+/]/g, "")
    var head = b64decode(digits.substring(0, 32))
    var n = Math.floor(digits.length * 3 / 4)
    function u32(i) {
        return ((head.charCodeAt(i) << 24) >>> 0) + (head.charCodeAt(i + 1) << 16)
            + (head.charCodeAt(i + 2) << 8) + head.charCodeAt(i + 3)
    }
    if (isPng(head) && head.length >= 24)
        return "png " + u32(16) + "x" + u32(20) + " " + n + " bytes"
    if (isJpeg(head))
        return "jpeg " + n + " bytes"
    return "unknown " + n + " bytes"
}

// True for a small JPEG thumbnail that is (nearly) one flat colour: a
// blank page compresses to well under 0.05 bytes a pixel, while any real
// cover at thumbnail size needs several times that.
function inlineCoverLooksBlank(raw) {
    if (!raw) return false
    var key = typeof raw === "string" ? raw : String(raw)
    var hit = _blankMemo[key]
    if (hit !== undefined) return hit
    var out = !!inlineCoverLooksBlankUncached(key)
    _memoRoom("blank")
    _blankMemo[key] = out
    return out
}

function inlineCoverLooksBlankUncached(raw) {
    var b64 = cleanInlineCover(raw)
    if (!b64) return false
    // What its pixels said wins over its size: a plain one-colour cover can
    // be as small as a white one, and a white one can be bigger than the rule.
    var seen = _pixelVerdicts[b64]
    if (seen === "blank") return true
    if (seen === "picture") return false
    if (b64.length > 12000) return false
    var size = inlineCoverSize(b64)
    if (!size || size.kind !== "jpeg") return false
    return size.bytes / (size.width * size.height) < INLINE_BLANK_RATIO
}

// Bytes a pixel under which a small JPEG is called blank by its size alone.
var INLINE_BLANK_RATIO = 0.05
// Bytes a pixel under which a small cover may be blank and its pixels are
// looked at before it is kept or sent. A white JPEG drawn at 1x (96 px wide)
// is ~0.06 bytes a pixel, above INLINE_BLANK_RATIO; so is a tiny plain cover.
var INLINE_MAYBE_BLANK_RATIO = 0.16
// A pixel with a channel darker than this is ink; a blank cover has (almost) none.
var INLINE_INK_LEVEL = 235

// { kind: "jpeg" | "png", width, height, bytes } from raw JPEG/PNG bytes;
// null when the header is missing or dimensions are out of bounds.
function rasterImageSize(bytes) {
    if (!bytes || typeof bytes !== "string" || bytes.length < 24) return null
    var w = 0
    var h = 0
    var kind = ""
    var u32 = function (at) {
        return ((bytes.charCodeAt(at) << 24) >>> 0) + (bytes.charCodeAt(at + 1) << 16)
            + (bytes.charCodeAt(at + 2) << 8) + bytes.charCodeAt(at + 3)
    }
    if (isPng(bytes) && bytes.length >= 24) {
        kind = "png"
        w = u32(16)
        h = u32(20)
    } else if (isJpeg(bytes)) {
        var i = 2
        while (i + 9 < bytes.length) {
            if (bytes.charCodeAt(i) !== 0xFF) { i++; continue }
            var m = bytes.charCodeAt(i + 1)
            if (m === 0xD8 || m === 0x01 || (m >= 0xD0 && m <= 0xD7) || m === 0xFF) { i += (m === 0xFF ? 1 : 2); continue }
            var len = (bytes.charCodeAt(i + 2) << 8) | bytes.charCodeAt(i + 3)
            if (m >= 0xC0 && m <= 0xCF && m !== 0xC4 && m !== 0xC8 && m !== 0xCC) {
                kind = "jpeg"
                h = (bytes.charCodeAt(i + 5) << 8) | bytes.charCodeAt(i + 6)
                w = (bytes.charCodeAt(i + 7) << 8) | bytes.charCodeAt(i + 8)
                break
            }
            i += 2 + len
        }
    }
    if (!kind || !(w > 0 && h > 0) || w > 4096 || h > 4096) return null
    return { kind: kind, width: w, height: h, bytes: bytes.length }
}

// { kind: "jpeg" | "png", width, height, bytes } of a small inline cover,
// read from its header; null when it is not one or its size is unknown.
function inlineCoverSize(raw) {
    var b64 = cleanInlineCover(raw)
    if (!b64 || b64.length > COVER_INLINE_MAX) return null
    var bytes = b64decode(b64.replace(/[^A-Za-z0-9+/]/g, ""))
    var size = rasterImageSize(bytes)
    if (!size || !(size.width > 32 && size.height > 32)) return null
    return size
}

// Cheap first filter: true when a small cover is small enough for its size
// that it may be blank, so its pixels should be looked at. False for most
// real pictures, which then need no pixel look at all.
function inlineCoverMaybeBlank(raw) {
    var size = inlineCoverSize(raw)
    if (!size) return false
    return size.bytes / (size.width * size.height) < INLINE_MAYBE_BLANK_RATIO
}

// What the pixels of a drawn cover say. `data` is RGBA bytes, as Canvas
// getImageData().data gives them. `unpainted` is an optional [r, g, b] the
// canvas was filled with before the picture was drawn on it: pixels still that
// colour mean the picture did not draw, and the answer is "unknown" when they
// are most of it. Otherwise "blank" when (almost) no pixel has a channel darker
// than INLINE_INK_LEVEL (white or near-white), else "picture". A dark cover is
// all ink; a plain one (one flat colour, or white with a title) has plenty.
function coverPixelVerdict(data, unpainted) {
    var n = data ? Math.floor(Number(data.length) / 4) : 0
    if (!(n > 0)) return "unknown"
    var ink = 0
    var left = 0
    var bg = unpainted && unpainted.length >= 3 ? unpainted : null
    var i
    for (i = 0; i < n * 4; i += 4) {
        var r = Number(data[i])
        var g = Number(data[i + 1])
        var b = Number(data[i + 2])
        if (bg && Math.abs(r - bg[0]) <= 12 && Math.abs(g - bg[1]) <= 12 && Math.abs(b - bg[2]) <= 12) {
            left++
            continue
        }
        if (r < INLINE_INK_LEVEL || g < INLINE_INK_LEVEL || b < INLINE_INK_LEVEL)
            ink++
    }
    if (bg && left * 2 > n) return "unknown"
    // A few stray JPEG specks on white are still a blank page.
    return ink <= Math.max(2, Math.floor(n * 0.004)) ? "blank" : "picture"
}

// Same, as a yes/no: true only when the pixels say "blank".
function pixelsLookBlank(data, unpainted) {
    return coverPixelVerdict(data, unpainted) === "blank"
}

// Pixel verdicts of small covers ("blank", "picture" or "unknown") by their
// base64 text, as the app found them by drawing the picture. Kept apart from
// the answer memo so a memo reset does not forget them. inlineCoverLooksBlank
// follows a "blank" or "picture" verdict over the size rule.
var _pixelVerdicts = {}
var _pixelVerdictCount = 0

function rememberInlineCoverPixels(raw, verdict) {
    var b64 = cleanInlineCover(raw)
    if (!b64 || (verdict !== "blank" && verdict !== "picture" && verdict !== "unknown"))
        return
    if (_pixelVerdicts[b64] === undefined && ++_pixelVerdictCount > 4000) {
        _pixelVerdicts = {}
        _pixelVerdictCount = 1
    }
    _pixelVerdicts[b64] = verdict
    // Answers remembered before this verdict may be wrong now.
    _blankMemo = {}
    _blankCount = 0
}

// "blank", "picture", "unknown" or "" (never looked at).
function inlineCoverPixelVerdict(raw) {
    var b64 = cleanInlineCover(raw)
    return b64 && _pixelVerdicts[b64] ? _pixelVerdicts[b64] : ""
}

// True when a small cover still needs a look at its pixels before it is kept
// or sent: its size says it may be blank (the size rule is only the first
// filter: a plain or dark cover can be as small as a white one) and nobody has
// looked at its pixels yet.
function inlineCoverNeedsPixelLook(raw) {
    var b64 = cleanInlineCover(raw)
    if (!b64 || _pixelVerdicts[b64]) return false
    return inlineCoverMaybeBlank(b64)
}

// Same list with EPUB books moved after everything else, order kept.
function epubsLast(list) {
    var head = []
    var tail = []
    for (var i = 0; i < (list || []).length; i++) {
        var w = list[i]
        if (w && extensionOf(w.filename) === "epub") tail.push(w)
        else head.push(w)
    }
    return head.concat(tail)
}

function coverDestName(coverCid) {
    var key = holdName(coverCid)
    if (!key) return ""
    return "parallel-shelf-cover-" + key + ".png"
}

function isStaleHistoryCatalog(cid, current) {
    cid = cleanText(cid, 200)
    if (!cid) return false
    // 0.2.x keepers only. An empty launch catalog must not freeze later
    // 0.3.0 Share announcements out of Delivery history.
    return cid === CLEAN_CATALOG_CID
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
            .trim()
        if (stem && stem !== "." && stem !== "..")
            return stem + "." + ext
    }
    var name = fileNameOf(work && work.filename)
    if (!name || name.indexOf("/") >= 0 || name === "." || name === "..")
        return destFileName(work)
    return name
}

function localPath(work) {
    return destPath(work, "")
}

function newId() {
    return Date.now().toString(36) + "-" + Math.floor(Math.random() * 1e9).toString(36)
}

// Catalog addedAt, or a Delivery announce time. Waku timestamps may be ns/us.
// Never Date.now() here — that would be when this install first saw the book.
// `now` (optional): the caller's Date.now(), for loops and sorts.
function stampAddedAt(value, now) {
    if (value === null || value === undefined || value === "") return 0
    var n = typeof value === "number" ? value : Number(value)
    if (n !== n || n < 0) return 0
    if (n > 1e16) n = Math.floor(n / 1e6)
    else if (n > 1e14) n = Math.floor(n / 1e3)
    if (n >= (now === undefined ? Date.now() : now) + DAY_MS) return 0
    return n
}

// `item` (just cleaned) equals `work` field for field, with no other fields.
function sameCleanWork(item, work) {
    var k
    var n = 0
    for (k in item) {
        n++
        if (item[k] !== work[k]) return false
    }
    for (k in work) {
        if (Object.prototype.hasOwnProperty.call(work, k)) n--
    }
    return n === 0
}

// An id for a book whose own id another book has: with the end of its CID, and
// a number when somebody took that one too. After 20 of those any will do:
// a list can hold thousands of books that all claim the same one.
function freeId(id, cid, taken) {
    var base = id.substring(0, 34) + "-" + cidTag(cid)
    for (var n = 1; taken(id); n++)
        id = safeId(n === 1 ? base : base.substring(0, 37) + "-"
            + (n < 20 ? n : Math.random().toString(36).substring(2, 12)))
    return id
}

function takeWork(map, order, work, keepSource, shared) {
    if (!work || typeof work !== "object") return
    var title = cleanText(work.title, TITLE_MAX)
    var filename = cleanText(work.filename, 180)
    var cid = cleanText(work.cid, 200)
    var kind = kindOf(filename)
    var id = safeId(work.id)
    if (!title || !cid || !kind || !id) return
    var addedAt = stampAddedAt(work.addedAt)
    // Same CID is the same file. An id already taken by another CID is a
    // different work: give it its own id instead of folding it into (or,
    // when it arrives first, pushing out) the one that holds the id.
    var existing = map["cid:" + cid]
    if (!existing) id = freeId(id, cid, function (k) { return !!map[k] })
    if (existing) {
        // Before the first change to an object reused from an input list,
        // swap in a copy of it.
        var mine = function () {
            if (shared && shared.has(existing)) {
                var copy = Object.assign({}, existing)
                shared.delete(existing)
                map[existing.id] = copy
                map["cid:" + existing.cid] = copy
                existing = copy
            }
            return existing
        }
        if (addedAt > 0 && (!existing.addedAt || addedAt < existing.addedAt))
            mine().addedAt = addedAt
        if (keepSource) {
            var exSource = safeSource(work.source)
            if (exSource && !existing.source) mine().source = exSource
            var exHold = safeSource(work.holdPath)
            if (exHold && !existing.holdPath) mine().holdPath = exHold
            if ((work.mine || exSource || exHold) && (!existing.mine || existing.kept)) {
                mine().mine = true
                delete existing.kept
            }
        }
        var inCover = cleanText(work.cover, 200)
        if (inCover && !existing.cover) mine().cover = inCover
        // A blank white thumbnail is no thumbnail: it never takes the place
        // of a real one, and a real one that comes later replaces it.
        var inPng = cleanInlineCover(work.coverPng)
        if (inPng && !inlineCoverLooksBlank(inPng)
                && (!existing.coverPng || inlineCoverLooksBlank(existing.coverPng)))
            mine().coverPng = inPng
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
    var cover = cleanText(work.cover, 200)
    if (cover) item.cover = cover
    var png = cleanInlineCover(work.coverPng)
    if (png && !inlineCoverLooksBlank(png)) item.coverPng = png
    if (shared && sameCleanWork(item, work)) {
        item = work
        shared.add(item)
    }
    map[id] = item
    map["cid:" + cid] = item
    order.push(id)
}

// cid -> book and id -> book for one shelf list (Library keeps one, for
// the list currently in `works`).
function shelfIndex(list) {
    var byCid = new Map()
    var byId = new Map()
    var i
    for (i = 0; i < (list || []).length; i++) {
        var w = list[i]
        if (!w) continue
        var cid = cleanText(w.cid, 200)
        var id = safeId(w.id)
        if (cid && !byCid.has(cid)) byCid.set(cid, w)
        if (id && !byId.has(id)) byId.set(id, w)
    }
    return { list: list, byCid: byCid, byId: byId }
}

// What merging `w` into `existing` would change (merge with keepSource
// false): an older add time, a cover CID or cover picture it lacks.
function catalogUpdate(existing, w, now, deliveredAt) {
    var up = null
    // A book with no add time of its own gets the message's (applyCatalogList).
    var addedAt = stampAddedAt(w.addedAt, now) || deliveredAt || 0
    if (addedAt > 0 && (!existing.addedAt || addedAt < existing.addedAt))
        (up = up || {}).addedAt = addedAt
    var inCover = cleanText(w.cover, 200)
    if (inCover && !existing.cover) (up = up || {}).cover = inCover
    // A blank white thumbnail is no thumbnail (as in takeWork): it never
    // takes the place of a real one, and a real one replaces it.
    if (w.coverPng && (!existing.coverPng || inlineCoverLooksBlank(existing.coverPng))) {
        var inPng = cleanInlineCover(w.coverPng)
        if (inPng && inPng !== existing.coverPng && !inlineCoverLooksBlank(inPng))
            (up = up || {}).coverPng = inPng
    }
    return up
}

// True when merging catalog `listed` onto the indexed shelf would change
// nothing: every book is already there and brings no older add time and no
// cover it lacks. Store history repeats the same catalogs again and again.
function catalogChangesNothing(index, listed, deliveredAt) {
    var now = Date.now()
    var i
    for (i = 0; i < (listed || []).length; i++) {
        var w = listed[i]
        if (!w || typeof w !== "object") continue
        var title = cleanText(w.title, TITLE_MAX)
        var filename = cleanText(w.filename, 180)
        var cid = cleanText(w.cid, 200)
        var id = safeId(w.id)
        if (!title || !cid || !kindOf(filename) || !id) continue   // merge drops it too
        var existing = index.byCid.get(cid)
        if (!existing || catalogUpdate(existing, w, now, deliveredAt)) return false
    }
    return true
}

// merge(shelf, listed) for one incoming catalog, keeping the shelf's own
// objects: a book the catalog does not change is the same object, one it
// changes is a copy, new books are appended; then the add-time order.
// `index` is shelfIndex(shelf) and is kept up to date. Returns
// { list, changed, added } (added: the new books). When the shelf is full, books
// picked at random make room, so nobody can fill it up for good; never one
// that `stays(work)`.
function mergeCatalogOnto(shelf, listed, index, stays) {
    var now = Date.now()
    var replaced = new Map()    // shelf object -> its updated copy
    var copyOf = new Map()      // updated copy -> shelf object
    var added = []
    var i
    for (i = 0; i < (listed || []).length; i++) {
        var w = listed[i]
        if (!w || typeof w !== "object") continue
        var title = cleanText(w.title, TITLE_MAX)
        var filename = cleanText(w.filename, 180)
        var cid = cleanText(w.cid, 200)
        var kind = kindOf(filename)
        var id = safeId(w.id)
        if (!title || !cid || !kind || !id) continue
        var existing = index.byCid.get(cid)
        if (existing) {
            var up = catalogUpdate(existing, w, now)
            if (!up) continue
            var copy = Object.assign({}, existing, up)
            // A second update to the same book replaces the first copy.
            var original = copyOf.has(existing) ? copyOf.get(existing) : existing
            copyOf.set(copy, original)
            replaced.set(original, copy)
            index.byCid.set(cleanText(copy.cid, 200), copy)
            if (safeId(copy.id)) index.byId.set(safeId(copy.id), copy)
            continue
        }
        id = freeId(id, cid, function (k) { return index.byId.has(k) })
        var made = {}
        takeWork(made, [], { id: id, title: title, author: w.author, filename: filename, cid: cid,
                             size: w.size, addedAt: w.addedAt, chain: w.chain, name: w.name,
                             cover: w.cover, coverPng: w.coverPng }, false)
        var item = made["cid:" + cid]
        if (!item) continue
        added.push(item)
        index.byCid.set(cid, item)
        index.byId.set(item.id, item)
    }
    if (!added.length && !replaced.size)
        return { list: shelf, changed: false, added: [] }
    var next = []
    for (i = 0; i < (shelf || []).length; i++) {
        var s = shelf[i]
        next.push(replaced.has(s) ? replaced.get(s) : s)
    }
    next = next.concat(added)
    if (next.length > WORKS_MAX) {
        var loose = next.filter(function (w) { return !(stays && stays(w)) })
        var gone = new Set()
        while (loose.length && next.length - gone.size > WORKS_MAX) {
            var at = Math.floor(Math.random() * loose.length)
            var w0 = loose[at]
            loose[at] = loose[loose.length - 1]
            loose.pop()
            gone.add(w0)
            index.byCid.delete(cleanText(w0.cid, 200))
            index.byId.delete(safeId(w0.id))
        }
        next = next.filter(function (x) { return !gone.has(x) })
        added = added.filter(function (x) { return !gone.has(x) })
    }
    next = byAddTime(next)
    index.list = next
    return { list: next, changed: true, added: added }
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
    // A book that cleaning leaves as it was keeps its object (cards then see
    // no change); it is copied before merge changes anything in it.
    var shared = new Set()
    if (works) {
        for (i = 0; i < works.length; i++) takeWork(map, order, works[i], keepFirst, shared)
    }
    if (hasExtra) {
        if (extra.length !== undefined) {
            for (i = 0; i < extra.length; i++) takeWork(map, order, extra[i], !!keepSource, shared)
        } else {
            takeWork(map, order, extra, keepSource === undefined ? true : !!keepSource, shared)
        }
    }
    var next = []
    for (i = 0; i < order.length; i++) next.push(map[order[i]])
    return byAddTime(next)
}

// A card this install shared. Kept (Open=Keep) is Your Shelf, but it must
// not fold other people's titles off Parallel Shelf.
function isOwnCard(w) {
    return !!(w && w.mine === true)
}

// A card this install holds: shared, or kept onto Your Shelf. Same CID is
// the same file, so a held card beats a stranger whatever addedAt they claim.
function isHeldCard(w) {
    return !!(w && (w.mine === true || w.kept === true))
}

// Which of two cards for the same CID to show. Held always wins.
// Between two strangers the older one wins; a stranger can backdate
// addedAt, which is why the date never beats a held card.
function preferCard(prev, w) {
    var ph = isHeldCard(prev)
    var wh = isHeldCard(w)
    if (ph !== wh) return wh ? w : prev
    var pa = stampAddedAt(prev.addedAt)
    var wa = stampAddedAt(w.addedAt)
    return (wa && (!pa || wa < pa)) ? w : prev
}

// One card per CID: the same CID is the same file, so this hides nothing.
function uniqueCid(list) {
    var best = {}
    var order = []
    var i
    for (i = 0; i < (list || []).length; i++) {
        var w = list[i]
        if (!w) continue
        var cid = cleanText(w.cid, 200)
        if (!cid) continue
        var prev = best[cid]
        if (!prev) {
            best[cid] = w
            order.push(cid)
            continue
        }
        best[cid] = preferCard(prev, w)
    }
    var next = []
    for (i = 0; i < order.length; i++) next.push(best[order[i]])
    return next
}

// Cards to show. Same CID: one card (held first). Same title or a title
// that is an own card's author: the shared card stays and the stranger's
// is folded under it. A kept card does not fold stranger titles. A
// stranger's card never hides another card, whatever addedAt it claims.
// Same file uploaded twice has two CIDs. Same name and same byte size is
// the same book: keep the copy this install holds, else the newest upload of
// one sharer (an old upload nobody seeds any more is the usual leftover).
function fileKey(w) {
    var name = cleanText(w && w.filename, 300).toLowerCase()
    var size = Math.floor(Number(w && w.size) || 0)
    return name && size > 0 ? name + "|" + size : ""
}

// Name and size are only what a list says, so two strangers' books are the
// same only when `sharerOf(work)`, their proven sharer, is.
function dropSameFile(list, isHeld, sharerOf) {
    var held = typeof isHeld === "function" ? isHeld : isHeldCard
    var here = new Set()
    var times = new Map()
    var best = new Map()
    var works = list || []
    works.forEach(function (w) {
        var key = fileKey(w)
        if (!key) return
        times.set(key, (times.get(key) || 0) + 1)
        if (held(w)) here.add(key)
    })
    function newestOf(w) {
        var key = fileKey(w)
        if (!key || times.get(key) < 2) return w
        var group = here.has(key) ? (held(w) ? key : "") : key + "|" + ((sharerOf && sharerOf(w)) || w.cid)
        if (!group) return null
        var cur = best.get(group)
        if (!cur || stampAddedAt(w.addedAt) > stampAddedAt(cur.addedAt)) best.set(group, w)
        return best.get(group)
    }
    works.forEach(newestOf)
    return works.filter(function (w) { return newestOf(w) === w })
}

// The same book by what the lists say: title and size. Not proof that the files
// are the same, so it is only ever offered.
function sameCopy(a, b) {
    var size = Math.floor(Number(a && a.size) || 0)
    var title = titleKey(a && a.title)
    return !!title && size > 0 && size === Math.floor(Number(b && b.size) || 0) && title === titleKey(b && b.title)
}

// Another entry of a book that could not be fetched: one that is already here,
// else (with `far`) the newest. `tried` holds the CIDs that failed.
function otherCopy(list, work, tried, isHere, far) {
    var best = null
    var bestHere = false
    ;(list || []).forEach(function (w) {
        if (!w || !w.cid || w.cid === work.cid || tried[w.cid] || !sameCopy(w, work)) return
        var here = !!isHere(w)
        if (!here && !far) return
        if (!best || (here && !bestHere)
                || (here === bestHere && stampAddedAt(w.addedAt) > stampAddedAt(best.addedAt))) {
            best = w
            bestHere = here
        }
    })
    return best ? { work: best, here: bestHere } : null
}

function uniqueCards(list, isHeld) {
    var own = typeof isHeld === "function" ? isHeld : isOwnCard
    var ordered = byAddTime(uniqueCid(list))
    var titles = {}
    var authors = {}
    var i
    for (i = 0; i < ordered.length; i++) {
        var o = ordered[i]
        if (!own(o)) continue
        var ot = titleKey(o.title)
        var oa = authorKey(o.author)
        if (ot) titles[ot] = true
        if (oa) authors[oa] = true
    }
    var out = []
    for (i = 0; i < ordered.length; i++) {
        var w = ordered[i]
        if (!w) continue
        if (!own(w)) {
            var t = titleKey(w.title)
            var a = authorKey(w.author)
            if (t && (titles[t] || authors[t]))
                continue
            if (a && titles[a])
                continue
        }
        out.push(w)
    }
    return out
}

// Oldest original add time first (catalog addedAt / Delivery announce).
// Missing times stay after dated cards and keep their relative order —
// not the order this install first fetched them.
function byAddTime(list) {
    var rows = []
    var now = Date.now()
    var i
    // Each add time is read once, before the sort (the comparator runs
    // n log n times and used to call Date.now() in every call).
    for (i = 0; i < (list || []).length; i++) {
        if (list[i]) rows.push({ w: list[i], i: i, at: stampAddedAt(list[i].addedAt, now) })
    }
    rows.sort(function (a, b) {
        var aa = a.at
        var bb = b.at
        if (aa && bb && aa !== bb) return aa - bb
        if (aa && !bb) return -1
        if (!aa && bb) return 1
        return a.i - b.i
    })
    var next = []
    for (i = 0; i < rows.length; i++) next.push(rows[i].w)
    return next
}

// A card keeps the slot it first landed in. Catalog history is add-time
// ordered, so an older CID would otherwise jump in front of cards that
// already have a cover. Keep existing CIDs in place, drop gone ones, and
// append newcomers at the end. Never insert, never move.
function freezeCidOrder(have, want) {
    have = (have || []).map(function (c) { return String(c || "") }).filter(function (c) { return !!c })
    want = (want || []).map(function (c) { return String(c || "") }).filter(function (c) { return !!c })
    var wantSet = {}
    var seen = {}
    var out = []
    var i
    var cid
    for (i = 0; i < want.length; i++)
        wantSet[want[i]] = true
    for (i = 0; i < have.length; i++) {
        cid = have[i]
        if (wantSet[cid] && !seen[cid]) {
            out.push(cid)
            seen[cid] = true
        }
    }
    for (i = 0; i < want.length; i++) {
        cid = want[i]
        if (cid && !seen[cid]) {
            out.push(cid)
            seen[cid] = true
        }
    }
    return out
}

// Two cards show the same thing (every field a card or its book view reads).
function sameCard(a, b) {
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
        && String(a.coverPng || "") === String(b.coverPng || "")
}

// `next` in the frozen slot order of `prev`. A book that did not change
// keeps its old object, so its card's bindings see no change at all.
function freezeWorkList(prev, next) {
    var have = []
    var want = []
    var byCid = {}
    var prevByCid = {}
    var i
    for (i = 0; i < (next || []).length; i++) {
        var w = next[i]
        var cid = w && w.cid ? String(w.cid) : ""
        if (!cid) continue
        if (!byCid[cid]) byCid[cid] = w
        want.push(cid)
    }
    for (i = 0; i < (prev || []).length; i++) {
        var p = prev[i]
        var pcid = p && p.cid ? String(p.cid) : ""
        if (!pcid) continue
        have.push(pcid)
        if (!prevByCid[pcid]) prevByCid[pcid] = p
    }
    var order = freezeCidOrder(have, want)
    var out = []
    for (i = 0; i < order.length; i++) {
        var fresh = byCid[order[i]]
        if (!fresh) continue
        var old = prevByCid[order[i]]
        out.push(old && sameCard(old, fresh) ? old : fresh)
    }
    return out
}

// Shelf reveal. A card is built only once its cover has already loaded
// off the grid, and cards arrive a few at a time so the shelf fills from
// top to bottom. Returns the next CIDs to append, or [] to wait.
// Waits for a full batch unless every remaining candidate is ready or
// `force` is set (a batch has been waiting too long).
function revealBatch(order, revealed, ready, skip, max, force) {
    revealed = revealed || {}
    ready = ready || {}
    skip = skip || {}
    max = Math.max(1, Number(max) || 3)
    var batch = []
    var remaining = 0
    var i
    for (i = 0; i < (order || []).length; i++) {
        var cid = String(order[i] || "")
        if (!cid || revealed[cid] || skip[cid]) continue
        remaining++
        if (ready[cid] && batch.length < max) batch.push(cid)
    }
    if (!batch.length) return []
    if (batch.length >= max || batch.length === remaining || force) return batch
    return []
}

// CIDs whose cover should be loading off the grid: the next `ahead`
// unrevealed ones in slot order, plus revealed cards whose own picture
// has not arrived yet (their preload keeps the cached URL alive).
// maxWaiting caps the revealed-but-unpainted ones (big shelves: only the
// first few keep a preload; cards further down load when they scroll in).
function warmCids(order, revealed, cardReady, skip, ahead, maxWaiting) {
    revealed = revealed || {}
    cardReady = cardReady || {}
    skip = skip || {}
    ahead = Math.max(1, Number(ahead) || 9)
    var capWaiting = Number(maxWaiting) > 0 ? Number(maxWaiting) : Infinity
    var out = []
    var queued = 0
    var waiting = 0
    var i
    for (i = 0; i < (order || []).length; i++) {
        var cid = String(order[i] || "")
        if (!cid) continue
        if (revealed[cid]) {
            if (!cardReady[cid] && waiting < capWaiting) {
                out.push(cid)
                waiting++
            }
            continue
        }
        if (skip[cid] || queued >= ahead) continue
        out.push(cid)
        queued++
        if (queued >= ahead && waiting >= capWaiting) break
    }
    return out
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
            var cover = cleanText(shared.cover, 200) || cleanText(w.cover, 200)
            if (cover) kept.cover = cover
            kept.mine = true
            next.push(kept)
            replaced = true
        } else {
            next.push(w)
        }
    }
    if (!replaced) return uniqueCards(merge(works, shared, true))
    return uniqueCards(merge(next, null, true))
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

// The list everyone gets. It never carries dest, source, holdPath or mine.
// `heard`: who shared these books, for the copy of the list kept here.
function catalogDocument(works, heard, packOf) {
    return bookListText(works, false, heard, packOf)
}

// The list saved here: with mine, and the file name as it is.
function shelfDocument(works) {
    return bookListText(works, true)
}

// Plain ASCII, so one character is one byte and it can be cut into upload
// pieces anywhere.
function bookListText(works, own, heard, packOf) {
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
            filename: own ? w.filename : (fileNameOf(w.filename) || w.filename),
            cid: w.cid,
            size: w.size,
            addedAt: w.addedAt
        }
        var chain = validChainCid(w.chain)
        if (chain) item.chain = chain
        var name = isValidLnsName(w.name) ? w.name : ""
        if (name) item.name = name
        var cover = cleanText(w.cover, 200)
        if (cover) item.cover = cover
        if (own && w.mine) item.mine = true
        list.push(item)
    }
    var doc = { kind: "parallel-shelf", version: 1, works: list }
    namePacks(doc, packOf)
    if (heard) doc.heard = heard
    var text = JSON.stringify(doc)
    return text.replace(/[\u007f-\uffff]/g, function (ch) {
        return "\\u" + ("0000" + ch.charCodeAt(0).toString(16)).slice(-4)
    })
}

// The path of a PNG next to the view's files; "" for any other name.
// `url` is what Qt.resolvedUrl(name) gave.
function viewPngPath(name, url) {
    name = String(name || "")
    if (!name || name.indexOf("/") >= 0 || name.indexOf(":") >= 0
            || name.indexOf("..") >= 0 || name.indexOf("file") === 0
            || name.indexOf("data") === 0)
        return ""
    var u = String(url || "")
    if (u.indexOf("file:") === 0) {
        u = u.replace(/^file:\/\//i, "")
        if (u.indexOf("localhost/") === 0)
            u = u.substring("localhost".length)
        try { u = decodeURIComponent(u) } catch (e) {}
    }
    return u.charAt(0) === "/" && u.indexOf(".png") > 0 && u.indexOf(":") < 0 ? u : ""
}

function split(text, size) {
    var parts = []
    var i
    for (i = 0; i < text.length; i += size) parts.push(text.substring(i, i + size))
    if (!parts.length) parts.push("")
    return parts
}

// ---- Cover packs -----------------------------------------------------------
// The small covers of up to 100 books in one file on Storage, so that readers
// fetch one file, once. A book list, and a message with books, names its packs
// ([CID, size]) and, with each book, the number of its pack. Older versions
// pass over both.

var PACK_BOOKS_MAX = 100
var PACK_BYTES_MAX = 1700000    // 100 covers of COVER_INLINE_MAX, and some
var PACKS_MAX = 50              // of one list

function namePacks(doc, packOf) {
    var packs = [], at = {}
    if (packOf) doc.works.forEach(function (w) {
        var pack = packOf.get(w.cid)
        if (!pack) return
        if (at[pack[0]] === undefined && packs.length < PACKS_MAX) at[pack[0]] = packs.push(pack) - 1
        if (at[pack[0]] !== undefined) w.pack = at[pack[0]]
    })
    if (packs.length) doc.packs = packs
    return doc
}

function coverPack(works) {
    return JSON.stringify({ kind: "parallel-shelf-covers", version: 1, covers: works.map(function (w) {
        return [w.cid, cleanInlineCover(w.coverPng)]
    }) })
}

// Book CID -> small cover. null if anything in it is not as it should be: a
// pack that is wrong in one place is not believed in another.
function readCoverPack(text) {
    if (!text || text.length > PACK_BYTES_MAX) return null
    var doc = readJson(text)
    if (!doc || doc.kind !== "parallel-shelf-covers" || doc.version !== 1 || !Array.isArray(doc.covers)
            || !doc.covers.length || doc.covers.length > PACK_BOOKS_MAX) return null
    var covers = new Map()
    var fine = doc.covers.every(function (one) {
        if (!Array.isArray(one) || one.length !== 2 || typeof one[0] !== "string" || typeof one[1] !== "string"
                || !one[0] || cleanText(one[0], 200) !== one[0] || covers.has(one[0])
                || !one[1] || cleanInlineCover(one[1]) !== one[1]) return false
        covers.set(one[0], one[1])
        return true
    })
    return fine ? covers : null
}

// Book CID -> [pack CID, size], as a book list says.
function listedPacks(doc) {
    var packs = (doc && Array.isArray(doc.packs) ? doc.packs : []).slice(0, PACKS_MAX).map(function (p) {
        var cid = Array.isArray(p) && typeof p[0] === "string" ? cleanText(p[0], 200) : ""
        return cid && holdName(cid) && p[1] > 0 && p[1] <= PACK_BYTES_MAX ? [cid, Math.floor(p[1])] : null
    })
    var out = new Map()
    if (packs.length && Array.isArray(doc.works)) doc.works.forEach(function (w) {
        var pack = w && typeof w.pack === "number" && packs[w.pack]
        if (pack && typeof w.cid === "string") out.set(cleanText(w.cid, 200), pack)
    })
    return out
}

// Codex block size (uploadInit). Backpack uses 512 KiB over 128 KiB on HTTP;
// QML IPC cannot carry that as one string, so pieces stay IPC_PIECE.
var BLOCK = 65536
var IPC_PIECE = 8192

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
    var cover = cleanText(w.cover, 200)
    if (cover) item.cover = cover
    return item
}

// Thumbnail checks run per book on every shelf rebuild; with thousands of
// books, re-checking the same text each time cost ~0.7 s per rebuild.
// Answers are pure, so they are remembered per thumbnail text.
// Each memo holds up to MEMO_MAX answers (3x WORKS_MAX covers), then
// starts over. One shared 20,000 count used to empty both at 10,000 covers.
var MEMO_MAX = 60000
var _inlineMemo = {}
var _blankMemo = {}
var _inlineCount = 0
var _blankCount = 0
var _coverKeyMemo = new Map()
function _memoRoom(which) {
    if (which === "blank") {
        if (++_blankCount > MEMO_MAX) { _blankMemo = {}; _blankCount = 0 }
        return
    }
    if (++_inlineCount > MEMO_MAX) { _inlineMemo = {}; _inlineCount = 0 }
}

function cleanInlineCover(raw) {
    if (!raw) return ""
    var key = typeof raw === "string" ? raw : String(raw)
    var hit = _inlineMemo[key]
    if (hit !== undefined) return hit
    var out = cleanInlineCoverUncached(key)
    _memoRoom("inline")
    _inlineMemo[key] = out
    return out
}

function cleanInlineCoverUncached(raw) {
    var s = String(raw || "").replace(/\s+/g, "")
    if (s.indexOf("data:image/png;base64,") === 0)
        s = s.substring("data:image/png;base64,".length)
    else if (s.indexOf("data:image/jpeg;base64,") === 0)
        s = s.substring("data:image/jpeg;base64,".length)
    if (s.length < 32 || s.length > COVER_INLINE_MAX)
        return ""
    // Same answer as decoding it all (b64decode drops the same characters),
    // but only the magic bytes are decoded: this runs per card and per
    // announce, and a full 12 KB decode costs ~20 ms in V4.
    var digits = s.replace(/[^A-Za-z0-9+/]/g, "")
    var head = b64decode(digits.substring(0, 12))
    if (!isPng(head) && !isJpeg(head))
        return ""
    var n = Math.floor(digits.length * 3 / 4)
    if (n < 24 || n > COVER_PNG_MAX)
        return ""
    return s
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
// DELIVERY_WORKS_MAX entries and DELIVERY_BYTES_MAX bytes (48 KiB) for margin.
// Optional small coverPng (base64) is packed after the works list if it fits.
// Priority order within the cap: own shared works first, F9 kept works second,
// then others (newest-first within each tier).
function ownedCidSet(identity, extra) {
    var set = cidSetOf(extra)
    var ident = readIdentity(identity)
    if (ident && ident.owned) {
        var k
        for (k in ident.owned) {
            var cid = cleanText(k, 200)
            if (cid) set[cid] = true
        }
    }
    return set
}

function authoredEntry(ident, work) {
    var identOk = readIdentity(ident)
    var wcid = cleanText(work && work.cid, 200)
    var id = safeId(work && work.id)
    if (!identOk || !wcid || !id) return null
    var seq = ownedSeq(identOk, wcid) || 1
    var sig = cryptoSign(identOk.seed, workSignText(identOk.pub, wcid, id, work.addedAt, seq))
    if (!sig) return null
    return {
        cid: wcid,
        seq: seq,
        sig: sig,
        id: id,
        addedAt: stampAddedAt(work.addedAt)
    }
}

// Same length as a real Ed25519 signature in base64, so the size check in
// signedPointerText can shrink first and sign the final list once.
var ANNOUNCE_SIG_PLACEHOLDER = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=="

function announceCids(obj) {
    var cids = []
    var works = (obj && obj.works) || []
    var i
    for (i = 0; i < works.length; i++) {
        var listedCid = cleanText(works[i] && works[i].cid, 200)
        if (listedCid) cids.push(listedCid)
    }
    return cids
}

// Authored-claim texts attachSignatures would sign for these works and are
// not remembered yet, so a caller can sign them one per tick beforehand.
function unsignedClaimTexts(identity, works, ownedExtra, claimWorks) {
    var ident = readIdentity(identity)
    if (!ident) return []
    var owned = ownedCidSet(ident, ownedExtra)
    var list = (works || []).concat(claimWorks || [])
    var seen = {}
    var out = []
    var i
    for (i = 0; i < list.length; i++) {
        var w = list[i]
        var wcid = cleanText(w && w.cid, 200)
        var id = safeId(w && w.id)
        if (!wcid || !id || !owned[wcid] || seen[wcid]) continue
        seen[wcid] = true
        var text = workSignText(ident.pub, wcid, id, w.addedAt, ownedSeq(ident, wcid) || 1)
        if (!cryptoHasSigned(ident.seed, text)) out.push(text)
    }
    return out
}

function attachSignatures(obj, identity, ownedExtra, retracts, claimWorks, placeholderSig) {
    var ident = readIdentity(identity)
    if (!ident || !obj) return obj
    var owned = ownedCidSet(ident, ownedExtra)
    var authored = []
    var seen = {}
    var works = obj.works || []
    var i
    for (i = 0; i < works.length; i++) {
        var w = works[i]
        var wcid = cleanText(w && w.cid, 200)
        if (!wcid || !owned[wcid] || seen[wcid]) continue
        var signed = authoredEntry(ident, w)
        if (signed) {
            authored.push(signed)
            seen[wcid] = true
        }
    }
    var extra = claimWorks || []
    for (i = 0; i < extra.length; i++) {
        var claim = extra[i]
        var claimCid = cleanText(claim && claim.cid, 200)
        if (!claimCid || !owned[claimCid] || seen[claimCid]) continue
        var claimSigned = authoredEntry(ident, claim)
        if (claimSigned) {
            authored.push(claimSigned)
            seen[claimCid] = true
        }
    }
    if (authored.length) obj.authored = authored
    var events = []
    var list = retracts || []
    for (i = 0; i < list.length; i++) {
        var ev = publicRetract(list[i])
        if (ev) events.push(ev)
    }
    if (events.length) obj.retracts = events
    // Your key goes out with what you share yourself. On a list of other
    // people's books it would only tell which lists come from you.
    delete obj.pub
    if (!authored.length && !events.length) return obj
    obj.pub = ident.pub
    if (placeholderSig) {
        obj.sig = ANNOUNCE_SIG_PLACEHOLDER
        return obj
    }
    var announceSig = cryptoSign(ident.seed, announceSignText(ident.pub, obj.cid || "", announceCids(obj)))
    if (announceSig) obj.sig = announceSig
    return obj
}

// The oldest book of others, or the oldest of your own when there is none.
function dropOldest(works, owned) {
    var i = works.findIndex(function (w) { return !(owned && owned[w.cid]) })
    works.splice(Math.max(0, i), 1)
}

function signedPointerText(obj, identity, ownedExtra, retracts, maxBytes, claimWorks) {
    var extra = claimWorks || []
    obj = attachSignatures(obj, identity, ownedExtra, retracts, extra, true)
    var text = escapeAscii(JSON.stringify(obj))
    var cap = maxBytes || DELIVERY_BYTES_MAX
    while (text.length > cap) {
        // A book takes its claim with it. (Claims were dropped on their own
        // once, and came right back: with long titles that never ended.)
        var left = obj.retracts || []
        if (left.length) left = left.slice(0, -1)
        else if (extra.length) extra = extra.slice(0, -1)
        else if (obj.works && obj.works.length) dropOldest(obj.works, ownedExtra)
        else break
        delete obj.retracts
        delete obj.authored
        delete obj.sig
        obj = attachSignatures(obj, identity, ownedExtra, left, extra, true)
        text = escapeAscii(JSON.stringify(obj))
    }
    if (obj && obj.sig === ANNOUNCE_SIG_PLACEHOLDER) {
        var ident = readIdentity(identity)
        var sig = ident ? cryptoSign(ident.seed, announceSignText(ident.pub, obj.cid || "", announceCids(obj))) : ""
        if (sig) obj.sig = sig
        else delete obj.sig
        text = escapeAscii(JSON.stringify(obj))
    }
    return text
}

function catalogPointer(cid, works, priority, signOpts) {
    cid = cleanText(cid, 200)
    if (!works || !works.length) {
        var empty = { kind: "shelf", cid: cid }
        if (signOpts && signOpts.identity)
            return signedPointerText(empty, signOpts.identity, signOpts.ownedCids, signOpts.retracts,
                0, signOpts.claimWorks)
        return JSON.stringify(empty)
    }
    var ownSet = cidSetOf(priority && priority.ownCids)
    var keptSet = cidSetOf(priority && priority.keptCids)
    var deduped = uniqueCards(works)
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
    var byCid = {}
    for (i = 0; i < deduped.length; i++) {
        if (deduped[i] && deduped[i].cid)
            byCid[cleanText(deduped[i].cid, 200)] = deduped[i]
    }
    var pointer = { kind: "shelf", cid: cid, works: picked }
    if (picked.length < deduped.length) pointer.more = true
    var coverTurn = priority ? Math.max(0, Math.floor(Number(priority.coverTurn) || 0)) : 0
    if (signOpts && signOpts.identity) {
        var signed = signedPointerText(pointer, signOpts.identity, signOpts.ownedCids, signOpts.retracts,
            DELIVERY_BYTES_MAX, signOpts.claimWorks)
        var obj = readJson(signed)
        if (!obj)
            return signed
        obj = withPacks(obj, priority && priority.packOf)
        packHeardClaims(obj, signOpts.heard, DELIVERY_BYTES_MAX, coverTurn)
        packInlineCovers(obj, byCid, DELIVERY_BYTES_MAX, coverTurn)
        return escapeAscii(JSON.stringify(obj))
    }
    pointer = withPacks(pointer, priority && priority.packOf)
    packInlineCovers(pointer, byCid, DELIVERY_BYTES_MAX, coverTurn)
    return escapeAscii(JSON.stringify(pointer))
}

// The message with its packs named, if that fits.
function withPacks(pointer, packOf) {
    var named = namePacks(JSON.parse(JSON.stringify(pointer)), packOf)
    return escapeAscii(JSON.stringify(named)).length <= DELIVERY_BYTES_MAX ? named : pointer
}

// Each claim carries its own signature, so these go in after ours. A few per
// message; `turn` moves on, so every one gets its turn.
function packHeardClaims(pointer, heard, cap, turn) {
    var all = heard ? heardClaims(pointer.works, heard, 2 * DELIVERY_WORKS_MAX) : []
    var start = all.length ? (turn * HEARD_SENT_MAX) % all.length : 0
    pointer.heard = all.slice(start).concat(all.slice(0, start)).slice(0, HEARD_SENT_MAX)
    if (!pointer.heard.length || escapeAscii(JSON.stringify(pointer)).length > cap)
        delete pointer.heard
}

// Inline JPEG/PNG is not part of announceSignText (pub+cid+cids). Pack it
// after signatures so pub/authored/retracts/sig cannot squeeze coverPng
// out, then stringify without re-signing. Only a few fit in 48 KiB, so
// `turn` rotates which covers ride each announce; receivers keep the first
// coverPng they see per CID, so every cover reaches them over time.
function packInlineCovers(pointer, byCid, cap, turn) {
    if (!pointer || !pointer.works || !pointer.works.length)
        return pointer
    var used = escapeAscii(JSON.stringify(pointer)).length
    var picked = pointer.works
    var order = []
    var i
    for (i = picked.length - 1; i >= 0; i--) {
        var has = byCid[cleanText(picked[i] && picked[i].cid, 200)]
        var hasPng = has ? cleanInlineCover(has.coverPng) : ""
        if (hasPng && !inlineCoverLooksBlank(hasPng))
            order.push(i)
    }
    var start = order.length ? (Math.max(0, Math.floor(Number(turn) || 0)) % order.length) : 0
    order = order.slice(start).concat(order.slice(0, start))
    var j
    for (j = 0; j < order.length; j++) {
        i = order[j]
        var src = byCid[cleanText(picked[i] && picked[i].cid, 200)]
        var png = src ? cleanInlineCover(src.coverPng) : ""
        // A blank white thumbnail is never sent: others would show a white card.
        if (!png || inlineCoverLooksBlank(png))
            continue
        var withPng = {}
        var k
        for (k in picked[i]) {
            if (Object.prototype.hasOwnProperty.call(picked[i], k))
                withPng[k] = picked[i][k]
        }
        withPng.coverPng = png
        var oldEnc = escapeAscii(JSON.stringify(picked[i]))
        var newEnc = escapeAscii(JSON.stringify(withPng))
        if (used - oldEnc.length + newEnc.length > cap)
            continue
        used += newEnc.length - oldEnc.length
        picked[i] = withPng
    }
    pointer.works = picked
    return pointer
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
// from plain JSON or base64. Returns { cid, works, retracts } or null.
// 0.3.7 shelf-retract events are a separate kind so 0.3.6 ignores them.
function readAnnouncement(body) {
    if (body && body.length > MESSAGE_CHARS_MAX) return null
    var obj = readJson(body) || readJson(b64decode(body))
    if (!obj) return null
    if (obj.kind === RETRACT_KIND) {
        var only = readRetract(obj)
        if (!only) return null
        return { cid: "", works: [], retracts: [only], pub: only.pub, authored: [], sig: "" }
    }
    if (obj.kind !== "shelf" || typeof obj.cid !== "string") return null
    var cid = cleanText(obj.cid, 200)
    var listed = []
    if (Array.isArray(obj.works)) {
        // A sender packs at most DELIVERY_WORKS_MAX works (catalogPointer);
        // a longer list did not come from Parallel Shelf.
        listed = merge(obj.works.slice(0, DELIVERY_WORKS_MAX), null, false)
    }
    var retracts = []
    if (Array.isArray(obj.retracts)) {
        obj.retracts.slice(-MESSAGE_ITEMS_MAX).forEach(function (one) {
            var ev = readRetract(one)
            if (ev) retracts.push(ev)
        })
    }
    if (!cid && !listed.length && !retracts.length) return null
    return {
        cid: cid,
        works: listed,
        // The list has books that are not in the message (older versions don't say so).
        more: obj.more === true || listed.length >= DELIVERY_WORKS_MAX,
        packs: listedPacks(obj),
        retracts: retracts,
        pub: cleanText(obj.pub, 88),
        sig: cleanText(obj.sig, 128),
        authored: readAuthored(obj.authored).concat(
            readAuthored(obj.heard).filter(function (c) { return c.pub && c.id }))
    }
}

// The works in a catalog document, cleaned, or null if it is not one.
function readCatalog(text, keepSource) {
    var obj = typeof text === "string" ? readJson(text) : text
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
        var s = v.trim()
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
        if (cid) out.push({ cid: String(cid), size: size, name: String(m.filename || "") })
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

var B64_PAIRS = null

// 12 bits per table lookup: about 4x faster than one char at a time in V4.
function b64encode(bytes) {
    var chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    if (!B64_PAIRS) {
        B64_PAIRS = []
        var p
        for (p = 0; p < 4096; p++) B64_PAIRS.push(chars.charAt(p >> 6) + chars.charAt(p & 63))
    }
    var s = String(bytes || "")
    var n = s.length
    var out = ""
    var parts = []
    var i
    for (i = 0; i + 2 < n; i += 3) {
        var t = ((s.charCodeAt(i) & 255) << 16) | ((s.charCodeAt(i + 1) & 255) << 8)
            | (s.charCodeAt(i + 2) & 255)
        out += B64_PAIRS[t >> 12] + B64_PAIRS[t & 4095]
        if (out.length > 8192) {
            parts.push(out)
            out = ""
        }
    }
    if (i < n) {
        var a = s.charCodeAt(i) & 255
        var b = i + 1 < n ? (s.charCodeAt(i + 1) & 255) : 0
        out += chars.charAt(a >> 2) + chars.charAt(((a & 3) << 4) | (b >> 4))
            + (i + 1 < n ? chars.charAt((b & 15) << 2) : "=") + "="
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

// The Store nodes of each network, copied from logos-delivery
// logos_delivery/waku/factory/networks_config.nim (LogosTestConf.storeNodes and
// LogosDevConf.storeNodes). A node does not list them itself. The peer ids change
// when a fleet is redeployed: copy them again on every Delivery bump.
var STORE_NODES = {
    "logos.test": [
        "/dns4/node-01.do-ams3.logos.test.status.im/tcp/30303/p2p/16Uiu2HAmN2cCRGr3UWnuvrguHWGPbey2KjCwiCRHE1ELYiPob9uH",
        "/dns4/node-02.do-ams3.logos.test.status.im/tcp/30303/p2p/16Uiu2HAmPafWwkUdmfNmm9agyNaKhHPkwLKRJx2WzP4YxCtZpsGT",
        "/dns4/node-01.gc-us-central1-a.logos.test.status.im/tcp/30303/p2p/16Uiu2HAmF2zynDrd5N4C3feScpojZy7B7guRcqtVhvynTrmUWqcG",
        "/dns4/node-02.gc-us-central1-a.logos.test.status.im/tcp/30303/p2p/16Uiu2HAmNaXL7SXLyAyqAPxpBDayVnD9R9S5AyMZUhoK6C2L5uEc",
        "/dns4/node-01.ac-cn-hongkong-c.logos.test.status.im/tcp/30303/p2p/16Uiu2HAmLMrXFsmuf8vB9hffn9DuKmjeY1uTsCjZwDrVyBtcBB45",
        "/dns4/node-02.ac-cn-hongkong-c.logos.test.status.im/tcp/30303/p2p/16Uiu2HAmUZVardTBhqmmTK6wHUAm3SB66mEv5SdfoKwf2X77wTk9"
    ],
    "logos.dev": [
        "/dns4/delivery-01.do-ams3.logos.dev.status.im/tcp/30303/p2p/16Uiu2HAmQabBHENv6kgCHAT8Cic517WQqE6RRtrmKVRCDVfazVNj",
        "/dns4/delivery-02.do-ams3.logos.dev.status.im/tcp/30303/p2p/16Uiu2HAmHCgyhHbfhoSdWcsU1ka7Dpx9ZEXfi2qDqSGL2RwnNv4t",
        "/dns4/delivery-01.gc-us-central1-a.logos.dev.status.im/tcp/30303/p2p/16Uiu2HAkwEoBh8ALMQDQbK2augCbpc4Ex8mt4e2JWpP9xnSPetoi",
        "/dns4/delivery-02.gc-us-central1-a.logos.dev.status.im/tcp/30303/p2p/16Uiu2HAm9FDUrL2iGDsEFYntjLAFrZEoENgEYjHvPvM14acFCZ3Z",
        "/dns4/delivery-01.ac-cn-hongkong-c.logos.dev.status.im/tcp/30303/p2p/16Uiu2HAmGrh92YTu2UpCHeY8tWAfUhwCkzt48zcX2jjrimQrbEbq",
        "/dns4/delivery-02.ac-cn-hongkong-c.logos.dev.status.im/tcp/30303/p2p/16Uiu2HAm4e3iRT5XumvXDGy2Xa2XybTJsLtqkTiEQacjs2zq661K"
    ]
}

function storeNodes(network) {
    return STORE_NODES[network] || []
}

// The network a Delivery node is on, from its ID (ENR): the entry "rs" (or
// "rsv") starts with the cluster number, two bytes after the entry's length.
function enrNetwork(enr) {
    var id = /enr:([A-Za-z0-9_-]+)/.exec(String(enr || ""))
    var rs = id && /(?:\x82rs|\x83rsv)(?:\xb8[\s\S]|[\x83-\xb7])([\s\S])([\s\S])/.exec(
        b64decode(id[1].replace(/-/g, "+").replace(/_/g, "/")))
    if (!rs) return ""
    var cluster = rs[1].charCodeAt(0) * 256 + rs[2].charCodeAt(0)
    return { 1: "twn", 2: "logos.test", 3: "logos.dev" }[cluster] || "cluster " + cluster
}

// How a book begins, out of its text blocks: from the first real paragraph on (title pages and
// contents are short lines), as plain text, about `most` characters, cut between two words.
function beginningOf(blocks, most) {
    var lines = (blocks || []).map(function (b) {
        return String(b && b.text || "").replace(/<br\s*\/?>/gi, " ").replace(/<[^>]*>/g, "").replace(/&lt;/g, "<").replace(/&gt;/g, ">")
            .replace(/&quot;/g, "\"").replace(/&amp;/g, "&").replace(/\s+/g, " ").trim()
    }).filter(function (t) { return !!t })
    var first = lines.findIndex(function (t) { return t.length >= 160 })
    var text = lines.slice(Math.max(0, first)).join("\n\n")
    if (text.length <= most) return text
    var cut = text.lastIndexOf(" ", most)
    return text.slice(0, cut > most / 2 ? cut : most).replace(/[\s,;:]+$/, "") + " …"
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

var CHOOSE_AGAIN = "This file is no longer on this machine. Choose file again to add it."
var OFFLINE_BOOK = "Could not reach anyone who has this book. Try again later."
var UNREADABLE_BOOK = "Could not read this book. The file may be damaged."
var TOO_LARGE = "It is larger than Parallel Shelf will open (2 GB)."
var ENTER_NAME = "Enter an LNS name or a CID."

function sizeLabel(bytes) {
    if (typeof bytes !== "number" || bytes !== bytes || bytes <= 0) return ""
    if (bytes < 1000) return bytes + " B"
    if (bytes < 1000000) return (Math.round(bytes / 100) / 10) + " KB"
    return (Math.round(bytes / 100000) / 10) + " MB"
}

// Shown in turn while a private download runs. From the Logos specifications
// (docs/anoncomms/raw/mix.md and logos-mixnet.md in logos-co/logos-lips) and
// docs.logos.co/storage/concepts/mix.
var MIXNET_FACTS = [
    "Your request is wrapped in layers of encryption, like an onion. Each machine on the route peels off one layer and finds only the next stop inside.",
    "A route is three machines long. None of them sees the whole route.",
    "Each machine holds your request for a random moment before passing it on. That makes it hard to match what goes in with what comes out.",
    "Everything in the mixnet is encrypted and cut to the same size. From outside, your book looks like any other traffic in it.",
    "The book comes back to a sealed return address that works only once. Even the machine sending it cannot easily tell who you are.",
    "The mixnet makes it hard to tell who asks for a book, not who shares it. Machines that share books stay visible, so that others can find them."
]

function mixnetFact(waitedMs) {
    var i = Math.floor(Math.max(0, waitedMs) / 15000) % MIXNET_FACTS.length
    return "How the mixnet works, " + (i + 1) + " of " + MIXNET_FACTS.length + ":\n" + MIXNET_FACTS[i]
}

// What the Download popup says about the wait. Measured over the mixnet:
// about half a minute to find a route, then about 25 KB a second from
// a home computer (8.4 MB: 6.5 minutes) and ten times that from a server.
function privateWait(bytes) {
    return "about " + Math.ceil((61 + (Number(bytes) || 0) / 25000) / 60) + " minutes"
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
    return String(query === null || query === undefined ? "" : query).trim()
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

function positionFor(raw, cid) { return positionIn(readPositions(raw), cid) }

function positionIn(map, cid) {
    var key = cleanText(cid, 200)
    if (!key) return null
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
    }
    return JSON.stringify(lastKeys(map, keys, POSITIONS_MAX))
}

function removePosition(raw, cid) {
    var key = cleanText(cid, 200)
    return JSON.stringify(without(readPositions(raw), key))
}

// A name often brings its file's baggage along: "Title (2014, epub) - site.org",
// "Title -- Author -- 2003 -- 9780130412461", its writer's name in front or behind.
// tidyTitle takes off what is surely not the title; what may belong to it stays.
// It is for showing: a book that is shared keeps the title it was shared with.
var _bookFile = /\.(?:epub|pdf|mobi|azw3?|djvu|fb2|txt|md)$/i
var _site = /\b[\w-]+\.(?:com|org|net|io|info|me|ru|se|cc|is|li|co)\b/i
var _bracketed = /\s*(?:\(([^()]*)(?:\)|$)|\[([^\[\]]*)(?:\]|$)|\{([^{}]*)(?:\}|$))/g
var _fileWords = /\b(?:epub|pdf|mobi|azw3|djvu|retail|scan(?:ned)?|ocr|e-?book|library|isbn|converted|unabridged|(?:1[5-9]|20)\d\d)\b/i
var _tail = /[\s,;_-]+(?:epub|pdf|mobi|azw3|djvu|retail|ocr|e-?book|[0-9a-f]{24,}|(?:isbn[\s:]*)?97[89][\d-]{10,14}|(?:www\.)?[\w-]+\.(?:com|org|net|info))$/i
var _yearPress = /[\s,]+(?:1[5-9]|20)\d\d,?(?:\s+[A-Z][\w&.'-]*){0,2}\s+(?:[A-Z]{3,6}|Press|Publishing|Publishers|Publications|Books|Verlag)$/
// A year between dashes, and one at the end after a dash where more than a name stands before it ("George Orwell - 1984" is a title).
var _yearInside = /\s+[-\u2013\u2014]\s+(?:1[5-9]|20)\d\d\s+[-\u2013\u2014]\s+(?=\S)/
var _yearLast = /^(\S+(?:\s+\S+){2,})\s+[-\u2013\u2014]\s+(?:1[5-9]|20)\d\d$/
var _rankName = /(\S+)\s+(?:Sgt|Dr|Prof|Capt|Col|Lt|Rev)\.?(?:\s+[A-Z][\w'.-]*){2,3}$/
var _joins = /^(?:of|and|&|the|a|an|for|to|with|on|from|about|in|is|am|was|my|meet|called)$/i
var LONG_TITLE = 40

function _nameWords(text) { return String(text || "").toLowerCase().split(/[\s.,;]+/).filter(function (w) { return !!w }) }

// The title without its writer's name, in any order, at one of its ends.
function _withoutWriter(title, author) {
    var name = _nameWords(author).sort().join(" ")
    var many = name ? name.split(" ").length : 0
    var words = title.split(" ")
    if (many < 2 || words.length <= many) return title
    function isName(list) { return _nameWords(list.join(" ")).sort().join(" ") === name }
    var rest = words.slice(many)
    if (isName(words.slice(0, many)) && !/^[a-z&'\u2019]/.test(rest[0])) {
        var after = rest.join(" ").replace(/^[\s:,;\u2013\u2014-]+/, "")
        if (after) return after
    }
    rest = words.slice(0, words.length - many)
    if (isName(words.slice(words.length - many)) && !_joins.test(rest[rest.length - 1])) {
        var before = rest.join(" ").replace(/(?:\s+by|[\s:,;\u2013\u2014-]+)$/i, "")
        if (before && !/^by$/i.test(before)) return before
    }
    return title
}

function tidyTitle(raw, author) {
    var whole = cleanText(raw, TITLE_MAX * 4)
    var t = whole.replace(_bookFile, "")
    var parts = t.split(/\s+--\s+/)
    if (parts.length > 2) t = parts[0]
    t = t.replace(/(\w)_ (?=\S)/g, "$1: ")
    if (t.indexOf(" ") < 0 || /\w_\w/.test(t)) t = t.replace(/_+/g, " ")
    t = t.replace(_bracketed, function (all, a, b, c) {
        var inside = a || b || c || ""
        return _site.test(inside) || _fileWords.test(inside) ? "" : all
    })
    var i
    for (i = 0; i < 4 && _tail.test(t); i++) t = t.replace(_tail, "")
    t = t.replace(_yearInside, " - ").replace(_yearLast, "$1")
    if (t.length > LONG_TITLE && _yearPress.test(t)) {
        t = t.replace(_yearPress, "")
        var rank = _rankName.exec(t)
        if (rank && !_joins.test(rank[1])) t = t.substring(0, rank.index + rank[1].length)
    }
    t = _withoutWriter(cleanText(t, TITLE_MAX * 4), author)
    t = cleanText(t.replace(/^[\s,;_-]+|[\s,;:_-]+$/g, ""), TITLE_MAX)
    return /[^\s\d.,;:_-]/.test(t) || t && !/[^\W\d_]/.test(whole.replace(_bookFile, "")) ? t : cleanText(raw, TITLE_MAX)
}

// The name a book goes by where there is little room (its spine, its card on a
// shelf): a long title without what follows its colon or dash. A number of a
// volume stays, it tells one book from the next.
function shortTitle(title) {
    var t = String(title || "")
    if (t.length <= LONG_TITLE) return t
    var cut = /^(.{3,}?)(?:\s*[:;]\s+|\s+[\u2013\u2014-]+\s+|\s+\()(.+)$/.exec(t)
    if (!cut || /\d|\b(?:volume|vol|part|book)\b/i.test(cut[2])) return t
    return cut[1]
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
    base = tidyTitle(base.replace(/\s*\(\d{1,2}\)$/, ""), "")              // (a second download of one file: "(1)")
    var named = /^\S+(?:\s+\S+)?\s+[-\u2013\u2014]\s+\d{4}$/.test(base)          // a name, a dash and a year: the year is the title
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
    while (!named && tokens.length > 1 && /^\d+$/.test(tokens[tokens.length - 1]) && !_joins.test(tokens[tokens.length - 2]))       // ("The Class of 1984" keeps it)
        tokens.pop()
    tokens[tokens.length - 1] = String(tokens[tokens.length - 1] || "").replace(/[,;:]+$/, "")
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
    return lastKeys(out, Object.keys(out), OVERRIDES_MAX)
}

function setOverride(raw, cid, title, author) {
    var key = cleanText(cid, 200)
    var map = readOverrides(raw)
    if (!key) return JSON.stringify(map)
    var t = cleanText(title, TITLE_MAX)
    var a = cleanText(author, AUTHOR_MAX)
    map = without(map, key)
    if (!t && !a)
        return JSON.stringify(map)
    map[key] = { title: t, author: a }
    return JSON.stringify(lastKeys(map, Object.keys(map), OVERRIDES_MAX))
}

function removeOverride(raw, cid) {
    var key = cleanText(cid, 200)
    return JSON.stringify(without(readOverrides(raw), key))
}

// A book as it is shown when its reader has not named it: its title tidied, and
// "short", what it goes by in a small place, where that is another. Kept by title
// and writer: a shelf is built again and again from the same books.
var _tidied = {}
var _tidiedCount = 0
function _tidyWork(work) {
    var title = work.title
    if (typeof title !== "string" || !title || work.edited) return work
    var key = title + "\n" + (work.author || "")
    var is = Object.prototype.hasOwnProperty.call(_tidied, key) ? _tidied[key] : null
    if (!is) {
        if (++_tidiedCount > 4000) { _tidied = {}; _tidiedCount = 1 }
        var t = tidyTitle(title, work.author)
        is = _tidied[key] = { title: t, short: shortTitle(t) }
    }
    if (is.title === title && (is.short === title || is.short === work.short)) return work
    var copy = Object.assign({}, work)
    copy.title = is.title
    if (is.short !== is.title) copy.short = is.short
    return copy
}

function _applyOverrideMap(work, map) {
    if (!work || typeof work !== "object" || !work.cid) return work
    var key = cleanText(work.cid, 200)
    if (!key || !Object.prototype.hasOwnProperty.call(map, key)) return _tidyWork(work)
    var ov = map[key]
    if (!ov || (!ov.title && !ov.author)) return _tidyWork(work)
    var copy = Object.assign({}, work)
    copy.originalTitle = work.originalTitle || work.title
    copy.originalAuthor = work.originalAuthor || work.author
    if (ov.title) { copy.title = ov.title; delete copy.short }
    if (ov.author !== undefined) copy.author = ov.author || "Unknown author"
    copy.edited = true
    return copy
}

// With a map already read by readOverrides (no parse per book).
function applyOverrideParsed(work, map) {
    return _applyOverrideMap(work, map || {})
}

function applyOverridesParsed(works, map) {
    var list = works || []
    var out = []
    var i, changed = false
    for (i = 0; i < list.length; i++) {
        out.push(_applyOverrideMap(list[i], map || {}))
        if (out[i] !== list[i]) changed = true
    }
    return changed ? out : list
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

function readHiddenCards(raw) {
    var arr = Array.isArray(raw) ? raw : readJson(String(raw || ""))
    if (!Array.isArray(arr)) return []
    var out = []
    var seen = {}
    var i
    for (i = 0; i < arr.length; i++) {
        var item = arr[i]
        if (!item || typeof item !== "object") continue
        var cid = cleanText(item.cid, 200)
        if (!cid || seen[cid]) continue
        seen[cid] = true
        out.push({
            cid: cid,
            title: cleanText(item.title, TITLE_MAX) || cid,
            author: cleanText(item.author, AUTHOR_MAX)
        })
    }
    if (out.length > HIDDEN_CARDS_MAX)
        out = out.slice(out.length - HIDDEN_CARDS_MAX)
    return out
}

function addHiddenCard(raw, work) {
    var cid = cleanText(work && work.cid, 200)
    var list = readHiddenCards(raw)
    if (!cid) return JSON.stringify(list)
    var title = cleanText(work && work.title, TITLE_MAX) || cid
    var author = cleanText(work && work.author, AUTHOR_MAX)
    var next = []
    var i
    for (i = 0; i < list.length; i++) {
        if (list[i].cid !== cid) next.push(list[i])
    }
    next.push({ cid: cid, title: title, author: author })
    if (next.length > HIDDEN_CARDS_MAX)
        next = next.slice(next.length - HIDDEN_CARDS_MAX)
    return JSON.stringify(next)
}

function removeHiddenCard(raw, cid) {
    var key = cleanText(cid, 200)
    var list = readHiddenCards(raw)
    if (!key) return JSON.stringify(list)
    var out = []
    var i
    for (i = 0; i < list.length; i++) {
        if (list[i].cid !== key) out.push(list[i])
    }
    return JSON.stringify(out)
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
    out = uniqueCards(out)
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
    list = uniqueCards(list)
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

// isKeptCid runs per book on every shelf rebuild; reading the kept list
// (parse + clean + dedupe) each time was the bulk of a rebuild on a big
// shelf. The set of kept CIDs is remembered per saved text.
var _keptSetText = null
var _keptSet = null
function isKeptCid(rawOrList, cid) {
    var key = cleanText(cid, 200)
    if (!key) return false
    if (typeof rawOrList === "string" || rawOrList === undefined || rawOrList === null) {
        var text = String(rawOrList || "")
        if (text !== _keptSetText) {
            var kept = readKept(text)
            var set = {}
            for (var n = 0; n < kept.length; n++) set[kept[n].cid] = true
            _keptSet = set
            _keptSetText = text
        }
        return !!_keptSet[key]
    }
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
    var h = String(hex === null || hex === undefined ? "" : hex).trim().toLowerCase()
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
// LEZ without a Logos Storage upload); fetch it through parallel_shelf_core.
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
    var s = raw.trim().toLowerCase()
    if (s.indexOf("lns://") === 0) s = s.substring(6)
    if (s.length > 4 && s.substring(s.length - 4) === ".lns")
        s = s.substring(0, s.length - 4)
    return isValidLnsName(s) ? s : ""
}

function looksLikeStorageCid(raw) {
    if (typeof raw !== "string") return false
    var s = raw.trim()
    if (!s || lezChunkHashFromCid(s)) return false
    if (/^zDv[A-Za-z0-9]{2,197}$/.test(s)) return true
    if (/^z[1-9A-HJ-NP-Za-km-z]{30,199}$/.test(s)) return true
    if (/^Qm[1-9A-HJ-NP-Za-km-z]{44}$/.test(s)) return true
    if (/^baf[a-z2-7]{30,197}$/.test(s)) return true
    return false
}

function classifyAddInput(raw) {
    var s = String(raw === null || raw === undefined ? "" : raw).trim()
    if (!s) return { kind: "empty", value: "" }
    if (lezChunkHashFromCid(s)) return { kind: "lez", cid: s }
    if (looksLikeStorageCid(s)) return { kind: "storage", cid: s }
    var name = normalizeLnsName(s)
    if (name) return { kind: "name", name: name }
    return { kind: "invalid", value: s }
}

function isSha256Hex(raw) {
    if (typeof raw !== "string") return false
    return SHA256_RE.test(raw.trim().toLowerCase())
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
    var ct = String(contentType || "").toLowerCase().split(";")[0].trim()
    if (ct === "application/pdf") return "pdf"
    if (ct === "application/epub+zip") return "epub"
    if (ct === "text/plain") return "txt"
    if (ct === "text/markdown" || ct === "text/x-markdown") return "md"
    return ""
}

function resolveFetchedFilename(filename, contentType, fallbackStem) {
    var base = fileNameOf(cleanText(filename, 180))
    if (base && base !== "." && base !== "..") {
        base = base.replace(/[\/\\:*?"<>|]/g, "_").replace(/^\.+/, "").trim()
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
            .replace(/^\.+/, "").trim()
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
    if (s.length >= 3 && s.substring(0, 3) === "ID3") return ""
    if (s.length >= 2 && (s.charCodeAt(0) & 0xff) === 0xff && ((s.charCodeAt(1) & 0xe0) === 0xe0))
        return ""
    if (s.length >= 8 && s.substring(4, 8) === "ftyp") return ""
    if (s.length >= 4 && s.substring(0, 4) === "OggS") return ""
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

// parallel_shelf_core.fetchLezToDir: the verified file is already on disk in
// core's own staging folder.
function readLezFile(result) {
    if (!result || !result.ok) {
        var err = result && result.error ? String(result.error) : ""
        if (isNoAnswerError(err))
            return { ok: false, error: LEZ_SLOW }
        return { ok: false, error: err || "Could not fetch from LEZ." }
    }
    var val = unwrapJson(result.value)
    if (!val || typeof val !== "object")
        return { ok: false, error: "Could not fetch from LEZ." }
    if (val.error && !val.path)
        return { ok: false, error: String(val.error) }
    var sha = String(val.sha256 || "").trim().toLowerCase()
    var path = typeof val.path === "string" ? val.path : ""
    var size = Number(val.size)
    if (!path || path.charAt(0) !== "/" || path.indexOf("/../") >= 0 || !isSha256Hex(sha) || !(size > 0))
        return { ok: false, error: "Could not save the file from LEZ." }
    return {
        ok: true,
        path: path,
        size: size,
        sha256: sha,
        contentType: String(val.contentType || val.content_type || "").trim(),
        filename: String(val.filename || "").trim(),
        source: String(val.source || "LEZ").trim()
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

// ---- Free books (Project Gutenberg + OpenAlex) ----------------------------

var FREE_DOI_NO_COPY = "OpenAlex knows no free copy of this paper."
var FREE_DOI_CREDIT = "Papers found through OpenAlex, which lists open-access copies. They come straight from the web, not through Logos."
var FREE_BOOK_BYTES_MAX = 314572800 // 300 MiB
var FREE_LARGE_BOOK_BYTES = 20000000 // 20 MB warning threshold

function freeBookFormatOf(format, pathOrName, contentType) {
    var f = String(format || "").replace(/^\s+|\s+$/g, "").toLowerCase()
    if (f === "epub" || f === "pdf" || f === "txt") return f
    var ct = String(contentType || "").toLowerCase()
    if (ct.indexOf("epub") >= 0) return "epub"
    if (ct.indexOf("pdf") >= 0) return "pdf"
    if (ct.indexOf("text/plain") >= 0) return "txt"
    var name = String(pathOrName || "").replace(/^\s+|\s+$/g, "").toLowerCase()
    if (/\.epub$/.test(name)) return "epub"
    if (/\.pdf$/.test(name)) return "pdf"
    if (/\.txt$/.test(name)) return "txt"
    return ""
}

function freeBookFormatLabel(format, pathOrName, contentType) {
    var f = freeBookFormatOf(format, pathOrName, contentType)
    if (f === "epub") return "EPUB"
    if (f === "pdf") return "PDF"
    if (f === "txt") return "TXT"
    return ""
}

function freeBookSizeLabel(bytes) {
    var n = Number(bytes)
    if (!isFinite(n) || n <= 0) return ""
    if (n < 100000) return sizeLabel(n)
    if (n < 10000000) return (Math.round(n / 100000) / 10) + " MB"
    var whole = Math.round(n / 1000000)
    if (n > FREE_LARGE_BOOK_BYTES && whole <= Math.round(FREE_LARGE_BOOK_BYTES / 1000000))
        return (Math.round(n / 100000) / 10) + " MB"
    return whole + " MB"
}

function isLargeFreeBook(bytes) {
    var n = Number(bytes)
    return isFinite(n) && n > FREE_LARGE_BOOK_BYTES
}

function normalizeDoiInput(raw) {
    if (typeof raw !== "string") return ""
    var s = raw.trim()
    var low = s.toLowerCase()
    if (low.indexOf("https://doi.org/") === 0) s = s.substring(16)
    else if (low.indexOf("http://doi.org/") === 0) s = s.substring(15)
    else if (low.indexOf("https://dx.doi.org/") === 0) s = s.substring(19)
    else if (low.indexOf("http://dx.doi.org/") === 0) s = s.substring(18)
    else if (low.indexOf("doi:") === 0) s = s.substring(4)
    s = s.trim().toLowerCase()
    if (!s || s.length > 300) return ""
    if (!/^10\.\d{4,9}\/\S+$/.test(s)) return ""
    return s
}

function showLanguageTag(lang) {
    var s = cleanText(lang, 24)
    if (!s) return ""
    if (s.toLowerCase() === "en") return ""
    return s
}

function readFreeCatalogStatus(result) {
    if (!result || !result.ok) {
        return {
            ok: false,
            have: false,
            rows: 0,
            fetchedAt: 0,
            error: (result && result.error) ? String(result.error) : "Could not check the free book list."
        }
    }
    var val = unwrapJson(result.value)
    if (!val || typeof val !== "object") {
        return { ok: true, have: false, rows: 0, fetchedAt: 0, error: "" }
    }
    var rows = Number(val.rows)
    var fetchedAt = Number(val.fetchedAt)
    return {
        ok: true,
        have: val.have === true,
        rows: (isFinite(rows) && rows > 0) ? Math.floor(rows) : 0,
        fetchedAt: (isFinite(fetchedAt) && fetchedAt > 0) ? Math.floor(fetchedAt) : 0,
        error: ""
    }
}

function readFreeCatalogUpdate(result) {
    if (!result || !result.ok) {
        var err = result && result.error ? String(result.error) : ""
        if (isNoAnswerError(err))
            return { ok: false, rows: 0, fetchedAt: 0, error: "Project Gutenberg did not answer in time. Try again." }
        return { ok: false, rows: 0, fetchedAt: 0, error: err || "Could not get the free book list from Project Gutenberg." }
    }
    var val = unwrapJson(result.value)
    if (!val || typeof val !== "object") {
        return { ok: false, rows: 0, fetchedAt: 0, error: "Could not read the free book list." }
    }
    var rows = Number(val.rows)
    var fetchedAt = Number(val.fetchedAt)
    return {
        ok: true,
        rows: (isFinite(rows) && rows > 0) ? Math.floor(rows) : 0,
        fetchedAt: (isFinite(fetchedAt) && fetchedAt > 0) ? Math.floor(fetchedAt) : 0,
        error: ""
    }
}

function readFreeCatalogSearch(result) {
    if (!result || !result.ok) {
        var err = result && result.error ? String(result.error) : ""
        return { ok: false, rows: [], error: err || "Could not search the free book list." }
    }
    var val = unwrapJson(result.value)
    if (!Array.isArray(val)) {
        return { ok: false, rows: [], error: "Could not read search results." }
    }
    var out = []
    var i
    for (i = 0; i < val.length; i++) {
        var item = val[i]
        if (!item || typeof item !== "object") continue
        var idNum = Number(item.id)
        if (!isFinite(idNum) || idNum < 1) continue
        var title = cleanText(item.title, 200)
        if (!title) continue
        out.push({
            id: Math.floor(idNum),
            title: title,
            authors: cleanText(item.authors, 200),
            language: cleanText(item.language, 24),
            issued: cleanText(item.issued, 32)
        })
    }
    return { ok: true, rows: out, error: "" }
}

// A paper as the core gives it: only https copies, each once.
function openAccessPaper(val) {
    var urls = []
    var seen = {}
    var rawUrls = Array.isArray(val.pdfUrls) ? val.pdfUrls : []
    var i
    for (i = 0; i < rawUrls.length; i++) {
        var u = String(rawUrls[i] || "").trim()
        if (u.indexOf("https://") === 0 && !seen[u]) {
            seen[u] = true
            urls.push(u)
        }
    }
    var landing = String(val.landingUrl || "").trim()
    if (landing.indexOf("https://") !== 0) landing = ""
    var yearNum = Number(val.year)
    return {
        doi: cleanText(val.doi, 300),
        title: cleanText(val.title, 240),
        authors: cleanText(val.authors, 240),
        year: (isFinite(yearNum) && yearNum > 0) ? Math.floor(yearNum) : 0,
        isOa: val.isOa === true,
        pdfUrls: urls,
        landingUrl: landing
    }
}

function readOpenAccessDoi(result) {
    if (!result || !result.ok) {
        var err = result && result.error ? String(result.error) : ""
        if (isNoAnswerError(err))
            return { ok: false, paper: null, error: "OpenAlex did not answer in time. Try again." }
        return { ok: false, paper: null, error: err || "Could not look up that DOI." }
    }
    var val = unwrapJson(result.value)
    if (!val || typeof val !== "object") {
        return { ok: false, paper: null, error: "Could not read the answer from OpenAlex." }
    }
    return { ok: true, paper: openAccessPaper(val), error: "" }
}

// Papers found by title or author: each as readOpenAccessDoi gives one, and only those with a
// title and a copy to fetch. A core from before this search says so in plain words.
function readOpenAccessSearch(result) {
    if (!result || !result.ok) {
        var err = result && result.error ? String(result.error) : ""
        if (isNoAnswerError(err))
            return { ok: false, rows: [], error: "OpenAlex did not answer in time. Try again." }
        if (isOlderCoreError(err))
            return { ok: false, rows: [], error: "Searching papers by name needs a newer Parallel Shelf. A paper's DOI still works." }
        return { ok: false, rows: [], error: err || "Could not search OpenAlex." }
    }
    var val = unwrapJson(result.value)
    if (!Array.isArray(val)) {
        return { ok: false, rows: [], error: "Could not read the answer from OpenAlex." }
    }
    var out = []
    var i
    for (i = 0; i < val.length; i++) {
        if (!val[i] || typeof val[i] !== "object") continue
        var paper = openAccessPaper(val[i])
        if (paper.title && paper.pdfUrls.length) out.push(paper)
    }
    return { ok: true, rows: out, error: "" }
}

// --- Parallel Wiki ---
// A page there, as this app may ask for it; "" for anything else.
function wikiPath(p) {
    p = String(p || "")
    return p.length <= 400 && /^\/(?!\/)[A-Za-z0-9._~+\-\/%?=&]*$/.test(p) ? p : ""
}
function wikiSearchPath(words) {
    return "/search?q=" + encodeURIComponent(String(words || "").replace(/\s+/g, " ").replace(/^ | $/g, "").slice(0, 80)).replace(/[!'()*]/g, function (c) { return "%" + c.charCodeAt(0).toString(16).toUpperCase() })
}
// The core sends text with four marks in it: bold, italic, a new line, a link. Anything else that looks like a mark is
// shown as the characters it is made of, so nothing a page says can bring a picture or an address of its own with it.
function wikiMarkup(s) {
    return String(s || "").slice(0, 60000).replace(/<([^>]*)>|<|>/g, function (all, tag) {
        if (/^(b|i|\/b|\/i|\/a|br)$/.test(tag || "")) return all
        var m = /^a href="([^"<>]*)"$/.exec(tag || "")
        if (m && (wikiPath(m[1].replace(/&amp;/g, "&")) || /^https:\/\/[^\s"<>]+$/.test(m[1]))) return all
        return all.replace(/</g, "&lt;").replace(/>/g, "&gt;")
    })
}
function wikiPlain(s, most) { return typeof s === "string" ? s.replace(/[\u0000-\u001f\u007f]/g, " ").slice(0, most || 700) : "" }
// What a row says besides its name, sorted out: an edit (section, N or m, size, who, why), a hit of a search (section,
// words), a place of the Atlas, or a page (words, and its topics).
function wikiRow(r, b, path) {
    var l = (Array.isArray(b.l) ? b.l : []).slice(0, 12).map(function (x) { return wikiPlain(x) }).filter(function (x) { return x !== "" })
    r.t = "row"; r.k = !!b.k; r.w = wikiPlain(b.w, 40); r.v = wikiPlain(b.v, 20); r.x = l.join("  ·  "); r.l = []; r.d = ""
    if (r.w) {
        r.kind = "edit"; r.sec = ""; r.how = ""; r.size = ""; r.who = ""
        l.forEach(function (x) {
            if (!r.sec && /^in /.test(x)) r.sec = x
            else if (!r.how && !r.who && /^[Nm]$/.test(x)) r.how = x
            else if (!r.size && /^\([+\-\u2212]?[\d,]+\)$/.test(x)) r.size = x
            else if (!r.who && x.charAt(0) !== "(") r.who = x
            else r.d += (r.d ? " " : "") + x
        })
    } else if (b.g) { r.kind = "place"; r.d = l.join("  ·  ") }
    else if (/^\/(search|tags|status)/.test(path)) { r.kind = "hit"; r.sec = l.length ? l[0] : ""; r.d = l.slice(1).join(" ") }
    else {
        r.kind = "page"
        var most = l.reduce(function (a, x) { return x.length > a.length ? x : a }, "")
        r.d = most; r.l = l.filter(function (x) { return x !== most })
    }
}
// A page for the screen: { path, title, by, updated, minutes, article, blocks }. Topics that follow one another are one
// block, a table's rows carry the names of their columns, and a group's name stands only on its first row.
function readWiki(result) {
    if (!result || !result.ok) {
        var err = result && result.error ? String(result.error) : ""
        if (isNoAnswerError(err)) return { ok: false, page: null, error: "Parallel Wiki did not answer in time. Try again." }
        if (isOlderCoreError(err))
            return { ok: false, page: null, older: true, error: "Reading Parallel Wiki needs a newer Parallel Shelf Core: update it in Basecamp." }
        return { ok: false, page: null, error: err || "Could not reach Parallel Wiki." }
    }
    var v = unwrapJson(result.value)
    if (!v || typeof v !== "object" || !Array.isArray(v.blocks) || !wikiPath(v.path))
        return { ok: false, page: null, error: "Could not read the answer from Parallel Wiki." }
    var out = [], head = null, group = ""
    if (Array.isArray(v.facts)) {
        var facts = v.facts.filter(function (f) { return Array.isArray(f) && f.length === 2 }).map(function (f) { return [wikiPlain(f[0], 80), wikiPlain(f[1], 400)] })
        if (facts.length) out.push({ t: "facts", l: facts })
    }
    for (var i = 0; i < v.blocks.length && i < 2500; i++) {
        var b = v.blocks[i], last = out.length ? out[out.length - 1] : null
        if (!b || typeof b !== "object") continue
        if (b.t !== "cells") head = null
        if (b.t === "h") out.push({ t: "h", k: !!b.k, n: Math.max(2, Math.min(6, Number(b.n) || 2)), s: wikiMarkup(b.s) })
        else if (b.t === "p" || b.t === "code") {
            out.push({ t: b.t, q: !!b.q, k: !!b.k, a: !!last && last.t === "row", s: wikiMarkup(b.s) })
        }
        else if (b.t === "li") out.push({ t: "li", q: !!b.q, n: Math.max(1, Math.min(6, Number(b.n) || 1)), m: wikiPlain(b.m, 6), s: wikiMarkup(b.s) })
        else if (b.t === "cells" && Array.isArray(b.c)) {
            var cells = b.c.slice(0, 12).map(wikiMarkup)
            if (b.h) { head = cells; continue }
            out.push({ t: "cells", f: !last || last.t !== "cells", h: head || [], c: cells })
        } else if ((b.t === "row" || b.t === "topic") && wikiPath(b.p)) {
            var r = { p: wikiPath(b.p), s: wikiPlain(b.s, 300), n: wikiPlain(b.n, 12) }
            if (!r.s) continue
            if (b.t === "topic") { if (last && last.t === "topics") last.l.push(r); else out.push({ t: "topics", l: [r] }); continue }
            wikiRow(r, b, v.path)
            r.g = b.g && b.g !== group ? wikiPlain(b.g, 80) : ""
            if (b.g) group = b.g
            out.push(r)
        }
    }
    var crumbs = (Array.isArray(v.crumbs) ? v.crumbs : []).filter(function (x) { return Array.isArray(x) && wikiPath(x[1]) }).map(function (x) { return [wikiPlain(x[0], 80), wikiPath(x[1])] })
    return { ok: true, error: "", page: { crumbs: crumbs, path: wikiPath(v.path), title: wikiPlain(v.title, 300), by: wikiPlain(v.by, 80), updated: wikiPlain(v.updated, 40),
                                          minutes: Math.max(0, Math.min(999, Number(v.minutes) || 0)), article: !!v.article, blocks: out } }
}
// What was edited since: the rows of "Recent changes" that were not there before (all of them newest first)
function wikiNews(before, now) {
    var had = {}, out = []
    for (var i = 0; before && i < before.length; i++) had[before[i].p + "|" + before[i].w + "|" + before[i].x] = true
    for (var j = 0; j < now.length; j++) if (!had[now[j].p + "|" + now[j].w + "|" + now[j].x]) out.push(now[j])
    return out
}

function readFreeBookFile(result, defaultSource) {
    var fallbackSource = defaultSource || "Project Gutenberg"
    if (!result || !result.ok) {
        var err = result && result.error ? String(result.error) : ""
        var errVal = result ? unwrapJson(result.value) : null
        var errLanding = (errVal && typeof errVal === "object" && typeof errVal.landingUrl === "string")
            ? errVal.landingUrl.trim() : ""
        if (errLanding.indexOf("https://") !== 0) errLanding = ""
        if (isNoAnswerError(err)) {
            return { ok: false, error: "The download timed out. Try again.", landingUrl: errLanding }
        }
        return { ok: false, error: err || "Could not download the file.", landingUrl: errLanding }
    }
    var val = unwrapJson(result.value)
    if (!val || typeof val !== "object") {
        return { ok: false, error: "Could not read the downloaded file.", landingUrl: "" }
    }
    if (val.error && !val.path) {
        return { ok: false, error: String(val.error), landingUrl: "" }
    }
    var sha = String(val.sha256 || "").trim().toLowerCase()
    var path = typeof val.path === "string" ? val.path : ""
    var size = Number(val.size !== undefined ? val.size : val.bytes)
    if (!path || path.charAt(0) !== "/" || path.indexOf("/../") >= 0
            || !isSha256Hex(sha) || !(size > 0) || size > FREE_BOOK_BYTES_MAX) {
        return { ok: false, error: "Could not save the downloaded file.", landingUrl: "" }
    }
    var ct = String(val.contentType || val.content_type || "").replace(/^\s+|\s+$/g, "")
    var fname = String(val.filename || "").replace(/^\s+|\s+$/g, "")
    return {
        ok: true,
        path: path,
        size: size,
        sha256: sha,
        contentType: ct,
        filename: fname,
        format: freeBookFormatOf(val.format, fname || path, ct),
        source: String(val.source || fallbackSource).trim(),
        error: "",
        landingUrl: ""
    }
}

// The Reading Shelf: the books you put there yourself, as a list of their content ids. Read back from
// what was saved: only plain ids, each once, and no more than a shelf holds.
var READING_SHELF_MAX = 200
function readingShelfList(text) {
    var v = null
    try { v = JSON.parse(String(text || "")) } catch (e) { v = null }
    var out = []
    if (!Array.isArray(v)) return out
    for (var i = 0; i < v.length && out.length < READING_SHELF_MAX; i++) {
        var cid = v[i]
        if (typeof cid !== "string" || cid.length < 1 || cid.length > 128 || !/^[A-Za-z0-9_-]+$/.test(cid)) continue
        if (out.indexOf(cid) < 0) out.push(cid)
    }
    return out
}
// The list with one book put on it (at the front: the last one added stands first) or taken off.
function readingShelfWith(list, cid, on) {
    var out = readingShelfList(JSON.stringify(list || [])).filter(function (c) { return c !== cid })
    if (on && readingShelfList(JSON.stringify([cid])).length === 1) out.unshift(cid)
    return out.slice(0, READING_SHELF_MAX)
}


// ---- Free books from the Internet Archive ---------------------------------

var FREE_GUTENBERG_SOURCE = "Project Gutenberg"
var FREE_IA_SOURCE = "Internet Archive"
var FREE_IA_ROWS = 30
var FREE_IA_EPUB_OCR_NOTE = "The text was read by machine from a scan, so small slips happen."

// Books are public domain in the USA from 1 January of the 96th year after publication
// (1930 and earlier in 2026). The core searches with the same year.
function iaCutoffYear(now) {
    var d = (now && typeof now.getFullYear === "function") ? now : new Date()
    return d.getFullYear() - 96
}

function iaCreditLine(cutoff) {
    var y = Math.floor(Number(cutoff) || 0)
    if (!(y > 0)) y = iaCutoffYear()
    return "Books from the Internet Archive (archive.org). Only books published " + y
        + " or earlier that are free to download."
}

function freeBooksCreditLine(cutoff) {
    var y = Math.floor(Number(cutoff) || 0)
    if (!(y > 0)) y = iaCutoffYear()
    return "Books from Project Gutenberg (public domain in the USA) and the Internet Archive (archive.org, only books published "
        + y + " or earlier that are free to download). Check the law where you live."
}

function iaReviewYearNote(cutoff) {
    var y = Math.floor(Number(cutoff) || 0)
    if (!(y > 0)) y = iaCutoffYear()
    return "Year from archive.org, which can be wrong. Share it only if you know it was first published in "
        + y + " or earlier."
}

function isArchiveId(raw) {
    var s = typeof raw === "string" ? raw : ""
    return /^[A-Za-z0-9._-]{1,100}$/.test(s) && s !== "." && s !== ".."
}

function readIaFiles(result) {
    if (!result || !result.ok) {
        var err = result && result.error ? String(result.error) : ""
        if (isNoAnswerError(err))
            return { ok: false, id: "", picked: null, tooBig: false, oversizedBytes: 0, note: "", error: "The Internet Archive did not answer in time. Try again." }
        return { ok: false, id: "", picked: null, tooBig: false, oversizedBytes: 0, note: "", error: err || "Could not read this book's details from the Internet Archive." }
    }
    var val = unwrapJson(result.value)
    if (!val || typeof val !== "object") {
        return { ok: false, id: "", picked: null, tooBig: false, oversizedBytes: 0, note: "", error: "Could not read this book's details from the Internet Archive." }
    }
    var picked = null
    if (val.picked && typeof val.picked === "object") {
        var pf = freeBookFormatOf(val.picked.format, val.picked.name)
        var ps = Number(val.picked.size)
        if (pf === "epub" || pf === "pdf") {
            picked = {
                format: pf,
                name: cleanText(val.picked.name, 512),
                size: (isFinite(ps) && ps > 0) ? Math.floor(ps) : 0
            }
        }
    }
    var oversized = Number(val.oversizedBytes)
    return {
        ok: true,
        id: cleanText(val.id, 100),
        picked: picked,
        tooBig: val.tooBig === true,
        oversizedBytes: (isFinite(oversized) && oversized > 0) ? Math.floor(oversized) : 0,
        note: cleanText(val.note, 240),
        error: ""
    }
}

function iaRowSizePreview(info) {
    if (!info || info.state === "loading")
        return { text: "Checking size…", large: false, unusable: false }
    if (info.state === "error")
        return { text: "Size unknown", large: false, unusable: false }
    if (info.state === "ready" && info.usable === false) {
        return {
            text: cleanText(info.note, 240) || "This book has no EPUB or PDF copy on the Internet Archive.",
            large: false,
            unusable: true
        }
    }
    var fmt = freeBookFormatLabel(info.format)
    var sz = freeBookSizeLabel(info.size)
    var large = isLargeFreeBook(info.size)
    var parts = []
    if (fmt) parts.push(fmt)
    if (sz) parts.push(sz)
    if (large) parts.push("large")
    return {
        text: parts.length ? parts.join(" · ") : "Size unknown",
        large: large,
        unusable: false
    }
}

function freeSelectionSummary(selectedBooks, iaFileInfo) {
    var list = Array.isArray(selectedBooks) ? selectedBooks : []
    var infos = (iaFileInfo && typeof iaFileInfo === "object") ? iaFileInfo : {}
    var count = list.length
    var knownBytes = 0
    var knownCount = 0
    var unknownCount = 0
    var largeCount = 0
    var i
    for (i = 0; i < list.length; i++) {
        var it = list[i]
        if (!it) continue
        var bytes = 0
        if (it.source === "archive") {
            var info = infos[String(it.id)]
            if (info && info.state === "ready" && info.usable !== false && Number(info.size) > 0)
                bytes = Number(info.size)
        } else if (Number(it.size) > 0) {
            bytes = Number(it.size)
        }
        if (bytes > 0) {
            knownBytes += bytes
            knownCount++
            if (isLargeFreeBook(bytes))
                largeCount++
        } else {
            unknownCount++
        }
    }
    var totalLabel = freeBookSizeLabel(knownBytes)
    var countText = count + " selected"
    if (totalLabel)
        countText += " · about " + totalLabel
    var largeWarning = ""
    if (largeCount > 0) {
        var limitMb = Math.round(FREE_LARGE_BOOK_BYTES / 1000000)
        largeWarning = (largeCount === 1
            ? "1 of the picked books is"
            : (largeCount + " of the picked books are"))
            + " over " + limitMb + " MB (total about " + totalLabel + ")."
    }
    return {
        count: count,
        knownBytes: knownBytes,
        knownCount: knownCount,
        unknownCount: unknownCount,
        largeCount: largeCount,
        countText: countText,
        largeWarning: largeWarning
    }
}

function isArchiveUnusableError(err) {
    var s = String(err || "").toLowerCase()
    if (!s) return false
    return s.indexOf("too big to get") >= 0
        || s.indexOf("larger than 300 mb") >= 0
        || s.indexOf("no epub or pdf copy") >= 0
        || s.indexOf("no epub copy") >= 0
        || s.indexOf("no pdf copy") >= 0
        || s.indexOf("no usable") >= 0
        || s.indexOf("lending-only") >= 0
        || s.indexOf("not available on the internet archive") >= 0
        || s.indexOf("no book with this identifier") >= 0
        || s.indexOf("cannot be checked as free to share") >= 0
        || s.indexOf("may not be free to share") >= 0
        || s.indexOf("lists no checksum") >= 0
}

function isReviewArchiveItem(item) {
    if (!item || typeof item !== "object") return false
    return item.source === "archive" || String(item.sourceLabel || "") === FREE_IA_SOURCE
}

function reviewRowMeta(item) {
    if (!item || typeof item !== "object") return "from " + FREE_GUTENBERG_SOURCE
    var parts = []
    var fmt = freeBookFormatLabel(item.format, item.path, item.contentType)
    if (fmt) parts.push(fmt)
    var sz = freeBookSizeLabel(Number(item.size || 0))
    if (sz) parts.push(sz)
    var src = item.sourceLabel ? String(item.sourceLabel) : FREE_GUTENBERG_SOURCE
    parts.push("from " + src)
    return parts.join(" · ")
}

function reviewRowOcrNote(item) {
    if (!isReviewArchiveItem(item)) return ""
    return freeBookFormatOf(item.format, item.path, item.contentType) === "epub"
        ? FREE_IA_EPUB_OCR_NOTE : ""
}

function reviewRowYearNote(item, cutoff) {
    if (!isReviewArchiveItem(item)) return ""
    return iaReviewYearNote(cutoff)
}

// Rows keep the archive.org identifier as a string id.
function readIaSearch(result) {
    if (!result || !result.ok) {
        var err = result && result.error ? String(result.error) : ""
        if (isNoAnswerError(err))
            return { ok: false, rows: [], error: "The Internet Archive did not answer in time. Try again." }
        return { ok: false, rows: [], error: err || "Could not search the Internet Archive." }
    }
    var val = unwrapJson(result.value)
    if (!Array.isArray(val)) {
        return { ok: false, rows: [], error: "Could not read search results." }
    }
    var out = []
    var seen = {}
    var i
    for (i = 0; i < val.length; i++) {
        var item = val[i]
        if (!item || typeof item !== "object") continue
        var id = typeof item.id === "string" ? item.id : ""
        if (!isArchiveId(id) || seen[id]) continue
        var title = cleanText(item.title, 200)
        if (!title) continue
        var year = Number(item.year)
        var downloads = Number(item.downloads)
        var fmt = (item.format === "epub" || item.format === "pdf") ? item.format : ""
        seen[id] = true
        out.push({
            id: id,
            title: title,
            authors: cleanText(item.authors, 200),
            year: (isFinite(year) && year >= 1000 && year <= 9999) ? Math.floor(year) : 0,
            language: cleanText(item.language, 24),
            downloads: (isFinite(downloads) && downloads > 0) ? Math.floor(downloads) : 0,
            format: fmt
        })
    }
    return { ok: true, rows: out, error: "" }
}

// A cover from iaCover: a JPEG or PNG data URL, or "".
function readIaCover(result) {
    if (!result || !result.ok) return ""
    var val = unwrapJson(result.value)
    var url = (val && typeof val === "object") ? String(val.dataUrl || "") : String(val || "")
    if (!url || url.length > 600000) return ""
    if (!/^data:image\/(jpeg|png);base64,[A-Za-z0-9+\/]+=*$/.test(url)) return ""
    return url
}

var IA_COVER_MIN_BYTES = 1024
var IA_COVER_MAX_BYTES = 400000
var IA_COVER_MIN_SIDE = 64

// Decide whether an Internet Archive cover JPEG/PNG should be shared ("use"),
// checked by its pixels ("probe"), or replaced by the book's own cover
// ("fallback"). archive.org serves a tiny or blank placeholder for items with
// no cover of their own.
function iaCoverDecision(dataUrl, pixelVerdict) {
    var bytes = rasterFromDataUrl(dataUrl)
    if (!bytes || bytes.length < IA_COVER_MIN_BYTES || bytes.length > IA_COVER_MAX_BYTES)
        return "fallback"
    var size = rasterImageSize(bytes)
    if (!size || size.width < IA_COVER_MIN_SIDE || size.height < IA_COVER_MIN_SIDE)
        return "fallback"
    var verdict = String(pixelVerdict || "")
    if (verdict === "blank" || verdict === "unknown")
        return "fallback"
    if (verdict === "picture")
        return "use"
    if (inlineCoverMaybeBlank(dataUrl)
            || (size.bytes / (size.width * size.height) < INLINE_MAYBE_BLANK_RATIO))
        return "probe"
    return "use"
}

// archive.org writes English as "eng" or "English"; like Gutenberg rows, only other languages get a tag.
function iaLanguageTag(lang) {
    var s = cleanText(lang, 24)
    var low = s.toLowerCase()
    if (!s || low === "en" || low === "eng" || low === "english") return ""
    return s
}

function iaRowMeta(row) {
    if (!row) return ""
    var parts = []
    var authors = cleanText(row.authors, 200)
    if (authors) parts.push(authors)
    var year = Number(row.year)
    if (isFinite(year) && year > 0) parts.push(String(Math.floor(year)))
    return parts.join(" · ")
}

function freeRowLanguageTag(row) {
    if (!row) return ""
    return row.source === "archive" ? iaLanguageTag(row.language) : showLanguageTag(row.language)
}

function freeRowSourceMeta(row) {
    var label = (row && row.source === "archive") ? FREE_IA_SOURCE : FREE_GUTENBERG_SOURCE
    var year = row ? Number(row.year) : 0
    if (isFinite(year) && year > 0)
        return String(Math.floor(year)) + " · " + label
    return label
}

// Combine Project Gutenberg rows first, then Internet Archive rows, tagging each with its source.
function mergeFreeBookRows(pgRows, iaRows) {
    var out = []
    var i, r
    var pg = Array.isArray(pgRows) ? pgRows : []
    for (i = 0; i < pg.length; i++) {
        r = pg[i]
        if (!r || r.id === undefined || r.id === null) continue
        out.push({
            id: r.id,
            source: "gutenberg",
            sourceLabel: FREE_GUTENBERG_SOURCE,
            title: cleanText(r.title, 200),
            authors: cleanText(r.authors, 200),
            language: cleanText(r.language, 24),
            issued: cleanText(r.issued, 32),
            year: 0,
            format: "epub"
        })
    }
    var ia = Array.isArray(iaRows) ? iaRows : []
    for (i = 0; i < ia.length; i++) {
        r = ia[i]
        if (!r || r.id === undefined || r.id === null) continue
        var year = Number(r.year)
        var downloads = Number(r.downloads)
        out.push({
            id: String(r.id),
            source: "archive",
            sourceLabel: FREE_IA_SOURCE,
            title: cleanText(r.title, 200),
            authors: cleanText(r.authors, 200),
            language: cleanText(r.language, 24),
            issued: "",
            year: (isFinite(year) && year >= 1000 && year <= 9999) ? Math.floor(year) : 0,
            downloads: (isFinite(downloads) && downloads > 0) ? Math.floor(downloads) : 0,
            format: (r.format === "epub" || r.format === "pdf") ? r.format : ""
        })
    }
    return out
}

function freeSearchStatus(query, pgState, iaState) {
    var pg = pgState || { done: false, ok: false, count: 0, error: "" }
    var ia = iaState || { done: false, ok: false, count: 0, error: "" }
    if (!pg.done || !ia.done)
        return "Searching Project Gutenberg and the Internet Archive…"
    var q = cleanText(query, 160)
    var pgCount = pg.ok ? Math.max(0, Math.floor(Number(pg.count) || 0)) : 0
    var iaCount = ia.ok ? Math.max(0, Math.floor(Number(ia.count) || 0)) : 0
    var total = pgCount + iaCount
    if (pg.ok && ia.ok) {
        if (total === 0)
            return "No free books found for “" + q + "”."
        var head = total === 1 ? "1 book found" : (total + " books found")
        return head + " (" + pgCount + " from Project Gutenberg, " + iaCount + " from the Internet Archive)"
    }
    if (pg.ok && !ia.ok) {
        if (pgCount > 0) {
            return (pgCount === 1 ? "1 book found" : (pgCount + " books found"))
                + ". The Internet Archive did not answer; showing Project Gutenberg only."
        }
        return "No books found on Project Gutenberg for “" + q + "”. The Internet Archive did not answer."
    }
    if (!pg.ok && ia.ok) {
        if (iaCount > 0) {
            return (iaCount === 1 ? "1 book found" : (iaCount + " books found"))
                + ". Project Gutenberg did not answer; showing the Internet Archive only."
        }
        return "No books found on the Internet Archive for “" + q + "”. Project Gutenberg did not answer."
    }
    return "Neither Project Gutenberg nor the Internet Archive answered. Try again."
}

// ---- Multi-book free batch (Gutenberg + Internet Archive + OpenAlex DOI) --

var FREE_BATCH_MAX = 20
var FREE_BATCH_CAP_MSG = "You can pick up to 20 books at a time."

function batchRowKey(id, source) {
    var idStr = String(id === null || id === undefined ? "" : id)
    if (!idStr) return ""
    var src = cleanText(source, 32)
    return src ? (src + ":" + idStr) : idStr
}

function isBatchSelected(selected, id, source) {
    var want = String(id === null || id === undefined ? "" : id)
    if (!want || !Array.isArray(selected)) return false
    var wantSrc = cleanText(source, 32)
    var i
    for (i = 0; i < selected.length; i++) {
        var it = selected[i]
        if (!it || String(it.id) !== want) continue
        if (!wantSrc || cleanText(it.source, 32) === wantSrc) return true
    }
    return false
}

function hasArchiveSelection(selected) {
    if (!Array.isArray(selected)) return false
    var i
    for (i = 0; i < selected.length; i++) {
        if (selected[i] && selected[i].source === "archive") return true
    }
    return false
}

function toggleBatchSelection(selected, row, cap) {
    var limit = Math.max(1, Math.floor(Number(cap) || FREE_BATCH_MAX))
    var list = Array.isArray(selected) ? selected.slice() : []
    var id = row && row.id !== undefined && row.id !== null ? String(row.id) : ""
    if (!id) return { selected: list, changed: false, capped: false, message: "" }
    var src = row && row.source ? cleanText(row.source, 32) : ""
    var i
    for (i = 0; i < list.length; i++) {
        if (!list[i] || String(list[i].id) !== id) continue
        if (!src || cleanText(list[i].source, 32) === src) {
            list.splice(i, 1)
            return { selected: list, changed: true, capped: false, message: "" }
        }
    }
    if (list.length >= limit) {
        return { selected: list, changed: false, capped: true, message: FREE_BATCH_CAP_MSG }
    }
    var entry = {
        id: row.id,
        title: cleanText(row.title, 200),
        authors: cleanText(row.authors, 200),
        language: cleanText(row.language, 24),
        issued: cleanText(row.issued, 32)
    }
    if (src) entry.source = src
    var year = Number(row.year)
    if (isFinite(year) && year > 0) entry.year = Math.floor(year)
    var sz = Number(row.size)
    if (isFinite(sz) && sz > 0) entry.size = Math.floor(sz)
    list.push(entry)
    return { selected: list, changed: true, capped: false, message: "" }
}

function removeBatchSelection(selected, id, source) {
    var list = Array.isArray(selected) ? selected.slice() : []
    var want = String(id === null || id === undefined ? "" : id)
    if (!want) return list
    var wantSrc = cleanText(source, 32)
    var out = []
    var i
    for (i = 0; i < list.length; i++) {
        var it = list[i]
        if (!it) continue
        if (String(it.id) === want && (!wantSrc || cleanText(it.source, 32) === wantSrc))
            continue
        out.push(it)
    }
    return out
}

function createBatchGetPlan(rows, cap) {
    var limit = Math.max(1, Math.floor(Number(cap) || FREE_BATCH_MAX))
    var out = []
    var seen = {}
    var capped = false
    var list = Array.isArray(rows) ? rows : []
    var i
    for (i = 0; i < list.length; i++) {
        var r = list[i]
        if (!r || r.id === undefined || r.id === null) continue
        var src = r.source ? cleanText(r.source, 32) : ""
        var key = batchRowKey(r.id, src)
        if (!key || seen[key]) continue
        if (out.length >= limit) {
            capped = true
            break
        }
        seen[key] = true
        var item = {
            id: r.id,
            title: cleanText(r.title, 200),
            authors: cleanText(r.authors, 200),
            language: cleanText(r.language, 24),
            issued: cleanText(r.issued, 32)
        }
        if (src) item.source = src
        var year = Number(r.year)
        if (isFinite(year) && year > 0) item.year = Math.floor(year)
        out.push(item)
    }
    return { items: out, capped: capped, message: capped ? FREE_BATCH_CAP_MSG : "" }
}

function parseDoiLines(raw, cap) {
    var limit = Math.max(1, Math.floor(Number(cap) || FREE_BATCH_MAX))
    var lines = String(raw || "").split(/\r?\n/)
    var entries = []
    var seen = {}
    var capped = false
    var i
    for (i = 0; i < lines.length; i++) {
        var trimmed = lines[i].replace(/^\s+|\s+$/g, "")
        if (!trimmed) continue
        var norm = normalizeDoiInput(trimmed)
        var dedupKey = norm || ("raw:" + trimmed.toLowerCase())
        if (seen[dedupKey]) continue
        if (entries.length >= limit) {
            capped = true
            break
        }
        seen[dedupKey] = true
        entries.push({ raw: trimmed, doi: norm, valid: !!norm })
    }
    return {
        entries: entries,
        capped: capped,
        message: capped ? ("You can look up up to " + limit + " DOIs at a time.") : ""
    }
}

// True when raw is one or more valid DOIs (or doi.org links) and no other words.
// Accepts one DOI per line (via parseDoiLines) or whitespace-separated DOIs on one line.
function parseDoiQuery(raw, cap) {
    var text = String(raw || "").replace(/^\s+|\s+$/g, "")
    if (!text) return { isDoi: false, entries: [], capped: false, message: "" }
    var limit = Math.max(1, Math.floor(Number(cap) || FREE_BATCH_MAX))
    var rawLines = text.split(/\r?\n/)
    var allLines = parseDoiLines(text, Math.max(limit, rawLines.length + 1))
    if (allLines.entries.length > 0) {
        var allValid = true
        var i
        for (i = 0; i < allLines.entries.length; i++) {
            if (!allLines.entries[i].valid) { allValid = false; break }
        }
        if (allValid) {
            var res = parseDoiLines(text, limit)
            return { isDoi: true, entries: res.entries, capped: res.capped, message: res.message }
        }
    }
    var parts = text.split(/\s+/)
    var tokens = []
    var t
    for (t = 0; t < parts.length; t++) {
        if (!parts[t]) continue
        if (parts[t].toLowerCase() === "doi:" && t + 1 < parts.length && parts[t + 1]) {
            tokens.push(parts[t] + parts[t + 1])
            t++
        } else {
            tokens.push(parts[t])
        }
    }
    if (!tokens.length) return { isDoi: false, entries: [], capped: false, message: "" }
    for (t = 0; t < tokens.length; t++) {
        if (!normalizeDoiInput(tokens[t]))
            return { isDoi: false, entries: [], capped: false, message: "" }
    }
    var joined = parseDoiLines(tokens.join("\n"), limit)
    return { isDoi: joined.entries.length > 0, entries: joined.entries, capped: joined.capped, message: joined.message }
}

function isDoiOnlyInput(raw) {
    return parseDoiQuery(raw).isDoi
}

function batchGetButtonLabel(count) {
    var n = Math.max(0, Math.floor(Number(count) || 0))
    return n === 1 ? "Get 1 book" : ("Get " + n + " books")
}

function batchShareButtonLabel(count) {
    var n = Math.max(0, Math.floor(Number(count) || 0))
    return n === 1 ? "Share 1 book" : ("Share " + n + " books")
}

function batchProgressText(verb, stepNum, total, title) {
    var v = cleanText(verb, 32) || "Working"
    var n = Math.max(1, Math.floor(Number(stepNum) || 1))
    var t = Math.max(n, Math.floor(Number(total) || n))
    var label = cleanText(title, 120)
    if (label) return v + " " + n + " of " + t + ": " + label + "…"
    return v + " " + n + " of " + t + "…"
}

function createBatchGetState(planItems) {
    var list = Array.isArray(planItems) ? planItems.slice() : []
    return {
        queue: list,
        index: 0,
        fetched: [],
        errors: {},
        sourceErrors: {}
    }
}

function recordBatchGetResult(state, ok, payload) {
    if (!state || !Array.isArray(state.queue)) return state
    var cur = state.queue[state.index]
    var nextFetched = (state.fetched || []).slice()
    var nextErrors = {}
    var nextSourceErrors = {}
    var k
    for (k in (state.errors || {})) nextErrors[k] = state.errors[k]
    for (k in (state.sourceErrors || {})) nextSourceErrors[k] = state.sourceErrors[k]
    if (cur) {
        var idKey = String(cur.id !== undefined ? cur.id : state.index)
        var srcKey = batchRowKey(idKey, cur.source)
        var fallbackSource = cur.source === "archive" ? FREE_IA_SOURCE : FREE_GUTENBERG_SOURCE
        if (ok && payload && payload.path) {
            nextErrors = without(nextErrors, idKey)
            nextSourceErrors = without(nextSourceErrors, srcKey)
            nextFetched.push({
                key: srcKey + ":" + nextFetched.length,
                id: cur.id,
                source: cur.source || (fallbackSource === FREE_IA_SOURCE ? "archive" : ""),
                format: freeBookFormatOf(payload.format, payload.path, payload.contentType),
                path: String(payload.path),
                size: Math.max(0, Math.floor(Number(payload.size) || 0)),
                title: cleanText(payload.title || cur.title || titleFromFilename(payload.path), TITLE_MAX),
                author: cleanText(payload.author !== undefined ? payload.author : cur.authors, AUTHOR_MAX),
                sourceLabel: cleanText(payload.sourceLabel || fallbackSource, 80),
                status: "ready",
                error: ""
            })
        } else {
            var errMsg = cleanText(
                (payload && payload.error) ? payload.error : (typeof payload === "string" ? payload : ""),
                200
            ) || "Could not download this book."
            nextErrors[idKey] = errMsg
            nextSourceErrors[srcKey] = errMsg
        }
    }
    var nextIdx = state.index + 1
    return {
        queue: state.queue,
        index: nextIdx,
        done: nextIdx >= state.queue.length,
        fetched: nextFetched,
        errors: nextErrors,
        sourceErrors: nextSourceErrors
    }
}

function reviewItemsToShare(items, retryOnlyFailed) {
    var list = Array.isArray(items) ? items : []
    var jobs = []
    var i
    for (i = 0; i < list.length; i++) {
        var it = list[i]
        if (!it || !it.path) continue
        if (retryOnlyFailed) {
            if (it.status !== "failed") continue
        } else {
            if (it.status === "shared" || it.status === "already") continue
        }
        jobs.push({
            rowIndex: i,
            title: String(it.title || ""),
            author: String(it.author || ""),
            path: String(it.path)
        })
    }
    return jobs
}

function removeReviewItem(items, index) {
    var list = Array.isArray(items) ? items.slice() : []
    if (index < 0 || index >= list.length)
        return { items: list, removed: null, discardPath: "" }
    var removed = list.splice(index, 1)[0]
    var discardPath = (removed && removed.path && removed.status !== "shared") ? String(removed.path) : ""
    return { items: list, removed: removed, discardPath: discardPath }
}

function unsharedStagedPaths(items) {
    var list = Array.isArray(items) ? items : []
    var out = []
    var seen = {}
    var i
    for (i = 0; i < list.length; i++) {
        var it = list[i]
        if (!it || !it.path || it.status === "shared") continue
        var p = String(it.path)
        if (!seen[p]) {
            seen[p] = true
            out.push(p)
        }
    }
    return out
}

// A batch row ends "shared", "already" (the book is already on the shelf: done, nothing to retry)
// or "failed" (Try again can help).
function batchRowStatusFor(ok, error) {
    if (ok) return "shared"
    if (String(error || "") === ALREADY_ON_SHELF) return "already"
    return "failed"
}

function batchShareCounts(items) {
    var list = Array.isArray(items) ? items : []
    var shared = 0, failed = 0, pending = 0, sharingCount = 0, already = 0
    var i
    for (i = 0; i < list.length; i++) {
        var st = list[i] ? list[i].status : ""
        if (st === "shared") shared++
        else if (st === "already") already++
        else if (st === "failed") failed++
        else if (st === "sharing") sharingCount++
        else pending++
    }
    return {
        total: list.length,
        shared: shared,
        failed: failed,
        pending: pending,
        sharing: sharingCount,
        already: already,
        // Nothing left to share: every row is shared or already on the shelf.
        allShared: list.length > 0 && shared + already === list.length
    }
}

// ---- Background Storage pacing & backoff ----------------------------------

var BG_RETRY_BASE_MS = 30000
var BG_RETRY_MAX_MS = 600000    // 10 minutes
var BG_STORAGE_HOLD_MS = 120000 // > ~95s Storage FFI manifest hang

function bgRetryBackoffMs(failures, baseMs, maxMs) {
    var n = Math.max(1, Math.floor(Number(failures) || 1))
    var base = Math.max(10, Number(baseMs) || BG_RETRY_BASE_MS)
    var cap = Math.max(base, Number(maxMs) || BG_RETRY_MAX_MS)
    var ms = base * Math.pow(2, Math.min(20, n - 1))
    return Math.min(cap, Math.round(ms))
}

function isBgSlotBusy(slot, now) {
    if (!slot || !slot.cid) return false
    var t = Number(now)
    if (!isFinite(t)) return true
    var holdUntil = Number(slot.holdUntil)
    if (isFinite(holdUntil) && holdUntil > 0)
        return t < holdUntil
    return true
}

function canStartBackgroundStorage(state) {
    if (!state || typeof state !== "object") return false
    if (!state.storageRunning) return false
    if (state.shareActive) return false
    if (state.hasJob) return false
    if (isBgSlotBusy(state.bgSlot, state.now)) return false
    return true
}

function canStartBackgroundCheck(state) {
    if (!state || typeof state !== "object") return false
    return !state.shareActive
}

function pickDueBgRetry(records, now, maxTries) {
    if (!records || typeof records !== "object")
        return { cid: "", expired: [] }
    var t = Number(now) || 0
    var cap = Math.max(1, Math.floor(Number(maxTries) || 12))
    var keys = Object.keys(records)
    var expired = []
    var bestCid = ""
    var bestAt = Infinity
    var i
    for (i = 0; i < keys.length; i++) {
        var cid = keys[i]
        var rec = records[cid]
        if (!rec || Number(rec.tries || 0) >= cap) {
            expired.push(cid)
            continue
        }
        var nextAt = Number(rec.nextAt || 0)
        if (nextAt > t) continue
        if (nextAt < bestAt) {
            bestAt = nextAt
            bestCid = cid
        }
    }
    return { cid: bestCid, expired: expired }
}

function shareWatchIntervalMs(stage, shareTimeoutMs, shareWaitTimeoutMs) {
    var base = Math.max(200, Number(shareTimeoutMs) || 60000)
    if (stage === "waiting") {
        var waitMs = Math.max(200, Number(shareWaitTimeoutMs) || 180000)
        return Math.max(base, waitMs)
    }
    return base
}

var SHELF_VIEW_COVERS = "covers"
var SHELF_VIEW_SPINES = "spines"
var SPINE_WIDTH_MIN = 30
var SPINE_WIDTH_MAX = 52
var SPINE_HEIGHT_MIN = 0.88
var SPINE_HEIGHT_MAX = 1.0

function normalizeShelfView(mode) {
    return String(mode || "").trim().toLowerCase() === SHELF_VIEW_SPINES
        ? SHELF_VIEW_SPINES
        : SHELF_VIEW_COVERS
}

// Deterministic 32-bit FNV-1a hash using exact 32-bit arithmetic so QML V4 and
// Node V8 always produce identical results for the same CID.
function spineHash(key) {
    var s = String(key || "")
    var h = 2166136261 >>> 0
    for (var i = 0; i < s.length; i++) {
        h ^= s.charCodeAt(i)
        var lo = (h & 0xffff) * 16777619
        var hi = (((h >>> 16) * 16777619) & 0xffff) << 16
        h = (lo + hi) >>> 0
    }
    return h >>> 0
}

function spineKey(work) {
    if (!work || typeof work !== "object") return ""
    var cid = cleanText(work.cid, 200)
    if (cid) return cid
    var id = cleanText(work.id, 200)
    if (id) return id
    return cleanText(work.title, TITLE_MAX) + "|" + cleanText(work.author, AUTHOR_MAX)
}

function spinePageCount(work) {
    if (!work || typeof work !== "object") return 0
    var n = Number(work.pageCount)
    if (isFinite(n) && n > 0) return Math.floor(n)
    if (typeof work.pages === "number" && isFinite(work.pages) && work.pages > 0)
        return Math.floor(work.pages)
    return 0
}

function spineWidth(work) {
    var span = SPINE_WIDTH_MAX - SPINE_WIDTH_MIN
    var pages = spinePageCount(work)
    if (pages > 0) {
        var tp = (Math.log(Math.max(10, pages)) - Math.log(30)) / (Math.log(1200) - Math.log(30))
        tp = Math.max(0, Math.min(1, tp))
        return Math.max(SPINE_WIDTH_MIN, Math.min(SPINE_WIDTH_MAX, Math.round(SPINE_WIDTH_MIN + tp * span)))
    }
    var bytes = work && typeof work === "object" ? Number(work.size) : 0
    if (isFinite(bytes) && bytes > 0) {
        var tb = (Math.log(Math.max(1024, bytes)) - Math.log(10000)) / (Math.log(50000000) - Math.log(10000))
        tb = Math.max(0, Math.min(1, tb))
        return Math.max(SPINE_WIDTH_MIN, Math.min(SPINE_WIDTH_MAX, Math.round(SPINE_WIDTH_MIN + tb * span)))
    }
    var h = spineHash(spineKey(work) + ":w")
    return SPINE_WIDTH_MIN + (h % (span + 1))
}

function spineHeightRatio(work) {
    var h = spineHash(spineKey(work) + ":h")
    var steps = Math.round((SPINE_HEIGHT_MAX - SPINE_HEIGHT_MIN) * 100)
    var ratio = SPINE_HEIGHT_MIN + ((h % (steps + 1)) / 100)
    return Math.max(SPINE_HEIGHT_MIN, Math.min(SPINE_HEIGHT_MAX, Math.round(ratio * 100) / 100))
}

function spineClothColor(work, clothList) {
    var list = Array.isArray(clothList) && clothList.length ? clothList : ["#6b272c"]
    var h = spineHash(spineKey(work))
    return String(list[h % list.length] || "#6b272c")
}

function spineAuthorLabel(author) {
    var raw = cleanText(author, AUTHOR_MAX)
    if (!raw) return ""
    // A placeholder is not a name: "Unknown author" must not print "author" on the spine.
    if (/^(?:unknown(?:\s+author)?|author|n\/?a|-+)$/i.test(raw)) return ""
    var semi = raw.indexOf(";")
    if (semi >= 0) raw = raw.slice(0, semi).trim()
    var amp = raw.search(/\s+(?:and|&)\s+/i)
    if (amp > 0) raw = raw.slice(0, amp).trim()
    var comma = raw.indexOf(",")
    if (comma > 0) {
        var before = raw.slice(0, comma).trim()
        var beforeWords = before.split(/\s+/).filter(Boolean)
        // "Austen, Jane" -> "Austen"; "Jarrad Hope, Peter Ludlow" -> "Hope"
        if (beforeWords.length === 1) return beforeWords[0]
        raw = before
    }
    var words = raw.split(/\s+/).filter(Boolean)
    while (words.length > 1 && /^(?:jr\.?|sr\.?|ii|iii|iv|phd|md|esq\.?)$/i.test(words[words.length - 1]))
        words.pop()
    return words.length ? words[words.length - 1] : ""
}

function spineAccessibleName(work) {
    if (!work || typeof work !== "object") return ""
    var t = cleanText(work.title, TITLE_MAX) || cleanText(work.filename, 120)
    var a = cleanText(work.author, AUTHOR_MAX)
    if (t && a) return t + ", " + a
    return t || a
}

function packSpineRows(works, rowWidth, gap) {
    var list = Array.isArray(works) ? works : []
    if (!list.length) return []
    var maxW = Math.max(SPINE_WIDTH_MAX, Math.floor(Number(rowWidth) || 0))
    var sp = Math.max(0, Math.floor(Number(gap === undefined ? 2 : gap) || 0))
    var rows = []
    var cur = []
    var used = 0
    for (var i = 0; i < list.length; i++) {
        var w = list[i]
        if (!w || typeof w !== "object") continue
        var cid = cleanText(w.cid, 200)
        var sw = spineWidth(w)
        var nextUsed = cur.length ? (used + sp + sw) : sw
        if (cur.length && nextUsed > maxW) {
            rows.push(cur)
            cur = []
            used = 0
            nextUsed = sw
        }
        cur.push({
            cid: cid,
            width: sw,
            heightRatio: spineHeightRatio(w),
            work: w
        })
        used = nextUsed
    }
    if (cur.length) rows.push(cur)
    return rows
}

// Basecamp 0.4.1 SandboxImages helpers (ported from LNS Browser).
// Plain QML JS (no ESM export, no .pragma library) so both QML and Node vm tests load it.

var SANDBOX_IMAGE_MAX_BYTES = 6 * 1024 * 1024
var SANDBOX_IMAGE_MAX_DIM = 4096
var SANDBOX_IMAGE_MAX_PIXELS = 16 * 1024 * 1024

function createSafeMap() {
    return Object.create(null)
}

function safeMapGet(map, key) {
    if (!map) return undefined
    var k = String(key)
    return Object.prototype.hasOwnProperty.call(map, k) ? map[k] : undefined
}

function safeMapSet(map, key, val) {
    if (!map) return
    map[String(key)] = val
}

function safeMapDelete(map, key) {
    if (!map) return
    var k = String(key)
    if (Object.prototype.hasOwnProperty.call(map, k))
        delete map[k]
}

function hasSandboxImagesApi(api) {
    return !!(api
        && typeof api.sourceFor === "function"
        && typeof api.release === "function")
}

function isSandboxImageUrl(url) {
    var s = String(url || "").replace(/^\s+|\s+$/g, "")
    return s.indexOf("image://sandbox-media/") === 0
}

function estimateDataUrlBytes(dataUrl) {
    var s = String(dataUrl || "")
    var comma = s.indexOf(",")
    if (comma < 0) return 0
    var b64 = s.substring(comma + 1).replace(/\s+/g, "")
    if (!b64.length) return 0
    var pad = 0
    if (b64.length >= 2 && b64.charAt(b64.length - 2) === "=") pad = 2
    else if (b64.charAt(b64.length - 1) === "=") pad = 1
    var n = Math.floor((b64.length * 3) / 4) - pad
    return n > 0 ? n : 0
}

function isPngDataUrl(dataUrl) {
    var s = String(dataUrl || "")
    if (s.indexOf("data:image/png;base64,") !== 0) return false
    var bytes = estimateDataUrlBytes(s)
    return bytes > 0 && bytes <= SANDBOX_IMAGE_MAX_BYTES
}

function pageCacheKey(cid, page, width) {
    var cleanCid = String(cid || "").replace(/^\s+|\s+$/g, "")
    if (!cleanCid) return ""
    var n = Math.max(0, Math.floor(Number(page) || 0))
    var w = Math.max(400, Math.min(800, Math.floor(Number(width) || 640)))
    return cleanCid + ":" + n + ":" + w
}

function epubCoverCacheKey(cid) {
    var cleanCid = String(cid || "").replace(/^\s+|\s+$/g, "")
    if (!cleanCid) return ""
    return "epub-cover:" + cleanCid
}

function resolveSandboxDataUrl(dataUrl, sourceForFn) {
    var raw = typeof dataUrl === "string" ? dataUrl : ""
    var isPng = raw.indexOf("data:image/png;base64,") === 0
    var isJpeg = raw.indexOf("data:image/jpeg;base64,") === 0
    if (!isPng && !isJpeg) {
        return { ok: false, source: "", code: "unsupported", reason: "unsupported format" }
    }
    var byteLen = estimateDataUrlBytes(raw)
    if (byteLen <= 0) {
        return { ok: false, source: "", code: "error", reason: "image unavailable" }
    }
    if (byteLen > SANDBOX_IMAGE_MAX_BYTES) {
        return { ok: false, source: "", code: "too_large", reason: "image too large" }
    }
    var sandboxUrl = ""
    if (typeof sourceForFn === "function") {
        try {
            sandboxUrl = String(sourceForFn(raw) || "").replace(/^\s+|\s+$/g, "")
        } catch (e) {
            sandboxUrl = ""
        }
    }
    if (!isSandboxImageUrl(sandboxUrl)) {
        return { ok: false, source: "", code: "limit_or_budget", reason: "image exceeds display limit" }
    }
    return { ok: true, source: sandboxUrl, code: "ok", reason: "" }
}

function resolveSandboxImageReply(moduleReply, sourceForFn) {
    if (!moduleReply || typeof moduleReply !== "object") {
        return { ok: false, source: "", code: "error", reason: "image unavailable" }
    }
    if (typeof moduleReply.ok === "boolean" && typeof moduleReply.value === "string") {
        if (!moduleReply.ok) {
            var err = String(moduleReply.error || "")
            if (err.toLowerCase().indexOf("6 mb") >= 0 || err.toLowerCase().indexOf("too large") >= 0) {
                return { ok: false, source: "", code: "too_large", reason: "image too large" }
            }
            return { ok: false, source: "", code: "error", reason: err || "image unavailable" }
        }
        return resolveSandboxDataUrl(moduleReply.value, sourceForFn)
    }
    var status = String(moduleReply.status || "").replace(/^\s+|\s+$/g, "").toLowerCase()
    if (status === "unsupported") {
        return { ok: false, source: "", code: "unsupported", reason: "unsupported format" }
    }
    if (status === "too_large" || status === "too large") {
        return { ok: false, source: "", code: "too_large", reason: "image too large" }
    }
    if (status === "corrupt") {
        return { ok: false, source: "", code: "corrupt", reason: "image failed verification" }
    }
    if (status === "not_found") {
        return { ok: false, source: "", code: "not_found", reason: "image not in cache" }
    }
    if (status !== "ok") {
        return { ok: false, source: "", code: "error", reason: "image unavailable" }
    }
    var byteLen = Number(moduleReply.bytes || 0)
    if (byteLen > SANDBOX_IMAGE_MAX_BYTES) {
        return { ok: false, source: "", code: "too_large", reason: "image too large" }
    }
    var w = Number(moduleReply.width || 0)
    var h = Number(moduleReply.height || 0)
    if (w > SANDBOX_IMAGE_MAX_DIM || h > SANDBOX_IMAGE_MAX_DIM
            || (w > 0 && h > 0 && w * h > SANDBOX_IMAGE_MAX_PIXELS)) {
        return { ok: false, source: "", code: "too_large", reason: "image too large" }
    }
    return resolveSandboxDataUrl(moduleReply.data_url, sourceForFn)
}

// Refcounted tracker + active (cid,page,width) cache for image://sandbox-media/... URLs.
// Calls releaseFn(url) only when the last item showing that URL goes away or changes.
function createSandboxImageRegistry() {
    return {
        refs: createSafeMap(),
        byKey: createSafeMap(),
        keyByUrl: createSafeMap()
    }
}

function lookupCachedSandboxImage(registry, cacheKey) {
    if (!registry || !registry.byKey || !registry.refs) return ""
    var k = String(cacheKey || "")
    if (!k) return ""
    var u = safeMapGet(registry.byKey, k)
    if (!u || !isSandboxImageUrl(u)) return ""
    var count = Number(safeMapGet(registry.refs, u) || 0)
    return count > 0 ? u : ""
}

function registerSandboxImage(registry, cacheKey, sandboxUrl) {
    if (!registry || !registry.byKey || !registry.keyByUrl) return
    var k = String(cacheKey || "")
    var u = String(sandboxUrl || "").replace(/^\s+|\s+$/g, "")
    if (!k || !isSandboxImageUrl(u)) return
    safeMapSet(registry.byKey, k, u)
    safeMapSet(registry.keyByUrl, u, k)
}

function retainSandboxImage(registry, sandboxUrl) {
    if (!registry || !registry.refs) return 0
    var u = String(sandboxUrl || "").replace(/^\s+|\s+$/g, "")
    if (!u || u.indexOf("image://") !== 0) return 0
    var next = Number(safeMapGet(registry.refs, u) || 0) + 1
    safeMapSet(registry.refs, u, next)
    return next
}

function releaseSandboxImage(registry, sandboxUrl, releaseFn) {
    if (!registry || !registry.refs) return false
    var u = String(sandboxUrl || "").replace(/^\s+|\s+$/g, "")
    if (!u || u.indexOf("image://") !== 0) return false
    var cur = Number(safeMapGet(registry.refs, u) || 0)
    if (cur <= 0) return false
    if (cur > 1) {
        safeMapSet(registry.refs, u, cur - 1)
        return false
    }
    safeMapDelete(registry.refs, u)
    if (registry.keyByUrl && registry.byKey) {
        var k = safeMapGet(registry.keyByUrl, u)
        safeMapDelete(registry.keyByUrl, u)
        if (k && safeMapGet(registry.byKey, k) === u)
            safeMapDelete(registry.byKey, k)
    }
    if (typeof releaseFn === "function") {
        try { releaseFn(u) } catch (e) {}
    }
    return true
}

function releaseAllSandboxImages(registry, releaseFn) {
    if (!registry || !registry.refs) return 0
    var urls = Object.keys(registry.refs)
    registry.refs = createSafeMap()
    if (registry.byKey) registry.byKey = createSafeMap()
    if (registry.keyByUrl) registry.keyByUrl = createSafeMap()
    var freed = 0
    var i
    for (i = 0; i < urls.length; i++) {
        var u = urls[i]
        if (u && u.indexOf("image://") === 0) {
            freed += 1
            if (typeof releaseFn === "function") {
                try { releaseFn(u) } catch (e) {}
            }
        }
    }
    return freed
}

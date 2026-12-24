// Basecamp 0.4.1 SandboxImages helpers (ported from LNS Browser).
// Plain QML JS (no ESM export, no .pragma library) so both QML and Node vm tests load it.

var SANDBOX_IMAGE_MAX_BYTES = 6 * 1024 * 1024

// Lookup tables are Maps, not plain objects. Basecamp 0.4.2 ships Qt 6.9.2, whose QML
// engine crashed (EXC_BAD_ACCESS in QV4::Object::insertMember) after many `delete obj[key]`
// on long-lived lookup objects kept in QML var properties: the cover cache does this for
// every cover on every refresh. Qt 6.12 does not crash; Map avoids the delete path on both.
// A plain object passed in still works, so callers that hold an older table are safe.
function isMapLike(map) {
    return !!map && typeof map.get === "function" && typeof map.set === "function"
        && typeof map.has === "function"
}

function createSafeMap() {
    return new Map()
}

function safeMapGet(map, key) {
    if (!map) return undefined
    var k = String(key)
    if (isMapLike(map)) return map.has(k) ? map.get(k) : undefined
    return Object.prototype.hasOwnProperty.call(map, k) ? map[k] : undefined
}

function safeMapSet(map, key, val) {
    if (!map) return
    var k = String(key)
    if (isMapLike(map)) { map.set(k, val); return }
    map[k] = val
}

function safeMapDelete(map, key) {
    if (!map) return
    var k = String(key)
    if (isMapLike(map)) { map.delete(k); return }
    if (Object.prototype.hasOwnProperty.call(map, k))
        delete map[k]
}

function safeMapKeys(map) {
    if (!map) return []
    if (isMapLike(map)) {
        var keys = []
        map.forEach(function (v, k) { keys.push(k) })
        return keys
    }
    return Object.keys(map)
}

function hasSandboxImagesApi(api) {
    return !!(api
        && typeof api.sourceFor === "function"
        && typeof api.release === "function")
}

function isSandboxImageUrl(url) {
    var s = String(url || "").trim()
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

function pageCacheKey(cid, page, width) {
    var cleanCid = String(cid || "").trim()
    if (!cleanCid) return ""
    var n = Math.max(0, Math.floor(Number(page) || 0))
    var w = Math.max(400, Math.min(2400, Math.floor(Number(width) || 640)))
    return cleanCid + ":" + n + ":" + w
}

// A PDF's cover drawn at card size (not a reader page: those use pageCacheKey).
function pdfCoverCacheKey(cid) {
    var cleanCid = String(cid || "").trim()
    if (!cleanCid) return ""
    return "pdf-cover:" + cleanCid
}

function epubCoverCacheKey(cid) {
    var cleanCid = String(cid || "").trim()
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
            sandboxUrl = String(sourceForFn(raw) || "").trim()
        } catch (e) {
            sandboxUrl = ""
        }
    }
    if (!isSandboxImageUrl(sandboxUrl)) {
        return { ok: false, source: "", code: "limit_or_budget", reason: "image exceeds display limit" }
    }
    return { ok: true, source: sandboxUrl, code: "ok", reason: "" }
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
    var u = String(sandboxUrl || "").trim()
    if (!k || !isSandboxImageUrl(u)) return
    safeMapSet(registry.byKey, k, u)
    safeMapSet(registry.keyByUrl, u, k)
}

function retainSandboxImage(registry, sandboxUrl) {
    if (!registry || !registry.refs) return 0
    var u = String(sandboxUrl || "").trim()
    if (!u || u.indexOf("image://") !== 0) return 0
    var next = Number(safeMapGet(registry.refs, u) || 0) + 1
    safeMapSet(registry.refs, u, next)
    return next
}

function releaseSandboxImage(registry, sandboxUrl, releaseFn) {
    if (!registry || !registry.refs) return false
    var u = String(sandboxUrl || "").trim()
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
    var urls = safeMapKeys(registry.refs)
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

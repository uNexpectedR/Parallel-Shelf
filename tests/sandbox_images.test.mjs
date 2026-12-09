// Tests for src/qml/sandbox_images.js (Basecamp 0.4.1 SandboxImages helpers).
// Run with: node --test

import { test } from "node:test"
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import vm from "node:vm"

const source = readFileSync(new URL("../src/qml/sandbox_images.js", import.meta.url), "utf8")
const sandbox = {}
vm.runInNewContext(source, sandbox)
const s = sandbox

const samplePngDataUrl = "data:image/png;base64," + Buffer.from("\x89PNG\r\n\x1a\n" + "x".repeat(64), "latin1").toString("base64")
const sampleJpgDataUrl = "data:image/jpeg;base64," + Buffer.from("\xff\xd8\xff\xe0" + "y".repeat(32), "latin1").toString("base64")

test("hasSandboxImagesApi requires both sourceFor and release functions", () => {
  assert.equal(s.hasSandboxImagesApi(null), false)
  assert.equal(s.hasSandboxImagesApi(undefined), false)
  assert.equal(s.hasSandboxImagesApi({}), false)
  assert.equal(s.hasSandboxImagesApi({ sourceFor: () => "" }), false)
  assert.equal(s.hasSandboxImagesApi({ release: () => {} }), false)
  assert.equal(s.hasSandboxImagesApi({ sourceFor: () => "", release: () => {} }), true)
})

test("isSandboxImageUrl accepts only image://sandbox-media/ URLs", () => {
  assert.equal(s.isSandboxImageUrl("image://sandbox-media/1"), true)
  assert.equal(s.isSandboxImageUrl("  image://sandbox-media/abc  "), true)
  assert.equal(s.isSandboxImageUrl("image://other/1"), false)
  assert.equal(s.isSandboxImageUrl("page-zDv-0.png"), false)
  assert.equal(s.isSandboxImageUrl("file:///tmp/a.png"), false)
  assert.equal(s.isSandboxImageUrl(samplePngDataUrl), false)
  assert.equal(s.isSandboxImageUrl(""), false)
})

test("pageCacheKey normalizes cid, page and width bounds", () => {
  assert.equal(s.pageCacheKey(" zDvCid ", 0, 640), "zDvCid:0:640")
  assert.equal(s.pageCacheKey("zDvCid", -3, 100), "zDvCid:0:400")
  assert.equal(s.pageCacheKey("zDvCid", 11.9, 2000), "zDvCid:11:800")
  assert.equal(s.pageCacheKey("", 0, 640), "")
  assert.equal(s.epubCoverCacheKey(" zDvEpub "), "epub-cover:zDvEpub")
  assert.equal(s.epubCoverCacheKey(""), "")
})

test("estimateDataUrlBytes and isPngDataUrl enforce the 6 MB cap", () => {
  assert.equal(s.estimateDataUrlBytes("data:image/png;base64,TWFu"), 3)
  assert.equal(s.estimateDataUrlBytes("data:image/png;base64,TWE="), 2)
  assert.equal(s.estimateDataUrlBytes("data:image/png;base64,TQ=="), 1)
  assert.equal(s.estimateDataUrlBytes("no-comma"), 0)
  assert.equal(s.isPngDataUrl(samplePngDataUrl), true)
  assert.equal(s.isPngDataUrl(sampleJpgDataUrl), false)
  assert.equal(s.isPngDataUrl("data:image/png;base64,"), false)

  const hugeB64 = "A".repeat(Math.ceil(((s.SANDBOX_IMAGE_MAX_BYTES + 30) * 4) / 3))
  assert.equal(s.isPngDataUrl("data:image/png;base64," + hugeB64), false)
})

test("resolveSandboxDataUrl registers valid PNG/JPEG and rejects invalid or oversized inputs", () => {
  let seq = 0
  const sourceFor = (dataUrl) => {
    assert.ok(dataUrl.startsWith("data:image/"))
    return "image://sandbox-media/" + (++seq)
  }

  const okPng = s.resolveSandboxDataUrl(samplePngDataUrl, sourceFor)
  assert.equal(okPng.ok, true)
  assert.equal(okPng.source, "image://sandbox-media/1")
  assert.equal(okPng.code, "ok")

  const okJpg = s.resolveSandboxDataUrl(sampleJpgDataUrl, sourceFor)
  assert.equal(okJpg.ok, true)
  assert.equal(okJpg.source, "image://sandbox-media/2")

  const badMime = s.resolveSandboxDataUrl("data:image/svg+xml;base64,PHN2Zz4=", sourceFor)
  assert.equal(badMime.ok, false)
  assert.equal(badMime.code, "unsupported")

  const hugeB64 = "A".repeat(Math.ceil(((s.SANDBOX_IMAGE_MAX_BYTES + 30) * 4) / 3))
  const tooBig = s.resolveSandboxDataUrl("data:image/png;base64," + hugeB64, sourceFor)
  assert.equal(tooBig.ok, false)
  assert.equal(tooBig.code, "too_large")

  const rejected = s.resolveSandboxDataUrl(samplePngDataUrl, () => "")
  assert.equal(rejected.ok, false)
  assert.equal(rejected.code, "limit_or_budget")

  const threw = s.resolveSandboxDataUrl(samplePngDataUrl, () => { throw new Error("budget") })
  assert.equal(threw.ok, false)
  assert.equal(threw.code, "limit_or_budget")
})

test("resolveSandboxImageReply handles both core reply and LNS Browser reply shapes", () => {
  const sourceFor = () => "image://sandbox-media/42"

  const coreOk = s.resolveSandboxImageReply({ ok: true, value: samplePngDataUrl, error: "" }, sourceFor)
  assert.equal(coreOk.ok, true)
  assert.equal(coreOk.source, "image://sandbox-media/42")

  const coreTooLarge = s.resolveSandboxImageReply(
    { ok: false, value: "", error: "Page image exceeds the 6 MB display limit." },
    sourceFor
  )
  assert.equal(coreTooLarge.ok, false)
  assert.equal(coreTooLarge.code, "too_large")

  const lnsOk = s.resolveSandboxImageReply(
    { status: "ok", data_url: samplePngDataUrl, bytes: 100, width: 612, height: 792 },
    sourceFor
  )
  assert.equal(lnsOk.ok, true)
  assert.equal(lnsOk.source, "image://sandbox-media/42")

  const lnsWide = s.resolveSandboxImageReply(
    { status: "ok", data_url: samplePngDataUrl, bytes: 100, width: 5000, height: 500 },
    sourceFor
  )
  assert.equal(lnsWide.ok, false)
  assert.equal(lnsWide.code, "too_large")

  const lnsUnsupported = s.resolveSandboxImageReply({ status: "unsupported" }, sourceFor)
  assert.equal(lnsUnsupported.ok, false)
  assert.equal(lnsUnsupported.code, "unsupported")
})

test("registry refcounts sandbox URLs, caches while in use, and frees on last release", () => {
  const reg = s.createSandboxImageRegistry()
  const freed = []
  const releaseFn = (u) => freed.push(u)

  const key0 = s.pageCacheKey("zDvBook", 0, 640)
  const url0 = "image://sandbox-media/1"
  assert.equal(s.lookupCachedSandboxImage(reg, key0), "")

  s.registerSandboxImage(reg, key0, url0)
  // Not retained yet -> not considered in use
  assert.equal(s.lookupCachedSandboxImage(reg, key0), "")

  // Cover retains (refcount 1)
  assert.equal(s.retainSandboxImage(reg, url0), 1)
  assert.equal(s.lookupCachedSandboxImage(reg, key0), url0)

  // Reader page 0 also retains (refcount 2)
  assert.equal(s.retainSandboxImage(reg, url0), 2)
  assert.equal(s.lookupCachedSandboxImage(reg, key0), url0)

  // Reader changes page -> releases its ref (refcount 2 -> 1); cover still holds it
  assert.equal(s.releaseSandboxImage(reg, url0, releaseFn), false)
  assert.deepEqual(freed, [])
  assert.equal(s.lookupCachedSandboxImage(reg, key0), url0)

  // Cover goes away -> last ref drops (refcount 1 -> 0); freed and evicted from cache
  assert.equal(s.releaseSandboxImage(reg, url0, releaseFn), true)
  assert.deepEqual(freed, [url0])
  assert.equal(s.lookupCachedSandboxImage(reg, key0), "")

  // Extra release is a no-op
  assert.equal(s.releaseSandboxImage(reg, url0, releaseFn), false)
  assert.deepEqual(freed, [url0])
})

test("releaseAllSandboxImages frees every active URL and resets the cache", () => {
  const reg = s.createSandboxImageRegistry()
  const freed = []
  const k0 = s.pageCacheKey("zDvBook", 0, 640)
  const k1 = s.pageCacheKey("zDvBook", 1, 640)
  s.registerSandboxImage(reg, k0, "image://sandbox-media/10")
  s.registerSandboxImage(reg, k1, "image://sandbox-media/11")
  s.retainSandboxImage(reg, "image://sandbox-media/10")
  s.retainSandboxImage(reg, "image://sandbox-media/10")
  s.retainSandboxImage(reg, "image://sandbox-media/11")

  const count = s.releaseAllSandboxImages(reg, (u) => freed.push(u))
  assert.equal(count, 2)
  assert.deepEqual(freed.sort(), ["image://sandbox-media/10", "image://sandbox-media/11"])
  assert.equal(s.lookupCachedSandboxImage(reg, k0), "")
  assert.equal(s.lookupCachedSandboxImage(reg, k1), "")
})

test("safe map helpers resist prototype keys", () => {
  const m = s.createSafeMap()
  assert.equal(s.safeMapGet(m, "toString"), undefined)
  assert.equal(s.safeMapGet(m, "constructor"), undefined)
  s.safeMapSet(m, "__proto__", "ok")
  assert.equal(s.safeMapGet(m, "__proto__"), "ok")
  s.safeMapDelete(m, "__proto__")
  assert.equal(s.safeMapGet(m, "__proto__"), undefined)
})

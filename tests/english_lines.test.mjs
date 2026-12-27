// Tests for Bagira's recorded English lines (src/qml/room/english-lines.mjs and the core's voice/bagira-english-voice.zip).
// Run with: node --test tests/english_lines.test.mjs

import { test } from "node:test"
import assert from "node:assert/strict"
import fs from "node:fs"
import { createHash } from "node:crypto"
import { LINES, GAP } from "../src/qml/room/serbian-lines.mjs"
import { SECONDS, spoken, seconds } from "../src/qml/room/english-lines.mjs"

const zip = fs.readFileSync(new URL("../core/voice/bagira-english-voice.zip", import.meta.url))
const fixed = LINES.filter((l) => !l[2].includes("{"))

// name -> seconds, by the ZIP's own list; every entry stored as it is
function recorded() {
  const end = zip.lastIndexOf("PK\x05\x06"), all = {}
  let at = zip.readUInt32LE(end + 16)
  for (let i = 0; i < zip.readUInt16LE(end + 10); i++) {
    const name = zip.toString("latin1", at + 46, at + 46 + zip.readUInt16LE(at + 28)), from = zip.readUInt32LE(at + 42)
    assert.equal(zip.readUInt16LE(at + 10), 0, name)
    const data = from + 30 + zip.readUInt16LE(from + 26) + zip.readUInt16LE(from + 28)
    assert.equal(zip.toString("latin1", data, data + 4), "PSO1", name)
    all[name.match(/^en\/([A-Za-z0-9-]{1,24})\.opus$/)[1]] = zip.readUInt32LE(data + 6) / 24000
    at += 46 + zip.readUInt16LE(at + 28) + zip.readUInt16LE(at + 30) + zip.readUInt16LE(at + 32)
  }
  return all
}

test("every line without a title or a number in it is recorded, and lasts as long as the table says", () => {
  const all = recorded()
  assert.deepEqual(Object.keys(all).sort(), fixed.map((l) => l[0]).sort())
  assert.deepEqual(Object.keys(SECONDS).sort(), Object.keys(all).sort())
  for (const [id, , words] of fixed) {
    assert.ok(Math.abs(SECONDS[id] - all[id]) < 0.006, id)
    const letters = words.replace(/\b(Mrr+|Meow)\b[.,]?\s*/g, "").length          // (said whole: neither cut off nor drawn out)
    assert.ok(SECONDS[id] > 0.3 + letters * 0.03 && SECONDS[id] < 1.6 + letters * 0.13, id + " " + SECONDS[id] + " s: " + words)
  }
})

test("the core knows the file by its size and its fingerprint, and it is packed beside the core", () => {
  const h = fs.readFileSync(new URL("../core/src/recorded_voice.h", import.meta.url), "utf8")
  const is = h.match(/"bagira-english-voice\.zip", "([0-9a-f]{64})", (\d+), "\.opus"/)
  assert.equal(Number(is[2]), zip.length)
  assert.equal(is[1], createHash("sha256").update(zip).digest("hex"))
  assert.match(fs.readFileSync(new URL("../core/nix/stage-pdftoppm.sh", import.meta.url), "utf8"), /cp "\$src\/voice\/bagira-english-voice\.zip" "\$src\/voice\/CREDITS\.txt" "\$out\/lib\/voice\/"/)
})

test("what is played for an English text", () => {
  const [a, b] = fixed
  assert.deepEqual(spoken(a[2]), [a[0]]); assert.equal(seconds(a[2]), SECONDS[a[0]])
  assert.deepEqual(spoken(a[2] + " " + b[2]), [a[0], b[0]])
  assert.ok(Math.abs(seconds(a[2] + " " + b[2]) - SECONDS[a[0]] - SECONDS[b[0]] - GAP) < 1e-9)
  for (const t of ["", "A line nobody recorded.", a[2] + " And more.", a[3], LINES.find((l) => l[2].includes("{"))[2], Array(5).fill(a[2]).join(" ")]) {
    assert.equal(spoken(t), null); assert.equal(seconds(t), 0)
  }
})

import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import * as darts from "../src/qml/room/darts.mjs";
import * as claim from "../src/qml/room/claim.mjs";
import { make } from "../src/qml/lang.mjs";
import { TEXTS } from "../src/qml/serbian.mjs";

const bed = (n, m) => darts.hit(...darts.middle({ n, m }));
function play(g, beds) { for (const b of beds) { if (g.over) g = darts.nextTurn(g); g = darts.threw(g, bed(...b)); } return g; }
const WON = [[20, 3], [20, 3], [20, 3], [20, 1], [5, 1], [25, 2], [20, 3], [19, 3], [4, 1]];

test("a game won from Bagira is written down, dart by dart", () => {
  const g = play(darts.newGame(301, true), WON);
  assert.equal(claim.won(g), true);
  const o = JSON.parse(claim.record(g, 1766780000000.5));
  assert.equal(o.you, "T20 T20 T20 T20 T19 4"); assert.equal(o.bagira, "20 5 Bull");
  assert.equal(o.from, 301); assert.equal(o.at, 1766780000000); assert.equal(o.end.status, "WON");
  assert.equal(o.format, "lns-game-replay/1"); assert.match(o.game_id, /^[0-9a-f]{32}$/); assert.match(o.root, /^z[1-9A-HJ-NP-Za-km-z]{30,120}$/);
  const p = claim.params(claim.record(g, 1));
  for (const v of Object.values(p)) assert.equal(typeof v, "string", "Basecamp takes strings only");
  assert.equal(p.game_root, o.root); assert.equal(p.game_id, o.game_id);
});

test("a game alone, one she won, one not over and one without end are not claimed", () => {
  const g = play(darts.newGame(301, true), WON);
  assert.equal(claim.record(play(darts.newGame(301, false), [[20, 3], [20, 3], [20, 3], [20, 3], [19, 3], [4, 1]]), 1), "");
  assert.equal(claim.record(play(darts.newGame(301, true), WON.slice(0, -1)), 1), "");
  assert.equal(claim.won(Object.assign({}, g, { winner: 1 })), false);
  assert.equal(claim.won(Object.assign({}, g, { all: [Array(2001).fill("0"), []] })), false);
  const most = Object.assign({}, g, { all: [Array(2000).fill("Bull"), Array(2000).fill("Bull")] });
  assert.ok(claim.record(most, 1).length < 65536, "what one request may carry");
});

test("what Pioneers answers: under way is never told as a failure, and nothing begun can be asked again", () => {
  const is = (res, state) => { const a = claim.answer(res); assert.equal(a.state, state, JSON.stringify(res)); assert.ok(a.words); return a.words; };
  assert.equal(is({ ok: true, data: { ok: true, state: "landed", message: "Yours, #3.", number: "3" } }, "landed"), "Yours, #3.");
  for (const state of ["working", "verified", "sent"]) is({ ok: false, data: JSON.stringify({ ok: false, state }) }, "working");
  is({ ok: false, error: "timeout" }, "working");
  is({ ok: true, data: { ok: false, state: "refused", message: "Too little LEZ." } }, "");
  is({ ok: true, data: { ok: false, state: "cancelled" } }, "");
  is({ ok: false, error: "cancelled" }, ""); is({ ok: false, error: "failed" }, "");
  assert.match(is({ ok: false, error: "unavailable" }, ""), /install or update Logos Pioneers/);
  for (const odd of [undefined, null, false, "x", { data: "{" }]) is(odd, "");
});

test("the claim is said in Serbian too", () => {
  const t = make(TEXTS), room = fs.readFileSync(new URL("../src/qml/room/Room.qml", import.meta.url), "utf8");
  const said = [{ ok: true, data: { state: "landed" } }, { ok: true }, { ok: true, data: { ok: false } }, { error: "unavailable" }, { error: "cancelled" }, { error: "timeout" }].map((r) => claim.answer(r).words);
  said.push("Claim an NFT", "In Logos Pioneers…", "See how it stands", /"(You beat Bagira\.[^"]+)"/.exec(room)[1]);
  for (const s of said) assert.notEqual(t(s), s, s);
});

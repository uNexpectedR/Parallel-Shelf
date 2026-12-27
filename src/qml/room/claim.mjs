// A game of darts won from Bagira can be claimed as an NFT in Logos Pioneers, another Basecamp app. Nothing in here
// draws or sends anything: it writes down the game, and reads what Pioneers answers. The request is Pioneers' own for a
// finished game (`lez.game.finish`, version 1): Pioneers shows what it costs and asks, stores the record on LEZ, and a
// referee counts the darts again before it prints the NFT. The darts are the player's word, as on the leaderboard.

export const INTENT = "lez.game.finish";
export const GAME_ID = "9d1f6c0b7a5e4382b1c4d07e5a93f268";       // this game, on the referee's list
export const ROOT = "zz3MgqSM562DaXAfhr86yUDw8wS48h3C4xbmANwNUJaxhr9kyunzm";      // the rules it is counted by, as stored on LEZ
export const NAME = "shelfdarts", TITLE = "Parallel Shelf Darts";
export const DARTS_MAX = 2000;                                   // each; a longer game is played, but not claimed

// Whether a game is one to claim: against Bagira, won by you.
export const won = (g) => !!g && g.her === true && g.winner === 0 && g.all[0].length <= DARTS_MAX && g.all[1].length <= DARTS_MAX;

// The game written down: every dart of both, in the order they were thrown. at: when it was won, so that the same
// record goes out however often it is asked for, and no two games have the same one.
export function record(g, at) {
  if (!won(g)) return "";
  return JSON.stringify({ format: "lns-game-replay/1", engine: "parallel-shelf-darts/1", game_id: GAME_ID, root: ROOT, name: NAME,
    from: g.from, you: g.all[0].join(" "), bagira: g.all[1].join(" "), at: Math.floor(at), end: { status: "WON" } });
}

// What goes with the request: strings only, Basecamp takes nothing else from an app's screen.
export const params = (text) => ({ version: "1", game_root: ROOT, game_id: GAME_ID, name: NAME, title: TITLE, replay: text });

const UNDER_WAY = ["working", "verified", "sent"];
// What came back, { state, words }. state: "landed" it is yours, "working" it is under way and can be looked at again,
// "" nothing was begun and it can be asked again.
export function answer(res) {
  const r = res && typeof res === "object" ? res : { ok: res === true };
  let d = r.data;
  if (typeof d === "string") try { d = JSON.parse(d); } catch (e) { d = null; }
  if (!d || typeof d !== "object") d = {};
  const said = typeof d.message === "string" ? d.message.replace(/\s+/g, " ").trim().slice(0, 300) : "";
  if (d.state === "landed") return { state: "landed", words: said || "The NFT is yours. It is in Logos Pioneers, under Collections." };
  // (once something is under way it is never told as a failure, whatever else the answer says: part of it may be paid)
  if (UNDER_WAY.indexOf(d.state) >= 0) return { state: "working", words: said || "Logos Pioneers is working on it." };
  if (r.ok === true && d.ok !== false) return { state: "working", words: said || "Logos Pioneers is working on it." };
  if (r.ok === true) return { state: "", words: said || "Logos Pioneers could not claim this game." };
  if (r.error === "unavailable") return { state: "", words: "To claim it, install or update Logos Pioneers from Basecamp's package list." };
  if (r.error === "cancelled") return { state: "", words: said || "Nothing was claimed." };
  if (r.error === "timeout") return { state: "working", words: "Logos Pioneers did not answer in time. Look there before you ask again." };
  return { state: "", words: said || "Logos Pioneers could not claim this game." };
}

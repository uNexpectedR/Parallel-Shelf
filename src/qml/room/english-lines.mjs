// Bagira's English lines are recorded too, and come with the core (its voice/bagira-english-voice.zip, en/<name>.opus). They go by the
// names of serbian-lines.mjs, which has their words. What has a title or a number in it is not recorded: the system's voice says that.
//   spoken(text)   the recordings to play for an English text, in order; null where it is not one of these
//   seconds(text)  how long they take, 0 for any other text
import { named, GAP } from "./serbian-lines.mjs";
export const SECONDS = {
  "A01": 3.34, "A02": 2.39, "A03": 3.58, "A04": 3.04, "A05": 3.67, "A06": 3.21, "A07": 4.12, "A08": 4.06,
  "B01": 6.47, "B02": 8.64, "B03": 6.68, "B04": 5.81, "B05": 8.11, "B06": 8.12, "B07": 7.16, "B08": 6.69,
  "B09": 9.06, "B10": 8.95, "B11": 8.61, "B12": 8.09, "B13": 7.40, "B14": 9.41, "B15": 8.20, "B16": 8.57,
  "B17": 9.70, "B18": 7.53, "B19": 9.07, "B20": 6.33, "B21": 9.07, "B22": 7.45, "B23": 8.13, "B24": 8.08,
  "B25": 8.16, "B26": 6.45, "B27": 11.81, "B28": 7.83, "B29": 7.54, "B30": 7.91, "B31": 5.39, "B32": 9.29,
  "B33": 8.19, "B34": 9.48, "B35": 7.30, "B36": 10.14, "B37": 10.01, "B38": 10.85, "B39": 8.40, "B40": 10.67,
  "B41": 9.66, "B42": 9.07, "B43": 9.40, "B44": 7.71, "B45": 10.40, "B46": 10.08, "B47": 11.82, "B48": 8.26,
  "B49": 9.75, "B50": 9.58, "B51": 9.64, "B52": 5.35, "B53": 8.89, "B54": 9.02, "B55": 9.30, "B56": 9.08,
  "B57": 10.02, "B58": 8.14, "B59": 9.76, "B60": 7.93, "B61": 5.80, "B62": 5.87, "B63": 10.66, "B64": 7.26,
  "B65": 7.61, "B66": 8.26, "B67": 11.08, "B68": 10.97, "B69": 12.24, "B70": 11.45, "BM01": 3.45, "BM02": 3.53,
  "BN01": 4.49, "BN02": 4.06, "BN03": 4.56, "BS01": 7.62, "BS04": 5.70, "BS05": 2.82, "BS06": 6.21, "BY01": 3.64,
  "BY02": 3.78, "BY03": 5.01, "D01": 2.85, "D02": 3.35, "D03": 3.12, "D04": 1.90, "F01": 2.60, "F02": 4.19,
  "F03": 4.83, "F04": 4.93, "F05": 3.77, "F06": 1.88, "F07": 7.00, "F08": 5.91, "F09": 5.75, "F10": 2.68,
  "F11": 4.78, "F12": 4.87, "F13": 5.15, "F14": 6.10, "F15": 3.85, "F16": 3.03, "F17": 3.62, "F18": 6.21,
  "F19": 3.90, "F20": 2.76, "F21": 3.77, "F22": 4.28, "F23": 5.30, "F24": 5.34, "F25": 4.15, "F26": 8.55,
  "F27": 4.16, "F28": 3.79, "F29": 4.57, "F30": 3.23, "G-herBust-01": 1.89, "G-herBust-02": 3.17, "G-herBust-03": 2.20, "G-herGreat-01": 2.10,
  "G-herGreat-02": 1.47, "G-herGreat-03": 2.71, "G-herGreat-04": 1.96, "G-herLead-01": 1.75, "G-herLead-02": 1.68, "G-herLow-01": 0.98, "G-herLow-02": 2.03, "G-herLow-03": 2.14,
  "G-herLow-04": 1.28, "G-herMiss-01": 1.51, "G-herMiss-02": 2.74, "G-herMiss-03": 1.36, "G-herNear-01": 2.31, "G-herNear-02": 3.30, "G-herWon-01": 2.22, "G-herWon-02": 1.64,
  "G-herWon-03": 2.70, "G-herWon-04": 1.80, "G-hoopAir-01": 2.75, "G-hoopAir-02": 2.75, "G-hoopAir-03": 1.68, "G-hoopChair-01": 3.18, "G-hoopChair-02": 2.39, "G-hoopChair-03": 2.83,
  "G-hoopClean-01": 2.73, "G-hoopClean-02": 1.96, "G-hoopClean-03": 1.71, "G-hoopHerClean-01": 2.31, "G-hoopHerClean-02": 1.39, "G-hoopHerClean-03": 1.98, "G-hoopHerIn-01": 0.77, "G-hoopHerIn-02": 2.32,
  "G-hoopHerIn-03": 1.03, "G-hoopHerMiss-01": 1.08, "G-hoopHerMiss-02": 0.91, "G-hoopHerMiss-03": 1.95, "G-hoopHerMiss-04": 1.35, "G-hoopHerWon-01": 2.23, "G-hoopHerWon-02": 2.67, "G-hoopHerWon-03": 2.19,
  "G-hoopIn-01": 2.15, "G-hoopIn-02": 3.04, "G-hoopIn-03": 2.05, "G-hoopLast-01": 2.65, "G-hoopLast-02": 2.80, "G-hoopMiss-01": 1.06, "G-hoopMiss-02": 2.79, "G-hoopMiss-03": 1.30,
  "G-hoopMiss-04": 1.70, "G-hoopRow-01": 2.00, "G-hoopRow-02": 1.99, "G-hoopShelf-01": 2.59, "G-hoopShelf-02": 3.19, "G-hoopShelf-03": 2.92, "G-hoopSlow-01": 2.80, "G-hoopSlow-02": 1.77,
  "G-hoopSpin-01": 2.87, "G-hoopSpin-02": 3.14, "G-hoopSpin-03": 3.31, "G-hoopStart-01": 2.43, "G-hoopStart-02": 3.05, "G-hoopStart-03": 2.65, "G-hoopStart-04": 2.36, "G-hoopWarm-01": 1.13,
  "G-hoopWarm-02": 0.95, "G-hoopWarm-03": 2.60, "G-hoopWarm-04": 2.62, "G-hoopWarm-05": 1.91, "G-hoopWarm-06": 1.70, "G-hoopWarm-07": 2.78, "G-hoopWarm-08": 3.34, "G-hoopWon-01": 1.81,
  "G-hoopWon-02": 2.46, "G-hoopWon-03": 2.46, "G-slow-01": 2.36, "G-slow-02": 2.11, "G-slow-03": 1.29, "G-start-01": 2.80, "G-start-02": 2.64, "G-start-03": 2.49,
  "G-start-04": 2.19, "G-youBust-01": 2.42, "G-youBust-02": 1.59, "G-youBust-03": 2.35, "G-youBust-04": 1.80, "G-youFair-01": 2.54, "G-youFair-02": 1.96, "G-youFair-03": 2.49,
  "G-youFair-04": 1.20, "G-youGood-01": 2.01, "G-youGood-02": 2.24, "G-youGood-03": 2.48, "G-youGood-04": 2.00, "G-youGreat-01": 1.56, "G-youGreat-02": 1.99, "G-youGreat-03": 1.52,
  "G-youGreat-04": 1.99, "G-youLead-01": 2.56, "G-youLead-02": 2.38, "G-youLow-01": 1.23, "G-youLow-02": 2.14, "G-youLow-03": 2.38, "G-youLow-04": 2.33, "G-youLow-05": 2.80,
  "G-youMiss-01": 1.45, "G-youMiss-02": 1.59, "G-youMiss-03": 2.97, "G-youMiss-04": 2.16, "G-youMiss-05": 1.34, "G-youMost-01": 3.73, "G-youMost-02": 2.39, "G-youNear-01": 3.00,
  "G-youNear-02": 2.59, "G-youWon-01": 2.25, "G-youWon-02": 2.67, "G-youWon-03": 1.68, "G-youWon-04": 2.44, "H01": 5.00, "H02": 5.25, "H03": 3.87,
  "HN01": 5.26, "HN02": 5.37, "HY01": 3.34, "HY02": 4.60, "K02": 8.50, "K04": 6.57, "K05": 8.88, "K07": 9.00,
  "K08": 6.78, "L-balloon-01": 3.23, "L-balloon-02": 4.06, "L-balloon-03": 3.22, "L-balloon-04": 3.58, "L-balloon-05": 3.10, "L-balloon-06": 3.39, "L-balloon-07": 3.40,
  "L-boat-01": 3.50, "L-boat-02": 3.79, "L-boat-03": 3.30, "L-boat-04": 3.63, "L-boat-05": 3.75, "L-boat-06": 3.55, "L-boat-07": 2.81, "L-book-01": 3.67,
  "L-book-02": 2.95, "L-book-03": 4.07, "L-book-04": 3.69, "L-book-05": 3.32, "L-book-06": 3.43, "L-book-07": 2.32, "L-cactus-01": 4.29, "L-cactus-02": 3.58,
  "L-cactus-03": 3.18, "L-cactus-04": 3.49, "L-cactus-05": 3.27, "L-cactus-06": 3.28, "L-cactus-07": 3.48, "L-cat-01": 4.11, "L-cat-02": 3.78, "L-cat-03": 3.68,
  "L-cat-04": 3.72, "L-cat-05": 3.51, "L-cat-06": 2.06, "L-cat-07": 2.95, "L-fish-01": 2.72, "L-fish-02": 3.42, "L-fish-03": 3.44, "L-fish-04": 2.60,
  "L-fish-05": 3.50, "L-fish-06": 3.43, "L-fish-07": 2.52, "L-fish-08": 3.22, "L-fish-09": 3.63, "L-flag-01": 2.93, "L-flag-02": 3.50, "L-flag-03": 3.08,
  "L-flag-04": 2.83, "L-flag-05": 4.14, "L-flag-06": 3.16, "L-flag-07": 2.80, "L-house-01": 3.64, "L-house-02": 2.93, "L-house-03": 2.96, "L-house-04": 3.25,
  "L-house-05": 2.75, "L-house-06": 3.33, "L-house-07": 3.34, "L-house-08": 3.75, "L-house-09": 2.63, "L-icecream-01": 3.37, "L-icecream-02": 3.14, "L-icecream-03": 3.15,
  "L-icecream-04": 3.01, "L-icecream-05": 3.43, "L-icecream-06": 2.85, "L-icecream-07": 3.02, "L-mug-01": 3.16, "L-mug-02": 4.27, "L-mug-03": 3.85, "L-mug-04": 2.93,
  "L-mug-05": 3.27, "L-mug-06": 4.10, "L-mug-07": 3.30, "L-mushroom-01": 2.98, "L-mushroom-02": 2.91, "L-mushroom-03": 3.05, "L-mushroom-04": 3.41, "L-mushroom-05": 3.59,
  "L-mushroom-06": 3.65, "L-rocket-01": 3.00, "L-rocket-02": 3.92, "L-rocket-03": 3.03, "L-rocket-04": 2.82, "L-rocket-05": 3.92, "L-rocket-06": 2.32, "L-rocket-07": 3.53,
  "L-rocket-08": 2.37, "L-snowman-01": 4.01, "L-snowman-02": 4.39, "L-snowman-03": 3.08, "L-snowman-04": 2.69, "L-snowman-05": 4.26, "L-snowman-06": 2.36, "L-snowman-07": 3.82,
  "L-snowman-08": 3.78, "L-snowman-09": 4.20, "L-sunrise-01": 3.41, "L-sunrise-02": 3.32, "L-sunrise-03": 3.58, "L-sunrise-04": 3.45, "L-sunrise-05": 3.46, "L-sunrise-06": 3.52,
  "L-whale-01": 3.19, "L-whale-02": 2.40, "L-whale-03": 3.40, "L-whale-04": 3.69, "L-whale-05": 2.99, "L-whale-06": 3.48, "L-whale-07": 3.60, "M01": 1.34,
  "M02": 1.88, "M03": 1.45, "M04": 0.72, "M05b": 2.64, "M06": 0.98, "M07": 1.09, "M08": 1.70, "M09": 1.81,
  "M10": 1.98, "M11": 1.88, "NU01": 6.46, "NU02": 4.62, "NU03": 5.89, "O01": 5.37, "O02": 3.19, "O03": 5.35,
  "P01": 2.98, "P02": 2.86, "P03": 2.74, "P04": 2.96, "Q01": 5.37, "Q02": 4.79, "Q03": 5.02, "Q04": 5.45,
  "R01": 6.12, "R02": 4.79, "R03": 5.87, "R04": 5.76, "RD01": 3.95, "RD02": 2.57, "RD03": 4.32, "RD04": 3.79,
  "RD05": 3.89, "RD06": 3.61, "RD07": 4.08, "RD08": 4.09, "RD09": 3.54, "RO01": 4.36, "RO02": 3.43, "RS01": 4.78,
  "RS02": 4.59, "S01": 6.03, "S02": 5.24, "S03": 7.02, "T01": 2.29, "T02": 2.07, "T03": 1.65, "T04": 2.13,
  "T05d": 5.04, "T05e": 5.34, "T07": 4.06, "T08": 4.61, "T09": 5.18, "T10": 1.56, "T11": 1.88, "T12": 2.80,
  "T13": 4.88, "T14": 2.49, "T14b": 0.86, "T15": 11.15, "T16": 8.08, "T17": 8.36, "T18": 7.52, "T19": 8.27,
  "T20": 6.10, "T21": 6.21, "T22": 6.14, "T23": 7.66, "T24": 3.78, "T25": 4.80, "T26": 6.69, "T27": 6.99,
  "W01": 2.79, "W02": 4.80, "W03": 2.85, "W04": 3.10, "W05": 3.28, "W06": 2.21, "W07": 2.73, "W08": 2.37,
  "W09": 1.58, "W10": 2.41, "W11": 2.10, "W12": 2.43
};
let asked = null, found = null;                       // (asked again for the same line while she says it)
export function spoken(text) {
  if (text !== asked) {
    const names = named(text);
    asked = text;
    found = names && names.length <= 4 && names.every((n) => SECONDS[n] > 0) ? names : null;       // (the core plays four at once at most)
  }
  return found;
}
export function seconds(text) { const p = spoken(text); return p ? p.reduce((s, n) => s + SECONDS[n], GAP * (p.length - 1)) : 0; }

// Bagira's English lines are recorded too, and come with the core (its voice/bagira-english-voice.zip, en/<name>.opus). They go by the
// names of serbian-lines.mjs, which has their words. What has a title or a number in it is not recorded: the system's voice says that.
//   spoken(text)   the recordings to play for an English text, in order; null where it is not one of these
//   seconds(text)  how long they take, 0 for any other text
import { named, GAP } from "./serbian-lines.mjs";
export const SECONDS = {
  "A01": 3.12, "A02": 2.39, "A03": 3.38, "A04": 2.97, "A05": 3.55, "A06": 3.12, "A07": 4.02, "A08": 3.91,
  "B01": 6.07, "B02": 8.08, "B03": 6.28, "B04": 5.57, "B05": 7.62, "B06": 7.63, "B07": 6.65, "B08": 6.26,
  "B09": 8.47, "B10": 8.41, "B11": 8.06, "B12": 7.67, "B13": 7.12, "B14": 8.72, "B15": 7.76, "B16": 8.04,
  "B17": 9.14, "B18": 7.11, "B19": 8.49, "B20": 6.14, "B21": 8.54, "B22": 7.04, "B23": 7.66, "B24": 7.60,
  "B25": 7.69, "B26": 6.15, "B27": 11.11, "B28": 7.35, "B29": 7.24, "B30": 7.44, "B31": 5.09, "B32": 8.77,
  "B33": 7.81, "B34": 8.91, "B35": 6.90, "B36": 9.52, "B37": 9.35, "B38": 10.15, "B39": 7.81, "B40": 10.00,
  "B41": 9.12, "B42": 8.47, "B43": 8.79, "B44": 7.28, "B45": 9.73, "B46": 9.51, "B47": 10.97, "B48": 7.65,
  "B49": 9.21, "B50": 9.05, "B51": 9.00, "B52": 5.19, "B53": 8.21, "B54": 8.46, "B55": 8.75, "B56": 8.65,
  "B57": 9.41, "B58": 7.67, "B59": 9.15, "B60": 7.44, "B61": 5.49, "B62": 5.60, "B63": 10.05, "B64": 6.88,
  "B65": 7.16, "B66": 7.82, "B67": 10.38, "B68": 10.26, "B69": 11.40, "B70": 10.75, "BM01": 3.28, "BM02": 3.42,
  "BN01": 4.34, "BN02": 3.87, "BN03": 4.33, "BS01": 7.15, "BS04": 5.38, "BS05": 2.84, "BS06": 5.83, "BY01": 3.45,
  "BY02": 3.65, "BY03": 4.82, "D01": 2.71, "D02": 3.17, "D03": 2.97, "D04": 1.90, "F01": 2.58, "F02": 4.08,
  "F03": 4.50, "F04": 4.76, "F05": 3.64, "F06": 1.93, "F07": 6.71, "F08": 5.56, "F09": 5.31, "F10": 2.68,
  "F11": 4.67, "F12": 4.59, "F13": 4.87, "F14": 5.71, "F15": 3.60, "F16": 2.90, "F17": 3.45, "F18": 5.89,
  "F19": 3.80, "F20": 2.63, "F21": 3.77, "F22": 4.04, "F23": 5.00, "F24": 4.99, "F25": 3.71, "F26": 8.11,
  "F27": 3.92, "F28": 3.64, "F29": 4.52, "F30": 3.09, "G-herBust-01": 1.85, "G-herBust-02": 3.04, "G-herBust-03": 2.23, "G-herGreat-01": 2.10,
  "G-herGreat-02": 1.47, "G-herGreat-03": 2.40, "G-herGreat-04": 1.86, "G-herLead-01": 1.75, "G-herLead-02": 1.68, "G-herLow-01": 0.98, "G-herLow-02": 1.95, "G-herLow-03": 2.06,
  "G-herLow-04": 1.28, "G-herMiss-01": 1.51, "G-herMiss-02": 2.69, "G-herMiss-03": 1.36, "G-herNear-01": 2.20, "G-herNear-02": 3.09, "G-herWon-01": 2.22, "G-herWon-02": 1.61,
  "G-herWon-03": 2.60, "G-herWon-04": 1.80, "G-hoopAir-01": 2.64, "G-hoopAir-02": 2.62, "G-hoopAir-03": 1.68, "G-hoopChair-01": 2.99, "G-hoopChair-02": 2.32, "G-hoopChair-03": 2.60,
  "G-hoopClean-01": 2.66, "G-hoopClean-02": 1.95, "G-hoopClean-03": 1.69, "G-hoopHerClean-01": 2.22, "G-hoopHerClean-02": 1.39, "G-hoopHerClean-03": 1.87, "G-hoopHerIn-01": 0.77, "G-hoopHerIn-02": 2.19,
  "G-hoopHerIn-03": 1.03, "G-hoopHerMiss-01": 1.08, "G-hoopHerMiss-02": 0.91, "G-hoopHerMiss-03": 1.89, "G-hoopHerMiss-04": 1.35, "G-hoopHerWon-01": 2.23, "G-hoopHerWon-02": 2.64, "G-hoopHerWon-03": 2.19,
  "G-hoopIn-01": 2.04, "G-hoopIn-02": 2.92, "G-hoopIn-03": 2.02, "G-hoopLast-01": 2.72, "G-hoopLast-02": 2.62, "G-hoopMiss-01": 1.06, "G-hoopMiss-02": 2.77, "G-hoopMiss-03": 1.30,
  "G-hoopMiss-04": 1.70, "G-hoopRow-01": 1.89, "G-hoopRow-02": 1.85, "G-hoopShelf-01": 2.45, "G-hoopShelf-02": 2.94, "G-hoopShelf-03": 2.82, "G-hoopSlow-01": 2.84, "G-hoopSlow-02": 1.77,
  "G-hoopSpin-01": 2.59, "G-hoopSpin-02": 2.86, "G-hoopSpin-03": 3.14, "G-hoopStart-01": 2.26, "G-hoopStart-02": 2.80, "G-hoopStart-03": 2.60, "G-hoopStart-04": 2.19, "G-hoopWarm-01": 1.13,
  "G-hoopWarm-02": 0.95, "G-hoopWarm-03": 2.50, "G-hoopWarm-04": 2.48, "G-hoopWarm-05": 1.83, "G-hoopWarm-06": 1.70, "G-hoopWarm-07": 2.74, "G-hoopWarm-08": 3.41, "G-hoopWon-01": 1.75,
  "G-hoopWon-02": 2.40, "G-hoopWon-03": 2.33, "G-slow-01": 2.30, "G-slow-02": 2.11, "G-slow-03": 1.29, "G-start-01": 2.78, "G-start-02": 2.64, "G-start-03": 2.43,
  "G-start-04": 2.17, "G-youBust-01": 2.34, "G-youBust-02": 1.55, "G-youBust-03": 2.25, "G-youBust-04": 1.80, "G-youFair-01": 2.36, "G-youFair-02": 1.91, "G-youFair-03": 2.51,
  "G-youFair-04": 1.20, "G-youGood-01": 2.01, "G-youGood-02": 2.28, "G-youGood-03": 2.43, "G-youGood-04": 1.93, "G-youGreat-01": 1.55, "G-youGreat-02": 1.94, "G-youGreat-03": 1.40,
  "G-youGreat-04": 1.99, "G-youLead-01": 2.53, "G-youLead-02": 2.22, "G-youLow-01": 1.23, "G-youLow-02": 2.12, "G-youLow-03": 2.38, "G-youLow-04": 2.27, "G-youLow-05": 2.72,
  "G-youMiss-01": 1.45, "G-youMiss-02": 1.59, "G-youMiss-03": 2.88, "G-youMiss-04": 2.16, "G-youMiss-05": 1.34, "G-youMost-01": 3.45, "G-youMost-02": 2.23, "G-youNear-01": 2.87,
  "G-youNear-02": 2.44, "G-youWon-01": 2.25, "G-youWon-02": 2.72, "G-youWon-03": 1.68, "G-youWon-04": 2.42, "H01": 4.77, "H02": 4.92, "H03": 3.77,
  "HN01": 5.01, "HN02": 4.95, "HY01": 3.17, "HY02": 4.39, "K02": 7.99, "K04": 6.21, "K05": 8.38, "K07": 8.46,
  "K08": 6.34, "L-balloon-01": 3.18, "L-balloon-02": 3.71, "L-balloon-03": 3.12, "L-balloon-04": 3.38, "L-balloon-05": 2.90, "L-balloon-06": 3.20, "L-balloon-07": 3.24,
  "L-boat-01": 3.30, "L-boat-02": 3.60, "L-boat-03": 3.31, "L-boat-04": 3.44, "L-boat-05": 3.51, "L-boat-06": 3.28, "L-boat-07": 2.80, "L-book-01": 3.51,
  "L-book-02": 2.84, "L-book-03": 3.85, "L-book-04": 3.41, "L-book-05": 3.04, "L-book-06": 3.20, "L-book-07": 2.27, "L-cactus-01": 3.97, "L-cactus-02": 3.45,
  "L-cactus-03": 2.94, "L-cactus-04": 3.33, "L-cactus-05": 3.05, "L-cactus-06": 2.93, "L-cactus-07": 3.38, "L-cat-01": 3.86, "L-cat-02": 3.57, "L-cat-03": 3.40,
  "L-cat-04": 3.44, "L-cat-05": 3.40, "L-cat-06": 1.86, "L-cat-07": 2.88, "L-fish-01": 2.60, "L-fish-02": 3.20, "L-fish-03": 3.20, "L-fish-04": 2.52,
  "L-fish-05": 3.18, "L-fish-06": 3.32, "L-fish-07": 2.44, "L-fish-08": 3.15, "L-fish-09": 3.47, "L-flag-01": 3.10, "L-flag-02": 3.17, "L-flag-03": 2.94,
  "L-flag-04": 2.65, "L-flag-05": 3.83, "L-flag-06": 2.95, "L-flag-07": 2.87, "L-house-01": 3.51, "L-house-02": 2.77, "L-house-03": 2.88, "L-house-04": 3.24,
  "L-house-05": 2.65, "L-house-06": 3.16, "L-house-07": 3.08, "L-house-08": 3.54, "L-house-09": 2.58, "L-icecream-01": 3.35, "L-icecream-02": 3.02, "L-icecream-03": 2.98,
  "L-icecream-04": 2.82, "L-icecream-05": 3.22, "L-icecream-06": 2.77, "L-icecream-07": 2.89, "L-mug-01": 3.06, "L-mug-02": 4.04, "L-mug-03": 3.48, "L-mug-04": 2.94,
  "L-mug-05": 3.10, "L-mug-06": 3.72, "L-mug-07": 3.00, "L-mushroom-01": 2.83, "L-mushroom-02": 2.73, "L-mushroom-03": 2.98, "L-mushroom-04": 3.27, "L-mushroom-05": 3.38,
  "L-mushroom-06": 3.52, "L-rocket-01": 2.97, "L-rocket-02": 3.56, "L-rocket-03": 2.93, "L-rocket-04": 2.55, "L-rocket-05": 3.71, "L-rocket-06": 2.20, "L-rocket-07": 3.22,
  "L-rocket-08": 2.42, "L-snowman-01": 3.60, "L-snowman-02": 3.92, "L-snowman-03": 2.85, "L-snowman-04": 2.48, "L-snowman-05": 3.87, "L-snowman-06": 2.25, "L-snowman-07": 3.55,
  "L-snowman-08": 3.62, "L-snowman-09": 3.99, "L-sunrise-01": 3.17, "L-sunrise-02": 3.28, "L-sunrise-03": 3.42, "L-sunrise-04": 3.33, "L-sunrise-05": 3.15, "L-sunrise-06": 3.46,
  "L-whale-01": 3.04, "L-whale-02": 2.33, "L-whale-03": 3.19, "L-whale-04": 3.62, "L-whale-05": 2.91, "L-whale-06": 3.28, "L-whale-07": 3.45, "M01": 1.34,
  "M02": 1.83, "M03": 1.45, "M04": 0.72, "M05b": 2.41, "M06": 0.98, "M07": 1.09, "M08": 1.70, "M09": 1.81,
  "M10": 1.98, "M11": 1.80, "NU01": 6.04, "NU02": 4.42, "NU03": 5.50, "O01": 5.08, "O02": 3.19, "O03": 5.04,
  "P01": 2.84, "P02": 2.73, "P03": 2.50, "P04": 2.81, "Q01": 5.13, "Q02": 4.56, "Q03": 4.88, "Q04": 5.07,
  "R01": 5.67, "R02": 4.62, "R03": 5.44, "R04": 5.55, "RD01": 3.73, "RD02": 2.36, "RD03": 4.09, "RD04": 3.68,
  "RD05": 3.75, "RD06": 3.40, "RD07": 3.85, "RD08": 3.87, "RD09": 3.44, "RO01": 4.02, "RO02": 3.27, "RS01": 4.53,
  "RS02": 4.33, "S01": 5.67, "S02": 5.01, "S03": 6.63, "T01": 2.27, "T02": 2.05, "T03": 1.65, "T04": 2.20,
  "T05d": 4.83, "T05e": 5.01, "T07": 3.86, "T08": 4.43, "T09": 4.89, "T10": 1.51, "T11": 1.86, "T12": 2.78,
  "T13": 4.66, "T14": 2.41, "T14b": 0.86, "T15": 10.59, "T16": 7.64, "T17": 7.93, "T18": 7.09, "T19": 7.92,
  "T20": 5.76, "T21": 5.81, "T22": 5.66, "T23": 7.22, "T24": 3.69, "T25": 4.58, "T26": 6.28, "T27": 6.52,
  "W01": 2.47, "W02": 4.68, "W03": 2.73, "W04": 2.83, "W05": 3.22, "W06": 2.17, "W07": 2.65, "W08": 2.37,
  "W09": 1.43, "W10": 1.98, "W11": 2.02, "W12": 2.47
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

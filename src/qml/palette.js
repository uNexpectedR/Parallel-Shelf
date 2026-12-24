// Named muted book-cloth colours for the shelf spine view.
var SPINE_CLOTH = [
    { name: "oxblood",  color: "#6b272c" },
    { name: "navy",     color: "#243850" },
    { name: "forest",   color: "#2b4a38" },
    { name: "mustard",  color: "#c69f48" },
    { name: "slate",    color: "#4b5b66" },
    { name: "plum",     color: "#56354d" },
    { name: "tan",      color: "#c4ab84" },
    { name: "teal",     color: "#2f5d62" },
    { name: "charcoal", color: "#343739" },
    { name: "brick",    color: "#8c4132" }
]

var SPINE_INK_LIGHT = "#f6f1e6"
var SPINE_INK_DARK = "#1d1710"

function spineCloth() {
    var out = []
    for (var i = 0; i < SPINE_CLOTH.length; i++)
        out.push(SPINE_CLOTH[i].color)
    return out
}

function hexLuminance(hex) {
    var s = String(hex || "").trim()
    if (s.charAt(0) === "#") s = s.slice(1)
    if (s.length === 8) s = s.slice(2)
    if (s.length === 3)
        s = s.charAt(0) + s.charAt(0) + s.charAt(1) + s.charAt(1) + s.charAt(2) + s.charAt(2)
    if (s.length !== 6) return 0.1
    var r = parseInt(s.slice(0, 2), 16) / 255
    var g = parseInt(s.slice(2, 4), 16) / 255
    var b = parseInt(s.slice(4, 6), 16) / 255
    if (isNaN(r) || isNaN(g) || isNaN(b)) return 0.1
    function lin(v) {
        return v <= 0.03928 ? (v / 12.92) : Math.pow((v + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
}

function contrastRatio(a, b) {
    var la = hexLuminance(a)
    var lb = hexLuminance(b)
    var hi = Math.max(la, lb)
    var lo = Math.min(la, lb)
    return (hi + 0.05) / (lo + 0.05)
}

function contrastInk(hex) {
    return contrastRatio(hex, SPINE_INK_LIGHT) >= contrastRatio(hex, SPINE_INK_DARK)
        ? SPINE_INK_LIGHT
        : SPINE_INK_DARK
}

function spineGiltColor(hex) {
    return contrastInk(hex) === SPINE_INK_LIGHT ? "#d9ba74" : "#5a4326"
}

function tokens() {
    return {
        paper: "#f3eee4",
        paperDeep: "#e7dfd0",
        ink: "#1c2321",
        mute: "#5c675f",
        teal: "#6a838b",
        tealDeep: "#4f686f",
        line: "#d5cec0",
        white: "#fffcf7",
        wood: "#1c100a",
        woodBay: "#2a1810",
        woodPlank: "#4a2c18",
        woodLip: "#c49a62",
        cloth: ["#6a838b", "#8b6a62", "#6d7a56", "#7a6a83", "#8b7a4f"],
        spineCloth: spineCloth()
    }
}

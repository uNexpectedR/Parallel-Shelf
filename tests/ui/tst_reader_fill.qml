import QtQuick 2.15
import QtTest 1.2
import "../../src/qml"

// TextReader page fill: a paragraph that does not fit the room left on a page is
// split to fill it and carries on over the page; a heading never sits alone.
// Run with tests/run-ui.sh.
Item {
    id: bench
    width: 800
    height: 600

    Component { id: readerMaker; TextReader { width: 720; height: 420 } }

    TestCase {
        name: "ReaderFill"
        when: windowShown

        function words(n) {
            var out = []
            for (var i = 0; i < n; i++) out.push(["the", "bull", "came", "out", "into", "the", "ring", "slowly"][i % 8])
            return out.join(" ") + "."
        }

        // A paragraph taller than `room` but no taller than a page.
        function paraTallerThan(r, room) {
            var st = r.styleFor("p")
            var n = 10
            while (n < 4000) {
                var t = words(n)
                var h = r.measureTextHeight(t, st)
                if (h > room && h <= r.pageHeight) return t
                n += 4
            }
            fail("could not size a paragraph")
            return ""
        }

        function kinds(screen) {
            var out = []
            for (var i = 0; i < screen.items.length; i++) out.push(screen.items[i].kind)
            return out.join(",")
        }

        function test_heading_is_not_alone_on_its_page() {
            var r = createTemporaryObject(readerMaker, bench)
            var hst = r.styleFor("h2")
            var headSpace = r.measureTextHeight("chapter 16", hst) + hst.bottomMargin
            var text = paraTallerThan(r, r.pageHeight - headSpace)
            r.setBlocks([{ kind: "h2", text: "chapter 16" }, { kind: "p", text: text }], 0)
            tryVerify(function () { return r.screenCount > 0 }, 3000)
            compare(r.screenCount, 2)
            compare(kinds(r.screens[0]), "h2,p", "the paragraph starts under its heading")
            compare(r.screens[1].items[0].isContinuation, true, "and carries on over the page")
        }

        function test_paragraph_fills_the_rest_of_the_page() {
            var r = createTemporaryObject(readerMaker, bench)
            var st = r.styleFor("p")
            var first = words(40)
            var used = r.measureTextHeight(first, st) + st.bottomMargin
            var second = paraTallerThan(r, r.pageHeight - used)
            r.setBlocks([{ kind: "p", text: first }, { kind: "p", text: second }], 0)
            tryVerify(function () { return r.screenCount > 0 }, 3000)
            compare(kinds(r.screens[0]), "p,p", "the second paragraph starts on the first page")
            compare(r.screens[1].items[0].blockIndex, 1)
            compare(r.screens[1].items[0].isContinuation, true)
        }

        function test_heading_never_ends_a_page() {
            var r = createTemporaryObject(readerMaker, bench)
            var st = r.styleFor("p")
            var hst = r.styleFor("h2")
            var headNeed = hst.topMargin + r.measureTextHeight("chapter 17", hst) + hst.bottomMargin
            var line = words(2)
            var lineH = r.measureTextHeight(line, st) + st.bottomMargin
            // One-line paragraphs until the room left fits the heading but not two lines after it.
            var blocks = []
            var room = r.pageHeight
            while (room - lineH >= headNeed) {
                blocks.push({ kind: "p", text: line })
                room -= lineH
            }
            verify(room >= headNeed && room < headNeed + Math.ceil(st.pixelSize * st.lineHeight * 2), "set-up leaves room for the heading only")
            blocks.push({ kind: "h2", text: "chapter 17" })
            blocks.push({ kind: "p", text: words(60) })
            r.setBlocks(blocks, 0)
            tryVerify(function () { return r.screenCount > 0 }, 3000)
            var s0 = r.screens[0].items
            verify(s0[s0.length - 1].kind !== "h2", "the heading is not the last thing on a page")
            compare(r.screens[1].items[0].kind, "h2", "it starts the next page")
        }

        function test_rule_never_gets_its_own_page() {
            var r = createTemporaryObject(readerMaker, bench)
            var st = r.styleFor("p")
            var line = words(2)
            var lineH = r.measureTextHeight(line, st) + st.bottomMargin
            var hst = r.styleFor("hr")
            // A page that holds exactly ten one-line paragraphs, with less room left than a rule needs.
            r.height = r.verticalPad * 2 + lineH * 10 + 4
            verify(r.pageHeight - lineH * 10 < hst.topMargin + 12, "set-up leaves no room for the rule")
            var blocks = []
            for (var i = 0; i < 10; i++) blocks.push({ kind: "p", text: line })
            blocks.push({ kind: "hr", text: "" })
            r.setBlocks(blocks, 0)
            tryVerify(function () { return r.screenCount > 0 }, 3000)
            compare(r.screens[0].items.length, 10, "the ten paragraphs share one page")
            compare(r.screenCount, 1, "no page holding only a rule")
        }
    }
}

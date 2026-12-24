import QtQuick 2.15

// Reflowed text reader for EPUB books and PDF Text mode.
// The chapter scrolls as one column (trackpad, wheel, arrows); only the blocks
// near the screen are laid out. The text is still measured into page-sized
// screens: those give the page number, the saved position and Next/Prev, and
// keep the first visible block across font-size changes and window resizes.
Item {
    id: reader
    objectName: "textReader"
    clip: true

    property var pal: ({ paper: "#f3eee4", white: "#fffcf7", line: "#d5cec0", ink: "#1c2321",
                         mute: "#5c675f", teal: "#6a838b", tealDeep: "#4f686f", paperDeep: "#e7dfd0" })
    property var blocks: []
    property int fontSize: 17
    property bool hasPrevChapter: false
    property bool hasNextChapter: false

    property var screens: []
    property int screenIndex: 0
    readonly property int screenCount: screens.length
    readonly property var currentScreen: (screenIndex >= 0 && screenIndex < screens.length)
                                         ? screens[screenIndex] : null
    readonly property var currentItems: currentScreen ? currentScreen.items : []
    readonly property int currentBlockIndex: currentScreen ? currentScreen.firstBlock : _pendingBlock
    readonly property int currentBlockPart: currentScreen ? currentScreen.firstPart : _pendingPart

    readonly property int horizontalPad: Math.max(24, Math.min(56, Math.round(width * 0.06)))
    readonly property int verticalPad: 18
    // Comfortable ~65-75 character line length centered inside generous margins.
    readonly property int columnWidth: Math.max(200, Math.min(Math.max(200, width - horizontalPad * 2),
                                                              Math.round(fontSize * 34)))
    readonly property int pageHeight: Math.max(80, height - verticalPad * 2)

    property int layoutWidth: Math.round(width)
    readonly property bool layoutReady: _layoutReady
    readonly property bool restoring: _restoreActive

    property int _pendingBlock: 0
    property int _pendingPart: 0
    property int _pendingScreen: -1
    property int _pendingWidth: 0
    property bool _pendingEnd: false
    property bool _restoreActive: false
    property bool _emitAfterRestore: false
    property int _lastLayoutWidth: 0
    property bool _suppressPositionEmit: false
    property bool _layoutReady: false

    // Scrolling: one wheel notch is three lines; pushing on past the end of a
    // chapter (not a fling running out) opens the next one, past the top the one before.
    readonly property int wheelStep: Math.round(Math.max(12, Number(reader.fontSize) || 17) * 1.52 * 3)
    readonly property int chapterPull: 240
    property alias scrollView: textScroll
    property bool _fromScroll: false
    property real _edgePush: 0
    property bool _chapterLock: false

    signal positionChanged(int blockIndex, int screenIndex, int screenCount, int blockPart)
    signal requestNextChapter()
    signal requestPrevChapter()

    Timer {
        id: restoreTimer
        interval: 50
        repeat: false
        onTriggered: reader._finishRestore(true)
    }

    function _finishRestore(emitNow) {
        restoreTimer.stop()
        if (!reader._restoreActive)
            return
        reader._restoreActive = false
        reader._pendingScreen = -1
        reader._pendingWidth = 0
        var shouldEmit = emitNow && reader._emitAfterRestore
        reader._emitAfterRestore = false
        if (shouldEmit && reader.screens.length > 0 && reader._layoutReady) {
            reader._pendingBlock = reader.currentBlockIndex
            reader._pendingPart = reader.currentBlockPart
            reader.positionChanged(reader.currentBlockIndex, reader.screenIndex, reader.screens.length, reader.currentBlockPart)
        }
    }

    function styleFor(kind) {
        var fs = Math.max(12, Math.min(28, Number(reader.fontSize) || 17))
        if (kind === "h1") {
            return {
                pixelSize: Math.round(fs * 1.55),
                bold: true,
                italic: false,
                lineHeight: 1.25,
                topMargin: Math.round(fs * 0.65),
                bottomMargin: Math.round(fs * 0.85),
                leftIndent: 0,
                isQuote: false,
                isList: false,
                isHr: false
            }
        }
        if (kind === "h2") {
            return {
                pixelSize: Math.round(fs * 1.32),
                bold: true,
                italic: false,
                lineHeight: 1.28,
                topMargin: Math.round(fs * 0.55),
                bottomMargin: Math.round(fs * 0.72),
                leftIndent: 0,
                isQuote: false,
                isList: false,
                isHr: false
            }
        }
        if (kind === "h3") {
            return {
                pixelSize: Math.round(fs * 1.15),
                bold: true,
                italic: false,
                lineHeight: 1.32,
                topMargin: Math.round(fs * 0.45),
                bottomMargin: Math.round(fs * 0.58),
                leftIndent: 0,
                isQuote: false,
                isList: false,
                isHr: false
            }
        }
        if (kind === "quote") {
            return {
                pixelSize: Math.max(12, fs - 1),
                bold: false,
                italic: true,
                lineHeight: 1.48,
                topMargin: Math.round(fs * 0.25),
                bottomMargin: Math.round(fs * 0.75),
                leftIndent: 20,
                isQuote: true,
                isList: false,
                isHr: false
            }
        }
        if (kind === "li") {
            return {
                pixelSize: fs,
                bold: false,
                italic: false,
                lineHeight: 1.48,
                topMargin: 0,
                bottomMargin: Math.round(fs * 0.45),
                leftIndent: 20,
                isQuote: false,
                isList: true,
                isHr: false
            }
        }
        if (kind === "hr") {
            return {
                pixelSize: fs,
                bold: false,
                italic: false,
                lineHeight: 1.0,
                topMargin: Math.round(fs * 0.5),
                bottomMargin: Math.round(fs * 0.5),
                leftIndent: 0,
                isQuote: false,
                isList: false,
                isHr: true
            }
        }
        return {
            pixelSize: fs,
            bold: false,
            italic: false,
            lineHeight: 1.52,
            topMargin: 0,
            bottomMargin: Math.round(fs * 0.72),
            leftIndent: 0,
            isQuote: false,
            isList: false,
            isHr: false
        }
    }

    function measureTextHeight(styledText, st) {
        if (st.isHr) return 12
        var w = Math.max(120, reader.columnWidth - st.leftIndent)
        measurer.width = w
        measurer.font.pixelSize = st.pixelSize
        measurer.font.bold = st.bold
        measurer.font.italic = st.italic
        measurer.lineHeight = st.lineHeight
        measurer.text = String(styledText || "")
        return Math.max(st.pixelSize, Math.ceil(measurer.contentHeight))
    }

    // Collect safe break offsets (spaces outside <...> tags) along with active <b>/<i> state.
    function breakPointsOf(styled) {
        var s = String(styled || "")
        var pts = []
        var stack = []
        var i = 0
        var n = s.length
        while (i < n) {
            var ch = s.charAt(i)
            if (ch === "<") {
                var gt = s.indexOf(">", i + 1)
                if (gt > i) {
                    var tag = s.substring(i + 1, gt).toLowerCase()
                    if (tag === "b") stack.push("b")
                    else if (tag === "i") stack.push("i")
                    else if (tag === "/b" || tag === "/i") {
                        var want = tag.charAt(1)
                        var k
                        for (k = stack.length - 1; k >= 0; k--) {
                            if (stack[k] === want) {
                                stack.splice(k, 1)
                                break
                            }
                        }
                    }
                    i = gt + 1
                    continue
                }
            }
            if (ch === " ") {
                pts.push({ pos: i, stack: stack.slice(0) })
            }
            i++
        }
        return pts
    }

    function closeTags(stack) {
        var out = ""
        var i
        for (i = stack.length - 1; i >= 0; i--) out += "</" + stack[i] + ">"
        return out
    }

    function openTags(stack) {
        var out = ""
        var i
        for (i = 0; i < stack.length; i++) out += "<" + stack[i] + ">"
        return out
    }

    // Split a styled block into slices: the first fits within firstHeight (what
    // is left of the page), the others within maxHeight (a whole page).
    function splitBlockToFit(blockIndex, kind, styledText, st, maxHeight, firstHeight) {
        var out = []
        var rest = String(styledText || "")
        var first = true
        var guard = 0
        while (rest.length > 0 && guard++ < 200) {
            var limit = first ? firstHeight : maxHeight
            var h = measureTextHeight(rest, st)
            if (h <= limit) {
                out.push({
                    blockIndex: blockIndex,
                    kind: kind,
                    text: rest,
                    height: h,
                    isContinuation: !first
                })
                break
            }
            var pts = breakPointsOf(rest)
            if (!pts.length) {
                out.push({
                    blockIndex: blockIndex,
                    kind: kind,
                    text: rest,
                    height: h,
                    isContinuation: !first
                })
                break
            }
            var lo = 0
            var hi = pts.length - 1
            var best = -1
            var bestH = h
            while (lo <= hi) {
                var mid = Math.floor((lo + hi) / 2)
                var cand = rest.substring(0, pts[mid].pos) + closeTags(pts[mid].stack)
                var ch = measureTextHeight(cand, st)
                if (ch <= limit) {
                    best = mid
                    bestH = ch
                    lo = mid + 1
                } else {
                    hi = mid - 1
                }
            }
            if (best < 0) {
                best = 0
                var forced = rest.substring(0, pts[0].pos) + closeTags(pts[0].stack)
                bestH = measureTextHeight(forced, st)
            }
            var cut = pts[best]
            var head = rest.substring(0, cut.pos) + closeTags(cut.stack)
            out.push({
                blockIndex: blockIndex,
                kind: kind,
                text: head,
                height: bestH,
                isContinuation: !first
            })
            var tailStart = cut.pos + 1
            while (tailStart < rest.length && rest.charAt(tailStart) === " ")
                tailStart++
            rest = openTags(cut.stack) + rest.substring(tailStart)
            first = false
        }
        return out
    }

    function screenForBlock(list, blockIdx, part) {
        if (!list || !list.length) return 0
        var target = Math.max(0, Math.floor(Number(blockIdx) || 0))
        var wantPart = Math.max(0, Math.floor(Number(part) || 0))
        var i
        if (wantPart > 0) {
            var bestPartIdx = -1
            var bestPartVal = -1
            for (i = 0; i < list.length; i++) {
                if (list[i].firstBlock === target) {
                    var fp = list[i].firstPart || 0
                    if (fp === wantPart)
                        return i
                    if (fp <= wantPart && fp >= bestPartVal) {
                        bestPartVal = fp
                        bestPartIdx = i
                    }
                }
            }
            if (bestPartIdx >= 0)
                return bestPartIdx
        }
        var best = 0
        for (i = 0; i < list.length; i++) {
            if (list[i].firstBlock <= target && target <= list[i].lastBlock)
                return i
            if (list[i].firstBlock <= target)
                best = i
        }
        return best
    }

    // Splits `list` (text blocks) into screens that fit this reader's page
    // at the current width, height and font size. Used for the chapter on
    // screen and, through countScreens, to number pages across a whole book.
    function buildScreens(list) {
        var maxH = reader.pageHeight
        var built = []
        var curItems = []
        var curH = 0

        function pushScreen() {
            if (!curItems.length) return
            built.push({
                items: curItems,
                firstBlock: curItems[0].blockIndex,
                firstPart: curItems[0].part,
                lastBlock: curItems[curItems.length - 1].blockIndex
            })
            curItems = []
            curH = 0
        }

        // Starts a new page. Headings at the foot of this one go along with
        // the text they belong to.
        function breakPage() {
            var heads = []
            while (curItems.length > 1 && curItems[curItems.length - 1].bold)
                heads.unshift(curItems.pop())
            pushScreen()
            heads.forEach(function (head) {
                if (!curItems.length) head.topMargin = 0
                curItems.push(head)
                curH += head.topMargin + head.height + head.bottomMargin
            })
        }

        function roomFor(st) {
            return maxH - curH - (curItems.length ? st.topMargin : 0)
        }

        var i
        for (i = 0; i < list.length; i++) {
            var b = list[i]
            if (!b) continue
            var kind = String(b.kind || "p")
            var text = String(b.text || "")
            if (kind !== "hr" && !text.length) continue
            var st = styleFor(kind)
            var slices
            if (st.isHr) {
                // A divider that does not fit at the foot of a page is left
                // out: the page turn already separates, and a page that
                // starts with a rule (at a chapter's end, only a rule) reads
                // as blank. An empty page always has room for it.
                if (roomFor(st) < 12) continue
                slices = [{ blockIndex: i, kind: "hr", text: "", height: 12, isContinuation: false }]
            } else {
                var h = measureTextHeight(text, st)
                var firstH = roomFor(st)
                if (h > firstH && curItems.length) {
                    // Start here if two lines fit and two are left for the
                    // next page; a heading is never cut in two.
                    var two = measureTextHeight("x<br>x", st)
                    firstH = Math.min(firstH, h - two + 1)
                    if (st.bold || firstH < two) {
                        breakPage()
                        firstH = roomFor(st)
                        if (h > firstH && firstH < two) firstH = maxH
                    }
                }
                if (h > firstH)
                    slices = splitBlockToFit(i, kind, text, st, maxH, firstH)
                else
                    slices = [{ blockIndex: i, kind: kind, text: text, height: h, isContinuation: false }]
            }
            var j
            var sliceTop = 0
            for (j = 0; j < slices.length; j++) {
                var sl = slices[j]
                var slTop = sliceTop
                sliceTop += Number(sl.height) || 0
                var topM = (curItems.length === 0 || sl.isContinuation) ? 0 : st.topMargin
                var botM = st.bottomMargin
                var need = topM + sl.height
                if (curItems.length > 0 && curH + need > maxH) {
                    pushScreen()
                    topM = 0
                    need = sl.height
                }
                curItems.push({
                    blockIndex: sl.blockIndex,
                    part: j,
                    offset: slTop,
                    kind: sl.kind,
                    text: sl.text,
                    height: sl.height,
                    isContinuation: sl.isContinuation,
                    topMargin: topM,
                    bottomMargin: botM,
                    pixelSize: st.pixelSize,
                    bold: st.bold,
                    italic: st.italic,
                    lineHeight: st.lineHeight,
                    leftIndent: st.leftIndent,
                    isQuote: st.isQuote,
                    isList: st.isList,
                    isHr: st.isHr
                })
                curH += need + botM
            }
        }
        pushScreen()
        return built
    }

    // How many screens `list` fills at the current layout; -1 before layout.
    function countScreens(list) {
        if (reader.width < 40 || reader.height < 40) return -1
        return reader.buildScreens(list || []).length
    }

    function repaginate(keepBlock, goToEnd, keepPart, keepScreen, keepWidth, suppressEmit) {
        var list = reader.blocks || []
        if (!list.length) {
            restoreTimer.stop()
            reader._restoreActive = false
            reader._emitAfterRestore = false
            reader._layoutReady = false
            reader._pendingScreen = -1
            reader._pendingWidth = 0
            reader._lastLayoutWidth = 0
            reader._suppressPositionEmit = true
            reader.screens = []
            reader.screenIndex = 0
            reader._suppressPositionEmit = false
            return
        }
        if (reader.width < 40 || reader.height < 40) {
            if (keepBlock !== undefined && keepBlock !== null)
                reader._pendingBlock = Math.max(0, Math.floor(Number(keepBlock) || 0))
            if (keepPart !== undefined && keepPart !== null)
                reader._pendingPart = Math.max(0, Math.floor(Number(keepPart) || 0))
            if (keepScreen !== undefined && keepScreen !== null && Number(keepScreen) >= 0)
                reader._pendingScreen = Math.floor(Number(keepScreen))
            if (keepWidth !== undefined && keepWidth !== null && Number(keepWidth) > 0)
                reader._pendingWidth = Math.round(Number(keepWidth))
            if (goToEnd !== undefined)
                reader._pendingEnd = !!goToEnd
            return
        }

        var anchor = (keepBlock !== undefined && keepBlock !== null)
                     ? Math.max(0, Math.floor(Number(keepBlock) || 0))
                     : reader.currentBlockIndex
        var anchorPart = (keepPart !== undefined && keepPart !== null)
                         ? Math.max(0, Math.floor(Number(keepPart) || 0))
                         : (keepBlock !== undefined && keepBlock !== null ? 0 : reader.currentBlockPart)
        var anchorScreen = (keepScreen !== undefined && keepScreen !== null && Number(keepScreen) >= 0)
                           ? Math.floor(Number(keepScreen)) : -1
        var anchorWidth = (keepWidth !== undefined && keepWidth !== null && Number(keepWidth) > 0)
                          ? Math.round(Number(keepWidth)) : 0
        var wantEnd = goToEnd !== undefined ? !!goToEnd : reader._pendingEnd
        if (!suppressEmit) {
            reader._pendingEnd = false
            reader._pendingBlock = anchor
            reader._pendingPart = anchorPart
            reader._pendingScreen = -1
            reader._pendingWidth = 0
        }

        var built = reader.buildScreens(list)

        var curLayoutW = Math.round(reader.layoutWidth)
        var nextIdx
        if (wantEnd) {
            nextIdx = Math.max(0, built.length - 1)
        } else if (anchorScreen >= 0 && anchorWidth > 0 && curLayoutW === anchorWidth) {
            nextIdx = Math.max(0, Math.min(built.length - 1, anchorScreen))
        } else {
            nextIdx = screenForBlock(built, anchor, anchorPart)
        }

        reader._layoutReady = true
        reader._lastLayoutWidth = curLayoutW
        reader._suppressPositionEmit = true
        reader.screens = built
        reader.screenIndex = nextIdx
        reader._suppressPositionEmit = false
        if (suppressEmit) {
            restoreTimer.restart()
            return
        }
        reader._pendingBlock = reader.currentBlockIndex
        reader._pendingPart = reader.currentBlockPart
        if (built.length > 0)
            reader.positionChanged(reader.currentBlockIndex, reader.screenIndex, built.length, reader.currentBlockPart)
    }

    function setBlocks(newBlocks, targetBlock, goToEnd, targetPart, targetScreen, targetWidth) {
        restoreTimer.stop()
        var list = newBlocks || []
        reader._pendingBlock = Math.max(0, Math.floor(Number(targetBlock) || 0))
        reader._pendingPart = Math.max(0, Math.floor(Number(targetPart) || 0))
        reader._pendingEnd = !!goToEnd
        reader._pendingScreen = (targetScreen !== undefined && targetScreen !== null && Number(targetScreen) >= 0)
                                ? Math.floor(Number(targetScreen)) : -1
        reader._pendingWidth = (targetWidth !== undefined && targetWidth !== null && Number(targetWidth) > 0)
                               ? Math.round(Number(targetWidth)) : 0
        reader._restoreActive = list.length > 0
        reader._emitAfterRestore = list.length > 0
        reader.blocks = list
        if (!list.length) {
            reader.repaginate(0, false, 0, -1, 0, true)
            return
        }
        reader.repaginate(reader._pendingBlock, reader._pendingEnd, reader._pendingPart,
                          reader._pendingScreen, reader._pendingWidth, true)
    }

    function goToScreen(index) {
        if (!reader.screens.length) return false
        reader._finishRestore(false)
        var target = Math.max(0, Math.min(reader.screens.length - 1, Math.floor(Number(index) || 0)))
        if (target === reader.screenIndex) return false
        reader.screenIndex = target
        return true
    }

    function canPrev() {
        return reader.screenIndex > 0 || reader.hasPrevChapter
    }

    function canNext() {
        return (reader.screens.length > 0 && reader.screenIndex < reader.screens.length - 1)
               || reader.hasNextChapter
    }

    function nextScreen() {
        if (!reader.screens.length) return false
        reader._finishRestore(false)
        if (reader.screenIndex < reader.screens.length - 1) {
            reader.screenIndex = reader.screenIndex + 1
            return true
        }
        if (reader.hasNextChapter) {
            reader.requestNextChapter()
            return true
        }
        return false
    }

    function prevScreen() {
        if (!reader.screens.length) return false
        reader._finishRestore(false)
        if (reader.screenIndex > 0) {
            reader.screenIndex = reader.screenIndex - 1
            return true
        }
        if (reader.hasPrevChapter) {
            reader.requestPrevChapter()
            return true
        }
        return false
    }

    function firstScreen() {
        if (!reader.screens.length) return false
        reader._finishRestore(false)
        if (reader.screenIndex === 0) return false
        reader.screenIndex = 0
        return true
    }

    function lastScreen() {
        if (!reader.screens.length) return false
        reader._finishRestore(false)
        var last = reader.screens.length - 1
        if (reader.screenIndex === last) return false
        reader.screenIndex = last
        return true
    }

    // --- scrolling -------------------------------------------------------
    function minY() {
        return textScroll.originY
    }

    function maxY() {
        return Math.max(textScroll.originY, textScroll.originY + textScroll.contentHeight - textScroll.height)
    }

    // The last screen that starts at or before this spot of the chapter.
    function _screenAt(block, off) {
        var list = reader.screens || []
        var best = 0
        var i
        for (i = 0; i < list.length; i++) {
            var first = list[i].items && list[i].items.length ? list[i].items[0] : null
            var sb = list[i].firstBlock
            var so = first ? (Number(first.offset) || 0) : 0
            if (sb < block || (sb === block && so <= off + 4))
                best = i
            else
                break
        }
        return best
    }

    // After the reader scrolled: the screen at the top becomes the current one.
    function _noteScroll() {
        if (!reader.screens.length)
            return
        var idx
        if (textScroll.contentY >= reader.maxY() - 2 && textScroll.contentY > reader.minY() + 2) {
            idx = reader.screens.length - 1
        } else {
            var y = textScroll.contentY + 2
            var it = textScroll.itemAt(textScroll.width / 2, y)
            if (!it || it.index === undefined) {
                if (y > 0) return
                idx = 0
            } else {
                var off = Math.max(0, y - it.y - (Number(it.topGap) || 0))
                idx = reader._screenAt(it.index, off)
            }
        }
        if (idx === reader.screenIndex)
            return
        reader._finishRestore(false)
        reader._fromScroll = true
        reader.screenIndex = idx
        reader._fromScroll = false
    }

    // Put the start of the current screen at the top.
    function _syncView() {
        if (!reader.screens.length || reader.screenIndex < 0 || reader.screenIndex >= reader.screens.length)
            return
        if (reader.screenIndex === 0) {
            textScroll.contentY = reader.minY()
            return
        }
        var s = reader.screens[reader.screenIndex]
        var first = s.items && s.items.length ? s.items[0] : null
        var off = first ? (Number(first.offset) || 0) : 0
        textScroll.positionViewAtIndex(s.firstBlock, ListView.Beginning)
        var item = textScroll.itemAtIndex(s.firstBlock)
        if (!item)
            return
        var y = item.y + (off > 0 ? (Number(item.topGap) || 0) + off : 0)
        textScroll.contentY = Math.max(reader.minY(), Math.min(reader.maxY(), y))
    }

    // Scrolls by dy pixels (down is positive). False when already at that end.
    function scrollBy(dy) {
        if (!reader.screens.length || !dy)
            return false
        var before = textScroll.contentY
        var target = Math.max(reader.minY(), Math.min(reader.maxY(), before + dy))
        if (Math.abs(target - before) < 0.5)
            return false
        reader._finishRestore(false)
        textScroll.contentY = target
        reader._noteScroll()
        return true
    }

    function wheelScroll(wheel) {
        if (!reader.screens.length)
            return
        var py = wheel.pixelDelta ? wheel.pixelDelta.y : 0
        var ay = wheel.angleDelta ? wheel.angleDelta.y : 0
        var dy = py !== 0 ? -py : -(ay / 120) * reader.wheelStep
        if (!dy)
            return
        var momentum = wheel.phase !== undefined && wheel.phase === Qt.ScrollMomentum
        if (reader.scrollBy(dy)) {
            reader._edgePush = 0
            return
        }
        if (momentum)
            return
        // At the end (or top) of the chapter and still pushing.
        if ((dy > 0 && reader._edgePush < 0) || (dy < 0 && reader._edgePush > 0))
            reader._edgePush = 0
        reader._edgePush += dy
        edgeIdle.restart()
        if (reader._chapterLock)
            return
        if (reader._edgePush >= reader.chapterPull && reader.hasNextChapter) {
            reader._edgePush = 0
            reader._chapterLock = true
            reader.requestNextChapter()
        } else if (reader._edgePush <= -reader.chapterPull && reader.hasPrevChapter) {
            reader._edgePush = 0
            reader._chapterLock = true
            reader.requestPrevChapter()
        }
    }

    Timer {
        id: edgeIdle
        interval: 450
        repeat: false
        onTriggered: {
            reader._edgePush = 0
            reader._chapterLock = false
        }
    }

    onScreensChanged: Qt.callLater(reader._syncView)

    onScreenIndexChanged: {
        if (!reader._fromScroll)
            Qt.callLater(reader._syncView)
        if (!reader._suppressPositionEmit && reader.screens.length > 0) {
            reader._pendingBlock = reader.currentBlockIndex
            reader._pendingPart = reader.currentBlockPart
            reader.positionChanged(reader.currentBlockIndex, reader.screenIndex, reader.screens.length, reader.currentBlockPart)
        }
    }

    onFontSizeChanged: {
        reader._finishRestore(false)
        if (reader.blocks && reader.blocks.length)
            reader.repaginate(reader.currentBlockIndex, false, reader.currentBlockPart)
    }

    onWidthChanged: {
        if (reader.blocks && reader.blocks.length) {
            if (reader._restoreActive)
                reader.repaginate(reader._pendingBlock, reader._pendingEnd, reader._pendingPart,
                                  reader._pendingScreen, reader._pendingWidth, true)
            else
                reader.repaginate(reader.currentBlockIndex, reader._pendingEnd, reader.currentBlockPart)
        }
    }

    onHeightChanged: {
        if (reader.blocks && reader.blocks.length) {
            if (reader._restoreActive)
                reader.repaginate(reader._pendingBlock, reader._pendingEnd, reader._pendingPart,
                                  reader._pendingScreen, reader._pendingWidth, true)
            else
                reader.repaginate(reader.currentBlockIndex, reader._pendingEnd, reader.currentBlockPart)
        }
    }

    onLayoutWidthChanged: {
        if (reader._restoreActive && reader.blocks && reader.blocks.length
                && Math.round(reader.layoutWidth) !== reader._lastLayoutWidth) {
            reader.repaginate(reader._pendingBlock, reader._pendingEnd, reader._pendingPart,
                              reader._pendingScreen, reader._pendingWidth, true)
        }
    }

    // Hidden measurement probe using the exact StyledText layout engine.
    Text {
        id: measurer
        visible: false
        width: reader.columnWidth
        wrapMode: Text.WordWrap
        textFormat: Text.StyledText
        font.family: "Georgia"
        font.pixelSize: reader.fontSize
        lineHeight: 1.52
        lineHeightMode: Text.ProportionalHeight
    }

    Rectangle {
        anchors.fill: parent
        color: reader.pal ? reader.pal.white : "#fffcf7"
    }

    ListView {
        id: textScroll
        objectName: "textScroll"
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: reader.columnWidth
        clip: true
        model: reader.blocks
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        cacheBuffer: Math.max(200, Math.round(height))
        reuseItems: false
        onMovementEnded: reader._noteScroll()

        header: Item {
            width: textScroll.width
            height: reader.verticalPad
        }

        footer: Item {
            id: chapterEnd
            objectName: "textChapterEnd"
            width: textScroll.width
            height: reader.verticalPad + (reader.hasNextChapter ? 72 : 8)

            ShelfButton {
                id: nextChapterButton
                objectName: "textNextChapter"
                visible: reader.hasNextChapter && !!reader.pal
                anchors.horizontalCenter: parent.horizontalCenter
                y: 16
                pal: reader.pal
                text: "Next chapter \u203a"
                onClicked: reader.requestNextChapter()
            }
        }

        delegate: Item {
            id: blockWrap
            required property int index
            required property var modelData
            readonly property string kind: modelData ? String(modelData.kind || "p") : "p"
            readonly property string body: modelData ? String(modelData.text || "") : ""
            readonly property bool shown: kind === "hr" || body.length > 0
            readonly property var st: reader.styleFor(kind)
            readonly property int topGap: index === 0 ? 0 : (st.topMargin || 0)
            width: textScroll.width
            height: shown ? topGap + (st.isHr ? 12 : blockText.implicitHeight) + (st.bottomMargin || 0) : 0
            visible: shown

            // Horizontal rule
            Rectangle {
                visible: !!blockWrap.st.isHr
                anchors.horizontalCenter: parent.horizontalCenter
                y: blockWrap.topGap + 5
                width: Math.round(parent.width * 0.36)
                height: 1
                color: reader.pal ? reader.pal.line : "#d5cec0"
            }

            // Quote left bar
            Rectangle {
                visible: !!blockWrap.st.isQuote
                x: 6
                y: blockWrap.topGap + 2
                width: 3
                height: Math.max(0, blockText.implicitHeight - 4)
                radius: 1
                color: reader.pal ? reader.pal.line : "#d5cec0"
            }

            // List bullet
            Text {
                visible: !!blockWrap.st.isList
                x: 4
                y: blockWrap.topGap
                text: "\u2022"
                textFormat: Text.PlainText
                color: reader.pal ? reader.pal.mute : "#5c675f"
                font.family: "Georgia"
                font.pixelSize: blockWrap.st.pixelSize || reader.fontSize
            }

            // Block body (strictly Text.StyledText with core-sanitized <b>/<i> only)
            Text {
                id: blockText
                objectName: "textBlock"
                visible: !blockWrap.st.isHr
                x: blockWrap.st.leftIndent || 0
                y: blockWrap.topGap
                width: Math.max(40, parent.width - x)
                wrapMode: Text.WordWrap
                textFormat: Text.StyledText
                color: blockWrap.st.isQuote
                       ? (reader.pal ? reader.pal.mute : "#5c675f")
                       : (reader.pal ? reader.pal.ink : "#1c2321")
                font.family: "Georgia"
                font.pixelSize: blockWrap.st.pixelSize || reader.fontSize
                font.bold: !!blockWrap.st.bold
                font.italic: !!blockWrap.st.italic
                lineHeight: blockWrap.st.lineHeight || 1.52
                lineHeightMode: Text.ProportionalHeight
                text: blockWrap.st.isHr ? "" : blockWrap.body
            }
        }
    }
}

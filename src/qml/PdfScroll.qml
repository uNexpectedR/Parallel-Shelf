import QtQuick 2.15

// A PDF shown like a document: every page one under the other, scrolled with
// the trackpad or wheel like any page. parallel_shelf_core draws a page when
// it comes near the screen (host.requestReaderPage), one at a time and the
// page nearest the reader first, so the next pages are ready before you reach
// them and pages scrolled or skipped past are not drawn. Pages far behind are
// let go (host.releaseSandboxImageUrl) to keep memory small.
//
// Zoom 1 fits the page to the width of the reader (at most 1100 px wide).
ListView {
    id: list
    objectName: "pdfScroll"

    // Main.qml: requestReaderPage(index, widthPx, done) and
    // releaseSandboxImageUrl(url). done gets { ok, source, reason }.
    property var host: null
    property int pageCount: 0
    property real zoom: 1
    // False while the book is still being saved somewhere core can read it.
    property bool sourceReady: true
    property int currentPage: 0
    // Height / width of a page, from the first page drawn (US Letter until then).
    property real pageAspect: 1.294
    property bool aspectKnown: false
    // One page drawn at a time, as in the one-page view (Main.pageDrawing).
    property int maxInFlight: 1
    // Drawn pages kept when they are off screen (scrolling back is instant).
    property int keepPages: 8
    property int pagesDrawn: 0

    signal pageShown(int index)
    signal firstPageDrawn()
    signal sourceUpdated()

    readonly property real fitWidth: Math.max(160, Math.min(width - 24, 1100))
    readonly property real pageWidth: Math.round(fitWidth * Math.max(0.4, zoom))
    readonly property real pageHeight: Math.max(40, Math.round(pageWidth * pageAspect))
    readonly property real stride: pageHeight + spacing
    readonly property real screenScale: {
        var screens = Qt.application && Qt.application.screens
        var r = screens && screens.length ? Number(screens[0].devicePixelRatio) : 2
        return r > 0 ? r : 2
    }
    // Width core draws at: sharp on Retina, in steps of 200 px so a small zoom
    // change does not draw every page again.
    readonly property int renderPx: Math.max(600, Math.min(1800, Math.ceil(pageWidth * screenScale / 200) * 200))

    clip: true
    model: pageCount
    spacing: 14
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: Math.max(width, pageWidth + 24)
    flickableDirection: contentWidth > width + 1 ? Flickable.HorizontalAndVerticalFlick : Flickable.VerticalFlick
    // At least the next page is built (and drawn) before it scrolls in.
    cacheBuffer: Math.max(0, Math.round(Math.max(height, pageHeight + spacing) * 1.2))
    reuseItems: false
    focus: false

    // Plain JS state: safe to read from callbacks that arrive after a page,
    // or the whole list, has been destroyed.
    property var _life: ({ dead: false })
    property var _queue: []
    property int _inFlight: 0
    property var _held: ({})
    property var _heldOrder: []
    property var _live: ({})
    property real _lastStride: 0
    property bool _settingPage: false

    function heldUrl(index, px) {
        var h = list._held[index]
        return (h && h.url && h.px >= px) ? h.url : ""
    }

    function release(url) {
        if (!url || !list.host || typeof list.host.releaseSandboxImageUrl !== "function")
            return
        try { list.host.releaseSandboxImageUrl(url) } catch (e) {}
    }

    // The list owns one reference per page it keeps.
    function hold(index, url, px) {
        var old = list._held[index]
        var next = {}
        var k
        for (k in list._held) next[k] = list._held[k]
        next[index] = { url: url, px: px }
        list._held = next
        var order = []
        var i
        for (i = 0; i < list._heldOrder.length; i++) {
            if (list._heldOrder[i] !== index) order.push(list._heldOrder[i])
        }
        order.push(index)
        list._heldOrder = order
        if (old && old.url)
            list.release(old.url)
        list.trim()
    }

    // Let go of pages that are not on screen, farthest from the reader first.
    function trim() {
        var order = list._heldOrder
        if (order.length <= list.keepPages)
            return
        var spare = []
        var i
        for (i = 0; i < order.length; i++) {
            if (!(list._live[order[i]] > 0)) spare.push(order[i])
        }
        spare.sort(function (a, b) {
            return Math.abs(b - list.currentPage) - Math.abs(a - list.currentPage)
        })
        var drop = {}
        var extra = order.length - list.keepPages
        for (i = 0; i < spare.length && extra > 0; i++, extra--)
            drop[spare[i]] = true
        var next = {}
        var keepOrder = []
        for (i = 0; i < order.length; i++) {
            var idx = order[i]
            var h = list._held[idx]
            if (drop[idx]) {
                if (h && h.url) list.release(h.url)
            } else {
                next[idx] = h
                keepOrder.push(idx)
            }
        }
        list._held = next
        list._heldOrder = keepOrder
    }

    function releaseAll() {
        var k
        for (k in list._held) {
            var h = list._held[k]
            if (h && h.url) list.release(h.url)
        }
        list._held = ({})
        list._heldOrder = []
        list._queue = []
    }

    function noteLive(index, delta) {
        var next = {}
        var k
        for (k in list._live) next[k] = list._live[k]
        next[index] = Math.max(0, (next[index] || 0) + delta)
        list._live = next
    }

    function want(page) {
        if (!page || page.st.dead)
            return
        var px = list.renderPx
        var have = list.heldUrl(page.index, px)
        if (have) {
            page.url = have
            page.failed = false
            return
        }
        // Keep showing a smaller drawing until the sharper one arrives.
        var older = list._held[page.index]
        if (older && older.url && page.url !== older.url)
            page.url = older.url
        if (!list.sourceReady || !list.host || typeof list.host.requestReaderPage !== "function")
            return
        if (page.waiting)
            return
        page.waiting = true
        list._queue = list._queue.concat([{ page: page, st: page.st, index: page.index }])
        Qt.callLater(list.pump)
    }

    function pump() {
        if (list._life.dead)
            return
        while (list._inFlight < list.maxInFlight) {
            var q = []
            var best = -1
            var bestDistance = 1e9
            var i
            for (i = 0; i < list._queue.length; i++) {
                var e = list._queue[i]
                if (e.st.dead) continue
                q.push(e)
                // Pages ahead of the reader come before pages behind.
                var d = e.index >= list.currentPage
                        ? e.index - list.currentPage
                        : (list.currentPage - e.index) + 0.5
                if (d < bestDistance) {
                    bestDistance = d
                    best = q.length - 1
                }
            }
            if (best < 0) {
                list._queue = []
                return
            }
            var job = q[best]
            q.splice(best, 1)
            list._queue = q
            list.start(job)
        }
    }

    function start(job) {
        var life = list._life
        var host = list.host
        var px = list.renderPx
        var settled = false
        list._inFlight++
        job.st.tries = (job.st.tries || 0) + 1
        function finish(res) {
            if (settled) return
            settled = true
            var url = (res && res.ok && res.source) ? String(res.source) : ""
            // The list may be gone (reader closed): then give the page back.
            var kept = false
            if (!life.dead) {
                try {
                    list._inFlight = Math.max(0, list._inFlight - 1)
                    if (url) {
                        list.hold(job.index, url, px)
                        kept = true
                    }
                } catch (e) {
                    life.dead = true
                }
            }
            if (!kept) {
                if (url && host && typeof host.releaseSandboxImageUrl === "function") {
                    try { host.releaseSandboxImageUrl(url) } catch (e2) {}
                }
                if (life.dead) return
            }
            try {
                if (!job.st.dead) {
                    job.page.waiting = false
                    if (url) {
                        job.page.url = url
                        job.page.failed = false
                    } else if (job.st.tries < 3) {
                        job.page.retryLater()
                    } else {
                        job.page.failed = true
                    }
                }
                Qt.callLater(list.pump)
            } catch (e3) {}
        }
        try {
            host.requestReaderPage(job.index, px, finish)
        } catch (e) {
            finish({ ok: false, source: "", reason: String(e) })
        }
    }

    function noteDrawn(index, w, h) {
        list.pagesDrawn++
        if (list.pagesDrawn === 1)
            list.firstPageDrawn()
        if (!list.aspectKnown && w > 0 && h > 0) {
            list.aspectKnown = true
            var a = h / w
            if (Math.abs(a - list.pageAspect) > 0.01)
                list.pageAspect = Math.max(0.2, Math.min(5, a))
        }
    }

    function maxContentY() {
        return list.originY + Math.max(0, list.contentHeight - list.height)
    }

    function scrollBy(dy) {
        list.cancelFlick()
        list.contentY = Math.max(list.originY, Math.min(list.maxContentY(), list.contentY + dy))
    }

    function showPage(index) {
        var n = Math.max(0, Math.min(list.count - 1, Math.floor(Number(index) || 0)))
        if (list.count <= 0)
            return
        list.cancelFlick()
        list._settingPage = true
        list.positionViewAtIndex(n, ListView.Beginning)
        list._settingPage = false
        list.setCurrent(n)
    }

    function setCurrent(n) {
        if (n === list.currentPage)
            return
        list.currentPage = n
        list.pageShown(n)
    }

    // The page that fills the upper third of the view is the current page.
    function updateCurrent() {
        if (list._settingPage || list.count <= 0 || list.stride <= 0)
            return
        var y = list.contentY - list.originY + list.height * 0.33
        var n = Math.max(0, Math.min(list.count - 1, Math.floor(y / list.stride)))
        list.setCurrent(n)
    }

    onContentYChanged: list.updateCurrent()
    onCurrentPageChanged: Qt.callLater(list.pump)

    // Zoom or the first page's real shape changed the page height: keep the
    // same spot of the same page on screen.
    onStrideChanged: {
        var was = list._lastStride
        list._lastStride = list.stride
        if (!(was > 0) || list.count <= 0)
            return
        var at = (list.contentY - list.originY) / was
        Qt.callLater(function () {
            if (list._life.dead) return
            list._settingPage = true
            list.contentY = Math.max(list.originY, Math.min(list.maxContentY(), list.originY + at * list.stride))
            list.contentX = Math.max(0, (list.contentWidth - list.width) / 2)
            list._settingPage = false
        })
    }

    // ReaderPanel calls this before it unloads the view; also run on destruction.
    function shutDown() {
        if (list._life.dead && !list._heldOrder.length)
            return
        list._life.dead = true
        list.releaseAll()
    }

    Component.onCompleted: list._lastStride = list.stride
    Component.onDestruction: {
        try { list.shutDown() } catch (e) {}
    }

    delegate: Item {
        id: page
        required property int index
        objectName: "pdfScrollPage" + index
        width: list.contentWidth
        height: list.pageHeight
        property string url: ""
        property bool failed: false
        property bool waiting: false
        property var st: ({ dead: false, tries: 0 })
        readonly property bool drawn: pageImage.status === Image.Ready

        function retryLater() {
            retry.restart()
        }

        Timer {
            id: retry
            interval: 1500
            repeat: false
            onTriggered: list.want(page)
        }

        Rectangle {
            id: paper
            objectName: "pdfScrollPaper"
            x: Math.max(0, Math.round((page.width - list.pageWidth) / 2))
            width: list.pageWidth
            height: page.height
            color: "#ffffff"
            border.color: "#d8d1c4"
            border.width: 1

            Image {
                id: pageImage
                objectName: "pdfScrollImage"
                anchors.fill: parent
                anchors.margins: 1
                source: page.url
                // Decoded off the main thread so scrolling never waits for it.
                asynchronous: true
                cache: false
                fillMode: Image.PreserveAspectFit
                smooth: true
                onStatusChanged: {
                    if (status === Image.Ready)
                        list.noteDrawn(page.index, implicitWidth, implicitHeight)
                    else if (status === Image.Error && page.url) {
                        page.url = ""
                        page.st.tries = Math.max(page.st.tries, 1)
                        if (page.st.tries < 3) page.retryLater()
                        else page.failed = true
                    }
                }
            }

            ShelfText {
                objectName: "pdfScrollPageNote"
                anchors.centerIn: parent
                width: parent.width - 40
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                visible: !page.drawn
                color: "#8a8070"
                font.pixelSize: 14
                textFormat: Text.PlainText
                text: page.failed
                      ? ("Could not draw page " + (page.index + 1) + ". Click to try again.")
                      : ("Page " + (page.index + 1) + "…")
            }

            MouseArea {
                anchors.fill: parent
                enabled: page.failed
                visible: page.failed
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    page.failed = false
                    page.st.tries = 0
                    list.want(page)
                }
            }
        }

        Connections {
            target: list
            function onRenderPxChanged() { list.want(page) }
            function onSourceReadyChanged() { if (list.sourceReady) list.want(page) }
            function onSourceUpdated() {
                if (page.failed) {
                    page.failed = false
                    page.st.tries = 0
                    list.want(page)
                }
            }
        }

        Component.onCompleted: {
            list.noteLive(page.index, 1)
            list.want(page)
        }
        Component.onDestruction: {
            page.st.dead = true
            try {
                var life = list._life
                if (life.dead)
                    return
                list.noteLive(page.index, -1)
                Qt.callLater(function () {
                    try {
                        if (!life.dead) list.trim()
                    } catch (e) {}
                })
            } catch (e2) {}
        }
    }
}

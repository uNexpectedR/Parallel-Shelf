import QtQuick 2.15

// Shows a book one screen of text at a time.
Rectangle {
    id: panel

    property var pal
    property var work: null
    property var pages: []
    property int page: 0
    property string note: ""
    property string pdfBytes: ""
    property string pdfUrl: ""
    property real progress: 0
    property bool showingEpub: false
    property bool textMode: false
    property var textChapters: []
    property int textChapter: 0
    property int textFontSize: 17
    property bool chaptersOpen: false
    readonly property bool showingPdf: String(pdfBytes).indexOf("%PDF-") === 0
    readonly property bool inTextReader: panel.showingEpub || (panel.showingPdf && panel.textMode)
    readonly property bool hasActiveContent: panel.inTextReader
            ? textReader.screenCount > 0
            : panel.pages.length > 0
    readonly property bool fetching: !panel.hasActiveContent
            && (panel.note.indexOf("Opening") === 0 || panel.note.indexOf("Fetching") === 0
                || panel.note.indexOf("Loading") === 0)
    property var files: null
    property alias fetchBar: fetchTrack
    property alias pdfEngine: pdfEngine
    property alias textReader: textReader
    property alias textModeButton: textModeBtn
    property alias fontDecreaseButton: fontDecBtn
    property alias fontIncreaseButton: fontIncBtn
    property alias chaptersButton: chaptersBtn
    property alias editButton: readerEditBtn
    property alias stopSharingButton: readerStopBtn
    property alias removeFromShelfButton: readerRemoveKeptBtn
    property alias confirmRemoveKeptButton: confirmRemoveKeptBtn
    property alias cancelRemoveKeptButton: cancelRemoveKeptBtn
    property bool isKept: false
    property bool canEdit: true
    property bool canStopSharing: false
    property bool confirmingRemoveKept: false
    // Download from inside the book: same save as the shelf's Download.
    property bool saving: false
    property bool saveBusy: false
    property string saveNote: ""
    property alias downloadButton: readerDownloadBtn
    property alias retryButton: retryBtn
    property bool canRetry: false
    property bool stoppingShare: false
    readonly property bool pdfReady: pdfEngine.status === Loader.Ready
            && pdfEngine.item
            && (pdfEngine.item.documentStatus === 1
                || pdfEngine.item.documentStatus === 2
                || pdfEngine.item.status === Image.Ready)
            && (!pdfEngine.item.pageCount || pdfEngine.item.pageCount > 0)

    signal closed()
    signal pdfPageReady()
    signal textModeToggled(bool enabled)
    signal fontSizeChangeRequested(int newSize)
    signal chapterRequested(int chapterIndex, bool goToEnd)
    signal textPositionChanged(int chapterIndex, int blockIndex, int blockPart, int screenIndex, int layoutWidth)
    signal editRequested(var work)
    signal downloadRequested(var work)
    signal stopSharingRequested(var work)
    signal removeFromShelfRequested(var work)
    signal retryRequested(var work)
    property bool fullScreen: false
    readonly property bool narrow: panel.width < 480
    property real zoom: 1
    property bool zoomFit: true

    readonly property real zoomMin: 0.4
    readonly property real zoomMax: 4

    function setZoom(v) {
        var z = Math.max(panel.zoomMin, Math.min(panel.zoomMax, Number(v)))
        if (isNaN(z))
            z = 1
        panel.zoomFit = Math.abs(z - 1) < 0.03
        panel.zoom = panel.zoomFit ? 1 : z
        console.log("parallel-shelf: zoom " + panel.zoom)
    }
    function zoomIn() {
        panel.setZoom(Number(panel.zoom || 1) * 1.35)
    }
    function zoomOut() {
        panel.setZoom(Number(panel.zoom || 1) / 1.35)
    }
    function fitPage() {
        panel.setZoom(1)
        console.log("parallel-shelf: zoom fit")
    }
    function zoomFromMouse(mx, trackWidth) {
        var w = Number(trackWidth)
        if (!(w > 0))
            return
        var t = Math.max(0, Math.min(1, Number(mx) / w))
        panel.setZoom(panel.zoomMin + t * (panel.zoomMax - panel.zoomMin))
    }

    property alias pdfPan: paperPan
    property alias textScroll: scroll
    property alias prevButton: prevBtn
    property alias nextButton: nextBtn
    property alias jumpField: jump
    property real wheelThreshold: 120
    property int wheelCooldownMs: 250
    property real wheelAccum: 0
    property bool wheelLocked: false
    property string _pendingScrollEdge: ""

    Timer {
        id: wheelIdleTimer
        interval: panel.wheelCooldownMs
        repeat: false
        onTriggered: {
            panel.wheelAccum = 0
            panel.wheelLocked = false
        }
    }

    function resetWheelState() {
        wheelIdleTimer.stop()
        panel.wheelAccum = 0
        panel.wheelLocked = false
    }

    function focusReader() {
        if (panel.visible)
            panel.forceActiveFocus()
    }

    function setTextBlocks(blocks, targetBlock, goToEnd, targetPart, targetScreen, targetWidth) {
        panel.resetWheelState()
        textReader.setBlocks(blocks || [], targetBlock || 0, !!goToEnd, targetPart || 0, targetScreen, targetWidth)
        if (panel.inTextReader)
            jump.text = textReader.screenCount ? String(textReader.screenIndex + 1) : ""
    }

    function currentTextBlock() {
        return textReader.currentBlockIndex
    }

    function currentTextPart() {
        return textReader.currentBlockPart
    }

    function currentTextScreen() {
        return textReader.screenIndex
    }

    function currentLayoutWidth() {
        return Math.round(panel.width)
    }

    function decreaseFontSize() {
        var next = Math.max(12, Math.min(28, Number(panel.textFontSize || 17) - 2))
        if (next === panel.textFontSize)
            return
        panel.fontSizeChangeRequested(next)
    }

    function increaseFontSize() {
        var next = Math.max(12, Math.min(28, Number(panel.textFontSize || 17) + 2))
        if (next === panel.textFontSize)
            return
        panel.fontSizeChangeRequested(next)
    }

    function canPrev() {
        if (panel.inTextReader)
            return textReader.canPrev()
        return panel.pages.length > 0 && panel.page > 0
    }

    function canNext() {
        if (panel.inTextReader)
            return textReader.canNext()
        return panel.pages.length > 0 && panel.page < panel.pages.length - 1
    }

    function goToPage(index, edge) {
        if (panel.inTextReader)
            return textReader.goToScreen(index)
        var last = panel.pages.length - 1
        if (last < 0)
            return false
        var target = Math.max(0, Math.min(last, Number(index)))
        if (isNaN(target) || target === panel.page)
            return false
        panel._pendingScrollEdge = edge || ""
        panel.page = target
        return true
    }

    function nextPage(edge) {
        if (panel.inTextReader)
            return textReader.nextScreen()
        return panel.goToPage(panel.page + 1, edge)
    }

    function prevPage(edge) {
        if (panel.inTextReader)
            return textReader.prevScreen()
        return panel.goToPage(panel.page - 1, edge)
    }

    function firstPage() {
        if (panel.inTextReader)
            return textReader.firstScreen()
        return panel.goToPage(0, "")
    }

    function lastPage() {
        if (panel.inTextReader)
            return textReader.lastScreen()
        return panel.goToPage(panel.pages.length - 1, "")
    }

    function pageFitsInView(flick) {
        if (!flick || flick.width <= 0 || flick.height <= 0)
            return true
        var extraY = flick.contentHeight - flick.height
        var extraX = flick.contentWidth - flick.width
        return extraY <= 1 && extraX <= 1
    }

    function positionPan(edge) {
        paperPan.cancelFlick()
        scroll.cancelFlick()
        if (paperPan.width > 0) {
            paperPan.contentX = Math.max(0, (paperPan.contentWidth - paperPan.width) / 2)
            var maxPaperY = Math.max(0, paperPan.contentHeight - paperPan.height)
            if (edge === "top")
                paperPan.contentY = 0
            else if (edge === "bottom")
                paperPan.contentY = maxPaperY
            else
                paperPan.contentY = maxPaperY / 2
        }
        var maxScrollY = Math.max(0, scroll.contentHeight - scroll.height)
        if (edge === "bottom")
            scroll.contentY = maxScrollY
        else
            scroll.contentY = 0
    }

    function handlePageWheel(wheel, flick) {
        if (!panel.visible || !panel.hasActiveContent) {
            wheel.accepted = true
            return
        }
        var ax = wheel.angleDelta ? wheel.angleDelta.x : 0
        var ay = wheel.angleDelta ? wheel.angleDelta.y : 0
        var px = wheel.pixelDelta ? wheel.pixelDelta.x : 0
        var py = wheel.pixelDelta ? wheel.pixelDelta.y : 0
        var dx = ax !== 0 ? ax : px
        var dy = ay !== 0 ? ay : py
        if (dx === 0 && dy === 0) {
            wheel.accepted = true
            return
        }
        if (panel.wheelLocked) {
            wheelIdleTimer.restart()
            wheel.accepted = true
            return
        }
        if (panel.pageFitsInView(flick)) {
            var delta = Math.abs(dy) >= Math.abs(dx) ? dy : dx
            if ((delta < 0 && panel.wheelAccum > 0) || (delta > 0 && panel.wheelAccum < 0))
                panel.wheelAccum = 0
            panel.wheelAccum += delta
            wheelIdleTimer.restart()
            if (panel.wheelAccum <= -panel.wheelThreshold) {
                panel.wheelAccum = 0
                if (panel.nextPage("")) {
                    panel.wheelLocked = true
                    wheelIdleTimer.restart()
                }
            } else if (panel.wheelAccum >= panel.wheelThreshold) {
                panel.wheelAccum = 0
                if (panel.prevPage("")) {
                    panel.wheelLocked = true
                    wheelIdleTimer.restart()
                }
            }
            wheel.accepted = true
            return
        }

        // Zoomed in / page larger than view: pan normally; turn only when
        // already at the bottom edge (scroll down) or top edge (scroll up).
        if (Math.abs(dy) < Math.abs(dx) || dy === 0) {
            panel.wheelAccum = 0
            wheel.accepted = false
            return
        }
        var maxY = Math.max(0, flick.contentHeight - flick.height)
        var atTop = flick.contentY <= 1
        var atBottom = flick.contentY >= maxY - 1
        if (dy < 0 && atBottom) {
            if (!panel.canNext()) {
                panel.wheelAccum = 0
                wheel.accepted = true
                return
            }
            if (panel.wheelAccum > 0)
                panel.wheelAccum = 0
            panel.wheelAccum += dy
            wheelIdleTimer.restart()
            if (panel.wheelAccum <= -panel.wheelThreshold) {
                panel.wheelAccum = 0
                if (panel.nextPage("top")) {
                    panel.wheelLocked = true
                    wheelIdleTimer.restart()
                }
            }
            wheel.accepted = true
            return
        }
        if (dy > 0 && atTop) {
            if (!panel.canPrev()) {
                panel.wheelAccum = 0
                wheel.accepted = true
                return
            }
            if (panel.wheelAccum < 0)
                panel.wheelAccum = 0
            panel.wheelAccum += dy
            wheelIdleTimer.restart()
            if (panel.wheelAccum >= panel.wheelThreshold) {
                panel.wheelAccum = 0
                if (panel.prevPage("bottom")) {
                    panel.wheelLocked = true
                    wheelIdleTimer.restart()
                }
            }
            wheel.accepted = true
            return
        }
        panel.wheelAccum = 0
        wheel.accepted = false
    }

    function centerPan() {
        if (!paperPan.width)
            return
        paperPan.contentX = Math.max(0, (paperPan.contentWidth - paperPan.width) / 2)
        paperPan.contentY = Math.max(0, (paperPan.contentHeight - paperPan.height) / 2)
    }

    function panToCorner() {
        paperPan.contentX = Math.max(0, paperPan.contentWidth - paperPan.width)
        paperPan.contentY = Math.max(0, paperPan.contentHeight - paperPan.height)
        console.log("parallel-shelf: pan " + paperPan.contentX + ","
                    + paperPan.contentY + " zoom=" + panel.zoom)
    }

    onZoomChanged: {
        panel.wheelAccum = 0
        Qt.callLater(panel.centerPan)
    }

    Component.onCompleted: {
        if (panel.visible)
            panel.focusReader()
    }

    onWorkChanged: {
        panel.confirmingRemoveKept = false
    }

    onIsKeptChanged: {
        if (!panel.isKept)
            panel.confirmingRemoveKept = false
    }

    onVisibleChanged: {
        if (visible) {
            panel.focusReader()
            Qt.callLater(function () {
                if (panel.visible && !jump.editing)
                    panel.focusReader()
            })
        } else {
            panel.resetWheelState()
            panel._pendingScrollEdge = ""
            panel.chaptersOpen = false
            panel.confirmingRemoveKept = false
        }
    }

    Keys.onPressed: function (event) {
        if (!panel.visible)
            return
        if (event.key === Qt.Key_Escape) {
            if (panel.confirmingRemoveKept) {
                panel.confirmingRemoveKept = false
                panel.focusReader()
            } else if (panel.chaptersOpen) {
                panel.chaptersOpen = false
                panel.focusReader()
            } else if (panel.fullScreen) {
                panel.fullScreen = false
                console.log("parallel-shelf: fullscreen " + panel.fullScreen)
                panel.focusReader()
            } else {
                panel.closed()
            }
            event.accepted = true
            return
        }
        if (jump.editing)
            return
        var mods = event.modifiers
        if (panel.inTextReader && (mods & (Qt.ControlModifier | Qt.MetaModifier))) {
            if (event.key === Qt.Key_Minus || event.key === Qt.Key_Underscore) {
                panel.decreaseFontSize()
                event.accepted = true
                return
            }
            if (event.key === Qt.Key_Equal || event.key === Qt.Key_Plus) {
                panel.increaseFontSize()
                event.accepted = true
                return
            }
        }
        if (mods & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return
        if (event.key === Qt.Key_Right || event.key === Qt.Key_PageDown) {
            panel.nextPage("")
            event.accepted = true
        } else if (event.key === Qt.Key_Left || event.key === Qt.Key_PageUp) {
            panel.prevPage("")
            event.accepted = true
        } else if (event.key === Qt.Key_Space) {
            if (mods & Qt.ShiftModifier)
                panel.prevPage("")
            else
                panel.nextPage("")
            event.accepted = true
        } else if (event.key === Qt.Key_Home) {
            panel.firstPage()
            event.accepted = true
        } else if (event.key === Qt.Key_End) {
            panel.lastPage()
            event.accepted = true
        }
    }

    function skipToPage(raw) {
        var n = parseInt(String(raw !== undefined ? raw : jump.text), 10)
        if (isNaN(n))
            return
        if (panel.inTextReader) {
            var lastScreen = textReader.screenCount
            if (lastScreen < 1)
                return
            if (n < 1) n = 1
            if (n > lastScreen) n = lastScreen
            jump.text = String(n)
            textReader.goToScreen(n - 1)
            return
        }
        var last = panel.pages.length
        if (last < 1)
            return
        if (n < 1)
            n = 1
        if (n > last)
            n = last
        jump.text = String(n)
        panel._pendingScrollEdge = ""
        panel.page = n - 1
        console.log("parallel-shelf: skip to " + n + " of " + last)
    }

    onInTextReaderChanged: {
        panel.resetWheelState()
        if (panel.inTextReader)
            jump.text = textReader.screenCount ? String(textReader.screenIndex + 1) : ""
        else
            jump.text = panel.pages.length ? String(panel.page + 1) : ""
    }

    onPagesChanged: {
        panel.resetWheelState()
        panel._pendingScrollEdge = ""
        page = 0
        jump.text = panel.pages.length ? "1" : ""
        if (pdfEngine.item)
            pdfEngine.sizeItem()
    }
    onPageChanged: {
        var edge = panel._pendingScrollEdge
        var targetPage = panel.page
        panel._pendingScrollEdge = ""
        jump.text = panel.pages.length ? String(panel.page + 1) : ""
        panel.positionPan(edge)
        Qt.callLater(function () {
            if (panel.page === targetPage)
                panel.positionPan(edge)
        })
    }

    function rowNaturalWidth(container, spacing) {
        if (!container)
            return 0
        var kids = container.children
        var total = 0
        var count = 0
        var i
        for (i = 0; i < kids.length; i++) {
            var c = kids[i]
            if (!c || !c.visible)
                continue
            total += c.implicitWidth
            count++
        }
        if (count > 1)
            total += spacing * (count - 1)
        return count > 0 ? total + 0.25 : 0
    }

    width: panel.fullScreen && parent ? parent.width : Math.min(parent ? parent.width - 32 : 720, 720)
    height: panel.fullScreen && parent ? parent.height : Math.min(parent ? parent.height - 32 : 620, panel.narrow ? 1000 : 620)
    radius: panel.fullScreen ? 0 : 10
    color: pal.white
    border.color: pal.line

    MouseArea {
        anchors.fill: parent
        onPressed: function (mouse) { panel.focusReader() }
        onWheel: function (wheel) { wheel.accepted = true }
    }

    Flow {
        id: tools
        width: panel.narrow ? panel.width - 36 : panel.rowNaturalWidth(tools, 8)
        anchors.right: parent.right
        anchors.rightMargin: 18
        anchors.top: panel.narrow ? heading.bottom : parent.top
        anchors.topMargin: panel.narrow ? 10 : 18
        spacing: 8

        ShelfButton {
            objectName: "zoomOutButton"
            pal: panel.pal
            visible: !panel.inTextReader
            text: "−"
            onClicked: {
                panel.zoomOut()
                panel.focusReader()
            }
        }
        ShelfButton {
            objectName: "fitButton"
            pal: panel.pal
            visible: !panel.inTextReader
            text: "Fit"
            onClicked: {
                panel.fitPage()
                panel.focusReader()
            }
        }
        ShelfButton {
            objectName: "zoomInButton"
            pal: panel.pal
            visible: !panel.inTextReader
            text: "+"
            onClicked: {
                panel.zoomIn()
                panel.focusReader()
            }
        }
        ShelfButton {
            id: fontDecBtn
            objectName: "fontDecreaseButton"
            pal: panel.pal
            visible: panel.inTextReader
            enabled: panel.textFontSize > 12
            text: "A−"
            onClicked: {
                panel.decreaseFontSize()
                panel.focusReader()
            }
        }
        ShelfButton {
            id: fontIncBtn
            objectName: "fontIncreaseButton"
            pal: panel.pal
            visible: panel.inTextReader
            enabled: panel.textFontSize < 28
            text: "A+"
            onClicked: {
                panel.increaseFontSize()
                panel.focusReader()
            }
        }
        ShelfButton {
            id: chaptersBtn
            objectName: "chaptersButton"
            pal: panel.pal
            visible: panel.showingEpub && panel.textChapters.length > 1
            active: panel.chaptersOpen
            text: "Chapters"
            onClicked: {
                panel.chaptersOpen = !panel.chaptersOpen
                panel.focusReader()
            }
        }
        ShelfButton {
            id: textModeBtn
            objectName: "textModeButton"
            pal: panel.pal
            // PDF Text dump (TXT/MD extract) is off. EPUB Chapters stay.
            visible: false
            enabled: false
            active: false
            text: "Text"
            onClicked: { }
        }
        ShelfButton {
            objectName: "fullScreenButton"
            pal: panel.pal
            text: panel.fullScreen ? "Exit full screen" : "Full screen"
            onClicked: {
                panel.fullScreen = !panel.fullScreen
                console.log("parallel-shelf: fullscreen " + panel.fullScreen)
                panel.focusReader()
            }
        }
        ShelfButton {
            id: close
            objectName: "closeButton"
            pal: panel.pal
            text: "Close"
            onClicked: panel.closed()
        }
    }

    Column {
        id: heading
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: panel.narrow ? parent.right : tools.left
        anchors.margins: 22
        spacing: 2

        Text {
            objectName: "readerTitle"
            width: parent.width
            // One line: a long title shrinks (down to 15 px) instead of wrapping a lone word
            // onto a second line; past that it ends in "…".
            wrapMode: Text.NoWrap
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 15
            elide: Text.ElideRight
            textFormat: Text.PlainText
            color: panel.pal.ink
            font.pixelSize: 22
            font.family: "Georgia"
            text: panel.work ? panel.work.title : ""
        }

        Text {
            objectName: "readerAuthor"
            width: parent.width
            elide: Text.ElideRight
            textFormat: Text.PlainText
            color: panel.pal.mute
            font.pixelSize: 13
            text: panel.work ? panel.work.author : ""
        }

        Flow {
            id: actionsRow
            spacing: 8
            visible: panel.work !== null
            topPadding: 4
            width: panel.narrow ? heading.width : panel.rowNaturalWidth(actionsRow, 8)

            Item {
                id: readerLezMark
                objectName: "readerLezMark"
                visible: !!(panel.work && panel.work.chain)
                implicitWidth: readerLezText.implicitWidth + 12
                width: implicitWidth
                height: 44

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: 22
                    radius: 4
                    color: panel.pal.paperDeep
                    border.width: 1
                    border.color: panel.pal.teal

                    Text {
                        id: readerLezText
                        objectName: "readerLezMarkText"
                        anchors.centerIn: parent
                        text: "on LEZ"
                        textFormat: Text.PlainText
                        color: panel.pal.tealDeep
                        font.pixelSize: 11
                        font.family: "Avenir Next"
                        font.bold: true
                    }
                }
            }

            ShelfButton {
                id: readerDownloadBtn
                objectName: "readerDownloadButton"
                pal: panel.pal
                compact: true
                enabled: !panel.saveBusy
                text: panel.saving ? "Downloading…" : "Download"
                onClicked: {
                    if (panel.work)
                        panel.downloadRequested(panel.work)
                }
            }

            ShelfButton {
                id: readerEditBtn
                objectName: "readerEditButton"
                pal: panel.pal
                compact: true
                visible: panel.canEdit
                text: "Edit"
                onClicked: {
                    if (panel.work)
                        panel.editRequested(panel.work)
                }
            }

            ShelfButton {
                id: readerStopBtn
                objectName: "readerStopSharingButton"
                pal: panel.pal
                compact: true
                visible: panel.canStopSharing
                enabled: !panel.stoppingShare
                text: "Stop sharing"
                onClicked: {
                    if (panel.work)
                        panel.stopSharingRequested(panel.work)
                }
            }

            ShelfButton {
                id: readerRemoveKeptBtn
                objectName: "readerRemoveFromShelfButton"
                pal: panel.pal
                compact: true
                visible: panel.isKept
                enabled: !panel.confirmingRemoveKept
                active: panel.confirmingRemoveKept
                text: "Remove from my shelf"
                onClicked: {
                    panel.confirmingRemoveKept = true
                }
            }

        }

        Rectangle {
            id: removeKeptConfirmBox
            objectName: "readerRemoveConfirmBox"
            visible: panel.isKept && panel.confirmingRemoveKept
            width: parent.width
            height: removeKeptConfirmCol.implicitHeight + 16
            radius: 6
            color: panel.pal.paper
            border.width: 1
            border.color: panel.pal.line

            Column {
                id: removeKeptConfirmCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: 10
                spacing: 6

                Text {
                    objectName: "readerRemoveConfirmText"
                    width: parent.width
                    wrapMode: Text.WordWrap
                    textFormat: Text.PlainText
                    color: panel.pal.ink
                    font.pixelSize: 12
                    text: "Remove this book from Your Shelf? It goes back to Parallel Shelf, and the copy you downloaded stays on this computer so it still opens offline."
                }

                Flow {
                    id: removeKeptConfirmActions
                    width: parent.width
                    spacing: 8

                    ShelfButton {
                        id: confirmRemoveKeptBtn
                        objectName: "readerRemoveConfirmButton"
                        pal: panel.pal
                        compact: true
                        primary: true
                        text: "Remove"
                        onClicked: {
                            panel.confirmingRemoveKept = false
                            if (panel.work)
                                panel.removeFromShelfRequested(panel.work)
                        }
                    }

                    ShelfButton {
                        id: cancelRemoveKeptBtn
                        objectName: "readerRemoveCancelButton"
                        pal: panel.pal
                        compact: true
                        text: "Cancel"
                        onClicked: {
                            panel.confirmingRemoveKept = false
                            panel.focusReader()
                        }
                    }
                }
            }
        }

        Text {
            objectName: "readerSaveNote"
            visible: panel.saveNote.length > 0
            width: parent.width
            wrapMode: Text.WrapAnywhere
            maximumLineCount: 2
            elide: Text.ElideRight
            textFormat: Text.PlainText
            color: panel.pal.mute
            font.pixelSize: 12
            font.family: "Avenir Next"
            text: panel.saveNote
        }
    }

    Rectangle {
        id: rule
        anchors.top: panel.narrow ? tools.bottom : heading.bottom
        anchors.topMargin: 14
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 22
        anchors.rightMargin: 22
        height: 1
        color: panel.pal.line
    }

    Item {
        id: zoomBar
        objectName: "zoomBar"
        anchors.top: rule.bottom
        anchors.left: rule.left
        anchors.right: rule.right
        anchors.topMargin: (panel.showingPdf && !panel.textMode) ? 10 : 0
        height: (panel.showingPdf && !panel.textMode) ? 28 : 0
        visible: panel.showingPdf && !panel.textMode

        Text {
            id: zoomLabel
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: "Zoom"
            color: panel.pal.ink
            font.pixelSize: 13
        }

        Rectangle {
            id: zoomTrack
            objectName: "zoomSlider"
            anchors.left: zoomLabel.right
            anchors.right: zoomPct.left
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            height: 8
            radius: 4
            color: panel.pal.line

            Rectangle {
                height: parent.height
                width: zoomThumb.x + zoomThumb.width / 2
                radius: 4
                color: panel.pal.teal
            }

            Rectangle {
                id: zoomThumb
                objectName: "zoomThumb"
                width: 18
                height: 18
                radius: 9
                color: panel.pal.white
                border.color: panel.pal.ink
                border.width: 1
                anchors.verticalCenter: parent.verticalCenter
                x: Math.max(0, Math.min(zoomTrack.width - width,
                    (zoomTrack.width - width)
                    * ((panel.zoom - panel.zoomMin) / (panel.zoomMax - panel.zoomMin))))
            }

            MouseArea {
                anchors.fill: parent
                anchors.topMargin: -12
                anchors.bottomMargin: -12
                cursorShape: Qt.PointingHandCursor
                onPressed: function (mouse) {
                    panel.focusReader()
                    panel.zoomFromMouse(mouse.x, zoomTrack.width)
                }
                onPositionChanged: function (mouse) {
                    if (pressed)
                        panel.zoomFromMouse(mouse.x, zoomTrack.width)
                }
            }
        }

        Text {
            id: zoomPct
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 48
            horizontalAlignment: Text.AlignRight
            text: Math.round(panel.zoom * 100) + "%"
            color: panel.pal.mute
            font.pixelSize: 12
        }
    }

    Rectangle {
        id: fetchTrack
        objectName: "fetchBar"
        anchors.top: rule.bottom
        anchors.left: rule.left
        anchors.right: rule.right
        anchors.topMargin: 14
        height: 6
        radius: 3
        color: panel.pal.line
        visible: panel.fetching

        Rectangle {
            id: fetchFill
            objectName: "fetchFill"
            width: parent.width * Math.max(0.03, Math.min(1, panel.progress))
            height: parent.height
            radius: 3
            color: panel.pal.teal
            Behavior on width {
                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
            }
        }

        Text {
            objectName: "fetchPct"
            anchors.right: parent.right
            anchors.bottom: parent.top
            anchors.bottomMargin: 4
            visible: panel.fetching && panel.progress > 0
            text: Math.round(Math.max(0, Math.min(1, panel.progress)) * 100) + "%"
            textFormat: Text.PlainText
            color: panel.pal.ink
            font.pixelSize: 11
            font.family: "Avenir Next"
        }
    }

    Item {
        id: readerLoad
        objectName: "readerLoadCircle"
        z: 4
        anchors.top: fetchTrack.visible ? fetchTrack.bottom : rule.bottom
        anchors.bottom: turner.top
        anchors.left: rule.left
        anchors.right: rule.right
        visible: panel.fetching
                 || (panel.showingPdf && !panel.textMode && !panel.pdfReady
                     && String(panel.note).indexOf("Could not draw") !== 0)
        rotation: 0

        NumberAnimation on rotation {
            running: readerLoad.visible
            from: 0
            to: 360
            duration: 900
            loops: Animation.Infinite
        }

        Canvas {
            width: 32
            height: 32
            anchors.centerIn: parent
            onPaint: {
                var ctx = getContext("2d")
                var w = width
                var h = height
                if (!ctx || w < 4 || h < 4)
                    return
                ctx.reset()
                var cx = w / 2
                var cy = h / 2
                var r = Math.min(w, h) / 2 - 2
                ctx.lineWidth = 2.5
                ctx.strokeStyle = panel.pal.ink
                ctx.lineCap = "round"
                ctx.beginPath()
                ctx.arc(cx, cy, r, -Math.PI / 2, Math.PI)
                ctx.stroke()
            }
            Component.onCompleted: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
        }
    }

    Flickable {
        id: scroll
        objectName: "textScroll"
        anchors.top: rule.bottom
        anchors.bottom: turner.top
        anchors.left: rule.left
        anchors.right: rule.right
        anchors.topMargin: 14
        anchors.bottomMargin: 14
        contentHeight: body.height
        clip: true
        visible: panel.pages.length > 0 && !panel.showingPdf && !panel.showingEpub

        // Plain text on purpose. The book comes from a stranger, so it is
        // never treated as markup.
        Text {
            id: body
            width: scroll.width
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            color: panel.pal.ink
            font.pixelSize: 15
            font.family: "Georgia"
            lineHeight: 1.35
            text: panel.pages.length ? panel.pages[panel.page] : ""
        }
    }

    MouseArea {
        id: textWheelArea
        objectName: "textWheelArea"
        anchors.fill: scroll
        z: 1
        visible: scroll.visible
        onPressed: function (mouse) {
            panel.focusReader()
            mouse.accepted = false
        }
        onWheel: function (wheel) {
            panel.handlePageWheel(wheel, scroll)
        }
    }

    Item {
        id: pdfPane
        objectName: "pdfPane"
        z: 2
        anchors.top: zoomBar.bottom
        anchors.bottom: turner.top
        anchors.left: rule.left
        anchors.right: rule.right
        anchors.topMargin: 10
        anchors.bottomMargin: 14
        clip: true
        visible: panel.showingPdf && !panel.textMode

        Flickable {
            id: paperPan
            objectName: "pdfPan"
            anchors.fill: parent
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            interactive: panel.showingPdf && panel.zoom > 1.02
            contentWidth: width * Math.max(1, panel.zoom)
            contentHeight: height * Math.max(1, panel.zoom)

            Loader {
                id: pdfEngine
                objectName: "pdfEngine"
                width: paperPan.contentWidth
                height: paperPan.contentHeight
                active: panel.showingPdf
                source: Qt.resolvedUrl("PdfPages.qml")
                visible: status === Loader.Ready
                onLoaded: sizeItem()
                onWidthChanged: sizeItem()
                onHeightChanged: sizeItem()
                onStatusChanged: {
                    if (status === Loader.Error)
                        console.log("parallel-shelf: PdfPages failed to load")
                }

                function sizeItem() {
                    if (!item) return
                    item.anchors.fill = pdfEngine
                    if (pdfEngine.width > 0) item.width = pdfEngine.width
                    if (pdfEngine.height > 0) item.height = pdfEngine.height
                    item.pageCount = panel.pages.length
                    item.page = panel.page
                    item.failText = panel.note
                    if (String(item.source) !== String(panel.pdfUrl))
                        item.source = panel.pdfUrl
                }
            }
        }

        MouseArea {
            id: pdfWheelArea
            objectName: "pdfWheelArea"
            anchors.fill: parent
            z: 10
            visible: panel.showingPdf && panel.pages.length > 0
            onPressed: function (mouse) {
                panel.focusReader()
                mouse.accepted = false
            }
            onWheel: function (wheel) {
                panel.handlePageWheel(wheel, paperPan)
            }
        }
    }

    Connections {
        target: panel
        function onPageChanged() {
            if (pdfEngine.item)
                pdfEngine.item.page = panel.page
        }
        function onPdfUrlChanged() {
            if (pdfEngine.item && String(pdfEngine.item.source) !== String(panel.pdfUrl))
                pdfEngine.item.source = panel.pdfUrl
            }
        function onPagesChanged() {
            if (pdfEngine.item)
                pdfEngine.item.pageCount = panel.pages.length
        }
        function onNoteChanged() {
            if (pdfEngine.item)
                pdfEngine.item.failText = panel.note
        }
    }

    Connections {
        target: pdfEngine.item
        ignoreUnknownSignals: true
        function onPageReady() {
            panel.pdfPageReady()
        }
    }

    // Never the "PDF" / title card. Mac 0.36.0 showed that cover when
    // the page Image was not Ready even though pageCount was 381.
    Rectangle {
        id: paper
        objectName: "pdfCover"
        z: 1
        anchors.top: rule.bottom
        anchors.bottom: turner.top
        anchors.left: rule.left
        anchors.right: rule.right
        anchors.topMargin: 14
        anchors.bottomMargin: 14
        color: "#f4f1ea"
        border.color: panel.pal.line
        visible: panel.showingPdf && !panel.textMode && panel.pages.length === 0
                && pdfEngine.status !== Loader.Ready
    }

    Item {
        id: textReaderPane
        objectName: "textReaderPane"
        z: 3
        anchors.top: rule.bottom
        anchors.bottom: turner.top
        anchors.left: rule.left
        anchors.right: rule.right
        anchors.topMargin: 8
        anchors.bottomMargin: 10
        visible: panel.inTextReader && textReader.screenCount > 0

        TextReader {
            id: textReader
            anchors.fill: parent
            pal: panel.pal
            fontSize: panel.textFontSize
            layoutWidth: Math.round(panel.width)
            hasPrevChapter: panel.showingEpub && panel.textChapter > 0
            hasNextChapter: panel.showingEpub && panel.textChapter + 1 < panel.textChapters.length
            onScreenIndexChanged: {
                if (panel.inTextReader)
                    jump.text = textReader.screenCount > 0 ? String(textReader.screenIndex + 1) : ""
            }
            onScreenCountChanged: {
                if (panel.inTextReader)
                    jump.text = textReader.screenCount > 0 ? String(textReader.screenIndex + 1) : ""
            }
            onPositionChanged: function (blockIndex, screenIndex, screenCount, blockPart) {
                if (panel.inTextReader) {
                    jump.text = screenCount > 0 ? String(screenIndex + 1) : ""
                    if (panel.visible && textReader.layoutReady)
                        panel.textPositionChanged(
                            panel.showingEpub ? panel.textChapter : 0,
                            blockIndex,
                            blockPart || 0,
                            screenIndex,
                            Math.round(panel.width)
                        )
                }
            }
            onRequestNextChapter: {
                if (panel.showingEpub && panel.textChapter + 1 < panel.textChapters.length)
                    panel.chapterRequested(panel.textChapter + 1, false)
            }
            onRequestPrevChapter: {
                if (panel.showingEpub && panel.textChapter > 0)
                    panel.chapterRequested(panel.textChapter - 1, true)
            }
        }

        MouseArea {
            id: textReaderWheelArea
            objectName: "textReaderWheelArea"
            anchors.fill: parent
            z: 10
            visible: textReaderPane.visible && !panel.chaptersOpen
            onPressed: function (mouse) {
                panel.focusReader()
                mouse.accepted = false
            }
            onWheel: function (wheel) {
                panel.handlePageWheel(wheel, null)
            }
        }
    }

    // Chapter list drawer for multi-chapter EPUBs
    Rectangle {
        id: chapterDrawer
        objectName: "chapterDrawer"
        z: 20
        visible: panel.chaptersOpen && panel.showingEpub && panel.textChapters.length > 0
        anchors.top: rule.bottom
        anchors.bottom: turner.top
        anchors.right: rule.right
        anchors.topMargin: 8
        anchors.bottomMargin: 10
        width: Math.min(320, Math.max(220, panel.width * 0.42))
        radius: 8
        color: panel.pal.white
        border.color: panel.pal.line
        clip: true

        MouseArea {
            anchors.fill: parent
        }

        Column {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 8

            Item {
                width: parent.width
                height: 28

                Text {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    color: panel.pal.ink
                    font.family: "Georgia"
                    font.pixelSize: 15
                    font.bold: true
                    text: "Chapters (" + panel.textChapters.length + ")"
                }

                ShelfButton {
                    objectName: "chaptersCloseButton"
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    pal: panel.pal
                    compact: true
                    text: "Close"
                    onClicked: {
                        panel.chaptersOpen = false
                        panel.focusReader()
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: 1
                color: panel.pal.line
            }

            ListView {
                id: chapterList
                objectName: "chapterListView"
                width: parent.width
                height: Math.max(40, parent.height - 45)
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: panel.textChapters
                spacing: 2

                delegate: Rectangle {
                    id: chRow
                    required property var modelData
                    required property int index
                    width: chapterList.width
                    height: 34
                    radius: 5
                    color: index === panel.textChapter
                           ? panel.pal.paperDeep
                           : (chTap.containsMouse ? panel.pal.paper : "transparent")
                    border.width: index === panel.textChapter ? 1 : 0
                    border.color: panel.pal.teal

                    Text {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        color: panel.pal.ink
                        font.pixelSize: 13
                        font.bold: chRow.index === panel.textChapter
                        text: (chRow.modelData && chRow.modelData.title)
                              ? String(chRow.modelData.title)
                              : ("Chapter " + (chRow.index + 1))
                    }

                    MouseArea {
                        id: chTap
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            panel.chaptersOpen = false
                            panel.chapterRequested(chRow.index, false)
                            panel.focusReader()
                        }
                    }
                }
            }
        }
    }

    Column {
        anchors.centerIn: parent
        width: Math.max(40, parent.width - 80)
        spacing: 14
        visible: !panel.hasActiveContent

        Text {
            objectName: "readerNoteText"
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            color: panel.pal.mute
            font.pixelSize: 14
            text: panel.note
        }

        ShelfButton {
            id: retryBtn
            objectName: "readerRetryButton"
            anchors.horizontalCenter: parent.horizontalCenter
            pal: panel.pal
            primary: true
            visible: panel.canRetry && !panel.fetching && panel.note.length > 0
            text: "Retry"
            onClicked: {
                if (panel.work)
                    panel.retryRequested(panel.work)
            }
        }
    }

    Item {
        id: turner
        anchors.bottom: parent.bottom
        anchors.left: rule.left
        anchors.right: rule.right
        anchors.bottomMargin: 18
        visible: panel.hasActiveContent

        readonly property real gap: 8
        readonly property real prevW: Math.ceil(prevBtn.implicitWidth)
        readonly property real nextW: Math.ceil(nextBtn.implicitWidth)
        readonly property real goToW: Math.ceil(goToLabel.implicitWidth)
        readonly property real jumpW: jump.width
        readonly property real goW: Math.ceil(goBtn.implicitWidth)
        readonly property real indW: Math.ceil(pageIndicatorMeasure.implicitWidth)

        readonly property real wideCenterW: goToW + gap + jumpW + gap + goW + gap + indW
        readonly property real compactJumpW: jumpW + gap + goW
        readonly property real compactGoToJumpW: goToW + gap + compactJumpW

        readonly property bool wideMode: width >= prevW + gap + wideCenterW + gap + nextW
        readonly property bool twoRowMode: !wideMode && width >= prevW + gap + compactJumpW + gap + nextW
        readonly property bool showGoTo: wideMode || (twoRowMode && width >= prevW + gap + compactGoToJumpW + gap + nextW)

        readonly property real row2Y: Math.max(22, Math.ceil(pageIndicatorMeasure.implicitHeight) + 6)
        readonly property real row3Y: row2Y + 52
        readonly property real navRowY: wideMode ? 0 : row2Y
        readonly property real jumpRowY: wideMode ? 0 : (twoRowMode ? row2Y : row3Y)

        readonly property real centerGroupX: {
            if (wideMode) {
                var ideal = Math.round((width - wideCenterW) / 2)
                var minX = Math.ceil(prevW + gap)
                var maxX = Math.floor(width - nextW - gap - wideCenterW)
                return Math.max(minX, Math.min(maxX, ideal))
            }
            if (twoRowMode) {
                var row2W = showGoTo ? compactGoToJumpW : compactJumpW
                var gapW = width - prevW - nextW
                return Math.round(prevW + (gapW - row2W) / 2)
            }
            return Math.max(0, Math.round((width - compactJumpW) / 2))
        }

        height: wideMode ? 44 : (twoRowMode ? (row2Y + 44) : (row3Y + 44))

        // Unconstrained probe so elide in narrow mode can never shrink the measured width.
        Text {
            id: pageIndicatorMeasure
            visible: false
            font.pixelSize: 12
            text: pageIndicator.text
        }

        ShelfButton {
            id: prevBtn
            objectName: "prevButton"
            x: 0
            y: turner.navRowY
            pal: panel.pal
            text: "Previous"
            enabled: panel.canPrev()
            onClicked: {
                panel.prevPage("")
                panel.focusReader()
            }
        }

        Text {
            id: goToLabel
            visible: turner.showGoTo
            x: turner.centerGroupX
            y: turner.jumpRowY + Math.round((44 - height) / 2)
            color: panel.pal.mute
            font.pixelSize: 12
            text: "Go to"
        }

        ShelfField {
            id: jump
            objectName: "pageJump"
            x: turner.centerGroupX + (turner.showGoTo ? (turner.goToW + turner.gap) : 0)
            y: turner.jumpRowY + Math.round((44 - height) / 2)
            width: 56
            height: 36
            pal: panel.pal
            placeholder: "Page"
            maximumLength: 5
            Component.onCompleted: {
                if (panel.inTextReader)
                    text = textReader.screenCount ? String(textReader.screenIndex + 1) : ""
                else
                    text = panel.pages.length ? String(panel.page + 1) : ""
            }
            onAccepted: {
                panel.skipToPage()
                panel.focusReader()
            }
        }

        ShelfButton {
            id: goBtn
            objectName: "goButton"
            x: jump.x + jump.width + turner.gap
            y: turner.jumpRowY
            pal: panel.pal
            text: "Go"
            onClicked: {
                panel.skipToPage()
                panel.focusReader()
            }
        }

        Text {
            id: pageIndicator
            objectName: "pageIndicator"
            x: turner.wideMode ? (goBtn.x + goBtn.width + turner.gap) : 0
            y: turner.wideMode ? Math.round((44 - height) / 2) : 0
            width: turner.wideMode ? turner.indW : turner.width
            horizontalAlignment: turner.wideMode ? Text.AlignLeft : Text.AlignHCenter
            elide: turner.wideMode ? Text.ElideNone : Text.ElideRight
            color: panel.pal.mute
            font.pixelSize: 12
            text: {
                if (panel.inTextReader) {
                    if (panel.showingEpub && panel.textChapters.length > 1)
                        return "Chapter " + (panel.textChapter + 1) + " · page " + (textReader.screenIndex + 1) + " of " + textReader.screenCount
                    return "Page " + (textReader.screenIndex + 1) + " of " + textReader.screenCount
                }
                return "Page " + (panel.page + 1) + " of " + panel.pages.length
            }
        }

        ShelfButton {
            id: nextBtn
            objectName: "nextButton"
            x: turner.width - width
            y: turner.navRowY
            pal: panel.pal
            text: "Next"
            enabled: panel.canNext()
            onClicked: {
                panel.nextPage("")
                panel.focusReader()
            }
        }
    }
}

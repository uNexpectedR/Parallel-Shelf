import QtQuick 2.15
import "catalog.js" as Catalog

Item {
    id: bay
    property var pal
    property var app
    property var library
    property var works: []
    property string heading: ""
    property string emptyLine: ""
    property bool syncing: false
    property bool canRetry: false
    signal retryRequested()
    /// One way forward from an empty bay ("Add a book"); empty = none.
    property string actionText: ""
    signal actionRequested()
    property alias grid: grid
    property int post: 18
    property int rail: 16

    Image {
        anchors.fill: parent
        source: "wood-wall.png"
        fillMode: Image.Tile
        asynchronous: false
        cache: false
    }

    Rectangle {
        anchors.fill: parent
        color: "#22000000"
    }

    Image {
        id: crown
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: bay.rail
        source: "wood-plank.png"
        fillMode: Image.Tile
        asynchronous: false
        cache: false
        z: 5
    }

    Image {
        id: foot
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: bay.rail
        source: "wood-plank.png"
        fillMode: Image.Tile
        asynchronous: false
        cache: false
        z: 5
    }

    Image {
        id: leftPost
        anchors.left: parent.left
        anchors.top: crown.bottom
        anchors.bottom: foot.top
        width: bay.post
        source: "wood-wall.png"
        fillMode: Image.Tile
        asynchronous: false
        cache: false
        z: 5
    }

    Rectangle {
        anchors.top: leftPost.top
        anchors.bottom: leftPost.bottom
        anchors.right: leftPost.right
        width: 2
        color: "#2a160c"
        z: 6
    }

    Image {
        id: rightPost
        anchors.right: parent.right
        anchors.top: crown.bottom
        anchors.bottom: foot.top
        width: bay.post
        source: "wood-wall.png"
        fillMode: Image.Tile
        asynchronous: false
        cache: false
        z: 5
    }

    Rectangle {
        anchors.top: rightPost.top
        anchors.bottom: rightPost.bottom
        anchors.left: rightPost.left
        width: 2
        color: "#2a160c"
        z: 6
    }

    Rectangle {
        anchors.left: leftPost.right
        anchors.right: rightPost.left
        anchors.top: crown.bottom
        anchors.bottom: foot.top
        color: "#7a100806"
    }

    Text {
        id: cap
        anchors.top: crown.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: 6
        color: "#f5fbff"
        font.pixelSize: 16
        font.family: "Avenir Next"
        font.letterSpacing: 1.4
        width: Math.min(implicitWidth, bay.width - 24)
        elide: Text.ElideRight
        style: Text.Outline
        styleColor: "#071018"
        text: bay.heading
        z: 6
    }

    Item {
        id: bays
        anchors.top: cap.bottom
        anchors.topMargin: 4
        anchors.left: leftPost.right
        anchors.right: rightPost.left
        anchors.bottom: foot.top
        clip: true

        Repeater {
            model: Math.max(3, Math.ceil(bays.height / Math.max(1, grid.cellHeight)) + 1)
            Item {
                width: bays.width
                height: grid.cellHeight
                y: index * grid.cellHeight - (grid.cellHeight > 0 ? (grid.contentY % grid.cellHeight) : 0)

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 22
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "#44000000" }
                        GradientStop { position: 1.0; color: "#00000000" }
                    }
                }

                Image {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 22
                    source: "wood-plank.png"
                    fillMode: Image.Tile
                    asynchronous: false
                    cache: false
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 4
                    color: "#140c08"
                    opacity: 0.65
                }
            }
        }

        GridView {
            id: grid
            objectName: "shelfGrid"
            anchors.fill: parent
            cellWidth: Math.max(168, Math.floor(width / Math.max(1, Math.floor(width / 188))))
            cellHeight: 268
            clip: false
            model: bay.works
            interactive: true
            flickableDirection: Flickable.VerticalFlick
            boundsBehavior: Flickable.StopAtBounds
            highlight: Item {}
            highlightFollowsCurrentItem: false

            delegate: Item {
                id: card
                width: grid.cellWidth
                height: grid.cellHeight

                required property var modelData
                required property int index
                readonly property string cardCid: card.modelData ? String(card.modelData.cid || "") : ""
                readonly property bool openReady: {
                    if (!bay.library || !card.modelData)
                        return false
                    var _d = bay.library.downloadedRev
                    var _k = bay.library.keptRev
                    var _dest = bay.library.destById
                    return bay.library.isOpenReady(card.modelData)
                }
                readonly property bool fetchPending: {
                    var lib = bay.library
                    var cid = card.cardCid
                    if (!lib || !cid)
                        return false
                    var open = lib.openingWork
                    if (open && String(open.cid || "") === cid
                            && (lib.holdLoading || lib.fetchProgress < 1))
                        return true
                    var j = lib.job
                    if (j && String(j.cid || "") === cid && j.kind !== "catalog")
                        return true
                    if (String(lib.bgManifestCid || "") === cid)
                        return true
                    var rw = lib.retryWorks
                    if (rw && rw[cid])
                        return true
                    var pending = lib.activeDestFetches
                    if (pending && pending[cid])
                        return true
                    return false
                }
                readonly property bool rasterPending: {
                    var app = bay.app
                    var cid = card.cardCid
                    if (!app || !cid)
                        return false
                    var reading = app.reading
                    if (!reading || String(reading.cid || "") !== cid)
                        return false
                    if (app.paintFailed || app.readingFailed)
                        return false
                    var panel = app.readerPanel
                    if (!panel || !panel.visible)
                        return false
                    if (panel.fetching)
                        return true
                    if (panel.showingPdf && !panel.textMode && !panel.pdfReady)
                        return true
                    return false
                }
                readonly property bool cardLoading: card.fetchPending && !card.openReady
                readonly property real loadPct: {
                    var lib = bay.library
                    var _rev = lib ? lib.cidProgressRev : 0
                    if (!lib || typeof lib.cidPct !== "function" || !card.fetchPending)
                        return 0
                    var book = lib.cidPct(card.cardCid)
                    if (book > 0)
                        return book
                    var open = lib.openingWork
                    if (open && String(open.cid || "") === card.cardCid
                            && lib.fetchProgress > 0)
                        return lib.fetchProgress
                    return 0
                }

                Rectangle {
                    id: sitShadow
                    width: face.width + 8
                    height: 12
                    radius: 6
                    color: "#88000000"
                    anchors.horizontalCenter: face.horizontalCenter
                    anchors.top: face.bottom
                    anchors.topMargin: -4
                    transform: Scale {
                        origin.x: sitShadow.width / 2
                        origin.y: sitShadow.height / 2
                        xScale: hover.containsMouse ? 0.92 : 1
                        yScale: 0.5
                    }
                }

                Item {
                    id: face
                    objectName: "cardFace"
                    width: 164
                    height: 196
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: hover.containsMouse ? 38 : 32

                    Rectangle {
                        z: -1
                        anchors.right: parent.right
                        anchors.rightMargin: -6
                        width: 7
                        height: parent.height
                        color: "#120c08"
                    }

                    Rectangle {
                        id: spine
                        width: 14
                        height: parent.height
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: Qt.darker(spine.cloth, 1.7) }
                            GradientStop { position: 0.4; color: spine.cloth }
                            GradientStop { position: 0.85; color: Qt.lighter(spine.cloth, 1.08) }
                            GradientStop { position: 1.0; color: Qt.darker(spine.cloth, 1.35) }
                        }
                        property color cloth: {
                            var list = bay.pal.cloth
                            return list[card.index % list.length]
                        }

                        Rectangle {
                            y: 16
                            width: parent.width
                            height: 4
                            color: "#c9a227"
                            opacity: 0.9
                        }

                        Rectangle {
                            y: parent.height - 24
                            width: parent.width
                            height: 4
                            color: "#c9a227"
                            opacity: 0.75
                        }
                    }

                    Rectangle {
                        id: cover
                        objectName: "cardCover"
                        anchors.left: spine.right
                        width: 138
                        height: parent.height
                        color: Qt.darker(spine.cloth, 1.1)
                        clip: true

                        Image {
                            id: coverArt
                            objectName: "cardCoverImage"
                            anchors.fill: parent
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: false
                            cache: false
                            visible: status === Image.Ready
                            readonly property bool useSandboxImages: !!(bay.app && bay.app.sandboxImagesActive)
                            property string coverRel: {
                                var cid = card.modelData ? card.modelData.cid : ""
                                var key = Catalog.holdName(cid)
                                if (!key || !card.modelData || card.modelData.kind === "audiobook")
                                    return ""
                                if (Catalog.extensionOf(card.modelData.filename) !== "pdf")
                                    return ""
                                return "page-" + key + "-0.png"
                            }
                            property string coverCidKey: card.modelData
                                ? (String(card.modelData.cid || "") + ":"
                                   + String(card.modelData.filename || "")) : ""
                            property string coverSrc: ""
                            property string coverSandboxUrl: ""
                            property string armedCid: ""
                            property int coverGen: 0
                            property bool coverDestroyed: false
                            property bool coverWait: false
                            property bool triedCatalogCover: false
                            property int coverTries: 0
                            property int maxCoverTries: 250  // 120 ms a try = 30 s
                            source: coverSrc
                            function releaseCoverSandbox() {
                                var prev = coverArt.coverSandboxUrl
                                coverArt.coverSandboxUrl = ""
                                coverArt.armedCid = ""
                                if (prev && coverArt.coverSrc === prev)
                                    coverArt.coverSrc = ""
                                if (prev && bay.app && typeof bay.app.releaseSandboxImageUrl === "function")
                                    bay.app.releaseSandboxImageUrl(prev)
                            }
                            function armCover() {
                                var scid = card.modelData ? Catalog.cleanText(card.modelData.cid, 200) : ""
                                // Add/announce mutates coverPng and refresh() rebuilds the
                                // shelf list. Do not drop a cover that is already showing
                                // for this same book.
                                if (scid && coverArt.armedCid === scid
                                        && coverArt.status === Image.Ready
                                        && coverArt.coverSandboxUrl) {
                                    coverWait = false
                                    return
                                }
                                coverRetry.stop()
                                coverTries = 0
                                coverWait = false
                                var gen = ++coverArt.coverGen
                                if (coverArt.useSandboxImages) {
                                    var ext = card.modelData ? Catalog.extensionOf(card.modelData.filename) : ""
                                    var isPdf = !!(scid && card.modelData && card.modelData.kind !== "audiobook"
                                                   && ext === "pdf")
                                    var isEpub = !!(scid && card.modelData && card.modelData.kind !== "audiobook"
                                                    && ext === "epub")
                                    var catalogCover = card.modelData
                                        ? Catalog.cleanText(card.modelData.cover, 200) : ""
                                    var inlineCover = card.modelData
                                        ? Catalog.cleanInlineCover(card.modelData.coverPng) : ""
                                    var onCoverDone = function (res) {
                                        var gotUrl = (res && res.ok && res.source) ? String(res.source) : ""
                                        if (coverArt.coverDestroyed || gen !== coverArt.coverGen) {
                                            if (gotUrl && bay.app && typeof bay.app.releaseSandboxImageUrl === "function")
                                                bay.app.releaseSandboxImageUrl(gotUrl)
                                            return
                                        }
                                        coverWait = false
                                        if (gotUrl) {
                                            var prev = coverArt.coverSandboxUrl
                                            coverArt.armedCid = scid
                                            coverArt.coverSandboxUrl = gotUrl
                                            coverArt.coverSrc = gotUrl
                                            if (prev && prev !== gotUrl && bay.app
                                                    && typeof bay.app.releaseSandboxImageUrl === "function")
                                                bay.app.releaseSandboxImageUrl(prev)
                                            return
                                        }
                                        if (coverArt.status === Image.Ready && coverArt.coverSandboxUrl)
                                            return
                                        if (coverArt.triedCatalogCover) {
                                            coverArt.releaseCoverSandbox()
                                            return
                                        }
                                        coverArt.triedCatalogCover = true
                                        if (useCatalogCover())
                                            return
                                        coverArt.releaseCoverSandbox()
                                    }
                                    function useCatalogCover() {
                                        if ((catalogCover || inlineCover) && bay.app
                                                && typeof bay.app.requestCatalogCover === "function") {
                                            coverWait = true
                                            bay.app.requestCatalogCover(card.modelData, onCoverDone)
                                            return true
                                        }
                                        return false
                                    }
                                    coverArt.triedCatalogCover = false
                                    // Local page/EPUB rasters beat Delivery thumbnails. If dest
                                    // raster fails, fall through to catalog cover / inline JPEG.
                                    if (isPdf && bay.app && typeof bay.app.requestSandboxPage === "function") {
                                        coverWait = true
                                        bay.app.requestSandboxPage(scid, 0, 640, onCoverDone)
                                        return
                                    }
                                    if (isEpub && bay.app && typeof bay.app.requestSandboxEpubCover === "function") {
                                        coverWait = true
                                        bay.app.requestSandboxEpubCover(scid, onCoverDone)
                                        return
                                    }
                                    if (useCatalogCover())
                                        return
                                    if (coverArt.status === Image.Ready && coverArt.coverSandboxUrl)
                                        return
                                    coverArt.releaseCoverSandbox()
                                    coverArt.coverSrc = ""
                                    coverWait = false
                                    return
                                }
                                coverArt.releaseCoverSandbox()
                                var cid = card.modelData ? card.modelData.cid : ""
                                coverSrc = coverRel
                                if (coverRel && status !== Image.Ready) {
                                    if (cid && bay.app)
                                        bay.app.paintCover(cid)
                                    coverRetry.restart()
                                }
                            }
                            Component.onCompleted: armCover()
                            Component.onDestruction: {
                                coverArt.coverDestroyed = true
                                coverArt.coverGen++
                                coverRetry.stop()
                                coverArt.releaseCoverSandbox()
                            }
                            onCoverRelChanged: armCover()
                            onCoverCidKeyChanged: armCover()
                            onUseSandboxImagesChanged: armCover()
                            onStatusChanged: {
                                var name = String(coverSrc || (coverArt.useSandboxImages ? "" : coverRel) || "")
                                console.log("parallel-shelf: Image.source=" + name
                                            + " status=" + status
                                            + " dest=" + (bay.app && !coverArt.useSandboxImages ? bay.app.pathFor(name) : ""))
                                if (status === Image.Ready) {
                                    coverRetry.stop()
                                    console.log("parallel-shelf: cover ready " + name)
                                    return
                                }
                                if (coverArt.useSandboxImages) return
                                if (!name || name.indexOf("page-") !== 0) return
                                if (coverTries >= maxCoverTries) {
                                    coverRetry.stop()
                                    return
                                }
                                if (!coverRetry.running)
                                    coverRetry.restart()
                            }
                        }

                        Connections {
                            target: bay.app
                            ignoreUnknownSignals: true
                            function onCoverRefreshRequested(cid) {
                                if (coverArt.coverDestroyed || !coverArt.useSandboxImages) return
                                if (coverArt.status === Image.Ready && coverArt.coverSandboxUrl) return
                                if (!card.modelData || String(card.modelData.cid) !== String(cid)) return
                                coverArt.armCover()
                            }
                        }

                        Timer {
                            id: coverLater
                            objectName: "coverLaterTimer"
                            interval: 20000
                            repeat: true
                            running: !!(card.modelData && card.modelData.cid)
                                     && coverArt.useSandboxImages
                                     && coverArt.status !== Image.Ready
                                     && !coverArt.coverWait
                            onTriggered: coverArt.armCover()
                        }

                        Timer {
                            id: coverRetry
                            objectName: "coverRetryTimer"
                            interval: 120
                            repeat: true
                            running: false
                            onTriggered: {
                                if (coverArt.status === Image.Ready) {
                                    stop()
                                    return
                                }
                                var cid = card.modelData ? card.modelData.cid : ""
                                var name = coverArt.coverRel
                                if (!name || name.indexOf("page-") !== 0) {
                                    stop()
                                    return
                                }
                                if (coverArt.coverTries >= coverArt.maxCoverTries) {
                                    stop()
                                    coverArt.coverSrc = ""
                                    return
                                }
                                coverArt.coverTries++
                                coverArt.coverSrc = ""
                                Qt.callLater(function () {
                                    if (!coverArt) return
                                    if (coverArt.coverRel === name
                                            && coverArt.coverTries <= coverArt.maxCoverTries
                                            && coverArt.status !== Image.Ready)
                                        coverArt.coverSrc = name
                                })
                            }
                        }

                        Column {
                            objectName: "cardCoverFallback"
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 6
                            visible: coverArt.status !== Image.Ready

                            Text {
                                width: parent.width
                                wrapMode: Text.WordWrap
                                maximumLineCount: 4
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                                color: "#f5fbff"
                                font.pixelSize: 13
                                font.family: "Georgia"
                                font.bold: true
                                text: card.modelData ? (card.modelData.title || "") : ""
                            }

                            Text {
                                width: parent.width
                                wrapMode: Text.WordWrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                                color: "#e0e8ee"
                                font.pixelSize: 11
                                font.family: "Avenir Next"
                                text: card.modelData ? (card.modelData.author || "") : ""
                            }

                            Text {
                                objectName: "cardAudioNotice"
                                width: parent.width
                                wrapMode: Text.WordWrap
                                textFormat: Text.PlainText
                                visible: !!(card.modelData && card.modelData.kind === "audiobook")
                                color: "#ffe7b3"
                                font.pixelSize: 10
                                font.family: "Avenir Next"
                                text: "Audio playback is not available in this Basecamp. Open it and use Download."
                            }
                        }
                    }

                    Rectangle {
                        anchors.fill: cover
                        z: 1
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: "#44000000" }
                            GradientStop { position: 0.18; color: "#00000000" }
                            GradientStop { position: 0.72; color: "#00000000" }
                            GradientStop { position: 1.0; color: "#33000000" }
                        }
                    }

                    Rectangle {
                        id: pages
                        anchors.left: cover.right
                        width: 10
                        height: parent.height
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: "#e8dcc0" }
                            GradientStop { position: 0.35; color: "#f6eedc" }
                            GradientStop { position: 1.0; color: "#cbb992" }
                        }

                        Repeater {
                            model: 11
                            Rectangle {
                                x: 1
                                y: 4 + index * ((pages.height - 8) / 11)
                                width: pages.width - 2
                                height: 1
                                color: "#bba67a"
                                opacity: 0.7
                            }
                        }
                    }

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: pages.right
                        anchors.bottom: parent.bottom
                        height: 5
                        color: "#1a1008"
                    }

                    Rectangle {
                        id: lezMark
                        objectName: "cardLezMark"
                        z: 3
                        visible: !!(card.modelData && card.modelData.chain)
                        // Bottom right: at top left it covered the start of the title.
                        anchors.bottom: cover.bottom
                        anchors.right: cover.right
                        anchors.bottomMargin: 10
                        anchors.rightMargin: 6
                        width: lezMarkText.implicitWidth + 8
                        height: lezMarkText.implicitHeight + 4
                        radius: 3
                        color: "#cc1b4f5a"
                        border.width: 1
                        border.color: "#88a8dce6"

                        Text {
                            id: lezMarkText
                            objectName: "cardLezMarkText"
                            anchors.centerIn: parent
                            text: "on LEZ"
                            textFormat: Text.PlainText
                            color: "#f5fbff"
                            font.pixelSize: 9
                            font.family: "Avenir Next"
                        }
                    }

                    Rectangle {
                        id: editedMark
                        objectName: "cardEditedMark"
                        z: 3
                        visible: !!(card.modelData && card.modelData.edited && !card.modelData.kept)
                        anchors.top: cover.top
                        anchors.right: cover.right
                        anchors.topMargin: 5
                        anchors.rightMargin: 5
                        width: editedMarkText.implicitWidth + 8
                        height: editedMarkText.implicitHeight + 4
                        radius: 3
                        color: "#cc071018"

                        Text {
                            id: editedMarkText
                            anchors.centerIn: parent
                            text: "edited"
                            textFormat: Text.PlainText
                            color: "#f5fbff"
                            font.pixelSize: 9
                            font.family: "Avenir Next"
                        }
                    }

                    Rectangle {
                        id: keptMark
                        objectName: "cardKeptMark"
                        z: 3
                        visible: !!(card.modelData && card.modelData.kept)
                        anchors.top: cover.top
                        anchors.right: cover.right
                        anchors.topMargin: 5
                        anchors.rightMargin: 5
                        width: keptMarkText.implicitWidth + 8
                        height: keptMarkText.implicitHeight + 4
                        radius: 3
                        color: "#cc2d5a46"
                        border.width: 1
                        border.color: "#88a8e6c8"

                        Text {
                            id: keptMarkText
                            objectName: "cardKeptMarkText"
                            anchors.centerIn: parent
                            text: "kept"
                            textFormat: Text.PlainText
                            color: "#f5fbff"
                            font.pixelSize: 9
                            font.family: "Avenir Next"
                        }
                    }

                    Item {
                        id: cardLoad
                        objectName: "cardLoadCircle"
                        width: 28
                        height: 28
                        anchors.horizontalCenter: cover.horizontalCenter
                        anchors.verticalCenter: cover.verticalCenter
                        z: 5
                        visible: card.cardLoading && card.loadPct < 0.04
                        rotation: 0

                        NumberAnimation on rotation {
                            running: cardLoad.visible
                            from: 0
                            to: 360
                            duration: 900
                            loops: Animation.Infinite
                        }

                        Canvas {
                            anchors.fill: parent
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
                                ctx.strokeStyle = "#f5fbff"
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

                    Rectangle {
                        id: cardFetchBar
                        objectName: "cardFetchBar"
                        z: 4
                        anchors.left: cover.left
                        anchors.right: cover.right
                        anchors.bottom: cover.bottom
                        anchors.bottomMargin: 8
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        height: 8
                        radius: 3
                        color: "#99071018"
                        visible: !card.openReady && card.fetchPending && !cardSaveBar.visible

                        Rectangle {
                            objectName: "cardFetchFill"
                            width: parent.width * Math.max(0.03, Math.min(1, card.loadPct))
                            height: parent.height
                            radius: 3
                            color: "#7ec8c4"
                            Behavior on width {
                                NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                            }
                        }

                        Text {
                            objectName: "cardFetchPct"
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.top
                            anchors.bottomMargin: 3
                            visible: card.loadPct > 0
                            text: Math.round(Math.max(0, Math.min(1, card.loadPct)) * 100) + "%"
                            textFormat: Text.PlainText
                            color: "#ffffff"
                            style: Text.Outline
                            styleColor: "#000000"
                            font.pixelSize: 11
                            font.family: "Avenir Next"
                            font.weight: Font.DemiBold
                        }
                    }

                    Rectangle {
                        id: cardSaveBar
                        objectName: "cardSaveBar"
                        z: 2
                        anchors.left: cover.left
                        anchors.right: cover.right
                        anchors.bottom: cover.bottom
                        anchors.bottomMargin: 8
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        height: 6
                        radius: 2
                        color: "#66ffffff"
                        visible: bay.library && bay.library.saveBusy && bay.app
                                 && bay.app.saving && card.modelData
                                 && bay.app.saving.id === card.modelData.id

                        Rectangle {
                            objectName: "cardSaveFill"
                            width: parent.width * Math.max(0.03, Math.min(1, bay.library.saveProgress))
                            height: parent.height
                            radius: 2
                            color: bay.pal.teal
                            Behavior on width {
                                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                            }
                        }
                    }
                }

                Rectangle {
                    id: hoverLabel
                    objectName: "cardHoverLabel"
                    visible: hover.containsMouse
                    z: 12
                    anchors.left: face.left
                    anchors.right: face.right
                    anchors.top: face.top
                    height: hoverCol.height + 12
                    color: "#f2071018"
                    radius: 2

                    Column {
                        id: hoverCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.leftMargin: 6
                        anchors.rightMargin: 6
                        anchors.topMargin: 6
                        spacing: 2

                        Text {
                            objectName: "cardHoverTitle"
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            textFormat: Text.PlainText
                            color: "#ffffff"
                            style: Text.Outline
                            styleColor: "#000000"
                            font.pixelSize: 14
                            font.family: "Avenir Next"
                            font.weight: Font.DemiBold
                            text: card.modelData ? (card.modelData.title || "") : ""
                        }

                        Text {
                            objectName: "cardHoverAuthor"
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            textFormat: Text.PlainText
                            color: "#ffffff"
                            style: Text.Outline
                            styleColor: "#000000"
                            font.pixelSize: 14
                            font.family: "Avenir Next"
                            text: card.modelData ? (card.modelData.author || "") : ""
                        }
                    }
                }

                MouseArea {
                    id: hover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    z: 20
                    onClicked: {
                        if (bay.app)
                            bay.app.open(bay.library.filledWork(card.modelData) || card.modelData)
                    }
                }

                Text {
                    objectName: "cardSize"
                    visible: false
                    text: Catalog.sizeLabel(card.modelData.size)
                }
            }
        }

        Column {
            objectName: "shelfEmptyBlock"
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.max(0, parent.width - 24)
            y: Math.max(0, (Math.min(parent.height, grid.cellHeight - 22) - height) / 2)
            spacing: 12
            visible: bay.works.length === 0 && (bay.emptyLine.length > 0 || bay.syncing || bay.canRetry
                                                || bay.actionText.length > 0)
            z: 2

            Item {
                objectName: "shelfLoadCircle"
                width: 32
                height: 32
                anchors.horizontalCenter: parent.horizontalCenter
                visible: bay.syncing
                rotation: 0

                NumberAnimation on rotation {
                    running: visible
                    from: 0
                    to: 360
                    duration: 900
                    loops: Animation.Infinite
                }

                Canvas {
                    anchors.fill: parent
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
                        ctx.strokeStyle = "#f5fbff"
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

            Text {
                objectName: "shelfEmptyLine"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                visible: bay.emptyLine.length > 0
                color: "#f5fbff"
                style: Text.Outline
                styleColor: "#071018"
                font.pixelSize: 14
                font.family: "Avenir Next"
                text: bay.emptyLine
            }

            ShelfButton {
                objectName: "shelfActionButton"
                visible: bay.actionText.length > 0 && !bay.canRetry
                anchors.horizontalCenter: parent.horizontalCenter
                pal: bay.app ? bay.app.roomPal : bay.pal
                primary: true
                text: bay.actionText
                onClicked: bay.actionRequested()
            }

            Rectangle {
                objectName: "shelfRetryButton"
                visible: bay.canRetry
                width: Math.max(72, retryLabel.implicitWidth + 22)
                height: 28
                radius: 6
                color: "#f5fbff"
                anchors.horizontalCenter: parent.horizontalCenter

                Text {
                    id: retryLabel
                    anchors.centerIn: parent
                    text: "Retry"
                    color: "#1c120c"
                    font.pixelSize: 13
                    font.family: "Avenir Next"
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: bay.retryRequested()
                }
            }
        }
    }
}

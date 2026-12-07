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

                Row {
                    id: cardActions
                    objectName: "cardActions"
                    z: 6
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 10
                    spacing: 12

                    Text {
                        id: cardEditBtn
                        objectName: "cardEditButton"
                        color: "#f5fbff"
                        font.pixelSize: 11
                        font.family: "Avenir Next"
                        font.bold: true
                        style: Text.Outline
                        styleColor: "#071018"
                        text: "Edit"
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -4
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (bay.app && typeof bay.app.openEdit === "function")
                                    bay.app.openEdit(card.modelData)
                            }
                        }
                    }

                    Text {
                        id: cardStopBtn
                        objectName: "cardStopSharingButton"
                        visible: !!(bay.library && bay.library.isMine(card.modelData))
                        color: "#ffd6c2"
                        font.pixelSize: 11
                        font.family: "Avenir Next"
                        font.bold: true
                        style: Text.Outline
                        styleColor: "#071018"
                        text: "Stop sharing"
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -4
                            enabled: cardStopBtn.visible && !(bay.library && bay.library.stoppingShare)
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (bay.app && typeof bay.app.openStopSharing === "function")
                                    bay.app.openStopSharing(card.modelData)
                            }
                        }
                    }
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
                                ? (String(card.modelData.cid || "") + ":" + String(card.modelData.filename || "")) : ""
                            property string coverSrc: ""
                            property string coverSandboxUrl: ""
                            property int coverGen: 0
                            property bool coverDestroyed: false
                            property int coverTries: 0
                            property int maxCoverTries: 250  // 120 ms a try = 30 s
                            source: coverSrc
                            function releaseCoverSandbox() {
                                var prev = coverArt.coverSandboxUrl
                                coverArt.coverSandboxUrl = ""
                                if (prev && coverArt.coverSrc === prev)
                                    coverArt.coverSrc = ""
                                if (prev && bay.app && typeof bay.app.releaseSandboxImageUrl === "function")
                                    bay.app.releaseSandboxImageUrl(prev)
                            }
                            function armCover() {
                                coverRetry.stop()
                                coverTries = 0
                                var gen = ++coverArt.coverGen
                                if (coverArt.useSandboxImages) {
                                    var scid = card.modelData ? Catalog.cleanText(card.modelData.cid, 200) : ""
                                    var ext = card.modelData ? Catalog.extensionOf(card.modelData.filename) : ""
                                    var isPdf = !!(scid && card.modelData && card.modelData.kind !== "audiobook"
                                                   && ext === "pdf")
                                    var isEpub = !!(scid && card.modelData && card.modelData.kind !== "audiobook"
                                                    && ext === "epub")
                                    if (!isPdf && !isEpub) {
                                        coverArt.releaseCoverSandbox()
                                        coverArt.coverSrc = ""
                                        return
                                    }
                                    var onCoverDone = function (res) {
                                        var gotUrl = (res && res.ok && res.source) ? String(res.source) : ""
                                        if (coverArt.coverDestroyed || gen !== coverArt.coverGen) {
                                            if (gotUrl && bay.app && typeof bay.app.releaseSandboxImageUrl === "function")
                                                bay.app.releaseSandboxImageUrl(gotUrl)
                                            return
                                        }
                                        if (gotUrl) {
                                            var prev = coverArt.coverSandboxUrl
                                            coverArt.coverSandboxUrl = gotUrl
                                            coverArt.coverSrc = gotUrl
                                            if (prev && bay.app && typeof bay.app.releaseSandboxImageUrl === "function")
                                                bay.app.releaseSandboxImageUrl(prev)
                                            return
                                        }
                                        coverArt.releaseCoverSandbox()
                                    }
                                    if (isPdf && bay.app && typeof bay.app.requestSandboxPage === "function")
                                        bay.app.requestSandboxPage(scid, 0, 640, onCoverDone)
                                    else if (isEpub && bay.app && typeof bay.app.requestSandboxEpubCover === "function")
                                        bay.app.requestSandboxEpubCover(scid, onCoverDone)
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
                                text: "Audio playback is not available in this Basecamp. Use Download below."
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

                    MouseArea {
                        id: hover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (bay.app)
                                bay.app.open(bay.library.filledWork(card.modelData) || card.modelData)
                        }
                    }

                    Rectangle {
                        id: lezMark
                        objectName: "cardLezMark"
                        z: 3
                        visible: !!(card.modelData && card.modelData.chain)
                        anchors.top: cover.top
                        anchors.left: cover.left
                        anchors.topMargin: 5
                        anchors.leftMargin: 5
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
                        visible: !!(card.modelData && card.modelData.edited)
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

                Text {
                    objectName: "downloadButton"
                    property bool savingThis: !!(bay.library && bay.library.saveBusy && bay.app
                                                 && bay.app.saving && card.modelData
                                                 && bay.app.saving.id === card.modelData.id)
                    z: 6
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 4
                    color: "#f5fbff"
                    font.pixelSize: 13
                    font.family: "Avenir Next"
                    font.bold: true
                    style: Text.Outline
                    styleColor: "#071018"
                    opacity: (bay.library && bay.library.saveBusy && !savingThis) ? 0.55 : 1
                    text: {
                        if (savingThis) return "Downloading…"
                        var mb = Catalog.sizeLabel(card.modelData.size)
                        return mb ? "Download(" + mb + ")" : "Download"
                    }
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -6
                        enabled: !(bay.library && bay.library.saveBusy)
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (bay.app)
                                bay.app.download(bay.library.filledWork(card.modelData) || card.modelData)
                        }
                    }
                }

                Text {
                    objectName: "cardSize"
                    visible: false
                    text: Catalog.sizeLabel(card.modelData.size)
                }
            }
        }

        Text {
            objectName: "shelfEmptyLine"
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.max(0, parent.width - 24)
            y: Math.max(0, (Math.min(parent.height, grid.cellHeight - 22) - height) / 2)
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            visible: bay.works.length === 0 && bay.emptyLine.length > 0
            color: "#f5fbff"
            style: Text.Outline
            styleColor: "#071018"
            font.pixelSize: 14
            font.family: "Avenir Next"
            text: bay.emptyLine
            z: 2
        }
    }
}

import QtQuick 2.15
import "catalog.js" as Catalog
import "palette.js" as Palette

Item {
    id: spine
    objectName: "bookSpine"

    property var work: null
    property var pal: null
    property int slotHeight: 214
    property int shelfRowHeight: 268
    property int baseBottomMargin: 32
    property int hoverLift: 6
    property bool fetchPending: false
    property bool openReady: false
    property real loadPct: 0
    property bool saving: false
    property real saveProgress: 0

    readonly property bool hovered: area.containsMouse
    readonly property string workCid: work && work.cid ? String(work.cid) : ""
    readonly property string titleText: work ? Catalog.cleanText(work.title || work.filename, Catalog.TITLE_MAX) : ""
    readonly property string authorText: work ? Catalog.cleanText(work.author, Catalog.AUTHOR_MAX) : ""
    readonly property string authorSurname: Catalog.spineAuthorLabel(authorText)
    readonly property int spineWidthPx: Catalog.spineWidth(work)
    readonly property real heightRatio: Catalog.spineHeightRatio(work)
    readonly property int spineHeightPx: Math.round(slotHeight * heightRatio)
    readonly property var clothPalette: (pal && pal.spineCloth && pal.spineCloth.length)
                                        ? pal.spineCloth : Palette.spineCloth()
    readonly property string clothHex: Catalog.spineClothColor(work, clothPalette)
    readonly property color clothColor: clothHex
    readonly property color inkColor: Palette.contrastInk(clothHex)
    readonly property color giltColor: Palette.spineGiltColor(clothHex)
    readonly property alias body: spineBody

    signal clicked()
    signal hoverChanged(bool isHovered)

    width: spineWidthPx
    height: shelfRowHeight
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: Catalog.spineAccessibleName(work)

    Keys.onReturnPressed: spine.clicked()
    Keys.onEnterPressed: spine.clicked()
    Keys.onSpacePressed: spine.clicked()

    Rectangle {
        id: sitShadow
        width: spineBody.width + 4
        height: 10
        radius: 5
        color: "#88000000"
        anchors.horizontalCenter: spineBody.horizontalCenter
        anchors.top: spineBody.bottom
        anchors.topMargin: -4
        transform: Scale {
            origin.x: sitShadow.width / 2
            origin.y: sitShadow.height / 2
            xScale: spine.hovered ? 0.92 : 1
            yScale: 0.5
        }
    }

    Rectangle {
        id: spineBody
        objectName: "bookSpineBody"
        width: parent.width
        height: spine.spineHeightPx
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: spine.hovered ? (spine.baseBottomMargin + spine.hoverLift) : spine.baseBottomMargin
        radius: 2
        color: spine.clothColor
        border.width: spine.activeFocus ? 2 : 1
        border.color: spine.activeFocus ? "#f5fbff" : Qt.darker(spine.clothColor, 1.55)
        clip: true

        // Subtle cylindrical cloth shading so neighbouring spines read as distinct books.
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "#44000000" }
                GradientStop { position: 0.24; color: "#1cffffff" }
                GradientStop { position: 0.55; color: "#00000000" }
                GradientStop { position: 1.0; color: "#38000000" }
            }
        }

        // Thin light bands near the top and bottom of the spine (gilt lines).
        Rectangle {
            id: topGilt
            objectName: "spineTopGilt"
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 2
            anchors.rightMargin: 2
            y: 12
            height: 2
            color: spine.giltColor
            opacity: 0.85
        }

        Rectangle {
            id: bottomGilt
            objectName: "spineBottomGilt"
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 2
            anchors.rightMargin: 2
            y: parent.height - 14
            height: 2
            color: spine.giltColor
            opacity: 0.85
        }

        Item {
            id: rotatedSlot
            width: Math.max(0, spineBody.height - 38)
            height: Math.max(0, spineBody.width - 6)
            anchors.centerIn: parent
            rotation: 90

            ShelfText {
                id: authorEl
                objectName: "spineAuthor"
                visible: spine.authorSurname.length > 0 && rotatedSlot.width >= 70
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, Math.floor(parent.width * 0.34))
                text: spine.authorSurname
                textFormat: Text.PlainText
                elide: Text.ElideRight
                maximumLineCount: 1
                color: spine.inkColor
                opacity: 0.85
                font.pixelSize: 10
            }

            Text {
                id: titleEl
                objectName: "spineTitle"
                anchors.left: parent.left
                anchors.right: authorEl.visible ? authorEl.left : parent.right
                anchors.rightMargin: authorEl.visible ? 8 : 0
                anchors.verticalCenter: parent.verticalCenter
                text: spine.titleText
                textFormat: Text.PlainText
                elide: Text.ElideRight
                maximumLineCount: 1
                color: spine.inkColor
                font.pixelSize: spine.spineWidthPx >= 42 ? 13 : 12
                font.family: "Georgia"
                font.bold: true
            }
        }

        Rectangle {
            objectName: "spineProgressBar"
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: 3
            anchors.rightMargin: 3
            anchors.bottomMargin: 4
            height: 4
            radius: 2
            color: "#99071018"
            visible: (!spine.openReady && spine.fetchPending) || spine.saving

            Rectangle {
                height: parent.height
                radius: 2
                color: spine.saving ? (spine.pal ? spine.pal.teal : "#6a838b") : "#7ec8c4"
                width: parent.width * Math.max(0.06, Math.min(1, spine.saving ? spine.saveProgress : spine.loadPct))
            }
        }
    }

    // Covers the full spine slot so lifting spineBody on hover never moves the
    // hit box away from the pointer.
    MouseArea {
        id: area
        objectName: "spineMouseArea"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: 12
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 26
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        z: 10
        onContainsMouseChanged: spine.hoverChanged(containsMouse)
        onClicked: spine.clicked()
    }

    Component.onDestruction: {
        if (spine.hovered)
            spine.hoverChanged(false)
    }
}

import QtQuick 2.15

Item {
    id: box

    property string text: ""
    property bool primary: false
    property bool active: false
    property bool compact: false
    property var pal
    property alias color: face.color
    property alias radius: face.radius

    signal clicked()

    implicitWidth: Math.max(44, label.implicitWidth + (compact ? 18 : 28))
    implicitHeight: 44
    width: implicitWidth
    height: implicitHeight
    opacity: enabled ? 1 : 0.45
    activeFocusOnTab: true

    Keys.onReturnPressed: box.clicked()
    Keys.onSpacePressed: box.clicked()

    Rectangle {
        id: face
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: box.compact ? 28 : 36
        radius: 6
        color: box.primary ? (area.pressed ? box.pal.tealDeep : box.pal.teal)
                           : ((box.active || area.containsMouse) ? box.pal.paperDeep : "transparent")
        border.width: box.activeFocus ? 2 : 1
        border.color: box.activeFocus ? box.pal.ink : (box.primary ? box.pal.teal : (box.active ? box.pal.teal : box.pal.line))

        Text {
            id: label
            anchors.centerIn: parent
            text: box.text
            textFormat: Text.PlainText
            color: box.primary ? box.pal.white : box.pal.ink
            font.pixelSize: box.compact ? 12 : 13
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: box.clicked()
    }
}

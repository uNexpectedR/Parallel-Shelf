import QtQuick 2.15

FocusScope {
    id: box

    property alias text: input.text
    property alias maximumLength: input.maximumLength
    property alias cursorPosition: input.cursorPosition
    property alias input: input
    readonly property bool editing: input.activeFocus
    property bool wrap: false
    property bool captureNavKeys: false
    property string placeholder: ""
    property var pal

    signal accepted()
    signal upPressed()
    signal downPressed()
    signal escapePressed()

    function focusInput() {
        input.forceActiveFocus()
    }

    height: wrap ? Math.max(38, input.contentHeight + 18) : 38

    Rectangle {
        anchors.fill: parent
        radius: 6
        color: box.pal ? box.pal.white : "#fffcf7"
        border.width: input.activeFocus ? 2 : 1
        border.color: input.activeFocus ? (box.pal ? box.pal.teal : "#6a838b")
                                        : (box.pal ? box.pal.line : "#d5cec0")
    }

    TextInput {
        id: input
        objectName: box.objectName ? box.objectName + ".input" : ""
        focus: true
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        verticalAlignment: box.wrap ? TextInput.AlignTop : TextInput.AlignVCenter
        anchors.topMargin: box.wrap ? 8 : 0
        color: box.pal ? box.pal.ink : "#1c2321"
        selectionColor: box.pal ? box.pal.teal : "#6a838b"
        font.pixelSize: 14
        clip: true
        wrapMode: box.wrap ? TextInput.WrapAnywhere : TextInput.NoWrap
        selectByMouse: true
        activeFocusOnTab: true
        onAccepted: box.accepted()
        Keys.onDownPressed: function (event) {
            if (box.captureNavKeys) {
                box.downPressed()
                event.accepted = true
            } else {
                event.accepted = false
            }
        }
        Keys.onUpPressed: function (event) {
            if (box.captureNavKeys) {
                box.upPressed()
                event.accepted = true
            } else {
                event.accepted = false
            }
        }
        Keys.onEscapePressed: function (event) {
            if (box.captureNavKeys) {
                box.escapePressed()
                event.accepted = true
            } else {
                event.accepted = false
            }
        }
    }

    Text {
        anchors.fill: input
        verticalAlignment: box.wrap ? Text.AlignTop : Text.AlignVCenter
        text: box.placeholder
        textFormat: Text.PlainText
        color: box.pal ? box.pal.mute : "#5c675f"
        font.pixelSize: 14
        elide: Text.ElideRight
        visible: input.text.length === 0
    }
}

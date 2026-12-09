import QtQuick 2.15

// Confirm dialog for stopping a user's own shared work.
Rectangle {
    id: panel
    objectName: "shelf.stop.dialog"

    property var pal
    property var work: null
    property bool busy: false
    property bool finished: false
    property string resultText: ""
    property bool resultOk: true

    property alias confirmButton: confirmBtn
    property alias cancelButton: cancelBtn
    property alias closeButton: closeBtn
    property alias resultLabel: resultMsg

    signal confirmRequested(var work)
    signal cancelRequested()
    signal closeRequested()

    width: Math.min((parent ? parent.width : 492) - 32, 460)
    height: form.height + 44
    radius: 10
    color: pal.white
    border.color: pal.line

    MouseArea {
        z: -1
        anchors.fill: parent
    }

    Column {
        id: form
        x: 22
        y: 22
        width: parent.width - 44
        spacing: 12

        Text {
            text: "Stop sharing"
            color: panel.pal.ink
            font.pixelSize: 20
            font.family: "Georgia"
        }

        Text {
            objectName: "shelf.stop.body"
            width: parent.width
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            color: panel.pal.ink
            font.pixelSize: 13
            text: "Stop sharing “" + (panel.work ? (panel.work.title || "") : "")
                  + "”? It leaves your shelf and this computer stops serving the file. People who already downloaded it keep their copy, and apps that already listed it may still show it."
                  + ((panel.work && panel.work.chain)
                     ? " The copy on LEZ is permanent and cannot be removed; this only stops your computer serving it."
                     : "")
        }

        Text {
            id: resultMsg
            objectName: "shelf.stop.result"
            width: parent.width
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            color: panel.resultOk ? panel.pal.tealDeep : panel.pal.ink
            font.pixelSize: 12
            visible: panel.resultText.length > 0
            text: panel.resultText
        }

        Item {
            width: parent.width
            height: 36

            ShelfButton {
                id: cancelBtn
                objectName: "shelf.stop.cancel"
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                pal: panel.pal
                visible: !panel.finished
                enabled: !panel.busy
                text: "Cancel"
                onClicked: panel.cancelRequested()
            }

            ShelfButton {
                id: confirmBtn
                objectName: "shelf.stop.confirm"
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                pal: panel.pal
                primary: true
                visible: !panel.finished
                enabled: !panel.busy
                text: panel.busy ? "Stopping…" : "Stop sharing"
                onClicked: {
                    if (panel.work)
                        panel.confirmRequested(panel.work)
                }
            }

            ShelfButton {
                id: closeBtn
                objectName: "shelf.stop.close"
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                pal: panel.pal
                primary: true
                visible: panel.finished
                text: "Close"
                onClicked: panel.closeRequested()
            }
        }
    }
}

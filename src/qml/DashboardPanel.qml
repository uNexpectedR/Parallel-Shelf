import QtQuick 2.15

// Two-tab shelf Dashboard: book states, plus the existing copyable Sync log.
Item {
    id: panel
    objectName: "shelf.dashboard.panel"

    property var pal
    property var yours: []
    property var others: []
    property string logText: ""
    property string tab: "dashboard"
    readonly property string uiFont: "Avenir Next"
    readonly property string titleFont: "Georgia"

    signal closeRequested()
    signal openRequested(var work)
    signal downloadRequested(var work)
    signal stopRequested(var work)
    signal copyLogRequested()

    function setTab(name) {
        panel.tab = name === "logs" ? "logs" : "dashboard"
    }

    Rectangle {
        anchors.fill: parent
        color: panel.pal.paper
        radius: 10
    }

    Column {
        id: chrome
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: 22
        anchors.rightMargin: 22
        anchors.topMargin: 18
        spacing: 16

        Item {
            width: parent.width
            height: 32

            Text {
                text: "Dashboard"
                color: panel.pal.ink
                font.pixelSize: 24
                font.family: panel.titleFont
                anchors.verticalCenter: parent.verticalCenter
            }

            Text {
                objectName: "shelf.dashboard.close"
                text: "Close"
                color: panel.pal.tealDeep
                font.pixelSize: 14
                font.family: panel.uiFont
                font.underline: true
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -8
                    cursorShape: Qt.PointingHandCursor
                    onClicked: panel.closeRequested()
                }
            }
        }

        Rectangle {
            width: parent.width
            height: 40
            radius: 10
            color: panel.pal.paperDeep
            border.width: 1
            border.color: panel.pal.line

            Row {
                anchors.fill: parent
                anchors.margins: 4
                spacing: 4

                Rectangle {
                    objectName: "shelf.dashboard.tab.dashboard"
                    width: (parent.width - 4) / 2
                    height: parent.height
                    radius: 8
                    color: panel.tab === "dashboard" ? panel.pal.white : "transparent"
                    border.width: panel.tab === "dashboard" ? 1 : 0
                    border.color: panel.pal.line
                    Text {
                        anchors.centerIn: parent
                        text: "Dashboard"
                        color: panel.pal.ink
                        font.pixelSize: 14
                        font.family: panel.uiFont
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: panel.setTab("dashboard")
                    }
                }

                Rectangle {
                    objectName: "shelf.dashboard.tab.logs"
                    width: (parent.width - 4) / 2
                    height: parent.height
                    radius: 8
                    color: panel.tab === "logs" ? panel.pal.white : "transparent"
                    border.width: panel.tab === "logs" ? 1 : 0
                    border.color: panel.pal.line
                    Text {
                        anchors.centerIn: parent
                        text: "Logs"
                        color: panel.pal.ink
                        font.pixelSize: 14
                        font.family: panel.uiFont
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: panel.setTab("logs")
                    }
                }
            }
        }
    }

    Item {
        id: dashboardPage
        objectName: "shelf.dashboard.page"
        visible: panel.tab === "dashboard"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: chrome.bottom
        anchors.bottom: parent.bottom
        anchors.leftMargin: 22
        anchors.rightMargin: 22
        anchors.topMargin: 16
        anchors.bottomMargin: 18

        Flickable {
            anchors.fill: parent
            clip: true
            contentWidth: width
            contentHeight: lists.height
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick

            Column {
                id: lists
                width: parent.width
                spacing: 22

                Column {
                    width: parent.width
                    spacing: 8

                    Text {
                        text: "Yours"
                        color: panel.pal.ink
                        font.pixelSize: 16
                        font.family: panel.titleFont
                    }

                    Repeater {
                        objectName: "shelf.dashboard.yours"
                        model: panel.yours
                        delegate: dashRow
                    }

                    Text {
                        visible: !(panel.yours && panel.yours.length)
                        width: parent.width
                        wrapMode: Text.WordWrap
                        textFormat: Text.PlainText
                        color: panel.pal.mute
                        font.pixelSize: 13
                        font.family: panel.uiFont
                        text: "Nothing of yours yet. Use Add to the shelf to share a book."
                    }
                }

                Column {
                    width: parent.width
                    spacing: 8

                    Text {
                        text: "Parallel"
                        color: panel.pal.ink
                        font.pixelSize: 16
                        font.family: panel.titleFont
                    }

                    Repeater {
                        objectName: "shelf.dashboard.others"
                        model: panel.others
                        delegate: dashRow
                    }

                    Text {
                        visible: !(panel.others && panel.others.length)
                        width: parent.width
                        wrapMode: Text.WordWrap
                        textFormat: Text.PlainText
                        color: panel.pal.mute
                        font.pixelSize: 13
                        font.family: panel.uiFont
                        text: "No books from others yet."
                    }
                }
            }
        }
    }

    Item {
        id: logsPage
        objectName: "shelf.dashboard.logsPage"
        visible: panel.tab === "logs"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: chrome.bottom
        anchors.bottom: parent.bottom
        anchors.leftMargin: 22
        anchors.rightMargin: 22
        anchors.topMargin: 16
        anchors.bottomMargin: 18

        Text {
            id: copySyncLogBtn
            objectName: "shelf.copySyncLog"
            z: 2
            anchors.right: parent.right
            anchors.top: parent.top
            color: panel.pal.tealDeep
            font.pixelSize: 14
            font.family: panel.uiFont
            font.underline: true
            text: "Copy"
            MouseArea {
                anchors.fill: parent
                anchors.margins: -8
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    syncLogView.selectAll()
                    syncLogView.copy()
                    syncLogView.deselect()
                    syncLogView.cursorPosition = syncLogView.length
                    panel.copyLogRequested()
                }
            }
        }

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: copySyncLogBtn.bottom
            anchors.bottom: parent.bottom
            anchors.topMargin: 10
            radius: 10
            color: panel.pal.white
            border.color: panel.pal.line
            border.width: 1
            clip: true

            Flickable {
                id: syncLogFlick
                anchors.fill: parent
                anchors.margins: 12
                clip: true
                contentWidth: width
                contentHeight: syncLogView.contentHeight
                boundsBehavior: Flickable.StopAtBounds

                TextEdit {
                    id: syncLogView
                    objectName: "shelf.syncLog"
                    width: syncLogFlick.width
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.Wrap
                    color: panel.pal.ink
                    font.pixelSize: 12
                    font.family: "Menlo"
                    text: panel.logText
                    onTextChanged: {
                        if (syncLogFlick.contentHeight > syncLogFlick.height)
                            syncLogFlick.contentY = syncLogFlick.contentHeight - syncLogFlick.height
                    }
                }
            }
        }
    }

    Component {
        id: dashRow
        Item {
            width: lists.width
            height: rowBody.height + 14

            required property var modelData
            required property int index
            readonly property bool canStop: !!(modelData && modelData.canStop)
            readonly property bool hasWork: !!(modelData && modelData.work && modelData.work.cid)
            // Narrow: title and author get the full width, the buttons go
            // on their own line under them instead of squeezing the title
            // down to "Farewell…".
            readonly property bool stacked: width < 560

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 1
                color: panel.pal.line
                visible: index > 0
            }

            Item {
                id: rowBody
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.topMargin: 12
                height: stacked ? rowTexts.height + 8 + rowActions.height
                                : Math.max(rowTexts.height, rowActions.height)

                Column {
                    id: rowTexts
                    objectName: "shelf.dashboard.rowTexts"
                    anchors.left: parent.left
                    anchors.right: stacked ? parent.right : rowActions.left
                    anchors.rightMargin: stacked ? 0 : 14
                    anchors.top: stacked ? parent.top : undefined
                    anchors.verticalCenter: stacked ? undefined : parent.verticalCenter
                    spacing: 4

                    Item {
                        width: parent.width
                        height: Math.max(rowTitle.implicitHeight, keptMark.height)

                        Text {
                            id: rowTitle
                            anchors.left: parent.left
                            anchors.right: keptMark.visible ? keptMark.left : parent.right
                            anchors.rightMargin: keptMark.visible ? 8 : 0
                            anchors.verticalCenter: parent.verticalCenter
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            color: panel.pal.ink
                            font.pixelSize: 16
                            font.family: panel.titleFont
                            text: modelData && modelData.title ? String(modelData.title) : ""
                        }

                        Rectangle {
                            id: keptMark
                            objectName: "shelf.dashboard.keptMark"
                            visible: !!(modelData && modelData.kept)
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: keptMarkText.implicitWidth + 8
                            height: keptMarkText.implicitHeight + 4
                            radius: 3
                            color: "#cc2d5a46"
                            border.width: 1
                            border.color: "#88a8e6c8"

                            Text {
                                id: keptMarkText
                                objectName: "shelf.dashboard.keptMarkText"
                                anchors.centerIn: parent
                                text: "kept"
                                textFormat: Text.PlainText
                                color: "#f5fbff"
                                font.pixelSize: 9
                                font.family: "Avenir Next"
                            }
                        }
                    }

                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        color: panel.pal.mute
                        font.pixelSize: 13
                        font.family: panel.uiFont
                        text: {
                            var author = modelData && modelData.author ? String(modelData.author) : ""
                            var state = modelData && modelData.state ? String(modelData.state) : ""
                            if (author && state)
                                return author + "  ·  " + state
                            return author || state
                        }
                    }
                }

                Row {
                    id: rowActions
                    anchors.right: stacked ? undefined : parent.right
                    anchors.left: stacked ? parent.left : undefined
                    anchors.top: stacked ? rowTexts.bottom : undefined
                    anchors.topMargin: stacked ? 8 : 0
                    anchors.verticalCenter: stacked ? undefined : parent.verticalCenter
                    spacing: 8

                    ShelfButton {
                        objectName: "shelf.dashboard.open"
                        pal: panel.pal
                        compact: true
                        visible: hasWork
                        text: "Open"
                        onClicked: {
                            if (modelData && modelData.work)
                                panel.openRequested(modelData.work)
                        }
                    }

                    ShelfButton {
                        objectName: "shelf.dashboard.download"
                        pal: panel.pal
                        compact: true
                        visible: hasWork
                        text: "Download"
                        onClicked: {
                            if (modelData && modelData.work)
                                panel.downloadRequested(modelData.work)
                        }
                    }

                    ShelfButton {
                        objectName: "shelf.dashboard.stop"
                        pal: panel.pal
                        compact: true
                        visible: canStop
                        text: "Stop sharing"
                        onClicked: {
                            if (modelData && modelData.work)
                                panel.stopRequested(modelData.work)
                        }
                    }
                }
            }
        }
    }
}

import QtQuick 2.15

// Two-tab shelf Dashboard: book states, plus the existing copyable Sync log.
Item {
    id: panel
    objectName: "shelf.dashboard.panel"

    property var pal
    property var yours: []
    property var others: []
    property var drop: null             // DropFolder.qml
    property int dropCount: -1          // books in the drop folder, counted before it is turned on; -1: not asked
    property string logText: ""
    // Rows { id, text, details }; a row with details opens on click.
    property var logRows: []
    // Copy takes this (rows with their details) when set.
    property string logCopyText: ""
    property var openLogRows: ({})
    // Search: filters the book lists and the log rows as you type.
    property string query: ""
    readonly property var shownYours: panel.filterRows(panel.yours, panel.query)
    readonly property var shownOthers: panel.filterRows(panel.others, panel.query)

    function rowText(r) {
        if (!r) return ""
        var out = []
        for (var k in r) {
            var v = r[k]
            if (typeof v === "string" || typeof v === "number") out.push(String(v))
        }
        var w = r.work
        if (w && typeof w === "object")
            out.push(String(w.title || ""), String(w.author || ""), String(w.filename || ""))
        return out.join(" ").toLowerCase()
    }

    // Every word typed must appear somewhere in the row.
    function filterRows(list, q) {
        list = list || []
        var words = String(q || "").toLowerCase().split(/\s+/).filter(function (t) { return t.length > 0 })
        if (!words.length) return list
        return list.filter(function (r) {
            var t = panel.rowText(r)
            for (var i = 0; i < words.length; i++)
                if (t.indexOf(words[i]) < 0) return false
            return true
        })
    }
    property string tab: "dashboard"
    readonly property string uiFont: "Public Sans"
    readonly property string titleFont: "Georgia"

    signal closeRequested()
    signal openRequested(var work)
    signal downloadRequested(var work)
    signal stopRequested(var work)
    signal copyLogRequested()

    // Up/Down arrow keys scroll whichever tab is showing.
    function scrollByKey(dir) {
        var f = tab === "dashboard" ? listsFlick : syncLogList
        if (!f) return false
        var maxY = Math.max(0, f.contentHeight - f.height)
        if (maxY <= 0) return false
        var top = f.originY !== undefined ? f.originY : 0
        f.contentY = Math.max(top, Math.min(top + maxY, f.contentY + dir * 48))
        return true
    }

    function dropText() {
        var d = panel.drop
        if (!d) return ""
        function books(n) { return n === 1 ? "1 book" : n + " books" }
        if (panel.dropCount >= 0)
            return "Everyone will be able to get every book you put in this folder. "
                + (panel.dropCount ? books(panel.dropCount) + (panel.dropCount === 1 ? " is" : " are") + " in it now."
                                   : "No books are in it now. If the folder is not there yet, make it: " + d.folder)
        if (!d.on)
            return "Put books in the folder “" + d.folderName + "” in your home folder, also over SSH, and they are shared by themselves while Parallel Shelf is open. "
                + "Made for a computer that is always on."
        var parts = ["On", books(d.added) + " added"]
        if (d.skipped) parts.push(d.skipped + " skipped")
        if (d.queue.length || d.job) parts.push((d.queue.length + (d.job ? 1 : 0)) + " waiting" + (d.library.addFormOpen ? " until you close the Add window" : ""))
        return [parts.join("  ·  ")].concat(d.problems.map(function (p) { return p.name + ": " + p.why })).join("\n")
    }

    onVisibleChanged: dropCount = -1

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

        ShelfField {
            id: dashSearch
            objectName: "shelf.dashboard.search"
            width: parent.width
            pal: panel.pal
            placeholder: panel.tab === "logs" ? "Search the log (books, calls, errors)"
                                              : "Search books (title, author, state)"
            onTextChanged: panel.query = text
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
            id: listsFlick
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
                    objectName: "shelf.dashboard.drop"
                    visible: !!panel.drop && !panel.query
                    width: parent.width
                    spacing: 8

                    Text {
                        text: "Drop folder"
                        color: panel.pal.ink
                        font.pixelSize: 16
                        font.family: panel.titleFont
                    }
                    Text {
                        objectName: "shelf.dashboard.dropText"
                        width: parent.width
                        wrapMode: Text.WordWrap
                        textFormat: Text.PlainText
                        color: panel.pal.mute
                        font.pixelSize: 13
                        font.family: panel.uiFont
                        text: panel.dropText()
                    }
                    Row {
                        spacing: 8
                        ShelfButton {
                            objectName: "shelf.dashboard.dropSwitch"
                            pal: panel.pal
                            compact: true
                            primary: panel.dropCount >= 0
                            text: panel.drop && panel.drop.on ? "Turn off" : panel.dropCount >= 0 ? "Share everything in it" : "Turn on"
                            onClicked: {
                                if (panel.drop.on || panel.dropCount >= 0) {
                                    panel.dropCount = -1
                                    panel.drop.setOn(!panel.drop.on)
                                } else panel.drop.count(function (n) { panel.dropCount = n })
                            }
                        }
                        ShelfButton {
                            objectName: "shelf.dashboard.dropCancel"
                            visible: panel.dropCount >= 0
                            pal: panel.pal
                            compact: true
                            text: "Cancel"
                            onClicked: panel.dropCount = -1
                        }
                    }
                }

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
                        model: panel.shownYours
                        delegate: dashRow
                    }

                    Text {
                        visible: !(panel.shownYours && panel.shownYours.length)
                        width: parent.width
                        wrapMode: Text.WordWrap
                        textFormat: Text.PlainText
                        color: panel.pal.mute
                        font.pixelSize: 13
                        font.family: panel.uiFont
                        text: "Nothing of yours yet. Use Add a book to share one."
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
                        model: panel.shownOthers
                        delegate: dashRow
                    }

                    Text {
                        visible: !(panel.shownOthers && panel.shownOthers.length)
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
                    syncLogCopy.text = panel.logCopyText || panel.logText
                    syncLogCopy.selectAll()
                    syncLogCopy.copy()
                    syncLogCopy.deselect()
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

            // Plain text when no rows are known (older builds).
            TextEdit {
                id: syncLogCopy
                visible: false
                text: ""
            }

            ListView {
                id: syncLogList
                objectName: "shelf.syncLog"
                anchors.fill: parent
                anchors.margins: 12
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                spacing: 2
                model: panel.filterRows(panel.logRows && panel.logRows.length
                    ? panel.logRows
                    : String(panel.logText || "").split("\n").filter(function (t) { return t.length > 0 })
                        .map(function (t, i) { return { id: -1 - i, text: t, details: "" } }), panel.query)
                onCountChanged: positionViewAtEnd()
                Component.onCompleted: positionViewAtEnd()

                delegate: Column {
                    id: logRow
                    required property var modelData
                    readonly property bool hasDetails: !!(modelData && modelData.details)
                    readonly property bool isOpen: hasDetails && !!panel.openLogRows[modelData.id]
                    width: syncLogList.width
                    spacing: 4

                    Row {
                        width: parent.width
                        spacing: 6
                        Text {
                            width: 12
                            text: logRow.hasDetails ? (logRow.isOpen ? "▾" : "▸") : ""
                            color: panel.pal.tealDeep
                            font.pixelSize: 12
                            font.family: "Fira Code"
                        }
                        TextEdit {
                            width: parent.width - 18
                            readOnly: true
                            selectByMouse: true
                            wrapMode: TextEdit.Wrap
                            color: logRow.hasDetails ? panel.pal.tealDeep : panel.pal.ink
                            font.pixelSize: 12
                            font.family: "Fira Code"
                            text: String(logRow.modelData.text || "")
                            MouseArea {
                                anchors.fill: parent
                                enabled: logRow.hasDetails
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.IBeamCursor
                                onClicked: {
                                    var id = logRow.modelData.id
                                    var next = {}
                                    for (var k in panel.openLogRows) next[k] = panel.openLogRows[k]
                                    next[id] = !next[id]
                                    panel.openLogRows = next
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: logRow.isOpen
                        x: 18
                        width: parent.width - 18
                        height: visible ? detailText.contentHeight + 16 : 0
                        radius: 6
                        color: panel.pal.paper
                        border.color: panel.pal.line
                        border.width: 1
                        TextEdit {
                            id: detailText
                            anchors.fill: parent
                            anchors.margins: 8
                            readOnly: true
                            selectByMouse: true
                            wrapMode: TextEdit.Wrap
                            color: panel.pal.ink
                            font.pixelSize: 11
                            font.family: "Fira Code"
                            text: parent.visible ? String(logRow.modelData.details || "") : ""
                        }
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
                    // Plain geometry, no anchors: anchors switched at runtime
                    // left stale positions when the window crossed 560 px
                    // (the same trap Main.qml notes for its bookcases).
                    x: 0
                    width: stacked ? parent.width : Math.max(0, parent.width - rowActions.width - 14)
                    y: stacked ? 0 : (parent.height - height) / 2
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
                                font.family: "Public Sans"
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
                    x: stacked ? 0 : parent.width - width
                    y: stacked ? rowTexts.height + 8 : (parent.height - height) / 2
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

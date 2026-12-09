import QtQuick 2.15
import "catalog.js" as Catalog

// A file list drawn in this view. Native FileDialog attaches a sheet to
// Basecamp's hidden Offscreen window, so it never appears. This list is
// ordinary QML in the panel (fallback when Qt.labs.folderlistmodel is absent).
Item {
    id: box

    // Defaults until UploadPanel's Loader sets pal (ShelfButton reads pal.*).
    property var pal: ({ paper: "#f3eee4", white: "#fffcf7", line: "#d5cec0", ink: "#1c2321",
                         mute: "#5c675f", teal: "#6a838b", tealDeep: "#4f686f", paperDeep: "#e7dfd0" })
    property bool picking: false
    property string here: ""
    property var entries: []
    property var rows: []
    property int selectedIndex: -1
    property bool waiting: false

    readonly property int fileCount: {
        var n = 0
        var i
        for (i = 0; i < rows.length; i++) {
            if (rows[i] && rows[i].rowType === "file") n++
        }
        return n
    }
    readonly property var selectedRow: (selectedIndex >= 0 && selectedIndex < rows.length)
                                       ? rows[selectedIndex] : null
    readonly property bool canOpenSelected: !!(selectedRow
                                               && (selectedRow.rowType === "file" || selectedRow.rowType === "folder"))

    property alias searchInput: searchField
    property alias listView: list

    signal picked(string path, var bytes)
    signal listed(string path)

    function focusSearch() {
        searchField.focusInput()
        Qt.callLater(function () {
            if (box.picking) searchField.focusInput()
        })
    }

    function rootForThisOs() {
        var os = Qt.platform.os
        if (os === "osx" || os === "macos") return "/Users"
        if (os === "linux") return "/home"
        return "/"
    }

    function openAt(path) {
        searchField.text = ""
        selectedIndex = -1
        here = path || rootForThisOs()
        entries = []
        rows = []
        waiting = true
        picking = true
        listed(here)
        focusSearch()
    }

    function close() {
        picking = false
        searchField.focus = false
    }

    function show(path, nextEntries) {
        var nextHere = path || here
        if (nextHere !== here) {
            searchField.text = ""
            selectedIndex = -1
        }
        here = nextHere
        entries = nextEntries || []
        waiting = false
        picking = true
        rebuildRows()
        focusSearch()
    }

    function up() {
        if (!here || here === "/") return
        var slash = here.lastIndexOf("/")
        searchField.text = ""
        selectedIndex = -1
        waiting = true
        listed(slash <= 0 ? "/" : here.substring(0, slash))
    }

    function rebuildRows() {
        var prevPath = (selectedIndex >= 0 && selectedIndex < rows.length && rows[selectedIndex])
                       ? rows[selectedIndex].path : ""
        var nextRows = Catalog.pickerRows(entries, searchField.text)
        rows = nextRows
        if (prevPath) {
            var found = -1
            var i
            for (i = 0; i < rows.length; i++) {
                if (rows[i] && rows[i].rowType !== "heading" && rows[i].path === prevPath) {
                    found = i
                    break
                }
            }
            selectedIndex = found
        } else {
            selectedIndex = -1
        }
    }

    function moveSelection(delta) {
        var next = Catalog.nextSelectableRow(box.rows, box.selectedIndex, delta)
        if (next >= 0) {
            box.selectedIndex = next
            list.positionViewAtIndex(next, ListView.Contain)
        }
    }

    function pickRow(row) {
        if (!row || row.rowType !== "file") return
        box.picking = false
        box.picked(row.path, row.size || 0)
    }

    function openFolder(path) {
        if (!path) return
        searchField.text = ""
        selectedIndex = -1
        waiting = true
        listed(path)
    }

    function activateSelected() {
        var row = box.selectedRow
        if (!row) {
            if (Catalog.pickerSearchTerm(searchField.text).length > 0
                    && box.rows.length > 0 && box.rows[0].rowType === "file") {
                box.pickRow(box.rows[0])
            }
            return
        }
        if (row.rowType === "folder") {
            box.openFolder(row.path)
        } else if (row.rowType === "file") {
            box.pickRow(row)
        }
    }

    function pickNamed(name) {
        var i
        for (i = 0; i < rows.length; i++) {
            var r = rows[i]
            if (r && r.rowType === "file" && r.name === name) {
                pickRow(r)
                return r.path
            }
        }
        return ""
    }

    visible: picking
    focus: picking

    Keys.onDownPressed: function (event) { box.moveSelection(1); event.accepted = true }
    Keys.onUpPressed: function (event) { box.moveSelection(-1); event.accepted = true }
    Keys.onReturnPressed: function (event) { box.activateSelected(); event.accepted = true }
    Keys.onEnterPressed: function (event) { box.activateSelected(); event.accepted = true }
    Keys.onEscapePressed: function (event) { box.close(); event.accepted = true }

    Rectangle {
        anchors.fill: parent
        color: box.pal ? box.pal.white : "#fffcf7"
        radius: 10
        border.color: box.pal ? box.pal.line : "#d5cec0"

        MouseArea {
            anchors.fill: parent
        }
    }

    Item {
        anchors.fill: parent
        anchors.margins: 16

        Column {
            id: header
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: 8

            ShelfField {
                id: searchField
                objectName: "shelf.pick.search"
                width: parent.width
                height: 34
                pal: box.pal
                captureNavKeys: true
                placeholder: "Search this folder"
                onTextChanged: box.rebuildRows()
                onDownPressed: box.moveSelection(1)
                onUpPressed: box.moveSelection(-1)
                onAccepted: box.activateSelected()
                onEscapePressed: box.close()
            }

            Item {
                width: parent.width
                height: upBtn.height

                ShelfButton {
                    id: upBtn
                    objectName: "shelf.picker.up"
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    pal: box.pal
                    compact: true
                    text: "Up"
                    enabled: box.here !== "/" && box.here !== ""
                    onClicked: box.up()
                }

                Text {
                    anchors.left: upBtn.right
                    anchors.leftMargin: 10
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    elide: Text.ElideMiddle
                    textFormat: Text.PlainText
                    color: box.pal ? box.pal.mute : "#5c675f"
                    font.pixelSize: 12
                    text: box.here
                }
            }
        }

        Rectangle {
            id: topRule
            anchors.top: header.bottom
            anchors.topMargin: 8
            anchors.left: parent.left
            anchors.right: parent.right
            height: 1
            color: box.pal ? box.pal.line : "#d5cec0"
        }

        ListView {
            id: list
            anchors.top: topRule.bottom
            anchors.topMargin: 4
            anchors.bottom: bottomRule.top
            anchors.bottomMargin: 4
            anchors.left: parent.left
            anchors.right: parent.right
            clip: true
            model: box.rows
            boundsBehavior: Flickable.StopAtBounds
            spacing: 2

            delegate: Item {
                id: rowItem
                required property var modelData
                required property int index

                readonly property bool isHeading: rowItem.modelData.rowType === "heading"
                readonly property bool isFolder: rowItem.modelData.rowType === "folder"
                readonly property bool isFile: rowItem.modelData.rowType === "file"
                readonly property bool isSelected: !isHeading && box.selectedIndex === rowItem.index

                width: list.width
                height: isHeading ? (rowItem.index > 0 ? 30 : 24) : (isFile ? 46 : 32)

                Item {
                    anchors.fill: parent
                    visible: rowItem.isHeading

                    Rectangle {
                        visible: rowItem.index > 0
                        anchors.top: parent.top
                        anchors.topMargin: 5
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 1
                        color: box.pal ? box.pal.line : "#d5cec0"
                        opacity: 0.6
                    }

                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 8
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 3
                        textFormat: Text.PlainText
                        color: box.pal ? box.pal.mute : "#5c675f"
                        font.pixelSize: 11
                        font.bold: true
                        text: rowItem.modelData.name
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    visible: !rowItem.isHeading
                    radius: 5
                    color: rowItem.isSelected
                           ? (box.pal ? box.pal.paperDeep : "#e7dfd0")
                           : (tap.containsMouse ? (box.pal ? box.pal.paper : "#f3eee4") : "transparent")
                    border.width: rowItem.isSelected ? 1 : 0
                    border.color: box.pal ? box.pal.teal : "#6a838b"

                    Column {
                        visible: rowItem.isFile
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 3

                        Text {
                            width: parent.width
                            elide: Text.ElideMiddle
                            textFormat: Text.PlainText
                            color: box.pal ? box.pal.ink : "#1c2321"
                            font.pixelSize: 13
                            text: rowItem.modelData.name
                        }

                        Row {
                            width: parent.width
                            spacing: 6
                            clip: true

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: kindLabel.implicitWidth + 10
                                height: 16
                                radius: 3
                                color: box.pal ? box.pal.paper : "#f3eee4"
                                border.width: 1
                                border.color: box.pal ? box.pal.line : "#d5cec0"

                                Text {
                                    id: kindLabel
                                    anchors.centerIn: parent
                                    textFormat: Text.PlainText
                                    color: box.pal ? box.pal.tealDeep : "#4f686f"
                                    font.pixelSize: 10
                                    text: rowItem.modelData.kind
                                }
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                textFormat: Text.PlainText
                                color: box.pal ? box.pal.mute : "#5c675f"
                                font.pixelSize: 11
                                visible: text.length > 0
                                text: {
                                    var parts = []
                                    if (rowItem.modelData.sizeText) parts.push(rowItem.modelData.sizeText)
                                    if (rowItem.modelData.dateText) parts.push(rowItem.modelData.dateText)
                                    return parts.join(" · ")
                                }
                            }
                        }
                    }

                    Text {
                        visible: rowItem.isFolder
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideMiddle
                        textFormat: Text.PlainText
                        color: box.pal ? box.pal.ink : "#1c2321"
                        font.pixelSize: 13
                        text: rowItem.modelData.name + "/"
                    }

                    MouseArea {
                        id: tap
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (rowItem.isFolder) {
                                box.openFolder(rowItem.modelData.path)
                            } else if (rowItem.isFile) {
                                box.selectedIndex = rowItem.index
                            }
                        }
                        onDoubleClicked: {
                            if (rowItem.isFile) {
                                box.selectedIndex = rowItem.index
                                box.pickRow(rowItem.modelData)
                            }
                        }
                    }
                }
            }

            Text {
                anchors.centerIn: parent
                width: Math.max(0, parent.width - 24)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                visible: box.rows.length === 0
                textFormat: Text.PlainText
                color: box.pal ? box.pal.mute : "#5c675f"
                font.pixelSize: 13
                text: Catalog.pickerEmptyText(searchField.text, box.waiting)
            }
        }

        Rectangle {
            id: bottomRule
            anchors.bottom: footer.top
            anchors.bottomMargin: 10
            anchors.left: parent.left
            anchors.right: parent.right
            height: 1
            color: box.pal ? box.pal.line : "#d5cec0"
        }

        Item {
            id: footer
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: 36

            ShelfButton {
                objectName: "shelf.picker.close"
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                pal: box.pal
                text: "Close"
                onClicked: box.close()
            }

            ShelfButton {
                objectName: "shelf.pick.open"
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                pal: box.pal
                primary: true
                enabled: box.canOpenSelected
                text: "Open"
                onClicked: box.activateSelected()
            }
        }
    }
}

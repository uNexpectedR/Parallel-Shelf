import QtQuick 2.15
import Qt.labs.folderlistmodel 2.15
import QtCore
import "catalog.js" as Catalog

// Lists files in this view, where the user's home folder is visible.
// The plugin process often cannot read ~/Downloads (Mac TCC). Native
// FileDialog sheets onto Basecamp's hidden Offscreen window.
Item {
    id: box

    // Defaults until UploadPanel's Loader sets pal (ShelfButton reads pal.*).
    property var pal: ({ paper: "#f3eee4", white: "#fffcf7", line: "#d5cec0", ink: "#1c2321",
                         mute: "#5c675f", teal: "#6a838b", tealDeep: "#4f686f", paperDeep: "#e7dfd0" })
    property bool picking: false
    property bool saveFolder: false
    property string here: ""
    property bool recentMode: false
    property var recentDirs: []
    property var activeRecentSources: []
    property var rows: []
    property int selectedIndex: -1
    property bool loading: false
    property bool rebuildQueued: false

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
                                               && (selectedRow.rowType === "file" || selectedRow.rowType === "folder")
                                               && !(box.saveFolder && selectedRow.rowType === "file"))

    property alias searchInput: searchField
    property alias listView: list

    signal picked(string path, var bytes)
    signal listed(string path)
    signal folderChosen(string path)

    function focusSearch() {
        searchField.focusInput()
        Qt.callLater(function () {
            if (box.picking) searchField.focusInput()
        })
    }

    function openRecent() {
        if (saveFolder) {
            openAt(defaultDir())
            return
        }
        scan.active = false
        searchField.text = ""
        selectedIndex = -1
        here = ""
        recentMode = true
        activeRecentSources = []
        picking = true
        var sources = computeRecentSources()
        activeRecentSources = sources
        loading = sources.length > 0
        rows = []
        rebuildRows()
        focusSearch()
    }

    function openAt(path) {
        if (!path && !saveFolder) {
            openRecent()
            return
        }
        searchField.text = ""
        selectedIndex = -1
        go(path)
        picking = true
        focusSearch()
    }

    function close() {
        picking = false
        searchField.focus = false
    }

    function show(path, rows) {
        openAt(path)
    }

    function normalizeDir(path) {
        var s = Catalog.pathOf(path)
        if (!s || s.charAt(0) !== "/") return ""
        if (s.length > 1) s = s.replace(/\/+$/, "")
        return s
    }

    function computeRecentSources() {
        var out = []
        var seen = {}
        function add(path, label) {
            var p = normalizeDir(path)
            if (!p || seen[p]) return
            seen[p] = true
            out.push({ path: p, label: label || Catalog.fileNameOf(p) })
        }
        var custom = box.recentDirs
        var i
        if (custom && custom.length > 0) {
            for (i = 0; i < custom.length; i++) {
                var item = custom[i]
                if (typeof item === "string") add(item, "")
                else if (item && item.path) add(item.path, item.label || "")
            }
            return out
        }
        add(standardDir(StandardPaths.DownloadLocation), "Downloads")
        add(standardDir(StandardPaths.DesktopLocation), "Desktop")
        add(standardDir(StandardPaths.DocumentsLocation), "Documents")
        return out
    }

    function go(path) {
        var s = String(path || "").replace(/^\s+|\s+$/g, "")
        if (s.indexOf("file:") === 0) {
            s = s.replace(/^file:\/\//, "")
            if (s.charAt(0) !== "/") s = "/" + s
        }
        if (!s || s.charAt(0) !== "/") s = defaultDir() || rootForThisOs()
        if (s.length > 1 && s.charAt(s.length - 1) === "/") s = s.substring(0, s.length - 1)
        // Recreate the model with a real folder. An empty FolderListModel
        // sticks on the working directory and never picks up the new path.
        scan.active = false
        recentMode = false
        activeRecentSources = []
        searchField.text = ""
        selectedIndex = -1
        here = s
        rows = []
        loading = true
        scan.sourceComponent = folderComp
        scan.active = true
        if (picking) focusSearch()
    }

    // StandardPaths gives file: URLs; "" when the folder kind is unknown.
    function standardDir(kind) {
        try {
            var u = String(StandardPaths.writableLocation(kind) || "")
            u = u.replace(/^file:\/\//, "")
            if (u && u.charAt(0) !== "/") u = "/" + u
            return u ? decodeURIComponent(u).replace(/\/+$/, "") : ""
        } catch (e) {
            return ""
        }
    }

    // Where Choose file opens when not in Recent: Downloads, then home.
    function defaultDir() {
        return standardDir(StandardPaths.DownloadLocation) || standardDir(StandardPaths.HomeLocation)
    }

    readonly property bool onMac: Qt.platform.os === "osx" || Qt.platform.os === "macos"
    readonly property var shortcuts: {
        var list = [
            { label: "Downloads", name: "downloads", kind: StandardPaths.DownloadLocation },
            { label: "Documents", name: "documents", kind: StandardPaths.DocumentsLocation },
            { label: "Desktop", name: "desktop", kind: StandardPaths.DesktopLocation }
        ]
        // iCloud Drive and Apple Books' iCloud folder (each book is a *.epub folder).
        if (onMac) {
            list.push({ label: "iCloud", name: "icloud", kind: StandardPaths.HomeLocation,
                        sub: "/Library/Mobile Documents/com~apple~CloudDocs" })
            list.push({ label: "Books", name: "books", kind: StandardPaths.HomeLocation,
                        sub: "/Library/Mobile Documents/iCloud~com~apple~iBooks/Documents" })
        }
        list.push({ label: "Music", name: "music", kind: StandardPaths.MusicLocation })
        list.push({ label: "Home", name: "home", kind: StandardPaths.HomeLocation })
        return list
    }

    function placeDir(item) {
        if (!item) return ""
        var base = standardDir(item.kind)
        if (!base) return ""
        return item.sub ? base + item.sub : base
    }

    function rootForThisOs() {
        var os = Qt.platform.os
        if (os === "osx" || os === "macos") return "/Users"
        if (os === "linux") return "/home"
        return "/"
    }

    function up() {
        if (recentMode || !here || here === "/") return
        var slash = here.lastIndexOf("/")
        go(slash <= 0 ? "/" : here.substring(0, slash))
    }

    function readFolderModel(m, folderLabel) {
        var out = []
        if (!m) return out
        var i
        for (i = 0; i < m.count; i++) {
            var name = String(m.get(i, "fileName") || "")
            if (!name) continue
            var isDir = !!m.get(i, "fileIsDir")
            var path = ""
            try { path = String(m.get(i, "filePath") || "") } catch (e) { path = "" }
            if (!path) {
                var u = ""
                try { u = String(m.get(i, "fileUrl") || "") } catch (e2) { u = "" }
                path = Catalog.pathOf(u)
            }
            if (!path) continue
            var size = 0
            try { size = Number(m.get(i, "fileSize")) || 0 } catch (e3) { size = 0 }
            var mod = null
            try { mod = m.get(i, "fileModified") } catch (e4) { mod = null }
            out.push({
                name: name,
                path: path,
                dir: isDir,
                size: size,
                modified: mod,
                folderLabel: folderLabel || ""
            })
        }
        return out
    }

    function scheduleRebuild() {
        if (rebuildQueued) return
        rebuildQueued = true
        Qt.callLater(function () {
            rebuildQueued = false
            box.rebuildRows()
        })
    }

    function rebuildRows() {
        var prevPath = (selectedIndex >= 0 && selectedIndex < rows.length && rows[selectedIndex])
                       ? rows[selectedIndex].path : ""
        var raw = []
        var anyLoading = false
        var i
        if (recentMode) {
            for (i = 0; i < recentScans.count; i++) {
                var rec = recentScans.itemAt(i)
                if (!rec || !rec.flm) continue
                if (rec.flm.status === FolderListModel.Loading)
                    anyLoading = true
                var part = readFolderModel(rec.flm, rec.modelData ? rec.modelData.label : "")
                var j
                for (j = 0; j < part.length; j++) raw.push(part[j])
            }
            var nextRecent = Catalog.recentPickerRows(raw, searchField.text, Catalog.RECENT_MAX)
            rows = nextRecent
            loading = anyLoading && nextRecent.length === 0
        } else {
            var m = scan.item
            if (m) {
                if (m.status === FolderListModel.Loading) anyLoading = true
                raw = readFolderModel(m, "")
            }
            var nextRows = Catalog.pickerRows(raw, searchField.text)
            rows = nextRows
            loading = anyLoading && nextRows.length === 0
        }
        if (prevPath) {
            var found = -1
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
        if (!row || row.rowType !== "file" || box.saveFolder) return
        box.picking = false
        box.picked(row.path, row.size || 0)
    }

    function activateSelected() {
        var row = box.selectedRow
        if (!row) {
            if (!box.saveFolder && Catalog.pickerSearchTerm(searchField.text).length > 0
                    && box.rows.length > 0 && box.rows[0].rowType === "file") {
                box.pickRow(box.rows[0])
            }
            return
        }
        if (row.rowType === "folder") {
            box.go(row.path)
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
        var listing = !recentMode ? scan.item : null
        if (!listing) return ""
        for (i = 0; i < listing.count; i++) {
            if (listing.get(i, "fileName") !== name) continue
            var path = ""
            try { path = String(listing.get(i, "filePath") || "") } catch (e) { path = "" }
            if (!path) path = Catalog.pathOf(String(listing.get(i, "fileUrl") || ""))
            var bytes = 0
            try { bytes = Number(listing.get(i, "fileSize")) || 0 } catch (e2) { bytes = 0 }
            picking = false
            picked(path, bytes)
            return path
        }
        return ""
    }

    function looksLikeFile(path) {
        var slash = path.lastIndexOf("/")
        if (slash <= 0) return false
        var last = path.substring(slash + 1)
        if (last.indexOf(".") > 0) return true
        var parent = path.substring(0, slash)
        var pslash = parent.lastIndexOf("/")
        var folder = pslash >= 0 ? parent.substring(pslash + 1) : parent
        return ["Downloads", "Desktop", "Documents", "Movies", "Music", "Pictures"].indexOf(folder) >= 0
            && last.length > 0
    }

    visible: picking
    focus: picking

    Keys.onDownPressed: function (event) { box.moveSelection(1); event.accepted = true }
    Keys.onUpPressed: function (event) { box.moveSelection(-1); event.accepted = true }
    Keys.onReturnPressed: function (event) { box.activateSelected(); event.accepted = true }
    Keys.onEnterPressed: function (event) { box.activateSelected(); event.accepted = true }
    Keys.onEscapePressed: function (event) { box.close(); event.accepted = true }

    Component {
        id: folderComp
        FolderListModel {
            showDirs: true
            showFiles: true
            showDirsFirst: false
            showDotAndDotDot: false
            caseSensitive: false
            nameFilters: ["*.txt", "*.md", "*.pdf", "*.epub", "*.mp3", "*.m4a", "*.ogg"]
            folder: "file://" + box.here
            onStatusChanged: {
                if (status === FolderListModel.Ready) {
                    if (count === 0 && box.looksLikeFile(box.here)) {
                        box.up()
                        return
                    }
                    box.rebuildRows()
                } else {
                    box.scheduleRebuild()
                }
            }
            onCountChanged: box.scheduleRebuild()
        }
    }

    Loader { id: scan }

    Repeater {
        id: recentScans
        model: (box.picking && box.recentMode) ? box.activeRecentSources : []
        delegate: Item {
            id: recItem
            required property var modelData
            property alias flm: recFlm
            visible: false

            FolderListModel {
                id: recFlm
                showDirs: false
                showFiles: true
                showDotAndDotDot: false
                caseSensitive: false
                nameFilters: ["*.txt", "*.md", "*.pdf", "*.epub", "*.mp3", "*.m4a", "*.ogg"]
                folder: (recItem.modelData && recItem.modelData.path)
                        ? ("file://" + recItem.modelData.path) : ""
                onStatusChanged: {
                    if (status === FolderListModel.Ready) box.rebuildRows()
                    else box.scheduleRebuild()
                }
                onCountChanged: box.scheduleRebuild()
            }
        }
    }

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
                placeholder: box.recentMode ? "Search recent books" : "Search this folder"
                onTextChanged: box.rebuildRows()
                onDownPressed: box.moveSelection(1)
                onUpPressed: box.moveSelection(-1)
                onAccepted: box.activateSelected()
                onEscapePressed: box.close()
            }

            Flow {
                id: places
                width: parent.width
                spacing: 6

                ShelfButton {
                    objectName: "shelf.pick.recent"
                    pal: box.pal
                    compact: true
                    visible: !box.saveFolder
                    active: box.recentMode
                    text: "Recent"
                    onClicked: box.openRecent()
                }

                Repeater {
                    model: box.shortcuts
                    ShelfButton {
                        id: placeBtn
                        required property var modelData
                        objectName: "shelf.picker." + placeBtn.modelData.name
                        pal: box.pal
                        compact: true
                        active: !box.recentMode && box.here !== ""
                                && box.here === box.placeDir(placeBtn.modelData)
                        text: placeBtn.modelData.label
                        onClicked: {
                            var d = box.placeDir(placeBtn.modelData)
                            if (d) box.go(d)
                        }
                    }
                }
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
                    enabled: !box.recentMode && box.here !== "/" && box.here !== ""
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
                    text: box.recentMode ? "Recent · Downloads, Desktop, Documents" : box.here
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

                // Quiet "Folders" heading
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

                // File or folder row
                Rectangle {
                    anchors.fill: parent
                    visible: !rowItem.isHeading
                    radius: 5
                    color: rowItem.isSelected
                           ? (box.pal ? box.pal.paperDeep : "#e7dfd0")
                           : (tap.containsMouse ? (box.pal ? box.pal.paper : "#f3eee4") : "transparent")
                    border.width: rowItem.isSelected ? 1 : 0
                    border.color: box.pal ? box.pal.teal : "#6a838b"

                    // File row content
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

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                textFormat: Text.PlainText
                                color: box.pal ? box.pal.mute : "#5c675f"
                                font.pixelSize: 11
                                visible: rowItem.modelData.folderLabel.length > 0
                                text: (rowItem.modelData.sizeText || rowItem.modelData.dateText ? "· " : "")
                                      + rowItem.modelData.folderLabel
                            }
                        }
                    }

                    // Folder row content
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
                                box.go(rowItem.modelData.path)
                            } else if (rowItem.isFile && !box.saveFolder) {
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
                text: Catalog.pickerEmptyText(searchField.text, box.loading)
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
                visible: !box.saveFolder
                enabled: box.canOpenSelected
                text: "Open"
                onClicked: box.activateSelected()
            }

            ShelfButton {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                pal: box.pal
                primary: true
                visible: box.saveFolder
                text: "Save here"
                onClicked: {
                    box.picking = false
                    box.folderChosen(box.here)
                }
            }
        }
    }
}

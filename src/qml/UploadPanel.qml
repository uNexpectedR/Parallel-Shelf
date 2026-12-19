import QtQuick 2.15
import "catalog.js" as Catalog

// The "Add to the shelf" form.
Rectangle {
    id: panel

    property var pal
    property var listFolder
    property var files: null
    property string homeDir: ""
    property bool busy: false
    property real progress: 0
    property bool fetchingChain: false
    property string chainStatus: ""
    property real chainProgress: 0
    property string chainSizeText: ""
    property string chainCid: ""
    property string chainName: ""
    property string note: ""
    property string incomingNote: ""
    property string chosen: ""
    /// The path field and the LNS/chain field are for people who know
    /// they need them; folded away until asked for or already in use.
    property bool showMoreWays: false
    readonly property bool moreWaysShown: showMoreWays || pathField.text.length > 0
                                          || chainField.text.length > 0 || fetchingChain
                                          || chainSizeText.length > 0

    signal share(string title, string author, string source)
    signal cancel()
    signal pickRequested()
    signal fetchChainRequested(string query)

    // The picker is a list in this panel. Native FileDialog attaches to
    // Basecamp's hidden Offscreen window.
    readonly property bool hasDialog: dialog.status === Loader.Ready
    readonly property bool picking: dialog.item && dialog.item.picking
    readonly property bool listsInView: dialog.source.toString().indexOf("Browse.qml") >= 0
        && dialog.status === Loader.Ready

    property alias shareButton: shareBtn
    property alias cancelButton: cancelBtn
    property alias chooseButton: choose
    property alias pathInput: pathField
    property alias titleInput: titleField
    property alias authorInput: authorField
    property alias metaHintText: metaHint
    property alias chainInput: chainField
    property alias fetchChainButton: fetchChainBtn
    property alias chainSizeLabel: chainSizeLine
    property alias noteLabel: noteText
    property alias incomingHintText: incomingHint
    readonly property var picker: dialog.item
    readonly property string pickerHere: dialog.item ? dialog.item.here : ""

    property bool titleAuto: false
    property bool authorAuto: false
    property bool autoFilled: false
    property bool _fillingMeta: false
    property bool _settingPath: false
    property int _metaGen: 0
    property string _metaPath: ""
    property int metaDebounceMs: 300
    property int metaRetryMs: 1500

    Timer {
        id: metaDebounce
        interval: Math.max(10, panel.metaDebounceMs)
        repeat: false
        onTriggered: panel.requestMeta(panel._metaPath)
    }

    Timer {
        id: metaRetry
        property string path: ""
        interval: Math.max(10, panel.metaRetryMs)
        repeat: false
        onTriggered: {
            if (metaRetry.path && metaRetry.path === panel._metaPath)
                panel.requestMeta(metaRetry.path, 1)
        }
    }

    function applyFileMeta(meta) {
        if (!meta || typeof meta !== "object") return
        var newTitle = Catalog.cleanText(meta.title, Catalog.TITLE_MAX)
        var newAuthor = Catalog.cleanText(meta.author, Catalog.AUTHOR_MAX)
        panel._fillingMeta = true
        if (!titleField.text || panel.titleAuto) {
            if (newTitle) {
                titleField.text = newTitle
                panel.titleAuto = true
            } else if (panel.titleAuto) {
                titleField.text = ""
                panel.titleAuto = false
            }
        }
        if (!authorField.text || panel.authorAuto) {
            if (newAuthor) {
                authorField.text = newAuthor
                panel.authorAuto = true
            } else if (panel.authorAuto) {
                authorField.text = ""
                panel.authorAuto = false
            }
        }
        panel._fillingMeta = false
        panel.autoFilled = (panel.titleAuto && titleField.text.length > 0)
                           || (panel.authorAuto && authorField.text.length > 0)
    }

    function requestMeta(rawPath, attempt) {
        metaDebounce.stop()
        metaRetry.stop()
        var tryNum = attempt ? Number(attempt) : 0
        var clean = Catalog.pathOf(rawPath).replace(/\/+$/, "")
        panel._metaPath = clean
        var gen = ++panel._metaGen
        if (!clean || clean.charAt(0) !== "/" || !Catalog.kindOf(Catalog.fileNameOf(clean)))
            return
        if (!panel.files || typeof panel.files.fileMeta !== "function")
            return
        panel.files.fileMeta(clean, function (meta) {
            if (gen !== panel._metaGen || clean !== panel._metaPath)
                return
            if (!meta) {
                if (tryNum === 0) {
                    panel.applyFileMeta({
                        title: Catalog.titleFromFilename(clean),
                        author: "",
                        source: "filename"
                    })
                    metaRetry.path = clean
                    metaRetry.restart()
                }
                return
            }
            panel.applyFileMeta(meta)
        })
    }

    function reset() {
        if (dialog.item && dialog.item.picking) dialog.item.close()
        panel.showMoreWays = false
        metaDebounce.stop()
        metaRetry.stop()
        metaRetry.path = ""
        panel._metaGen++
        panel._metaPath = ""
        panel._fillingMeta = true
        titleField.text = ""
        authorField.text = ""
        panel._fillingMeta = false
        panel.titleAuto = false
        panel.authorAuto = false
        panel.autoFilled = false
        panel._settingPath = true
        pathField.text = ""
        panel._settingPath = false
        chainField.text = ""
        panel.chainCid = ""
        panel.chainName = ""
        panel.chainSizeText = ""
        chosen = ""
        note = ""
        incomingNote = ""
    }

    onVisibleChanged: {
        if (!visible && dialog.item && dialog.item.picking)
            dialog.item.close()
    }

    function setSource(url) {
        panel.chainCid = ""
        panel.chainName = ""
        panel.chainSizeText = ""
        chosen = url
        var path = Catalog.pathOf(url)
        panel._settingPath = true
        if (path) pathField.text = path
        panel._settingPath = false
        note = ""
        if (path) panel.requestMeta(path)
    }

    function requestChainFetch() {
        if (panel.busy || panel.fetchingChain) return
        var q = String(chainField.text || "").replace(/^\s+|\s+$/g, "")
        if (!q) {
            panel.note = "Enter an LNS name or a chain CID."
            return
        }
        panel.note = ""
        panel.chainSizeText = ""
        panel.fetchChainRequested(q)
    }

    function applyChainFile(stagedPath, bytesLen, lezCid, lnsName, sourceLabel) {
        var path = Catalog.pathOf(stagedPath)
        panel.chainCid = lezCid ? Catalog.validChainCid(lezCid) : ""
        panel.chainName = (lnsName && Catalog.isValidLnsName(lnsName)) ? lnsName : ""
        chosen = path
        panel._settingPath = true
        if (path) pathField.text = path
        panel._settingPath = false
        note = ""
        var fname = Catalog.fileNameOf(path)
        var sz = Catalog.sizeLabel(Number(bytesLen) || 0)
        var parts = []
        if (fname) parts.push(fname)
        if (sz) parts.push(sz)
        if (sourceLabel) parts.push("from " + sourceLabel)
        panel.chainSizeText = parts.join(" · ")
        if (path) panel.requestMeta(path)
    }

    function applyIncoming(source, title) {
        reset()
        var cleanTitle = Catalog.cleanText(title, Catalog.TITLE_MAX)
        if (cleanTitle) {
            panel._fillingMeta = true
            titleField.text = cleanTitle
            panel._fillingMeta = false
            panel.titleAuto = false
        }
        chainField.text = String(source || "").replace(/^\s+|\s+$/g, "")
        panel.incomingNote = Catalog.INCOMING_STATUS
    }

    function startDir() {
        var path = Catalog.folderOf(pathField.text ? pathField.text : panel.chosen)
        if (path) return path
        if (dialog.item && typeof dialog.item.defaultDir === "function") {
            var d = dialog.item.defaultDir()
            if (d) return d
        }
        if (panel.homeDir) return panel.homeDir
        var os = Qt.platform.os
        if (os === "osx" || os === "macos") return "/Users"
        if (os === "linux") return "/home"
        return "/"
    }

    function fillList(path, rows) {
        if (dialog.item) dialog.item.show(path, rows)
    }

    function openPicker() {
        if (!dialog.item) return
        if (dialog.item.pal !== panel.pal) dialog.item.pal = panel.pal
        var existing = Catalog.folderOf(pathField.text ? pathField.text : panel.chosen)
        if (existing) {
            dialog.item.openAt(existing)
            if (!panel.listsInView && panel.listFolder)
                panel.listFolder(existing, panel.fillList)
            return
        }
        if (typeof dialog.item.openRecent === "function") {
            dialog.item.openRecent()
            return
        }
        var start = panel.startDir()
        dialog.item.openAt(start)
        if (!panel.listsInView && panel.listFolder)
            panel.listFolder(start, panel.fillList)
    }

    function chooseFile() {
        if (panel.hasDialog) {
            panel.openPicker()
            return
        }
        panel.pickRequested()
    }

    width: picking ? Math.min((parent ? parent.width : 592) - 32, 560)
                   : Math.min((parent ? parent.width : 492) - 32, 460)
    height: picking ? Math.max(240, (parent ? parent.height : 552) - 32)
                    : form.height + 44
    radius: 10
    color: pal.white
    border.color: pal.line

    MouseArea {
        z: -1
        anchors.fill: parent
    }

    DropArea {
        z: -1
        anchors.fill: parent
        onDropped: function (drop) {
            if (drop.hasUrls && drop.urls.length) panel.setSource(String(drop.urls[0]))
        }
    }

    Loader {
        id: dialog
        z: 4
        anchors.fill: parent
        source: "Browse.qml"
        onLoaded: if (item) item.pal = panel.pal
        onStatusChanged: {
            if (status === Loader.Error && source.toString().indexOf("Browse.qml") >= 0)
                source = "Picker.qml"
        }
        Component.onCompleted: {
            if (status === Loader.Error && source.toString().indexOf("Browse.qml") >= 0)
                source = "Picker.qml"
        }
    }

    Connections {
        target: dialog.item
        function onPicked(url, bytes) {
            panel.setSource(url)
            if (panel.files && typeof panel.files.remember === "function")
                panel.files.remember(url, bytes)
        }
        function onListed(path) {
            if (!panel.listsInView && panel.listFolder)
                panel.listFolder(path, panel.fillList)
        }
    }

    Column {
        id: form
        z: 1
        x: 22
        y: 22
        width: parent.width - 44
        spacing: 10
        visible: !panel.picking

        Text {
            text: "Add to the shelf"
            color: panel.pal.ink
            font.pixelSize: 20
            font.family: "Georgia"
        }

        Text {
            objectName: "shelf.add.warning"
            width: parent.width
            wrapMode: Text.WordWrap
            color: panel.pal.mute
            font.pixelSize: 12
            text: "Only add a work you have the right to share. Everyone with Parallel Shelf can open it. You can stop sharing later, but copies people already downloaded stay with them."
        }

        Text {
            id: incomingHint
            objectName: "shelf.add.incomingHint"
            width: parent.width
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            color: panel.pal.tealDeep
            font.pixelSize: 12
            visible: panel.incomingNote.length > 0
            text: panel.incomingNote
        }

        ShelfField {
            id: titleField
            objectName: "shelf.add.title"
            width: parent.width
            pal: panel.pal
            placeholder: "Title"
            maximumLength: Catalog.TITLE_MAX
            onTextChanged: {
                if (panel._fillingMeta) return
                panel.titleAuto = false
                panel.autoFilled = (panel.authorAuto && authorField.text.length > 0)
            }
        }

        ShelfField {
            id: authorField
            objectName: "shelf.add.author"
            width: parent.width
            pal: panel.pal
            placeholder: "Author"
            maximumLength: Catalog.AUTHOR_MAX
            onTextChanged: {
                if (panel._fillingMeta) return
                panel.authorAuto = false
                panel.autoFilled = (panel.titleAuto && titleField.text.length > 0)
            }
        }

        Text {
            id: metaHint
            objectName: "shelf.add.metaHint"
            width: parent.width
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            color: panel.pal.mute
            font.pixelSize: 11
            visible: panel.autoFilled
            text: "Filled in from the file. Check before sharing."
        }

        Row {
            z: 2
            width: parent.width
            spacing: 10

            ShelfButton {
                id: choose
                objectName: "shelf.add.choose"
                pal: panel.pal
                text: "Choose file"
                enabled: !panel.busy && !panel.fetchingChain
                onClicked: panel.chooseFile()
            }

            Text {
                width: parent.width - choose.width - 10
                anchors.verticalCenter: choose.verticalCenter
                elide: Text.ElideMiddle
                textFormat: Text.PlainText
                color: panel.chosen ? panel.pal.ink : panel.pal.mute
                font.pixelSize: 13
                text: panel.chosen ? Catalog.fileNameOf(panel.chosen)
                      : (pathField.text ? Catalog.fileNameOf(pathField.text) : "or drop a file here")
            }
        }

        Text {
            id: moreWaysLink
            objectName: "shelf.add.moreWays"
            color: panel.pal.tealDeep
            font.pixelSize: 13
            font.underline: true
            textFormat: Text.PlainText
            text: panel.moreWaysShown ? "Fewer ways to add ▴" : "More ways to add: a file path, or an LNS name ▾"
            visible: !panel.moreWaysShown || panel.showMoreWays
            MouseArea {
                anchors.fill: parent
                anchors.margins: -10
                cursorShape: Qt.PointingHandCursor
                onClicked: panel.showMoreWays = !panel.moreWaysShown
            }
        }

        ShelfField {
            id: pathField
            objectName: "shelf.add.path"
            visible: panel.moreWaysShown
            width: parent.width
            pal: panel.pal
            wrap: true
            placeholder: "Full path to the file, or drop it here"
            // A typed or pasted path replaces whatever Choose file picked, so the
            // name beside Choose file is always the file Share will send.
            onTextChanged: {
                if (panel.chosen && text !== Catalog.pathOf(panel.chosen))
                    panel.chosen = ""
                if (panel._settingPath) return
                panel.chainCid = ""
                panel.chainName = ""
                panel.chainSizeText = ""
                var clean = Catalog.pathOf(text).replace(/\/+$/, "")
                if (clean === panel._metaPath) return
                panel._metaGen++
                panel._metaPath = clean
                metaRetry.stop()
                metaRetry.path = ""
                if (clean && clean.charAt(0) === "/" && Catalog.kindOf(Catalog.fileNameOf(clean)))
                    metaDebounce.restart()
                else
                    metaDebounce.stop()
            }
        }

        Row {
            id: chainRow
            visible: panel.moreWaysShown
            width: parent.width
            spacing: 8

            ShelfField {
                id: chainField
                objectName: "shelf.add.chain"
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - fetchChainBtn.width - 8
                pal: panel.pal
                enabled: !panel.busy && !panel.fetchingChain
                placeholder: "LNS name or chain CID"
                onAccepted: panel.requestChainFetch()
            }

            ShelfButton {
                id: fetchChainBtn
                objectName: "shelf.add.fetchChain"
                pal: panel.pal
                enabled: !panel.busy && !panel.fetchingChain
                text: panel.fetchingChain ? "Fetching…" : "Fetch"
                onClicked: panel.requestChainFetch()
            }
        }

        Text {
            id: chainSizeLine
            objectName: "shelf.add.size"
            width: parent.width
            elide: Text.ElideMiddle
            textFormat: Text.PlainText
            color: panel.pal.mute
            font.pixelSize: 12
            visible: panel.chainSizeText.length > 0
            text: panel.chainSizeText
        }

        Text {
            color: panel.pal.mute
            font.pixelSize: 11
            text: "Books: pdf, epub, txt, md."
        }

        Rectangle {
            width: parent.width
            height: 4
            radius: 2
            color: panel.pal.paperDeep
            visible: panel.busy || panel.fetchingChain

            Rectangle {
                id: shareFill
                objectName: "shareFill"
                width: parent.width * Math.max(0.03, Math.min(1, panel.busy ? panel.progress : panel.chainProgress))
                height: parent.height
                radius: 2
                color: panel.pal.teal
                Behavior on width {
                    NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                }
            }
        }

        Text {
            id: noteText
            objectName: "shelf.add.note"
            width: parent.width
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            color: panel.pal.tealDeep
            font.pixelSize: 12
            visible: text.length > 0
            text: panel.busy
                  ? (panel.chainCid ? "Adding it to the shelf from LEZ…" : "Putting it on Logos Storage…")
                  : (panel.fetchingChain ? (panel.chainStatus || "Fetching…") : panel.note)
        }

        Item {
            width: parent.width
            height: 36

            ShelfButton {
                id: cancelBtn
                objectName: "shelf.add.cancel"
                anchors.verticalCenter: parent.verticalCenter
                pal: panel.pal
                text: "Cancel"
                onClicked: panel.cancel()
            }

            ShelfButton {
                id: shareBtn
                objectName: "shelf.add.share"
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                pal: panel.pal
                primary: true
                enabled: !panel.busy && !panel.fetchingChain
                text: panel.busy ? "Sharing…" : "Share"
                onClicked: {
                    var src = pathField.text ? pathField.text : panel.chosen
                    if (!src && String(chainField.text || "").replace(/^\s+|\s+$/g, "").length > 0) {
                        panel.note = "Click Fetch first to load the book from that name or CID."
                        return
                    }
                    panel.share(titleField.text, authorField.text, src)
                }
            }
        }
    }
}

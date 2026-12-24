import QtQuick 2.15

// The drop folder in the Dashboard: turn it on, and the list of its books.
Column {
    id: panel

    property var drop                   // DropFolder.qml
    property var pal
    readonly property bool listing: !!drop && (drop.reviewing || drop.review.count > 0)
    readonly property bool narrow: width < 560

    spacing: 8

    function books(n) { return n === 1 ? "1 book" : n + " books" }

    function stateText() {
        var d = panel.drop
        if (!d) return ""
        if (d.reviewing) {
            if (!d.looked) return "Looking in the folder…"
            if (!d.review.count)
                return "There are no new books in it. If the folder is not there yet, make it: " + d.folder
            return "Everyone will be able to get the books you tick. Check the titles and authors: they come from the files. "
                + "Books you leave out are not asked about again. "
                + (d.askFirst ? "Books you put in later wait here for you." : "Books you put in later are shared by themselves.")
        }
        if (!d.on)
            return "Put books in the folder “" + d.folderName + "” in your home folder, also over SSH, and they are shared by themselves while Parallel Shelf is open. "
                + "Made for a computer that is always on. You see the list before anything is shared."
        var parts = ["On", books(d.added) + " added"]
        if (d.skipped) parts.push(d.skipped + " skipped")
        var waiting = d.queue.length + (d.job ? 1 : 0)
        if (waiting) parts.push(waiting + " on the way" + (d.library.addFormOpen ? " once you close the Add window" : ""))
        if (d.review.count) parts.push(books(d.review.count) + " waiting for you")
        return [parts.join("  ·  ")].concat(d.problems.map(function (p) { return p.name + ": " + p.why })).join("\n")
    }

    Text {
        text: "Drop folder"
        color: panel.pal.ink
        font.pixelSize: 16
        font.family: "Georgia"
    }
    ShelfText {
        objectName: "shelf.dashboard.dropText"
        width: parent.width
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        color: panel.pal.mute
        font.pixelSize: 13
        text: panel.stateText()
    }

    Flow {
        width: parent.width
        spacing: 8
        ShelfButton {
            objectName: "shelf.dashboard.dropSwitch"
            visible: !panel.listing || panel.drop.review.count > 0 || !panel.drop.on
            enabled: !panel.drop || !panel.drop.reviewing || panel.drop.looked
            pal: panel.pal
            compact: true
            primary: panel.listing
            text: !panel.drop ? "" : !panel.listing ? (panel.drop.on ? "Turn off" : "Turn on")
                : panel.drop.picked ? "Share " + panel.books(panel.drop.picked) : panel.drop.on ? "Leave these out" : "Turn on"
            onClicked: {
                if (panel.listing) panel.drop.approve()
                else if (panel.drop.on) panel.drop.setOn(false)
                else panel.drop.startReview()
            }
        }
        ShelfButton {
            objectName: "shelf.dashboard.dropCancel"
            visible: panel.listing
            pal: panel.pal
            compact: true
            text: panel.drop && panel.drop.on ? "Turn off" : "Cancel"
            onClicked: panel.drop.on ? panel.drop.setOn(false) : panel.drop.cancelReview()
        }
        ShelfCheck {
            objectName: "shelf.drop.ask"
            visible: panel.listing || (!!panel.drop && panel.drop.on)
            height: 44
            pal: panel.pal
            checked: !!panel.drop && panel.drop.askFirst
            text: "Ask me before sharing books I put in later"
            onToggled: panel.drop.askFirst = !panel.drop.askFirst
        }
    }

    ShelfCheck {
        objectName: "shelf.drop.all"
        visible: panel.listing && panel.drop.review.count > 0
        width: parent.width
        pal: panel.pal
        checked: visible && panel.drop.picked === panel.drop.review.count
        text: panel.drop ? panel.drop.picked + " of " + panel.books(panel.drop.review.count) + " ticked"
                           + (panel.drop.unread.length ? "  ·  reading titles, " + panel.drop.unread.length + " to go" : "") : ""
        onToggled: panel.drop.pickAll(!checked)
    }

    // Only the rows in sight exist, so a folder with thousands stays quick.
    ListView {
        id: list
        objectName: "shelf.drop.list"
        visible: panel.listing && count > 0
        width: parent.width
        height: Math.min(contentHeight, 300)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: panel.drop ? panel.drop.review : null
        delegate: Item {
            id: row
            required property int index
            required property string name
            required property string title
            required property string author
            required property string note
            required property bool picked
            width: list.width
            height: fields.y + fields.height + 10

            ShelfCheck {
                objectName: "shelf.drop.tick"
                pal: panel.pal
                checked: row.picked
                text: row.name + (row.note ? "  ·  " + row.note : "")
                width: parent.width
                onToggled: panel.drop.pick(row.index, !row.picked)
            }
            Grid {
                id: fields
                x: 30
                y: 34
                columns: panel.narrow ? 1 : 2
                spacing: 8
                readonly property real each: panel.narrow ? row.width - 38 : (row.width - 46) / 2
                opacity: row.picked ? 1 : 0.5
                ShelfField {
                    objectName: "shelf.drop.title"
                    width: fields.each
                    pal: panel.pal
                    placeholder: "Title"
                    text: row.title
                    onTextChanged: if (editing) panel.drop.change(row.index, "title", text)
                }
                ShelfField {
                    objectName: "shelf.drop.author"
                    width: fields.each
                    pal: panel.pal
                    placeholder: "Author"
                    text: row.author
                    onTextChanged: if (editing) panel.drop.change(row.index, "author", text)
                }
            }
        }
    }
}

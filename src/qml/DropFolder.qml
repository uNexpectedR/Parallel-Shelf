import QtQuick 2.15
import QtCore
import Qt.labs.folderlistmodel 2.15
import "catalog.js" as Catalog

// The drop folder: every book put in it is added and shared, one at a time.
// For a machine that is always on and is filled over SSH. Off until turned on.
//
// It is one fixed folder, so that no folder with other files in it can be
// chosen by mistake. Files in it are only read. The folder is looked at every
// lookMs; between looks nothing is held and nothing runs.
Item {
    id: drop

    property var library
    readonly property string folderName: "Parallel Shelf Drop"
    property string folder: Catalog.pathOf(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/\/+$/, "") + "/" + folderName
    property bool on: false
    property int lookMs: 30000
    property int stillMs: 60000         // a file must not change for this long: it may still be on its way
    property int stepMs: 1000           // between two books, so the core and the screen stay free
    readonly property int listEvery: 10 // in a long run the list goes out after this many books
    readonly property int triesMax: 3

    property var seen: new Set()        // files dealt with, by name, size and time; saved
    property var firstSeen: ({})        // files that wait to be still: when each was first seen as it is
    property var tries: ({})
    property var queue: []
    property var job: null
    property int added: 0
    property int skipped: 0
    property var problems: []           // the last few: { name, why }
    property var counted: null          // asked for the number of books only

    signal seenSaved(string text)

    function load(text) {
        try { seen = new Set(JSON.parse(text || "[]")) } catch (e) { seen = new Set() }
    }

    function setOn(value) {
        if (on === value) return
        on = value
        queue = []
        firstSeen = {}
        tries = {}
        added = 0
        skipped = 0
        problems = []
        if (on) look()
        else {
            job = null
            library.cancelFolderShare()
            library.sendHeldList()
        }
    }

    // How many books are in the folder now, before it is turned on.
    function count(done) {
        counted = done
        look()
    }

    // A new listing each time: a kept one does not hear of a file that grows.
    function look() {
        listing.active = false
        listing.active = true
    }

    function markOf(row) {
        return Qt.md5(row.name + "\n" + row.size + "\n" + row.at).slice(0, 16)
    }

    function read(model) {
        var rows = []
        for (var i = 0; i < model.count; i++) {
            var name = String(model.get(i, "fileName") || "")
            // Only what is in this folder itself. A folder that is not there
            // is listed as another one: its files have another path.
            if (!name || name.charAt(0) === "." || model.get(i, "fileIsDir") || !Catalog.kindOf(name)
                    || String(model.get(i, "filePath")) !== folder + "/" + name) continue
            var row = { name: name, path: folder + "/" + name, size: Number(model.get(i, "fileSize")) || 0,
                        at: Number(model.get(i, "fileModified")) || 0 }
            row.mark = markOf(row)
            rows.push(row)
        }
        listing.active = false
        if (counted) {
            var done = counted
            counted = null
            done(rows.length)
        }
        if (!on) return
        var now = Date.now(), waiting = {}
        queue = rows.filter(function (row) {
            if (seen.has(row.mark) || tries[row.mark] >= triesMax || (job && job.mark === row.mark)) return false
            waiting[row.mark] = firstSeen[row.mark] || now
            return row.size > 0 && now - waiting[row.mark] >= stillMs
        })
        firstSeen = waiting
    }

    // What you do yourself goes first.
    function blocked() {
        return library.storageState !== "running" || library.sharing || library.addFormOpen || library.stoppingShare
    }

    function step() {
        if (job) return
        if (!queue.length || library.listHeld >= listEvery || blocked()) {
            library.sendHeldList()
            if (!queue.length || blocked()) return
        }
        var row = queue[0]
        queue = queue.slice(1)
        job = row
        library.files.fileMeta(row.path, function (meta, why) {
            if (job !== row) return
            if (!meta) settle(row, why)
            else if (meta.link !== false) {
                settle(row, meta.link ? Catalog.LINK_FILE : "The core of Parallel Shelf is too old for this.")
            } else if (blocked()) {
                job = null              // it comes back at the next look
            } else {
                library.shareFromFolder(titleOf(row.name, meta), meta.author, row.path,
                                        function (failed) { if (job === row) settle(row, failed) })
            }
        })
    }

    // A file name loses its last number (often a catalogue number). Nobody
    // looks at the title here, so a volume number stays: "Dune 2" is not "Dune".
    function titleOf(name, meta) {
        var title = meta.title || Catalog.titleFromFilename(name)
        var volume = meta.source === "filename" ? /[ _-](\d{1,3})\.[^.]+$/.exec(name) : null
        return volume && !/\d$/.test(title) ? title + " " + volume[1] : title
    }

    function report(row, why) {
        problems = problems.concat([{ name: row.name, why: why }]).slice(-5)
    }

    function settle(row, why) {
        job = null
        if (!why) added++
        else if (why === Catalog.ALREADY_ON_SHELF || why === Catalog.TAKEN_OFF) {
            skipped++
            report(row, why)
        } else {
            tries[row.mark] = why === Catalog.LINK_FILE ? triesMax : (tries[row.mark] || 0) + 1
            if (tries[row.mark] >= triesMax) report(row, why)
            return
        }
        seen.add(row.mark)
        // The oldest go first; far more files than one shelf holds.
        if (seen.size > Catalog.WORKS_MAX) seen.delete(seen.values().next().value)
        save.start()
    }

    Timer { id: save; interval: 500; onTriggered: drop.seenSaved(JSON.stringify(Array.from(drop.seen))) }
    Timer { interval: drop.lookMs; repeat: true; running: drop.on; onTriggered: drop.look() }
    Timer {
        interval: drop.stepMs; repeat: true
        running: drop.on && !drop.job && (drop.queue.length > 0 || drop.library.listHeld > 0)
        onTriggered: drop.step()
    }
    Loader {
        id: listing
        active: false
        sourceComponent: FolderListModel {
            id: files
            folder: "file://" + drop.folder.split("/").map(encodeURIComponent).join("/")
            showDirs: false
            nameFilters: Catalog.BOOK_EXT.map(function (ext) { return "*." + ext })
            caseSensitive: false
            onStatusChanged: if (status === FolderListModel.Ready) Qt.callLater(drop.read, files)
        }
    }
}

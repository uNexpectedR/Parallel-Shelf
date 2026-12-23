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
//
// Before it is turned on, the books in it are listed (review) with the title
// and author of each, to change or leave out. Later books are shared by
// themselves, or listed too with askFirst.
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

    property bool askFirst: false
    property bool reviewing: false      // listed, not turned on yet
    property alias review: review       // rows { mark, name, path, title, author, picked, note }
    property int picked: 0
    property bool looked: false         // the first look for the list is done
    property var marks: []              // the marks of the rows, in their order
    property bool reading: false
    property var unread: []             // marks of rows whose title was not read yet
    property var plan: ({})             // approved: mark -> [title, author]; saved
    property var said: ({})             // the same by name, false for left out: a file that was still arriving
    property double saidUntil: 0

    signal seenSaved(string text)
    signal planSaved(string text)

    function load(seenText, planText) {
        try { seen = new Set(JSON.parse(seenText || "[]")) } catch (e) { seen = new Set() }
        try { plan = JSON.parse(planText || "{}") || {} } catch (e) { plan = {} }
    }

    ListModel { id: review }

    function startReview() {
        clearReview()
        looked = false
        reviewing = true
        look()
    }

    function cancelReview() {
        reviewing = false
        clearReview()
    }

    function clearReview() {
        review.clear()
        marks = []
        unread = []
        picked = 0
    }

    function pick(i, value) {
        if (i < 0 || i >= review.count || review.get(i).picked === value) return
        review.setProperty(i, "picked", value)
        picked += value ? 1 : -1
    }

    function pickAll(value) {
        for (var i = 0; i < review.count; i++) pick(i, value)
    }

    // field: "title" or "author"
    function change(i, field, text) {
        if (i < 0 || i >= review.count || review.get(i)[field] === text) return
        review.setProperty(i, field, text)
    }

    // The ticked books are shared; the others are not asked about again.
    function approve() {
        var next = {}, words = Object.assign({}, said), waits = new Set(unread)
        for (var i = 0; i < review.count; i++) {
            var row = review.get(i)
            var title = Catalog.cleanText(row.title, Catalog.TITLE_MAX)
            var author = Catalog.cleanText(row.author, Catalog.AUTHOR_MAX)
            // null: as the file says (not read yet, or the field was emptied)
            var names = waits.has(row.mark) ? [title === Catalog.titleFromFilename(row.name) ? null : title || null, author || null]
                                            : [title || null, author]
            words[row.name] = row.picked ? names : false
            if (row.picked) next[row.mark] = names
            else remember(row.mark)
        }
        for (var mark in plan)
            if (!seen.has(mark) && !next[mark]) next[mark] = plan[mark]
        plan = next
        said = words
        saidUntil = Date.now() + 600000
        save.start()
        cancelReview()
        if (on) look()
        else setOn(true)
    }

    // Titles and authors, one file after the other: the core reads each file.
    function readNext() {
        while (unread.length && marks.indexOf(unread[0]) < 0) unread = unread.slice(1)
        if (!unread.length || reading) return
        var mark = unread[0], row = review.get(marks.indexOf(mark))
        reading = true
        library.files.fileMeta(row.path, function (meta, why) {
            reading = false
            var i = marks.indexOf(mark)
            unread = unread.filter(function (m) { return m !== mark })
            if (i >= 0) {
                var name = review.get(i).name
                // What was typed meanwhile stays.
                if (meta && review.get(i).title === Catalog.titleFromFilename(name)) review.setProperty(i, "title", titleOf(name, meta))
                if (meta && !review.get(i).author) review.setProperty(i, "author", meta.author || "")
                var note = !meta ? why : meta.link ? Catalog.LINK_FILE
                         : library.titleAlreadyListed(review.get(i).title, review.get(i).author) ? Catalog.ALREADY_ON_SHELF : ""
                if (note) {
                    review.setProperty(i, "note", note)
                    if (meta) pick(i, false)
                }
            }
            Qt.callLater(readNext)
        })
    }

    function listForReview(rows) {
        var here = {}, i
        rows.forEach(function (row) { here[row.mark] = true })
        for (i = review.count - 1; i >= 0; i--) {
            if (here[marks[i]]) continue
            pick(i, false)
            review.remove(i)
            marks.splice(i, 1)
        }
        var known = new Set(marks), fresh = []
        rows.forEach(function (row) {
            if (known.has(row.mark) || seen.has(row.mark) || planned(row) !== undefined) return
            fresh.push({ mark: row.mark, name: row.name, path: row.path, title: Catalog.titleFromFilename(row.name),
                         author: "", picked: true, note: "" })
        })
        if (!fresh.length) return
        review.append(fresh)
        marks = marks.concat(fresh.map(function (r) { return r.mark }))
        unread = unread.concat(fresh.map(function (r) { return r.mark }))
        picked += fresh.length
        readNext()
    }

    // [title, author] when approved, false when left out, undefined when not asked.
    function planned(row) {
        return plan[row.mark] || (Date.now() < saidUntil ? said[row.name] : undefined)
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
            cancelReview()
        }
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
        if (reviewing) {
            listForReview(rows)
            looked = true
        }
        if (!on) return
        var now = Date.now(), waiting = {}
        var still = rows.filter(function (row) {
            if (seen.has(row.mark)) return false
            if (planned(row) === false) {       // left out, and changed since
                remember(row.mark)
                return false
            }
            if (tries[row.mark] >= triesMax || (job && job.mark === row.mark)) return false
            waiting[row.mark] = firstSeen[row.mark] || now
            return row.size > 0 && now - waiting[row.mark] >= stillMs
        })
        firstSeen = waiting
        if (askFirst || review.count) listForReview(askFirst ? still : still.filter(function (row) { return marks.indexOf(row.mark) >= 0 }))
        queue = still.filter(function (row) { return marks.indexOf(row.mark) < 0 })
    }

    // What you do yourself goes first.
    function blocked() {
        return library.storageState !== "running" || library.sharing || library.addFormOpen
            || library.stoppingShare || library.stopTotal > 0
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
                var own = planned(row) || [null, null]
                library.shareFromFolder(own[0] === null ? titleOf(row.name, meta) : own[0],
                                        own[1] === null ? meta.author : own[1], row.path,
                                        function (failed) { if (job === row) settle(row, failed) })
            }
        })
    }

    // A title made from a file name loses its numbers at the end (often a
    // catalogue number). Here they stay: "IMG_0002" is not "IMG_0001", and a
    // book is skipped when its title is on the shelf. Every file gets a title.
    function titleOf(name, meta) {
        if (meta.source !== "filename" && meta.title) return meta.title
        var base = name.replace(/\.[^.]+$/, ""), title = Catalog.titleFromFilename(name)
        var numbers = /[^ _-]((?:[ _-]+\d+)+)$/.exec(base)
        if (title && numbers) title += numbers[1].replace(/[ _-]+/g, " ")
        return title || Catalog.cleanText(base, Catalog.TITLE_MAX) || "Book"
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
        remember(row.mark)
    }

    function remember(mark) {
        seen.add(mark)
        // The oldest go first; far more files than one shelf holds.
        if (seen.size > Catalog.WORKS_MAX) seen.delete(seen.values().next().value)
        save.start()
    }

    function saveAll() {
        var left = {}
        for (var mark in plan) if (!seen.has(mark)) left[mark] = plan[mark]
        plan = left
        planSaved(JSON.stringify(left))
        seenSaved(JSON.stringify(Array.from(seen)))
    }

    onAskFirstChanged: {
        queue = []
        if (on) look()
    }

    Timer { id: save; interval: 500; onTriggered: drop.saveAll() }
    Timer { interval: drop.lookMs; repeat: true; running: drop.on || drop.reviewing; onTriggered: drop.look() }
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

import QtQuick 2.15
import "catalog.js" as Catalog

// Unified "Find a free book" sheet: searches Project Gutenberg and the Internet Archive
// at the same time, or looks up legal open-access papers by DOI through OpenAlex when
// the query contains only DOIs. All network calls run inside parallel_shelf_core.
Item {
    id: box

    property var pal: ({ paper: "#f3eee4", white: "#fffcf7", line: "#d5cec0", ink: "#1c2321",
                         mute: "#5c675f", teal: "#6a838b", tealDeep: "#4f686f", paperDeep: "#e7dfd0" })
    property var library: null
    property bool picking: false

    property bool updatingCatalog: false
    property bool searchingBooks: false
    property bool searchingIa: false
    property bool findingDoi: false
    property bool downloading: false
    property string downloadingId: ""
    property string downloadingSource: ""
    property bool downloadingDoi: false
    property bool batchGetting: false
    property string batchKind: "" // "books" or "doi"
    property var batchState: null
    property int opGen: 0

    property bool showingDoi: false
    property string lastQuery: ""
    property var pgRows: []
    property var iaRows: []
    property var bookRows: []
    property var pgSearchState: ({ done: false, ok: false, count: 0, error: "" })
    property var iaSearchState: ({ done: false, ok: false, count: 0, error: "" })
    property var selectedBooks: []
    property var rowErrors: ({})
    property var rowSourceErrors: ({})
    property string bookStatus: ""
    property bool bookSearched: false

    property var doiPaper: null
    property var doiBatchErrors: []
    property string failedLandingUrl: ""

    readonly property int iaCutoff: Catalog.iaCutoffYear()
    // Covers shown in Internet Archive rows: identifier -> image source ("" = asked, none yet).
    property var iaCoverSrc: ({})
    property var iaCoverMapped: []
    property int iaCoverGen: 0
    // Per-row Internet Archive picked file preview: identifier -> {state, format, size, usable, note}.
    property var iaFileInfo: ({})
    property var iaInfoQueue: []
    property int iaInfoInFlight: 0
    property int iaInfoMaxInFlight: 3
    property int iaInfoGen: 0
    // Rows that turned out to have no usable file (source:id -> plain reason); tick cleared & disabled.
    property var unusableRows: ({})

    signal batchReady(var items, int failedCount)

    readonly property bool hasIaSelected: Catalog.hasArchiveSelection(selectedBooks)
    readonly property var selectionSummary: Catalog.freeSelectionSummary(selectedBooks, iaFileInfo)
    readonly property bool busy: updatingCatalog || searchingBooks || findingDoi || searchingIa
                                 || downloading || batchGetting || !!(library && library.fetchingChain)

    property alias bookSearchInput: bookSearchField
    property alias bookSearchButton: bookSearchBtn
    property alias bookStatusLabel: bookStatusText
    property alias selectedCountLabel: selectedCountText
    property alias largeWarningLabel: largeWarningText
    property alias getSelectedButton: getSelectedBtn
    property alias clearSelectedButton: clearSelectedBtn
    property alias getPdfButton: getPdfBtn
    property alias landingUrlInput: landingUrlEdit
    property alias closeButton: closeBtn
    property alias creditLabel: bookCreditText

    function open() {
        picking = true
        failedLandingUrl = ""
        focusSearch()
    }

    function focusSearch() {
        bookSearchField.focusInput()
        Qt.callLater(function () {
            if (box.picking)
                bookSearchField.focusInput()
        })
    }

    function close() {
        var wasBatch = box.batchGetting
        var partialPaths = (wasBatch && box.batchState && box.batchState.fetched)
            ? Catalog.unsharedStagedPaths(box.batchState.fetched) : []
        opGen++
        resetIaInfo()
        if (library && library.fetchingChain
                && typeof library.cancelChainFetch === "function") {
            library.cancelChainFetch()
        }
        if (library && library.batchFreeBookGetting !== undefined)
            library.batchFreeBookGetting = false
        if (partialPaths.length && library && typeof library.discardStagedPaths === "function")
            library.discardStagedPaths(partialPaths)
        updatingCatalog = false
        searchingBooks = false
        searchingIa = false
        findingDoi = false
        downloading = false
        downloadingId = ""
        downloadingSource = ""
        downloadingDoi = false
        batchGetting = false
        batchKind = ""
        batchState = null
        picking = false
        bookSearchField.focus = false
    }

    // ---- Search (DOI routing or simultaneous Gutenberg + Internet Archive) --

    function finishSourceUpdate(gen, query) {
        if (gen !== box.opGen || !box.picking) return
        box.bookRows = Catalog.mergeFreeBookRows(box.pgRows, box.iaRows)
        box.bookStatus = Catalog.freeSearchStatus(query, box.pgSearchState, box.iaSearchState)
    }

    function runPgSearch(gen, query) {
        if (gen !== box.opGen || !box.picking) return
        box.updatingCatalog = false
        box.searchingBooks = true
        box.library.freeCatalogSearch(query, 30, function (res) {
            if (gen !== box.opGen || !box.picking) return
            box.searchingBooks = false
            box.bookSearched = true
            if (!res.ok) {
                box.pgRows = []
                box.pgSearchState = {
                    done: true,
                    ok: false,
                    count: 0,
                    error: res.error || "Could not search Project Gutenberg."
                }
            } else {
                box.pgRows = res.rows || []
                box.pgSearchState = {
                    done: true,
                    ok: true,
                    count: box.pgRows.length,
                    error: ""
                }
            }
            box.finishSourceUpdate(gen, query)
        })
    }

    function startSearch() {
        if (box.busy) return
        var rawText = String(bookSearchField.text || "")
        var query = rawText.replace(/^\s+|\s+$/g, "")
        if (!query) {
            box.bookStatus = "Type a title, author or DOI to search."
            return
        }

        // Only DOIs (and nothing else) -> OpenAlex paper lookup, no book search.
        var doiQuery = Catalog.parseDoiQuery(rawText, Catalog.FREE_BATCH_MAX)
        if (doiQuery.isDoi) {
            box.resetIaInfo()
            box.showingDoi = true
            if (doiQuery.entries.length > 1) {
                if (doiQuery.capped && doiQuery.message)
                    box.bookStatus = doiQuery.message
                box.startBatchDoiGet(doiQuery)
                return
            }
            box.startDoiFind(doiQuery.entries[0].raw)
            return
        }

        // Anything else -> search Project Gutenberg and the Internet Archive at once.
        box.showingDoi = false
        box.doiPaper = null
        box.doiBatchErrors = []
        box.failedLandingUrl = ""
        box.releaseIaCovers()
        box.resetIaInfo()
        box.pgRows = []
        box.iaRows = []
        box.bookRows = []
        box.rowErrors = ({})
        box.rowSourceErrors = ({})
        box.unusableRows = ({})
        box.lastQuery = query

        var gen = ++box.opGen
        var canPg = !!(box.library && typeof box.library.freeCatalogSearch === "function")
        var canIa = !!(box.library && typeof box.library.iaSearch === "function")

        box.pgSearchState = {
            done: !canPg,
            ok: false,
            count: 0,
            error: canPg ? "" : "Project Gutenberg search is not available right now."
        }
        box.iaSearchState = {
            done: !canIa,
            ok: false,
            count: 0,
            error: canIa ? "" : "Internet Archive search is not available right now."
        }
        box.searchingBooks = canPg
        box.searchingIa = canIa
        box.updatingCatalog = false
        box.bookStatus = Catalog.freeSearchStatus(query, box.pgSearchState, box.iaSearchState)

        if (!canPg && !canIa) return

        if (canPg) {
            if (!box.library.freeCatalogChecked && typeof box.library.freeCatalogUpdate === "function") {
                box.updatingCatalog = true
                box.library.freeCatalogUpdate(false, function (upd) {
                    if (gen !== box.opGen || !box.picking) return
                    box.updatingCatalog = false
                    if (!upd.ok) {
                        box.searchingBooks = false
                        box.pgSearchState = {
                            done: true,
                            ok: false,
                            count: 0,
                            error: upd.error || "Could not get the free book list from Project Gutenberg."
                        }
                        box.finishSourceUpdate(gen, query)
                        return
                    }
                    box.library.freeCatalogChecked = true
                    box.runPgSearch(gen, query)
                })
            } else {
                box.runPgSearch(gen, query)
            }
        }

        if (canIa) {
            box.library.iaSearch(query, Catalog.FREE_IA_ROWS, function (res) {
                if (gen !== box.opGen || !box.picking) return
                box.searchingIa = false
                if (!res.ok) {
                    box.iaRows = []
                    box.iaSearchState = {
                        done: true,
                        ok: false,
                        count: 0,
                        error: res.error || "Could not search the Internet Archive."
                    }
                } else {
                    box.iaRows = res.rows || []
                    box.iaSearchState = {
                        done: true,
                        ok: true,
                        count: box.iaRows.length,
                        error: ""
                    }
                }
                box.finishSourceUpdate(gen, query)
            })
        }
    }

    // ---- Selection & unified batch download --------------------------------

    function markRowUnusable(source, id, reason) {
        var src = source === "archive" ? "archive" : "gutenberg"
        var key = Catalog.batchRowKey(id, src)
        if (!key) return
        var msg = String(reason || "This book has no EPUB or PDF copy on the Internet Archive.")
        var nextUnusable = {}
        var k
        for (k in box.unusableRows) nextUnusable[k] = box.unusableRows[k]
        nextUnusable[key] = msg
        box.unusableRows = nextUnusable
        var nextErrs = {}
        for (k in box.rowSourceErrors) nextErrs[k] = box.rowSourceErrors[k]
        nextErrs[key] = msg
        box.rowSourceErrors = nextErrs
        box.selectedBooks = Catalog.removeBatchSelection(box.selectedBooks, id, src)
    }

    function toggleBookSelection(row) {
        if (box.busy || !row || row.id === undefined || row.id === null) return
        var src = (row.source === "archive") ? "archive" : "gutenberg"
        var srcKey = Catalog.batchRowKey(row.id, src)
        if (box.unusableRows && box.unusableRows[srcKey]) return
        var res = Catalog.toggleBatchSelection(box.selectedBooks, row, Catalog.FREE_BATCH_MAX)
        box.selectedBooks = res.selected
        if (res.capped && res.message) {
            box.bookStatus = res.message
        } else if (box.bookStatus === Catalog.FREE_BATCH_CAP_MSG) {
            box.bookStatus = ""
        }
    }

    function clearSelection() {
        if (box.busy) return
        box.selectedBooks = []
        box.rowErrors = ({})
        var kept = {}
        var k
        for (k in box.unusableRows) kept[k] = box.unusableRows[k]
        box.rowSourceErrors = kept
        if (box.bookStatus === Catalog.FREE_BATCH_CAP_MSG)
            box.bookStatus = ""
    }

    function getGutenbergBook(row) {
        if (box.busy || !row || !row.id) return
        if (!box.library || typeof box.library.startFreeBookFetch !== "function") {
            box.bookStatus = "Download is not available right now."
            return
        }
        box.downloading = true
        box.downloadingId = String(row.id)
        box.downloadingSource = "gutenberg"
        box.downloadingDoi = false
        box.bookStatus = "Downloading “" + row.title + "”…"
        box.library.startFreeBookFetch("gutenberg", String(row.id), row.title || "", row.authors || "", "", false)
    }

    function finishBatchGet() {
        var st = box.batchState
        var kind = box.batchKind
        box.batchGetting = false
        box.batchKind = ""
        box.batchState = null
        box.downloading = false
        box.downloadingId = ""
        box.downloadingSource = ""
        box.downloadingDoi = false
        box.findingDoi = false
        if (box.library && box.library.batchFreeBookGetting !== undefined)
            box.library.batchFreeBookGetting = false
        var fetched = (st && st.fetched) ? st.fetched.slice() : []
        var errs = (st && st.errors) ? st.errors : ({})
        var sourceErrs = (st && st.sourceErrors) ? st.sourceErrors : ({})
        var failCount = Object.keys(sourceErrs).length || Object.keys(errs).length
        if (kind === "books") {
            box.rowErrors = errs
            var mergedErrs = {}
            var ek
            for (ek in box.unusableRows) mergedErrs[ek] = box.unusableRows[ek]
            for (ek in sourceErrs) mergedErrs[ek] = sourceErrs[ek]
            box.rowSourceErrors = mergedErrs
        }
        if (!fetched.length) {
            if (kind === "doi") {
                box.bookStatus = "None of those DOIs had a free PDF that could be downloaded."
            } else {
                var errKeys = Object.keys(sourceErrs)
                if (errKeys.length === 1)
                    box.bookStatus = String(sourceErrs[errKeys[0]])
                else
                    box.bookStatus = "None of the selected books could be downloaded."
            }
            return
        }
        if (kind === "books")
            box.selectedBooks = []
        // Fill the review list before the search closes, so whoever watches picking (Main, after
        // Public Domain Books) already sees the batch and keeps the Add form open.
        box.batchReady(fetched, failCount)
        box.picking = false
    }

    function stepBatchBooks(gen) {
        if (gen !== box.opGen || !box.picking || !box.batchGetting || box.batchKind !== "books")
            return
        var st = box.batchState
        if (!st || st.index >= st.queue.length) {
            box.finishBatchGet()
            return
        }
        var cur = st.queue[st.index]
        var src = cur.source === "archive" ? "archive" : "gutenberg"
        box.downloading = true
        box.downloadingId = String(cur.id)
        box.downloadingSource = src
        box.downloadingDoi = false
        var label = cur.title || (src === "archive" ? String(cur.id) : ("Book #" + cur.id))
        box.bookStatus = Catalog.batchProgressText("Getting", st.index + 1, st.queue.length, label)
        if (src === "archive") {
            box.library.startFreeBookFetch("archive", String(cur.id), cur.title || "", cur.authors || "", "", true, "auto")
        } else {
            box.library.startFreeBookFetch("gutenberg", String(cur.id), cur.title || "", cur.authors || "", "", true)
        }
    }

    function startBatchBookGet() {
        if (box.busy || !box.selectedBooks.length) return
        if (!box.library || typeof box.library.startFreeBookFetch !== "function") {
            box.bookStatus = "Download is not available right now."
            return
        }
        var plan = Catalog.createBatchGetPlan(box.selectedBooks, Catalog.FREE_BATCH_MAX)
        if (!plan.items.length) return
        var gen = ++box.opGen
        box.rowErrors = ({})
        var keptErrs = {}
        var uk
        for (uk in box.unusableRows) keptErrs[uk] = box.unusableRows[uk]
        box.rowSourceErrors = keptErrs
        box.batchKind = "books"
        box.batchState = Catalog.createBatchGetState(plan.items)
        box.batchGetting = true
        box.downloading = true
        box.downloadingDoi = false
        if (box.library.batchFreeBookGetting !== undefined)
            box.library.batchFreeBookGetting = true
        box.stepBatchBooks(gen)
    }

    // ---- Internet Archive covers & size previews ---------------------------

    function setIaFileInfo(key, info) {
        var next = {}
        var k
        for (k in box.iaFileInfo) next[k] = box.iaFileInfo[k]
        next[key] = info
        box.iaFileInfo = next
    }

    function resetIaInfo() {
        box.iaInfoGen++
        box.iaInfoInFlight = 0
        box.iaInfoQueue = []
        box.iaFileInfo = ({})
    }

    // Looks up each on-screen IA row's picked format and size (a few at a time, cached per
    // identifier in Library, cancelled on close or new search).
    function requestIaInfo(id) {
        var key = String(id || "")
        if (!key || !box.library || typeof box.library.iaFiles !== "function") return
        if (Object.prototype.hasOwnProperty.call(box.iaFileInfo, key)) return
        box.setIaFileInfo(key, { state: "loading", format: "", size: 0, usable: true, note: "" })
        box.iaInfoQueue = box.iaInfoQueue.concat([key])
        box.pumpIaInfo()
    }

    function pumpIaInfo() {
        while (box.iaInfoInFlight < box.iaInfoMaxInFlight
                && box.iaInfoQueue.length > 0
                && box.picking) {
            var key = box.iaInfoQueue[0]
            box.iaInfoQueue = box.iaInfoQueue.slice(1)
            box.iaInfoInFlight++
            var gen = box.iaInfoGen
            var sync = true
            ;(function (rowKey, reqGen) {
                box.library.iaFiles(rowKey, function (info) {
                    if (reqGen !== box.iaInfoGen || !box.picking) return
                    box.iaInfoInFlight = Math.max(0, box.iaInfoInFlight - 1)
                    if (!info || !info.ok) {
                        box.setIaFileInfo(rowKey, { state: "error", format: "", size: 0, usable: true, note: "" })
                    } else if (!info.picked) {
                        var msg = info.note || "This book has no EPUB or PDF copy on the Internet Archive."
                        box.setIaFileInfo(rowKey, { state: "ready", format: "", size: 0, usable: false, note: msg })
                        box.markRowUnusable("archive", rowKey, msg)
                    } else {
                        box.setIaFileInfo(rowKey, {
                            state: "ready",
                            format: info.picked.format,
                            size: info.picked.size,
                            usable: true,
                            note: ""
                        })
                    }
                    if (!sync) box.pumpIaInfo()
                })
            })(key, gen)
            sync = false
        }
    }

    function setIaCover(key, url) {
        var next = {}
        var k
        for (k in box.iaCoverSrc) next[k] = box.iaCoverSrc[k]
        next[key] = url
        box.iaCoverSrc = next
    }

    // Covers load one row at a time as rows are drawn (never for rows off screen), through
    // the core; SandboxImages urls are let go when the rows change.
    function requestIaCover(id) {
        var key = String(id || "")
        if (!key || !box.library || typeof box.library.iaCover !== "function") return
        if (Object.prototype.hasOwnProperty.call(box.iaCoverSrc, key)) return
        var gen = box.iaCoverGen
        box.setIaCover(key, "")
        box.library.iaCover(key, function (dataUrl) {
            if (gen !== box.iaCoverGen || !dataUrl) return
            var shown = dataUrl
            if (typeof box.library.sandboxSourceFor === "function") {
                try { shown = String(box.library.sandboxSourceFor(dataUrl) || dataUrl) } catch (e) { shown = dataUrl }
            }
            if (shown !== dataUrl)
                box.iaCoverMapped = box.iaCoverMapped.concat([shown])
            box.setIaCover(key, shown)
        })
    }

    function releaseIaCovers() {
        var mapped = box.iaCoverMapped || []
        box.iaCoverGen++
        box.iaCoverMapped = []
        box.iaCoverSrc = ({})
        if (!mapped.length || !box.library || typeof box.library.sandboxRelease !== "function") return
        var i
        for (i = 0; i < mapped.length; i++) {
            try { box.library.sandboxRelease(mapped[i]) } catch (e) {}
        }
    }

    Component.onDestruction: {
        releaseIaCovers()
        resetIaInfo()
    }

    // ---- Paper by DOI (OpenAlex) -------------------------------------------

    function stepBatchDoi(gen) {
        if (gen !== box.opGen || !box.picking || !box.batchGetting || box.batchKind !== "doi")
            return
        var st = box.batchState
        if (!st || st.index >= st.queue.length) {
            box.finishBatchGet()
            return
        }
        var cur = st.queue[st.index]
        var label = cur.doi || cur.raw
        if (!cur.valid) {
            var badMsg = "Not a valid DOI."
            box.batchState = Catalog.recordBatchGetResult(st, false, { error: badMsg })
            box.doiBatchErrors = box.doiBatchErrors.concat([{ doi: label, error: badMsg }])
            Qt.callLater(function () { box.stepBatchDoi(gen) })
            return
        }
        box.findingDoi = true
        box.downloading = false
        box.downloadingDoi = true
        box.bookStatus = Catalog.batchProgressText("Getting", st.index + 1, st.queue.length, label)
        box.library.openAccessByDoi(cur.raw, function (res) {
            if (gen !== box.opGen || !box.picking || !box.batchGetting || box.batchKind !== "doi")
                return
            box.findingDoi = false
            if (!res.ok || !res.paper) {
                var err = res.error || "No paper with this DOI was found."
                box.batchState = Catalog.recordBatchGetResult(box.batchState, false, { error: err })
                box.doiBatchErrors = box.doiBatchErrors.concat([{ doi: label, error: err }])
                box.stepBatchDoi(gen)
                return
            }
            var paper = res.paper
            if (!paper.pdfUrls || !paper.pdfUrls.length) {
                box.batchState = Catalog.recordBatchGetResult(box.batchState, false, { error: Catalog.FREE_DOI_NO_COPY })
                box.doiBatchErrors = box.doiBatchErrors.concat([{ doi: paper.title || label, error: Catalog.FREE_DOI_NO_COPY }])
                box.stepBatchDoi(gen)
                return
            }
            box.downloading = true
            box.bookStatus = Catalog.batchProgressText("Getting", box.batchState.index + 1, box.batchState.queue.length, paper.title || label)
            box.library.startFreeBookFetch(
                "doi",
                paper.pdfUrls,
                paper.title || "",
                paper.authors || "",
                paper.landingUrl || "",
                true
            )
        })
    }

    function startBatchDoiGet(parsed) {
        if (box.busy || !parsed || !parsed.entries || !parsed.entries.length) return
        if (!box.library || typeof box.library.openAccessByDoi !== "function"
                || typeof box.library.startFreeBookFetch !== "function") {
            box.bookStatus = "DOI lookup is not available right now."
            return
        }
        var planItems = []
        var i
        for (i = 0; i < parsed.entries.length; i++) {
            var e = parsed.entries[i]
            planItems.push({
                id: e.doi || ("doi-" + i),
                raw: e.raw,
                doi: e.doi,
                valid: e.valid,
                title: e.doi || e.raw,
                authors: ""
            })
        }
        var gen = ++box.opGen
        box.doiPaper = null
        box.failedLandingUrl = ""
        box.doiBatchErrors = []
        box.batchKind = "doi"
        box.batchState = Catalog.createBatchGetState(planItems)
        box.batchGetting = true
        box.downloadingDoi = true
        if (box.library.batchFreeBookGetting !== undefined)
            box.library.batchFreeBookGetting = true
        box.stepBatchDoi(gen)
    }

    function startDoiFind(rawDoi) {
        if (box.busy) return
        var raw = String(rawDoi || "").replace(/^\s+|\s+$/g, "")
        if (!raw) {
            box.bookStatus = "Enter a DOI to look up a paper."
            return
        }
        if (!box.library || typeof box.library.openAccessByDoi !== "function") {
            box.bookStatus = "DOI lookup is not available right now."
            return
        }
        var gen = ++box.opGen
        box.findingDoi = true
        box.doiPaper = null
        box.doiBatchErrors = []
        box.failedLandingUrl = ""
        box.bookStatus = "Looking up paper…"
        box.library.openAccessByDoi(raw, function (res) {
            if (gen !== box.opGen || !box.picking) return
            box.findingDoi = false
            if (!res.ok || !res.paper) {
                box.doiPaper = null
                box.bookStatus = res.error || "No paper with this DOI was found."
                return
            }
            box.doiPaper = res.paper
            if (!res.paper.pdfUrls || res.paper.pdfUrls.length === 0) {
                box.bookStatus = Catalog.FREE_DOI_NO_COPY
            } else {
                box.bookStatus = "Free copy found."
            }
        })
    }

    function getDoiPdf() {
        if (box.busy || !box.doiPaper) return
        var urls = box.doiPaper.pdfUrls || []
        if (!urls.length) {
            box.bookStatus = Catalog.FREE_DOI_NO_COPY
            return
        }
        if (!box.library || typeof box.library.startFreeBookFetch !== "function") {
            box.bookStatus = "Download is not available right now."
            return
        }
        box.downloading = true
        box.downloadingId = ""
        box.downloadingSource = ""
        box.downloadingDoi = true
        box.failedLandingUrl = ""
        box.bookStatus = "Downloading PDF…"
        box.library.startFreeBookFetch(
            "doi",
            urls,
            box.doiPaper.title || "",
            box.doiPaper.authors || "",
            box.doiPaper.landingUrl || "",
            false
        )
    }

    Connections {
        target: box.library
        ignoreUnknownSignals: true
        function onFreeBookReady(stagedPath, size, title, author, sourceLabel) {
            if (!box.picking) return
            if (box.batchGetting && box.batchState) {
                var gen = box.opGen
                box.downloading = false
                box.downloadingId = ""
                box.downloadingSource = ""
                box.batchState = Catalog.recordBatchGetResult(box.batchState, true, {
                    path: stagedPath,
                    size: size,
                    title: title,
                    author: author,
                    sourceLabel: sourceLabel
                })
                if (box.batchKind === "books")
                    Qt.callLater(function () { box.stepBatchBooks(gen) })
                else
                    Qt.callLater(function () { box.stepBatchDoi(gen) })
                return
            }
            box.downloading = false
            box.downloadingId = ""
            box.downloadingSource = ""
            box.downloadingDoi = false
            box.picking = false
        }
        function onFreeBookFailed(why, landingUrl) {
            if (!box.picking) return
            if (box.batchGetting && box.batchState) {
                var gen = box.opGen
                var cur = box.batchState.queue[box.batchState.index]
                var msg = why || (box.batchKind === "doi" ? "Could not download a PDF for this paper." : "Could not download this book.")
                box.downloading = false
                box.downloadingId = ""
                box.downloadingSource = ""
                box.batchState = Catalog.recordBatchGetResult(box.batchState, false, { error: msg })
                if (box.batchKind === "books") {
                    box.rowErrors = box.batchState.errors
                    if (cur && cur.source === "archive" && Catalog.isArchiveUnusableError(msg))
                        box.markRowUnusable("archive", cur.id, msg)
                    var mergedSource = {}
                    var sk
                    for (sk in box.unusableRows) mergedSource[sk] = box.unusableRows[sk]
                    for (sk in box.batchState.sourceErrors) mergedSource[sk] = box.batchState.sourceErrors[sk]
                    box.rowSourceErrors = mergedSource
                    Qt.callLater(function () { box.stepBatchBooks(gen) })
                } else {
                    box.doiBatchErrors = box.doiBatchErrors.concat([{
                        doi: cur ? (cur.doi || cur.raw) : "Paper",
                        error: msg
                    }])
                    Qt.callLater(function () { box.stepBatchDoi(gen) })
                }
                return
            }
            var wasDoi = box.downloadingDoi || box.showingDoi
            box.downloading = false
            box.downloadingId = ""
            box.downloadingSource = ""
            box.downloadingDoi = false
            if (wasDoi) {
                box.bookStatus = why || "Could not download a PDF for this paper."
                box.failedLandingUrl = landingUrl || (box.doiPaper ? (box.doiPaper.landingUrl || "") : "")
            } else {
                box.bookStatus = why || "Could not download this book."
            }
        }
    }

    visible: picking
    focus: picking

    Keys.onEscapePressed: function (event) {
        box.close()
        event.accepted = true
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

        Text {
            id: heading
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            textFormat: Text.PlainText
            color: box.pal ? box.pal.ink : "#1c2321"
            font.pixelSize: 18
            font.family: "Georgia"
            text: "Find a free book"
        }

        Rectangle {
            id: topRule
            anchors.top: heading.bottom
            anchors.topMargin: 8
            anchors.left: parent.left
            anchors.right: parent.right
            height: 1
            color: box.pal ? box.pal.line : "#d5cec0"
        }

        Item {
            id: contentPane
            anchors.top: topRule.bottom
            anchors.topMargin: 10
            anchors.bottom: bottomRule.top
            anchors.bottomMargin: 8
            anchors.left: parent.left
            anchors.right: parent.right

            Row {
                id: bookSearchRow
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                spacing: 8

                ShelfField {
                    id: bookSearchField
                    objectName: "shelf.free.search"
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(80, parent.width - bookSearchBtn.width - 8)
                    pal: box.pal
                    enabled: !box.busy
                    placeholder: "Title, author or DOI"
                    onAccepted: box.startSearch()
                }

                ShelfButton {
                    id: bookSearchBtn
                    objectName: "shelf.free.searchBtn"
                    anchors.verticalCenter: parent.verticalCenter
                    pal: box.pal
                    primary: true
                    enabled: !box.busy
                    text: (box.batchGetting && box.batchKind === "doi")
                        ? "Getting…"
                        : ((box.updatingCatalog || box.searchingBooks || box.searchingIa || box.findingDoi)
                           ? "Searching…"
                           : "Search")
                    onClicked: box.startSearch()
                }
            }

            Item {
                id: bookStatusBox
                anchors.top: bookSearchRow.bottom
                anchors.topMargin: box.bookStatus.length > 0 ? 6 : 0
                anchors.left: parent.left
                anchors.right: parent.right
                height: box.bookStatus.length > 0 ? bookStatusText.implicitHeight : 0

                ShelfText {
                    id: bookStatusText
                    objectName: "shelf.free.bookStatus"
                    anchors.left: parent.left
                    anchors.right: parent.right
                    visible: text.length > 0
                    wrapMode: Text.WordWrap
                    textFormat: Text.PlainText
                    color: box.pal ? box.pal.tealDeep : "#4f686f"
                    font.pixelSize: 12
                    text: box.bookStatus
                }
            }

            // ---- Unified books list (Project Gutenberg first, then Internet Archive) --
            ListView {
                id: bookList
                objectName: "shelf.free.bookList"
                visible: !box.showingDoi
                anchors.top: bookStatusBox.bottom
                anchors.topMargin: 6
                anchors.bottom: selectionBar.visible ? selectionBar.top : bookCreditText.top
                anchors.bottomMargin: 8
                anchors.left: parent.left
                anchors.right: parent.right
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                spacing: 4
                model: box.bookRows

                delegate: Rectangle {
                    id: bookRowItem
                    required property var modelData
                    required property int index

                    readonly property string rowIdStr: modelData ? String(modelData.id) : ""
                    readonly property string rowSource: (modelData && modelData.source === "archive") ? "archive" : "gutenberg"
                    readonly property bool isArchive: rowSource === "archive"
                    readonly property string rowSourceKey: rowSource + ":" + rowIdStr
                    readonly property string langTag: Catalog.freeRowLanguageTag(modelData)
                    readonly property string sourceMeta: Catalog.freeRowSourceMeta(modelData)
                    readonly property bool thisDownloading: box.downloading && box.downloadingId === rowIdStr
                                                            && (!box.downloadingSource || box.downloadingSource === rowSource)
                    readonly property bool isChecked: Catalog.isBatchSelected(box.selectedBooks, rowIdStr, rowSource)
                    readonly property bool isUnusable: !!(box.unusableRows && box.unusableRows[rowSourceKey])
                    readonly property var iaPreview: isArchive
                        ? Catalog.iaRowSizePreview(box.iaFileInfo ? box.iaFileInfo[rowIdStr] : null) : null
                    readonly property string rowError: (box.rowSourceErrors && box.rowSourceErrors[rowSourceKey])
                        ? String(box.rowSourceErrors[rowSourceKey]) : ""
                    readonly property string coverSource: (isArchive && box.iaCoverSrc && rowIdStr && box.iaCoverSrc[rowIdStr])
                        ? String(box.iaCoverSrc[rowIdStr]) : ""

                    width: bookList.width
                    height: Math.max(isArchive ? 64 : 54, rowInfoCol.implicitHeight + 14)
                    radius: 6
                    color: (index % 2 === 0)
                        ? (box.pal ? box.pal.paper : "#f3eee4")
                        : "transparent"

                    Component.onCompleted: {
                        if (isArchive) {
                            box.requestIaCover(rowIdStr)
                            box.requestIaInfo(rowIdStr)
                        }
                    }

                    MouseArea {
                        objectName: "shelf.free.row." + bookRowItem.rowIdStr
                        anchors.fill: parent
                        enabled: !box.busy && !bookRowItem.isUnusable
                        cursorShape: bookRowItem.isUnusable ? Qt.ArrowCursor : Qt.PointingHandCursor
                        onClicked: box.toggleBookSelection(bookRowItem.modelData)
                    }

                    Item {
                        id: rowCheck
                        objectName: "shelf.free.check." + bookRowItem.rowIdStr
                        anchors.left: parent.left
                        anchors.leftMargin: 2
                        anchors.verticalCenter: parent.verticalCenter
                        width: 34
                        height: parent.height
                        opacity: (box.busy || bookRowItem.isUnusable) ? 0.35 : 1

                        Rectangle {
                            anchors.centerIn: parent
                            width: 20
                            height: 20
                            radius: 4
                            color: bookRowItem.isChecked
                                ? (box.pal ? box.pal.teal : "#6a838b")
                                : (box.pal ? box.pal.white : "#fffcf7")
                            border.width: 1
                            border.color: bookRowItem.isChecked
                                ? (box.pal ? box.pal.teal : "#6a838b")
                                : (box.pal ? box.pal.line : "#d5cec0")

                            ShelfText {
                                anchors.centerIn: parent
                                visible: bookRowItem.isChecked
                                textFormat: Text.PlainText
                                text: "✓"
                                color: box.pal ? box.pal.white : "#fffcf7"
                                font.pixelSize: 13
                                font.bold: true
                            }
                        }
                    }

                    Rectangle {
                        id: iaCoverFrame
                        visible: bookRowItem.isArchive
                        anchors.left: rowCheck.right
                        anchors.leftMargin: 2
                        anchors.verticalCenter: parent.verticalCenter
                        width: visible ? 36 : 0
                        height: 52
                        radius: 3
                        color: box.pal ? box.pal.paperDeep : "#e7dfd0"
                        border.width: 1
                        border.color: box.pal ? box.pal.line : "#d5cec0"
                        clip: true

                        Image {
                            objectName: "shelf.free.ia.cover." + bookRowItem.rowIdStr
                            anchors.fill: parent
                            anchors.margins: 1
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: false
                            sourceSize.height: 104
                            visible: status === Image.Ready
                            source: bookRowItem.coverSource
                        }
                    }

                    Column {
                        id: rowInfoCol
                        anchors.left: bookRowItem.isArchive ? iaCoverFrame.right : rowCheck.right
                        anchors.leftMargin: bookRowItem.isArchive ? 10 : 4
                        anchors.right: bookRowItem.isArchive ? parent.right : rowGetBtn.left
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2

                        ShelfText {
                            width: parent.width
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            color: box.pal ? box.pal.ink : "#1c2321"
                            font.pixelSize: 13
                            text: bookRowItem.modelData ? (bookRowItem.modelData.title || "") : ""
                        }

                        Row {
                            id: metaRow
                            width: parent.width
                            spacing: 6
                            clip: true

                            Rectangle {
                                id: langBadge
                                visible: bookRowItem.langTag.length > 0
                                anchors.verticalCenter: parent.verticalCenter
                                width: visible ? (langBadgeText.implicitWidth + 8) : 0
                                height: 16
                                radius: 3
                                color: box.pal ? box.pal.white : "#fffcf7"
                                border.width: 1
                                border.color: box.pal ? box.pal.line : "#d5cec0"

                                ShelfText {
                                    id: langBadgeText
                                    anchors.centerIn: parent
                                    textFormat: Text.PlainText
                                    color: box.pal ? box.pal.tealDeep : "#4f686f"
                                    font.pixelSize: 10
                                    text: bookRowItem.langTag
                                }
                            }

                            ShelfText {
                                id: rowAuthorsText
                                objectName: "shelf.free.meta." + bookRowItem.rowIdStr
                                readonly property string authorsStr: bookRowItem.modelData ? (bookRowItem.modelData.authors || "") : ""
                                visible: authorsStr.length > 0
                                width: visible
                                    ? Math.min(implicitWidth, Math.max(0, metaRow.width
                                        - (langBadge.visible ? (langBadge.width + 6) : 0)
                                        - (rowSourceText.implicitWidth + 6)))
                                    : 0
                                anchors.verticalCenter: parent.verticalCenter
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                                color: box.pal ? box.pal.mute : "#5c675f"
                                font.pixelSize: 11
                                text: authorsStr
                            }

                            ShelfText {
                                id: rowSourceText
                                objectName: "shelf.free.source." + bookRowItem.rowIdStr
                                anchors.verticalCenter: parent.verticalCenter
                                textFormat: Text.PlainText
                                color: box.pal ? box.pal.tealDeep : "#4f686f"
                                font.pixelSize: 11
                                text: (rowAuthorsText.visible ? "· " : "") + bookRowItem.sourceMeta
                            }
                        }

                        ShelfText {
                            objectName: bookRowItem.isArchive
                                ? ("shelf.free.ia.size." + bookRowItem.rowIdStr)
                                : ("shelf.free.format." + bookRowItem.rowIdStr)
                            visible: bookRowItem.isArchive
                                ? (!bookRowItem.isUnusable && bookRowItem.rowError.length === 0)
                                : bookRowItem.isChecked
                            width: parent.width
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            color: (bookRowItem.iaPreview && bookRowItem.iaPreview.large)
                                ? "#9a5b13"
                                : (box.pal ? box.pal.mute : "#5c675f")
                            font.pixelSize: 11
                            font.bold: !!(bookRowItem.iaPreview && bookRowItem.iaPreview.large)
                            text: bookRowItem.isArchive
                                ? (bookRowItem.iaPreview ? bookRowItem.iaPreview.text : "Checking size…")
                                : "EPUB"
                        }

                        ShelfText {
                            visible: bookRowItem.isArchive && bookRowItem.thisDownloading
                            width: parent.width
                            textFormat: Text.PlainText
                            color: box.pal ? box.pal.tealDeep : "#4f686f"
                            font.pixelSize: 11
                            text: "Getting…"
                        }

                        ShelfText {
                            objectName: "shelf.free.rowError." + bookRowItem.rowIdStr
                            visible: bookRowItem.rowError.length > 0
                            width: parent.width
                            wrapMode: Text.WordWrap
                            textFormat: Text.PlainText
                            color: "#8f3224"
                            font.pixelSize: 11
                            text: bookRowItem.rowError
                        }
                    }

                    ShelfButton {
                        id: rowGetBtn
                        objectName: "shelf.free.get." + bookRowItem.rowIdStr
                        visible: !bookRowItem.isArchive
                        anchors.right: parent.right
                        anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        pal: box.pal
                        compact: true
                        enabled: !box.busy
                        text: bookRowItem.thisDownloading ? "Downloading…" : "Get"
                        onClicked: box.getGutenbergBook(bookRowItem.modelData)
                    }
                }
            }

            // ---- Unified selection bar (totals + >20 MB warning, no format toggle) --
            Rectangle {
                id: selectionBar
                objectName: "shelf.free.selectionBar"
                visible: !box.showingDoi && (box.selectedBooks.length > 0 || (box.batchGetting && box.batchKind === "books"))
                anchors.bottom: bookCreditText.top
                anchors.bottomMargin: 6
                anchors.left: parent.left
                anchors.right: parent.right
                height: visible ? (selectionCol.implicitHeight + 12) : 0
                radius: 6
                color: box.pal ? box.pal.paper : "#f3eee4"
                border.width: 1
                border.color: box.pal ? box.pal.line : "#d5cec0"

                Column {
                    id: selectionCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: 8
                    spacing: 4

                    Flow {
                        width: parent.width
                        spacing: 8

                        ShelfText {
                            id: selectedCountText
                            objectName: "shelf.free.selectedCount"
                            height: 44
                            verticalAlignment: Text.AlignVCenter
                            textFormat: Text.PlainText
                            color: box.pal ? box.pal.ink : "#1c2321"
                            font.pixelSize: 13
                            text: box.selectionSummary.countText
                        }

                        ShelfButton {
                            id: getSelectedBtn
                            objectName: "shelf.free.getSelected"
                            pal: box.pal
                            primary: true
                            compact: true
                            enabled: !box.busy && box.selectedBooks.length > 0
                            text: (box.batchGetting && box.batchKind === "books")
                                ? "Getting…"
                                : Catalog.batchGetButtonLabel(box.selectedBooks.length)
                            onClicked: box.startBatchBookGet()
                        }

                        ShelfButton {
                            id: clearSelectedBtn
                            objectName: "shelf.free.clearSelected"
                            pal: box.pal
                            compact: true
                            enabled: !box.busy && box.selectedBooks.length > 0
                            text: "Clear"
                            onClicked: box.clearSelection()
                        }
                    }

                    ShelfText {
                        id: largeWarningText
                        objectName: "shelf.free.largeWarning"
                        visible: box.selectionSummary.largeWarning.length > 0
                        width: parent.width
                        wrapMode: Text.WordWrap
                        textFormat: Text.PlainText
                        color: "#9a5b13"
                        font.pixelSize: 11
                        text: box.selectionSummary.largeWarning
                    }
                }
            }

            // ---- DOI result card & batch error view (OpenAlex) -------------
            Flickable {
                id: doiBodyFlick
                visible: box.showingDoi
                anchors.top: bookStatusBox.bottom
                anchors.topMargin: 8
                anchors.bottom: bookCreditText.top
                anchors.bottomMargin: 8
                anchors.left: parent.left
                anchors.right: parent.right
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                contentWidth: width
                contentHeight: doiCardCol.implicitHeight

                Column {
                    id: doiCardCol
                    width: doiBodyFlick.width
                    spacing: 8

                    Rectangle {
                        visible: box.doiPaper !== null
                        width: parent.width
                        height: paperInfoCol.implicitHeight + 24
                        radius: 8
                        color: box.pal ? box.pal.paper : "#f3eee4"
                        border.width: 1
                        border.color: box.pal ? box.pal.line : "#d5cec0"

                        Column {
                            id: paperInfoCol
                            x: 12
                            y: 12
                            width: parent.width - 24
                            spacing: 6

                            ShelfText {
                                objectName: "shelf.free.doiTitle"
                                width: parent.width
                                wrapMode: Text.WordWrap
                                textFormat: Text.PlainText
                                color: box.pal ? box.pal.ink : "#1c2321"
                                font.pixelSize: 14
                                font.bold: true
                                text: box.doiPaper ? (box.doiPaper.title || "Untitled paper") : ""
                            }

                            ShelfText {
                                objectName: "shelf.free.doiAuthors"
                                visible: text.length > 0
                                width: parent.width
                                wrapMode: Text.WordWrap
                                textFormat: Text.PlainText
                                color: box.pal ? box.pal.mute : "#5c675f"
                                font.pixelSize: 12
                                text: box.doiPaper ? (box.doiPaper.authors || "") : ""
                            }

                            ShelfText {
                                objectName: "shelf.free.doiYear"
                                visible: !!(box.doiPaper && box.doiPaper.year > 0)
                                width: parent.width
                                textFormat: Text.PlainText
                                color: box.pal ? box.pal.mute : "#5c675f"
                                font.pixelSize: 12
                                text: (box.doiPaper && box.doiPaper.year > 0) ? String(box.doiPaper.year) : ""
                            }

                            ShelfButton {
                                id: getPdfBtn
                                objectName: "shelf.free.getPdf"
                                visible: !!(box.doiPaper && box.doiPaper.pdfUrls && box.doiPaper.pdfUrls.length > 0)
                                pal: box.pal
                                primary: true
                                enabled: !box.busy
                                text: box.downloadingDoi ? "Downloading…" : "Get PDF"
                                onClicked: box.getDoiPdf()
                            }

                            ShelfText {
                                objectName: "shelf.free.noFreeCopy"
                                visible: !!(box.doiPaper && (!box.doiPaper.pdfUrls || box.doiPaper.pdfUrls.length === 0))
                                width: parent.width
                                wrapMode: Text.WordWrap
                                textFormat: Text.PlainText
                                color: box.pal ? box.pal.mute : "#5c675f"
                                font.pixelSize: 12
                                text: Catalog.FREE_DOI_NO_COPY
                            }
                        }
                    }

                    Column {
                        visible: box.doiBatchErrors.length > 0
                        width: parent.width
                        spacing: 4

                        Repeater {
                            model: box.doiBatchErrors
                            Rectangle {
                                required property var modelData
                                width: doiCardCol.width
                                height: doiErrCol.implicitHeight + 12
                                radius: 6
                                color: box.pal ? box.pal.paper : "#f3eee4"
                                border.width: 1
                                border.color: box.pal ? box.pal.line : "#d5cec0"

                                Column {
                                    id: doiErrCol
                                    x: 10
                                    y: 6
                                    width: parent.width - 20
                                    spacing: 2

                                    ShelfText {
                                        width: parent.width
                                        elide: Text.ElideRight
                                        textFormat: Text.PlainText
                                        color: box.pal ? box.pal.ink : "#1c2321"
                                        font.pixelSize: 12
                                        text: modelData ? (modelData.doi || "") : ""
                                    }
                                    ShelfText {
                                        width: parent.width
                                        wrapMode: Text.WordWrap
                                        textFormat: Text.PlainText
                                        color: "#8f3224"
                                        font.pixelSize: 11
                                        text: modelData ? (modelData.error || "") : ""
                                    }
                                }
                            }
                        }
                    }

                    Column {
                        visible: box.failedLandingUrl.length > 0
                        width: parent.width
                        spacing: 4

                        ShelfText {
                            width: parent.width
                            wrapMode: Text.WordWrap
                            textFormat: Text.PlainText
                            color: box.pal ? box.pal.mute : "#5c675f"
                            font.pixelSize: 12
                            text: "Paper page (copy to open in your browser):"
                        }

                        Rectangle {
                            width: parent.width
                            height: landingUrlEdit.contentHeight + 16
                            radius: 6
                            color: box.pal ? box.pal.white : "#fffcf7"
                            border.width: 1
                            border.color: box.pal ? box.pal.line : "#d5cec0"

                            TextEdit {
                                id: landingUrlEdit
                                objectName: "shelf.free.landingUrl"
                                x: 8
                                y: 8
                                width: parent.width - 16
                                readOnly: true
                                selectByMouse: true
                                wrapMode: TextEdit.WrapAnywhere
                                textFormat: TextEdit.PlainText
                                color: box.pal ? box.pal.ink : "#1c2321"
                                selectionColor: box.pal ? box.pal.teal : "#6a838b"
                                font.pixelSize: 12
                                font.family: "Public Sans"
                                text: box.failedLandingUrl
                            }
                        }
                    }
                }
            }

            ShelfText {
                id: bookCreditText
                objectName: "shelf.free.bookCredit"
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
                color: box.pal ? box.pal.mute : "#5c675f"
                font.pixelSize: 11
                text: box.showingDoi ? Catalog.FREE_DOI_CREDIT : Catalog.freeBooksCreditLine(box.iaCutoff)
            }
        }

        Rectangle {
            id: bottomRule
            anchors.bottom: footer.top
            anchors.bottomMargin: 8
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
            height: 44

            ShelfButton {
                id: closeBtn
                objectName: "shelf.free.close"
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                pal: box.pal
                text: box.busy ? "Cancel" : "Close"
                onClicked: box.close()
            }
        }
    }
}

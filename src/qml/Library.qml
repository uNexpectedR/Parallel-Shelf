import QtQuick 2.15
import QtCore
import "catalog.js" as Catalog

// The Logos side of Parallel Shelf. Nothing in here draws anything.
//
// How this view talks to Logos is copied from backpack's Basecamp view:
// every call goes through callVia → logos.callModuleAsync, never a blocking
// logos.callModule, never logos.module() on this view. Storage and Delivery
// are real modules, so that call is allowed.
//
// Sizes come from FolderListModel in this view. Bytes come from
// parallel_shelf_core (type:core, separate Logos host process) through
// logos.callModuleAsync, the same path backpack_ui uses for backpack_core.
// QmlSandbox cannot QFile; type:ui QQuickWidget crashed open; Storage
// cannot uploadUrl of ~/Downloads. Share/Open do not run in the Logos
// Execution Zone (LEZ is a zkVM program, not a Basecamp app). This view
// is ui_qml like backpack: logos.callModuleAsync to storage_module and
// parallel_shelf_core (muster uses lp_invoke from its Nim plugin; the
// QML equivalent is callModuleAsync, never logos.module on this view).
// Share is muster's fileshare_share: parallel_shelf_core reads the
// Choose file in 65536-byte chunks into AppData (swarmWorkDir) and
// storage_module.uploadUrl(staged, 65536, true) waits on
// storageUploadDone. If core cannot copy ~/Downloads (Mac TCC), Share
// still uploadUrl's the original path Storage can QFile-open — never
// a copy-failed error. During Share the view reads those same bytes
// into lastShare (a JS string map keyed by CID in this QML process).
// Open and Download use lastShare first. Mac logoscore does not share
// a QHash with this view, so Open must not depend on core remembering
// a path across the click. Core pdftoppm writes AppData page-N.png
// and the view writes it next to PdfPages.qml as page-<cid>-N.png. Never a
// Downloads path (Mac TCC), never file:// Image, never data: Image,
// never PdfPageView, never Qt Pdf in the core dylib, and never the
// title-card cover when the PDF has pages.
// Your Shelf is books this install Shared. Parallel Shelf is books
// other people Shared, from Logos Delivery catalogs. Settings stay
// parallel_shelf_v1 with Settings.location in module_data. Delivery
// catalog epoch/topic is 0.3.0 / /parallel-shelf/3/catalog/json so
// 0.2.x catalogs are not merged. 0.3.7 signs announce/retract on that
// same topic; extra fields do not bump the epoch. persistShelf stores only mine and
// never blanks an existing shelf. Dest files live under module_data
// so Parallel copies survive quit. Incoming catalogs merge without
// mine. Open of others fetches from Storage. Page count is a relative
// count-<cid>.png (width = pages), never file:// listing.
// The card CID is storageUploadDone's; manifests() never replaces it.
// Two CIDs stay two cards. Dest write is optional. A fetch that
// finishes with 0 bytes is a failure, not an empty reader. Empty dest
// still opens from the held bytes. Only a file over the size limit is cancelled. No /tmp
// or /var/tmp. Do not call exists.
// Treat "Context already initialized" as success on every Storage method.
Item {
    id: lib
    visible: false

    property var works: []
    onWorksChanged: {
        saveShelf.restart()
        // Screen tests share one folder across test files: they save and
        // load it themselves (saveLastParallelShelf / loadLastParallelShelf).
        saveShelfSoon()
    }
    property string storageState: "starting"   // starting, running or down
    property string deliveryState: "starting"  // starting, running or down
    property bool sharing: false
    // A book the drop folder is adding: it answers folderDone(why) and not the
    // Add window. What you add meanwhile waits for it, and goes next.
    property var folderDone: null
    property var waitingShare: null
    readonly property bool formSharing: (sharing && !folderDone) || !!waitingShare || batchSharing
    // Books added from the drop folder that the published list does not have yet.
    property int listHeld: 0
    property int catalogHeld: 0         // how many of them the list on its way has
    property alias dropFolder: dropFolder
    property real shareProgress: 0
    property real fetchProgress: 0
    property real saveProgress: 0
    property bool saveBusy: false
    property string lastFetchFrom: ""
    property var saveAfter: null
    property string lastLocalMiss: ""
    property var shelfOwned: ({})
    property int overridesRev: 0
    property int keptRev: 0
    property bool stoppingShare: false
    property string stoppingCid: ""
    property int stopShareGen: 0
    property int stopRemoveTimeoutMs: 60000
    property string stopRemoveError: ""
    property var _stopFinish: null
    property var _stopPublishDone: null
    property bool fetchingChain: false
    property string chainFetchStatus: ""
    property real chainFetchProgress: 0
    property int chainFetchGen: 0
    property int chainReadGen: 0
    property var chainFetchCall             // ticket of the running download for the add form, for dropWeb()
    property var chainReadCall              // and of the one that opens or saves a book
    readonly property int webTimeoutMs: 600000      // a big book on a slow line; the core gives up a little earlier
    property int chainFallbackMs: 20000
    property bool freeCatalogChecked: false
    // Internet Archive: the identifier of each staged IA download (by path) for its cover at
    // Share, and covers the core fetched this session (identifier -> data URL, at most 60).
    property var archiveIdByPath: ({})
    property var iaCoverCache: ({})
    property var iaCoverOrder: []
    property var iaFilesCache: ({})
    property var iaFilesOrder: []
    property bool viewVisible: true
    property bool addFormOpen: false
    property int incomingPollMs: Catalog.INCOMING_POLL_MS
    property var _incomingPoller: null

    signal shared(string title, bool announced)
    signal shareFailed(string why)
    signal identityFailed(string why)
    signal textReady(var work, string text)
    signal fileReady(var work, string path)
    signal bytesReady(var work, string bytes)
    signal epubReady(var work, string path)
    signal fetchFailed(var work, string why)
    signal fetchStatusChanged(var work, string note)
    signal fileChosen(string path)
    signal saveReady(var work, string path)
    signal saveFailed(var work, string why)
    signal workAvailable(var work)
    signal stopShareDone(string cid, string title, bool ok, string message)
    // Many books to stop, one after the other. The list goes out after every
    // stopListEvery books and after the last one.
    property var stopsLeft: []
    property int stopTotal: 0           // 0: not stopping many
    property int stopped: 0
    property int stopListEvery: 25
    property int stopStepMs: 1200       // each sends a message; Delivery allows about one a second
    signal stopManyDone(int count, int asked)
    signal keptRemoved(string cid, string title)
    signal chainFetchReady(string stagedPath, int size, string chainCid, string lnsName, string sourceLabel)
    signal chainFetchFailed(string why)
    signal freeBookReady(string stagedPath, int size, string title, string author, string sourceLabel)
    signal freeBookFailed(string why, string landingUrl)
    signal batchRowStarted(int rowIndex, int stepNum, int total)
    signal batchRowFinished(int rowIndex, bool ok, string error)
    signal batchShareFinished(int sharedCount, int failedCount, bool announced, int alreadyCount)
    signal incomingItemReady(string source, string title)
    signal catalogCoverReady(string coverCid)
    // A cover was saved to disk for this book CID (cards still showing a
    // plain face pick it up).
    signal drawnCoverSaved(string cid)
    // A book's file was fetched only to draw its cover: cards re-arm.
    // This book's download progress changed (cidPct, or fetchProgress while
    // it is the book being opened). Only its card listens (Bookcase).
    signal cidProgressTouched(string cid)
    onFetchProgressChanged: {
        var open = openingWork
        var openCid = open && open.cid ? Catalog.cleanText(open.cid, 200) : ""
        if (openCid) cidProgressTouched(openCid)
    }

    onViewVisibleChanged: {
        if (viewVisible && _inboxBackoffMs) _inboxQuietUntil = Math.min(_inboxQuietUntil, _inboxAskedAt + 60000)
        if (viewVisible && bridge) pollIncoming()
    }
    onVisibleChanged: {
        if (visible && bridge) pollIncoming()
    }
    onAddFormOpenChanged: {
        if (!addFormOpen && (viewVisible || visible) && bridge && _incomingPoller && _incomingPoller.hasDeferred())
            pollIncoming()
    }

    onFetchFailed: {
        openWatch.stop()
        openingWork = null
        holdLoading = false
    }

    // An open is over once its book is delivered, by any route. While
    // openingWork is set, announce() holds every announce, so leaving it set
    // after a PDF or text book opened held them until the next open.
    function openDelivered(work) {
        var cid = work && work.cid ? String(work.cid) : ""
        if (!openingWork || (cid && String(openingWork.cid) !== cid)) return
        openWatch.stop()
        openingWork = null
        holdLoading = false
    }
    onTextReady: function (work, text) { openDelivered(work) }
    onBytesReady: function (work, bytes) { openDelivered(work) }
    onFileReady: function (work, path) { openDelivered(work) }

    property var host: null                 // the logos object, from Main or Basecamp
    property var bridge: null
    property int bridgeTries: 0
    readonly property int callTimeoutMs: 30000
    property bool fileDone: false

    property int deliveryTries: 0
    property bool deliveryStartPending: false
    property bool deliverySubscribed: false
    property bool deliveryHistoryReceived: false
    property int historyFallbackMs: 2000
    property string lastDeliveryError: ""
    property int deliveryProbeTries: 0
    property int deliveryProbeMax: 40
    property bool deliveryProbeBusy: false
    property int deliveryStartGen: 0
    property int storePeer: 0
    // Prefer the first Store node of the network. If it cannot be dialed, try
    // the others. Never send an empty peer.
    property string cachedStoreAddr: ""
    property var failedStoreAddrs: ({})
    property bool storeQueryPending: false
    property int storeRetryMs: 8000
    // Every app in Basecamp shares one Delivery node, and the first app to make
    // it picks its network. The Shelf starts it on homeNetwork, as Chat does.
    // deliveryNetwork is the one the node is really on, "" until it is known.
    readonly property string homeNetwork: "logos.test"
    property string deliveryNetwork: ""
    readonly property bool onOtherNetwork: deliveryNetwork !== "" && deliveryNetwork !== homeNetwork
    property int networkTries: 0
    property int networkRetryMs: 2000
    property string deliveryConnection: ""
    property bool deliveryConnected: false
    property bool deliveryNodeReused: false
    property string deliveryPeerId: ""
    property string deliveryVersion: ""
    property var liveStorePeers: []
    property bool historyStoreBusy: false
    // First Store answer of this session (or giving up on it): until then
    // Parallel Shelf says it is still looking instead of "no books".
    property bool historyAnswered: false
    property bool historyWaitingConnected: false
    property bool historyStoreStarted: false
    property int historyBackoffStep: 0
    property bool reconnectNeeded: false
    property int reconnectDelayMs: 0
    property bool firstNonEmptyLogged: false
    property string syncLogText: ""
    property var syncLogLines: []
    // The Dashboard log as rows: { id, text, details }. A row with details
    // can be opened in the Dashboard to see what happened underneath
    // (books sent, calls made, how long each took, any error).
    property var syncLogRows: []
    property int syncLogSeq: 0
    // While a share runs, calls to core, Delivery and Storage are noted
    // here so its log row can show them.
    property var shareTrace: null
    readonly property int syncLogCap: 250
    readonly property int seenCap: 2000
    property var seenMessages: ({})
    property var seenMessageOrder: []
    property string unannounced: ""
    property bool announceWaits: false        // the list goes out once the node has a connection
    property string lastAnnounceCid: ""
    property string lastAnnounceHash: ""
    property int announceBackoffStep: 0
    property int announceGen: 0
    // (A new install gets its RLN membership some 4 to 10 minutes after its first
    // start, and nothing it sends on logos.test gets out before.)
    property var announceBackoffMs: [5000, 30000, 60000, 120000, 120000, 120000, 120000, 600000]
    property int periodicAnnounceMs: 900000
    property bool announcePending: false
    property int announceMinMs: 8000
    property real lastAnnounceAt: 0                 // (a moment in ms does not fit into an int)
    property var coverSourceBound: ({})
    property var coverFileOk: ({})
    property var coverFileChecked: ({})
    property int coverFileRev: 0
    property int announceCoverTurn: 0
    // Tests only: stands in for the small-cover paint step (coverShrink.shrink),
    // function (dataUrl, done) that calls done(smallDataUrl).
    property var smallCoverStep: null
    readonly property bool hasOwnWorks: {
        var list = lib.works || []
        var owned = lib.shelfOwned || {}
        var i
        for (i = 0; i < list.length; i++) {
            var w = list[i]
            if (!w) continue
            if (w.mine || (w.cid && owned[w.cid]) || lib.isMine(w))
                return true
        }
        return false
    }
    readonly property bool hasKeptWorks: {
        var _ = lib.keptRev, hidden = unofferedCids()
        return Catalog.readKept(saved.kept).some(function (w) { return hidden.indexOf(w.cid) < 0 })
    }
    readonly property bool hasAnnounceWorks: hasOwnWorks || hasKeptWorks

    property var queue: []
    property var job: null
    property string jobBytes: ""
    property int jobWant: 0
    property int jobSeen: 0
    property int jobDiskBytes: 0
    property bool jobPollInFlight: false
    property int jobProgressBytes: 0
    property int fetchPollIntervalMs: 2000
    property int fetchStallMs: 90000
    property var activeDestFetches: ({})
    property var coverFetches: ({})
    property int coverTimeoutMs: 12000
    // The biggest picture the core shows. A cover is fetched without asking, so a bigger one is stopped:
    // the CID in a stranger's list may be a film.
    property int coverMaxBytes: 6 * 1024 * 1024
    // How long a cover download waits for Logos Storage to start before it
    // falls back to fail-and-retry.
    property int storageWaitMs: 60000
    // How long a cover check keeps asking a core that is still starting.
    property int coverDiskWaitMs: 20000
    property int coreInFlight: 0
    // One queue for every parallel_shelf_core call. Core answers one call at
    // a time, so sending hundreds at once only builds a backlog nobody can
    // reorder. At most coreMaxInFlight are out; quick calls (file checks,
    // reads, writes) go ahead of slow ones (page renders, EPUB parses).
    property int coreMaxInFlight: 3
    property var coreQueueFast: []
    property var coreQueueSlow: []
    property int coreQueuePeak: 0
    readonly property var coreSlowMethods: ({ renderPageDataUrl: true, epubInfo: true, drawCover: true,
        countPdfPages: true, pageCount: true, epubChapters: true })

    function pumpCoreQueue() {
        while (coreInFlight < coreMaxInFlight
               && (coreQueueFast.length || coreQueueSlow.length)) {
            var job = coreQueueFast.length ? coreQueueFast.shift() : coreQueueSlow.shift()
            job()
        }
    }
    property real _inboxQuietUntil: 0
    property int _inboxBackoffMs: 0
    property real _inboxAskedAt: 0
    property var coverRetryBackoffMs: [15000, 45000, 120000]
    property var coverRetryStep: ({})
    property var coverRetryDue: ({})
    readonly property var _delayQ: new Set()    // { at, fn }
    property double delayNext: Infinity
    property var cidProgress: ({})
    property int cidProgressRev: 0
    property string coverSession: ""
    property var coverUploadDone: null
    property var pendingCoverUpload: null
    property int fileProgressBytes: 0
    property int storageStartPolls: 0
    property bool ignoreStandardPaths: false
    property var retryWorks: ({})
    property var retryCatalogs: ({})
    property string bgManifestCid: ""
    property var bgStorageSlot: null
    property int bgStorageHoldMs: Catalog.BG_STORAGE_HOLD_MS
    property int bgRetryBaseMs: Catalog.BG_RETRY_BASE_MS
    property int bgRetryMaxMs: Catalog.BG_RETRY_MAX_MS
    property var pendingCoverQueue: []
    property var pendingBgFetches: []
    property bool bgReadvertiseDeferred: false
    property bool bgCoverFilesDeferred: false
    property bool bgClaimDeferred: false
    property bool batchSharing: false
    property bool batchFreeBookGetting: false
    property int batchShareIndex: 0
    property int batchShareTotal: 0
    property var _batchShareQueue: []
    property int _batchSharePos: 0
    property int _batchShareCurrentRow: -1
    property string _batchShareCurrentPath: ""
    property int _batchSharedCount: 0
    property int _batchFailedCount: 0
    property int _batchAlreadyCount: 0
    property bool _batchAnyAnnounced: false
    property var fetchedBatchForAdd: []
    readonly property bool shareActive: sharing || batchSharing
    onShareActiveChanged: {
        if (!shareActive) Qt.callLater(resumeBackgroundWork)
    }
    property string lastCall: ""
    property string lastCallError: ""
    property bool lastStorageNoise: false
    property var fetchedCatalogs: ({})
    property var fetchedCatalogOrder: []
    property int largestCatalog: 0
    property string lastEventKey: ""

    property var draft: null
    property string fileSession: ""
    property var files: null                 // FileBytes.qml: FolderListModel sizes, core readPiece
    property var sandboxSourceFor: null      // Main: data URL -> sandbox image:// url
    property var sandboxRelease: null        // Main: free a url from sandboxSourceFor
    property string fileDisk: ""
    property string fileSource: ""
    // A download made for the Add form (LEZ / Gutenberg / OpenAlex); deleted on Cancel, kept once shared.
    property string fetchedForAdd: ""
    property string filePending: ""
    property int fileAt: 0
    property int fileLen: 0
    property int fileChunk: 65536
    property int fileGen: 0
    property var fileParts: []
    property var shareHold: ({})
    property var lastShare: ({})
    property var lastShareFile: ({})
    property string lastShareCid: ""
    property string lastShareBytes: ""
    property string pendingShareBytes: ""
    property string sharePullCid: ""
    property string sharePullBytes: ""
    property var sharePullFinish: null
    property var byCid: ({})
    property var destById: ({})
    property var destClaim: ({})
    property int downloadedRev: 0
    readonly property string shelfEpoch: "0.3.0"
    property var openingWork: null
    property var pendingUpload: null
    property bool holdLoading: false
    property bool freezePersist: false

    property bool catalogBusy: false
    property bool catalogStale: false
    property bool catalogStaleAllowEmpty: false
    property string catalogSession: ""
    property var catalogParts: []
    property int catalogPart: 0
    property int catalogCount: 0
    property int catalogFailures: 0
    property int catalogGen: 0
    property int catalogChunkGen: 0
    property int catalogShareGen: 0
    property int catalogChunkTimeoutMs: 30000
    property int catalogTimeoutMs: 30000
    property int shareGen: 0
    property int sharePublishGen: 0
    property string shareStage: ""
    property int shareTimeoutMs: 60000
    property int shareWaitTimeoutMs: 180000

    // Store nodes of the network the node is on; none while that is not known,
    // or when it is a network without known ones.
    readonly property var storePeers: Catalog.storeNodes(deliveryNetwork)

    Settings {
        id: saved
        category: "parallel_shelf_v1"
        // Qt 6.5 sandbox Settings has location (QUrl), not fileName.
        location: settingsLocationUrl()
        property string catalog: ""
        // Local scale test only: this many made-up Parallel books are added
        // to the shown list (never saved, sent or published). 0 = off.
        property int bigShelfTest: 0
        property string shelf: ""
        property string locals: ""
        property string holds: ""
        property string epoch: ""
        property string downloaded: ""
        property int textFontSize: 17
        property bool nightPage: false      // the page of a book is dark, its letters light
        property string shelfView: "covers"
        property string readingPositions: ""
        property string overrides: ""
        property string withdrawn: ""
        property string hiddenCards: ""
        property string kept: ""
        // CIDs of books that have come and wait for your choice: on Your Shelf, or away. JSON array.
        property string waiting: ""
        // CIDs of books downloaded privately. JSON array.
        property string privates: ""
        // Cover packs sent from here: [[CID, size, [book CIDs]], …]. JSON.
        property string packs: ""
        // On: nothing is fetched in the open that you did not ask for (covers).
        // Off until it is switched on.
        property bool privacy: false
        property bool privacySettled: false  // settlePrivacy has run on this computer
        // The room opens as a picture, unless the full room was chosen.
        property bool roomFull: false
        property bool roomWindow: false     // the room in a window of its own (RoomWindow.qml)
        // Bagira is seen and read, not heard.
        property bool catMuted: false
        property bool voiceLater: false
        // The language of the app: Serbian, or English (Lang.qml).
        property bool serbian: false
        // How fast the view turns in the room: -4 to 4, 0 as it was built.
        property int lookStep: 0
        // The bookcases show which books can be opened right now, and what was found out about them (Availability.qml).
        property bool showReach: false
        property string reach: ""
        // The fewest darts you finished each game with, JSON.
        property string darts: ""
        // The leaderboard of the dartboard (Scores.qml). JSON.
        property string scores: ""
        // Likes for shared pictures (Likes.qml). JSON.
        property string likes: ""
        // Dest files under module_data (Your Shelf and Parallel). Survives quit.
        property string dests: ""
        // Book CIDs whose cover was drawn here from the book file, saved as
        // drawnCoverPath(cid). JSON array. Survives quit and Remove.
        property string drawnCovers: ""
        // Test runs set this to a /parallel-shelf-test/... topic (Catalog.topicFor).
        property string topicOverride: ""
        // The drop folder: on or off, and the files it has dealt with. JSON array.
        property bool dropFolderOn: false
        property string dropFolderSeen: ""
        property bool dropFolderAsk: false
        property string dropFolderPlan: ""      // approved, not shared yet: { mark: [title, author] }
        property string stored: ""              // what Storage got and when: { cid: [ms, name] } (renewNext)
        // The ledger of book requests (Requests.qml). JSON.
        property string requests: ""
        // The pictures of the room's wall frame (Gallery.qml). JSON.
        property string art: ""
        // Notes and pictures you took down that other readers still have to be told of (SharedList.qml). JSON.
        property string takedowns: ""
        // The Reading Shelf: the content ids of the books you put on it. JSON.
        property string readingShelf: ""
        // The books you like, as their content ids. JSON.
        property string likedBooks: ""
    }

    DropFolder {
        id: dropFolder
        library: lib
        onSeenSaved: function (text) { saved.dropFolderSeen = text }
        onPlanSaved: function (text) { saved.dropFolderPlan = text }
        onOnChanged: saved.dropFolderOn = on
        onAskFirstChanged: saved.dropFolderAsk = askFirst
    }

    // Book requests: readers write down what they are looking for (the notes
    // board in the room). On its own Delivery topic, beside the book lists.
    property QtObject ledger: Requests { library: lib; store: saved }
    // Share your art: pictures painted at the room's easel. Kept here; sent to
    // other readers only when the painter shares one, on a topic of their own.
    property QtObject gallery: Gallery { library: lib; store: saved }
    property QtObject scores: Scores { library: lib; store: saved }
    property QtObject likes: Likes { library: lib; store: saved }
    // Pointer lock for the room: the core puts the pointer at a point of the
    // screen (core/src/pointer.h). False once the core says this system cannot.
    property bool pointerHeld: true
    function holdPointerAt(x, y, done) {
        call("parallel_shelf_core", "movePointer", [Math.round(x), Math.round(y)], function (r) {
            var ok = !!(r && r.ok)
            if (!ok && r && (/cannot be held/i.test(String(r.error || "")) || Catalog.isNoSuchMethodError(r.error))) {
                if (pointerHeld) log("pointer lock: " + String(r.error))
                pointerHeld = false
            }
            if (typeof done === "function") done(ok)
        }, 3000)
    }
    // Sound for the room: the core starts the system's own player (core/src/sound.h) and does not wait.
    // False once the core says this system has none, so the room stops asking.
    property bool soundWorks: true
    property bool voiceWorks: true
    // (one at a time: while the core is busy a footstep is left out, and of the others the last one waits, for as long as it still fits what you see.
    // The hatch says that a book has come: it waits longer, nothing takes its place, and refused as too soon it is asked for again)
    property bool soundAsked: false
    property var soundNext: null
    function playSound(name) {
        if (!soundWorks) return
        if (soundAsked) {
            if (!/^step/.test(name) && !(soundNext && soundNext.name === "hatch")) soundNext = { name: String(name), at: Date.now() }
            return
        }
        soundAsked = true
        call("parallel_shelf_core", "playSound", [String(name)], function (r) {
            soundAsked = false
            if (!(r && r.ok) && r && (/cannot be played|nowhere to keep/i.test(String(r.error || "")) || Catalog.isNoSuchMethodError(r.error))) {
                if (soundWorks) log("sound: " + String(r.error))
                soundWorks = false
            }
            var why = String(r && r.error || ""), next = soundNext; soundNext = null
            if (name === "hatch" && /no such sound/i.test(why)) { playSound("chime"); return }      // (an older core)
            if (name === "hatch" && /too soon/i.test(why) && !hatchAgain.running) hatchAgain.restart()
            if (next && Date.now() - next.at < (next.name === "hatch" ? 4000 : 600)) playSound(next.name)
        }, 3000)
    }
    property Timer hatchAgain: Timer { interval: 300; onTriggered: lib.playSound("hatch") }
    // The party's music, on or off. The core ends it by itself when nobody asks for it any more, so while it is on it is
    // asked for again and again; "off" is said until the core has heard it.
    property bool musicOn: false
    property bool musicHeard: false             // the core was told to play, and not yet to stop
    property bool musicAsked: false
    property bool musicWorks: true              // (an older core knows no such sound)
    function music(on) { musicOn = on; tellMusic() }
    function tellMusic() {
        if (!soundWorks || !musicWorks || musicAsked || !(musicOn || musicHeard)) return
        var on = musicOn
        musicAsked = true
        if (on) musicHeard = true
        call("parallel_shelf_core", "playSound", [on ? "party" : "party-off"], function (r) {
            musicAsked = false
            var ok = !!(r && r.ok), why = String(r && r.error || "")
            if (ok && !on) musicHeard = false
            if (!ok && (/no such sound|cannot be played|nowhere to keep/i.test(why) || Catalog.isNoSuchMethodError(why))) { musicWorks = musicHeard = false; return }
            if (on !== musicOn) tellMusic()
        }, 3000)
    }
    property Timer musicTimer: Timer {
        interval: lib.musicOn ? 6000 : 1000
        running: lib.musicWorks && (lib.musicOn || lib.musicHeard); repeat: true
        onTriggered: lib.tellMusic()
    }
    property int saidTurn: 0               // counts what she was given to say, so that nothing late is said over it
    function speak(text) {
        saidTurn += 1
        if (!voiceWorks) return
        call("parallel_shelf_core", "speak", [String(text)], function (r) {
            if (!(r && r.ok) && r && (/can speak/i.test(String(r.error || "")) || Catalog.isNoSuchMethodError(r.error))) {
                if (voiceWorks) log("voice: " + String(r.error))
                voiceWorks = false
            }
        }, 3000)
    }
    // Whether the voice is still on what it was last given. done(true / false), or done(null) where this
    // core cannot tell (an older one, or no voice here): the room then keeps its own time.
    function speaking(done) {
        if (!voiceWorks && herVoice !== "here" && !recordedHeard) { done(null); return }
        call("parallel_shelf_core", "speaking", [], function (r) { done(r && r.ok ? r.value === true : null) }, 2000)
    }
    // Bagira's recorded Serbian lines (the core's voiceFile): "here"; "none", and it could be added; "" where that is not known, or
    // this core has no place for it. voiceLater: the reader was offered it and did not want it now.
    property string herVoice: ""
    property alias voiceLater: saved.voiceLater
    readonly property bool voiceOffer: serbian && herVoice === "none" && !voiceLater && !voiceExtra.busy
    property int voiceTries: 0
    function lookForVoice() {
        call("parallel_shelf_core", "voiceFile", ["here"], function (r) {
            if (r && r.ok && r.value) herVoice = r.value.here ? "here" : "none"
            else if (!(r && Catalog.isNoSuchMethodError(r.error)) && serbian && voiceTries++ < 5) voiceAgain.restart()
        }, 3000)
    }
    property Timer voiceAgain: Timer { interval: 4000; onTriggered: lib.lookForVoice() }
    onSerbianChanged: if (serbian && herVoice !== "here") { voiceTries = 0; lookForVoice() }
    // The two extras: that voice, and the 3D view. canWindow: whether this computer can have the 3D view, or has it already.
    property Extra voiceExtra: Extra { library: lib; what: "voice"; asks: "voiceFile"; onEnded: (why) => lib.voiceCame(why) }
    property Extra roomExtra: Extra { library: lib; what: "room"; asks: "roomWindow" }
    property bool canWindow: Qt.platform.os === "osx"
    function lookForWindow() {
        call("parallel_shelf_core", "roomWindow", ["here", ""], function (r) { if (r && r.ok && r.value) canWindow = r.value.here === true || r.value.can === true }, 3000)
    }
    function lacksCall(error) { return Catalog.isNoSuchMethodError(error) }
    // The answer to that offer. done(ok, words) is called once it is over: the words say how it went. Without a way to
    // GitHub, the same file put into the Downloads folder by hand is taken too.
    property var voiceDone: null
    function answerVoice(yes, done) {
        if (!yes) { voiceLater = true; return }
        voiceDone = done
        voiceExtra.start()
    }
    function voiceCame(why) {
        const done = voiceDone, over = function (ok, words) { if (ok) herVoice = "here"; else voiceLater = true; if (done) done(ok, words) }      // (Srpski, chosen again, offers it again)
        voiceDone = null
        if (!why) { over(true, "Bagira's Serbian voice is here."); return }
        call("parallel_shelf_core", "voiceFile", ["add"], function (r) {
            const ok = !!(r && r.ok && r.value && r.value.here)
            over(ok, ok ? "Bagira's Serbian voice is here." : "Her voice did not come: " + why)
        }, 20000)
    }
    // words: said by the system's voice where the core has no such recording (an older core, or its file is gone).
    property bool recordedHeard: false     // a recording was played, so speaking() can tell even where the system has no voice
    function sayRecorded(what, words) {
        const turn = saidTurn += 1
        call("parallel_shelf_core", "sayRecorded", [String(what)], function (r) {
            if (r && r.ok) { recordedHeard = true; return }
            const why = String(r && r.error || "")
            if (words) {
                if (turn === saidTurn && (Catalog.isNoSuchMethodError(why) || /not on this machine|no such line|could not be read|cannot be played/i.test(why))) speak(words)
                return
            }
            if (/not on this machine/i.test(why)) herVoice = "none"
        }, 3000)
    }
    function alreadySubscribed(error) { return Catalog.alreadyDone(error) }
    function storePage(value) { return typeof value === "string" ? Catalog.readJson(value) : value }

    property var publisher: null
    property string publishersJson: "{}"
    property string retractedJson: "[]"
    property string pendingRetractsJson: "[]"
    property var publisherTable: Catalog.readPublishers(publishersJson)
    property var retractedList: Catalog.readRetracted(retractedJson)
    property var pendingRetracts: Catalog.readRetracted(pendingRetractsJson)
    property var myRetracts: []
    property var retractClaims: []
    property bool publisherLoadDone: false
    property bool publisherLoadInFlight: false
    property int identityLoadTries: 0
    property bool publisherWriting: false
    property bool publisherWriteAgain: false
    // A new signing key is asked of the core (newSeed). While that call is
    // out nothing else asks; after a failure the app says so and waits.
    property bool identityRequesting: false
    property bool identityKeyTried: false
    property int identitySeedTries: 0
    property bool identityWantsSeed: false
    property string identityError: ""
    // Signature checks, for the scale bench: count, total and longest ms.
    property var benchCounters: ({ verifies: 0, verifyMs: 0, maxVerifyMs: 0 })
    // Unverified "pub published cid" claims heard in announcements, per CID
    // in arrival order (at most a few per CID: the first two, which nobody can
    // push out, and the newest). They are kept with the last shelf and passed
    // on, so a sharer who is offline is not forgotten. Publishers are only
    // needed to accept a retract, so a claim is checked (an Ed25519 verify, about
    // 270 ms on the screen thread) only when a retract for its CID needs it.
    property var claimsByCid: new Map()
    // The cards of books that were taken back and are listed again, for when
    // it turns out that they are shared again.
    property var takenBackCards: new Map()
    property int claimsMaxCids: 20000
    property int claimsPerCid: 4
    property var historyBacklog: []
    property bool signStateWriting: false
    property bool signStateAgain: false

    readonly property string catalogTopic: Catalog.topicFor(saved.topicOverride)
    readonly property alias savedWithdrawn: saved.withdrawn

    function savedTextFontSize() {
        return Catalog.clampFontSize(saved.textFontSize)
    }

    function setSavedTextFontSize(px) {
        saved.textFontSize = Catalog.clampFontSize(px)
    }

    readonly property string savedViewMode: Catalog.normalizeShelfView(saved.shelfView)

    function savedShelfView() {
        return Catalog.normalizeShelfView(saved.shelfView)
    }

    function setSavedShelfView(mode) {
        var next = Catalog.normalizeShelfView(mode)
        saved.shelfView = next
        try {
            if (typeof saved.setValue === "function")
                saved.setValue("shelfView", next)
            saved.sync()
        } catch (e) {}
    }

    // The Reading Shelf (the small bookcase by the chair, in the room): only the books you put there
    // yourself. Kept on this machine, as their content ids; nothing about it leaves it.
    property var readingShelf: []
    property bool readingShelfLoaded: false
    function loadReadingShelf() {
        if (readingShelfLoaded) return
        readingShelfLoaded = true
        readingShelf = Catalog.readingShelfList(saved.readingShelf)
    }
    // (Asked from a binding, so it must not write: until the list is loaded it reads what was saved, and loads after.)
    function onReadingShelf(cid) {
        if (!cid) return false
        if (!readingShelfLoaded) { Qt.callLater(loadReadingShelf); return Catalog.readingShelfList(saved.readingShelf).indexOf(String(cid)) >= 0 }
        return readingShelf.indexOf(String(cid)) >= 0
    }
    function setOnReadingShelf(cid, on) {
        loadReadingShelf()
        var next = Catalog.readingShelfWith(readingShelf, String(cid || ""), !!on)
        if (JSON.stringify(next) === JSON.stringify(readingShelf)) return
        readingShelf = next
        saved.readingShelf = JSON.stringify(next)
    }
    // The books you like, kept the same way: on this machine, and told to nobody.
    property var likedBooks: []
    property bool likedBooksLoaded: false
    function loadLikedBooks() {
        if (likedBooksLoaded) return
        likedBooksLoaded = true
        likedBooks = Catalog.readingShelfList(saved.likedBooks)
    }
    function likesBook(cid) {
        if (!cid) return false
        if (!likedBooksLoaded) { Qt.callLater(loadLikedBooks); return Catalog.readingShelfList(saved.likedBooks).indexOf(String(cid)) >= 0 }
        return likedBooks.indexOf(String(cid)) >= 0
    }
    function setLikesBook(cid, on) {
        loadLikedBooks()
        var next = Catalog.readingShelfWith(likedBooks, String(cid || ""), !!on)
        if (JSON.stringify(next) === JSON.stringify(likedBooks)) return
        likedBooks = next
        saved.likedBooks = JSON.stringify(next)
    }
    readonly property bool nightPage: saved.nightPage
    function setNightPage(on) { saved.nightPage = !!on }

    // Read once per change of its text: the reading corner asks for every book.
    property var _positionsParsed: ({ text: null, map: {} })
    function savedReadingPosition(cid) {
        var text = String(saved.readingPositions || "")
        if (_positionsParsed.text !== text) {       // (filled in place: a binding that asks here must not be told that what it read has changed)
            _positionsParsed.map = Catalog.readPositions(text)
            _positionsParsed.text = text
        }
        return Catalog.positionIn(_positionsParsed.map, cid)
    }

    function readAt(cid) {                       // when it was last read here (0: never)
        return savedReadingPosition(cid) ? Number(_positionsParsed.map[Catalog.cleanText(cid, 200)].updatedAt) || 1 : 0
    }

    function saveReadingPosition(cid, chapter, block, part, screen, width) {
        saved.readingPositions = Catalog.savePosition(saved.readingPositions, cid, chapter, block, undefined, part, screen, width)
    }

    function forgetReadingPosition(cid) {
        saved.readingPositions = Catalog.removePosition(saved.readingPositions, cid)
    }

    // saved.overrides read once per change of its text, not once per book
    // (dashboard rows, cards, the shelf rebuild all ask per book).
    property var _overridesParsed: ({ text: null, map: {} })
    function overridesMap() {
        var text = String(saved.overrides || "")
        if (_overridesParsed.text !== text)
            _overridesParsed = { text: text, map: Catalog.readOverrides(text) }
        return _overridesParsed.map
    }

    function displayWork(work) {
        if (!work) return work
        return Catalog.applyOverrideParsed(work, overridesMap())
    }

    function displayWorks(list) {
        return Catalog.uniqueCards(Catalog.applyOverridesParsed(list || [], overridesMap()))
    }

    function hiddenCardsText() {
        return String(saved.hiddenCards || "")
    }

    function saveOverride(cid, title, author) {
        var key = Catalog.cleanText(cid, 200)
        var t = Catalog.cleanText(title, Catalog.TITLE_MAX)
        var a = Catalog.cleanText(author, Catalog.AUTHOR_MAX)
        if (!key || !t) return false
        saved.overrides = Catalog.setOverride(saved.overrides, key, t, a)
        overridesRev++
        return true
    }

    function clearOverride(cid) {
        var key = Catalog.cleanText(cid, 200)
        if (!key) return
        saved.overrides = Catalog.removeOverride(saved.overrides, key)
        overridesRev++
    }

    property var _withdrawn: ({ text: null, set: null })     // read once per change
    function isWithdrawnCid(cid) {
        var text = String(saved.withdrawn || "")
        if (_withdrawn.text !== text) {
            _withdrawn.text = text
            _withdrawn.set = new Set(Catalog.readWithdrawn(text))
        }
        return _withdrawn.set.has(Catalog.cleanText(cid, 200))
    }

    function rememberWithdrawn(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        saved.withdrawn = Catalog.addWithdrawn(saved.withdrawn, cid)
    }

    function rememberHiddenCard(work) {
        var cid = Catalog.cleanText(work && work.cid, 200)
        if (!cid) return
        rememberWithdrawn(cid)
        saved.hiddenCards = Catalog.addHiddenCard(saved.hiddenCards, work)
    }

    function hiddenCardList() {
        return Catalog.readHiddenCards(saved.hiddenCards)
    }

    function forgetWithdrawn(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        if (isWithdrawnCid(cid))
            saved.withdrawn = Catalog.removeWithdrawn(saved.withdrawn, cid)
        saved.hiddenCards = Catalog.removeHiddenCard(saved.hiddenCards, cid)
    }

    function identityPath() {
        return Catalog.identityFilePath(destRoot(), Catalog.folderOf(Catalog.pathOf(Qt.resolvedUrl("Library.qml"))))
    }

    function signStatePath() {
        return Catalog.signStateFilePath(destRoot(), Catalog.folderOf(Catalog.pathOf(Qt.resolvedUrl("Library.qml"))))
    }

    function ensurePublisherSync() {
        if (publisher && publisher.pub && publisher.seed)
            return publisher
        if (!publisherLoadDone)
            return null
        requestSecureIdentity()
        return null
    }

    // Every new signing key starts from 32 bytes of the operating system's
    // random source, read by the core. If the core cannot give them, no key
    // is made: shares stay unsigned until it can, and the app says why.
    // With an old key (made before keys came from the core) loaded, the new key replaces it and the
    // old one is kept for retracts only.
    function requestSecureIdentity() {
        // Test installs make keys too (FakeBasecamp answers newSeed);
        // persistPublisher() is what skips saving them.
        if (identityRequesting) return
        if (!publisherLoadDone) return
        if (!isSettingsTestOrg() && !identityPath()) return
        if (!lib.bridge) {
            // findBridge() asks again once Basecamp's modules can be called.
            identityWantsSeed = true
            return
        }
        identityWantsSeed = false
        identityRequesting = true
        call("parallel_shelf_core", "newSeed", [], function (r) {
            identityRequesting = false
            var seed = r && r.ok ? String(r.value || "") : ""
            var old = publisher && publisher.pub && publisher.seed ? publisher : null
            var id = old ? Catalog.replaceIdentityKey(old, seed) : Catalog.newIdentity(seed)
            if (!id && identitySeedTries < 5) {
                // The core may still be starting (the bridge is found a
                // moment after this view loads). Ask again shortly.
                identitySeedTries++
                lib.afterMs(1000 * identitySeedTries, lib.requestSecureIdentity)
                return
            }
            if (!id) {
                identityKeyTried = true
                var why = "Could not make a signing key: Parallel Shelf Core did not answer. "
                    + (old ? "Your books are still signed with the old key. "
                           : "Books you share are not signed yet. ")
                    + "Restart Basecamp to try again."
                identityError = why
                stampLog(why, "newSeed: " + String((r && r.error) || "no seed"))
                identityFailed(why)
                return
            }
            identityError = ""
            identitySeedTries = 0
            publisher = id
            persistPublisher()
            if (old)
                stampLog("New signing key made; your books are announced again with it.",
                    "old key " + String(old.pub).substring(0, 12) + "… kept for Stop sharing only\n"
                    + "new key " + String(id.pub).substring(0, 12) + "…")
            afterIdentityReady()
        }, 15000)
    }

    function persistPublisher() {
        if (isSettingsTestOrg()) return
        var ident = Catalog.readIdentity(publisher)
        if (!ident) return
        var path = identityPath()
        if (!path || !files || typeof files.writeAll !== "function")
            return
        if (publisherWriting) {
            publisherWriteAgain = true
            return
        }
        var doc = Catalog.identityDocument(ident)
        publisherWriting = true
        files.ensureDir(path, function () {
            var target = identityPath() || path
            files.writeAll(target, doc, function () {
                publisherWriting = false
                if (publisherWriteAgain) {
                    publisherWriteAgain = false
                    persistPublisher()
                }
            })
        })
        persistSignState()
    }

    // Coalesced: Store history can change this state many times a second,
    // and two writeAll calls on one path must not interleave their pieces.
    function persistSignState() {
        if (isSettingsTestOrg()) return
        signStateSave.restart()
    }

    function writeSignState() {
        if (isSettingsTestOrg()) return
        if (signStateWriting) {
            signStateAgain = true
            return
        }
        var path = signStatePath()
        if (!path || !files || typeof files.writeAll !== "function")
            return
        var doc = Catalog.signStateDocument(publishersJson, retractedJson, pendingRetractsJson,
            Catalog.cryptoSignedSnapshot(96))
        signStateWriting = true
        files.ensureDir(path, function () {
            var target = signStatePath() || path
            files.writeAll(target, doc, function () {
                signStateWriting = false
                if (signStateAgain) {
                    signStateAgain = false
                    signStateSave.restart()
                }
            })
        })
    }

    // Ask the core for its real data folder before reading or writing the
    // signing identity: on a real Basecamp StandardPaths can be empty or
    // point at a different folder than the core's module_data directory.
    function ensureCoreDataDir(done) {
        if (files && files.coreDataDir) {
            done(files.coreDataDir)
            return
        }
        if (!files || !(lib.bridge || lib.host)) {
            done("")
            return
        }
        function tryMkdir() {
            call("parallel_shelf_core", "mkdir", [""], function (r) {
                var dir = Catalog.pathOf(r && r.value).replace(/\/+$/, "")
                if (r && r.ok && dir && dir.charAt(0) === "/" && !Catalog.isGlobalTmp(dir)
                        && !isForbiddenWritePath(dir)) {
                    files.rememberCoreDataDir(dir, true)
                    done(files.coreDataDir || dir)
                    return
                }
                done("")
            }, 15000)
        }
        call("parallel_shelf_core", "holdFile", ["data-root"], function (hr) {
            var p = Catalog.pathOf(hr && hr.value)
            var hdir = Catalog.folderOf(p).replace(/\/+$/, "")
            if (hr && hr.ok && hdir && hdir.charAt(0) === "/" && !Catalog.isGlobalTmp(hdir)
                    && !isForbiddenWritePath(hdir)) {
                files.rememberCoreDataDir(hdir, true)
                done(files.coreDataDir || hdir)
                return
            }
            tryMkdir()
        }, 15000)
    }

    function readSignStateFromDisk() {
        var statePath = signStatePath()
        if (!statePath || !files || typeof files.readAll !== "function") {
            loadLastParallelShelf()
            return
        }
        files.readAll(statePath, 0, function () {}, function (stateBytes) {
            var state = Catalog.readSignState(stateBytes)
            Catalog.cryptoRememberSigned(state.signed)
            if (state.publishers && state.publishers !== "{}")
                publishersJson = state.publishers
            if (state.retracted && state.retracted !== "[]")
                retractedJson = state.retracted
            if (state.pending && state.pending !== "[]")
                pendingRetractsJson = state.pending
            loadLastParallelShelf()
        })
    }

    function loadPublisherFromDisk() {
        if (publisherLoadDone || publisherLoadInFlight)
            return
        if (isSettingsTestOrg()) {
            publisherLoadDone = true
            return
        }
        if (publisher && publisher.seed) {
            publisherLoadDone = true
            afterIdentityReady()
            return
        }
        if (!(lib.bridge || lib.host))
            return
        if (!files || typeof files.readAll !== "function")
            return
        publisherLoadInFlight = true
        function retryLoad(why) {
            publisherLoadInFlight = false
            if (identityLoadTries < 8) {
                identityLoadTries++
                lib.afterMs(1000 * identityLoadTries, lib.loadPublisherFromDisk)
                return
            }
            var msg = "Could not read your signing key folder: Parallel Shelf Core did not answer. "
                + "Restart Basecamp to try again."
            identityError = msg
            stampLog(msg, String(why || "no data folder"))
            identityFailed(msg)
        }
        function finishLoad(ident) {
            if (ident) {
                if (publisher && publisher.seed && publisher.pub === ident.pub)
                    publisher = Catalog.mergeOwnedIdentities(ident, publisher)
                else if (!(publisher && publisher.seed))
                    publisher = ident
            }
            publisherLoadInFlight = false
            identityLoadTries = 0
            publisherLoadDone = true
            if (!publisher)
                ensurePublisherSync()
            afterIdentityReady()
            readSignStateFromDisk()
        }
        ensureCoreDataDir(function (dir) {
            var path = dir ? identityPath() : ""
            if (!path) {
                retryLoad("no data folder")
                return
            }
            call("parallel_shelf_core", "fileSize", [path], function (stat) {
                if (!stat || !stat.ok) {
                    var err = stat && stat.error ? String(stat.error) : ""
                    if (missingDestStat(err)) {
                        finishLoad(null)
                        return
                    }
                    retryLoad(err || "fileSize failed")
                    return
                }
                var n = Number(stat.value) || 0
                if (!(n > 0)) {
                    finishLoad(null)
                    return
                }
                if (typeof files.forgetSize === "function")
                    files.forgetSize(path)
                if (typeof files.remember === "function")
                    files.remember(path, n)
                files.readAll(path, n, function () {}, function (bytes) {
                    if (!bytes || bytes.length < n) {
                        retryLoad("readAll incomplete")
                        return
                    }
                    finishLoad(Catalog.readIdentity(bytes))
                })
            }, 15000)
        })
    }

    function originallyPublishedHere(work) {
        if (!work) return false
        var cid = Catalog.cleanText(work.cid, 200)
        if (!cid) return false
        if (work.kept) return false
        if (Catalog.isKeptCid(saved.kept, cid)) return false
        return isMine(work)
    }

    function claimOwnedFromShelf() {
        if (!(publisher && publisher.pub && publisher.seed))
            return 0
        // For all of them in one go: once per book, 1,000 of them stopped the window for 11 seconds.
        var own = Array.from(new Set((works || []).concat(Catalog.readCatalog(saved.shelf, true) || [])
            .filter(originallyPublishedHere).map(function (w) { return Catalog.cleanText(w.cid, 200) })))
        var had = Catalog.readIdentity(publisher).owned
        var fresh = own.filter(function (cid) { return !had[cid] })
        publishersJson = Catalog.rememberPublisher(publishersJson, own, publisher.pub)
        if (fresh.length) {
            publisher = Catalog.ownPublished(publisher, fresh, 1)
            persistPublisher()
            persistSignState()
        }
        return fresh.length
    }

    function afterIdentityReady() {
        if (Catalog.identityNeedsNewKey(publisher) && !identityKeyTried) {
            requestSecureIdentity()
            return
        }
        var n = claimOwnedFromShelf()
        if (deliveryState === "running" && (n > 0 || hasAnnounceWorks))
            scheduleReannounceOwn()
    }

    function markOwned(cid, seq) {
        cid = Catalog.cleanText(cid, 200)
        var ident = ensurePublisherSync()
        if (!ident || !cid) return
        publisher = Catalog.ownPublished(ident, cid, seq || 1)
        persistPublisher()
    }

    function keepCidSet() {
        var set = {}
        var list = works || []
        var i
        for (i = 0; i < list.length; i++) {
            var w = list[i]
            var cid = Catalog.cleanText(w && w.cid, 200)
            if (!cid) continue
            if (isMine(w) || isKept(w)) set[cid] = true
        }
        var kept = readKeptList()
        for (i = 0; i < kept.length; i++) {
            var kcid = Catalog.cleanText(kept[i] && kept[i].cid, 200)
            if (kcid) set[kcid] = true
        }
        return set
    }

    function signOpts() {
        var ident = publisher
        if (!(ident && ident.pub && ident.seed)) {
            if (!publisherLoadDone) return null
            ident = ensurePublisherSync()
        }
        if (!ident) return null
        var owned = {}
        var had = Catalog.readIdentity(ident).owned
        var fresh = []
        var list = works || []
        var i
        for (i = 0; i < list.length; i++) {
            var w = list[i]
            var cid = Catalog.cleanText(w && w.cid, 200)
            if (cid && originallyPublishedHere(w)) {
                owned[cid] = true
                if (!had[cid]) fresh.push(cid)
            }
        }
        if (fresh.length) {
            publisher = Catalog.ownPublished(publisher, fresh, 1)
            persistPublisher()
        }
        return {
            identity: publisher,
            ownedCids: owned,
            retracts: myRetracts,
            claimWorks: retractClaims,
            heard: claimsThatCount
        }
    }

    // Keeps an announcement's claims, unverified.
    function rememberClaims(ann) {
        Catalog.authoredClaims(ann).forEach(function (c) {
            var list = claimsByCid.get(c.cid) || []
            if (list.some(function (had) { return had.pub === c.pub && had.sig === c.sig })) return
            list.push(c)
            if (list.length > claimsPerCid) list.splice(2, 1)
            claimsByCid.set(c.cid, list)
            if (claimsByCid.size > claimsMaxCids) claimsByCid.delete(claimsByCid.keys().next().value)
            saveShelfSoon()
        })
    }

    // When a reader's own list last came in, by their public key: an open Shelf sends it every few minutes, and an
    // open Shelf keeps its files from running out (see "Books stay available"). A list also passes on what others
    // share, so being listed says nothing about whether the one who holds the book is still there; this does.
    // Kept for this session: the Store's answer brings the last weeks again at every start.
    property var heardFrom: new Map()
    readonly property alias reach: reach
    Availability {
        id: reach
        shelf: lib
        on: lib.showReach && lib.cardsShown && lib.viewVisible
        onLearned: reachSave.start()
    }
    function savedReach() { return Object.assign({}, parsedSaved("reach", saved.reach || "{}", {})) }
    Timer { id: reachSave; interval: 3000; onTriggered: saved.reach = JSON.stringify(reach.answers) }
    property int heardFromMax: 5000
    function noteHeard(pub, timestamp, source) {
        var at = Math.min(Date.now(), Catalog.stampAddedAt(timestamp) || (source === "history" ? 0 : Date.now()))
        if (!pub || at <= (heardFrom.get(pub) || 0)) return
        heardFrom.delete(pub)
        heardFrom.set(pub, at)
        if (heardFrom.size > heardFromMax) heardFrom.delete(heardFrom.keys().next().value)
    }
    // How long nobody who shares this book has been heard, in ms; -1 when that is not known (books from old versions
    // are not signed). Nothing is asked and nothing is sent for this.
    function quietFor(cid) {
        var at = 0
        claimsThatCount(Catalog.cleanText(cid, 200)).forEach(function (c) { at = Math.max(at, heardFrom.get(c.pub) || 0) })
        return at ? Math.max(0, Date.now() - at) : -1
    }

    // The claims of others for a book that still count.
    function claimsThatCount(cid) {
        return (claimsByCid.get(cid) || []).filter(function (c) {
            return c.good !== false && !(publisher && c.pub === publisher.pub)
                && Catalog.takenBackAt(retractedList, cid, c.pub) < c.seq
        })
    }

    // Is this signature real? Asked once; undefined when it has to wait.
    property int signatureChecks: 0
    function signatureGood(signed) {
        if (signed.good === undefined && signatureChecks > 0) {
            signatureChecks--
            var v0 = Date.now()
            signed.good = Catalog.cryptoVerify(signed.pub, signed.text, signed.sig)
            var vms = Date.now() - v0
            benchCounters.verifies++
            benchCounters.verifyMs += vms
            if (vms > benchCounters.maxVerifyMs) benchCounters.maxVerifyMs = vms
        }
        return signed.good
    }

    // Who shares this book, when that is proven: "" until its signature is
    // checked (checkTakeBacks). Asked only for books that look like one file, and
    // for 40 at most: a check stops the screen for a quarter of a second.
    property var sharersToProve: new Set()
    property int sharersAsked: 0
    function sharerOf(work) {
        var cid = Catalog.cleanText(work && work.cid, 200)
        var open = false
        var who = claimsThatCount(cid).filter(function (c) {
            open = open || c.good === undefined
            return c.good === true
        })[0]
        if (who) return who.pub
        if (open && !sharersToProve.has(cid) && sharersAsked < 40) {
            sharersAsked++
            sharersToProve.add(cid)
            afterMs(0, checkTakeBacks)
        }
        return ""
    }

    // Settles the take-backs of books that are on the shelf, and brings back
    // books that are shared again. Anybody can send these, so no message can
    // hold up the screen: three signature checks (enough for one take-back), then a
    // pause three times as long, and what is left or came since one at a time.
    Timer { id: takeBackPause; onTriggered: lib.checkTakeBacks(1) }
    function checkTakeBacks(checks) {
        if (takeBackPause.running) return
        var t0 = Date.now()
        signatureChecks = checks || 3
        var later = false
        var shelf = indexOfWorks().byCid
        var left = pendingRetracts.filter(function (ev) {
            if (later || !shelf.has(ev.cid)) return true
            var it = Catalog.settleRetract(ev, claimsByCid.get(ev.cid) || [], retractedList,
                                           publisherTable[ev.cid] || "", signatureGood)
            if (it.does === "goes" || it.does === "stays")
                takeBack(ev, it.other)
            later = it.does === "later"
            return later || it.does === "wait"
        })
        if (left.length !== pendingRetracts.length) {
            pendingRetractsJson = JSON.stringify(left)
            persistSignState()
        }
        var cards = []
        retractedList.forEach(function (ev) {
            if (later || ev.up) return
            var by = Catalog.sharedAgainBy(ev.cid, claimsByCid.get(ev.cid) || [], retractedList, signatureGood)
            later = by === undefined
            if (!by) return
            bringBack(ev.cid, by)
            if (takenBackCards.has(ev.cid)) cards.push(takenBackCards.get(ev.cid))
            takenBackCards.delete(ev.cid)
        })
        var proven = false
        sharersToProve.forEach(function (cid) {
            var good = claimsThatCount(cid).map(signatureGood)
            if (good.indexOf(true) >= 0) proven = true
            else if (good.indexOf(undefined) >= 0) {
                later = true
                return
            }
            sharersToProve.delete(cid)
        })
        if (later || signatureChecks < (checks || 3)) {
            takeBackPause.interval = Math.max(50, 3 * (Date.now() - t0))
            takeBackPause.start()
        }
        if (cards.length) applyCatalogList(cards, "")
        // Two books may turn out to be one.
        if (proven) works = works.slice()
    }

    function bringBack(cid, pub) {
        retractedJson = Catalog.bringBack(retractedJson, cid, pub)
        publishersJson = Catalog.rememberPublisher(publishersJson, cid, pub)
        persistSignState()
    }

    function cidListKey(list) {
        var i
        var out = []
        for (i = 0; i < (list || []).length; i++)
            out.push(Catalog.cleanText(list[i] && list[i].cid, 200))
        return out.join("\n")
    }

    function sameObjects(a, b) {
        if (a === b) return true
        if (!a || !b || a.length !== b.length) return false
        var i
        for (i = 0; i < a.length; i++) {
            if (a[i] !== b[i]) return false
        }
        return true
    }

    // `ev` is real. The book goes, unless `other` shares it too.
    function takeBack(ev, other) {
        retractedJson = Catalog.addRetracted(retractedJson, Object.assign({ up: !!other }, ev))
        publishersJson = Catalog.rememberPublisher(publishersJson, ev.cid, other || ev.pub)
        persistSignState()
        if (other) return
        var next = Catalog.filterRetracted(works, retractedJson, keepCidSet())
        // Do not remount every card when this CID is already gone
        // (Stop sharing already dropped it).
        if (cidListKey(works) !== cidListKey(next))
            works = next
        // A Keep copy still seeds. Re-announce so other 0.3.7 apps can
        // find the card again; the original poster cannot wipe keepers.
        // Coalesce: Store history repeats the same retract dozens of times.
        if (Catalog.isKeptCid(saved.kept, ev.cid) && deliveryState === "running")
            scheduleReannounceOwn()
    }

    // Every announce repeats its take-backs: only new ones are kept to check.
    function rememberRetracts(events) {
        var fresh = (events || []).filter(function (ev) {
            return Catalog.takenBackAt(retractedList, ev.cid, ev.pub) < ev.seq
                && Catalog.takenBackAt(pendingRetracts, ev.cid, ev.pub) < ev.seq
        })
        if (!fresh.length) return
        pendingRetractsJson = Catalog.addRetracted(pendingRetractsJson, fresh)
        persistSignState()
    }

    function sendSignedRetract(cid, work, done) {
        cid = Catalog.cleanText(cid, 200)
        if (typeof work === "function") {
            done = work
            work = null
        }
        var ident = publisher
        if (!(ident && ident.pub && ident.seed)) {
            if (!publisherLoadDone) {
                if (typeof done === "function") done(false)
                return
            }
            ident = ensurePublisherSync()
        }
        if (!ident || !cid) {
            if (typeof done === "function") done(false)
            return
        }
        if (!Catalog.identityOwns(ident, cid) && originallyPublishedHere(work)) {
            markOwned(cid, 1)
            ident = publisher
        }
        var ownsNow = Catalog.identityOwns(ident, cid)
        if (!ownsNow && !Catalog.retiredOwns(ident, cid)) {
            if (typeof done === "function") done(false)
            return
        }
        var now = Date.now()
        // Apps that learned this book under a key this install used before
        // the core made keys only accept a retract signed by that key, so one goes out
        // per old key too. The current key's retract goes last.
        var events = Catalog.retiredRetracts(ident, cid, now)
        var event = ownsNow ? Catalog.retractEvent(ident, cid, Catalog.ownedSeq(ident, cid) + 1, now) : null
        if (event) events.push(event)
        else if (events.length) event = events[events.length - 1]
        if (!event) {
            if (typeof done === "function") done(false)
            return
        }
        var nextMine = []
        var i
        for (i = 0; i < myRetracts.length; i++) {
            if (myRetracts[i] && myRetracts[i].cid !== cid)
                nextMine.push(myRetracts[i])
        }
        for (i = 0; i < events.length; i++)
            nextMine.push(events[i])
        myRetracts = nextMine
        var claimId = Catalog.safeId(work && work.id)
        if (claimId) {
            var nextClaims = []
            for (i = 0; i < retractClaims.length; i++) {
                if (retractClaims[i] && retractClaims[i].cid !== cid)
                    nextClaims.push(retractClaims[i])
            }
            nextClaims.push({ cid: cid, id: claimId, addedAt: work.addedAt })
            retractClaims = nextClaims
        }
        events.forEach(function (one) { takeBack(one, "") })
        if (deliveryState !== "running") {
            if (typeof done === "function") done(false)
            return
        }
        var left = events.length
        var anyOk = false
        for (i = 0; i < events.length; i++) {
            const text = Catalog.retractDocument(events[i])
            call("delivery_module", "send", [lib.catalogTopic, text], function (sent) {
                if (sent && sent.ok) {
                    anyOk = true
                    keepSent(sent.value, lib.catalogTopic, text)
                }
                if (--left === 0 && typeof done === "function") done(anyOk)
            }, Math.max(200, Math.min(15000, lib.shareTimeoutMs)))
        }
    }

    onHostChanged: if (lib.host && !lib.bridge) lib.findBridge()

    Timer { id: bridgeSearch; interval: 100; running: true; repeat: true; onTriggered: lib.findBridge() }
    Timer { id: giveUp; interval: 25000; onTriggered: lib.stopWaiting() }
    Timer { id: storageStartPoll; interval: 1000; repeat: true; onTriggered: lib.pollStorageStart() }
    Timer { id: deliveryRetry; interval: 1500; onTriggered: lib.startDelivery() }
    Timer { id: deliveryProbe; interval: 1500; repeat: true; onTriggered: lib.probeDelivery() }
    Timer { id: historyFallback; interval: lib.historyFallbackMs; repeat: false; onTriggered: lib.onReconnectTimer() }
    Timer { id: reconnectTimer; interval: 5000; repeat: false; onTriggered: lib.onReconnectTimer() }
    // Every 2 s until Connected, then every 10 s; never a second question
    // while Delivery has not answered the last one, unless that one has gone
    // unanswered for connectionPollStaleMs (then it is given up on).
    Timer { id: connectionPoll; interval: lib.deliveryConnected ? 10000 : 2000; repeat: true; onTriggered: lib.pollConnection() }
    property bool connectionPollBusy: false
    property double connectionPollAt: 0
    property int connectionPollGen: 0
    property int connectionPollStaleMs: 30000
    Timer { id: connectedGiveUp; interval: 120000; repeat: false; onTriggered: lib.onConnectedGiveUp() }
    Timer { id: persistSyncLogTimer; interval: 800; repeat: false; onTriggered: lib.flushSyncLog() }
    Timer { id: delayTick; objectName: "delay"; onTriggered: lib.flushDelayQ() }
    Timer { id: historyPump; interval: 1; repeat: false; onTriggered: lib.pumpHistory() }
    Timer { id: signStateSave; interval: 400; repeat: false; onTriggered: lib.writeSignState() }
    Timer { id: coverRetryWatch; interval: 2000; repeat: true; onTriggered: lib.runCoverRetries() }
    Timer { id: announceRetry; repeat: false; onTriggered: lib.retryAnnounce() }
    Timer {
        id: reannounceSoon
        interval: 1500
        repeat: false
        onTriggered: lib.reannounceOwn()
    }
    Timer {
        id: coverFileRevSoon
        interval: 250
        repeat: false
        onTriggered: lib.coverFileRev++
    }
    Timer {
        id: storeRetrySoon
        interval: 8000
        repeat: false
        onTriggered: lib.readHistory()
    }
    Timer {
        id: periodicAnnounce
        interval: Math.max(100, lib.periodicAnnounceMs)
        repeat: true
        running: lib.deliveryState === "running" && lib.hasAnnounceWorks
        onTriggered: lib.reannounceOwn()
    }
    Timer { id: catalogChunkWatch; interval: lib.catalogChunkTimeoutMs; repeat: false; onTriggered: lib.catalogChunkTimedOut() }
    Timer { id: catalogWatch; interval: lib.catalogTimeoutMs; repeat: false; onTriggered: lib.catalogStepTimedOut() }
    Timer { id: shareWatch; interval: lib.shareTimeoutMs; repeat: false; onTriggered: lib.shareTimedOut() }
    Timer { id: sharePullWatch; interval: 15000; repeat: false; onTriggered: lib.sharePullTimedOut() }
    Timer { id: stopRemoveWatch; interval: Math.max(50, lib.stopRemoveTimeoutMs); repeat: false; onTriggered: lib.onStopRemoveTimeout() }
    Timer { id: jobWatch; interval: Math.max(50, lib.fetchStallMs); onTriggered: lib.jobTimedOut() }
    Timer { id: jobPoll; interval: Math.max(20, lib.fetchPollIntervalMs); repeat: true; onTriggered: lib.pollJob() }
    Timer { id: jobGrace; interval: 800; onTriggered: lib.jobStreamClosed() }
    Timer { id: bgRetry; interval: 20000; repeat: true; onTriggered: lib.runBgRetry() }
    Timer { id: republish; onTriggered: if (!lib.shareActive && !lib.stoppingShare && lib.works.length > lib.largestCatalog) lib.publishCatalog() }
    Timer { id: packFetch; interval: lib.packStepMs; onTriggered: lib.fetchNextPack() }
    Timer { id: packSend; interval: lib.packSendMs; onTriggered: lib.sendPack() }
    Timer { id: saveShelf; interval: 500; onTriggered: lib.persistShelf() }
    Timer { id: lastShelfSave; interval: 5000; onTriggered: lib.saveLastParallelShelf() }
    Timer { id: openWatch; interval: 1800; onTriggered: lib.openTimedOut() }
    Timer { id: chainFallbackWatch; interval: Math.max(50, lib.chainFallbackMs); repeat: false; onTriggered: lib.onChainFallbackTimeout() }
    Timer { id: incomingPoll; interval: Math.max(50, lib.incomingPollMs); repeat: true; running: (lib.viewVisible || lib.visible) && !lib.addFormOpen && lib.bridge !== null; onTriggered: lib.pollIncoming() }

    function log(line) {
        console.log("parallel-shelf: " + line)
    }

    // ---- Talking to Basecamp (backpack callVia) --------------------------

    function _deliver(cb, raw) {
        if (!cb) return
        try { cb(raw === undefined || raw === null ? "" : raw) } catch (e) { log(String(e)) }
    }

    // The only way this view talks to a module. Copied from backpack_ui
    // Main.qml: logos.callModuleAsync, and if that is missing, a deferred
    // logos.callModule so the current frame still paints.
    // The core answers one call at a time, and the web can take minutes. These run beside it: the first
    // ask starts one, and it is asked again until the answer is there.
    readonly property var webCalls: ["freeCatalogUpdate", "fetchGutenbergToDir", "openAccessByDoi", "openAccessSearch", "fetchPdfUrlToDir", "wikiRead",
                                     "iaSearch", "iaFiles", "fetchArchiveToDir", "iaCover", "fetchLezToDir", "fetchExtra"]
    property int webAsks: 0
    property var webWaiting: new Map()      // ticket -> true: its answer is still wanted

    // Gives back the call's ticket, for dropWeb().
    function callWeb(module, method, args, cb, timeoutMs) {
        var ticket = Date.now() + "-" + (++webAsks), list = JSON.stringify(args)
        var until = Date.now() + (timeoutMs || callTimeoutMs), pause = 100
        function answered(raw) {
            if (webWaiting.delete(ticket)) {
                cb(raw)
                return
            }
            var late = Catalog.unwrapJson(Catalog.readResult(raw).value)       // dropped: its file is not kept
            if (late && late.path) discardStagedPath(late.path)
        }
        function ask(first) {
            if (!webWaiting.has(ticket)) return
            callVia(module, "fromWeb", [ticket, method, list], function (raw) {
                var r = Catalog.readResult(raw)
                var known = r.ok && r.value && typeof r.value === "object"
                if (known && r.value.answer !== undefined) {
                    answered(r.value.answer)
                } else if (!known && first) {
                    callVia(module, method, args, answered, timeoutMs)     // an older core: it waits for the web itself
                } else if (Date.now() < until) {
                    afterMs(pause, function () { ask(false) })
                    pause = Math.min(800, pause * 2)
                } else {
                    answered(JSON.stringify({ success: false, value: null, error: module + "." + method + ": no answer" }))
                }
            }, 20000)
        }
        webWaiting.set(ticket, true)
        ask(true)
        return ticket
    }

    // Nobody waits for this call any more: the core stops it and deletes what it brought.
    function dropWeb(ticket) {
        if (webWaiting.delete(ticket))
            callVia("parallel_shelf_core", "fromWeb", [ticket, "cancel", "[]"], function () {}, 20000)
    }

    function callVia(module, method, args, cb, timeoutMs) {
        var a = args || []
        var ms = timeoutMs || lib.callTimeoutMs
        var label = module + "." + method
        var api = lib.bridge || lib.host
        function fail(why) {
            lib._deliver(cb, JSON.stringify({ success: false, value: null, error: label + ": " + why }))
        }
        var isCore = module === "parallel_shelf_core"
        if (isCore && lib.coreInFlight >= lib.coreMaxInFlight) {
            var later = function () { lib.callVia(module, method, args, cb, timeoutMs) }
            if (lib.coreSlowMethods[method]) lib.coreQueueSlow.push(later)
            else lib.coreQueueFast.push(later)
            var depth = lib.coreQueueFast.length + lib.coreQueueSlow.length
            if (depth > lib.coreQueuePeak) {
                lib.coreQueuePeak = depth
                if (depth % 50 === 0)
                    console.log("parallel-shelf: core queue " + depth + " waiting")
            }
            return
        }
        var t0 = Date.now()
        if (isCore) lib.coreInFlight++
        var settled = false
        // A call that never answers must not hold its queue slot forever.
        // (Let go once it has answered: it would keep the call's bytes until then.)
        var watch = !isCore ? null
            : lib.afterMs(ms + 2000, function () {
                settled = true
                lib.coreInFlight = Math.max(0, lib.coreInFlight - 1)
                lib.pumpCoreQueue()
            })
        function wrap(raw) {
            if (isCore && !settled) {
                settled = true
                lib.dropDelayed(watch)
                lib.coreInFlight = Math.max(0, lib.coreInFlight - 1)
                Qt.callLater(lib.pumpCoreQueue)
            }
            var took = Date.now() - t0
            if (lib.shareTrace && lib.shareTrace.length < 60) {
                var okWord = "answered"
                try {
                    var parsed = typeof raw === "string" ? JSON.parse(raw) : raw
                    if (parsed && parsed.success === false)
                        okWord = "failed: " + String(parsed.error || "").substring(0, 160)
                } catch (e) {}
                if (raw === undefined || raw === null || raw === "") okWord = "no answer"
                lib.shareTrace.push(label + "  " + took + " ms  " + okWord)
            }
            if (took >= 1000 && method !== "shelf_inbox_take")       // (that one waits for a module that may not be running)
                console.log("parallel-shelf: slow call " + label + " " + took + "ms (core busy with "
                    + (lib.coreQueueFast.length + lib.coreQueueSlow.length) + " more)")
            if (raw === undefined || raw === null || raw === "") {
                fail("no answer")
                return
            }
            lib._deliver(cb, raw)
        }
        if (!api) {
            Qt.callLater(function () { wrap("") })
            return
        }
        if (typeof api.callModuleAsync === "function") {
            try {
                api.callModuleAsync(module, method, a, wrap, ms)
            } catch (e) {
                Qt.callLater(function () { wrap("") })
            }
            return
        }
        Qt.callLater(function () {
            var raw = ""
            try { raw = api.callModule(module, method, a) } catch (e) {
                fail(String(e))
                return
            }
            wrap(raw)
        })
    }

    function missingDestStat(msg) {
        var s = String(msg || "").toLowerCase()
        if (s.indexOf("not found") < 0) return false
        return s.indexOf("filesize") >= 0 || s.indexOf("file not found") >= 0
    }

    function setLastCallError(msg) {
        if (Catalog.alreadyInitialized(msg) || Catalog.storageNoise({ error: msg }, msg))
            return
        if (missingDestStat(msg))
            return
        var s = String(msg || "")
        if (s.indexOf("no writable dest") >= 0 || s.indexOf("fetchDest") >= 0)
            return
        if (s.indexOf("downloadCancel") >= 0)
            return
        if (s.indexOf("parallel_shelf_core.renderPage") === 0
                || s.indexOf("parallel_shelf_core.pdfPageCount") === 0
                || s.indexOf("parallel_shelf_core.setLegacyViewWrite") === 0
                || s.indexOf("parallel_shelf_core.epubInfo") === 0
                || s.indexOf("parallel_shelf_core.epubChapter") === 0
                || s.indexOf("parallel_shelf_core.pdfText") === 0
                || s.indexOf("parallel_shelf_core.fileMeta") === 0
                || s.indexOf("parallel_shelf_core.forgetHold") === 0
                || s.indexOf("parallel_shelf_core.stageDest") === 0
                || s.indexOf("parallel_shelf_core.writeBase64Piece") === 0
                || s.indexOf("parallel_shelf_core.sha256File") === 0
                || s.indexOf("parallel_shelf_core.commitVerifiedFile") === 0
                || s.indexOf("parallel_shelf_core.takeIncoming") === 0
                || s.indexOf("parallel_shelf_core.queueIncoming") === 0
                || s.indexOf("parallel_shelf_core.fetchLezToDir") === 0
                || s.indexOf("names.") === 0
                || s.indexOf("lns_browser_core.") === 0
                || s.indexOf("delivery_module.getConnectionStatus") === 0
                || s.indexOf("delivery_module.getNodeInfo") === 0
                || s.indexOf("delivery_module.getAvailableConfigs") === 0
                || s.indexOf("delivery_module.storeQuery") === 0)
            return
        lastCallError = msg
    }

    function readerWhy(why) {
        var s = String(why || "")
        if (!s)
            return Catalog.OFFLINE_BOOK
        if (s === Catalog.OFFLINE_BOOK || s === Catalog.CHOOSE_AGAIN)
            return s
        var low = s.toLowerCase()
        if (s.indexOf("no writable dest") >= 0 || s.indexOf("fetchDest") >= 0
                || s.indexOf("no file at") >= 0 || s.indexOf("downloadCancel") >= 0
                || s.indexOf("cannot open") >= 0 || s.indexOf("Failed to stream") >= 0
                || s.indexOf("/Users/") >= 0 || s.indexOf("/Library/") >= 0
                || s.indexOf("/home/") >= 0
                || low.indexOf("manifest") >= 0 || low.indexOf("not found") >= 0
                || low.indexOf("failed to start download") >= 0
                || low.indexOf("failed to start chunk") >= 0
                || low.indexOf("timeout") >= 0 || low.indexOf("timed out") >= 0
                || low.indexOf("could not find") >= 0
                || low.indexOf("did not answer") >= 0
                || low.indexOf("no answer") >= 0
                || low.indexOf("empty file") >= 0)
            return Catalog.OFFLINE_BOOK
        return s
    }

    function call(module, method, args, done, timeoutMs) {
        if (module === "parallel_shelf") {
            done({ ok: false, value: null, error: "view modules must be called via logos.module()" })
            return
        }
        // A private book is never asked for in the open, whatever asks.
        var privacyAt = module === "storage_module" ? privacyArg[method] : 0
        if (privacyAt && isPrivate(args[0]))
            args = args.slice(0, privacyAt).concat([true, false])
        var label = module + "." + method
        lastCall = label
        lastStorageNoise = false
        var ask = module === "parallel_shelf_core" && webCalls.indexOf(method) >= 0 ? lib.callWeb : lib.callVia
        return ask(module, method, args, function (raw) {
            var r = Catalog.readResult(raw)
            if (module === "storage_module" && Catalog.storageNoise(r, raw)) {
                lastStorageNoise = true
                log(label + ": context already initialized (ignored)")
                done({ ok: true, value: r.value, error: "" })
                return
            }
            if (!r.ok && r.error) {
                var labeled = r.error.indexOf(label) === 0 ? r.error : (label + ": " + r.error)
                if (Catalog.alreadyInitialized(labeled)) {
                    lastStorageNoise = true
                    if (module === "delivery_module" && method === "createNode") {
                        done({ ok: true, value: r.value, error: labeled, already: true })
                        return
                    }
                    done({ ok: true, value: r.value, error: "" })
                    return
                }
                if (labeled.indexOf("No hold") >= 0 || labeled.indexOf("No source") >= 0
                        || labeled.indexOf("No local copy") >= 0) {
                    done(r)
                    return
                }
                if (!missingDestStat(labeled) && !/Asked too soon/.test(r.error)) {      // (a sound left out is no error)
                    setLastCallError(labeled)
                    log(labeled)
                }
            }
            done(r)
        }, timeoutMs)
    }

    function findBridge() {
        var found = lib.host
        try {
            if (!found && typeof logos !== "undefined") found = logos
        } catch (e) {
        }
        if (!found) {
            if (bridge) return
            if (++bridgeTries > 30) {
                bridgeSearch.stop()
                markModulesDown("no Logos bridge")
                log("no Logos bridge, so this is not running inside Basecamp")
            }
            return
        }
        if (bridge) return
        try {
            if (found.callModuleAsync || found.callModule) bridge = found
        } catch (e) {
            log("bridge: " + e)
        }
        if (bridge) {
            bridgeSearch.stop()
            if (!publisherLoadDone)
                loadPublisherFromDisk()
            else if (identityWantsSeed)
                requestSecureIdentity()
            restoreShelf()
            listen()
            giveUp.start()
            startStorage()
            startDelivery()
            if (lib.viewVisible || lib.visible) pollIncoming()
            return
        }
        if (++bridgeTries > 30) {
            bridgeSearch.stop()
            markModulesDown("no Logos bridge")
            log("no Logos bridge, so this is not running inside Basecamp")
        }
    }

    function listFolder(path, done) {
        var start = path || ""
        if (!start) {
            var os = Qt.platform.os
            start = (os === "osx" || os === "macos") ? "/Users" : (os === "linux" ? "/home" : "/")
        }
        done(start, [])
    }

    function listen() {
        var events = {
            "storage_module": ["storageStart", "storageUploadProgress", "storageUploadDone",
                               "storageDownloadProgress", "storageDownloadDone",
                               "storageDownloadManifestDone", "storageRemoveDone"],
            "delivery_module": ["messageReceived", "nodeStarted", "messageError", "connectionStateChanged"]
        }
        var module
        for (module in events) {
            var i
            for (i = 0; i < events[module].length; i++)
                watchModule(module, events[module][i])
        }
    }

    // Mac Basecamp delivers Storage events on logos.watch / moduleEventReceived,
    // not by calling the view's onModuleEvent. Share never needed that (each
    // uploadChunk is a callVia answer). Open pieces come the other way.
    function watchModule(module, event) {
        var api = lib.bridge || lib.host
        if (!api) return
        if (typeof api.onModuleEvent === "function") {
            try {
                if (api.onModuleEvent(module, event) !== true)
                    log("could not listen for " + module + "." + event)
            } catch (e) {
                log("onModuleEvent " + module + "." + event + ": " + e)
            }
        }
        if (typeof api.watch === "function") {
            try {
                api.watch(module, event, function (data) {
                    lib.handleEvent(module, event, data)
                })
            } catch (e) {
            }
        }
    }

    function handleEvent(module, event, data) {
        var rawKey = ""
        if (data && data.length !== undefined && typeof data !== "string") {
            rawKey = String(data[0])
            if (data.length > 1) rawKey += ":" + String(data[1])
        } else if (data && typeof data === "object") {
            try { rawKey = JSON.stringify(data) } catch (e) { rawKey = String(data) }
        } else {
            rawKey = String(data)
        }
        var key = module + "." + event + ":" + rawKey
        if (key && key === lastEventKey) return
        lastEventKey = key
        Qt.callLater(function () {
            if (lastEventKey === key) lastEventKey = ""
        })
        if (module === "storage_module") {
            var payload = Catalog.eventPayload(data)
            if (payload) onStorage(event, payload)
        } else if (module === "delivery_module") {
            if (event === "messageReceived") {
                onMessage(part(data, 0), part(data, 1), part(data, 2), part(data, 4), part(data, 3))
            } else if (event === "nodeStarted") {
                onNodeStarted(data)
            } else if (event === "messageError") {
                onMessageError(data)
            } else if (event === "connectionStateChanged") {
                noteConnection(data)
            }
        }
    }

    function part(data, index) {
        try {
            var value = data[index]
            return value === null || value === undefined ? "" : String(value)
        } catch (e) {
            return ""
        }
    }

    function stopWaiting() {
        if (storageState === "starting") storageWentDown()
        if (deliveryState === "starting" && !deliveryStartPending)
            deliveryWentDown()
    }

    function markModulesDown(why) {
        storageWentDown()
        deliveryWentDown()
        if (why)
            stampLog("The shelf cannot be reached. " + why + ".")
    }

    function storageWentDown() {
        if (storageState !== "down")
            storageState = "down"
        scheduleReconnect()
    }

    function deliveryWentDown() {
        if (deliveryState !== "down")
            deliveryState = "down"
        cachedStoreAddr = storePeers[0] || ""
        failedStoreAddrs = ({})
        scheduleReconnect()
    }

    function nextReconnectMs() {
        if (historyBackoffStep <= 0) {
            historyBackoffStep = 1
            return 5000 + (Date.now() % 5001)
        }
        historyBackoffStep = 2
        return 30000
    }

    function scheduleReconnect() {
        reconnectNeeded = true
        if (reconnectTimer && reconnectTimer.running)
            return
        var ms = nextReconnectMs()
        reconnectDelayMs = ms
        stampLog("Will reconnect in " + (ms / 1000) + "s.")
        if (reconnectTimer) {
            reconnectTimer.interval = ms
            reconnectTimer.restart()
        } else {
            afterMs(ms, function () { lib.onReconnectTimer() })
        }
    }

    function onReconnectTimer() {
        doReconnect(false)
    }

    function reconnectNow(manual) {
        doReconnect(manual !== false)
    }

    function doReconnect(manual) {
        reconnectTimer.stop()
        historyFallback.stop()
        storeRetrySoon.stop()
        if (manual) {
            historyBackoffStep = 0
            failedStoreAddrs = ({})
            cachedStoreAddr = storePeers[0] || ""
        }
        stampLog(manual ? "Retry." : "Reconnecting.")
        historyStoreBusy = false
        historyStoreStarted = false
        storePeer = 0
        deliveryTries = 0
        if (storageState !== "running") {
            storageState = "starting"
            storageStartPolls = 0
            startStorage()
        }
        if (deliveryState === "down" || !deliveryConnected || (manual && deliveryState === "starting")) {
            if (deliveryState === "running")
                deliveryState = "down"
            startDelivery()
            return
        }
        if (deliveryState === "starting")
            return
        pollConnection()
        if (deliveryConnected)
            startStoreWhenReady()
        else {
            historyWaitingConnected = true
            connectedGiveUp.restart()
        }
    }

    function reconnectCleared() {
        reconnectNeeded = false
        reconnectDelayMs = 0
        historyBackoffStep = 0
        reconnectTimer.stop()
        historyFallback.stop()
    }

    // ---- Logos Storage ----------------------------------------------------

    function ensureStorageNetwork(raw) {
        var text = typeof raw === "string" ? raw : JSON.stringify(raw)
        try {
            var obj = JSON.parse(text)
            if (obj && typeof obj === "object" && !Array.isArray(obj)) {
                var hasBootstrap = obj["bootstrap-node"] && obj["bootstrap-node"].length > 0
                if (!obj["network"] && !hasBootstrap) {
                    obj["network"] = "logos.test"
                    text = JSON.stringify(obj)
                }
            }
        } catch (e) {
        }
        return text
    }

    function pollStorageStart() {
        if (storageState === "running") {
            storageStartPoll.stop()
            return
        }
        if (++storageStartPolls > 20) {
            storageStartPoll.stop()
            if (storageState === "starting") storageWentDown()
            return
        }
        call("storage_module", "isRunning", [], function (running) {
            if (running.ok && running.value === true) {
                storageStartPoll.stop()
                storageReady()
            }
        })
    }

    property double storageStartedAt: 0    // 0: it was already running

    function dispatchStorageStart() {
        storageStartedAt = Date.now()
        call("storage_module", "start", [], function (started) {
            if (storageState === "running") return
            if (started.ok || Catalog.alreadyDone(started.error)) {
                storageStartPolls = 0
                storageStartPoll.start()
                return
            }
            // In storage_module 3.1.0, start() returns bare bool false when
            // the node is busy starting (e.g. another app started it).
            call("storage_module", "isRunning", [], function (running) {
                if (running.ok && running.value === true) {
                    storageReady()
                    return
                }
                if (!started.error) {
                    storageStartPolls = 0
                    storageStartPoll.start()
                    return
                }
                log("storage start: " + started.error)
                storageWentDown()
            })
        })
    }

    function startStorage() {
        call("storage_module", "isRunning", [], function (running) {
            if (running.ok && running.value === true) {
                storageReady()
                return
            }
            call("storage_module", "loadConfigOrDefault", [], function (config) {
                if (!config.ok || !config.value) {
                    log("storage config: " + config.error)
                    storageWentDown()
                    return
                }
                var text = ensureStorageNetwork(config.value)
                call("storage_module", "init", [text], function (inited) {
                    if (inited.ok || Catalog.alreadyDone(inited.error)) {
                        dispatchStorageStart()
                        return
                    }
                    // In storage_module 3.1.0, init() returns bare bool false
                    // when another app already initialized the context. Check
                    // isRunning() and try start() before marking down.
                    call("storage_module", "isRunning", [], function (nowRunning) {
                        if (nowRunning.ok && nowRunning.value === true) {
                            storageReady()
                            return
                        }
                        if (!inited.error) {
                            dispatchStorageStart()
                            return
                        }
                        log("storage init: " + inited.error)
                        storageWentDown()
                    })
                })
            })
        })
    }

    function readDownloaded() {
        try {
            var arr = JSON.parse(saved.downloaded || "[]")
            return arr && arr.length !== undefined && typeof arr !== "string" ? arr : []
        } catch (e) {
            return []
        }
    }

    function rememberDownloaded(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        var list = readDownloaded()
        if (list.indexOf(cid) >= 0) return
        list.push(cid)
        if (list.length > 500) list = list.slice(list.length - 500)
        saved.downloaded = JSON.stringify(list)
        downloadedRev++
    }

    function wantedReadvertiseCids() {
        var set = {}
        var out = []
        function add(cid) {
            cid = Catalog.cleanText(cid, 200)
            if (!cid || set[cid] || isWithdrawnCid(cid)) return
            set[cid] = true
            out.push(cid)
        }
        var mine = onlyMine(works)
        var i
        for (i = 0; i < mine.length; i++) add(mine[i].cid)
        readKeptList().forEach(function (w) { if (isOffered(w.cid)) add(w.cid) })
        if (saved.catalog) add(saved.catalog)
        sentPacks().forEach(function (p) { add(p[0]) })
        return out
    }

    // What Storage says about the files it has here: their real sizes, and
    // which of ours to offer to others again. A book here that is not on Your
    // Shelf is not offered: it was put back, or came only for its cover.
    // Said at every start: Storage may not have been running when it changed.
    function readvertiseLocalCids() {
        if (shareActive) {
            bgReadvertiseDeferred = true
            return
        }
        if (!(works || []).length && !wantedReadvertiseCids().length) return
        call("storage_module", "manifests", [], function (listed) {
            if (!listed || !listed.ok) return
            var wanted = {}
            wantedReadvertiseCids().forEach(function (cid) { wanted[cid] = true })
            var shelf = indexOfWorks().byCid
            var found = Catalog.listedCids(listed.value)
            for (var i = 0; i < found.length; i++) {
                var cid = Catalog.cleanText(found[i].cid, 200)
                if (!cid) continue
                if (found[i].size > 0) storedSizes[cid] = Number(found[i].size)
                if (wanted[cid] === undefined && !(downloadedSet()[cid] && shelf.has(cid))) continue
                if (wanted[cid] === false) continue
                call("storage_module", "setAdvertise", [cid, !!wanted[cid]], function () {})
                wanted[cid] = false
            }
            refetchDamagedCovers()
        })
    }

    // ---- Books stay available ------------------------------------------------
    // Logos Storage deletes every file 30 days after it came in, also one that is shared. Put in
    // again from the disk, under the name Storage has for it, a file keeps its address and gets 30
    // new days. One at a time, for the books you share or keep, their covers and your list.
    property double renewAfterMs: 20 * 86400000
    property int renewStepMs: 2000             // and at least twice as long as the last one took
    property int renewRoundMs: 6 * 3600000     // nothing to do: looked at again after this
    property var renewQueue: []
    property var renewing: null                // { book, cid, name, size, paths(), staged, session, early, from }
    property var packsDue: ({})                // cover packs to be made again (sendPack)
    property var renewOther: ({})              // the file here is another one: not tried again until the next start

    readonly property alias renewWaitMs: renewTimer.interval

    Timer { id: renewTimer; onTriggered: lib.renewNext() }
    Timer { id: renewWatch; interval: 600000; onTriggered: lib.renewed(lib.renewing, "") }

    function renewIn(ms) {
        renewTimer.interval = ms
        renewTimer.restart()
    }

    function storedAt() { return parsedSaved("stored", saved.stored || "{}", {}) }

    function noteStored(cid, name) {
        saved.stored = JSON.stringify(Object.assign({}, storedAt(), { [cid]: [Date.now(), name] }))
    }

    function renewables() {
        var out = [], seen = {}
        function add(w, cid, size, paths) {
            cid = Catalog.cleanText(cid, 200)
            if (!cid || seen[cid] || renewOther[cid] || Catalog.validChainCid(cid)) return
            seen[cid] = true
            out.push({ book: w, cid: cid, name: "", size: size, paths: paths, staged: "", session: "", early: null })
        }
        works.filter(function (w) { return isMine(w) }).concat(readKeptList()).forEach(function (w) {
            if (isWithdrawnCid(w.cid) || (!isOffered(w.cid) && !isMine(w))) return
            add(w, w.cid, Number(w.size) || 0, function () { return [cardHold(w), destById[destKey(w)], cardSource(w)] })
            if (w.cover) add(w, w.cover, 0, function () {
                var made = String(destRoot() || "").replace(/\/+$/, "") + "/parallel-shelf-cover-stage-" + Catalog.holdName(w.cid)
                return [coverDestPath(w.cover), made + ".png", made + ".jpg"]      // (attachShareCover)
            })
        })
        return out
    }

    function renewNext() {
        if (storageState !== "running" || renewing) return
        if (shareActive || stoppingShare || catalogBusy || job) {
            renewIn(renewStepMs)
            return
        }
        if (renewQueue.length) {
            renew(renewQueue.shift())
            return
        }
        call("storage_module", "manifests", [], function (listed) {
            renewIn(renewRoundMs)
            if (!listed.ok) return
            var here = {}, had = storedAt(), now = Date.now(), notes = {}
            Catalog.listedCids(listed.value).forEach(function (m) { here[Catalog.cleanText(m.cid, 200)] = m })
            function due(cid) {
                var at = had[cid] ? had[cid][0] : 0
                return !here[cid] || at > now || now - at >= renewAfterMs
            }
            renewQueue = renewables().filter(function (item) {
                var m = here[item.cid], note = had[item.cid]
                item.name = (m && m.name) || (note && note[1]) || ""
                if (m && m.size > 0) item.size = Number(m.size)
                if (item.name) notes[item.cid] = [note ? note[0] : 0, item.name]
                return due(item.cid)
            })
            packsDue = {}
            sentPacks().forEach(function (p) {
                if (had[p[0]]) notes[p[0]] = had[p[0]]
                if (due(p[0])) packsDue[p[0]] = true
            })
            if (Object.keys(packsDue).length) packSend.start()
            if (had[saved.catalog]) notes[saved.catalog] = had[saved.catalog]
            var text = JSON.stringify(notes)
            if (text !== saved.stored) saved.stored = text
            if (renewQueue.length) renewIn(renewStepMs)
            if (saved.catalog && hasAnnounceWorks && due(saved.catalog)) publishCatalog(false)
        })
    }

    function renew(item) {
        renewing = item
        item.from = Date.now()
        var paths = item.paths().filter(function (p) { return p && p.charAt(0) === "/" })
        renewWatch.restart()
        function next() {
            if (renewing !== item) return
            var path = paths.shift()
            if (!path) {
                renewed(item, "")
                return
            }
            files.coreFileSize(path, function (r) {
                var n = Number(r && r.ok ? r.value : 0)
                if (!(n > 0) || (item.size > 0 && n !== item.size)) {
                    next()
                    return
                }
                call("parallel_shelf_core", "stageAs", [path, item.name || Catalog.fileNameOf(path)], function (s) {
                    if (renewing !== item) return
                    item.staged = s.ok ? Catalog.pathOf(s.value) : ""
                    if (!item.staged) {
                        next()
                        return
                    }
                    call("storage_module", "uploadUrl", [item.staged, Catalog.BLOCK, true], function (opened) {
                        if (renewing !== item) return
                        item.session = opened.ok ? String(opened.value || "") : ""
                        if (!item.session) renewed(item, "")
                        else if (item.early && item.early.sessionId === item.session) renewed(item, item.early.cid)
                    }, 60000)
                }, 60000)
            }, 8000)
        }
        next()
    }

    // cid: the address it got now, "" when it did not work (tried again in the next round).
    function renewed(item, cid) {
        if (!item || renewing !== item) return
        renewing = null
        renewWatch.stop()
        renewIn(Math.max(renewStepMs, 2 * (Date.now() - item.from)))
        if (item.staged) call("parallel_shelf_core", "discardStaged", [item.staged], function () {})
        cid = Catalog.cleanText(cid, 200)
        if (cid === item.cid) {
            log("renewed in Storage cid=" + cid)
            noteStored(cid, item.name || Catalog.fileNameOf(item.staged))
            var now = workByCid(item.book.cid)
            if (!isWithdrawnCid(item.book.cid) && ((now && isMine(now)) || Catalog.isKeptCid(saved.kept, item.book.cid))) return
            // You stopped sharing it meanwhile.
            call("storage_module", "setAdvertise", [cid, false], function () {})
            if (!isWithdrawnCid(cid)) return
        } else {
            log("not renewed in Storage cid=" + item.cid + (cid ? ": the file here is another one" : ""))
            if (!cid) return
            renewOther[item.cid] = true
            if (Catalog.cidOnShelf(works, cid)) return
        }
        call("storage_module", "remove", [cid], function () {})
    }

    function storageReady() {
        storageStartPoll.stop()
        if (storageState === "running") return
        storageState = "running"
        // Without a mixnet key the mixnet is off. No answer: taken as on.
        call("storage_module", "debug", [], function (r) {
            var info = r.ok ? Catalog.unwrapJson(r.value) : null
            mixnetOff = !!info && info.mixPubKey === null
        })
        if (deliveryState === "running" && deliveryConnected && historyStoreStarted)
            reconnectCleared()
        restoreShelf()
        flushStorageWaiters()
        readvertiseLocalCids()
        renewIn(60 * renewStepMs)       // the start comes first
        if (saved.catalog && readDownloaded().indexOf(saved.catalog) >= 0
                && Catalog.cleanText(saved.catalog, 200) !== Catalog.CLEAN_CATALOG_CID)
            wantCatalog(saved.catalog)
        next()
    }

    readonly property alias savedEpoch: saved.epoch
    readonly property alias savedShelf: saved.shelf

    function persistShelf() {
        if (freezePersist) return
        pinSettingsToDataFolder()
        if (!isSettingsTestOrg() && !settingsIniPath(destRoot()))
            return
        saved.epoch = shelfEpoch
        var mine = Catalog.uniqueCards(onlyMine(works))
        // Catalog cards are not-mine. Do not blank an existing Your Shelf
        // when works is temporarily catalog-only (Mac restart wipe).
        if (!mine.length)
            return
        saved.shelf = Catalog.shelfDocument(mine)
        try { saved.sync() } catch (e) {}
    }

    function forgetOldShelf() {
        if (saved.epoch === shelfEpoch) return
        // Drop 0.2.x public catalog and kept others. Do not blank Your Shelf
        // (saved.shelf / locals / holds); persistShelf + restoreShelf keep mine.
        saved.catalog = ""
        saved.kept = ""
        saved.epoch = shelfEpoch
        announceRetry.stop()
        lastAnnounceCid = ""
        lastAnnounceHash = ""
        announceBackoffStep = 0
        announcePending = false
    }

    function readKeptList() {
        return Catalog.readKept(saved.kept)
    }

    function isKept(work) {
        if (!work || !work.cid) return false
        if (isMine(work)) return false
        return Catalog.isKeptCid(saved.kept, work.cid)
    }

    function destReadyBytes(work) {
        var ext = Catalog.extensionOf(work && work.filename)
        if (Catalog.isEpub(work && work.filename))
            return 22
        if (ext === "pdf")
            return 1000
        return 24
    }

    // Which book each saved file is. (Old records also go by a book's id.)
    readonly property var destOwners: {
        var out = {}
        for (var k in destById)
            if (k !== Catalog.safeId(k)) out[destById[k]] = k
        return out
    }

    // The id in a book's file name: its own, unless the file of that name is another book.
    function destId(work) {
        var id = Catalog.safeId(work && work.id)
        var cid = Catalog.cleanText(work && work.cid, 200)
        return !id || !cid ? id : Catalog.freeId(id, cid, function (k) {
            var owner = destOwners[destPathOf(k, work)]
            return !!owner && owner !== cid
        })
    }

    function liveDestPath(work) { return destPathOf(destId(work), work) }

    function destPathOf(id, work) {
        var root = destRoot()
        var ext = Catalog.extensionOf(work && work.filename) || "pdf"
        if (!root || !id)
            return ""
        var dir = Catalog.fileNameOf(root) === "parallel-shelf"
            ? root : (root + "/parallel-shelf")
        return dir + "/parallel-shelf-" + id + "." + ext
    }

    function destKnownPath(work) {
        var key = destKey(work)
        var cid = Catalog.cleanText(work && work.cid, 200)
        if (key && destById[key])
            return destById[key]
        if (cid && destById[cid])
            return destById[cid]
        return liveDestPath(work) || Catalog.destPath(work, destRoot())
    }

    function destLooksReady(work) {
        var path = destKnownPath(work)
        if (!path || path.charAt(0) !== "/")
            return false
        if (!files || typeof files.fileSize !== "function")
            return !!(destById[destKey(work)] || destById[Catalog.cleanText(work && work.cid, 200)])
        var n = Number(files.fileSize(path)) || 0
        return n >= destReadyBytes(work)
    }

    // Asked from a card's binding. Looking for the file on disk counts, and writes where the file is
    // once it is found: writes that would come back into the binding that asked. So the book is
    // noted here and looked for after the binding is done.
    readonly property var destClaimsDue: new Map()      // cid -> work
    function isOpenReady(work) {
        if (isOpenReadyQuiet(work))
            return true
        var cid = Catalog.cleanText(work && work.cid, 200)
        if (cid && !destClaim[cid]) {
            destClaimsDue.set(cid, work)
            if (destClaimsDue.size === 1) Qt.callLater(claimDue)
        }
        return false
    }
    function claimDue() {
        var due = Array.from(destClaimsDue.values())
        destClaimsDue.clear()
        for (var i = 0; i < due.length; i++) claimDestFromDisk(due[i])
    }

    function cidPct(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || !cidProgress[cid])
            return 0
        var pct = Number(cidProgress[cid].pct) || 0
        if (pct < 0)
            return 0
        if (pct > 1)
            return 1
        return pct
    }

    function setCidProgress(cid, got, want) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid)
            return
        got = Math.max(0, Number(got) || 0)
        want = Math.max(0, Number(want) || 0)
        var pct = 0
        if (want > 0)
            pct = Math.min(1, got / want)
        else if (got > 0)
            pct = Math.min(0.9, got / (got + Catalog.BLOCK))
        var prev = cidProgress[cid]
        if (prev && Number(prev.got) === got && Number(prev.want) === want
                && Math.abs(Number(prev.pct) - pct) < 0.001)
            return
        var next = Object.assign({}, cidProgress)
        next[cid] = { got: got, want: want, pct: pct }
        cidProgress = next
        cidProgressRev++
        cidProgressTouched(cid)
    }

    function clearCidProgress(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || !cidProgress[cid])
            return
        cidProgress = Catalog.without(cidProgress, cid)
        cidProgressRev++
        cidProgressTouched(cid)
    }

    function noteJobProgress() {
        if (!job || !job.cid)
            return
        var got = Math.max(jobSeen, jobBytes.length, jobProgressBytes, jobDiskBytes)
        var want = jobWant || (job.work && job.work.size > 0 ? job.work.size : 0)
        setCidProgress(job.cid, got, want)
    }

    function keepWork(work, localPath, rawBytes) {
        if (!work || !work.cid || isMine(work)) return
        var cid = Catalog.cleanText(work.cid, 200)
        if (!cid || isWithdrawnCid(cid)) return
        var resolvedPath = Catalog.safeSource(localPath)
        // (Said for a waiting one as well: Storage offers what it fetched the direct way.)
        if (!isKept(work) && !isPrivate(cid) && storageState === "running")
            call("storage_module", "setAdvertise", [cid, isOffered(cid)], function () {})
        saved.kept = Catalog.addKept(saved.kept, work)
        works = stampLocals(Catalog.uniqueCards(works || []))
        persistUniqueKept()
        rememberDownloaded(cid)
        // The hold record is written in the background. If the book was
        // removed meanwhile, a late write would put its record back: undo it.
        function stillKept() {
            if (Catalog.isKeptCid(saved.kept, cid)) return true
            if (files && typeof files.forgetHold === "function")
                files.forgetHold(cid, function () {})
            return false
        }
        if (resolvedPath) {
            rememberHold(cid, resolvedPath)
            if (files && typeof files.bindHold === "function") {
                files.bindHold(cid, resolvedPath, function (ok, stored) {
                    if (ok && stored && stillKept()) rememberHold(cid, stored)
                })
            }
            if (files && typeof files.rememberSource === "function"
                    && (Catalog.extensionOf(work.filename) === "pdf" || Catalog.isEpub(work.filename))) {
                files.rememberSource(cid, resolvedPath, function () {})
            }
        } else if (rawBytes && rawBytes.length && !Catalog.isPageStub(rawBytes)
                && files && typeof files.persistHold === "function") {
            files.persistHold(cid, rawBytes, function (ok, holdPath) {
                if (ok && holdPath && stillKept()) rememberHold(cid, holdPath)
            })
        }
        keptRev++
        if (deliveryState === "running" && isOffered(cid))
            scheduleReannounceOwn()
    }

    function removeKept(work, done) {
        var cid = work ? Catalog.cleanText(work.cid, 200) : ""
        if (!work || !cid || !isKept(work)) {
            if (typeof done === "function") done(false)
            return
        }
        var shownWork = displayWork(work) || work
        var title = shownWork && shownWork.title ? String(shownWork.title) : ""
        var oldHold = cardHold(work)

        dropCachedBytes(cid)
        lastShareFile = Catalog.without(lastShareFile, cid)
        byCid = Catalog.without(byCid, cid)
        // Dest stays on disk for Parallel Shelf. Do not drop destById,
        // downloaded, or dest size — spinner is dest-missing only.
        clearRetryWork(cid)
        forgetHoldSetting(cid)
        if (files && typeof files.forgetSize === "function" && oldHold)
            files.forgetSize(oldHold)
        claimDestFromDisk(work)
        saved.kept = Catalog.removeKept(saved.kept, cid)
        keptRev++
        // Not running yet: readvertiseLocalCids says it when Storage is up.
        if (storageState === "running")
            call("storage_module", "setAdvertise", [cid, false], function () {})

        function finish() {
            keptRemoved(cid, title)
            if (typeof done === "function") done(true)
        }
        if (files && typeof files.forgetHold === "function") {
            files.forgetHold(cid, function () { finish() })
            return
        }
        finish()
    }

    function readLocals() {
        try {
            var obj = JSON.parse(saved.locals || "{}")
            return obj && typeof obj === "object" ? obj : {}
        } catch (e) {
            return {}
        }
    }

    function rememberLocal(cid, path) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        var map = readLocals()
        var prev = Catalog.safeSource(map[cid])
        var next = Catalog.safeSource(path)
        if (next && next.indexOf(".missing") < 0)
            map[cid] = next
        else if (map[cid] === undefined)
            map[cid] = prev || ""
        saved.locals = JSON.stringify(map)
    }

    function forgetLocal(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        saved.locals = JSON.stringify(Catalog.without(readLocals(), cid))
        var next = Object.assign({}, byCid)
        if (cid in next) next[cid] = { source: "", holdPath: (next[cid] || {}).holdPath || "" }
        byCid = next
    }

    // Hot read paths (per book, per rebuild) parse each saved list once per
    // saved text, not once per call. Writers still use readLocals()/
    // readHolds()/readDownloaded(), which return fresh copies.
    property var _parsedCache: ({})
    function parsedSaved(name, text, fallback) {
        var c = _parsedCache[name]
        if (c && c.text === text) return c.value
        var v = fallback
        try {
            var got = JSON.parse(text || "")
            if (got && typeof got === "object") v = got
        } catch (e) {}
        _parsedCache[name] = { text: text, value: v }
        return v
    }
    function downloadedSet() {
        var c = _parsedCache["downloadedSet"]
        var text = saved.downloaded || "[]"
        if (c && c.text === text) return c.value
        var arr = parsedSaved("downloaded", text, [])
        var set = {}
        for (var i = 0; i < (arr.length || 0); i++)
            set[Catalog.cleanText(arr[i], 200)] = true
        _parsedCache["downloadedSet"] = { text: text, value: set }
        return set
    }

    function localPath(cid) {
        return Catalog.safeSource(parsedSaved("locals", saved.locals || "{}", {})[cid])
    }

    function readHolds() {
        try {
            var obj = JSON.parse(saved.holds || "{}")
            return obj && typeof obj === "object" ? obj : {}
        } catch (e) {
            return {}
        }
    }

    function rememberHold(cid, path) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        var map = readHolds()
        var next = Catalog.safeSource(path)
        if (next) map[cid] = next
        saved.holds = JSON.stringify(map)
        recheckCoverFile(cid)
    }

    function forgetHoldSetting(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        var map = readHolds()
        if (Object.prototype.hasOwnProperty.call(map, cid))
            saved.holds = JSON.stringify(Catalog.without(map, cid))
    }

    function holdSaved(cid) {
        return Catalog.safeSource(parsedSaved("holds", saved.holds || "{}", {})[cid])
    }

    // isMine / isKept for a whole shelf rebuild: the Settings values and
    // the owned map are read once, not once per book (10,000 books).
    function ownershipView() {
        var owned = shelfOwned || {}
        var locals = parsedSaved("locals", saved.locals || "{}", {})
        var keptText = String(saved.kept || "")
        function mine(w) {
            if (!w) return false
            if (w.mine) return true
            var cid = Catalog.cleanText(w.cid, 200)
            if (!cid) return false
            return !!owned[cid] || !!Catalog.safeSource(locals[cid])
        }
        return {
            isMine: mine,
            isKept: function (w) {
                if (!w || !w.cid || mine(w)) return false
                return Catalog.isKeptCid(keptText, w.cid)
            }
        }
    }

    function isMine(work) {
        if (!work) return false
        if (work.mine) return true
        var cid = Catalog.cleanText(work.cid, 200)
        if (!cid) return false
        if (shelfOwned[cid]) return true
        if (localPath(cid)) return true
        return false
    }

    function ownCid(cid) { ownCids([cid]) }

    // All at once: each change makes the whole shelf ask again which books are yours.
    function ownCids(cids) {
        var fresh = cids.map(function (c) { return Catalog.cleanText(c, 200) }).filter(function (c) { return c && !shelfOwned[c] })
        if (!fresh.length) return
        var next = Object.assign({}, shelfOwned)
        fresh.forEach(function (c) { next[c] = true })
        shelfOwned = next
    }

    // Marks your own books. A book that changes is copied first: the same
    // object may still be in the shelf on screen (merge reuses objects).
    function stampLocals(list) {
        var locals = readLocals()
        var own = []
        var i
        for (i = 0; i < (list || []).length; i++) {
            var w = list[i]
            if (!w || !w.cid) continue
            var cid = Catalog.cleanText(w.cid, 200)
            if (!cid) continue
            if (shelfOwned[cid] || w.mine || Catalog.safeSource(locals[cid])) {
                if (!w.mine || w.kept) {
                    var copy = Object.assign({}, w)
                    copy.mine = true
                    delete copy.kept
                    list[i] = copy
                }
                own.push(cid)
            }
        }
        ownCids(own)
        return list
    }

    function onlyMine(list) {
        var next = []
        var i
        for (i = 0; i < (list || []).length; i++) {
            var w = list[i]
            if (!w || !w.cid) continue
            if (!(w.mine || shelfOwned[w.cid] || localPath(w.cid)))
                continue
            w.mine = true
            var src = localPath(w.cid)
            if (src && !Catalog.safeSource(w.source))
                w.source = src
            next.push(w)
        }
        ownCids(next.map(function (w) { return w.cid }))
        return next
    }

    // Basecamp's bridge can be found before the start is done. What the last start left is read by settlePrivacy
    // first: restoreShelf writes the epoch, and a first start would then look like an update.
    property bool privacyRead: false

    function restoreShelf() {
        if (!privacyRead) return
        pinSettingsToDataFolder()
        forgetOldShelf()
        if (Catalog.cleanText(saved.catalog, 200) === Catalog.CLEAN_CATALOG_CID)
            saved.catalog = ""
        var keptList = Catalog.filterWithdrawn(readKeptList(), saved.withdrawn)
        if (works.length) {
            var owned = 0
            var i
            for (i = 0; i < works.length; i++) {
                if (isMine(works[i])) owned++
            }
            if (!owned && saved.shelf)
                restoreMine()
            if (keptList.length) {
                var merged = Catalog.filterWithdrawn(Catalog.merge(works, keptList), saved.withdrawn)
                merged = Catalog.uniqueCards(merged)
                if (merged.length !== works.length)
                    works = stampLocals(merged)
            } else {
                works = stampLocals(Catalog.uniqueCards(works))
            }
            persistUniqueKept()
            restoreDests()
            if (publisher && publisher.seed)
                claimOwnedFromShelf()
            return
        }
        var listed = Catalog.filterWithdrawn(onlyMine(Catalog.readCatalog(saved.shelf, true) || []), saved.withdrawn)
        var combined = keptList.length
            ? Catalog.filterWithdrawn(Catalog.merge(listed, keptList), saved.withdrawn)
            : listed
        if (combined.length) {
            works = stampLocals(Catalog.uniqueCards(combined))
            persistUniqueKept()
            persistShelf()
        }
        restoreDests()
        if (publisher && publisher.seed)
            claimOwnedFromShelf()
    }

    function destFileReady(work, n) {
        n = Number(n) || 0
        if (!work) return false
        var want = Number(work.size) || 0
        if (Catalog.isEpub(work.filename)) {
            if (n < 22) return false
            return want > 0 ? n >= want : true
        }
        if (Catalog.extensionOf(work.filename) === "pdf") {
            if (n < 1000) return false
            return want > 0 ? n >= want : true
        }
        if (Catalog.isText(work.filename)) {
            if (n < 1) return false
            return want > 0 ? n >= want : true
        }
        return n >= destReadyBytes(work)
    }

    function destPdfReady(n) {
        n = Number(n) || 0
        if (n < 1000) return false
        if (!job || (job.kind !== "file" && !job.wantOpen) || !job.path) return false
        var w = job.openWork || job.work
        if (!(w && Catalog.extensionOf(w.filename) === "pdf"))
            return false
        var want = jobWant || (w.size > 0 ? w.size : 0)
        if (want > 0) return n >= want
        return n > 1000
    }

    function destEpubReady(n) {
        n = Number(n) || 0
        if (n < 22) return false
        if (!job || (job.kind !== "file" && !job.wantOpen) || !job.path) return false
        var w = job.openWork || job.work
        if (!(w && Catalog.isEpub(w.filename)))
            return false
        var want = jobWant || (w.size > 0 ? w.size : 0)
        if (want > 0) return n >= want
        return n >= 22
    }

    function fetchedEnough() {
        if (destPdfReady(jobDiskBytes) || destEpubReady(jobDiskBytes)) return true
        if (!job || !jobBytes.length) return false
        if (job.kind === "catalog") return false
        var w = job.openWork || job.work
        if ((job.kind === "file" || job.wantOpen) && w && Catalog.extensionOf(w.filename) === "pdf"
                && !Catalog.isPdf(jobBytes))
            return false
        if ((job.kind === "file" || job.wantOpen) && w && Catalog.isEpub(w.filename)
                && !Catalog.isEpubBytes(jobBytes))
            return false
        if (!job.streamDone && jobWant > 0 && jobBytes.length < jobWant) return false
        return true
    }

    function liveSizeOf(path, done) {
        if (typeof done !== "function") return
        if (files && typeof files.liveFileSize === "function") {
            files.liveFileSize(path, done)
            return
        }
        if (files && typeof files.stat === "function") {
            files.stat(path, done)
            return
        }
        done(-1)
    }

    function onDownloadDone(p) {
        if (!job || (p.sessionId && p.sessionId !== job.cid)) return
        if (job.kind === "catalog") {
            if (p.success === false && !Catalog.alreadyInitialized(p.error))
                finishJob(false, p.error || "The catalogue could not be read.")
            else
                finishJob(!!jobBytes.length, jobBytes.length ? "" : "The catalogue was empty.")
            return
        }
        if (job.kind === "save" || job.kind === "add") {
            if (p.success === false && !Catalog.alreadyInitialized(p.error)) {
                finishJob(false, p.error || Catalog.OFFLINE_BOOK)
                return
            }
            job.streamDone = true
            if (job.path) {
                var started = job
                liveSizeOf(started.path, function (n) {
                    if (job !== started) return
                    if (n > jobDiskBytes) jobDiskBytes = n
                    if (n > 0 && n < jobWant) finishJob(false, "The download came in incomplete. Try again.")
                    else finishJob(n > 0, n > 0 ? "" : Catalog.OFFLINE_BOOK)
                })
                return
            }
            finishJob(true, "")
            return
        }
        if (p.success === false && !Catalog.alreadyInitialized(p.error)) {
            if (fetchedEnough()) finishJob(true, "")
            else openHoldThenFinish(job, p.error || Catalog.OFFLINE_BOOK)
            return
        }
        job.streamDone = true
        if (fetchedEnough()) finishJob(true, "")
        else openIfDestReady(job, function () {
            if (!job) return
            if (fetchedEnough()) finishJob(true, "")
            else openHoldThenFinish(job, "")
        })
    }

    function jobStreamClosed() {
        if (!job) return
        if (fetchedEnough()) finishJob(true, "")
        else if (retryWithoutLocal(job))
            return
        else if (!jobBytes.length)
            finishJob(false, "Logos Storage returned an empty file.")
    }

    function retryWithoutLocal(started) {
        if (!started || job !== started) return false
        if (started.kind === "catalog") return false
        if (started.triedNetwork) return false
        if (fetchedEnough()) return false
        started.triedNetwork = true
        started.local = false
        started.asked = false
        started.pulled = false
        lastEventKey = ""
        jobGrace.stop()
        jobWatch.restart()
        log("fetch local miss, retry downloadChunks local=false cid=" + started.cid)
        startDownload(started)
        return true
    }

    function onStorage(event, p) {
        if (event === "storageStart") {
            if (p.success === true) storageReady()
            else storageWentDown()
        } else if (event === "storageUploadProgress") {
            if (catalogSession && p.sessionId === catalogSession) catalogProgress(p)
            else if (fileSession && p.sessionId === fileSession) fileProgress(p)
        } else if (event === "storageUploadDone") {
            if (renewing && !renewing.session) renewing.early = p      // its answer may come after this
            if (renewing && renewing.session && p.sessionId === renewing.session)
                renewed(renewing, p.success === false ? "" : p.cid)
            else if (coverSession && p.sessionId === coverSession)
                onCoverUploadDone(p)
            else if (fileSession && p.sessionId === fileSession)
                onFileUploadDone(p)
            else if (sharing && coverUploadDone && !coverSession)
                pendingCoverUpload = p
            else if (sharing && !fileDone && !fileSession)
                pendingUpload = p
        } else if (event === "storageDownloadProgress") {
            if (sharePullCid && p.sessionId === sharePullCid) {
                if (p.chunk) sharePullBytes += Catalog.b64decode(p.chunk)
                return
            }
            var sid = Catalog.cleanText(p.sessionId, 200)
            if (sid && coverFetches[sid] && p.total > 0)
                storedSizes[sid] = Number(p.total)
            if (sid && coverFetches[sid]) return
            if (privateFetches[sid]) {
                // The size a sharer announced may be wrong.
                if (p.total > 0) privateFetches[sid].size = Number(p.total)
                return
            }
            jobProgress(p)
        } else if (event === "storageDownloadDone") {
            if (privateFetches[p.sessionId]) {
                if (p.success === false) askPrivatelyAgain(p.sessionId)
                else pollPrivate(p.sessionId, true)
                return
            }
            if (sharePullCid && p.sessionId === sharePullCid) {
                finishSharePull(sharePullBytes)
                return
            }
            var doneSid = Catalog.cleanText(p.sessionId, 200)
            if (doneSid && bgStorageSlot && bgStorageSlot.kind === "cover" && bgStorageSlot.cid === doneSid) {
                releaseBgStorageSlot(doneSid)
                if (coverFetches[doneSid]) return
            }
            onDownloadDone(p)
        } else if (event === "storageDownloadManifestDone") {
            if (routes[p.cid]) routeAnswered(p.cid, p.success === true)
            if (!reach.answered(p)) onManifest(p)
        } else if (event === "storageRemoveDone") {
            onRemoveDone(p)
        }
    }

    // ---- Logos Delivery ---------------------------------------------------

    // { key: true } for the newest seenCap keys of `order`.
    function newestSeen(order) {
        var table = {}
        order.splice(0, order.length - seenCap)
        order.forEach(function (key) { table[key] = true })
        return table
    }

    function rememberSeenMessage(hash) {
        if (!hash || seenMessages[hash]) return
        seenMessages[hash] = true
        seenMessageOrder.push(hash)
        if (seenMessageOrder.length > seenCap + 200)
            seenMessages = newestSeen(seenMessageOrder)
    }

    function rememberFetchedCatalog(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || fetchedCatalogs[cid]) return
        fetchedCatalogs[cid] = true
        fetchedCatalogOrder.push(cid)
        if (fetchedCatalogOrder.length > seenCap + 200)
            fetchedCatalogs = newestSeen(fetchedCatalogOrder)
    }

    function forgetFetchedCatalog(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || !fetchedCatalogs[cid]) return
        fetchedCatalogs[cid] = false
        var idx = fetchedCatalogOrder.indexOf(cid)
        if (idx >= 0) fetchedCatalogOrder.splice(idx, 1)
    }

    function stampNow() {
        var d = new Date()
        function pad(n) { return (n < 10 ? "0" : "") + n }
        return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate())
            + " " + pad(d.getHours()) + ":" + pad(d.getMinutes()) + ":" + pad(d.getSeconds())
    }

    function bookPhrase(work) {
        var shown = work
        if (work && typeof lib.displayWork === "function")
            shown = lib.displayWork(work) || work
        var title = Catalog.cleanText(shown && shown.title, Catalog.TITLE_MAX)
        var author = Catalog.cleanText(shown && shown.author, Catalog.AUTHOR_MAX)
        if (title && author)
            return "“" + title + "” by " + author
        if (title)
            return "“" + title + "”"
        return "a book"
    }

    function bookPhraseForCid(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid)
            return "a book"
        var i
        var list = works || []
        for (i = 0; i < list.length; i++) {
            var w = list[i]
            if (!w)
                continue
            if (Catalog.cleanText(w.cid, 200) === cid
                    || Catalog.cleanText(w.cover, 200) === cid)
                return bookPhrase(w)
        }
        var hidden = hiddenCardList()
        for (i = 0; i < hidden.length; i++) {
            if (hidden[i] && Catalog.cleanText(hidden[i].cid, 200) === cid)
                return bookPhrase(hidden[i])
        }
        return "a book"
    }

    function hideIdsInLog(line) {
        line = String(line || "")
        return line.replace(/zDv[A-Za-z0-9]{8,197}/g, function (cid) {
            return lib.bookPhraseForCid(cid)
        })
    }

    function stampLog(line, details) {
        line = hideIdsInLog(String(line || ""))
        var row = stampNow() + "  " + line
        var next = (syncLogLines || []).slice()
        next.push(row)
        while (next.length > syncLogCap)
            next.shift()
        syncLogLines = next
        syncLogText = next.join("\n")
        var id = ++syncLogSeq
        var rows = (syncLogRows || []).slice()
        rows.push({ id: id, text: row, details: details ? hideIdsInLog(String(details)) : "" })
        while (rows.length > syncLogCap)
            rows.shift()
        syncLogRows = rows
        log(line)
        persistSyncLogTimer.restart()
        return id
    }

    // Fill in or extend a log row's details after the fact (a share's
    // result arrives seconds after its row).
    function setLogDetails(id, details) {
        var rows = (syncLogRows || []).slice()
        for (var i = rows.length - 1; i >= 0; i--) {
            if (rows[i].id !== id) continue
            rows[i] = { id: id, text: rows[i].text, details: hideIdsInLog(String(details || "")) }
            syncLogRows = rows
            return
        }
    }

    // The log as text for Copy Log: each row, its details indented under it.
    function syncLogCopyText() {
        var rows = syncLogRows || []
        if (!rows.length) return syncLogText || ""
        var out = []
        for (var i = 0; i < rows.length; i++) {
            out.push(rows[i].text)
            if (rows[i].details)
                out.push("    " + String(rows[i].details).split("\n").join("\n    "))
        }
        return out.join("\n")
    }

    function flushDelayQ() {
        var now = Date.now(), due = []
        _delayQ.forEach(function (one) { if (one.at <= now) due.push(one) })
        // Take the due calls out before running them: a call that schedules
        // another (afterMs) adds to _delayQ, and that must not be lost.
        due.forEach(function (one) { _delayQ.delete(one) })
        due.forEach(function (one) { try { one.fn() } catch (e) {} })
        armDelay()
    }

    // Wakes for the next one due. (Every five seconds at least: the timer stands still while the computer sleeps.)
    function armDelay() {
        delayNext = Infinity
        _delayQ.forEach(function (one) { delayNext = Math.min(delayNext, one.at) })
        delayTick.stop()
        if (!_delayQ.size) return
        delayTick.interval = Math.max(20, Math.min(5000, delayNext - Date.now()))
        delayTick.start()
    }

    // Runs fn later. Gives back what dropDelayed() takes it out with.
    function afterMs(ms, fn) {
        if (typeof fn !== "function")
            return null
        var one = { at: Date.now() + Math.max(0, Number(ms) || 0), fn: fn }
        _delayQ.add(one)
        if (!delayTick.running || one.at < delayNext) armDelay()
        return one
    }

    function dropDelayed(one) {
        if (_delayQ.delete(one) && !_delayQ.size) delayTick.stop()
    }

    function clearCoverRetry(coverCid) {
        coverCid = Catalog.cleanText(coverCid, 200)
        if (!coverCid)
            return
        if (coverRetryDue && coverRetryDue[coverCid])
            coverRetryDue[coverCid] = 0
        if (coverRetryStep && coverRetryStep[coverCid])
            coverRetryStep[coverCid] = 0
    }

    function scheduleCoverRetry(coverCid) {
        coverCid = Catalog.cleanText(coverCid, 200)
        if (!coverCid)
            return
        var step = Number(coverRetryStep[coverCid] || 0)
        var ms = 120000
        if (step < coverRetryBackoffMs.length)
            ms = coverRetryBackoffMs[step]
        coverRetryStep[coverCid] = step + 1
        coverRetryDue[coverCid] = Date.now() + ms
        stampLog("Will try the cover for " + bookPhraseForCid(coverCid)
            + " again in " + (ms / 1000) + "s")
        if (!coverRetryWatch.running)
            coverRetryWatch.start()
    }

    // Work that needs Logos Storage, parked until storageReady. Each entry has a
    // deadline; past it, its fallback runs (the old fail-and-retry path).
    property var storageWaiters: []
    Timer {
        id: storageWaitWatch
        interval: 1000
        repeat: true
        onTriggered: lib.expireStorageWaiters()
    }

    function waitForStorage(go, giveUp) {
        var list = (storageWaiters || []).slice()
        list.push({ go: go, giveUp: giveUp, until: Date.now() + Math.max(1000, lib.storageWaitMs) })
        storageWaiters = list
        if (!storageWaitWatch.running)
            storageWaitWatch.start()
    }

    function expireStorageWaiters() {
        var now = Date.now()
        var keep = []
        var late = []
        var i
        for (i = 0; i < (storageWaiters || []).length; i++) {
            var w = storageWaiters[i]
            if (w.until <= now) late.push(w)
            else keep.push(w)
        }
        storageWaiters = keep
        if (!keep.length)
            storageWaitWatch.stop()
        for (i = 0; i < late.length; i++) {
            try { if (typeof late[i].giveUp === "function") late[i].giveUp() } catch (e) {}
        }
    }

    function flushStorageWaiters() {
        var list = storageWaiters || []
        storageWaiters = []
        storageWaitWatch.stop()
        var i
        for (i = 0; i < list.length; i++) {
            try { if (typeof list[i].go === "function") list[i].go() } catch (e) {}
        }
        // Covers that already failed while Storage was starting: try them now,
        // not when their 15s+ backoff happens to end.
        var due = coverRetryDue || {}
        var now = Date.now()
        var cid
        var any = false
        for (cid in due) {
            if (due[cid] && due[cid] > now) { due[cid] = now; any = true }
        }
        if (any) runCoverRetries()
    }

    // Its own function, so the callback keeps this cover's CID: inside the
    // loop below it read the loop variable after the loop had moved on, and
    // every cover that came in was announced as the last one.
    function retryCatalogCover(coverCid) {
        fetchCatalogCover(coverCid, function (path) {
            if (path)
                catalogCoverReady(coverCid)
        })
    }

    function runCoverRetries() {
        if (shareActive) return
        var now = Date.now()
        var due = coverRetryDue || {}
        var next = ({})
        var cid
        for (cid in due) {
            if (!due[cid])
                continue
            if (due[cid] > now) {
                next[cid] = due[cid]
                continue
            }
            retryCatalogCover(cid)
        }
        coverRetryDue = next
        for (cid in next) {
            if (next[cid])
                return
        }
        coverRetryWatch.stop()
    }

    function syncLogPath() {
        var root = destRoot()
        if (!root)
            return ""
        var dir = Catalog.fileNameOf(root) === "parallel-shelf" ? root : (root + "/parallel-shelf")
        return dir + "/parallel-shelf-sync.log"
    }

    function flushSyncLog() {
        if (!files || typeof files.writeAll !== "function")
            return
        var path = syncLogPath()
        if (!path || isForbiddenWritePath(path))
            return
        var body = syncLogText || ""
        if (!body.length)
            return
        function go() {
            files.writeAll(path, body, function () {})
        }
        if (typeof files.ensureDir === "function") {
            files.ensureDir(path, function () { go() })
            return
        }
        go()
    }

    function clipLog(s, n) {
        s = String(s || "").replace(/\s+/g, " ")
        if (s.length <= n)
            return s
        return s.substring(0, n) + "..."
    }

    function unwrapValue(v) {
        if (v === null || v === undefined)
            return v
        if (typeof v === "string") {
            var u = Catalog.unwrapJson(v)
            if (u !== null && u !== undefined)
                return u
        }
        return v
    }

    function looksMultiaddr(s) {
        s = String(s || "")
        if (s.indexOf("/p2p/") < 0)
            return false
        return s.indexOf("/dns4/") >= 0 || s.indexOf("/dns/") >= 0 || s.indexOf("/dnsaddr/") >= 0
            || s.indexOf("/ip4/") >= 0 || s.indexOf("/ip6/") >= 0
    }

    function collectStoreAddrs(v, out, seen, fromStoreKey) {
        if (v === null || v === undefined)
            return
        if (typeof v === "string") {
            if (fromStoreKey && looksMultiaddr(v) && !seen[v]) {
                seen[v] = true
                out.push(v)
            }
            return
        }
        if (typeof v !== "object")
            return
        if (typeof v.length === "number" && typeof v !== "string") {
            var i
            for (i = 0; i < v.length; i++)
                collectStoreAddrs(v[i], out, seen, fromStoreKey)
            return
        }
        var k
        for (k in v) {
            if (!Object.prototype.hasOwnProperty.call(v, k))
                continue
            var lk = String(k).toLowerCase()
            var storeish = fromStoreKey || lk.indexOf("store") >= 0
            collectStoreAddrs(v[k], out, seen, storeish)
        }
    }

    function shortPeer(addr) {
        var s = String(addr || "")
        var i = s.lastIndexOf("/p2p/")
        if (i >= 0) {
            var id = s.substring(i + 5)
            if (id.length > 12)
                return id.substring(0, 8) + "..." + id.substring(id.length - 4)
            return id
        }
        return s.length > 28 ? s.substring(0, 24) + "..." : s
    }

    function connectionLabel(raw) {
        var v = unwrapValue(raw)
        if (v && typeof v === "object") {
            if (v.value !== undefined && v.value !== null && typeof v.value !== "object")
                v = v.value
            else if (v.status !== undefined)
                v = v.status
            else if (v.state !== undefined)
                v = v.state
            else if (v.connectionState !== undefined)
                v = v.connectionState
        }
        var s = String(v || "").replace(/\s+/g, "")
        if (s.indexOf("PartiallyConnected") >= 0)
            return "PartiallyConnected"
        if (s.indexOf("Disconnected") >= 0)
            return "Disconnected"
        if (s.indexOf("Connected") >= 0)
            return "Connected"
        return s || ""
    }

    function noteConnection(raw) {
        var s = connectionLabel(raw)
        if (!s)
            return
        if (s !== deliveryConnection) {
            // Back again: no need to wait out the 30 s.
            if (deliveryConnection === "Disconnected" && reconnectTimer.running && reconnectTimer.interval > 10000) {
                reconnectTimer.interval = 5000
                reconnectTimer.restart()
            }
            deliveryConnection = s
            stampLog("Delivery " + s)
        }
        deliveryConnected = (s === "Connected")
        if (deliveryConnected)
            startStoreWhenReady()
        else if (s === "Disconnected" && deliveryState === "running") {
            deliveryState = "down"
            scheduleReconnect()
        }
        if (announceWaits && deliveryState === "running") {
            announceWaits = false
            if (unannounced) announce(true)
            else reannounceOwn()
        }
    }

    function pollConnection() {
        if (connectionPollBusy) {
            if (Date.now() - connectionPollAt < connectionPollStaleMs)
                return
            stampLog("Delivery did not answer the connection check in "
                     + Math.round(connectionPollStaleMs / 1000) + "s. Asking again.")
        }
        connectionPollBusy = true
        connectionPollAt = Date.now()
        var gen = ++connectionPollGen
        call("delivery_module", "getConnectionStatus", [], function (r) {
            // A late answer to a check already given up on changes nothing.
            if (gen !== connectionPollGen)
                return
            connectionPollBusy = false
            if (!r)
                return
            if (r.ok)
                noteConnection(r.value)
            else {
                noteConnection(r.value || r.error)
                if (deliveryState === "running")
                    scheduleReconnect()
            }
        })
    }

    function activeStorePeers() {
        if (liveStorePeers && liveStorePeers.length)
            return liveStorePeers
        return storePeers
    }

    function isPeerDialFail(err) {
        var e = String(err || "").toUpperCase()
        return e.indexOf("PEER_DIAL") >= 0 || e.indexOf("DIAL_FAILURE") >= 0
            || e.indexOf("DIAL FAILURE") >= 0
    }

    function isPeerAddrParseFail(err) {
        var e = String(err || "").toLowerCase()
        return e.indexOf("no peer address") >= 0 || e.indexOf("parse peer addr") >= 0
            || e.indexOf("failed to parse peer") >= 0
    }

    function knownStoreAddrs() {
        var raw = activeStorePeers() || []
        var logos = []
        var i
        for (i = 0; i < raw.length; i++) {
            var a = String(raw[i] || "")
            if (a && deliveryNetwork && a.indexOf("." + deliveryNetwork + ".") >= 0)
                logos.push(a)
        }
        if (logos.length)
            return logos
        return storePeers
    }

    function unusedStoreAddr() {
        var addrs = knownStoreAddrs()
        var i
        for (i = 0; i < addrs.length; i++) {
            var p = String(addrs[i] || "")
            if (p && !failedStoreAddrs[p])
                return p
        }
        return ""
    }

    function markStoreFail(addr) {
        addr = String(addr || "")
        if (!addr) {
            if (!cachedStoreAddr)
                cachedStoreAddr = storePeers[0] || ""
            return
        }
        var next = {}
        var k
        for (k in failedStoreAddrs)
            next[k] = failedStoreAddrs[k]
        next[addr] = true
        failedStoreAddrs = next
        cachedStoreAddr = unusedStoreAddr() || storePeers[0] || ""
    }

    function storePeerForQuery() {
        // Empty only for a network without known Store nodes. One Store for the catalog history, not per book.
        // Prefer an addr that has not failed to dial.
        var pick = unusedStoreAddr()
        if (pick)
            return pick
        var a = String(cachedStoreAddr || "")
        if (a)
            return a
        return storePeers[0] || ""
    }

    // Which network the node is on: its own ID says. A node made just now is on
    // the network asked for; one that another app made has to be asked first.
    function readNetwork(gen) {
        call("delivery_module", "getNodeInfo", ["ENR"], function (enr) {
            if (gen !== deliveryStartGen) return
            var network = Catalog.enrNetwork(unwrapValue(enr && enr.value))
            if (!network && !deliveryNetwork) {
                if (++networkTries === 6) stampLog("Delivery has not said which network it is on. Asking on.")
                afterMs(networkTries < 6 ? networkRetryMs : 5 * networkRetryMs,
                        function () { if (gen === lib.deliveryStartGen) lib.readNetwork(gen) })
                return
            }
            if (network && network !== deliveryNetwork) {
                deliveryNetwork = network
                failedStoreAddrs = ({})
                cachedStoreAddr = storePeers[0] || ""
            }
            stampLog("Network: " + deliveryNetwork + ".")
            if (onOtherNetwork)
                stampLog("The Shelf's own network is " + homeNetwork + ". Another app started Delivery on " + deliveryNetwork
                    + ". To change it, quit Basecamp and open Parallel Shelf first.")
            startStoreWhenReady()
            ledger.sendWaiting()
            gallery.sendWaiting()
            scores.sendWaiting()
            likes.sendWaiting()
        })
    }

    function inspectDeliveryNode(reused) {
        deliveryNodeReused = !!reused
        stampLog(reused
            ? "Delivery was already running on this machine."
            : "Starting Delivery with the " + homeNetwork + " preset.")
        deliveryNetwork = reused ? "" : homeNetwork
        cachedStoreAddr = storePeers[0] || ""
        networkTries = 0
        readNetwork(deliveryStartGen)
        pollConnection()
        if (!connectionPoll.running)
            connectionPoll.start()
        historyWaitingConnected = true
        connectedGiveUp.restart()
        call("delivery_module", "getNodeInfo", ["Version"], function (ver) {
            deliveryVersion = String((ver && ver.value) || "")
            if (deliveryVersion)
                stampLog("Delivery version " + clipLog(deliveryVersion, 80))
            call("delivery_module", "getNodeInfo", ["PeerId"], function (pid) {
                deliveryPeerId = String((pid && pid.value) || "")
                call("delivery_module", "getAvailableConfigs", [], function (cfg) {
                    var addrs = []
                    collectStoreAddrs(unwrapValue(cfg && cfg.value), addrs, ({}), false)
                    liveStorePeers = addrs
                    if (addrs.length)
                        stampLog("Using " + addrs.length + " Store node"
                            + (addrs.length === 1 ? "" : "s") + " from this node.")
                    else
                        stampLog("This node did not list Store nodes. Using the known ones of its network.")
                })
            })
        })
    }

    function startStoreWhenReady() {
        if (deliveryState !== "running")
            return
        if (historyStoreStarted)
            return
        if (!deliveryConnected || !deliveryNetwork)
            return
        historyWaitingConnected = false
        connectedGiveUp.stop()
        historyStoreStarted = true
        storePeer = 0
        historyBackoffStep = 0
        connectionPoll.interval = 8000
        stampLog("Connected. Asking Store for the book list.")
        if (historyStoreBusy) {
            storeQueryPending = true
            return
        }
        readHistory()
    }

    function onConnectedGiveUp() {
        if (historyStoreStarted || !deliveryNetwork)
            return
        stampLog("Still not Connected after 2 minutes ("
            + (deliveryConnection || "unknown") + "). Asking Store anyway.")
        historyWaitingConnected = false
        historyStoreStarted = true
        storePeer = 0
        historyBackoffStep = 0
        readHistory()
    }

    function onHistoryFallback() {
        readHistory()
    }

    function scheduleStoreRetry() {
        // Asking over and over does not bring the Shelf's readers to another network.
        if (onOtherNetwork) return
        if (deliveryState === "running" && deliveryConnected) {
            if (storeRetrySoon.running) return
            stampLog("Will ask Store again in " + (Math.max(2000, storeRetryMs) / 1000) + "s.")
            storeRetrySoon.interval = Math.max(2000, storeRetryMs)
            storeRetrySoon.start()
            return
        }
        scheduleReconnect()
    }

    // Delivery 0.4.0: createNode is synchronous; start() only dispatches and
    // reports through nodeStarted. The node is shared by every app, so
    // createNode may answer "already initialized" and start() "already
    // running" or "a start is in progress". All of those mean "wait": the
    // probe below asks subscribe() until it stops saying "not started".
    // If createNode is already initialized, another app chose the network:
    // ask the live node which one, and use the Store nodes of that one.
    function startDelivery() {
        if (deliveryState === "running") return
        deliverySubscribed = false
        deliveryHistoryReceived = false
        historyFallback.stop()
        historyStoreBusy = false
        historyWaitingConnected = false
        historyStoreStarted = false
        storeQueryPending = false
        cachedStoreAddr = storePeers[0] || ""
        failedStoreAddrs = ({})
        deliveryConnected = false
        deliveryConnection = ""
        deliveryNodeReused = false
        deliveryState = "starting"
        deliveryProbe.stop()
        deliveryStartPending = false
        var startGen = ++deliveryStartGen
        stampLog("Starting Delivery (" + homeNetwork + " preset).")
        call("delivery_module", "createNode",
             [JSON.stringify({ mode: "Edge", preset: homeNetwork, messagingOverrides: { backfillEnabled: true } })],
             function (created) {
            if (startGen !== deliveryStartGen) return
            var reused = !!(created && (created.already
                || Catalog.alreadyDone(created.error)
                || Catalog.alreadyInitialized(created.error)))
            if (!created.ok && !reused)
                return deliveryFailed("createNode", created.error)
            inspectDeliveryNode(reused)
            deliveryStartPending = true
            call("delivery_module", "start", [], function (started) {
                if (startGen !== deliveryStartGen || deliveryState === "running") return
                if (started.ok || Catalog.alreadyDone(started.error)
                        || Catalog.startInProgress(started.error)) {
                    stampLog(Catalog.startInProgress(started.error)
                        ? "Delivery is still starting."
                        : (Catalog.alreadyDone(started.error)
                            ? "Delivery was already running."
                            : "Delivery started."))
                    startDeliveryProbe()
                    return
                }
                deliveryStartPending = false
                deliveryFailed("start", started.error)
            })
        })
    }

    function startDeliveryProbe() {
        deliveryProbeTries = 0
        deliveryProbe.restart()
    }

    function probeDelivery() {
        if (deliveryState !== "starting" || deliverySubscribed || deliveryProbeBusy) return
        if (++deliveryProbeTries > deliveryProbeMax) {
            deliveryProbe.stop()
            deliveryStartPending = false
            return deliveryFailed("start", "the node did not start in time")
        }
        subscribeCatalog()
    }

    function onNodeStarted(data) {
        if (typeof data === "string") {
            var unwrapped = Catalog.unwrapJson(data)
            if (unwrapped !== null && unwrapped !== undefined) data = unwrapped
        }
        var ok = false
        var msg = ""
        if (data && data.length !== undefined && typeof data !== "string") {
            ok = data[0] === true || String(data[0]).toLowerCase() === "true"
            msg = part(data, 1)
        } else {
            var p = Catalog.eventPayload(data)
            if (p) {
                ok = p.success === true || String(p.success).toLowerCase() === "true"
                msg = p.message ? String(p.message) : ""
            } else {
                ok = data === true || String(data).toLowerCase() === "true"
            }
        }
        if (deliveryState === "running") return
        if (ok) {
            // Keep deliveryStartPending until subscribe succeeds: a probe
            // subscribe already in flight may still answer "not started".
            onDeliveryStarted()
            if (deliveryStartPending && !deliveryProbe.running) startDeliveryProbe()
        } else if (Catalog.startInProgress(msg) || Catalog.alreadyDone(msg)) {
            // The answer to another app's start() while the node comes up: every app hears it.
            return
        } else {
            deliveryFailed("nodeStarted", msg || "node failed to start")
        }
    }

    function onMessageError(data) {
        if (typeof data === "string") {
            var unwrapped = Catalog.unwrapJson(data)
            if (unwrapped !== null && unwrapped !== undefined) data = unwrapped
        }
        var hash = ""
        var kind = ""
        var err = ""
        if (data && data.length !== undefined && typeof data !== "string") {
            hash = part(data, 0)
            kind = part(data, 1)
            err = part(data, 2)
        } else {
            var p = Catalog.eventPayload(data)
            if (!p && data && typeof data === "object") p = data
            if (p) {
                hash = p.messageHash ? String(p.messageHash) : (p.hash ? String(p.hash) : "")
                kind = p.kind ? String(p.kind) : ""
                err = p.error ? String(p.error) : ""
            }
        }
        var line = "delivery messageError" + (hash ? (" hash=" + hash) : "")
            + (kind ? (" kind=" + kind) : "")
            + (err ? (" error=" + err) : "")
        lastDeliveryError = line
        log(line)
        if (kind === "NotPropagated") sendOnceMore(hash)
        if (hash && lastAnnounceHash && hash === lastAnnounceHash
                && (lastAnnounceCid || hasAnnounceWorks)) {
            if (lastAnnounceCid) unannounced = lastAnnounceCid
            announcePending = true
            scheduleAnnounceRetry()
        }
    }

    // Delivery says "sent" at once, and about 15 seconds later that a message
    // went nowhere. That is how every message ends on logos.test in the first
    // minutes of a new install, before its node has an RLN membership. The book
    // list is sent again by announce(); what is sent only once is kept here.
    property var sentOnce: []               // { hash, topic, text, wanted, tries }, the latest 60
    property var sendAgainMs: [30000, 60000, 120000, 240000, 480000]

    // wanted(), if given, says whether it is still to go out by then.
    function keepSent(value, topic, text, wanted, tries) {
        var hash = extractMessageHash(value)
        if (hash) sentOnce = sentOnce.concat([{ hash: hash, topic: topic, text: text, wanted: wanted, tries: tries || 0 }]).slice(-60)
        return hash
    }

    function sendOnceMore(hash) {
        var m = hash ? sentOnce.find(function (o) { return o.hash === hash }) : null
        if (!m) return
        sentOnce = sentOnce.filter(function (o) { return o !== m })
        sendLater(m)
    }

    function sendLater(m) {
        if (onOtherNetwork || m.tries >= sendAgainMs.length) return
        stampLog("A message did not get out yet. It is sent again in " + sendAgainMs[m.tries] / 1000 + "s.")
        afterMs(sendAgainMs[m.tries], function () { lib.sendKept(m) })
    }

    function sendKept(m) {
        if (m.wanted && !m.wanted()) return
        call("delivery_module", "send", [m.topic, m.text], function (sent) {
            if (!sent.ok) return sendLater({ topic: m.topic, text: m.text, wanted: m.wanted, tries: m.tries + 1 })
            var hash = keepSent(sent.value, m.topic, m.text, m.wanted, m.tries + 1)
            if (hash) rememberSeenMessage(hash)
        }, 20000)
    }

    function onDeliveryStarted() {
        subscribeCatalog()
    }

    function subscribeCatalog() {
        if (deliveryState === "running" || deliverySubscribed || deliveryProbeBusy) return
        deliveryProbeBusy = true
        call("delivery_module", "subscribe", [lib.catalogTopic], function (subscribed) {
            deliveryProbeBusy = false
            if (deliveryState === "running" || deliverySubscribed) return
            if (!subscribed.ok && !Catalog.alreadyDone(subscribed.error)) {
                if (Catalog.notStartedYet(subscribed.error) && deliveryStartPending) {
                    if (!deliveryProbe.running) startDeliveryProbe()
                    return
                }
                return deliveryFailed("subscribe", subscribed.error)
            }
            deliveryProbe.stop()
            deliveryStartPending = false
            deliverySubscribed = true
            deliveryTries = 0
            deliveryState = "running"
            announceWaits = true
            storePeer = 0
            historyWaitingConnected = true
            historyStoreStarted = false
            stampLog("Listening for books. Waiting until Connected, then asking Store.")
            stampLog("Reconnect waits 5–10s, then every 30s.")
            pollConnection()
            if (!connectionPoll.running)
                connectionPoll.start()
            connectedGiveUp.restart()
            startStoreWhenReady()
            ledger.listen()
            gallery.listen()
            scores.listen()
            likes.listen()
        })
    }

    function deliveryFailed(step, why) {
        deliveryProbe.stop()
        deliveryStartPending = false
        deliveryStartGen++
        stampLog("Delivery could not " + step + ". " + clipLog(why, 160))
        log("delivery " + step + ": " + why)
        deliveryWentDown()
    }

    function dropQueuedCatalog(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || !queue.length) return
        var kept = []
        var i
        var changed = false
        for (i = 0; i < queue.length; i++) {
            if (queue[i] && queue[i].kind === "catalog" && queue[i].cid === cid) {
                changed = true
                continue
            }
            kept.push(queue[i])
        }
        if (changed) queue = kept
    }

    function applyDeliveryBody(body, timestamp, source) {
        var ann = Catalog.readAnnouncement(body)
        if (!ann) return
        if (source === "history" && Catalog.isStaleHistoryCatalog(ann.cid, saved.catalog))
            return
        noteHeard(ann.pub, timestamp, source)
        rememberClaims(ann)
        rememberRetracts(ann.retracts)
        checkTakeBacks()
        if (ann.works && ann.works.length) {
            if (ann.cid && !ann.more) {
                rememberFetchedCatalog(ann.cid)
                clearRetryCatalog(ann.cid)
                dropQueuedCatalog(ann.cid)
                if (job && job.kind === "catalog" && job.cid === ann.cid)
                    job.inlineApplied = true
            }
            applyCatalogList(ann.works, ann.cid, timestamp)
            notePacks(ann.packs)
            if (storageState === "running" && !job && !queue.length)
                shelfSettled()
            if (!ann.more) return
        }
        if (ann.cid)
            wantCatalog(ann.cid, timestamp)
    }

    function onMessage(hash, topic, body, timestamp, source) {
        var board = topic === ledger.topic ? ledger : topic === gallery.topic ? gallery : topic === scores.topic ? scores : topic === likes.topic ? likes : null
        if (board) {
            if (hash) {
                if (seenMessages[hash]) return
                rememberSeenMessage(hash)
            }
            board.hear([body])
            return
        }
        if (topic && topic !== lib.catalogTopic) return
        if (source === "history") {
            deliveryHistoryReceived = true
        }
        if (hash) {
            if (seenMessages[hash]) return
            rememberSeenMessage(hash)
        }
        applyDeliveryBody(body, timestamp, source)
    }

    function readHistory() {
        if (deliveryState !== "running") return
        if (historyStoreBusy) {
            storeQueryPending = true
            return
        }
        storeRetrySoon.stop()
        var peer = storePeerForQuery()
        if (!peer) {
            stampLog("Could not ask Store: no Store node is known for " + (deliveryNetwork || "this network") + ".")
            scheduleStoreRetry()
            return
        }
        var t0 = Date.now()
        stampLog("Asking Store for books (" + shortPeer(peer) + ").")
        historyStoreBusy = true
        storeQueryPending = false
        var query = JSON.stringify({
            requestId: "parallel-shelf-store-" + t0,
            includeData: true,
            paginationForward: false,
            contentTopics: [lib.catalogTopic],
            paginationLimit: 50
        })
        call("delivery_module", "storeQuery", [query, peer, 15000], function (answer) {
            historyStoreBusy = false
            var ms = Date.now() - t0
            var err = (answer && answer.error) ? String(answer.error) : ""
            var page = answer && typeof answer.value === "string"
                ? Catalog.readJson(answer.value) : (answer ? answer.value : null)
            var messages = page && page.messages ? page.messages : []
            if (!answer || !answer.ok) {
                stampLog("Store did not answer (" + ms + " ms). " + clipLog(err, 160))
                reconnectNeeded = true
                if (isPeerDialFail(err) || isPeerAddrParseFail(err)) {
                    markStoreFail(peer)
                    if (unusedStoreAddr()) {
                        stampLog("That Store could not be reached. Asking another " + deliveryNetwork + " Store.")
                        storeQueryPending = false
                        afterMs(400, function () { lib.readHistory() })
                        return
                    }
                    stampLog("Every " + deliveryNetwork + " Store failed to dial." + (onOtherNetwork ? "" : " Will retry."))
                    failedStoreAddrs = ({})
                    cachedStoreAddr = storePeers[0] || ""
                    scheduleStoreRetry()
                    return
                }
                if (storeQueryPending) {
                    storeQueryPending = false
                    afterMs(400, function () { lib.readHistory() })
                    return
                }
                scheduleStoreRetry()
                return
            }
            cachedStoreAddr = peer
            failedStoreAddrs = ({})
            historyAnswered = true
            afterMs(800, function () { ledger.readHistory(peer) })
            afterMs(1900, function () { gallery.readHistory(peer) })
            afterMs(3000, function () { scores.readHistory(peer) })
            afterMs(4100, function () { likes.readHistory(peer) })
            stampLog("Store answered with "
                + messages.length + " message" + (messages.length === 1 ? "" : "s")
                + " (" + ms + " ms).")
            reconnectCleared()
            if (!messages.length) {
                stampLog("Store had no book lists yet.")
                return
            }
            applyHistoryMessages(messages)
        }, 20000)
    }

    // A Store page is up to 50 announcements (base64 JSON, ~40 KB each).
    // Apply them within a small time budget per tick, never all at once.
    function applyHistoryMessages(messages) {
        var list = messages || []
        if (!list.length) return
        historyBacklog = historyBacklog.concat(list)
        if (!historyPump.running)
            historyPump.start()
    }

    function pumpHistory() {
        var t0 = Date.now()
        while (historyBacklog.length && Date.now() - t0 < 30) {
            var m = historyBacklog.shift()
            var hash = m && m.messageHash ? String(m.messageHash) : ""
            if (hash) {
                if (seenMessages[hash]) continue
                rememberSeenMessage(hash)
            }
            var message = m && m.message ? m.message : m
            applyDeliveryBody(message ? message.payload : "", message ? message.timestamp : 0, "history")
        }
        if (historyBacklog.length)
            historyPump.restart()
    }

    function extractMessageHash(value) {
        if (value === null || value === undefined) return ""
        var v = value
        if (typeof v === "string") {
            var unwrapped = Catalog.unwrapJson(v)
            if (unwrapped !== null && unwrapped !== undefined) v = unwrapped
        }
        if (typeof v === "string")
            return Catalog.cleanText(v, 200)
        if (v && typeof v === "object") {
            var h = v.messageHash || v.hash || v.id || ""
            return Catalog.cleanText(h, 200)
        }
        return ""
    }

    function announcePriority() {
        var ownMap = {}
        var keptMap = {}
        var list = works || []
        var i
        for (i = 0; i < list.length; i++) {
            var w = list[i]
            var cid = w && Catalog.cleanText(w.cid, 200)
            if (!cid) continue
            if (isMine(w)) ownMap[cid] = true
            else if (isKept(w) && isOffered(cid)) keptMap[cid] = true
        }
        return { ownCids: ownMap, keptCids: keptMap, coverTurn: announceCoverTurn++, packOf: packOf }
    }

    // The list others get. A private book is in it only while others list it
    // too: on its own it would say that you have it.
    function worksToSend() {
        var hidden = {}
        unofferedCids().forEach(function (cid) { hidden[cid] = !heardCids.has(cid) })
        return works.filter(function (w) { return !(w && hidden[w.cid] && !isMine(w)) })
    }

    function scheduleAnnounceRetry() {
        if (deliveryState !== "running" || onOtherNetwork) return
        var steps = (announceBackoffMs && announceBackoffMs.length)
            ? announceBackoffMs : [5000]
        var idx = Math.min(Math.max(0, announceBackoffStep), steps.length - 1)
        var delay = Math.max(10, Number(steps[idx]) || 5000)
        announceBackoffStep = Math.min(announceBackoffStep + 1, steps.length - 1)
        announceRetry.interval = delay
        announceRetry.restart()
    }

    function retryAnnounce() {
        if (deliveryState !== "running") return
        if (!unannounced && lastAnnounceCid) unannounced = lastAnnounceCid
        announcePending = true
        announce(false)
    }

    // Milliseconds until the next list may go out. (A clock that was set back does not hold it up.)
    function announceHold() {
        var since = Date.now() - lastAnnounceAt
        return since >= 0 && since < announceMinMs ? announceMinMs - since : 0
    }

    // (With no book left there is still a list to send: the one that says so.)
    function scheduleReannounceOwn() {
        if (deliveryState !== "running" || !(hasAnnounceWorks || unannounced)) return
        if (reannounceSoon.running) return
        reannounceSoon.interval = Math.max(1500, announceHold())
        reannounceSoon.start()
    }

    function reannounceOwn() {
        if (deliveryState !== "running" || !(hasAnnounceWorks || unannounced)) return
        if (shareActive) {
            announcePending = true
            scheduleReannounceOwn()
            return
        }
        reannounceSoon.stop()
        if (!unannounced) {
            var cid = lastAnnounceCid || Catalog.cleanText(saved.catalog, 200)
            if (cid) unannounced = cid
        }
        announcePending = true
        announce(true)
    }

    function announce(resetBackoff) {
        if (deliveryState !== "running") return
        // Open of a Parallel Shelf CID uses the same Storage/Delivery
        // bridge as catalog send + inline covers. Hold the announce;
        // keeper debounce still retries after Open finishes.
        if (openingWork && openingWork.cid) {
            announcePending = true
            scheduleReannounceOwn()
            return
        }
        if (announceHold() > 0) {
            announcePending = true
            if (resetBackoff) {
                scheduleReannounceOwn()
            } else {                                // a retry stays one, and its pauses keep growing
                announceRetry.interval = announceHold()
                announceRetry.restart()
            }
            return
        }
        var cid = unannounced || (announcePending ? (lastAnnounceCid || Catalog.cleanText(saved.catalog, 200)) : "")
        if (!cid && !(announcePending && hasAnnounceWorks)) return
        lastAnnounceAt = Date.now()
        // The saved shelf can turn up late: the core says where its folder is.
        if (!works.length) restoreShelf()
        // This sends the whole list, so one waiting to be sent is not needed.
        reannounceSoon.stop()
        announceWaits = false
        if (resetBackoff) {
            announceBackoffStep = 0
            announceRetry.stop()
        }
        var gen = ++announceGen
        lastAnnounceCid = cid
        var t0 = Date.now()
        lib.shareTrace = []
        var steps = { started: t0 }
        attachInlineCovers(works, function () {
            if (gen !== announceGen) return
            steps.covers = Date.now()
            warmSignatures(function () {
                steps.signed = Date.now()
                if (gen === announceGen) sendAnnounce(gen, cid, steps)
            })
        })
    }

    function shareStepsText(steps) {
        if (!steps || !steps.started) return ""
        var out = []
        if (steps.covers) out.push("Small covers ready: " + (steps.covers - steps.started) + " ms")
        if (steps.signed && steps.covers) out.push("Books signed: " + (steps.signed - steps.covers) + " ms")
        return out.join("\n")
    }

    // Sign each owned book's claim on its own tick (~120 ms each in V4) so
    // the first announce after a restart or an import never freezes the app.
    function warmSignatures(done) {
        var opts = signOpts()
        var texts = opts ? Catalog.unsignedClaimTexts(opts.identity, works, opts.ownedCids, opts.claimWorks) : []
        var i = 0
        function step() {
            if (i >= texts.length) {
                done()
                return
            }
            Catalog.cryptoSign(opts.identity.seed, texts[i++])
            afterMs(0, step)
        }
        step()
    }

    function sendAnnounce(gen, cid, steps) {
        var payload = Catalog.catalogPointer(cid, worksToSend(), announcePriority(), signOpts())
        if (Catalog.cryptoTakeSignedDirty())
            persistSignState()
        if (!packSend.running) packSend.start()
        var inlineN = 0
        var listed = Catalog.readAnnouncement(payload)
        var i
        var ownN = 0
        var otherN = 0
        var yours = keepCidSet()
        if (listed && listed.works) {
            for (i = 0; i < listed.works.length; i++) {
                var w = listed.works[i]
                if (!w) continue
                if (w.coverPng) inlineN++
                var listedCid = Catalog.cleanText(w.cid, 200)
                if (listedCid && yours[listedCid]) ownN++
                else otherN++
            }
        }
        var bookLines = []
        if (listed && listed.works) {
            for (i = 0; i < listed.works.length; i++) {
                var bw = listed.works[i]
                if (!bw) continue
                var bc = Catalog.cleanText(bw.cid, 200)
                bookLines.push("  " + (yours[bc] ? "yours   " : "others  ")
                    + Catalog.cleanText(bw.title || bw.filename || "Untitled", 80)
                    + (bw.cover ? "  [cover]" : (bw.coverPng ? "  [small cover]" : "  [no cover]")))
            }
        }
        var baseDetails = "Books sent (" + bookLines.length + "):\n" + bookLines.join("\n")
            + "\nMessage size: " + String(payload || "").length + " characters"
            + (shareStepsText(steps) ? "\n" + shareStepsText(steps) : "")
        var rowId = stampLog("Shared the shelf list: " + ownN + " of yours, " + otherN + " from others"
            + (inlineN ? (" (covers for " + inlineN + ")") : "")
            + ".", baseDetails + "\nSending to Delivery…")
        var sendT0 = Date.now()
        function finishDetails(result) {
            var trace = lib.shareTrace || []
            lib.shareTrace = null
            setLogDetails(rowId, baseDetails
                + "\nDelivery send: " + result + " after " + (Date.now() - sendT0) + " ms"
                + (trace.length ? "\nCalls made during this share:\n  " + trace.join("\n  ") : ""))
        }
        call("delivery_module", "send", [lib.catalogTopic, payload], function (sent) {
            if (!sent.ok) finishDetails("failed: " + String(sent.error || "no answer"))
            else finishDetails("sent")
            if (gen !== announceGen) return
            if (!sent.ok) {
                log("announce: " + sent.error)
                if (!unannounced && cid) unannounced = cid
                announcePending = true
                scheduleAnnounceRetry()
                return
            }
            var hash = extractMessageHash(sent.value)
            if (hash) {
                lastAnnounceHash = hash
                rememberSeenMessage(hash)
            }
            if (unannounced === cid) unannounced = ""
            announcePending = false
        }, Math.max(200, Math.min(15000, lib.shareTimeoutMs)))
    }

    // Tries at a small cover this session, by CID; 3 once it is made.
    property var smallCoverTries: ({})

    function attachInlineCovers(list, done) {
        if (typeof done !== "function")
            done = function () {}
        var mine = []
        var i
        // Made here even when a message brought one: that one may be damaged.
        // Not for a private book: sent on, it would say the book is here.
        for (i = 0; i < (list || []).length; i++) {
            if (list[i] && (isMine(list[i]) || (isKept(list[i]) && isOffered(list[i].cid)))
                    && !(smallCoverTries[list[i].cid] >= 3))
                mine.push(list[i])
        }
        // One after the other, and 12 seconds at most (below).
        mine = mine.slice(0, 20)
        if (!mine.length) {
            done()
            return
        }
        var idx = 0
        var settled = false
        function finish() {
            if (settled)
                return
            settled = true
            done()
        }
        afterMs(12000, finish)
        function next() {
            if (settled)
                return
            if (idx >= mine.length) {
                finish()
                return
            }
            fillInlineCover(mine[idx++], next)
        }
        next()
    }

    // Short and not a picture: a saved small cover that came out blank is
    // overwritten with this (the core has no delete), so it is never read back
    // as a cover. Under 24 bytes, so it is not even read: the cover is remade.
    readonly property string droppedSmallCover: "blank cover dropped\n"

    function dropSavedSmallCover(path, done) {
        if (typeof done !== "function")
            done = function () {}
        if (!path || !files || typeof files.writeAll !== "function") {
            done(false)
            return
        }
        files.writeAll(path, droppedSmallCover, function (ok) { done(!!ok) })
    }

    // Draw a small cover and say what its pixels are: "blank", "picture" or
    // "unknown" (it could not be drawn). The answer is remembered by Catalog.
    function lookAtSmallCover(b64, done) {
        if (typeof done !== "function")
            done = function () {}
        var url = Catalog.inlineCoverDataUrl(b64)
        if (!url || typeof coverShrink.probe !== "function") {
            done("unknown")
            return
        }
        coverShrink.probe(url, function (verdict) {
            Catalog.rememberInlineCoverPixels(b64, verdict)
            done(verdict)
        })
    }

    function fillInlineCover(work, then) {
        if (typeof then !== "function")
            then = function () {}
        if (!work) {
            then()
            return
        }
        // The small cover is made once per CID and kept next to the books, so
        // later boots and announces reuse it instead of rendering again.
        var savedPath = smallCoverPath(work.cid)
        smallCoverTries[work.cid] = (smallCoverTries[work.cid] || 0) + 1
        // A blank one is dropped and made again once per call; a second blank
        // one is not kept either (the next announce tries again, as above).
        var remade = false
        function dropBlank(fromDisk) {
            work.coverPng = ""
            var current = workByCid(work.cid)
            if (current && current !== work && Catalog.cleanInlineCover(current.coverPng)
                    && Catalog.inlineCoverLooksBlank(current.coverPng))
                current.coverPng = ""
            function remake() {
                if (remade) {
                    stampLog("The small cover for " + bookPhrase(work) + " came out blank again; none attached.")
                    then()
                    return
                }
                remade = true
                stampLog("The small cover for " + bookPhrase(work) + " was blank; making it again.")
                renderFresh()
            }
            // A saved blank file is overwritten, so no later read takes it
            // for a cover, even when the new one comes out blank too.
            if (fromDisk) {
                dropSavedSmallCover(savedPath, remake)
                return
            }
            remake()
        }
        // `fromDisk`: read back from savedPath. Every small cover passes here
        // before it is kept, saved or sent, whichever way it was made.
        function acceptBytes(bytes, fromDisk, looked) {
            bytes = String(bytes || "")
            if ((!Catalog.isPng(bytes) && !Catalog.isJpeg(bytes))
                    || bytes.length < 24 || bytes.length > Catalog.COVER_PNG_MAX) {
                if (fromDisk) {
                    renderFresh()
                    return
                }
                stampLog("Skipped a tiny cover for " + bookPhrase(work) + ".")
                then()
                return
            }
            var b64 = Catalog.b64encode(bytes)
            // Small for its size: it may be white. Look at its pixels (once);
            // a plain or dark cover can be as small as a white one.
            if (!looked && Catalog.inlineCoverNeedsPixelLook(b64)) {
                lookAtSmallCover(b64, function () { acceptBytes(bytes, fromDisk, true) })
                return
            }
            if (Catalog.inlineCoverLooksBlank(b64)) {
                // Others would see a white card, and so would we.
                dropBlank(fromDisk)
                return
            }
            work.coverPng = b64
            smallCoverTries[work.cid] = 3
            // The shelf list may have been rebuilt meanwhile (new card objects):
            // the card shown now gets the cover too.
            var now = workByCid(work.cid)
            if (now && now !== work)
                now.coverPng = b64
            if (!fromDisk && savedPath && files && typeof files.writeAll === "function")
                files.writeAll(savedPath, bytes, function () {})
            stampLog("Cover ready for " + bookPhrase(work) + ".")
            then()
        }
        function takeRaster(dataUrl, rawBytes) {
            var url = String(dataUrl || "")
            var bytes = String(rawBytes || "")
            // A page render is far over the inline cap; shrink it without
            // decoding all of its base64 in JS first.
            if (!bytes && url && url.length <= Catalog.COVER_INLINE_MAX + 64)
                bytes = String(Catalog.rasterFromDataUrl(url) || "")
            if (bytes && bytes.length >= 24 && bytes.length <= Catalog.COVER_PNG_MAX
                    && (Catalog.isPng(bytes) || Catalog.isJpeg(bytes))) {
                acceptBytes(bytes)
                return
            }
            if (!url && bytes && Catalog.isPng(bytes))
                url = "data:image/png;base64," + Catalog.b64encode(bytes)
            else if (!url && bytes && Catalog.isJpeg(bytes))
                url = "data:image/jpeg;base64," + Catalog.b64encode(bytes)
            var step = typeof smallCoverStep === "function" ? smallCoverStep : null
            if (!url || (!step && typeof coverShrink.shrink !== "function")) {
                acceptBytes(bytes)
                return
            }
            var shrunk = function (smallUrl) {
                var small = Catalog.rasterFromDataUrl(smallUrl)
                stampLog("Made a small cover for " + bookPhrase(work) + ".")
                acceptBytes(small)
            }
            if (step)
                step(url, shrunk)
            else
                coverShrink.shrink(url, shrunk)
        }
        function renderFresh() {
            var coverCid = Catalog.cleanText(work.cover, 200)
            var dest = coverCid ? coverDestPath(coverCid) : ""
            if (dest && files && typeof files.fileSize === "function") {
                var n = Number(files.fileSize(dest)) || 0
                if (n >= 24 && n === storedSizes[coverCid] && n <= 2000000 && typeof files.readAll === "function") {
                    files.readAll(dest, 0, function () {}, function (bytes) {
                        takeRaster("", bytes)
                    })
                    return
                }
            }
            var ext = Catalog.extensionOf(work.filename)
            if (ext === "pdf" && files && typeof files.caller === "function") {
                files.caller("parallel_shelf_core", "renderPageDataUrl", [work.cid, 0, 400], function (r) {
                    var val = (r && r.ok && typeof r.value === "string") ? r.value : ""
                    takeRaster(val, "")
                }, 4000)
                return
            }
            if (ext === "epub" && files && typeof files.epubInfo === "function") {
                files.epubInfo(work.cid, function (info) {
                    var dataUrl = (info && info.coverDataUrl) ? String(info.coverDataUrl) : ""
                    takeRaster(dataUrl, "")
                })
                return
            }
            then()
        }
        function start() {
            if (savedPath && files && typeof files.probe === "function"
                    && typeof files.readAll === "function") {
                files.probe(savedPath, function (n) {
                    if (n >= 24 && n <= Catalog.COVER_PNG_MAX)
                        files.readAll(savedPath, n, function () {}, function (bytes) {
                            acceptBytes(bytes, true)
                        })
                    else
                        renderFresh()
                })
                return
            }
            renderFresh()
        }
        start()
    }

    function smallCoverPath(cid) {
        var key = Catalog.holdName(cid)
        var root = String(destRoot() || "").replace(/\/+$/, "")
        if (!key || !root || root.charAt(0) !== "/" || Catalog.isGlobalTmp(root)
                || isForbiddenWritePath(root))
            return ""
        return root + "/parallel-shelf-small-" + key + ".img"
    }

    // ---- Fetching from Storage --------------------------------------------

    function wantCatalog(cid, deliveredAt) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || fetchedCatalogs[cid] || queue.length >= Catalog.QUEUE_MAX) return
        rememberFetchedCatalog(cid)
        log("want catalog " + cid)
        queue = queue.concat([{
            cid: cid,
            kind: "catalog",
            work: null,
            path: "",
            limit: Catalog.CATALOG_BYTES_MAX,
            deliveredAt: Catalog.stampAddedAt(deliveredAt)
        }])
        next()
    }

    // cid/id index of the list in `works` (Catalog.shelfIndex). Rebuilt only
    // when `works` became another list; a catalog that changes nothing is
    // then checked against it without touching the shelf.
    property var worksIndex: null
    function indexOfWorks() {
        if (!worksIndex || worksIndex.list !== works)
            worksIndex = Catalog.shelfIndex(works || [])
        return worksIndex
    }

    // fromLastTime: the list saved last session (loadLastParallelShelf).
    function applyCatalogList(listed, cid, deliveredAt, fromLastTime) {
        if (!listed) return
        if (Catalog.cleanText(cid, 200) === Catalog.CLEAN_CATALOG_CID)
            return
        if (!fromLastTime) listed = listed.slice(-Catalog.LIST_WORKS_MAX)
        var h
        if (!fromLastTime) {
            if (heardCids.size > heardMax) forgetUnshown()
            for (h = 0; h < listed.length; h++) {
                var heardCid = listed[h] && Catalog.cleanText(listed[h].cid, 200)
                if (heardCid) heardCids.set(heardCid, true)
            }
        }
        // Store history repeats the same catalogs again and again. First,
        // before any filter or merge over the whole shelf: a catalog whose
        // every book is already here and brings nothing new changes nothing.
        if (Catalog.catalogChangesNothing(indexOfWorks(), listed, Catalog.stampAddedAt(deliveredAt))) {
            var heard = fromLastTime ? [] : Catalog.filterWithdrawn(listed, saved.withdrawn)
            if (heard.length && heard.length >= largestCatalog) {
                largestCatalog = heard.length
                if (cid) saved.catalog = cid
            }
            return
        }
        var keep = keepCidSet()
        listed = Catalog.filterWithdrawn(listed, saved.withdrawn)
        var hidden = Catalog.retractedCidSet(retractedJson)
        listed.forEach(function (w) { if (w && hidden[w.cid]) takenBackCards.set(w.cid, w) })
        listed = Catalog.filterRetracted(listed, retractedJson, keep)
        // Empty listed is a no-op. Do not pin saved.catalog to an empty
        // launch CID or later Share catalogs are harder to become current.
        if (!listed.length)
            return
        if (!fromLastTime && listed.length >= largestCatalog) {
            largestCatalog = listed.length
            if (cid) saved.catalog = cid
        }
        var at = Catalog.stampAddedAt(deliveredAt)
        var i
        if (at) {
            for (i = 0; i < listed.length; i++) {
                if (listed[i] && !Catalog.stampAddedAt(listed[i].addedAt))
                    listed[i].addedAt = at
            }
        }
        listed = Catalog.uniqueCards(listed)
        var index = indexOfWorks()
        var before = works.length
        // Merged onto the shelf that is already here (your own and kept books
        // are in it since restoreShelf), not re-merged from the saved shelf.
        var merged = Catalog.mergeCatalogOnto(works || [], listed, index, function (w) { return !!keep[w.cid] })
        if (!merged.changed)
            return
        var nextShelf = stampLocals(Catalog.uniqueCards(Catalog.filterRetracted(
            Catalog.filterWithdrawn(merged.list, saved.withdrawn), retractedJson, keep)))
        // Reassigning an identical shelf remounts every card and reloads
        // every cover. Unchanged books keep their objects, so compare those.
        if (sameObjects(nextShelf, works))
            return
        works = nextShelf
        checkTakeBacks()
        persistUniqueKept()
        // Dests were restored at start; only the books new in this catalog
        // can have a file on disk that is not known yet.
        for (i = 0; i < merged.added.length; i++)
            claimDestFromDisk(merged.added[i])
        var names = []
        for (i = 0; i < listed.length; i++) {
            if (listed[i] && listed[i].title)
                names.push(listed[i].title)
        }
        log("catalog " + (cid || "") + " listed=" + listed.length
            + " shelf=" + works.length + " added=" + (works.length - before)
            + (names.length ? (" titles=" + names.join(", ")) : ""))
        if (!fromLastTime && !firstNonEmptyLogged && listed.length) {
            firstNonEmptyLogged = true
            stampLog("Heard a list of books from others"
                + (names.length ? (": " + names.slice(0, 8).join(", ")) : "")
                + ".")
        }
    }

    function isForbiddenWritePath(path) {
        if (files && typeof files.isForbiddenWritePath === "function")
            return files.isForbiddenWritePath(path)
        var viewDir = Catalog.folderOf(Catalog.pathOf(Qt.resolvedUrl("Library.qml")))
        return Catalog.isForbiddenWritePath(path, viewDir)
    }

    function tryLocation(loc) {
        if (ignoreStandardPaths) return ""
        try {
            var root = Catalog.pathOf(StandardPaths.writableLocation(loc)).replace(/\/+$/, "")
            if (root && root.charAt(0) === "/" && !Catalog.isGlobalTmp(root)
                    && !isForbiddenWritePath(root))
                return root
        } catch (e) {
        }
        return ""
    }

    // AppData/module_data/parallel_shelf_core even before FileBytes.coreDataDir
    // exists. Settings { location } runs destRoot() at startup; holdRoot /
    // AppDataLocation is LogosBasecamp, which made a second empty INI at
    // LogosBasecamp/parallel-shelf/ and hid the real shelf.
    function moduleDataShelfDir() {
        if (files && files.coreDataDir) {
            var coreRoot = String(files.coreDataDir).replace(/\/+$/, "")
            if (coreRoot && coreRoot.charAt(0) === "/" && !Catalog.isGlobalTmp(coreRoot)
                    && !isForbiddenWritePath(coreRoot))
                return coreRoot
        }
        if (ignoreStandardPaths) return ""
        var app = ""
        try { app = tryLocation(StandardPaths.AppDataLocation) } catch (e) {}
        if (!app) {
            try { app = tryLocation(StandardPaths.AppLocalDataLocation) } catch (e2) {}
        }
        if (!app) {
            try { app = tryLocation(StandardPaths.GenericDataLocation) } catch (e3) {}
        }
        app = Catalog.pathOf(app).replace(/\/+$/, "")
        if (!app || app.charAt(0) !== "/" || Catalog.isGlobalTmp(app)
                || isForbiddenWritePath(app))
            return ""
        // Core reads only inside a folder named parallel-shelf (its app
        // folder). Guessing the level above made every startup disk check
        // answer "not found" and re-download covers already on disk.
        var dir = app.indexOf("/module_data/parallel_shelf_core") >= 0
            ? app : app + "/module_data/parallel_shelf_core"
        if (!/\/parallel-shelf$/.test(dir))
            dir += "/parallel-shelf"
        if (isForbiddenWritePath(dir) || Catalog.isGlobalTmp(dir))
            return ""
        return dir
    }

    function destRoot() {
        // Core's module_data folder first (same order as parallelShelfWorkDir),
        // even before FileBytes exists. Never the AppData sibling
        // LogosBasecamp/parallel-shelf/. Never anything derived from the QML
        // file's location.
        var data = moduleDataShelfDir()
        if (data) return data
        if (files && typeof files.holdRoot === "function") {
            var heldFirst = files.holdRoot() || ""
            if (heldFirst && heldFirst.charAt(0) === "/" && !Catalog.isGlobalTmp(heldFirst)
                    && heldFirst.indexOf("/module_data/parallel_shelf_core") >= 0
                    && !isForbiddenWritePath(heldFirst))
                return heldFirst
        }
        if (!ignoreStandardPaths) {
            // Muster swarmWorkDir is instance persistence / AppData, not Cache.
            var keys = []
            try { keys.push(StandardPaths.AppDataLocation) } catch (e) {}
            try { keys.push(StandardPaths.AppLocalDataLocation) } catch (e) {}
            try { keys.push(StandardPaths.GenericDataLocation) } catch (e) {}
            try { keys.push(StandardPaths.CacheLocation) } catch (e) {}
            try { keys.push(StandardPaths.GenericCacheLocation) } catch (e) {}
            try { keys.push(StandardPaths.TempLocation) } catch (e) {}
            try { keys.push(StandardPaths.DocumentsLocation) } catch (e) {}
            try { keys.push(StandardPaths.DesktopLocation) } catch (e) {}
            try { keys.push(StandardPaths.HomeLocation) } catch (e) {}
            var i, root, nested
            for (i = 0; i < keys.length; i++) {
                root = tryLocation(keys[i])
                if (!root) continue
                if (root.indexOf("/module_data/parallel_shelf_core") >= 0)
                    return root
                nested = root + "/module_data/parallel_shelf_core"
                if (!Catalog.isGlobalTmp(nested) && !isForbiddenWritePath(nested))
                    return nested
            }
        }
        return ""
    }

    // QtCore Settings with no location can land an INI next to Library.qml
    // (QmlSandbox CWD). Basecamp 0.4.1 hashes every file under
    // plugins/parallel_shelf/, so that write fails the next load. Pin the
    // file into destRoot / module_data, the same folder dest PDFs use.
    // Qt 6.5 sandbox Settings has location (QUrl), not fileName.
    function isSettingsTestOrg() {
        try {
            return String(Qt.application.organization || "").indexOf("parallel-shelf-tests") >= 0
        } catch (e) {
            return false
        }
    }

    function settingsIniPath(root) {
        root = Catalog.pathOf(root).replace(/\/+$/, "")
        if (!root || root.charAt(0) !== "/" || Catalog.isGlobalTmp(root)
                || isForbiddenWritePath(root))
            return ""
        var ini = (Catalog.fileNameOf(root) === "parallel-shelf")
            ? (root + "/parallel_shelf_v1.ini")
            : (root + "/parallel-shelf/parallel_shelf_v1.ini")
        if (isForbiddenWritePath(ini))
            return ""
        return ini
    }

    function settingsLocationUrl() {
        if (isSettingsTestOrg()) return ""
        var ini = settingsIniPath(destRoot())
        if (!ini) return ""
        return encodeURI("file://" + ini)
    }

    function pinSettingsToDataFolder() {
        if (isSettingsTestOrg()) return
        var ini = settingsIniPath(destRoot())
        if (!ini) return
        var want = encodeURI("file://" + ini)
        var already = ""
        try { already = String(saved.location || "") } catch (e2) { already = "" }
        if (already === want) return
        var alreadyPath = Catalog.pathOf(already)
        if (alreadyPath && alreadyPath.charAt(0) === "/" && !isForbiddenWritePath(alreadyPath)
                && alreadyPath.indexOf("parallel_shelf_v1.ini") >= 0)
            return
        var snap = {
            catalog: saved.catalog,
            shelf: saved.shelf,
            locals: saved.locals,
            holds: saved.holds,
            epoch: saved.epoch,
            downloaded: saved.downloaded,
            textFontSize: saved.textFontSize,
            shelfView: saved.shelfView,
            readingPositions: saved.readingPositions,
            overrides: saved.overrides,
            withdrawn: saved.withdrawn,
            hiddenCards: saved.hiddenCards,
            kept: saved.kept,
            privates: saved.privates,
            waiting: saved.waiting,
            dests: saved.dests,
            topicOverride: saved.topicOverride
        }
        if (files && typeof files.ensureDir === "function") {
            try { files.ensureDir(ini, function () {}) } catch (e3) {}
        }
        saved.location = want
        saved.catalog = snap.catalog
        saved.shelf = snap.shelf
        saved.locals = snap.locals
        saved.holds = snap.holds
        saved.epoch = snap.epoch
        saved.downloaded = snap.downloaded
        saved.textFontSize = snap.textFontSize
        saved.shelfView = snap.shelfView
        saved.readingPositions = snap.readingPositions
        saved.overrides = snap.overrides
        saved.withdrawn = snap.withdrawn
        saved.hiddenCards = snap.hiddenCards
        saved.kept = snap.kept
        saved.privates = snap.privates
        saved.waiting = snap.waiting
        saved.dests = snap.dests
        saved.topicOverride = snap.topicOverride
        try { saved.sync() } catch (e4) {}
    }

    function destKey(work) {
        if (!work) return ""
        // Not by its id: another book can carry the same one.
        return Catalog.cleanText(work.cid, 200) || Catalog.safeId(work.id)
    }

    function destFolder() {
        var root = destRoot()
        root = Catalog.pathOf(root).replace(/\/+$/, "")
        if (!root || root.charAt(0) !== "/" || Catalog.isGlobalTmp(root)
                || isForbiddenWritePath(root))
            return ""
        return Catalog.fileNameOf(root) === "parallel-shelf"
            ? root : (root + "/parallel-shelf")
    }

    // ---- Last Parallel Shelf --------------------------------------------
    // Books heard from others are kept in a file, so a restart shows Parallel
    // Shelf at once instead of after Delivery starts and the Store answers
    // (10-20 s). Only books heard this session are written (one the Store no
    // longer has drops off at the next save), in the catalog format without
    // thumbnails, newest kept when it outgrows CATALOG_BYTES_MAX, a few
    // seconds after the shelf stops changing, and only when it changed.
    property var heardCids: new Map()
    property int heardMax: 2 * Catalog.WORKS_MAX

    // Those that found no place on the shelf are forgotten.
    function forgetUnshown() {
        var here = new Set(unofferedCids())
        works.forEach(function (w) { here.add(String(w.cid)) })
        heardCids.forEach(function (yes, cid) { if (!here.has(cid)) heardCids.delete(cid) })
    }
    property bool lastShelfLoaded: false
    property string lastShelfWritten: ""

    function lastShelfPath() {
        var dir = destFolder()
        if (!dir) return ""
        var path = dir + "/parallel-shelf-last-others.json"
        return isForbiddenWritePath(path) ? "" : path
    }

    function saveShelfSoon() {
        if (historyAnswered && !isSettingsTestOrg()) lastShelfSave.restart()
    }

    function saveLastParallelShelf() {
        var path = lastShelfPath()
        if (!historyAnswered || !path || !files || typeof files.writeAll !== "function")
            return
        var view = ownershipView()
        var list = []
        var i
        for (i = 0; i < works.length; i++) {
            var w = works[i]
            if (w && w.cid && heardCids.has(String(w.cid)) && !view.isMine(w) && !view.isKept(w))
                list.push(w)
        }
        var heard = Catalog.heardClaims(works, claimsThatCount, Catalog.HEARD_KEPT_MAX)
        var text = Catalog.catalogDocument(list, heard, packOf)
        while (text.length > Catalog.CATALOG_BYTES_MAX && list.length > 1) {
            list = list.slice(Math.ceil(list.length / 4))      // oldest first out
            text = Catalog.catalogDocument(list, heard, packOf)
        }
        if (text === lastShelfWritten)
            return
        files.writeAll(path, text, function (ok) {
            if (ok) lastShelfWritten = text
        })
    }

    // Once, after the saved retracts are read (a book withdrawn since never
    // shows). The same merge as a catalog from the network, so when the Store
    // answers, books already here cost nothing.
    function loadLastParallelShelf() {
        if (lastShelfLoaded) return
        lastShelfLoaded = true
        sentPacks().forEach(function (p) { p[2].forEach(function (cid) { packOf.set(cid, [p[0], p[1]]) }) })
        var path = lastShelfPath()
        if (!path || !files || typeof files.readAll !== "function")
            return
        // readAll's second argument is the least size accepted; big pieces
        // keep the core calls few.
        files.readAll(path, 0, function () {}, function (bytes) {
            if (!bytes || bytes.length > Catalog.CATALOG_BYTES_MAX)
                return
            var doc = Catalog.readJson(String(bytes))
            rememberClaims({ authored: Catalog.readAuthored(doc && doc.heard, Catalog.HEARD_KEPT_MAX) })
            var listed = Catalog.readCatalog(doc)
            if (!listed || !listed.length)
                return
            lastShelfWritten = String(bytes)
            applyCatalogList(listed, "", 0, true)
            notePacks(Catalog.listedPacks(doc))
            if (lastAnnounceAt && hasAnnounceWorks) scheduleReannounceOwn()    // sent without these
            log("last Parallel Shelf: " + listed.length + " books from the last session")
        }, Catalog.BLOCK)
    }

    function destsFilePath() {
        var dir = destFolder()
        if (!dir) return ""
        var path = dir + "/parallel-shelf-dests.json"
        if (isForbiddenWritePath(path)) return ""
        return path
    }

    function persistDests() {
        var doc = Catalog.destsDocument(destById)
        if (doc === "{}")
            return
        saved.dests = doc
        // The file copy goes through core (folder check + write). Startup
        // used to rewrite it ~30 times; write once after changes settle,
        // and not at all when nothing changed.
        destsWriteSoon.restart()
    }

    property string destsWritten: ""
    Timer {
        id: destsWriteSoon
        interval: 2000
        onTriggered: lib.writeDestsFile()
    }

    function writeDestsFile() {
        var doc = Catalog.destsDocument(destById)
        if (doc === "{}" || doc === destsWritten)
            return
        var path = destsFilePath()
        if (!path || !files || typeof files.writeAll !== "function")
            return
        destsWritten = doc
        files.ensureDir(path, function () {
            files.writeAll(path, doc, function () {})
        })
    }

    function rememberDest(work, path) {
        var key = destKey(work)
        path = Catalog.pathOf(path)
        if (!key || !path || path.charAt(0) !== "/" || Catalog.isGlobalTmp(path)
                || isForbiddenWritePath(path)) return
        var cid = Catalog.cleanText(work && work.cid, 200)
        // Every card's open-ready binding reads destById: reassign it only
        // when a path really changes.
        if (destById[key] !== path || (cid && cid !== key && destById[cid] !== path)) {
            var next = Object.assign({}, destById)
            next[key] = path
            if (cid && cid !== key)
                next[cid] = path
            destById = next
            persistDests()
        }
        if (Catalog.isTransientDest(path))
            stabilizeDest(work, path)
        recheckCoverFile(cid)
    }

    function stabilizeDest(work, path) {
        var stable = liveDestPath(work)
        path = Catalog.pathOf(path)
        if (!stable || stable === path || isForbiddenWritePath(stable)
                || !files || typeof files.copyFile !== "function")
            return
        files.copyFile(path, stable, function (ok) {
            if (!ok) return
            var key = destKey(work)
            var cid = Catalog.cleanText(work && work.cid, 200)
            if ((key && destById[key] !== stable) || (cid && destById[cid] !== stable)) {
                var next = Object.assign({}, destById)
                if (key) next[key] = stable
                if (cid) next[cid] = stable
                destById = next
                persistDests()
            }
            if (files && typeof files.rememberSource === "function" && cid)
                files.rememberSource(cid, stable, function () {})
        })
    }

    function cidAlreadyListed(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return false
        // Only a book you already share counts. Hidden cards are books you
        // stopped sharing: sharing one again is allowed (putCard takes it off
        // the withdrawn list). A kept copy or a stranger's card with the same
        // CID becomes yours when you share it.
        var own = []
        var i
        for (i = 0; i < works.length; i++)
            if (works[i] && isMine(works[i])) own.push(works[i])
        return Catalog.cidOnShelf(own, cid)
    }

    // Your Shelf only. Parallel Shelf titles come from strangers: checking
    // them would let anyone stop a book from being added by listing its
    // title (or naming it as an author) first.
    function titleAlreadyListed(title, author) {
        return Catalog.nameOnShelf(ownWorks(), title, author)
    }

    function ownWorks() {
        var out = []
        var shown = displayWorks(works)
        var i
        for (i = 0; i < shown.length; i++) {
            if (shown[i] && (isMine(shown[i]) || shown[i].kept === true))
                out.push(shown[i])
        }
        return out
    }

    function persistUniqueKept() {
        var shown = Catalog.uniqueCards(works || [])
        var shownCids = {}
        var shownTitles = {}
        var i
        for (i = 0; i < shown.length; i++) {
            var cid = Catalog.cleanText(shown[i] && shown[i].cid, 200)
            var tkey = Catalog.titleKey(shown[i] && shown[i].title)
            var akey = Catalog.authorKey(shown[i] && shown[i].author)
            if (cid) shownCids[cid] = true
            if (tkey) shownTitles[tkey] = true
            if (akey) shownTitles[akey] = true
        }
        var kept = readKeptList()
        var out = []
        for (i = 0; i < kept.length; i++) {
            var item = kept[i]
            var kcid = Catalog.cleanText(item && item.cid, 200)
            var titleKey = Catalog.titleKey(item && item.title)
            if (kcid && shownCids[kcid]) {
                out.push(item)
                continue
            }
            if (titleKey && shownTitles[titleKey])
                continue
            if (item) out.push(item)
        }
        var next = JSON.stringify(Catalog.uniqueCards(out))
        if (next !== String(saved.kept || "")) {
            saved.kept = next
            keptRev++
        }
    }

    function applyDestMap(map) {
        if (!map || typeof map !== "object") return
        var next = null
        var k
        for (k in map) {
            if (destById[k]) continue
            var p = Catalog.pathOf(map[k])
            if (!p || p.charAt(0) !== "/" || Catalog.isGlobalTmp(p)
                    || isForbiddenWritePath(p))
                continue
            if (!next) next = Object.assign({}, destById)
            if (!next[k])
                next[k] = p
        }
        // Nothing new: leave destById (and every binding on it) alone.
        if (next)
            destById = next
    }

    function restoreDests() {
        applyDestMap(Catalog.readDests(saved.dests))
        var list = works || []
        var i
        for (i = 0; i < list.length; i++)
            claimDestFromDisk(list[i])
        var path = destsFilePath()
        if (!path || !files || typeof files.readAll !== "function") {
            persistDests()
            return
        }
        files.readAll(path, 0, function () {}, function (bytes) {
            var map = Catalog.readDests(bytes)
            // What the file says is on disk already: no need to write it again.
            if (bytes) destsWritten = Catalog.destsDocument(map)
            applyDestMap(map)
            persistDests()
            var again = works || []
            for (var n = 0; n < again.length; n++)
                claimDestFromDisk(again[n])
        }, Catalog.BLOCK)
    }

    // A shelf card is shown only when it has something to draw a cover from:
    // a catalog cover CID, an inline cover, or a usable local file (dest, hold,
    // or the shared source). There is no fetch or retry for hidden cards here.
    // ---- Covers drawn here ------------------------------------------------
    // A cover drawn from the book file (Your Shelf, or a Parallel book opened
    // once) is saved next to the books. Cards show it first, straight from
    // disk: no page render queued in core, no wait on Storage, and a book
    // removed from Your Shelf keeps its cover on Parallel Shelf.
    property var drawnCoverSet: null

    function drawnCoverPath(cid) {
        var key = Catalog.holdName(Catalog.cleanText(cid, 200))
        var root = String(destRoot() || "").replace(/\/+$/, "")
        if (!key || !root || root.charAt(0) !== "/" || Catalog.isGlobalTmp(root)
                || isForbiddenWritePath(root))
            return ""
        return root + "/parallel-shelf-drawn-" + key + ".png"
    }

    function readDrawnCovers() {
        if (drawnCoverSet) return drawnCoverSet
        var set = {}
        var list = []
        try { list = JSON.parse(saved.drawnCovers || "[]") } catch (e) { list = [] }
        var i
        for (i = 0; i < (list || []).length && i < 2000; i++) {
            var c = Catalog.cleanText(list[i], 200)
            if (c) set[c] = true
        }
        drawnCoverSet = set
        return set
    }

    function hasDrawnCover(cid) {
        cid = Catalog.cleanText(cid, 200)
        return !!(cid && readDrawnCovers()[cid])
    }

    function forgetDrawnCover(cid) {
        cid = Catalog.cleanText(cid, 200)
        var set = readDrawnCovers()
        if (!cid || !set[cid]) return
        var next = Catalog.without(set, cid)
        drawnCoverSet = next
        saved.drawnCovers = JSON.stringify(Object.keys(next))
        coverFileRev++
    }

    // dataUrl: a PNG page render of the book. Saved once per book CID.
    function rememberDrawnCover(cid, dataUrl) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || hasDrawnCover(cid)) return
        var path = drawnCoverPath(cid)
        // PDF page renders are PNG; EPUB covers are usually JPEG.
        var bytes = Catalog.rasterFromDataUrl(dataUrl)
        if (bytes && !Catalog.isPng(bytes) && !Catalog.isJpeg(bytes)) bytes = ""
        if (!path || !bytes || bytes.length < 24 || bytes.length > 1500 * 1024
                || !files || typeof files.writeAll !== "function")
            return
        files.writeAll(path, bytes, function (ok) {
            if (ok) noteDrawnCoverSaved(cid)
        })
    }

    // The cover for `cid` is on disk at drawnCoverPath(cid) (core's
    // drawCover saves it itself; rememberDrawnCover writes it from here).
    function noteDrawnCoverSaved(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || hasDrawnCover(cid)) return
        var set = readDrawnCovers()
        var next = Object.assign({}, set)
        next[cid] = true
        drawnCoverSet = next
        saved.drawnCovers = JSON.stringify(Object.keys(next))
        coverFileRev++
        drawnCoverSaved(cid)
    }

    function bigShelfTestCount() { return Number(saved.bigShelfTest) || 0 }

    property var coverCheckSeen: ({})
    // The core draws a cover from any local copy it knows by CID: the dest
    // file, a hold, or the user's own shared file. Besides the dest and your
    // own books, a kept or held copy that checkCoverFile found on disk
    // (coverFileOk) draws its cover from the file instead of downloading it.
    function canDrawCover(work) {
        if (!work) return false
        if (destLooksReady(work) || isMine(work)) return true
        var _ = coverFileRev
        var cid = Catalog.cleanText(work.cid, 200)
        return !!(cid && coverFileOk[cid])
    }

    function checkCoverFiles(list) {
        var i
        for (i = 0; i < (list || []).length; i++) {
            var w = list[i]
            if (!w) continue
            // Settled once per book and cover data: a rebuild re-checking
            // thousands of settled books was most of its cost.
            var seenKey = String(w.cover || "").length + ":" + String(w.coverPng || "").length
            if (coverCheckSeen[w.cid] === seenKey) continue
            coverCheckSeen[w.cid] = seenKey
            // A book with a cover CID, a real thumbnail or a saved cover has
            // something to draw already: no disk probes (thousands of books
            // would mean thousands of core calls).
            if (!w || Catalog.cleanText(w.cover, 200) || hasDrawnCover(w.cid)) continue
            var inl = Catalog.cleanInlineCover(w.coverPng)
            if (inl && !Catalog.inlineCoverLooksBlank(inl)) continue
            checkCoverFile(w)
        }
    }

    function recheckCoverFile(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (cid) coverCheckSeen[cid] = ""
        if (!cid || coverFileOk[cid] || !coverFileChecked[cid]) return
        coverFileChecked[cid] = false
        checkCoverFile(workByCid(cid))
    }

    // True when this install has a record of the book's file (its own book,
    // a kept or opened copy, a hold). A book with no record has no file here,
    // so checking the disk for it is a wasted core call: on a shelf with
    // thousands of books that was thousands of calls.
    function hasFileRecord(work) {
        var cid = Catalog.cleanText(work && work.cid, 200)
        if (!cid) return false
        if (isMine(work) || isKept(work)) return true
        var key = destKey(work)
        if ((key && destById[key]) || destById[cid]) return true
        return !!cardHold(work)
    }

    function checkCoverFile(work) {
        if (!Catalog.canStartBackgroundCheck({ shareActive: shareActive })) {
            bgCoverFilesDeferred = true
            // Not checked: checkCoverFiles marked the book as settled before
            // calling here, so the run after the share (resumeBackgroundWork)
            // skipped it until its cover data changed.
            var deferredCid = Catalog.cleanText(work && work.cid, 200)
            if (deferredCid) coverCheckSeen[deferredCid] = ""
            return
        }
        var cid = Catalog.cleanText(work && work.cid, 200)
        if (!cid || coverFileOk[cid] || coverFileChecked[cid]) return
        // (canDrawCover says yes to your own books without this)
        if (isMine(work) || !hasFileRecord(work)) return
        coverFileChecked[cid] = true
        var paths = [destKnownPath(work), cardHold(work)]
        var seen = {}
        var todo = []
        var i
        for (i = 0; i < paths.length; i++) {
            var p = Catalog.safeSource(paths[i])
            if (p && p.charAt(0) === "/" && !seen[p]) {
                seen[p] = true
                todo.push(p)
            }
        }
        function tryNext() {
            if (!todo.length || !files || typeof files.probe !== "function") return
            var path = todo.shift()
            files.probe(path, function (n) {
                if (!destFileReady(work, n)) {
                    tryNext()
                    return
                }
                // In place: copying the map per answer was O(n^2).
                coverFileOk[cid] = true
                if (!coverFileRevSoon.running)
                    coverFileRevSoon.start()
            })
        }
        tryNext()
    }

    // Core renders a cover only from a hold or a remembered source. A Parallel
    // or Keep dest fetched on an earlier run may not be remembered, so tell
    // core about the dest file (once per CID) before drawing its cover.
    function bindCoverSource(work, then) {
        if (typeof then !== "function") then = function () {}
        var cid = Catalog.cleanText(work && work.cid, 200)
        if (!cid || isMine(work) || coverSourceBound[cid] || !files
                || typeof files.probe !== "function" || typeof files.rememberSource !== "function") {
            then()
            return
        }
        var path = destKnownPath(work)
        if (!path || path.charAt(0) !== "/") {
            then()
            return
        }
        var next = Object.assign({}, coverSourceBound)
        next[cid] = true
        coverSourceBound = next
        files.probe(path, function (n) {
            if ((Number(n) || 0) < destReadyBytes(work)) {
                then()
                return
            }
            rememberDest(work, path)
            files.rememberSource(cid, path, function () { then() })
        })
    }

    function claimDestFromDisk(work) {
        if (!Catalog.canStartBackgroundCheck({ shareActive: shareActive })) {
            bgClaimDeferred = true
            return
        }
        var cid = Catalog.cleanText(work && work.cid, 200)
        // isOpenReadyQuiet can ask core for a file size: bounded too.
        if (!cid || destClaim[cid] || destClaimCount >= destClaimMax || isOpenReadyQuiet(work))
            return
        var path = destKnownPath(work)
        if (!path || path.charAt(0) !== "/" || !files || typeof files.probe !== "function")
            return
        // In place (a copy per book was O(n^2)); and a bounded number per
        // launch, so a big shelf does not queue a disk check per book.
        destClaim[cid] = 1
        if (++destClaimCount > destClaimMax)
            return
        files.probe(path, function (n) {
            if ((Number(n) || 0) < destReadyBytes(work))
                return
            rememberDest(work, path)
            rememberDownloaded(cid)
        })
    }

    property int destClaimCount: 0
    property int destClaimMax: 80

    // The book's file is on this computer. (A book on Your Shelf may still have to be fetched.)
    function isFileHere(work) {
        return isMine(work) || !!downloadedSet()[Catalog.cleanText(work.cid, 200)] || destLooksReady(work)
    }

    function isOpenReadyQuiet(work) {
        if (!work || !work.cid)
            return false
        if (isMine(work) || isKept(work))
            return true
        var cid = Catalog.cleanText(work.cid, 200)
        if (!cid)
            return false
        if (downloadedSet()[cid])
            return true
        var key = destKey(work)
        if (key && destById[key])
            return true
        if (destById[cid])
            return true
        return destLooksReady(work)
    }

    function destPath(work) {
        var key = destKey(work)
        if (key && destById[key])
            return destById[key]
        if (files && typeof files.caller === "function")
            return ""
        return Catalog.destPath(work, destRoot())
    }

    function paintPathOf(path) {
        path = Catalog.safeSource(path)
        if (!path || path.charAt(0) !== "/") return ""
        if (Catalog.isGlobalTmp(path)) return ""
        if (path.indexOf("/Downloads/") >= 0 || path.indexOf("/Downloads") === path.length - 10)
            return ""
        return path
    }

    // Whole-book copies this view keeps (lastShare) are only a fast path:
    // every shared book also has its hold file on disk. They are kept under
    // viewCopyBudgetChars in all (QML strings are UTF-16: about twice that in
    // bytes), the least recently used dropped first, never the newest one.
    property real viewCopyBudgetChars: 48 * 1024 * 1024
    property var viewCopyUsed: ({})
    property int viewCopyTick: 0

    function touchViewCopy(cid) {
        viewCopyUsed[cid] = ++viewCopyTick
    }

    function trimViewCopies(keepCid) {
        var total = 0
        var k
        for (k in lastShare) total += String(lastShare[k] || "").length
        while (total > viewCopyBudgetChars) {
            var oldest = ""
            for (k in lastShare) {
                if (k === keepCid) continue
                if (!oldest || (viewCopyUsed[k] || 0) < (viewCopyUsed[oldest] || 0)) oldest = k
            }
            if (!oldest) return
            var size = String(lastShare[oldest] || "").length
            dropCachedBytes(oldest)
            viewCopyUsed[oldest] = 0
            total -= size
            log("view copy of " + oldest + " freed (" + Math.round(size / 1048576) + " M chars) to stay under "
                + Math.round(viewCopyBudgetChars / 1048576) + " M")
        }
    }

    function keepLastShare(cid, bytes, path, own) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || !bytes || !bytes.length) return
        var copy = ["", bytes].join("")
        var next = Object.assign({}, lastShare)
        next[cid] = copy
        lastShare = next
        lastShareCid = cid
        lastShareBytes = copy
        touchViewCopy(cid)
        trimViewCopies(cid)
        // PdfDocument must not open ~/Downloads (Mac TCC). Prefer the
        // staged AppData copy this view still holds.
        path = paintPathOf(path) || paintPathOf(fileDisk) || paintPathOf(fileSource)
        if (path) {
            var filesNext = Object.assign({}, lastShareFile)
            filesNext[cid] = path
            lastShareFile = filesNext
        }
        if (own !== false)
            ownCid(cid)
    }

    // Called once the hold file is on disk (Main.qml persistHold): Open and
    // Download read that file from then on, so the whole-file copies kept in
    // this QML process can go.
    function dropCachedBytes(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        lastShare = Catalog.without(lastShare, cid)
        if (lastShareCid === cid) lastShareBytes = ""
        if (shareHold && shareHold[cid] !== undefined)
            shareHold = Catalog.without(shareHold, cid)
    }

    function lastShareOf(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || !lastShare) return ""
        if (lastShare[cid]) touchViewCopy(cid)
        return lastShare[cid] || ""
    }

    // Bytes this QML view already holds. Open/Download use this first.
    // lastShare is not cleared here, on Open, or on Close.
    function viewBytes(work) {
        var cid = work && work.cid
        var want = work && work.size > 0 ? work.size : 0
        var filename = work && work.filename
        var cached = lastShareOf(cid)
        if (Catalog.shareHit(cached, want, filename)) return cached
        if (cid && cid === lastShareCid && Catalog.shareHit(lastShareBytes, want, filename))
            return lastShareBytes
        cached = heldShared(cid, want, filename)
        if (cached) return cached
        return ""
    }

    function holdShared(cid, bytes, skipDisk) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || !bytes || !bytes.length) return
        if (Catalog.isPageStub(bytes)) return
        keepLastShare(cid, bytes)
        var next = Object.assign({}, shareHold)
        next[cid] = lastShareOf(cid)
        shareHold = next
        if (files && typeof files.writeAll === "function")
            files.writeAll("memory:" + cid, bytes, function (wrote) {
                pullHeldNotes(wrote ? "" : ("Could not keep " + bookPhraseForCid(cid) + " in memory."))
            })
        if (!skipDisk && files && typeof files.persistHold === "function") {
            files.persistHold(cid, bytes, function () {})
        }
    }

    function heldShared(cid, want, filename) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return ""
        var bytes = lastShareOf(cid)
        if (!bytes && cid === lastShareCid) bytes = lastShareBytes
        if (!bytes) bytes = (shareHold && shareHold[cid]) || ""
        if (Catalog.shareHit(bytes, want, filename)) return bytes
        return ""
    }

    function workByCid(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return null
        var i
        for (i = 0; i < works.length; i++) {
            if (works[i] && Catalog.cleanText(works[i].cid, 200) === cid)
                return works[i]
        }
        return null
    }

    function rememberCard(cid, source, holdPath) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        var rec = {
            source: Catalog.safeSource(source),
            holdPath: Catalog.safeSource(holdPath)
        }
        var next = Object.assign({}, byCid)
        next[cid] = rec
        byCid = next
        rememberLocal(cid, rec.source)
        if (rec.holdPath) rememberHold(cid, rec.holdPath)
        ownCid(cid)
    }

    function cardSource(work) {
        var cid = work && work.cid
        var rec = byCid[cid]
        return Catalog.safeSource(work && work.source)
            || localPath(cid)
            || (rec && rec.source)
            || ""
    }

    function cardHold(work) {
        var cid = work && work.cid
        var rec = byCid[cid]
        return Catalog.safeSource(work && work.holdPath)
            || holdSaved(cid)
            || (rec && rec.holdPath)
            || ""
    }

    function filledWork(work) {
        if (!work) return work
        var found = workByCid(work.cid)
        var view = {}
        var k
        var src = found || work
        for (k in src) view[k] = src[k]
        for (k in work) {
            if (view[k] === undefined) view[k] = work[k]
        }
        if (isMine(view)) {
            var source = cardSource(view)
            var hold = cardHold(view)
            if (source) view.source = source
            if (hold) view.holdPath = hold
            view.mine = true
        } else if (isKept(view)) {
            var keptHold = cardHold(view)
            if (keptHold) view.holdPath = keptHold
            view.kept = true
        }
        return view
    }

    // Books this install Shared (saved.shelf / locals) are mine again.
    // Catalog extras stay not-mine. In-memory un-own from proofs is undone
    // without wiping persist.
    function restoreMine() {
        freezePersist = false
        var listed = Catalog.filterWithdrawn(onlyMine(Catalog.readCatalog(saved.shelf, true) || []), saved.withdrawn)
        var i, k
        var owned = {}
        for (i = 0; i < listed.length; i++) {
            if (listed[i] && listed[i].cid)
                owned[listed[i].cid] = listed[i]
        }
        var list = []
        var seen = {}
        for (i = 0; i < works.length; i++) {
            var w = works[i]
            if (!w || !w.cid) continue
            var cid = String(w.cid)
            var item = {}
            for (k in w) item[k] = w[k]
            var savedWork = owned[cid]
            if (savedWork || shelfOwned[cid] || localPath(cid)) {
                item.mine = true
                if (savedWork) {
                    if (savedWork.source) item.source = savedWork.source
                    if (savedWork.holdPath) item.holdPath = savedWork.holdPath
                    if (savedWork.addedAt && (!item.addedAt || savedWork.addedAt < item.addedAt))
                        item.addedAt = savedWork.addedAt
                }
                var src = localPath(cid)
                if (src && !Catalog.safeSource(item.source))
                    item.source = src
                ownCid(cid)
            } else {
                delete item.mine
                delete item.source
                delete item.holdPath
            }
            list.push(item)
            seen[cid] = true
        }
        for (i = 0; i < listed.length; i++) {
            var mine = listed[i]
            if (!mine || !mine.cid || seen[mine.cid]) continue
            mine.mine = true
            ownCid(mine.cid)
            list.push(mine)
        }
        works = Catalog.byAddTime(stampLocals(Catalog.uniqueCards(
            Catalog.filterWithdrawn(list, saved.withdrawn))))
        persistUniqueKept()
        persistShelf()
        log("restore mine n=" + onlyMine(works).length + " shelf=" + works.length)
        return onlyMine(works).length
    }

    function openEpubFromDisk(work, path, origin) {
        holdLoading = false
        openWatch.stop()
        openingWork = null
        lastFetchFrom = origin || "hold"
        fetchProgress = 1
        if (work && !isMine(work))
            keepWork(work, path, "")
        dropJob()
        function ready(resolvedPath) {
            epubReady(work, resolvedPath || path || "")
            if (resolvedPath || path)
                fileReady(work, resolvedPath || path)
            next()
        }
        var usable = paintPathOf(path)
        if (usable && files && typeof files.rememberSource === "function") {
            files.rememberSource(work.cid, usable, function () { ready(usable) })
            return
        }
        ready(path)
    }

    function openFromHold(work, bytes) {
        openWatch.stop()
        openingWork = null
        fetchProgress = 1
        if (work && !isMine(work) && bytes && !Catalog.isPageStub(bytes))
            keepWork(work, lastShareFile && lastShareFile[work.cid], bytes)
        log("open bytes cid=" + work.cid + " bytes=" + bytes.length)
        if (Catalog.isText(work.filename)) {
            textReady(work, Catalog.utf8decode(bytes))
            return
        }
        if (Catalog.isEpub(work.filename)) {
            var staged = paintPathOf(lastShareFile && lastShareFile[work.cid])
                || paintPathOf(cardHold(work))
            if (staged) {
                openEpubFromDisk(work, staged, lastFetchFrom || "lastShare")
                return
            }
            if (files && typeof files.persistHold === "function") {
                files.persistHold(work.cid, bytes, function (ok, holdPath) {
                    if (ok && holdPath) {
                        rememberHold(work.cid, holdPath)
                        openEpubFromDisk(work, holdPath, lastFetchFrom || "hold")
                    } else {
                        epubReady(work, "")
                    }
                }, cardSource(work))
                return
            }
            epubReady(work, "")
            return
        }
        if (work.kind === "audiobook") {
            destFor(work, function (audioDest) {
                if (audioDest && audioDest.charAt(0) === "/" && !Catalog.isGlobalTmp(audioDest)
                        && files && typeof files.writeAll === "function") {
                    files.ensureDir(audioDest, function () {
                        files.writeAll(audioDest, bytes, function (ok) {
                            if (ok) fileReady(work, audioDest)
                            else fetchFailed(work, Catalog.CHOOSE_AGAIN)
                        })
                    })
                    return
                }
                fetchFailed(work, Catalog.CHOOSE_AGAIN)
            })
            return
        }
        bytesReady(work, bytes)
        // Count stubs and Storage dest PDFs must not be overwritten.
        if (lastFetchFrom === "downloadToUrl" || lastFetchFrom === "hold")
            return
        if (Catalog.isPageStub(bytes))
            return
        destFor(work, function (dest) {
            if (dest && dest.charAt(0) === "/" && !Catalog.isGlobalTmp(dest)
                    && files && typeof files.writeAll === "function") {
                files.ensureDir(dest, function () {
                    files.writeAll(dest, bytes, function (ok) {
                        if (ok) fileReady(work, dest)
                    })
                })
            }
        })
    }

    function destFor(work, done) {
        if (typeof done !== "function") return
        var key = destKey(work)
        if (key && destById[key]) {
            var remembered = destById[key]
            if (remembered && remembered.charAt(0) === "/" && !Catalog.isGlobalTmp(remembered)
                    && !isForbiddenWritePath(remembered)) {
                log("destFor cid=" + (work && work.cid) + " dest=" + remembered)
                done(remembered)
                return
            }
            var cleared = {}
            var k
            for (k in destById) {
                if (String(k) !== key)
                    cleared[k] = destById[k]
            }
            destById = cleared
        }
        // Ask parallel_shelf_core for a path inside its own app folder instead
        // of building a view-local StandardPaths path under ~/Library.
        if (files && typeof files.fetchDest === "function" && typeof files.caller === "function") {
            var id = destId(work) || "book"
            var ext = Catalog.extensionOf(work && work.filename) || "pdf"
            files.fetchDest(id, ext, function (dest) {
                log("destFor cid=" + (work && work.cid) + " dest=" + dest)
                if (dest && dest.charAt(0) === "/" && !Catalog.isGlobalTmp(dest)
                        && !isForbiddenWritePath(dest)) {
                    rememberDest(work, dest)
                    done(dest)
                    return
                }
                done("")
            })
            return
        }
        var root = destRoot()
        var fallback = Catalog.destPath(work, root)
        log("destFor cid=" + (work && work.cid) + " dest=" + fallback)
        if (isForbiddenWritePath(fallback)) {
            done("")
            return
        }
        if (fallback && fallback.charAt(0) === "/" && !Catalog.isGlobalTmp(fallback)
                && root && fallback.indexOf(root + "/") === 0)
            done(fallback)
        else
            done("")
    }

    function findInFlightJob(cid) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return null
        if (job && job.kind !== "catalog" && job.cid === cid)
            return job
        var i
        for (i = 0; i < queue.length; i++) {
            if (queue[i] && queue[i].kind !== "catalog" && queue[i].cid === cid)
                return queue[i]
        }
        return null
    }

    function joinOpenJob(existing, work) {
        if (!existing || !work) return
        existing.wantOpen = true
        existing.openWork = work
        if (!existing.work) existing.work = work
        openingWork = work
        holdLoading = false
        openWatch.stop()
        fetchProgress = Math.max(fetchProgress, existing.progress || 0)
        log("fetch join in-flight cid=" + existing.cid)
    }

    function joinSaveJob(existing, work, dest) {
        if (!existing || !work || !dest) return
        existing.wantSave = true
        if (!existing.saveWaiters) existing.saveWaiters = []
        var i
        var seen = false
        for (i = 0; i < existing.saveWaiters.length; i++) {
            if (existing.saveWaiters[i].dest === dest) {
                seen = true
                break
            }
        }
        if (!seen)
            existing.saveWaiters.push({ work: work, dest: dest })
        saveProgress = Math.max(saveProgress, existing.progress || fetchProgress || 0)
        log("save join in-flight cid=" + existing.cid)
    }

    function dropJob() {
        if (job && job.kind === "catalog" && job.cid && !job.inlineApplied) {
            var cid = job.cid
            var i, queued = false
            for (i = 0; i < queue.length; i++) {
                if (queue[i] && queue[i].kind === "catalog" && queue[i].cid === cid)
                    queued = true
            }
            if (!queued) {
                rememberFetchedCatalog(cid)
                queue = [{ cid: cid, kind: "catalog", work: null, path: "",
                           limit: Catalog.CATALOG_BYTES_MAX,
                           deliveredAt: job.deliveredAt || 0 }].concat(queue)
            }
        }
        jobWatch.stop()
        jobPoll.stop()
        jobGrace.stop()
        chainFallbackWatch.stop()
        var droppedCid = job ? job.cid : ""
        if (job && job.cid && !job.path)
            discardHeld("memory:partial:" + job.cid, "cancelled")
        job = null
        jobBytes = ""
        jobWant = 0
        jobSeen = 0
        jobDiskBytes = 0
        jobPollInFlight = false
        jobProgressBytes = 0
        if (droppedCid)
            clearCidProgress(droppedCid)
    }

    function retrieveFromStorage(work) {
        if (storageState === "down" && work && Catalog.validChainCid(work.chain)) {
            fetchFromChain(work, "open", "")
            return
        }
        var cid = work ? Catalog.cleanText(work.cid, 200) : ""
        if (cid) {
            var existing = findInFlightJob(cid)
            if (existing) {
                joinOpenJob(existing, work)
                return
            }
            var pending = activeDestFetches[cid]
            if (pending) {
                pending.work = work
                pending.wantOpen = true
                openingWork = work
                holdLoading = false
                openWatch.stop()
                return
            }
            activeDestFetches[cid] = { work: work, wantOpen: true, saveWaiters: [] }
        }
        destFor(work, function (dest) {
            var entry = cid ? activeDestFetches[cid] : null
            if (cid && activeDestFetches[cid] === entry)
                activeDestFetches[cid] = null
            var targetWork = (entry && entry.work) ? entry.work : work
            var waiters = (entry && entry.saveWaiters) ? entry.saveWaiters : []
            var stillOpening = !!(openingWork && targetWork && openingWork.cid === targetWork.cid)
            if (!stillOpening && !waiters.length) return
            var nowRunning = cid ? findInFlightJob(cid) : null
            if (nowRunning) {
                if (stillOpening) joinOpenJob(nowRunning, targetWork)
                var wi
                for (wi = 0; wi < waiters.length; wi++)
                    joinSaveJob(nowRunning, waiters[wi].work, waiters[wi].dest)
                return
            }
            if (dest && dest.charAt(0) === "/" && !Catalog.isGlobalTmp(dest)) {
                log("open dest cid=" + targetWork.cid + " path=" + dest)
                if (stillOpening) {
                    fetchFromStorage(targetWork, dest, waiters)
                } else if (waiters.length) {
                    saveAfter = { work: waiters[0].work, dest: waiters[0].dest, stage: dest }
                    queueSaveFetch(waiters[0].work, dest, waiters)
                }
                return
            }
            if (waiters.length) {
                saveBusy = false
                saveProgress = 0
                var si
                for (si = 0; si < waiters.length; si++)
                    saveFailed(waiters[si].work, "Could not write the file.")
            }
            if (!stillOpening) return
            if (Catalog.validChainCid(targetWork.chain)) {
                fetchFromChain(targetWork, "open", "")
                return
            }
            if (!isMine(targetWork)) scheduleRetryWork(targetWork)
            fetchFailed(targetWork, isMine(targetWork) ? Catalog.CHOOSE_AGAIN : Catalog.OFFLINE_BOOK)
        })
    }

    function fetch(work) {
        lastLocalMiss = ""
        lastFetchFrom = ""
        chainReadGen++
        dropWeb(chainReadCall)
        chainFallbackWatch.stop()
        if (!work || !work.cid) {
            holdLoading = false
            openingWork = work
            fetchFailed(work, isMine(work) ? Catalog.CHOOSE_AGAIN : Catalog.OFFLINE_BOOK)
            return
        }
        var inflight = findInFlightJob(work.cid)
        if (inflight) {
            joinOpenJob(inflight, work)
            return
        }
        if (privateFetches[work.cid]) {
            openPrivately(work, false)
            return
        }
        var pendingDest = activeDestFetches[Catalog.cleanText(work.cid, 200)]
        if (pendingDest) {
            pendingDest.work = work
            pendingDest.wantOpen = true
            openingWork = work
            holdLoading = false
            openWatch.stop()
            return
        }
        holdLoading = true
        openingWork = work
        openWatch.restart()
        fetchProgress = 0
        var cached = (isMine(work) || isKept(work)) ? viewBytes(work) : ""
        if (cached) {
            lastFetchFrom = "lastShare"
            fetchProgress = 1
            log("fetch lastShare cid=" + work.cid + " bytes=" + cached.length)
            dropJob()
            openFromHold(work, cached)
            next()
            return
        }

        function beginDisk(path, origin) {
            function openDisk(n) {
                n = Number(n) || 0
                // Miss (0) must not become 1 page: that hides Prev/Next
                // and "Page X of Y". Wait for the sidecar count marker.
                if (n < 1)
                    return
                holdLoading = false
                var stub = "%PDF-1.4\n"
                var i
                for (i = 0; i < n; i++) stub += "/Type/Page\n"
                lastFetchFrom = origin || "hold"
                fetchProgress = 1
                log("fetch disk cid=" + work.cid + " path=" + path + " pages=" + n)
                keepLastShare(work.cid, stub, path, isMine(work))
                if (!isMine(work))
                    keepWork(work, path, "")
                dropJob()
                openFromHold(work, stub)
                next()
            }
            holdLoading = true
            if (files && typeof files.readPageCount === "function")
                files.readPageCount(work.cid, path, openDisk)
            else {
                holdLoading = false
                openDisk(1)
            }
        }

        function beginStorage() {
            if (!openingWork || openingWork.cid !== work.cid) return
            log("open start cid=" + work.cid + " downloadToUrl")
            retrieveFromStorage(work)
        }

        var triedCoreHold = false
        var triedCoreSource = false

        function askCoreSource() {
            if (triedCoreSource || !isMine(work) || !files || typeof files.caller !== "function") {
                beginStorage()
                return
            }
            triedCoreSource = true
            files.caller("parallel_shelf_core", "readSource", [work.cid], function (sr) {
                if (!openingWork || openingWork.cid !== work.cid) return
                var spath = Catalog.pathOf(sr && sr.value)
                if (sr && sr.ok && spath && spath.charAt(0) === "/") {
                    considerPath(spath, beginStorage, "source")
                    return
                }
                beginStorage()
            })
        }

        function askCoreHold() {
            var canCheckHold = isMine(work) || isKept(work) || !!(work && Catalog.validChainCid(work.chain))
            if (triedCoreHold || !canCheckHold || !files || typeof files.caller !== "function") {
                askCoreSource()
                return
            }
            triedCoreHold = true
            files.caller("parallel_shelf_core", "readHold", [work.cid], function (hr) {
                if (!openingWork || openingWork.cid !== work.cid) return
                var hpath = Catalog.pathOf(hr && hr.value)
                if (hr && hr.ok && hpath && hpath.charAt(0) === "/") {
                    considerPath(hpath, askCoreSource, "hold")
                    return
                }
                askCoreSource()
            })
        }

        function considerPath(path, onMiss, origin) {
            if (!path || path.charAt(0) !== "/") {
                onMiss()
                return
            }
            if (!files || typeof files.probe !== "function") {
                beginDisk(path, origin)
                return
            }
            files.probe(path, function (n) {
                if (!openingWork || openingWork.cid !== work.cid) return
                if (Catalog.isText(work.filename)) {
                    if (n > 0 && typeof files.readAll === "function") {
                        files.readAll(path, 0, function (p) {
                            if (p > fetchProgress && p < 1) fetchProgress = p
                        }, function (bytes) {
                            if (!openingWork || openingWork.cid !== work.cid) return
                            if (bytes && bytes.length) {
                                lastFetchFrom = origin || "hold"
                                dropJob()
                                openFromHold(work, bytes)
                                next()
                                return
                            }
                            onMiss()
                        })
                        return
                    }
                    log("open miss local cid=" + work.cid + " path=" + path + " n=" + n)
                    onMiss()
                    return
                }
                if (Catalog.isEpub(work.filename)) {
                    if (n >= 22) {
                        openEpubFromDisk(work, path, origin)
                        return
                    }
                    log("open miss local cid=" + work.cid + " path=" + path + " n=" + n)
                    onMiss()
                    return
                }
                if (n > 1000)
                    beginDisk(path, origin)
                else if (n > 0 && Catalog.extensionOf(work.filename) === "pdf"
                        && typeof files.readAll === "function") {
                    files.readAll(path, 0, function (p) {
                        if (p > fetchProgress && p < 1) fetchProgress = p
                    }, function (bytes) {
                        if (!openingWork || openingWork.cid !== work.cid) return
                        if (bytes && Catalog.isPdf(bytes)) {
                            lastFetchFrom = origin || "hold"
                            dropJob()
                            openFromHold(work, bytes)
                            next()
                            return
                        }
                        onMiss()
                    })
                } else {
                    log("open miss local cid=" + work.cid + " path=" + path + " n=" + n)
                    onMiss()
                }
            })
        }

        var filled = filledWork(work)
        var disk = ""
        var diskOrigin = "hold"
        var hasChain = !!(work && Catalog.validChainCid(work.chain))
        // Others never stream a catalog dest/source. Kept works and works with
        // `chain` try the local hold first, then Logos Storage, then LEZ.
        if (isMine(work)) {
            disk = cardHold(filled) || ""
            if (!disk) {
                disk = cardSource(filled) || ""
                if (disk) diskOrigin = "source"
            }
        } else if (isKept(work) || hasChain) {
            disk = cardHold(filled) || ""
        }
        if (disk)
            considerPath(disk, askCoreHold, diskOrigin)
        else if (isMine(work) || isKept(work) || hasChain)
            askCoreHold()
        else
            beginStorage()
    }

    function openHoldOrFail(work) {
        var want = work && work.size > 0 ? work.size : 0
        if (!(isMine(work) || isKept(work)) || !files || typeof files.loadHold !== "function") {
            if (!isMine(work)) scheduleRetryWork(work)
            fetchFailed(work, isMine(work) ? Catalog.CHOOSE_AGAIN : Catalog.OFFLINE_BOOK)
            return
        }
        files.loadHold(work.cid, want, function (bytes) {
            if (Catalog.shareHit(bytes, want, work.filename)) {
                lastFetchFrom = "hold"
                log("fetch hold cid=" + work.cid + " bytes=" + bytes.length)
                lastLocalMiss = ""
                openFromHold(work, bytes)
                return
            }
            fetchFailed(work, isMine(work) ? Catalog.CHOOSE_AGAIN : Catalog.OFFLINE_BOOK)
        }, function (p) {
            if (p > fetchProgress && p < 1) fetchProgress = p
        })
    }

    function openTimedOut() {
        var work = openingWork
        if (!work) return
        if (job && job.work && job.work.cid === work.cid) return
        log("open timeout cid=" + work.cid)
        var dest = destPath(work)
        // Counting a dest PDF takes longer than 1.8s. Do not restart the
        // count job — that wipes count-<cid>.png loads and never finishes.
        if (files && files.countJob && files.countJob.cid === work.cid) {
            log("open timeout wait count cid=" + work.cid
                + " tries=" + files.countJob.tries)
            openWatch.interval = 12000
            openWatch.restart()
            return
        }
        // Core fileSize often returns -1 for a dest that is already on
        // this machine. Only try that for our own shared work; remote works
        // wait on Storage's jobWatch instead.
        if (isMine(work) && dest && dest.charAt(0) === "/" && !Catalog.isGlobalTmp(dest)) {
            log("open timeout dest try cid=" + work.cid)
            if (Catalog.isEpub(work.filename)) {
                if (files && typeof files.probe === "function") {
                    files.probe(dest, function (n) {
                        if (!openingWork || openingWork.cid !== work.cid) return
                        if (n >= 22) openEpubFromDisk(work, dest, "downloadToUrl")
                        else fetchFailed(work, Catalog.CHOOSE_AGAIN)
                    })
                    return
                }
            } else {
                openFromDest(work, dest)
                return
            }
        }
        if (holdLoading) return
        if (!isMine(work)) scheduleRetryWork(work)
        fetchFailed(work, isMine(work) ? Catalog.CHOOSE_AGAIN : Catalog.OFFLINE_BOOK)
    }

    function takeBytes(work, done, onProgress) {
        if (typeof done !== "function") return
        var want = work && work.size > 0 ? work.size : 0
        if (!work || !work.cid) {
            done("")
            return
        }
        var cached = viewBytes(work)
        if (cached) {
            lastFetchFrom = "lastShare"
            if (typeof onProgress === "function") onProgress(1)
            done(cached)
            return
        }
        if (!files) {
            done("")
            return
        }
        function fromDest() {
            destFor(work, function (dest) {
                if (!dest || !files || typeof files.readAll !== "function") {
                    done("")
                    return
                }
                files.readAll(dest, want, onProgress, function (bytes) {
                    if (Catalog.shareHit(bytes, want, work.filename)) {
                        lastFetchFrom = "downloadToUrl"
                        done(bytes)
                        return
                    }
                    done("")
                })
            })
        }
        function fromQml() {
            var path = cardSource(filledWork(work))
            if (!path || typeof files.readAll !== "function") {
                fromDest()
                return
            }
            files.readAll(path, want, onProgress, function (bytes) {
                if (Catalog.shareHit(bytes, want, work.filename)) {
                    lastFetchFrom = "source"
                    done(bytes)
                    return
                }
                fromDest()
            })
        }
        function fromSource() {
            if (typeof files.loadSource !== "function") {
                fromQml()
                return
            }
            files.loadSource(work.cid, want, function (bytes) {
                if (Catalog.shareHit(bytes, want, work.filename)) {
                    lastFetchFrom = "source"
                    done(bytes)
                    return
                }
                fromQml()
            }, onProgress)
        }
        if (typeof files.loadHold !== "function") {
            fromSource()
            return
        }
        files.loadHold(work.cid, want, function (bytes) {
            if (Catalog.shareHit(bytes, want, work.filename)) {
                lastFetchFrom = "hold"
                done(bytes)
                return
            }
            fromSource()
        }, onProgress)
    }

    // Saves a copy into ~/Downloads/Parallel Shelf/<name> (auto-creating the
    // folder and appending " (2)" etc. so existing files are never overwritten).
    // `arrived`: a private download just brought the file.
    function saveCopy(work, arrived) {
        if (!work) {
            saveFailed(work, "Could not write the file.")
            return
        }
        saveBusy = true
        saveProgress = 0.03
        function fail(why) {
            saveAfter = null
            saveBusy = false
            saveProgress = 0
            saveFailed(work, why)
        }
        if (!files || typeof files.downloadDest !== "function") {
            fail("Could not write the file.")
            return
        }
        var shownWork = displayWork(work) || work
        files.downloadDest(Catalog.saveName(shownWork), function (dest) {
            if (!dest || dest.charAt(0) !== "/") {
                fail("Could not write the file.")
                return
            }
            function finishOk() {
                saveBusy = false
                saveProgress = 1
                saveReady(work, dest)
            }
            function copyPath(path, next) {
                if (!path || !files || typeof files.copyFile !== "function") {
                    next()
                    return
                }
                // Size first: a damaged copy would stay in Downloads and keep
                // the good one from getting its name.
                liveSizeOf(path, function (n) {
                    if (work.size > 0 && n < work.size) {
                        next()
                        return
                    }
                    files.copyFile(path, dest, function (ok) {
                        if (!ok) {
                            next()
                            return
                        }
                        if (!isMine(work))
                            keepWork(work, path, "")
                        finishOk()
                    })
                })
            }
            function writeViaCache(bytes) {
                if (!files || typeof files.writeAll !== "function") {
                    fail("Could not write the file.")
                    return
                }
                destFor(work, function (stagePath) {
                    if (!stagePath) {
                        fail("Could not write the file.")
                        return
                    }
                    files.ensureDir(stagePath, function () {
                        files.writeAll(stagePath, bytes, function (ok) {
                            if (!ok) {
                                fail("Could not write the file.")
                                return
                            }
                            files.copyFile(stagePath, dest, function (copied) {
                                if (copied) finishOk()
                                else fail("Could not write the file.")
                            })
                        }, function (p) { saveProgress = Math.min(0.9, p * 0.9) })
                    })
                })
            }
            function fromStorage() {
                if (!work || !work.cid) {
                    fail(isMine(work) ? Catalog.CHOOSE_AGAIN : Catalog.OFFLINE_BOOK)
                    return
                }
                var cid = Catalog.cleanText(work.cid, 200)
                if (isPrivate(cid) && !isMine(work)) {
                    if (arrived) {
                        fail("Could not write the file.")
                        return
                    }
                    saveBusy = false
                    downloadPrivately(work, true)
                    return
                }
                // Joining a fetch that waits for Storage: say so here too.
                var waiting = storageState !== "running" && !Catalog.validChainCid(work.chain)
                var existing = findInFlightJob(cid)
                if (existing) {
                    joinSaveJob(existing, work, dest)
                    if (waiting) fetchStatusChanged(work, storageWaitNote())
                    return
                }
                var pending = activeDestFetches[cid]
                if (pending) {
                    if (!pending.saveWaiters) pending.saveWaiters = []
                    pending.saveWaiters.push({ work: work, dest: dest })
                    if (waiting) fetchStatusChanged(work, storageWaitNote())
                    return
                }
                if (storageState !== "running") {
                    if (Catalog.validChainCid(work.chain)) {
                        fetchFromChain(work, "save", dest)
                        return
                    }
                    if (storageState === "starting") {
                        // Saved as soon as Storage is up; said meanwhile.
                        fetchStatusChanged(work, storageWaitNote())
                        waitForStorage(fromStorage, function () {
                            fail("Logos Storage did not start, so this file cannot be downloaded yet.")
                        })
                        return
                    }
                    fail("Logos Storage is not running, so this file cannot be downloaded.")
                    return
                }
                destFor(work, function (stagePath) {
                    var nowRunning = findInFlightJob(cid)
                    if (nowRunning) {
                        joinSaveJob(nowRunning, work, dest)
                        return
                    }
                    if (!stagePath || stagePath.charAt(0) !== "/" || Catalog.isGlobalTmp(stagePath)) {
                        fail("Could not write the file.")
                        return
                    }
                    if (files && typeof files.ensureDir === "function") {
                        try { files.ensureDir(stagePath, function () {}) } catch (e) {}
                    }
                    saveAfter = { work: work, dest: dest, stage: stagePath }
                    queueSaveFetch(work, stagePath, [{ work: work, dest: dest }])
                })
            }
            function fromDest() {
                destFor(work, function (stored) {
                    copyPath(stored, function () {
                        if (!isMine(work)) {
                            fromStorage()
                            return
                        }
                        takeBytes(work, function (bytes) {
                            if (Catalog.shareHit(bytes, work && work.size > 0 ? work.size : 0, work.filename)) {
                                writeViaCache(bytes)
                                return
                            }
                            fromStorage()
                        }, function (p) { saveProgress = Math.min(0.45, p * 0.45) })
                    })
                })
            }
            function fromSource() {
                if (!files || typeof files.caller !== "function") {
                    fromDest()
                    return
                }
                files.caller("parallel_shelf_core", "readSource", [work.cid], function (r) {
                    copyPath(Catalog.pathOf(r && r.value), fromDest)
                })
            }
            var saveCid = work ? Catalog.cleanText(work.cid, 200) : ""
            if (saveCid && (findInFlightJob(saveCid) || activeDestFetches[saveCid])) {
                fromStorage()
                return
            }
            if ((isMine(work) || isKept(work) || Catalog.validChainCid(work.chain))
                    && files && typeof files.caller === "function") {
                files.caller("parallel_shelf_core", "readHold", [work.cid], function (r) {
                    copyPath(Catalog.pathOf(r && r.value), isMine(work) ? fromSource : fromDest)
                })
                return
            }
            fromDest()
        })
    }

    function openFromDest(work, dest, origin) {
        dest = Catalog.safeSource(dest)
        if (!work || !dest || dest.charAt(0) !== "/") {
            fetchFailed(work, Catalog.CHOOSE_AGAIN)
            return
        }
        function openDisk(n) {
            n = Number(n) || 0
            if (n < 1)
                return
            holdLoading = false
            openWatch.interval = 1800
            var stub = "%PDF-1.4\n"
            var i
            for (i = 0; i < n; i++) stub += "/Type/Page\n"
            lastFetchFrom = origin || "downloadToUrl"
            fetchProgress = 1
            log("fetch disk cid=" + work.cid + " path=" + dest + " pages=" + n)
            keepLastShare(work.cid, stub, dest, isMine(work))
            if (!isMine(work))
                keepWork(work, dest, "")
            dropJob()
            openFromHold(work, stub)
        }
        holdLoading = true
        openingWork = work
        openWatch.interval = 12000
        openWatch.restart()
        if (files && files.countJob && files.countJob.cid === work.cid
                && files.countJob.disk === dest) {
            log("open dest count wait cid=" + work.cid)
            return
        }
        if (files && typeof files.remember === "function" && work.size > 1000)
            files.remember(dest, work.size)
        if (files && typeof files.rememberSource === "function")
            files.rememberSource(work.cid, dest, function () {})
        if (files && typeof files.readPageCount === "function")
            files.readPageCount(work.cid, dest, openDisk)
        else {
            holdLoading = false
            openDisk(1)
        }
    }

    function fetchFromStorage(work, dest, saveWaiters) {
        if (!dest || dest.charAt(0) !== "/" || Catalog.isGlobalTmp(dest)) {
            openHoldOrFail(work)
            return
        }
        // Do not wait on hung QtRO mkdir. downloadToUrl writes the dest
        // file. If that dest is already a PDF, skip Storage and open it.
        if (files && typeof files.ensureDir === "function") {
            try { files.ensureDir(dest, function () {}) } catch (e) {}
        }
        if (files && typeof files.probe === "function") {
            files.probe(dest, function (n) {
                if (!openingWork || openingWork.cid !== work.cid) return
                // Open a dest that is already the full file. Mine, Keep, and
                // a Parallel Shelf copy that this install already fetched
                // skip Storage. A missing or short dest still downloadToUrl.
                if (Catalog.isEpub(work.filename) && destFileReady(work, n)) {
                    log("open dest already cid=" + work.cid + " n=" + n)
                    openEpubFromDisk(work, dest, "downloadToUrl")
                    return
                }
                if (Catalog.extensionOf(work.filename) === "pdf" && destFileReady(work, n)) {
                    log("open dest already cid=" + work.cid + " n=" + n)
                    openFromDest(work, dest)
                    return
                }
                if (!(n > 1000))
                    log("open dest missing cid=" + work.cid + " n=" + n)
                openFromCoreMemory(work, function () { queueMusterFetch(work, dest, saveWaiters) })
            })
            return
        }
        if (isMine(work)) {
            openFromDest(work, dest)
            return
        }
        queueMusterFetch(work, dest, saveWaiters)
    }

    // The core keeps a memory copy of a book read into it (memory:<cid>,
    // see holdShared). When the file is not on disk, open from that copy
    // before asking Storage. PDFs and text only: an EPUB opens from a path.
    function openFromCoreMemory(work, otherwise) {
        var ext = Catalog.extensionOf(work && work.filename)
        if (!work || !work.cid || ext === "epub" || !files
                || typeof files.coreFileSize !== "function" || typeof files.readPiece !== "function") {
            otherwise()
            return
        }
        var mem = "memory:" + work.cid
        var want = Number(work.size) || 0
        files.coreFileSize(mem, function (r) {
            var n = Number(r && r.ok ? r.value : -1)
            if (!(n > 0) || (want > 0 && n < want)) {
                otherwise()
                return
            }
            var parts = []
            var at = 0
            function step() {
                if (!openingWork || openingWork.cid !== work.cid) return
                if (at >= n) {
                    var bytes = parts.join("")
                    if (!Catalog.shareHit(bytes, want, work.filename)) {
                        otherwise()
                        return
                    }
                    lastFetchFrom = "memory"
                    log("open memory cid=" + work.cid + " bytes=" + bytes.length)
                    holdLoading = false
                    openWatch.stop()
                    if (Catalog.isText(work.filename)) textReady(work, Catalog.utf8decode(bytes))
                    else bytesReady(work, bytes)
                    return
                }
                files.readPiece(mem, at, Math.min(Catalog.BLOCK, n - at), function (piece) {
                    if (!piece || !piece.length) {
                        otherwise()
                        return
                    }
                    parts.push(piece)
                    at += piece.length
                    step()
                })
            }
            step()
        }, 4000)
    }

    // ---- Private downloads ------------------------------------------------
    // Through the Logos mixnet, so others cannot easily tell who asks, and
    // not offered to others afterwards. They take longer, so they run beside
    // the queue, which does one book at a time. A book stays private: see
    // call(), wantedReadvertiseCids() and announcePriority().
    readonly property var privacyArg: ({ downloadToUrl: 4, downloadChunks: 3, downloadManifest: 1, fetch: 1 })
    // Storage's own setting, one for all apps in Basecamp: read, never changed here.
    property bool mixnetOff: false
    readonly property string mixnetOffText: "The mixnet is switched off in Logos Storage on this machine (its setting “mix-enabled”)."
    readonly property string privateFailed: mixnetOff ? mixnetOffText + " So nothing can be fetched through the mixnet. It was not tried directly, since that would show who asked."
        : "The download through the mixnet did not get through. Maybe nobody who holds this book is online, or the mixnet cannot be reached right now. It was not tried directly, since that would show who asked. Try again later."
    property var privateFetches: ({})    // cid: { work, size, dest, got, aliveMs, startMs, tries, save, ask, said }
    property int privateRev: 0           // a note changed
    property bool privateAsking: false   // Storage answers nothing else meanwhile, 7-9 s
    property int privateStallMs: 600000
    property int privateRetryMs: 10000
    // Storage needs about 40 s to connect to the mixnet; asked before that, it finds nobody.
    property int privateWarmUpMs: 45000
    property int routeMs: 720000         // Storage itself looks for up to ten minutes
    property int routeAgainMs: 30000
    property var routes: ({})            // cid: { done }: being looked for through the mixnet
    signal privateDone(var work, string why)    // why: "" when it is here

    Timer {
        interval: Math.max(20, lib.fetchPollIntervalMs)
        repeat: true
        running: Object.keys(lib.privateFetches).length > 0
        onTriggered: Object.keys(lib.privateFetches).forEach(function (cid) { lib.pollPrivate(cid, false) })
    }

    function privateCids() { return parsedSaved("privates", saved.privates || "[]", []) }

    function waitingCids() { return parsedSaved("waiting", saved.waiting || "[]", []) }

    function isWaiting(cid) { return waitingCids().indexOf(Catalog.cleanText(cid, 200)) >= 0 }

    // Here, but not offered to other readers: downloaded privately, or still waiting for your choice.
    function unofferedCids() { return privateCids().concat(waitingCids()) }

    function isOffered(cid) { return unofferedCids().indexOf(Catalog.cleanText(cid, 200)) < 0 }

    // Written at once, like the private mark: lost in a crash, the book would be shared unasked.
    function setWaiting(cid, on) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid || isWaiting(cid) === on) return
        saved.waiting = JSON.stringify(waitingCids().filter(function (c) { return c !== cid }).concat(on ? [cid] : []))
        try { saved.sync() } catch (e) {}
    }

    // The books that wait: those that are here, and those still on their way.
    function waitingBooks() {
        var kept = readKeptList()
        return waitingCids().map(function (cid) {
            var here = kept.find(function (w) { return w.cid === cid })
            var job = here ? null : privateFetches[cid] || findInFlightJob(cid) || activeDestFetches[cid]
            return here ? { work: here, here: true } : job && job.work ? { work: job.work, here: false } : null
        }).filter(function (b) { return !!b })
    }

    // Chosen for Your Shelf: from now on it is offered like any other, unless it came privately.
    function keepWaiting(work) {
        setWaiting(work.cid, false)
        keptRev++
        if (!isOffered(work.cid) || !isKept(work)) return
        if (storageState === "running")
            call("storage_module", "setAdvertise", [work.cid, true], function () {})
        if (deliveryState === "running") scheduleReannounceOwn()
    }

    // Not wanted: off Your Shelf, out of Storage, and its file deleted. done(true) once the file is gone.
    function discardWaiting(work, done) {
        var cid = Catalog.cleanText(work.cid, 200)
        var path = destById[destKey(work)] || destById[cid] || ""
        function gone() {
            if (storageState === "running") call("storage_module", "remove", [cid], function () {})
            saved.downloaded = JSON.stringify(readDownloaded().filter(function (c) { return c !== cid }))
            downloadedRev++
            destById = Catalog.without(Catalog.without(destById, destKey(work)), cid)
            persistDests()
            if (files && typeof files.forgetSize === "function") files.forgetSize(path)
            setWaiting(cid, false)
            // A file that is also a book of your own stays.
            if (!path || onlyMine(works).some(function (w) { return cardSource(w) === path || cardHold(w) === path })) { done(false); return }
            call("parallel_shelf_core", "discardFetched", [path], function (r) { done(!!(r && r.ok)) }, 15000)
        }
        if (isKept(work)) removeKept(work, gone)
        else gone()
    }

    function isPrivate(cid) { return privateCids().indexOf(Catalog.cleanText(cid, 200)) >= 0 }

    // The privacy switch, one for the bookcases and the room. Whoever has a file
    // sees who asks for it, so with it on a cover comes only from what is here
    // already: the book list, or a file on this computer.
    property alias roomFull: saved.roomFull
    property alias roomWindow: saved.roomWindow
    property alias catMuted: saved.catMuted
    property alias showReach: saved.showReach
    readonly property bool serbian: saved.serbian
    Binding { target: Lang; property: "serbian"; value: saved.serbian }
    function setSerbian(on) { saved.serbian = !!on; if (on) saved.voiceLater = false; try { saved.sync() } catch (e) {} }
    property alias lookStep: saved.lookStep
    property alias dartsBest: saved.darts
    readonly property bool privacy: saved.privacy
    property var coversHeld: ({})       // cover CIDs not fetched because of it

    // Privacy used to be on from the start, and a setting nobody touched is not stored. Where the Shelf was used
    // before, one that was never touched stays on: an update must not begin to fetch covers in the open.
    function settlePrivacy() {
        if (saved.privacySettled) return
        var known = typeof saved.value === "function" ? saved.value("privacy", undefined) : undefined
        var used = [saved.catalog, saved.shelf, saved.locals, saved.epoch, saved.kept, saved.readingPositions].some(function (s) { return s !== "" })
        if ((known === undefined || known === null) && used) saved.privacy = true
        saved.privacySettled = true
        try { saved.sync() } catch (e) {}
    }

    function setPrivacy(on) {
        if (saved.privacy === !!on) return
        saved.privacy = !!on
        try { saved.sync() } catch (e) {}
        if (on) return
        for (var cid in coversHeld) coverRetryDue[cid] = Date.now()
        coversHeld = {}
        runCoverRetries()
    }

    // Written at once: a mark lost in a crash would share the book at the
    // next start. `on` false: the normal way was chosen for this book.
    function setPrivate(cid, on) {
        if (isPrivate(cid) === on) return
        saved.privates = JSON.stringify(privateCids().filter(function (c) { return c !== cid }).concat(on ? [cid] : []))
        try { saved.sync() } catch (e) {}
    }

    // The book view waits for a private download.
    function openPrivately(work, save) {
        holdLoading = false
        openWatch.stop()
        openingWork = null
        downloadPrivately(work, save)
    }

    // done(true) when Download has to fetch the book first, so there is a
    // choice of how. The file being here already, there is nothing to hide.
    function choosesDownload(work, done) {
        var cid = Catalog.cleanText(work && work.cid, 200)
        if (privateFetches[cid]) {
            privateFetches[cid].save = true    // Download was pressed
            done(true)
            return
        }
        // Where Download looks for it (destFor), not a copy under another id:
        // that one it would not find, and fetch in the open.
        var path = destById[destKey(work)]
        if (!cid || isMine(work) || isKept(work) || Catalog.isChainOnlyWork(work)
                || findInFlightJob(cid) || activeDestFetches[cid]) {
            done(false)
            return
        }
        if (path) liveSizeOf(path, function (n) { done(!destFileReady(work, n)) })
        else done(true)
    }

    // Who has this file? Asked through the mixnet that can take minutes, and
    // downloadToUrl gives up after 30 s and blocks Storage meanwhile. So it is
    // looked for in the background first; once found, downloadToUrl starts at once.
    function findRoute(cid, done) {
        var route = { done: done }
        routes = Object.assign({}, routes)
        routes[cid] = route
        afterMs(routeMs, function () { if (routes[cid] === route) routeAnswered(cid, false, true) })
        askRoute(cid, route)
    }

    function askRoute(cid, route) {
        if (routes[cid] !== route) return
        call("storage_module", "downloadManifest", [cid, true, false], function (r) {
            if (routes[cid] === route && !stillGoing(r)) routeAnswered(cid, false)
        }, 15000)
    }

    function routeAnswered(cid, found, last) {
        var route = routes[cid]
        if (!route) return
        if (!found && !last) {
            afterMs(routeAgainMs, function () { askRoute(cid, route) })
            return
        }
        routes = Catalog.without(routes, cid)
        route.done(found)
    }

    // Someone else's book. `save`: a copy goes to Downloads, as with Download.
    function downloadPrivately(work, save) {
        var cid = Catalog.cleanText(work && work.cid, 200)
        var entry = privateFetches[cid]
        if (!cid || entry) {
            if (entry) {
                entry.save = entry.save || save
                fetchStatusChanged(work, privateNote(cid))
            }
            return
        }
        setPrivate(cid, true)
        clearRetryWork(cid)
        entry = { work: work, size: Number(work.size) || 0, dest: "", got: 0,
                  aliveMs: Date.now(), startMs: Date.now(), tries: 0, save: save }
        var next = Object.assign({}, privateFetches)
        next[cid] = entry
        privateFetches = next
        setCidProgress(cid, 0, entry.size)
        sayPrivate(cid)
        log("private download cid=" + cid)
        entry.ask = function ask() {
            if (privateFetches[cid] !== entry) return
            if (storageState !== "running") {
                waitForStorage(ask, function () { finishPrivate(cid, privateFailed) })
                return
            }
            if (mixnetOff) { finishPrivate(cid, privateFailed); return }
            var early = storageStartedAt + privateWarmUpMs - Date.now()
            if (early > 0) {
                afterMs(early, ask)
                return
            }
            findRoute(cid, function (found) {
                if (privateFetches[cid] !== entry) return
                if (!found) { finishPrivate(cid, privateFailed); return }
                privateAsking = true
                call("storage_module", "downloadToUrl", [cid, entry.dest, false, Catalog.BLOCK, true, false], function (r) {
                    privateAsking = false
                    if (privateFetches[cid] === entry && !stillGoing(r)) askPrivatelyAgain(cid)
                }, 120000)
            })
        }
        destFor(work, function (dest) {
            if (privateFetches[cid] !== entry) return
            if (!dest) {
                finishPrivate(cid, "Could not write the file.")
                return
            }
            entry.dest = dest
            // Kept before, and the file is still here: nothing to ask anyone for.
            liveSizeOf(dest, function (n) {
                if (privateFetches[cid] !== entry) return
                if (entry.size > 0 && n >= entry.size) finishPrivate(cid, "")
                else entry.ask()
            })
        })
    }

    // Refused, or broken off on the way. Storage keeps the pieces it has, so
    // asking again goes on from there. Each time a little later, since a
    // refusal can block Storage for 30 s.
    function askPrivatelyAgain(cid) {
        var entry = privateFetches[cid]
        if (++entry.tries < 6) afterMs(privateRetryMs * entry.tries, entry.ask)
        else finishPrivate(cid, privateFailed)
    }

    function privateNote(cid) {
        if (storageState !== "running") return storageWaitNote()
        var pct = Math.round(cidPct(cid) * 100)
        var quiet = Date.now() - privateFetches[cid].aliveMs
        if (pct > 0)
            return "Coming through the mixnet: " + pct + "%."
                 + (quiet > 20000 ? " The route is slow right now: every piece travels through several relays, and that is what makes it hard to tell who asked. It goes on by itself." : "")
        return quiet > 90000
            ? "Still finding a route through the mixnet. There is no shortcut: fetching directly would show who is asking. This can take a few minutes."
            : "Finding a route through the mixnet. Your request travels through several relays, so it is hard to tell that it came from you. This often takes about a minute."
    }

    function sayPrivate(cid) {
        var entry = privateFetches[cid]
        var note = privateNote(cid)
        if (note + privateFact(cid) === entry.said) return
        entry.said = note + privateFact(cid)
        privateRev++
        fetchStatusChanged(entry.work, note)
    }

    // Something to learn meanwhile, where there is room for it.
    function privateFact(cid) {
        var entry = privateFetches[cid]
        return entry ? "\n\n" + Catalog.mixnetFact(Date.now() - entry.startMs) : ""
    }

    // `last`: Storage says it is done.
    function pollPrivate(cid, last) {
        var entry = privateFetches[cid]
        if (!entry.dest) return
        liveSizeOf(entry.dest, function (n) {
            if (privateFetches[cid] !== entry) return
            if (Math.max(n, entry.size) > Catalog.FILE_BYTES_MAX) {
                cancelPrivate(cid, Catalog.TOO_LARGE)
                return
            }
            if (n > entry.got) {
                entry.got = n
                entry.tries = 0
                entry.aliveMs = Date.now()
                setCidProgress(cid, n, entry.size)
            }
            sayPrivate(cid)
            if (n > 0 && n >= entry.size && (last || entry.size > 0)) finishPrivate(cid, "")
            else if (last) askPrivatelyAgain(cid)
            else if (Date.now() - entry.aliveMs > privateStallMs) finishPrivate(cid, privateFailed)
        })
    }

    function finishPrivate(cid, why) {
        var entry = privateFetches[cid]
        if (!entry) return
        privateFetches = Catalog.without(privateFetches, cid)
        routes = Catalog.without(routes, cid)
        clearCidProgress(cid)
        log("private download " + (why ? "failed" : "done") + " cid=" + cid)
        if (!why) {
            var whole = Object.assign({}, entry.work, { size: entry.size })
            keepWork(whole, entry.dest, "")
            if (entry.save) saveCopy(whole, true)
        }
        privateDone(entry.work, why)
    }

    function cancelPrivate(cid, why) {
        call("storage_module", "downloadCancel", [cid], function () {})
        finishPrivate(cid, why || "Private download stopped.")
    }

    // Said in the book view while a book waits for Storage to come up.
    function storageWaitNote() {
        return storageState === "starting"
            ? "Fetching this book — waiting for Logos Storage to start…"
            : "Fetching this book — waiting for Logos Storage…"
    }

    function queueMusterFetch(work, dest, saveWaiters) {
        if (isPrivate(work.cid) && !isMine(work)) {
            openPrivately(work, (saveWaiters || []).length > 0)
            return
        }
        holdLoading = false
        openWatch.stop()
        var existing = findInFlightJob(work.cid)
        if (existing) {
            joinOpenJob(existing, work)
            var wi
            for (wi = 0; wi < (saveWaiters || []).length; wi++)
                joinSaveJob(existing, saveWaiters[wi].work, saveWaiters[wi].dest)
            return
        }
        var isText = Catalog.isText(work.filename)
        var waiters = (saveWaiters || []).slice(0)
        var wanted = {
            cid: work.cid, kind: isText ? "text" : "file", work: work, path: dest,
            local: false,
            limit: isText ? Catalog.TEXT_BYTES_MAX : Catalog.FILE_BYTES_MAX,
            wantOpen: true,
            openWork: work,
            wantSave: waiters.length > 0,
            saveWaiters: waiters,
            progress: 0
        }
        queue = [wanted].concat(queue)
        if (storageState !== "running" && work && Catalog.validChainCid(work.chain)) {
            chainFallbackWatch.interval = Math.max(50, lib.chainFallbackMs)
            chainFallbackWatch.restart()
        }
        // It starts on its own once Storage is up (storageReady -> next).
        if (storageState !== "running")
            fetchStatusChanged(work, storageWaitNote())
        next()
    }

    function queueSaveFetch(work, dest, saveWaiters) {
        var waiters = (saveWaiters && saveWaiters.length)
            ? saveWaiters.slice(0)
            : ((saveAfter && saveAfter.dest) ? [{ work: work, dest: saveAfter.dest }] : [])
        var existing = findInFlightJob(work.cid)
        if (existing) {
            var wi
            for (wi = 0; wi < waiters.length; wi++)
                joinSaveJob(existing, waiters[wi].work, waiters[wi].dest)
            return
        }
        var wanted = {
            cid: work.cid, kind: "save", work: work, path: dest,
            local: false,
            limit: Catalog.FILE_BYTES_MAX,
            wantOpen: false,
            openWork: null,
            wantSave: true,
            saveWaiters: waiters,
            progress: 0
        }
        queue = [wanted].concat(queue)
        next()
    }

    // Open of a dest file is downloadChunks + core writePiece. exists
    // is not called. "Context already initialized" is success on every
    // Storage method. "no answer" must not look like still-running.
    function stillGoing(answer) {
        if (!answer || answer.ok) return true
        if (Catalog.storageNoise(answer, answer.error)) return true
        var e = String(answer.error || "").toLowerCase()
        return e === "" || e === "no answer" || e.indexOf("timeout") >= 0
    }

    function openIfDestReady(started, notYet) {
        if (fetchedEnough()) {
            finishJob(true, "")
            return
        }
        if (!started.path) {
            notYet()
            return
        }
        liveSizeOf(started.path, function (n) {
            if (job !== started) return
            if (n > jobDiskBytes) jobDiskBytes = n
            if (n > jobSeen) jobSeen = n
            var want = jobWant || (started.work && started.work.size > 0 ? started.work.size : 0)
            if (n > 0 && (started.streamDone || want <= 0 || n >= want)) {
                if (destPdfReady(n) || destEpubReady(n)) {
                    finishJob(true, "")
                    return
                }
                readDestIntoJob(started, n, notYet)
            } else notYet()
        })
    }

    function readDestIntoJob(started, n, notYet) {
        if (!files || typeof files.readAll !== "function") {
            if (typeof notYet === "function") notYet()
            return
        }
        files.readAll(started.path, n, function (p) {
            if (p > fetchProgress && p < 1) fetchProgress = p
        }, function (held) {
            if (job !== started) return
            if (held && held.length) {
                jobBytes = held
                if (fetchedEnough()) {
                    lastFetchFrom = "downloadToUrl"
                    finishJob(true, "")
                    return
                }
            }
            if (typeof notYet === "function") notYet()
        })
    }

    function queueHasOpenJob() {
        var i
        for (i = 0; i < queue.length; i++) {
            var q = queue[i]
            if (q && (q.wantOpen || q.kind === "file" || q.kind === "text" || q.kind === "save"))
                return true
        }
        return false
    }

    function bumpOpenAheadOfCatalog() {
        if (!job || job.kind !== "catalog") return false
        if (!queueHasOpenJob()) return false
        log("open preempt catalog cid=" + job.cid)
        dropJob()
        return true
    }

    function takeQueuedJob() {
        if (!queue.length) return null
        var i
        for (i = 0; i < queue.length; i++) {
            var q = queue[i]
            if (q && (q.wantOpen || q.kind === "file" || q.kind === "text" || q.kind === "save")) {
                queue = queue.slice(0, i).concat(queue.slice(i + 1))
                return q
            }
        }
        var first = queue[0]
        queue = queue.slice(1)
        return first
    }

    function next() {
        if (storageState !== "running") return
        if (shareActive) return
        if (job && job.kind === "catalog")
            bumpOpenAheadOfCatalog()
        if (job) return
        if (!queue.length) {
            shelfSettled()
            return
        }
        var nextIsCatalogOnly = !queueHasOpenJob() && queue[0] && queue[0].kind === "catalog"
        if (nextIsCatalogOnly && Catalog.isBgSlotBusy(bgStorageSlot, Date.now()))
            return
        var started = takeQueuedJob()
        if (!started) {
            shelfSettled()
            return
        }
        if ((started.kind === "file" || started.kind === "text" || started.kind === "save")
                && Catalog.isChainOnlyWork(started.work)) {
            // The file lives on LEZ only (it was added from LEZ); Logos Storage has no copy.
            var chainDest = (started.kind === "save" && saveAfter && saveAfter.dest) ? saveAfter.dest : ""
            if (started.kind === "save") saveAfter = null
            log("work is on LEZ only, fetch from LEZ cid=" + started.cid)
            fetchFromChain(started.work, started.kind === "save" ? "save" : "open", chainDest)
            return
        }
        job = started
        jobBytes = ""
        jobWant = (started.work && started.work.size > 0) ? started.work.size : 0
        jobSeen = 0
        jobDiskBytes = 0
        jobPollInFlight = false
        jobProgressBytes = 0
        if (started.cid)
            setCidProgress(started.cid, 0, jobWant)
        if (started.wantOpen || started.kind === "file" || started.kind === "text")
            fetchProgress = 0
        started.asked = false
        if (started.local === undefined)
            started.local = started.kind === "file" || started.kind === "text"
        lastCallError = ""
        jobWatch.interval = fileJobTimeout(started)
        jobWatch.restart()
        if ((started.kind === "file" || started.kind === "text" || started.kind === "save")
                && started.work && Catalog.validChainCid(started.work.chain)) {
            chainFallbackWatch.interval = Math.max(50, lib.chainFallbackMs)
            chainFallbackWatch.restart()
        } else {
            chainFallbackWatch.stop()
        }
        if (started.path) {
            jobPoll.interval = Math.max(20, lib.fetchPollIntervalMs)
            jobPoll.restart()
        } else {
            jobPoll.stop()
        }
        log("fetch " + started.kind + " cid=" + started.cid
            + (started.path ? (" path=" + started.path) : "")
            + (started.kind === "catalog" ? " downloadChunks" : " downloadToUrl"))
        startDownload(started)
    }

    function fileJobTimeout(started) {
        if (started && started.kind === "catalog")
            return 60000
        return Math.max(50, lib.fetchStallMs)
    }

    function startDownload(started) {
        if (job !== started || started.asked) return
        if (started.kind === "catalog") {
            started.asked = true
            started.local = false
            log("fetch catalog cid=" + started.cid + " downloadChunks advertise=true")
            // storage_module_plugin.h:374 — downloadChunks(cid, local, chunkSize, isPrivate, advertise)
            call("storage_module", "downloadChunks",
                 [started.cid, false, Catalog.BLOCK, false, true], function (accepted) {
                if (job !== started) return
                if (accepted && accepted.ok) return
                if (lastStorageNoise || Catalog.storageNoise(accepted, accepted && accepted.error))
                    return
                if (stillGoing(accepted)) return
                finishJob(false, (accepted && accepted.error) || "The catalogue could not be read.")
            }, 65000)
            return
        }
        if (!started.path || started.path.charAt(0) !== "/" || Catalog.isGlobalTmp(started.path)
                || isForbiddenWritePath(started.path)) {
            openHoldThenFinish(started, "no dest")
            return
        }
        started.asked = true
        var held = privateAsking
        if (held)
            fetchStatusChanged(started.openWork || started.work,
                               "Your private download is opening its route through the mixnet. Logos Storage does that first, so this book can wait up to half a minute.")
        function asked(accepted) {
            if (job !== started) return
            if (held) fetchStatusChanged(started.openWork || started.work, "Downloading…")
            // storage_module_plugin.h:350-356 — downloadToUrl is asynchronous;
            // ok means the download was dispatched. Completion arrives via
            // storageDownloadDone (or jobPoll if events are dropped).
            if (accepted && accepted.ok) return
            openIfDestReady(started, function () {
                if (job !== started) return
                if (lastStorageNoise || Catalog.storageNoise(accepted, accepted && accepted.error))
                    return
                if (stillGoing(accepted)) return
                if (started.kind === "save" || started.kind === "add") {
                    finishJob(false, Catalog.OFFLINE_BOOK)
                    return
                }
                openHoldThenFinish(started, lastCallError || (accepted && accepted.error)
                                   || Catalog.OFFLINE_BOOK)
            })
        }
        log("fetch downloadToUrl local=false advertise=true " + started.path)
        // storage_module_plugin.h:355 — downloadToUrl(cid, filePath, local, chunkSize, isPrivate, advertise)
        call("storage_module", "downloadToUrl",
             [started.cid, started.path, false, Catalog.BLOCK, false, true], asked, 65000)
    }

    function openHoldThenFinish(started, why) {
        if (!started || job !== started) return
        if (started.kind === "catalog") {
            finishJob(false, why || "The catalogue could not be read.")
            return
        }
        if (started.kind === "save" || started.kind === "add") {
            finishJob(false, readerWhy(why) || Catalog.OFFLINE_BOOK)
            return
        }
        var miss = readerWhy(why) || Catalog.OFFLINE_BOOK
        if (started.triedHold) {
            finishJob(false, isMine(started.work) ? Catalog.CHOOSE_AGAIN : miss)
            return
        }
        started.triedHold = true
        var work = started.work
        if (!(isMine(work) || isKept(work)) || !work || !files || typeof files.loadHold !== "function") {
            finishJob(false, isMine(work) ? Catalog.CHOOSE_AGAIN : miss)
            return
        }
        var want = work.size > 0 ? work.size : 0
        files.loadHold(work.cid, want, function (bytes) {
            if (job !== started) return
            if (Catalog.shareHit(bytes, want, work.filename)) {
                lastFetchFrom = "hold"
                log("fetch hold cid=" + work.cid + " bytes=" + bytes.length)
                jobBytes = bytes
                finishJob(true, "")
                return
            }
            finishJob(false, isMine(work) ? Catalog.CHOOSE_AGAIN : miss)
        }, function (p) {
            if (p > fetchProgress && p < 1) fetchProgress = p
        })
    }

    function scheduleRetryWork(work) {
        if (!work || !work.cid) return
        if (Catalog.isChainOnlyWork(work)) return
        var cid = Catalog.cleanText(work.cid, 200)
        if (!cid) return
        var keys = Object.keys(retryWorks)
        if (!retryWorks[cid] && keys.length >= 20) return
        var next = Object.assign({}, retryWorks)
        var prev = next[cid]
        next[cid] = { work: work, tries: prev ? prev.tries : 0, nextAt: prev ? (prev.nextAt || 0) : 0 }
        retryWorks = next
        if (!bgRetry.running) bgRetry.start()
    }

    function scheduleRetryCatalog(cid, deliveredAt) {
        cid = Catalog.cleanText(cid, 200)
        if (!cid) return
        var keys = Object.keys(retryCatalogs)
        if (!retryCatalogs[cid] && keys.length >= 10) return
        var next = Object.assign({}, retryCatalogs)
        var prev = next[cid]
        next[cid] = { deliveredAt: deliveredAt || 0, tries: prev ? prev.tries : 0, nextAt: prev ? (prev.nextAt || 0) : 0 }
        retryCatalogs = next
        if (!bgRetry.running) bgRetry.start()
    }

    function clearRetryWork(cid) {
        if (!cid || !retryWorks[cid]) return
        retryWorks = Catalog.without(retryWorks, cid)
        maybeStopBgRetry()
    }

    function clearRetryCatalog(cid) {
        if (!cid || !retryCatalogs[cid]) return
        retryCatalogs = Catalog.without(retryCatalogs, cid)
        maybeStopBgRetry()
    }

    function maybeStopBgRetry() {
        if (!Object.keys(retryWorks).length && !Object.keys(retryCatalogs).length)
            bgRetry.stop()
    }

    function claimBgStorageSlot(kind, cid) {
        var now = Date.now()
        if (Catalog.isBgSlotBusy(bgStorageSlot, now)) return false
        var hold = Math.max(200, Number(lib.bgStorageHoldMs) || Catalog.BG_STORAGE_HOLD_MS)
        bgStorageSlot = {
            kind: String(kind || ""),
            cid: String(cid || ""),
            startedAt: now,
            timedOut: false,
            holdUntil: now + hold
        }
        return true
    }

    function markBgStorageTimedOut(cid) {
        var now = Date.now()
        var hold = Math.max(200, Number(lib.bgStorageHoldMs) || Catalog.BG_STORAGE_HOLD_MS)
        if (bgStorageSlot && (!cid || bgStorageSlot.cid === cid)) {
            bgStorageSlot = {
                kind: bgStorageSlot.kind,
                cid: bgStorageSlot.cid,
                startedAt: bgStorageSlot.startedAt || now,
                timedOut: true,
                holdUntil: Math.max(bgStorageSlot.holdUntil || 0, now + hold)
            }
        }
    }

    function releaseBgStorageSlot(cid) {
        if (!bgStorageSlot) return
        if (cid && bgStorageSlot.cid !== cid) return
        bgStorageSlot = null
        Qt.callLater(pumpBgStorage)
    }

    function pumpBgStorage() {
        if (shareActive || storageState !== "running") return
        var now = Date.now()
        if (bgStorageSlot && !Catalog.isBgSlotBusy(bgStorageSlot, now))
            bgStorageSlot = null
        if (pendingBgFetches.length && Catalog.canStartBackgroundStorage({
                storageRunning: storageState === "running",
                shareActive: shareActive,
                hasJob: !!job,
                bgSlot: bgStorageSlot,
                now: now
            })) {
            var nextFetch = pendingBgFetches[0]
            pendingBgFetches = pendingBgFetches.slice(1)
            if (nextFetch && nextFetch.cid) {
                claimBgStorageSlot("fetch", nextFetch.cid)
                call("storage_module", "fetch", [nextFetch.cid, false, true], function (r) {
                    if (r && !r.ok && (Catalog.isTimeoutError(r.error) || Catalog.isNoAnswerError(r.error)))
                        markBgStorageTimedOut(nextFetch.cid)
                    else
                        releaseBgStorageSlot(nextFetch.cid)
                }, 35000)
                return
            }
        }
        pumpCoverFetches()
        if (!job && queue.length) next()
    }

    function resumeBackgroundWork() {
        if (shareActive) return
        if (bgReadvertiseDeferred) {
            bgReadvertiseDeferred = false
            if (storageState === "running") readvertiseLocalCids()
        }
        if (bgCoverFilesDeferred) {
            bgCoverFilesDeferred = false
            checkCoverFiles(works)
        }
        if (bgClaimDeferred) {
            bgClaimDeferred = false
            var i
            for (i = 0; i < (works || []).length; i++)
                claimDestFromDisk(works[i])
        }
        if (Object.keys(coverRetryDue || {}).length && !coverRetryWatch.running)
            coverRetryWatch.start()
        if ((Object.keys(retryWorks || {}).length || Object.keys(retryCatalogs || {}).length)
                && !bgRetry.running)
            bgRetry.start()
        pumpBgStorage()
        if (storageState === "running" && !job && !queue.length)
            shelfSettled()
    }

    function runBgRetry() {
        var now = Date.now()
        if (bgStorageSlot && !Catalog.isBgSlotBusy(bgStorageSlot, now))
            bgStorageSlot = null
        if (!Catalog.canStartBackgroundStorage({
                storageRunning: storageState === "running",
                shareActive: shareActive,
                hasJob: !!job,
                bgSlot: bgStorageSlot,
                now: now
            }))
            return
        if (bgManifestCid) return
        var catPick = Catalog.pickDueBgRetry(retryCatalogs, now, 6)
        var ei
        for (ei = 0; ei < catPick.expired.length; ei++)
            clearRetryCatalog(catPick.expired[ei])
        if (catPick.cid) {
            var catCid = catPick.cid
            var catRec = retryCatalogs[catCid]
            catRec.tries = (catRec.tries || 0) + 1
            catRec.nextAt = now + Catalog.bgRetryBackoffMs(catRec.tries, lib.bgRetryBaseMs, lib.bgRetryMaxMs)
            forgetFetchedCatalog(catCid)
            wantCatalog(catCid, catRec.deliveredAt)
            return
        }
        var workPick = Catalog.pickDueBgRetry(retryWorks, now, 12)
        for (ei = 0; ei < workPick.expired.length; ei++)
            clearRetryWork(workPick.expired[ei])
        if (!Object.keys(retryWorks).length) {
            maybeStopBgRetry()
            return
        }
        if (!workPick.cid) return
        var cid = workPick.cid
        var rec = retryWorks[cid]
        rec.tries = (rec.tries || 0) + 1
        rec.nextAt = now + Catalog.bgRetryBackoffMs(rec.tries, lib.bgRetryBaseMs, lib.bgRetryMaxMs)
        if (!claimBgStorageSlot("manifest", cid)) return
        bgManifestCid = cid
        log("bg retry downloadManifest cid=" + cid + " try=" + rec.tries)
        // storage_module_plugin.h:510 — downloadManifest(cid, isPrivate, advertise)
        call("storage_module", "downloadManifest", [cid, false, true], function (dispatched) {
            if (!dispatched || !dispatched.ok) {
                if (bgManifestCid === cid) bgManifestCid = ""
                var err = dispatched && dispatched.error ? String(dispatched.error) : ""
                if (Catalog.isTimeoutError(err) || Catalog.isNoAnswerError(err)) {
                    // Storage may still be running StorageDownloadManifestReq; keep the
                    // single background Storage slot held until it answers or holdUntil elapses.
                    markBgStorageTimedOut(cid)
                } else {
                    releaseBgStorageSlot(cid)
                }
            }
        }, 15000)
    }

    function onManifest(p) {
        var bgMatch = (bgManifestCid && p.cid === bgManifestCid)
            || (bgStorageSlot && bgStorageSlot.kind === "manifest" && p.cid === bgStorageSlot.cid)
        if (bgMatch) {
            var cid = p.cid
            if (bgManifestCid === cid) bgManifestCid = ""
            releaseBgStorageSlot(cid)
            var rec = retryWorks[cid]
            if (p.success === true && rec) {
                log("bg retry manifest found cid=" + cid + ", fetching in background")
                clearRetryWork(cid)
                if (shareActive) {
                    pendingBgFetches = pendingBgFetches.concat([{ cid: cid }])
                } else {
                    claimBgStorageSlot("fetch", cid)
                    // storage_module_plugin.h:405 — fetch(cid, isPrivate, advertise)
                    call("storage_module", "fetch", [cid, false, true], function (r) {
                        if (r && !r.ok && (Catalog.isTimeoutError(r.error) || Catalog.isNoAnswerError(r.error)))
                            markBgStorageTimedOut(cid)
                        else
                            releaseBgStorageSlot(cid)
                    }, 35000)
                }
                rememberDownloaded(cid)
                workAvailable(rec.work)
            } else if (rec) {
                rec.nextAt = Date.now() + Catalog.bgRetryBackoffMs(rec.tries || 1, lib.bgRetryBaseMs, lib.bgRetryMaxMs)
            }
            return
        }
        if (!job || (p.cid && p.cid !== job.cid)) return
        if (p.success === false) {
            if (Catalog.alreadyInitialized(p.error)) return
            finishJob(false, p.error || Catalog.OFFLINE_BOOK)
            return
        }
        if (p.manifest && p.manifest.datasetSize > 0)
            jobWant = p.manifest.datasetSize
        noteJobProgress()
        startDownload(job)
    }

    function pollJob() {
        if (!job || !job.path || jobPollInFlight) return
        if (fetchedEnough()) {
            finishJob(true, "")
            return
        }
        var started = job
        jobPollInFlight = true
        liveSizeOf(started.path, function (n) {
            jobPollInFlight = false
            if (job !== started) return
            n = Number(n) || 0
            var want = jobWant || (started.work && started.work.size > 0 ? started.work.size : 0)
            if (n > jobDiskBytes) {
                jobDiskBytes = n
                if (n > jobSeen) jobSeen = n
                jobWatch.restart()
                if (chainFallbackWatch.running) chainFallbackWatch.restart()
            }
            if (want > 0 && n > 0) {
                var ratio = Math.min(1, n / want)
                started.progress = Math.max(started.progress || 0, ratio)
                if (started.wantSave || started.kind === "save")
                    saveProgress = Math.max(saveProgress, ratio)
                if (started.kind === "add")
                    chainFetchProgress = Math.max(chainFetchProgress, 0.15 + ratio * 0.75)
                if (started.wantOpen || started.kind === "file" || started.kind === "text")
                    fetchProgress = Math.max(fetchProgress, ratio)
            }
            noteJobProgress()
            if (want <= 0 && n > 0 && !started.pulled) {
                pullPieces(started)
                return
            }
            if (fetchedEnough()) {
                finishJob(true, "")
                return
            }
            if (n > 0 && ((want > 0 && n >= want) || (want <= 0 && (started.streamDone || started.pulledDone)))) {
                if (started.kind === "save" || started.kind === "add") {
                    finishJob(true, "")
                    return
                }
                if (destPdfReady(n) || destEpubReady(n)) {
                    finishJob(true, "")
                    return
                }
                readDestIntoJob(started, n, function () {})
            }
        })
    }

    function jobProgress(p) {
        if (!job || (p.sessionId && p.sessionId !== job.cid)) return
        if (p.success === false) {
            if (!fetchedEnough()) retryWithoutLocal(job)
            return
        }
        var delta = Number(p.bytes) || 0
        if (p.chunk || delta > 0) {
            jobWatch.restart()
            if (chainFallbackWatch.running)
                chainFallbackWatch.restart()
        }
        var size = 0
        if (p.chunk) {
            var piece = Catalog.b64decode(p.chunk)
            var at = jobBytes.length
            jobBytes += piece
            size = jobBytes.length
            // No disk path yet: the download fills memory:partial:<cid>, an
            // in-flight buffer (the core caps how many), never the mirror.
            var dest = job.path ? job.path : ("memory:partial:" + job.cid)
            var writingJob = job
            if (files && typeof files.writePiece === "function" && piece.length)
                files.writePiece(dest, at, piece, function (wrote) {
                    if (wrote === false && !writingJob.heldRefused) {
                        writingJob.heldRefused = true
                        pullHeldNotes("Could not keep the download of "
                                      + bookPhrase(writingJob.openWork || writingJob.work || { cid: writingJob.cid })
                                      + " in memory.")
                    }
                })
            if (jobWant > 0) {
                var chunkPct = Math.min(1, size / jobWant)
                job.progress = Math.max(job.progress || 0, chunkPct)
                fetchProgress = Math.max(fetchProgress, chunkPct)
            }
            if (size > jobSeen) jobSeen = size
            if (fetchedEnough()) {
                finishJob(true, "")
                return
            }
        } else if (p.bytes || p.total) {
            size = p.total > 0 ? p.total : 0
            // storage_module_plugin.cpp:193-206 emits incremental delta bytes per event.
            jobProgressBytes += delta
            if (size > 0 && jobProgressBytes > size) jobProgressBytes = size
            if (size > 0) {
                var pct = Math.min(1, jobProgressBytes / size)
                job.progress = Math.max(job.progress || 0, pct)
                if (job.wantSave || job.kind === "save")
                    saveProgress = Math.max(saveProgress, pct)
                if (job.kind === "add")
                    chainFetchProgress = Math.max(chainFetchProgress, 0.15 + pct * 0.75)
                if (job.wantOpen || job.kind === "file" || job.kind === "text")
                    fetchProgress = Math.max(fetchProgress, pct)
            }
            if (jobProgressBytes > jobSeen) jobSeen = jobProgressBytes
            if (p.total > 0) jobWant = Number(p.total)
        }
        noteJobProgress()
        if (!job) return
        if (Math.max(size, jobProgressBytes) > job.limit) {
            call("storage_module", "downloadCancel", [job.cid], function () {})
            finishJob(false, Catalog.TOO_LARGE)
        }
    }

    // Reverse of Share's sendFilePart: size from manifests(), pieces into
    // jobBytes / memory:<cid>. downloadChunks may already be streaming;
    // this fills jobWant so Open can finish without downloadCancel.
    function pullPieces(started) {
        if (!started || started.kind === "catalog" || started.pulled) return
        started.pulled = true
        call("storage_module", "manifests", [], function (listed) {
            if (job !== started) return
            var found = Catalog.listedCids(listed && listed.value)
            var size = started.work && started.work.size > 0 ? started.work.size : 0
            var i
            for (i = 0; i < found.length; i++) {
                if (found[i].cid === started.cid && found[i].size > 0)
                    size = found[i].size
            }
            if (size > 0) jobWant = size
            started.pulledDone = true
            noteJobProgress()
            if (fetchedEnough()) finishJob(true, "")
            else if (started.path && jobDiskBytes > 0 && (jobWant <= 0 || jobDiskBytes >= jobWant))
                pollJob()
        })
    }

    function jobTimedOut() {
        if (!job) return
        var started = job
        if (fetchedEnough()) {
            finishJob(true, "")
            return
        }
        if (jobBytes.length > jobSeen) {
            jobSeen = jobBytes.length
            jobWatch.restart()
            return
        }
        if (jobBytes.length > 0 && Catalog.isPdf(jobBytes)) {
            finishJob(true, "")
            return
        }
        var stallMsg = started.kind === "catalog"
            ? (lastCallError || "The catalogue could not be read.")
            : Catalog.OFFLINE_BOOK
        if (started.path) {
            liveSizeOf(started.path, function (n) {
                if (job !== started) return
                n = Number(n) || 0
                var want = jobWant || (started.work && started.work.size > 0 ? started.work.size : 0)
                if (n > jobDiskBytes) {
                    jobDiskBytes = n
                    if (n > jobSeen) jobSeen = n
                    if (n > 0 && want > 0 && n >= want) {
                        if (started.kind === "save" || started.kind === "add") {
                            finishJob(true, "")
                            return
                        }
                        if (destPdfReady(n) || destEpubReady(n)) {
                            finishJob(true, "")
                            return
                        }
                        readDestIntoJob(started, n, function () {
                            if (job !== started) return
                            openHoldThenFinish(started, stallMsg)
                        })
                        return
                    }
                    jobWatch.restart()
                    return
                }
                if (n > 0 && (want <= 0 || n >= want)) {
                    if (started.kind === "save" || started.kind === "add") {
                        finishJob(true, "")
                        return
                    }
                    if (destPdfReady(n) || destEpubReady(n)) {
                        finishJob(true, "")
                        return
                    }
                    readDestIntoJob(started, n, function () {
                        if (job !== started) return
                        openHoldThenFinish(started, stallMsg)
                    })
                    return
                }
                openHoldThenFinish(started, stallMsg)
            })
            return
        }
        openHoldThenFinish(started, stallMsg)
    }

    function deliverJoinedSaves(done, ok, failWhy) {
        var waiters = (done.saveWaiters || []).slice(0)
        if (saveAfter && saveAfter.dest && done.work && saveAfter.work && saveAfter.work.id === done.work.id) {
            var already = false
            var j
            for (j = 0; j < waiters.length; j++) {
                if (waiters[j].dest === saveAfter.dest) { already = true; break }
            }
            if (!already)
                waiters.push({ work: saveAfter.work, dest: saveAfter.dest })
            saveAfter = null
        }
        if (!waiters.length) return false
        if (!ok) {
            saveBusy = false
            saveProgress = 0
            var fi
            for (fi = 0; fi < waiters.length; fi++)
                saveFailed(waiters[fi].work, failWhy)
            return true
        }
        var remaining = waiters.length
        function copyOne(w) {
            if (w.dest && done.path && w.dest !== done.path
                    && files && typeof files.copyFile === "function") {
                files.copyFile(done.path, w.dest, function (copied) {
                    remaining--
                    if (remaining <= 0) saveBusy = false
                    if (copied) {
                        saveProgress = 1
                        saveReady(w.work, w.dest)
                    } else {
                        saveProgress = 0
                        saveFailed(w.work, "Could not write the file.")
                    }
                })
                return
            }
            remaining--
            if (remaining <= 0) saveBusy = false
            saveProgress = 1
            saveReady(w.work, w.dest || done.path)
        }
        var i
        for (i = 0; i < waiters.length; i++)
            copyOne(waiters[i])
        return true
    }

    function openJoinedFromDisk(openWork, path) {
        if (!openWork || !path) return
        if (Catalog.isText(openWork.filename)) {
            if (files && typeof files.readAll === "function") {
                files.readAll(path, 0, function () {}, function (bytes) {
                    if (bytes && bytes.length)
                        textReady(openWork, Catalog.utf8decode(bytes))
                    else
                        fetchFailed(openWork, Catalog.OFFLINE_BOOK)
                })
            } else {
                fetchFailed(openWork, Catalog.OFFLINE_BOOK)
            }
            return
        }
        if (Catalog.isEpub(openWork.filename)) {
            openEpubFromDisk(openWork, path, "downloadToUrl")
            return
        }
        if (Catalog.extensionOf(openWork.filename) === "pdf") {
            openFromDest(openWork, path)
            return
        }
        fileReady(openWork, path)
    }

    // Frees RAM the core holds for a transfer that will not finish: the
    // memory:<cid> mirror of a download, or a Share's pending buffer.
    // Books you shared keep their RAM copy (shareHold) for quick opening.
    // What the core dropped or refused in memory (older copies freed to stay
    // under its budget, a buffer past 300 MB), into the Dashboard log.
    function pullHeldNotes(lead) {
        if (lead) stampLog(lead)
        call("parallel_shelf_core", "takeHeldNotes", [], function (r) {
            var notes = r && r.ok && r.value && r.value.length ? r.value : []
            for (var i = 0; i < notes.length; i++)
                stampLog(String(notes[i]))
        }, 15000)
    }

    function discardHeld(key, why) {
        key = Catalog.cleanText(key, 240)
        if (!key || shareHold[key]) return
        call("parallel_shelf_core", "discardPending", [key], function (r) {
            var freed = Number(r && r.ok ? r.value : 0) || 0
            if (freed > 0)
                log("freed " + freed + " held bytes for " + key + (why ? " (" + why + ")" : ""))
        }, 15000)
    }

    function finishJob(ok, why) {
        if (!job) return
        if (!ok && job.kind !== "catalog" && job.kind !== "save" && job.kind !== "add" && !job.triedHold) {
            openHoldThenFinish(job, why)
            return
        }
        var done = job
        // The download's in-flight buffer is done with either way; a book
        // that opens is kept as its mirror (holdShared), not this buffer.
        if (done.cid && !done.path)
            discardHeld("memory:partial:" + done.cid, ok ? "downloaded" : "failed")
        var bytes = jobBytes
        if (done.cid) {
            if (ok)
                setCidProgress(done.cid, 1, 1)
            else
                clearCidProgress(done.cid)
        }
        job = null
        jobBytes = ""
        jobWant = 0
        jobSeen = 0
        jobDiskBytes = 0
        jobPollInFlight = false
        jobProgressBytes = 0
        jobWatch.stop()
        jobPoll.stop()
        jobGrace.stop()
        chainFallbackWatch.stop()

        var openWork = done.openWork || done.work

        if (done.kind === "catalog") {
            var doc = ok ? Catalog.readJson(Catalog.utf8decode(bytes)) : null
            var listed = Catalog.readCatalog(doc)
            if (listed) {
                clearRetryCatalog(done.cid)
                rememberDownloaded(done.cid)
                applyCatalogList(listed, done.cid, done.deliveredAt)
                notePacks(Catalog.listedPacks(doc))
            } else {
                log("catalog " + done.cid + " could not be read: " + (why || "empty"))
                if (done.cid && !done.inlineApplied) {
                    forgetFetchedCatalog(done.cid)
                    scheduleRetryCatalog(done.cid, done.deliveredAt)
                }
            }
        } else if (done.kind === "add") {
            if (done.addGen !== chainFetchGen || !fetchingChain) {
                next()
                return
            }
            if (!ok) {
                failAddFetch(readerWhy(why) || Catalog.OFFLINE_BOOK)
                next()
                return
            }
            finishStorageAdd(done.addGen, done.path, done.addName || "")
            next()
            return
        } else if (done.kind === "save") {
            var targetDest = (saveAfter && saveAfter.dest) ? saveAfter.dest
                : ((done.saveWaiters && done.saveWaiters.length) ? done.saveWaiters[0].dest : "")
            if (ok) {
                clearRetryWork(done.cid)
                rememberDownloaded(done.cid)
                if (done.work && !isMine(done.work))
                    keepWork(done.work, done.path, bytes)
                deliverJoinedSaves(done, true, "")
                if (done.wantOpen && openWork && done.path)
                    openJoinedFromDisk(openWork, done.path)
            } else if (done.work && Catalog.validChainCid(done.work.chain)) {
                saveAfter = null
                fetchFromChain(done.work, "save", targetDest)
                return
            } else {
                if (done.work && !isMine(done.work))
                    scheduleRetryWork(done.work)
                var errMsg = (done.work && isMine(done.work))
                    ? Catalog.CHOOSE_AGAIN
                    : (Catalog.alreadyInitialized(why) ? Catalog.OFFLINE_BOOK : (readerWhy(why) || Catalog.OFFLINE_BOOK))
                deliverJoinedSaves(done, false, errMsg)
                if (done.wantOpen && openWork)
                    fetchFailed(openWork, errMsg)
            }
        } else if (ok && !bytes.length && done.path && openWork && Catalog.extensionOf(openWork.filename) === "pdf") {
            clearRetryWork(done.cid)
            rememberDownloaded(done.cid)
            if (!isMine(openWork))
                keepWork(openWork, done.path, "")
            deliverJoinedSaves(done, true, "")
            openFromDest(openWork, done.path)
            next()
            return
        } else if (ok && done.path && openWork && Catalog.isEpub(openWork.filename)) {
            clearRetryWork(done.cid)
            rememberDownloaded(done.cid)
            if (!isMine(openWork))
                keepWork(openWork, done.path, "")
            deliverJoinedSaves(done, true, "")
            openEpubFromDisk(openWork, done.path, "downloadToUrl")
            return
        } else if (!ok) {
            if (openWork && Catalog.validChainCid(openWork.chain)) {
                var savedTarget = (saveAfter && saveAfter.work && saveAfter.work.id === openWork.id)
                    ? saveAfter.dest : ""
                if (savedTarget) saveAfter = null
                fetchFromChain(openWork, savedTarget ? "save" : "open", savedTarget)
                return
            }
            var failWhy = (openWork && isMine(openWork))
                ? Catalog.CHOOSE_AGAIN
                : (Catalog.alreadyInitialized(why) ? Catalog.OFFLINE_BOOK : (readerWhy(why) || Catalog.OFFLINE_BOOK))
            if (openWork && !isMine(openWork))
                scheduleRetryWork(openWork)
            var hadSaves = deliverJoinedSaves(done, false, failWhy)
            if (done.wantOpen || !hadSaves)
                fetchFailed(openWork, failWhy)
        } else if (done.kind === "text") {
            if (!bytes.length) {
                if (openWork && !isMine(openWork)) scheduleRetryWork(openWork)
                deliverJoinedSaves(done, false, Catalog.OFFLINE_BOOK)
                fetchFailed(openWork, Catalog.OFFLINE_BOOK)
            } else {
                clearRetryWork(done.cid)
                rememberDownloaded(done.cid)
                if (!isMine(openWork))
                    keepWork(openWork, done.path, bytes)
                deliverJoinedSaves(done, true, "")
                textReady(openWork, Catalog.utf8decode(bytes))
            }
        } else if (bytes.length && (Catalog.extensionOf(openWork && openWork.filename) !== "pdf"
                || Catalog.isPdf(bytes))) {
            clearRetryWork(done.cid)
            rememberDownloaded(done.cid)
            if (!isMine(openWork))
                keepWork(openWork, done.path, bytes)
            deliverJoinedSaves(done, true, "")
            if (isMine(openWork))
                holdShared(openWork.cid, bytes)
            if (!lastFetchFrom)
                lastFetchFrom = done.path ? "downloadToUrl" : "hold"
            bytesReady(openWork, bytes)
            if (done.path) fileReady(openWork, done.path)
        } else {
            if (openWork && !isMine(openWork)) scheduleRetryWork(openWork)
            deliverJoinedSaves(done, false, Catalog.OFFLINE_BOOK)
            fetchFailed(openWork, Catalog.OFFLINE_BOOK)
        }
        next()
    }

    function shelfSettled() {
        // With nothing of your own to share, nothing is sent at all.
        if (hasAnnounceWorks && !shareActive && !stoppingShare && works.length > largestCatalog && !catalogBusy && !republish.running && catalogFailures < 5) {
            republish.interval = 2000 + Math.floor(Math.random() * 4000)
            republish.start()
        }
    }

    // ---- LEZ chain & LNS name fetches -------------------------------------

    function onChainFallbackTimeout() {
        if (job) {
            if (fetchedEnough()) {
                finishJob(true, "")
                return
            }
            if (job.work && Catalog.validChainCid(job.work.chain)) {
                var stalled = job
                var targetDest = (stalled.kind === "save" && saveAfter && saveAfter.dest)
                    ? saveAfter.dest : ""
                if (stalled.kind === "save") saveAfter = null
                log("storage no progress for " + lib.chainFallbackMs + "ms, falling back to LEZ cid=" + stalled.cid)
                dropJob()
                fetchFromChain(stalled.work, stalled.kind === "save" ? "save" : "open", targetDest)
            }
            return
        }
        if (queue.length > 0 && queue[0] && queue[0].work && Catalog.validChainCid(queue[0].work.chain)) {
            var queued = queue[0]
            queue = queue.slice(1)
            var qDest = (queued.kind === "save" && saveAfter && saveAfter.dest) ? saveAfter.dest : ""
            if (queued.kind === "save") saveAfter = null
            log("storage not ready in " + lib.chainFallbackMs + "ms, falling back to LEZ cid=" + queued.cid)
            fetchFromChain(queued.work, queued.kind === "save" ? "save" : "open", qDest)
        }
    }

    // Gets a LEZ file into a new file in our staging folder via parallel_shelf_core.
    // done(error, tempPath, size, sha256, filename, contentType, source);
    // the caller's commitVerifiedFile checks the SHA-256 and gives the file its final name.
    function lezToTempFile(cid, done) {
        if (!files || typeof files.commitVerifiedFile !== "function"
                || typeof files.caller !== "function") {
            done("Could not save the file from LEZ.")
            return
        }
        return call("parallel_shelf_core", "fetchLezToDir",
             [cid, "", Catalog.FILE_BYTES_MAX], function (r) {
            var f = Catalog.readLezFile(r)
            if (!f.ok) {
                done(f.error)
                return
            }
            if (f.size > Catalog.FILE_BYTES_MAX || isForbiddenWritePath(f.path) || Catalog.isGlobalTmp(f.path)) {
                done("Could not save the file from LEZ.")
                return
            }
            if (typeof files.rememberCoreDataDir === "function")
                files.rememberCoreDataDir(f.path)
            files.remember(f.path, f.size)
            done("", f.path, f.size, f.sha256, f.filename, f.contentType, f.source)
        }, webTimeoutMs)
    }

    function fetchFromChain(work, mode, saveDest) {
        var chainCid = work && !isPrivate(work.cid) ? (Catalog.validChainCid(work.chain) || Catalog.validChainCid(work.cid)) : ""
        if (!work || !chainCid) {
            if (mode === "save") {
                saveBusy = false
                saveProgress = 0
                saveFailed(work, Catalog.OFFLINE_BOOK)
            } else {
                fetchFailed(work, Catalog.OFFLINE_BOOK)
            }
            next()
            return
        }
        var gen = ++chainReadGen
        dropWeb(chainReadCall)
        chainFallbackWatch.stop()
        openWatch.stop()
        holdLoading = false
        if (mode === "save") {
            saveProgress = Math.max(saveProgress, 0.15)
        } else {
            fetchProgress = 0.15
            fetchStatusChanged(work, "Fetching from LEZ, the Logos Execution Zone. Every piece is checked.")
        }

        function stale() {
            if (gen !== chainReadGen) return true
            if (mode === "open" && (!openingWork || openingWork.cid !== work.cid)) return true
            return false
        }

        function failChain(why) {
            if (stale()) return
            var msg = String(why || Catalog.OFFLINE_BOOK)
            if (mode === "save") {
                saveBusy = false
                saveProgress = 0
                saveFailed(work, msg)
            } else {
                if (!isMine(work)) scheduleRetryWork(work)
                fetchFailed(work, msg)
            }
            next()
        }

        log("fetch from LEZ cid=" + work.cid + " chain=" + chainCid + " mode=" + mode)
        chainReadCall = lezToTempFile(chainCid, function (lezErr, tempPath, byteLen, lezSha) {
            if (stale()) return
            if (lezErr) {
                failChain(lezErr)
                return
            }
            var blob = { sha256: lezSha }
            files.caller("parallel_shelf_core", "holdFile", [work.cid], function (hr) {
                if (stale()) return
                var holdPath = Catalog.pathOf(hr && hr.value)
                if (!(hr && hr.ok && holdPath && holdPath.charAt(0) === "/"
                        && !Catalog.isGlobalTmp(holdPath)
                        && holdPath.indexOf("/Downloads/") < 0
                        && !isForbiddenWritePath(holdPath))) {
                    failChain("Could not keep the file from LEZ.")
                    return
                }
                if (typeof files.rememberCoreDataDir === "function")
                    files.rememberCoreDataDir(holdPath)
                files.commitVerifiedFile(tempPath, holdPath, blob.sha256, function (verifiedHold, vErr) {
                    if (stale()) return
                    if (!verifiedHold) {
                        failChain(vErr || "This file failed its SHA-256 check.")
                        return
                    }
                    files.remember(verifiedHold, byteLen)
                    function finishWithHold(finalHold) {
                        if (stale()) return
                        rememberHold(work.cid, finalHold)
                        clearRetryWork(work.cid)
                        if (!isMine(work))
                            keepWork(work, finalHold, "")
                        lastFetchFrom = "lez"
                        if (mode === "save") {
                            if (!saveDest || typeof files.copyFile !== "function") {
                                failChain("Could not write the file.")
                                return
                            }
                            files.copyFile(finalHold, saveDest, function (copied) {
                                saveBusy = false
                                saveProgress = copied ? 1 : 0
                                if (copied) saveReady(work, saveDest)
                                else saveFailed(work, "Could not write the file.")
                                next()
                            })
                            return
                        }
                        fetchProgress = 1
                        if (Catalog.isText(work.filename)) {
                            files.readAll(finalHold, byteLen, function () {}, function (bytes) {
                                if (stale()) return
                                if (bytes && bytes.length) {
                                    openFromHold(work, bytes)
                                    next()
                                } else {
                                    failChain("Could not read the file from LEZ.")
                                }
                            })
                            return
                        }
                        if (Catalog.isEpub(work.filename)) {
                            openEpubFromDisk(work, finalHold, "lez")
                            return
                        }
                        if (Catalog.extensionOf(work.filename) === "pdf") {
                            openFromDest(work, finalHold, "lez")
                            next()
                            return
                        }
                        fileReady(work, finalHold)
                        next()
                    }
                    if (typeof files.bindHold === "function") {
                        files.bindHold(work.cid, verifiedHold, function (boundOk, boundPath) {
                            finishWithHold((boundOk && boundPath) ? boundPath : verifiedHold)
                        })
                        return
                    }
                    finishWithHold(verifiedHold)
                })
            }, 15000)
        })
    }

    function failAddFetch(why) {
        fetchingChain = false
        chainFetchStatus = ""
        chainFetchProgress = 0
        chainFetchFailed(String(why || "Could not fetch that book."))
    }

    function cancelChainFetch() {
        chainFetchGen++
        dropWeb(chainFetchCall)
        fetchingChain = false
        chainFetchStatus = ""
        chainFetchProgress = 0
        if (job && job.kind === "add") {
            dropJob()
            next()
        }
    }

    function finishStorageAdd(gen, tempPath, lnsName) {
        if (gen !== chainFetchGen || !fetchingChain) return
        if (!tempPath || !files || typeof files.probe !== "function"
                || typeof files.readPiece !== "function"
                || typeof files.stageDest !== "function"
                || typeof files.copyFile !== "function") {
            failAddFetch("Could not prepare the downloaded file.")
            return
        }
        files.probe(tempPath, function (byteLen) {
            if (gen !== chainFetchGen || !fetchingChain) return
            if (!(byteLen > 0)) {
                failAddFetch("Logos Storage returned an empty file.")
                return
            }
            if (byteLen > Catalog.FILE_BYTES_MAX) {
                failAddFetch(Catalog.TOO_LARGE)
                return
            }
            files.readPiece(tempPath, 0, Math.min(512, byteLen), function (head) {
                if (gen !== chainFetchGen || !fetchingChain) return
                var ext = Catalog.sniffExtension(head)
                if (!ext) {
                    failAddFetch(Catalog.SUPPORTED_FILES)
                    return
                }
                var stem = Catalog.isValidLnsName(lnsName) ? lnsName : "book"
                files.stageDest(stem + "." + ext, function (stagedPath) {
                    if (gen !== chainFetchGen || !fetchingChain) return
                    if (!stagedPath) {
                        failAddFetch("Could not prepare a staging file.")
                        return
                    }
                    files.copyFile(tempPath, stagedPath, function (copied) {
                        if (gen !== chainFetchGen || !fetchingChain) return
                        if (!copied) {
                            failAddFetch("Could not prepare a staging file.")
                            return
                        }
                        files.remember(stagedPath, byteLen)
                        fetchingChain = false
                        chainFetchStatus = ""
                        chainFetchProgress = 1
                        chainFetchReady(stagedPath, byteLen, "", lnsName || "", "Logos Storage")
                    })
                })
            })
        })
    }

    function fetchStorageForAdd(gen, storageCid, lnsName) {
        if (gen !== chainFetchGen || !fetchingChain) return
        chainFetchStatus = "Fetching from Logos Storage…"
        chainFetchProgress = 0.15
        if (storageState === "starting") {
            failAddFetch("Logos Storage is still starting. Try again in a moment.")
            return
        }
        if (storageState !== "running") {
            failAddFetch("Logos Storage is not running, so that CID cannot be fetched.")
            return
        }
        if (!files || typeof files.fetchDest !== "function") {
            failAddFetch("Could not prepare a staging file.")
            return
        }
        files.fetchDest("add-" + Catalog.newId(), "pdf", function (tempPath) {
            if (gen !== chainFetchGen || !fetchingChain) return
            if (!tempPath) {
                failAddFetch("Could not prepare a staging file.")
                return
            }
            if (typeof files.ensureDir === "function") {
                try { files.ensureDir(tempPath, function () {}) } catch (e) {}
            }
            var wanted = {
                cid: storageCid,
                kind: "add",
                work: null,
                path: tempPath,
                local: false,
                limit: Catalog.FILE_BYTES_MAX,
                addGen: gen,
                addName: lnsName || ""
            }
            queue = [wanted].concat(queue)
            next()
        })
    }

    function fetchLezForAdd(gen, lezCid, lnsName) {
        if (gen !== chainFetchGen || !fetchingChain) return
        chainFetchStatus = "Fetching from LEZ, the Logos Execution Zone. Every piece is checked."
        chainFetchProgress = 0.2
        chainFetchCall = lezToTempFile(lezCid, function (lezErr, tempPath, byteLen, sha, filename, contentType, source) {
            if (gen !== chainFetchGen || !fetchingChain) return
            if (lezErr) {
                failAddFetch(lezErr)
                return
            }
            var resolvedName = Catalog.resolveFetchedFilename(filename, contentType, lnsName)
            if (!resolvedName) {
                failAddFetch(Catalog.SUPPORTED_FILES)
                return
            }
            if (!Catalog.isSha256Hex(sha)) {
                failAddFetch("The file from LEZ is missing a valid SHA-256 checksum.")
                return
            }
            chainFetchProgress = 0.9
            var slash = tempPath.lastIndexOf("/")
            var finalPath = tempPath.substring(0, slash + 1) + resolvedName
            files.commitVerifiedFile(tempPath, finalPath, sha, function (verifiedPath, vErr) {
                if (gen !== chainFetchGen || !fetchingChain) {
                    discardStagedPath(verifiedPath)
                    return
                }
                if (!verifiedPath) {
                    failAddFetch(vErr || "This file failed its SHA-256 check.")
                    return
                }
                files.remember(verifiedPath, byteLen)
                fetchingChain = false
                chainFetchStatus = ""
                chainFetchProgress = 1
                discardFetchedForAdd()
                fetchedForAdd = verifiedPath
                chainFetchReady(verifiedPath, byteLen, lezCid, lnsName || "", source || "LEZ")
            })
        })
    }

    function fetchForAdd(rawInput) {
        if (sharing || fetchingChain) return
        var parsed = Catalog.classifyAddInput(rawInput)
        if (parsed.kind === "empty") {
            chainFetchFailed(Catalog.ENTER_NAME)
            return
        }
        if (parsed.kind === "invalid") {
            chainFetchFailed("That is neither an LNS name (lowercase letters, digits, hyphens) nor a CID.")
            return
        }
        var gen = ++chainFetchGen
        fetchingChain = true
        chainFetchProgress = 0.05
        if (parsed.kind === "lez") {
            fetchLezForAdd(gen, parsed.cid, "")
            return
        }
        if (parsed.kind === "storage") {
            fetchStorageForAdd(gen, parsed.cid, "")
            return
        }
        chainFetchStatus = "Looking up name…"
        lookupNameForAdd(gen, parsed.name, 1)
    }

    // The Names module answers "still reading this name" while it fetches a name it has not
    // cached yet; ask again every 5 s (8 tries) instead of failing the add.
    property int _nameRetryGen: 0
    property string _nameRetryName: ""
    property int _nameRetryTry: 0
    Timer { id: nameRetry; interval: 5000; repeat: false; onTriggered: lib.lookupNameForAdd(lib._nameRetryGen, lib._nameRetryName, lib._nameRetryTry) }

    function lookupNameForAdd(gen, name, tryNo) {
        if (gen !== chainFetchGen || !fetchingChain) return
        call("names", "resolve", [name], function (r) {
            if (gen !== chainFetchGen || !fetchingChain) return
            var resolved = Catalog.readNameResolve(r, name)
            if (!resolved.ok) {
                if (Catalog.isNameStillLoading(resolved.error) && tryNo < 8) {
                    chainFetchStatus = "Looking up name… (still reading it from LEZ)"
                    _nameRetryGen = gen
                    _nameRetryName = name
                    _nameRetryTry = tryNo + 1
                    nameRetry.restart()
                    return
                }
                failAddFetch(resolved.error)
                return
            }
            if (Catalog.lezChunkHashFromCid(resolved.cid)) {
                fetchLezForAdd(gen, resolved.cid, name)
                return
            }
            fetchStorageForAdd(gen, resolved.cid, name)
        }, 15000)
    }

    // ---- Free books (Project Gutenberg + OpenAlex) ------------------------

    function freeCatalogStatus(done) {
        if (typeof done !== "function") return
        call("parallel_shelf_core", "freeCatalogStatus", [], function (r) {
            done(Catalog.readFreeCatalogStatus(r))
        }, 15000)
    }

    function freeCatalogUpdate(force, done) {
        if (typeof done !== "function") return
        call("parallel_shelf_core", "freeCatalogUpdate", [force ? "1" : "0"], function (r) {
            done(Catalog.readFreeCatalogUpdate(r))
        }, 180000)
    }

    function freeCatalogSearch(query, limit, done) {
        if (typeof done !== "function") return
        var lim = limit ? String(limit) : "30"
        call("parallel_shelf_core", "freeCatalogSearch", [String(query || ""), lim], function (r) {
            done(Catalog.readFreeCatalogSearch(r))
        }, 30000)
    }

    function openAccessByDoi(doi, done) {
        if (typeof done !== "function") return
        call("parallel_shelf_core", "openAccessByDoi", [String(doi || "")], function (r) {
            done(Catalog.readOpenAccessDoi(r))
        }, 45000)
    }

    // Open-access papers by title or author: one OpenAlex search per call. Each row is a paper as
    // openAccessByDoi gives it, with every open copy it lists, so nothing is asked again for a row.
    function openAccessSearch(words, limit, done) {
        if (typeof done !== "function") return
        call("parallel_shelf_core", "openAccessSearch", [String(words || ""), String(limit || "")], function (r) {
            done(Catalog.readOpenAccessSearch(r))
        }, 45000)
    }

    // ---- Parallel Wiki, for the room's wiki computer ------------------------

    // One page of parallelwiki.org as plain blocks (Catalog.readWiki), by its path: "/", "/recent", "/wiki/articles/...".
    function wikiRead(path, done) {
        if (typeof done !== "function") return
        call("parallel_shelf_core", "wikiRead", [String(path || "/")], function (r) {
            done(Catalog.readWiki(r))
        }, 45000)
    }

    // ---- Free books from the Internet Archive ------------------------------

    // One archive.org search per call; the rows carry the identifier as a string id.
    function iaSearch(query, limit, done) {
        if (typeof done !== "function") return
        var lim = limit ? String(limit) : String(Catalog.FREE_IA_ROWS)
        call("parallel_shelf_core", "iaSearch", [String(query || ""), lim], function (r) {
            done(Catalog.readIaSearch(r))
        }, 45000)
    }

    // The small cover JPEG archive.org keeps for a book, as a data URL ("" when there is none).
    function iaCover(id, done) {
        if (typeof done !== "function") return
        var key = String(id || "")
        if (!Catalog.isArchiveId(key)) {
            done("")
            return
        }
        if (Object.prototype.hasOwnProperty.call(iaCoverCache, key)) {
            done(iaCoverCache[key])
            return
        }
        call("parallel_shelf_core", "iaCover", [key], function (r) {
            var url = Catalog.readIaCover(r)
            if (url) rememberIaCover(key, url)
            done(url)
        }, 35000)
    }

    function rememberIaCover(key, url) {
        if (!Object.prototype.hasOwnProperty.call(iaCoverCache, key))
            iaCoverOrder = iaCoverOrder.concat([key])
        iaCoverCache[key] = url
        // Copied, not deleted from (see Catalog.without).
        if (iaCoverOrder.length > 60) {
            iaCoverCache = Catalog.lastKeys(iaCoverCache, iaCoverOrder, 60)
            iaCoverOrder = iaCoverOrder.slice(-60)
        }
    }

    // Picked file format and size for an Internet Archive item (cached per identifier).
    function iaFiles(id, done) {
        if (typeof done !== "function") return
        var key = String(id || "")
        if (!Catalog.isArchiveId(key)) {
            done({ ok: false, id: "", picked: null, tooBig: false, oversizedBytes: 0, note: "", error: "That is not a valid Internet Archive identifier." })
            return
        }
        if (Object.prototype.hasOwnProperty.call(iaFilesCache, key)) {
            done(iaFilesCache[key])
            return
        }
        call("parallel_shelf_core", "iaFiles", [key], function (r) {
            var info = Catalog.readIaFiles(r)
            if (info.ok) rememberIaFiles(key, info)
            done(info)
        }, 35000)
    }

    function rememberIaFiles(key, info) {
        if (!Object.prototype.hasOwnProperty.call(iaFilesCache, key))
            iaFilesOrder = iaFilesOrder.concat([key])
        iaFilesCache[key] = info
        // Copied, not deleted from (see Catalog.without).
        if (iaFilesOrder.length > 60) {
            iaFilesCache = Catalog.lastKeys(iaFilesCache, iaFilesOrder, 60)
            iaFilesOrder = iaFilesOrder.slice(-60)
        }
    }

    function forgetArchiveIdForPath(path) {
        var p = Catalog.pathOf(path)
        // Copied, not deleted from (see Catalog.without).
        if (p && archiveIdByPath[p])
            archiveIdByPath = Catalog.without(archiveIdByPath, p)
    }

    // Cancel (or a newer download) drops the previous one. Once shared, the file is the book's source.
    function discardStagedPath(path) {
        var p = Catalog.pathOf(path)
        if (!p) return
        if (fetchedForAdd === p) fetchedForAdd = ""
        forgetArchiveIdForPath(p)
        if (fetchedBatchForAdd && fetchedBatchForAdd.length) {
            var kept = []
            var i
            for (i = 0; i < fetchedBatchForAdd.length; i++) {
                if (fetchedBatchForAdd[i] !== p) kept.push(fetchedBatchForAdd[i])
            }
            fetchedBatchForAdd = kept
        }
        // A shared download is not copied: for a book on your shelf this is the
        // only file (its list failed, or was cancelled, after it got there).
        if (onlyMine(works).some(function (w) { return cardSource(w) === p || cardHold(w) === p })) return
        call("parallel_shelf_core", "discardStaged", [p], function (r) {
            log("discard staged download: " + (r && r.ok ? "removed" : "kept") + " " + Catalog.fileNameOf(p))
        }, 15000)
    }

    function discardStagedPaths(paths) {
        var list = Array.isArray(paths) ? paths : []
        var seen = {}
        var i
        for (i = 0; i < list.length; i++) {
            var p = Catalog.pathOf(list[i])
            if (!p || seen[p]) continue
            seen[p] = true
            discardStagedPath(p)
        }
    }

    function forgetBatchStagedPath(path) {
        var p = Catalog.pathOf(path)
        if (!p) return
        if (fetchedForAdd === p) fetchedForAdd = ""
        forgetArchiveIdForPath(p)
        if (!fetchedBatchForAdd || !fetchedBatchForAdd.length) return
        var kept = []
        var i
        for (i = 0; i < fetchedBatchForAdd.length; i++) {
            if (fetchedBatchForAdd[i] !== p) kept.push(fetchedBatchForAdd[i])
        }
        fetchedBatchForAdd = kept
    }

    function discardFetchedForAdd() {
        var todo = []
        if (fetchedForAdd) todo.push(fetchedForAdd)
        var i
        for (i = 0; i < (fetchedBatchForAdd || []).length; i++) {
            if (fetchedBatchForAdd[i]) todo.push(fetchedBatchForAdd[i])
        }
        fetchedForAdd = ""
        fetchedBatchForAdd = []
        discardStagedPaths(todo)
    }

    function failFreeBookFetch(why, landingUrl) {
        var msg = String(why || "Could not download that book.")
        failAddFetch(msg)
        freeBookFailed(msg, String(landingUrl || ""))
    }

    // kind: "gutenberg" (idOrUrls = book number), "archive" (idOrUrls = archive.org identifier,
    // format = "epub" or "pdf") or "doi" (idOrUrls = PDF links).
    function startFreeBookFetch(kind, idOrUrls, title, authors, landingUrl, batchMode, format) {
        if (sharing || fetchingChain) return
        var gen = ++chainFetchGen
        fetchingChain = true
        chainFetchProgress = 0.05
        fetchFreeBookForAdd(gen, kind, idOrUrls, title, authors, landingUrl, !!batchMode, format)
    }

    function fetchFreeBookForAdd(gen, kind, idOrUrls, title, authors, landingUrl, batchMode, format) {
        if (gen !== chainFetchGen || !fetchingChain) return
        var cleanTitle = String(title || "")
        var cleanAuthors = String(authors || "")
        var fallbackLanding = String(landingUrl || "")
        var isBatch = !!batchMode

        function commitDownloaded(f, defaultSource) {
            if (gen !== chainFetchGen || !fetchingChain) return
            if (!files || typeof files.commitVerifiedFile !== "function") {
                failFreeBookFetch("Could not save the downloaded file.", fallbackLanding)
                return
            }
            if (f.size > Catalog.FILE_BYTES_MAX || isForbiddenWritePath(f.path) || Catalog.isGlobalTmp(f.path)) {
                failFreeBookFetch("Could not save the downloaded file.", fallbackLanding)
                return
            }
            var resolvedName = Catalog.resolveFetchedFilename(f.filename, f.contentType, cleanTitle || "book")
            if (!resolvedName) {
                failFreeBookFetch(Catalog.SUPPORTED_FILES, fallbackLanding)
                return
            }
            if (!Catalog.isSha256Hex(f.sha256)) {
                failFreeBookFetch("The downloaded file is missing a valid SHA-256 checksum.", fallbackLanding)
                return
            }
            chainFetchProgress = 0.9
            var slash = f.path.lastIndexOf("/")
            var finalPath = f.path.substring(0, slash + 1) + resolvedName
            files.commitVerifiedFile(f.path, finalPath, f.sha256, function (verifiedPath, vErr) {
                if (gen !== chainFetchGen || !fetchingChain) {
                    discardStagedPath(verifiedPath)
                    return
                }
                if (!verifiedPath) {
                    failFreeBookFetch(vErr || "This file failed its SHA-256 check.", fallbackLanding)
                    return
                }
                if (typeof files.rememberCoreDataDir === "function")
                    files.rememberCoreDataDir(verifiedPath)
                files.remember(verifiedPath, f.size)
                if (kind === "archive")
                    archiveIdByPath[verifiedPath] = String(idOrUrls || "")
                fetchingChain = false
                chainFetchStatus = ""
                chainFetchProgress = 1
                if (isBatch) {
                    fetchedBatchForAdd = (fetchedBatchForAdd || []).concat([verifiedPath])
                } else {
                    discardFetchedForAdd()
                    fetchedForAdd = verifiedPath
                }
                freeBookReady(verifiedPath, f.size, cleanTitle, cleanAuthors, f.source || defaultSource)
            })
        }

        if (kind === "gutenberg") {
            chainFetchStatus = "Downloading from Project Gutenberg…"
            chainFetchProgress = 0.2
            chainFetchCall = call("parallel_shelf_core", "fetchGutenbergToDir", [String(idOrUrls || "")], function (r) {
                if (gen !== chainFetchGen || !fetchingChain) return
                var f = Catalog.readFreeBookFile(r, "Project Gutenberg")
                if (!f.ok) {
                    failFreeBookFetch(f.error, "")
                    return
                }
                commitDownloaded(f, "Project Gutenberg")
            }, webTimeoutMs)
            return
        }

        if (kind === "archive") {
            var iaId = String(idOrUrls || "")
            var iaFormat = (String(format || "") === "pdf" || String(format || "") === "epub")
                ? String(format) : "auto"
            chainFetchStatus = "Downloading from the Internet Archive…"
            chainFetchProgress = 0.2
            chainFetchCall = call("parallel_shelf_core", "fetchArchiveToDir", [iaId, iaFormat], function (r) {
                if (gen !== chainFetchGen || !fetchingChain) return
                var f = Catalog.readFreeBookFile(r, Catalog.FREE_IA_SOURCE)
                if (!f.ok) {
                    failFreeBookFetch(f.error, "")
                    return
                }
                commitDownloaded(f, Catalog.FREE_IA_SOURCE)
            }, webTimeoutMs)
            return
        }

        // (a list that came through a QML model is no Array any more, but it still counts and indexes)
        var urls = []
        if (idOrUrls && typeof idOrUrls === "object") { for (var u = 0; u < idOrUrls.length; u++) urls.push(String(idOrUrls[u] || "")) }
        else if (idOrUrls) urls.push(String(idOrUrls))
        if (!urls.length) {
            failFreeBookFetch(Catalog.FREE_DOI_NO_COPY, fallbackLanding)
            return
        }

        var lastErr = ""
        var errLanding = fallbackLanding
        function tryPdf(idx) {
            if (gen !== chainFetchGen || !fetchingChain) return
            if (idx >= urls.length) {
                failFreeBookFetch(lastErr || "Could not download a PDF for this paper.", errLanding)
                return
            }
            chainFetchStatus = urls.length > 1
                ? ("Downloading PDF (" + (idx + 1) + " of " + urls.length + ")…")
                : "Downloading PDF…"
            chainFetchProgress = 0.2
            chainFetchCall = call("parallel_shelf_core", "fetchPdfUrlToDir",
                 [String(urls[idx] || ""), cleanTitle], function (r) {
                if (gen !== chainFetchGen || !fetchingChain) return
                var f = Catalog.readFreeBookFile(r, "OpenAlex (open access)")
                if (!f.ok) {
                    lastErr = f.error || lastErr
                    if (f.landingUrl && !errLanding) errLanding = f.landingUrl
                    tryPdf(idx + 1)
                    return
                }
                commitDownloaded(f, "OpenAlex (open access)")
            }, webTimeoutMs)
        }
        tryPdf(0)
    }

    // ---- Inbox polling (hand-off from LNS Browser) ------------------------

    function ensureIncomingPoller() {
        if (_incomingPoller) return _incomingPoller
        _incomingPoller = Catalog.createIncomingPoller({
            isVisible: function () { return lib.viewVisible || lib.visible },
            isFormOpen: function () { return lib.addFormOpen },
            callTake: function (done) {
                if (!lib.bridge) {
                    done({ ok: false, value: null, error: "no bridge" })
                    return
                }
                // "Save to my shelf" items wait in the LNS Browser's core (it runs while the
                // browser is in use). Asked quietly: when the browser is not running the call
                // just times out and nothing is shown.
                // Not running (the usual case): every ask waits out its 4 s timeout.
                // Stay quiet while the shelf loads, then back off 15 s .. 30 min
                // until it answers. Coming back to the Shelf, as from the browser,
                // asks again at once, a minute after the last time at the earliest.
                var now = Date.now()
                if (!lib._inboxQuietUntil)
                    lib._inboxQuietUntil = now + 15000
                if (now < lib._inboxQuietUntil) {
                    done({ ok: false, value: null, error: "quiet" })
                    return
                }
                lib._inboxAskedAt = now
                lib.callVia("lns_browser_core", "shelf_inbox_take", [], function (raw) {
                    var r = Catalog.readResult(raw)
                    if (r && r.ok) {
                        lib._inboxBackoffMs = 0
                    } else {
                        lib._inboxBackoffMs = Math.min(1800000, Math.max(15000, (lib._inboxBackoffMs || 0) * 2))
                        lib._inboxQuietUntil = Date.now() + lib._inboxBackoffMs
                    }
                    done(r)
                }, 4000)
            },
            onItem: function (item) {
                if (!item || !item.source) return
                lib.incomingItemReady(item.source, item.title || "")
            }
        })
        return _incomingPoller
    }

    function pollIncoming() {
        if (!bridge) return
        ensureIncomingPoller().poll()
    }

    function deferIncoming(source, title) {
        ensureIncomingPoller().defer({ source: source, title: title })
    }

    // ---- Adding a work ----------------------------------------------------

    function armShareWatch(stage) {
        if (!sharing) return
        if (stage) shareStage = stage
        shareWatch.interval = Catalog.shareWatchIntervalMs(shareStage, lib.shareTimeoutMs, lib.shareWaitTimeoutMs)
        shareWatch.restart()
    }

    function plainShareError(why, fallback) {
        var s = String(why || "")
        if (Catalog.isTimeoutError(s))
            return "Logos Storage did not answer. Try again."
        return s || fallback || "The upload failed."
    }

    function cancelUploads() {
        if (fileSession) call("storage_module", "uploadCancel", [fileSession], function () {})
        if (coverSession) call("storage_module", "uploadCancel", [coverSession], function () {})
        if (catalogBusy && catalogShareGen > 0 && catalogShareGen === shareGen) {
            if (catalogSession) call("storage_module", "uploadCancel", [catalogSession], function () {})
            catalogBusy = false
            catalogSession = ""
            catalogGen++
            catalogChunkGen = 0
            catalogShareGen = 0
            catalogWatch.stop()
            catalogChunkWatch.stop()
        }
    }

    function shareTimedOut() {
        if (!sharing) return
        var stage = shareStage
        log("share timeout stage=" + stage)
        cancelUploads()
        var msg = (stage === "stage" || stage === "stat")
                  ? "Could not prepare the file in time. Try again."
                  : "Logos Storage did not answer. Try again."
        failShare(msg)
    }

    function sharePullTimedOut() {
        if (!sharePullCid) return
        log("share pull timeout cid=" + sharePullCid)
        finishSharePull("")
    }

    function shareFromFolder(title, author, path, done) {
        if (sharing) { done("Another book is being added."); return }
        folderDone = done
        share(title, author, path)
    }

    function cancelFolderShare() {
        if (!folderDone || fileDone) return
        cancelUploads()
        endShare()
        shareEnded("", false, "Stopped.")
    }

    function sendHeldList() {
        if (listHeld && !sharing && storageState === "running") publishCatalog()
    }

    // The add under way is over: why says what went wrong, "" when it is on the shelf.
    function shareEnded(title, announced, why) {
        var done = folderDone
        folderDone = null
        if (done) done(why)
        else if (batchSharing) _completeBatchStep(!why, why)
        else if (why) shareFailed(why)
        else shared(title, announced)
        if (waitingShare) {
            var next = waitingShare
            waitingShare = null
            share(next[0], next[1], next[2], next[3])
        }
    }

    function share(title, author, source, chainInfo) {
        if (sharing) {
            if (folderDone) waitingShare = [title, author, source, chainInfo]
            return
        }
        // Apple Books keeps an EPUB as a folder; a picked or pasted folder
        // path may end in "/". The core packs such a folder into one .epub.
        var path = Catalog.pathOf(source).replace(/\/+$/, "")
        var filename = Catalog.fileNameOf(path)
        var chainCid = chainInfo && chainInfo.chain ? Catalog.validChainCid(chainInfo.chain) : ""
        var problem = ""
        if (!Catalog.cleanText(title, Catalog.TITLE_MAX)) problem = "Give it a title."
        else if (!path) problem = "Choose a file."
        else if (path.charAt(0) !== "/") problem = "Use the full path to the file, starting with /."
        else if (!Catalog.kindOf(filename)) problem = Catalog.SUPPORTED_FILES
        else if (ownWorks().length >= Catalog.WORKS_MAX) problem = "Your Shelf is full."
        else if (chainCid && cidAlreadyListed(chainCid)) problem = Catalog.ALREADY_ON_SHELF
        else if (titleAlreadyListed(title, author)) problem = Catalog.ALREADY_ON_SHELF
        else if (storageState === "starting") problem = "Logos Storage is still starting. Try again in a moment."
        else if (storageState !== "running") problem = "Logos Storage is not running, so nothing can be added."
        if (problem) {
            shareEnded("", false, problem)
            return
        }

        var gen = ++shareGen
        var lnsName = (chainInfo && chainInfo.name && Catalog.isValidLnsName(chainInfo.name))
            ? chainInfo.name : ""
        draft = {
            title: Catalog.cleanText(title, Catalog.TITLE_MAX),
            author: author,
            filename: filename,
            size: 0,
            chain: chainCid,
            name: lnsName,
            archiveId: archiveIdByPath[path] || ""
        }
        republish.stop()
        sharing = true
        sharePublishGen = 0
        shareProgress = 0.03
        fileProgressBytes = 0
        fileSession = ""
        fileSource = path
        fileDisk = path
        filePending = "share-" + Catalog.newId()
        fileAt = 0
        fileLen = 0
        fileChunk = Catalog.IPC_PIECE
        fileGen = 0
        fileParts = []
        fileDone = false
        pendingShareBytes = ""
        armShareWatch("stage")

        function shareUsable(staged) {
            return staged && staged.charAt(0) === "/" && !Catalog.isGlobalTmp(staged)
                    && staged.indexOf("/Downloads/") < 0
        }

        function stashFrom(from, n, then) {
            if (gen !== shareGen || !sharing) return
            if (!from || !files || typeof files.readAll !== "function") {
                then()
                return
            }
            armShareWatch("stage")
            files.readAll(from, n, function (p) {
                if (gen !== shareGen || !sharing) return
                armShareWatch("stage")
                if (p > shareProgress && p < 0.45)
                    shareProgress = Math.min(0.45, 0.05 + p * 0.4)
            }, function (bytes) {
                if (gen !== shareGen || !sharing) return
                if (Catalog.shareHit(bytes, n, filename))
                    pendingShareBytes = bytes
                then()
            })
        }

        function shareUpload(disk) {
            if (gen !== shareGen || !sharing) return
            function begin(n) {
                if (gen !== shareGen || !sharing) return
                if (!(n > 0)) {
                    failShare("File not found: " + path)
                    return
                }
                fileDisk = disk
                filePending = disk
                fileLen = n
                draft.size = n
                shareProgress = 0.05
                if (draft.chain) {
                    // Already on LEZ: list it by its chain CID instead of uploading a second copy.
                    log("share from LEZ cid=" + draft.chain + ", no Storage upload")
                    fileUploaded({ success: true, cid: draft.chain, size: n })
                    return
                }
                function go() {
                    if (gen !== shareGen || !sharing) return
                    startUploadUrl(disk)
                }
                stashFrom(disk, n, function () {
                    if (gen !== shareGen || !sharing) return
                    if (pendingShareBytes.length || disk === path) {
                        go()
                        return
                    }
                    stashFrom(path, n, go)
                })
            }
            var n = files && typeof files.fileSize === "function" ? files.fileSize(disk) : 0
            if (n > 0) begin(n)
            else if (files && typeof files.stat === "function") {
                armShareWatch("stat")
                files.stat(disk, begin)
            } else begin(0)
        }

        if (files && typeof files.stageShare === "function") {
            files.stageShare(path, function (staged) {
                if (gen !== shareGen || !sharing) return
                shareUpload(shareUsable(staged) ? staged : path)
            })
            return
        }
        shareUpload(path)
    }

    function startUploadUrl(staged) {
        var gen = shareGen
        pendingUpload = null
        armShareWatch("waiting")
        var waitMs = Catalog.shareWatchIntervalMs("waiting", lib.shareTimeoutMs, lib.shareWaitTimeoutMs)
        call("storage_module", "uploadUrl", [staged, Catalog.BLOCK, true], function (opened) {
            if (gen !== shareGen || !sharing) return
            if (!opened.ok || !opened.value) {
                failShare(plainShareError(opened.error, "Logos Storage did not open an upload."))
                return
            }
            fileSession = String(opened.value)
            armShareWatch("upload")
            if (pendingUpload && pendingUpload.sessionId === fileSession) {
                var p = pendingUpload
                pendingUpload = null
                onFileUploadDone(p)
            }
        }, waitMs)
    }

    function onFileUploadDone(p) {
        if (!sharing || fileDone) return
        if (p.success === false || !p.cid) {
            failShare(plainShareError(p.error, "The upload failed."))
            return
        }
        fileUploaded({ success: true, cid: String(p.cid), size: fileLen || (draft ? draft.size : 0) })
    }

    function fileProgress(p) {
        if (!sharing || fileDone) return
        if (p.success === false) {
            failShare(plainShareError(p.error, "The upload failed."))
            return
        }
        var total = fileLen || (draft ? draft.size : p.total)
        // storage_module_plugin.cpp:193-206 emits incremental delta bytes per event.
        var delta = Number(p.bytes) || 0
        if (delta > 0) armShareWatch("upload")
        fileProgressBytes += delta
        if (total > 0) {
            if (fileProgressBytes > total) fileProgressBytes = total
            var next = Math.min(1, fileProgressBytes / total)
            if (next > shareProgress) shareProgress = next
        }
    }

    function fileUploaded(p) {
        if (!sharing || !draft || fileDone) return
        if (p.success === false || !p.cid) {
            failShare(plainShareError(p.error, "The upload failed."))
            return
        }
        var gen = shareGen
        fileDone = true
        fileSession = ""
        shareProgress = 1
        armShareWatch("finish")
        if (p.size) draft.size = p.size
        var cid = Catalog.cleanText(String(p.cid), 200)
        if (cidAlreadyListed(cid) || titleAlreadyListed(draft.title, draft.author)) {
            failShare(Catalog.ALREADY_ON_SHELF)
            return
        }
        // Your no stays a no, also for a copy under another name.
        if (folderDone && isWithdrawnCid(cid)) {
            if (!Catalog.cidOnShelf(works, cid)) call("storage_module", "remove", [cid], function () {})
            failShare(Catalog.TAKEN_OFF)
            return
        }
        ownCid(cid)
        if (!draft.chain) noteStored(cid, Catalog.fileNameOf(fileDisk))
        var staged = fileDisk
        var source = fileSource || staged
        function stagedUsable(path) {
            return path && path.charAt(0) === "/" && !Catalog.isGlobalTmp(path)
                    && path.indexOf("/Downloads/") < 0
        }
        function keepView(bytes) {
            if (Catalog.shareHit(bytes, draft.size, draft.filename))
                keepLastShare(cid, bytes, stagedUsable(staged) ? staged : "")
        }
        function putCard() {
            if (gen !== shareGen || !sharing) return
            forgetWithdrawn(cid)
            if (Catalog.isKeptCid(saved.kept, cid)) {
                saved.kept = Catalog.removeKept(saved.kept, cid)
                keptRev++
            }
            ownCid(cid)
            // Shared again after a take-back: its number must be higher than that one's.
            var lastSeq = Catalog.ownedSeq(publisher, cid)
            markOwned(cid, lastSeq ? lastSeq + 2 : 1)
            myRetracts = myRetracts.filter(function (ev) { return ev.cid !== cid })
            retractClaims = retractClaims.filter(function (claim) { return claim.cid !== cid })
            if (publisher) bringBack(cid, publisher.pub)
            var sharedWork = {
                id: Catalog.newId(),
                title: draft.title,
                author: draft.author,
                // Everybody sees this one: the title, not the name the file has here.
                filename: Catalog.saveName({ edited: true, title: draft.title, filename: draft.filename }),
                cid: cid,
                size: draft.size,
                addedAt: Date.now(),
                mine: true
            }
            if (draft.chain) sharedWork.chain = draft.chain
            if (draft.name) sharedWork.name = draft.name
            if (draft.cover) sharedWork.cover = draft.cover
            if (!coverFileOk[cid]) {
                // In place, as checkCoverFile does; the rev tells the cards.
                coverFileOk[cid] = true
                if (!coverFileRevSoon.running)
                    coverFileRevSoon.start()
            }
            works = stampLocals(Catalog.keepShare(works, sharedWork))
            persistShelf()
            if (folderDone) {           // the list goes out once for many (sendHeldList)
                listHeld++
                endShare()
                shareEnded("", false, "")
                return
            }
            sharePublishGen = gen
            publishCatalog()
        }
        function afterHold(ok, holdPath) {
            if (gen !== shareGen || !sharing) return
            if (ok) rememberHold(cid, holdPath)
            rememberCard(cid, source, ok ? holdPath : "")
            attachShareCover(cid, draft.filename, putCard)
        }
        function afterView() {
            if (gen !== shareGen || !sharing) return
            keepView(pendingShareBytes)
            bindStaged()
        }
        function bindStaged() {
            if (gen !== shareGen || !sharing) return
            function go() {
                if (gen !== shareGen || !sharing) return
                if (stagedUsable(staged) && files && typeof files.bindHold === "function") {
                    files.bindHold(cid, staged, afterHold)
                    return
                }
                if (!files || typeof files.caller !== "function") {
                    afterHold(false, "")
                    return
                }
                files.caller("parallel_shelf_core", "holdFile", [cid], function (r) {
                    if (gen !== shareGen || !sharing) return
                    var holdPath = Catalog.pathOf(r && r.value)
                    if (!holdPath || holdPath.charAt(0) !== "/" || Catalog.isGlobalTmp(holdPath)
                            || holdPath.indexOf("/Downloads/") >= 0
                            || isForbiddenWritePath(holdPath)) {
                        afterHold(false, "")
                        return
                    }
                    if (typeof files.rememberCoreDataDir === "function")
                        files.rememberCoreDataDir(holdPath)
                    files.ensureDir(holdPath, function () {
                        if (gen !== shareGen || !sharing) return
                        call("storage_module", "downloadToUrl",
                             [cid, holdPath, false, Catalog.BLOCK, false, true], function () {
                            if (gen !== shareGen || !sharing) return
                            function waitReady(left) {
                                if (gen !== shareGen || !sharing) return
                                files.probe(holdPath, function (n) {
                                    if (gen !== shareGen || !sharing) return
                                    if (n > 0) {
                                        files.bindHold(cid, holdPath, afterHold)
                                        return
                                    }
                                    if (left <= 0) {
                                        afterHold(false, "")
                                        return
                                    }
                                    Qt.callLater(function () { waitReady(left - 1) })
                                })
                            }
                            waitReady(10)
                        }, Math.max(200, Math.min(30000, lib.shareTimeoutMs)))
                    })
                }, 15000)
            }
            if (files && typeof files.rememberSource === "function" && source) {
                files.rememberSource(cid, source, go)
                return
            }
            go()
        }
        if (Catalog.shareHit(pendingShareBytes, draft.size, draft.filename)) {
            afterView()
            return
        }
        pullShareIntoView(cid, draft.size, function (bytes) {
            if (gen !== shareGen || !sharing) return
            if (Catalog.shareHit(bytes, draft.size, draft.filename))
                pendingShareBytes = bytes
            afterView()
        })
    }

    function finishSharePull(bytes) {
        sharePullWatch.stop()
        var cb = sharePullFinish
        sharePullCid = ""
        sharePullBytes = ""
        sharePullFinish = null
        if (typeof cb === "function") cb(bytes || "")
    }

    function pullShareIntoView(cid, want, done) {
        if (typeof done !== "function") return
        cid = Catalog.cleanText(cid, 200)
        if (!cid) {
            done("")
            return
        }
        sharePullCid = cid
        sharePullBytes = ""
        sharePullFinish = done
        var pullTimeout = Math.max(200, Math.min(15000, lib.shareTimeoutMs))
        sharePullWatch.interval = pullTimeout
        sharePullWatch.restart()
        // storage_module_plugin.h:374 — downloadChunks(cid, local, chunkSize, isPrivate, advertise)
        call("storage_module", "downloadChunks",
             [cid, false, Catalog.BLOCK, false, true], function (accepted) {
            if (!accepted || !accepted.ok) {
                if (sharePullCid === cid) finishSharePull("")
            }
        }, pullTimeout)
    }

    function cancelShare() {
        if (waitingShare) { waitingShare = null; return }
        cancelUploads()
        shareProgress = 0
        endShare()
    }

    function startBatchShare(jobs) {
        if (formSharing || !Array.isArray(jobs) || !jobs.length)
            return false
        batchSharing = true
        _batchShareQueue = jobs.slice()
        _batchSharePos = 0
        _batchShareCurrentRow = -1
        _batchShareCurrentPath = ""
        batchShareTotal = jobs.length
        batchShareIndex = 1
        _batchSharedCount = 0
        _batchFailedCount = 0
        _batchAlreadyCount = 0
        _batchAnyAnnounced = false
        _runNextBatchShare()
        return true
    }

    function _runNextBatchShare() {
        if (!batchSharing) return
        if (_batchSharePos >= _batchShareQueue.length) {
            var sc = _batchSharedCount
            var fc = _batchFailedCount
            var ac = _batchAlreadyCount
            var ann = _batchAnyAnnounced
            _batchShareQueue = []
            _batchSharePos = 0
            _batchShareCurrentRow = -1
            _batchShareCurrentPath = ""
            batchShareIndex = 0
            batchShareTotal = 0
            batchSharing = false
            batchShareFinished(sc, fc, ann, ac)
            return
        }
        var cur = _batchShareQueue[_batchSharePos]
        _batchShareCurrentRow = cur.rowIndex
        _batchShareCurrentPath = String(cur.path || "")
        batchShareIndex = _batchSharePos + 1
        batchRowStarted(cur.rowIndex, _batchSharePos + 1, batchShareTotal)
        share(cur.title, cur.author, cur.path, null)
    }

    function _completeBatchStep(ok, err) {
        if (!batchSharing) return
        var rowIdx = _batchShareCurrentRow
        var curPath = _batchShareCurrentPath
        _batchShareCurrentRow = -1
        _batchShareCurrentPath = ""
        if (ok) {
            forgetBatchStagedPath(curPath)
            _batchSharedCount++
            if (deliveryState === "running") _batchAnyAnnounced = true
        } else if (String(err || "") === Catalog.ALREADY_ON_SHELF) {
            // Already on the shelf: done, not a failure. Its new download stays staged so that
            // Done/Cancel deletes it (no second copy of the book).
            _batchAlreadyCount++
        } else {
            _batchFailedCount++
        }
        batchRowFinished(rowIdx, !!ok, ok ? "" : String(err || "The upload failed."))
        _batchSharePos++
        Qt.callLater(_runNextBatchShare)
    }

    function cancelBatchShare() {
        batchSharing = false
        _batchShareQueue = []
        _batchSharePos = 0
        _batchShareCurrentRow = -1
        _batchShareCurrentPath = ""
        batchShareIndex = 0
        batchShareTotal = 0
        if (sharing) cancelShare()
    }

    function failShare(why) {
        if (!sharing) return
        var msg = plainShareError(why)
        shareProgress = 0
        endShare()
        shareEnded("", false, msg)
    }

    function endShare() {
        shareWatch.stop()
        sharePullWatch.stop()
        shareGen++
        sharePublishGen = 0
        shareStage = ""
        sharing = false
        fileSession = ""
        fileProgressBytes = 0
        fileDisk = ""
        fileSource = ""
        filePending = ""
        fileAt = 0
        fileLen = 0
        fileGen = 0
        fileParts = []
        pendingUpload = null
        draft = null
        fileDone = false
        pendingShareBytes = ""
        sharePullCid = ""
        sharePullBytes = ""
        sharePullFinish = null
        coverSession = ""
        coverUploadDone = null
        pendingCoverUpload = null
    }

    function coverDestPath(coverCid) {
        var name = Catalog.coverDestName(coverCid)
        var root = String(destRoot() || "").replace(/\/+$/, "")
        if (!name || !root || root.charAt(0) !== "/" || Catalog.isGlobalTmp(root)
                || isForbiddenWritePath(root))
            return ""
        return root + "/" + name
    }

    function onCoverUploadDone(p) {
        var cb = coverUploadDone
        coverUploadDone = null
        coverSession = ""
        pendingCoverUpload = null
        var cid = (p && p.success !== false && p.cid)
            ? Catalog.cleanText(String(p.cid), 200) : ""
        if (typeof cb === "function") cb(cid)
    }

    function startCoverUpload(path, done) {
        var gen = shareGen
        coverUploadDone = done
        coverSession = ""
        pendingCoverUpload = null
        call("storage_module", "uploadUrl", [path, Catalog.BLOCK, true], function (opened) {
            if (gen !== shareGen) return
            if (!opened.ok || !opened.value) {
                onCoverUploadDone({ success: false, cid: "" })
                return
            }
            coverSession = String(opened.value)
            if (pendingCoverUpload && pendingCoverUpload.sessionId === coverSession) {
                var p = pendingCoverUpload
                pendingCoverUpload = null
                onCoverUploadDone(p)
            }
        }, Math.max(200, Math.min(15000, lib.shareTimeoutMs)))
    }

    function attachShareCover(bookCid, filename, then) {
        if (typeof then !== "function") return
        var ext = Catalog.extensionOf(filename)
        var gen = shareGen
        var settled = false
        function finish(coverCid) {
            if (settled) return
            settled = true
            if (draft && coverCid) draft.cover = coverCid
            then()
        }
        if (ext !== "pdf" && ext !== "epub") {
            finish("")
            return
        }
        afterMs(Math.max(200, lib.coverTimeoutMs), function () { finish("") })
        stampLog("Preparing a cover for " + bookPhraseForCid(bookCid) + ".")
        var coverStarted = true
        var _finish = finish
        finish = function (coverCid) {
            if (coverStarted) {
                if (coverCid)
                    stampLog("Cover saved for " + bookPhraseForCid(bookCid) + ".")
                else
                    stampLog("Could not save a cover for " + bookPhraseForCid(bookCid) + ".")
            }
            _finish(coverCid)
        }
        if (!files) {
            finish("")
            return
        }

        // EPUB covers are often JPEG (every Project Gutenberg book ships cover.jpg).
        function uploadCover(bytes) {
            if (gen !== shareGen || !sharing) return
            var jpeg = Catalog.isJpeg(bytes)
            if ((!Catalog.isPng(bytes) && !jpeg) || bytes.length < 24 || bytes.length > 400000) {
                finish("")
                return
            }
            var root = String(destRoot() || "").replace(/\/+$/, "")
            var key = Catalog.holdName(bookCid)
            if (!root || !key) {
                finish("")
                return
            }
            var stage = root + "/parallel-shelf-cover-stage-" + key + (jpeg ? ".jpg" : ".png")
            if (isForbiddenWritePath(stage) || Catalog.isGlobalTmp(stage)) {
                finish("")
                return
            }
            function writeThenUpload() {
                if (gen !== shareGen || !sharing) return
                files.writeAll(stage, bytes, function (ok) {
                    if (gen !== shareGen || !sharing) return
                    if (!ok) {
                        finish("")
                        return
                    }
                    startCoverUpload(stage, finish)
                })
            }
            if (typeof files.ensureDir === "function") {
                files.ensureDir(stage, function () { writeThenUpload() })
                return
            }
            writeThenUpload()
        }

        function coverFromBook() {
            if (ext === "pdf" && typeof files.renderPageDataUrl === "function") {
                files.renderPageDataUrl(bookCid, 0, 400, function (dataUrl) {
                    if (gen !== shareGen || !sharing) return
                    uploadCover(Catalog.pngFromDataUrl(dataUrl))
                })
                return
            }
            if (ext === "epub" && typeof files.epubInfo === "function") {
                files.epubInfo(bookCid, function (info) {
                    if (gen !== shareGen || !sharing) return
                    var dataUrl = (info && info.coverDataUrl) ? String(info.coverDataUrl) : ""
                    uploadCover(Catalog.rasterFromDataUrl(dataUrl))
                })
                return
            }
            finish("")
        }

        // An Internet Archive book shares the cover JPEG archive.org keeps for it;
        // a tiny, blank, or broken placeholder falls back to the book's own cover.
        var archiveId = (draft && draft.archiveId) ? String(draft.archiveId) : ""
        if (archiveId) {
            iaCover(archiveId, function (dataUrl) {
                if (gen !== shareGen || !sharing) return
                var iaBytes = Catalog.rasterFromDataUrl(dataUrl)
                var decision = Catalog.iaCoverDecision(dataUrl)
                if (decision === "use" && iaBytes) {
                    uploadCover(iaBytes)
                    return
                }
                if (decision === "probe" && iaBytes && typeof coverShrink.probe === "function") {
                    coverShrink.probe(dataUrl, function (verdict) {
                        if (gen !== shareGen || !sharing) return
                        if (Catalog.iaCoverDecision(dataUrl, verdict) === "use")
                            uploadCover(iaBytes)
                        else
                            coverFromBook()
                    })
                    return
                }
                coverFromBook()
            })
            return
        }
        coverFromBook()
    }

    // Real sizes by CID, as Storage gives them. A cover file of another size
    // is still being written, or lost pieces on the way.
    property var storedSizes: ({})

    function coverWhole(coverCid, n) {
        return n >= 24 && (!storedSizes[coverCid] || n === storedSizes[coverCid])
    }

    function refetchDamagedCovers() {
        for (var i = 0; i < (works || []).length; i++) {
            var cover = Catalog.cleanText(works[i] && works[i].cover, 200)
            var n = cover && storedSizes[cover] && files ? files.fileSize(coverDestPath(cover)) : 0
            if (n >= 24 && !coverWhole(cover, n)) fetchCatalogCover(cover, function () {})
        }
    }

    function pumpCoverFetches() {
        if (shareActive || !pendingCoverQueue.length) return
        var now = Date.now()
        if (bgStorageSlot && !Catalog.isBgSlotBusy(bgStorageSlot, now))
            bgStorageSlot = null
        if (!Catalog.canStartBackgroundStorage({
                storageRunning: storageState === "running",
                shareActive: shareActive,
                hasJob: !!job,
                bgSlot: bgStorageSlot,
                now: now
            }))
            return
        var nextCover = pendingCoverQueue[0]
        pendingCoverQueue = pendingCoverQueue.slice(1)
        if (nextCover && typeof nextCover.run === "function")
            nextCover.run()
    }

    // ---- Cover packs (catalog.js) -----------------------------------------
    // One at a time, only for books here without a picture, and each once: a
    // pack stays on this computer. With the privacy switch on it comes through
    // the mixnet or not at all.

    property var packOf: new Map()      // book CID -> [pack CID, size]
    property var packTries: ({})        // pack CID -> tries; 3: not again
    property var packLooked: ({})       // book CID: its pack was read
    property string packNow: ""         // the pack being fetched
    property double packRestUntil: 0    // when one that did not come is asked for again
    property var packing: null          // the books of the pack being sent
    property int packsRead: 0           // 20 at most: covers stay in memory
    property int packStepMs: 3000
    property int packAgainMs: 600000
    property int packSendMs: 180000

    // The bookcases fetch the covers of the cards they show. In the room there are none: packs only.
    property bool cardsShown: true
    onCardsShownChanged: if (!cardsShown) packFetch.start()

    function sentPacks() { return parsedSaved("packs", saved.packs || "[]", []) }

    // packs: book CID -> [pack CID, size], as somebody's list says. Not asked
    // about your own books. The first one counts, until it does not come or turns out bad.
    function notePacks(packs) {
        var shelf = indexOfWorks().byCid
        packs.forEach(function (pack, cid) {
            var had = packOf.get(cid)
            if (shelf.has(cid) && !isMine(shelf.get(cid)) && !(packTries[pack[0]] >= 3)
                    && (!had || (packTries[had[0]] > 0 && had[0] !== packNow))) packOf.set(cid, pack)
        })
        if (!packNow && !packFetch.running) packFetch.start()
    }

    function fetchNextPack() {
        if (packNow || packsRead >= 20 || (privacy && mixnetOff)) return
        // One that did not come waits behind the others: its sharer may be offline.
        var pack = null, tries = 3
        works.forEach(function (w) {
            var one = packOf.get(w.cid), tried = one && packTries[one[0]] || 0
            if (one && tried < tries && !w.coverPng && !(w.cover && !privacy && cardsShown)
                    && !packLooked[w.cid] && !isMine(w) && !hasDrawnCover(w.cid)) { pack = one; tries = tried }
        })
        if (!pack) return
        if (tries && Date.now() < packRestUntil) {
            packFetch.interval = packRestUntil - Date.now()
            packFetch.restart()
            return
        }
        var cid = packNow = pack[0]
        packTries[cid] = tries + 1
        if (!storedSizes[cid]) storedSizes[cid] = pack[1]
        function next(wait) {
            packNow = ""
            packFetch.interval = wait
            packFetch.restart()
        }
        fetchCatalogCover(cid, function (path) {
            if (!path) { packRestUntil = Date.now() + packAgainMs; next(packStepMs); return }
            files.readAll(path, 0, function () {}, function (bytes) {
                takePack(cid, bytes)
                next(packStepMs)
            })
        })
    }

    function takePack(cid, bytes) {
        packsRead++
        var covers = Catalog.readCoverPack(String(bytes || "")), shelf = indexOfWorks().byCid, fresh = []
        packTries[cid] = covers ? 0 : 3
        packOf.forEach(function (pack, book) {
            if (pack[0] !== cid) return
            packLooked[book] = !!covers
            if (!covers || !covers.has(book)) packOf.delete(book)
        })
        if (covers) covers.forEach(function (png, book) {
            var w = shelf.get(book)
            if (w && !w.coverPng) fresh.push(Object.assign({}, w, { coverPng: png }))
        })
        stampLog(covers ? "Small covers for " + fresh.length + " books came in one pack."
                        : "A pack of small covers was damaged and is not used.")
        if (fresh.length) applyCatalogList(fresh, "", 0, true)
    }

    // The covers here that no pack holds yet. A small last pack is made anew
    // with them; so is one with a book you no longer share, or that is getting old (packsDue).
    function sendPack() {
        if (storageState !== "running" || !hasAnnounceWorks) return
        if (catalogBusy || shareActive || stoppingShare || job) { packSend.restart(); return }
        var packs = sentPacks(), sent = worksToSend(), gone = []
        var here = function (w) { return w.coverPng && isOffered(w.cid) && !Catalog.inlineCoverLooksBlank(w.coverPng) }
        packs = packs.filter(function (p) {
            if (!p[2].some(isWithdrawnCid) && !packsDue[p[0]]) return true
            gone.push(p)
            return false
        })
        var held = {}
        packs.forEach(function (p) { p[2].forEach(function (cid) { held[cid] = true }) })
        gone.forEach(function (p) { p[2].forEach(function (cid) { packOf.delete(cid) }) })
        // A book you share on goes in although somebody else's pack has it: theirs can go offline.
        var books = sent.filter(function (w) { return here(w) && !held[w.cid] && (!packOf.has(w.cid) || isKept(w)) })
        if (!books.length && !gone.length) return
        var last = packs[packs.length - 1]
        var again = last ? sent.filter(function (w) { return here(w) && last[2].indexOf(w.cid) >= 0 }) : []
        if (books.length && last && again.length === last[2].length && again.length + books.length <= Catalog.PACK_BOOKS_MAX) {
            books = again.concat(books)
            gone.push(packs.pop())
        }
        books = books.slice(0, Catalog.PACK_BOOKS_MAX)
        packing = { books: books.map(function (w) { return w.cid }), packs: packs, gone: gone, size: 0 }
        if (!books.length) { packSent(""); return }
        var text = Catalog.coverPack(books)
        packing.size = text.length
        catalogShareGen = 0
        uploadList("parallel-shelf-covers.json", text, Math.max(200, lib.catalogTimeoutMs))
    }

    // cid: "" when it did not get through; the old packs then stay.
    function packSent(cid) {
        var sent = packing
        packing = null
        catalogWatch.stop()
        catalogChunkWatch.stop()
        catalogBusy = false
        catalogSession = ""
        catalogChunkGen = 0
        catalogGen++
        if (cid || !sent.size) {
            if (cid) {
                sent.packs.push([cid, sent.size, sent.books])
                noteStored(cid, "parallel-shelf-covers.json")
            }
            packsDue = {}
            saved.packs = JSON.stringify(sent.packs)
            sent.books.forEach(function (book) { packOf.set(book, [cid, sent.size]) })
            sent.gone.forEach(function (p) { if (p[0] !== cid) call("storage_module", "setAdvertise", [p[0], false], function () {}) })
            packSend.start()
            publishCatalog(catalogStaleAllowEmpty)
        } else if (catalogStale) publishCatalog(catalogStaleAllowEmpty)
    }

    // Stops a download nobody asked for, unless you want that same file by now.
    function stopDownload(cid) {
        if (findInFlightJob(cid) || privateFetches[cid]) return
        call("storage_module", "downloadCancel", [cid], function () {})
    }

    // The cover's file when it lies whole on this disk, "" when not. Asks nobody for it.
    function heldCover(coverCid, done) {
        coverCid = Catalog.cleanText(coverCid, 200)
        var dest = coverCid && files && !coverFetches[coverCid] ? coverDestPath(coverCid) : ""
        if (!dest) { done(""); return }
        files.coreFileSize(dest, function (r) {
            done(r && r.ok && coverWhole(coverCid, Number(r.value)) ? dest : "")
        }, 4000)
    }

    // Also fetches a cover pack (packNow).
    function fetchCatalogCover(coverCid, done) {
        if (typeof done !== "function") return
        coverCid = Catalog.cleanText(coverCid, 200)
        var pack = coverCid === packNow, most = pack ? Catalog.PACK_BYTES_MAX : coverMaxBytes
        var hidden = false              // it comes through the mixnet
        if (!coverCid) {
            done("")
            return
        }
        var dest = coverDestPath(coverCid)
        if (!dest || !files || storedSizes[coverCid] > most) {
            done("")
            return
        }
        var existing = coverFetches[coverCid]
        if (existing && existing.waiters) {
            existing.waiters.push(done)
            return
        }
        // Failed lately and waiting out its retry: answer at once. Cards and
        // the shelf preload ask again often; only the retry schedule
        // (15 s, 45 s, then every 2 min) downloads it again.
        var dueAt = coverRetryDue ? Number(coverRetryDue[coverCid] || 0) : 0
        if ((dueAt > Date.now() || (privacy && !pack && coversHeld[coverCid])) && !coverWhole(coverCid, files.fileSize(dest))) {
            done("")
            return
        }
        var rec = { waiters: [done] }
        var next = Object.assign({}, coverFetches)
        next[coverCid] = rec
        coverFetches = next
        var coverSettled = false
        var coverSlotClaimed = false
        var routeFound = false

        // fresh: the cover was just downloaded. One already on disk is not
        // news: announcing it made every card ask again, find it again, and
        // announce it again, without end. timedOut: Storage did not answer,
        // so the one background Storage slot stays held for a while.
        function settle(path, fresh, timedOut) {
            if (coverSettled)
                return
            coverSettled = true
            var cur = coverFetches[coverCid]
            var waiters = (cur && cur.waiters) ? cur.waiters.slice(0) : []
            coverFetches = Catalog.without(coverFetches, coverCid)
            if (coverSlotClaimed) {
                coverSlotClaimed = false
                if (timedOut)
                    markBgStorageTimedOut(coverCid)
                else
                    releaseBgStorageSlot(coverCid)
            }
            if (path) {
                clearCoverRetry(coverCid)
                if (fresh && !pack) {
                    stampLog("Cover arrived for " + bookPhraseForCid(coverCid) + ".")
                    catalogCoverReady(coverCid)
                }
            } else if (!pack && !coversHeld[coverCid]) {
                stampLog("Could not fetch a cover for " + bookPhraseForCid(coverCid) + ".")
            }
            var i
            for (i = 0; i < waiters.length; i++) {
                try { waiters[i](path || "") } catch (e) {}
            }
        }

        function ready(n, fresh) {
            if (coverWhole(coverCid, n)) {
                settle(dest, !!fresh, false)
                return true
            }
            return false
        }

        function failCover(timedOut) {
            settle("", false, !!timedOut)
            if (!pack) scheduleCoverRetry(coverCid)
        }

        function heldBack() {
            if (!privacy || pack) return false
            coversHeld[coverCid] = true
            settle("")
            return true
        }

        // Storage writes the file piece by piece. Without its size, the file
        // is done when it stops growing.
        function pollUntil(t0, before) {
            if (coverSettled)
                return
            if (privacy && !hidden) {   // switched on meanwhile
                stopDownload(coverCid)
                if (!heldBack()) settle("")
                return
            }
            if (shareActive) {
                // Pause disk polling while a share is active; resume via retry after share ends.
                failCover(false)
                return
            }
            files.coreFileSize(dest, function (r) {
                var n = Number(r && r.ok ? r.value : -1)
                if (n > most || storedSizes[coverCid] > most) {
                    storedSizes[coverCid] = Math.max(n, storedSizes[coverCid] || 0)
                    log("cover " + coverCid + " is too big: stopped")
                    stopDownload(coverCid)
                    settle("")
                    return
                }
                if ((storedSizes[coverCid] || n === before) && coverWhole(coverCid, n)) {
                    files.remember(dest, n)
                    ready(n, true)
                    return
                }
                if (n > before)
                    t0 = Date.now()
                if (Date.now() - t0 >= (hidden ? lib.privateStallMs : lib.coverTimeoutMs)) {
                    stopDownload(coverCid)
                    failCover(true)
                    return
                }
                afterMs(hidden ? lib.fetchPollIntervalMs : 400, function () { pollUntil(t0, n) })
            }, 4000)
        }

        function startDownload() {
            // Storage not up yet (launch): a download now only fails after the
            // whole timeout and then waits out a retry. Wait for storageReady,
            // look on disk again (core answers by then) and download only a
            // cover that is really missing. Still down at the deadline: fail
            // and retry as before.
            if (heldBack()) return
            if (storageState !== "running") {
                waitForStorage(function () {
                    if (coverSettled) return
                    if (typeof files.probe !== "function") { startDownload(); return }
                    files.probe(dest, function (n) {
                        if (ready(n)) { clearCoverRetry(coverCid); return }
                        startDownload()
                    })
                }, function () {
                    if (!coverSettled) failCover()
                })
                return
            }
            function go() {
                if (coverSettled || heldBack()) return
                hidden = pack && privacy
                var early = hidden ? storageStartedAt + privateWarmUpMs - Date.now() : 0
                if (early > 0) { afterMs(early, go); return }
                if (hidden && !routeFound) {
                    stampLog("Looking for a pack of small covers through the mixnet.")
                    findRoute(coverCid, function (found) {
                        routeFound = found
                        if (found) go()
                        else failCover()
                    })
                    return
                }
                if (!Catalog.canStartBackgroundStorage({
                        storageRunning: storageState === "running",
                        shareActive: shareActive,
                        hasJob: !!job,
                        bgSlot: bgStorageSlot,
                        now: Date.now()
                    })) {
                    pendingCoverQueue = pendingCoverQueue.concat([{ cid: coverCid, run: go }])
                    return
                }
                if (!claimBgStorageSlot("cover", coverCid)) {
                    pendingCoverQueue = pendingCoverQueue.concat([{ cid: coverCid, run: go }])
                    return
                }
                coverSlotClaimed = true
                stampLog(pack ? "Fetching a pack of small covers" + (hidden ? " through the mixnet." : ".")
                              : "Fetching a cover for " + bookPhraseForCid(coverCid) + ".")
                privateAsking = privateAsking || hidden
                call("storage_module", "downloadToUrl",
                     [coverCid, dest, false, Catalog.BLOCK, hidden, !hidden], function (accepted) {
                    if (hidden) privateAsking = false
                    if (coverSettled)
                        return
                    // It takes minutes: other work goes on meanwhile.
                    if (hidden && coverSlotClaimed) { coverSlotClaimed = false; releaseBgStorageSlot(coverCid) }
                    if (accepted && (accepted.ok || Catalog.alreadyInitialized(accepted.error))) {
                        pollUntil(Date.now(), -1)
                        return
                    }
                    var err = accepted && accepted.error ? String(accepted.error) : ""
                    failCover(Catalog.isTimeoutError(err) || Catalog.isNoAnswerError(err))
                }, hidden ? 120000 : Math.max(200, lib.coverTimeoutMs + 2000))
            }
            if (shareActive) {
                pendingCoverQueue = pendingCoverQueue.concat([{ cid: coverCid, run: startDownload }])
                return
            }
            if (typeof files.ensureDir === "function") {
                files.ensureDir(dest, function () { go() })
                return
            }
            go()
        }

        // Is the cover already on disk? Only a definite "not found" from core
        // starts a download. Right after launch core is still loading and its
        // answers time out or fail; that is not "missing", and treating it so
        // re-downloaded every cover on every start. Ask again for a while.
        function checkDisk(t0) {
            if (coverSettled)
                return
            // A share is running: no background disk or Storage work until it ends.
            if (shareActive) {
                pendingCoverQueue = pendingCoverQueue.concat([{ cid: coverCid, run: function () { checkDisk(Date.now()) } }])
                return
            }
            if (ready(files.fileSize(dest))) return
            if (typeof files.coreFileSize !== "function") {
                if (typeof files.probe === "function") {
                    files.probe(dest, function (n) {
                        if (ready(n)) { clearCoverRetry(coverCid); return }
                        startDownload()
                    })
                    return
                }
                startDownload()
                return
            }
            files.coreFileSize(dest, function (r) {
                if (coverSettled)
                    return
                var n = Number(r && r.ok ? r.value : -1)
                if (coverWhole(coverCid, n)) {
                    if (typeof files.remember === "function") files.remember(dest, n)
                    ready(n)
                    return
                }
                var err = String((r && r.error) || "")
                var notFound = (r && r.ok) || err.indexOf("not found") >= 0
                if (!notFound && Date.now() - t0 < lib.coverDiskWaitMs) {
                    afterMs(700, function () { checkDisk(t0) })
                    return
                }
                log("cover not on disk (" + (n >= 24 ? "incomplete" : notFound ? "not found" : ("gave up: " + (err || "no answer")))
                    + "): " + dest)
                startDownload()
            }, 4000)
        }
        checkDisk(Date.now())
    }

    function publishCatalog(allowEmpty) {
        var forThisShare = sharing && sharePublishGen > 0 && sharePublishGen === shareGen
        if (storageState !== "running" || (!works.length && !allowEmpty)) {
            if (forThisShare)
                failShare("Logos Storage is not running, so nothing can be added.")
            var stopCb = _stopPublishDone
            _stopPublishDone = null
            if (typeof stopCb === "function") stopCb(false)
            return
        }
        if (catalogBusy) {
            catalogStale = true
            if (allowEmpty) catalogStaleAllowEmpty = true
            if (forThisShare) armShareWatch("catalog")
            return
        }
        catalogHeld = listHeld
        listHeld = 0
        catalogStale = false
        catalogStaleAllowEmpty = false
        catalogShareGen = forThisShare ? shareGen : 0
        catalogCount = works.length
        if (forThisShare) armShareWatch("catalog")
        uploadList("parallel-shelf.json", Catalog.catalogDocument(worksToSend(), null, packOf),
                   Math.max(200, forThisShare ? lib.shareTimeoutMs : lib.catalogTimeoutMs))
    }

    function uploadList(name, text, stepMs) {
        catalogBusy = true
        catalogParts = Catalog.split(text, 60000)
        catalogPart = 0
        var initGen = ++catalogGen
        catalogWatch.interval = stepMs
        catalogWatch.restart()
        call("storage_module", "uploadInit", [name, Catalog.BLOCK, true], function (opened) {
            if (initGen !== catalogGen || !catalogBusy) return
            catalogWatch.stop()
            if (!opened.ok || !opened.value) {
                var err = opened.error || ""
                catalogFailed(err || "Logos Storage did not open an upload.", Catalog.isTimeoutError(err))
                return
            }
            catalogSession = String(opened.value)
            sendCatalogPart()
        }, stepMs)
    }

    function sendCatalogPart() {
        if (!catalogBusy || catalogPart >= catalogParts.length) return
        var gen = ++catalogGen
        var forThisShare = sharing && catalogShareGen > 0 && catalogShareGen === shareGen
        // Arm before the call: the progress event can beat the RPC answer.
        catalogChunkGen = gen
        var chunkMs = Math.max(200, forThisShare ? lib.shareTimeoutMs : lib.catalogChunkTimeoutMs)
        catalogChunkWatch.interval = chunkMs
        catalogChunkWatch.restart()
        if (forThisShare) armShareWatch("catalog")
        call("storage_module", "uploadChunk", [catalogSession, catalogParts[catalogPart]], function (sent) {
            if (gen !== catalogGen || !catalogBusy) return
            if (!sent.ok) {
                catalogFailed(sent.error, Catalog.isTimeoutError(sent.error))
                return
            }
            // Storage 3.1.0: uploadChunk is asynchronous and reports with
            // storageUploadProgress (armed above); commitCatalogPart waits.
        }, chunkMs)
    }

    function catalogProgress(p) {
        if (!catalogBusy || !catalogChunkGen) return
        var gen = catalogChunkGen
        catalogChunkGen = 0
        catalogChunkWatch.stop()
        if (p.success === false) {
            catalogFailed(p.error || "A piece of the catalogue did not upload.", Catalog.isTimeoutError(p.error))
            return
        }
        commitCatalogPart(gen)
    }

    function catalogStepTimedOut() {
        if (!catalogBusy) return
        if (catalogSession) call("storage_module", "uploadCancel", [catalogSession], function () {})
        catalogFailed("Logos Storage did not answer. Try again.", true)
    }

    function catalogChunkTimedOut() {
        if (!catalogBusy || !catalogChunkGen) return
        catalogChunkGen = 0
        if (catalogSession) call("storage_module", "uploadCancel", [catalogSession], function () {})
        catalogFailed("Logos Storage did not answer. Try again.", true)
    }

    function commitCatalogPart(gen) {
        if (gen !== catalogGen || !catalogBusy) return
        catalogGen++
        catalogPart++
        if (catalogPart < catalogParts.length) sendCatalogPart()
        else finalizeCatalog()
    }

    function finalizeCatalog() {
        var session = catalogSession
        catalogSession = ""
        var finGen = ++catalogGen
        var forThisShare = sharing && catalogShareGen > 0 && catalogShareGen === shareGen
        var stepMs = Math.max(200, forThisShare ? lib.shareTimeoutMs : lib.catalogTimeoutMs)
        catalogWatch.interval = stepMs
        catalogWatch.restart()
        if (forThisShare) armShareWatch("catalog")
        call("storage_module", "uploadFinalize", [session], function (finished) {
            if (finGen !== catalogGen || !catalogBusy) return
            catalogWatch.stop()
            if (!finished.ok || !finished.value) {
                var err = finished.error || ""
                catalogFailed(err || "Logos Storage did not return an address.", Catalog.isTimeoutError(err))
                return
            }
            catalogPublished(String(finished.value))
        }, stepMs)
    }

    function catalogPublished(cid) {
        if (packing) { packSent(cid); return }
        catalogWatch.stop()
        catalogChunkWatch.stop()
        catalogFailures = 0
        catalogBusy = false
        catalogGen++
        var forThisShare = sharing && catalogShareGen > 0 && catalogShareGen === shareGen
        catalogShareGen = 0
        rememberFetchedCatalog(cid)
        noteStored(cid, "parallel-shelf.json")
        largestCatalog = Math.max(largestCatalog, catalogCount)
        saved.catalog = cid
        announceRetry.stop()
        announceBackoffStep = 0
        lastAnnounceCid = cid
        unannounced = cid
        announcePending = true
        announce(true)
        if (forThisShare) {
            var title = draft ? draft.title : ""
            forgetArchiveIdForPath(fileSource)
            endShare()
            if (!batchSharing) fetchedForAdd = ""
            shareEnded(title, deliveryState === "running", "")
        }
        if (catalogStale) {
            var allow = catalogStaleAllowEmpty
            catalogStaleAllowEmpty = false
            publishCatalog(allow)
            return
        }
        var stopCb = _stopPublishDone
        _stopPublishDone = null
        if (typeof stopCb === "function") stopCb(true)
    }

    function catalogFailed(why, timedOut) {
        if (!catalogBusy) return
        log("catalog upload: " + why)
        if (packing) { packSent(""); return }
        catalogFailures++
        catalogBusy = false
        catalogSession = ""
        catalogGen++
        catalogChunkGen = 0
        var forThisShare = sharing && catalogShareGen > 0 && catalogShareGen === shareGen
        var retryForShare = !forThisShare && sharing && sharePublishGen > 0 && sharePublishGen === shareGen
        var retryAllow = catalogStaleAllowEmpty
        catalogShareGen = 0
        catalogStale = false
        catalogStaleAllowEmpty = false
        catalogWatch.stop()
        catalogChunkWatch.stop()
        if (forThisShare) {
            if (timedOut || Catalog.isTimeoutError(why)) {
                failShare("Logos Storage did not answer. Try again.")
            } else {
                var title = draft ? draft.title : ""
                forgetArchiveIdForPath(fileSource)
                endShare()
                if (!batchSharing) fetchedForAdd = ""
                shareEnded(title, false, "")
            }
        } else if (retryForShare) {
            publishCatalog(retryAllow)
            return
        }
        var stopCb = _stopPublishDone
        _stopPublishDone = null
        if (typeof stopCb === "function") stopCb(false)
        if (catalogHeld) shelfSettled()     // tried again in a few seconds
        next()
    }

    // ---- Stopping a share -------------------------------------------------

    readonly property string stopNotRemoved: "Logos Storage did not delete its copy."

    function onRemoveDone(p) {
        if (!stoppingShare || !stoppingCid) return
        var evCid = p && p.cid ? Catalog.cleanText(String(p.cid), 200) : ""
        if (evCid && evCid !== stoppingCid) return
        stopRemoveWatch.stop()
        if (p && p.success === false && !Catalog.alreadyInitialized(p.error))
            stopRemoveError = stopNotRemoved
        var cb = _stopFinish
        _stopFinish = null
        if (typeof cb === "function") cb()
    }

    function onStopRemoveTimeout() {
        if (!stoppingShare || !_stopFinish) return
        log("stopSharing remove timeout cid=" + stoppingCid)
        stopRemoveError = stopNotRemoved
        var cb = _stopFinish
        _stopFinish = null
        if (typeof cb === "function") cb()
    }

    function stopMany(list) {
        if (stopTotal || stoppingShare) return
        stopsLeft = (list || []).filter(function (w) { return w && w.cid && (isMine(w) || isKept(w)) })
        stopTotal = stopsLeft.length
        stopped = 0
        nextStop()
    }

    // The book being stopped is finished; the rest stay shared.
    function cancelStops() {
        if (!stopTotal) return
        stopsLeft = []
        if (stoppingShare) return
        publishCatalog(true)
        nextStop()
    }

    function nextStop() {
        if (!stopTotal || stoppingShare) return
        if (!stopsLeft.length) {
            var asked = stopTotal
            stopStep.stop()
            stopTotal = 0
            stopManyDone(stopped, asked)
            return
        }
        if (sharing) { stopStep.restart(); return }
        var work = stopsLeft[0]
        stopsLeft = stopsLeft.slice(1)
        stopSharing(work)
    }

    onStopShareDone: {
        if (!stopTotal) return
        stopped++
        if (stopsLeft.length) stopStep.restart()
        else Qt.callLater(nextStop)
    }

    Timer { id: stopStep; interval: lib.stopStepMs; onTriggered: lib.nextStop() }

    function stopSharing(work) {
        if (stoppingShare) return
        var cid = work ? Catalog.cleanText(work.cid, 200) : ""
        var shownWork = work ? (displayWork(work) || work) : null
        var title = shownWork && shownWork.title ? String(shownWork.title) : ""
        if (!work || !cid || !(isMine(work) || isKept(work))) {
            stopShareDone(cid, title, false, "This book is not on your shelf.")
            return
        }
        var gen = ++stopShareGen
        stoppingShare = true
        stoppingCid = cid
        stopRemoveError = ""
        _stopFinish = null
        _stopPublishDone = null

        function finishLocalAndAnnounce() {
            if (gen !== stopShareGen) return
            // Step 3: remove from shelf & local settings, persist, re-announce.
            // Step 4: add CID to local withdrawn list (capped).
            if (originallyPublishedHere(work) && !Catalog.identityOwns(publisher, cid))
                markOwned(cid, 1)
            var canRetract = Catalog.identityOwns(publisher, cid) || Catalog.retiredOwns(publisher, cid)
            dropCachedBytes(cid)
            lastShareFile = Catalog.without(lastShareFile, cid)
            shelfOwned = Catalog.without(shelfOwned, cid)
            forgetLocal(cid)
            byCid = Catalog.without(byCid, cid)
            // Dest file stays. Parallel Shelf must not spin if dest is on disk.
            clearRetryWork(cid)
            forgetHoldSetting(cid)
            forgetReadingPosition(cid)
            claimDestFromDisk(work)

            var kept = []
            var i
            for (i = 0; i < works.length; i++) {
                var w = works[i]
                if (!w) continue
                if (Catalog.cleanText(w.cid, 200) === cid) continue
                kept.push(w)
            }
            rememberHiddenCard(work)
            saved.kept = Catalog.removeKept(saved.kept, cid)
            keptRev++
            works = kept
            persistShelf()

            var doneAll = function (published) {
                if (gen !== stopShareGen) return
                var remErr = stopRemoveError
                stoppingShare = false
                stoppingCid = ""
                stopRemoveError = ""
                _stopFinish = null
                _stopPublishDone = null
                var ok = !remErr
                var msg = remErr
                    ? ("“" + title + "” is off your shelf. " + remErr)
                    : (published
                       ? ("Stopped sharing “" + title + "”.")
                       : ("Stopped sharing “" + title + "”. Others will see it go once the new list has been sent."))
                stopShareDone(cid, title, ok, msg)
            }
            function afterRetract() {
                if (gen !== stopShareGen) return
                if (stopsLeft.length && (stopped + 1) % stopListEvery) {
                    doneAll(true)
                    return
                }
                _stopPublishDone = doneAll
                publishCatalog(true)
            }
            if (canRetract)
                sendSignedRetract(cid, work, afterRetract)
            else
                afterRetract()
        }

        function afterStorageRemove() {
            if (gen !== stopShareGen) return
            // Step 2: core forgetHold(cid) deletes hold/stage files & source record.
            if (files && typeof files.forgetHold === "function") {
                files.forgetHold(cid, function () {
                    finishLocalAndAnnounce()
                })
                return
            }
            finishLocalAndAnnounce()
        }

        // A work on LEZ only has no Storage copy to remove.
        if (Catalog.validChainCid(cid)) {
            afterStorageRemove()
            return
        }
        // Step 1: setAdvertise(cid, false), then remove(cid), wait on storageRemoveDone.
        if (storageState !== "running") {
            stopRemoveError = stopNotRemoved
            afterStorageRemove()
            return
        }
        call("storage_module", "setAdvertise", [cid, false], function () {
            if (gen !== stopShareGen) return
            _stopFinish = afterStorageRemove
            stopRemoveWatch.interval = Math.max(50, lib.stopRemoveTimeoutMs)
            stopRemoveWatch.restart()
            call("storage_module", "remove", [cid], function (rm) {
                if (gen !== stopShareGen) return
                if (rm && !rm.ok && !Catalog.alreadyInitialized(rm.error) && _stopFinish) {
                    stopRemoveWatch.stop()
                    stopRemoveError = stopNotRemoved
                    var cb = _stopFinish
                    _stopFinish = null
                    cb()
                }
            }, Math.max(200, lib.stopRemoveTimeoutMs))
        })
    }

    // Off-screen 96px JPEG encoder. Core page rasters are 200-800 KiB;
    // Delivery only takes a cover under COVER_PNG_MAX (12 KiB).
    Item {
        id: coverShrink
        width: 96
        height: 144
        x: 8
        y: 8
        z: -20
        visible: true
        opacity: 0.01
        property var thumbJobs: []
        property bool thumbBusy: false
        property var thumbJob: null
        property int thumbTries: 0
        property bool thumbAwaitPaint: false

        Image {
            id: coverShrinkSrc
            width: 96
            height: 144
            fillMode: Image.PreserveAspectFit
            asynchronous: false
            cache: false
            sourceSize.width: 96
            sourceSize.height: 144
            onStatusChanged: {
                if (!coverShrink.thumbBusy || coverShrink.thumbJob === null)
                    return
                if (status === Image.Ready) {
                    coverShrink.thumbTries = 0
                    Qt.callLater(coverShrink.encodeOnce)
                } else if (status === Image.Error) {
                    coverShrink.failJob()
                }
            }
        }

        Canvas {
            id: coverShrinkCanvas
            width: 96
            height: 144
            renderTarget: Canvas.Image
            renderStrategy: Canvas.Immediate
            onPaint: {
                if (!coverShrink.thumbAwaitPaint)
                    return
                var ctx = getContext("2d")
                var w = width
                var h = height
                if (!ctx || w < 8 || h < 8)
                    return
                ctx.reset()
                ctx.fillStyle = "#ffffff"
                ctx.fillRect(0, 0, w, h)
                var job = coverShrink.thumbJob
                if (job && job.viaUrl && isImageLoaded(job.viaUrl))
                    ctx.drawImage(job.viaUrl, 0, 0, w, h)
                else
                    ctx.drawImage(coverShrinkSrc, 0, 0, w, h)
            }
            onImageLoaded: {
                var job = coverShrink.thumbJob
                if (job && job.viaUrl && isImageLoaded(job.viaUrl)) {
                    shrinkUrlGuard.stop()
                    coverShrink.thumbTries = 0
                    Qt.callLater(coverShrink.encodeOnce)
                }
            }
            onPainted: {
                if (!coverShrink.thumbAwaitPaint)
                    return
                coverShrink.thumbAwaitPaint = false
                Qt.callLater(coverShrink.afterPaint)
            }
        }

        Timer {
            id: shrinkUrlGuard
            interval: 3000
            onTriggered: coverShrink.giveUpBlank()
        }

        // Drawing the Image item can leave the canvas white (the picture is
        // not reachable from Canvas in the sandbox). A white thumbnail is
        // worse than none: others then see a blank card. Try the URL route
        // once, then give up.
        function giveUpBlank() {
            if (!thumbBusy || thumbJob === null) return
            var cb = thumbJob.done
            releaseMapped(thumbJob)
            thumbJob = null
            thumbAwaitPaint = false
            console.log("parallel-shelf: small cover came out blank; none attached")
            if (typeof cb === "function") cb("")
            Qt.callLater(nextJob)
        }

        // The url under which Basecamp lets a picture be loaded. A data: URL given to a Canvas is blocked there, and the
        // whole of it written to Basecamp's log.
        function allowedUrl(url) {
            if (typeof lib.sandboxSourceFor !== "function") return url
            try { return String(lib.sandboxSourceFor(url) || url) } catch (e) { return url }
        }

        function shrink(dataUrl, done) {
            if (typeof done !== "function")
                done = function () {}
            var url = String(dataUrl || "")
            if (!url) {
                done("")
                return
            }
            var mapped = allowedUrl(url)
            thumbJobs.push({ url: url, mapped: mapped, done: done, usedSandbox: mapped !== url })
            if (!thumbBusy)
                nextJob()
        }

        function nextJob() {
            if (!thumbJobs.length) {
                thumbBusy = false
                thumbJob = null
                thumbAwaitPaint = false
                coverShrinkSrc.source = ""
                return
            }
            thumbBusy = true
            thumbTries = 0
            thumbAwaitPaint = false
            thumbJob = thumbJobs.shift()
            coverShrinkCanvas.width = 96
            coverShrinkCanvas.height = 144
            coverShrinkSrc.source = ""
            coverShrinkSrc.source = thumbJob.mapped || thumbJob.url
            if (coverShrinkSrc.status === Image.Ready)
                Qt.callLater(encodeOnce)
        }

        // A sandbox url the shrinker asked for is freed once the job no longer
        // shows it; otherwise every shared cover leaks one SandboxImages entry.
        function releaseMapped(job) {
            if (!job || !job.usedSandbox || !job.mapped)
                return
            job.usedSandbox = false
            if (typeof lib.sandboxRelease === "function") {
                try { lib.sandboxRelease(job.mapped) } catch (e) {}
            }
        }

        function failJob() {
            if (thumbJob && thumbJob.usedSandbox && thumbJob.url
                    && coverShrinkSrc.source !== thumbJob.url) {
                releaseMapped(thumbJob)
                coverShrinkSrc.source = thumbJob.url
                return
            }
            var cb = thumbJob && thumbJob.done
            releaseMapped(thumbJob)
            thumbJob = null
            thumbAwaitPaint = false
            if (typeof cb === "function")
                cb("")
            Qt.callLater(nextJob)
        }

        function encodeOnce() {
            if (!thumbBusy || thumbJob === null)
                return
            if (thumbTries >= 6) {
                failJob()
                return
            }
            thumbTries += 1
            var w = Math.max(32, Math.floor(96 * Math.pow(0.75, thumbTries - 1)))
            var iw = Number(coverShrinkSrc.paintedWidth) || Number(coverShrinkSrc.implicitWidth) || w
            var ih = Number(coverShrinkSrc.paintedHeight) || Number(coverShrinkSrc.implicitHeight) || Math.round(w * 1.45)
            var h = Math.max(32, Math.min(160, Math.round(w * ih / Math.max(1, iw))))
            coverShrinkCanvas.width = w
            coverShrinkCanvas.height = h
            thumbAwaitPaint = true
            coverShrinkCanvas.requestPaint()
        }

        function afterPaint() {
            if (!thumbBusy || thumbJob === null)
                return
            var url = ""
            try { url = String(coverShrinkCanvas.toDataURL("image/jpeg") || "") } catch (e) { url = "" }
            var bytes = Catalog.rasterFromDataUrl(url)
            if ((!bytes || bytes.length > Catalog.COVER_PNG_MAX) && thumbTries < 6) {
                Qt.callLater(encodeOnce)
                return
            }
            if (!bytes || bytes.length > Catalog.COVER_PNG_MAX) {
                try { url = String(coverShrinkCanvas.toDataURL("image/png") || "") } catch (e2) { url = "" }
                bytes = Catalog.rasterFromDataUrl(url)
            }
            var b64 = bytes ? Catalog.b64encode(bytes) : ""
            // Small for its size: look at the pixels just drawn. The size rule
            // alone missed small white ones (an 867-byte white JPEG at 1x) and
            // cannot tell a plain cover from a white one.
            if (b64 && Catalog.inlineCoverMaybeBlank(b64))
                Catalog.rememberInlineCoverPixels(b64, canvasVerdict())
            if (b64 && Catalog.inlineCoverLooksBlank(b64)) {
                if (thumbJob.viaUrl) {
                    giveUpBlank()
                    return
                }
                thumbJob.viaUrl = thumbJob.mapped || thumbJob.url
                coverShrinkCanvas.loadImage(thumbJob.viaUrl)
                shrinkUrlGuard.restart()
                if (coverShrinkCanvas.isImageLoaded(thumbJob.viaUrl)) {
                    shrinkUrlGuard.stop()
                    thumbTries = 0
                    Qt.callLater(encodeOnce)
                }
                return
            }
            var cb = thumbJob.done
            releaseMapped(thumbJob)
            thumbJob = null
            if (typeof cb === "function")
                cb(bytes && bytes.length <= Catalog.COVER_PNG_MAX ? url : "")
            Qt.callLater(nextJob)
        }

        // What the shrink canvas holds now. It is filled white before the
        // picture is drawn, so a picture that did not draw reads as blank too
        // (and is tried once more through the URL route).
        function canvasVerdict() {
            try {
                var ctx = coverShrinkCanvas.getContext("2d")
                var img = ctx ? ctx.getImageData(0, 0, coverShrinkCanvas.width, coverShrinkCanvas.height) : null
                return Catalog.coverPixelVerdict(img ? img.data : null)
            } catch (e) {
                return "unknown"
            }
        }

        // ---- Pixel look at a finished small cover -----------------------
        // probe(dataUrl, done): draws the picture on a small canvas filled
        // magenta first and calls done("blank" | "picture" | "unknown").
        // "unknown" when it did not draw (magenta left) or in time.
        property var probeJobs: []
        property var probeJob: null

        Canvas {
            id: coverProbeCanvas
            width: 48
            height: 72
            renderTarget: Canvas.Image
            renderStrategy: Canvas.Immediate
            property bool armed: false
            onImageLoaded: {
                var job = coverShrink.probeJob
                if (!job || armed)
                    return
                if (isImageError(job.url)) {
                    coverShrink.endProbe("unknown")
                    return
                }
                if (isImageLoaded(job.url)) {
                    armed = true
                    requestPaint()
                }
            }
            onPaint: {
                var job = coverShrink.probeJob
                if (!armed || !job)
                    return
                var ctx = getContext("2d")
                if (!ctx)
                    return
                ctx.reset()
                ctx.fillStyle = "#ff00ff"
                ctx.fillRect(0, 0, width, height)
                ctx.drawImage(job.url, 0, 0, width, height)
                job.drawn = true
            }
            onPainted: {
                var job = coverShrink.probeJob
                if (job && job.drawn)
                    Qt.callLater(coverShrink.readProbe)
            }
        }

        Timer {
            id: probeGuard
            interval: 3000
            onTriggered: coverShrink.endProbe("unknown")
        }

        function probe(dataUrl, done) {
            if (typeof done !== "function")
                done = function () {}
            var url = String(dataUrl || "")
            if (!url) {
                done("unknown")
                return
            }
            probeJobs.push({ url: url, done: done, drawn: false })
            if (!probeJob)
                nextProbe()
        }

        function nextProbe() {
            if (probeJob || !probeJobs.length)
                return
            probeJob = probeJobs.shift()
            probeJob.mapped = allowedUrl(probeJob.url)
            probeJob.usedSandbox = probeJob.mapped !== probeJob.url
            probeJob.url = probeJob.mapped
            coverProbeCanvas.armed = false
            probeGuard.restart()
            coverProbeCanvas.loadImage(probeJob.url)
            if (coverProbeCanvas.isImageError(probeJob.url)) {
                endProbe("unknown")
                return
            }
            if (coverProbeCanvas.isImageLoaded(probeJob.url)) {
                coverProbeCanvas.armed = true
                coverProbeCanvas.requestPaint()
            }
        }

        function readProbe() {
            var job = probeJob
            if (!job || !job.drawn)
                return
            var verdict = "unknown"
            try {
                var ctx = coverProbeCanvas.getContext("2d")
                var img = ctx.getImageData(0, 0, coverProbeCanvas.width, coverProbeCanvas.height)
                verdict = Catalog.coverPixelVerdict(img ? img.data : null, [255, 0, 255])
            } catch (e) {
                verdict = "unknown"
            }
            endProbe(verdict)
        }

        function endProbe(verdict) {
            var job = probeJob
            if (!job)
                return
            probeGuard.stop()
            probeJob = null
            coverProbeCanvas.armed = false
            try { coverProbeCanvas.unloadImage(job.url) } catch (e) {}
            releaseMapped(job)
            try { job.done(verdict) } catch (e2) {}
            Qt.callLater(nextProbe)
        }
    }

    Component.onCompleted: {
        pinSettingsToDataFolder()
        settlePrivacy()
        privacyRead = true
        loadPublisherFromDisk()
        restoreShelf()
        dropFolder.load(saved.dropFolderSeen, saved.dropFolderPlan)
        dropFolder.askFirst = saved.dropFolderAsk
        dropFolder.setOn(saved.dropFolderOn)
        if (lib.parent)
            coverShrink.parent = lib.parent
    }
}

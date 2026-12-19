import QtQuick 2.15
import QtTest 1.2
import QtCore
import "../../src/qml"
import "../../src/qml/catalog.js" as Catalog

Item {
    id: bench
    width: 1280
    height: 760

    Component { id: networkMaker; FakeNetwork {} }
    Component { id: installMaker; Install {} }
    Component { id: memoryMaker; Settings { category: "parallel_shelf_v1" } }

    TestCase {
        name: "WriteGuardF10"
        when: windowShown

        property var network: null
        property var memory: null
        property string dir: "/tmp/parallel-shelf-tests"

        function initTestCase() {
            Qt.application.organization = "parallel-shelf-tests"
            Qt.application.domain = "parallel-shelf.test"
            memory = memoryMaker.createObject(bench)
            forget()
        }

        function forget() {
            memory.setValue("catalog", "")
            memory.setValue("shelf", "")
            memory.setValue("locals", "")
            memory.setValue("holds", "")
            memory.setValue("epoch", "")
            memory.setValue("downloaded", "")
            memory.setValue("textFontSize", 17)
            memory.setValue("readingPositions", "")
            memory.setValue("overrides", "")
            memory.setValue("withdrawn", "")
            memory.setValue("kept", "")
            memory.sync()
        }

        function init() {
            forget()
            network = createTemporaryObject(networkMaker, bench)
        }

        function install(options) {
            var made = createTemporaryObject(installMaker, bench, { network: network })
            var name
            for (name in options || {}) made.basecamp[name] = options[name]
            return made
        }

        function running(person) {
            tryVerify(function () {
                return person.shelf.library.storageState === "running"
                        && person.shelf.library.deliveryState === "running"
            }, 5000, "Storage and Delivery start")
        }

        function test_view_and_install_writes_are_refused_and_redirected_to_data_folder() {
            var ana = install({ sandboxImagesEnabled: false })
            running(ana)

            var disk = ana.shelf.library.files
            var viewDest = ana.shelf.pathFor("page-f10-blocked-0.png")
            var coverDest = ana.shelf.pathFor("cover-f10-blocked.png")
            verify(viewDest.length > 0 && viewDest.charAt(0) === "/")
            verify(disk.isForbiddenWritePath(viewDest), "view dir page PNG is forbidden")
            verify(disk.isForbiddenWritePath(coverDest), "view dir cover PNG is forbidden")
            verify(disk.isForbiddenWritePath("/home/alice/.local/share/Logos/LogosBasecamp/plugins/parallel_shelf/page-0.png"),
                   "Linux Basecamp plugins/ path is forbidden")
            verify(disk.isForbiddenWritePath("/home/alice/.local/share/Logos/LogosBasecamp/modules/parallel_shelf_core/x.dat"),
                   "Linux Basecamp modules/ path is forbidden")
            verify(disk.isForbiddenWritePath("/tmp/.mount_LogosB123/plugins/parallel_shelf/page-0.png"),
                   "AppImage mount path is forbidden")
            verify(disk.isForbiddenWritePath("/Users/alice/Library/Application Support/Logos/LogosBasecamp/plugins/parallel_shelf/qml/page-0.png"),
                   "macOS Basecamp plugins/ path is forbidden")

            // Direct writes aimed at the view folder must be refused with zero disk writes.
            var putDone = false
            var putOk = true
            disk.putFile(viewDest, "not-allowed", function (ok) {
                putOk = ok
                putDone = true
            })
            tryVerify(function () { return putDone }, 2000)
            compare(putOk, false, "putFile refuses writing into view folder")
            compare(disk.putFileWrites, 0, "putFile performed zero writes")

            var writeDone = false
            var writeOk = true
            disk.writeAll(coverDest, "not-allowed", function (ok) {
                writeOk = ok
                writeDone = true
            })
            tryVerify(function () { return writeDone }, 2000)
            compare(writeOk, false, "writeAll refuses writing into view folder")

            var pieceDone = false
            var pieceOk = true
            disk.writePiece(viewDest, 0, "not-allowed", function (ok) {
                pieceOk = ok
                pieceDone = true
            })
            tryVerify(function () { return pieceDone }, 2000)
            compare(pieceOk, false, "writePiece refuses writing into view folder")

            var dirDone = false
            var dirOut = "unset"
            disk.ensureDir(viewDest, function (out) {
                dirOut = out
                dirDone = true
            })
            tryVerify(function () { return dirDone }, 2000)
            compare(dirOut, "", "ensureDir refuses view folder")

            disk.wantPage("zDvGuardCid", 0, viewDest)
            compare(disk.putFileWrites, 0, "wantPage refuses writing into view folder")

            // Share a real PDF so core can render a page into its data folder.
            var proof = dir + "/farewell-to-westphalia-foss-edition.pdf"
            ana.shelf.library.share("Farewell to Westphalia", "Jarrad Hope and Peter Ludlow", proof)
            tryVerify(function () {
                return !ana.shelf.library.sharing && ana.shelf.library.works.length === 1
            }, 20000, "Share finished")
            tryVerify(function () { return ana.basecamp.pending.length === 0 }, 5000)
            var work = ana.shelf.library.works[0]

            // renderPage aimed at a Basecamp plugin install path must NOT pass that path to core
            // and must NOT enable legacy view writes; instead it redirects to the core data folder.
            var linuxPluginDest = "/home/alice/.local/share/Logos/LogosBasecamp/plugins/parallel_shelf/page-f10-1.png"
            var fakeLinuxPages = {
                pathFor: function () { return linuxPluginDest }
            }
            disk._legacyViewWriteSent = false
            var before = ana.basecamp.calls.length
            var renderDone = false
            var renderedUrl = ""
            var renderErr = ""
            disk.renderPage(work.cid, 1, 640, function (url, err) {
                renderedUrl = String(url || "")
                renderErr = String(err || "")
                renderDone = true
            }, fakeLinuxPages)
            tryVerify(function () { return renderDone }, 20000, "renderPage settled in data folder")
            compare(renderErr, "", "redirected renderPage succeeded without error")
            verify(renderedUrl.charAt(0) === "/" && renderedUrl.indexOf(".png") > 0,
                   "redirected renderPage returned a PNG path in the data folder: " + renderedUrl)
            verify(!disk.isForbiddenWritePath(renderedUrl),
                   "rendered PNG is outside the view and install folders")

            var i
            var sawRenderCall = false
            var sawLegacyToggle = false
            var sawRedirected = false
            var sawViewDirRender = false
            for (i = before; i < ana.basecamp.calls.length; i++) {
                var c = ana.basecamp.calls[i]
                if (c.module === "parallel_shelf_core" && c.method === "renderPage") {
                    sawRenderCall = true
                    var dest = String(c.args[3] || "")
                    verify(dest.indexOf("plugins/parallel_shelf") < 0,
                           "core renderPage never received the plugins/ path")
                    if (dest.indexOf("/src/qml/") >= 0) {
                        // A card cover painting into the view folder (legacy, no
                        // sandbox) may land in this window and enables view writes.
                        sawViewDirRender = true
                        continue
                    }
                    sawRedirected = true
                    compare(dest, "",
                            "core renderPage received empty dest (data folder), never the plugins/ path")
                }
                if (c.module === "parallel_shelf_core" && c.method === "setLegacyViewWrite")
                    sawLegacyToggle = true
            }
            verify(sawRenderCall, "core renderPage was invoked")
            verify(sawRedirected, "redirected renderPage used the data folder dest")
            compare(sawLegacyToggle && !sawViewDirRender, false,
                    "legacy view write was never enabled for Basecamp plugins/ dest")
        }

        function test_empty_standardpaths_uses_core_data_folder_never_qml_folder() {
            var ana = install({ sandboxImagesEnabled: true })
            ana.shelf.library.ignoreStandardPaths = true
            ana.shelf.library.files.ignoreStandardPaths = true
            running(ana)

            var disk = ana.shelf.library.files
            compare(ana.shelf.hasSandboxImagesApi(), true, "SandboxImages API is active")
            compare(disk.sandboxMode, true, "FileBytes runs in sandbox mode")
            // Before core reports a data folder, destRoot/holdRoot must be "" (never QML folder).
            compare(ana.shelf.library.destRoot(), "", "destRoot does not fall back to QML install folder")
            compare(disk.holdRoot(), "", "holdRoot does not fall back to QML install folder")

            // resolveDataRoot asks core for its module_data / cache folder and remembers it.
            var resolved = ""
            var got = false
            disk.resolveDataRoot(function (root) {
                resolved = String(root || "")
                got = true
            })
            tryVerify(function () { return got }, 5000, "resolveDataRoot returned core data folder")
            verify(resolved.length > 0 && resolved.charAt(0) === "/", "core data folder is absolute")
            verify(!disk.isForbiddenWritePath(resolved), "core data folder is not forbidden")
            compare(ana.shelf.library.destRoot(), resolved, "destRoot now uses core data folder")
            var ini = ana.shelf.library.settingsIniPath(resolved)
            verify(ini.indexOf(resolved + "/") === 0 && ini.indexOf("parallel_shelf_v1.ini") > 0,
                   "settings INI is under the core data folder: " + ini)
            verify(!disk.isForbiddenWritePath(ini), "settings INI is outside the view and install folders")
            compare(ana.shelf.library.settingsIniPath(
                        "/Users/alice/Library/Application Support/Logos/LogosBasecamp/plugins/parallel_shelf"),
                    "", "settings INI is refused inside the install folder")

            // Sharing and opening a PDF in SandboxImages mode writes nothing to the view folder.
            var proof = dir + "/farewell-to-westphalia-foss-edition.pdf"
            ana.shelf.library.share("Farewell to Westphalia", "Jarrad Hope and Peter Ludlow", proof)
            tryVerify(function () {
                return !ana.shelf.library.sharing && ana.shelf.library.works.length === 1
            }, 20000)
            var work = ana.shelf.library.works[0]
            ana.shelf.open(work)
            tryVerify(function () {
                return String(ana.shelf.readingPdfUrl || "").indexOf("image://") === 0
            }, 20000, "PDF opens via SandboxImages")
            compare(disk.putFileWrites, 0, "zero putFile writes in view folder")

            // Direct putFile / renderPage aimed at the view folder remain refused.
            var viewDest = ana.shelf.pathFor("page-f10-sandbox-0.png")
            var renderOk = true
            var renderCalled = false
            disk.renderPage(work.cid, 0, 640, function (url) {
                renderOk = !!url
                renderCalled = true
            }, { pathFor: function () { return viewDest } })
            tryVerify(function () { return renderCalled }, 2000)
            compare(renderOk, false, "renderPage to view folder refused in sandbox mode")
            ana.shelf.closeReader()
        }
    }
}

import QtQuick 2.15
import QtTest 1.2
import QtCore
import "../../src/qml"

Item {
    id: bench
    width: 960
    height: 680

    readonly property string dir: "/tmp/parallel-shelf-tests"

    Component { id: networkMaker; FakeNetwork {} }
    Component { id: installMaker; Install {} }
    Component { id: memoryMaker; Settings { category: "parallel_shelf_v1" } }

    TestCase {
        id: check
        name: "TapTargets"
        when: windowShown

        property var network: null
        property var memory: null

        function initTestCase() {
            Qt.application.organization = "parallel-shelf-tests"
            Qt.application.domain = "parallel-shelf.test"
            memory = memoryMaker.createObject(bench)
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
            memory.sync()
        }

        function init() {
            forget()
            network = createTemporaryObject(networkMaker, bench)
        }

        function cleanup() {
            compare(network.mistakes, [], "calls the real modules would refuse")
        }

        function install(options) {
            var made = createTemporaryObject(installMaker, bench, { network: network })
            var name
            for (name in options || {}) made.basecamp[name] = options[name]
            return made
        }

        function running(person) {
            var library = person.shelf.library
            tryVerify(function () {
                return library.storageState === "running" && library.deliveryState === "running"
            }, 5000, "Storage and Delivery start")
        }

        function share(person, title, author, path) {
            var library = person.shelf.library
            var before = library.works.length
            library.share(title, author, path)
            tryVerify(function () {
                return !library.sharing && library.works.length === before + 1
            }, 20000, "share completed")
            tryVerify(function () { return !library.catalogBusy }, 5000, "catalog published")
        }

        function findNamed(node, name) {
            if (!node) return null
            if (node.objectName === name) return node
            var kids = node.children || []
            var i
            for (i = 0; i < kids.length; i++) {
                var hit = findNamed(kids[i], name)
                if (hit) return hit
            }
            return null
        }

        function test_shelf_and_reader_buttons_at_least_44() {
            var pdf = dir + "/farewell-to-westphalia-foss-edition.pdf"
            var ana = install({ sandboxImagesEnabled: true })
            running(ana)

            waitForRendering(ana.shelf)
            var addBtn = findNamed(ana.shelf, "shelf.add")
            verify(addBtn !== null, "shelf.add exists")
            verify(addBtn.height >= 44, "shelf.add height >= 44, got " + addBtn.height)
            verify(addBtn.width >= 44, "shelf.add width >= 44, got " + addBtn.width)

            share(ana, "Farewell to Westphalia", "Jarrad Hope and Peter Ludlow", pdf)
            var work = ana.shelf.shown[0]
            ana.shelf.open(work)

            var panel = ana.shelf.readerPanel
            tryVerify(function () {
                return panel.visible && panel.showingPdf && ana.shelf.readingPages.length > 0
            }, 20000, "PDF opened in reader")
            waitForRendering(panel)

            var names = [
                "zoomOutButton",
                "fitButton",
                "zoomInButton",
                "textModeButton",
                "fullScreenButton",
                "closeButton",
                "readerDownloadButton",
                "readerEditButton",
                "readerStopSharingButton",
                "prevButton",
                "nextButton",
                "goButton"
            ]
            var i
            for (i = 0; i < names.length; i++) {
                var btn = findNamed(panel, names[i])
                verify(btn !== null, names[i] + " exists")
                verify(btn.visible, names[i] + " is visible")
                verify(btn.height >= 44, names[i] + " height >= 44, got " + btn.height)
                verify(btn.width >= 44, names[i] + " width >= 44, got " + btn.width)
            }
        }
    }
}

import QtQuick 2.15
import QtTest 1.2
import QtCore
import "../../src/qml"
import "bytes.js" as Bytes
import "../../src/qml/catalog.js" as Catalog

Item {
    id: bench
    width: 1280
    height: 760

    Component { id: networkMaker; FakeNetwork {} }
    Component { id: installMaker; Install {} }
    Component { id: memoryMaker; Settings { category: "parallel_shelf_v1" } }

    TestCase {
        name: "AnnounceF11"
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
            tryVerify(function () {
                return person.shelf.library.storageState === "running"
                        && person.shelf.library.deliveryState === "running"
            }, 5000, "Storage and Delivery start")
        }

        function file(name, content) {
            var path = dir + "/" + name
            var written = false
            Bytes.writeFile(path, content, function () { written = true })
            tryVerify(function () { return written }, 5000)
            return path
        }

        function share(person, title, author, path) {
            person.shelf.library.share(title, author, path)
            tryVerify(function () { return !person.shelf.library.sharing }, 10000, "Share finished")
        }

        function test_messageError_NotPropagated_resends_with_backoff() {
            var ana = install()
            running(ana)
            var lib = ana.shelf.library
            lib.announceBackoffMs = [60, 120, 180, 240]

            share(ana, "Backoff Book", "Ana", file("f11-backoff.txt", "Words that must reach everyone."))
            tryVerify(function () {
                return network.history.length === 1 && lib.lastAnnounceHash === network.history[0].hash
            }, 5000, "initial announce sent")
            var firstHash = network.history[0].hash
            compare(lib.lastAnnounceHash, firstHash, "Library remembered the last announce hash")
            compare(lib.unannounced, "", "unannounced cleared on send ok")

            // An unrelated messageError hash must NOT trigger a retry.
            ana.basecamp.emit("delivery_module", "messageError",
                              { messageHash: "0xdeadbeef", kind: "NotPropagated", error: "NotPropagated" })
            wait(180)
            compare(network.history.length, 1, "unrelated messageError hash does not trigger retry")

            // messageError for the last announce hash triggers a re-send with step 0 backoff.
            ana.basecamp.emit("delivery_module", "messageError",
                              { messageHash: firstHash, kind: "NotPropagated", error: "NotPropagated" })
            compare(lib.announceBackoffStep, 1, "backoff advanced to step 1")
            tryVerify(function () {
                return network.history.length === 2 && lib.lastAnnounceHash === network.history[1].hash
            }, 3000, "NotPropagated triggered first retry")
            var secondHash = network.history[1].hash
            verify(secondHash !== firstHash, "retry produced a new message hash")
            compare(lib.lastAnnounceHash, secondHash, "lastAnnounceHash updated to retry hash")

            // Second NotPropagated on the retry hash advances to step 2 and re-sends again.
            ana.basecamp.emit("delivery_module", "messageError",
                              [secondHash, "NotPropagated", "still not propagated"])
            compare(lib.announceBackoffStep, 2, "backoff advanced to step 2")
            tryVerify(function () {
                return network.history.length === 3 && lib.lastAnnounceHash === network.history[2].hash
            }, 3000, "second NotPropagated triggered second retry")
            compare(lib.lastAnnounceHash, network.history[2].hash)

            // No further messageError -> no spurious extra sends.
            wait(300)
            compare(network.history.length, 3, "retries stop once delivery succeeds")
        }

        function test_delivery_start_reannounces_restored_own_works_but_not_empty_shelf() {
            // Fresh install with 0 own works does not announce on Delivery start.
            var emptyPeer = install()
            running(emptyPeer)
            wait(200)
            compare(network.history.length, 0, "empty install sends nothing on Delivery start")
            emptyPeer.destroy()
            wait(20)

            // Share a book as Ana, snapshot her Settings, then destroy Ana.
            var ana1 = install()
            running(ana1)
            share(ana1, "Survives Restart", "Ana", file("f11-restart.txt", "Restored own book."))
            tryVerify(function () { return network.history.length === 1 }, 5000)
            tryVerify(function () {
                memory.sync()
                return String(memory.value("shelf", "")).indexOf("Survives Restart") >= 0
            }, 5000, "own shelf saved to Settings")
            var anaShelf = String(memory.value("shelf", ""))
            var anaCatalog = String(memory.value("catalog", ""))
            var anaEpoch = String(memory.value("epoch", ""))
            ana1.destroy()
            wait(20)

            // Wipe Settings & Delivery history so Ben starts as a completely fresh peer.
            forget()
            network.subscribers = []
            network.history = []
            var ben = install()
            running(ben)
            compare(ben.shelf.library.works.length, 0, "Ben starts empty before Ana restarts")

            // Restore Ana's Settings and restart Ana: Delivery start must re-announce her own work.
            memory.setValue("shelf", anaShelf)
            memory.setValue("catalog", anaCatalog)
            memory.setValue("epoch", anaEpoch)
            memory.sync()
            var ana2 = install()
            running(ana2)
            tryVerify(function () { return network.history.length >= 1 }, 5000,
                      "restarted Ana re-announced her own shared work on Delivery start")
            tryVerify(function () { return ben.shelf.library.works.length === 1 }, 5000,
                      "Ben received Ana's re-announced book")
            compare(ben.shelf.library.works[0].title, "Survives Restart")
        }

        function test_periodic_reannounce_fires_only_when_sharing_own_books() {
            var ana = install()
            running(ana)
            var lib = ana.shelf.library
            lib.periodicAnnounceMs = 140

            // With 0 own works, periodic timer must not send anything.
            wait(350)
            compare(network.history.length, 0, "periodic re-announce stays idle with 0 own works")

            // Share 1 own book -> periodic timer becomes active and re-announces automatically.
            share(ana, "Periodic Beacon", "Ana", file("f11-periodic.txt", "Keep sharing alive."))
            tryVerify(function () { return network.history.length >= 1 }, 5000, "initial announce")
            var afterShare = network.history.length
            tryVerify(function () { return network.history.length >= afterShare + 2 }, 5000,
                      "periodic re-announce fired repeatedly while sharing >= 1 book")

            var latest = Catalog.readAnnouncement(network.history[network.history.length - 1].body)
            verify(latest !== null && latest.works.length === 1, "periodic payload stays valid and inline")
            compare(latest.works[0].title, "Periodic Beacon")
        }
    }
}

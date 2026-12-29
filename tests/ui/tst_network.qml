import QtQuick 2.15
import QtTest 1.2
import QtCore
import "../../src/qml"
import "bytes.js" as Bytes
import "../../src/qml/catalog.js" as Catalog

// One Delivery node serves every app in Basecamp, and the first app to make it
// picks its network. The Shelf starts it on logos.test, as Chat does.
Item {
    id: bench
    width: 1280
    height: 760

    Component { id: networkMaker; FakeNetwork {} }
    Component { id: installMaker; Install {} }
    Component { id: memoryMaker; Settings { category: "parallel_shelf_v1" } }

    TestCase {
        name: "Network"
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
            memory.setValue("requests", "")
            memory.setValue("takedowns", "")
            memory.sync()
        }

        function init() {
            forget()
            network = createTemporaryObject(networkMaker, bench)
        }

        function cleanup() {
            forget()
            compare(network.mistakes, [], "calls the real modules would refuse")
        }

        function install(options) {
            var name, from = { network: network }
            for (name in options || {}) from[name] = options[name]
            return createTemporaryObject(installMaker, bench, from)
        }

        function running(person) {
            tryVerify(function () {
                return person.shelf.library.storageState === "running"
                        && person.shelf.library.deliveryState === "running"
            }, 5000, "Storage and Delivery start")
            // Production holds 8s between announces so Basecamp does not abort.
            // These cases prove retry/periodic send, not the live cap.
            person.shelf.library.announceMinMs = 0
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

        function statusChecks(person) {
            var n = 0
            for (var i = 0; i < person.basecamp.calls.length; i++) {
                var c = person.basecamp.calls[i]
                if (c.module === "delivery_module" && c.method === "getConnectionStatus") n++
            }
            return n
        }

        readonly property string onTest: "enr:-AKCaWSCdjSCcnOFAAICAAE"
        readonly property string onDev: "enr:-AKCaWSCdjSCcnOFAAMCAAE"
        readonly property string onCluster42: "enr:-AKCaWSCdjSCcnOFACoCAAE"

        function peers() { return network.storeQueryPeers || [] }
        function allOn(name) { return peers().length > 0 && peers().every(function (p) { return p.indexOf("." + name + ".") > 0 }) }

        function test_it_starts_the_node_on_logos_test() {
            var ana = install()
            running(ana)
            compare(ana.basecamp.createNodeArgs[0].preset, "logos.test")
            compare(ana.basecamp.createNodeArgs[0].mode, "Edge")
            tryVerify(function () { return allOn("logos.test") }, 5000, "and asks the logos.test Stores")
            verify(!ana.shelf.library.onOtherNetwork)
            verify(ana.shelf.othersEmptyLine().indexOf("another network") < 0)
        }

        // Chat opened first.
        function test_a_node_another_app_made_on_logos_test_is_home() {
            var ana = install({ nodeMadeByAnother: true, nodeEnr: onTest })
            running(ana)
            tryVerify(function () { return ana.shelf.library.historyAnswered }, 5000)
            verify(allOn("logos.test"), peers().join())
            verify(!ana.shelf.library.onOtherNetwork)
        }

        function test_on_another_network_it_asks_the_stores_there_and_says_so() {
            var ana = install({ nodeMadeByAnother: true, nodeEnr: onDev })
            running(ana)
            var lib = ana.shelf.library
            tryVerify(function () { return lib.historyAnswered }, 5000)
            verify(allOn("logos.dev"), peers().join())
            verify(lib.onOtherNetwork)
            verify(ana.shelf.othersNote().indexOf("Basecamp is on another network") === 0, "also once a Store has answered")
            verify(ana.shelf.othersEmptyLine().indexOf("Basecamp is on another network") === 0)
            verify(lib.syncLogText.indexOf("Network: logos.dev.") >= 0)
        }

        function test_stores_of_another_network_are_not_asked_over_and_over() {
            network.storeDialFail = "logos.dev"
            var ana = install({ nodeMadeByAnother: true, nodeEnr: onDev })
            ana.shelf.library.storeRetryMs = 10
            running(ana)
            tryVerify(function () { return peers().length === 6 }, 8000, "each once")
            wait(3000)
            compare(peers().length, 6, "and no more")
        }

        function test_a_network_without_known_stores_is_not_asked() {
            var ana = install({ nodeMadeByAnother: true, nodeEnr: onCluster42 })
            ana.shelf.library.storeRetryMs = 10
            running(ana)
            var lib = ana.shelf.library
            tryVerify(function () { return lib.historyStoreStarted }, 5000)
            wait(2500)
            compare(lib.deliveryNetwork, "cluster 42")
            compare(peers().length, 0)
            verify(!lib.reconnectNeeded, "nothing to retry")
            verify(ana.shelf.othersEmptyLine().indexOf("Basecamp is on another network") === 0)
        }

        // The node does not name its network yet: no Store is asked before it does.
        function test_no_store_is_asked_before_the_network_is_known() {
            var ana = install({ nodeMadeByAnother: true })
            ana.shelf.library.networkRetryMs = 300
            running(ana)
            var lib = ana.shelf.library
            tryVerify(function () { return lib.deliveryConnected }, 5000)
            compare(lib.deliveryNetwork, "")
            compare(peers().length, 0)
            ana.basecamp.nodeEnr = onTest
            tryVerify(function () { return allOn("logos.test") }, 5000)
        }

        // Slow to say is not "another network".
        function test_a_node_slow_to_name_its_network_is_asked_on() {
            var ana = install({ nodeMadeByAnother: true })
            ana.shelf.library.networkRetryMs = 20
            running(ana)
            var lib = ana.shelf.library
            tryVerify(function () { return lib.networkTries > 8 }, 5000)
            verify(!lib.onOtherNetwork)
            compare(peers().length, 0)
            ana.basecamp.nodeEnr = onTest
            tryVerify(function () { return allOn("logos.test") }, 5000)
        }

        // Another app asks for a start while the node comes up: its refusal is told to every app.
        function test_the_refused_start_of_another_app_is_not_a_failure() {
            var ana = install()
            var lib = ana.shelf.library
            tryVerify(function () { return lib.deliveryState === "starting" }, 5000)
            ana.basecamp.emit("delivery_module", "nodeStarted", [false, "failed to start: cannot start while a start is in progress"])
            compare(lib.deliveryState, "starting")
            running(ana)
            verify(lib.syncLogText.indexOf("could not") < 0, lib.syncLogText)
        }

        // Before the node has its RLN membership a send is taken, and lost.
        function test_what_did_not_get_out_is_sent_again() {
            var ana = install()
            running(ana)
            var lib = ana.shelf.library
            lib.sendAgainMs = [100, 100, 100, 100]
            ana.basecamp.sendsLost = true
            lib.ledger.retryMs = 20
            tryVerify(function () { return lib.ledger.listening && !!lib.ledger.spareSecret }, 5000)
            compare(lib.ledger.ask("The Machine Stops"), "")
            tryVerify(function () { return ana.basecamp.lostSends >= 2 }, 5000, "lost, and tried again")
            compare(network.history.length, 0)
            ana.basecamp.sendsLost = false
            tryVerify(function () { return network.history.length === 1 }, 5000, "out at last")
            compare(network.history[0].topic, lib.ledger.topic)
            wait(500)
            compare(network.history.length, 1, "once")
        }

        function test_a_note_taken_down_meanwhile_is_not_sent_after_its_takedown() {
            var ana = install()
            running(ana)
            var lib = ana.shelf.library
            lib.sendAgainMs = [400, 400, 400, 400]
            tryVerify(function () { return lib.ledger.listening && !!lib.ledger.spareSecret }, 5000)
            ana.basecamp.sendsLost = true
            compare(lib.ledger.ask("The Dispossessed"), "")
            tryVerify(function () { return ana.basecamp.lostSends === 1 && lib.ledger.list[0].sent }, 5000)
            lib.ledger.crossOut(lib.ledger.list[0].id)
            tryVerify(function () { return ana.basecamp.lostSends === 2 }, 5000, "the takedown is lost too")
            ana.basecamp.sendsLost = false
            tryVerify(function () { return network.history.length === 1 }, 5000)
            wait(900)
            compare(network.history.length, 1, "the takedown alone")
            verify(network.history[0].body.indexOf("The Dispossessed") < 0)
        }

        function test_notes_wait_while_the_node_is_on_another_network() {
            var ana = install({ nodeMadeByAnother: true, nodeEnr: onDev })
            running(ana)
            var lib = ana.shelf.library
            tryVerify(function () { return lib.ledger.listening && !!lib.ledger.spareSecret && lib.onOtherNetwork }, 5000)
            compare(lib.ledger.ask("Walden"), "")
            wait(300)
            compare(network.history.length, 0)
            verify(!lib.ledger.list[0].sent, "still to be sent, on the Shelf's own network")

            // The next start finds the node at home.
            lib.ledger.save()
            ana.destroy()
            wait(20)
            var later = install({ nodeMadeByAnother: true, nodeEnr: onTest })
            running(later)
            tryVerify(function () { return network.history.length === 1 }, 5000, "now it goes out")
            compare(network.history[0].topic, later.shelf.library.ledger.topic)
        }
    }
}

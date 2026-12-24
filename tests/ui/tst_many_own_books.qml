import QtQuick 2.15
import QtTest 1.2
import TestFileBytes 1.0
import "../../src/qml"
import "../../src/qml/catalog.js" as Catalog

// What is done once per book of your own must not go through all of them again: 2,000 books
// stopped the window for 20 to 30 seconds at every start.
Item {
    id: bench
    width: 960
    height: 680

    Component { id: networkMaker; FakeNetwork {} }
    Component { id: installMaker; Install {} }

    TestCase {
        name: "ManyOwnBooks"
        when: windowShown

        function initTestCase() {
            Qt.application.organization = "parallel-shelf-tests"
            Qt.application.domain = "parallel-shelf.test"
        }

        function test_many_books_of_your_own_open_at_once() {
            failOnWarning(/Maximum call stack/)
            var network = createTemporaryObject(networkMaker, bench)
            var ana = createTemporaryObject(installMaker, bench, { network: network }), lib = ana.shelf.library
            lib.files.coreDataDir = Catalog.folderOf(TestFileBytes.holdFile("zDvCoreFolder"))
            tryVerify(function () { return lib.deliveryState === "running" && !!lib.ensurePublisherSync() }, 5000, "a signing key")
            var list = [], owned = 0, signed = 0, i
            for (i = 0; i < 600; i++)
                list.push({ id: "m" + i, title: "Book " + i, author: "Ana", kind: "book", filename: i + ".txt",
                            source: "/Users/ana/Books/" + i + ".txt", cid: "zDvZmany" + i, size: 10, addedAt: 1000 + i, mine: true })
            lib.shelfOwnedChanged.connect(function () { ++owned })
            lib.publishersJsonChanged.connect(function () { ++signed })
            lib.works = list
            compare(lib.onlyMine(lib.works).length, 600)
            lib.claimOwnedFromShelf()
            verify(owned <= 1 && signed <= 1, "marked and signed in one go, not in " + owned + " and " + signed)
            verify(lib.shelfOwned["zDvZmany599"] && lib.publisher.owned["zDvZmany0"] && lib.publisher.owned["zDvZmany599"])
            wait(300)
            var asked = ana.basecamp.calls.filter(function (c) { return c.method === "fileSize" }).length
            verify(asked < 50, "the core is not asked about each of them: " + asked)
        }
    }
}

import QtQuick 2.15
import QtTest 1.2
import QtCore
import TestFileBytes 1.0
import "../../src/qml"
import "bytes.js" as Bytes
import "../../src/qml/catalog.js" as Catalog

// Storage deletes a file 30 days after it came in. Books you share or keep are put in again before.
Item {
    id: bench
    width: 960
    height: 680

    Component { id: networkMaker; FakeNetwork { namesCount: true } }
    Component { id: installMaker; Install {} }
    Component { id: memoryMaker; Settings { category: "parallel_shelf_v1" } }

    TestCase {
        name: "Renewal"
        when: windowShown

        property var network: null
        property var memory: null
        property string run: String(Date.now())

        function initTestCase() {
            Qt.application.organization = "parallel-shelf-tests"
            Qt.application.domain = "parallel-shelf.test"
            memory = memoryMaker.createObject(bench)
        }

        function init() {
            ["catalog", "shelf", "locals", "holds", "epoch", "downloaded", "overrides", "withdrawn", "kept", "privates",
             "dests", "stored", "drawnCovers", "dropFolderSeen", "dropFolderPlan"].forEach(function (k) { memory.setValue(k, "") })
            memory.sync()
            network = createTemporaryObject(networkMaker, bench)
        }

        function cleanup() { compare(network.mistakes, [], "calls the real modules would refuse") }

        function install() {
            var one = createTemporaryObject(installMaker, bench, { network: network }), lib = one.shelf.library
            lib.files.coreDataDir = Catalog.folderOf(TestFileBytes.holdFile("zDvCoreFolder"))
            lib.fetchPollIntervalMs = 60
            lib.renewStepMs = 20
            tryVerify(function () { return lib.storageState === "running" && lib.deliveryState === "running" }, 5000)
            return one
        }

        function file(name, bytes) {
            var written = false, path = Catalog.folderOf(TestFileBytes.holdFile("zDvCoreFolder")) + "/" + name     // the core may read here
            Bytes.writeFile(path, bytes, function () { written = true })
            tryVerify(function () { return written }, 5000)
            return path
        }

        function share(lib, title, name) {
            var before = lib.works.length
            lib.share(title, "Ana", file(name, title + " " + run))
            tryVerify(function () { return !lib.sharing && lib.works.length === before + 1 }, 20000, "shared")
            return lib.works.filter(function (w) { return w.title === title })[0]
        }

        // A book of somebody else, kept here.
        function keep(ben, title, secret) {
            var lib = ben.shelf.library, bytes = title + " " + run
            var cid = network.put(bytes, "parallel-shelf-stage-1766-" + title + ".txt")
            var work = { id: title.replace(/ /g, "-"), title: title, author: "Cleo", kind: "book", filename: title + ".txt",
                         cid: cid, size: bytes.length, addedAt: Date.now() }
            network.send(null, Catalog.TOPIC, Catalog.catalogPointer(network.put(Catalog.catalogDocument([work])), [work]))
            tryVerify(function () { return !!lib.workByCid(cid) }, 5000)
            if (secret) lib.setPrivate(cid, true)
            lib.keepWork(lib.workByCid(cid), file("kept-" + title.replace(/ /g, "-") + ".txt", bytes), "")
            tryVerify(function () { return !!lib.cardHold(work) }, 5000)
            return work
        }

        function put(one, cid) {
            return one.basecamp.calls.filter(function (c) {
                return c.module === "storage_module" && c.method === "uploadUrl" && network.names[cid]
                    && c.args[0].endsWith("/" + network.names[cid])
            }).length
        }

        function lose(cid) {
            var left = Object.assign({}, network.files)
            delete left[cid]
            network.files = left
        }

        function round(lib) {
            lib.renewQueue = []
            lib.renewIn(1)
            tryVerify(function () { return lib.renewWaitMs === lib.renewRoundMs && !lib.renewing && !lib.catalogBusy }, 8000)
        }

        function test_what_goes_out_does_not_tell_the_name_of_your_file() {
            var ana = install(), lib = ana.shelf.library
            var work = share(lib, "Quiet Title", "tax-2024 anna private.txt")
            verify(/^[0-9a-f]{16}\.txt$/.test(network.names[work.cid]), network.names[work.cid])
            compare(work.filename, "Quiet Title.txt", "the name a download gets")
            tryVerify(function () { return network.history.length > 0 }, 5000)
            var out = JSON.stringify(network.history) + JSON.stringify(network.files)
            compare(out.indexOf("tax-2024"), -1)

            // The same file from somebody else has the same address.
            var path = file("other name.txt", "Quiet Title " + run)
            compare(Bytes.address(Catalog.fileNameOf(TestFileBytes.stageShare(path)) + "\nQuiet Title " + run), work.cid)
        }

        function test_books_are_put_in_again_before_30_days() {
            var ana = install(), lib = ana.shelf.library
            var own = share(lib, "Own Book", "own.txt"), kept = keep(ana, "Kept Book"), secret = keep(ana, "Secret Book", true)
            round(lib)
            compare(put(ana, own.cid), 1, "just shared: only that upload")
            compare(put(ana, kept.cid), 1, "nobody knows how old this one is")
            compare(put(ana, secret.cid), 0, "a private book is not offered, so it is not put in")
            verify(!ana.basecamp.advertised[secret.cid])
            round(lib)
            compare([put(ana, own.cid), put(ana, kept.cid)], [1, 1], "nothing more to do")

            compare(lib.renewAfterMs, 20 * 86400000)
            var since = lib.storedAt()[own.cid][0]
            lib.renewAfterMs = Date.now() - since           // so long ago is now 20 days
            round(lib)
            lib.renewAfterMs = 20 * 86400000
            compare(put(ana, own.cid), 2, "20 days old")
            verify(lib.storedAt()[own.cid][0] > since)
            compare(lib.storageState, "running")
            Object.keys(ana.basecamp.stagedAgain).forEach(function (p) { verify(TestFileBytes.fileSize(p) <= 0, "no file is left over") })
            verify(TestFileBytes.fileSize(lib.cardHold(own)) > 0, "and the book itself is still here")

            // Away for too long: Storage has deleted them. Same addresses again.
            lose(own.cid)
            lose(kept.cid)
            round(lib)
            compare(network.files[own.cid], "Own Book " + run)
            compare(network.files[kept.cid], "Kept Book " + run)
            compare([ana.basecamp.advertised[own.cid], ana.basecamp.advertised[kept.cid]], [true, true])
        }

        function test_another_file_under_that_book_is_not_offered() {
            var ana = install(), lib = ana.shelf.library
            var kept = keep(ana, "Changed Book")
            Bytes.writeFile(lib.cardHold(kept), ("Damaged Book " + run).substring(0, kept.size), function () {})
            wait(200)
            lose(kept.cid)
            round(lib)
            compare(network.files[kept.cid], undefined)
            tryVerify(function () {
                return !Object.keys(network.files).some(function (cid) { return network.files[cid].indexOf("Damaged Book") === 0 })
            }, 3000, "taken out again")
            verify(lib.renewOther[kept.cid], "and not tried again and again")
        }

        function test_your_list_is_put_in_again_too() {
            var ana = install(), lib = ana.shelf.library
            share(lib, "Listed Book", "listed.txt")
            tryVerify(function () { return !lib.catalogBusy && !!lib.storedAt()[lib.lastAnnounceCid] }, 5000)
            var list = lib.lastAnnounceCid
            lose(list)
            round(lib)
            verify(network.files[lib.lastAnnounceCid] !== undefined, "the list others are sent to is there")
        }
    }
}

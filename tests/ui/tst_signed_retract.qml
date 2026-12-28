import QtQuick 2.15
import QtTest 1.2
import QtCore
import "../../src/qml"
import "bytes.js" as Bytes
import "../../src/qml/catalog.js" as Catalog

Item {
    id: bench
    width: 960
    height: 680

    readonly property string dir: "/tmp/parallel-shelf-tests"

    Component { id: networkMaker; FakeNetwork {} }
    Component { id: installMaker; Install {} }
    Component { id: memoryMaker; Settings { category: "parallel_shelf_v1" } }
    Component {
        id: lateInstallMaker
        Item {
            id: late
            property var network
            property alias basecamp: lateLogos
            property alias library: lateLib
            FakeBasecamp {
                id: lateLogos
                network: late.network
                app: lateLib
            }
            FileBytes {
                id: lateDisk
                ignoreStandardPaths: true
                caller: function (module, method, args, done, timeoutMs) {
                    lateLib.call(module, method, args, done, timeoutMs)
                }
            }
            Library {
                id: lateLib
                host: null
                files: lateDisk
                ignoreStandardPaths: true
            }
        }
    }

    TestCase {
        id: check
        name: "SignedRetract037"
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
            memory.setValue("hiddenCards", "")
            memory.setValue("kept", "")
            memory.sync()
        }

        function init() {
            forget()
            network = createTemporaryObject(networkMaker, bench)
        }

        function cleanup() {
            Qt.application.organization = "parallel-shelf-tests"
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

        function file(relPath, bytes) {
            var full = dir + "/" + relPath
            var written = false
            Bytes.writeFile(full, bytes, function () { written = true })
            tryVerify(function () { return written }, 5000)
            return full
        }

        function share(person, title, author, path) {
            var library = person.shelf.library
            var before = library.works.length
            var beforeCids = library.works.map(function (w) { return w.cid })
            library.share(title, author, path)
            tryVerify(function () {
                return !library.sharing && library.works.length === before + 1
            }, 8000, "share completed")
            // The shelf is rebuilt a moment after the works change (refresh is
            // debounced): wait for the card, as a person would see it.
            var fresh = library.works.filter(function (w) { return beforeCids.indexOf(w.cid) < 0 })[0]
            tryVerify(function () {
                return !!fresh && person.shelf.shown.some(function (w) { return w && w.cid === fresh.cid })
            }, 5000, "the shared book is on Your Shelf")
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

        function test_signed_retract_hides_on_other_037_keeps_copy_ignores_forge() {
            var ana = install()
            var ben = install()
            running(ana)
            running(ben)

            var path = file("Documents/signed-retract.txt", "Ana wrote this for Parallel Shelf.")
            share(ana, "Signed River", "Ana", path)
            var anaCid = ana.shelf.library.works[0].cid
            verify(anaCid.length > 0)
            verify(ana.shelf.library.publisher && ana.shelf.library.publisher.pub.length > 0)
            compare(Catalog.identityOwns(ana.shelf.library.publisher, anaCid), true)

            tryVerify(function () { return ben.shelf.shownOthers.length === 1 }, 5000,
                      "Ben sees Ana's book on Parallel Shelf")
            compare(ben.shelf.shownOthers[0].cid, anaCid)
            // Ben keeps Ana's signed claim unchecked: a signature is checked
            // only when a retract needs to know who published the book.
            tryVerify(function () { return !!ben.shelf.library.claimsByCid.get(anaCid) }, 8000,
                      "Ben keeps Ana's signed claim")
            compare(ben.shelf.library.publisherTable[anaCid], undefined,
                    "no signature checked before a retract needs it")

            var signedAnn = null
            var i
            for (i = network.history.length - 1; i >= 0; i--) {
                var parsed = Catalog.readAnnouncement(network.history[i].body)
                if (parsed && parsed.pub && parsed.authored && parsed.authored.length) {
                    signedAnn = parsed
                    break
                }
            }
            verify(signedAnn !== null, "Ana's announce is signed")
            compare(signedAnn.pub, ana.shelf.library.publisher.pub)

            ana.shelf.openStopSharing(ana.shelf.shownMine[0])
            var stopDlg = ana.shelf.stopDialog
            tryVerify(function () { return stopDlg.visible }, 2000)
            var stopBody = findNamed(stopDlg, "shelf.stop.body")
            verify(stopBody !== null)
            verify(stopBody.text.indexOf("Stop sharing “Signed River”?") === 0)
            verify(stopBody.text.indexOf("a signed message takes it off Parallel Shelf for others") >= 0)
            verify(stopBody.text.indexOf("deletes its copy from Logos Storage") >= 0)
            verify(stopBody.text.indexOf("People who already have a copy keep it") >= 0)
            waitForRendering(stopDlg.confirmButton)
            // Stacked Install windows steal mouseClick; confirm the same way
            // the dialog button does.
            ana.shelf.library.stopSharing(stopDlg.work)
            tryVerify(function () { return stopDlg.finished }, 8000, "Stop sharing finished")

            var retractMsg = null
            for (i = network.history.length - 1; i >= 0; i--) {
                var bodyAnn = Catalog.readAnnouncement(network.history[i].body)
                if (bodyAnn && bodyAnn.retracts && bodyAnn.retracts.length) {
                    retractMsg = bodyAnn
                    break
                }
            }
            verify(retractMsg !== null, "signed retract went out on Delivery")
            compare(retractMsg.retracts[0].cid, anaCid)
            compare(retractMsg.retracts[0].pub, ana.shelf.library.publisher.pub)

            tryVerify(function () { return ben.shelf.shownOthers.length === 0 }, 5000,
                      "Ben hides the listing after verified retract")
            compare(ben.shelf.library.publisherTable[anaCid],
                    ana.shelf.library.publisher.pub, "the retract settled Ana as the publisher")
            compare(ana.shelf.shownMine.length, 0)

            var other = Catalog.identityFromSeed("Zm9yZ2VyLXNlZWQtZm9yLXRlc3RzLW9ubHktMzJieXQ=")
            var fakeEvent = Catalog.retractEvent(other, anaCid, 9, Date.now())
            network.send(null, Catalog.TOPIC, Catalog.retractDocument(fakeEvent))
            wait(120)
            compare(ben.shelf.shownOthers.length, 0, "forged retract of already-hidden CID stays hidden")

            var tideBytes = "Ben's own tide notes."
            var tidePath = file("Documents/tide.txt", tideBytes)
            share(ben, "Tide Notes", "Ben", tidePath)
            var tideCid = ben.shelf.library.works[0].cid
            compare(ben.shelf.shownMine.length, 1)

            var unsigned = JSON.stringify({
                kind: "shelf-retract",
                cid: tideCid,
                pub: ben.shelf.library.publisher.pub,
                seq: 2,
                ts: Date.now(),
                sig: ""
            })
            network.send(null, Catalog.TOPIC, unsigned)
            wait(120)
            compare(ben.shelf.shownMine.length, 1, "unsigned retract is ignored")

            var anaForge = Catalog.retractEvent(ana.shelf.library.publisher, tideCid, 2, Date.now())
            network.send(null, Catalog.TOPIC, Catalog.retractDocument(anaForge))
            wait(120)
            compare(ben.shelf.shownMine.length, 1, "retract signed by someone else is ignored")
        }

        function test_keep_copy_stays_after_signed_retract() {
            var ana = install()
            var ben = install()
            var carol = install()
            running(ana)
            running(ben)
            running(carol)

            var path = file("Documents/keep-copy.txt", "Keep this after retract.")
            share(ana, "Keep After Retract", "Ana", path)
            var cid = ana.shelf.library.works[0].cid
            tryVerify(function () { return ben.shelf.shownOthers.length === 1 }, 5000)
            tryVerify(function () { return carol.shelf.shownOthers.length === 1 }, 5000)

            ben.shelf.open(ben.shelf.shownOthers[0])
            tryVerify(function () { return ben.shelf.shownMine.length === 1 }, 4000,
                      "Ben kept the book on Your Shelf")
            compare(ben.shelf.shownMine[0].kept, true)
            compare(ben.shelf.shownOthers.length, 0)
            compare(Catalog.identityOwns(ben.shelf.library.publisher, cid), false)
            ben.shelf.closeReader()

            ana.shelf.openStopSharing(ana.shelf.shownMine[0])
            var stopDlg = ana.shelf.stopDialog
            tryVerify(function () { return stopDlg.visible }, 2000)
            waitForRendering(stopDlg.confirmButton)
            ana.shelf.library.stopSharing(stopDlg.work)
            tryVerify(function () { return stopDlg.finished }, 8000, "Stop sharing finished")

            tryVerify(function () { return ana.shelf.shownMine.length === 0 }, 3000)
            compare(ben.shelf.shownMine.length, 1, "Keep copy stays on Your Shelf")
            compare(ben.shelf.shownMine[0].cid, cid)
            compare(ben.shelf.shownOthers.length, 0, "keeper sees it on Your Shelf, not Parallel")
            // Since 0d00652 (0.3.12) a signed retract hides the book from
            // everyone who did not keep it, even when a keeper still lists it.
            wait(2500)
            compare(carol.shelf.shownOthers.length, 0, "a signed Stop sharing hides it from others")
        }

        // Anybody can sign for any book, and then take it back: that must not
        // take Ana's book from Ben's shelf. Ana's own take-back does, and when
        // Ana shares it again it is back.
        function test_only_the_sharer_can_take_a_book_back() {
            var ana = install()
            var ben = install()
            running(ana)
            running(ben)
            var path = file("Documents/mine-alone.txt", "Only Ana can take this back.")
            share(ana, "Mine Alone", "Ana", path)
            var work = ana.shelf.library.works[0]
            tryVerify(function () { return ben.shelf.shownOthers.length === 1 }, 5000)
            tryVerify(function () { return !!ben.shelf.library.claimsByCid.get(work.cid) }, 8000)

            var stranger = Catalog.ownPublished(
                Catalog.identityFromSeed("c3RyYW5nZXItc2VlZC1mb3ItdGVzdHMtb25seS0zMmI="), work.cid, 1)
            function strangerSays(retracts) {
                var owned = {}
                owned[work.cid] = true
                network.send(null, Catalog.TOPIC, Catalog.catalogPointer("", [work], {},
                    { identity: stranger, ownedCids: owned, retracts: retracts }))
            }
            // Heard before Ana's own claim, which is the worst case.
            ben.shelf.library.claimsByCid = new Map()
            strangerSays([])
            ana.shelf.library.reannounceOwn()
            // (a list may be held for 8 seconds after the last one, announceMinMs: wait well past that)
            tryVerify(function () { return (ben.shelf.library.claimsByCid.get(work.cid) || []).length === 2 }, 20000)
            strangerSays([Catalog.retractEvent(stranger, work.cid, 2, Date.now())])
            tryVerify(function () { return ben.shelf.library.retractedList.length === 1 }, 8000,
                      "Ben hears the stranger's take-back")
            wait(300)
            compare(ben.shelf.shownOthers.length, 1, "Ana's book stays")

            function stop() {
                ana.shelf.openStopSharing(ana.shelf.shownMine[0])
                var dialog = ana.shelf.stopDialog
                tryVerify(function () { return dialog.visible }, 2000)
                ana.shelf.library.stopSharing(dialog.work)
                tryVerify(function () { return dialog.finished }, 8000, "Stop sharing finished")
            }
            stop()
            tryVerify(function () { return ben.shelf.shownOthers.length === 0 }, 8000, "Ana takes it back")
            share(ana, "Mine Alone", "Ana", path)
            tryVerify(function () { return ben.shelf.shownOthers.length === 1 }, 20000, "shared again, it is back")
            compare(ben.shelf.shownOthers[0].cid, work.cid)
            stop()
            tryVerify(function () { return ben.shelf.shownOthers.length === 0 }, 8000, "and it can be taken back again")
        }

        // Carol hears a stranger before Ana, who is offline: Ben, who has the
        // book, passes on that it is Ana's.
        function test_others_pass_on_who_shared_a_book() {
            var ana = install()
            var ben = install()
            var carol = install()
            running(ana)
            running(ben)
            running(carol)
            share(ana, "Passed On", "Ana", file("Documents/passed-on.txt", "Ana shared this, then went offline."))
            var work = ana.shelf.library.works[0]
            tryVerify(function () { return ben.shelf.shownOthers.length === 1 && carol.shelf.shownOthers.length === 1 }, 8000)
            tryVerify(function () { return !!ben.shelf.library.claimsByCid.get(work.cid) }, 8000)
            ben.shelf.open(ben.shelf.shownOthers[0])
            tryVerify(function () { return ben.shelf.shownMine.length === 1 }, 4000, "Ben keeps the book")
            ben.shelf.closeReader()
            ana.shelf.library.deliveryState = "down"
            wait(2000)

            carol.shelf.library.claimsByCid = new Map()
            var stranger = Catalog.ownPublished(
                Catalog.identityFromSeed("c3RyYW5nZXItc2VlZC1mb3ItdGVzdHMtb25seS0zMmI="), work.cid, 1)
            var owned = {}
            owned[work.cid] = true
            network.send(null, Catalog.TOPIC, Catalog.catalogPointer("", [work], {},
                { identity: stranger, ownedCids: owned,
                  retracts: [Catalog.retractEvent(stranger, work.cid, 2, Date.now())] }))
            tryVerify(function () { return carol.shelf.shownOthers.length === 0 }, 8000, "nobody else is known to share it")
            ben.shelf.library.reannounceOwn()
            tryVerify(function () { return carol.shelf.shownOthers.length === 1 }, 8000, "Ben's app says it is Ana's")
        }

        // A list can copy the name and the size of any book. Only two uploads
        // of one sharer are shown as one book.
        function test_a_copied_name_and_size_hides_nothing() {
            var ben = install()
            running(ben)
            function list(seed, cids) {
                var who = Catalog.identityFromSeed(seed)
                var owned = {}
                var works = cids.map(function (cid, i) {
                    who = Catalog.ownPublished(who, cid, 1)
                    owned[cid] = true
                    return { id: cid.toLowerCase(), title: "Twice " + cid, author: "A", kind: "book", filename: "twice.pdf",
                             cid: cid, size: 5000, addedAt: 1000 + i + seed.length }
                })
                network.send(null, Catalog.TOPIC, Catalog.catalogPointer("", works, {}, { identity: who, ownedCids: owned, retracts: [] }))
            }
            function shown() { return ben.shelf.shownOthers.map(function (w) { return w.cid }).sort().join() }
            list("c3RyYW5nZXItc2VlZC1mb3ItdGVzdHMtb25seS0zMmI=", ["zDvOldUpload", "zDvNewUpload"])
            tryVerify(function () { return shown() === "zDvNewUpload" }, 8000, "one sharer, one book: " + shown())
            list("YW5vdGhlci1zZWVkLWZvci10ZXN0cy1vbmx5LS0zMmI=", ["zDvStranger"])
            tryVerify(function () { return shown().indexOf("zDvStranger") >= 0 }, 8000)
            wait(1500)
            compare(shown(), "zDvNewUpload,zDvStranger", "the stranger's hides nothing")
        }

        // Same id, other book: each has a file of its own.
        function test_a_copied_id_does_not_open_another_file() {
            var ben = install()
            running(ben)
            var lib = ben.shelf.library
            var real = { id: "genuine-1", cid: "zDvGenuine", filename: "g.epub", size: 10 }
            var copy = Object.assign({}, real, { cid: "zDvCopy" })
            // Nothing is saved under /tmp, where the home folder of these tests is on Linux.
            lib.files.coreDataDir = "/home/reader/parallel-shelf"
            var path = lib.liveDestPath(copy)
            verify(path, "a file of its own")
            lib.rememberDest(copy, path)
            compare(lib.destKnownPath(copy), path)
            verify(lib.destKnownPath(real) !== path, "not the file of the other")
            lib.rememberDest(real, lib.liveDestPath(real))
            verify(lib.destKnownPath(real) !== path)
            compare(lib.destKnownPath(copy), path)
        }

        function test_retroactive_claim_signs_mine_not_keep() {
            var ana = install()
            var ben = install()
            running(ana)
            running(ben)

            var path = file("Documents/retro-sign.txt", "Ana's already listed book.")
            share(ana, "Already Listed", "Ana", path)
            var cid = ana.shelf.library.works[0].cid
            compare(Catalog.identityOwns(ana.shelf.library.publisher, cid), true)

            var ident = ana.shelf.library.publisher
            ident.owned = {}
            ana.shelf.library.publisher = ident
            compare(Catalog.identityOwns(ana.shelf.library.publisher, cid), false)
            compare(ana.shelf.library.claimOwnedFromShelf(), 1)
            compare(Catalog.identityOwns(ana.shelf.library.publisher, cid), true)

            tryVerify(function () { return ben.shelf.shownOthers.length === 1 }, 5000)
            ben.shelf.open(ben.shelf.shownOthers[0])
            tryVerify(function () { return ben.shelf.shownMine.length === 1 }, 20000,
                      "Ben kept the book on Your Shelf")
            compare(ben.shelf.shownMine[0].kept, true)
            compare(ben.shelf.library.claimOwnedFromShelf(), 0)
            compare(Catalog.identityOwns(ben.shelf.library.publisher, cid), false)
        }

        function test_0313_identity_upgrade_with_late_data_folder() {
            // Simulate a real Basecamp install (not the test org that skips disk
            // identity), starting with a 0.3.13 publisher.json on disk and neither
            // the bridge nor the data folder known at Component.onCompleted.
            Qt.application.organization = "parallel-shelf-upgrade"

            var bookCid = "z4EBG9j0313upgradetestbookcid1234567890"
            var oldIdent = Catalog.identityFromSeed("MDEyMzQ1Njc4OWFiY2RlZjAxMjM0NTY3ODlhYmNkZWY=")
            oldIdent = Catalog.ownPublished(oldIdent, bookCid, 1)
            var oldDoc = Catalog.identityDocument(oldIdent)
            verify(oldDoc.indexOf('"secure"') < 0, "0.3.13 identity file has no secure field")
            verify(oldIdent.pub.length === 44 && oldIdent.seed.length === 44)

            // Write the 0.3.13 publisher.json into the core's real data folder.
            var probe = createTemporaryObject(lateInstallMaker, bench, { network: network })
            var holdReply = probe.basecamp.shelfCore("holdFile", ["data-root"])
            verify(holdReply && holdReply.success && holdReply.value, "core gave its data folder")
            var dataDir = Catalog.folderOf(holdReply.value)
            var pubPath = dataDir + "/publisher.json"
            var writeReply = probe.basecamp.shelfCore("writePiece", [pubPath, 0, oldDoc])
            verify(writeReply && writeReply.success, "wrote 0.3.13 publisher.json to " + pubPath)
            compare(Bytes.readFile(pubPath), oldDoc, "0.3.13 publisher.json is on disk")
            probe.destroy()
            wait(50)

            // Real Basecamp start order: host/bridge is not attached yet and
            // StandardPaths gives no data folder until the core answers.
            var late = createTemporaryObject(lateInstallMaker, bench, { network: network })
            var lib = late.library
            wait(150)
            compare(lib.destRoot(), "", "data folder is still unknown before core answers")
            compare(lib.publisherLoadDone, false, "identity load waits for the bridge and data folder")
            compare(lib.ensurePublisherSync(), null, "asking for a key early makes none")
            compare(lib.identityWantsSeed, false, "no seed request is queued before disk is read")
            compare(lib.publisher, null, "no key is made while bridge and data folder are unknown")

            // Bridge connects, as findBridge() does after startup on real Basecamp.
            lib.host = late.basecamp
            tryVerify(function () {
                return lib.publisher && lib.publisher.secure === true
            }, 8000, "upgraded to a secure signing key")

            verify(lib.publisher.pub !== oldIdent.pub, "a new key was made")
            compare(lib.publisher.retired.length, 1, "old key is kept in retired")
            compare(lib.publisher.retired[0].pub, oldIdent.pub, "retired[0] is the old 0.3.13 pub")
            compare(Catalog.retiredOwns(lib.publisher, bookCid), true, "retired key still owns the 0.3.13 book")

            // The file on disk must be rewritten with both keys.
            tryVerify(function () {
                var raw = Bytes.readFile(pubPath)
                var savedId = Catalog.readIdentity(raw)
                return !!savedId && savedId.secure === true && savedId.pub === lib.publisher.pub
            }, 8000, "publisher.json on disk is rewritten with the new key")
            var diskIdent = Catalog.readIdentity(Bytes.readFile(pubPath))
            compare(diskIdent.secure, true)
            compare(diskIdent.pub, lib.publisher.pub)
            compare(diskIdent.retired.length, 1, "disk file keeps the retired key")
            compare(diskIdent.retired[0].pub, oldIdent.pub)
            compare(Catalog.retiredOwns(diskIdent, bookCid), true)
        }
    }
}

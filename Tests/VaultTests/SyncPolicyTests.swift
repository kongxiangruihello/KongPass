import XCTest
import CryptoKit
import VaultCore

final class SyncPolicyTests:XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
    private let box = Box(salt:Data(repeating:1,count:16),key:SymmetricKey(size:.bits256))
    private let id = UUID(), peer = UUID()
    private var folder:URL { root.appendingPathComponent("shared",isDirectory:true) }
    private var local:URL { root.appendingPathComponent("device/vault.kongpass") }
    private var cache:URL { local.deletingLastPathComponent().appendingPathComponent("Sync-" + id.uuidString + ".kongpass") }
    private func file(_ device:UUID) -> URL { folder.appendingPathComponent("KongPass-" + device.uuidString + ".kongpass") }
    private var item = Item(kind:.login)
    private var original = Data()
    private func digest(_ data:Data) -> Data { Data(SHA256.hash(data:data)) }
    override func setUpWithError() throws {
        for url in [folder,local.deletingLastPathComponent()] {
            try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
        }
        item.name = "library-fixture"
        original = try box.seal([item])
        for url in [local,file(id),file(peer),cache] { try original.write(to:url) }
    }
    override func tearDown() { try? FileManager.default.removeItem(at:root); super.tearDown() }
    private func session(trusted:Bool = true) throws -> FolderSession {
        let bytes = try Disk.read(local)
        return try FolderSession(folder:folder,device:id,expectedPeer:peer,connected:true,local:local,
                                 source:bytes,box:box,items:box.open(bytes),expectedDigest:digest(original),
                                 expectedPeerDigest:trusted ? digest(original) : nil)
    }
    func testJournaledSyncUsesBoundedHistoryAndKeepsManualCopies() throws {
        let dir = local.deletingLastPathComponent()
        let keep = dir.appendingPathComponent("BeforeSync-manual.kongpass")
        try original.write(to:keep)
        let archive = Recovery(root:dir,box:box)
        for _ in 0..<12 {
            let plan = try session()
            _ = try plan.commit(box:box,local:local,choices:[:],journal:true)
            try plan.finishJournal(box:box)
        }
        let entries = try archive.list(.history)
        XCTAssertEqual(entries.count,10)
        for entry in entries { XCTAssertEqual(try Disk.read(entry.id), original) }
        XCTAssertEqual(try Disk.read(keep),original)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath:dir.path)
            .filter { $0.hasPrefix("BeforeSync-") },[keep.lastPathComponent])
    }
    func testChangeDetection() throws {
        func changed() throws -> Bool {
            try FolderSession.changed(folder:folder,device:id,peer:peer,source:original,digest:digest(original),peerDigest:digest(original))
        }
        XCTAssertFalse(try changed())
        try box.seal([item,Item()]).write(to:file(peer))
        XCTAssertTrue(try changed())
        try FileManager.default.removeItem(at:file(peer))
        XCTAssertThrowsError(try changed())
        XCTAssertEqual(try Disk.read(local),original)
    }
    func testNoEchoOnAcknowledgement() throws {
        XCTAssertFalse(try session().needsSync)
        try box.seal([item]).write(to:file(peer))
        let plan = try session()
        XCTAssertTrue(plan.peerChanged)
        XCTAssertTrue(plan.allowsQuick(protected:[],automatic:true))
        let (after,_) = try plan.commit(box:box,local:local,choices:[:])
        XCTAssertEqual(after,original)
        XCTAssertEqual(try Disk.read(file(id)),original)
        XCTAssertEqual(try Disk.read(cache),try Disk.read(file(peer)))
    }
    func testAutomaticOnlyAdds() throws {
        let fresh = Item()
        try box.seal([item,fresh]).write(to:file(peer))
        let plan = try session()
        XCTAssertTrue(plan.allowsQuick(protected:[],automatic:true))
        XCTAssertFalse(plan.allowsQuick(protected:[fresh.id],automatic:true))
        XCTAssertFalse(try session(trusted:false).allowsQuick(protected:[],automatic:false))
        let (_,merged) = try plan.commit(box:box,local:local,choices:[:])
        XCTAssertEqual(Set(merged.map(\.id)),[item.id,fresh.id])
    }
    func testEditConflictDeletionAndProtection() throws {
        var changed = item
        changed.password = "remote-fixture"
        try box.seal([changed]).write(to:file(peer))
        let single = try session()
        XCTAssertTrue(single.allowsQuick(protected:[],automatic:false))
        XCTAssertFalse(single.allowsQuick(protected:[],automatic:true))
        XCTAssertFalse(single.allowsQuick(protected:[item.id],automatic:false))
        changed.password = "local-fixture"
        try box.seal([changed]).write(to:local)
        XCTAssertFalse(try session().allowsQuick(protected:[],automatic:false))
        try original.write(to:local)
        try box.seal([]).write(to:file(peer))
        XCTAssertFalse(try session().allowsQuick(protected:[],automatic:false))
        try original.write(to:file(peer))
        try box.seal([]).write(to:local)
        XCTAssertFalse(try session().allowsQuick(protected:[],automatic:false))
    }
    func testInterruptedCommitForcesPreview() throws {
        let newItem = Item()
        try box.seal([item,newItem]).write(to:file(peer))
        let plan = try session()
        let (expected,_) = try plan.commit(box:box,local:local,choices:[:],journal:true)
        // Simulate losing power after writing our shared file, before updating the local vault.
        try original.write(to:local)
        try FileManager.default.removeItem(at:cache)
        let retry = try session()
        XCTAssertTrue(retry.recovering)
        XCTAssertFalse(retry.allowsQuick(protected:[],automatic:false))
        XCTAssertEqual(try Disk.read(file(id)),expected)
        XCTAssertEqual(try Disk.read(local),original)
        XCTAssertTrue(retry.sharedMatchesAttempt)
        XCTAssertFalse(retry.localMatchesAttempt)
        XCTAssertTrue(retry.reviewingRecovery)
        XCTAssertEqual(SyncImpact(retry.merge.differences,choices:[:],reviewAll:true).pending,1)
        XCTAssertThrowsError(try retry.commit(box:box,local:local,choices:[:],journal:true))
        XCTAssertEqual(try Disk.read(local),original)
        let (data,items) = try retry.commit(box:box,local:local,choices:[newItem.id:.remote],journal:true)
        try retry.finishJournal(box:box)
        XCTAssertEqual(items.count,2)
        XCTAssertEqual(try Disk.read(local),data)
        XCTAssertEqual(try Disk.read(file(id)),data)
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath:local.deletingLastPathComponent().path).contains { $0.hasPrefix("SyncPending-") })
    }
    func testTamperedJournalAndBaseline() throws {
        try box.seal([]).write(to:cache)
        XCTAssertThrowsError(try session())
        try original.write(to:cache)
        _ = try session().commit(box:box,local:local,choices:[:],journal:true)
        let files = try FileManager.default.contentsOfDirectory(at:local.deletingLastPathComponent(),includingPropertiesForKeys:nil)
        let ticket = try XCTUnwrap(files.first { $0.lastPathComponent.hasPrefix("SyncPending-") })
        var data = try Data(contentsOf:ticket)
        data[0] ^= 1
        try data.write(to:ticket)
        XCTAssertThrowsError(try session())
        XCTAssertEqual(try Disk.read(local),original)
    }
}

extension SyncPolicyTests {
    func testUnfinishedJournalBlocksAnOlderPreviewEvenWithoutFileChanges() throws {
        let old = try session(), current = try session()
        _ = try current.commit(box:box,local:local,choices:[:],journal:true)
        XCTAssertTrue(FolderSession.interrupted(folder:folder,local:local,salt:box.salt))
        XCTAssertThrowsError(try old.commit(box:box,local:local,choices:[:],journal:true))
        XCTAssertThrowsError(try old.finishJournal(box:box))
        XCTAssertTrue(try session().recovering)
        try current.finishJournal(box:box)
        XCTAssertFalse(FolderSession.interrupted(folder:folder,local:local,salt:box.salt))
    }

    func testRecoveryPreviewInvalidatedIfJournalRemoved() throws {
        let initial = try session()
        _ = try initial.commit(box:box,local:local,choices:[:],journal:true)
        let pending = try session()
        XCTAssertTrue(pending.sharedMatchesAttempt && pending.localMatchesAttempt)
        try initial.finishJournal(box:box)
        XCTAssertThrowsError(try pending.commit(box:box,local:local,choices:[:],journal:true))
        XCTAssertEqual(try Disk.read(local),original)
    }

    func testRecoveryRequiresExplicitOneSidedDeletion() throws {
        let first = try session()
        _ = try first.commit(box:box,local:local,choices:[:],journal:true)
        try box.seal([]).write(to:file(peer))
        let review = try session()
        XCTAssertFalse(review.allowsQuick(protected:[],automatic:true))
        XCTAssertThrowsError(try review.commit(box:box,local:local,choices:[:],journal:true))
        XCTAssertThrowsError(try review.commit(box:box,local:local,choices:[item.id:.both],journal:true))
        XCTAssertEqual(try Disk.read(local),original)
        let choices = [item.id:Decision.remote]
        XCTAssertEqual(SyncImpact(review.merge.differences,choices:choices,reviewAll:true).removed,1)
        let (_,items) = try review.commit(box:box,local:local,choices:choices,journal:true)
        XCTAssertTrue(items.isEmpty)
        XCTAssertThrowsError(try first.finishJournal(box:box))
        try review.finishJournal(box:box)
    }

    func testInterruptedUnpairedPublicationDoesNotRequireInvisibleChoices() throws {
        try FileManager.default.removeItem(at:file(peer))
        func preview() throws -> FolderSession {
            let current = try Disk.read(local)
            return try FolderSession(folder:folder,device:id,expectedPeer:nil,connected:true,
                              local:local,source:current,box:box,items:box.open(current))
        }
        let first = try preview()
        _ = try first.commit(box:box,local:local,choices:[:],journal:true)
        let review = try preview()
        XCTAssertTrue(review.recovering)
        XCTAssertFalse(review.reviewingRecovery)
        let (_,items) = try review.commit(box:box,local:local,choices:[:],journal:true)
        XCTAssertEqual(items,[item])
        try review.finishJournal(box:box)
    }
}

import Foundation
import XCTest
import CryptoKit
import VaultCore

final class IntegrityTests:XCTestCase {
    private let box = Box(salt:Data(repeating:7,count:16),key:SymmetricKey(size:.bits256))
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
    private var local:URL { VaultSlot.personal(in:root).file }
    private var shared:URL { root.deletingLastPathComponent().appendingPathComponent(root.lastPathComponent+"-share",isDirectory:true) }
    override func setUpWithError() throws {
        for folder in [root,shared] { try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true) }
    }
    override func tearDown() {
        for folder in [root,shared] { try? FileManager.default.removeItem(at:folder) }
        super.tearDown()
    }
    func testPendingSaveBlocksOtherWrites() throws {
        let bytes = try box.seal([])
        try Disk.commit(bytes,to:local,replacing:nil)
        let device = UUID()
        func plan() throws -> FolderSession {
            try FolderSession(folder:shared,device:device,expectedPeer:nil,connected:false,local:local,source:bytes,box:box,items:[])
        }
        let preview = try plan()
        XCTAssertTrue(preview.matchesSnapshot(bytes))
        XCTAssertFalse(preview.matchesSnapshot(try box.seal([Item()])))
        let old = try Recovery(root:root,box:box).checkpoint(bytes)
        try PendingSave.begin(root:root,entry:old,snapshot:bytes)
        XCTAssertThrowsError(try Health.beforeUpdate(root:root))
        XCTAssertThrowsError(try plan())
        XCTAssertThrowsError(try preview.commit(box:box,local:local,choices:[:]))
        XCTAssertEqual(try Disk.read(local),bytes)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath:shared.path).isEmpty)
        XCTAssertEqual(try PendingSave.reconcile(root,current:bytes),.previous)
        XCTAssertEqual(try Health.beforeUpdate(root:root),1)
    }
    func testInvalidAttachmentsRejectedBeforeRestoreAndSync() throws {
        let file = try Attachment(name:"scan.png",bytes:Data([1,2,3]))
        var item = Item()
        item.info.files = [file,file]
        let bad = try box.seal([item])
        let archive = Recovery(root:root,box:box)
        let entry = try archive.checkpoint(bad)
        XCTAssertThrowsError(try archive.read(entry))
        XCTAssertThrowsError(try Health.verifiedItems(bad,box:box))
        let valid = try box.seal([])
        try Disk.commit(valid,to:local,replacing:nil)
        try Disk.checkedCopy(bad,to:shared.appendingPathComponent("KongPass-" + UUID().uuidString + ".kongpass"))
        XCTAssertThrowsError(try FolderSession(folder:shared,device:UUID(),expectedPeer:nil,connected:false,local:local,source:valid,box:box,items:[]))
        XCTAssertEqual(try Disk.read(local),valid)
        item.info.files = [file]
        XCTAssertEqual(try Health.verifiedItems(box.seal([item]),box:box),[item])
    }
    func testConcurrentCommitsRejectStaleSnapshot() throws {
        let original = try box.seal([])
        let candidates = try (0..<8).map { _ in try box.seal([Item()]) }
        let path = local
        try Disk.commit(original,to:path,replacing:nil)
        let results = (0..<8).map { _ in OperationResult() }
        DispatchQueue.concurrentPerform(iterations:8) { i in
            do { try Disk.commit(candidates[i],to:path,replacing:original); results[i].saved = true }
            catch Failure.changed { results[i].stale = true }
            catch { }
        }
        XCTAssertEqual(results.filter { $0.saved }.count,1)
        XCTAssertEqual(results.filter { $0.stale }.count,7)
        let n = try XCTUnwrap(results.firstIndex { $0.saved })
        XCTAssertEqual(try Disk.read(path),candidates[n])
    }
    private final class OperationResult:@unchecked Sendable {
        var saved = false
        var stale = false
    }
    func testFileIndexReuseAndResultsLimit() throws {
        var item = AssetProfile.note.make()
        item.info.files = [try Attachment(name:"资料.pdf",bytes:Data([1]))]
        var records = [item]
        for _ in 0..<120 {
            var login = Item()
            login.name = "资料"
            records.append(login)
        }
        let original = Catalog(records)
        let reused = Catalog(records,reusing:original)
        let rows = reused.access("资料",limit:8)
        XCTAssertEqual(rows.count,8)
        XCTAssertTrue(rows.contains { $0.filename == "资料.pdf" })
        XCTAssertEqual(reused.access("zl",scope:.files).first?.filename,"资料.pdf")
        records[0].info.files = [try Attachment(name:"文稿.pdf",bytes:Data([1]))]
        let renamed = Catalog(records,reusing:reused)
        XCTAssertTrue(renamed.access("zl",scope:.files).isEmpty)
        XCTAssertEqual(renamed.access("wg",scope:.files).first?.filename,"文稿.pdf")
    }
}

extension IntegrityTests {
    func testWriterPreservesPriorVersionAndTrash() throws {
        let item = Item(kind:.login)
        let original = try box.seal([item])
        try Disk.checkedCopy(original,to:local)
        let archive = Recovery(root:root,box:box)
        let result = try VaultWriter.write(file:local,box:box,snapshot:original,previous:Catalog([item]),
            proposed:[],removed:[item])
        XCTAssertEqual(try Disk.read(local),result.bytes)
        XCTAssertTrue(result.catalog.items.isEmpty)
        XCTAssertFalse(PendingSave.pending(root))
        XCTAssertFalse(result.cleanupPending)
        let history = try XCTUnwrap(archive.list(.history).first)
        XCTAssertEqual(try Disk.read(history.id),original)
        let trash = try XCTUnwrap(archive.list(.trash).first)
        XCTAssertEqual(try archive.read(trash).0,[item])
    }

    func testWriterRejectsChangedFileAndPendingSave() throws {
        let bytes = try box.seal([])
        try Disk.checkedCopy(bytes,to:local)
        let archive = Recovery(root:root,box:box)
        XCTAssertThrowsError(try VaultWriter.write(file:local,box:box,snapshot:box.seal([]),
            previous:Catalog([]),proposed:[Item()]))
        XCTAssertTrue(try archive.list(.history).isEmpty)
        let entry = try archive.checkpoint(bytes)
        try PendingSave.begin(root:root,entry:entry,snapshot:bytes)
        XCTAssertThrowsError(try VaultWriter.write(file:local,box:box,snapshot:bytes,
            previous:Catalog([]),proposed:[Item()]))
        XCTAssertTrue(PendingSave.pending(root))
        XCTAssertEqual(try Disk.read(local),bytes)
    }

    func testWriterDoesNotPublishInvalidDraft() throws {
        let bytes = try box.seal([])
        try Disk.checkedCopy(bytes,to:local)
        let item = Item()
        XCTAssertThrowsError(try VaultWriter.write(file:local,box:box,snapshot:bytes,
            previous:Catalog([]),proposed:[item,item],importing:true))
        XCTAssertEqual(try Disk.read(local),bytes)
        XCTAssertFalse(PendingSave.pending(root))
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath:root.path).contains { $0.hasPrefix("BeforeImport-") })
    }

    func testWriterRestoresDatesAndBacksUpImport() throws {
        let bytes = try box.seal([])
        try Disk.checkedCopy(bytes,to:local)
        var item = Item()
        item.info.addedAt = Date(timeIntervalSince1970:10000)
        let r = try VaultWriter.write(file:local,box:box,snapshot:bytes,
            previous:Catalog([]),proposed:[item],restoring:true,importing:true)
        XCTAssertEqual(r.catalog.items.first?.info.addedAt,item.info.addedAt)
        XCTAssertEqual(try box.open(Disk.read(local)),[item])
        let copy = try XCTUnwrap(FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:nil)
            .first { $0.lastPathComponent.hasPrefix("BeforeImport-") })
        XCTAssertEqual(try Disk.read(copy),bytes)
    }
}

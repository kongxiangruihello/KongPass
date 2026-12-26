import XCTest
import VaultCore
import CryptoKit

final class VersionTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
    private let box = Box(salt:Data(repeating:2,count:16),key:SymmetricKey(size:.bits256))
    private let now = Date(timeIntervalSince1970:1700000000)
    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at:root); super.tearDown() }

    func testScheduleAndRetention() throws {
        var plan = BackupPlan(folder:root,hours:6,days:7)
        let archive = Recovery(root:root,box:box)
        let data = try box.seal([Item()])
        XCTAssertFalse(plan.due(now))
        XCTAssertThrowsError(try plan.run(data,box:box))
        plan.enabled = true
        XCTAssertTrue(plan.due(now))
        XCTAssertEqual(try plan.run(data,box:box,now:now),0)
        plan = try JSONDecoder().decode(BackupPlan.self,from:JSONEncoder().encode(plan))
        XCTAssertFalse(plan.due(now.addingTimeInterval(21599)))
        XCTAssertTrue(plan.due(now.addingTimeInterval(21600)))
        let first = try XCTUnwrap(archive.list(.automatic).first)
        let manual = first.id.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".kongpass")
        try Disk.checkedCopy(data,to:manual)
        let checkpoint = try archive.checkpoint(data)
        XCTAssertEqual(try plan.run(data,box:box,now:now.addingTimeInterval(8*86400)),0)
        XCTAssertFalse(FileManager.default.fileExists(atPath:first.id.path))
        XCTAssertEqual(try Disk.read(manual),data)
        XCTAssertEqual(try Disk.read(checkpoint.id),data)
        XCTAssertEqual(try archive.list(.automatic).count,2)
    }
    func testChangedBackupIsPreserved() throws {
        var plan = BackupPlan(folder:root,days:7)
        plan.enabled = true
        let data = try box.seal([])
        _ = try plan.run(data,box:box,now:now)
        let entry = try XCTUnwrap(Recovery(root:root,box:box).list(.automatic).first)
        let changed = try box.seal([Item()])
        try changed.write(to:entry.id)
        XCTAssertEqual(try plan.run(data,box:box,now:now.addingTimeInterval(8*86400)),1)
        XCTAssertEqual(try Disk.read(entry.id),changed)
    }
    func testFailedVerificationNeverExpiresGoodBackup() throws {
        var plan = BackupPlan(folder:root,days:7)
        plan.enabled = true
        var data = try box.seal([])
        _ = try plan.run(data,box:box,now:now)
        let archive = Recovery(root:root,box:box)
        let entry = try XCTUnwrap(archive.list(.automatic).first)
        data[data.count-1] ^= 1
        XCTAssertThrowsError(try plan.run(data,box:box,now:now.addingTimeInterval(8*86400)))
        XCTAssertEqual(plan.last,now)
        XCTAssertEqual(try archive.list(.automatic).count,1)
        XCTAssertEqual(try archive.read(entry).0,[])
    }
    func testSingleReplacementAndComparison() throws {
        var old = Item()
        old.password = "synthetic-old"
        var current = old
        current.password = "synthetic-new"
        let untouched = Item(), removed = Item(), added = Item()
        let live = [untouched,current,added]
        let diff = VersionDiff(backup:[old,untouched,removed],current:live)
        XCTAssertEqual(diff.missing,1)
        XCTAssertEqual(diff.added,1)
        XCTAssertEqual(diff.changed,[old.id])
        XCTAssertEqual(VersionDiff.fields(old,current),"密码")
        XCTAssertEqual(try VersionDiff.replace(old,in:live),[untouched,old,added])
        XCTAssertThrowsError(try VersionDiff.replace(removed,in:live))
    }
    func testInterruptedSave() throws {
        let data = try box.seal([Item()])
        let entry = try Recovery(root:root,box:box).checkpoint(data)
        try PendingSave.begin(root:root,entry:entry,snapshot:data)
        XCTAssertTrue(PendingSave.pending(root))
        XCTAssertEqual(try Disk.read(PendingSave.checkpoint(root)),data)
        try box.seal([]).write(to:entry.id)
        XCTAssertThrowsError(try PendingSave.checkpoint(root))
        PendingSave.finish(root)
        XCTAssertFalse(PendingSave.pending(root))
    }
}

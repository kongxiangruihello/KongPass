import XCTest
import VaultCore
import CryptoKit

final class RecoveryTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
    private let box = Box(salt:Data(repeating:3,count:16),key:SymmetricKey(size:.bits256))
    override func tearDown() { try? FileManager.default.removeItem(at:root); super.tearDown() }
    func testTrashRoundTripAndCollision() throws {
        let a = Recovery(root:root,box:box)
        var i = Item()
        i.name = "私人模拟资料"; i.password = "secret fixture"
        i.info.files = [try Attachment(name:"memo.txt",bytes:Data("secret fixture".utf8))]
        let entry = try a.discard(i)
        XCTAssertNil(try Disk.read(entry.id).range(of:Data(i.password.utf8)))
        let (list,hash) = try a.read(entry)
        XCTAssertEqual(list,[i])
        let next = Recovery.insert(list[0],into:[i])
        XCTAssertNotEqual(next[0].id,next[1].id)
        XCTAssertEqual(next[1].info.files,i.info.files)
        XCTAssertEqual(try box.open(box.seal(next)),next)
        try a.purge(entry,matching:hash)
        XCTAssertTrue(try a.list(.trash).isEmpty)
    }
    func testRecoveryFromListedURLs() throws {
        let a = Recovery(root:root,box:box)
        let item = Item()
        _ = try a.discard(item)
        _ = try a.checkpoint(box.seal([item]))
        let history = try XCTUnwrap(a.list(.history).first)
        let trash = try XCTUnwrap(a.list(.trash).first)
        XCTAssertEqual(try a.read(history).0,[item])
        let (list,hash) = try a.read(trash)
        XCTAssertEqual(list,[item])
        try a.purge(trash,matching:hash)
        XCTAssertTrue(try a.list(.trash).isEmpty)
        XCTAssertEqual(try a.list(.history).count,1)
    }
    func testRetention() throws {
        let a = Recovery(root:root,box:box)
        let t = try a.discard(Item())
        let manual = root.appendingPathComponent("BeforeSync-test.kongpass")
        try Disk.checkedCopy(box.seal([]),to:manual)
        for n in 1...13 {
            var item = Item(); item.name = String(n)
            let e = try a.checkpoint(box.seal([item]))
            try a.trim(keeping:e)
            XCTAssertEqual(try a.read(e).0,[item])
        }
        XCTAssertEqual(try a.list(.history).count,10)
        XCTAssertEqual(try a.list(.trash).first?.id,t.id)
        XCTAssertEqual(try box.open(Disk.read(manual)),[])
    }
    func testChangedCorruptAndForeign() throws {
        let a = Recovery(root:root,box:box)
        let e = try a.discard(Item())
        let hash = try a.read(e).1
        try box.seal([Item()]).write(to:e.id)
        XCTAssertThrowsError(try a.read(e,matching:hash))
        XCTAssertThrowsError(try a.purge(e,matching:hash))
        let foreign = Box(salt:box.salt,key:SymmetricKey(size:.bits256))
        XCTAssertThrowsError(try Recovery(root:root,box:foreign).read(e))
        try Data([0]).write(to:e.id)
        XCTAssertThrowsError(try a.read(e))
    }
}

extension RecoveryTests {
    func testPreservedCopySurvivesRollingCleanup() throws {
        let a = Recovery(root:root,box:box)
        let item = Item()
        let bytes = try box.seal([item])
        let old = try a.checkpoint(bytes)
        let hash = try a.read(old).1
        let pinned = try a.preserve(old,matching:hash)
        XCTAssertEqual(pinned.bytes,bytes.count)
        for _ in 0..<12 {
            let entry = try a.checkpoint(box.seal([]))
            try a.trim(keeping:entry)
        }
        XCTAssertEqual(try a.list(.history).count,10)
        XCTAssertEqual(try a.list(.pinned).count,1)
        XCTAssertEqual(try a.read(pinned,matching:hash).0,[item])
        XCTAssertThrowsError(try a.purge(pinned,matching:hash))
        try a.removePreserved(pinned,matching:hash)
        XCTAssertTrue(try a.list(.pinned).isEmpty)
        XCTAssertEqual(try a.list(.history).count,10)
    }

    func testPreservationRejectsChangedOrWrongArea() throws {
        let a = Recovery(root:root,box:box)
        let original = try box.seal([Item()])
        let old = try a.checkpoint(original)
        let hash = try a.read(old).1
        let copy = try a.preserve(old,matching:hash)
        XCTAssertThrowsError(try a.removePreserved(old,matching:hash))
        XCTAssertThrowsError(try a.preserve(copy,matching:hash))
        try box.seal([]).write(to:copy.id)
        XCTAssertThrowsError(try a.removePreserved(copy,matching:hash))
        try box.seal([]).write(to:old.id)
        XCTAssertThrowsError(try a.preserve(old,matching:hash))
        XCTAssertEqual(try a.list(.pinned).count,1)
    }

    func testPendingSaveProtectsPreservedCopies() throws {
        let a = Recovery(root:root,box:box)
        let original = try box.seal([])
        let old = try a.checkpoint(original)
        let hash = try a.read(old).1
        let copy = try a.preserve(old,matching:hash)
        try PendingSave.begin(root:root,entry:old,snapshot:original)
        XCTAssertThrowsError(try a.removePreserved(copy,matching:hash))
        XCTAssertEqual(try Disk.read(copy.id),original)
    }
}

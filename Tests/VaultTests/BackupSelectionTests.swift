import XCTest
import VaultCore

final class BackupSelectionTests: XCTestCase {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let pass = "previous-fixture"
    override func tearDown() { try? FileManager.default.removeItem(at:file); super.tearDown() }

    func testSelectiveAcrossPasswords() throws {
        var a = Item(kind:.login)
        a.name = "fixture"; a.password = "old-fixture"
        a.info.files = [try Attachment(name:"note",bytes:Data([1,2,3]))]
        let b = Item(kind:.memo), c = Item(kind:.card), d = Item(kind:.license)
        let snapshot = try Box.derive(pass).seal([a,b,c,d])
        try Disk.checkedCopy(snapshot,to:file)
        var changed = a; changed.password = "current-fixture"
        let current = Catalog([changed,b])
        let preview = try BackupSelection(file:file,password:pass)
        let additions = try preview.additions([a.id,b.id,c.id],current:current)
        XCTAssertEqual(additions.count,2)
        XCTAssertNotEqual(additions[0].id,a.id)
        XCTAssertEqual(additions[0].password,a.password)
        XCTAssertEqual(additions[0].info.files,a.info.files)
        XCTAssertEqual(additions[1],c)
        let next = try Box.derive("fresh-fixture")
        let result = current.items + additions
        XCTAssertEqual(try next.open(next.seal(result)),result)
        XCTAssertEqual(try Disk.read(file),snapshot)
        XCTAssertTrue(try preview.additions([b.id],current:current).isEmpty)
    }
    func testChangedFileAndWrongPassword() throws {
        let box = try Box.derive(pass)
        let item = Item()
        try Disk.checkedCopy(box.seal([item]),to:file)
        XCTAssertThrowsError(try BackupSelection(file:file,password:"wrong"))
        let preview = try BackupSelection(file:file,password:pass)
        XCTAssertThrowsError(try preview.additions([UUID()],current:Catalog([])))
        try box.seal([]).write(to:file,options:.atomic)
        XCTAssertThrowsError(try preview.additions([item.id],current:Catalog([])))
    }
}

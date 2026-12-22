import XCTest
import VaultCore

final class BoxTests: XCTestCase {
    func testBackup() throws {
        let b = try Box.derive("模拟🔑password")
        var i = Item()
        i.name = "上海大学测试账户"
        i.password = Item.generate()
        i.star = true
        i.note = "课程资料"
        let d = try b.seal([i])
        XCTAssertNil(d.range(of: Data(i.password.utf8)))
        XCTAssertNil(d.range(of: Data(i.name.utf8)))
        XCTAssertNotEqual(d, try b.seal([i]))
        let restored = try Box.derive("模拟🔑password", salt: Box.getSalt(d))
        XCTAssertEqual(try restored.open(d), [i])
        XCTAssertThrowsError(try Box.derive("wrong", salt: b.salt).open(d))
        for index in [0,8,24,37,d.count-1] {
            var modified = d
            modified[index] ^= 1
            XCTAssertThrowsError(try restored.open(modified))
        }
        XCTAssertThrowsError(try b.open(d.prefix(40)))
        XCTAssertThrowsError(try b.open(b.seal([i,i])))
        XCTAssertTrue(i.matches("课程"))
        XCTAssertFalse(i.matches(i.password))
        XCTAssertEqual(i.password.count, 24)
    }
    func testStorage() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let box = try Box.derive("test")
        let old = try box.seal([])
        let new = try box.seal([Item()])
        try Disk.commit(old, to: url, replacing: nil)
        XCTAssertThrowsError(try Disk.commit(new, to: url, replacing: nil))
        try Disk.commit(new, to: url, replacing: old)
        XCTAssertThrowsError(try Disk.commit(old, to: url, replacing: old))
        XCTAssertEqual(try box.open(Disk.read(url)).count, 1)
    }
}

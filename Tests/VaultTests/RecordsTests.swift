import XCTest
import CryptoKit
import VaultCore

final class RecordsTests: XCTestCase {
    func testMigration() throws {
        let box = try Box.derive("fixture🔐")
        let header = Data("KPASS001".utf8) + box.salt
        let oldJSON = Data("""
        [{"id":"358A15EC-B919-41FB-9224-B7AEBCFE9ADD","name":"Library","login":"user","password":"fixture-password","site":"https://example.com","note":"资料","category":"教学科研","star":true}]
        """.utf8)
        let old = header + (try XCTUnwrap(AES.GCM.seal(oldJSON,using:box.key,authenticating:header).combined))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:folder) }
        let url = folder.appendingPathComponent("vault.kongpass")
        try Disk.commit(old,to:url,replacing:nil)
        var list = try box.open(Disk.read(url))
        XCTAssertEqual(list.first?.info.type,.login)
        XCTAssertEqual(list.first?.password,"fixture-password")
        XCTAssertEqual(list.first?.star,true)
        list[0].info.tags = ["高校"]
        let updated = try box.seal(list)
        XCTAssertFalse(Box.legacy(updated))
        try Disk.commit(updated,to:url,replacing:old)
        let copies = try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil).filter { $0.lastPathComponent.hasPrefix("Before-") }
        XCTAssertEqual(copies.count,1)
        XCTAssertEqual(try Disk.read(XCTUnwrap(copies.first)),old)
        XCTAssertEqual(try box.open(Disk.read(url)),list)
        var changed = updated
        changed[7] = 49
        XCTAssertThrowsError(try box.open(changed))
        try Disk.commit(old,to:url,replacing:updated)
        XCTAssertEqual(try box.open(Disk.read(url)).first?.note,"资料")
    }
    func testTemplates() throws {
        let box = try Box.derive("mock-test")
        var list = [Item]()
        for kind in Kind.allCases {
            var i = Item(kind:kind)
            i.name = kind.title
            XCTAssertNotNil(i.missing)
            switch kind {
            case .login: i.password = "secret123"
            case .memo: i.note = "secret123"
            default: i.info.fields[0].value = "secret123"
            }
            var f = Extra()
            f.label = "测试字段"
            f.value = "private-token"
            i.info.fields.append(f)
            XCTAssertFalse(i.matches("private-token"))
            XCTAssertFalse(i.matches("secret123"))
            i.info.fields[i.info.fields.count-1].secret = false
            XCTAssertTrue(i.matches("private-token"))
            i.info.tags = Item.tags(from:"  ABC，abc、学术, 学术 ,科研；,")
            XCTAssertEqual(i.info.tags,["ABC","学术","科研"])
            XCTAssertTrue(i.matches("学术"))
            XCTAssertTrue(i.included(in:"t:科研"))
            XCTAssertTrue(i.included(in:"k:" + kind.rawValue))
            XCTAssertFalse(i.included(in:"+"))
            XCTAssertNil(i.missing)
            list.append(i)
        }
        let encrypted = try box.seal(list)
        XCTAssertNil(encrypted.range(of:Data("secret123".utf8)))
        XCTAssertEqual(try box.open(encrypted),list)
    }
}

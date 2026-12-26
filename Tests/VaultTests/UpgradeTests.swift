import XCTest
import CryptoKit
import VaultCore

final class UpgradeTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let box = Box(salt:Data(repeating:1,count:16),key:SymmetricKey(size:.bits256))
    override func setUpWithError() throws { try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true) }
    override func tearDown() { try? FileManager.default.removeItem(at:root); super.tearDown() }

    func testAllContainerVersions() throws {
        let fixture = Data("""
        [{"id":"358A15EC-B919-41FB-9224-B7AEBCFE9ADD","name":"Demo","login":"test","password":"fixture","site":"","note":"备份","category":"工作","star":true}]
        """.utf8)
        for magic in ["KPASS001","KPASS002","KPASS003","KPASS004"] {
            let header = Data(magic.utf8) + box.salt
            let bytes = header + (try XCTUnwrap(AES.GCM.seal(fixture,using:box.key,authenticating:header).combined))
            let decoded = try box.open(bytes)
            XCTAssertEqual(decoded.first?.note,"备份")
            XCTAssertNil(decoded.first?.info.expiresOn)
            let updated = try box.seal(decoded)
            XCTAssertTrue(updated.starts(with:Data("KPASS004".utf8)))
            XCTAssertEqual(try box.open(updated),decoded)
        }
    }
    func testFileGuards() throws {
        let item = Item()
        XCTAssertThrowsError(try box.seal([item,item]))
        let url = root.appendingPathComponent("demo")
        let alias = root.appendingPathComponent("alias")
        try Disk.checkedCopy(box.seal([item]),to:url)
        try FileManager.default.createSymbolicLink(at:alias,withDestinationURL:url)
        XCTAssertThrowsError(try Disk.read(alias))
        XCTAssertThrowsError(try Disk.read(root))
        XCTAssertEqual(try box.open(Disk.read(url)),[item])
    }
    func testStreamingUpdate() throws {
        let file = root.appendingPathComponent("fixture")
        let data = Data(repeating:31,count:600001)
        let digest = SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
        let json = Data("""
        {"name":"test","size":\(data.count),"digest":"sha256:\(digest)"}
        """.utf8)
        let asset = try JSONDecoder().decode(Release.Asset.self,from:json)
        try data.write(to:file)
        XCTAssertTrue(try asset.verifyFile(file))
        try Data(repeating:20,count:data.count).write(to:file)
        XCTAssertFalse(try asset.verifyFile(file))
        try data.dropLast().write(to:file)
        XCTAssertFalse(try asset.verifyFile(file))
        XCTAssertTrue(Release.downloadURL(try XCTUnwrap(URL(string:"https://release-assets.githubusercontent.com/sample"))))
        for value in ["http://github.com/a","https://github.com:8443/a","https://example.org/a"] {
            XCTAssertFalse(Release.downloadURL(try XCTUnwrap(URL(string:value))))
        }
    }
    func testSearchWithinSite() throws {
        var a = Item(), b = Item()
        a.name = "Library"; a.login = "user1"; a.password = "fixture"; a.category = "高校"
        b.name = "Library"; b.login = "user2"; b.password = "fixture"
        XCTAssertEqual(Site.choiceIndices([a,b],query:"library 高校"),[0])
        XCTAssertEqual(Site.choiceIndices([a,b],query:"USER2"),[1])
        XCTAssertTrue(Site.choiceIndices([a,b],query:"fixture").isEmpty)
    }
    func testRebuildMatchesNewIndex() {
        var a = Item(), b = Item()
        a.name = "B"; b.name = "A"; a.login = "student"
        let original = Catalog([a,b])
        a.login = "staff"; b.star = true
        for list in [[a,b],[b,a],[a],[a,b,Item()]] {
            let updated = Catalog(list,reusing:original)
            let clean = Catalog(list)
            for q in ["","staff","student"] {
                XCTAssertEqual(updated.results(q),clean.results(q))
                XCTAssertEqual(updated.results(q,favorites:true),clean.results(q,favorites:true))
            }
        }
        a.name = "0"
        XCTAssertEqual(Catalog([a,b],reusing:original).results("").first,a)
        a.name = "B"; a.info.pinned = true
        XCTAssertEqual(Catalog([a,b],reusing:original).results("").first,a)
    }
    func testLargeEdit() {
        var rows = (0..<10000).map { n -> Item in
            var item = Item()
            item.name = "教学账户 \(n)"
            item.login = "user\(n)@example.org"
            item.password = "OnlyForTesting-\(n)"
            return item
        }
        let initial = Catalog(rows)
        rows[500].star = true
        let start = Date()
        let edited = Catalog(rows,reusing:initial)
        let middle = Date()
        let fresh = Catalog(rows)
        let end = Date()
        XCTAssertEqual(edited.results("",filter:"+"),fresh.results("",filter:"+"))
        print("Catalog edit 10000 reused / fresh ms:",Int(middle.timeIntervalSince(start)*1000),Int(end.timeIntervalSince(middle)*1000))
    }
}

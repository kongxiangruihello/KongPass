import XCTest
import VaultCore

final class CatalogTests: XCTestCase {
    func testIndexAndPrivacy() throws {
        var i = Item(kind:.login)
        i.name = "École 12"; i.login = "Staff"; i.info.tags = ["教研"]
        i.password = "excludePassword"; i.info.seed = "excludeSeed"
        var extra = Extra()
        extra.label = "备用"; extra.value = "excludeHidden"; i.info.fields = [extra]
        var n = Item(kind:.memo)
        n.note = "excludeMemo"; n.star = true; n.name = "Z"
        n.info.files = [try Attachment(name:"excludeFile",bytes:Data("excludeContent".utf8))]
        let c = Catalog([n,i])
        XCTAssertEqual(c.results("ecole 教研 STAFF"),[i])
        XCTAssertEqual(c.results("",favorites:true).first?.id,n.id)
        XCTAssertEqual(c.results("",filter:"files"),[n])
        XCTAssertEqual(c.results("",filter:"t:教研"),[i])
        XCTAssertTrue(c.results("exclude").isEmpty)
        XCTAssertEqual(c.counts["+"],1)
        XCTAssertEqual(c.counts["files"],1)
        XCTAssertNil(Catalog([]).item(i.id))
    }
    func testExpiryAndSettings() {
        XCTAssertFalse(Privacy.expired(last:20,now:319.9,minutes:5))
        XCTAssertTrue(Privacy.expired(last:20,now:320,minutes:5))
        XCTAssertTrue(Privacy.expired(last:20,now:80,minutes:1))
        XCTAssertEqual(Privacy.timeout(0),5)
        XCTAssertEqual(Privacy.lifetime(-1),30)
        XCTAssertEqual(Privacy.lifetime(10),10)
    }
    func testPreservesExistingBackup() throws {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:u) }
        try Disk.checkedCopy(Data([1,2,3]),to:u)
        XCTAssertThrowsError(try Disk.checkedCopy(Data([4,5,6]),to:u))
        XCTAssertEqual(try Data(contentsOf:u),Data([1,2,3]))
    }
    func testLargeLibrary() {
        let list = (0..<10000).map { n -> Item in
            var i = Item()
            i.name = "教学账户 " + String(n)
            i.login = "user" + String(n) + "@example.org"
            i.password = "OnlyForTesting-" + String(n)
            i.star = n % 10 == 0
            return i
        }
        let c = Catalog(list)
        let start = Date()
        for _ in 0..<10 {
            XCTAssertEqual(c.results("教学 user9999@").count,1)
            XCTAssertEqual(c.results("",filter:"+").count,1000)
        }
        print("Catalog 10000 / 20 queries ms:",Int(Date().timeIntervalSince(start)*1000))
    }
}

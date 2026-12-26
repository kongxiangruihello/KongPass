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
    func testTimelinePreservesUnknownDates() throws {
        var legacy = Item()
        legacy.name = "old"
        legacy.info.passwordUpdated = Date(timeIntervalSince1970:100)
        let old = Catalog([legacy])
        XCTAssertTrue(old.results("",filter:"added").isEmpty)
        XCTAssertTrue(old.results("",filter:"modified").isEmpty)
        let when = Date(timeIntervalSince1970:1000)
        var fresh = Item(kind:.memo)
        fresh.name = "new"
        let current = old.stamped([legacy,fresh],now:when)
        XCTAssertEqual(current[0],legacy)
        XCTAssertEqual(current[1].info.addedAt,when)
        XCTAssertNil(current[1].info.modifiedAt)
        let snapshot = Catalog(current)
        XCTAssertEqual(snapshot.stamped(current),current)
        var edited = current
        edited[0].category = "工作"
        edited[1].star = true
        let changed = snapshot.stamped(edited,now:when.addingTimeInterval(1))
        XCTAssertNil(changed[0].info.addedAt)
        XCTAssertEqual(changed[1].info.addedAt,when)
        XCTAssertEqual(changed[0].info.modifiedAt,when.addingTimeInterval(1))
        let box = try Box.derive("synthetic-test")
        XCTAssertEqual(try box.open(box.seal(changed)),changed)
    }
    func testTimelineOrderAndSearch() {
        let list = (0..<61).map { n -> Item in
            var item = Item()
            item.name = "entry \(n)"
            item.info.addedAt = Date(timeIntervalSince1970:Double(n))
            item.info.modifiedAt = Date(timeIntervalSince1970:Double(100-n))
            return item
        }
        let c = Catalog(list)
        XCTAssertEqual(c.results("",filter:"added"),Array(list.suffix(50).reversed()))
        XCTAssertEqual(c.results("",filter:"modified"),Array(list.prefix(50)))
        XCTAssertEqual(c.results("name:60",filter:"added"),[list[60]])
        XCTAssertFalse(c.accepts(list[0],filter:"added"))
        XCTAssertEqual(c.counts["modified"],50)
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
        let before = Date()
        let c = Catalog(list)
        print("Catalog 10000 index ms:",Int(Date().timeIntervalSince(before)*1000))
        let start = Date()
        for _ in 0..<10 {
            XCTAssertEqual(c.results("教学 user9999@").count,1)
            XCTAssertEqual(c.results("",filter:"+").count,1000)
        }
        print("Catalog 10000 / 20 queries ms:",Int(Date().timeIntervalSince(start)*1000))
    }
}

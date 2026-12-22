import XCTest
import VaultCore

final class AccountTests: XCTestCase {
    func account(_ site: String = "example.org", _ login: String = "User") -> Item {
        var i = Item(kind:.login)
        i.name = "Demo"; i.site = site; i.login = login; i.password = "demo-123"
        return i
    }
    func testMembership() {
        let a = account(), b = account("https://EXAMPLE.org:443/path")
        let c = Catalog([a,b,account("test.example.org"),account("example.org:9443"),
                         account("example.org","user"),account("http://example.org"),account("example.org","")])
        XCTAssertEqual(c.results("",filter:"duplicates"),[a,b])
        XCTAssertEqual(c.peers(a),[b])
        XCTAssertThrowsError(try AccountKey.merge(keeping:a,removing:a))
        XCTAssertThrowsError(try AccountKey.merge(keeping:a,removing:account("other.example.org")))
    }
    func testMergeContent() throws {
        var a = account(), b = account()
        a.note = "A"; b.note = "B"; b.star = true
        a.info.tags = ["教学"]; b.info.tags = ["教学","工作"]
        b.info.files = [try Attachment(name:"t.txt",bytes:Data([1,2]))]
        b.password = "alternate-fixture"
        var extra = Extra(); extra.value = "hidden-fixture"; extra.label = "字段"
        b.info.fields = [extra]
        let x = try AccountKey.merge(keeping:a,removing:b)
        XCTAssertEqual(x.id,a.id)
        XCTAssertTrue(x.star)
        XCTAssertEqual(x.password,a.password)
        XCTAssertEqual(x.info.history?.first?.password,b.password)
        XCTAssertEqual(x.info.files?.first?.bytes,Data([1,2]))
        XCTAssertEqual(x.info.tags,["教学","工作"])
        XCTAssertEqual(x.note,"A\n\nB")
        XCTAssertTrue(Catalog([x]).results("fixture").isEmpty)
        a.info.seed = "seed-A"; b.info.seed = "seed-B"
        XCTAssertThrowsError(try AccountKey.merge(keeping:a,removing:b))
    }
    func testRecentAndLimitedSearch() {
        let items = (0..<15).map { account("example.org","User\($0)") }
        var r = RecentAccounts()
        items.forEach { r.visit($0.id) }
        r.visit(items[8].id)
        let c = Catalog(items)
        XCTAssertEqual(r.ids.count,10)
        XCTAssertEqual(c.results("USER",filter:"recent",limit:2,recent:r.ids),[items[8],items[14]])
        XCTAssertEqual(c.results("user",limit:3),Array(items.prefix(3)))
        XCTAssertEqual(c.results("",limit:0),[])
    }
}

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
    func testPinnedAndSiteChoices() throws {
        var pin = account("https://EXAMPLE.org:443/path","Z")
        pin.info.pinned = true; pin.name = "Z"
        var star = account("example.org","A")
        star.star = true
        let other = account("example.org:8443","Z")
        let sub = account("sub.example.org","Z")
        var empty = account()
        empty.password = ""
        let records = [other,sub,star,pin]
        let c = Catalog(records)
        XCTAssertEqual(c.results("",favorites:true).first,pin)
        XCTAssertEqual(c.results("",filter:"pins"),[pin])
        XCTAssertEqual(c.results("is:pin user:Z"),[pin])
        XCTAssertEqual(c.alternatives(pin),[star])
        let site = try XCTUnwrap(Site("https://example.org"))
        XCTAssertEqual(site.fillChoices(records + [empty]),[pin,star])
        XCTAssertEqual(AccountOrder.descending.sorted(records,favorites:true).first,pin)
        XCTAssertEqual(c.results("",favorites:true).count,4)
    }
    func testNearMatchesAreNotMergeable() {
        let a = account()
        let b = account("example.org"," user ")
        XCTAssertTrue(AccountKey.similar(a,b))
        XCTAssertFalse(AccountKey.similar(a,account("example.org:444","user")))
        XCTAssertThrowsError(try AccountKey.merge(keeping:a,removing:b))
    }
    func testReviewBoundaryAndMerge() throws {
        let time = Date(timeIntervalSince1970:10000)
        var a = account(), b = account()
        a.info.reviewOn = time.addingTimeInterval(1)
        b.info.reviewOn = time; b.info.pinned = true
        let c = Catalog([a,b],now:time)
        XCTAssertEqual(c.results("",filter:"due"),[b])
        XCTAssertEqual(c.nextReview,a.info.reviewOn)
        let merged = try AccountKey.merge(keeping:a,removing:b)
        XCTAssertTrue(merged.isPinned)
        XCTAssertEqual(merged.info.reviewOn,time)
        XCTAssertNil(Catalog([a,b],now:time.addingTimeInterval(1)).nextReview)
    }
    func testLocalRules() throws {
        let box = try Box.derive("synthetic-key")
        let rule = SmartFolder(name:"教学",query:"category:工作 is:pin")
        let sealed = try box.sealFolders([rule])
        XCTAssertEqual(try box.openFolders(sealed),[rule])
        XCTAssertThrowsError(try box.sealFolders([rule,rule]))
        XCTAssertThrowsError(try box.sealFolders([SmartFolder()]))
        var item = account()
        item.category = "工作"
        XCTAssertTrue(Catalog([item]).results(rule.query).isEmpty)
        item.info.pinned = true
        XCTAssertEqual(Catalog([item]).results(rule.query),[item])
        XCTAssertEqual(try box.open(box.seal([item])),[item])
    }
}

import XCTest
import VaultCore

final class AccessSearchTests:XCTestCase {
    func testFilesAndWebIsolation() throws {
        var login = Item(kind:.login)
        login.name = "Portal"
        login.password = "hidden-password"
        login.site = "https://example.org"
        let file = try Attachment(name:"教学资料.PDF",bytes:Data("hidden-content".utf8))
        login.info.files = [file,file,try Attachment(name:"KongPass-Site.png",bytes:Data([2]))]
        let catalog = Catalog([login])
        for key in ["教学","jiaoxue","jxzl","pdf","Portal 教学"] {
            let rows = catalog.access(key)
            XCTAssertEqual(rows.count,2,key)
            XCTAssertEqual(Set(rows.map { $0.id }).count,2)
            XCTAssertTrue(rows.allSatisfy { !$0.copiesPassword && $0.group == .files })
        }
        XCTAssertEqual(catalog.access("",scope:.files).count,2)
        XCTAssertTrue(catalog.access("KongPass-Site").isEmpty)
        XCTAssertTrue(catalog.access("hidden-password").isEmpty)
        XCTAssertTrue(catalog.access("hidden-content").isEmpty)
        XCTAssertTrue(catalog.quickRows("教学",site:try XCTUnwrap(Site(login.site))).isEmpty)
        XCTAssertTrue(catalog.access("Portal").first?.copiesPassword == true)
    }
    func testRecentAndFrequent() {
        var a = Item(kind:.login)
        a.star = true
        let b = WalletTemplate.passport.make()
        let c = AssetProfile.note.make()
        let catalog = Catalog([a,b,c])
        let recent = [b.id,a.id,UUID()]
        let hits = catalog.access("",recent:recent)
        XCTAssertEqual(hits.map { $0.group },[.frequent,.recent,.memo])
        XCTAssertEqual(catalog.access("",scope:.recent,recent:recent).map { $0.item.id },[b.id,a.id])
        XCTAssertEqual(catalog.access("",scope:.frequent).map { $0.item.id },[a.id])
        XCTAssertEqual(catalog.access("",recent:recent,limit:1).count,1)
        XCTAssertTrue(catalog.access("",limit:0).isEmpty)
        XCTAssertTrue(Catalog([]).access("",scope:.recent,recent:recent).isEmpty)
    }
    func testFiltersBeforeLimitAndSecretExclusion() {
        var bank = WalletTemplate.credit.make()
        bank.info.fields[0].value = "secret-card-number"
        bank.name = "学校账户"
        bank.info.tags = ["学校"]
        let catalog = Catalog((0..<100).map { _ in Item(kind:.login) } + [bank])
        XCTAssertEqual(catalog.access("",scope:.card,limit:1).first?.item.id,bank.id)
        XCTAssertEqual(catalog.access("xxzh tag:学校",scope:.card).first?.item.id,bank.id)
        XCTAssertTrue(catalog.access("secret-card-number").isEmpty)
        XCTAssertTrue(catalog.access("学校",scope:.identity).isEmpty)
    }
    func testRebuiltIndex() throws {
        var owner = AssetProfile.note.make()
        owner.info.files = [try Attachment(name:"before.pdf",bytes:Data([1]))]
        let initial = Catalog([owner])
        owner.info.files = [try Attachment(name:"after.pdf",bytes:Data([2]))]
        let next = Catalog([owner],reusing:initial)
        XCTAssertTrue(next.access("before.pdf").isEmpty)
        XCTAssertEqual(next.access("after.pdf").count,1)
        XCTAssertTrue(Catalog([],reusing:next).access("after.pdf").isEmpty)
    }
}

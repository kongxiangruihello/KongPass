import XCTest
import CryptoKit
import VaultCore

final class OrganizerTests:XCTestCase {
    private func account(_ site:String = "https://sso.shisu.edu.cn/auth",login:String = "teacher") -> Item {
        var item = Item(kind:.login)
        item.name = site
        item.site = site
        item.login = login
        item.password = "simulated-fixture-password"
        item.category = "导入账户"
        return item
    }
    func testSuggestionsAndBoundary() throws {
        var custom = account("https://github.com",login:"other")
        custom.name = "我的项目"
        custom.category = "工作"
        let report = OrganizeReport(Catalog([account(),custom,account("https://notgithub.com"),account("https://github.com.invalid"),account("http://github.com"),Item(kind:.memo)]),plan:ReviewPlan())
        XCTAssertEqual(report.rows.count,5)
        XCTAssertEqual(report.rows[0].titleHint,"上海外国语大学 · sso.shisu.edu.cn")
        XCTAssertEqual(report.rows[0].categoryHint,"教学科研")
        XCTAssertFalse(report.rows[1].suggested)
        XCTAssertNil(report.rows[2].categoryHint)
        XCTAssertNil(report.rows[3].categoryHint)
        XCTAssertFalse(report.rows[4].suggested)
        XCTAssertTrue(report.rows[4].included(.incomplete))
        XCTAssertFalse(report.rows[0].matches("simulated-fixture-password"))
    }
    func testSameOriginAndAmbiguity() {
        let a = account()
        var b = account("https://sso.shisu.edu.cn/other")
        b.category = "课程"
        var c = account(login:"other")
        c.category = "办公"
        let before = OrganizeReport(Catalog([a,b]),plan:ReviewPlan())
        XCTAssertTrue(before.rows[0].duplicate)
        XCTAssertEqual(before.rows[0].categoryHint,"课程")
        let after = OrganizeReport(Catalog([a,b,c]),plan:ReviewPlan())
        XCTAssertNil(after.rows[0].categoryHint)
        XCTAssertFalse(after.rows[2].duplicate)
    }
    func testNoVisitIsNotIdle() {
        let now = Date(timeIntervalSince1970:1800000000)
        let a = account(), b = account(login:"")
        var plan = ReviewPlan()
        plan.track = true
        plan.record(a.id,now:now.addingTimeInterval(-Double(plan.idleDays)*86400))
        let report = OrganizeReport(Catalog([a,b]),plan:plan,now:now)
        XCTAssertTrue(report.rows[0].idle)
        XCTAssertFalse(report.rows[1].idle)
        XCTAssertTrue(report.rows[1].included(.unknown))
        XCTAssertTrue(report.rows[1].included(.incomplete))
        plan.track = false
        XCTAssertTrue(OrganizeReport(Catalog([a]),plan:plan,now:now).rows[0].included(.unknown))
    }
    func testPreviewAndStaleSelection() throws {
        let a = account(), b = account(login:"other"), memo = Item(kind:.memo)
        let catalog = Catalog([a,b,memo])
        let report = OrganizeReport(catalog,plan:ReviewPlan())
        let preview = try OrganizePreview(catalog,report:report,ids:[a.id],edit:.suggest)
        XCTAssertEqual(preview.changes.count,1)
        XCTAssertFalse(preview.changes[0].summary.contains(a.password))
        let updated = try preview.applying(to:catalog)
        var expected = a
        expected.category = "教学科研"
        expected.name = "上海外国语大学 · sso.shisu.edu.cn"
        XCTAssertEqual(updated,[expected,b,memo])
        XCTAssertThrowsError(try preview.applying(to:Catalog(updated)))
        XCTAssertThrowsError(try OrganizePreview(catalog,report:report,ids:[memo.id],edit:.star))
        XCTAssertThrowsError(try OrganizePreview(catalog,report:report,ids:[UUID()],edit:.star))
    }
    func testBatchAndEncryptedOriginal() throws {
        let a = account(), b = account(login:"second")
        let catalog = Catalog([a,b])
        let report = OrganizeReport(catalog,plan:ReviewPlan())
        let box = Box(salt:Data(repeating:3,count:16),key:SymmetricKey(size:.bits256))
        let original = try box.seal(catalog.items)
        for edit in [OrganizeEdit.category,.tag,.star] {
            let preview = try OrganizePreview(catalog,report:report,ids:[a.id,b.id],edit:edit,value:"课程")
            XCTAssertEqual(preview.changes.count,2)
            let updated = try preview.applying(to:catalog)
            XCTAssertEqual(updated.map(\.password),[a.password,b.password])
            XCTAssertNotEqual(updated,catalog.items)
            XCTAssertEqual(try Health.verifiedItems(original,box:box),catalog.items)
        }
    }
}

import XCTest
import CryptoKit
import VaultCore

final class ReviewTests:XCTestCase {
    private let now = Date(timeIntervalSince1970:1700000000)
    private func login(_ user:String,_ site:String = "https://example.org") -> Item {
        var item = Item(kind:.login)
        item.name = "fixture"
        item.site = site
        item.login = user
        item.password = "test-01!abc-XYZ-" + user
        return item
    }
    func testGroupScopeAndPriority() {
        var a = login("a"), b = login("b"), c = login("a","https://example.org:443/path")
        let other = login("d","https://sub.example.org")
        let port = login("e","https://example.org:8443")
        b.password = a.password
        c.password = "test-unique-password-C"
        a.toggleFinding(.reuse)
        var plan = ReviewPlan()
        plan.important.insert(b.id)
        let report = AccountReview(Catalog([a,b,c,other,port,Item(kind:.memo)]),plan:plan)
        XCTAssertEqual(report.sites.count,1)
        XCTAssertEqual(report.sites.first?.members,[a.id,b.id,c.id])
        XCTAssertEqual(report.duplicates.first?.members,[a.id,c.id])
        XCTAssertEqual(report.reused.first?.members,[a.id,b.id])
        XCTAssertEqual(report.tasks,[b.id,a.id])
        XCTAssertEqual(report.protectedIDs,[b.id])
    }
    func testNoUseInferredFromMissingDates() {
        let a = login("a"), b = login("b"), c = login("c")
        var plan = ReviewPlan()
        let earlier = now.addingTimeInterval(-180*86400)
        plan.record(a.id,now:earlier)
        XCTAssertTrue(plan.visits.isEmpty)
        plan.track = true
        plan.record(a.id,now:earlier)
        plan.record(b.id,now:now.addingTimeInterval(90))
        let review = AccountReview(Catalog([a,b,c]),plan:plan,now:now)
        XCTAssertEqual(review.inactive,[a.id])
        XCTAssertEqual(review.unknown,2)
        XCTAssertTrue(review.old.isEmpty)
    }
    func testProgressIgnoresDeletionAndMutedFlags() {
        var a = login("a"), b = login("b")
        let missing = login("c")
        a.password = "tiny"
        a.toggleFinding(.weak)
        b.info.passwordUpdated = now.addingTimeInterval(-90*86400)
        var plan = ReviewPlan()
        plan.ageDays = 90
        plan.baseline = [a.id,b.id,missing.id]
        let first = AccountReview(Catalog([a,b]),plan:plan,now:now)
        XCTAssertEqual(first.tasks,[a.id,b.id])
        XCTAssertEqual(first.absent,1)
        XCTAssertEqual(first.resolved,0)
        a.password = "fixture-strong-2213#"
        XCTAssertEqual(AccountReview(Catalog([a,b]),plan:plan,now:now).resolved,1)
        plan.minimum = 30
        XCTAssertEqual(AccountReview(Catalog([a,b]),plan:plan,now:now).resolved,0)
    }
    func testRemovalGuardAndSync() throws {
        let a = login("a"), b = login("b")
        var plan = ReviewPlan()
        plan.important.insert(a.id)
        XCTAssertFalse(plan.permits([a,b],replacingWith:[b]))
        XCTAssertFalse(plan.permits([a,b],replacingWith:[]))
        var edited = a
        edited.password = "fixture-edited-123"
        XCTAssertTrue(plan.permits([a,b],replacingWith:[edited]))
        let merge = Merge(local:[a,b],remote:[b],baseline:[a,b])
        XCTAssertFalse(plan.permits([a,b],replacingWith:try merge.resolve([:])))
    }
    func testPlanRoundTripAndTamper() throws {
        let box = Box(salt:Data(repeating:9,count:16),key:SymmetricKey(size:.bits256))
        let id = UUID()
        var plan = ReviewPlan()
        plan.important = [id]
        plan.track = true
        plan.record(id,now:now)
        var data = try box.sealReview(plan)
        XCTAssertEqual(try box.openReview(data),plan)
        XCTAssertThrowsError(try box.openFolders(data))
        data[0] ^= 1
        XCTAssertThrowsError(try box.openReview(data))
        plan.minimum = 10
        XCTAssertThrowsError(try box.sealReview(plan))
    }
    func testNoNormalizedPasswordGrouping() {
        var a = login("user"), b = login("user2")
        a.password = "caf\u{00E9}"
        b.password = "cafe\u{0301}"
        XCTAssertTrue(AccountReview(Catalog([a,b]),plan:ReviewPlan()).reused.isEmpty)
        a.password = ""; b.password = ""
        XCTAssertTrue(AccountReview(Catalog([a,b]),plan:ReviewPlan()).reused.isEmpty)
    }
}

import XCTest
import VaultCore

final class AuditReportTests: XCTestCase {
    func testScoreDoesNotRewardIgnoring() throws {
        var a = Item(), b = Item(), c = Item()
        a.password = "weak"
        b.password = a.password
        c.password = "Unique-test-only-5938"
        a.toggleFinding(.weak)
        a.toggleFinding(.reuse)
        let audit = Audit([a,b,c,Item(kind:.memo)])
        XCTAssertEqual(audit.score,33)
        XCTAssertEqual(audit.passed,1)
        XCTAssertEqual(audit.ignored,[a.id])
        XCTAssertEqual(audit.flagged,[b.id])
        XCTAssertEqual(audit.ids(.weak,includingIgnored:true),[a.id,b.id])
        XCTAssertNil(Audit([]).score)
        a.toggleFinding(.weak)
        XCTAssertTrue(Audit([a,b,c]).weak.contains(a.id))
    }
    func testAgeBoundaryAndReset() throws {
        let now = Date()
        var a = Item()
        a.password = "Prior-password-123456"
        a.info.passwordUpdated = now.addingTimeInterval(-365*86400)
        XCTAssertEqual(Audit([a],now:now).ids(.age),[a.id])
        XCTAssertTrue(Audit([a],now:now.addingTimeInterval(-1)).ids(.age).isEmpty)
        a.toggleFinding(.age)
        let old = a
        a.password = "Next-password-123456"
        a.recordChange(from:old,now:now)
        XCTAssertNil(a.info.mutedChecks)
        XCTAssertEqual(a.lastPasswordRecord,now)
        XCTAssertTrue(Audit([a],now:now).ids(.age).isEmpty)
        let undated = Item()
        XCTAssertEqual(Audit([undated]).unknown,[undated.id])
    }
    func testConfigurationAndReportPrivacy() throws {
        var a = Item(), b = Item(), c = Item()
        a.name = "do-not-export"; a.login = "fixture-user"; a.site = "https://fixture.example.org"
        a.password = "OnlyForTesting-3702"
        a.info.seed = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"
        b.info.seed = "invalid"
        c.info.otherSites = ["http://example.org"]
        let catalog = Catalog([a,b,c])
        XCTAssertEqual(catalog.results("",filter:"configured"),[a])
        XCTAssertEqual(catalog.results("",filter:"invalidOTP"),[b])
        XCTAssertEqual(catalog.results("",filter:"missingOTP"),[c])
        XCTAssertEqual(catalog.results("",filter:"site"),[c])
        let report = catalog.audit.report()
        for value in [a.name,a.login,a.site,a.password,a.info.seed!,a.id.uuidString] {
            XCTAssertFalse(report.contains(value))
        }
    }
    func testWebCheckScope() {
        XCTAssertEqual(WebsiteReview.root("https://example.org/signin?secret=123#code")?.absoluteString,"https://example.org/")
        for value in ["http://example.org","https://host.local","127.0.0.1","example.org:8443","user@example.org"] {
            XCTAssertNil(WebsiteReview.root(value))
        }
        XCTAssertNotEqual(WebsiteReview.summary(403),WebsiteReview.summary(404))
        XCTAssertNotEqual(WebsiteReview.summary(301),WebsiteReview.summary(200))
    }
    func testLegacyAndNewMetadata() throws {
        var a = Item(kind:.login)
        let old = try JSONEncoder().encode(a)
        XCTAssertNil(try JSONDecoder().decode(Item.self,from:old).info.passwordUpdated)
        a.toggleFinding(.missingOTP)
        a.info.passwordUpdated = Date(timeIntervalSince1970:1750000000)
        let box = try Box.derive("fixture-not-real")
        XCTAssertEqual(try box.open(box.seal([a])),[a])
        XCTAssertEqual(Catalog([a]).results("",filter:"ignored"),[a])
    }
}

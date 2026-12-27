import XCTest
import CryptoKit
import VaultCore

final class SecurityRoundTests:XCTestCase {
    private func account(_ password:String) -> Item {
        var item = Item(kind:.login)
        item.password = password
        return item
    }
    func testProgressIgnoresDismissalAndSeparatesRemoval() {
        var a = account("sample"), b = account("sample")
        let c = account("short")
        let start = SecurityRound(Catalog([a,b,c]),baseline:nil)
        XCTAssertEqual(start.risks.count,3)
        XCTAssertTrue(start.added.isEmpty)
        a.toggleFinding(.weak)
        a.toggleFinding(.reuse)
        b.password = "Synthetic-fixture-48201"
        let new = account("new")
        let result = SecurityRound(Catalog([a,b,new]),baseline:start.risks)
        XCTAssertEqual(result.resolved,1)
        XCTAssertEqual(result.missing,1)
        XCTAssertEqual(result.remaining,[a.id])
        XCTAssertEqual(result.added,[new.id])
        XCTAssertEqual(result.initial,result.resolved + result.remaining.count + result.missing)
        b.password = "short"
        XCTAssertEqual(SecurityRound(Catalog([a,b,new]),baseline:start.risks).resolved,0)
    }
    func testSampleMatchesCurrentScore() {
        let good = account("Longer-Fixture-934182")
        let audit = Audit([good,account("short"),account("short"),Item(kind:.card)])
        XCTAssertEqual(SecuritySample(audit).passwordScore,33)
        XCTAssertEqual(SecuritySample(audit).passwordScore,audit.score)
        XCTAssertNil(SecuritySample(Audit([])).passwordScore)
        XCTAssertEqual(SecuritySample(Audit([good])).passwordScore,100)
    }
    func testAgeOnlyAndPriority() {
        let now = Date(timeIntervalSince1970:1800000000)
        var old = account("Old-Fixture-934182")
        old.info.passwordUpdated = now.addingTimeInterval(-365*86400)
        let first = account("one"), second = account("one"), important = account("two")
        let audit = Audit([old,first,second,important],now:now)
        let rows = SecurityTask.ranked(audit,important:[important.id,old.id],includeMuted:true)
        XCTAssertEqual(rows.first?.id,important.id)
        XCTAssertEqual(rows.filter(\.urgent).count,3)
        XCTAssertEqual(rows.last?.issues,[.age])
        XCTAssertEqual(audit.passed,1)
        XCTAssertFalse(Audit([old],now:now.addingTimeInterval(-1)).ids(.age).contains(old.id))
    }
    func testEncryptedRoundAndLegacyPlan() throws {
        var plan = ReviewPlan()
        let old = try JSONEncoder().encode(plan)
        XCTAssertFalse(String(decoding:old,as:UTF8.self).contains("securityBaseline"))
        XCTAssertNil(try JSONDecoder().decode(ReviewPlan.self,from:old).securityBaseline)
        let id = UUID()
        plan.securityBaseline = [id]
        plan.baseline = [UUID()]
        let box = Box(salt:Data(repeating:1,count:16),key:SymmetricKey(size:.bits256))
        let sealed = try box.sealReview(plan)
        XCTAssertNil(sealed.range(of:Data(id.uuidString.utf8)))
        XCTAssertEqual(try box.openReview(sealed),plan)
    }
}

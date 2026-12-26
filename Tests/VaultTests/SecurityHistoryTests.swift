import XCTest
import VaultCore
import CryptoKit

final class SecurityHistoryTests:XCTestCase {
    private let utc = TimeZone(secondsFromGMT:0)!
    private let start = Date(timeIntervalSince1970:1704067200)
    func testOptInAndDailyReplacement() {
        var plan = ReviewPlan()
        let audit = Audit([Item()])
        plan.sample(audit,now:start,zone:utc)
        XCTAssertNil(plan.history)
        plan.history = []
        plan.sample(audit,now:start,zone:utc)
        XCTAssertEqual(plan.history?.first?.day,"2024-01-01")
        plan.sample(Audit([]),now:start.addingTimeInterval(86399),zone:utc)
        XCTAssertEqual(plan.history?.count,1)
        XCTAssertEqual(plan.history?.first?.total,0)
        plan.sample(audit,now:start.addingTimeInterval(86400),zone:utc)
        XCTAssertEqual(plan.history?.count,2)
        plan.history = nil
        plan.sample(audit)
        XCTAssertNil(plan.history)
    }
    func testBoundAndOrdering() {
        var plan = ReviewPlan()
        plan.history = []
        for n in (0...95).reversed() {
            plan.sample(Audit([]),now:start.addingTimeInterval(Double(n)*86400),zone:utc)
        }
        XCTAssertEqual(plan.history?.count,90)
        XCTAssertEqual(plan.history?.first?.day,"2024-01-07")
        XCTAssertTrue(plan.valid)
        let first = SecuritySample(Audit([]),now:start,zone:utc)
        plan.history = [first,first]
        XCTAssertFalse(plan.valid)
    }
    func testPrivacyAndCompatibility() throws {
        var plan = ReviewPlan()
        let old = try JSONEncoder().encode(plan)
        XCTAssertFalse(String(decoding:old,as:UTF8.self).contains("history"))
        XCTAssertNil(try JSONDecoder().decode(ReviewPlan.self,from:old).history)
        var i = Item()
        i.name = "privateFixture"
        i.login = "privateUser"
        i.site = "site.example.org"
        i.password = "fixturePassword"
        plan.history = []
        plan.sample(Audit([i]))
        let text = String(decoding:try JSONEncoder().encode(plan.history),as:UTF8.self)
        for value in [i.name,i.login,i.site,i.password,i.id.uuidString] { XCTAssertFalse(text.contains(value)) }
        let box = Box(salt:Data(repeating:1,count:16),key:SymmetricKey(size:.bits256))
        let bytes = try box.sealReview(plan)
        XCTAssertEqual(try box.openReview(bytes),plan)
        let other = Box(salt:box.salt,key:SymmetricKey(size:.bits256))
        XCTAssertThrowsError(try other.openReview(bytes))
    }
    func testQueueAndIgnoredCounts() {
        var a = Item(), b = Item(), c = Item()
        a.password = "weak"
        b.password = a.password
        a.toggleFinding(.weak)
        a.toggleFinding(.reuse)
        c.password = "Unique-test-only-5938"
        c.site = "http://invalid.example.org"
        let audit = Audit([a,b,c,Item(kind:.memo)])
        let p = SecuritySample(audit)
        XCTAssertEqual(p.total,3)
        XCTAssertEqual(p.affected,2)
        XCTAssertEqual(p.reused,2)
        XCTAssertEqual(p.weak,2)
        XCTAssertEqual(p.sites,1)
        let tasks = SecurityTask.queue(audit,important:[c.id],includeMuted:false)
        XCTAssertEqual(tasks.map(\.id),[c.id,b.id])
        XCTAssertEqual(tasks.last?.issues,[.reuse,.weak])
        let all = SecurityTask.queue(audit,important:[],includeMuted:true)
        XCTAssertEqual(all.count,3)
        XCTAssertEqual(all.first(where:{ $0.id == a.id })?.muted,true)
        XCTAssertEqual(all.last?.id,c.id)
    }
}

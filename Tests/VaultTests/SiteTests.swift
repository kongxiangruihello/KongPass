import XCTest
import VaultCore

final class SiteTests: XCTestCase {
    func testExactOrigin() throws {
        let site = try XCTUnwrap(Site("https://login.example.org:443/auth?next=home"))
        var i = Item(kind:.login)
        for s in ["Login.Example.org","https://login.example.org/index","login.example.org:443"] {
            i.site = s
            XCTAssertTrue(site.accepts(i),s)
        }
        for s in ["","https://example.org","https://login.example.org.evil.test",
                  "login.example.org:8443","http://login.example.org","https://elsewhere.test@login.example.org",
                  "https://login.example.org@elsewhere.test","login.example.org.","login..example.org"] {
            i.site = s
            XCTAssertFalse(site.accepts(i),s)
        }
        var other = Item(kind:.license)
        other.site = "login.example.org"
        XCTAssertFalse(site.accepts(other))
    }
    func testRejectAmbiguousPage() {
        for raw in ["http://example.org","example.org","https://foo%2eexample.org",
                    "https://example.org:0","file:///tmp/a","https://example.org\\@fake.test",
                    "https://example.org:65536","https://example.org:","https://example.org\n"] {
            XCTAssertNil(Site(raw),raw)
        }
    }
}

extension SiteTests {
    func testFollowUpScope() throws {
        let target = try XCTUnwrap(Site("https://login.example.org"))
        let other = try XCTUnwrap(Site("https://login.example.org:8443"))
        var item = Item()
        item.site = target.origin
        item.login = "demo"
        item.password = "fixture"
        let grant = try XCTUnwrap(FillContinuation(site:target,mode:.username,item:item,now:40))
        XCTAssertTrue(grant.permits(target,step:.password,now:99))
        XCTAssertFalse(grant.permits(target,step:.password,now:100))
        XCTAssertFalse(grant.permits(target,step:.password,now:39))
        XCTAssertFalse(grant.permits(other,step:.password,now:50))
        XCTAssertFalse(grant.permits(target,step:.fill,now:50))
        XCTAssertNil(FillContinuation(site:target,mode:.fill,item:item,now:40))
        item.info.seed = "JBSWY3DPEHPK3PXP"
        XCTAssertEqual(FillContinuation(site:target,mode:.fill,item:item,now:40)?.mode,.otpFill)
        XCTAssertNil(FillContinuation(site:target,mode:.otpFill,item:item,now:40))
    }
}

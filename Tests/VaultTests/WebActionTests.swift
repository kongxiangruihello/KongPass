import XCTest
import VaultCore

final class WebActionTests: XCTestCase {
    func testAliases() throws {
        var item = Item(kind:.login)
        item.site = "example.org"
        item.info.otherSites = try Site.additional("https://Login.example.org/a\nexample.org\nlogin.example.org:443\nother.example.org:8443",primary:item.site)
        XCTAssertEqual(item.info.otherSites,["https://login.example.org","https://other.example.org:8443"])
        for host in ["login.example.org","other.example.org:8443","example.org"] {
            XCTAssertTrue(try XCTUnwrap(Site(host,saved:true)).accepts(item))
        }
        for host in ["extra.login.example.org","other.example.org","login.example.org:8443"] {
            XCTAssertFalse(try XCTUnwrap(Site(host,saved:true)).accepts(item))
        }
        let box = try Box.derive("fixture-password")
        XCTAssertEqual(try box.open(box.seal([item])),[item])
        XCTAssertEqual(Catalog([item]).results("other.example.org"),[item])
    }
    func testRejectedAliases() {
        for input in ["http://foo.example.org","https://me@foo.example.org","*.example.org",
                      (0...12).map { "site\($0).example.org" }.joined(separator:"\n")] {
            XCTAssertThrowsError(try Site.additional(input,primary:"example.org"))
        }
        var a = Item(); a.site = "example.org"; a.login = "sample"
        var b = a; b.id = UUID(); b.info.otherSites = ["https://other.example.org"]
        XCTAssertThrowsError(try AccountKey.merge(keeping:a,removing:b))
    }
    func testRequestLifetimeAndScope() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        for kind in ["register","update","otp","matches","change","prepare"] {
            let action = try XCTUnwrap(WebAction(origin:"https://example.org",action:kind))
            let url = try action.stage(in:root)
            XCTAssertFalse(url.absoluteString.contains("example.org"))
            let result = try WebAction.consume(url,in:root)
            XCTAssertEqual(result.kind.rawValue,kind)
            XCTAssertEqual(result.site,action.site)
            XCTAssertThrowsError(try WebAction.consume(url,in:root))
        }
        XCTAssertNil(WebAction(origin:"https://example.org/a",action:"update"))
        XCTAssertNil(WebAction(origin:"https://example.org",action:"fill"))
        XCTAssertThrowsError(try WebAction.consume(XCTUnwrap(URL(string:"kongpass://browser/no-id")),in:root))
    }
    func testExpiryBoundary() throws {
        let request = try XCTUnwrap(WebAction(origin:"https://example.org",action:"otp"))
        XCTAssertTrue(request.valid(at:request.expires.addingTimeInterval(-1)))
        XCTAssertFalse(request.valid(at:request.expires))
        XCTAssertFalse(request.valid(at:request.expires.addingTimeInterval(5)))
        XCTAssertFalse(request.valid(at:request.expires.addingTimeInterval(-125)))
    }
    func testCleanupIsScoped() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at:root) }
        let task = try XCTUnwrap(WebAction(origin:"https://example.org",action:"update"))
        let link = try task.stage(in:root)
        let file = root.appendingPathComponent("Web-" + link.lastPathComponent + ".json")
        let unknown = root.appendingPathComponent("Web-" + UUID().uuidString + ".json")
        try Data("unrelated".utf8).write(to:unknown)
        let other = root.appendingPathComponent("Web-not-a-request.json")
        try fm.copyItem(at:file,to:other)
        let symlink = root.appendingPathComponent("Web-" + UUID().uuidString + ".json")
        try fm.createSymbolicLink(at:symlink,withDestinationURL:other)
        WebAction.removeExpired(in:root)
        XCTAssertTrue(fm.fileExists(atPath:file.path))
        WebAction.removeExpired(in:root,now:Date().addingTimeInterval(120))
        XCTAssertFalse(fm.fileExists(atPath:file.path))
        XCTAssertThrowsError(try WebAction.consume(link,in:root))
        for url in [unknown,other,symlink] { XCTAssertTrue(fm.fileExists(atPath:url.path)) }
    }
    func testStepSpecificResponse() throws {
        let site = try XCTUnwrap(Site("https://login.example.org"))
        var item = Item(kind:.login)
        item.login = "sample"
        item.password = "password-fixture"
        item.site = site.origin
        item.note = "private fixture"
        let first = try FillMode.username.response(item,site:site)
        XCTAssertEqual(first,["status":"ok","origin":site.origin,"login":item.login])
        let second = try FillMode.password.response(item,site:site)
        XCTAssertEqual(second,["status":"ok","origin":site.origin,"password":item.password])
        let both = try FillMode.fill.response(item,site:site)
        XCTAssertEqual(both.count,4)
        XCTAssertEqual(both["login"],item.login)
        XCTAssertEqual(both["password"],item.password)
        item.login = ""
        XCTAssertThrowsError(try FillMode.username.response(item,site:site))
        XCTAssertTrue(FillMode.username.candidates([item],site:site).isEmpty)
    }
    func testOTPResponseScope() throws {
        let site = try XCTUnwrap(Site("https://login.example.org"))
        var item = Item(kind:.login)
        item.site = site.origin
        item.password = "fixture"
        let mode = FillMode.otpFill
        XCTAssertTrue(mode.candidates([item],site:site).isEmpty)
        item.info.seed = "JBSWY3DPEHPK3PXP"
        XCTAssertEqual(mode.candidates([item],site:site),[item])
        let at = Date(timeIntervalSince1970:123)
        let response = try mode.response(item,site:site,now:at)
        XCTAssertEqual(Set(response.keys),Set(["code","expires","status","origin"]))
        XCTAssertEqual(response["expires"],"150000")
        XCTAssertEqual(response["code"],OTP(item.info.seed ?? "")?.code(at))
        XCTAssertEqual(try mode.response(item,site:site,now:Date(timeIntervalSince1970:149)),["status":"expired"])
        item.site = "https://other.example.org"
        XCTAssertThrowsError(try mode.response(item,site:site))
    }
    func testWebPinyin() {
        var item = Item(kind:.login)
        item.name = "上海外国语大学"
        item.category = "教学"
        item.password = "not-searchable"
        XCTAssertEqual(Site.choiceIndices([item],query:"shwgydx 教学"),[0])
        XCTAssertEqual(Site.choiceIndices([item],query:"not-searchable"),[])
    }
    func testProjectionMarker() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        XCTAssertFalse(Projection.active(in:root))
        try Projection.set(true,in:root)
        XCTAssertTrue(Projection.active(in:root))
        try Projection.set(true,in:root)
        try Projection.set(false,in:root)
        XCTAssertFalse(Projection.active(in:root))
    }
    func testStepOriginChecks() throws {
        let site = try XCTUnwrap(Site("https://login.example.org"))
        var item = Item(kind:.login)
        item.login = "user"
        item.password = "fixture"
        item.site = "https://other.example.org"
        for mode in [FillMode.username,.password,.fill] {
            XCTAssertThrowsError(try mode.response(item,site:site))
            XCTAssertTrue(mode.candidates([item],site:site).isEmpty)
        }
        item.info.otherSites = [site.origin]
        XCTAssertEqual(FillMode.password.candidates([item],site:site),[item])
        XCTAssertNil(WebAction(origin:site.origin,action:"username"))
        XCTAssertNil(WebAction(origin:site.origin,action:"password"))
    }
}

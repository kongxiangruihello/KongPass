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
        for kind in ["register","update","otp"] {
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
}

import XCTest
import VaultCore

final class QuickAccessTests:XCTestCase {
    func testLayout() {
        XCTAssertEqual(QuickAction.validated("xxxxx").joined(),"cbtoj")
        XCTAssertEqual(QuickAction.validated("ccboj").joined(),"cbtoj")
        XCTAssertEqual(QuickAction.password.assigning("b",in:"cbtoj"),"bctoj")
        XCTAssertEqual(QuickAction.login.assigning("u",in:"cbtoj"),"cutoj")
        XCTAssertEqual(QuickAction.open.assigning("l",in:"cbtoj"),"cbtoj")
        for key in QuickAction.keys {
            for action in QuickAction.allCases {
                let result = action.assigning(key,in:"cbtoj")
                XCTAssertEqual(QuickAction.validated(result)[action.rawValue],key)
            }
        }
    }
    func testClipboardOwnershipAndTimeout() {
        let id = UUID()
        let c = ClipSession(change:22,deadline:35,account:id)
        XCTAssertEqual(c.account,id)
        XCTAssertEqual(c.seconds(22,now:5),30)
        XCTAssertEqual(c.seconds(22,now:34.9),1)
        XCTAssertEqual(c.seconds(22,now:35),0)
        XCTAssertEqual(c.seconds(23,now:6),0)
        XCTAssertNil(ClipSession(change:23,deadline:45).account)
    }
    func testOriginScope() throws {
        let site = try XCTUnwrap(Site("https://example.com"))
        func login(_ url:String,_ user:String) -> Item {
            var item = Item()
            item.site = url
            item.name = "Demo"
            item.login = user
            item.password = "fixture"
            return item
        }
        let a = login("example.com/path","alpha")
        var b = login("another.example.com","bravo")
        b.info.otherSites = [site.origin]
        b.star = true
        let rows = Catalog([a,b,login("sub.example.com","charlie"),login("example.com:442","delta"),login("example.com.evil.test","echo")])
        XCTAssertEqual(rows.quickRows("",site:site).map(\.id),[b.id,a.id])
        XCTAssertEqual(rows.quickRows("alpha",site:site).map(\.id),[a.id])
        XCTAssertTrue(rows.quickRows("charlie",site:site).isEmpty)
        XCTAssertEqual(rows.quickRows("",site:nil).count,5)
    }
    func testLimit() throws {
        let site = try XCTUnwrap(Site("https://example.com"))
        let items = (0..<55).map { n -> Item in
            var item = Item()
            item.site = site.origin
            item.name = "fixture\(n)"
            item.password = "demo"
            return item
        }
        let rows = Catalog(items)
        XCTAssertEqual(rows.quickRows("",site:site).count,41)
        XCTAssertEqual(rows.quickRows("fixture54",site:site).first?.id,items.last?.id)
    }
}

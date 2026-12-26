import XCTest
import VaultCore

final class HomeTests: XCTestCase {
    func login(_ name:String) -> Item {
        var entry = Item(kind:.login)
        entry.name = name
        entry.password = "simulated"
        return entry
    }
    func testSections() {
        XCTAssertEqual(HomeBlock.ordered(""),HomeBlock.allCases)
        XCTAssertEqual(HomeBlock.ordered("storage,unknown,frequent,storage"),[.storage,.frequent,.summary,.reminders,.security])
    }
    func testHomePriority() {
        var pin = login("Z"), star = login("A"), note = Item(kind:.memo)
        let ordinary = login("B"), unused = login("C")
        pin.info.pinned = true
        pin.star = true
        star.star = true
        note.info.pinned = true
        let catalog = Catalog([ordinary,pin,star,note,unused])
        XCTAssertEqual(catalog.shortcuts(recent:[UUID(),ordinary.id,note.id,star.id,pin.id]),[pin,star,ordinary])
        XCTAssertEqual(catalog.shortcuts(recent:[],limit:1),[pin])
        XCTAssertTrue(catalog.shortcuts(recent:[ordinary.id],limit:0).isEmpty)
    }
    func testShortcutLimit() {
        let items = (0..<10).map { n -> Item in
            var entry = login(String(n))
            entry.info.pinned = true
            return entry
        }
        XCTAssertEqual(Catalog(items).shortcuts(recent:[]),Array(items.prefix(6)))
    }
    func testSearchMovement() {
        let a = login("a"), b = login("b")
        let hits = BrowserResults([a,b])
        XCTAssertNil(hits.selected(UUID()))
        XCTAssertEqual(hits.step(nil,direction:-1),b.id)
        XCTAssertEqual(hits.step(nil,direction:1),a.id)
        XCTAssertEqual(hits.step(a.id,direction:-1),a.id)
        XCTAssertEqual(hits.step(a.id,direction:1),b.id)
        XCTAssertEqual(hits.step(b.id,direction:1),b.id)
        XCTAssertEqual(hits.selected(b.id),b)
        XCTAssertNil(BrowserResults([]).step(nil,direction:1))
    }
    func testOriginIndexKeepsAllSiblings() {
        var accounts = ["A","B","C","D"].map { login($0) }
        for n in accounts.indices { accounts[n].site = n == 3 ? "other.example.org" : "example.org" }
        let c = Catalog(accounts)
        XCTAssertEqual(c.alternatives(accounts[1]),[accounts[0],accounts[2]])
        XCTAssertTrue(c.alternatives(accounts[3]).isEmpty)
    }
}

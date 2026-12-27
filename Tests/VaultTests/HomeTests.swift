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

extension HomeTests {
    func testRowClickAndRange() {
        let records = (0...4).map { _ in login("same name") }
        let results = BrowserResults(records)
        let ids = records.map(\.id)
        let many = results.clicked(ids[3],selected:ids[1],marked:[],anchor:nil,command:false,shift:true)
        XCTAssertEqual(many,Set(ids[1...3]))
        let single = results.clicked(ids[2],selected:nil,marked:many,anchor:ids[1],command:false,shift:false)
        XCTAssertEqual(single,[ids[2]])
        XCTAssertEqual(results.selected(single.first)?.id,ids[2])
        XCTAssertEqual(results.clicked(ids[4],selected:ids[2],marked:[],anchor:nil,command:true,shift:false),[ids[2],ids[4]])
        XCTAssertTrue(results.clicked(ids[2],selected:ids[2],marked:[],anchor:nil,command:true,shift:false).isEmpty)
    }
}

extension HomeTests {
    func testCardColumns() {
        for (width,expected) in [(240,1),(403,1),(404,2),(410,2),(599,2),(600,3)] {
            XCTAssertEqual(CardLayout.columns(width:Double(width)),expected)
        }
        XCTAssertEqual(CardLayout.columns(width:.nan),1)
    }
    func testCardSelectionAndPartialRow() {
        let items = ["A","B","C","D","E"].map(login)
        let ids = items.map { $0.id }
        let results = BrowserResults(items)
        XCTAssertNil(BrowserResults([]).vertical(nil,down:true,columns:3))
        XCTAssertEqual(results.vertical(nil,down:false,columns:3),ids.last)
        XCTAssertEqual(results.vertical(ids[2],down:true,columns:3),ids[4])
        XCTAssertEqual(results.vertical(ids[4],down:true,columns:3),ids[4])
        XCTAssertEqual(results.vertical(ids[4],down:false,columns:3),ids[1])
        XCTAssertEqual(results.vertical(ids[1],down:false,columns:3),ids[1])
        XCTAssertEqual(results.clicked(ids[1],selected:nil,marked:[ids[0],ids[3]],anchor:ids[3],command:true,shift:true),Set(ids.prefix(4)))
    }
}

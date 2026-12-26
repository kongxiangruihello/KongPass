import XCTest
import VaultCore

final class DiscoveryTests: XCTestCase {
    func testPhoneticsAndPrivateValues() {
        var a = Item(kind:.login)
        a.name = "上海外国语大学"
        a.password = "秘密密码"
        a.info.seed = "秘密密钥"
        var f = Extra("内部")
        f.value = "隐藏字段"
        a.info.fields = [f]
        var b = Item(kind:.memo)
        b.name = "笔记"
        b.note = "私人记录"
        let catalog = Catalog([a,b])
        for query in ["SHWG YDX","shanghai","shwgydx","shanghaiwaiguoyudaxue","上海 type:login"] {
            XCTAssertEqual(catalog.results(query),[a],query)
        }
        for query in ["秘密密钥","mimimima","隐藏字段","~隐字","sirenjilu","私人记录","~秘密"] {
            XCTAssertTrue(catalog.results(query).isEmpty,query)
        }
        a.name = "北京"
        let updated = Catalog([a,b],reusing:catalog)
        XCTAssertEqual(updated.results("beijing"),[a])
        XCTAssertTrue(updated.results("shanghai").isEmpty)
    }
    func testFuzzyAndFilters() {
        var a = Item()
        a.name = "Library"
        a.star = true
        a.info.tags = ["教学"]
        var b = Item(kind:.memo)
        b.name = "教育研究"
        let catalog = Catalog([a,b])
        XCTAssertEqual(catalog.results("~libry tag:教学 is:star"),[a])
        XCTAssertEqual(catalog.results("~librery type:login"),[a])
        XCTAssertEqual(catalog.results("~教研 type:memo"),[b])
        XCTAssertTrue(catalog.results("~教研 type:login").isEmpty)
        XCTAssertTrue(catalog.results("librery").isEmpty)
        XCTAssertFalse(NameSearch.fuzzy("zzzzz",in:"Library"))
    }
    func testHistoryBounds() {
        var recent = SessionQueries()
        for i in 1...12 { recent.record("Entry \(i)") }
        recent.record(" entry 11 ")
        recent.record("")
        recent.record(String(repeating:"x",count:129))
        XCTAssertEqual(recent.entries.count,8)
        XCTAssertEqual(recent.entries.first,"entry 11")
        XCTAssertFalse(recent.entries.contains("Entry 11"))
        XCTAssertFalse(recent.entries.contains("Entry 1"))
    }
    func testCustomOrderAndMove() throws {
        var a = Item(), b = Item(), c = Item()
        a.name = "A"; b.name = "B"; c.name = "C"
        b.info.sortRank = 2
        c.info.sortRank = 1
        let list = [a,b,c]
        XCTAssertEqual(AccountOrder.custom.sorted(list,favorites:false),[c,b,a])
        let next = try BulkEdit.category("教学科研").apply(list,ids:[a.id,c.id])
        XCTAssertEqual(next.map(\.category),["教学科研","个人","教学科研"])
        XCTAssertEqual(next[2].info.sortRank,1)
        XCTAssertEqual(next[1],b)
    }
    func testLargeNarrowing() throws {
        let list = (0..<20000).map { n -> Item in
            var i = Item(kind:.memo)
            i.name = "教学资料 \(n)"
            i.login = "staff\(n)"
            return i
        }
        let catalog = Catalog(list)
        let prior = catalog.results("staff199")
        let start = Date()
        var fast = [Item]()
        for _ in 0..<10 {
            fast = try XCTUnwrap(catalog.narrowed(from:prior,previous:"staff199",query:"staff1999"))
        }
        let middle = Date()
        var full = [Item]()
        for _ in 0..<10 { full = catalog.results("staff1999") }
        let end = Date()
        XCTAssertEqual(fast,full)
        XCTAssertEqual(full.count,11)
        XCTAssertNil(catalog.narrowed(from:prior,previous:"staff199",query:"staff19"))
        XCTAssertNil(catalog.narrowed(from:prior,previous:"staff199",query:"staff199 is:star"))
        print("Discovery 20000 / 10 subset vs full ms",Int(middle.timeIntervalSince(start)*1000),Int(end.timeIntervalSince(middle)*1000))
    }
}

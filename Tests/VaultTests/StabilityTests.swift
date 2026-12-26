import XCTest
import CryptoKit
import Darwin
import VaultCore

final class StabilityTests:XCTestCase {
    func testInterruption() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fm = FileManager.default
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:root) }
        let box = Box(salt:Data(repeating:1,count:16),key:SymmetricKey(size:.bits256))
        let old = try box.seal([Item()]), next = try box.seal([Item()])
        let entry = try Recovery(root:root,box:box).checkpoint(old)
        let file = root.appendingPathComponent("vault.kongpass")
        try Disk.checkedCopy(old,to:file)
        try PendingSave.begin(root:root,entry:entry,snapshot:old,expected:next)
        XCTAssertThrowsError(try PendingSave.begin(root:root,entry:entry,snapshot:old))
        XCTAssertThrowsError(try PendingSave.reconcile(root,current:next))
        XCTAssertTrue(PendingSave.pending(root))
        XCTAssertEqual(try PendingSave.reconcile(root,current:old),.previous)
        try PendingSave.begin(root:root,entry:entry,snapshot:old,expected:next)
        try Disk.commit(next,to:file,replacing:old)
        XCTAssertEqual(try PendingSave.reconcile(root,current:next),.completed)
        try PendingSave.begin(root:root,entry:entry,snapshot:old)
        XCTAssertEqual(try PendingSave.reconcile(root,current:next),.uncertain)
        let copy = try XCTUnwrap(fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil).first { $0.lastPathComponent.hasPrefix("BeforeInterruption-") })
        XCTAssertEqual(try Disk.read(copy),old)
        try PendingSave.begin(root:root,entry:entry,snapshot:old,expected:next)
        try fm.removeItem(at:entry.id)
        XCTAssertEqual(try PendingSave.reconcile(root,current:next),.damaged)
        XCTAssertFalse(PendingSave.pending(root))
        XCTAssertEqual(try Disk.read(file),next)
    }

    func testUpdateAmbiguity() throws {
        let hash = String(repeating:"a",count:64)
        let asset = #"{"name":"KongPass-3.0.0.zip","digest":"sha256:\#(hash)","size":3}"#
        func release(_ assets:String) -> String {
            #"{"tag_name":"v3.0.0","draft":false,"assets":[\#(assets)]}"#
        }
        func parse(_ rows:String) throws -> Release? {
            try Release.next(Data("[\(rows)]".utf8),after:"2.8.0")
        }
        XCTAssertNotNil(try parse(release(asset))?.package)
        XCTAssertNil(try parse(release(asset+","+asset))?.package)
        XCTAssertNil(try parse(release(asset.replacingOccurrences(of:hash,with:String(repeating:"z",count:64))))?.package)
        XCTAssertThrowsError(try parse(release(asset)+","+release(asset)))
    }

    func testEquivalentUnicodeRemainsDistinct() throws {
        var a = Item(), field = Extra("secret")
        field.value = "\u{e9}"
        a.info.fields = [field]
        var b = a
        b.info.fields[0].value = "e\u{301}"
        XCTAssertEqual(a,b)
        XCTAssertEqual(Merge(local:[a],remote:[b],baseline:[a]).differences.count,1)
        XCTAssertTrue(VersionDiff(backup:[a],current:[b]).changed.contains(a.id))
        XCTAssertNotNil(Catalog([a]).stamped([b])[0].info.modifiedAt)
    }

    func testLargeVault() throws {
        var rows = [Item]()
        for n in 0..<10000 {
            var item = Item()
            item.name = "record\(n)"
            item.info.addedAt = Date(timeIntervalSince1970:Double((n*37)%137))
            item.info.modifiedAt = item.info.addedAt
            rows.append(item)
        }
        rows[0].info.files = [try Attachment(name:"sample",bytes:Data(repeating:17,count:4194304))]
        let box = Box(salt:Data(repeating:2,count:16),key:SymmetricKey(size:.bits256))
        var start = ProcessInfo.processInfo.systemUptime
        func log(_ label:String) {
            let now = ProcessInfo.processInfo.systemUptime
            print("benchmark \(label) \(Int((now-start)*1000)) ms")
            start = now
        }
        let data = try box.seal(rows)
        log("seal")
        let decoded = try box.open(data)
        log("open")
        let catalog = Catalog(decoded)
        log("index")
        let second = Catalog(decoded,reusing:catalog)
        log("reindex")
        XCTAssertEqual(second.results("record9999").first?.id,rows.last?.id)
        log("search")
        let merge = Merge(local:rows,remote:decoded,baseline:nil)
        XCTAssertTrue(merge.differences.isEmpty)
        log("merge")
        let expected = rows.indices.sorted { a,b in
            let x = (a*37)%137, y = (b*37)%137
            return x == y ? a > b : x > y
        }.prefix(50).map { rows[$0].id }
        for filter in ["added","modified"] {
            XCTAssertEqual(second.results("",filter:filter).map(\.id),expected)
        }
        var stats = rusage()
        if getrusage(RUSAGE_SELF,&stats) == 0 { print("benchmark process peak \(stats.ru_maxrss/1048576) MiB") }
    }
}

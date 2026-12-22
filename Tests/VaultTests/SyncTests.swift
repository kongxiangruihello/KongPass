import Foundation
import XCTest
import CryptoKit
import VaultCore

final class SyncTests: XCTestCase {
    func testDivergentEdits() throws {
        var old = Item()
        old.name = "同一个项目"; old.password = "old"
        var left = old, right = old
        left.password = "left"
        right.password = "right"
        let plan = Merge(local:[left],remote:[right],baseline:[old])
        XCTAssertEqual(plan.differences.count,1)
        XCTAssertTrue(plan.differences[0].conflict)
        XCTAssertThrowsError(try plan.resolve([:]))
        XCTAssertEqual(try plan.resolve([old.id:.local]),[left])
        XCTAssertEqual(try plan.resolve([old.id:.remote]),[right])
        let result = try plan.resolve([old.id:.both])
        XCTAssertEqual(Set(result.map(\.id)).count,2)
        XCTAssertEqual(Set(result.map(\.password)),["left","right"])
        let deletion = Merge(local:[],remote:[right],baseline:[old])
        XCTAssertThrowsError(try deletion.resolve([:]))
        XCTAssertEqual(try deletion.resolve([old.id:.remote]),[right])
        XCTAssertTrue(try deletion.resolve([old.id:.local]).isEmpty)
        XCTAssertTrue(try Merge(local:[old],remote:[],baseline:[old]).resolve([:]).isEmpty)
        XCTAssertEqual(try Merge(local:[old],remote:[],baseline:nil).resolve([:]),[old])
    }
    func testTwoMacsAndStalePreview() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fm = FileManager.default
        defer { try? fm.removeItem(at:root) }
        func dir(_ name:String) throws -> URL {
            let url = root.appendingPathComponent(name,isDirectory:true)
            try fm.createDirectory(at:url,withIntermediateDirectories:true)
            return url
        }
        let folder = try dir("shared")
        let a = try dir("MacA").appendingPathComponent("vault.kongpass")
        let b = try dir("MacB").appendingPathComponent("vault.kongpass")
        let aid = UUID(), bid = UUID()
        let box = try Box.derive("fixture-test")
        var i = Item(kind:.login)
        i.name = "Library"; i.password = "fixture-hidden"
        i.info.files = [try Attachment(name:"notes.txt",bytes:Data("protected contents".utf8))]
        let seed = try box.seal([i])
        try Disk.commit(seed,to:a,replacing:nil)
        func preview(_ url:URL,_ device:UUID,_ peer:UUID?,_ linked:Bool) throws -> FolderSession {
            let bytes = try Disk.read(url)
            return try FolderSession(folder:folder,device:device,expectedPeer:peer,connected:linked,
                                     local:url,source:bytes,box:box,items:box.open(bytes))
        }
        let first = try preview(a,aid,nil,false)
        XCTAssertTrue(try fm.contentsOfDirectory(atPath:folder.path).isEmpty)
        let (published,_) = try first.commit(box:box,local:a,choices:[:])
        XCTAssertNil(published.range(of:Data("fixture-hidden".utf8)))
        let firstURL = try XCTUnwrap(fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil).first)
        try Disk.commit(Disk.read(firstURL),to:b,replacing:nil)
        let join = try preview(b,bid,nil,false)
        XCTAssertTrue(join.merge.differences.isEmpty)
        _ = try join.commit(box:box,local:b,choices:[:])
        _ = try preview(a,aid,nil,true).commit(box:box,local:a,choices:[:])
        let stale = try preview(b,bid,aid,true)
        var update = i
        update.name = "Updated"
        try Disk.commit(box.seal([update]),to:a,replacing:Disk.read(a))
        _ = try preview(a,aid,bid,true).commit(box:box,local:a,choices:[:])
        XCTAssertThrowsError(try stale.commit(box:box,local:b,choices:[:]))
        XCTAssertEqual(try box.open(Disk.read(b)),[i])
        let refreshed = try preview(b,bid,aid,true)
        XCTAssertEqual(try refreshed.merge.resolve([:]),[update])
        _ = try refreshed.commit(box:box,local:b,choices:[:])
        XCTAssertEqual(try box.open(Disk.read(b)),[update])
        XCTAssertEqual(try fm.contentsOfDirectory(atPath:folder.path).count,2)
        XCTAssertThrowsError(try preview(a,UUID(),nil,false))
        let otherBox = try Box.derive("fixture-test")
        XCTAssertThrowsError(try FolderSession(folder:folder,device:aid,expectedPeer:bid,connected:true,
                                              local:a,source:Disk.read(a),box:otherBox,items:[]))
        XCTAssertThrowsError(try FolderSession(folder:folder,device:aid,expectedPeer:bid,connected:true,
                                              local:a,source:Disk.read(a),box:box,items:[update],expectedDigest:Data([1])))
        try fm.removeItem(at:firstURL)
        XCTAssertThrowsError(try preview(b,bid,aid,true))
        XCTAssertTrue(try fm.contentsOfDirectory(atPath:a.deletingLastPathComponent().path).contains { $0.hasPrefix("BeforeSync-") })
    }
}

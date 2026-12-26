import Foundation
import CryptoKit
import XCTest
import VaultCore

final class HealthTests:XCTestCase {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
    let box = Box(salt:Data(repeating:9,count:16),key:SymmetricKey(size:.bits256))
    override func setUpWithError() throws { try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true) }
    override func tearDown() { try? FileManager.default.removeItem(at:root); super.tearDown() }

    func testSnapshotAndAttachments() throws {
        var item = Item()
        let file = try Attachment(name:"sample",bytes:Data([3]))
        item.info.files = [file]
        let data = try box.seal([item])
        let url = VaultSlot.personal(in:root).file
        try Disk.checkedCopy(data,to:url)
        XCTAssertEqual(try Health.inspect(file:url,snapshot:data,box:box,items:[item]),1)
        XCTAssertThrowsError(try Health.inspect(file:url,snapshot:data,box:box,items:[]))
        item.info.files = [file,file]
        let bad = try box.seal([item])
        try bad.write(to:url)
        XCTAssertThrowsError(try Health.inspect(file:url,snapshot:data,box:box,items:[item]))
        XCTAssertThrowsError(try Health.inspect(file:url,snapshot:bad,box:box,items:[item]))
    }
    func testBeforeUpdate() throws {
        let other = try VaultSlot.create("B",in:root)
        let bytes = try box.seal([Item()])
        try Disk.checkedCopy(bytes,to:other.file)
        try Disk.checkedCopy(bytes,to:VaultSlot.personal(in:root).file)
        XCTAssertEqual(try Health.beforeUpdate(root:root),2)
        XCTAssertEqual(try Health.beforeUpdate(root:root),2)
        let files = try FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:nil).filter{$0.lastPathComponent.hasPrefix("Before-update-")}
        XCTAssertEqual(files.count,1)
        try Data().write(to:files[0])
        XCTAssertThrowsError(try Health.beforeUpdate(root:root))
        XCTAssertEqual(try Disk.read(other.file),bytes)
    }
    func testTiered() throws {
        var plan = BackupPlan(folder:root)
        plan.tiered = true
        plan.enabled = true
        let bytes = try box.seal([])
        let archive = Recovery(root:root,box:box)
        for offset in [-34560000,-259200,-255600,-600,0] {
            _ = try plan.run(bytes,box:box,now:Date(timeIntervalSince1970:1700000000+Double(offset)))
        }
        try plan.checkLatest(box:box)
        XCTAssertEqual(try archive.list(.automatic).count,3)
    }
    func testMissingPreviousProtectsOlderBackup() throws {
        var plan = BackupPlan(folder:root,days:7)
        plan.enabled = true
        let bytes = try box.seal([])
        let archive = Recovery(root:root,box:box)
        _ = try plan.run(bytes,box:box,now:Date(timeIntervalSince1970:0))
        let first = try XCTUnwrap(archive.list(.automatic).first)
        _ = try plan.run(bytes,box:box,now:Date(timeIntervalSince1970:100))
        let second = try XCTUnwrap(archive.list(.automatic).first { $0.id != first.id })
        try FileManager.default.removeItem(at:second.id)
        XCTAssertThrowsError(try plan.checkLatest(box:box))
        XCTAssertEqual(try plan.run(bytes,box:box),1)
        XCTAssertEqual(try Disk.read(first.id),bytes)
    }
    func testPublisher() throws {
        let signer = Curve25519.Signing.PrivateKey()
        let key = signer.publicKey.rawRepresentation.base64EncodedString()
        let digest = "sha256:" + String(repeating:"a",count:64)
        let message = "KongPass/v1\nv2.4.0\nKongPass-2.4.0.zip\n100\n\(digest)\n"
        let signature = try signer.signature(for:Data(message.utf8)).base64EncodedString()
        func release(_ size:Int, _ body:String) throws -> Release {
            let obj:[String:Any] = ["tag_name":"v2.4.0","draft":false,"body":body,"assets":[["name":"KongPass-2.4.0.zip","size":size,"digest":digest]]]
            return try JSONDecoder().decode(Release.self,from:JSONSerialization.data(withJSONObject:obj))
        }
        let body = "notes\nKongPass-Ed25519: " + signature + "\n"
        try UpdatePublisher.verify(release(100,body),key:key)
        XCTAssertThrowsError(try UpdatePublisher.verify(release(101,body),key:key))
        XCTAssertThrowsError(try UpdatePublisher.verify(release(100,""),key:key))
        XCTAssertThrowsError(try UpdatePublisher.verify(release(100,body),key:"bad"))
    }
}

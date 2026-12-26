import Foundation
import XCTest
import CryptoKit
import VaultCore

final class EmergencyTests:XCTestCase {
    func testEmergencyRoundTripWithoutOriginalKey() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:root) }
        let local = VaultSlot.personal(in:root)
        let original = Box(salt:Data(repeating:8,count:16),key:SymmetricKey(size:.bits256))
        var i = Item()
        i.name = "Demo"
        i.info.files = [try Attachment(name:"sample",bytes:Data([1,2,3]))]
        let data = try original.seal([i])
        try Disk.checkedCopy(data,to:local.file)
        let code = try EmergencyCopy.makeCode()
        XCTAssertEqual(code.split(separator:"-").count,10)
        XCTAssertNotEqual(code,try EmergencyCopy.makeCode())
        let backup = try EmergencyCopy(snapshot:data,authenticatedBy:original,password:code)
        XCTAssertThrowsError(try backup.save(to:local.file))
        let target = root.appendingPathComponent("Emergency.kongpass")
        try backup.save(to:target)
        let bytes = try Disk.read(target)
        let salt = try Box.getSalt(bytes)
        XCTAssertNotEqual(salt,original.salt)
        XCTAssertThrowsError(try Box.derive("wrong code",salt:salt).open(bytes))
        let recovery = try Box.derive(code,salt:salt)
        XCTAssertThrowsError(try recovery.open(data))
        let drill = try RecoveryDrill(snapshot:bytes,authenticatedBy:recovery,current:[i,Item()])
        XCTAssertEqual(drill.attachments,1)
        XCTAssertEqual(drill.comparison?.added,1)
        let copy = try EmergencyCopy(snapshot:bytes,authenticatedBy:recovery,password:"Demo-only-2026!")
        let created = try copy.createVault("Recovered",in:root)
        XCTAssertThrowsError(try copy.createVault("Recovered",in:root))
        let newData = try Disk.read(created.file)
        XCTAssertEqual(try Box.derive("Demo-only-2026!",salt:Box.getSalt(newData)).open(newData),[i])
        XCTAssertThrowsError(try recovery.open(newData))
        XCTAssertEqual(try Disk.read(local.file),data)
        XCTAssertEqual(try Disk.read(target),bytes)
    }
    func testDrillRejectsDamageAndBadAttachments() throws {
        let box = Box(salt:Data(repeating:1,count:16),key:SymmetricKey(size:.bits256))
        var item = Item()
        let file = try Attachment(name:"same",bytes:Data([0]))
        item.info.files = [file,file]
        var bytes = try box.seal([item])
        XCTAssertThrowsError(try RecoveryDrill(snapshot:bytes,authenticatedBy:box,current:nil))
        XCTAssertThrowsError(try EmergencyCopy(snapshot:bytes,authenticatedBy:box,password:"short"))
        bytes[bytes.count-1] ^= 1
        XCTAssertThrowsError(try RecoveryDrill(snapshot:bytes,authenticatedBy:box,current:nil))
        XCTAssertThrowsError(try EmergencyCopy(snapshot:bytes,authenticatedBy:box,password:"test-only-new-password"))
    }
    func testPreviewImpact() throws {
        let original = Item(), drop = Item(), out = Item(), fresh = Item()
        var local = original, remote = original
        local.name = "mac A"; remote.name = "mac B"
        let plan = Merge(local:[local,drop],remote:[remote,out,fresh],baseline:[original,drop,out])
        let pending = SyncImpact(plan.differences,choices:[:])
        XCTAssertEqual(pending.pending,1)
        XCTAssertEqual(pending.added,1)
        XCTAssertEqual(pending.removed,1)
        XCTAssertEqual(pending.outgoingDeletes,1)
        let chosen:[UUID:Decision] = [local.id:.both,drop.id:.local,out.id:.remote]
        let next = SyncImpact(plan.differences,choices:chosen)
        XCTAssertEqual(next.pending,0)
        XCTAssertEqual(next.copies,1)
        XCTAssertEqual(next.added,2)
        XCTAssertEqual(next.removed,0)
        XCTAssertEqual(next.outgoingDeletes,0)
        XCTAssertEqual(try plan.resolve(chosen).count,5)
        XCTAssertEqual(SyncImpact(plan.differences,choices:[local.id:.remote]).replaced,1)
    }
}

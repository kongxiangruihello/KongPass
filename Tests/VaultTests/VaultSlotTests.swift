import XCTest
import VaultCore

final class VaultSlotTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
    override func tearDown() { try? FileManager.default.removeItem(at:root); super.tearDown() }

    func testIndependentLocationsEvenForClonedBackup() throws {
        let a = VaultSlot.personal(in:root)
        let b = try VaultSlot.create("教学 / 资料",in:root)
        XCTAssertEqual(a.file.path,root.appendingPathComponent("vault.kongpass").path)
        XCTAssertNotEqual(a.file,b.file)
        XCTAssertEqual(VaultSlot.list(in:root).map(\.id),[a.id,b.id])
        let box = try Box.derive("local-demo-password")
        let original = try box.seal([])
        try Disk.commit(original,to:a.file,replacing:nil)
        try Disk.commit(original,to:b.file,replacing:nil)
        XCTAssertNotEqual(a.syncKey(box.salt),b.syncKey(box.salt))
        XCTAssertEqual(a.syncKey(box.salt),"folderSync." + box.salt.base64EncodedString())
        XCTAssertNotEqual(Finger.file(box.salt,in:a.folder),Finger.file(box.salt,in:b.folder))
        _ = try Recovery(root:a.folder,box:box).discard(Item())
        XCTAssertTrue(try Recovery(root:b.folder,box:box).list(.trash).isEmpty)
        try Disk.commit(box.seal([Item()]),to:b.file,replacing:original)
        XCTAssertEqual(try Disk.read(a.file),original)
    }
    func testLabelsAndLinkRejection() throws {
        XCTAssertThrowsError(try VaultSlot.create("  ",in:root))
        XCTAssertThrowsError(try VaultSlot.create("个人保险箱",in:root))
        let v = try VaultSlot.create("Work",in:root)
        XCTAssertThrowsError(try VaultSlot.create(" work ",in:root))
        let link = v.folder.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createSymbolicLink(at:link,withDestinationURL:v.folder)
        XCTAssertEqual(VaultSlot.list(in:root).count,2)
    }
    func testPasswordChangeAndRestore() throws {
        let slot = try VaultSlot.create("模拟",in:root)
        let old = "demo-old-password", new = "demo-new-password"
        let key = try Box.derive(old)
        var i = Item(kind:.login)
        i.password = "private fixture"
        i.info.files = [try Attachment(name:"memo",bytes:Data([2,3,4]))]
        let data = try key.seal([i])
        try Disk.commit(data,to:slot.file,replacing:nil)
        XCTAssertThrowsError(try PasswordChange(snapshot:data,current:"wrong",next:new))
        XCTAssertThrowsError(try PasswordChange(snapshot:data,current:old,next:"short"))
        XCTAssertThrowsError(try PasswordChange(snapshot:data,current:old,next:old))
        XCTAssertEqual(try Disk.read(slot.file),data)
        let plan = try PasswordChange(snapshot:data,current:old,next:new)
        let saved = try plan.commit(to:slot.file)
        XCTAssertEqual(try key.open(Disk.read(saved)),[i])
        let bytes = try Disk.read(slot.file)
        let salt = try Box.getSalt(bytes)
        XCTAssertNotEqual(key.salt,salt)
        XCTAssertThrowsError(try Box.derive(old,salt:salt).open(bytes))
        XCTAssertEqual(try Box.derive(new,salt:salt).open(bytes),[i])
        XCTAssertThrowsError(try plan.commit(to:slot.file))
        XCTAssertEqual(try Disk.read(slot.file),bytes)
    }
}

extension VaultSlotTests {
    func testManagementPreservesVaultAndPreventsStaleChanges() throws {
        let slot = try VaultSlot.create("Library",in:root)
        let master = VaultSlot.personal(in:root)
        let bytes = Data("simulated encrypted data".utf8)
        try bytes.write(to:slot.file)
        let renamed = try slot.rename("教学资料",in:root)
        XCTAssertEqual(renamed.id,slot.id)
        XCTAssertEqual(renamed.file,slot.file)
        XCTAssertThrowsError(try slot.rename("stale",in:root))
        XCTAssertThrowsError(try renamed.rename("  ",in:root))
        XCTAssertThrowsError(try master.rename("教学资料",in:root))
        XCTAssertThrowsError(try master.setArchived(true,in:root))
        let main = try master.rename("Personal",in:root)
        XCTAssertEqual(main.file,master.file)
        try renamed.setPinned(true,in:root)
        XCTAssertEqual(VaultSlot.available(in:root).first,renamed)
        try renamed.setArchived(true,in:root)
        XCTAssertEqual(VaultSlot.available(in:root),[main])
        XCTAssertEqual(VaultSlot.list(in:root).count,2)
        try renamed.setArchived(false,in:root)
        XCTAssertEqual(VaultSlot.available(in:root).first,renamed)
        XCTAssertEqual(try Data(contentsOf:renamed.file),bytes)
    }
}

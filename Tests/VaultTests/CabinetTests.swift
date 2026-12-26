import XCTest
import CryptoKit
import VaultCore

final class CabinetTests:XCTestCase {
    func testIndexAndDuplicates() throws {
        var a = WalletTemplate.passport.make()
        let shared = Data("shared".utf8)
        a.info.files = [try Attachment(name:"front.JPG",bytes:shared)]
        var b = AssetProfile.note.make()
        b.name = "私藏"
        b.info.files = [try Attachment(name:"same.png",bytes:shared),try Attachment(name:"front.JPG",bytes:Data([1]))]
        let index = Cabinet([a,b])
        XCTAssertEqual(index.groups,1)
        XCTAssertEqual(index.redundantBytes,shared.count)
        XCTAssertEqual(index.entries.map { $0.copies },[2,2,1])
        XCTAssertEqual(index.entries.filter { $0.wallet }.count,1)
        XCTAssertEqual(index.entries.filter { $0.matches("私藏 same") }.count,1)
        XCTAssertTrue(index.entries.allSatisfy { $0.kind == .image && !$0.matches("shared") })
    }
    func testIconScope() throws {
        var login = Item(kind:.login)
        login.info.files = [try Attachment(name:"KongPass-Site.png",bytes:Data([0]))]
        var card = WalletTemplate.credit.make()
        card.info.files = login.info.files
        XCTAssertEqual(Cabinet([login,card]).entries.map { $0.owner },[card.id])
        XCTAssertEqual(Attachment.size([card,login]),2)
    }
    func testDraftAndEncryptedPersistence() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".PDF")
        defer { try? FileManager.default.removeItem(at:url) }
        let bytes = Data("simulated-private-content".utf8)
        try bytes.write(to:url)
        let draft = try Cabinet.draft(urls:[url],target:nil,items:[])
        XCTAssertNil(draft.missing)
        XCTAssertEqual(Cabinet([draft]).entries.first?.kind,.pdf)
        let box = Box(salt:Data(repeating:5,count:16),key:SymmetricKey(size:.bits256))
        let sealed = try box.seal([draft])
        XCTAssertNil(sealed.range(of:bytes))
        XCTAssertEqual(try box.open(sealed),[draft])
        XCTAssertEqual(try Data(contentsOf:url),bytes)
        XCTAssertThrowsError(try Cabinet.draft(urls:[url],target:draft.id,items:[draft]))
    }
    func testWalletAppendAndFailedBatch() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:url) }
        try Data([1,2]).write(to:url)
        var owner = WalletTemplate.nationalID.make()
        owner.info.fields[0].value = "fixture"
        owner.info.files = [try Attachment(name:"front.png",bytes:Data([3]))]
        let updated = try Cabinet.draft(urls:[url],target:owner.id,items:[owner])
        XCTAssertEqual(updated.id,owner.id)
        XCTAssertEqual(updated.info.fields,owner.info.fields)
        XCTAssertEqual(updated.info.files?.count,2)
        XCTAssertThrowsError(try Cabinet.draft(urls:[url,url.appendingPathExtension("missing")],target:owner.id,items:[owner]))
        XCTAssertThrowsError(try Cabinet.draft(urls:[url],target:UUID(),items:[owner]))
        XCTAssertThrowsError(try Cabinet.draft(urls:Array(repeating:url,count:65),target:nil,items:[]))
        XCTAssertEqual(owner.info.files?.count,1)
    }
    func testTotalLimit() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:url) }
        try Data([1]).write(to:url)
        var item = AssetProfile.note.make()
        let file = try Attachment(name:"large",bytes:Data(count:Attachment.limit))
        item.info.files = Array(repeating:file,count:4)
        XCTAssertThrowsError(try Cabinet.draft(urls:[url],target:nil,items:[item]))
    }
}

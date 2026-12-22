import CryptoKit
import XCTest
import VaultCore

final class SafetyTests: XCTestCase {
    func testRiskSets() {
        var a = Item()
        a.password = "1234"
        var b = Item()
        b.password = a.password
        b.site = "http://example.test"
        var c = Item()
        c.password = "a-B93e.t!7L5=04h"
        let audit = Audit([a,b,c,Item(kind:.memo)])
        XCTAssertEqual(audit.total,3)
        XCTAssertEqual(audit.weak,[a.id,b.id])
        XCTAssertEqual(audit.reused,[a.id,b.id])
        XCTAssertEqual(audit.review,[b.id])
        XCTAssertEqual(audit.flagged.count,2)
        b.password = "xyxyxyxyxyxyxyxy"
        XCTAssertTrue(Audit([a,b]).reused.isEmpty)
        XCTAssertNotNil(Audit.reason(b))
    }
    func testImport() throws {
        var existing = Item()
        existing.site = "https://example.org"
        existing.login = "someone"
        existing.password = "original"
        let csv = "\u{feff}name,url,username,password,note\r\nA,https://example.org/x,someone,new,skip\r\nB,https://example.org,someone,original,skip\r\n\"A,B\",https://portal.example.org,staff,\" a\"\"b,c \",\"one\r\ntwo\"\r\nC,example.net,me,,missing\r\n"
        let plan = try Migration(csv:Data(csv.utf8),existing:[existing])
        XCTAssertEqual(plan.added.count,1)
        XCTAssertEqual(plan.conflicts,1)
        XCTAssertEqual(plan.skipped,1)
        XCTAssertEqual(plan.invalid,1)
        XCTAssertEqual(plan.added.first?.password," a\"b,c ")
        XCTAssertEqual(plan.added.first?.note,"one\r\ntwo")
        XCTAssertEqual(plan.added.first?.name,"A,B")
        XCTAssertThrowsError(try Migration(csv:Data("name,password\nA,\"unfinished".utf8),existing:[]))
        XCTAssertThrowsError(try Migration(csv:Data("name,note\nTitle,Text".utf8),existing:[]))
        let tags = "Title,URL,Username,Password,Tags,One-time password,Notes\n文献,portal.example.org,worker,fixture,科研,GEZDGNBVGY3TQOJQ,备注"
        let imported = try Migration(csv:Data(tags.utf8),existing:[])
        XCTAssertEqual(imported.added.first?.info.tags,["科研"])
        XCTAssertEqual(imported.added.first?.info.seed,"GEZDGNBVGY3TQOJQ")
    }
    func testEncryptedAttachmentUpgrade() throws {
        var i = Item(kind:.login)
        i.name = "sample"; i.password = "fixture"; i.site = "portal.example.org"
        let b = try Box.derive("test-fixture")
        let header = Data("KPASS003".utf8) + b.salt
        let bytes = try JSONEncoder().encode([i])
        let old = header + (try XCTUnwrap(AES.GCM.seal(bytes,using:b.key,authenticating:header).combined))
        XCTAssertTrue(Box.legacy(old))
        XCTAssertEqual(try b.open(old),[i])
        let contents = Data("unique file bytes for migration".utf8)
        let f = try Attachment(name:"文件样本.txt",bytes:contents)
        i.info.files = [f]
        let sealed = try b.seal([i])
        XCTAssertNil(sealed.range(of:contents))
        XCTAssertNil(sealed.range(of:Data(f.name.utf8)))
        let restored = try Box.derive("test-fixture",salt:Box.getSalt(sealed)).open(sealed)
        XCTAssertEqual(restored,[i])
        XCTAssertEqual(restored.first?.info.files?.first?.bytes,contents)
        XCTAssertTrue(try XCTUnwrap(Site("https://portal.example.org/login")).accepts(restored[0]))
        XCTAssertThrowsError(try Attachment(name:"../bad",bytes:contents))
        XCTAssertThrowsError(try Attachment(name:"large",bytes:Data(count:Attachment.limit+1)))
    }
}

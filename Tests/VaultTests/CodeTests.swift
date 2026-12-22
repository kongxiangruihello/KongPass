import XCTest
import CryptoKit
import VaultCore

final class CodeTests: XCTestCase {
    func testRFC6238() throws {
        let seed = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"
        let code = try XCTUnwrap(OTP("otpauth://totp/Test?secret=" + seed + "&digits=8"))
        for (time,want) in [(59,"94287082"),(1111111109,"07081804"),(2000000000,"69279037")] {
            XCTAssertEqual(code.code(Date(timeIntervalSince1970:Double(time))),want)
        }
        XCTAssertEqual(OTP(seed)?.code(Date(timeIntervalSince1970:59)),"287082")
        XCTAssertEqual(code.remaining(Date(timeIntervalSince1970:59)),1)
        XCTAssertNil(OTP("otpauth://hotp/Test?secret=" + seed))
        XCTAssertNil(OTP("not-valid!"))
    }
    func testHistoryAndUpgrade() throws {
        let b = try Box.derive("test-only")
        var i = Item(kind:.login)
        i.password = "original"
        i.info.tags = ["test"]
        let header = Data("KPASS002".utf8) + b.salt
        let bytes = try JSONEncoder().encode([i])
        let packet = try AES.GCM.seal(bytes,using:b.key,authenticating:header)
        let old = header + (try XCTUnwrap(packet.combined))
        XCTAssertTrue(Box.legacy(old))
        XCTAssertEqual(try b.open(old),[i])
        i.info.seed = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"
        for n in 1...12 {
            let last = i
            i.password = "private-\(n)"
            i.recordChange(from:last)
        }
        let current = i
        i.recordChange(from:current)
        XCTAssertEqual(i.info.history?.count,10)
        XCTAssertEqual(i.info.history?.first?.password,"private-11")
        XCTAssertFalse(i.matches("private-11"))
        XCTAssertFalse(i.matches("GEZDGNBV"))
        let saved = try b.seal([i])
        XCTAssertEqual(try b.open(saved),[i])
        XCTAssertFalse(Box.legacy(saved))
    }
}

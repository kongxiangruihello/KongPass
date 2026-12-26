import XCTest
import CryptoKit
import VaultCore

final class PatternTests: XCTestCase {
    func testReadableBlocks() {
        var r = PasswordRecipe()
        r.readable = true
        for n in 6...10 {
            r.blocks = n
            r.separator = "_"
            let parts = r.generate().split(separator:"_")
            XCTAssertEqual(parts.count,n)
            for part in parts {
                XCTAssertEqual(part.count,5)
                for (i,char) in part.enumerated() {
                    XCTAssertEqual("aeiou".contains(char),i % 2 == 1)
                }
            }
        }
        r.separator = "invalid"
        XCTAssertFalse(r.valid)
        XCTAssertTrue(r.generate().isEmpty)
    }
    func testAllowedSymbols() {
        var recipe = PasswordRecipe()
        recipe.allowed = "@@"
        for _ in 0..<20 {
            let result = recipe.generate()
            XCTAssertTrue(result.contains("@"))
            XCTAssertTrue(result.allSatisfy { $0.isLetter || $0.isNumber || $0 == "@" })
        }
        for bad in ["","ABC","@ ","？",String(repeating:"+",count:33)] {
            recipe.allowed = bad
            XCTAssertFalse(recipe.valid)
            XCTAssertTrue(recipe.generate().isEmpty)
        }
        recipe.symbols = false
        XCTAssertEqual(recipe.generate().count,24)
    }
    func testHistoryAndStrength() {
        var old = Item(kind:.login)
        old.password = "caf\u{e9}"
        var next = old
        next.password = "Other-1234567890"
        next.recordChange(from:old)
        XCTAssertTrue(next.usedBefore(old.password))
        XCTAssertFalse(next.usedBefore("cafe\u{301}"))
        XCTAssertFalse(next.usedBefore(next.password))
        XCTAssertEqual(StrengthReport(next.password).classCount,4)
    }
    func testTemplateOnlyKeepsStructure() throws {
        let box = Box(salt:Data(repeating:4,count:16),key:SymmetricKey(size:.bits256))
        var source = Item(kind:.card)
        let secret = "fixture-should-not-copy"
        source.password = secret
        source.name = secret
        source.info.fields[0].value = secret
        source.note = secret
        source.login = secret
        source.category = "工作"
        source.info.tags = ["教学"]
        source.info.seed = secret
        source.info.expiresOn = Date()
        source.info.files = [try Attachment(name:"sample",bytes:Data(secret.utf8))]
        var extra = Extra()
        extra.label = "附加字段"
        extra.value = secret
        source.info.fields.append(extra)
        let pattern = ItemPattern(name:"卡片模板",source:source)
        XCTAssertNil(try JSONEncoder().encode(pattern).range(of:Data(secret.utf8)))
        let copy = pattern.make()
        XCTAssertEqual(copy.info.type,.card)
        XCTAssertEqual(copy.info.tags,source.info.tags)
        XCTAssertEqual(copy.category,source.category)
        XCTAssertTrue(copy.info.fields.allSatisfy { $0.value.isEmpty })
        XCTAssertNotEqual(copy.info.fields.last?.id,extra.id)
        XCTAssertEqual(copy.info.fields.last?.secret,true)
        XCTAssertNil(copy.info.expiresOn)
        XCTAssertNil(copy.info.files)
        XCTAssertEqual(try box.openPatterns(box.sealPatterns([pattern])),[pattern])
        XCTAssertThrowsError(try box.sealPatterns([pattern,pattern]))
    }
    func testExpiryBoundaryAndSearch() throws {
        for kind in [Kind.license,.identity,.card] {
            var item = Item(kind:kind)
            XCTAssertNil(item.alertStart)
            item.info.expiresOn = Date(timeIntervalSince1970:1750000000)
            item.info.advanceDays = 7
            let start = try XCTUnwrap(item.alertStart)
            let before = Catalog([item],now:start.addingTimeInterval(-1))
            XCTAssertTrue(before.expiring.isEmpty)
            XCTAssertEqual(before.nextReview,start)
            XCTAssertEqual(before.results("has:expiry"),[item])
            let due = Catalog([item],now:start)
            XCTAssertEqual(due.results("",filter:"expiry"),[item])
            XCTAssertEqual(due.nextReview,item.info.expiresOn)
            XCTAssertEqual(Catalog([item],now:start.addingTimeInterval(900000)).expiring,[item.id])
            item.info.advanceDays = 0
            XCTAssertEqual(item.alertStart,item.info.expiresOn)
        }
    }
}

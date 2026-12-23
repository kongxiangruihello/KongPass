import XCTest
import VaultCore

final class PasswordToolsTests: XCTestCase {
    func testAllRecipes() {
        for bits in 0..<8 {
            var recipe = PasswordRecipe()
            recipe.capitals = bits & 1 != 0
            recipe.digits = bits & 2 != 0
            recipe.symbols = bits & 4 != 0
            for size in [12,24,64] {
                recipe.length = size
                let value = recipe.generate()
                XCTAssertEqual(value.count,size)
                XCTAssertTrue(value.contains { $0.isLowercase })
                XCTAssertEqual(value.contains { $0.isUppercase },recipe.capitals)
                XCTAssertEqual(value.contains { $0.isNumber },recipe.digits)
                XCTAssertEqual(value.contains { !$0.isLetter && !$0.isNumber },recipe.symbols)
            }
        }
    }
    func testBoundedLength() {
        var recipe = PasswordRecipe()
        recipe.length = -1
        XCTAssertEqual(recipe.generate().count,12)
        recipe.length = Int.max
        XCTAssertEqual(recipe.generate().count,64)
    }
    func testLocalMeter() {
        XCTAssertEqual(StrengthReport("").level,0)
        XCTAssertEqual(StrengthReport("Short-1").level,1)
        XCTAssertEqual(StrengthReport("abc123abc123abc123abc123").level,1)
        XCTAssertEqual(StrengthReport("Account-Example-1234",login:"account-example-1234").level,1)
        XCTAssertEqual(StrengthReport("abcdefghijklmnop").level,2)
        XCTAssertEqual(StrengthReport("Sample-12345678").level,3)
        XCTAssertEqual(StrengthReport("jX2z+7QF4pr!TA-yz656k").level,4)
    }
}

import XCTest
import CryptoKit
import VaultCore

final class WalletTests:XCTestCase {
    func testPresetsRoundTrip() throws {
        let box = Box(salt:Data(repeating:3,count:16),key:SymmetricKey(size:.bits256))
        for template in WalletTemplate.allCases {
            var item = template.make()
            XCTAssertNotNil(item.missing)
            XCTAssertEqual(item.walletTemplate,template)
            XCTAssertTrue(item.info.fields[0].secret)
            XCTAssertTrue(item.info.fields[1].secret)
            for i in item.info.fields.indices where item.info.fields[i].secret {
                item.info.fields[i].value = "fixture-hidden"
            }
            XCTAssertNil(item.missing)
            XCTAssertFalse(item.walletMatches("fixture-hidden"))
            XCTAssertFalse(item.matches("fixture-hidden"))
            let sealed = try box.seal([item])
            XCTAssertNil(sealed.range(of:Data("fixture-hidden".utf8)))
            XCTAssertEqual(try box.open(sealed),[item])
        }
    }
    func testLegacyAndScope() {
        var old = Item(kind:.identity)
        old.info.fields[4].value = "长期"
        var bank = Item(kind:.card)
        bank.info.expiresOn = Date()
        let list = [old,Item(kind:.login),bank,Item(kind:.memo),Item(kind:.license)]
        XCTAssertEqual(Item.walletList(list,query:""),[bank,old])
        XCTAssertEqual(Item.walletList(list,query:"银行卡"),[bank])
        XCTAssertNil(old.walletDays(at:Date()))
        XCTAssertFalse(old.walletDue(at:Date()))
    }
    func testCalendarBoundary() throws {
        var item = WalletTemplate.passport.make()
        let calendar = Calendar.current
        let day = calendar.startOfDay(for:Date())
        item.info.expiresOn = day
        item.info.advanceDays = 90
        let start = try XCTUnwrap(calendar.date(byAdding:.day,value:-90,to:day))
        XCTAssertFalse(item.walletDue(at:start.addingTimeInterval(-1)))
        XCTAssertTrue(item.walletDue(at:start))
        XCTAssertEqual(item.walletDays(at:start),90)
        XCTAssertEqual(item.walletDays(at:day.addingTimeInterval(3600)),0)
        XCTAssertEqual(item.walletDays(at:try XCTUnwrap(calendar.date(byAdding:.day,value:1,to:day))),-1)
    }
    func testPrivateTypeNeverDisplayed() {
        var item = WalletTemplate.driver.make()
        item.name = "资料"
        item.info.fields[2].secret = true
        XCTAssertNil(item.walletTemplate)
        XCTAssertFalse(item.walletMatches("驾驶证"))
        XCTAssertEqual(item.walletTitle,Kind.identity.title)
    }
}

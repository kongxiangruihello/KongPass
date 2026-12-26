import XCTest
import CryptoKit
import VaultCore

final class AssetTests:XCTestCase {
    private let calendar = Calendar(identifier:.gregorian)
    private func date(_ year:Int,_ month:Int,_ day:Int) -> Date {
        calendar.date(from:DateComponents(year:year,month:month,day:day))!
    }
    func testAssetRoundTripAndIsolation() throws {
        let box = Box(salt:Data(repeating:8,count:16),key:SymmetricKey(size:.bits256))
        XCTAssertEqual(AssetFamily.allCases.count,8)
        XCTAssertEqual(AssetProfile.allCases.count,13)
        var list = [Item]()
        for profile in AssetProfile.allCases {
            var item = profile.make()
            item.name = profile.title
            if item.info.type == .login { item.password = "private-fixture" }
            if !item.info.fields.isEmpty { item.info.fields[0].value = "test-field" }
            if item.info.type == .memo { item.note = "private-fixture" }
            for n in item.info.fields.indices where item.info.fields[n].secret {
                item.info.fields[n].value = "private-fixture"
            }
            XCTAssertNil(item.missing)
            XCTAssertFalse(item.matches("private-fixture"))
            XCTAssertTrue(item.included(in:profile.family.key))
            list.append(item)
        }
        let data = try box.seal(list)
        XCTAssertNil(data.range(of:Data("private-fixture".utf8)))
        XCTAssertEqual(try box.open(data),list)
        let catalog = Catalog(list)
        XCTAssertEqual(catalog.results("type:教学科研").count,4)
        XCTAssertEqual(catalog.results("type:网络设备").count,3)
        XCTAssertEqual(catalog.results("type:license").count,1)
        XCTAssertEqual(catalog.results("type:订阅服务").count,1)
        XCTAssertEqual(catalog.results("",filter:"asset:教学科研").count,4)
        XCTAssertTrue(catalog.results("private-fixture").isEmpty)
        XCTAssertEqual(catalog.audit.total,5)
    }
    func testMonthEndAnchor() throws {
        var item = AssetProfile.subscription.make()
        item.info.expiresOn = date(2028,1,31)
        try item.advanceRenewal(calendar:calendar)
        XCTAssertEqual(item.info.expiresOn,date(2028,2,29))
        try item.advanceRenewal(calendar:calendar)
        XCTAssertEqual(item.info.expiresOn,date(2028,3,31))
        item.info.billing?.months = 12
        item.info.billing?.anchor = nil
        item.info.expiresOn = date(2028,2,29)
        try item.advanceRenewal(calendar:calendar)
        XCTAssertEqual(item.info.expiresOn,date(2029,2,28))
    }
    func testCurrencyAndCycleTotals() {
        var monthly = AssetProfile.subscription.make()
        monthly.info.billing?.amount = "8.90"
        var quarterly = AssetProfile.subscription.make()
        quarterly.info.billing?.months = 3
        quarterly.info.billing?.amount = "2.30"
        var yearly = AssetProfile.subscription.make()
        yearly.info.billing?.months = 12
        yearly.info.billing?.amount = "12"
        yearly.info.billing?.currency = "USD"
        let totals = Billing.annualTotals([monthly,quarterly,yearly,AssetProfile.subscription.make()])
        XCTAssertEqual(totals,["CNY":116,"USD":12])
        monthly.info.billing?.active = false
        XCTAssertTrue(Billing.annualTotals([monthly]).isEmpty)
        for bad in ["-1","1.111","1.0x","2e5",".","1,002","1\n"] {
            var bill = Billing()
            bill.amount = bad
            XCTAssertFalse(bill.valid,bad)
        }
    }
    func testRenewalRemindersAndTemplatePrivacy() throws {
        var item = AssetProfile.subscription.make()
        item.info.expiresOn = date(2028,3,5)
        item.info.advanceDays = 7
        item.info.billing?.amount = "129.99"
        item.info.billing?.automatic = true
        item.info.fields[0].value = "private-fixture"
        let begin = try XCTUnwrap(item.alertStart)
        XCTAssertTrue(Catalog([item],now:begin.addingTimeInterval(-1)).expiring.isEmpty)
        XCTAssertTrue(Catalog([item],now:begin).expiring.contains(item.id))
        let copy = ItemPattern(name:"Test",source:item).make()
        XCTAssertTrue(copy.isSubscription)
        XCTAssertEqual(copy.info.billing,Billing())
        XCTAssertNil(copy.info.expiresOn)
        XCTAssertTrue(copy.info.fields.allSatisfy { $0.value.isEmpty })
        item.info.billing?.active = false
        XCTAssertNil(item.alertStart)
        XCTAssertThrowsError(try item.advanceRenewal())
    }
    func testLegacyAndAttachments() throws {
        var legacy = Item(kind:.card)
        legacy.info.fields[0].value = "fixture-number"
        XCTAssertEqual(legacy.assetFamily,.bank)
        let saved = legacy.info.fields
        legacy.applyProfile(.bank)
        XCTAssertEqual(Array(legacy.info.fields.prefix(saved.count)),saved)
        let count = legacy.info.fields.count
        legacy.applyProfile(.bank)
        XCTAssertEqual(legacy.info.fields.count,count)
        var note = AssetProfile.note.make()
        note.name = "fixture"
        XCTAssertNotNil(note.missing)
        note.info.files = [try Attachment(name:"sample.txt",bytes:Data([1]))]
        XCTAssertNil(note.missing)
        let old = try JSONDecoder().decode(RecordData.self,from:Data(#"{"type":"login","fields":[],"tags":[]}"#.utf8))
        XCTAssertNil(old.profile)
        XCTAssertNil(old.billing)
    }
}

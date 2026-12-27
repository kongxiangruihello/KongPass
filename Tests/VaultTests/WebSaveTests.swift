import XCTest
import VaultCore

final class WebSaveTests:XCTestCase {
    private let site = Site("https://login.example.org")!
    private func fixture() -> Item {
        var item = Item(kind:.login)
        item.site = site.origin
        item.password = "old-fixture"
        item.login = "person"
        return item
    }
    func testNewAccountOnlyForRequestOrigin() {
        let check = WebSave(site:site,original:nil,generated:false)
        var draft = fixture()
        XCTAssertNil(check.issue(draft,current:nil))
        XCTAssertNotNil(check.issue(draft,current:draft))
        draft.site = "https://unrelated.example.org"
        XCTAssertNotNil(check.issue(draft,current:nil))
    }
    func testChangedPasswordAndConcurrentEdits() {
        let original = fixture()
        let check = WebSave(site:site,original:original,generated:true)
        var draft = original
        XCTAssertNotNil(check.issue(draft,current:original))
        draft.password = "new-fixture"
        XCTAssertNil(check.issue(draft,current:original))
        XCTAssertNotNil(check.issue(draft,current:nil))
        var edited = original
        edited.note = "concurrent fixture"
        XCTAssertNotNil(check.issue(draft,current:edited))
        draft.id = UUID()
        XCTAssertNotNil(check.issue(draft,current:original))
    }
    func testAssociatedSiteAndUnicode() {
        var original = fixture()
        original.site = "https://main.example.org"
        original.info.otherSites = [site.origin]
        original.password = "\u{e9}"
        let check = WebSave(site:site,original:original,generated:false)
        var draft = original
        draft.password = "e\u{301}"
        XCTAssertTrue(check.changed(draft))
        XCTAssertNil(check.issue(draft,current:original))
        draft.info.otherSites = nil
        XCTAssertNotNil(check.issue(draft,current:original))
    }
}

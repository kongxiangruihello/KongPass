import XCTest
import VaultCore

final class PersonTests: XCTestCase {
    func testPeopleAndNotes() throws {
        var person = Item.person()
        XCTAssertNotNil(person.missing)
        person.name = "测试甲"
        XCTAssertNotNil(person.missing)
        XCTAssertTrue(person.info.fields.allSatisfy(\.secret))
        person.info.fields[0].value = "privateSample"
        XCTAssertNil(person.missing)
        var note = Item(kind: .memo)
        note.name = person.name
        note.note = "普通笔记"
        let catalog = Catalog([note, person])
        XCTAssertEqual(catalog.counts["people"], 1)
        XCTAssertEqual(catalog.results("测试甲", filter: "people"), [person])
        XCTAssertTrue(catalog.results("privateSample").isEmpty)
        let legacy = try JSONEncoder().encode(note)
        XCTAssertFalse(try JSONDecoder().decode(Item.self, from: legacy).isPerson)
    }

    func testEncryptedGroups() throws {
        var person = Item.person()
        person.name = "测试乙"
        person.note = "hiddenMemo\n第二行"
        XCTAssertNil(person.missing)
        var field = Extra()
        field.personGroup = " 会员卡 "
        field.label = "编号"
        field.value = "testMemberValue"
        person.info.fields.append(field)
        XCTAssertEqual(person.personGroups.last, "会员卡")
        XCTAssertFalse(person.matches("hiddenMemo"))
        XCTAssertFalse(person.matches(field.value))
        let box = try Box.derive("example-test-only")
        let data = try box.seal([person])
        XCTAssertNil(data.range(of: Data(field.value.utf8)))
        XCTAssertEqual(try box.open(data), [person])
    }
}

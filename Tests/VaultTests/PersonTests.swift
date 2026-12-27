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

    func testIndependentPeopleWithSameName() throws {
        var a = Item.person()
        var b = Item.person()
        a.name = "模拟人员"
        b.name = a.name
        a.category = "家庭"
        b.category = "同事"
        a.info.fields[0].value = "test-a"
        b.info.fields[0].value = "test-b"
        XCTAssertNotEqual(a.id, b.id)
        XCTAssertNotEqual(a.info.fields[0].id, b.info.fields[0].id)
        let box = try Box.derive("multiple-test-only")
        var saved = try box.open(box.seal([a, b]))
        let catalog = Catalog(saved)
        XCTAssertEqual(catalog.results(a.name, filter: "people").count, 2)
        XCTAssertEqual(catalog.results("同事", filter: "people"), [b])
        saved[0].info.fields[0].value = "changed"
        XCTAssertEqual(saved[1], b)
        saved.removeFirst()
        XCTAssertEqual(try box.open(box.seal(saved)), [b])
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

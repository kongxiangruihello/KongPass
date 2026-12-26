import XCTest
import VaultCore

final class BatchTests: XCTestCase {
    func testOnlySelectionChanges() throws {
        var a = Item(kind:.login)
        a.password = "sample"
        a.info.tags = ["School"]
        let b = Item(kind:.memo)
        var list = try BulkEdit.tag("school，科研",remove:false).apply([a,b],ids:[a.id])
        XCTAssertEqual(list[0].info.tags,["School","科研"])
        list = try BulkEdit.tag("SCHOOL",remove:true).apply(list,ids:[a.id])
        XCTAssertEqual(list[0].info.tags,["科研"])
        list = try BulkEdit.category(" 教学 ").apply(list,ids:[a.id])
        list = try BulkEdit.favorite(true).apply(list,ids:[a.id])
        XCTAssertTrue(list[0].star)
        XCTAssertEqual(list[0].password,a.password)
        XCTAssertEqual(list[0].category,"教学")
        XCTAssertEqual(list[1],b)
        XCTAssertThrowsError(try BulkEdit.category(" ").apply(list,ids:[b.id]))
        XCTAssertThrowsError(try BulkEdit.favorite(false).apply(list,ids:[UUID()]))
    }
    func testSearchAndOrder() {
        var a = Item(), b = Item()
        a.name = "Alpha"; a.login = "Teacher"; a.site = "example.org"; a.info.tags = ["教学"]
        a.info.otherSites = ["https://portal.example.org"]; a.star = true
        a.info.seed = "seed-example"; a.password = "not-in-query"
        b.name = "Bravo"; b.login = "Andy"
        let c = Catalog([b,a])
        XCTAssertEqual(c.results("user:TEACH tag:教学 site:portal is:star has:otp Alpha"),[a])
        XCTAssertTrue(c.results("user:teacher has:file").isEmpty)
        XCTAssertTrue(c.results("not-in-query").isEmpty)
        XCTAssertTrue(c.results("seed-example").isEmpty)
        XCTAssertEqual(AccountOrder.user.sorted([a,b],favorites:false),[b,a])
        XCTAssertEqual(AccountOrder.descending.sorted([a,b],favorites:true),[a,b])
    }
    func testCSVVariants() throws {
        let csv = """
        folder,favorite,type,name,notes,login_uri,login_username,login_password,login_totp
        School,1,login,Alpha,Notes,"https://example.org,https://second.example.org",teacher,pass-one,
        School,0,login,Beta,,https://example.org,teacher,pass-two,
        School,0,login,Beta,,https://example.org,teacher,pass-two,
        School,0,note,Other,,,,,
        """
        let plan = try Migration(csv:Data(csv.utf8),existing:[])
        XCTAssertEqual(plan.added.count,1)
        XCTAssertEqual(plan.alternatives.count,1)
        XCTAssertEqual(plan.skipped,1)
        XCTAssertEqual(plan.invalid,1)
        XCTAssertTrue(plan.added[0].star)
        XCTAssertEqual(plan.added[0].info.tags,["School"])
        XCTAssertTrue(plan.added[0].note.contains("second.example.org"))
        XCTAssertNil(plan.added[0].info.otherSites)
        XCTAssertEqual(plan.alternatives[0].password,"pass-two")
    }
    func testDestinationVerificationAndStaleWrite() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let a = try VaultSlot.create("A",in:root)
        let b = try VaultSlot.create("B",in:root)
        let pass = "sample-destination", key = try Box.derive(pass)
        var item = Item(kind:.login)
        item.info.files = [try Attachment(name:"test.txt",bytes:Data("attachment".utf8))]
        item.password = "test-only"
        let source = try Box.derive("other-sample-source").seal([item])
        try Disk.commit(source,to:a.file,replacing:nil)
        let data = try key.seal([item])
        try Disk.commit(data,to:b.file,replacing:nil)
        XCTAssertThrowsError(try TransferPlan(from:a,to:a,password:pass,items:[item]))
        XCTAssertThrowsError(try TransferPlan(from:a,to:b,password:"incorrect",items:[item]))
        XCTAssertEqual(try Disk.read(b.file),data)
        let plan = try TransferPlan(from:a,to:b,password:pass,items:[item])
        try plan.commit()
        let result = try key.open(Disk.read(b.file))
        XCTAssertEqual(result.count,2)
        XCTAssertNotEqual(result[0].id,result[1].id)
        XCTAssertEqual(result[1].info.files,item.info.files)
        XCTAssertEqual(result[1].password,item.password)
        XCTAssertNotNil(result[1].info.addedAt)
        XCTAssertNil(result[1].info.modifiedAt)
        XCTAssertThrowsError(try plan.commit())
        XCTAssertEqual(try Disk.read(a.file),source)
        let archive = Recovery(root:b.folder,box:key)
        XCTAssertEqual(try archive.read(XCTUnwrap(archive.list(.history).first)).0,[item])
    }
}

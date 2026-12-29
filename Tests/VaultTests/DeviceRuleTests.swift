import XCTest
@testable import VaultCore

final class DeviceRuleTests:XCTestCase {
    func testMasterIntervals() {
        let now = Date(timeIntervalSince1970:100)
        XCTAssertTrue(DeviceRule().allows())
        XCTAssertFalse(DeviceRule(days:-1,verified:now).allows(at:now))
        XCTAssertFalse(DeviceRule(days:7).allows())
        for days in [1,7,14,30] {
            let rule = DeviceRule(days:days,verified:now)
            XCTAssertFalse(rule.allows(at:now.addingTimeInterval(-1)))
            XCTAssertTrue(rule.allows(at:now.addingTimeInterval(Double(days)*86400-1)))
            XCTAssertFalse(rule.allows(at:now.addingTimeInterval(Double(days)*86400)))
        }
    }
    func testLocalPolicy() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:dir) }
        let salt = Data(repeating:1,count:16)
        XCTAssertNotEqual(Finger.file(salt,in:dir),Finger.file(salt,in:dir,mac:true))
        try DeviceRule(days:7).save(salt,in:dir)
        XCTAssertFalse(DeviceRule.read(salt,in:dir).allows())
        XCTAssertTrue(DeviceRule.read(Data(repeating:2,count:16),in:dir).allows())
        DeviceRule.recordMaster(salt,in:dir)
        XCTAssertTrue(DeviceRule.read(salt,in:dir).allows())
        let file = try XCTUnwrap(FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil).first)
        try Data([1]).write(to:file)
        XCTAssertFalse(DeviceRule.read(salt,in:dir).allows())
    }
    func testExtendedIdle() {
        for n in [30,60] {
            XCTAssertFalse(Privacy.expired(last:0,now:Double(n*60-1),minutes:n))
            XCTAssertTrue(Privacy.expired(last:0,now:Double(n*60),minutes:n))
        }
        XCTAssertEqual(Privacy.timeout(61),5)
    }
}

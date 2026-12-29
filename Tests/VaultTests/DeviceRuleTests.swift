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
    func testChangingIntervalUsesLatestRealVerification() {
        let now = Date(timeIntervalSince1970:1000000)
        let last = now.addingTimeInterval(-3600)
        let old = DeviceRule(days:0,verified:now.addingTimeInterval(-90000))
        let rule = old.changing(to:1,lastMaster:last,now:now)
        XCTAssertEqual(rule.deadline,last.addingTimeInterval(86400))
        XCTAssertTrue(rule.allows(at:now))
        XCTAssertEqual(rule.changing(to:7,lastMaster:old.verified,now:now).verified,last)
        XCTAssertFalse(DeviceRule().changing(to:1,lastMaster:nil,now:now).allows(at:now))
        XCTAssertNil(rule.changing(to:-1,lastMaster:last,now:now).deadline)
    }
    func testRotationPreservesLocalInterval() throws {
        let now = Date()
        for n in DeviceRule.choices {
            let next = DeviceRule(days:n).afterPasswordChange(at:now)
            XCTAssertEqual(next.days,n)
            XCTAssertEqual(next.allows(at:now),n != -1)
        }
    }
    func testHelperAndApplicationUseSameRule() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:dir) }
        let salt = Data(repeating:4,count:16)
        _ = try DeviceRule.set(7,salt:salt,in:dir,lastMaster:nil)
        XCTAssertFalse(DeviceRule.read(salt,in:dir).allows())
        DeviceRule.recordMaster(salt,in:dir)
        XCTAssertTrue(DeviceRule.read(salt,in:dir).allows())
        _ = try DeviceRule.set(-1,salt:salt,in:dir,lastMaster:nil)
        DeviceRule.recordMaster(salt,in:dir)
        XCTAssertFalse(DeviceRule.read(salt,in:dir).allows())
        XCTAssertThrowsError(try DeviceRule.set(65,salt:salt,in:dir,lastMaster:nil))
        XCTAssertEqual(DeviceRule.read(salt,in:dir).days,-1)
    }
    func testIdleMenuAndLegacyChoice() {
        XCTAssertEqual(Privacy.minutes.map(Privacy.idleLabel),["1 分钟","2 分钟","5 分钟","10 分钟","15 分钟","30 分钟","1 小时","4 小时","8 小时","从不"])
        XCTAssertEqual(Privacy.options(current:3),[1,2,3,5,10,15,30,60,240,480,Privacy.never])
        XCTAssertEqual(Privacy.options(current:2),Privacy.minutes)
        XCTAssertEqual(Privacy.idleLabel(0),"5 分钟")
        XCTAssertEqual(Privacy.timeout(-2),5)
    }
    func testNoIdleLockAndDefaultFallback() {
        XCTAssertFalse(Privacy.expired(last:0,now:86400*365,minutes:Privacy.never))
        XCTAssertTrue(Privacy.expired(last:10,now:9,minutes:Privacy.never))
        XCTAssertTrue(Privacy.expired(last:0,now:300,minutes:0))
        XCTAssertFalse(Privacy.expired(last:0,now:299,minutes:0))
    }
    func testExtendedIdle() {
        for n in [1,2,3,5,10,15,30,60,240,480] {
            XCTAssertFalse(Privacy.expired(last:0,now:Double(n*60-1),minutes:n))
            XCTAssertTrue(Privacy.expired(last:0,now:Double(n*60),minutes:n))
        }
        XCTAssertEqual(Privacy.timeout(61),5)
    }
}

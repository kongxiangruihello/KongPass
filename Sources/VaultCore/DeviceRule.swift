import Foundation

/// Per-vault, local only. A device unlock never advances the master-password clock.
public struct DeviceRule: Codable {
    public static let choices = [0, 1, 7, 14, 30, -1]
    public var days:Int
    public var verified:Date?
    public init(days:Int = 0, verified:Date? = nil) {
        self.days = days
        self.verified = verified
    }
    public func allows(at now:Date = Date()) -> Bool {
        if days == 0 { return true }
        guard Self.choices.contains(days), days > 0, let verified else { return false }
        let age = now.timeIntervalSince(verified)
        return age >= 0 && age < Double(days)*86400
    }
    private static func url(_ salt:Data,_ folder:URL) -> URL {
        Finger.file(salt,in:folder).deletingPathExtension().appendingPathExtension("policy")
    }
    public static func read(_ salt:Data,in folder:URL) -> Self {
        let path = url(salt,folder)
        guard FileManager.default.fileExists(atPath:path.path) else { return Self() }
        guard let data = try? Attachment.boundedRead(path,limit:4096),
              let rule = try? JSONDecoder().decode(Self.self,from:data),
              choices.contains(rule.days) else { return Self(days:-1) }
        return rule
    }
    public func save(_ salt:Data,in folder:URL) throws {
        guard Self.choices.contains(days) else { throw Failure.invalid }
        try JSONEncoder().encode(self).write(to:Self.url(salt,folder),options:.atomic)
    }
    public static func recordMaster(_ salt:Data,in folder:URL) {
        var rule = read(salt,in:folder)
        guard rule.days > 0 else { return }
        rule.verified = Date()
        try? rule.save(salt,in:folder)
    }
}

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
    public var deadline:Date? {
        guard days > 0, Self.choices.contains(days) else { return nil }
        return verified?.addingTimeInterval(Double(days)*86400)
    }
    public func changing(to interval:Int, lastMaster:Date?, now:Date = Date()) -> Self {
        let recent = [verified,lastMaster].compactMap { $0 }.filter { $0 <= now }.max()
        return Self(days:interval,verified:recent)
    }
    public func afterPasswordChange(at now:Date = Date()) -> Self {
        Self(days:days,verified:now)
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
    // Serialize the app and native helper so a verification cannot restore an old interval.
    private static func update(_ salt:Data,in folder:URL,edit:@escaping (Self)->Self?) throws -> Self {
        let path = url(salt,folder)
        var error:NSError?
        var output:Result<Self,Error> = .failure(Failure.invalid)
        NSFileCoordinator(filePresenter:nil).coordinate(writingItemAt:path,options:[],error:&error) { _ in
            output = Result {
                let rule = read(salt,in:folder)
                guard let next = edit(rule) else { return rule }
                try next.save(salt,in:folder)
                return next
            }
        }
        if let error { throw error }
        return try output.get()
    }
    public static func set(_ days:Int, salt:Data, in folder:URL, lastMaster:Date?) throws -> Self {
        try update(salt,in:folder) { $0.changing(to:days,lastMaster:lastMaster) }
    }
    public static func recordMaster(_ salt:Data,in folder:URL) {
        _ = try? update(salt,in:folder) { rule in
            guard rule.days > 0 else { return nil }
            return Self(days:rule.days,verified:Date())
        }
    }
}

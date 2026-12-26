import Foundation

public struct WebAction: Identifiable {
    public enum TaskKind: String { case register, update, otp, matches, prepare, change }
    public let id = UUID()
    public let site: Site
    public let kind: TaskKind
    public let expires: Date
    public func valid(at date: Date = Date()) -> Bool {
        let remaining = expires.timeIntervalSince(date)
        return remaining > 0 && remaining <= 120
    }
    public init?(origin:String, action:String) {
        guard let target = Site(origin), target.origin == origin, let task = TaskKind(rawValue:action) else { return nil }
        expires = Date().addingTimeInterval(120)
        site = target
        kind = task
    }
    // Only the short-lived request ID travels in the URL. No login data in either channel.
    public func stage(in folder: URL = VaultSlot.root) throws -> URL {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        Self.removeExpired(in:folder)
        let link = URL(string:"kongpass://browser/" + id.uuidString)!
        let file = folder.appendingPathComponent("Web-" + id.uuidString + ".json")
        let bytes = try JSONEncoder().encode(["origin":site.origin,"action":kind.rawValue])
        try Disk.checkedCopy(bytes,to:file)
        return link
    }
    public static func removeExpired(in folder: URL = VaultSlot.root, now: Date = Date()) {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath:folder.path) else { return }
        for name in names where name.hasPrefix("Web-") && name.hasSuffix(".json") {
            guard let id = UUID(uuidString:String(name.dropFirst(4).dropLast(5))),
                  name == "Web-" + id.uuidString + ".json" else { continue }
            let file = folder.appendingPathComponent(name)
            guard let attrs = try? file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.creationDateKey]),
                  attrs.isRegularFile == true, attrs.isSymbolicLink != true, let created = attrs.creationDate,
                  now.timeIntervalSince(created) > 60,
                  let data = try? Attachment.boundedRead(file,limit:4096),
                  let fields = try? JSONDecoder().decode([String:String].self,from:data),
                  fields.count == 2, WebAction(origin:fields["origin"] ?? "",action:fields["action"] ?? "") != nil else { continue }
            try? fm.removeItem(at:file)
        }
    }
    public static func consume(_ url: URL, in folder: URL = VaultSlot.root) throws -> WebAction {
        guard let key = UUID(uuidString:url.lastPathComponent),
              url.absoluteString == "kongpass://browser/" + key.uuidString else { throw Failure.invalid }
        let file = folder.appendingPathComponent("Web-" + key.uuidString + ".json")
        let data = try Attachment.boundedRead(file,limit:4096)
        let created = try file.resourceValues(forKeys:[.creationDateKey]).creationDate
        try FileManager.default.removeItem(at:file)
        let obj = try JSONDecoder().decode([String:String].self,from:data)
        guard let created, (0...60).contains(Date().timeIntervalSince(created)),
              let task = WebAction(origin:obj["origin"] ?? "",action:obj["action"] ?? "") else { throw Failure.invalid }
        return task
    }
}

extension Site {
    public static func additional(_ text: String, primary: String) throws -> [String] {
        var result = [String]()
        for line in text.split(whereSeparator:{ $0.isNewline }) {
            let raw = line.trimmingCharacters(in:.whitespaces)
            if raw.isEmpty { continue }
            guard let site = Site(raw,saved:true), let main = Site(primary,saved:true) else { throw Failure.invalid }
            if site != main && !result.contains(site.origin) { result.append(site.origin) }
        }
        guard result.count <= 12 else { throw Failure.invalid }
        return result
    }
}

// The app and Native Messaging helper run as separate processes.
public enum Projection {
    private static func marker(_ root:URL) -> URL { root.appendingPathComponent("Projection.lock") }
    public static func active(in root:URL = VaultSlot.root) -> Bool {
        FileManager.default.fileExists(atPath:marker(root).path)
    }
    public static func set(_ enabled:Bool,in root:URL = VaultSlot.root) throws {
        let fm = FileManager.default
        if enabled {
            try fm.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            if !active(in:root) { try Data([1]).write(to:marker(root),options:.withoutOverwriting) }
        } else if active(in:root) {
            let attrs = try marker(root).resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])
            guard attrs.isRegularFile == true, attrs.isSymbolicLink != true else { throw Failure.invalid }
            try fm.removeItem(at:marker(root))
        }
    }
}

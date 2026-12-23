import Foundation

public struct WebAction: Identifiable {
    public enum TaskKind: String { case register, update, otp }
    public let id = UUID()
    public let site: Site
    public let kind: TaskKind
    public let expires = Date().addingTimeInterval(120)
    public init?(origin:String, action:String) {
        guard let target = Site(origin), target.origin == origin, let task = TaskKind(rawValue:action) else { return nil }
        site = target
        kind = task
    }
    // Only the short-lived request ID travels in the URL. No login data in either channel.
    public func stage(in folder: URL = VaultSlot.root) throws -> URL {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let link = URL(string:"kongpass://browser/" + id.uuidString)!
        let file = folder.appendingPathComponent("Web-" + id.uuidString + ".json")
        let bytes = try JSONEncoder().encode(["origin":site.origin,"action":kind.rawValue])
        try Disk.checkedCopy(bytes,to:file)
        return link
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

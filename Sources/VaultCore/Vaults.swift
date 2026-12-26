import Foundation

public struct VaultSlot: Identifiable, Hashable {
    public static let root = URL.applicationSupportDirectory.appendingPathComponent("KongPass",isDirectory:true)
    public let id: String
    public let name: String
    public let folder: URL
    public var file: URL { folder.appendingPathComponent("vault.kongpass") }
    public var exists: Bool { FileManager.default.fileExists(atPath:file.path) }
    public func syncKey(_ salt: Data) -> String {
        "folderSync." + (id == "personal" ? "" : id + ".") + salt.base64EncodedString()
    }
    public static func personal(in root: URL = VaultSlot.root) -> VaultSlot {
        VaultSlot(id:"personal",name:"个人保险箱",folder:root)
    }
    private static func directory(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey]) else { return false }
        return values.isDirectory == true && values.isSymbolicLink != true
    }
    public static func list(in root: URL = VaultSlot.root) -> [VaultSlot] {
        let main = personal(in:root)
        let parent = root.appendingPathComponent("Vaults",isDirectory:true)
        guard directory(parent), let names = try? FileManager.default.contentsOfDirectory(atPath:parent.path) else { return [main] }
        var slots = [VaultSlot]()
        for id in names where UUID(uuidString:id)?.uuidString == id {
            let dir = parent.appendingPathComponent(id,isDirectory:true)
            guard directory(dir) else { continue }
            let label = try? Attachment.boundedRead(dir.appendingPathComponent("label"),limit:256)
            let name = label.flatMap { String(data:$0,encoding:.utf8) } ?? String(id.prefix(8))
            slots.append(VaultSlot(id:id,name:name,folder:dir))
        }
        return [main] + slots.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    public static func create(_ title: String, in root: URL = VaultSlot.root) throws -> VaultSlot {
        let name = title.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 32, name.utf8.count <= 256,
              name.rangeOfCharacter(from:.controlCharacters) == nil,
              !list(in:root).contains(where:{ $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) else { throw Failure.invalid }
        let parent = root.appendingPathComponent("Vaults",isDirectory:true)
        let fm = FileManager.default
        try fm.createDirectory(at:parent,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        guard directory(parent) else { throw Failure.invalid }
        let id = UUID().uuidString
        let dir = parent.appendingPathComponent(id,isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        try Disk.checkedCopy(Data(name.utf8),to:dir.appendingPathComponent("label"))
        return VaultSlot(id:id,name:name,folder:dir)
    }
}

public struct PasswordChange {
    private let original: Data
    public let newBox: Box
    private let replacement: Data
    public init(snapshot: Data, current: String, next: String) throws {
        guard next.count >= 12, next != current else { throw Failure.invalid }
        let old = try Box.derive(current,salt:Box.getSalt(snapshot))
        let items = try old.open(snapshot)
        let fresh = try Box.derive(next)
        newBox = fresh
        let data = try fresh.seal(items)
        guard try fresh.open(data) == items else { throw Failure.invalid }
        original = snapshot
        replacement = data
    }
    @discardableResult public func commit(to path: URL) throws -> URL {
        guard try Disk.read(path) == original else { throw Failure.changed }
        let backup = path.deletingLastPathComponent().appendingPathComponent("BeforePassword-" + UUID().uuidString + ".kongpass")
        try Disk.checkedCopy(original,to:backup)
        try Disk.commit(replacement,to:path,replacing:original)
        return backup
    }
}

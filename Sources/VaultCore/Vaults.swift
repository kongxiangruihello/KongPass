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
        let label = try? Attachment.boundedRead(root.appendingPathComponent("PersonalLabel"),limit:256)
        let name = label.flatMap { String(data:$0,encoding:.utf8) } ?? "个人保险箱"
        return VaultSlot(id:"personal",name:name,folder:root)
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
    private var pinFile:URL { folder.appendingPathComponent("VaultPinned") }
    private var archiveFile:URL { folder.appendingPathComponent("VaultArchived") }
    public var archived:Bool { id != "personal" && FileManager.default.fileExists(atPath:archiveFile.path) }
    public var pinned:Bool { FileManager.default.fileExists(atPath:pinFile.path) }
    public static func available(in root:URL = VaultSlot.root) -> [VaultSlot] {
        let all = list(in:root).filter { !$0.archived }
        return all.filter { $0.pinned } + all.filter { !$0.pinned }
    }
    private func checked(_ root:URL) throws {
        guard Self.directory(folder), Self.list(in:root).contains(self) else { throw Failure.changed }
    }
    public func rename(_ title:String,in root:URL = VaultSlot.root) throws -> VaultSlot {
        try checked(root)
        let text = title.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 32, text.utf8.count <= 256,
              text.rangeOfCharacter(from:.controlCharacters) == nil,
              !Self.list(in:root).contains(where:{ $0.id != id && $0.name.localizedCaseInsensitiveCompare(text) == .orderedSame })
        else { throw Failure.invalid }
        let file = folder.appendingPathComponent(id == "personal" ? "PersonalLabel" : "label")
        try Data(text.utf8).write(to:file,options:.atomic)
        guard let updated = Self.list(in:root).first(where:{ $0.id == id }), updated.name == text else { throw Failure.changed }
        return updated
    }
    public func setArchived(_ value:Bool,in root:URL = VaultSlot.root) throws {
        try checked(root)
        guard id != "personal" else { throw Failure.invalid }
        if value != archived { try setMarker(archiveFile,value) }
    }
    public func setPinned(_ value:Bool,in root:URL = VaultSlot.root) throws {
        try checked(root)
        if value != pinned { try setMarker(pinFile,value) }
    }
    private func setMarker(_ file:URL,_ value:Bool) throws {
        if value { try Data([1]).write(to:file,options:.withoutOverwriting) }
        else { try FileManager.default.removeItem(at:file) }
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

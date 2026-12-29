import Foundation
import CryptoKit
import Darwin

public struct Recovery {
    public enum Area: String { case trash = "Trash", history = "History", automatic = "Automatic", pinned = "Pinned" }
    public struct Entry: Identifiable {
        public let id: URL
        public let date: Date
        public let area: Area
        public let bytes: Int
    }
    private let root: URL
    private let box: Box
    private let fm = FileManager.default
    public init(root: URL, box: Box) { self.root = root; self.box = box }
    private func directory(_ area: Area) throws -> URL {
        let name = area.rawValue + "-" + box.salt.map { String(format:"%02x",$0) }.joined()
        let dir = root.appendingPathComponent(name,isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let v = try dir.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard v.isDirectory == true, v.isSymbolicLink != true else { throw Failure.invalid }
        return dir
    }
    private func inspect(_ url: URL, _ area: Area) throws -> Entry {
        let v = try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.creationDateKey,.fileSizeKey])
        guard v.isRegularFile == true, v.isSymbolicLink != true, let date = v.creationDate, let size = v.fileSize else { throw Failure.invalid }
        return Entry(id:url,date:date,area:area,bytes:size)
    }
    public func list(_ area: Area) throws -> [Entry] {
        let folder = try directory(area)
        let names = try fm.contentsOfDirectory(atPath:folder.path)
        return names.compactMap { name -> Entry? in
            let url = folder.appendingPathComponent(name,isDirectory:false)
            guard url.pathExtension == "kongpass",
                  UUID(uuidString:url.deletingPathExtension().lastPathComponent) != nil else { return nil }
            return try? inspect(url,area)
        }.sorted { $0.date > $1.date }
    }
    private func put(_ data: Data, _ area: Area) throws -> Entry {
        let url = try directory(area).appendingPathComponent(UUID().uuidString + ".kongpass",isDirectory:false)
        try Disk.checkedCopy(data,to:url)
        return try inspect(url,area)
    }
    func writeAutomatic(_ data:Data) throws -> Entry {
        try put(data,.automatic)
    }
    func expire(_ entry:Entry,matching digest:Data) throws {
        guard entry.area == .automatic else { throw Failure.invalid }
        let path = try validate(entry)
        guard Data(SHA256.hash(data:try Disk.read(path))) == digest,
              unlink(path.path) == 0 else { throw Failure.changed }
    }
    public func checkpoint(_ snapshot: Data) throws -> Entry {
        guard try Box.getSalt(snapshot) == box.salt else { throw Failure.invalid }
        return try put(snapshot,.history)
    }
    public func discard(_ item: Item) throws -> Entry {
        try put(box.seal([item]),.trash)
    }
    private func validate(_ entry: Entry) throws -> URL {
        let path = try directory(entry.area).appendingPathComponent(entry.id.lastPathComponent,isDirectory:false)
        guard path.path == entry.id.path else { throw Failure.invalid }
        return try inspect(path,entry.area).id
    }
    public func read(_ entry: Entry, matching digest: Data? = nil) throws -> ([Item],Data) {
        let data = try Disk.read(validate(entry))
        let actual = Data(SHA256.hash(data:data))
        guard digest == nil || digest == actual else { throw Failure.changed }
        let records = try Health.verifiedItems(data,box:box)
        guard entry.area != .trash || records.count == 1 else { throw Failure.invalid }
        return (records,actual)
    }
    public func purge(_ entry: Entry, matching digest: Data) throws {
        guard entry.area == .trash else { throw Failure.invalid }
        _ = try read(entry,matching:digest)
        guard unlink(entry.id.path) == 0 else { throw Failure.changed }
    }
    /// Keep a verified, independent encrypted copy outside rolling history.
    public func preserve(_ entry:Entry, matching digest:Data) throws -> Entry {
        guard entry.area == .history else { throw Failure.invalid }
        let data = try Disk.read(validate(entry))
        guard Data(SHA256.hash(data:data)) == digest else { throw Failure.changed }
        _ = try Health.verifiedItems(data,box:box)
        let copy = try put(data,.pinned)
        _ = try read(copy,matching:digest)
        return copy
    }

    public func removePreserved(_ entry:Entry, matching digest:Data) throws {
        guard entry.area == .pinned, !PendingSave.pending(root) else { throw Failure.invalid }
        _ = try read(entry,matching:digest)
        try expirePreserved(entry,digest:digest)
    }

    private func expirePreserved(_ entry:Entry,digest:Data) throws {
        let path = try validate(entry)
        guard Data(SHA256.hash(data:try Disk.read(path))) == digest,
              unlink(path.path) == 0 else { throw Failure.changed }
    }

    public func trim(keeping latest: Entry) throws {
        guard latest.area == .history else { throw Failure.invalid }
        _ = try validate(latest)
        for old in try list(.history).filter({ $0.id != latest.id }).dropFirst(9) {
            let path = try validate(old)
            guard unlink(path.path) == 0 else { throw Failure.changed }
        }
    }
    public static func insert(_ item: Item, into current: [Item]) -> [Item] {
        var copy = item
        if current.contains(where:{ $0.id == copy.id }) {
            copy.id = UUID()
            copy.name += "（恢复副本）"
        }
        return current + [copy]
    }
}

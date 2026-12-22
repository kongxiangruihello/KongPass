import Foundation
import CryptoKit

public enum Decision: String, CaseIterable {
    case local = "本机", remote = "另一台", both = "两版都留"
}
public struct Difference: Identifiable {
    public let id: UUID
    public let local: Item?
    public let remote: Item?
    public let conflict: Bool
    public let suggestion: Decision
    public var summary: String {
        if conflict { return "两版不同，请选择" }
        if suggestion == .local { return local == nil ? "本机已删除，传递删除" : remote == nil ? "发出新增" : "发出修改" }
        return remote == nil ? "从本机移除" : local == nil ? "本机新增" : "本机更新"
    }
}
public struct Merge {
    public let differences: [Difference]
    private let common: [Item]
    public init(local:[Item], remote:[Item], baseline:[Item]?) {
        var prior = [UUID:Item](), left = [UUID:Item](), right = [UUID:Item]()
        for i in baseline ?? [] { prior[i.id] = i }
        for i in local { left[i.id] = i }
        for i in remote { right[i.id] = i }
        var same = [Item](), changes = [Difference]()
        for id in local.map(\.id) + remote.filter({ left[$0.id] == nil }).map(\.id) {
            let l = left[id], r = right[id], b = prior[id]
            if Self.equal(l,r) {
                if let l { same.append(l) }
                continue
            }
            let localChanged = !Self.equal(l,b)
            let remoteChanged = !Self.equal(r,b)
            changes.append(Difference(id:id,local:l,remote:r,conflict:localChanged && remoteChanged,
                                      suggestion:localChanged ? .local : .remote))
        }
        common = same
        differences = changes
    }
    // Passwords can differ even when Swift considers their Unicode text equivalent.
    static func equal(_ a:Item?,_ b:Item?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        guard a == b, a.password.utf8.elementsEqual(b.password.utf8) else { return false }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys,.withoutEscapingSlashes]
        guard let x = try? encoder.encode(a), let y = try? encoder.encode(b) else { return false }
        return x == y
    }
    public func resolve(_ choices:[UUID:Decision]) throws -> [Item] {
        var result = common
        for diff in differences {
            if diff.conflict && choices[diff.id] == nil { throw Failure.invalid }
            switch choices[diff.id] ?? diff.suggestion {
            case .local: if let item = diff.local { result.append(item) }
            case .remote: if let item = diff.remote { result.append(item) }
            case .both:
                guard var copy = diff.local, let other = diff.remote else { throw Failure.invalid }
                copy.id = UUID()
                copy.name += "（本机副本）"
                result.append(other)
                result.append(copy)
            }
        }
        return result
    }
}

public enum SyncIssue: Error, LocalizedError {
    case unavailable, foreign, changed, missing, extra, storage, partial
    public var errorDescription: String? {
        switch self {
        case .unavailable: return "请使用专用文件夹，并确保文件已下载到本机、没有冲突副本且允许读写。"
        case .foreign: return "无法验证文件。两台 Mac 须从同一个加密保险箱开始，仅使用相同主密码并不够。"
        case .changed: return "预览后文件发生了变化。请等待云盘同步结束，再重新预览。"
        case .missing: return "上次的同步文件缺失或被替换。请先核对文件夹及云盘状态，未按删除处理。"
        case .extra: return "发现多余的设备或冲突文件。请检查专用文件夹，不会覆盖其中的文件。"
        case .storage: return "请检查存储空间与权限。附件总量不能超过 32 MiB。"
        case .partial: return "未能完成全部写入。请锁定后重新打开，核对本机及同步文件。原库保留在 BeforeSync 加密副本中。"
        }
    }
}

public struct FolderSession {
    public let folder: URL
    public let device: UUID
    public let peer: UUID?
    public let merge: Merge
    public let initial: Bool
    private let captured: [UUID:Data]
    private let state: URL
    private let source: Data
    private static func path(_ folder:URL,_ id:UUID) -> URL {
        folder.appendingPathComponent("KongPass-" + id.uuidString + ".kongpass")
    }
    private static func files(_ folder:URL) throws -> [UUID:Data] {
        let fm = FileManager.default
        let entries = try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)
        var table = [UUID:Data]()
        for url in entries {
            let name = url.lastPathComponent
            if name == ".DS_Store" || name == ".localized" { continue }
            guard let id = UUID(uuidString:String(url.deletingPathExtension().lastPathComponent.dropFirst(9))),
                  path(folder,id).lastPathComponent == name, table.count < 2 else { throw SyncIssue.extra }
            let attributes = try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.ubiquitousItemHasUnresolvedConflictsKey,.ubiquitousItemDownloadingStatusKey])
            guard attributes.isRegularFile == true, attributes.isSymbolicLink != true,
                  attributes.ubiquitousItemHasUnresolvedConflicts != true,
                  attributes.ubiquitousItemDownloadingStatus != .notDownloaded else { throw SyncIssue.unavailable }
            table[id] = try Disk.read(url)
        }
        return table
    }
    public init(folder:URL,device:UUID,expectedPeer:UUID?,connected:Bool,
                local:URL,source:Data,box:Box,items:[Item],expectedDigest:Data? = nil) throws {
        self.folder = folder
        self.device = device
        self.source = source
        let directory = local.deletingLastPathComponent()
        let dest = folder.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        guard !dest.hasPrefix(directory.resolvingSymlinksInPath().standardizedFileURL.path + "/") else { throw SyncIssue.unavailable }
        let table = try Self.files(folder)
        captured = table
        initial = table.isEmpty
        let others = table.keys.filter { $0 != device }
        guard others.count <= 1 else { throw SyncIssue.extra }
        peer = others.first
        guard !connected || table[device] != nil,
              expectedPeer == nil || expectedPeer == peer else { throw SyncIssue.missing }
        if let expectedDigest {
            guard let mine = table[device], Data(SHA256.hash(data:mine)) == expectedDigest else { throw SyncIssue.missing }
        }
        let cache = directory.appendingPathComponent("Sync-" + device.uuidString + ".kongpass")
        state = cache
        var remote = [Item](), baseline: [Item]?
        do {
            if let mine = table[device] { _ = try box.open(mine) }
            if let peer, let file = table[peer] { remote = try box.open(file) }
            if expectedPeer != nil {
                guard FileManager.default.fileExists(atPath:cache.path) else { throw SyncIssue.missing }
                baseline = try box.open(Disk.read(cache))
            }
        } catch let e as SyncIssue { throw e }
          catch { throw SyncIssue.foreign }
        merge = Merge(local:items,remote:remote,baseline:baseline)
    }
    public func commit(box:Box,local:URL,choices:[UUID:Decision]) throws -> (Data,[Item]) {
        let items = try merge.resolve(choices)
        let result = try box.seal(items)
        guard try Disk.read(local) == source else { throw SyncIssue.changed }
        let directory = local.deletingLastPathComponent()
        let backup = directory.appendingPathComponent("BeforeSync-" + UUID().uuidString + ".kongpass")
        let coordinator = NSFileCoordinator(filePresenter:nil)
        var error: NSError?
        var problem: Error?
        var completed = false
        coordinator.coordinate(writingItemAt:folder,options:[],error:&error) { dest in
            do {
                guard try Self.files(dest) == captured, try Disk.read(local) == source else { throw SyncIssue.changed }
                try Disk.checkedCopy(source,to:backup)
                let output = Self.path(dest,device)
                do {
                    try Disk.commit(result,to:output,replacing:captured[device])
                    guard try Disk.read(output) == result else { throw SyncIssue.storage }
                    try Disk.commit(result,to:local,replacing:source)
                    if let peer, let prior = captured[peer] {
                        try prior.write(to:state,options:.atomic)
                        guard try Disk.read(state) == prior else { throw SyncIssue.storage }
                    }
                    completed = true
                } catch { throw SyncIssue.partial }
            } catch { problem = error }
        }
        if let problem { throw problem }
        guard completed, error == nil else { throw SyncIssue.unavailable }
        return (result,items)
    }
}

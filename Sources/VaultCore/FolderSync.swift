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
    public var removesItem:Bool {
        !conflict && (suggestion == .local ? local == nil : remote == nil)
    }
    public var addsItem:Bool {
        !conflict && !removesItem && (local == nil || remote == nil)
    }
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
    public static func equal(_ a:Item?,_ b:Item?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        // Equatable checks structure, counts and raw attachment bytes. Swift
        // String equality normalizes Unicode, so also check every free text field.
        guard a == b else { return false }
        func same(_ x:String,_ y:String) -> Bool { x.utf8.elementsEqual(y.utf8) }
        guard same(a.name,b.name), same(a.login,b.login), same(a.password,b.password),
              same(a.site,b.site), same(a.note,b.note), same(a.category,b.category) else { return false }
        guard let x = a.data, let y = b.data else { return true }
        return same(x.seed ?? "",y.seed ?? "")
            && same(x.billing?.amount ?? "",y.billing?.amount ?? "")
            && same(x.billing?.currency ?? "",y.billing?.currency ?? "")
            && x.tags.elementsEqual(y.tags,by:same)
            && (x.otherSites ?? []).elementsEqual(y.otherSites ?? [],by:same)
            && (x.mutedChecks ?? []).elementsEqual(y.mutedChecks ?? [],by:same)
            && x.fields.elementsEqual(y.fields) { same($0.label,$1.label) && same($0.value,$1.value) }
            && (x.history ?? []).elementsEqual(y.history ?? []) { same($0.password,$1.password) }
            && (x.files ?? []).elementsEqual(y.files ?? []) { same($0.name,$1.name) }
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
        case .partial: return "未能完成全部写入。请锁定后重新打开，核对本机及同步文件。请检查本机历史版本及已有的 BeforeSync 副本。"
        }
    }
}

public struct FolderSession {
    public let folder: URL
    public let device: UUID
    public let peer: UUID?
    public let merge: Merge
    public let initial: Bool
    public let recovering: Bool
    public let paired: Bool
    public let localChanged: Bool
    public let peerChanged: Bool
    public let localMatchesAttempt:Bool
    public let sharedMatchesAttempt:Bool
    private let ticket:URL
    private let ticketSnapshot:Data?
    private let transaction = UUID()

    public var reviewingRecovery:Bool { recovering && peer != nil }

    private static func marker(folder:URL,local:URL,salt:Data) -> URL {
        let path = folder.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        let suffix = SHA256.hash(data:Data(path.utf8) + salt).map { String(format:"%02x",$0) }.joined()
        return local.deletingLastPathComponent().appendingPathComponent("SyncPending-" + suffix + ".bin")
    }

    public static func interrupted(folder:URL,local:URL,salt:Data) -> Bool {
        FileManager.default.fileExists(atPath:marker(folder:folder,local:local,salt:salt).path)
    }

    private func verifyPreview() throws {
        if let ticketSnapshot {
            guard try Attachment.boundedRead(ticket,limit:4096) == ticketSnapshot else { throw SyncIssue.changed }
        } else if FileManager.default.fileExists(atPath:ticket.path) { throw SyncIssue.changed }
    }
    public var peerDigest:Data? {
        guard let peer, let data = captured[peer] else { return nil }
        return Data(SHA256.hash(data:data))
    }
    public var needsSync:Bool { recovering || localChanged || peerChanged }
    public func allowsQuick(protected:Set<UUID>,automatic:Bool) -> Bool {
        guard paired, !recovering else { return false }
        return merge.differences.allSatisfy { diff in
            !diff.conflict && !diff.removesItem && !protected.contains(diff.id) && (!automatic || diff.addsItem)
        }
    }
    public func finishJournal(box:Box) throws {
        let bytes = try Attachment.boundedRead(ticket,limit:4096)
        let path = folder.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        let clear = try AES.GCM.open(AES.GCM.SealedBox(combined:bytes),using:Self.key(box),
                                     authenticating:Data(path.utf8) + box.salt)
        let entry = try JSONDecoder().decode(Pending.self,from:clear)
        guard entry.transaction == transaction, entry.device == device,
              try Attachment.boundedRead(ticket,limit:4096) == bytes else { throw SyncIssue.changed }
        try FileManager.default.removeItem(at:ticket)
    }
    private struct Pending:Codable {
        let device:UUID
        let peer:UUID?
        let digest:Data
        let previous:Data?
        let transaction:UUID?
    }
    private static func key(_ box:Box) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial:box.key,salt:box.salt,info:Data("KongPass.sync.journal.v1".utf8),outputByteCount:32)
    }
    private let captured: [UUID:Data]
    private let state: URL
    private let source: Data
    public func matchesSnapshot(_ bytes:Data) -> Bool { source == bytes }
    private static func path(_ folder:URL,_ id:UUID) -> URL {
        folder.appendingPathComponent("KongPass-" + id.uuidString + ".kongpass")
    }
    private static func files(_ folder:URL) throws -> [UUID:Data] {
        let fm = FileManager.default
        let dir = try folder.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard dir.isDirectory == true, dir.isSymbolicLink != true else { throw SyncIssue.unavailable }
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
                  attributes.ubiquitousItemDownloadingStatus != .notDownloaded, attributes.ubiquitousItemDownloadingStatus != .downloaded else { throw SyncIssue.unavailable }
            table[id] = try Disk.read(url)
        }
        return table
    }
    // Compare ciphertext before opening either shared vault on a timer.
    public static func changed(folder:URL,device:UUID,peer:UUID?,source:Data,digest:Data,peerDigest:Data?) throws -> Bool {
        let table = try files(folder)
        guard let mine = table[device], Data(SHA256.hash(data:mine)) == digest else { throw SyncIssue.missing }
        if let peer {
            guard let other = table[peer] else { throw SyncIssue.missing }
            return mine != source || Data(SHA256.hash(data:other)) != peerDigest
        }
        return table.count > 1 || mine != source
    }
    public init(folder:URL,device:UUID,expectedPeer:UUID?,connected:Bool,
                local:URL,source:Data,box:Box,items:[Item],expectedDigest:Data? = nil,expectedPeerDigest:Data? = nil) throws {
        self.folder = folder
        self.source = source
        let directory = local.deletingLastPathComponent()
        guard !PendingSave.pending(directory) else { throw SyncIssue.changed }
        let dest = folder.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        guard !dest.hasPrefix(directory.resolvingSymlinksInPath().standardizedFileURL.path + "/") else { throw SyncIssue.unavailable }
        let table = try Self.files(folder)
        let binding = Data(dest.utf8) + box.salt
        let journal = Self.marker(folder:folder,local:local,salt:box.salt)
        ticket = journal
        var actual = device
        let pending = FileManager.default.fileExists(atPath:journal.path)
        if pending {
            let bytes = try Attachment.boundedRead(journal,limit:4096)
            let clear = try AES.GCM.open(AES.GCM.SealedBox(combined:bytes),using:Self.key(box),authenticating:binding)
            let entry = try JSONDecoder().decode(Pending.self,from:clear)
            guard !connected || entry.device == device else { throw SyncIssue.missing }
            if let required = entry.peer, table[required] == nil { throw SyncIssue.missing }
            let found = table[entry.device].map { Data(SHA256.hash(data:$0)) }
            guard found == entry.digest || found == entry.previous else { throw SyncIssue.changed }
            actual = entry.device
            ticketSnapshot = bytes
            localMatchesAttempt = Data(SHA256.hash(data:source)) == entry.digest
            sharedMatchesAttempt = found == entry.digest
        } else {
            ticketSnapshot = nil
            localMatchesAttempt = false
            sharedMatchesAttempt = false
        }
        let device = actual
        self.device = actual
        recovering = pending
        captured = table
        initial = table.isEmpty
        let others = table.keys.filter { $0 != device }
        guard others.count <= 1 else { throw SyncIssue.extra }
        peer = others.first
        guard !connected || table[device] != nil,
              expectedPeer == nil || expectedPeer == peer else { throw SyncIssue.missing }
        if let expectedDigest, !pending {
            guard let mine = table[device], Data(SHA256.hash(data:mine)) == expectedDigest else { throw SyncIssue.missing }
        }
        paired = connected && expectedPeer != nil && expectedPeerDigest != nil && !pending
        localChanged = table[device] != source
        let cache = directory.appendingPathComponent("Sync-" + device.uuidString + ".kongpass")
        state = cache
        var remote = [Item](), baseline: [Item]?
        do {
            if let mine = table[device] { _ = try box.open(mine) }
            if let peer, let file = table[peer] { remote = try Health.verifiedItems(file,box:box) }
            if let expectedPeer, !pending {
                guard FileManager.default.fileExists(atPath:cache.path) else { throw SyncIssue.missing }
                let base = try Disk.read(cache)
                if let expectedPeerDigest, Data(SHA256.hash(data:base)) != expectedPeerDigest { throw SyncIssue.missing }
                baseline = try Health.verifiedItems(base,box:box)
                peerChanged = table[expectedPeer] != base
            } else {
                peerChanged = peer != nil
            }
        } catch let e as SyncIssue { throw e }
          catch { throw SyncIssue.foreign }
        merge = Merge(local:items,remote:remote,baseline:baseline)
    }
    public func commit(box:Box,local:URL,choices:[UUID:Decision],journal:Bool = false) throws -> (Data,[Item]) {
        guard !recovering || journal else { throw SyncIssue.changed }
        if reviewingRecovery && merge.differences.contains(where:{ choices[$0.id] == nil }) {
            throw SyncIssue.changed
        }
        try verifyPreview()
        let items = try merge.resolve(choices)
        try Health.validateAttachments(items)
        // An acknowledgement must not produce another random ciphertext on the shared drive.
        let result:Data
        if let own = captured[device], own == source, merge.differences.isEmpty {
            result = source
        } else { result = try box.seal(items) }
        guard try Disk.read(local) == source else { throw SyncIssue.changed }
        let directory = local.deletingLastPathComponent()
        let backup = directory.appendingPathComponent("BeforeSync-" + UUID().uuidString + ".kongpass")
        let coordinator = NSFileCoordinator(filePresenter:nil)
        var error: NSError?
        var problem: Error?
        var completed = false
        let archive = Recovery(root:directory,box:box)
        var saved:Recovery.Entry?
        coordinator.coordinate(writingItemAt:folder,options:[],error:&error) { dest in
            do {
                guard !PendingSave.pending(directory), try Self.files(dest) == captured, try Disk.read(local) == source else { throw SyncIssue.changed }
                try verifyPreview()
                // Journaled app sync uses the same bounded history as ordinary saves.
                // Preserve the standalone API's legacy recovery file for other callers.
                if journal { saved = try archive.checkpoint(source) }
                else { try Disk.checkedCopy(source,to:backup) }
                let output = Self.path(dest,device)
                do {
                    if journal {
                        let prior = captured[device].map { Data(SHA256.hash(data:$0)) }
                        let entry = Pending(device:device,peer:peer,digest:Data(SHA256.hash(data:result)),previous:prior,transaction:transaction)
                        let binding = Data((folder.resolvingSymlinksInPath().standardizedFileURL.path + "/").utf8) + box.salt
                        guard let bytes = try AES.GCM.seal(JSONEncoder().encode(entry),using:Self.key(box),authenticating:binding).combined else { throw Failure.invalid }
                        try bytes.write(to:ticket,options:.atomic)
                        guard try Attachment.boundedRead(ticket,limit:4096) == bytes else { throw Failure.changed }
                    }
                    if captured[device] != result { try Disk.commit(result,to:output,replacing:captured[device]) }
                    var expected = captured
                    expected[device] = result
                    guard try Self.files(dest) == expected else { throw SyncIssue.storage }
                    if result != source { try Disk.commit(result,to:local,replacing:source) }
                    if result == source, try Disk.read(local) != result { throw SyncIssue.storage }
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
        // Never trim when the coordinated write failed.
        if let saved { try? archive.trim(keeping:saved) }
        return (result,items)
    }
}

/// Count the consequences of the selected resolutions without generating copies.
public struct SyncImpact {
    public private(set) var added = 0
    public private(set) var replaced = 0
    public private(set) var removed = 0
    public private(set) var outgoingDeletes = 0
    public private(set) var copies = 0
    public private(set) var pending = 0
    public init(_ changes:[Difference],choices:[UUID:Decision],reviewAll:Bool = false) {
        for diff in changes {
            if (reviewAll || diff.conflict) && choices[diff.id] == nil { pending += 1; continue }
            switch choices[diff.id] ?? diff.suggestion {
            case .remote:
                if diff.remote == nil { removed += 1 }
                else if diff.local == nil { added += 1 }
                else { replaced += 1 }
            case .local:
                if diff.local == nil { outgoingDeletes += 1 }
            case .both:
                if diff.local == nil || diff.remote == nil { pending += 1 }
                else { copies += 1 }
            }
        }
    }
    public var summary:String {
        "本机新增 \(added) · 替换 \(replaced) · 双版本 \(copies) · 移除 \(removed) · 向对方传递删除 \(outgoingDeletes)"
    }
}

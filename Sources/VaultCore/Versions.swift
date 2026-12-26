import Foundation
import CryptoKit
import Darwin

public struct BackupPlan: Codable {
    public let folder: URL
    public var hours: Int
    public var days: Int
    public var tiered: Bool?
    public func checkLatest(box:Box) throws {
        guard let record = receipts.last else { throw Failure.invalid }
        let archive = Recovery(root:folder,box:box)
        guard let entry = try archive.list(.automatic).first(where:{
            $0.id.deletingPathExtension().lastPathComponent == record.id.uuidString
        }) else { throw Failure.changed }
        _ = try archive.read(entry,matching:record.digest)
    }

    private func expiredIDs(_ now:Date) -> Set<UUID> {
        let cutoff = now.addingTimeInterval(-Double(days)*86400)
        guard tiered == true else { return Set(receipts.filter { $0.date < cutoff }.map(\.id)) }
        var calendar = Calendar(identifier:.iso8601)
        calendar.timeZone = TimeZone(secondsFromGMT:0)!
        var buckets = Set<String>()
        var expired = Set<UUID>()
        for record in receipts.sorted(by:{ $0.date > $1.date }) {
            let age = now.timeIntervalSince(record.date) / 86400
            if age < 1 { continue }
            if age >= 365 { expired.insert(record.id); continue }
            let unit:Calendar.Component = age < 7 ? .day : age < 56 ? .weekOfYear : .month
            if let start = calendar.dateInterval(of:unit,for:record.date)?.start,
               !buckets.insert("\(unit)-\(start.timeIntervalSince1970)").inserted {
                expired.insert(record.id)
            }
        }
        return expired
    }
    public var enabled: Bool
    private struct Record: Codable {
        let id: UUID
        let date: Date
        let digest: Data
    }
    private var receipts: [Record] = []
    public var last: Date? { receipts.last?.date }
    public init(folder:URL,hours:Int = 24,days:Int = 30) {
        self.folder = folder
        self.hours = hours
        self.days = days
        enabled = false
    }
    public func due(_ now:Date) -> Bool {
        guard enabled else { return false }
        guard let last else { return true }
        return now.timeIntervalSince(last) >= Double(hours) * 3600
    }
    public mutating func run(_ data:Data,box:Box,now:Date = Date()) throws -> Int {
        guard enabled, [1,6,24,168].contains(hours), [7,30,90,365].contains(days),
              folder.isFileURL, try Box.getSalt(data) == box.salt else { throw Failure.invalid }
        let attrs = try folder.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard attrs.isDirectory == true, attrs.isSymbolicLink != true else { throw Failure.invalid }
        let archive = Recovery(root:folder,box:box)
        let receipt = try archive.writeAutomatic(data)
        let digest: Data
        do { digest = try archive.read(receipt).1 }
        catch {
            try? archive.expire(receipt,matching:Data(SHA256.hash(data:data)))
            throw error
        }
        guard digest == Data(SHA256.hash(data:data)),
              let id = UUID(uuidString:receipt.id.deletingPathExtension().lastPathComponent) else { throw Failure.changed }
        var skipped = 0
        var ids = expiredIDs(now)
        if last != nil {
            do { try checkLatest(box:box) }
            catch {
                // Preserve older recovery points when the previous backup cannot be verified.
                receipts.append(Record(id:id,date:now,digest:digest))
                return 1
            }
        }
        let expired = receipts.filter { ids.contains($0.id) }
        if !expired.isEmpty, let entries = try? archive.list(.automatic) {
            let files = Dictionary(entries.map { ($0.id.deletingPathExtension().lastPathComponent,$0) },uniquingKeysWith:{ a,_ in a })
            for record in expired {
                guard let entry = files[record.id.uuidString] else { continue }
                do { try archive.expire(entry,matching:record.digest) }
                catch { skipped += 1; ids.remove(record.id) }
            }
            receipts.removeAll { ids.contains($0.id) }
        }
        receipts.append(Record(id:id,date:now,digest:digest))
        return skipped
    }
}

public struct VersionDiff {
    public let missing: Int
    public let added: Int
    public let changed: Set<UUID>
    public init(backup:[Item],current:[Item]) {
        let index = Dictionary(current.map { ($0.id,$0) },uniquingKeysWith:{ a,_ in a })
        var removed = 0
        var edited = Set<UUID>()
        for prior in backup {
            guard let value = index[prior.id] else { removed += 1; continue }
            if !Merge.equal(prior,value) { edited.insert(prior.id) }
        }
        missing = removed
        added = current.count - (backup.count - removed)
        changed = edited
    }
    public static func fields(_ a:Item,_ b:Item) -> String {
        var names = [String]()
        if a.info.profile != b.info.profile { names.append("资料模板") }
        if a.info.billing != b.info.billing { names.append("订阅费用或续费设置") }
        if a.name != b.name { names.append("名称") }
        if a.login != b.login { names.append("用户名") }
        if !a.password.utf8.elementsEqual(b.password.utf8) { names.append("密码") }
        if a.site != b.site || a.info.otherSites != b.info.otherSites { names.append("网站") }
        if a.category != b.category || a.info.tags != b.info.tags { names.append("分类或标签") }
        if a.info.sortRank != b.info.sortRank { names.append("自定义顺序") }
        if a.star != b.star || a.isPinned != b.isPinned { names.append("收藏或置顶") }
        if a.info.seed != b.info.seed { names.append("验证码") }
        if a.info.files != b.info.files { names.append("附件") }
        if a.note != b.note || a.info.fields != b.info.fields { names.append("备注或字段") }
        if a.info.history != b.info.history { names.append("密码历史") }
        if a.info.expiresOn != b.info.expiresOn || a.info.advanceDays != b.info.advanceDays { names.append("到期日期或提醒") }
        if a.info.reviewOn != b.info.reviewOn || a.info.mutedChecks != b.info.mutedChecks { names.append("提醒") }
        return names.isEmpty ? "其他字段或时间信息" : names.joined(separator:"、")
    }
    public static func replace(_ prior:Item,in current:[Item]) throws -> [Item] {
        guard let n = current.firstIndex(where:{ $0.id == prior.id }) else { throw Failure.changed }
        var next = current
        next[n] = prior
        return next
    }
}

public struct PendingSave: Codable {
    private let salt: Data
    private let id: UUID
    private let digest: Data
    private let expectedDigest:Data?
    public enum Outcome { case previous, completed, uncertain, damaged }
    // Only called after successful authentication. Never replay a write on unlock.
    public static func reconcile(_ root:URL,current:Data) throws -> Outcome {
        guard try Disk.read(root.appendingPathComponent("vault.kongpass")) == current else { throw Failure.changed }
        let url = path(root)
        let marker:Self
        let backup:URL
        do {
            marker = try JSONDecoder().decode(Self.self,from:Attachment.boundedRead(url,limit:2048))
            backup = try checkpoint(root)
        } catch {
            try FileManager.default.moveItem(at:url,to:root.appendingPathComponent("DamagedSave-\(UUID()).json"))
            return .damaged
        }
        let digest = Data(SHA256.hash(data:current))
        let result:Outcome
        if digest == marker.digest { result = .previous }
        else if digest == marker.expectedDigest { result = .completed }
        else {
            let bytes = try Disk.read(backup)
            guard Data(SHA256.hash(data:bytes)) == marker.digest else { throw Failure.changed }
            try Disk.checkedCopy(bytes,to:root.appendingPathComponent("BeforeInterruption-\(UUID()).kongpass"))
            result = .uncertain
        }
        try FileManager.default.removeItem(at:url)
        return result
    }
    private static func path(_ root:URL) -> URL { root.appendingPathComponent("PendingSave.json") }
    public static func begin(root:URL,entry:Recovery.Entry,snapshot:Data,expected:Data? = nil) throws {
        guard !pending(root) else { throw Failure.changed }
        guard entry.area == .history, let id = UUID(uuidString:entry.id.deletingPathExtension().lastPathComponent) else { throw Failure.invalid }
        let marker = PendingSave(salt:try Box.getSalt(snapshot),id:id,digest:Data(SHA256.hash(data:snapshot)),expectedDigest:expected.map { Data(SHA256.hash(data:$0)) })
        try JSONEncoder().encode(marker).write(to:path(root),options:.atomic)
    }
    public static func pending(_ root:URL) -> Bool { FileManager.default.fileExists(atPath:path(root).path) }
    public static func checkpoint(_ root:URL) throws -> URL {
        let bytes = try Attachment.boundedRead(path(root),limit:2048)
        let marker = try JSONDecoder().decode(Self.self,from:bytes)
        let dir = "History-" + marker.salt.map { String(format:"%02x",$0) }.joined()
        let url = root.appendingPathComponent(dir).appendingPathComponent(marker.id.uuidString + ".kongpass")
        guard marker.salt.count == 16, Data(SHA256.hash(data:try Disk.read(url))) == marker.digest else { throw Failure.changed }
        return url
    }
    public static func finish(_ root:URL) { _ = unlink(path(root).path) }
}

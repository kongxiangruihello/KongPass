import Foundation

public enum Finding: String, CaseIterable {
    case weak, reuse, site, age, invalidOTP, missingOTP
    public var title: String {
        switch self {
        case .weak: return "弱密码"
        case .reuse: return "重复密码"
        case .site: return "网址异常"
        case .age: return "一年未更新"
        case .invalidOTP: return "验证码配置异常"
        case .missingOTP: return "未记录验证码"
        }
    }
    public var symbol: String {
        switch self {
        case .weak: return "exclamationmark.triangle"
        case .reuse: return "square.on.square"
        case .site: return "globe"
        case .age: return "calendar"
        case .invalidOTP: return "shield.slash"
        case .missingOTP: return "number.square"
        }
    }
}
extension Item {
    public var lastPasswordRecord: Date? { info.passwordUpdated ?? info.history?.first?.replaced }
    public mutating func toggleFinding(_ finding: Finding) {
        var muted = Set(info.mutedChecks ?? [])
        if !muted.insert(finding.rawValue).inserted { muted.remove(finding.rawValue) }
        info.mutedChecks = muted.isEmpty ? nil : muted.sorted()
    }
}

public struct Audit {
    public let total: Int
    public var weak = Set<UUID>()
    public var reused = Set<UUID>()
    public var review = Set<UUID>()
    public private(set) var flagged = Set<UUID>()
    public private(set) var unknown = Set<UUID>()
    public private(set) var ignored = Set<UUID>()
    public private(set) var configured = Set<UUID>()
    public private(set) var score: Int?
    public private(set) var passed = 0
    private var raw = [Finding:Set<UUID>]()
    private var active = [Finding:Set<UUID>]()
    public func ids(_ finding: Finding, includingIgnored: Bool = false) -> Set<UUID> {
        if includingIgnored { return raw[finding] ?? [] }
        return active[finding] ?? []
    }
    public init(_ items: [Item], now: Date = Date()) {
        var count = 0
        var mutedAccounts = [UUID:[String]]()
        var first = [Data:UUID]()
        for i in items where i.info.type == .login {
            count += 1
            if let checks = i.info.mutedChecks, !checks.isEmpty { mutedAccounts[i.id] = checks }
            if Self.reason(i) != nil { weak.insert(i.id) }
            let aliases = i.info.otherSites ?? []
            if ((!i.site.isEmpty || !aliases.isEmpty) && Site(i.site,saved:true) == nil) ||
                aliases.contains(where:{ Site($0)?.origin != $0 }) { review.insert(i.id) }
            if let date = i.lastPasswordRecord, date <= now {
                if now.timeIntervalSince(date) >= 365 * 86400 { raw[.age,default:[]].insert(i.id) }
            } else { unknown.insert(i.id) }
            if let seed = i.info.seed, !seed.isEmpty {
                if OTP(seed) != nil { configured.insert(i.id) }
                else { raw[.invalidOTP,default:[]].insert(i.id) }
            } else { raw[.missingOTP,default:[]].insert(i.id) }
            guard !i.password.isEmpty else { continue }
            let key = Data(i.password.utf8)
            if let earlier = first[key] {
                reused.insert(earlier)
                reused.insert(i.id)
            } else { first[key] = i.id }
        }
        total = count
        passed = total - weak.union(reused).count
        if total > 0 { score = 100 * passed / total }
        raw[.weak] = weak
        raw[.reuse] = reused
        raw[.site] = review
        var muted = [Finding:Set<UUID>]()
        for (id,checks) in mutedAccounts {
            for key in checks {
                if let finding = Finding(rawValue:key), raw[finding]?.contains(id) == true {
                    muted[finding,default:[]].insert(id)
                    ignored.insert(id)
                }
            }
        }
        for finding in Finding.allCases {
            let visible = (raw[finding] ?? []).subtracting(muted[finding] ?? [])
            active[finding] = visible
            if finding != .missingOTP { flagged.formUnion(visible) }
        }
        weak = ids(.weak)
        reused = ids(.reuse)
        review = ids(.site)
    }

    public static func reason(_ i: Item) -> String? {
        let p = i.password
        let length = p.count
        if length < 15 { return "密码不足 15 个字符" }
        if !i.login.isEmpty && p.lowercased() == i.login.lowercased() { return "密码与用户名相同" }
        if Set(p).count <= 3 { return "密码字符高度重复" }
        for n in 1...8 where length % n == 0 {
            if String(repeating:String(p.prefix(n)),count:length/n) == p { return "短片段重复出现" }
        }
        return nil
    }
}

public struct Attachment: Codable, Equatable, Identifiable {
    public static let limit = 8 * 1024 * 1024
    public static let combinedLimit = 32 * 1024 * 1024
    public let id: UUID
    public let name: String
    public let bytes: Data
    public init(name: String, bytes: Data) throws {
        guard bytes.count <= Self.limit else { throw Failure.tooLarge }
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains(":") else { throw Failure.invalid }
        self.id = UUID()
        self.name = name
        self.bytes = bytes
    }
    public static func load(_ url: URL) throws -> Attachment {
        let input = try boundedRead(url, limit:limit)
        return try Attachment(name:url.lastPathComponent,bytes:input)
    }
    public static func boundedRead(_ url: URL,limit:Int) throws -> Data {
        var url = url
        url.removeAllCachedResourceValues()
        let attrs = try url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey,.isSymbolicLinkKey])
        guard attrs.isRegularFile == true, attrs.isSymbolicLink != true, let size = attrs.fileSize, size <= limit else { throw Failure.tooLarge }
        let f = try FileHandle(forReadingFrom:url)
        defer { try? f.close() }
        let content = try f.read(upToCount:size+1) ?? Data()
        guard content.count == size else { throw Failure.changed }
        return content
    }
    public static func size(_ items:[Item]) -> Int {
        items.reduce(0) { total, i in total + (i.info.files ?? []).reduce(0) { $0 + $1.bytes.count } }
    }
}

import Foundation

public struct Audit {
    public let total: Int
    public var weak = Set<UUID>()
    public var reused = Set<UUID>()
    public var review = Set<UUID>()
    public private(set) var flagged = Set<UUID>()
    public init(_ items: [Item]) {
        let accounts = items.filter { $0.info.type == .login }
        total = accounts.count
        var first = [Data:UUID]()
        for i in accounts {
            if Self.reason(i) != nil { weak.insert(i.id) }
            if !i.site.isEmpty && Site(i.site,saved:true) == nil { review.insert(i.id) }
            guard !i.password.isEmpty else { continue }
            let key = Data(i.password.utf8)
            if let earlier = first[key] {
                reused.insert(earlier)
                reused.insert(i.id)
            } else { first[key] = i.id }
        }
        flagged = weak.union(reused).union(review)
    }

    public static func reason(_ i: Item) -> String? {
        let p = i.password
        if p.count < 15 { return "密码不足 15 个字符" }
        if !i.login.isEmpty && p.lowercased() == i.login.lowercased() { return "密码与用户名相同" }
        if Set(p).count <= 3 { return "密码字符高度重复" }
        for n in 1...8 where p.count % n == 0 {
            if String(repeating:String(p.prefix(n)),count:p.count/n) == p { return "短片段重复出现" }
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
        let attrs = try url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey,.isSymbolicLinkKey])
        guard attrs.isRegularFile == true, attrs.isSymbolicLink != true, let size = attrs.fileSize, size <= limit else { throw Failure.tooLarge }
        let f = try FileHandle(forReadingFrom:url)
        defer { try? f.close() }
        let content = try f.read(upToCount:limit+1) ?? Data()
        guard content.count == size else { throw Failure.changed }
        return content
    }
    public static func size(_ items:[Item]) -> Int {
        items.reduce(0) { total, i in total + (i.info.files ?? []).reduce(0) { $0 + $1.bytes.count } }
    }
}

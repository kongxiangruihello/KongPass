import Foundation
import CommonCrypto
import CryptoKit
import Security

public struct Item: Codable, Identifiable, Equatable {
    public var id = UUID()
    public var name = "", login = "", password = "", site = "", note = "", category = "个人"
    public var star = false
    var data: RecordData?
    public init() {}
    var searchable: [String] {
        var tokens = [name, login, site, category, info.type == .login ? Kind.login.title : assetTitle] + info.tags + (info.otherSites ?? [])
        if let profile = info.profile { tokens += [profile.title,profile.family.rawValue] }
        if info.type != .memo { tokens.append(note) }
        for field in info.fields {
            tokens.append(field.label)
            if !field.secret { tokens.append(field.value) }
        }
        return tokens
    }
    public func matches(_ query: String) -> Bool {
        let values = searchable
        return query.split(whereSeparator: { $0.isWhitespace }).allSatisfy { word in
            values.contains { $0.localizedStandardContains(String(word)) }
        }
    }
    public static func generate(_ count: Int = 24) -> String {
        var recipe = PasswordRecipe()
        recipe.length = count
        return recipe.generate()
    }
}

public enum Failure: Error { case invalid, changed, tooLarge }
public struct Box {
    private static let magic = Data("KPASS004".utf8)
    public static func legacy(_ data: Data) -> Bool { data.starts(with: Data("KPASS001".utf8)) || data.starts(with: Data("KPASS002".utf8)) || data.starts(with: Data("KPASS003".utf8)) }
    public static let limit = 64 * 1024 * 1024
    public let salt: Data
    public let key: SymmetricKey
    public init(salt: Data, key: SymmetricKey) {
        self.salt = salt
        self.key = key
    }
    public static func getSalt(_ data: Data) throws -> Data {
        guard data.count >= 52, data.count <= limit, (data.starts(with: magic) || legacy(data)) else { throw Failure.invalid }
        return Data(data.dropFirst(8).prefix(16))
    }
    public static func derive(_ password: String, salt: Data? = nil) throws -> Box {
        var bytes = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, 16, &bytes) == errSecSuccess else { throw Failure.invalid }
        let s = salt ?? Data(bytes)
        guard s.count == 16, !password.isEmpty else { throw Failure.invalid }
        var raw = [UInt8](repeating: 0, count: 32)
        defer { raw.withUnsafeMutableBytes { _ = $0.initializeMemory(as: UInt8.self, repeating: 0) } }
        let status = password.withCString { p in
            s.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), p, password.utf8.count,
                    b.bindMemory(to: UInt8.self).baseAddress!, 16, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    600_000, &raw, 32)
            }
        }
        guard status == kCCSuccess else { throw Failure.invalid }
        return Box(salt: s, key: SymmetricKey(data: raw))
    }
    public func seal(_ items: [Item]) throws -> Data {
        guard Set(items.lazy.map(\.id)).count == items.count,
              salt.count == 16, key.bitCount == 256 else { throw Failure.invalid }
        let header = Self.magic + salt
        guard Attachment.size(items) <= Attachment.combinedLimit else { throw Failure.tooLarge }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let plain = try encoder.encode(items)
        guard plain.count <= Self.limit - 52 else { throw Failure.tooLarge }
        guard let encrypted = try AES.GCM.seal(plain, using: key, authenticating: header).combined else { throw Failure.invalid }
        return header + encrypted
    }
    public func open(_ data: Data) throws -> [Item] {
        guard try Self.getSalt(data) == salt else { throw Failure.invalid }
        let sealed = try AES.GCM.SealedBox(combined: data.dropFirst(24))
        let clear = try AES.GCM.open(sealed, using: key, authenticating: data.prefix(24))
        let items = try JSONDecoder().decode([Item].self, from: clear)
        guard Set(items.lazy.map(\.id)).count == items.count else { throw Failure.invalid }
        return items
    }
}

public enum Disk {
    // Serialize compare-and-write within this process, including detached sync jobs.
    private static let commitLock = NSLock()
    public static func read(_ url: URL) throws -> Data {
        let data = try Attachment.boundedRead(url,limit:Box.limit)
        _ = try Box.getSalt(data)
        return data
    }
    public static func checkedCopy(_ data: Data, to url: URL) throws {
        try data.write(to:url,options:.withoutOverwriting)
        guard try Attachment.boundedRead(url,limit:data.count) == data else { throw Failure.invalid }
    }
    public static func commit(_ data: Data, to url: URL, replacing previous: Data?) throws {
        commitLock.lock()
        defer { commitLock.unlock() }
        _ = try Box.getSalt(data)
        if let previous {
            guard try read(url) == previous else { throw Failure.changed }
            if Box.legacy(previous) && !Box.legacy(data) {
                let saved = url.deletingLastPathComponent().appendingPathComponent("Before-0.5-" + UUID().uuidString + ".kongpass")
                try checkedCopy(previous,to:saved)
            }
            try data.write(to: url, options: .atomic)
        } else {
            try data.write(to: url, options: .withoutOverwriting)
        }
        guard try read(url) == data else { throw Failure.changed }
    }
}

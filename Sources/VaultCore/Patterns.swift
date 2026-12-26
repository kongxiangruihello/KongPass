import Foundation
import CryptoKit

extension Kind {
    public var hasDeadline: Bool { self == .identity || self == .card || self == .license }
}
extension Item {
    public var alertStart: Date? {
        if isSubscription && info.billing?.active != true { return nil }
        guard info.type.hasDeadline, let end = info.expiresOn else { return nil }
        let days = info.advanceDays ?? 30
        return Calendar.current.date(byAdding:.day,value: -([0,7,30,60,90].contains(days) ? days : 30),to:end)
    }
    public func usedBefore(_ value:String) -> Bool {
        !value.isEmpty && (info.history ?? []).contains { $0.password.utf8.elementsEqual(value.utf8) }
    }
}

public struct ItemPattern: Codable, Identifiable, Equatable {
    public let id: UUID
    public let name: String
    public let kind: Kind
    public let profile: AssetProfile?
    public let category: String
    public let tags: [String]
    public let fields: [Extra]
    public init(name:String,source:Item) {
        id = UUID()
        self.name = name.trimmingCharacters(in:.whitespacesAndNewlines)
        profile = source.info.profile
        kind = source.info.type
        category = source.category
        tags = source.info.tags
        fields = source.info.fields.filter { !$0.preset }.map {
            var blank = Extra()
            blank.label = $0.label
            blank.secret = $0.secret
            return blank
        }
    }
    public func make() -> Item {
        var item = profile?.make() ?? Item(kind:kind)
        item.category = category
        item.info.tags = tags
        for f in fields {
            var blank = Extra()
            blank.label = f.label
            blank.secret = f.secret
            item.info.fields.append(blank)
        }
        return item
    }
}

extension Box {
    private var patternKey: SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial:key,salt:salt,info:Data("KongPass.patterns.v1".utf8),outputByteCount:32)
    }
    public func sealPatterns(_ list:[ItemPattern]) throws -> Data {
        guard list.count <= 50, Set(list.map(\.name)).count == list.count,
              list.allSatisfy({ !$0.name.isEmpty && $0.name.count <= 40 && $0.fields.allSatisfy { $0.value.isEmpty } }) else { throw Failure.invalid }
        let data = try JSONEncoder().encode(list)
        guard data.count < 262144, let bytes = try AES.GCM.seal(data,using:patternKey).combined else { throw Failure.invalid }
        return bytes
    }
    public func openPatterns(_ bytes:Data) throws -> [ItemPattern] {
        guard bytes.count < 262200 else { throw Failure.invalid }
        let data = try AES.GCM.open(AES.GCM.SealedBox(combined:bytes),using:patternKey)
        return try JSONDecoder().decode([ItemPattern].self,from:data)
    }
}

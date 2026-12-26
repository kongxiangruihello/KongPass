import Foundation
import CryptoKit

extension Item {
    public var isPinned: Bool { info.pinned == true }
}

public struct SmartFolder: Identifiable, Codable, Equatable {
    public let id: UUID
    public var name: String
    public var query: String
    public var key: String { "smart:" + id.uuidString }
    public init(name:String = "", query:String = "") {
        id = UUID()
        self.name = name
        self.query = query
    }
    public var valid: Bool {
        !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && name.count <= 40 &&
        !query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && query.count <= 256
    }
}

extension Box {
    private var folderKey: SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial:key,salt:salt,info:Data("KongPass.smart.v1".utf8),outputByteCount:32)
    }
    public func sealFolders(_ folders:[SmartFolder]) throws -> Data {
        guard folders.count <= 50, folders.allSatisfy({ $0.valid }),
              Set(folders.map(\.id)).count == folders.count else { throw Failure.invalid }
        let data = try JSONEncoder().encode(folders)
        guard data.count < 262144, let bytes = try AES.GCM.seal(data,using:folderKey).combined else { throw Failure.invalid }
        return bytes
    }
    public func openFolders(_ bytes:Data) throws -> [SmartFolder] {
        guard bytes.count < 262200 else { throw Failure.invalid }
        let data = try AES.GCM.open(AES.GCM.SealedBox(combined:bytes),using:folderKey)
        return try JSONDecoder().decode([SmartFolder].self,from:data)
    }
}

import Foundation
import CryptoKit

public enum Health {
    public static func inspect(file:URL, snapshot:Data, box:Box, items:[Item]) throws -> Int {
        let data = try Disk.read(file)
        guard data == snapshot else { throw Failure.changed }
        let decoded = try box.open(data)
        guard decoded.elementsEqual(items,by:{ Merge.equal($0,$1) }), Attachment.size(decoded) <= Attachment.combinedLimit else { throw Failure.invalid }
        return try validateAttachments(decoded)
    }
    public static func verifiedItems(_ bytes:Data,box:Box) throws -> [Item] {
        let records = try box.open(bytes)
        _ = try validateAttachments(records)
        return records
    }
    @discardableResult public static func validateAttachments(_ decoded:[Item]) throws -> Int {
        guard Attachment.size(decoded) <= Attachment.combinedLimit else { throw Failure.invalid }
        var count = 0
        for item in decoded {
            guard let files = item.info.files, !files.isEmpty else { continue }
            guard Set(files.map(\.id)).count == files.count else { throw Failure.invalid }
            for file in files {
                _ = try Attachment(name:file.name,bytes:file.bytes)
                count += 1
            }
        }
        return count
    }

    // Byte comparison only: the updater deliberately runs while locked.
    public static func beforeUpdate(root:URL = VaultSlot.root) throws -> Int {
        var count = 0
        for slot in VaultSlot.list(in:root) where slot.exists {
            guard !PendingSave.pending(slot.folder) else { throw Failure.changed }
            let data = try Disk.read(slot.file)
            let suffix = SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
            let target = slot.folder.appendingPathComponent("Before-update-" + suffix + ".kongpass")
            if !FileManager.default.fileExists(atPath:target.path) {
                try Disk.checkedCopy(data,to:target)
            }
            guard try Disk.read(target) == data, try Disk.read(slot.file) == data else { throw Failure.changed }
            count += 1
        }
        return count
    }
}

public enum UpdatePublisher {
    // Set once in a trusted build. Never take this key from the release feed.
    public static let pinnedKey: String? = nil
    public static func verify(_ release:Release, key:String) throws {
        guard let raw = Data(base64Encoded:key), let asset = release.package, let digest = asset.digest,
              let line = release.body?.split(whereSeparator:{ $0.isNewline }).first(where:{ $0.hasPrefix("KongPass-Ed25519: ") }),
              let signature = Data(base64Encoded:String(line.dropFirst("KongPass-Ed25519: ".count))) else { throw Failure.invalid }
        let message = "KongPass/v1\n\(release.tag_name)\n\(asset.name)\n\(asset.size)\n\(digest)\n"
        let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation:raw)
        guard publicKey.isValidSignature(signature,for:Data(message.utf8)) else { throw Failure.invalid }
    }
}

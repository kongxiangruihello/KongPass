import Foundation
import CryptoKit

public struct BackupSelection {
    public let records: [Item]
    private let source: URL
    private let digest: Data

    public init(file: URL, password: String) throws {
        let bytes = try Disk.read(file)
        let key = try Box.derive(password,salt:Box.getSalt(bytes))
        records = try key.open(bytes)
        source = file
        digest = Data(SHA256.hash(data:bytes))
    }
    public enum Match { case newItem, identical, conflict }
    public func status(_ item: Item, current: Catalog) -> Match {
        guard let existing = current.item(item.id) else { return .newItem }
        return Merge.equal(item,existing) ? .identical : .conflict
    }
    public func additions(_ ids: Set<UUID>, current: Catalog) throws -> [Item] {
        guard !ids.isEmpty, Data(SHA256.hash(data:try Disk.read(source))) == digest else { throw Failure.changed }
        let selected = records.filter { ids.contains($0.id) }
        guard selected.count == ids.count else { throw Failure.invalid }
        var result = [Item]()
        for var item in selected {
            switch status(item,current:current) {
            case .identical: continue
            case .conflict:
                item.id = UUID()
                item.name += "（恢复副本）"
            case .newItem: break
            }
            result.append(item)
        }
        guard Attachment.size(result) + current.fileBytes <= Attachment.combinedLimit else { throw Failure.tooLarge }
        return result
    }
}

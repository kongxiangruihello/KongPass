import Foundation
import CryptoKit

public enum CabinetKind:String,CaseIterable {
    case pdf = "PDF", image = "图片", other = "其他"
    public init(_ name:String) {
        switch (name as NSString).pathExtension.lowercased() {
        case "pdf":self = .pdf
        case "png","jpg","jpeg","heic","heif","tif","tiff","gif","webp":self = .image
        default:self = .other
        }
    }
}

public struct CabinetEntry:Identifiable {
    public let id = UUID()
    public let owner:UUID
    public let title:String
    public let category:String
    public let wallet:Bool
    public let file:Attachment
    public let kind:CabinetKind
    public let copies:Int
    public func matches(_ query:String) -> Bool {
        query.split(whereSeparator:{ $0.isWhitespace }).allSatisfy { word in
            [title,category,file.name].contains { $0.localizedStandardContains(String(word)) }
        }
    }
}

public struct Cabinet {
    public let entries:[CabinetEntry]
    public let redundantBytes:Int
    public let groups:Int
    public init(_ items:[Item]) {
        var counts = [Data:Int]()
        var rows = [(Item,Attachment,Data)]()
        var redundant = 0
        for item in items {
            for file in item.info.files ?? [] {
                if item.info.type == .login && file.name == "KongPass-Site.png" { continue }
                let hash = Data(SHA256.hash(data:file.bytes))
                if counts[hash] != nil { redundant += file.bytes.count }
                counts[hash,default:0] += 1
                rows.append((item,file,hash))
            }
        }
        redundantBytes = redundant
        groups = counts.values.filter { $0 > 1 }.count
        entries = rows.map { item,file,hash in
            CabinetEntry(owner:item.id,title:item.name,category:item.category,wallet:item.inWallet,
                         file:file,kind:CabinetKind(file.name),copies:counts[hash] ?? 1)
        }
    }

    public static func draft(urls:[URL],target:UUID?,items:[Item]) throws -> Item {
        guard let first = urls.first, urls.count <= 64 else { throw Failure.invalid }
        var item:Item
        if let target {
            guard let owner = items.first(where:{ $0.id == target && $0.inWallet }) else { throw Failure.invalid }
            item = owner
        } else {
            item = AssetProfile.note.make()
            item.category = "私人文件"
            item.name = first.deletingPathExtension().lastPathComponent
        }
        var total = Attachment.size(items)
        var files = item.info.files ?? []
        for url in urls {
            guard url.isFileURL else { throw Failure.invalid }
            let file = try Attachment.load(url)
            total += file.bytes.count
            guard total <= Attachment.combinedLimit else { throw Failure.tooLarge }
            files.append(file)
        }
        item.info.files = files
        return item
    }
}

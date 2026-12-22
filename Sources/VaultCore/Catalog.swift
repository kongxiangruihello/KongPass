import Foundation

/// Only constructed for an unlocked session. Offsets refer to this immutable snapshot.
public struct Catalog {
    public let items: [Item]
    public let audit: Audit
    public let categories: [String]
    public let tags: [String]
    public let fileBytes: Int
    public let counts: [String:Int]
    private let text: [String]
    private let alphabetical: [Int]
    private let pinned: [Int]
    private let byID: [UUID:Int]

    private static func fold(_ s: String) -> String {
        s.folding(options:[.caseInsensitive,.diacriticInsensitive,.widthInsensitive],locale:Locale.current)
    }
    public init(_ list: [Item]) {
        items = list
        audit = Audit(list)
        fileBytes = Attachment.size(list)
        var groups = Set(["个人","教学科研","工作","其他"])
        var labels = Set<String>()
        var tally = ["*":list.count]
        var lookup = [UUID:Int]()
        var fields = [String]()
        fields.reserveCapacity(list.count)
        for (n,i) in list.enumerated() {
            lookup[i.id] = n
            groups.insert(i.category)
            tally["c:" + i.category,default:0] += 1
            tally["k:" + i.info.type.rawValue,default:0] += 1
            if i.star { tally["+",default:0] += 1 }
            if !(i.info.files ?? []).isEmpty { tally["files",default:0] += 1 }
            for tag in Set(i.info.tags) {
                labels.insert(tag)
                tally["t:" + tag,default:0] += 1
            }
            fields.append(Self.fold(i.searchable.joined(separator:"\u{1f}")))
        }
        byID = lookup
        categories = groups.sorted()
        tags = labels.sorted()
        text = fields
        counts = tally
        let sorted = list.indices.sorted { a,b in
            let cmp = list[a].name.localizedStandardCompare(list[b].name)
            return cmp == .orderedSame ? a < b : cmp == .orderedAscending
        }
        alphabetical = sorted
        pinned = sorted.filter { list[$0].star } + sorted.filter { !list[$0].star }
    }
    public func item(_ id: UUID) -> Item? { byID[id].map { items[$0] } }
    public func accepts(_ item: Item, filter: String?) -> Bool {
        switch filter {
        case "risk": return audit.flagged.contains(item.id)
        case "weak": return audit.weak.contains(item.id)
        case "reuse": return audit.reused.contains(item.id)
        case "site": return audit.review.contains(item.id)
        case "files": return !(item.info.files ?? []).isEmpty
        default: return item.included(in:filter)
        }
    }
    public func results(_ query: String, filter: String? = nil, favorites: Bool = false) -> [Item] {
        let words = Self.fold(query).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let order = favorites ? pinned : alphabetical
        return order.compactMap { n -> Item? in
            guard accepts(items[n],filter:filter), words.allSatisfy({ text[n].contains($0) }) else { return nil }
            return items[n]
        }
    }
}

public enum Privacy {
    public static let minutes = [1,3,5,10,15]
    public static let seconds = [10,15,30,60]
    public static func timeout(_ n: Int) -> Int { minutes.contains(n) ? n : 5 }
    public static func lifetime(_ n: Int) -> Int { seconds.contains(n) ? n : 30 }
    public static func expired(last: TimeInterval, now: TimeInterval, minutes: Int) -> Bool {
        now < last || now - last >= Double(timeout(minutes)*60)
    }
}

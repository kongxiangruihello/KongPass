import Foundation

public enum HomeBlock: String, CaseIterable {
    case frequent, summary, reminders, security, storage

    public static func ordered(_ raw:String) -> [HomeBlock] {
        var seen = Set<HomeBlock>()
        let saved = raw.split(separator:",").compactMap { HomeBlock(rawValue:String($0)) }
        return (saved + allCases).filter { seen.insert($0).inserted }
    }
}

extension Catalog {
    public func shortcuts(recent:[UUID], limit:Int = 6) -> [Item] {
        guard limit > 0 else { return [] }
        var result = [Item]()
        var seen = Set<UUID>()
        for entry in homePins + homeStars + recent {
            guard seen.insert(entry).inserted, let value = item(entry), value.info.type == .login else { continue }
            result.append(value)
            if result.count == min(6,limit) { break }
        }
        return result
    }
}

public struct BrowserResults {
    public let rows: [Item]
    private let positions: [UUID:Int]
    public init(_ rows:[Item]) {
        self.rows = rows
        var offsets = [UUID:Int](minimumCapacity:rows.count)
        for (n,row) in rows.enumerated() { offsets[row.id] = n }
        positions = offsets
    }
    public func selected(_ id:UUID?) -> Item? {
        guard let id, let n = positions[id] else { return nil }
        return rows[n]
    }
    public func step(_ id:UUID?, direction:Int) -> UUID? {
        guard !rows.isEmpty else { return nil }
        guard let id, let n = positions[id] else { return direction < 0 ? rows.last?.id : rows.first?.id }
        return rows[max(0,min(rows.count-1,n + direction))].id
    }
}

extension BrowserResults {
    public func clicked(_ id:UUID,selected:UUID?,marked:Set<UUID>,anchor:UUID?,
                        command:Bool,shift:Bool) -> Set<UUID> {
        guard let target = positions[id] else { return [] }
        var ids = marked.count > 1 ? marked : Set([selected].compactMap { $0 })
        if shift, let first = anchor ?? selected, let start = positions[first] {
            let range = rows[min(start,target)...max(start,target)].map(\.id)
            return command ? ids.union(range) : Set(range)
        }
        if command {
            if !ids.insert(id).inserted { ids.remove(id) }
            return ids
        }
        return [id]
    }
}

public enum CardLayout {
    public static func columns(width:Double) -> Int {
        guard width.isFinite, width > 0 else { return 1 }
        return max(1,Int((min(width,10000)-12) / 196.0))
    }
}

extension BrowserResults {
    public func vertical(_ id:UUID?,down:Bool,columns:Int) -> UUID? {
        guard let id, let n = positions[id] else { return down ? rows.first?.id : rows.last?.id }
        let stride = min(rows.count,max(1,columns))
        if !down { return n >= stride ? rows[n-stride].id : id }
        if (n / stride + 1) * stride >= rows.count { return id }
        return rows[min(rows.count-1,n+stride)].id
    }
}

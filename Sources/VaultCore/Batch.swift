import Foundation

public enum BulkEdit {
    case category(String), tag(String,remove:Bool), favorite(Bool)
    public func apply(_ records:[Item], ids:Set<UUID>) throws -> [Item] {
        guard !ids.isEmpty, ids.isSubset(of:Set(records.map(\.id))) else { throw Failure.changed }
        var next = records
        for n in next.indices where ids.contains(next[n].id) {
            switch self {
            case .category(let raw):
                let value = raw.trimmingCharacters(in:.whitespacesAndNewlines)
                guard !value.isEmpty else { throw Failure.invalid }
                next[n].category = value
            case .favorite(let enabled): next[n].star = enabled
            case .tag(let raw,let remove):
                let tags = Item.tags(from:raw)
                guard !tags.isEmpty else { throw Failure.invalid }
                var current = next[n].info.tags
                for tag in tags {
                    if remove { current.removeAll { $0.lowercased() == tag.lowercased() } }
                    else if !current.contains(where:{ $0.lowercased() == tag.lowercased() }) { current.append(tag) }
                }
                next[n].info.tags = current
            }
        }
        return next
    }
}

public struct TransferPlan {
    private let destination: VaultSlot
    private let original: Data
    private let result: Data
    private let box: Box
    public init(from source:VaultSlot, to target:VaultSlot, password:String, items:[Item]) throws {
        guard !items.isEmpty, source.id != target.id,
              source.file.resolvingSymlinksInPath() != target.file.resolvingSymlinksInPath() else { throw Failure.invalid }
        destination = target
        let bytes = try Disk.read(target.file)
        let key = try Box.derive(password,salt:Box.getSalt(bytes))
        let existing = try key.open(bytes)
        let now = Date()
        let copies = items.map { item -> Item in
            var copy = item
            copy.id = UUID()
            copy.info.addedAt = now
            copy.info.modifiedAt = nil
            return copy
        }
        let sealed = try key.seal(existing + copies)
        guard try key.open(sealed) == existing + copies else { throw Failure.invalid }
        result = sealed
        original = bytes
        box = key
    }
    public func commit() throws {
        let file = destination.file
        guard try Disk.read(file) == original else { throw Failure.changed }
        let history = Recovery(root:destination.folder,box:box)
        let entry = try history.checkpoint(original)
        try Disk.commit(result,to:file,replacing:original)
        guard try Disk.read(file) == result else { throw Failure.changed }
        try? history.trim(keeping:entry)
    }
}

public enum AccountOrder: String, CaseIterable {
    case custom = "自定义顺序", newest = "添加时间", updated = "修改时间"
    case name = "名称升序", descending = "名称降序", user = "用户名", site = "网站", category = "分类"
    public func sorted(_ items:[Item], favorites:Bool) -> [Item] {
        if self == .name { return items }
        func value(_ item:Item) -> String {
            switch self {
            case .user: return item.login
            case .site: return item.site
            case .category: return item.category
            default: return item.name
            }
        }
        return items.sorted { a,b in
            if a.isPinned != b.isPinned { return a.isPinned }
            if favorites && a.star != b.star { return a.star }
            if self == .custom {
                let left = a.info.sortRank ?? Int.max, right = b.info.sortRank ?? Int.max
                if left != right { return left < right }
            }
            if self == .newest || self == .updated {
                let left = self == .newest ? a.info.addedAt : a.info.modifiedAt
                let right = self == .newest ? b.info.addedAt : b.info.modifiedAt
                if left != right { return (left ?? .distantPast) > (right ?? .distantPast) }
            }
            let order = value(a).localizedStandardCompare(value(b))
            if order == .orderedSame { return a.name.localizedStandardCompare(b.name) == .orderedAscending }
            return self == .descending ? order == .orderedDescending : order == .orderedAscending
        }
    }
}

public struct SearchTerm {
    public let kind: String
    public let value: String
    public init?(_ raw: String) {
        let parts = raw.split(separator:":",maxSplits:1)
        guard parts.count == 2, ["user","tag","site","name","category","has","is","type"].contains(String(parts[0])) else { return nil }
        kind = String(parts[0]); value = String(parts[1])
    }
    public func accepts(_ i:Item) -> Bool {
        func matches(_ s:String) -> Bool { s.localizedStandardContains(value) }
        switch kind {
        case "type": return value == i.primaryTypeKey || (i.info.type == .login && value == Kind.login.title) || value == i.assetTitle || value == i.assetFamily?.rawValue
        case "user": return matches(i.login)
        case "site": return matches(i.site) || (i.info.otherSites ?? []).contains(where:matches)
        case "tag": return i.info.tags.contains(where:matches)
        case "name": return matches(i.name)
        case "category": return matches(i.category)
        case "is": return value == "pin" ? i.isPinned : value == "star" && i.star
        case "has": return value == "expiry" ? i.alertStart != nil : value == "file" ? !(i.info.files ?? []).isEmpty : value == "otp" && !(i.info.seed ?? "").isEmpty
        default: return false
        }
    }
}

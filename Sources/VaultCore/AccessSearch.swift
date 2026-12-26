import Foundation

public enum AccessScope:String,CaseIterable {
    case all = "全部", frequent = "常用", recent = "最近", login = "账户", identity = "证件", card = "银行卡", memo = "笔记", license = "授权", files = "文件"
    static func kind(_ item:Item) -> AccessScope {
        switch item.info.type {
        case .login:return .login
        case .identity:return .identity
        case .card:return .card
        case .memo:return .memo
        case .license:return .license
        }
    }
    func accepts(_ item:Item) -> Bool {
        switch self {
        case .all,.recent:return true
        case .frequent:return item.star || item.isPinned
        default:return self == Self.kind(item)
        }
    }
}

struct FileToken {
    let owner:UUID
    let offset:Int
    let name:String
    let folded:String
    let spellings:String
}

public struct AccessHit:Identifiable {
    public let item:Item
    public let filename:String?
    public let group:AccessScope
    public let id:String
    init(_ item:Item,_ group:AccessScope,file:FileToken? = nil) {
        self.item = item
        self.group = group
        self.filename = file?.name
        self.id = item.id.uuidString + "/" + String(file?.offset ?? -1)
    }
    public var copiesPassword:Bool {
        filename == nil && item.info.type == .login && !item.password.isEmpty
    }
}

extension Catalog {
    public func access(_ query:String,scope:AccessScope = .all,recent:[UUID] = [],limit:Int = 80) -> [AccessHit] {
        guard limit > 0 else { return [] }
        let empty = query.allSatisfy { $0.isWhitespace }
        var groups = [AccessScope:[AccessHit]]()
        let order:[AccessScope] = [.frequent,.recent,.files,.login,.identity,.card,.memo,.license]
        if scope != .files {
            let rows = results(query,filter:scope == .recent ? "recent" : nil,favorites:true,
                               limit:limit,recent:recent,accessScope:scope)
            var seen = Set<UUID>()
            if scope == .all && empty {
                for item in rows.filter({ $0.isPinned || $0.star }).prefix(6) {
                    groups[.frequent,default:[]].append(AccessHit(item,.frequent))
                    seen.insert(item.id)
                }
                for id in recent where !seen.contains(id) {
                    guard let item = item(id) else { continue }
                    groups[.recent,default:[]].append(AccessHit(item,.recent))
                    seen.insert(id)
                }
            }
            for item in rows where !seen.contains(item.id) {
                let key = scope == .all ? AccessScope.kind(item) : scope
                groups[key,default:[]].append(AccessHit(item,key))
            }
        }
        if scope == .files || (scope == .all && !empty) {
            let tokens = Self.fold(query).precomposedStringWithCanonicalMapping.split(whereSeparator:{ $0.isWhitespace }).map(String.init)
            let filters = tokens.compactMap(SearchTerm.init)
            let words = tokens.filter { SearchTerm($0) == nil }
            for file in fileIndex {
                guard let owner = item(file.owner), filters.allSatisfy({ $0.accepts(owner) }) else { continue }
                var nameHit = false
                let match = words.allSatisfy { word in
                    if file.folded.contains(word) || (word.utf8.count >= 2 && file.spellings.contains(word)) {
                        nameHit = true
                        return true
                    }
                    return owner.name.localizedStandardContains(word) || owner.category.localizedStandardContains(word)
                }
                if match && (nameHit || scope == .files) {
                    groups[.files,default:[]].append(AccessHit(owner,.files,file:file))
                    if groups[.files]?.count == limit { break }
                }
            }
        }
        // Keep the first matching record group ahead of attachments when both match.
        var keys = order
        if scope == .all && !empty, let first = order.first(where:{ $0 != .files && groups[$0] != nil }) {
            keys.removeAll { $0 == first }
            keys.insert(first,at:0)
        }
        // Reserve a visible slot for the remaining groups, even with many account matches.
        let sections = keys.compactMap { groups[$0] }.filter { !$0.isEmpty }
        var rows = [AccessHit]()
        for (index,section) in sections.enumerated() where rows.count < limit {
            let slots = max(1,limit - rows.count - (sections.count - index - 1))
            rows.append(contentsOf:section.prefix(slots))
        }
        return rows
    }
}

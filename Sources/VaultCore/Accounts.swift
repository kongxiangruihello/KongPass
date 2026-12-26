import Foundation

public struct AccountKey: Hashable {
    public let origin: String
    private let username: Data
    public init?(_ item: Item) {
        guard item.info.type == .login, !item.site.isEmpty, !item.login.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              let site = Site(item.site,saved:true) else { return nil }
        origin = site.origin
        username = Data(item.login.utf8)
    }
    public static func similar(_ a:Item,_ b:Item) -> Bool {
        guard a.id != b.id, let left = AccountKey(a), let right = AccountKey(b),
              left.origin == right.origin, left != right else { return false }
        return a.login.trimmingCharacters(in:.whitespacesAndNewlines).lowercased() ==
            b.login.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
    }
    public static func merge(keeping a: Item, removing b: Item) throws -> Item {
        guard a.id != b.id, let key = AccountKey(a), key == AccountKey(b) else { throw Failure.invalid }
        guard Set(a.info.otherSites ?? []) == Set(b.info.otherSites ?? []) else { throw Failure.changed }
        var result = a
        result.info.mutedChecks = nil
        result.info.passwordUpdated = a.info.passwordUpdated ?? a.info.history?.first?.replaced
        let left = a.info.seed ?? "", right = b.info.seed ?? ""
        guard left.isEmpty || right.isEmpty || left.utf8.elementsEqual(right.utf8) else { throw Failure.changed }
        if left.isEmpty { result.info.seed = b.info.seed }
        if b.info.pinned == true { result.info.pinned = true }
        result.info.reviewOn = [a.info.reviewOn,b.info.reviewOn].compactMap { $0 }.min()
        result.star = a.star || b.star
        for tag in b.info.tags where !result.info.tags.contains(tag) { result.info.tags.append(tag) }
        if !b.note.isEmpty && !a.note.utf8.elementsEqual(b.note.utf8) {
            result.note = a.note.isEmpty ? b.note : a.note + "\n\n" + b.note
        }
        var files = a.info.files ?? []
        for file in b.info.files ?? [] where !files.contains(file) {
            files.append(try Attachment(name:file.name,bytes:file.bytes))
        }
        if !files.isEmpty { result.info.files = files }
        for var field in b.info.fields {
            if result.info.fields.contains(where:{ $0 == field && $0.value.utf8.elementsEqual(field.value.utf8) }) { continue }
            field.id = UUID()
            result.info.fields.append(field)
        }
        var history = (a.info.history ?? []) + (b.info.history ?? [])
        history.sort { $0.replaced > $1.replaced }
        if !b.password.isEmpty { history.insert(Former(password:b.password,replaced:Date()),at:0) }
        var seen: Set<Data> = [Data(a.password.utf8)]
        let unique = history.filter { seen.insert(Data($0.password.utf8)).inserted }
        if !unique.isEmpty { result.info.history = Array(unique.prefix(10)) }
        return result
    }
}

public struct RecentAccounts {
    public private(set) var ids: [UUID] = []
    public init() {}
    public mutating func visit(_ id: UUID) {
        ids.removeAll { $0 == id }
        ids.insert(id,at:0)
        if ids.count > 10 { ids.removeLast() }
    }
}

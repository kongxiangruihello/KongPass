import Foundation

extension SecuritySample {
    public var passwordScore:Int? {
        guard total > 0 else { return nil }
        return Int((Double(total-affected) * 100 / Double(total)).rounded(.down))
    }
}

public struct SecurityRound {
    public let risks:Set<UUID>
    public let remaining:Set<UUID>
    public let added:Set<UUID>
    public let resolved:Int
    public let missing:Int
    public let initial:Int
    public init(_ catalog:Catalog,baseline:Set<UUID>?) {
        let audit = catalog.audit
        let live = audit.ids(.weak,includingIgnored:true).union(audit.ids(.reuse,includingIgnored:true))
        let start = baseline ?? []
        risks = live
        initial = start.count
        remaining = start.intersection(live)
        added = baseline == nil ? [] : live.subtracting(start)
        let absent = start.lazy.filter { catalog.item($0)?.info.type != .login }.count
        missing = absent
        resolved = start.count - absent - remaining.count
    }
}

extension SecurityTask {
    public var urgent:Bool {
        priority == 0 || (important && priority <= 2)
    }
    public static func ranked(_ audit:Audit,important:Set<UUID>,includeMuted:Bool) -> [SecurityTask] {
        let tasks = queue(audit,important:important,includeMuted:includeMuted)
        return tasks.filter(\.urgent) + tasks.filter { !$0.urgent && $0.priority <= 2 } + tasks.filter { $0.priority > 2 }
    }
}

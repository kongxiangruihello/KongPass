import Foundation

public enum QuickAction:Int, CaseIterable {
    case password, login, code, open, sequence
    public static let keys = ["c","b","t","o","j","u","k","g","y","i"]
    public static let defaults = "cbtoj"
    public static func validated(_ layout:String) -> [String] {
        let values = layout.map(String.init)
        guard values.count == allCases.count, Set(values).count == values.count,
              values.allSatisfy(keys.contains) else { return defaults.map(String.init) }
        return values
    }
    public func assigning(_ key:String,in layout:String) -> String {
        var values = Self.validated(layout)
        guard Self.keys.contains(key) else { return values.joined() }
        if let other = values.firstIndex(of:key) { values.swapAt(other,rawValue) }
        else { values[rawValue] = key }
        return values.joined()
    }
}

public struct ClipSession {
    public let change:Int
    public let deadline:TimeInterval
    public let account:UUID?
    public init(change:Int,deadline:TimeInterval,account:UUID? = nil) {
        self.change = change
        self.deadline = deadline
        self.account = account
    }
    public func seconds(_ count:Int,now:TimeInterval) -> Int {
        guard change == count, deadline > now else { return 0 }
        return Int(ceil(deadline-now))
    }
}

extension Catalog {
    public func quickRows(_ query:String,site:Site?) -> [Item] {
        guard let site else { return results(query,favorites:true,limit:41) }
        let choices = site.fillChoices(items)
        return Site.choiceIndices(choices,query:query).prefix(41).map { choices[$0] }
    }
}

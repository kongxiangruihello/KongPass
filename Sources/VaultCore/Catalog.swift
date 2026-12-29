import Foundation

/// Only constructed for an unlocked session. Offsets refer to this immutable snapshot.
public struct Catalog {
    public let revision = UUID()
    public let items: [Item]
    public let audit: Audit
    public let categories: [String]
    public let tags: [String]
    public let fileBytes: Int
    public let counts: [String:Int]
    private let text: [NSString]
    private let phonetics: [String]
    func contains(_ word:String,at n:Int) -> Bool {
        if text[n].range(of:word,options:.literal).location != NSNotFound { return true }
        return word.utf8.count >= 2 && !phonetics[n].isEmpty && phonetics[n].contains(word)
    }
    let homePins, homeStars: [UUID]
    private let favoritesOnly: [Int]
    private let duplicateGroups: [AccountKey:[UUID]]
    public let duplicates: Set<UUID>
    public func peers(_ item: Item) -> [Item] {
        guard let key = AccountKey(item) else { return [] }
        return (duplicateGroups[key] ?? []).filter { $0 != item.id }.compactMap { self.item($0) }
    }
    private let origins: [String:[Int]]
    public let expiring: Set<UUID>
    public let reviewIDs: Set<UUID>
    public let nextReview: Date?
    public func alternatives(_ item:Item) -> [Item] {
        guard item.info.type == .login, let origin = Site(item.site,saved:true)?.origin else { return [] }
        return (origins[origin] ?? []).map { items[$0] }.filter { $0.id != item.id }
    }
    private let added, modified: [Int]
    public func stamped(_ list:[Item], now:Date = Date()) -> [Item] {
        var output = list
        for (index, value) in list.enumerated() {
            if let old = item(value.id) {
                if Merge.equal(old,value) { continue }
                output[index].info.addedAt = old.info.addedAt
                output[index].info.modifiedAt = now
            } else {
                output[index].info.addedAt = now
                output[index].info.modifiedAt = nil
            }
        }
        return output
    }
    private let alphabetical: [Int]
    private let pinned: [Int]
    let byID: [UUID:Int]

    let fileIndex:[FileToken]
    static func fold(_ s: String) -> String {
        s.folding(options:[.caseInsensitive,.diacriticInsensitive,.widthInsensitive],locale:Locale.current)
    }
    public init(_ list: [Item], now: Date = Date(), reusing previous: Catalog? = nil) {
        var stableOrder = previous?.items.count == list.count
        var sites = [String:[Int]]()
        var firstSite = [String:Int]()
        var due = Set<UUID>(), deadlines = Set<UUID>()
        var upcoming: Date?
        items = list
        audit = Audit(list,now:now)
        fileBytes = Attachment.size(list)
        var groups = Set(["个人","教学科研","工作","其他"])
        var labels = Set<String>()
        var tally = ["*":list.count]
        var lookup = [UUID:Int]()
        var fields = [NSString]()
        var spellings = [String]()
        var attachments = [FileToken]()
        let priorFiles = Dictionary(grouping:previous?.fileIndex ?? [],by:{ $0.owner })
        var transliterations = [String:String]()
        spellings.reserveCapacity(list.count)
        var first = [AccountKey:UUID]()
        var matches = [AccountKey:[UUID]]()
        lookup.reserveCapacity(list.count)
        var additions = [(Int,Date)](), edits = [(Int,Date)]()
        // Indices arrive in ascending order. Insert before ties so later rows win.
        func record(_ n:Int,_ date:Date,in rows:inout [(Int,Date)]) {
            if rows.count == 50 && date < rows[49].1 { return }
            var lo = 0, hi = rows.count
            while lo < hi {
                let mid = (lo + hi) / 2
                if rows[mid].1 > date { lo = mid + 1 } else { hi = mid }
            }
            rows.insert((n,date),at:lo)
            if rows.count > 50 { rows.removeLast() }
        }
        fields.reserveCapacity(list.count)
        for (n,i) in list.enumerated() {
            lookup[i.id] = n
            let files = i.info.files ?? []
            if let prior = priorFiles[i.id], previous?.item(i.id)?.info.type == i.info.type, files.count == prior.count,
               zip(files,prior).allSatisfy({ $0.0.name.utf8.elementsEqual($0.1.name.utf8) }) {
                attachments.append(contentsOf:prior)
            } else {
                for (offset,file) in files.enumerated() {
                    if i.info.type == .login && file.name == "KongPass-Site.png" { continue }
                    attachments.append(FileToken(owner:i.id,offset:offset,name:file.name,
                        folded:Self.fold(file.name).precomposedStringWithCanonicalMapping,
                        spellings:NameSearch.keys(file.name,cache:&transliterations)))
                }
            }
            if let previous, let prior = previous.byID[i.id], previous.items[prior].name == i.name {
                spellings.append(previous.phonetics[prior])
            } else {
                spellings.append(NameSearch.keys(i.name,cache:&transliterations))
            }
            if i.isPinned { tally["pins",default:0] += 1 }
            if let start = i.alertStart {
                if start <= now { deadlines.insert(i.id) }
                else { upcoming = min(upcoming ?? start,start) }
                if let date = i.info.expiresOn, date > now { upcoming = min(upcoming ?? date,date) }
            }
            let account = AccountKey(i)
            if i.info.type == .login {
                if let updated = i.lastPasswordRecord {
                    let anniversary = updated.addingTimeInterval(365*86400)
                    if anniversary > now { upcoming = min(upcoming ?? anniversary,anniversary) }
                }
                if let date = i.info.reviewOn {
                    if date <= now { due.insert(i.id) }
                    else { upcoming = min(upcoming ?? date,date) }
                }
                if !i.site.isEmpty, let origin = account?.origin ?? Site(i.site,saved:true)?.origin {
                    if let initial = firstSite[origin] { sites[origin,default:[initial]].append(n) }
                    else { firstSite[origin] = n }
                }
            }
            if let date = i.info.addedAt { record(n,date,in:&additions) }
            if let date = i.info.modifiedAt { record(n,date,in:&edits) }
            if let key = account {
                if let id = first[key] { matches[key,default:[id]].append(i.id) }
                else { first[key] = i.id }
            }
            groups.insert(i.category)
            tally["c:" + i.category,default:0] += 1
            if i.isPerson { tally["people",default:0] += 1 }
            tally["k:" + i.primaryTypeKey,default:0] += 1
            if let key = i.assetFamily?.key { tally[key,default:0] += 1 }
            if i.star { tally["+",default:0] += 1 }
            if !(i.info.files ?? []).isEmpty { tally["files",default:0] += 1 }
            for tag in Set(i.info.tags) {
                labels.insert(tag)
                tally["t:" + tag,default:0] += 1
            }
            if let previous, let prior = previous.byID[i.id] {
                let old = previous.items[prior]
                if prior != n || i.isPinned != old.isPinned || i.name != old.name { stableOrder = false }
                if i.searchable == old.searchable {
                    fields.append(previous.text[prior])
                    continue
                }
            } else { stableOrder = false }
            fields.append(Self.fold(i.searchable.joined(separator:"\u{1f}")).precomposedStringWithCanonicalMapping as NSString)
        }
        fileIndex = attachments
        origins = sites
        expiring = deadlines
        reviewIDs = due
        nextReview = upcoming
        added = additions.map { $0.0 }
        modified = edits.map { $0.0 }
        tally["added"] = added.count
        tally["modified"] = modified.count
        duplicateGroups = matches
        duplicates = Set(matches.values.flatMap { $0 })
        byID = lookup
        categories = groups.sorted()
        tags = labels.sorted()
        text = fields
        phonetics = spellings
        counts = tally
        let sorted: [Int]
        if stableOrder, let previous {
            sorted = previous.alphabetical
        } else {
            sorted = list.indices.sorted { a,b in
                if list[a].isPinned != list[b].isPinned { return list[a].isPinned }
                let cmp = list[a].name.localizedStandardCompare(list[b].name)
                return cmp == .orderedSame ? a < b : cmp == .orderedAscending
            }
        }
        homePins = Array(sorted.lazy.prefix(while:{ list[$0].isPinned }).filter { list[$0].info.type == .login }.prefix(6).map { list[$0].id })
        homeStars = Array(sorted.lazy.filter { list[$0].star && !list[$0].isPinned && list[$0].info.type == .login }.prefix(6).map { list[$0].id })
        alphabetical = sorted
        favoritesOnly = sorted.filter { list[$0].star }
        if favoritesOnly.isEmpty { pinned = sorted }
        else {
            var priority = sorted.filter { list[$0].isPinned }
            priority.reserveCapacity(sorted.count)
            for n in favoritesOnly where !list[n].isPinned { priority.append(n) }
            for n in sorted where !list[n].isPinned && !list[n].star { priority.append(n) }
            pinned = priority
        }
    }
    public func item(_ id: UUID) -> Item? { byID[id].map { items[$0] } }
    public func accepts(_ item: Item, filter: String?) -> Bool {
        switch filter {
        case "pins": return item.isPinned
        case "expiry": return expiring.contains(item.id)
        case "due": return reviewIDs.contains(item.id)
        case "added": return byID[item.id].map { added.contains($0) } ?? false
        case "modified": return byID[item.id].map { modified.contains($0) } ?? false
        case "duplicates": return duplicates.contains(item.id)
        case "risk": return audit.flagged.contains(item.id)
        case "unknown": return audit.unknown.contains(item.id)
        case "ignored": return audit.ignored.contains(item.id)
        case "configured": return audit.configured.contains(item.id)
        case "age": return audit.ids(.age).contains(item.id)
        case "invalidOTP": return audit.ids(.invalidOTP).contains(item.id)
        case "missingOTP": return audit.ids(.missingOTP).contains(item.id)
        case "weak": return audit.weak.contains(item.id)
        case "reuse": return audit.reused.contains(item.id)
        case "site": return audit.review.contains(item.id)
        case "files": return !(item.info.files ?? []).isEmpty
        default: return item.included(in:filter)
        }
    }
    public func results(_ query: String, filter: String? = nil, favorites: Bool = false,
                        limit: Int = .max, recent: [UUID] = [], accessScope:AccessScope = .all) -> [Item] {
        guard limit > 0 else { return [] }
        let tokens = Self.fold(query).precomposedStringWithCanonicalMapping.split(whereSeparator: { $0.isWhitespace })
            .map(String.init).sorted { $0.utf8.count > $1.utf8.count }
        let scoped = tokens.compactMap(SearchTerm.init)
        let literal = scoped.isEmpty ? tokens : tokens.filter { SearchTerm($0) == nil }
        let fuzzy = literal.filter { $0.hasPrefix("~") && $0.count >= 3 }.map { String($0.dropFirst()) }
        let words = fuzzy.isEmpty ? literal : literal.filter { !$0.hasPrefix("~") || $0.count < 3 }
        let order: [Int]
        if filter == "recent" { order = recent.compactMap { byID[$0] } }
        else if filter == "added" { order = added }
        else if filter == "modified" { order = modified }
        else if filter == "+" { order = favoritesOnly }
        else { order = favorites ? pinned : alphabetical }
        let all = filter == nil || filter == "*" || filter == "+" || filter == "recent"
        let timeline = filter == "added" || filter == "modified"
        var output = [Item]()
        if tokens.isEmpty && (all || timeline) { output.reserveCapacity(min(order.count,limit)) }
        for n in order {
            if accessScope != .all && !accessScope.accepts(items[n]) { continue }
            if !all && !timeline && !accepts(items[n],filter:filter) { continue }
            if !words.isEmpty && !words.allSatisfy({ contains($0,at:n) }) { continue }
            if !fuzzy.isEmpty && !fuzzy.allSatisfy({ NameSearch.fuzzy($0,in:items[n].name) }) { continue }
            if !scoped.isEmpty && !scoped.allSatisfy({ $0.accepts(items[n]) }) { continue }
            output.append(items[n])
            if output.count >= limit { break }
        }
        return output
    }
}

public enum Privacy {
    // Zero is returned for a missing defaults key and must keep the 5-minute fallback.
    public static let never = -1
    public static let minutes = [1,2,5,10,15,30,60,240,480,never]
    public static func options(current:Int) -> [Int] {
        guard current == 3 else { return minutes }
        var values = minutes
        values.insert(3,at:2)
        return values
    }
    public static func idleLabel(_ value:Int) -> String {
        let n = timeout(value)
        if n == never { return "从不" }
        return n >= 60 ? "\(n / 60) 小时" : "\(n) 分钟"
    }
    public static let seconds = [10,15,30,60]
    public static func timeout(_ n: Int) -> Int { (n == 3 || minutes.contains(n)) ? n : 5 }
    public static func lifetime(_ n: Int) -> Int { seconds.contains(n) ? n : 30 }
    public static func expired(last: TimeInterval, now: TimeInterval, minutes: Int) -> Bool {
        if now < last { return true }
        let interval = timeout(minutes)
        return interval != never && now - last >= Double(interval*60)
    }
}

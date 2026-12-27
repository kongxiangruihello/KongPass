import Foundation
import CryptoKit

/// Device-local review preferences. No credentials or website names are retained.
public struct ReviewPlan: Codable, Equatable {
    public var important = Set<UUID>()
    public var baseline = Set<UUID>()
    public var securityBaseline:Set<UUID>?
    public var visits = [UUID:Date]()
    public var track = false
    public var history:[SecuritySample]?
    public var idleDays = 180
    public var ageDays = 365
    public var minimum = 15
    public init() {}
    public mutating func record(_ id:UUID,now:Date = Date()) {
        guard track else { return }
        visits[id] = now
    }
    public func permits(_ current:[Item], replacingWith next:[Item]) -> Bool {
        guard !important.isEmpty else { return true }
        let retained = Set(next.lazy.filter { $0.info.type == .login }.map(\.id))
        return current.allSatisfy { !important.contains($0.id) || retained.contains($0.id) }
    }
    public var valid:Bool {
        (15...40).contains(minimum) && [30,90,180,365].contains(idleDays) &&
            [90,180,365,730].contains(ageDays) && (track || visits.isEmpty) && historyValid
    }
}

extension Box {
    private var reviewKey:SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial:key,salt:salt,info:Data("KongPass.review.v1".utf8),outputByteCount:32)
    }
    public func sealReview(_ plan:ReviewPlan) throws -> Data {
        guard plan.valid else { throw Failure.invalid }
        let data = try JSONEncoder().encode(plan)
        guard data.count <= 8*1024*1024, let encrypted = try AES.GCM.seal(data,using:reviewKey).combined else { throw Failure.tooLarge }
        return encrypted
    }
    public func openReview(_ bytes:Data) throws -> ReviewPlan {
        guard bytes.count <= 8*1024*1024+28 else { throw Failure.tooLarge }
        let data = try AES.GCM.open(AES.GCM.SealedBox(combined:bytes),using:reviewKey)
        let plan = try JSONDecoder().decode(ReviewPlan.self,from:data)
        guard plan.valid else { throw Failure.invalid }
        return plan
    }
}

public struct AccountReview {
    public struct Group: Identifiable {
        public let id:Int
        public let title:String
        public let members:[UUID]
    }
    public let sites:[Group]
    public let reused:[Group]
    public let duplicates:[Group]
    public let tasks:[UUID]
    public let weak:Set<UUID>
    public let shared:Set<UUID>
    public let old:Set<UUID>
    public let inactive:[UUID]
    public let unknown:Int
    public let resolved:Int
    public let absent:Int
    public let protectedIDs:[UUID]
    public init(_ catalog:Catalog,plan:ReviewPlan,now:Date = Date()) {
        var sites = [String:[UUID]](), passwords = [Data:[UUID]](), same = [AccountKey:[UUID]]()
        let logins = catalog.items.filter { $0.info.type == .login }
        let ids = Set(logins.map(\.id))
        var weak = catalog.audit.ids(.weak,includingIgnored:true)
        let shared = catalog.audit.ids(.reuse,includingIgnored:true)
        var stale = Set<UUID>(), inactive = [UUID]()
        var missing = 0
        for item in logins {
            if item.password.count < plan.minimum { weak.insert(item.id) }
            if shared.contains(item.id) { passwords[Data(item.password.utf8),default:[]].append(item.id) }
            if let site = Site(item.site,saved:true) { sites[site.origin,default:[]].append(item.id) }
            if let key = AccountKey(item) { same[key,default:[]].append(item.id) }
            if let date = item.lastPasswordRecord, now.timeIntervalSince(date) >= Double(plan.ageDays)*86400 { stale.insert(item.id) }
            if plan.track, let date = plan.visits[item.id], date <= now {
                if now.timeIntervalSince(date) >= Double(plan.idleDays)*86400 { inactive.append(item.id) }
            } else { missing += 1 }
        }
        func groups(_ rows:[(String,[UUID])]) -> [Group] {
            rows.filter { $0.1.count > 1 }.sorted { a,b in
                if a.0 != b.0 { return a.0 < b.0 }
                if a.1.count != b.1.count { return a.1.count > b.1.count }
                return a.1[0].uuidString < b.1[0].uuidString
            }.enumerated().map { index,row in
                Group(id:index,title:row.0.isEmpty ? "复用组 \(index+1)" : row.0,members:row.1)
            }
        }
        self.sites = groups(sites.map { ($0.key,$0.value) })
        reused = groups(passwords.values.map { ("",$0) })
        duplicates = groups(same.map { ($0.key.origin,$0.value) })
        self.weak = weak
        self.shared = shared
        old = stale
        self.inactive = inactive
        unknown = missing
        let flagged = weak.union(shared).union(stale)
        let pending = logins.filter { flagged.contains($0.id) }.map(\.id)
        tasks = pending.filter { plan.important.contains($0) } + pending.filter { !plan.important.contains($0) }
        protectedIDs = logins.filter { plan.important.contains($0.id) }.map(\.id)
        absent = plan.baseline.subtracting(ids).count
        resolved = plan.baseline.intersection(ids).subtracting(flagged).count
    }
}

import Foundation

/// One local calendar day. No identifiers, labels or credential material.
public struct SecuritySample: Codable, Equatable, Identifiable {
    public let id: Int
    public let total, weak, reused, affected, invalidCodes, sites: Int
    public init(_ audit:Audit, now:Date = Date(), zone:TimeZone = .current) {
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year,.month,.day],from:now)
        id = (parts.year ?? 0)*10000 + (parts.month ?? 0)*100 + (parts.day ?? 0)
        total = audit.total
        weak = audit.ids(.weak,includingIgnored:true).count
        reused = audit.ids(.reuse,includingIgnored:true).count
        affected = total - audit.passed
        invalidCodes = audit.ids(.invalidOTP,includingIgnored:true).count
        sites = audit.ids(.site,includingIgnored:true).count
    }
    public var day:String { String(format:"%04d-%02d-%02d",id/10000,(id/100)%100,id%100) }
    var valid:Bool {
        guard (10101...99991231).contains(id), (1...12).contains((id/100)%100), (1...31).contains(id%100),
              total >= 0, [weak,reused,affected,invalidCodes,sites].allSatisfy({ $0 >= 0 && $0 <= total }) else { return false }
        return affected >= max(weak,reused) && affected - weak <= reused
    }
}

extension ReviewPlan {
    public mutating func sample(_ audit:Audit,now:Date = Date(),zone:TimeZone = .current) {
        guard var values = history else { return }
        let point = SecuritySample(audit,now:now,zone:zone)
        values.removeAll { $0.id == point.id }
        values.append(point)
        values.sort { $0.id < $1.id }
        history = Array(values.suffix(90))
    }
    var historyValid:Bool {
        guard let history else { return true }
        return history.count <= 90 && history.allSatisfy(\.valid) &&
            zip(history,history.dropFirst()).allSatisfy { $0.id < $1.id }
    }
}

public struct SecurityTask:Identifiable {
    public let id:UUID
    public let important:Bool
    public let issues:[Finding]
    public let muted:Bool
    public var priority:Int {
        if issues.contains(.reuse) && issues.contains(.weak) { return 0 }
        if issues.contains(.reuse) { return 1 }
        if issues.contains(.weak) { return 2 }
        if issues.contains(.invalidOTP) { return 3 }
        if issues.contains(.site) { return 4 }
        return 5
    }
    public var advice:String {
        switch priority {
        case 0: return "先在网站更换这个弱密码，再逐一更换其他账户中复用的密码。"
        case 1: return "为复用同一密码的账户分别生成独立密码。"
        case 2: return "先在网站设置独立长密码，确认可登录后更新 KongPass。"
        case 3: return "保留可用的登录方式，在网站核对验证码配置后再编辑。"
        case 4: return "核对官网的 HTTPS 登录地址和关联网站，再启用填充。"
        default: return "核对上次改密日期。记录已满一年不代表密码已经泄露。"
        }
    }
    public static func queue(_ audit:Audit,important:Set<UUID>,includeMuted:Bool) -> [SecurityTask] {
        let kinds:[Finding] = [.reuse,.weak,.invalidOTP,.site,.age]
        var byID=[UUID:[Finding]]()
        for kind in kinds {
            for id in audit.ids(kind,includingIgnored:includeMuted) { byID[id,default:[]].append(kind) }
        }
        return byID.map { id,issues in
            SecurityTask(id:id,important:important.contains(id),issues:issues,
                         muted:issues.contains { !audit.ids($0).contains(id) })
        }.sorted {
            if $0.important != $1.important { return $0.important }
            if $0.priority != $1.priority { return $0.priority < $1.priority }
            if $0.issues.count != $1.issues.count { return $0.issues.count > $1.issues.count }
            return $0.id.uuidString < $1.id.uuidString
        }
    }
}

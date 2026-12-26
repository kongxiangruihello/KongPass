import Foundation

/// Browser-provided HTTPS origin. Only vault entries may omit the scheme.
public struct Site: Equatable {
    public let origin: String
    public init?(_ value: String, saved: Bool = false) {
        let text = saved ? value.trimmingCharacters(in:.whitespacesAndNewlines) : value
        let url = saved && !text.contains("://") ? "https://" + text : text
        guard url.lowercased().hasPrefix("https://"),
              !url.contains("\\"), !url.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains),
              let parts = URLComponents(string:url), parts.scheme?.lowercased() == "https",
              parts.user == nil, parts.password == nil, let host = parts.host?.lowercased() else { return nil }
        let authority = url.dropFirst(8).prefix { !"/?#".contains($0) }
        guard authority.utf8.allSatisfy({ $0 < 128 }), host.count <= 253, host.contains("."),
              host.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 46 || $0 == 45 }) else { return nil }
        for label in host.split(separator:".",omittingEmptySubsequences:false) {
            guard !label.isEmpty, label.count <= 63, label.first != "-",label.last != "-" else { return nil }
        }
        let port = parts.port ?? 443
        guard (1...65535).contains(port),
              authority.lowercased() == host + (parts.port == nil ? "" : ":\(port)") else { return nil }
        origin = "https://" + host + (port == 443 ? "" : ":\(port)")
    }
    public static func choiceIndices(_ matches:[Item],query:String) -> [Int] {
        let tokens = query.split(whereSeparator:{ $0.isWhitespace }).map(String.init)
        return matches.indices.filter { index in
            let i = matches[index]
            if tokens.isEmpty { return true }
            let sound = NameSearch.phonetic(i.name)
            return tokens.allSatisfy { word in
                [i.name,i.login,i.category,sound].contains { $0.localizedStandardContains(word) }
            }
        }
    }
    public func fillChoices(_ list:[Item]) -> [Item] {
        list.filter { !$0.password.isEmpty && accepts($0) }.sorted {
            if $0.isPinned != $1.isPinned { return $0.isPinned }
            if $0.star != $1.star { return $0.star }
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.login.localizedStandardCompare($1.login) == .orderedAscending : order == .orderedAscending
        }
    }
    public func accepts(_ item: Item) -> Bool {
        guard item.info.type == .login, let main = Site(item.site,saved:true) else { return false }
        return main == self || (item.info.otherSites ?? []).contains(origin)
    }
}

public enum FillMode: String {
    case fill, username, password, otpFill
    public func candidates(_ items:[Item],site:Site) -> [Item] {
        site.fillChoices(items).filter {
            if self == .otpFill { return OTP($0.info.seed ?? "") != nil }
            return self != .username || !$0.login.isEmpty
        }
    }
    public func response(_ item:Item,site:Site,now:Date = Date()) throws -> [String:String] {
        guard site.accepts(item), !item.password.isEmpty, self != .username || !item.login.isEmpty else { throw Failure.invalid }
        var result = ["status":"ok","origin":site.origin]
        if self == .otpFill {
            guard let otp = OTP(item.info.seed ?? "") else { throw Failure.invalid }
            let end = Int(now.timeIntervalSince1970) + otp.remaining(now)
            if Double(end) - now.timeIntervalSince1970 <= 2 { return ["status":"expired"] }
            result["code"] = otp.code(now)
            result["expires"] = String(end * 1000)
            return result
        }
        if self != .username { result["password"] = item.password }
        if self != .password { result["login"] = item.login }
        return result
    }
    public var title: String {
        switch self {
        case .username: return "仅填写用户名"
        case .password: return "仅填写密码"
        case .otpFill: return "填写动态验证码"
        case .fill: return "填写登录账户"
        }
    }
}

public struct FillContinuation {
    public let site:Site
    public let mode:FillMode
    private let start:TimeInterval
    public init?(site:Site,mode:FillMode,item:Item,now:TimeInterval) {
        guard site.accepts(item), !item.password.isEmpty else { return nil }
        self.site = site
        start = now
        switch mode {
        case .username: self.mode = .password
        case .fill,.password:
            guard OTP(item.info.seed ?? "") != nil else { return nil }
            self.mode = .otpFill
        case .otpFill: return nil
        }
    }
    public func permits(_ target:Site,step:FillMode,now:TimeInterval) -> Bool {
        target == site && step == mode && now >= start && now-start < 60
    }
}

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
              host.range(of:"^[a-z0-9.-]+$",options:.regularExpression) != nil else { return nil }
        for label in host.split(separator:".",omittingEmptySubsequences:false) {
            guard !label.isEmpty, label.count <= 63, label.first != "-",label.last != "-" else { return nil }
        }
        let port = parts.port ?? 443
        guard (1...65535).contains(port),
              authority.lowercased() == host + (parts.port == nil ? "" : ":\(port)") else { return nil }
        origin = "https://" + host + (port == 443 ? "" : ":\(port)")
    }
    public func accepts(_ item: Item) -> Bool {
        guard item.info.type == .login, let main = Site(item.site,saved:true) else { return false }
        return main == self || (item.info.otherSites ?? []).contains(origin)
    }
}

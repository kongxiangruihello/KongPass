import Foundation
import CryptoKit

public struct Former: Identifiable, Codable, Equatable {
    public var id = UUID()
    public var password: String
    public var replaced: Date
}
extension Item {
    public mutating func recordChange(from old: Item, now: Date = Date()) {
        guard id == old.id, info.type == .login else { return }
        let changed = !password.utf8.elementsEqual(old.password.utf8)
        if changed || login != old.login || site != old.site || info.otherSites != old.info.otherSites || info.seed != old.info.seed {
            info.mutedChecks = nil
        }
        guard changed else { return }
        info.passwordUpdated = now
        guard !old.password.isEmpty else { return }
        info.history = [Former(password:old.password,replaced:now)] + Array((info.history ?? []).prefix(9))
    }
}

public struct OTP {
    let key: SymmetricKey
    let algorithm: String
    let digits: Int
    public let period: Int
    public init?(_ input: String) {
        var text = input.trimmingCharacters(in:.whitespacesAndNewlines)
        var params = [String:String]()
        if text.lowercased().hasPrefix("otpauth:") {
            guard let parts = URLComponents(string:text), parts.host?.lowercased() == "totp" else { return nil }
            for p in parts.queryItems ?? [] {
                guard params[p.name] == nil, let value = p.value else { return nil }
                params[p.name] = value
            }
            text = params["secret"] ?? ""
        }
        algorithm = (params["algorithm"] ?? "SHA1").uppercased()
        guard ["SHA1","SHA256","SHA512"].contains(algorithm),
              let d = Int(params["digits"] ?? "6"), [6,8].contains(d),
              let p = Int(params["period"] ?? "30"), (1...300).contains(p) else { return nil }
        period = p
        digits = d
        var raw = Data(), bits = 0, acc = 0
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8)
        let chars = text.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        let encoded = chars.prefix { $0 != "=" }
        let padding = chars.dropFirst(encoded.count)
        guard [0,2,4,5,7].contains(encoded.count % 8), padding.allSatisfy({ $0 == "=" }),
              padding.isEmpty || (padding.count < 7 && chars.count % 8 == 0) else { return nil }
        for ch in encoded.utf8 {
            guard let n = alphabet.firstIndex(of:ch) else { return nil }
            acc = (acc << 5) | n
            bits += 5
            if bits >= 8 {
                bits -= 8
                raw.append(UInt8(acc >> bits))
                acc &= (1 << bits) - 1
            }
        }
        guard raw.count >= 10, acc == 0 else { return nil }
        key = SymmetricKey(data:raw)
    }
    public func remaining(_ date: Date) -> Int { period - Int(date.timeIntervalSince1970) % period }
    public func code(_ date: Date = Date()) -> String {
        var step = UInt64(max(0,date.timeIntervalSince1970) / Double(period)).bigEndian
        let msg = withUnsafeBytes(of:&step) { Data($0) }
        let mac: [UInt8]
        switch algorithm {
        case "SHA256": mac = Array(HMAC<SHA256>.authenticationCode(for:msg,using:key))
        case "SHA512": mac = Array(HMAC<SHA512>.authenticationCode(for:msg,using:key))
        default: mac = Array(HMAC<Insecure.SHA1>.authenticationCode(for:msg,using:key))
        }
        let offset = Int(mac.last! & 15)
        let number = mac[offset..<(offset+4)].reduce(0) { ($0 << 8) | Int($1) } & 0x7fffffff
        return String(format:"%0*d",digits,number % (digits == 6 ? 1000000 : 100000000))
    }
}

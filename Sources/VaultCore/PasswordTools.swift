import Foundation

public struct PasswordRecipe: Equatable {
    public var length = 24
    public var capitals = true
    public var digits = true
    public var symbols = true
    public var allowed = "!@#$%&*+-=?_"
    public var readable = false
    public var blocks = 7
    public var separator = "-"
    public init() {}
    public var valid: Bool {
        if readable { return ["-",".","_"," "].contains(separator) }
        return !symbols || (!allowed.isEmpty && allowed.utf8.count <= 32 && allowed.utf8.allSatisfy {
            (33...47).contains($0) || (58...64).contains($0) || (91...96).contains($0) || (123...126).contains($0)
        })
    }
    public func generate() -> String {
        guard valid else { return "" }
        if readable {
            let consonants = Array("bcdfghjkmnprstvwz")
            let vowels = Array("aeiou")
            var rng = SystemRandomNumberGenerator()
            var parts = [String]()
            for _ in 0..<min(10,max(6,blocks)) {
                var part = ""
                for n in 0..<5 {
                    let alphabet = n.isMultiple(of:2) ? consonants : vowels
                    part.append(alphabet.randomElement(using:&rng)!)
                }
                parts.append(part)
            }
            return parts.joined(separator:separator)
        }
        var groups = ["abcdefghijkmnopqrstuvwxyz"]
        if capitals { groups.append("ABCDEFGHJKLMNPQRSTUVWXYZ") }
        if digits { groups.append("23456789") }
        if symbols { groups.append(String(Set(allowed))) }
        let alphabet = Array(groups.joined())
        var rng = SystemRandomNumberGenerator()
        var chars = groups.map { $0.randomElement(using:&rng)! }
        while chars.count < min(64,max(12,length)) { chars.append(alphabet.randomElement(using:&rng)!) }
        return String(chars.shuffled(using:&rng))
    }
}

public struct StrengthReport {
    public let level: Int
    public let hint: String
    public let classCount: Int
    public init(_ password: String, login: String = "") {
        let classes = [CharacterSet.lowercaseLetters,.uppercaseLetters,.decimalDigits,
                       CharacterSet.punctuationCharacters.union(.symbols)]
        classCount = classes.filter { password.rangeOfCharacter(from:$0) != nil }.count
        if password.isEmpty { level = 0; hint = "输入后在本机评估"; return }
        var candidate = Item()
        candidate.login = login
        candidate.password = password
        if let reason = Audit.reason(candidate) { level = 1; hint = reason; return }
        let diversity = classCount
        if Set(password).count < 8 || (diversity < 2 && password.count < 24) {
            level = 2; hint = "可增加长度和字符种类"
        } else if password.count >= 20 && diversity >= 3 && Set(password).count >= 12 {
            level = 4; hint = "长度和字符多样性较好"
        } else {
            level = 3; hint = "可继续加长，避免重复使用"
        }
    }
}

import Foundation

public struct PasswordRecipe: Equatable {
    public var length = 24
    public var capitals = true
    public var digits = true
    public var symbols = true
    public init() {}
    public func generate() -> String {
        var groups = ["abcdefghijkmnopqrstuvwxyz"]
        if capitals { groups.append("ABCDEFGHJKLMNPQRSTUVWXYZ") }
        if digits { groups.append("23456789") }
        if symbols { groups.append("!@#$%&*+-=?_") }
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
    public init(_ password: String, login: String = "") {
        if password.isEmpty { level = 0; hint = "输入后在本机评估"; return }
        var candidate = Item()
        candidate.login = login
        candidate.password = password
        if let reason = Audit.reason(candidate) { level = 1; hint = reason; return }
        let classes = [CharacterSet.lowercaseLetters,.uppercaseLetters,.decimalDigits,
                       CharacterSet.punctuationCharacters.union(.symbols)]
        let diversity = classes.filter { password.rangeOfCharacter(from:$0) != nil }.count
        if Set(password).count < 8 || (diversity < 2 && password.count < 24) {
            level = 2; hint = "可增加长度和字符种类"
        } else if password.count >= 20 && diversity >= 3 && Set(password).count >= 12 {
            level = 4; hint = "长度和字符多样性较好"
        } else {
            level = 3; hint = "可继续加长，避免重复使用"
        }
    }
}

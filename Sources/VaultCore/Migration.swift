import Foundation

public struct Migration: Identifiable {
    public let id = UUID()
    public private(set) var added = [Item]()
    public private(set) var skipped = 0
    public private(set) var alternatives = [Item]()
    public var conflicts: Int { alternatives.count }
    public private(set) var invalid = 0
    public private(set) var ignoredColumns = 0
    public static let limit = 8 * 1024 * 1024
    struct Identity: Hashable {
        let site: String
        let login: Data
        init(_ item: Item) {
            let raw = item.site.trimmingCharacters(in:.whitespacesAndNewlines)
            site = raw.isEmpty ? "title:" + item.name : (Site(raw,saved:true)?.origin ?? raw)
            login = Data(item.login.utf8)
        }
    }
    public init(csv: Data, existing:[Item]) throws {
        guard csv.count <= Self.limit, var text = String(data:csv,encoding:.utf8), !text.contains("\0") else { throw Failure.invalid }
        if text.first == "\u{feff}" { text.removeFirst() }
        let rows = try Self.parse(text)
        guard let header = rows.first else { throw Failure.invalid }
        let names = header.map { $0.trimmingCharacters(in:.whitespaces).lowercased() }
        let keys = [["name","title","名称","标题"],["username","user name","login_username","用户名","账号"],["password","login_password","密码"],
                    ["url","website","login url","login_uri","urls","网址","网站"],["notes","note","备注"],["tags","标签"],
                    ["one-time password","otp.auth","login_totp","otp auth","totp","otp","一次性密码"],["favorite","favourite","收藏"],["folder"],["type"]]
        let indices = keys.map { aliases in names.firstIndex { aliases.contains($0) } }
        guard indices[2] != nil, indices[0] != nil || indices[3] != nil else { throw Failure.invalid }
        ignoredColumns = names.count - indices.compactMap { $0 }.count
        var seen = [Identity:Set<Data>]()
        for i in existing where i.info.type == .login { seen[Identity(i),default:[]].insert(Data(i.password.utf8)) }
        for row in rows.dropFirst() {
            guard row.count == names.count else { invalid += 1; continue }
            func field(_ index:Int) -> String { indices[index].map { row[$0] } ?? "" }
            if names.contains("login_password"), !["login","1",""].contains(field(9).lowercased()) { invalid += 1; continue }
            var i = Item(kind:.login)
            i.name = field(0).trimmingCharacters(in:.whitespacesAndNewlines)
            i.login = field(1)
            i.password = field(2)
            i.site = field(3).trimmingCharacters(in:.whitespacesAndNewlines)
            if names.contains("login_uri") || names.contains("urls") {
                let parts = i.site.components(separatedBy:",").map { $0.trimmingCharacters(in:.whitespaces) }
                if parts.count > 1, parts.allSatisfy({ Site($0,saved:true) != nil }) {
                    i.site = parts[0]
                    i.note = "其他网址（待核对）\n" + parts.dropFirst().joined(separator:"\n")
                }
            }
            if i.name.isEmpty { i.name = i.site }
            i.note = [field(4),i.note].filter { !$0.isEmpty }.joined(separator:"\n")
            i.info.tags = Item.tags(from:field(5))
            if !field(8).isEmpty && !i.info.tags.contains(field(8)) { i.info.tags.append(field(8)) }
            if !field(6).isEmpty { i.info.seed = field(6) }
            i.star = ["1","true","yes","是"].contains(field(7).lowercased())
            i.category = "导入账户"
            guard i.missing == nil else { invalid += 1; continue }
            let identity = Identity(i)
            let bytes = Data(i.password.utf8)
            let known = seen[identity] != nil
            guard seen[identity,default:[]].insert(bytes).inserted else { skipped += 1; continue }
            if known {
                i.name += "（导入副本）"
                alternatives.append(i)
            } else { added.append(i) }
        }
    }

    // Preserve quoted commas, doubled quotes, CRLF and whitespace in passwords.
    static func parse(_ text: String) throws -> [[String]] {
        var rows = [[String]](), row = [String](), field = ""
        var quoted = false, closed = false
        func endField() { row.append(field); field = ""; closed = false }
        func endRow() {
            endField()
            if row.contains(where:{ !$0.isEmpty }) { rows.append(row) }
            row = []
        }
        for c in text {
            guard row.count < 128, rows.count <= 20000 else { throw Failure.tooLarge }
            if quoted {
                if c == "\"" { quoted = false; closed = true } else { field.append(c) }
            } else if c == "\"" {
                if closed { field.append(c); closed = false }
                else if !field.isEmpty { throw Failure.invalid }
                quoted = true
            } else if c == "," { endField() }
            else if c == "\r" || c == "\n" || c == "\r\n" { endRow() }
            else if closed { throw Failure.invalid }
            else { field.append(c) }
        }
        guard !quoted else { throw Failure.invalid }
        endRow()
        return rows
    }
}

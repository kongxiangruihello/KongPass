import Foundation

public struct Migration: Identifiable {
    public let id = UUID()
    public private(set) var added = [Item]()
    public private(set) var skipped = 0
    public private(set) var conflicts = 0
    public private(set) var invalid = 0
    public private(set) var ignoredColumns = 0
    public static let limit = 8 * 1024 * 1024
    struct Identity: Hashable {
        let site: String
        let login: String
        init(_ item: Item) {
            let raw = item.site.trimmingCharacters(in:.whitespacesAndNewlines)
            site = raw.isEmpty ? "title:" + item.name : (Site(raw,saved:true)?.origin ?? raw)
            login = item.login
        }
    }
    public init(csv: Data, existing:[Item]) throws {
        guard csv.count <= Self.limit, var text = String(data:csv,encoding:.utf8), !text.contains("\0") else { throw Failure.invalid }
        if text.first == "\u{feff}" { text.removeFirst() }
        let rows = try Self.parse(text)
        guard let header = rows.first else { throw Failure.invalid }
        let names = header.map { $0.trimmingCharacters(in:.whitespaces).lowercased() }
        let keys = [["name","title","名称","标题"],["username","user name","用户名","账号"],["password","密码"],
                    ["url","website","login url","网址","网站"],["notes","note","备注"],["tags","标签"],
                    ["one-time password","otp.auth","totp","otp","一次性密码"],["favorite","收藏"]]
        let indices = keys.map { aliases in names.firstIndex { aliases.contains($0) } }
        guard indices[2] != nil, indices[0] != nil || indices[3] != nil else { throw Failure.invalid }
        ignoredColumns = names.count - indices.compactMap { $0 }.count
        var seen = [Identity:Data]()
        for i in existing where i.info.type == .login { seen[Identity(i)] = Data(i.password.utf8) }
        for row in rows.dropFirst() {
            guard row.count == names.count else { invalid += 1; continue }
            func field(_ index:Int) -> String { indices[index].map { row[$0] } ?? "" }
            var i = Item(kind:.login)
            i.name = field(0).trimmingCharacters(in:.whitespacesAndNewlines)
            i.login = field(1)
            i.password = field(2)
            i.site = field(3).trimmingCharacters(in:.whitespacesAndNewlines)
            if i.name.isEmpty { i.name = i.site }
            i.note = field(4)
            i.info.tags = Item.tags(from:field(5))
            if !field(6).isEmpty { i.info.seed = field(6) }
            i.star = ["1","true","yes","是"].contains(field(7).lowercased())
            i.category = "导入账户"
            guard i.missing == nil else { invalid += 1; continue }
            let identity = Identity(i)
            let bytes = Data(i.password.utf8)
            if let stored = seen[identity] {
                if stored == bytes { skipped += 1 } else { conflicts += 1 }
            } else {
                seen[identity] = bytes
                added.append(i)
            }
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

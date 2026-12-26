import Foundation

public struct SessionQueries {
    public private(set) var entries: [String] = []
    public init() {}
    public mutating func record(_ text: String) {
        let term = text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !term.isEmpty, term.count <= 128 else { return }
        entries.removeAll { $0.caseInsensitiveCompare(term) == .orderedSame }
        entries.insert(term,at:0)
        if entries.count > 8 { entries.removeLast() }
    }
}

public enum NameSearch {
    static func keys(_ name:String, cache:inout [String:String]) -> String {
        let runs = name.unicodeScalars.split { !$0.properties.isIdeographic }
        var output = [String]()
        for run in runs {
            let source = String(String.UnicodeScalarView(run))
            if let saved = cache[source] { output.append(saved); continue }
            guard let latin = source.applyingTransform(.mandarinToLatin,reverse:false) else { continue }
            let parts = latin.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"en_US_POSIX"))
                .split(whereSeparator:{ !$0.isLetter })
            let key = parts.joined() + " " + String(parts.compactMap { $0.first })
            if cache.count < 2048 { cache[source] = key }
            output.append(key)
        }
        return output.joined(separator:" ")
    }
    public static func phonetic(_ name:String) -> String {
        var cache = [String:String]()
        return keys(name,cache:&cache)
    }
    public static func fuzzy(_ word:String, in name:String) -> Bool {
        guard (2...64).contains(word.count) else { return false }
        let needle = Array(word)
        let hay = Array(name.prefix(256).folding(options:[.caseInsensitive,.diacriticInsensitive,.widthInsensitive],locale:Locale.current))
        var n = 0
        for ch in hay where ch == needle[n] {
            n += 1
            if n == needle.count { return true }
        }
        guard needle.count >= 4, abs(hay.count - needle.count) <= 1 else { return false }
        var i = 0, j = 0, skipped = false
        while i < needle.count && j < hay.count {
            if needle[i] == hay[j] { i += 1; j += 1; continue }
            if skipped { return false }
            skipped = true
            if needle.count >= hay.count { i += 1 }
            if hay.count >= needle.count { j += 1 }
        }
        return true
    }
}

extension Catalog {
    // Narrow only a complete, untruncated result of the same scope and sort.
    public func narrowed(from rows:[Item], previous:String, query:String) -> [Item]? {
        guard previous.utf8.count >= 2, query.utf8.count > previous.utf8.count,
              query.utf8.starts(with:previous.utf8), query.utf8.allSatisfy({
                  (97...122).contains($0) || (48...57).contains($0)
              }) else { return nil }
        return rows.filter { value in
            guard let n = byID[value.id] else { return false }
            return contains(query,at:n)
        }
    }
}

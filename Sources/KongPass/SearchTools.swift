import SwiftUI
import VaultCore

struct SearchHistoryMenu: View {
    @ObservedObject var s:Store
    @Binding var text:String
    var body: some View {
        Menu {
            Toggle("记住本次解锁的搜索",isOn:$s.keepSearches)
            if s.keepSearches {
                Divider()
                if s.searches.entries.isEmpty { Text("暂无记录") }
                ForEach(s.searches.entries,id:\.self) { term in
                    Button { text = term } label: { Text(verbatim:term) }
                }
                Button("清空记录") { s.clearSearches() }.disabled(s.searches.entries.isEmpty)
            }
        } label: {
            Image(systemName:s.keepSearches ? "clock.arrow.circlepath" : "clock")
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("最近搜索 · 锁定时清空")
    }
}

struct QueryOptions: View {
    @Binding var text:String
    private var kind:Binding<String> {
        Binding(get:{ parts.first { $0.hasPrefix("type:") } ?? "" },set:{ value in
            var list = parts.filter { !$0.hasPrefix("type:") }
            if !value.isEmpty { list.append(value) }
            text = list.joined(separator:" ")
        })
    }
    private let options = ["is:pin","is:star","has:file","has:otp","has:expiry"]
    private let titles = ["置顶","收藏","有附件","有验证码","有到期日"]
    private var parts: [String] { text.split(whereSeparator:{ $0.isWhitespace }).map(String.init) }
    private func toggle(_ word:String) -> Binding<Bool> {
        Binding(get:{ parts.contains(word) },set:{ enabled in
            var list = parts.filter { $0 != word }
            if enabled { list.append(word) }
            text = list.joined(separator:" ")
        })
    }
    var body: some View {
        VStack(alignment:.leading,spacing:13) {
            Text("组合筛选").font(.title3.bold())
            Picker("项目类型",selection:kind) {
                Text("全部类型").tag("")
                ForEach(Kind.allCases,id:\.self) { item in Text(item.title).tag("type:" + item.rawValue) }
                ForEach([AssetFamily.academic,.mail,.device,.subscription],id:\.self) { group in
                    Text(group.rawValue).tag("type:" + group.rawValue)
                }
            }
            LazyVGrid(columns:[GridItem(.flexible(),alignment:.leading),GridItem(.flexible(),alignment:.leading)],alignment:.leading) {
                ForEach(options.indices,id:\.self) { n in
                    Toggle(titles[n],isOn:toggle(options[n]))
                }
            }
            Divider()
            Text("多个条件同时生效，用空格分隔。").font(.headline)
            Text("name:名称　user:用户名　site:网站\ntag:标签　category:分类")
            Text("名称支持拼音和首字母，如 shanghai、sh。输入 ~教育 可匹配名称中依次出现的字。").foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Button("清除筛选和搜索") { text = "" }
        }.padding(18).frame(width:330)

    }
}

struct HitLabel: View {
    let value:String
    let query:String
    @Environment(\.colorScheme) private var scheme
    var body: some View { Text(attributed) }
    private var attributed: AttributedString {
        var result = AttributedString(value)
        guard !query.isEmpty else { return result }
        let tint = Color.yellow.opacity(scheme == .dark ? 0.28 : 0.42)
        for word in query.split(whereSeparator:{ $0.isWhitespace }).prefix(6) {
            let raw = word.split(separator:":",maxSplits:1).last.map(String.init) ?? ""
            if raw.isEmpty { continue }
            let token = raw.hasPrefix("~") ? String(raw.dropFirst()) : raw
            guard !token.isEmpty else { continue }
            if let range = result.range(of:token,options:[.caseInsensitive,.diacriticInsensitive,.widthInsensitive]) {
                result[range].backgroundColor = tint
                result[range].underlineStyle = Text.LineStyle(pattern:.solid)
            } else if raw.hasPrefix("~") && NameSearch.fuzzy(token.lowercased(),in:value) {
                result.backgroundColor = tint
            } else if token.utf8.count >= 2 && token.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) }) &&
                        NameSearch.phonetic(value).contains(token.lowercased()) {
                result.backgroundColor = tint
            }
        }
        return result
    }
}

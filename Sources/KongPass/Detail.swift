import SwiftUI
import VaultCore

struct Detail: View {
    @ObservedObject var s: Store
    let item: Item
    let edit: () -> Void
    let favorite: () -> Void
    let delete: () -> Void
    @State private var reveal = false
    func field(_ label: String, _ value: String, secret: Bool = false) -> some View {
        HStack {
            VStack(alignment:.leading,spacing:6) {
                Text(label).font(.caption).foregroundStyle(.secondary)
                Text(verbatim: secret && !reveal ? "••••••••••••" : value)
                    .font(.system(.body, design: secret ? .monospaced : .default))
            }
            Spacer()
            if secret {
                Button(reveal ? "隐藏" : "显示",systemImage:reveal ? "eye.slash" : "eye") { reveal.toggle() }
            }
            Button("复制" + label,systemImage:"doc.on.doc") { s.copy(value) }
        }.labelStyle(.iconOnly).buttonStyle(.borderless).padding(14)
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
                HStack {
                    VStack(alignment:.leading,spacing:6) {
                        Text(item.name).font(.title.bold())
                        Text(item.category).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("收藏",systemImage:item.star ? "star.fill" : "star", action:favorite)
                        .labelStyle(.iconOnly).foregroundStyle(.orange)
                    Button("编辑",action:edit).keyboardShortcut("e")
                }
                VStack(spacing:0) {
                    if !item.login.isEmpty { field("用户名",item.login); Divider() }
                    field("密码",item.password,secret:true)
                    if !item.site.isEmpty { Divider(); field("网站",item.site) }
                }.background(Color.secondary.opacity(0.08),in:RoundedRectangle(cornerRadius:14))
                if !item.note.isEmpty {
                    Text("备注").font(.caption).foregroundStyle(.secondary)
                    Text(verbatim:item.note)
                }
                Divider()
                Button("删除账户…",role:.destructive,action:delete).buttonStyle(.borderless)
            }.padding(30)
        }.task(id:reveal) {
            if reveal {
                try? await Task.sleep(for:.seconds(15))
                if !Task.isCancelled { reveal = false }
            }
        }
    }
}

struct Editor: View {
    @EnvironmentObject var s: Store
    @Environment(\.dismiss) var dismiss
    @State var item: Item
    let categories: [String]
    let save: (Item) -> Void
    @State private var length = 24
    var body: some View {
        VStack {
            Form {
                Section("登录账户") {
                    TextField("名称",text:$item.name)
                    TextField("用户名",text:$item.login)
                    SecureField("密码",text:$item.password)
                    HStack {
                        Stepper("长度  \(length)",value:$length,in:12...64)
                        Spacer()
                        Button("生成随机密码") { item.password = Item.generate(length) }
                    }
                    TextField("网站",text:$item.site)
                }
                Section("整理") {
                    HStack {
                        TextField("分类",text:$item.category)
                        Menu("选择") {
                            ForEach(categories,id:\.self) { c in Button(c) { item.category = c } }
                        }.fixedSize()
                    }
                    Toggle("收藏",isOn:$item.star)
                    TextField("备注",text:$item.note,axis:.vertical).lineLimit(3...7)
                }
            }.formStyle(.grouped)
            if !s.error.isEmpty { Text(s.error).foregroundStyle(.red) }
            HStack {
                Button("取消") { s.error = ""; dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("保存") {
                    item.name = item.name.trimmingCharacters(in:.whitespacesAndNewlines)
                    item.category = item.category.trimmingCharacters(in:.whitespacesAndNewlines)
                    if item.category.isEmpty { item.category = "个人" }
                    s.error = ""
                    save(item)
                }.keyboardShortcut(.defaultAction).disabled(item.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || item.password.isEmpty)
            }.padding()
        }.frame(width:490,height:560)
    }
}

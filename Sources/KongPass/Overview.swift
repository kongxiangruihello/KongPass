import SwiftUI
import VaultCore

struct Overview: View {
    let name: String
    let catalog: Catalog
    let filter: (String) -> Void
    let create: () -> Void
    let migrate: () -> Void
    private var audit: Audit { catalog.audit }
    private func metric(_ title:String,_ icon:String,_ count:Int,_ key:String,_ tint:Color) -> some View {
        Button { filter(key) } label: {
            VStack(alignment:.leading,spacing:8) {
                Image(systemName:icon).font(.title3).foregroundStyle(tint)
                Text(String(count)).font(.system(size:28,weight:.semibold,design:.rounded)).monospacedDigit()
                Text(title).font(.callout).foregroundStyle(.secondary)
            }.frame(maxWidth:.infinity,alignment:.leading).padding(14)
             .background(tint.opacity(0.085),in:RoundedRectangle(cornerRadius:14))
        }.buttonStyle(.plain)
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:22) {
                HStack(spacing:14) {
                    VStack(alignment:.leading,spacing:8) {
                        Text("孔钥    /    K O N G P A S S").font(.caption.weight(.semibold)).opacity(0.85)
                        Text(verbatim:name).font(.system(size:28,weight:.semibold,design:.serif)).lineLimit(2)
                        Text("本机加密存储    ·    ⌘ L 锁定").font(.callout)
                    }
                    Spacer()
                    Image(systemName:"lock.shield").font(.system(size:54,weight:.light)).opacity(0.85)
                }.foregroundStyle(.white).padding(20).background(
                    LinearGradient(colors:[Color(red:0.06,green:0.16,blue:0.24),Color(red:0.02,green:0.42,blue:0.43)],startPoint:.topLeading,endPoint:.bottomTrailing),
                    in:RoundedRectangle(cornerRadius:18))
                if !catalog.duplicates.isEmpty {
                    Button { filter("duplicates") } label: {
                        HStack {
                            Label("核对重复账户",systemImage:"square.on.square")
                            Spacer()
                            Text("\(catalog.duplicates.count) 项")
                            Image(systemName:"chevron.right")
                        }.padding(12).background(.indigo.opacity(0.09),in:RoundedRectangle(cornerRadius:12))
                    }.buttonStyle(.plain)
                }
                HStack(spacing:10) {
                    metric("全部项目","square.grid.2x2.fill",catalog.items.count,"*",.teal)
                    metric("收藏","star.fill",catalog.counts["+",default:0],"+",.orange)
                    metric("含附件","paperclip",catalog.counts["files",default:0],"files",.indigo)
                }
                HStack {
                    Text("安全中心").font(.headline)
                    Spacer()
                    Text("\(audit.flagged.count) / \(audit.total) 个账户待检查").foregroundStyle(.secondary).font(.callout)
                }
                VStack(spacing:0) {
                    ForEach(["weak","reuse","site"],id:\.self) { key in
                        let count = key == "weak" ? audit.weak.count : key == "reuse" ? audit.reused.count : audit.review.count
                        Button { filter(key) } label: {
                            HStack(spacing:10) {
                                Image(systemName:count > 0 ? "exclamationmark.circle" : "checkmark.circle")
                                    .foregroundStyle(count > 0 ? Color.orange : Color.teal)
                                Text(key == "weak" ? "弱密码" : key == "reuse" ? "重复密码" : "需核对的网址")
                                Spacer()
                                Text(String(count)).monospacedDigit()
                                Image(systemName:"chevron.right").foregroundStyle(.secondary).font(.caption)
                            }.padding(13).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        if key != "site" { Divider().padding(.leading,40) }
                    }
                }.background(Color.secondary.opacity(0.07),in:RoundedRectangle(cornerRadius:14))
                VStack(alignment:.leading,spacing:8) {
                    HStack {
                        Text("加密附件").font(.headline)
                        Spacer()
                        Text(String(format:"%.1f / 32 MiB", Double(catalog.fileBytes)/1048576)).foregroundStyle(.secondary)
                    }
                    ProgressView(value:Double(catalog.fileBytes),total:Double(Attachment.combinedLimit))
                }
                HStack {
                    Button("新建账户",systemImage:"plus",action:create).buttonStyle(.borderedProminent)
                    Button("导入 CSV…",action:migrate)
                }
                Text("本机检查只覆盖密码长度、重复模式及网址格式。").font(.caption).foregroundStyle(.secondary)
            }.padding(28)
        }
    }
}

struct SearchHeader: View {
    @Binding var text: String
    @Binding var favorites: Bool
    let count: Int
    @FocusState private var focused: Bool
    var body: some View {
        VStack(spacing:10) {
            HStack(spacing:6) {
                Button("搜索",systemImage:"magnifyingglass") { focused = true }
                    .buttonStyle(.plain).labelStyle(.iconOnly).keyboardShortcut("f")
                TextField("名称、账号、标签",text:$text).textFieldStyle(.plain).focused($focused)
                if !text.isEmpty {
                    Button("清空",systemImage:"xmark.circle.fill") { text = ""; focused = true }
                        .buttonStyle(.plain).labelStyle(.iconOnly)
                }
            }.padding(9).background(Color.secondary.opacity(0.10),in:RoundedRectangle(cornerRadius:10))
            HStack {
                Text("\(count) 个项目").foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                Menu(favorites ? "收藏优先" : "名称排序") {
                    Picker("排序",selection:$favorites) {
                        Text("名称排序").tag(false)
                        Text("收藏优先").tag(true)
                    }
                }.menuStyle(.borderlessButton).fixedSize()
            }.font(.callout)
        }.padding(12)
    }
}

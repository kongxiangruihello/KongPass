import SwiftUI
import VaultCore

struct AccountStatus: View {
    @ObservedObject var s: Store
    let item: Item
    let edit: () -> Void

    private func badge(_ title:String,_ icon:String,_ color:Color) -> some View {
        Label(title,systemImage:icon).font(.caption.weight(.medium))
            .foregroundStyle(color).padding(.horizontal,9).padding(.vertical,6)
            .background(color.opacity(0.1),in:Capsule())
    }
    var body: some View {
        let others = s.catalog.alternatives(item)
        let weak = s.audit.ids(.weak,includingIgnored:true).contains(item.id)
        let reuse = s.audit.ids(.reuse,includingIgnored:true).contains(item.id)
        let code = s.audit.configured.contains(item.id)
        let invalid = s.audit.ids(.invalidOTP,includingIgnored:true).contains(item.id)
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("账户检查").font(.headline)
                Spacer()
                if !others.isEmpty {
                    Menu("切换同站账户（\(others.count)）") {
                        ForEach(others) { peer in
                            Button { s.requested = peer.id } label: {
                                Text(verbatim:(peer.isPinned ? "📌 " : "") + peer.login + " · " + peer.name + " · " + peer.category)
                            }
                        }
                    }.fixedSize()
                }
            }
            LazyVGrid(columns:[GridItem(.adaptive(minimum:110),alignment:.leading)],alignment:.leading) {
                badge(weak ? "弱密码" : "强度检查通过","key",weak ? .orange : .teal)
                badge(reuse ? "库内重复" : "库内未重复","square.on.square",reuse ? .orange : .teal)
                badge(code ? "已配验证码" : invalid ? "验证码异常" : "未记验证码","timer",code ? .teal : invalid ? .orange : .secondary)
            }
            if others.contains(where:{ AccountKey.similar(item,$0) }) {
                Text("同站有用户名仅大小写或空格不同的记录，可切换核对。这些记录不会自动合并。")
                    .foregroundStyle(.orange).font(.caption)
            }
            if let date = item.info.reviewOn {
                let due = s.catalog.reviewIDs.contains(item.id)
                HStack {
                    Label((due ? "待复核 · " : "复核日期 · ") + date.formatted(date:.abbreviated,time:.omitted),systemImage:"bell")
                        .foregroundStyle(due ? Color.orange : Color.secondary)
                    Spacer()
                    Button("调整提醒…",action:edit).controlSize(.small)
                }
            }
        }.padding(13).background(Color.secondary.opacity(0.055),in:RoundedRectangle(cornerRadius:14))
    }
}

struct SmartEditor: View {
    @ObservedObject var s: Store
    @State var rule: SmartFolder
    let finish: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var failed = false
    var body: some View {
        VStack(alignment:.leading,spacing:13) {
            Text("智能分类").font(.title2.bold())
            TextField("名称，最多 40 字",text:$rule.name)
            TextField("组合条件，例如 category:工作 has:otp",text:$rule.query)
            Text("用空格组合条件。支持 name:、user:、site:、tag:、category:、is:pin、is:star、has:file 和 has:otp。")
            Text("在全部项目中动态筛选，不移动原项目。规则仅加密保存在本机，最多 50 条。").foregroundStyle(.secondary)
            if rule.valid { Text("当前匹配 \(s.catalog.results(rule.query).count) 项").foregroundStyle(.teal) }
            if failed { Text("保存失败，请检查分类数量或稍后再试。").foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    var list = s.folders
                    if let index = list.firstIndex(where:{ $0.id == rule.id }) { list[index] = rule }
                    else { list.append(rule) }
                    if s.saveFolders(list) { finish(rule.key); dismiss() }
                    else { failed = true }
                }.keyboardShortcut(.defaultAction).disabled(!rule.valid)
            }
        }.textFieldStyle(.roundedBorder).padding(22).frame(width:440)
    }
}

struct SmartSection: View {
    @ObservedObject var s: Store
    @Binding var filter: String?
    @Binding var smart: SmartFolder?
    var body: some View {
        Section("智能分类") {
            ForEach(s.folders) { rule in
                Label { Text(verbatim:rule.name) } icon: { Image(systemName:"folder.badge.gearshape") }
                    .tag(rule.key)
                    .contextMenu {
                        Button("编辑条件…") { smart = rule }
                        Button("移除分类，保留项目",role:.destructive) {
                            if s.saveFolders(s.folders.filter { $0.id != rule.id }) {
                                if filter == rule.key { filter = "*" }
                            } else { s.message("未能移除分类，请稍后再试") }
                        }
                    }
            }
            Button("新建智能分类…",systemImage:"plus.circle") { smart = SmartFolder() }
                .buttonStyle(.plain).disabled(s.folders.count >= 50)
        }
    }
}

import SwiftUI
import VaultCore

struct BackupPicker: View {
    @ObservedObject var s: Store
    let done: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var file: URL?
    @State private var password = ""
    @State private var backup: BackupSelection?
    @State private var selected = Set<UUID>()
    @State private var query = ""
    @State private var working = false
    @State private var problem = ""
    @State private var confirming = false

    private func choose() {
        let panel = NSOpenPanel()
        panel.directoryURL = s.slot.folder
        panel.message = "选择加密备份，或从 History、Trash 目录选择旧版本。"
        let token = s.generation
        guard panel.runModal() == .OK, let url = panel.url, token == s.generation else { return }
        backup = nil; selected = []; query = ""; password = ""; problem = ""
        file = url
    }
    private func inspect() {
        guard let file, !working else { return }
        let token = s.generation, pass = password
        password = ""; working = true; problem = ""
        Task {
            defer { working = false }
            do {
                let result = try await Task.detached { try BackupSelection(file:file,password:pass) }.value
                s.tick()
                guard s.generation == token, s.box != nil else { return }
                backup = result
            } catch { problem = "无法打开，请核对文件和备份生成时的主密码。" }
        }
    }
    private func restore() async {
        s.tick()
        guard let backup, s.box != nil, !s.busy, !s.syncing else { return }
        do {
            let additions = try backup.additions(selected,current:s.catalog)
            guard let first = additions.first else { problem = "所选记录已存在，没有写入。"; return }
            guard await s.importAccounts(additions) else { problem = "未完成写入，请检查空间、容量和文件状态。"; return }
            done(first.id)
        } catch Failure.tooLarge { problem = "附件总量超过 32 MiB，请减少选择的项目。" }
        catch { problem = "来源文件已变化或无法读取，请重新选择。" }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Label("从备份找回项目",systemImage:"arrow.down.doc").font(.title2.bold())
            Text("目标为「\(s.slot.name)」。仅添加选中项，原记录和备份文件保持不变。")
            HStack {
                Button("选择加密备份…",action:choose)
                Text(file?.lastPathComponent ?? "支持旧主密码加密的备份、历史版本和回收站文件")
                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            if let backup {
                let rows = backup.records.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
                HStack {
                    TextField("按名称查找",text:$query).textFieldStyle(.roundedBorder)
                    Button("全选当前结果") { selected.formUnion(rows.map(\.id)) }
                    Button("清空选择") { selected.removeAll() }
                }
                List(rows) { item in
                    HStack {
                        Toggle(isOn:Binding(get:{ selected.contains(item.id) },set:{ yes in
                            if yes { selected.insert(item.id) } else { selected.remove(item.id) }
                        })) { Label(item.name,systemImage:item.info.type.symbol) }
                        Spacer()
                        switch backup.status(item,current:s.catalog) {
                        case .identical: Text("已存在 · 跳过").foregroundStyle(.secondary)
                        case .conflict: Text("有改动 · 另存副本").foregroundStyle(.orange)
                        case .newItem: Text("新增").foregroundStyle(.teal)
                        }
                    }.lineLimit(1)
                }.overlay { if rows.isEmpty { Text("没有匹配的项目").foregroundStyle(.secondary) } }
                Text("共 \(backup.records.count) 项，已选 \(selected.count) 项，含筛选后隐藏的选项。按项目编号比对。").font(.callout)
            } else {
                HStack {
                    SecureField("输入这份备份对应的主密码",text:$password).textFieldStyle(.roundedBorder)
                    Button("解锁预览",action:inspect).disabled(file == nil || password.isEmpty)
                    if working { ProgressView().controlSize(.small) }
                }
                Spacer()
                Text("改密前的整库副本以 BeforePassword 开头。若只需找回一项，可选择旧 Trash 目录里的单项文件。")
                    .foregroundStyle(.secondary)
            }
            if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("找回所选项目…") { confirming = true }.buttonStyle(.borderedProminent)
                    .disabled(selected.isEmpty || s.busy || s.syncing)
            }
        }.padding(24).frame(width:640,height:480).disabled(working).savingVault(s.saving)
        .alert("将所选 \(selected.count) 项导入「\(s.slot.name)」？",isPresented:$confirming) {
            Button("取消",role:.cancel) {}
            Button("备份并导入") { s.performEdit { await restore() } }
        } message: { Text("会跳过相同记录。恢复的旧账户可用于浏览器填充，也可能在下次手动同步时传到另一台 Mac。") }
    }
}

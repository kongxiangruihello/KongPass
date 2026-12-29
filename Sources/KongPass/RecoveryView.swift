import SwiftUI
import VaultCore

struct RecoveryView: View {
    @ObservedObject var s: Store
    let done: (UUID?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var area = Recovery.Area.trash
    @State private var entries: [Recovery.Entry] = []
    @State private var selection: URL?
    @State private var records: [Item] = []
    @State private var target: UUID?
    @State private var fingerprint: Data?
    @State private var problem = ""
    @State private var multiple = false
    @State private var deleting = false
    @State private var replacing = false
    @State private var single = false
    @State private var settings = false
    @State private var changes: VersionDiff?
    @State private var loading = false
    @State private var request = UUID()
    @State private var query = ""
    @State private var changedOnly = false
    private var visible: [Item] {
        records.filter { item in
            if changedOnly && area != .trash && s.catalog.item(item.id) != nil && changes?.changed.contains(item.id) != true { return false }
            return query.isEmpty || item.name.localizedStandardContains(query) || item.login.localizedStandardContains(query)
        }
    }
    private var entry: Recovery.Entry? { entries.first { $0.id == selection } }
    private func reload() {
        selection = nil
        preview()
        query = ""; changedOnly = false
        do { entries = try s.archive(area)?.list(area) ?? [] }
        catch { entries = []; problem = "无法读取本机备份目录。" }
    }
    private func preview() {
        records = []; target = nil; fingerprint = nil; problem = ""
        changes = nil; loading = false
        let ticket = UUID()
        request = ticket
        guard let entry, let archive = s.archive(area) else { return }
        let current = s.items, token = s.generation
        loading = true
        Task {
            defer { if request == ticket { loading = false } }
            do {
                let result = try await Task.detached { () throws -> ([Item],Data,VersionDiff?) in
                    let (items,hash) = try archive.read(entry)
                    return (items,hash,entry.area == .trash ? nil : VersionDiff(backup:items,current:current))
                }.value
                guard token == s.generation, ticket == request, entry.id == selection else { return }
                records = result.0
                fingerprint = result.1
                changes = result.2
                if visible.count == 1 { target = visible.first?.id }
            } catch {
                if request == ticket { problem = "备份无法解密或已移动。未更改当前库。" }
            }
        }
    }
    private func apply(whole: Bool = false, purge: Bool = false, overwrite:Bool = false) async {
        s.tick()
        guard let archive = s.archive(area), let entry, entry.area == area, let fingerprint, !s.syncing, !s.busy, !s.updating else { return }
        do {
            if purge {
                try archive.purge(entry,matching:fingerprint)
                reload()
                return
            }
            let (old,_) = try archive.read(entry,matching:fingerprint)
            let next: [Item]
            if whole && area != .trash { next = old }
            else if let item = old.first(where:{ $0.id == target }) {
                guard visible.contains(where:{ $0.id == item.id }) else { return }
                if overwrite && area != .trash { next = try VersionDiff.replace(item,in:s.items) }
                else { next = Recovery.insert(item,into:s.items) }
            } else { return }
            guard await s.save(next,restoring:true) else { problem = s.error; s.error = ""; return }
            s.clear()
            if area == .trash {
                do { try archive.purge(entry,matching:fingerprint) }
                catch { s.message("恢复成功，回收站仍保留副本。"); done(next.last?.id); return }
            }
            s.message(whole ? "已恢复 \(next.count) 条记录" : "已恢复项目")
            done(whole ? nil : overwrite ? target : next.last?.id)
        } catch { problem = "文件已变化或无法访问，请重新选择。" }
    }
    private var timeline: some View {
            HStack(spacing:12) {
                List(entries,selection:$selection) { e in
                    HStack {
                        Image(systemName:selection == e.id ? "circle.inset.filled" : "circle").foregroundStyle(.teal)
                        VStack(alignment:.leading) {
                            Text(e.date,format:.dateTime.year().month().day()).font(.headline)
                            Text(e.date,format:.dateTime.hour().minute().second()).monospacedDigit()
                        }
                    }.padding(.vertical,3).tag(e.id)
                }.overlay {
                    if entries.isEmpty { Text(area == .trash ? "回收站为空" : area == .automatic ? "无可用自动备份，请检查设置或目录" : "暂无历史版本").foregroundStyle(.secondary) }
                }.frame(width:248)
                List(visible,selection:$target) { item in
                    VStack(alignment:.leading,spacing:4) {
                        Label { Text(verbatim:item.name).lineLimit(1) } icon: { Image(systemName:item.info.type.symbol) }
                        if let changes {
                            if let current = s.catalog.item(item.id) {
                                if changes.changed.contains(item.id) {
                                    Text("已修改 · " + VersionDiff.fields(item,current)).font(.caption).foregroundStyle(.orange)
                                } else { Text("一致").font(.caption).foregroundStyle(.secondary) }
                            } else { Text("当前库已移除").font(.caption).foregroundStyle(.teal) }
                        }
                    }.tag(item.id)
                }.overlay {
                    if visible.isEmpty { Text(fingerprint == nil ? "从左侧选择时间查看项目" : "无匹配项目").foregroundStyle(.secondary) }
                }
            }.listStyle(.inset)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                DeskTitle(title:"备份与恢复",symbol:"clock.arrow.circlepath")
                Spacer()
                Button("自动备份设置…") { settings = true }
                Picker("查看",selection:$area) {
                    Text("回收站").tag(Recovery.Area.trash)
                    Text("历史版本").tag(Recovery.Area.history)
                    Text("自动备份").tag(Recovery.Area.automatic)
                }.labelsHidden().pickerStyle(.segmented).frame(width:280)
            }
            Text(area == .trash ? "回收站仅保存在本机。清除项目不会删除历史版本、导出备份或另一台 Mac 上的副本。" : area == .automatic ? "所选目录中的自动备份，按时间倒序。选择版本后验证并与当前库比较。" : "保留最近 10 次保存前的加密版本。恢复只改动本机，下次同步前请核对差异。")
                .foregroundStyle(.secondary)
            HStack {
                TextField("搜索备份中的名称或用户名",text:$query).textFieldStyle(.roundedBorder).frame(width:248)
                if loading { ProgressView().controlSize(.small) }
                if let changes {
                    Text("相对所选版本，当前库新增 \(changes.added) · 修改 \(changes.changed.count) · 移除 \(changes.missing)")
                        .font(.caption).monospacedDigit()
                    Spacer()
                    Toggle("只看差异",isOn:$changedOnly)
                }
            }
            timeline
            if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
            Text("共 \(records.count) 项 · 另存时若编号已存在，将创建副本。整库恢复不受搜索条件限制。").font(.caption)
            HStack {
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if area == .trash {
                    Button("批量恢复…") { multiple = true }.disabled(entries.isEmpty)
                    Button("永久清除此项…",role:.destructive) { deleting = true }.disabled(fingerprint == nil)
                } else {
                    Button("替换当前项…") { single = true }.disabled(target.map { changes?.changed.contains($0) != true } ?? true)
                    Button("恢复整个版本…") { replacing = true }.disabled(fingerprint == nil)
                }
                Button(area == .trash ? "恢复选中项目" : "另存选中项") { s.performEdit { await apply() } }.buttonStyle(.borderedProminent).disabled(target == nil)
            }
        }.padding(24).frame(width:790,height:510).background(Ink.page).savingVault(s.saving).tint(Ink.jade)
        .sheet(isPresented:$settings,onDismiss:{ reload() }) { BackupControls(s:s) }
        .onChange(of:query) { target = nil }
        .onChange(of:changedOnly) { target = nil }
        .alert("用历史记录替换当前项？",isPresented:$single) {
            Button("保存快照并替换",role:.destructive) { s.performEdit { await apply(overwrite:true) } }
            Button("取消",role:.cancel) {}
        } message: { Text("将替换同一编号的全部字段、密码历史与附件。其他项目保持原样。下次手动同步可能传递这次修改。") }
        .sheet(isPresented:$multiple) { RestoreMany(s:s) { id in multiple = false; done(id) } }
        .onAppear { reload() }
        .onChange(of:area) { _,_ in reload() }
        .onChange(of:selection) { _,_ in preview() }
        .alert("从回收站永久清除？",isPresented:$deleting) {
            Button("清除",role:.destructive) { s.performEdit { await apply(purge:true) } }
            Button("取消",role:.cancel) {}
        } message: { Text("此操作不可撤销。其他备份可能仍包含此项目。") }
        .alert("用这 \(records.count) 项替换本机的 \(s.items.count) 项？",isPresented:$replacing) {
            Button("备份并替换",role:.destructive) { s.performEdit { await apply(whole:true) } }
            Button("取消",role:.cancel) {}
        } message: { Text("会先保存当前库的加密版本。此版本之后的改动将从当前库移除。") }
    }
}


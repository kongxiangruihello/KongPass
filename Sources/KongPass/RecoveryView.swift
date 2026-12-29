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
    @State private var storage = false
    @State private var managing = false
    @State private var removePin = false
    @State private var pinnedSelection:URL?
    private var areaHelp:String {
        switch area {
        case .trash: return "回收站仅保存在本机。清除项目不会删除历史版本、导出备份或另一台 Mac 的副本。"
        case .automatic: return "当前备份目录中的自动备份。选择版本后验证并与本机库比较。"
        case .history: return "保留最近 10 次保存前的版本。选择「长期保留」另存一份独立加密副本。"
        case .pinned: return "本机长期副本按保留时间排列，不参与滚动清理。改密后旧副本仍需原主密码。"
        }
    }

    private func manage(_ removing:Bool) {
        s.tick()
        guard !managing, !s.busy, !s.syncing, !s.updating, let archive = s.recovery,
              let entry, entry.area == (removing ? .pinned : .history), let fingerprint else { return }
        let token = s.generation
        managing = true
        problem = ""
        Task {
            defer { managing = false }
            do {
                let result = try await Task.detached(priority:.utility) { () throws -> URL? in
                    if removing {
                        try archive.removePreserved(entry,matching:fingerprint)
                        return nil
                    }
                    return try archive.preserve(entry,matching:fingerprint).id
                }.value
                guard token == s.generation else { return }
                if let result { pinnedSelection = result; area = .pinned }
                else { reload() }
            } catch {
                if token == s.generation { problem = "操作未完成，请重新核对所选文件、目录权限与剩余空间。" }
            }
        }
    }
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
        if area == .pinned, let id = pinnedSelection {
            pinnedSelection = nil
            selection = id
        }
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
                            HStack {
                                Text(e.date,format:.dateTime.hour().minute().second()).monospacedDigit()
                                Text(ByteCountFormatter.string(fromByteCount:Int64(e.bytes),countStyle:.file))
                                    .foregroundStyle(.secondary)
                            }.font(.caption)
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
                Button("空间用量…") { storage = true }
                Button("自动备份设置…") { settings = true }
                Picker("查看",selection:$area) {
                    Text("回收站").tag(Recovery.Area.trash)
                    Text("历史版本").tag(Recovery.Area.history)
                    Text("长期保留").tag(Recovery.Area.pinned)
                    Text("自动备份").tag(Recovery.Area.automatic)
                }.labelsHidden().pickerStyle(.segmented).frame(width:340)
            }
            Text(areaHelp)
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
                    if area == .history {
                        Button("长期保留") { manage(false) }.disabled(fingerprint == nil)
                    } else if area == .pinned {
                        Button("删除副本…",role:.destructive) { removePin = true }.disabled(fingerprint == nil)
                    }
                    Button("替换当前项…") { single = true }.disabled(target.map { changes?.changed.contains($0) != true } ?? true)
                    Button("恢复整个版本…") { replacing = true }.disabled(fingerprint == nil)
                }
                Button(area == .trash ? "恢复选中项目" : "另存选中项") { s.performEdit { await apply() } }.buttonStyle(.borderedProminent).disabled(target == nil)
            }
        }.padding(24).frame(width:830,height:535).background(Ink.page).savingVault(s.saving).tint(Ink.jade)
        .disabled(managing).interactiveDismissDisabled(managing || s.saving)
        .overlay { if managing { ProgressView("正在核对副本…").padding().background(.regularMaterial) } }
        .sheet(isPresented:$storage,onDismiss:{ reload() }) { BackupSpace(s:s,area:$area) }
        .alert("永久删除所选长期副本？",isPresented:$removePin) {
            Button("取消",role:.cancel) {}
            Button("删除副本",role:.destructive) { manage(true) }
        } message: { Text("只删除所选长期副本。本机库、滚动历史和自动备份保持不变。此操作不可撤销。") }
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


private struct BackupSpace:View {
    @ObservedObject var s:Store
    @Binding var area:Recovery.Area
    @Environment(\.dismiss) private var dismiss
    @State private var rows:[Usage] = []
    @State private var scanning = false
    @State private var stamp:Date?
    private struct Usage:Identifiable {
        let area:Recovery.Area
        let count:Int
        let size:Int64
        let note:String?
        var id:String { area.rawValue }
        var title:String {
            switch area {
            case .automatic: return "自动备份"
            case .pinned: return "长期保留"
            case .history: return "历史版本"
            case .trash: return "回收站"
            }
        }
    }
    private func scan() async {
        guard !scanning, let local = s.recovery else { return }
        let token = s.generation
        let automatic = s.archive(.automatic)
        let configured = s.backupPlan != nil
        scanning = true
        defer { scanning = false }
        let result = await Task.detached(priority:.utility) {
            [Recovery.Area.history,.pinned,.trash,.automatic].map { kind -> Usage in
                guard let archive = kind == .automatic ? automatic : local else {
                    return Usage(area:kind,count:0,size:0,note:configured ? "目录不可用" : "未配置")
                }
                do {
                    let entries = try archive.list(kind)
                    return Usage(area:kind,count:entries.count,size:entries.reduce(Int64(0)) { $0 + Int64($1.bytes) },note:nil)
                } catch { return Usage(area:kind,count:0,size:0,note:"无法读取") }
            }
        }.value
        guard token == s.generation, !Task.isCancelled else { return }
        rows = result
        stamp = Date()
    }
    var body:some View {
        let total = rows.reduce(Int64(0)) { $0 + $1.size }
        VStack(alignment:.leading,spacing:16) {
            DeskTitle(title:"备份空间用量",symbol:"externaldrive.fill")
            HStack {
                Text(ByteCountFormatter.string(fromByteCount:total,countStyle:.file))
                    .font(.largeTitle.bold()).foregroundStyle(Ink.jade)
                Text("已统计 · " + String(rows.reduce(0) { $0 + $1.count }) + " 个文件").foregroundStyle(.secondary)
                Spacer()
                if scanning { ProgressView().controlSize(.small) }
            }
            ForEach(rows) { row in
                VStack(alignment:.leading,spacing:6) {
                    HStack {
                        Text(row.title).font(.headline).frame(width:90,alignment:.leading)
                        Text(row.note ?? String(row.count) + " 个文件")
                        Spacer()
                        Text(row.note == nil ? ByteCountFormatter.string(fromByteCount:row.size,countStyle:.file) : "—")
                        Button("查看") { area = row.area; dismiss() }.disabled(row.note != nil)
                    }
                    ProgressView(value:Double(row.size),total:Double(max(1,total))).tint(Ink.jade)
                }
            }
            Text("仅统计当前库可识别的副本文件大小，不含手动导出、旧密码副本和同步目录。云盘文件大小可能与本机占用不同。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack {
                if let stamp { Text(stamp.formatted()).font(.caption) }
                Spacer()
                Button("刷新") { Task { await scan() } }.disabled(scanning)
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(22).frame(width:500).background(Ink.page).task { await scan() }
    }
}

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
    private var entry: Recovery.Entry? { entries.first { $0.id == selection } }
    private func reload() {
        selection = nil
        preview()
        do { entries = try s.recovery?.list(area) ?? [] }
        catch { entries = []; problem = "无法读取本机备份目录。" }
    }
    private func preview() {
        records = []; target = nil; fingerprint = nil; problem = ""
        guard let entry, let archive = s.recovery else { return }
        do {
            let (items, hash) = try archive.read(entry)
            records = items
            fingerprint = hash
            if items.count == 1 { target = items[0].id }
        } catch { problem = "文件已损坏、已移走或不属于当前保险箱。" }
    }
    private func apply(whole: Bool = false, purge: Bool = false) {
        s.tick()
        guard let archive = s.recovery, let entry, let fingerprint, !s.syncing else { return }
        do {
            if purge {
                try archive.purge(entry,matching:fingerprint)
                reload()
                return
            }
            let (old,_) = try archive.read(entry,matching:fingerprint)
            let next: [Item]
            if whole && area == .history { next = old }
            else if let item = old.first(where:{ $0.id == target }) {
                next = Recovery.insert(item,into:s.items)
            } else { return }
            guard s.save(next,restoring:true) else { problem = s.error; s.error = ""; return }
            s.clear()
            if area == .trash {
                do { try archive.purge(entry,matching:fingerprint) }
                catch { s.message("恢复成功，回收站仍保留副本。"); done(next.last?.id); return }
            }
            s.message(whole ? "已恢复 \(next.count) 条记录" : "已恢复项目")
            done(whole ? nil : next.last?.id)
        } catch { problem = "文件已变化或无法访问，请重新选择。" }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Label("本机恢复",systemImage:"clock.arrow.circlepath").font(.title2.bold())
                Spacer()
                Picker("查看",selection:$area) {
                    Text("回收站").tag(Recovery.Area.trash)
                    Text("历史版本").tag(Recovery.Area.history)
                }.labelsHidden().pickerStyle(.segmented).frame(width:220)
            }
            Text(area == .trash ? "回收站仅保存在本机。清除项目不会删除历史版本、导出备份或另一台 Mac 上的副本。" : "保留最近 10 次保存前的加密版本。恢复只改动本机，下次同步前请核对差异。")
                .foregroundStyle(.secondary)
            HStack(spacing:12) {
                List(entries,selection:$selection) { e in
                    Label(e.date.formatted(date:.abbreviated,time:.standard),systemImage:area == .trash ? "trash" : "clock").tag(e.id)
                }.overlay {
                    if entries.isEmpty { Text(area == .trash ? "回收站为空" : "暂无历史版本").foregroundStyle(.secondary) }
                }.frame(width:248)
                List(records,selection:$target) { item in
                    Label(item.name,systemImage:item.info.type.symbol).lineLimit(1).tag(item.id)
                }.overlay {
                    if records.isEmpty { Text(fingerprint == nil ? "从左侧选择时间查看项目" : "此版本为空").foregroundStyle(.secondary) }
                }
            }.listStyle(.inset)
            if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
            Text("共 \(records.count) 项 · 恢复单项时，若原项目仍在库中，将另存为副本。").font(.caption)
            HStack {
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if area == .trash {
                    Button("批量恢复…") { multiple = true }.disabled(entries.isEmpty)
                    Button("永久清除此项…",role:.destructive) { deleting = true }.disabled(fingerprint == nil)
                } else {
                    Button("恢复整个版本…") { replacing = true }.disabled(fingerprint == nil)
                }
                Button("恢复选中项目") { apply() }.buttonStyle(.borderedProminent).disabled(target == nil)
            }
        }.padding(24).frame(width:720,height:480)
        .sheet(isPresented:$multiple) { RestoreMany(s:s) { id in multiple = false; done(id) } }
        .onAppear { reload() }
        .onChange(of:area) { _,_ in reload() }
        .onChange(of:selection) { _,_ in preview() }
        .alert("从回收站永久清除？",isPresented:$deleting) {
            Button("清除",role:.destructive) { apply(purge:true) }
            Button("取消",role:.cancel) {}
        } message: { Text("此操作不可撤销。其他备份可能仍包含此项目。") }
        .alert("用这 \(records.count) 项替换本机的 \(s.items.count) 项？",isPresented:$replacing) {
            Button("备份并替换",role:.destructive) { apply(whole:true) }
            Button("取消",role:.cancel) {}
        } message: { Text("会先保存当前库的加密版本。此版本之后的改动将从当前库移除。") }
    }
}

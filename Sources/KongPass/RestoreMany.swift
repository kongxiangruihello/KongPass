import SwiftUI
import VaultCore

struct RestoreMany: View {
    private struct Row: Identifiable {
        let entry: Recovery.Entry
        let digest: Data
        let name: String
        var id: URL { entry.id }
    }
    @ObservedObject var s: Store
    let done: (UUID?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var rows = [Row]()
    @State private var ids = Set<URL>()
    @State private var problem = ""
    @State private var loading = true
    @State private var confirming = false
    private func load() async {
        guard let archive = s.recovery else { return }
        let token = s.generation
        defer { loading = false }
        do {
            let entries = try archive.list(.trash)
            var unreadable = 0
            var list = [Row]()
            for (index,e) in entries.enumerated() {
                if index % 10 == 0 { await Task.yield() }
                guard !Task.isCancelled, token == s.generation else { return }
                do {
                    let (items,hash) = try archive.read(e)
                    if let item = items.first { list.append(Row(entry:e,digest:hash,name:item.name)) }
                } catch { unreadable += 1 }
            }
            rows = list
            if unreadable > 0 { problem = "\(unreadable) 个文件无法读取，已保留。" }
        } catch { problem = "回收站不可用。" }
    }
    private func restore() async {
        s.tick()
        guard let archive = s.recovery, !ids.isEmpty, !s.busy, !s.syncing else { return }
        let chosen = rows.filter { ids.contains($0.id) }
        do {
            var next = s.items
            var known = Set(next.map(\.id))
            var bytes = 0
            for row in chosen {
                bytes += try row.id.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? Box.limit
                guard bytes <= Box.limit else { throw Failure.tooLarge }
                let (items,_) = try archive.read(row.entry,matching:row.digest)
                guard var item = items.first else { throw Failure.invalid }
                if !known.insert(item.id).inserted {
                    item.id = UUID()
                    item.name += "（恢复副本）"
                    known.insert(item.id)
                }
                next.append(item)
            }
            guard chosen.count == ids.count, await s.save(next,restoring:true) else { s.error = ""; throw Failure.changed }
            var remaining = 0
            for row in chosen {
                do { try archive.purge(row.entry,matching:row.digest) } catch { remaining += 1 }
            }
            s.message("已恢复 \(chosen.count) 项" + (remaining == 0 ? "" : "，回收站还有 \(remaining) 份副本"))
            s.clear()
            done(next.last?.id)
        } catch { problem = "未能恢复。请检查文件变化和容量，或减少所选项目数。未清除回收站文件。" }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("批量恢复").font(.title2.bold())
                Spacer()
                Text("已选 \(ids.count) / \(rows.count)")
                Button("全选") { ids = Set(rows.map(\.id)) }
                Button("清空") { ids.removeAll() }
            }
            List(rows) { row in
                HStack {
                    Toggle(isOn:Binding(get:{ ids.contains(row.id) },set:{ yes in
                        if yes { ids.insert(row.id) } else { ids.remove(row.id) }
                    })) { Text(verbatim:row.name).lineLimit(1) }
                    Spacer()
                    Text(row.entry.date.formatted(date:.abbreviated,time:.standard)).foregroundStyle(.secondary)
                }
            }.overlay { if loading { ProgressView() } }
            if !problem.isEmpty { Text(problem).foregroundStyle(.orange) }
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("恢复所选项目…") { confirming = true }.disabled(ids.isEmpty)
            }
        }.frame(width:520,height:340).padding(20).savingVault(s.saving).task { await load() }
        .alert("恢复 \(ids.count) 项到「\(s.slot.name)」？",isPresented:$confirming) {
            Button("取消",role:.cancel) {}
            Button("恢复") { s.performEdit { await restore() } }
        } message: { Text("相同编号的项目另存为副本。写入成功后再移除对应回收站文件。") }
    }
}

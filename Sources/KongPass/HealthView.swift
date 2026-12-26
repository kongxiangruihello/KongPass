import SwiftUI
import VaultCore

struct HealthView: View {
    @ObservedObject var s:Store
    @Environment(\.dismiss) private var dismiss
    @State private var report:[String] = []
    @State private var checking = false
    @State private var revision:UUID?
    @State private var stamp:Date?
    private func check() async {
        guard !checking, let box = s.box, let data = s.snapshot else { return }
        checking = true
        defer { checking = false }
        report = []
        let items = s.catalog.items, file = s.file, plan = s.backupPlan
        let token = s.generation
        revision = s.catalog.revision
        let result = await Task.detached(priority:.utility) { () -> [String] in
            let root = file.deletingLastPathComponent()
            var lines = [String]()
            do {
                let count = try Health.inspect(file:file,snapshot:data,box:box,items:items)
                lines.append("通过 · 磁盘解密与当前 \(items.count) 项一致，\(count) 个附件结构正常")
            } catch { lines.append("注意 · 当前库核对失败，请保留原文件和备份，锁定后重查") }
            if PendingSave.pending(root) { lines.append("注意 · 发现未完成的保存，请在锁定页核对保存前版本") }
            do {
                let archive = Recovery(root:root,box:box)
                let entries = try archive.list(.history)
                var failed = 0
                for entry in entries.prefix(5) {
                    do { _ = try archive.read(entry) } catch { failed += 1 }
                }
                if entries.isEmpty { lines.append("提示 · 暂无历史快照") }
                else if failed > 0 { lines.append("注意 · 最近的历史快照中有 \(failed) 份无法读取") }
                else { lines.append("通过 · 共 \(entries.count) 份历史快照，最近 \(min(entries.count,5)) 份可解密") }
            } catch { lines.append("注意 · 历史目录无法读取") }
            if let plan, let last = plan.last {
                do {
                    try plan.checkLatest(box:box)
                    lines.append("通过 · 最近自动备份可解密，备份时间 " + last.formatted())
                } catch { lines.append("注意 · 最近自动备份缺失、发生变化或无法解密，请检查备份目录") }
                if plan.due(Date()) { lines.append("提示 · 已到下次备份时间") }
            } else { lines.append("提示 · 尚无自动备份验证记录") }
            return lines
        }.value
        guard token == s.generation else { return }
        stamp = Date()
        report = result
    }
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Label("保险箱健康",systemImage:"heart.text.square.fill").font(.title.bold()).foregroundStyle(Ink.jade)
            if checking { ProgressView("正在核对当前库与恢复点…") }
            else if revision != s.catalog.revision { Text("数据已变动，请重新检查。") }
            else {
                ForEach(report,id:\.self) { line in
                    Label(line,systemImage:line.hasPrefix("通过") ? "checkmark.circle" : "info.circle")
                        .foregroundStyle(line.hasPrefix("注意") ? Color.orange : Color.primary)
                }
                if let stamp { Text("检查时间 " + stamp.formatted()).foregroundStyle(.secondary) }
            }
            Divider()
            LabeledContent("定时备份",value:s.backupPlan?.enabled == true ? "已启用" : "已关闭")
            LabeledContent("更新独立验签",value:UpdatePublisher.pinnedKey == nil ? "未配置" : "已启用")
            Text("仅检查当前库、最近五份历史快照及最近一次登记的自动备份。不会替换保险箱。").font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("重新检查") { Task { await check() } }.disabled(checking)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(26).frame(width:560).task { await check() }
    }
}

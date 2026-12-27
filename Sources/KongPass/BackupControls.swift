import SwiftUI
import VaultCore

struct BackupControls: View {
    @ObservedObject var s: Store
    @Environment(\.dismiss) private var dismiss
    private func choose() {
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.canCreateDirectories = true
        picker.message = "选择备份目录。请与手动同步目录分开。更换目录后需要重新启用。"
        let token = s.generation
        guard picker.runModal() == .OK, let folder = picker.url, token == s.generation,
              folder != s.backupPlan?.folder else { return }
        s.configureBackup(BackupPlan(folder:folder))
    }
    private func change(_ update:(inout BackupPlan)->Void) {
        guard var plan = s.backupPlan else { return }
        update(&plan)
        s.configureBackup(plan)
        s.scheduledBackup()
    }
    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            DeskTitle(title:"自动加密备份",symbol:"externaldrive.badge.timemachine")
            Text("仅在 KongPass 运行且本库解锁时执行。错过的备份在下次解锁时补做一次。").foregroundStyle(.secondary)
            HStack {
                Button("选择目录…",action:choose)
                Text(verbatim:s.backupPlan?.folder.path ?? "尚未选择").lineLimit(2).truncationMode(.middle)
            }
            if let plan = s.backupPlan {
                Picker("备份间隔",selection:Binding(get:{ plan.hours },set:{ n in change { $0.hours = n } })) {
                    Text("每小时").tag(1)
                    Text("每 6 小时").tag(6)
                    Text("每天").tag(24)
                    Text("每周").tag(168)
                }.pickerStyle(.segmented)
                Toggle("分层保留（替代固定天数）",isOn:Binding(get:{ plan.tiered == true },set:{ value in change { $0.tiered = value } }))
                if plan.tiered == true {
                    Text("24 小时内全留，此后至 7 天每日一份、至 56 天每周一份、至 365 天每月一份。按 UTC 分组，验证后清理。").font(.callout).fixedSize(horizontal:false,vertical:true)
                } else {
                Picker("保留时间",selection:Binding(get:{ plan.days },set:{ n in change { $0.days = n } })) {
                    ForEach([7,30,90,365],id:\.self) { n in Text("\(n) 天").tag(n) }
                }.pickerStyle(.segmented)
                }
                Text("新备份核对并解密成功后，才清理本机在此目录登记且内容未变的过期自动备份。关闭后保留已有文件。").font(.callout)
                Toggle("启用自动备份",isOn:Binding(get:{ plan.enabled },set:{ enabled in change { $0.enabled = enabled } }))
                if let last = plan.last { Text("上次验证通过 · " + last.formatted()).foregroundStyle(.secondary) }
                if !s.backupStatus.isEmpty { Text(s.backupStatus) }
            }
            HStack {
                if s.copyingBackup { ProgressView().controlSize(.small) }
                Button("立即备份并验证") { s.scheduledBackup(force:true) }.disabled(s.backupPlan?.enabled != true)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width:510).background(Ink.page).tint(Ink.jade).disabled(s.copyingBackup)
    }
}

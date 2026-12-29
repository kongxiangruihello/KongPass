import SwiftUI
import VaultCore

struct VaultMenu: View {
    @ObservedObject var s: Store
    @State private var managing = false
    @State private var naming = false
    @State private var name = ""
    var body: some View {
        Menu {
            ForEach(VaultSlot.available()) { slot in
                Button { s.select(slot) } label: {
                    Label(slot.name,systemImage:slot.id == s.slot.id ? "checkmark.circle.fill" : "lock.rectangle")
                }
            }
            Divider()
            Button("保险箱管理…",systemImage:"tray.2") { managing = true }
            Button("添加保险箱…",systemImage:"plus") { name = ""; naming = true }
        } label: {
            Label(s.slot.name,systemImage:"square.stack.3d.up.fill").lineLimit(1)
        }.disabled(s.busy || s.syncing || s.updating)
        .sheet(isPresented:$managing) { VaultManager(s:s) }
        .alert("添加本机保险箱",isPresented:$naming) {
            TextField("保险箱名称",text:$name)
            Button("取消",role:.cancel) {}
            Button("继续") {
                do { s.select(try VaultSlot.create(name)) }
                catch { s.error = "名称重复、长度超过 32 字或无法建立目录。" }
            }.disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
        } message: {
            Text("名称在锁定时可见，请勿填写敏感信息。继续后会锁定当前库，您可设置独立主密码或从备份恢复。")
        }
    }
}

struct PasswordSheet: View {
    @ObservedObject var s: Store
    @Environment(\.dismiss) private var dismiss
    @State private var current = ""
    @State private var next = ""
    @State private var repeatPass = ""
    @State private var failed = false
    @State private var confirmed = false
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Label("修改主密码",systemImage:"key.fill").font(.title2.bold())
            Text(verbatim:s.slot.name).foregroundStyle(.secondary)
            SecureField("当前主密码",text:$current)
            SecureField("新主密码，至少 12 个字符",text:$next)
            SecureField("再次输入新主密码",text:$repeatPass)
            if !repeatPass.isEmpty && !next.utf8.elementsEqual(repeatPass.utf8) { Text("两次新密码不一致").foregroundStyle(.red) }
            if !next.isEmpty && next == current { Text("请使用不同的新密码。").foregroundStyle(.orange) }
            Text("仅更新本机当前库。先保存旧密码加密的 BeforePassword 备份。旧备份、原有历史、回收站和云端副本仍可用旧密码读取。")
            Text("改密后自动锁定，请重新配置 Touch ID。若有另一台 Mac，请先完成同步，再用新库备份和新的空文件夹重新配对。")
                .foregroundStyle(.secondary)
            Toggle("我已了解旧副本仍需旧密码",isOn:$confirmed)
            if s.migrationBlocked { Text("本机保护设置、模板或智能分类未能完整读取。已暂停改密，原配置保留。").foregroundStyle(.orange) }
            if failed { Text("未完成改密。请检查当前密码、磁盘空间或文件变更。").foregroundStyle(.red) }
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if s.busy { ProgressView().controlSize(.small) }
                Button("备份并修改") {
                    let old = current, fresh = next
                    current = ""; next = ""; repeatPass = ""
                    Task { failed = !(await s.changePassword(old,fresh)) }
                }.buttonStyle(.borderedProminent)
                    .disabled(s.migrationBlocked || !confirmed || current.isEmpty || next.count < 12 || current == next || !next.utf8.elementsEqual(repeatPass.utf8))
            }
        }.textFieldStyle(.roundedBorder).padding(26).frame(width:470)
        .disabled(s.busy || s.syncing || s.updating).interactiveDismissDisabled(s.busy)
    }
}

struct WelcomePanel: View {
    @ObservedObject var s: Store
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            VaultCover(name:s.slot.name,expanded:true)
            HStack(spacing:12) {
                Text(s.exists ? "快速操作" : "初次使用").font(Ink.heading).foregroundStyle(Ink.type)
                Rectangle().fill(Ink.rule).frame(height:1)
            }
            if !s.exists {
                Label("设置独立主密码，或从备份迁入",systemImage:"1.circle")
                Label("先用模拟账户检查登录和恢复",systemImage:"2.circle")
                Label("导出加密备份并在锁定页验证",systemImage:"3.circle")
            } else {
                Label("选择要解锁的保险箱",systemImage:"square.stack.3d.up")
                Label("快速访问    " + (s.shortcutReady ? Shortcut.label(UserDefaults.standard.integer(forKey:"quickKey")) : "菜单栏"),systemImage:"bolt")
                Label("立即锁定    ⌘ L",systemImage:"lock")
            }
            Text("保险箱名称在锁定时可见。建议提前制作应急备份。").font(.callout).foregroundStyle(.secondary)
            if !s.gateNotice.isEmpty { Text(s.gateNotice).foregroundStyle(.teal) }
        }.frame(width:374,alignment:.leading).tint(Ink.jade)
    }
}

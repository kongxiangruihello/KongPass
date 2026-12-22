import SwiftUI
import VaultCore

struct Preferences: View {
    @ObservedObject var s: Store
    @ObservedObject var updates: Updates
    @AppStorage("automaticUpdates") private var automatic = false
    var body: some View {
        Form {
            Section {
                LabeledContent("Touch ID", value: s.box == nil ? "保险箱已锁定" : s.biometric ? "已启用" : "未启用")
                if s.box == nil {
                    Text("请先用主密码解锁保险箱，再配置指纹。")
                } else {
                    if let problem = Finger.problem { Text(problem).foregroundStyle(.secondary) }
                    HStack {
                        Button(s.biometric ? "重新验证并配置" : "验证指纹并启用") { s.configureTouch() }
                            .disabled(Finger.problem != nil)
                        if s.biometric { Button("关闭指纹解锁") { s.configureTouch(remove:true) } }
                    }.disabled(s.busy)
                    if !s.touchStatus.isEmpty { Text(s.touchStatus) }
                }
            } header: { Label("指纹解锁",systemImage:"touchid") }
            footer: { Text("本机所有已登记指纹均可解锁。指纹变化后请使用主密码重新配置。") }
            BrowserSettings()
            Section {
                LabeledContent("快速访问",value:s.shortcutReady ? "⇧⌘ 空格" : "快捷键不可用，请使用菜单栏")
                LabeledContent("当前版本",value:Updates.current)
                Toggle("每天首次启动时检查更新",isOn:$automatic)
                Button("检查更新…") { updates.check(s) }.disabled(updates.busy || s.busy)
                if !updates.status.isEmpty { Text(updates.status) }
            } header: { Label("软件更新",systemImage:"arrow.triangle.2.circlepath") }
            footer: { Text("仅向 GitHub 请求版本及安装包。安装前会请求确认并锁定保险箱。") }
        }.formStyle(.grouped).frame(width:540,height:610)
    }
}

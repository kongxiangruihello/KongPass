import SwiftUI
import VaultCore

struct Preferences: View {
    @ObservedObject var s: Store
    @ObservedObject var updates: Updates
    @AppStorage("automaticUpdates") private var automatic = false
    @AppStorage("idleMinutes") private var minutes = 5
    @AppStorage("clearSeconds") private var seconds = 30
    @AppStorage("quickKey") private var shortcut = 0
    @State private var conflict = false
    @State private var tab = 0
    private func section(_ n:Int,_ title:String,_ icon:String) -> some View {
        Button { tab = n } label: {
            HStack {
                Image(systemName:icon).frame(width:20)
                Text(title)
                Spacer(minLength:0)
            }.font(.body.weight(tab == n ? .semibold : .regular)).padding(10)
             .foregroundStyle(tab == n ? Ink.jade : Ink.type)
             .background(tab == n ? Ink.paper : Color.clear,in:RoundedRectangle(cornerRadius:10))
             .contentShape(Rectangle())
        }.buttonStyle(DeskButton()).accessibilityAddTraits(tab == n ? .isSelected : [])
    }
    var body: some View {
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:6) {
                KeyTile(side:38)
                Text("设置").font(Ink.heading).foregroundStyle(Ink.type).padding(.bottom,18)
                section(0,"安全与隐私","lock.shield")
                section(1,"浏览器与快捷键","keyboard")
                section(2,"软件更新","arrow.triangle.2.circlepath")
                Spacer()
                Text("KONGPASS  " + Updates.current).tracking(1).font(.caption2).foregroundStyle(.secondary)
            }.padding(15).frame(width:190).background(Ink.rail)
            Divider()
            VStack(spacing:0) {
                DeskTitle(title:["安全与隐私","浏览器与快捷键","软件更新"][tab],symbol:["lock.shield","keyboard","arrow.down.circle"][tab])
                    .padding(18)
                Divider()
                Form {
                    if tab == 0 { protection }
                    else if tab == 1 { connections }
                    else { software }
                }.formStyle(.grouped).scrollContentBackground(.hidden).id(tab)
            }
        }.background(Ink.page).tint(Ink.jade).frame(width:752,height:610)
    }
    @ViewBuilder private var protection: some View {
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
            footer: { Text("启用后，打开此保险箱时优先使用 Touch ID。本机所有已登记指纹均可解锁。指纹变化后请使用主密码重新配置。") }
            Section {
                Picker("闲置后锁定",selection:$minutes) {
                    ForEach(Privacy.minutes,id:\.self) { n in Text("\(n) 分钟").tag(n) }
                }
                Picker("复制后清除",selection:$seconds) {
                    ForEach(Privacy.seconds,id:\.self) { n in Text("\(n) 秒").tag(n) }
                }
            } header: { Label("自动保护",systemImage:"timer") }
            footer: { Text("锁定时立即清理本应用复制的内容。之后复制的其他内容会保留。") }
            Section {
                Toggle("记住本次解锁的搜索",isOn:$s.keepSearches)
                Button("清空最近搜索") { s.clearSearches() }.disabled(s.searches.entries.isEmpty)
            } header: { Label("搜索隐私",systemImage:"magnifyingglass") }
            footer: { Text("默认关闭。仅在内存中保留最近 8 条确认过的搜索词，关闭或锁定即清空。") }
    }
    @ViewBuilder private var connections: some View {
            BrowserSettings()
            Section {
                Picker("全局快速访问",selection:Binding(get:{ shortcut },set:{ n in
                    conflict = !Shortcut.shared.change(n)
                    if !conflict { s.shortcutReady = true; shortcut = n }
                })) {
                    ForEach(Shortcut.labels.indices,id:\.self) { n in Text(Shortcut.labels[n]).tag(n) }
                }
                if conflict { Text("无法注册该组合，原设置已保留。").foregroundStyle(.orange) }
                if !s.shortcutReady { Text("快捷键不可用，请更换组合或使用菜单栏。") }
            } header: { Label("快捷键",systemImage:"keyboard") }
            QuickSettings()
    }
    @ViewBuilder private var software: some View {
            Section {
                LabeledContent("当前版本",value:Updates.current)
                LabeledContent("独立签名验证",value:UpdatePublisher.pinnedKey == nil ? "未配置 · 使用 GitHub 摘要校验" : "已启用")
                if !updates.history.isEmpty {
                    DisclosureGroup("近期安装记录") {
                        ForEach(updates.history.indices,id:\.self) { n in Text(updates.history[n]).font(.caption) }
                    }
                }
                Toggle("每天首次启动时检查更新",isOn:$automatic)
                Button("检查更新…") { updates.check(s) }.disabled(updates.busy || s.busy)
                if !updates.status.isEmpty { Text(updates.status) }
            } header: { Label("软件更新",systemImage:"arrow.triangle.2.circlepath") }
            footer: { Text("仅向 GitHub 请求版本及安装包。安装前会请求确认并锁定保险箱。") }
    }
}

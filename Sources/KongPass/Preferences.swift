import SwiftUI
import VaultCore

struct Preferences: View {
    @ObservedObject var s: Store
    @ObservedObject var updates: Updates
    @AppStorage("automaticUpdates") private var automatic = false
    @AppStorage("idleMinutes") private var minutes = 5
    @AppStorage("clearSeconds") private var seconds = 30
    @AppStorage("quickKey") private var shortcut = 0
    @AppStorage("lockWhenHidden") private var lockWhenHidden = false
    private enum Method:String,Identifiable {
        case touch, mac
        var id:String { rawValue }
    }
    @State private var enrollment:Method?
    @Environment(\.controlActiveState) private var activeWindow
    @State private var recovery = false
    @State private var conflict = false
    @State private var tab = 0
    private func section(_ n:Int,_ title:String,_ icon:String) -> some View {
        Button { tab = n } label: {
            HStack {
                Image(systemName:icon).font(.system(size:14,weight:.semibold))
                    .foregroundStyle(Color.white).frame(width:27,height:27)
                    .background([Color.orange,.blue,.indigo,.green][n],in:RoundedRectangle(cornerRadius:7))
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
                section(0,"安全","lock.fill")
                section(3,"隐私","hand.raised.fill")
                section(1,"浏览器与快捷键","keyboard")
                section(2,"软件更新","arrow.triangle.2.circlepath")
                Spacer()
                Text("KONGPASS  " + Updates.current).tracking(1).font(.caption2).foregroundStyle(.secondary)
            }.padding(15).frame(width:190).background(Ink.rail)
            Divider()
            VStack(spacing:0) {
                DeskTitle(title:["安全","浏览器与快捷键","软件更新","隐私"][tab],symbol:["lock.shield","keyboard","arrow.down.circle","hand.raised"][tab])
                    .padding(18)
                Divider()
                Form {
                    if tab == 0 { protection }
                    else if tab == 1 { connections }
                    else if tab == 3 { privacy }
                    else { software }
                }.formStyle(.grouped).scrollContentBackground(.hidden).id(tab)
            }
        }.background(Ink.page).tint(Ink.jade).frame(width:790,height:654)
        .sheet(item:$enrollment) { method in Enrollment(s:s,mac:method == .mac) }
        .onAppear { s.refreshDeviceRule() }
        .onChange(of:activeWindow) { if activeWindow == .key { s.refreshDeviceRule() } }
        .sheet(isPresented:$recovery) { EmergencyView(s:s) }
        .onChange(of:s.generation) { enrollment = nil; recovery = false }
    }
    private var preset:String {
        if s.box == nil { return "已锁定" }
        switch (minutes, seconds, s.rule.days, lockWhenHidden) {
        case (60,60,0,false): return "方便"
        case (5,30,7,false): return "均衡"
        case (1,10,1,true): return "严格"
        default: return "自定"
        }
    }
    private func apply(_ idle:Int,_ clear:Int,_ days:Int,_ hide:Bool) {
        guard s.setInterval(days) else { return }
        minutes = idle
        seconds = clear
        lockWhenHidden = hide
        s.tick()
    }
    private func method(mac:Bool) -> some View {
        let active = mac ? s.macUnlock : s.biometric
        let problem = Finger.issue(mac:mac)
        return HStack {
            Toggle(mac ? "使用 Mac 密码解锁" : "使用触控 ID 解锁",isOn:Binding(get:{ active },set:{ enabled in
                if enabled { enrollment = mac ? .mac : .touch }
                else { s.configureTouch(remove:true,mac:mac) }
            })).toggleStyle(.checkbox).disabled(!active && problem != nil)
            Spacer()
            if active {
                Button("重新配置") { enrollment = mac ? .mac : .touch }.disabled(problem != nil)
            } else if problem != nil { Text("不可用").foregroundStyle(.secondary).help(problem ?? "") }
        }
    }
    @ViewBuilder private var protection:some View {
        Section {
            HStack {
                VStack(alignment:.leading,spacing:4) {
                    Text("应用解锁预设 · " + preset).font(.headline)
                    Text(s.slot.name).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Menu("选择预设") {
                    Button("方便 · 闲置 1 小时，不设主密码周期") { apply(60,60,0,false) }
                    Button("均衡 · 闲置 5 分钟，每 7 天验证") { apply(5,30,7,false) }
                    Button("严格 · 闲置 1 分钟，每天验证，隐藏即锁") { apply(1,10,1,true) }
                }.fixedSize().disabled(s.box == nil || s.busy || s.syncing || s.updating)
            }
        } footer: { Text("解锁方式与主密码周期仅限本机当前保险箱及其浏览器扩展。自动锁定和剪贴板设置适用于本机所有保险箱。") }
        Section {
            if s.box == nil {
                Text("请先解锁保险箱，再配置解锁方式和主密码周期。").foregroundStyle(.secondary)
            } else {
                method(mac:false)
                method(mac:true)
                Picker("要求输入主密码",selection:Binding(get:{ s.rule.days },set:{ _ = s.setInterval($0) })) {
                    Text("每次解锁").tag(-1)
                    ForEach([1,7,14,30],id:\.self) { days in Text("每 \(days) 天").tag(days) }
                    Text("不设周期").tag(0)
                }
                TimelineView(.periodic(from:.now,by:30)) { context in
                    if !s.rule.allows(at:context.date) {
                        Label("下次解锁需输入主密码，设备解锁与指纹恢复暂停。",systemImage:"lock.fill").foregroundStyle(.orange)
                    } else if !s.biometric && !s.macUnlock {
                        Text("当前只使用保险箱主密码。").foregroundStyle(.secondary)
                    } else if let date = s.rule.deadline {
                        LabeledContent("下次要求主密码",value:date.formatted(date:.abbreviated,time:.shortened))
                    } else {
                        Text("每次解锁仍需通过已启用的设备验证或输入主密码。").foregroundStyle(.secondary)
                    }
                }.font(.callout)
                if !s.touchStatus.isEmpty { Text(s.touchStatus).font(.callout) }
                Button("制作应急备份或演练恢复…") { recovery = true }.buttonStyle(.link)
            }
        } header: { Label("解锁",systemImage:"touchid") }
        footer: { Text("优先使用触控 ID。更换指纹后请重新配置。请妥善保管主密码及应急备份，KongPass 无法代您找回主密码。") }
        .disabled(s.busy || s.syncing || s.updating)
        Section {
            LabeledContent("锁屏、睡眠或切换用户时锁定") { Label("始终开启",systemImage:"checkmark.shield.fill").foregroundStyle(Ink.jade) }
            Toggle("隐藏 KongPass 时锁定",isOn:$lockWhenHidden).toggleStyle(.checkbox)
            Picker("应用闲置后自动锁定",selection:Binding(
                get:{ Privacy.timeout(minutes) },
                set:{ minutes = $0 }
            )) {
                ForEach(Privacy.options(current:minutes),id:\.self) { n in
                    Text(Privacy.idleLabel(n)).tag(n)
                }
            }.pickerStyle(.menu)
            if minutes == Privacy.never {
                Label("闲置时保险箱将保持解锁。离开前请按 ⌘L 锁定。",systemImage:"exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.orange)
            }
            Picker("复制后清除剪贴板",selection:$seconds) {
                ForEach(Privacy.seconds,id:\.self) { n in Text("\(n) 秒").tag(n) }
            }
        } header: { Label("自动锁定",systemImage:"timer") }
        footer: { Text("按 ⌘L 可立即锁定。锁定时清除 KongPass 复制的内容，保留您随后复制的其他内容。") }
    }
    @ViewBuilder private var privacy:some View {
            Section {
                Toggle("记住本次解锁的搜索",isOn:$s.keepSearches)
                Button("清空最近搜索") { s.clearSearches() }.disabled(s.searches.entries.isEmpty)
            } header: { Label("搜索隐私",systemImage:"magnifyingglass") }
            footer: { Text("默认关闭。仅在内存中保留最近 8 条确认过的搜索词，关闭或锁定即清空。") }
    }
    @ViewBuilder private var connections: some View {
            Section {
                Label("登录卡片 · 确认后尝试提交一次",systemImage:"person.crop.circle.badge.checkmark")
                Label("输入框钥匙与扩展面板 · 仅填写",systemImage:"key")
            } header: { Text("网页登录") }
            footer: { Text("遇到验证码、分步登录或无法确认的按钮时请手动继续。验证期间按 Esc 或关闭网页卡片可取消填表。") }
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

private struct Enrollment:View {
    @ObservedObject var s:Store
    let mac:Bool
    @State private var password = ""
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Label(mac ? "配置 Mac 密码解锁" : "配置触控 ID 解锁",systemImage:mac ? "desktopcomputer" : "touchid").font(.title2)
            Text(mac ? "知道此 Mac 用户登录密码的人将能解锁当前保险箱。Mac 密码仅在系统验证窗口中输入。" : "本机当前登记的所有指纹都将能解锁此保险箱。")
            SecureField("保险箱主密码",text:$password).textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("取消") { password = ""; dismiss() }.keyboardShortcut(.cancelAction)
                Button("继续验证") {
                    s.configureTouch(mac:mac,password:password)
                    password = ""
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(password.isEmpty || s.busy || s.box == nil)
            }
        }.padding(24).frame(width:410)
    }
}

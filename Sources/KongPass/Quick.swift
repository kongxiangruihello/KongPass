import SwiftUI
import Carbon.HIToolbox
import VaultCore

@MainActor final class Shortcut {
    static let shared = Shortcut()
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var action: (() -> Void)?
    func install(_ run: @escaping () -> Void) -> Bool {
        action = run
        if key != nil { return true }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        if handler == nil {
            guard InstallEventHandler(GetApplicationEventTarget(), { _,_,_ in
                DispatchQueue.main.async { Shortcut.shared.action?() }
                return noErr
            },1,&type,nil,&handler) == noErr else { return false }
        }
        return change(UserDefaults.standard.integer(forKey:"quickKey"))
    }
    static let labels = ["⇧⌘ 空格","⌃⌥ 空格","⌥⌘ K","⇧⌘ K","⌃⌥ K","⌃⌥ P","⇧⌘ P","⌥⌘ P"]
    static func label(_ n:Int) -> String { labels[labels.indices.contains(n) ? n : 0] }
    private var current: Int?
    private var serial: UInt32 = 0
    func change(_ index:Int) -> Bool {
        guard handler != nil else { return false }
        let options = [(kVK_Space,cmdKey | shiftKey),(kVK_Space,controlKey | optionKey),
                       (kVK_ANSI_K,optionKey | cmdKey),(kVK_ANSI_K,shiftKey | cmdKey),
                       (kVK_ANSI_K,controlKey | optionKey),(kVK_ANSI_P,controlKey | optionKey),
                       (kVK_ANSI_P,shiftKey | cmdKey),(kVK_ANSI_P,optionKey | cmdKey)]
        let n = options.indices.contains(index) ? index : 0
        if current == n { return true }
        var replacement: EventHotKeyRef?
        serial &+= 1
        guard RegisterEventHotKey(UInt32(options[n].0),UInt32(options[n].1),
            EventHotKeyID(signature:0x4B505353,id:serial),GetApplicationEventTarget(),0,&replacement) == noErr,
            let replacement else { return false }
        if let key, UnregisterEventHotKey(key) != noErr {
            UnregisterEventHotKey(replacement)
            return false
        }
        key = replacement
        current = n
        UserDefaults.standard.set(n,forKey:"quickKey")
        return true
    }
}

struct Tray: View {
    @ObservedObject var s: Store
    @Environment(\.openWindow) var open
    @Environment(\.dismiss) var dismiss
    @AppStorage("quickKey") private var shortcut = 0
    @State private var search = ""
    private func show(_ window:String) {
        dismiss()
        NSApp.activate(ignoringOtherApps:true)
        open(id:window)
    }
    private func entries(_ title:String,_ list:[Item]) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Text(title).font(.caption.bold()).foregroundStyle(.secondary)
            ForEach(list) { item in
                Button {
                    s.tick()
                    guard s.box != nil, s.catalog.item(item.id) != nil else { return }
                    s.requested = item.id
                    show("vault")
                } label: {
                    HStack {
                        SiteBadge(item:item,side:24)
                        Text(verbatim:item.name).lineLimit(1)
                        Spacer()
                        Image(systemName:"chevron.right").foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Image(systemName:"lock.shield.fill").font(.largeTitle).foregroundStyle(.teal)
                VStack(alignment:.leading) {
                    Text("孔钥").font(.system(.title2,design:.serif).bold())
                    Text(s.box == nil ? "已锁定" : s.slot.name).lineLimit(1).foregroundStyle(.secondary)
                }
                Spacer()
                Button(s.box == nil ? "打开并解锁" : "打开保险箱") { show("vault") }
            }.padding(12).background(.teal.opacity(0.1),in:RoundedRectangle(cornerRadius:12))
            Button {
                show("quick")
            } label: {
                HStack {
                    Label("快速访问",systemImage:"bolt.fill")
                    Spacer()
                    if s.shortcutReady { Text(Shortcut.label(shortcut)).monospaced() }
                }
            }.buttonStyle(.borderedProminent).tint(.teal)
            if s.box != nil {
                TextField("查找并打开项目",text:$search).textFieldStyle(.roundedBorder)
                if search.isEmpty {
                    let frequent = s.catalog.shortcuts(recent:s.recent.ids)
                    if !frequent.isEmpty { entries("置顶、收藏与最近使用",frequent) }
                } else {
                    let found = s.catalog.results(search,favorites:true,limit:7)
                    if found.isEmpty { Text("未找到项目").foregroundStyle(.secondary) }
                    else { entries(found.count > 6 ? "前 6 项 · 可继续缩小范围" : "匹配项目",Array(found.prefix(6))) }
                }
                Divider()
                HStack {
                    Button("生成密码") {
                        s.tick()
                        guard s.box != nil else { return }
                        show("vault")
                        s.generatorOpen = true
                    }
                    Button("清除复制内容") { s.clear() }
                    Spacer()
                    Button("锁定",systemImage:"lock") { s.lock() }
                }.controlSize(.small)
            }
            Divider()
            HStack {
                SettingsLink { Label("设置…",systemImage:"gearshape") }
                Spacer()
                Button("退出孔钥") { s.lock(); NSApp.terminate(nil) }
            }.buttonStyle(.plain).foregroundStyle(.secondary)
        }.padding(15).frame(width:320).onAppear { s.tick() }
        .onDisappear { search = "" }
        .onChange(of:s.generation) { search = "" }
    }
}

struct Quick: View {
    @ObservedObject var s: Store
    @Environment(\.openWindow) var open
    @Environment(\.dismissWindow) var dismiss
    @State private var query = ""
    @FocusState private var focused: Bool
    @State private var selected: UUID?
    @State private var options = false
    private func inspect(_ id:UUID) {
        s.tick()
        guard s.box != nil, s.catalog.item(id) != nil else { return }
        s.rememberQuery(query)
        s.requested = id
        open(id:"vault")
        dismiss(id:"quick")
    }
    func copy(_ value: String, _ id: UUID) {
        s.visit(id)
        s.rememberQuery(query)
        s.copy(value)
        dismiss(id:"quick")
        NSApp.hide(nil)
    }
    var body: some View {
        let results = s.catalog.results(query,favorites:true,limit:41)
        let hits = BrowserResults(Array(results.prefix(40)))
        let current = hits.selected(selected) ?? results.first
        VStack(spacing:10) {
            DeskTitle(title:"快速访问",symbol:"bolt.fill")
            if s.box == nil {
                Spacer()
                Image(systemName:"lock.shield").font(.largeTitle).foregroundStyle(.teal)
                Text(s.presenting ? "投影隐私模式" : "保险箱已锁定").font(Ink.heading)
                Button("前往解锁") { dismiss(id:"quick"); open(id:"vault") }.keyboardShortcut(.defaultAction)
                Spacer()
            } else {
                HStack {
                    Image(systemName:"magnifyingglass")
                    TextField("搜索名称、拼音、用户名或标签",text:$query)
                        .textFieldStyle(.plain).focused($focused)
                        .onKeyPress(.upArrow) { selected = hits.step(current?.id,direction:-1); return .handled }
                        .onKeyPress(.downArrow) { selected = hits.step(current?.id,direction:1); return .handled }
                        .onSubmit {
                            guard let i = current else { return }
                            if i.password.isEmpty { inspect(i.id) } else { copy(i.password,i.id) }
                        }
                    SearchHistoryMenu(s:s,text:$query)
                    Button("组合筛选",systemImage:"line.3.horizontal.decrease.circle") { options = true }
                        .labelStyle(.iconOnly).popover(isPresented:$options) { QueryOptions(text:$query) }
                    Button("锁定",systemImage:"lock") { s.lock() }.labelStyle(.iconOnly)
                }.font(.title3).padding(12).paperPanel()
                 .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(focused ? Ink.jade : Color.clear).allowsHitTesting(false))
                HStack {
                    Text(verbatim:s.slot.name).lineLimit(1)
                    Spacer()
                    Text(current?.password.isEmpty == false ? "↑ ↓ 选择　回车复制密码" : "↑ ↓ 选择　回车查看")
                    Button("⌘O 查看") { if let current { inspect(current.id) } }
                        .keyboardShortcut("o").disabled(current == nil)
                }.font(.caption).foregroundStyle(.secondary)
                Divider()
                ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing:8) {
                        ForEach(results.prefix(40)) { i in
                            HStack {
                                SiteBadge(item:i,side:34)
                                VStack(alignment:.leading) {
                                    HitLabel(value:i.name,query:query).font(.headline)
                                    HitLabel(value:i.login.isEmpty ? i.info.type.title : i.login,query:query).foregroundStyle(.secondary)
                                }.lineLimit(1)
                                Spacer()
                                if !i.login.isEmpty { Button("用户名") { copy(i.login,i.id) } }
                                if !i.password.isEmpty { Button("密码") { copy(i.password,i.id) } }
                                if let otp = OTP(i.info.seed ?? "") { Button("验证码") { copy(otp.code(),i.id) } }
                                Button("查看",systemImage:"arrow.up.right.square") {
                                    inspect(i.id)
                                }.labelStyle(.iconOnly)
                            }.padding(9).background(current?.id == i.id ? Ink.jade.opacity(0.12) : Ink.paper,in:RoundedRectangle(cornerRadius:10))
                            .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(current?.id == i.id ? Ink.jade : Ink.rule).allowsHitTesting(false)).id(i.id)
                        }
                        if results.count > 40 { Text("仅显示前 40 项，请缩小搜索范围").foregroundStyle(.secondary) }
                        if results.isEmpty { Text("没有匹配项目").foregroundStyle(.secondary) }
                    }
                }.onChange(of:current?.id) { _,id in if let id { proxy.scrollTo(id) } }
                }
            }
        }.padding(18).frame(width:620,height:450)
        .background(Ink.page).tint(Ink.jade)
        .onDisappear { query = ""; selected = nil; options = false }
        .onChange(of:query) { selected = nil }
        .onAppear { query = ""; selected = nil; focused = true }
        .onChange(of:s.generation) { query = ""; selected = nil }
        .onExitCommand { dismiss(id:"quick") }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didResignActiveNotification)) { _ in dismiss(id:"quick") }
    }
}

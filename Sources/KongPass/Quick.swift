import SwiftUI
import Carbon.HIToolbox
import VaultCore

@MainActor final class Shortcut {
    static let shared = Shortcut()
    private var key: EventHotKeyRef?
    private var second:EventHotKeyRef?
    private var secondAction:(() -> Void)?
    private var secondID:UInt32?
    func cancelSecond() {
        if let second { UnregisterEventHotKey(second) }
        second = nil
        secondAction = nil
        secondID = nil
    }
    func arm(_ run:@escaping () -> Void) -> Bool {
        cancelSecond()
        serial &+= 1
        guard handler != nil, RegisterEventHotKey(UInt32(kVK_ANSI_P),UInt32(cmdKey | controlKey | optionKey),
            EventHotKeyID(signature:0x4B505332,id:serial),GetApplicationEventTarget(),0,&second) == noErr else { return false }
        secondAction = run
        secondID = serial
        return true
    }
    private var handler: EventHandlerRef?
    private var action: (() -> Void)?
    func install(_ run: @escaping () -> Void) -> Bool {
        action = run
        if key != nil { return true }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        if handler == nil {
            guard InstallEventHandler(GetApplicationEventTarget(), { _,event,_ in
                var token = EventHotKeyID(signature:0,id:0)
                guard GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),
                    nil,MemoryLayout<EventHotKeyID>.size,nil,&token) == noErr else { return OSStatus(eventNotHandledErr) }
                let signature = token.signature, id = token.id
                guard signature == 0x4B505353 || signature == 0x4B505332 else { return OSStatus(eventNotHandledErr) }
                DispatchQueue.main.async {
                    let shortcut = Shortcut.shared
                    if signature == 0x4B505353 { shortcut.action?() }
                    else if shortcut.secondID == id { shortcut.secondAction?() }
                }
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
                        VStack(alignment:.leading) {
                            Text(verbatim:item.name).lineLimit(1)
                            if !item.login.isEmpty { Text(verbatim:item.login).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                        }
                        Spacer()
                        Image(systemName:"chevron.right").foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                if !item.password.isEmpty || !item.login.isEmpty {
                    HStack {
                        if !item.login.isEmpty { Button("用户名") { trayCopy(item.id,.login) } }
                        if !item.password.isEmpty { Button("密码") { trayCopy(item.id,.password) } }
                        if !item.login.isEmpty && !item.password.isEmpty { Button("连续复制") { trayCopy(item.id,.sequence) } }
                        if OTP(item.info.seed ?? "") != nil { Button("验证码") { trayCopy(item.id,.code) } }
                    }.controlSize(.mini)
                }
            }
        }
    }
    private func trayCopy(_ id:UUID,_ action:QuickAction) {
        if s.quickPerform(action,id:id) { dismiss() }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                KeyTile(side:37)
                VStack(alignment:.leading) {
                    Text("KongPass").font(.system(.title2,design:.serif).bold())
                    Text(s.box == nil ? "已锁定" : s.slot.name).lineLimit(1).foregroundStyle(.secondary)
                }
                Spacer()
                Button(s.box == nil ? "打开并解锁" : "打开保险箱") { s.requestUnlock(); show("vault") }
            }.padding(12).paperPanel(12)
            Button {
                show(s.quickDestination())
            } label: {
                HStack {
                    Label("快速访问",systemImage:"bolt.fill")
                    Spacer()
                    if s.shortcutReady { Text(Shortcut.label(shortcut)).monospaced() }
                }
            }.buttonStyle(.borderedProminent).tint(Ink.jade)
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
                ClipClock(s:s).font(.caption)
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
                Button("退出 KongPass") { s.lock(); NSApp.terminate(nil) }
            }.buttonStyle(.plain).foregroundStyle(.secondary)
        }.padding(15).frame(width:340).background(Ink.page).onAppear { s.tick() }
        .onDisappear { search = "" }
        .onChange(of:s.generation) { search = "" }
    }
}

extension Store {
    func quickPerform(_ action:QuickAction,id:UUID) -> Bool {
        tick()
        guard box != nil, let item = catalog.item(id) else { return false }
        switch action {
        case .password:
            guard !item.password.isEmpty else { return false }
            copy(item.password)
        case .login:
            guard !item.login.isEmpty else { return false }
            copy(item.login)
        case .sequence:
            guard !item.login.isEmpty, !item.password.isEmpty else { return false }
            copy(item.login,followedBy:id)
        case .code:
            guard let code = OTP(item.info.seed ?? "") else { return false }
            copyCode(code)
        case .open:
            guard let site = Site(item.site,saved:true), let url = URL(string:site.origin),
                  NSWorkspace.shared.open(url) else { return false }
        }
        guard action == .open || clip != nil else { return false }
        if action == .open { visit(id) } else { recordCopy(id) }
        return true
    }
}

struct Quick: View {
    @AppStorage("quickLayout") private var layout = QuickAction.defaults
    private func close() {
        if let web {
            if s.browserTask?.id == web.id { s.browserTask = nil }
        } else { dismiss(id:"quick") }
    }
    private func allowed(_ id:UUID) -> Bool {
        s.tick()
        guard s.box != nil, let item = s.catalog.item(id) else { return false }
        guard let web else { return true }
        return web.valid() && web.id == s.browserTask?.id && web.site.accepts(item)
    }
    private func run(_ action:QuickAction,_ id:UUID) {
        guard allowed(id), s.quickPerform(action,id:id) else { NSSound.beep(); return }
        if web == nil { s.rememberQuery(query) }
        close()
        if action != .open { NSApp.hide(nil) }
    }
    @ObservedObject var s: Store
    @Environment(\.openWindow) var open
    @Environment(\.dismissWindow) var dismiss
    var web:WebAction? = nil
    @State private var query = ""
    @FocusState private var focused: Bool
    @State private var selected: UUID?
    @State private var options = false
    private func inspect(_ id:UUID) {
        guard allowed(id) else { return }
        if web == nil { s.rememberQuery(query) }
        s.requested = id
        close()
        open(id:"vault")
    }
    private func controls(_ current:Item?) -> some View {
        HStack {
            ForEach(QuickAction.allCases,id:\.rawValue) { action in
                let key = QuickAction.validated(layout)[action.rawValue].uppercased()
                Button(action.title + " ⌘" + key) { if let current { run(action,current.id) } }
                    .disabled(!canPerform(action,current))
                    .help(action == .sequence ? "复制用户名，粘贴后按 ⌃⌥⌘P 复制密码" : action.title)
            }
        }.controlSize(.small)
    }
    private func canPerform(_ action:QuickAction,_ item:Item?) -> Bool {
        guard let item else { return false }
        switch action {
        case .login: return !item.login.isEmpty
        case .password: return !item.password.isEmpty
        case .sequence: return !item.login.isEmpty && !item.password.isEmpty
        case .code: return OTP(item.info.seed ?? "") != nil
        case .open: return Site(item.site,saved:true) != nil
        }
    }
    var body: some View {
        let results = s.catalog.quickRows(query,site:web?.site)
        let hits = BrowserResults(Array(results.prefix(40)))
        let current = hits.selected(selected) ?? results.first
        VStack(spacing:10) {
            if let web {
                HStack {
                    Label(web.site.origin,systemImage:"globe").font(.headline).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("关闭") { close() }
                }
            } else { DeskTitle(title:"快速访问",symbol:"bolt.fill") }
            if s.box == nil {
                Spacer()
                Image(systemName:"lock.shield").font(.largeTitle).foregroundStyle(.teal)
                Text(s.presenting ? "投影隐私模式" : "保险箱已锁定").font(Ink.heading)
                Button("前往解锁") { dismiss(id:"quick"); s.requestUnlock(); open(id:"vault") }.keyboardShortcut(.defaultAction)
                Spacer()
            } else {
                HStack {
                    Image(systemName:"magnifyingglass")
                    TextField(web == nil ? "搜索名称、拼音、用户名或标签" : "在匹配账户中搜索名称、拼音、用户名或分类",text:$query)
                        .textFieldStyle(.plain).focused($focused)
                        .onKeyPress(.upArrow) { selected = hits.step(current?.id,direction:-1); return .handled }
                        .onKeyPress(.downArrow) { selected = hits.step(current?.id,direction:1); return .handled }
                        .onSubmit {
                            guard let i = current else { return }
                            if i.password.isEmpty { inspect(i.id) } else { run(.password,i.id) }
                        }
                    if web == nil {
                    SearchHistoryMenu(s:s,text:$query)
                    Button("组合筛选",systemImage:"line.3.horizontal.decrease.circle") { options = true }
                        .labelStyle(.iconOnly).popover(isPresented:$options) { QueryOptions(text:$query) }
                    }
                    Button("锁定",systemImage:"lock") { s.lock() }.labelStyle(.iconOnly)
                }.font(.title3).padding(12).paperPanel()
                 .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(focused ? Ink.jade : Color.clear).allowsHitTesting(false))
                HStack {
                    Text(verbatim:s.slot.name).lineLimit(1)
                    Spacer()
                    Text(current?.password.isEmpty == false ? "↑ ↓ 选择　回车复制密码" : "↑ ↓ 选择　回车查看")
                    Button("查看详情") { if let current { inspect(current.id) } }.disabled(current == nil)
                }.font(.caption).foregroundStyle(.secondary)
                Divider()
                controls(current).frame(maxWidth:.infinity).padding(.vertical,8).background(Ink.rail,in:RoundedRectangle(cornerRadius:10))
                ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing:8) {
                        ForEach(results.prefix(40)) { i in
                            HStack {
                                SiteBadge(item:i,side:34)
                                if let web { Text(Site(i.site,saved:true) == web.site ? "主站" : "关联").font(.caption).foregroundStyle(Ink.jade) }
                                VStack(alignment:.leading) {
                                    HitLabel(value:i.name,query:query).font(.headline)
                                    HitLabel(value:i.login.isEmpty ? i.assetTitle : i.login,query:query).foregroundStyle(.secondary)
                                }.lineLimit(1)
                                Spacer()
                                if !i.login.isEmpty { Button("用户名") { run(.login,i.id) } }
                                if !i.password.isEmpty { Button("密码") { run(.password,i.id) } }
                                if OTP(i.info.seed ?? "") != nil { Button("验证码") { run(.code,i.id) } }
                                Button("查看",systemImage:"arrow.up.right.square") {
                                    inspect(i.id)
                                }.labelStyle(.iconOnly)
                            }.padding(10).background(current?.id == i.id ? Ink.jade.opacity(0.12) : Ink.paper,in:RoundedRectangle(cornerRadius:10))
                            .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(current?.id == i.id ? Ink.jade : Ink.rule).allowsHitTesting(false)).contentShape(Rectangle()).onTapGesture { selected = i.id }.id(i.id)
                        }
                        if results.count > 40 { Text("仅显示前 40 项，请缩小搜索范围").foregroundStyle(.secondary) }
                        if results.isEmpty { Text("没有匹配项目").foregroundStyle(.secondary) }
                    }
                }.onChange(of:current?.id) { _,id in if let id { proxy.scrollTo(id) } }
                }
            }
        }.padding(18).frame(width:680,height:495)
        .background(QuickKeys { key in
            guard s.box != nil, !options else { return false }
            if key == "l" { s.lock(); close(); return true }
            guard let n = QuickAction.validated(layout).firstIndex(of:key), let action = QuickAction(rawValue:n) else { return false }
            if let current { run(action,current.id) }
            return true
        })
        .background(Ink.page).tint(Ink.jade)
        .onDisappear { query = ""; selected = nil; options = false }
        .onChange(of:query) { selected = nil }
        .onAppear { query = ""; selected = nil; focused = true }
        .onChange(of:s.generation) { query = ""; selected = nil }
        .onExitCommand { close() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didResignActiveNotification)) { _ in close() }
    }
}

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
        return RegisterEventHotKey(UInt32(kVK_Space),UInt32(cmdKey | shiftKey),
            EventHotKeyID(signature:0x4B505353,id:1),GetApplicationEventTarget(),0,&key) == noErr
    }
}

struct Tray: View {
    @ObservedObject var s: Store
    @Environment(\.openWindow) var open
    var body: some View {
        Button("快速访问    ⇧⌘空格") { NSApp.activate(ignoringOtherApps:true); open(id:"quick") }
        Button(s.box == nil ? "打开并解锁" : "打开保险箱") { NSApp.activate(ignoringOtherApps:true); open(id:"vault") }
        Button("立即锁定") { s.lock() }.disabled(s.box == nil)
        Divider()
        SettingsLink { Text("设置…") }
        Button("退出 KongPass") { s.lock(); NSApp.terminate(nil) }
    }
}

struct Quick: View {
    @ObservedObject var s: Store
    @Environment(\.openWindow) var open
    @Environment(\.dismissWindow) var dismiss
    @State private var query = ""
    @FocusState private var focused: Bool
    var results: [Item] {
        s.items.filter { $0.matches(query) }.sorted {
            $0.star != $1.star ? $0.star : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
    func copy(_ value: String) {
        s.copy(value)
        dismiss(id:"quick")
        NSApp.hide(nil)
    }
    var body: some View {
        VStack(spacing:10) {
            if s.box == nil {
                Image(systemName:"lock.shield").font(.largeTitle).foregroundStyle(.teal)
                Text("保险箱已锁定").font(.headline)
                Button("前往解锁") { dismiss(id:"quick"); open(id:"vault") }.keyboardShortcut(.defaultAction)
            } else {
                HStack {
                    Image(systemName:"magnifyingglass")
                    TextField("搜索项目，回车复制首项密码",text:$query)
                        .textFieldStyle(.plain).focused($focused)
                        .onSubmit { if let i = results.first, !i.password.isEmpty { copy(i.password) } }
                    Button("锁定",systemImage:"lock") { s.lock() }.labelStyle(.iconOnly)
                }.font(.title3)
                Divider()
                ScrollView {
                    LazyVStack(spacing:8) {
                        ForEach(results) { i in
                            HStack {
                                i.info.type.badge(34)
                                VStack(alignment:.leading) {
                                    Text(verbatim:i.name).font(.headline)
                                    Text(verbatim:i.login.isEmpty ? i.info.type.title : i.login).foregroundStyle(.secondary)
                                }.lineLimit(1)
                                Spacer()
                                if !i.login.isEmpty { Button("用户名") { copy(i.login) } }
                                if !i.password.isEmpty { Button("密码") { copy(i.password) } }
                                if let otp = OTP(i.info.seed ?? "") { Button("验证码") { copy(otp.code()) } }
                                Button("查看",systemImage:"arrow.up.right.square") {
                                    s.requested = i.id
                                    open(id:"vault")
                                    dismiss(id:"quick")
                                }.labelStyle(.iconOnly)
                            }.padding(.vertical,4)
                        }
                        if results.isEmpty { Text("没有匹配项目").foregroundStyle(.secondary) }
                    }
                }
            }
        }.padding(20).frame(width:540,height:360)
        .onAppear { query = ""; focused = true }
        .onChange(of:s.generation) { query = "" }
        .onExitCommand { dismiss(id:"quick") }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didResignActiveNotification)) { _ in dismiss(id:"quick") }
    }
}

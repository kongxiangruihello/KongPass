import SwiftUI
import VaultCore

extension QuickAction {
    var title:String {
        switch self {
        case .password: return "复制密码"
        case .login: return "复制用户名"
        case .code: return "复制验证码"
        case .open: return "打开网站"
        case .sequence: return "连续复制"
        }
    }
}

struct QuickSettings:View {
    @AppStorage("quickLayout") var layout = QuickAction.defaults
    var body:some View {
        Section {
            ForEach(QuickAction.allCases,id:\.rawValue) { action in
                Picker(action.title,selection:Binding(get:{ QuickAction.validated(layout)[action.rawValue] },
                    set:{ layout = action.assigning($0,in:layout) })) {
                    ForEach(QuickAction.keys,id:\.self) { key in Text("⌘" + key.uppercased()).tag(key) }
                }
            }
            Button("恢复窗口快捷键默认值") { layout = QuickAction.defaults }
        } header: { Text("快速访问窗口") }
        footer: { Text("选择已占用的键会交换两项。连续复制先复制用户名，粘贴后按 ⌃⌥⌘P 复制该账户密码。超时、锁定、更新记录或复制其他内容后取消。") }
    }
}

@MainActor final class ClipboardStatus:ObservableObject {
    @Published var session:ClipSession? { didSet { if session == nil { feedback = "" } } }
    @Published private(set) var feedback = ""
    func announce(_ change:Int,lifetime:Int) {
        feedback = "已复制 · \(lifetime) 秒后清除"
        DispatchQueue.main.asyncAfter(deadline:.now()+3) { [weak self] in
            guard self?.session?.change == change else { return }
            self?.feedback = ""
        }
    }
}

struct CopyNotice:View {
    @ObservedObject var status:ClipboardStatus
    let notice:String
    var body:some View {
        let text = status.feedback.isEmpty ? notice : status.feedback
        if !text.isEmpty { Text(text).padding(12).background(.regularMaterial,in:Capsule()).padding() }
    }
}

struct ClipClock:View {
    @ObservedObject var status:ClipboardStatus
    let compact:Bool
    @MainActor init(s:Store,compact:Bool=false) {
        self.status = s.clipboard
        self.compact = compact
    }
    var body:some View {
        if let clip = status.session {
            TimelineView(.periodic(from:.now,by:1)) { _ in
                let n = clip.seconds(clip.change,now:ProcessInfo.processInfo.systemUptime)
                if n > 0 {
                    Text((clip.account == nil ? "" : "⌃⌥⌘P ") + (compact ? "\(n)s" : "\(n) 秒后清除"))
                        .monospacedDigit().lineLimit(1)
                }
            }
        }
    }
}

struct LargeSecret:View {
    let value:String
    @Environment(\.dismiss) private var dismiss
    @State private var visible = true
    private func hide() { visible = false; dismiss() }
    private func color(_ c:Character) -> Color {
        if c.isNumber { return .blue }
        if c.isUppercase { return .purple }
        return c.isLetter ? .primary : .orange
    }
    var body:some View {
        let chars = Array(value)
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text("密码大字显示").font(Ink.heading)
                Spacer()
                Button("隐藏",action:hide).keyboardShortcut(.cancelAction)
            }
            Text("蓝色数字 · 紫色大写 · 橙色符号 · ␣ 表示空格").font(.caption)
            if visible {
                ScrollView {
                    LazyVGrid(columns:Array(repeating:GridItem(.fixed(44)),count:8),spacing:14) {
                        ForEach(chars.indices,id:\.self) { n in
                            let c = chars[n]
                            VStack {
                                Text(verbatim:c == " " ? "␣" : c == "\t" ? "⇥" : c.isNewline ? "↵" : String(c))
                                    .font(.system(size:30,weight:.semibold,design:.monospaced)).foregroundStyle(color(c))
                                Text(String(n+1)).font(.caption2).foregroundStyle(.secondary)
                            }.frame(width:42,height:64)
                            .background((n/4).isMultiple(of:2) ? Ink.jade.opacity(0.10) : Ink.rule.opacity(0.3),in:RoundedRectangle(cornerRadius:7))
                        }
                    }
                }.frame(height:min(300,CGFloat((chars.count+7)/8)*80))
            }
            Text("每四位一组 · 15 秒后或离开 KongPass 时隐藏").font(.caption).foregroundStyle(.secondary)
        }.padding(20).frame(width:490)
        .task { try? await Task.sleep(for:.seconds(15)); if !Task.isCancelled { hide() } }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didResignActiveNotification)) { _ in hide() }
        .onChange(of:value) { hide() }
    }
}

// Handle commands only in this window. Preserve normal text copying with a selection.
struct QuickKeys:NSViewRepresentable {
    let perform:(String) -> Bool
    final class KeyView:NSView {
        var handler:((String) -> Bool)?
        var monitor:Any?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
                guard let self, let window = self.window, window.isKeyWindow, event.window === window,
                      event.modifierFlags.intersection([.command,.control,.option,.shift]) == .command,
                      let key = event.charactersIgnoringModifiers?.lowercased() else { return event }
                if key == "c", let editor = window.firstResponder as? NSTextView, editor.selectedRange().length > 0 { return event }
                if event.isARepeat { return event }
                return self.handler?(key) == true ? nil : event
            }
        }
    }
    func makeNSView(context:Context) -> KeyView { KeyView() }
    func updateNSView(_ view:KeyView,context:Context) { view.handler = perform }
    static func dismantleNSView(_ view:KeyView,coordinator:()) {
        if let monitor = view.monitor { NSEvent.removeMonitor(monitor); view.monitor = nil }
        view.handler = nil
    }
}

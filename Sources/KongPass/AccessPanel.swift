import SwiftUI
import AppKit
import VaultCore

struct AccessPanel:View {
    @ObservedObject var s:Store
    @Environment(\.openWindow) private var open
    @Environment(\.dismissWindow) private var dismiss
    @AppStorage("quickLayout") private var layout = QuickAction.defaults
    @FocusState private var focus:Bool
    @Environment(\.controlActiveState) private var windowState
    @State private var verifying:UUID?
    @State private var touchAvailable = false
    @State private var needsMaster = false
    private func refreshMethods() {
        guard s.canStartQuickTouch, !PendingSave.pending(s.slot.folder) else {
            touchAvailable = false; needsMaster = false
            return
        }
        let methods = s.deviceMethods()
        touchAvailable = methods.touch
        needsMaster = methods.requiresMaster
    }
    private func beginTouch(retry:Bool = false) {
        guard verifying == nil else { return }
        if retry {
            guard windowState == .key else { return }
        } else if !s.takeQuickPrompt(key:windowState == .key) { return }
        refreshMethods()
        guard touchAvailable, s.canStartQuickTouch,
              !NSApp.windows.contains(where:{ $0.attachedSheet != nil }) else { return }
        verifying = s.generation
        s.authenticate("",touch:true)
    }
    private var locked:some View {
        VStack(spacing:14) {
            Image(systemName:touchAvailable ? "touchid" : "lock.shield").font(.system(size:40)).foregroundStyle(Ink.jade)
            Text(s.presenting ? "投影隐私模式" : verifying != nil ? "请使用触控 ID 解锁" : "保险箱已锁定").font(Ink.heading)
            if verifying != nil {
                ProgressView().controlSize(.small)
            } else {
                if needsMaster {
                    Text("根据安全设置，本次需要保险箱主密码。").foregroundStyle(.secondary)
                } else if !s.gateNotice.isEmpty && !s.presenting {
                    Text(s.gateNotice).foregroundStyle(.secondary).lineLimit(2)
                }
                if touchAvailable && !s.presenting {
                    Button("使用触控 ID 解锁") { beginTouch(retry:true) }
                        .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                }
                Button(s.presenting ? "打开 KongPass" : touchAvailable || needsMaster ? "使用主密码…" : "前往解锁") {
                    close()
                    open(id:"vault")
                }.keyboardShortcut(touchAvailable ? nil : KeyboardShortcut.defaultAction)
            }
        }.disabled(s.busy || s.updating || s.syncing)
    }
    @State private var scope = AccessScope.all
    @State private var query = ""
    @State private var selection:String?
    @State private var options = false
    private func reset() {
        query = ""
        scope = .all
        selection = nil
        options = false
    }
    private func close() { dismiss(id:"quick") }
    private func inspect(_ hit:AccessHit) {
        s.tick()
        guard s.box != nil, s.catalog.item(hit.item.id) != nil else { return }
        s.rememberQuery(query)
        s.requested = hit.item.id
        close()
        open(id:"vault")
    }
    private func run(_ action:QuickAction,_ hit:AccessHit) {
        guard hit.filename == nil, hit.item.info.type == .login,
              s.quickPerform(action,id:hit.item.id) else { NSSound.beep(); return }
        s.rememberQuery(query)
        close()
        if action != .open { NSApp.hide(nil) }
    }
    private func available(_ action:QuickAction,_ item:Item) -> Bool {
        switch action {
        case .login:return !item.login.isEmpty
        case .password:return !item.password.isEmpty
        case .sequence:return !item.login.isEmpty && !item.password.isEmpty
        case .code:return OTP(item.info.seed ?? "") != nil
        case .open:return Site(item.site,saved:true) != nil
        }
    }
    private func field(_ rows:[AccessHit],_ pos:Int) -> some View {
        HStack(spacing:10) {
            Image(systemName:"magnifyingglass").foregroundStyle(Ink.jade)
            TextField("搜索名称、拼音、首字母、用户名、标签或文件名",text:$query)
                .textFieldStyle(.plain).focused($focus)
                .onKeyPress(.upArrow) {
                    if !rows.isEmpty { selection = rows[max(0,pos-1)].id }
                    return .handled
                }
                .onKeyPress(.downArrow) {
                    if !rows.isEmpty { selection = rows[min(rows.count-1,pos+1)].id }
                    return .handled
                }
                .onSubmit {
                    guard rows.indices.contains(pos) else { return }
                    let hit = rows[pos]
                    if hit.copiesPassword { run(.password,hit) } else { inspect(hit) }
                }
            if !query.isEmpty {
                Button { query = ""; focus = true } label: { Image(systemName:"xmark.circle.fill") }.buttonStyle(.plain).help("清空搜索")
            }
            SearchHistoryMenu(s:s,text:$query)
            Button("组合筛选",systemImage:"line.3.horizontal.decrease.circle") { options = true }
                .labelStyle(.iconOnly).popover(isPresented:$options) { QueryOptions(text:$query) }
            Button("锁定",systemImage:"lock") { s.lock() }.labelStyle(.iconOnly)
        }.font(.title3).padding(13).paperPanel()
        .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(focus ? Ink.jade : Color.clear).allowsHitTesting(false))
    }
    private func actions(_ hit:AccessHit) -> some View {
        HStack {
            if hit.filename == nil && hit.item.info.type == .login {
                ForEach(QuickAction.allCases,id:\.rawValue) { action in
                    let key = QuickAction.validated(layout)[action.rawValue].uppercased()
                    Button(action.title + " ⌘" + key) { run(action,hit) }
                        .disabled(!available(action,hit.item))
                        .help(action == .sequence ? "先粘贴用户名，再按 ⌃⌥⌘P 复制密码" : action.title)
                }
            }
            Spacer()
            Button(hit.filename == nil ? "查看详情" : "查看所属项目") { inspect(hit) }
        }.controlSize(.small)
    }
    private func list(_ rows:[AccessHit],_ current:AccessHit?) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing:5) {
                    ForEach(Array(rows.enumerated()),id:\.element.id) { n,hit in
                        if n == 0 || rows[n-1].group != hit.group {
                            Text(hit.group.rawValue).font(.caption.bold()).foregroundStyle(Ink.jade)
                                .frame(maxWidth:.infinity,alignment:.leading).padding(.top,5)
                        }
                        AccessLine(hit:hit,query:query,active:current?.id == hit.id,inspect:{ inspect(hit) })
                            .onTapGesture { selection = hit.id; focus = true }.id(hit.id)
                    }
                    if rows.isEmpty { Text("没有匹配项目，请更改搜索词或类型").foregroundStyle(.secondary).padding(28) }
                    if rows.count == 80 { Text("最多显示 80 项，可按类型继续查找").font(.caption) }
                }
            }.onChange(of:current?.id) { _,id in if let id { proxy.scrollTo(id) } }
        }
    }
    private var unlocked:some View {
        let rows = s.accessResults(query,scope:scope)
        let pos = rows.firstIndex { $0.id == selection } ?? 0
        let current = rows.isEmpty ? nil : rows[pos]
        return VStack(spacing:10) {
            field(rows,pos)
            Picker("范围",selection:$scope) {
                ForEach(AccessScope.allCases,id:\.self) { group in Text(group.rawValue).tag(group) }
            }.pickerStyle(.segmented).labelsHidden()
            list(rows,current)
            Divider()
            HStack {
                Text(verbatim:s.slot.name).lineLimit(1)
                Spacer()
                Text(current?.copiesPassword == true ? "↑ ↓ 选择　回车复制密码" : "↑ ↓ 选择　回车查看")
            }.font(.caption).foregroundStyle(.secondary)
            if let current { actions(current) }
        }.background(QuickKeys { key in
            guard s.box != nil, !options else { return false }
            if key == "l" { s.lock(); close(); return true }
            guard let current, current.filename == nil, current.item.info.type == .login,
                  let n = QuickAction.validated(layout).firstIndex(of:key),
                  let action = QuickAction(rawValue:n) else { return false }
            run(action,current)
            return true
        })
    }
    var body:some View {
        VStack(spacing:12) {
            if s.box != nil { unlocked }
            else { locked }
        }.padding(18).frame(width:740,height:520).background(Ink.page).tint(Ink.jade)
        .onAppear {
            reset()
            focus = s.box != nil
            if s.quickPrompt == nil { refreshMethods() }
            beginTouch()
        }
        .onChange(of:windowState) { beginTouch() }
        .onChange(of:s.quickPrompt) { beginTouch() }
        .onChange(of:s.busy) {
            if !s.busy {
                verifying = nil
                if s.box != nil { focus = true } else { refreshMethods() }
            }
        }
        .onDisappear {
            s.clearQuickPrompt()
            if verifying == s.generation && s.busy && s.box == nil { s.lock() }
            verifying = nil
            reset()
            s.clearAccessResults()
        }
        .onChange(of:query) { selection = nil }
        .onChange(of:scope) { selection = nil; focus = true }
        .onChange(of:s.generation) { verifying = nil; reset(); refreshMethods() }
        .onExitCommand { close() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didResignActiveNotification)) { _ in
            if verifying == nil { close() }
        }
    }
}

private struct AccessLine:View {
    let hit:AccessHit
    let query:String
    let active:Bool
    let inspect:()->Void
    var body:some View {
        let item = hit.item
        HStack(spacing:12) {
            if hit.filename != nil {
                Image(systemName:"doc.fill").font(.title2).foregroundStyle(Ink.jade).frame(width:34)
            } else { SiteBadge(item:item,side:34) }
            VStack(alignment:.leading,spacing:3) {
                HitLabel(value:hit.filename ?? item.name,query:query).font(.headline).truncationMode(.middle)
                HitLabel(value:hit.filename != nil ? item.name : (item.info.type == .login && !item.login.isEmpty ? item.login : item.category),query:query)
                    .foregroundStyle(.secondary)
            }.lineLimit(1)
            Spacer()
            if item.isPinned { Image(systemName:"pin.fill").foregroundStyle(Ink.brass) }
            if item.star { Image(systemName:"star.fill").foregroundStyle(Ink.brass) }
            Text(item.inWallet ? item.walletTitle : item.assetTitle).font(.caption).foregroundStyle(.secondary)
            Button("查看",systemImage:"arrow.up.right.square",action:inspect).labelStyle(.iconOnly)
        }.padding(10).background(active ? Ink.jade.opacity(0.12) : Ink.paper,in:RoundedRectangle(cornerRadius:10))
        .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(active ? Ink.jade : Ink.rule).allowsHitTesting(false))
        .contentShape(Rectangle())
    }
}

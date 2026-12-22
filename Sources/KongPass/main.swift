import SwiftUI
import VaultCore
import AppKit

struct KongPass: App {
    @StateObject private var store = Store()
    @StateObject private var updates = Updates()
    var body: some Scene {
        Window("KongPass", id: "vault") {
            Root(store: store)
                .task { updates.automaticCheck(store) }
                .frame(minWidth: 900, minHeight: 580)
                .onDisappear { store.lock() }
        }
        .defaultSize(width: 1080, height: 680)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("检查更新…") { updates.check(store) }.disabled(updates.busy || store.busy)
            }
            CommandGroup(replacing: .newItem) {
                Button("锁定保险箱") { store.lock() }.keyboardShortcut("l")
            }
        }
        Window("快速访问",id:"quick") {
            Quick(s:store)
        }.windowResizability(.contentSize).defaultPosition(.center).windowLevel(.floating)
        MenuBarExtra("KongPass",systemImage:"lock.shield") { Tray(s:store) }
        Settings { Preferences(s: store, updates: updates) }
    }
}

struct Root: View {
    @ObservedObject var store: Store
    @Environment(\.openWindow) private var openWindow
    @State private var monitor: Any?
    private let workspace = NSWorkspace.shared.notificationCenter
    var body: some View {
        Group {
            if store.box == nil { Gate(s: store).disabled(store.updating) }
            else { LibraryView(s: store) }
        }
        .id(store.generation)
        .tint(.teal)
        .onAppear {
            let show = openWindow
            store.shortcutReady = Shortcut.shared.install {
                NSApp.activate(ignoringOtherApps:true)
                show(id:"quick")
            }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown,.leftMouseDown,.scrollWheel,.rightMouseDown]) { event in
                store.activity()
                return event
            }
        }
        .onDisappear { if let monitor { NSEvent.removeMonitor(monitor) } }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in store.tick() }
        .onReceive(workspace.publisher(for: NSWorkspace.willSleepNotification)) { _ in store.lock() }
        .onReceive(workspace.publisher(for: NSWorkspace.screensDidSleepNotification)) { _ in store.lock() }
        .onReceive(workspace.publisher(for: NSWorkspace.sessionDidResignActiveNotification)) { _ in store.lock() }
        .onReceive(DistributedNotificationCenter.default().publisher(for: Notification.Name("com.apple.screenIsLocked"))) { _ in store.lock() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in store.clear() }
        .alert("KongPass", isPresented: Binding(get: { !store.error.isEmpty }, set: { if !$0 { store.error = "" } })) {
            Button("好") { store.error = "" }
        } message: { Text(store.error) }
    }
}

struct Gate: View {
    @ObservedObject var s: Store
    @State private var pass = ""
    @State private var again = ""
    @State private var confirm = false
    @State private var canTouch = false
    var creating: Bool { !s.exists && s.restore == nil }
    func submit() {
        s.authenticate(pass, creating: creating)
        pass = ""
        again = ""
    }
    var body: some View {
        VStack(spacing: 17) {
            Image(systemName: "lock.shield.fill").font(.system(size: 62)).foregroundStyle(.teal.gradient)
            Text("KongPass").font(.system(size: 32, weight: .bold, design: .rounded))
            Text(s.restore?.lastPathComponent ?? (creating ? "创建本地保险箱" : "个人保险箱已锁定")).foregroundStyle(.secondary)
            SecureField(s.restore == nil ? "主密码" : "备份对应的主密码", text: $pass)
            if creating {
                SecureField("确认主密码", text: $again)
                Text("至少 12 个字符。请妥善保管，遗忘后无法重置。").font(.callout)
            }
            Button(s.restore != nil ? "验证并恢复" : creating ? "创建保险箱" : "解锁") {
                if s.restore != nil && s.exists { confirm = true } else { submit() }
            }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                .disabled(pass.isEmpty || (creating && (pass.count < 12 || pass != again)))
            if s.restore == nil && canTouch {
                Button("使用 Touch ID", systemImage: "touchid") { s.authenticate("", touch: true) }
            }
            Button(s.restore == nil ? "从加密备份恢复…" : "取消恢复") {
                pass = ""; again = ""
                if s.restore != nil { s.restore = nil; return }
                let p = NSOpenPanel()
                if p.runModal() == .OK { s.restore = p.url }
            }.buttonStyle(.link)
            if s.busy { ProgressView().controlSize(.small) }
            Text("0.5.0 自用版   ·   仅使用模拟数据").font(.caption).foregroundStyle(.secondary)
        }
        .onAppear {
            if let handle = try? FileHandle(forReadingFrom: s.file) {
                defer { try? handle.close() }
                if let header = try? handle.read(upToCount: 52), let salt = try? Box.getSalt(header) {
                    canTouch = Finger.enabled(salt)
                }
            }
        }
        .controlSize(.large).frame(width: 330).disabled(s.busy)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [.teal.opacity(0.10),.clear,.blue.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .alert("用备份替换当前保险箱？", isPresented: $confirm) {
            Button("取消", role: .cancel) {}
            Button("恢复", role: .destructive) { submit() }
        } message: { Text("验证通过后，当前文件会先另存于保险箱目录。恢复不会合并记录。") }
    }
}

struct LibraryView: View {
    @ObservedObject var s: Store
    @State private var filter: String? = "*"
    @State private var selected: UUID?
    @State private var query = ""
    @State private var importing = false
    @State private var draft: Item?
    @State private var deleting: Item?
    var categories: [String] { Set(s.items.map(\.category) + ["个人","教学科研","工作","其他"]).sorted() }
    var tags: [String] { Set(s.items.flatMap { $0.info.tags }).sorted() }
    func create(_ kind: Kind) {
        var i = Item(kind:kind)
        if let filter, filter.hasPrefix("c:") { i.category = String(filter.dropFirst(2)) }
        if let filter, filter.hasPrefix("t:") { i.info.tags = [String(filter.dropFirst(2))] }
        i.star = filter == "+"
        draft = i
    }
    func included(_ i: Item) -> Bool {
        switch filter {
        case "risk": return s.audit.flagged.contains(i.id)
        case "weak": return s.audit.weak.contains(i.id)
        case "reuse": return s.audit.reused.contains(i.id)
        case "site": return s.audit.review.contains(i.id)
        case "files": return !(i.info.files ?? []).isEmpty
        default: return i.included(in:filter)
        }
    }
    var rows: [Item] {
        s.items.filter { i in
            included(i) && i.matches(query)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    func update(_ i: Item) -> Bool {
        var list = s.items.filter { $0.id != i.id }
        var updated = i
        if let old = s.items.first(where: { $0.id == i.id }) { updated.recordChange(from:old) }
        list.append(updated)
        return s.save(list)
    }
    var body: some View {
        NavigationSplitView {
            List(selection: $filter) {
                Section("本地保险箱") {
                    Label("全部项目",systemImage:"square.grid.2x2").badge(s.items.count).tag("*")
                    Label("收藏",systemImage:"star").badge(s.items.filter(\.star).count).tag("+")
                }
                SecuritySection(audit:s.audit)
                Section("类型") {
                    ForEach(Kind.allCases,id: \.self) { kind in
                        Label(kind.title,systemImage:kind.symbol).badge(s.items.filter { $0.info.type == kind }.count).tag("k:" + kind.rawValue)
                    }
                }
                if !tags.isEmpty {
                    Section("标签") {
                        ForEach(tags,id: \.self) { t in Label(t,systemImage:"tag").tag("t:" + t) }
                    }
                }
                Section("分类") {
                    ForEach(categories,id: \.self) { name in
                        Label(name,systemImage:"folder").tag("c:" + name)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(alignment:.leading, spacing:14) {
                    Button("导入账户 CSV…",systemImage:"square.and.arrow.down") { importing = true }
                    Button("导出加密备份…",systemImage:"externaldrive") { s.backup() }
                    SettingsLink { Label("指纹与更新设置", systemImage:"gearshape") }
                    Text("闲置 5 分钟自动锁定").font(.caption).foregroundStyle(.secondary)
                }.buttonStyle(.plain).padding()
            }.navigationSplitViewColumnWidth(min: 165, ideal: 190)
        } content: {
            List(rows,selection:$selected) { item in
                HStack {
                    item.info.type.badge(34)
                    VStack(alignment:.leading,spacing:4) {
                        Text(item.name).font(.headline)
                        Text(item.login.isEmpty ? item.info.type.title + " · " + item.category : item.login).font(.callout).foregroundStyle(.secondary)
                    }.lineLimit(1)
                    Spacer()
                    if s.audit.flagged.contains(item.id) { Image(systemName:"exclamationmark.triangle").foregroundStyle(.orange).help("请查看安全提示") }
                    if item.star { Image(systemName:"star.fill").foregroundStyle(.orange) }
                }.padding(.vertical,5).tag(item.id)
            }
            .overlay { if rows.isEmpty { ContentUnavailableView("没有匹配的项目",systemImage:"magnifyingglass") } }
            .searchable(text:$query,prompt:"搜索项目、标签或分类")
            .navigationSplitViewColumnWidth(min: 230, ideal: 290)
        } detail: {
            if let i = rows.first(where: { $0.id == selected }) {
                Detail(s:s, item:i, edit:{ draft = i }, favorite:{
                    var changed = i
                    changed.star.toggle()
                    _ = update(changed)
                }, delete:{ deleting = i }).id(i.id)
            } else {
                ContentUnavailableView("个人保险箱", systemImage:"lock.shield", description:Text("点击 ＋ 旁的箭头选择类型，或按 ⌘N 新建"))
            }
        }
        .toolbar {
            Menu {
                ForEach(Kind.allCases,id: \.self) { kind in
                    Button(kind.title,systemImage:kind.symbol) { create(kind) }
                }
            } label: {
                Label("新建项目",systemImage:"plus")
            } primaryAction: {
                create(Kind.allCases.first { filter == "k:" + $0.rawValue } ?? .login)
            }
            .keyboardShortcut("n").help("新建当前类型，点箭头选择其他类型")
            Button("锁定",systemImage:"lock.fill") { s.lock() }.help("锁定 ⌘L")
        }
        .overlay(alignment:.bottom) {
            if !s.notice.isEmpty { Text(s.notice).padding(12).background(.regularMaterial,in:Capsule()).padding() }
        }
        .onChange(of:s.requested,initial:true) {
            if let id = s.requested {
                filter = "*"; query = ""; selected = id; s.requested = nil
            }
        }
        .sheet(isPresented:$importing) {
            ImportSheet(s:s) { filter = "c:导入账户"; query = ""; selected = nil }
        }
        .sheet(item:$draft) { item in
            Editor(item:item,categories:categories) { value in
                if update(value) {
                    if !included(value) { filter = "*" }
                    if !value.matches(query) { query = "" }
                    selected = value.id; draft = nil
                }
            }.environmentObject(s)
        }
        .alert("永久删除此项目？",isPresented:Binding(get:{ deleting != nil },set:{ if !$0 { deleting = nil } }),presenting:deleting) { i in
            Button("删除",role:.destructive) { if s.save(s.items.filter { $0.id != i.id }) { selected = nil } }
            Button("取消",role:.cancel) {}
        } message: { i in Text(i.name) }
    }
}
KongPass.main()

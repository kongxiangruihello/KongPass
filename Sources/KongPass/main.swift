import SwiftUI
import VaultCore
import AppKit

struct KongPass: App {
    @StateObject private var store = Store()
    @StateObject private var updates = Updates()
    var body: some Scene {
        Window("KongPass", id: "vault") {
            Root(store: store)
                .onOpenURL { url in
                    guard let action = try? WebAction.consume(url) else { return }
                    store.tick()
                    guard !store.presenting, !store.updating, !store.syncing, !store.busy, store.restore == nil,
                          store.browserTask == nil, store.exists,
                          !NSApp.windows.contains(where:{ $0.attachedSheet != nil }) else {
                        let alert = NSAlert()
                        alert.messageText = "浏览器请求未受理"
                        alert.informativeText = "请先完成当前操作并选择已有保险箱，然后重新点击 KongPass 扩展。"
                        alert.runModal()
                        return
                    }
                    store.browserTask = action
                    store.requestUnlock()
                    NSApp.activate(ignoringOtherApps:true)
                }
                .task { WebAction.removeExpired(); updates.automaticCheck(store) }
                .frame(minWidth: 900, minHeight: 580)
                .onAppear { store.requestUnlock() }
                .onDisappear { store.lock() }
        }
        .defaultSize(width: 1160, height: 740)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("检查更新…") { updates.check(store) }.disabled(updates.busy || store.busy)
            }
            CommandGroup(replacing: .newItem) {
                Button(store.presenting ? "退出投影隐私模式" : "投影隐私模式") { store.togglePresentation() }
                    .keyboardShortcut("p",modifiers:[.command,.shift])
                Button("锁定保险箱") { store.lock() }.keyboardShortcut("l")
            }
        }
        Window("快速访问",id:"quick") {
            AccessPanel(s:store)
        }.windowStyle(.hiddenTitleBar).windowResizability(.contentSize).defaultPosition(.center).windowLevel(.floating)
        MenuBarExtra { Tray(s:store) } label: {
            HStack { Image(nsImage:AppBadge.menu).renderingMode(.original).accessibilityLabel("KongPass"); ClipClock(s:store,compact:true) }
        }.menuBarExtraStyle(.window)
        Settings { Preferences(s: store, updates: updates) }
    }
}

struct Root: View {
    @AppStorage("lockWhenHidden") private var lockWhenHidden = false
    @ObservedObject var store: Store
    @Environment(\.openWindow) private var openWindow
    @State private var monitor: Any?
    private let workspace = NSWorkspace.shared.notificationCenter
    var body: some View {
        Group {
            if store.presenting {
                VStack(spacing:18) {
                    Image(systemName:"eye.slash").font(.system(size:42)).foregroundStyle(.teal)
                    Text("投影隐私模式").font(.title)
                    Text("保险箱已锁定，浏览器请求已暂停。退出后需重新解锁。")
                    Button("退出隐私模式") { store.togglePresentation() }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if store.box == nil { Gate(s: store).disabled(store.updating || store.syncing) }
            else { LibraryView(s: store) }
        }
        .id(store.generation)
        .tint(Ink.jade)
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
        .onReceive(Timer.publish(every:60,on:.main,in:.common).autoconnect()) { _ in store.tick(); store.scheduledBackup(); store.checkFolder() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didHideNotification)) { _ in
            if lockWhenHidden { store.lock() }
        }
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
    @State private var rescue = false
    @State private var canTouch = false
    @State private var canMac = false
    @State private var requiresMaster = false
    @Environment(\.controlActiveState) private var windowState
    @FocusState private var passwordFocused: Bool
    private var touchFirst: Bool { canTouch && !creating && s.restore == nil }
    private func refreshMethods() {
        guard !s.busy, s.box == nil else { return }
        canTouch = false; canMac = false; requiresMaster = false
        guard let handle = try? FileHandle(forReadingFrom:s.file) else { return }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount:52), let salt = try? Box.getSalt(header) else { return }
        requiresMaster = !DeviceRule.read(salt,in:s.slot.folder).allows()
        canTouch = !requiresMaster && Finger.enabled(salt,in:s.slot.folder) && Finger.problem == nil
        canMac = !requiresMaster && Finger.enabled(salt,in:s.slot.folder,mac:true) && Finger.issue(mac:true) == nil
    }
    private func beginUnlock() {
        guard windowState == .key, s.unlockRequest != nil else { return }
        refreshMethods()
        s.unlockRequest = nil
        guard touchFirst, !rescue, !confirm, pass.isEmpty, s.error.isEmpty,
              !s.busy, !s.updating, !s.syncing, !s.presenting, s.box == nil,
              !PendingSave.pending(s.slot.folder), Finger.problem == nil else { return }
        s.authenticate("", touch: true)
    }
    var creating: Bool { !s.exists && s.restore == nil }
    func submit() {
        s.authenticate(pass, creating: creating)
        pass = ""
        again = ""
    }
    var body: some View {
        GeometryReader { bounds in
        ScrollView {
        HStack(spacing:32) {
            WelcomePanel(s:s)
            VStack(spacing:13) {
            DeskTitle(title:creating ? "创建保险箱" : s.restore == nil ? "身份验证" : "恢复备份",symbol:"lock.shield.fill")
            Divider()
            VaultMenu(s:s)
            if let action = s.browserTask, action.valid() {
                Text("解锁后核对浏览器请求 · " + action.site.origin).font(.callout).foregroundStyle(.teal)
                Button("取消浏览器请求") { s.browserTask = nil }.buttonStyle(.link)
            }
            Text(s.restore?.lastPathComponent ?? (creating ? "创建本地保险箱" : "解锁保险箱")).font(Ink.heading).foregroundStyle(Ink.type).lineLimit(2)
            if !s.gateNotice.isEmpty {
                Label(s.gateNotice,systemImage:"info.circle").font(.callout).foregroundStyle(Ink.type)
                    .fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
                    .padding(10).background(Ink.jade.opacity(0.09),in:RoundedRectangle(cornerRadius:9))
            }
            if touchFirst {
                Button("使用 Touch ID 解锁", systemImage:"touchid") {
                    pass = ""
                    s.authenticate("", touch:true)
                }.buttonStyle(.borderedProminent).tint(Ink.jade)
                    .keyboardShortcut(pass.isEmpty ? KeyboardShortcut.defaultAction : nil)
            }
            if canMac && !creating && s.restore == nil {
                Button("使用 Mac 密码解锁",systemImage:"desktopcomputer") {
                    pass = ""
                    s.authenticate("",touch:true,mac:true)
                }
            }
            if requiresMaster && !creating && s.restore == nil {
                Text("根据安全设置，本次请使用保险箱主密码。").font(.caption).foregroundStyle(.secondary)
            }
            if (touchFirst || canMac) && !creating && s.restore == nil {
                Text("或使用保险箱主密码").font(.caption).foregroundStyle(.secondary)
            }
            SecureField(s.restore == nil ? "保险箱主密码" : "备份对应的主密码", text: $pass)
                .focused($passwordFocused)
            if creating {
                SecureField("确认主密码", text: $again)
                Text("至少 12 个字符。创建后请制作应急备份。").font(.callout)
            }
            Button(s.restore != nil ? "验证并恢复" : creating ? "创建保险箱" : "解锁") {
                if s.restore != nil && s.exists { confirm = true } else { submit() }
            }.buttonStyle(.borderedProminent).tint(touchFirst ? Color.secondary : Ink.jade)
                .keyboardShortcut(touchFirst && pass.isEmpty ? nil : KeyboardShortcut.defaultAction)
                .disabled(pass.isEmpty || (creating && (pass.count < 12 || !pass.utf8.elementsEqual(again.utf8))))
            if s.restore != nil {
                Button("仅验证备份，不写入") {
                    s.authenticate(pass,verifyOnly:true)
                    pass = ""
                }.disabled(pass.isEmpty)
            }
            if s.restore == nil && PendingSave.pending(s.slot.folder) {
                Text("上次保存中断。请先解锁核对当前库，若无法打开，可验证保存前的版本。").font(.caption).foregroundStyle(.orange)
                Button("选择保存前的版本…") {
                    pass = ""; again = ""
                    do {
                        s.restore = try PendingSave.checkpoint(s.slot.folder)
                        s.browserTask = nil
                    } catch { s.error = "保存前版本已变化，请手动选择其他加密备份。" }
                }
            }
            if s.restore == nil {
                Button("忘记主密码？恢复与演练…") {
                    pass = ""; again = ""; s.browserTask = nil; rescue = true
                }.buttonStyle(.link).sheet(isPresented:$rescue) { EmergencyView(s:s) }
            }
            Button(s.restore == nil ? "从加密备份恢复…" : "取消恢复") {
                pass = ""; again = ""; s.gateNotice = ""
                if s.restore != nil { s.restore = nil; return }
                let p = NSOpenPanel()
                let token = s.generation
                if p.runModal() == .OK, s.generation == token { s.browserTask = nil; s.restore = p.url }
            }.buttonStyle(.link)
            if s.restore == nil && FileManager.default.fileExists(atPath:s.slot.folder.path) {
                Button("查找本机历史快照…") {
                    let picker = NSOpenPanel()
                    picker.directoryURL = s.slot.folder
                    picker.message = "从 History 开头的目录或 Before 开头的文件中选择加密快照。请先仅验证备份。"
                    let token = s.generation
                    pass = ""; again = ""
                    if picker.runModal() == .OK, s.generation == token {
                        s.browserTask = nil
                        s.restore = picker.url
                    }
                }.buttonStyle(.link)
            }
            if s.busy { ProgressView().controlSize(.small) }
            Text("4.9.2 自用版   ·   仅使用模拟数据").font(.caption).foregroundStyle(.secondary)
            }.textFieldStyle(.roundedBorder).frame(width:316).padding(26)
                .paperPanel(20)
                .shadow(color:.black.opacity(0.07),radius:18,y:8)
        }.padding(.vertical,24).frame(maxWidth:.infinity,minHeight:bounds.size.height)
        }
        }
        .onAppear { refreshMethods(); beginUnlock() }
        .onChange(of: windowState) {
            if windowState == .key { refreshMethods(); beginUnlock() }
        }
        .onReceive(Timer.publish(every:30,on:.main,in:.common).autoconnect()) { _ in
            if windowState == .key && !s.busy { refreshMethods() }
        }
        .onChange(of: s.unlockRequest) { beginUnlock() }
        .onChange(of: s.busy) {
            if !s.busy && s.box == nil { refreshMethods(); passwordFocused = true }
        }
        .controlSize(.large).disabled(s.busy)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [Ink.rail,Ink.page,Ink.paper], startPoint: .topLeading, endPoint: .bottomTrailing))
        .alert("用备份替换「\(s.slot.name)」？", isPresented: $confirm) {
            Button("取消", role: .cancel) {}
            Button("恢复", role: .destructive) { submit() }
        } message: { Text("验证通过后，当前文件会先另存于保险箱目录。恢复不会合并记录。") }
    }
}

struct LibraryView: View {
    @ObservedObject var s: Store
    @AppStorage("showTimeline44") private var showTimeline = false
    @AppStorage("showFolders44") private var showFolders = true
    @AppStorage("showTags44") private var showTags = false
    @State private var filter: String? = "*"
    @State private var selected: UUID?
    @State private var query = ""
    @State private var importing = false
    @State private var passwordSheet = false
    @State private var moving = false
    @State private var smart: SmartFolder?
    @State private var sourceCategory = ""
    @State private var cabinetOpen = false
    @State private var walletOpen = false
    @State private var ledger = false
    @State private var nextAsset:Item?
    @State private var securityOpen = false
    @State private var organizeOpen = false
    @State private var reviewOpen = false
    @State private var health = false
    @State private var pickingBackup = false
    @State private var batch = false
    @AppStorage("libraryOrder") private var order = AccountOrder.name
    @State private var marked = Set<UUID>()
    @State private var recovering = false
    @State private var rescue = false
    @State private var syncSheet = false
    @State private var webSave:WebSave?
    @State private var webDraft: Item?
    @State private var draft: Item?
    @State private var deleting: Item?
    @AppStorage("cardsMode") private var cards = false
    @AppStorage("favoritesFirst") private var favoritesFirst = false
    @AppStorage("idleMinutes") private var minutes = 5
    var categories: [String] { s.catalog.categories }
    var tags: [String] { s.catalog.tags }
    func create(_ kind: Kind) {
        var i = Item(kind:kind)
        if let filter, filter.hasPrefix("c:") { i.category = String(filter.dropFirst(2)) }
        if let filter, filter.hasPrefix("t:") { i.info.tags = [String(filter.dropFirst(2))] }
        i.star = filter == "+"
        draft = i
    }
    func update(_ i: Item) async -> Bool {
        var list = s.items
        var updated = i
        if let n = list.firstIndex(where:{ $0.id == i.id }) {
            updated.recordChange(from:list[n])
            list[n] = updated
        } else {
            if i.info.type == .login { updated.info.passwordUpdated = Date() }
            list.append(updated)
        }
        return await s.save(list)
    }
    var body: some View {
        let timeline = filter == "added" || filter == "modified"
        let rule = s.folders.first { $0.key == filter }
        let term = (rule.map { $0.query + " " } ?? "") + query
        let results = s.browserResults(term,filter:rule == nil ? filter : "*",favorites:favoritesFirst,order:order)
        let rows = results.rows
        NavigationSplitView {
            List(selection: $filter) {
                Section {
                    VaultMenu(s:s)
                    Button("修改主密码…",systemImage:"key.horizontal") { passwordSheet = true }
                        .buttonStyle(.plain).disabled(s.busy || s.syncing || s.updating)
                } header: { Text("本机保险箱") }
                Section("浏览") {
                    Label("全部项目",systemImage:"square.grid.2x2").badge(s.items.count).tag("*")
                    Label("个人档案",systemImage:"person.crop.rectangle.stack").badge(s.catalog.counts["people",default:0]).tag("people")
                    Label("置顶",systemImage:"pin.fill").badge(s.catalog.counts["pins",default:0]).tag("pins")
                    Label("到期提醒",systemImage:"calendar.badge.clock").badge(s.catalog.expiring.count).tag("expiry")
                    Label("密码复核",systemImage:"bell").badge(s.catalog.reviewIDs.count).tag("due")
                    Label("收藏",systemImage:"star.fill").badge(s.catalog.counts["+",default:0]).tag("+")
                    Label("最近使用",systemImage:"clock").tag("recent")
                }
                Section("近期与重复",isExpanded:$showTimeline) {
                    Label("最近添加",systemImage:"calendar.badge.plus").badge(s.catalog.counts["added",default:0]).tag("added")
                    Label("最近修改",systemImage:"pencil.circle").badge(s.catalog.counts["modified",default:0]).tag("modified")
                    Label("重复账户",systemImage:"square.on.square").badge(s.catalog.duplicates.count).tag("duplicates")

                }
                AssetNavigation(catalog:s.catalog,cabinet:{ cabinetOpen = true },wallet:{ walletOpen = true },open:{ ledger = true })
                SmartSection(s:s,filter:$filter,smart:$smart)
                Section("分类",isExpanded:$showFolders) {
                    ForEach(categories,id: \.self) { name in
                        FolderRow(s:s,name:name) { sourceCategory = name; moving = true }.tag("c:" + name)
                    }
                }
                Section("管理与安全") {
                Button("账户整理…",systemImage:"tray.full") { organizeOpen = true }
                    .buttonStyle(.plain)
                Button("账户检查…",systemImage:"checklist.checked") { reviewOpen = true }
                    .buttonStyle(.plain).keyboardShortcut("i",modifiers:[.command,.shift])
                Button("智能密码安全中心…",systemImage:"chart.xyaxis.line") { securityOpen = true }
                    .buttonStyle(.plain)
                }
                SecuritySection(audit:s.audit)
                if !tags.isEmpty {
                    Section("标签",isExpanded:$showTags) {
                        ForEach(tags,id: \.self) { t in Label { Text(verbatim:t) } icon: { Image(systemName:"tag.fill").foregroundStyle(accent(t)) }.badge(s.catalog.counts["t:" + t,default:0]).tag("t:" + t) }
                    }
                }
            }
            .listStyle(.sidebar).tint(Ink.jade)
            .safeAreaInset(edge:.top,spacing:0) {
                HStack(spacing:9) {
                    KeyTile(side:31)
                    Text("KongPass").font(Ink.heading).foregroundStyle(Ink.type)
                    Spacer()
                    Button("首页",systemImage:"house") { marked.removeAll(); selected = nil; filter = "*"; query = "" }
                        .buttonStyle(.plain).labelStyle(.iconOnly).help("保险箱概览 ⌘0")
                }.padding(13).background(Ink.rail).overlay(alignment:.bottom) { Divider() }
            }
            .scrollContentBackground(.hidden)
            .background(Ink.rail)
            .safeAreaInset(edge: .bottom,spacing:0) {
                VStack(alignment:.leading, spacing:10) {
                    Menu("备份与导入",systemImage:"externaldrive") {
                        Button("主密码恢复与演练…") { rescue = true }
                        Button("导出加密备份…") { s.backup() }
                        Button("从备份找回项目…") { pickingBackup = true }
                        Button("备份与恢复…") { recovering = true }
                        Divider()
                        Button("导入账户 CSV…") { importing = true }
                    }.menuStyle(.borderlessButton)
                    Button("保险箱健康…",systemImage:"heart.text.square") { health = true }
                    Button(action:{ syncSheet = true }) {
                        Label(s.syncing ? "正在同步…" : s.syncHint.isEmpty ? "文件夹同步…" : s.syncHint,systemImage:s.syncHint.isEmpty ? "arrow.triangle.2.circlepath" : "exclamationmark.circle.fill")
                            .foregroundStyle(s.syncHint.isEmpty ? Ink.type : Ink.brass)
                    }.disabled(s.syncing)
                    SettingsLink { Label("偏好设置", systemImage:"gearshape") }
                    Text(minutes == Privacy.never ? "闲置自动锁定已关闭" : "闲置 \(Privacy.idleLabel(minutes))自动锁定").font(.caption).foregroundStyle(.secondary)
                }.buttonStyle(.plain).font(.callout).padding(13)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .background(Ink.paper).overlay(alignment:.top) { Divider() }
            }.navigationSplitViewColumnWidth(min: 196, ideal: 220, max: 340)
        } content: {
            VStack(spacing:0) {
            SearchHeader(s:s,order:$order,text:$query,favorites:$favoritesFirst,cards:$cards,count:rows.count,timeline:timeline) { step in
                if step == 0 && !rows.isEmpty { s.rememberQuery(query) }
                marked.removeAll()
                selected = step == 0 ? (results.selected(selected)?.id ?? rows.first?.id) : results.step(selected,direction:step)
            }
            Divider()
            if marked.count > 1 {
                HStack {
                    Text("已选 \(marked.count) 项").font(.callout)
                    Spacer()
                    Button("批量整理") { batch = true }
                    Button("取消") { marked.removeAll(); selected = nil }
                }.controlSize(.small).padding(8)
            }
            ItemBrowser(s:s,results:results,query:query,selection:$selected,marked:$marked,cards:cards,timeline:timeline ? filter : nil,edit:{ draft = $0 },favorite:{ item in
                var changed = item
                changed.star.toggle()
                s.performEdit { _ = await update(changed) }
            },remove:{ deleting = $0 })
            }
            .background(Ink.page)
            .navigationSplitViewColumnWidth(min:240,ideal:cards ? 410 : 326,max:820)
        } detail: {
            if let i = results.selected(selected) {
                Detail(s:s, item:i, edit:{ draft = i }, favorite:{
                    var changed = i
                    changed.star.toggle()
                    s.performEdit { _ = await update(changed) }
                }, delete:{ deleting = i }).id(i.id)
            } else {
                Overview(security:{ securityOpen = true },name:s.slot.name,catalog:s.catalog,recent:s.recent.ids,openItem:{ s.requested = $0 },generate:{ s.generatorOpen = true },filter:{ key in
                    marked.removeAll(); filter = key; query = ""; selected = nil
                },create:{ create(.login) },migrate:{ importing = true },organize:{ organizeOpen = true },
                   wallet:{ walletOpen = true },cabinet:{ cabinetOpen = true })
            }
        }
        .disabled(s.saving)
        .toolbarBackground(Ink.rail,for:.windowToolbar)
        .toolbar {
            Button("批量整理",systemImage:"checklist") { batch = true }
                .disabled(rows.isEmpty || s.saving).keyboardShortcut("b",modifiers:[.command,.shift]).help("批量整理当前结果 ⇧⌘B")
            Button("密码生成器",systemImage:"key.fill") { s.generatorOpen = true }
                .keyboardShortcut("g",modifiers:[.command,.shift]).help("密码生成器 ⇧⌘G")
            Menu {
                Button("个人档案",systemImage:"person.crop.rectangle.stack") { draft = Item.person() }
                TemplateMenu(s:s) { draft = $0 }
                WalletMenu { draft = $0 }
                ForEach(Kind.allCases,id: \.self) { kind in
                    Button(kind.title,systemImage:kind.symbol) { create(kind) }
                }
            } label: {
                Label("新建项目",systemImage:"plus")
            } primaryAction: {
                if filter == "people" { draft = Item.person() }
                else if let family = AssetFamily.allCases.first(where:{ $0.key == filter }) {
                    if family.profiles.count == 1, let profile = family.profiles.first { draft = profile.make() }
                    else { ledger = true }
                } else { create(Kind.allCases.first { filter == "k:" + $0.rawValue } ?? .login) }
            }
            .disabled(s.saving).keyboardShortcut("n").help("新建当前类型，点箭头选择其他类型")
            Button("保险箱概览",systemImage:"house") { marked.removeAll(); selected = nil; filter = "*"; query = "" }
                .keyboardShortcut("0").help("返回保险箱概览 ⌘0")
            if s.saving { ProgressView("正在保存…").controlSize(.small) }
            ClipClock(s:s).font(.caption)
            Button("锁定",systemImage:"lock.fill") { s.lock() }.help("锁定 ⌘L")
        }
        .overlay(alignment:.bottom) {
            CopyNotice(status:s.clipboard,notice:s.notice)
        }
        .onChange(of:s.requested,initial:true) {
            if let id = s.requested {
                marked.removeAll(); filter = "*"; query = ""; selected = id; s.requested = nil
            }
        }
        .onChange(of:selected) { _,id in if let id, filter != "recent" { s.visit(id) } }
        .sheet(item:$smart) { folder in
            SmartEditor(s:s,rule:folder) { key in filter = key; query = ""; selected = nil }
        }
        .sheet(item:$s.browserTask,onDismiss:{
            if let webDraft { draft = webDraft; self.webDraft = nil }
        }) { request in
            if request.kind == .matches {
                Quick(s:s,web:request)
            } else {
            WebPanel(s:s,request:request) { item in
                webSave = WebSave(site:request.site,original:s.catalog.item(item.id),generated:request.kind == .prepare || request.kind == .change)
                webDraft = item
                s.browserTask = nil
            }
            }
        }
        .sheet(isPresented:$s.generatorOpen) { Generator(s:s) }
        .sheet(isPresented:$passwordSheet) { PasswordSheet(s:s) }
        .sheet(isPresented:$moving) {
            CategoryRename(s:s,source:sourceCategory) { name in filter = "c:" + name; query = ""; selected = nil }
        }
        .sheet(isPresented:$pickingBackup) {
            BackupPicker(s:s) { id in
                filter = "*"; query = ""; selected = id; pickingBackup = false
            }
        }
        .onChange(of:term) { marked.removeAll() }
        .onChange(of:filter) {
            marked.removeAll()
            if ["added","modified","duplicates"].contains(filter ?? "") { showTimeline = true }
            if filter?.hasPrefix("c:") == true { showFolders = true }
            if filter?.hasPrefix("t:") == true { showTags = true }
        }
        .onChange(of:s.catalog.revision) { marked.removeAll() }
        .sheet(isPresented:$batch) {
            BatchView(s:s,rows:rows,preselected:marked.count > 1 ? marked : [])
        }
        .sheet(isPresented:$cabinetOpen,onDismiss:{
            if let nextAsset, s.box != nil { draft = nextAsset }
            self.nextAsset = nil
        }) {
            CabinetDesk(s:s) { item in nextAsset = item; cabinetOpen = false }
        }
        .sheet(isPresented:$walletOpen,onDismiss:{
            if let nextAsset { draft = nextAsset; self.nextAsset = nil }
        }) {
            WalletDesk(s:s) { item in nextAsset = item; walletOpen = false }
        }
        .sheet(isPresented:$ledger,onDismiss:{
            if let nextAsset { draft = nextAsset; self.nextAsset = nil }
        }) {
            AssetDesk(s:s,initial:filter) { item in nextAsset = item; ledger = false }
        }
        .sheet(isPresented:$securityOpen) { SecurityDesk(s:s) }
        .sheet(isPresented:$organizeOpen) { OrganizerDesk(s:s) }
        .sheet(isPresented:$reviewOpen) { ReviewDesk(s:s) }
        .sheet(isPresented:$health) { HealthView(s:s) }
        .sheet(isPresented:$recovering) {
            RecoveryView(s:s) { id in
                filter = "*"; query = ""; selected = id; recovering = false
            }
        }
        .sheet(isPresented:$rescue) { EmergencyView(s:s) }
        .sheet(isPresented:$syncSheet) { SyncView(s:s) }
        .sheet(isPresented:$importing) {
            ImportSheet(s:s) { filter = "c:导入账户"; query = ""; selected = nil }
        }
        .sheet(item:$draft,onDismiss:{ webSave = nil }) { item in
            Editor(item:item,categories:categories,webSave:webSave) { value in
                s.performEdit {
                    guard await update(value) else { return }
                    if !s.catalog.accepts(value,filter:filter) { filter = "*" }
                    if !value.matches(query) { query = "" }
                    selected = value.id; draft = nil
                }
            }.environmentObject(s)
        }
        .alert("移入本机回收站？",isPresented:Binding(get:{ deleting != nil },set:{ if !$0 { deleting = nil } }),presenting:deleting) { i in
            Button("移入回收站",role:.destructive) { s.performEdit { if await s.trash(i) { selected = nil } } }
            Button("取消",role:.cancel) {}
        } message: { i in Text(i.name + " 将从当前库移除。下次手动同步可能把删除操作传到另一台 Mac。") }
    }
}
#if DEBUG
if CommandLine.arguments.contains("--layout-check") && ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true" {
    MainActor.assumeIsolated { LayoutCheck.run() }
    exit(0)
}
#endif
KongPass.main()

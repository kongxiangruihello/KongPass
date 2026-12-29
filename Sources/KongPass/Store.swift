import SwiftUI
import AppKit
import CryptoKit
import VaultCore

@MainActor final class Store: ObservableObject {
    @Published private(set) var accessRecent = RecentAccounts()
    @Published private(set) var recent = RecentAccounts()
    @Published private(set) var review = ReviewPlan()
    @Published private(set) var reviewUnavailable = false
    private func reviewKey(_ box:Box) -> String {
        "review." + slot.id + "." + box.salt.base64EncodedString()
    }
    @discardableResult func updateReview(_ next:ReviewPlan) -> Bool {
        guard let box, !reviewUnavailable, !syncing, !busy, !updating else { return false }
        do {
            let bytes = try box.sealReview(next)
            UserDefaults.standard.set(bytes,forKey:reviewKey(box))
            review = next
            return true
        } catch { self.error = "本机整改设置未保存，请检查容量。"; return false }
    }
    private var sampled:UUID?
    private var resampleAt = Date.distantPast
    func setHistory(_ enabled:Bool) {
        var next = review
        next.history = enabled ? [] : nil
        next.sample(audit)
        if updateReview(next) { sampled = nil }
    }
    private func sampleIfNeeded() {
        guard box != nil, review.history != nil, !reviewUnavailable, !busy, !syncing, !updating,
              sampled != catalog.revision || Date() >= resampleAt else { return }
        var next = review
        next.sample(audit)
        sampled = catalog.revision
        resampleAt = Calendar.current.dateInterval(of:.day,for:Date())?.end ?? Date().addingTimeInterval(3600)
        if next.history != review.history { updateReview(next) }
    }
    func markImportant(_ id:UUID) {
        tick()
        guard catalog.item(id)?.info.type == .login else { return }
        var next = review
        if !next.important.insert(id).inserted { next.important.remove(id) }
        updateReview(next)
    }
    func blocksRemoval(_ ids:Set<UUID>) -> Bool {
        reviewUnavailable || !review.important.isDisjoint(with:ids)
    }
    var removalWarning:String {
        reviewUnavailable ? "本机保护设置无法读取，已暂停移除操作。请在账户检查中核对。" : "包含重要账户。请先在详情中取消保护。"
    }
    func resetBadReview() {
        guard reviewUnavailable, let box, !busy, !syncing, !updating else { return }
        let key = reviewKey(box)
        if let data = UserDefaults.standard.data(forKey:key) {
            UserDefaults.standard.set(data,forKey:key+".damaged."+UUID().uuidString)
        }
        UserDefaults.standard.removeObject(forKey:key)
        review = ReviewPlan()
        reviewUnavailable = false
    }
    @Published private(set) var folders: [SmartFolder] = []
    @Published private(set) var patterns: [ItemPattern] = []
    private var patternsUnavailable = false
    private var foldersUnavailable = false
    var migrationBlocked:Bool { reviewUnavailable || patternsUnavailable || foldersUnavailable }
    private func patternKey(_ b:Box) -> String { "patterns." + slot.id + "." + b.salt.base64EncodedString() }
    func savePatterns(_ list:[ItemPattern]) -> Bool {
        tick()
        guard let box, !busy, !syncing, !updating, !patternsUnavailable, let bytes = try? box.sealPatterns(list) else { return false }
        UserDefaults.standard.set(bytes,forKey:patternKey(box))
        patterns = list
        return true
    }
    private func folderKey(_ b:Box) -> String { "smart." + slot.id + "." + b.salt.base64EncodedString() }
    func saveFolders(_ list:[SmartFolder]) -> Bool {
        tick()
        guard let box, !busy, !syncing, !updating, !foldersUnavailable, let bytes = try? box.sealFolders(list) else { return false }
        UserDefaults.standard.set(bytes,forKey:folderKey(box))
        folders = list
        return true
    }
    func togglePin(_ id:UUID) async {
        tick()
        guard box != nil, !busy, !syncing, !updating, let index = items.firstIndex(where:{ $0.id == id }) else { return }
        var next = items
        next[index].info.pinned = items[index].isPinned ? nil : true
        _ = await save(next)
    }
    func visit(_ id: UUID) {
        tick()
        guard box != nil, let entry = catalog.item(id) else { return }
        if accessRecent.ids.first != id { accessRecent.visit(id) }
        guard entry.info.type == .login else { return }
        if recent.ids.first != id { recent.visit(id) }
        if review.track && !(review.visits[id].map { Calendar.current.isDateInToday($0) } ?? false) {
            var next = review
            next.record(id)
            updateReview(next)
        }
    }
    func combine(_ primary: Item, _ other: Item) async -> Bool {
        tick()
        guard box != nil, !busy, !syncing, let a = catalog.item(primary.id), let b = catalog.item(other.id),
              a == primary, b == other else { return false }
        do {
            guard !blocksRemoval([b.id]) else { error = removalWarning; return false }
            let merged = try AccountKey.merge(keeping:a,removing:b)
            guard await organize(items.filter { $0.id != b.id }.map { $0.id == a.id ? merged : $0 },label:"合并账户",removed:[b]) else { return false }
            clear()
            message("已合并，另一项保存在回收站")
            return true
        } catch { self.error = "合并失败，请检查验证码密钥和磁盘空间。"; return false }
    }
    @Published var browserTask: WebAction?
    @Published var generatorOpen = false
    @Published var requested: UUID?
    @Published var shortcutReady = false
    @Published private(set) var searches = SessionQueries()
    @Published var keepSearches = UserDefaults.standard.bool(forKey:"sessionQueries") {
        didSet {
            UserDefaults.standard.set(keepSearches,forKey:"sessionQueries")
            if !keepSearches { clearSearches() }
        }
    }
    func clearSearches() { searches = SessionQueries() }
    func rememberQuery(_ query:String) {
        guard box != nil, keepSearches else { return }
        searches.record(query)
    }
    private struct SearchKey: Equatable {
        let query: String
        let filter: String?
        let favorites: Bool
        let order: AccountOrder
        let recent: [UUID]
    }
    private var latest: (SearchKey,BrowserResults)?
    private var quickCache:(query:String,scope:AccessScope,recent:[UUID],hits:[AccessHit])?
    func clearAccessResults() { quickCache = nil }
    func accessResults(_ query:String,scope:AccessScope) -> [AccessHit] {
        guard box != nil else { return [] }
        if let cache = quickCache, cache.query == query, cache.scope == scope,
           cache.recent == accessRecent.ids { return cache.hits }
        let hits = catalog.access(query,scope:scope,recent:accessRecent.ids)
        quickCache = (query,scope,accessRecent.ids,hits)
        return hits
    }
    @Published private(set) var catalog = Catalog([]) { didSet { latest = nil; quickCache = nil; drag = nil; if clip?.account != nil { clear() } } }
    func browserResults(_ query:String, filter:String?, favorites:Bool, order:AccountOrder) -> BrowserResults {
        let key = SearchKey(query:query,filter:filter,favorites:favorites,order:order,recent:filter == "recent" ? recent.ids : [])
        if let latest, latest.0 == key { return latest.1 }
        if let latest, latest.0.filter == key.filter, latest.0.order == order,
           latest.0.favorites == favorites, latest.0.recent == key.recent,
           let subset = catalog.narrowed(from:latest.1.rows,previous:latest.0.query,query:query) {
            let result = BrowserResults(subset)
            self.latest = (key,result)
            return result
        }
        let matches = catalog.results(query,filter:filter,favorites:favorites,recent:key.recent)
        let dated = filter == "added" || filter == "modified"
        let result = BrowserResults(dated ? matches : order.sorted(matches,favorites:favorites))
        latest = (key,result)
        return result
    }
    var items: [Item] { catalog.items }
    var audit: Audit { catalog.audit }
    var idleMinutes: Int { Privacy.timeout(UserDefaults.standard.integer(forKey:"idleMinutes")) }
    var clearSeconds: Int { Privacy.lifetime(UserDefaults.standard.integer(forKey:"clearSeconds")) }
    @Published var box: Box?
    @Published var error = ""
    @Published var updating = false
    @Published var busy = false
    @Published var syncing = false
    @Published var notice = ""
    private var verifiedDigest: Data?
    @Published var restore: URL? { didSet { verifiedDigest = nil } }
    @Published var generation = UUID()
    @Published var unlockRequest: UUID?
    var vaultWindowMounted = false
    @Published private(set) var quickPrompt:UUID?

    // The main window owns sleep, screen lock and idle observers. Never unlock without it.
    func quickDestination() -> String {
        tick()
        quickPrompt = nil
        guard vaultWindowMounted else { requestUnlock(); return "vault" }
        if canStartQuickTouch {
            unlockRequest = nil
            quickPrompt = UUID()
        }
        return "quick"
    }
    var canStartQuickTouch:Bool {
        vaultWindowMounted && box == nil && !busy && !updating && !syncing && !presenting &&
        restore == nil && browserTask == nil && error.isEmpty
    }
    func takeQuickPrompt(key:Bool) -> Bool {
        guard key, quickPrompt != nil else { return false }
        quickPrompt = nil
        return canStartQuickTouch
    }
    func clearQuickPrompt() { quickPrompt = nil }

    func deviceMethods() -> (touch:Bool,mac:Bool,requiresMaster:Bool) {
        guard !busy, box == nil, let handle = try? FileHandle(forReadingFrom:file) else { return (false,false,false) }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount:52), let salt = try? Box.getSalt(header) else { return (false,false,false) }
        guard DeviceRule.read(salt,in:slot.folder).allows() else { return (false,false,true) }
        let touch = Finger.enabled(salt,in:slot.folder) && Finger.problem == nil
        let mac = Finger.enabled(salt,in:slot.folder,mac:true) && Finger.issue(mac:true) == nil
        return (touch,mac,false)
    }
    func requestUnlock() {
        guard box == nil, restore == nil, !busy, !presenting, !syncing, !updating else { return }
        unlockRequest = UUID()
    }
    @Published var macUnlock = false
    @Published var rule = DeviceRule()
    func setInterval(_ days:Int) -> Bool {
        guard let box, !busy, !updating, !syncing else { return false }
        do {
            rule = try DeviceRule.set(days,salt:box.salt,in:base,lastMaster:masterTime)
            cancelBrowserAccess()
            touchStatus = ""
            return true
        } catch { touchStatus = "未能保存解锁设置，请检查文件权限。"; return false }
    }
    func refreshDeviceRule() {
        guard let box, !busy else { return }
        let current = DeviceRule.read(box.salt,in:base)
        if rule.days != current.days || rule.verified != current.verified { rule = current }
    }
    private var masterTime:Date?
    @Published var biometric = false
    private(set) var snapshot: Data? { didSet { lastOrganization = nil } }
    private var lastOrganization:(label:String,before:Data)?
    var organizationUndoTitle:String? { lastOrganization?.label }
    func organize(_ proposed:[Item],label:String,removed:[Item] = [],importing:Bool = false) async -> Bool {
        guard let before = snapshot, await save(proposed,removed:removed,importing:importing) else { return false }
        lastOrganization = (label,before)
        return true
    }
    func undoOrganization(_ expected:UUID) async -> Bool {
        tick()
        guard catalog.revision == expected, let lastOrganization,
              await save([],restoring:true,undo:lastOrganization.before) else { return false }
        clear()
        message("已撤销" + lastOrganization.label)
        return true
    }
    @Published private(set) var presenting = Projection.active()
    func togglePresentation() {
        lock()
        do {
            try Projection.set(!presenting)
            presenting = Projection.active()
        } catch {
            presenting = Projection.active()
            self.error = "无法更改投影模式，请检查保险箱目录权限，并暂停投影。"
        }
    }
    #if DEBUG
    var testBoard:NSPasteboard?
    private var copyBoard:NSPasteboard { testBoard ?? .general }
    #else
    private var copyBoard:NSPasteboard { .general }
    #endif
    let clipboard = ClipboardStatus()
    var clip:ClipSession? { clipboard.session }

    // Keep visit bookkeeping off the immediate copy path. Never retain the secret.
    func recordCopy(_ id:UUID) {
        guard clip != nil else { return }
        let token = generation
        DispatchQueue.main.async { [weak self] in
            guard let self, self.generation == token else { return }
            self.visit(id)
        }
    }
    func finishSequence() {
        tick()
        guard let clip, let id = clip.account, clip.seconds(copyBoard.changeCount,now:ProcessInfo.processInfo.systemUptime) > 0,
              box != nil, let row = catalog.item(id), !row.password.isEmpty else { clear(); return }
        copy(row.password)
    }
    func copyCode(_ code:OTP) {
        let now = Date()
        copy(code.code(now),validFor:code.remaining(now))
    }
    private var last = ProcessInfo.processInfo.systemUptime
    private var operation = UUID()
    @Published private(set) var slot = VaultSlot.personal()
    @Published var gateNotice = ""
    private var base: URL { slot.folder }
    func renameSlot(_ target:VaultSlot,to title:String) throws {
        guard !busy, !syncing, !updating else { throw Failure.changed }
        let renamed = try target.rename(title)
        if target.id == slot.id { slot = renamed }
    }
    func select(_ target: VaultSlot) {
        guard !busy, !syncing, !updating else { return }
        lock()
        slot = target
        requestUnlock()
        gateNotice = ""
    }
    func changePassword(_ current: String, _ next: String) async -> Bool {
        tick()
        guard !busy, !syncing, !updating, let box, let snapshot else { return false }
        let token = generation
        busy = true
        defer { if generation == token { busy = false } }
        do {
            let plan = try await Task.detached {
                try PasswordChange(snapshot:snapshot,current:current,next:next)
            }.value
            guard token == generation, self.snapshot == snapshot, !syncing, !updating else { return false }
            guard !migrationBlocked else { return false }
            let updatedReview = try plan.newBox.sealReview(review)
            let updatedPatterns = try plan.newBox.sealPatterns(patterns)
            let updatedRules = try plan.newBox.sealFolders(folders)
            // Stage the local interval before committing the vault with its new salt.
            let policy = DeviceRule.read(box.salt,in:base)
            if policy.days != 0 {
                try policy.afterPasswordChange().save(plan.newBox.salt,in:base)
            }
            try plan.commit(to:file)
            UserDefaults.standard.set(updatedReview,forKey:reviewKey(plan.newBox))
            UserDefaults.standard.removeObject(forKey:reviewKey(box))
            UserDefaults.standard.set(updatedPatterns,forKey:patternKey(plan.newBox))
            UserDefaults.standard.removeObject(forKey:patternKey(box))
            UserDefaults.standard.set(updatedRules,forKey:folderKey(plan.newBox))
            UserDefaults.standard.removeObject(forKey:folderKey(box))
            try? FileManager.default.removeItem(at:Finger.file(box.salt,in:base,mac:true))
            let oldTouch = Finger.file(box.salt,in:base)
            if Finger.enabled(box.salt,in:base) { try? FileManager.default.removeItem(at:oldTouch) }
            UserDefaults.standard.removeObject(forKey:syncKey(box))
            lock()
            gateNotice = "改密成功。请用新密码解锁，重新配置设备解锁、自动备份和同步。"
            if Finger.enabled(box.salt,in:base) || Finger.enabled(box.salt,in:base,mac:true) { gateNotice += "旧设备解锁配置未能移除，仍可能用于恢复的旧库。" }
            return true
        } catch { return false }
    }
    var file: URL { base.appendingPathComponent("vault.kongpass") }
    var exists: Bool { FileManager.default.fileExists(atPath: file.path) }
    @Published var touchStatus = ""
    private func enforceIdleLock() {
        if box != nil && Privacy.expired(last:last,now:ProcessInfo.processInfo.systemUptime,minutes:idleMinutes) { lock() }
    }
    func activity() {
        enforceIdleLock()
        last = ProcessInfo.processInfo.systemUptime
    }
    func tick() {
        if let clip, clip.seconds(copyBoard.changeCount,now:ProcessInfo.processInfo.systemUptime) == 0 { clear() }
        if let task = browserTask, !task.valid() {
            browserTask = nil
            if box == nil { gateNotice = "浏览器请求已过期，请重新点击扩展。" }
            else { message("浏览器请求已过期，请重新点击扩展。") }
        }
        enforceIdleLock()
        if box != nil, !saving, let next = catalog.nextReview, next <= Date() { catalog = Catalog(items,reusing:catalog) }
        sampleIfNeeded()
    }
    private var drag: (token:String, ids:Set<UUID>, deadline:TimeInterval)?
    func beginDrag(_ id:UUID, selection:Set<UUID> = []) -> NSItemProvider {
        let token = UUID().uuidString
        drag = (token,selection.contains(id) ? selection : [id],ProcessInfo.processInfo.systemUptime + 30)
        return NSItemProvider(object:token as NSString)
    }
    func moveDragged(_ tokens:[String], to category:String) -> Bool {
        tick()
        guard let pending = drag, tokens == [pending.token] else { return false }
        drag = nil
        guard pending.deadline >= ProcessInfo.processInfo.systemUptime, box != nil,
              !busy, !syncing, !updating, catalog.categories.contains(category),
              let next = try? BulkEdit.category(category).apply(items,ids:pending.ids) else { return false }
        let count = items.filter { pending.ids.contains($0.id) && $0.category != category }.count
        guard count > 0 else { return false }
        performEdit { [self] in
            if await save(next) { message("已移动 \(count) 项") }
        }
        return true
    }
    func styleKey(_ name:String) -> String {
        guard let box else { return "locked" }
        let tag = HMAC<SHA256>.authenticationCode(for:Data(("KongPass.category.v1/" + name).utf8),using:box.key)
        return "folder." + Data(tag).base64EncodedString()
    }
    private func cancelBrowserAccess() {
        DistributedNotificationCenter.default().postNotificationName(Notification.Name("com.kongoffice.KongPass.lock"),object:nil,userInfo:nil,deliverImmediately:true)
    }
    func lock() {
        cancelBrowserAccess()
        resetChecks()
        backupPlan = nil
        backupStatus = ""
        retryAfter = .distantPast
        drag = nil
        operation = UUID()
        gateNotice = ""
        box = nil
        snapshot = nil
        accessRecent = RecentAccounts()
        recent = RecentAccounts()
        review = ReviewPlan()
        reviewUnavailable = false
        clearSearches()
        browserTask = nil
        generatorOpen = false
        requested = nil
        foldersUnavailable = false
        patternsUnavailable = false
        folders = []
        patterns = []
        catalog = Catalog([])
        biometric = false
        macUnlock = false
        masterTime = nil
        rule = DeviceRule()
        touchStatus = ""
        busy = saving
        restore = nil
        quickPrompt = nil
        unlockRequest = nil
        generation = UUID()
        error = ""
        notice = ""
        clear()
    }
    func clear() {
        Shortcut.shared.cancelSecond()
        if let clip, copyBoard.changeCount == clip.change { copyBoard.clearContents() }
        if clip != nil { clipboard.session = nil }
    }
    func copy(_ value: String, validFor: Int? = nil, followedBy account:UUID? = nil) {
        enforceIdleLock()
        guard box != nil, !value.isEmpty else { return }
        // prepareForNewContents replaces the old payload. Avoid a second clear
        // and a transient empty UI state on rapid repeated copies.
        Shortcut.shared.cancelSecond()
        if let account {
            guard let row = catalog.item(account), !row.password.isEmpty, !row.login.isEmpty,
                  row.login.utf8.elementsEqual(value.utf8),
                  Shortcut.shared.arm({ [weak self] in self?.finishSequence() }) else {
                clear()
                error = "无法启用连续复制，请检查 ⌃⌥⌘P 是否被占用。"
                return
            }
        }
        let lifetime = min(clearSeconds,max(1,validFor ?? clearSeconds))
        let p = copyBoard
        p.prepareForNewContents(with: [.currentHostOnly])
        let entry = NSPasteboardItem()
        guard entry.setData(Data(), forType:.init("org.nspasteboard.ConcealedType")),
              entry.setString(value,forType:.string), p.writeObjects([entry]) else {
            clear()
            error = "无法写入剪贴板。"
            return
        }
        let n = p.changeCount
        clipboard.session = ClipSession(change:n,deadline:ProcessInfo.processInfo.systemUptime+Double(lifetime),account:account)
        clipboard.announce(n,lifetime:lifetime)
        DispatchQueue.main.asyncAfter(deadline: .now()+Double(lifetime)) { if self.clip?.change == n { self.clear() } }
    }
    func message(_ s: String) {
        notice = s
        DispatchQueue.main.asyncAfter(deadline: .now()+3) { if self.notice == s { self.notice = "" } }
    }
    func authenticate(_ pass: String, touch: Bool = false, mac:Bool = false, creating: Bool = false, verifyOnly: Bool = false) {
        guard !presenting, !mac || touch, !touch || (restore == nil && !creating && !verifyOnly) else { return }
        guard !updating, !busy, !syncing, box == nil, !creating || pass.count >= 12 else { return }
        busy = true
        let token = UUID()
        operation = token
        unlockRequest = nil
        let source = restore
        gateNotice = ""
        let local = file
        Task {
            do {
                if verifyOnly {
                    guard let source else { throw Failure.invalid }
                    let summary = try await Task.detached { () throws -> (Data,Int,Int) in
                        let bytes = try Disk.read(source)
                        let key = try Box.derive(pass,salt:Box.getSalt(bytes))
                        let list = try Health.verifiedItems(bytes,box:key)
                        return (Data(SHA256.hash(data:bytes)),list.count,Attachment.size(list))
                    }.value
                    guard token == operation else { return }
                    guard restore == source else { throw Failure.changed }
                    verifiedDigest = summary.0
                    gateNotice = "验证通过 · \(summary.1) 项 · \(summary.2) 字节附件。没有写入或替换任何保险箱。"
                    busy = false
                    return
                }
                let result = try await Task.detached { () throws -> (Box, Catalog, Data) in
                    if creating && source == nil {
                        let b = try Box.derive(pass)
                        return (b, Catalog([]), try b.seal([]))
                    }
                    let bytes = try Disk.read(source ?? local)
                    let salt = try Box.getSalt(bytes)
                    let b = try touch ? Finger.unlock(salt,in:local.deletingLastPathComponent(),mac:mac) : Box.derive(pass, salt: salt)
                    let items = try b.open(bytes)
                    if source != nil { try Health.validateAttachments(items) }
                    return (b,Catalog(items),bytes)
                }.value
                guard token == operation else { return }
                let (b, records, bytes) = result
                if source != nil, let verifiedDigest, Data(SHA256.hash(data:bytes)) != verifiedDigest {
                    self.error = "备份在验证后发生变化。请重新验证后再恢复。"
                    busy = false
                    return
                }
                if let source {
                    guard restore == source, try Disk.read(source) == bytes else { throw Failure.changed }
                }
                if creating || source != nil {
                    try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true,
                        attributes: [.posixPermissions: 0o700])
                    if source != nil && exists {
                        let prior = try Attachment.boundedRead(local,limit:2 * Box.limit)
                        let path = base.appendingPathComponent("BeforeRestore-\(UUID()).kongpass")
                        try Disk.checkedCopy(prior,to:path)
                        if (try? Box.getSalt(prior)) == nil {
                            guard try Attachment.boundedRead(local,limit:2 * Box.limit) == prior else { throw Failure.changed }
                            try bytes.write(to: local, options: .atomic)
                        } else {
                            try Disk.commit(bytes, to: local, replacing: prior)
                        }
                    } else {
                        try Disk.commit(bytes, to: local, replacing: nil)
                    }
                    guard try Disk.read(local) == bytes else { throw Failure.changed }
                }
                gateNotice = ""
                snapshot = bytes
                catalog = records
                masterTime = touch ? nil : Date()
                if !touch { DeviceRule.recordMaster(b.salt,in:base) }
                rule = DeviceRule.read(b.salt,in:base)
                macUnlock = Finger.enabled(b.salt,in:base,mac:true)
                biometric = Finger.enabled(b.salt,in:base)
                restore = nil
                last = ProcessInfo.processInfo.systemUptime
                if let raw = UserDefaults.standard.object(forKey:folderKey(b)) {
                    do {
                        guard let bytes = raw as? Data else { throw Failure.invalid }
                        folders = try b.openFolders(bytes)
                    }
                    catch { foldersUnavailable = true; folders = []; self.error = "智能分类读取失败，已保留原配置并暂停覆盖与改密。" }
                } else { folders = [] }
                if let raw = UserDefaults.standard.object(forKey:patternKey(b)) {
                    do {
                        guard let bytes = raw as? Data else { throw Failure.invalid }
                        patterns = try b.openPatterns(bytes)
                    }
                    catch { patternsUnavailable = true; patterns = []; self.error = "本机模板读取失败，已保留原配置并暂停覆盖与改密。" }
                } else { patterns = [] }
                review = ReviewPlan()
                reviewUnavailable = false
                if let raw = UserDefaults.standard.object(forKey:reviewKey(b)) {
                    do {
                        guard let bytes = raw as? Data else { throw Failure.invalid }
                        review = try b.openReview(bytes)
                    }
                    catch { reviewUnavailable = true; message(removalWarning) }
                }
                backupPlan = UserDefaults.standard.data(forKey:planKey(b)).flatMap { try? JSONDecoder().decode(BackupPlan.self,from:$0) }
                box = b
                if source != nil { configureChecks(monitor:false,automatic:false) }
                if let c = connection, c.enabled, FolderSession.interrupted(folder:c.folder,local:local,salt:b.salt) {
                    syncHint = "同步中断，请核对"
                }
                if PendingSave.pending(base) {
                    do {
                        switch try PendingSave.reconcile(base,current:bytes) {
                        case .previous: self.error = "上次保存中断，当前仍为保存前版本。请核对最近修改。"
                        case .completed: self.error = "上次保存已写入，当前库与预期文件一致。"
                        case .uncertain: self.error = "无法确认上次写入结果。保存前副本已另存为 BeforeInterruption 文件，请核对。"
                        case .damaged: self.error = "保存标记或历史副本异常。已保留异常标记，请立即导出加密备份。"
                        }
                    } catch { self.error = "无法核对上次保存。请导出备份，检查磁盘空间和权限后重新解锁。" }
                }
                busy = false
                sampleIfNeeded()
                scheduledBackup()
                if source != nil { message("已恢复 \(records.items.count) 条记录") }
            } catch {
                guard token == operation else { return }
                busy = false
                if touch {
                    gateNotice = mac ? "Mac 密码验证未完成，可重试或输入保险箱主密码。" : "触控 ID 验证未完成，可重试或输入保险箱主密码。"
                } else {
                    self.error = "无法打开或保存保险箱，请检查主密码、文件和写入权限。"
                }
            }
        }
    }
    @Published private(set) var backupPlan: BackupPlan?
    @Published private(set) var copyingBackup = false
    @Published private(set) var backupStatus = ""
    private var retryAfter = Date.distantPast
    private func planKey(_ box:Box) -> String { "backups." + slot.id + "." + box.salt.base64EncodedString() }
    func configureBackup(_ plan:BackupPlan) {
        guard let box, !copyingBackup, let data = try? JSONEncoder().encode(plan) else { return }
        UserDefaults.standard.set(data,forKey:planKey(box))
        backupPlan = plan
        retryAfter = .distantPast
        backupStatus = ""
    }
    func scheduledBackup(force:Bool = false) {
        guard let box, let snapshot, let plan = backupPlan, plan.enabled,
              !copyingBackup, !busy, !syncing, !updating,
              force || (Date() >= retryAfter && plan.due(Date())) else { return }
        let token = generation
        let key = planKey(box)
        let local = file
        copyingBackup = true
        backupStatus = "正在写入并验证备份…"
        Task {
            defer { copyingBackup = false }
            do {
                let result = try await Task.detached(priority:.utility) { () throws -> (BackupPlan,Int) in
                    var updated = plan
                    guard try Disk.read(local) == snapshot else { throw Failure.changed }
                    let skipped = try updated.run(snapshot,box:box)
                    return (updated,skipped)
                }.value
                UserDefaults.standard.set(try JSONEncoder().encode(result.0),forKey:key)
                if let current = self.box, planKey(current) == key {
                    backupPlan = result.0
                    if result.1 > 0 { message("旧备份异常，请检查保险箱健康") }
                    backupStatus = result.1 == 0 ? "已核对文件并验证解密" : "备份验证通过，\(result.1) 个异常旧文件未清理"
                }
            } catch {
                guard generation == token else { return }
                retryAfter = Date().addingTimeInterval(300)
                backupStatus = "备份失败，请检查目录、空间和文件权限。5 分钟后重试。"
                message("自动备份失败，请查看备份设置")
            }
        }
    }
    func archive(_ area:Recovery.Area) -> Recovery? {
        if area != .automatic { return recovery }
        guard let folder = backupPlan?.folder, let box, FileManager.default.fileExists(atPath:folder.path) else { return nil }
        return Recovery(root:folder,box:box)
    }
    var recovery: Recovery? { box.map { Recovery(root:base,box:$0) } }
    func trash(_ item:Item) async -> Bool {
        tick()
        guard let current = catalog.item(item.id), Merge.equal(current,item) else { return false }
        guard !blocksRemoval([current.id]) else { error = removalWarning; return false }
        guard await save(items.filter { $0.id != current.id },removed:[current]) else { return false }
        clear()
        message("已移入本机回收站")
        return true
    }

    @Published private(set) var saving = false

    // Reject actions queued for a different session or an obsolete list.
    func performEdit(_ action:@escaping @MainActor () async -> Void) {
        let token = generation, revision = catalog.revision
        guard box != nil, !busy, !syncing, !updating else { return }
        Task { @MainActor in
            self.enforceIdleLock()
            guard self.generation == token, self.catalog.revision == revision,
                  self.box != nil, !self.busy, !self.syncing, !self.updating else { return }
            await action()
        }
    }

    func save(_ proposed:[Item], restoring:Bool = false, removed:[Item] = [],
              importing:Bool = false, undo:Data? = nil) async -> Bool {
        enforceIdleLock()
        guard !busy, !saving, !syncing, !updating, let box, let snapshot else { return false }
        let token = generation, previous = catalog, destination = file
        let policy = review, unavailable = reviewUnavailable
        saving = true
        busy = true
        defer {
            saving = false
            busy = false
            if generation == token { sampleIfNeeded() }
        }
        do {
            let outcome = try await Task.detached(priority:.userInitiated) { () throws -> VaultWriter.Outcome? in
                let next = try undo.map { try Health.verifiedItems($0,box:box) } ?? proposed
                guard policy.permits(previous.items,replacingWith:next),
                      !unavailable || Set(previous.items.map(\.id)).isSubset(of:Set(next.map(\.id))) else { return nil }
                return try VaultWriter.write(file:destination,box:box,snapshot:snapshot,previous:previous,
                    proposed:next,restoring:restoring,removed:removed,importing:importing)
            }.value
            // Lock clears the UI immediately. The accepted write may finish, but
            // never repopulate secrets or run success actions in a later session.
            guard generation == token, self.box != nil else {
                gateNotice = outcome == nil ? "保存被保护设置阻止，请解锁核对。" : "锁定前的保存已完成。"
                return false
            }
            guard let outcome else { error = removalWarning; return false }
            self.snapshot = outcome.bytes
            catalog = outcome.catalog
            if outcome.cleanupPending { error = "已保存，但清理未完成。请重新解锁核对历史版本。" }
            return true
        } catch {
            let reason:String
            switch error as? Failure {
            case .changed: reason = "磁盘内容已变化或写入核对未通过。请锁定后重新打开，核对当前库与历史版本。"
            case .tooLarge: reason = "容量超限。请减少附件或记录后重试，保险箱上限 64 MiB。"
            default: reason = "未能确认保存结果，请检查权限、磁盘空间和历史版本。"
            }
            if generation == token {
                self.error = reason + (removed.isEmpty ? "" : " 回收站可能保留额外副本。")
            } else { gateNotice = "锁定前的保存未能确认，请解锁核对。" }
            return false
        }
    }
    func configureTouch(remove:Bool = false, mac:Bool = false, password:String = "") {
        guard let box, !busy, !syncing, !updating else { return }
        let token = operation
        let destination = Finger.file(box.salt,in:base,mac:mac)
        let name = mac ? "Mac 密码" : "Touch ID"
        busy = true
        touchStatus = ""
        Task {
            defer { if operation == token { busy = false } }
            do {
                if remove {
                    try FileManager.default.removeItem(at:destination)
                } else {
                    let valid = try await Task.detached { try Box.derive(password,salt:box.salt).key == box.key }.value
                    guard token == operation else { return }
                    guard valid else { touchStatus = "主密码不正确，原设置未改变。"; return }
                    let record = try await Task.detached { try Finger.make(box,mac:mac) }.value
                    guard token == operation else { return }
                    try record.write(to:destination,options:.atomic)
                    DeviceRule.recordMaster(box.salt,in:base)
                    masterTime = Date()
                    rule = DeviceRule.read(box.salt,in:base)
                }
                cancelBrowserAccess()
                if mac { macUnlock = !remove } else { biometric = !remove }
                touchStatus = (remove ? "已关闭" : "已启用") + name + "解锁。"
            } catch {
                guard token == operation else { return }
                touchStatus = "未能更改" + name + "解锁。请检查系统支持和授权，原设置未改变。"
            }
        }
    }
    func importAccounts(_ incoming:[Item]) async -> Bool {
        guard !incoming.isEmpty, await organize(items + incoming,label:"导入账户",importing:true) else { return false }
        message("已导入 " + String(incoming.count) + " 个项目")
        return true
    }
    @Published private(set) var syncHint = ""
    @Published private(set) var checkingFolder = false
    private var checkingID = UUID()
    private func resetChecks() {
        checkingID = UUID()
        checkingFolder = false
        syncHint = ""
    }
    func configureChecks(monitor:Bool,automatic:Bool) {
        guard let box, var c = connection, c.enabled, !syncing else { return }
        c.monitor = monitor
        c.automatic = monitor && automatic && c.peer != nil && c.peerDigest != nil
        resetChecks()
        do { try remember(c,for:box) }
        catch { self.error = "同步监控设置未保存，请重新检查。" }
        objectWillChange.send()
    }
    private var canCheck:Bool {
        box != nil && !syncing && !busy && !copyingBackup && !updating && !presenting &&
        browserTask == nil && NSApp.modalWindow == nil && !NSApp.windows.contains { $0.attachedSheet != nil }
    }
    func checkFolder() {
        guard canCheck, !checkingFolder, let snapshot, let c = connection, c.enabled, c.monitor == true else { return }
        let id = UUID()
        checkingID = id
        checkingFolder = true
        let token = generation
        let local = file
        guard let salt = box?.salt else { checkingFolder = false; return }
        Task {
            defer { if checkingID == id { checkingFolder = false } }
            do {
                let changed = try await Task.detached(priority:.utility) {
                    if FolderSession.interrupted(folder:c.folder,local:local,salt:salt) { return true }
                    return try FolderSession.changed(folder:c.folder,device:c.device,peer:c.peer,source:snapshot,digest:c.digest,peerDigest:c.peerDigest)
                }.value
                guard token == generation, id == checkingID, self.snapshot == snapshot, canCheck else { return }
                if !changed { syncHint = ""; return }
                let plan = try await previewSync(c.folder)
                guard token == generation, id == checkingID, canCheck else { return }
                guard plan.needsSync else { syncHint = ""; return }
                if c.automatic == true, !reviewUnavailable, plan.allowsQuick(protected:review.important,automatic:true) {
                    try await commitSync(plan,choices:[:],mode:"自动")
                    if token == generation { message("本机已同步，请等待云盘传输") }
                    return
                }
                let hint = plan.recovering ? "同步中断，请核对" :
                    plan.merge.differences.contains(where:{ $0.conflict }) ? "同步冲突待处理" :
                    plan.peerChanged ? "另一台有新版本" : "本机有待同步内容"
                if hint != syncHint { message(hint + " · 点击侧栏同步查看") }
                syncHint = hint
            } catch {
                guard token == generation, id == checkingID else { return }
                syncHint = "检查同步文件夹"
            }
        }
    }
    private func syncKey(_ b: Box) -> String { slot.syncKey(b.salt) }
    var connection: Connection? {
        guard let box, let data = UserDefaults.standard.data(forKey:syncKey(box)) else { return nil }
        return try? JSONDecoder().decode(Connection.self,from:data)
    }
    private func remember(_ c: Connection, for b: Box) throws {
        UserDefaults.standard.set(try JSONEncoder().encode(c),forKey:syncKey(b))
    }
    func disableSync() -> Bool {
        guard !syncing, var c = connection, let box else { return false }
        resetChecks()
        c.enabled = false
        c.automatic = false
        c.monitor = false
        do { try remember(c,for:box); objectWillChange.send(); return true }
        catch { return false }
    }
    func previewSync(_ folder: URL) async throws -> FolderSession {
        guard let box, let snapshot, !syncing else { throw SyncIssue.changed }
        let token = generation
        let local = file
        guard !folder.resolvingSymlinksInPath().standardizedFileURL.path.appending("/").hasPrefix(VaultSlot.root.resolvingSymlinksInPath().standardizedFileURL.path + "/") else { throw SyncIssue.unavailable }
        let records = items
        let old = connection
        let known = old?.folder.standardizedFileURL.path == folder.standardizedFileURL.path ? old : nil
        let plan = try await Task.detached {
            try FolderSession(folder:folder,device:known?.device ?? UUID(),expectedPeer:known?.peer,
                              connected:known != nil,local:local,source:snapshot,box:box,items:records,
                              expectedDigest:known?.digest,expectedPeerDigest:known?.peerDigest)
        }.value
        guard token == generation, self.snapshot == snapshot else { throw SyncIssue.changed }
        return plan
    }
    func commitSync(_ plan: FolderSession, choices:[UUID:Decision],mode:String = "手动") async throws {
        guard let box, let snapshot, !syncing, !busy, !updating else { throw SyncIssue.changed }
        guard plan.matchesSnapshot(snapshot), !PendingSave.pending(base) else { throw SyncIssue.changed }
        if mode != "手动" {
            guard plan.allowsQuick(protected:review.important,automatic:mode == "自动") else { throw SyncIssue.changed }
        }
        let previous = connection
        let same = previous?.device == plan.device && previous?.enabled == true
        resetChecks()
        syncing = true
        defer { syncing = false; sampleIfNeeded() }
        let token = generation
        let local = file
        guard !reviewUnavailable, review.permits(items,replacingWith:try plan.merge.resolve(choices)) else { throw SyncIssue.changed }
        do {
        let outcome = try await Task.detached {
            guard try Disk.read(local) == snapshot else { throw SyncIssue.changed }
            let (bytes,items) = try plan.commit(box:box,local:local,choices:choices,journal:true)
            return (bytes,Catalog(items),Data(SHA256.hash(data:bytes)),plan.peerDigest)
        }.value
        var next = Connection(folder:plan.folder,device:plan.device,peer:plan.peer,date:Date(),
                              digest:outcome.2,enabled:true)
        next.peerDigest = outcome.3
        next.monitor = same && previous?.monitor == true
        next.automatic = same && previous?.automatic == true && !plan.recovering
        next.history = previous?.history
        let diffs = plan.merge.differences
        next.record((plan.recovering ? "恢复" : mode) + " · 差异 \(diffs.count) 项，冲突 \(diffs.filter { $0.conflict }.count) 项")
        try remember(next,for:box)
        do { try plan.finishJournal(box:box) }
        catch {
            if generation == token { syncHint = "同步记录未清理，请重新核对" }
        }
        guard generation == token else { return }
        self.snapshot = outcome.0
        catalog = outcome.1
        clear()
        } catch {
            if same, var c = previous {
                c.automatic = false
                c.record(mode + " · 未完成，需重新预览")
                do { try remember(c,for:box) }
                catch { self.error = "未能保存暂停自动同步的设置，请核对连接。" }
            }
            if generation == token {
                syncHint = "同步中断，请核对"
                if (error as? SyncIssue) == .partial {
                    lock()
                    gateNotice = "同步写入中断。请解锁后打开同步，重新预览核对。"
                }
            }
            throw error
        }
    }
    func backup() {
        let token = generation
        let p = NSSavePanel()
        p.message = "为保护旧备份，请使用未占用的文件名。"
        p.nameFieldStringValue = "KongPass-\(Int(Date().timeIntervalSince1970)).kongpass"
        guard p.runModal() == .OK, token == generation, let url = p.url, let snapshot,
              url.resolvingSymlinksInPath() != file.resolvingSymlinksInPath() else { return }
        do {
            guard box != nil, try Disk.read(file) == snapshot else { throw Failure.changed }
            try Health.validateAttachments(items)
            try Disk.checkedCopy(snapshot,to:url)
            message("加密备份已写入并核对")
        } catch Failure.changed {
            self.error = "当前库与磁盘内容不一致，请锁定并重新解锁后再备份。"
        } catch { self.error = "备份未完成，请检查保险箱健康、目标文件名和目录权限。" }
    }
}

#if DEBUG
extension Store {
    // Only used by the CI layout harness, with a disposable folder and simulated records.
    static func checkBackgroundWrites() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:root) }
        let s = Store()
        s.slot = VaultSlot.personal(in:root)
        let key = Box(salt:Data(repeating:5,count:16),key:SymmetricKey(size:.bits256))
        let initial = try key.seal([])
        try Disk.checkedCopy(initial,to:s.file)
        s.box = key
        s.snapshot = initial
        var items = (0..<5000).map { n -> Item in
            var item = Item(kind:.login)
            item.name = "Fixture " + String(n)
            item.login = "test-" + String(n)
            return item
        }
        for n in 0..<4 {
            items[n].info.files = [try Attachment(name:"fixture.bin",bytes:Data(repeating:7,count:Attachment.limit))]
        }
        let start = ProcessInfo.processInfo.systemUptime
        let probe = Task { @MainActor in
            precondition(s.saving && s.busy)
            let duplicate = await s.save([])
            precondition(!duplicate)
            s.select(VaultSlot.personal(in:root.appendingPathComponent("other")))
            precondition(s.slot.folder == root)
            return ProcessInfo.processInfo.systemUptime-start
        }
        let ok = await s.save(items)
        let delay = await probe.value
        precondition(ok && !s.saving && !s.busy && s.items.count == 5000)
        let elapsed = ProcessInfo.processInfo.systemUptime-start
        print("Background save 5000 items 32 MiB attachments: main probe ms=\(delay*1000), total seconds=\(elapsed)")
        let file = s.file
        let lock = Task { @MainActor in
            precondition(s.saving)
            s.lock()
            precondition(s.busy && s.box == nil && s.items.isEmpty && s.snapshot == nil)
        }
        let applied = await s.save([items[0]])
        await lock.value
        precondition(!applied && !s.busy && !s.saving && s.box == nil && s.items.isEmpty && s.snapshot == nil)
        let disk = try Health.verifiedItems(Disk.read(file),box:key)
        precondition(disk.count == 1 && disk[0].id == items[0].id && !PendingSave.pending(root))
        print("Save overlap, slot switch and lock isolation passed")
    }
}
#endif

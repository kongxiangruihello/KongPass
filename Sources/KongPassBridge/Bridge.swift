import AppKit
import Security
import VaultCore

// Single request per process. Stdout is reserved for Native Messaging frames.
func authorized() -> Bool {
    guard CommandLine.arguments.dropFirst().first == BrowserID.origin else { return false }
    var code: SecCode?
    let attrs = [kSecGuestAttributePid as String:NSNumber(value:getppid())]
    guard SecCodeCopyGuestWithAttributes(nil,attrs as CFDictionary,[],&code) == errSecSuccess,
          let code else { return false }
    for (id,team) in [("com.google.Chrome","EQHXZ8M8AV"),("com.microsoft.edgemac","UBF8T346G9")] {
        var requirement: SecRequirement?
        let rule = "anchor apple generic and identifier \"\(id)\" and certificate leaf[subject.OU] = \"\(team)\""
        if SecRequirementCreateWithString(rule as CFString,[],&requirement) == errSecSuccess,
           let requirement, SecCodeCheckValidity(code,[],requirement) == errSecSuccess { return true }
    }
    return false
}

func readExact(_ count: Int) throws -> Data {
    var d = Data()
    while d.count < count {
        guard let chunk = try FileHandle.standardInput.read(upToCount:count-d.count), !chunk.isEmpty else { throw Failure.invalid }
        d.append(chunk)
    }
    return d
}
func readSite() throws -> (Site,String) {
    let size = try readExact(4).withUnsafeBytes { Int($0.loadUnaligned(as:UInt32.self).littleEndian) }
    guard (1...2048).contains(size) else { throw Failure.invalid }
    let obj = try JSONDecoder().decode([String:String].self,from:readExact(size))
    if let action = obj["action"] {
        if action == "username" || action == "password" || action == "otpFill" {
            guard let raw = obj["target"], let site = Site(raw), raw == site.origin else { throw Failure.invalid }
            return (site,action)
        }
        guard let task = WebAction(origin:obj["target"] ?? "",action:action) else { throw Failure.invalid }
        return (task.site,action)
    }
    guard let raw = obj["origin"], let site = Site(raw),raw == site.origin else { throw Failure.invalid }
    return (site,"fill")
}

@MainActor final class ChoiceGate: NSObject {
    let button: NSButton
    init(_ menu: NSPopUpButton, _ button: NSButton) {
        self.button = button
        super.init()
        menu.selectItem(at:0)
        button.isEnabled = false
        menu.target = self
        menu.action = #selector(changed(_:))
    }
    @objc func changed(_ sender: NSPopUpButton) { button.isEnabled = sender.indexOfSelectedItem > 0 }
}

@MainActor final class AccountPicker: NSObject, NSSearchFieldDelegate {
    let container = NSView()
    let menu = NSPopUpButton(frame:NSRect(x:0,y:0,width:398,height:29),pullsDown:false)
    let search = NSSearchField(frame:NSRect(x:0,y:36,width:398,height:26))
    let button: NSButton
    let accounts: [Item]
    private var shortcuts = [NSButton]()
    private var indices = [Int]()
    init(_ matches:[Item],_ confirm:NSButton) {
        accounts = matches
        button = confirm
        super.init()
        container.frame = NSRect(x:0,y:0,width:398,height:matches.count > 1 ? 100 : 30)
        container.addSubview(menu)
        menu.target = self
        menu.action = #selector(changed(_:))
        if matches.count > 1 {
            search.placeholderString = "按名称、拼音、用户名或分类搜索"
            search.delegate = self
            container.addSubview(search)
            search.frame.origin.y = 72
            for n in 0..<3 {
                let shortcut = NSButton(title:"",target:self,action:#selector(pick(_:)))
                shortcut.frame = NSRect(x:CGFloat(n*134),y:36,width:130,height:28)
                shortcut.tag = n
                shortcut.bezelStyle = .rounded
                shortcut.keyEquivalent = String(n+1)
                shortcut.keyEquivalentModifierMask = [.command]
                shortcuts.append(shortcut)
                container.addSubview(shortcut)
            }
        }
        rebuild()
    }
    var selection: Item? {
        let n = menu.indexOfSelectedItem - (accounts.count > 1 ? 1 : 0)
        guard indices.indices.contains(n) else { return nil }
        return accounts[indices[n]]
    }
    func controlTextDidChange(_ obj:Notification) { rebuild() }
    @objc private func pick(_ sender:NSButton) {
        guard indices.indices.contains(sender.tag) else { return }
        menu.selectItem(at:sender.tag + 1)
        changed(menu)
    }
    @objc private func changed(_ sender:NSPopUpButton) { button.isEnabled = selection != nil }
    private func rebuild() {
        menu.removeAllItems()
        indices = Site.choiceIndices(accounts,query:search.stringValue)
        if accounts.count > 1 {
            menu.addItem(withTitle:indices.isEmpty ? "未找到匹配账户" : "请选择账户（\(indices.count)）")
        }
        for n in indices {
            let item = accounts[n]
            let mark = item.isPinned ? "📌 " : item.star ? "★ " : ""
            menu.addItem(withTitle:"\(n+1). \(mark)\(item.login)  ·  \(item.name)  [\(item.category)]")
        }
        menu.selectItem(at:0)
        for (n,shortcut) in shortcuts.enumerated() {
            shortcut.isHidden = !indices.indices.contains(n)
            shortcut.isEnabled = !shortcut.isHidden
            if shortcut.isHidden { continue }
            let item = accounts[indices[n]]
            let label = item.login.isEmpty ? item.name : item.login
            shortcut.title = "⌘" + String(n+1) + " " + String(label.prefix(10)) + (label.count > 10 ? "…" : "")
            shortcut.toolTip = item.name + " · " + label + " · " + item.category
        }
        menu.isEnabled = !indices.isEmpty
        button.isEnabled = selection != nil
    }
}

@MainActor func request(_ site: Site, mode:FillMode) throws -> [String:String] {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.activate(ignoringOtherApps:true)
    let start = ContinuousClock.now
    let deadline = Timer(timeInterval:60,repeats:false) { _ in
        DispatchQueue.main.async { NSApp.abortModal() }
    }
    RunLoop.main.add(deadline,forMode:.modalPanel)
    defer { deadline.invalidate() }
    let privacy = Timer(timeInterval:0.25,repeats:true) { _ in
        if Projection.active() { DispatchQueue.main.async { NSApp.abortModal() } }
    }
    RunLoop.main.add(privacy,forMode:.modalPanel)
    defer { privacy.invalidate() }
    let slots = VaultSlot.list().filter { $0.exists }
    guard var slot = slots.first else { throw Failure.invalid }
    if slots.count > 1 {
        let picker = NSAlert()
        picker.messageText = "选择要用于填写的保险箱"
        picker.informativeText = site.origin
        let choices = NSPopUpButton(frame:NSRect(x:0,y:0,width:340,height:30),pullsDown:false)
        choices.addItem(withTitle:"请选择保险箱")
        for (n,v) in slots.enumerated() { choices.addItem(withTitle:"\(n+1). \(v.name)") }
        picker.accessoryView = choices
        picker.addButton(withTitle:"继续")
        picker.addButton(withTitle:"取消")
        let gate = ChoiceGate(choices,picker.buttons[0])
        defer { withExtendedLifetime(gate) {} }
        guard picker.runModal() == .alertFirstButtonReturn, slots.indices.contains(choices.indexOfSelectedItem - 1) else { throw Failure.invalid }
        slot = slots[choices.indexOfSelectedItem - 1]
    }
    guard !Projection.active(), start.duration(to:.now) < .seconds(60) else { throw Failure.invalid }
    let path = slot.file
    let bytes = try Disk.read(path)
    let salt = try Box.getSalt(bytes)
    let ask = NSAlert()
    ask.messageText = mode.title + " · " + slot.name
    ask.informativeText = site.origin + "\n请核对网址。主密码仅用于本机解锁。"
    let input = NSSecureTextField(frame:NSRect(x:0,y:0,width:340,height:28))
    input.placeholderString = "保险箱主密码"
    ask.accessoryView = input
    ask.addButton(withTitle:"解锁")
    ask.addButton(withTitle:"取消")
    if Finger.enabled(salt,in:slot.folder) { ask.addButton(withTitle:"使用 Touch ID") }
    ask.window.initialFirstResponder = input
    let key: Box
    switch ask.runModal() {
    case .alertFirstButtonReturn: key = try Box.derive(input.stringValue,salt:salt)
    case .alertThirdButtonReturn: key = try Finger.unlock(salt,in:slot.folder)
    default: throw Failure.invalid
    }
    input.stringValue = ""
    guard !Projection.active(), start.duration(to:.now) < .seconds(60) else { throw Failure.invalid }
    let matches = try mode.candidates(key.open(bytes),site:site)
    guard !Projection.active(), start.duration(to:.now) < .seconds(60) else { throw Failure.invalid }
    let prompt = NSAlert()
    prompt.messageText = mode.title + " · " + site.origin
    if matches.isEmpty {
        prompt.informativeText = "没有匹配的登录账户。请在 KongPass 的网站字段填写此 HTTPS 站点。"
        prompt.runModal()
        return ["status":"empty"]
    }
    prompt.informativeText = slot.name + " · " + (mode == .password ? "请核对上一步的用户名。 " : "") + "匹配到 \(matches.count) 个账户，置顶、收藏优先。核对网站后选择账户，填写后不会自动提交。"
    if mode == .otpFill {
        prompt.informativeText = slot.name + " · 仅向上方网站填写所选账户本期动态验证码。请核对网址和正在登录的账户。"
    }
    prompt.addButton(withTitle:mode.title)
    prompt.addButton(withTitle:"取消")
    let picker = AccountPicker(matches,prompt.buttons[0])
    prompt.accessoryView = picker.container
    prompt.window.initialFirstResponder = matches.count > 1 ? picker.search : picker.menu
    guard prompt.runModal() == .alertFirstButtonReturn,
          !Projection.active(), start.duration(to:.now) < .seconds(60), authorized(),
          try Disk.read(path) == bytes, let selection = picker.selection, site.accepts(selection) else { throw Failure.invalid }
    return try mode.response(selection,site:site)
}

@main struct NativeBridge {
@MainActor static func main() async throws {
guard authorized() else { exit(1) }
let (site,action) = try readSite()
let response: [String:String]
if Projection.active() { response = ["status":"privacy"] }
else if let mode = FillMode(rawValue:action) {
    response = (try? request(site,mode:mode)) ?? ["status":"locked"]
} else {
    guard let task = WebAction(origin:site.origin,action:action) else { exit(1) }
    let link = try task.stage()
    let bundle = URL(fileURLWithPath:CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let config = NSWorkspace.OpenConfiguration()
    let app = try await NSWorkspace.shared.open([link],withApplicationAt:bundle,configuration:config)
    guard app.bundleIdentifier == "com.kongoffice.KongPass" else { exit(1) }
    response = ["status":"opened"]
}
let payload = try JSONEncoder().encode(Projection.active() ? ["status":"privacy"] : response)
guard payload.count < 1024*1024 else { exit(1) }
var length = UInt32(payload.count).littleEndian
var frame = withUnsafeBytes(of:&length) { Data($0) }
frame.append(payload)
try FileHandle.standardOutput.write(contentsOf:frame)

}
}

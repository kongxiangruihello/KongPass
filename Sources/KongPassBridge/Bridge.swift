import AppKit
import Security
import CryptoKit
import VaultCore

// At most one explicitly authorized follow-up per native port. Stdout is reserved for Native Messaging frames.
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
func readSite() throws -> (Site,String,Bool,Bool) {
    let size = try readExact(4).withUnsafeBytes { Int($0.loadUnaligned(as:UInt32.self).littleEndian) }
    guard (1...2048).contains(size) else { throw Failure.invalid }
    let obj = try JSONDecoder().decode([String:String].self,from:readExact(size))
    let list = obj["picker"] == "list"
    if let action = obj["action"] {
        if action == "username" || action == "password" || action == "otpFill" {
            guard let raw = obj["target"], let site = Site(raw), raw == site.origin else { throw Failure.invalid }
            return (site,action,list,false)
        }
        guard let task = WebAction(origin:obj["target"] ?? "",action:action) else { throw Failure.invalid }
        return (task.site,action,false,false)
    }
    guard let raw = obj["origin"], let site = Site(raw),raw == site.origin else { throw Failure.invalid }
    return (site,"fill",list,obj["submit"] == "confirm")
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

private struct Step {
    let policy:FillContinuation
    let slot:VaultSlot
    let item:Item
    let digest:Data
    func valid(_ site:Site,_ mode:FillMode) throws -> Bool {
        guard authorized(), !Projection.active(), !slot.archived,
              policy.permits(site,step:mode,now:ProcessInfo.processInfo.systemUptime) else { return false }
        return try Data(SHA256.hash(data:Disk.read(slot.file))) == digest
    }
}
@MainActor private func request(_ site: Site, mode:FillMode, showList:Bool, login:Bool, step:inout Step?) throws -> [String:String] {
    let anchor = NSEvent.mouseLocation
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
    let slots = VaultSlot.available().filter { $0.exists }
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
    ask.messageText = (login ? "填写并登录" : mode.title) + " · " + slot.name
    ask.informativeText = site.origin + "\n请核对网址。主密码仅用于本机解锁。"
    let input = NSSecureTextField(frame:NSRect(x:0,y:0,width:340,height:28))
    input.placeholderString = "保险箱主密码"
    ask.accessoryView = input
    ask.addButton(withTitle:"解锁")
    ask.addButton(withTitle:"取消")
    let allowed = DeviceRule.read(salt,in:slot.folder).allows()
    let touch = allowed && Finger.enabled(salt,in:slot.folder) && Finger.problem == nil
    let mac = allowed && Finger.enabled(salt,in:slot.folder,mac:true) && Finger.issue(mac:true) == nil
    if !allowed { ask.informativeText += "\n本次需要保险箱主密码。" }
    if touch { ask.addButton(withTitle:"使用 Touch ID") }
    if mac { ask.addButton(withTitle:"使用 Mac 密码") }
    ask.window.initialFirstResponder = input
    let key: Box
    defer { input.stringValue = "" }
    let choice = ask.runModal()
    switch choice {
    case .alertFirstButtonReturn: key = try Box.derive(input.stringValue,salt:salt)
    case .alertThirdButtonReturn where touch: key = try Finger.unlock(salt,in:slot.folder)
    case _ where mac && choice.rawValue == NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + (touch ? 3 : 2):
        key = try Finger.unlock(salt,in:slot.folder,mac:true)
    default: throw Failure.invalid
    }
    input.stringValue = ""
    guard !Projection.active(), start.duration(to:.now) < .seconds(60) else { throw Failure.invalid }
    let items = try key.open(bytes)
    if choice == .alertFirstButtonReturn { DeviceRule.recordMaster(salt,in:slot.folder) }
    let matches = try mode.candidates(items,site:site)
    guard !Projection.active(), start.duration(to:.now) < .seconds(60) else { throw Failure.invalid }
    let prompt = NSAlert()
    prompt.messageText = mode.title + " · " + site.origin
    if matches.isEmpty {
        prompt.informativeText = "没有匹配的登录账户。请在 KongPass 的网站字段填写此 HTTPS 站点。"
        prompt.runModal()
        return ["status":"empty"]
    }
    let allow = matches.contains { FillContinuation(site:site,mode:mode,item:$0,now:0) != nil }
    guard let (selection,follow) = chooseAccount(matches,site:site,slot:slot,mode:mode,anchor:anchor,allow:allow,showList:showList,login:login),
          !Projection.active(), start.duration(to:.now) < .seconds(60), authorized(), !slot.archived,
          try Disk.read(path) == bytes, site.accepts(selection) else { throw Failure.invalid }
    if choice != .alertFirstButtonReturn {
        let usedMac = mac && (!touch || choice != .alertThirdButtonReturn)
        guard DeviceRule.read(salt,in:slot.folder).allows(), Finger.enabled(salt,in:slot.folder,mac:usedMac) else { throw Failure.invalid }
    }
    var response = try mode.response(selection,site:site)
    if login && mode == .fill { response["submit"] = "confirmed" }
    if follow, let grant = FillContinuation(site:site,mode:mode,item:selection,now:ProcessInfo.processInfo.systemUptime) {
        step = Step(policy:grant,slot:slot,item:selection,digest:Data(SHA256.hash(data:bytes)))
        response["continuation"] = grant.mode.rawValue
    }
    return response
}

private func send(_ response:[String:String]) throws {
    let payload = try JSONEncoder().encode(Projection.active() ? ["status":"privacy"] : response)
    guard payload.count < 1024*1024 else { throw Failure.invalid }
    var length = UInt32(payload.count).littleEndian
    var frame = withUnsafeBytes(of:&length) { Data($0) }
    frame.append(payload)
    try FileHandle.standardOutput.write(contentsOf:frame)
}

@main struct NativeBridge {
@MainActor static func main() async throws {
guard authorized() else { exit(1) }
let terminate:@Sendable (Notification)->Void = { _ in exit(0) }
for name in ["com.apple.screenIsLocked","com.kongoffice.KongPass.lock"] {
    _ = DistributedNotificationCenter.default().addObserver(forName:Notification.Name(name),object:nil,queue:.main,using:terminate)
}
for name in [NSWorkspace.willSleepNotification,NSWorkspace.screensDidSleepNotification,NSWorkspace.sessionDidResignActiveNotification] {
    _ = NSWorkspace.shared.notificationCenter.addObserver(forName:name,object:nil,queue:.main,using:terminate)
}
let (site,action,showList,login) = try readSite()
var step:Step?
let response: [String:String]
if Projection.active() { response = ["status":"privacy"] }
else if let mode = FillMode(rawValue:action) {
    response = (try? request(site,mode:mode,showList:showList,login:login,step:&step)) ?? ["status":"locked"]
} else {
    guard let task = WebAction(origin:site.origin,action:action) else { exit(1) }
    let link = try task.stage()
    let bundle = URL(fileURLWithPath:CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let config = NSWorkspace.OpenConfiguration()
    let app = try await NSWorkspace.shared.open([link],withApplicationAt:bundle,configuration:config)
    guard app.bundleIdentifier == "com.kongoffice.KongPass" else { exit(1) }
    response = ["status":"opened"]
}
try send(response)
guard let step, !Projection.active() else { return }
DispatchQueue.global().asyncAfter(deadline:.now()+60) { exit(0) }
let pending = Task.detached { try readSite() }
guard let (target,action2,list,submit) = try? await pending.value, !list, !submit else { return }
guard let mode = FillMode(rawValue:action2), try step.valid(target,mode) else { return }
NSApp.activate(ignoringOtherApps:true)
let confirm = NSAlert()
confirm.messageText = mode.title + " · " + target.origin
confirm.informativeText = "本次登录的最后一步 · " + step.slot.name + "\n" + step.item.name + " · " + step.item.login
confirm.addButton(withTitle:mode.title)
confirm.addButton(withTitle:"取消")
guard confirm.runModal() == .alertFirstButtonReturn, try step.valid(target,mode) else {
    try send(["status":"locked"])
    return
}
try send(mode.response(step.item,site:target))
}
}

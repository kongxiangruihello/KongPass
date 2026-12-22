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
func readSite() throws -> Site {
    let size = try readExact(4).withUnsafeBytes { Int($0.loadUnaligned(as:UInt32.self).littleEndian) }
    guard (1...2048).contains(size) else { throw Failure.invalid }
    let obj = try JSONDecoder().decode([String:String].self,from:readExact(size))
    guard let raw = obj["origin"], let site = Site(raw),raw == site.origin else { throw Failure.invalid }
    return site
}

@MainActor func request(_ site: Site) throws -> [String:String] {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.activate(ignoringOtherApps:true)
    let slots = VaultSlot.list().filter { $0.exists }
    guard var slot = slots.first else { throw Failure.invalid }
    if slots.count > 1 {
        let picker = NSAlert()
        picker.messageText = "选择要用于填写的保险箱"
        picker.informativeText = site.origin
        let choices = NSPopUpButton(frame:NSRect(x:0,y:0,width:340,height:30),pullsDown:false)
        for (n,v) in slots.enumerated() { choices.addItem(withTitle:"\(n+1). \(v.name)") }
        picker.accessoryView = choices
        picker.addButton(withTitle:"继续")
        picker.addButton(withTitle:"取消")
        guard picker.runModal() == .alertFirstButtonReturn, slots.indices.contains(choices.indexOfSelectedItem) else { throw Failure.invalid }
        slot = slots[choices.indexOfSelectedItem]
    }
    let path = slot.file
    let bytes = try Disk.read(path)
    let salt = try Box.getSalt(bytes)
    let ask = NSAlert()
    ask.messageText = "KongPass · " + slot.name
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
    let matches = try key.open(bytes).filter { site.accepts($0) && !$0.password.isEmpty }
        .sorted { $0.star != $1.star ? $0.star : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    let prompt = NSAlert()
    prompt.messageText = slot.name + " · " + site.origin
    if matches.isEmpty {
        prompt.informativeText = "没有匹配的登录账户。请在 KongPass 的网站字段填写此 HTTPS 站点。"
        prompt.runModal()
        return ["status":"empty"]
    }
    let choose = NSPopUpButton(frame:NSRect(x:0,y:0,width:355,height:30),pullsDown:false)
    for (index,i) in matches.enumerated() {
        choose.addItem(withTitle:"\(index+1). \(i.name)  ·  \(i.login)")
    }
    prompt.informativeText = "匹配到 \(matches.count) 个账户，收藏优先。仅将所选用户名和密码交给该页面，不会自动提交。"
    prompt.accessoryView = choose
    prompt.addButton(withTitle:"填写")
    prompt.addButton(withTitle:"取消")
    let start = ContinuousClock.now
    let deadline = Timer(timeInterval:60,repeats:false) { _ in
        DispatchQueue.main.async { NSApp.abortModal() }
    }
    RunLoop.main.add(deadline,forMode:.modalPanel)
    defer { deadline.invalidate() }
    guard prompt.runModal() == .alertFirstButtonReturn,
          start.duration(to:.now) < .seconds(60), authorized(),
          try Disk.read(path) == bytes, matches.indices.contains(choose.indexOfSelectedItem) else { throw Failure.invalid }
    let selection = matches[choose.indexOfSelectedItem]
    return ["status":"ok","origin":site.origin,"login":selection.login,"password":selection.password]
}

@main struct NativeBridge {
@MainActor static func main() throws {
guard authorized() else { exit(1) }
let response = (try? request(readSite())) ?? ["status":"locked"]
let payload = try JSONEncoder().encode(response)
guard payload.count < 1024*1024 else { exit(1) }
var length = UInt32(payload.count).littleEndian
var frame = withUnsafeBytes(of:&length) { Data($0) }
frame.append(payload)
try FileHandle.standardOutput.write(contentsOf:frame)

}
}

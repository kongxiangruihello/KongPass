import AppKit
import SwiftUI
import VaultCore

@MainActor final class Updates: ObservableObject {
    static let current = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1.9.0"
    @Published var busy = false
    @Published var status = ""
    @Published var stage = 0
    @Published var received: Int64 = 0
    @Published var total: Int64 = 1
    @Published var targetVersion = ""
    private var panel: NSPanel?
    func showProgress(_ version: String, size: Int) {
        targetVersion = version
        stage = 0
        total = Int64(size)
        received = 0
        status = "正在下载安装包…"
        let p = NSPanel(contentRect:NSRect(x:0,y:0,width:450,height:195),styleMask:[.titled],backing:.buffered,defer:false)
        p.title = "KongPass 软件更新"
        p.level = .floating
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.contentView = NSHostingView(rootView:UpdateProgress(updates:self))
        p.center()
        p.makeKeyAndOrderFront(nil)
        panel = p
    }
    func advance(_ n: Int) {
        guard n > stage, n <= 5, panel != nil else { return }
        stage = n
        status = ["","校验安装包…","正在解压…","验证版本和签名…","正在替换应用…","正在重新启动…"][n]
    }
    private let session = URLSession(configuration:.ephemeral)
    private let repo = "kongxiangruihello/KongPass"

    func automaticCheck(_ store: Store) {
        let d = UserDefaults.standard
        guard d.bool(forKey:"automaticUpdates") else { return }
        if let last = d.object(forKey:"lastChecked") as? Date, Calendar.current.isDateInToday(last) { return }
        check(store, automatic:true)
    }
    func alert(_ title: String, _ info: String, action: String? = nil) -> Bool {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = info
        a.addButton(withTitle:action ?? "好")
        if action != nil { a.addButton(withTitle:"取消") }
        return a.runModal() == .alertFirstButtonReturn
    }
    func check(_ store: Store, automatic: Bool = false) {
        guard !busy else { return }
        busy = true
        status = "正在连接 GitHub…"
        Task {
            var installing = false
            defer { busy = false }
            do {
                let url = URL(string:"https://api.github.com/repos/\(repo)/releases?per_page=30")!
                let (data,response) = try await session.data(from:url)
                guard (response as? HTTPURLResponse)?.statusCode == 200, response.url == url else { throw Failure.invalid }
                let next = try Release.next(data,after:Self.current)
                UserDefaults.standard.set(Date(),forKey:"lastChecked")
                guard let next else {
                    status = "已是最新版本。"
                    if !automatic { _ = alert("KongPass " + Self.current,status) }
                    return
                }
                guard let asset = next.package else { throw Failure.invalid }
                status = "可更新至 " + next.version
                guard !store.busy, !store.syncing, !NSApp.windows.contains(where: { $0.attachedSheet != nil }) else {
                    status += "。请完成当前操作再检查更新。"
                    return
                }
                guard alert(status,"从 GitHub 下载自用测试版，校验后替换应用并重新启动。请先保存编辑。未做 Apple 公证。",action:"下载并安装") else { return }
                installing = true
                store.lock()
                store.updating = true
                defer {
                    store.updating = false
                    panel?.orderOut(nil)
                    panel?.contentView = nil
                    panel = nil
                }
                showProgress(next.version,size:asset.size)
                let source = URL(string:"https://github.com/\(repo)/releases/download/\(next.tag_name)/\(asset.name)")!
                let transfer = Transfer(asset.size) { [weak self] bytes in
                    Task { @MainActor in
                        guard let self, self.stage == 0 else { return }
                        self.received = max(self.received,bytes)
                    }
                }
                let (temp,reply) = try await transfer.fetch(source)
                defer { try? FileManager.default.removeItem(at:temp) }
                advance(1)
                guard (reply as? HTTPURLResponse)?.statusCode == 200, reply.url?.scheme == "https",
                      let host = reply.url?.host, ["github.com","release-assets.githubusercontent.com","objects.githubusercontent.com"].contains(host),
                      try temp.resourceValues(forKeys:[.fileSizeKey]).fileSize == asset.size,
                      asset.verify(try Data(contentsOf:temp)) else { throw Failure.invalid }
                let target = Bundle.main.bundleURL
                let backup = try await Task.detached {
                    try Installer.install(temp, at:target, version:next.version) { step in
                        Task { @MainActor in self.advance(step) }
                    }
                }.value
                advance(5)
                let config = NSWorkspace.OpenConfiguration()
                config.createsNewApplicationInstance = true
                do {
                    _ = try await NSWorkspace.shared.openApplication(at:target, configuration:config)
                    NSApp.terminate(nil)
                } catch {
                    _ = try FileManager.default.replaceItemAt(target, withItemAt:backup)
                    throw error
                }
            } catch {
                status = installing ? "未能完成更新。请检查应用目录写入权限、网络和系统安全提示。若已替换，旧版会自动恢复或保留为 .bak 文件。" : "检查失败，请检查网络或稍后再试。"
                if !automatic || installing { _ = alert("KongPass 更新",status) }
            }
        }
    }
}


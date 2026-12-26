import SwiftUI
import VaultCore

enum BrowserConfig {
    static let root = URL.applicationSupportDirectory
    static let folder = root.appendingPathComponent("KongPass/Extension")
    static let clients = ["Google/Chrome","Microsoft Edge"]
    static func config(_ client: String) -> URL {
        root.appendingPathComponent(client + "/NativeMessagingHosts/" + BrowserID.host + ".json")
    }
    static func install() throws {
        let fm = FileManager.default
        let bundle = Bundle.main.bundleURL
        let bridge = bundle.appendingPathComponent("Contents/Helpers/KongPassBridge")
        guard !bundle.path.contains("/AppTranslocation/"), fm.isExecutableFile(atPath:bridge.path) else { throw Failure.invalid }
        let manifest: [String:Any] = ["name":BrowserID.host,"type":"stdio","description":"KongPass",
                                      "path":bridge.path,"allowed_origins":[BrowserID.origin]]
        let bytes = try JSONSerialization.data(withJSONObject:manifest,options:.prettyPrinted)
        try fm.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        for name in ["form.js","site.js","inline.js","worker.js","popup.js","popup.html","popup.css","icon.png","manifest.json"] {
            let file = bundle.appendingPathComponent("Contents/Resources/Browser/" + name)
            try Data(contentsOf:file).write(to:folder.appendingPathComponent(name),options:.atomic)
        }
        for client in clients {
            let url = config(client)
            try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            try bytes.write(to:url,options:.atomic)
        }
    }
    static func remove() throws {
        for client in clients {
            let file = config(client)
            if FileManager.default.fileExists(atPath:file.path) { try FileManager.default.removeItem(at:file) }
        }
    }
}

struct BrowserSettings: View {
    @State private var message = ""
    var body: some View {
        Section {
            HStack {
                Button("配置并显示扩展文件夹") {
                    do {
                        try BrowserConfig.install()
                        NSWorkspace.shared.activateFileViewerSelecting([BrowserConfig.folder])
                        message = "已配置扩展 4.0.0。首次使用请加载 Extension 文件夹，已安装请在扩展管理页点重新加载。"
                    } catch { message = "配置失败。请将完整应用移到应用程序目录，重新打开后再试。" }
                }
                Button("断开连接") {
                    do { try BrowserConfig.remove(); message = "已断开，请在浏览器中移除扩展。" }
                    catch { message = "请检查浏览器配置目录的写入权限。" }
                }
            }
            Text("Chrome 打开 chrome://extensions，Edge 打开 edge://extensions。启用开发者模式，点「加载已解压的扩展程序」，选择 Extension 文件夹。").textSelection(.enabled)
            if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
        } header: { Label("浏览器自动填充",systemImage:"globe") }
        footer: { Text("更新到扩展 4.0.0 后请重新加载。在 HTTPS 登录页按 ⇧⌘K，点「在此网站开启输入框提示」并允许访问。仅对已授权网站生效。") }
    }
}

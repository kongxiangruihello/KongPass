import Foundation
import VaultCore

enum Installer {
    static func run(_ path: String,_ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath:path)
        p.arguments = args
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw Failure.invalid }
    }
    static func install(_ zip: URL, at target: URL, version: String, stage: @Sendable (Int) -> Void = { _ in }) throws -> URL {
        let fm = FileManager.default
        let parent = target.deletingLastPathComponent()
        guard target.pathExtension == "app", fm.isWritableFile(atPath:parent.path),
              !target.path.contains("/AppTranslocation/") else { throw Failure.invalid }
        let dir = parent.appendingPathComponent(".KongPass-" + UUID().uuidString)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:dir) }
        stage(2)
        try run("/usr/bin/ditto",["-x","-k",zip.path,dir.path])
        stage(3)
        let app = dir.appendingPathComponent("KongPass.app")
        guard let scan = fm.enumerator(at:app,includingPropertiesForKeys:[.isSymbolicLinkKey]),
              try app.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink == false else { throw Failure.invalid }
        for case let path as URL in scan {
            guard try path.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink == false else { throw Failure.invalid }
        }
        for component in ["Contents/MacOS/KongPass","Contents/Helpers/KongPassBridge"] {
            let file = app.appendingPathComponent(component)
            guard try file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile == true,
                  fm.isExecutableFile(atPath:file.path) else { throw Failure.invalid }
        }
        guard let bundle = Bundle(url:app),
              bundle.object(forInfoDictionaryKey:"CFBundleExecutable") as? String == "KongPass", bundle.bundleIdentifier == "com.kongoffice.KongPass",
              bundle.executableURL?.lastPathComponent == "KongPass",
              bundle.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String == version else { throw Failure.invalid }
        try run("/usr/bin/codesign",["--verify","--deep","--strict",app.path])
        stage(4)
        let name = "KongPass-previous-" + UUID().uuidString + ".bak"
        _ = try fm.replaceItemAt(target,withItemAt:app,backupItemName:name,
            options:[.withoutDeletingBackupItem,.usingNewMetadataOnly])
        let backup = parent.appendingPathComponent(name)
        do {
            try run("/usr/bin/codesign",["--verify","--deep","--strict",target.path])
            let info = try Data(contentsOf:target.appendingPathComponent("Contents/Info.plist"))
            let values = try PropertyListSerialization.propertyList(from:info,format:nil) as? [String:Any]
            guard values?["CFBundleShortVersionString"] as? String == version,
                  values?["CFBundleIdentifier"] as? String == "com.kongoffice.KongPass" else { throw Failure.invalid }
        } catch {
            _ = try fm.replaceItemAt(target,withItemAt:backup)
            throw error
        }
        return backup
    }
}

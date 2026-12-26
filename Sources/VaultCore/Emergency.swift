import Foundation
import Darwin
import Security

/// An emergency copy has its own password and salt. It never contains the
/// original vault key, and can be opened with the standard backup reader.
public struct EmergencyCopy {
    public let count:Int
    public let attachments:Int
    public let bytes:Data
    public static func makeCode() throws -> String {
        var random = [UInt8](repeating:0,count:20)
        guard SecRandomCopyBytes(kSecRandomDefault,random.count,&random) == errSecSuccess else { throw Failure.invalid }
        let groups = stride(from:0,to:random.count,by:2).map { i in
            String(format:"%02X%02X",random[i],random[i+1])
        }
        return groups.joined(separator:"-")
    }
    public init(snapshot:Data,authenticatedBy source:Box,password:String) throws {
        guard password.count >= 12 else { throw Failure.invalid }
        let items = try source.open(snapshot)
        try Task.checkCancellation()
        let newBox = try Box.derive(password)
        let result = try newBox.seal(items)
        let decoded = try newBox.open(result)
        guard items.elementsEqual(decoded,by:{ Merge.equal($0,$1) }) else { throw Failure.changed }
        attachments = try Health.validateAttachments(decoded)
        count = items.count
        bytes = result
    }
    public func save(to destination:URL) throws {
        try Disk.checkedCopy(bytes,to:destination)
    }
    public func createVault(_ name:String,in root:URL = VaultSlot.root) throws -> VaultSlot {
        let slot = try VaultSlot.create(name,in:root)
        do { try save(to:slot.file) }
        catch {
            // Only clean up files created for this fresh, randomly named slot.
            if !FileManager.default.fileExists(atPath:slot.file.path) {
                try? FileManager.default.removeItem(at:slot.folder.appendingPathComponent("label"))
                _ = rmdir(slot.folder.path)
            }
            throw error
        }
        return slot
    }
}

public struct RecoveryDrill {
    public let count:Int
    public let attachments:Int
    public let comparison:VersionDiff?
    public init(snapshot:Data,authenticatedBy box:Box,current:[Item]?) throws {
        let items = try box.open(snapshot)
        try Task.checkCancellation()
        let rebuilt = try box.seal(items)
        let readBack = try box.open(rebuilt)
        guard readBack.elementsEqual(items,by:{ Merge.equal($0,$1) }) else { throw Failure.changed }
        count = items.count
        attachments = try Health.validateAttachments(readBack)
        comparison = current.map { VersionDiff(backup:readBack,current:$0) }
    }
}

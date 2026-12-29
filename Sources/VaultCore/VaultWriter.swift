import Foundation

/// A single save works only with values captured from the unlocked session.
/// No references to SwiftUI, the selected slot or mutable Store state.
public enum VaultWriter {
    public struct Outcome {
        public let bytes: Data
        public let catalog: Catalog
        public let cleanupPending: Bool
    }

    public static func write(file: URL, box: Box, snapshot: Data, previous: Catalog,
                             proposed: [Item], restoring: Bool = false,
                             removed: [Item] = [], importing: Bool = false) throws -> Outcome {
        let root = file.deletingLastPathComponent()
        guard !PendingSave.pending(root), try Disk.read(file) == snapshot else { throw Failure.changed }
        let list = restoring ? proposed : previous.stamped(proposed)
        try Health.validateAttachments(list)
        let bytes = try box.seal(list)
        let next = Catalog(list, reusing:previous)
        let archive = Recovery(root:root,box:box)
        guard !PendingSave.pending(root), try Disk.read(file) == snapshot else { throw Failure.changed }
        if importing {
            try Disk.checkedCopy(snapshot,to:root.appendingPathComponent("BeforeImport-" + UUID().uuidString + ".kongpass"))
        }
        for item in removed { _ = try archive.discard(item) }
        let saved = try archive.checkpoint(snapshot)
        try PendingSave.begin(root:root,entry:saved,snapshot:snapshot,expected:bytes)
        try Disk.commit(bytes,to:file,replacing:snapshot)
        PendingSave.finish(root)
        var pending = PendingSave.pending(root)
        if !pending {
            do { try archive.trim(keeping:saved) } catch { pending = true }
        }
        return Outcome(bytes:bytes,catalog:next,cleanupPending:pending)
    }
}

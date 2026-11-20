import Foundation
import XoppSync

/// One queued cloud save beside the notebook (`pending.json`). Deleting the folder deletes the queue entry.
enum PendingSaveStore {
    static func write(_ queue: [QueuedSave], directory: LocalDirectory) {
        for item in queue {
            let id = item.notebookId ?? item.localKey
            try? directory.writePending(id: id, record: pendingRecord(from: item))
        }
    }

    static func clear(ids: [String], directory: LocalDirectory) {
        for id in ids {
            directory.clearPending(id: id)
        }
    }

    static func load(id: String, directory: LocalDirectory) -> QueuedSave? {
        guard let record = try? directory.readPending(id: id) else { return nil }
        return queuedSave(from: record)
    }
}

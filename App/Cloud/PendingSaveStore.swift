import Foundation
import XoppSync

/// Notebooks whose latest local save has not reached the cloud.
/// The flag lives on `meta.json` (`unsent`). The file itself is the bytes, so a kill
/// does not need a second copy in `pending.json`.
enum PendingSaveStore {
    static func loadUnsent(directory: LocalDirectory) -> [LocalNotebookMeta] {
        ((try? directory.list()) ?? []).filter { meta in
            meta.unsent == true && meta.cloudId != nil && (meta.baseVersion ?? 0) >= 1
        }
    }

    static func clear(ids: [String], directory: LocalDirectory) {
        for id in ids {
            directory.clearPending(id: id)
        }
    }
}

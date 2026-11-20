import Foundation
import XoppSync

/// Uploads `thumb.png` on the first save, at most once a minute, and when leaving the editor.
enum CoverUploader {
    static func uploadIfDue(
        notebookId: String,
        ownerId: String,
        store: NotebookDirectory,
        directory: LocalDirectory,
        knownCover: Bool,
        lastCaptureMs: Double?,
        nowMs: Double,
        reason: String
    ) -> String? {
        let why = reason == "leave" ? "leave" : (knownCover ? "save" : "first")
        guard thumbDue(lastCaptureMs: lastCaptureMs, nowMs: nowMs, reason: why) else { return nil }
        guard let url = directory.fileURL(id: notebookId, name: LocalNotebookName.thumbnail),
              let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        guard let path = try? thumbObjectPath(ownerId: ownerId, notebookId: notebookId, ext: "png") else { return nil }
        do {
            try store.upload(path: path, body: data, contentType: "image/png")
            _ = try store.patchMeta(id: notebookId, patch: NotebookLibraryPatch(thumbPath: .set(path)))
            return path
        } catch {
            return nil
        }
    }
}

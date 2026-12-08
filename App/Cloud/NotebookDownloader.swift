import Foundation
import XoppSync

/// Downloads a notebook onto this iPad and trims the cache to 2 GB, oldest first.
enum NotebookDownloader {
    static func download(
        meta: NotebookMeta,
        store: NotebookDirectory,
        directory: LocalDirectory,
        protecting: String? = nil,
        alsoProtecting: Set<String> = [],
        progress: ((Int64, Int64) -> Void)? = nil
    ) throws -> Data {
        if let remote = store as? SupabaseStore {
            remote.onProgress = { _, sent, expected in
                progress?(sent, expected)
            }
        }
        let data = try store.download(path: meta.xoppPath)
        var local = LocalNotebookMeta(
            id: meta.id,
            title: meta.title,
            pageCount: meta.pageCount,
            createdAt: meta.createdAt,
            updatedAt: meta.updatedAt,
            hasBackground: meta.pdfPath != nil,
            missingPdf: nil,
            owner: meta.ownerId,
            cloudId: meta.id,
            baseVersion: meta.version,
            unsent: false,
            folderId: meta.folderId,
            starred: meta.starred,
            trashedAt: meta.trashedAt,
            lastOpenedAt: meta.openedAt,
            byteSize: data.count,
            cloudPdfPath: meta.pdfPath
        )
        // Keep the PDF fingerprint across pulls so "You already have notes on this PDF" still finds it.
        local.pdfHash = meta.pdfSha256 ?? (try? directory.readMeta(id: meta.id))?.pdfHash
        // In turn with saves. A `doc.kallio` here would win over the download, so it is set aside
        // and the next open converts the new `.xopp`.
        try directory.writer.sync {
            KallioLibrary.keepBookmarks(id: meta.id, in: directory)
            try directory.writeSupersedingDocument(id: meta.id, data: data)
            try directory.writeMeta(local)
        }
        if let pdfPath = meta.pdfPath {
            let pdf = try store.download(path: pdfPath)
            if let url = directory.fileURL(id: meta.id, name: LocalNotebookName.background) {
                try pdf.write(to: url, options: [.atomic])
                local.hasBackground = true
                if local.pdfHash == nil {
                    local.pdfHash = PdfHash.sha256Hex(data: pdf)
                }
                try directory.writeMeta(local)
            }
        }
        enforceCap(directory: directory, protecting: protecting ?? meta.id, alsoProtecting: alsoProtecting)
        return data
    }

    /// `alsoProtecting`: notebooks open in tabs. Their folders must stay while a tab may still write to them.
    static func enforceCap(directory: LocalDirectory, protecting: String?, alsoProtecting: Set<String> = []) {
        let metas = (try? directory.list()) ?? []
        let entries = metas.compactMap { meta -> DownloadCacheEntry? in
            guard !alsoProtecting.contains(meta.id) else { return nil }
            guard isEvictableCacheNotebook(cloudId: meta.cloudId, unsent: meta.unsent) else { return nil }
            let bytes = meta.byteSize ?? directory.documentFile(id: meta.id)
                .flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize } ?? 0
            let opened = LocalLayout.parseTimestamp(meta.lastOpenedAt ?? meta.updatedAt)?.timeIntervalSince1970 ?? 0
            return DownloadCacheEntry(id: meta.id, bytes: bytes, openedAt: opened)
        }
        for id in idsToEvict(entries, protecting: protecting) {
            KallioLibrary.keepBookmarks(id: id, in: directory)
            directory.removeNotebook(id)
        }
    }
}

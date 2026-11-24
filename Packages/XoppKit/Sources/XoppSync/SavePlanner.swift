import Foundation

public func titleFromFilename(_ filename: String) -> String {
    var trimmed = filename.trimmingCharacters(in: .whitespacesAndNewlines)
    let lower = trimmed.lowercased()
    if lower.hasSuffix(".xopp") {
        trimmed = String(trimmed.dropLast(5))
    } else if lower.hasSuffix(".xoj") {
        trimmed = String(trimmed.dropLast(4))
    } else if lower.hasSuffix(".pdf") {
        trimmed = String(trimmed.dropLast(4))
    }
    let name = trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
    return name.isEmpty ? "Untitled" : name
}

public func conflictCopyTitle(_ title: String, taken: Set<String> = []) -> String {
    let base = title.trimmingCharacters(in: .whitespacesAndNewlines)
    let stemSource = base.isEmpty ? "Untitled" : base
    let stem = stemSource.replacingOccurrences(
        of: #" \(copy(?: \d+)?\)$"#,
        with: "",
        options: .regularExpression
    )
    var name = "\(stem) (copy)"
    var n = 2
    while taken.contains(name) {
        name = "\(stem) (copy \(n))"
        n += 1
    }
    return name
}

public func conflictMessage(_ title: String) -> String {
    "This notebook was saved on another device. Your edits are kept as \"\(title)\"."
}

public enum SavePlan: Equatable {
    case insert
    case update(nextVersion: Int)
    case copy
}

public func planCloudSave(baseVersion: Int, serverVersion: Int?) -> SavePlan {
    if baseVersion < 1 || serverVersion == nil { return .insert }
    if serverVersion != baseVersion { return .copy }
    return .update(nextVersion: baseVersion + 1)
}

public struct CloudSaveTarget: Equatable, Sendable {
    public var notebookId: String
    public var baseVersion: Int
    public var title: String
    public var folderId: String?

    public init(notebookId: String, baseVersion: Int, title: String, folderId: String?) {
        self.notebookId = notebookId
        self.baseVersion = baseVersion
        self.title = title
        self.folderId = folderId
    }
}

/// One issued save. `bytes` are the bytes already written to disk.
public struct SaveTicket: Equatable, Sendable {
    public var sequence: Int
    public var generation: Int
    public var bytes: Data

    public init(sequence: Int, generation: Int, bytes: Data) {
        self.sequence = sequence
        self.generation = generation
        self.bytes = bytes
    }
}

/// Orders local saves. A save that finishes after a newer one has landed is dropped.
public final class SaveSequencer {
    public private(set) var nextSequence = 1
    public private(set) var landedSequence = 0

    public init() {}

    public func capture(bytes: Data, generation: Int) -> SaveTicket {
        let ticket = SaveTicket(sequence: nextSequence, generation: generation, bytes: bytes)
        nextSequence += 1
        return ticket
    }

    @discardableResult
    public func land(_ ticket: SaveTicket) -> Bool {
        guard ticket.sequence > landedSequence else { return false }
        landedSequence = ticket.sequence
        return true
    }
}

/// Packages the bytes that were written. Does not gzip or walk the tree again.
public func buildCloudSave(
    xopp: Data,
    generation: Int,
    sequence: Int,
    pageCount: Int,
    pdf: Data?,
    pdfName: String?,
    target: CloudSaveTarget,
    now: String
) -> QueuedSave {
    let pdfBytes = (pdf?.isEmpty == false) ? pdf : nil
    return QueuedSave(
        localKey: target.notebookId,
        notebookId: target.notebookId,
        baseVersion: target.baseVersion,
        title: target.title,
        pageCount: pageCount,
        xopp: xopp,
        pdf: pdfBytes,
        pdfName: pdfName,
        enqueuedAt: now,
        folderId: target.folderId,
        generation: generation,
        sequence: sequence
    )
}

public func queuedToRequest(_ item: QueuedSave, ownerId: String) -> SaveRequest {
    SaveRequest(
        notebookId: item.notebookId,
        baseVersion: item.baseVersion,
        title: item.title,
        pageCount: item.pageCount,
        xopp: item.xopp,
        pdf: item.pdf,
        pdfName: item.pdfName,
        ownerId: ownerId,
        folderId: item.folderId,
        generation: item.generation,
        sequence: item.sequence
    )
}

public func saveCloudNotebook(
    store: CloudStore,
    request: SaveRequest,
    newId: () -> String,
    objectSuffix: String? = nil
) throws -> SaveOutcome {
    if request.xopp.count > maxUploadBytes || (request.pdf?.count ?? 0) > maxUploadBytes {
        throw CloudFailure(message: "That file is over the 100 MB cloud limit.")
    }
    let id = request.notebookId
    if id == nil || request.baseVersion < 1 {
        let notebook = try insertNew(store: store, request: request, id: id ?? newId(), title: request.title, objectSuffix: objectSuffix)
        return SaveOutcome(status: .saved, notebook: notebook)
    }
    guard let id else {
        let notebook = try insertNew(store: store, request: request, id: newId(), title: request.title, objectSuffix: objectSuffix)
        return SaveOutcome(status: .saved, notebook: notebook)
    }

    let existing = try store.getNotebook(id: id)
    if let existing, existing.ownerId != request.ownerId {
        let title = conflictCopyTitle(request.title)
        let notebook = try insertNew(store: store, request: request, id: newId(), title: title, objectSuffix: objectSuffix)
        return SaveOutcome(status: .conflictCopy, notebook: notebook, previousId: id, message: conflictMessage(title))
    }

    let plan = planCloudSave(baseVersion: request.baseVersion, serverVersion: existing?.version)
    if plan == .insert || plan == .copy || existing == nil {
        let title = plan == .copy ? conflictCopyTitle(request.title) : request.title
        let notebook = try insertNew(store: store, request: request, id: newId(), title: title, objectSuffix: objectSuffix)
        if plan == .copy {
            return SaveOutcome(status: .conflictCopy, notebook: notebook, previousId: id, message: conflictMessage(title))
        }
        // The row we last synced is gone. Hand back its id so the next save updates this
        // notebook instead of inserting another one on every autosave.
        return SaveOutcome(status: .saved, notebook: notebook, previousId: id)
    }

    guard case .update(let nextVersion) = plan, let existing else {
        let notebook = try insertNew(store: store, request: request, id: newId(), title: request.title, objectSuffix: objectSuffix)
        return SaveOutcome(status: .saved, notebook: notebook)
    }
    let when = request.now ?? isoNow()
    let xoppPath = try xoppObjectPath(ownerId: request.ownerId, notebookId: existing.id, version: nextVersion, suffix: objectSuffix)
    try store.upload(path: xoppPath, body: request.xopp, contentType: xoppContentType)
    var pdfPath = existing.pdfPath
    if pdfPath == nil, let pdf = request.pdf, !pdf.isEmpty {
        pdfPath = try pdfObjectPath(ownerId: request.ownerId, notebookId: existing.id)
        try store.upload(path: pdfPath!, body: pdf, contentType: pdfContentType)
    }
    let updated = try store.updateIfVersion(
        id: existing.id,
        expectedVersion: request.baseVersion,
        patch: NotebookPatch(
            title: request.title,
            xoppPath: xoppPath,
            pdfPath: pdfPath,
            pageCount: request.pageCount,
            version: nextVersion,
            updatedAt: when
        )
    )
    if updated == nil {
        let title = conflictCopyTitle(request.title)
        let notebook = try insertNew(store: store, request: request, id: newId(), title: title, objectSuffix: objectSuffix)
        return SaveOutcome(status: .conflictCopy, notebook: notebook, previousId: id, message: conflictMessage(title))
    }
    return SaveOutcome(status: .saved, notebook: updated!)
}

private func insertNew(
    store: CloudStore,
    request: SaveRequest,
    id: String,
    title: String,
    objectSuffix: String? = nil
) throws -> NotebookMeta {
    let when = request.now ?? isoNow()
    let version = 1
    let xoppPath = try xoppObjectPath(ownerId: request.ownerId, notebookId: id, version: version, suffix: objectSuffix)
    try store.upload(path: xoppPath, body: request.xopp, contentType: xoppContentType)
    var pdfPath: String?
    if let pdf = request.pdf, !pdf.isEmpty {
        pdfPath = try pdfObjectPath(ownerId: request.ownerId, notebookId: id)
        try store.upload(path: pdfPath!, body: pdf, contentType: pdfContentType)
    }
    return try store.insertNotebook(NotebookMeta(
        id: id,
        ownerId: request.ownerId,
        title: title,
        xoppPath: xoppPath,
        pdfPath: pdfPath,
        pageCount: request.pageCount,
        updatedAt: when,
        createdAt: when,
        version: version,
        folderId: request.folderId
    ))
}

private func isoNow() -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.string(from: Date())
}

import Foundation

public struct QueuedSave: Equatable, Sendable {
    public var localKey: String
    public var notebookId: String?
    public var baseVersion: Int
    public var title: String
    public var pageCount: Int
    public var xopp: Data
    public var pdf: Data?
    public var pdfName: String?
    public var enqueuedAt: String
    public var folderId: String?
    public var generation: Int
    public var sequence: Int

    public init(
        localKey: String,
        notebookId: String?,
        baseVersion: Int,
        title: String,
        pageCount: Int,
        xopp: Data,
        pdf: Data?,
        pdfName: String?,
        enqueuedAt: String,
        folderId: String? = nil,
        generation: Int = 0,
        sequence: Int = 0
    ) {
        self.localKey = localKey
        self.notebookId = notebookId
        self.baseVersion = baseVersion
        self.title = title
        self.pageCount = pageCount
        self.xopp = xopp
        self.pdf = pdf
        self.pdfName = pdfName
        self.enqueuedAt = enqueuedAt
        self.folderId = folderId
        self.generation = generation
        self.sequence = sequence
    }
}

public struct CachedNotebook: Equatable, Sendable {
    public var id: String
    public var title: String
    public var version: Int
    public var pageCount: Int
    public var updatedAt: String
    public var xopp: Data
    public var pdf: Data?
    public var pdfName: String?
    public var pdfPath: String?
    public var cachedAt: String

    public init(
        id: String,
        title: String,
        version: Int,
        pageCount: Int,
        updatedAt: String,
        xopp: Data,
        pdf: Data?,
        pdfName: String?,
        pdfPath: String?,
        cachedAt: String
    ) {
        self.id = id
        self.title = title
        self.version = version
        self.pageCount = pageCount
        self.updatedAt = updatedAt
        self.xopp = xopp
        self.pdf = pdf
        self.pdfName = pdfName
        self.pdfPath = pdfPath
        self.cachedAt = cachedAt
    }
}

public let notebookCacheLimit = 4
public let pdfCacheLimit = 1
public let queueLimit = 8

private func queueKey(_ item: QueuedSave) -> String {
    item.notebookId ?? item.localKey
}

public func enqueueSave(_ queue: [QueuedSave], _ next: QueuedSave, limit: Int = queueLimit) -> [QueuedSave] {
    let key = queueKey(next)
    let prev = queue.first { queueKey($0) == key }
    let merged: QueuedSave
    if let prev {
        var copy = next
        copy.localKey = prev.localKey
        copy.notebookId = prev.notebookId ?? next.notebookId
        copy.baseVersion = prev.baseVersion
        if next.pdf == nil || next.pdf?.isEmpty == true { copy.pdf = prev.pdf }
        if next.pdfName == nil { copy.pdfName = prev.pdfName }
        if next.folderId == nil { copy.folderId = prev.folderId }
        merged = copy
    } else {
        merged = next
    }
    let rest = queue.filter { queueKey($0) != key }
    let combined = rest + [merged]
    if combined.count <= limit { return combined }
    return Array(combined.suffix(limit))
}

public func rememberNotebook(
    _ cache: [CachedNotebook],
    _ next: CachedNotebook,
    notebooks: Int = notebookCacheLimit,
    pdfs: Int = pdfCacheLimit
) -> [CachedNotebook] {
    let combined = Array(([next] + cache.filter { $0.id != next.id }).prefix(notebooks))
    return combined.enumerated().map { index, item in
        guard index >= pdfs else { return item }
        var stripped = item
        stripped.pdf = nil
        return stripped
    }
}

public struct DrainResult: Equatable {
    public var queue: [QueuedSave]
    public var outcomes: [SaveOutcome]
    public var offline: Bool
    public var error: String?

    public init(queue: [QueuedSave], outcomes: [SaveOutcome], offline: Bool, error: String?) {
        self.queue = queue
        self.outcomes = outcomes
        self.offline = offline
        self.error = error
    }
}

public func settleQueue(_ queue: [QueuedSave], sent: QueuedSave, outcome: SaveOutcome) -> [QueuedSave] {
    let sentKey = sent.notebookId ?? sent.localKey
    return queue.flatMap { item -> [QueuedSave] in
        let key = item.notebookId ?? item.localKey
        if key != sentKey { return [item] }
        if item.enqueuedAt == sent.enqueuedAt { return [] }
        var copy = item
        copy.notebookId = outcome.notebook.id
        copy.localKey = outcome.notebook.id
        copy.baseVersion = outcome.notebook.version
        if outcome.notebook.pdfPath != nil {
            copy.pdf = nil
        }
        return [copy]
    }
}

public func runQueuedSaves(
    store: CloudStore,
    queue: [QueuedSave],
    ownerId: String,
    newId: () -> String,
    onLine: Bool = true,
    objectSuffix: (() -> String)? = nil
) -> DrainResult {
    if !onLine {
        return DrainResult(queue: queue, outcomes: [], offline: true, error: nil)
    }
    var current = queue
    var outcomes: [SaveOutcome] = []
    while !current.isEmpty {
        let sent = current[0]
        do {
            let outcome = try saveCloudNotebook(
                store: store,
                request: queuedToRequest(sent, ownerId: ownerId),
                newId: newId,
                objectSuffix: objectSuffix?()
            )
            outcomes.append(outcome)
            current = settleQueue(current, sent: sent, outcome: outcome)
        } catch {
            if isOfflineError(error, onLine: true) {
                return DrainResult(queue: current, outcomes: outcomes, offline: true, error: nil)
            }
            let message = (error as? CloudFailure)?.message ?? "Save failed"
            return DrainResult(queue: current, outcomes: outcomes, offline: false, error: message)
        }
    }
    return DrainResult(queue: current, outcomes: outcomes, offline: false, error: nil)
}

public func isOfflineError(_ error: Error, onLine: Bool = true) -> Bool {
    if !onLine { return true }
    let failure = error as? CloudFailure
    if failure?.transport == true { return true }
    let message = failure?.message ?? ""
    return message.range(
        of: "failed to fetch|networkerror|network request failed|load failed|offline|timeout",
        options: [.regularExpression, .caseInsensitive]
    ) != nil
}

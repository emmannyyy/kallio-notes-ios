import Foundation
import Supabase
import XoppSync

/// `NotebookDirectory` over PostgREST and the `xournal-notebooks` bucket.
/// Upload and download report byte counts. Tests never construct this type.
/// `@unchecked Sendable`: called from `SyncEngine.queue`; the one piece of state shared with the
/// async transfer (`currentTransfer`) is behind `transferLock`.
final class SupabaseStore: NotebookDirectory, @unchecked Sendable {
    /// `path`, bytes transferred, bytes expected. Expected is -1 when the server omits the length.
    var onProgress: (@Sendable (String, Int64, Int64) -> Void)?

    private let client: SupabaseClient
    private let endpoint: SupabaseClientProvider.Endpoint

    init(client: SupabaseClient, endpoint: SupabaseClientProvider.Endpoint) {
        self.client = client
        self.endpoint = endpoint
    }

    public func getNotebook(id: String) throws -> NotebookMeta? {
        try sync { try await self.fetchNotebook(id) }
    }

    public func getVersion(id: String) throws -> Int? {
        try sync {
            let row: VersionRow? = try await self.client
                .from("xournal_notebooks")
                .select("version")
                .eq("id", value: id)
                .maybeSingle()
                .execute()
                .value
            return row?.version
        }
    }

    public func insertNotebook(_ row: NotebookMeta) throws -> NotebookMeta {
        try sync {
            let inserted: NotebookRow = try await self.client
                .from("xournal_notebooks")
                .insert(jsonFields(notebookInsertFields(row)))
                .select(notebookSelectColumns)
                .single()
                .execute()
                .value
            return notebookMeta(from: inserted)
        }
    }

    public func updateIfVersion(id: String, expectedVersion: Int, patch: NotebookPatch) throws -> NotebookMeta? {
        try sync {
            let updated: NotebookRow? = try await self.client
                .from("xournal_notebooks")
                .update(jsonFields(notebookContentFields(patch)))
                .eq("id", value: id)
                .eq("version", value: expectedVersion)
                .select(notebookSelectColumns)
                .maybeSingle()
                .execute()
                .value
            return updated.map(notebookMeta(from:))
        }
    }

    public func upload(path: String, body: Data, contentType: String) throws {
        if body.count > maxUploadBytes {
            throw CloudFailure(message: "That file is over the 100 MB cloud limit.")
        }
        try sync {
            try await self.transfer(
                method: "POST",
                path: path,
                body: body,
                contentType: contentType,
                upsert: true
            )
        }
    }

    public func list() throws -> [NotebookMeta] {
        try sync {
            let rows: [NotebookRow] = try await self.client
                .from("xournal_notebooks")
                .select(notebookSelectColumns)
                .order("updated_at", ascending: false)
                .execute()
                .value
            return rows.map(notebookMeta(from:))
        }
    }

    public func listFolders() throws -> [FolderMeta] {
        try sync {
            let rows: [FolderRow] = try await self.client
                .from("xournal_folders")
                .select(folderSelectColumns)
                .order("name", ascending: true)
                .execute()
                .value
            return rows.map(folderMeta(from:))
        }
    }

    public func createFolder(name: String, parentId: String?, color: String?, now: String) throws -> FolderMeta {
        try sync {
            let row: FolderRow = try await self.client
                .from("xournal_folders")
                .insert(jsonFields(folderInsertFields(name: name, parentId: parentId, color: color, now: now)))
                .select(folderSelectColumns)
                .single()
                .execute()
                .value
            return folderMeta(from: row)
        }
    }

    public func updateFolder(id: String, patch: FolderPatch) throws -> FolderMeta? {
        let fields = jsonFields(folderPatchFields(patch))
        if fields.isEmpty { return nil }
        return try sync {
            let row: FolderRow? = try await self.client
                .from("xournal_folders")
                .update(fields)
                .eq("id", value: id)
                .select(folderSelectColumns)
                .maybeSingle()
                .execute()
                .value
            return row.map(folderMeta(from:))
        }
    }

    public func deleteFolder(id: String) throws {
        try sync {
            try await self.client
                .from("xournal_folders")
                .delete(returning: .minimal)
                .eq("id", value: id)
                .execute()
        }
    }

    public func patchMeta(id: String, patch: NotebookLibraryPatch) throws -> NotebookMeta? {
        let fields = jsonFields(libraryPatchFields(patch))
        if fields.isEmpty { return try getNotebook(id: id) }
        return try sync {
            let row: NotebookRow? = try await self.client
                .from("xournal_notebooks")
                .update(fields)
                .eq("id", value: id)
                .select(notebookSelectColumns)
                .maybeSingle()
                .execute()
                .value
            return row.map(notebookMeta(from:))
        }
    }

    public func rename(id: String, title: String, now: String) throws -> NotebookMeta? {
        try patchMeta(id: id, patch: NotebookLibraryPatch(title: .set(title), updatedAt: .set(now)))
    }

    public func download(path: String) throws -> Data {
        try sync {
            try await self.transfer(method: "GET", path: path, body: nil, contentType: nil, upsert: false)
        }
    }

    public func remove(meta: NotebookMeta) throws {
        try sync {
            let folder = try notebookFolder(ownerId: meta.ownerId, notebookId: meta.id)
            let listed = try await self.client.storage
                .from(notebookBucket)
                .list(path: folder, options: SearchOptions(limit: 100))
            var paths = Set<String>()
            if !meta.xoppPath.isEmpty { paths.insert(meta.xoppPath) }
            if let pdf = meta.pdfPath { paths.insert(pdf) }
            if let thumb = meta.thumbPath { paths.insert(thumb) }
            for file in listed where !file.name.isEmpty {
                paths.insert("\(folder)/\(file.name)")
            }
            if !paths.isEmpty {
                _ = try await self.client.storage.from(notebookBucket).remove(paths: Array(paths))
            }
            try await self.client
                .from("xournal_notebooks")
                .delete(returning: .minimal)
                .eq("id", value: meta.id)
                .execute()
        }
    }

    public func removeObjects(paths: [String]) throws {
        if paths.isEmpty { return }
        try sync {
            _ = try await self.client.storage.from(notebookBucket).remove(paths: paths)
        }
    }

    public func createSignedUrls(paths: [String], expiresIn: Int) throws -> [(path: String, signedUrl: String?)] {
        if paths.isEmpty { return [] }
        return try sync {
            let signed = try await self.client.storage
                .from(notebookBucket)
                .createSignedURLs(paths: paths, expiresIn: expiresIn)
            return signed.map { item in
                switch item {
                case .success(let path, let url):
                    return (path, url.absoluteString)
                case .failure(let path, _):
                    return (path, nil)
                }
            }
        }
    }

    private func fetchNotebook(_ id: String) async throws -> NotebookMeta? {
        let row: NotebookRow? = try await client
            .from("xournal_notebooks")
            .select(notebookSelectColumns)
            .eq("id", value: id)
            .maybeSingle()
            .execute()
            .value
        return row.map(notebookMeta(from:))
    }

    /// Raw object body, the same call the web client makes with a `Blob` and `upsert: true`.
    private func transfer(method: String, path: String, body: Data?, contentType: String?, upsert: Bool) async throws -> Data {
        let session = try await client.auth.session
        var request = URLRequest(url: objectURL(path))
        request.httpMethod = method
        request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(endpoint.anonKey, forHTTPHeaderField: "apikey")
        if let contentType {
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        if upsert {
            request.setValue("true", forHTTPHeaderField: "x-upsert")
        }
        let total = Int64(body?.count ?? 0)
        onProgress?(path, 0, method == "POST" ? total : -1)
        let task = ByteTask { [onProgress] sent, expected in
            onProgress?(path, sent, expected)
        }
        transferLock.withLock { currentTransfer = task }
        defer {
            transferLock.withLock {
                if currentTransfer === task { currentTransfer = nil }
            }
        }
        let result: ByteTask.TransferResult
        do {
            result = try await task.run(request: request, body: body)
        } catch let error as URLError {
            throw CloudFailure(message: error.localizedDescription, transport: true)
        } catch {
            throw cloudFailure(error)
        }
        guard (200..<300).contains(result.status) else {
            throw CloudFailure(message: Self.httpMessage(result.data, status: result.status), transport: false)
        }
        if method == "POST" {
            onProgress?(path, total, total)
        }
        return result.data
    }

    private func objectURL(_ path: String) -> URL {
        var url = endpoint.url
        url.appendPathComponent("storage")
        url.appendPathComponent("v1")
        url.appendPathComponent("object")
        url.appendPathComponent(notebookBucket)
        for part in path.split(separator: "/") {
            url.appendPathComponent(String(part))
        }
        return url
    }

    /// The wait lives on this queue, never on the caller's thread.
    /// M5c and M5d must call the store from their own `DispatchQueue`, never from `Task {}`
    /// and never from the main queue. A cooperative thread blocked here can stall the pool.
    private let bridge = DispatchQueue(label: "xournal.supabase-sync")
    private let transferLock = NSLock()
    private var currentTransfer: ByteTask?

    /// Drops the upload or download that is in flight. Safe to call from any thread.
    func cancelTransfer() {
        transferLock.lock()
        let transfer = currentTransfer
        transferLock.unlock()
        transfer?.cancel()
    }

    @discardableResult
    private func sync<T>(_ work: @escaping () async throws -> T) throws -> T {
        dispatchPrecondition(condition: .notOnQueue(.main))
        dispatchPrecondition(condition: .notOnQueue(bridge))
        precondition(
            withUnsafeCurrentTask { $0 } == nil,
            "Call SupabaseStore from a DispatchQueue, never from Task {}."
        )
        return try bridge.sync {
            let box = ResultBox<T>()
            let finished = DispatchSemaphore(value: 0)
            Task.detached {
                do {
                    box.set(.success(try await work()))
                } catch {
                    box.set(.failure(self.cloudFailure(error)))
                }
                finished.signal()
            }
            finished.wait()
            return try box.get().get()
        }
    }

    private func cloudFailure(_ error: Error) -> CloudFailure {
        if let error = error as? CloudFailure { return error }
        if let error = error as? URLError {
            return CloudFailure(message: error.localizedDescription, transport: true)
        }
        let text = error.localizedDescription
        if text.isEmpty || text.contains("eyJ") || text.contains("sb_") {
            return CloudFailure(message: "Request failed.", transport: false)
        }
        return CloudFailure(message: text, transport: isOfflineError(CloudFailure(message: text)))
    }

    private static func httpMessage(_ data: Data, status: Int) -> String {
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let text = (object["message"] as? String) ?? (object["error"] as? String) ?? ""
            if !text.isEmpty, text.count <= 300, !text.contains("eyJ"), !text.contains("sb_") {
                return text
            }
        }
        return "Request failed (\(status))."
    }
}

private struct VersionRow: Decodable {
    let version: Int
}

private func libraryPatchFields(_ patch: NotebookLibraryPatch) -> [String: RowField] {
    var fields: [String: RowField] = [:]
    for (key, value) in notebookMetaUpdate(patch) {
        fields[key] = rowField(value)
    }
    return fields
}

private func folderPatchFields(_ patch: FolderPatch) -> [String: RowField] {
    var fields: [String: RowField] = [:]
    for (key, value) in folderMetaUpdate(patch) {
        fields[key] = rowField(value)
    }
    return fields
}

private func rowField(_ value: ColumnValue) -> RowField {
    switch value {
    case .string(let text): return .string(text)
    case .bool(let flag): return .bool(flag)
    case .null: return .null
    }
}

private func jsonFields(_ fields: [String: RowField]) -> [String: AnyJSON] {
    var object: [String: AnyJSON] = [:]
    for (key, value) in fields {
        switch value {
        case .string(let text): object[key] = .string(text)
        case .int(let number): object[key] = .integer(number)
        case .bool(let flag): object[key] = .bool(flag)
        case .null: object[key] = .null
        }
    }
    return object
}

private final class ResultBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Result<T, Error>?

    public func set(_ value: Result<T, Error>) {
        lock.lock()
        self.value = value
        lock.unlock()
    }

    public func get() -> Result<T, Error> {
        lock.lock()
        defer { lock.unlock() }
        return value ?? .failure(CloudFailure(message: "Request failed."))
    }
}

private final class ByteTask: NSObject, URLSessionTaskDelegate, URLSessionDataDelegate, @unchecked Sendable {
    struct TransferResult {
        var data: Data
        var status: Int
    }

    private let lock = NSLock()
    private var data = Data()
    private var continuation: CheckedContinuation<TransferResult, Error>?
    private var session: URLSession?
    private var task: URLSessionTask?
    private let onBytes: @Sendable (Int64, Int64) -> Void

    init(onBytes: @escaping @Sendable (Int64, Int64) -> Void) {
        self.onBytes = onBytes
    }

    /// Stops the transfer. The completion handler then resumes the continuation with a cancellation error.
    func cancel() {
        lock.lock()
        let task = self.task
        lock.unlock()
        task?.cancel()
    }

    public func run(request: URLRequest, body: Data?) async throws -> TransferResult {
        try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            self.continuation = continuation
            lock.unlock()
            let config = URLSessionConfiguration.ephemeral
            config.waitsForConnectivity = false
            let queue = OperationQueue()
            queue.maxConcurrentOperationCount = 1
            let session = URLSession(configuration: config, delegate: self, delegateQueue: queue)
            self.session = session
            let task: URLSessionTask
            if let body {
                task = session.uploadTask(with: request, from: body)
            } else {
                task = session.dataTask(with: request)
            }
            lock.lock()
            self.task = task
            lock.unlock()
            task.resume()
        }
    }

    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        onBytes(totalBytesSent, totalBytesExpectedToSend)
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        self.data.append(data)
        lock.unlock()
        if dataTask.originalRequest?.httpMethod != "POST" {
            onBytes(dataTask.countOfBytesReceived, dataTask.countOfBytesExpectedToReceive)
        }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        let data = self.data
        lock.unlock()
        if let error {
            continuation?.resume(throwing: error)
            return
        }
        let status = (task.response as? HTTPURLResponse)?.statusCode ?? 0
        continuation?.resume(returning: TransferResult(data: data, status: status))
    }
}

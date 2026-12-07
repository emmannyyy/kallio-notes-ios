import CryptoKit
import Foundation

// In-app account deletion (App Store 5.1.1(v)) and the Sign in with Apple nonce.
// No Supabase here: the app supplies the backend, tests supply fakes.

/// The nonce of a Sign in with Apple request. Apple gets the hash, Supabase gets the raw value.
public enum SignInNonce {
    public static func random(length: Int = 32) -> String {
        let alphabet = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        // `SystemRandomNumberGenerator` is cryptographically secure on Apple platforms.
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in alphabet.randomElement(using: &generator)! })
    }

    public static func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// One entry of a storage listing. A folder has to be listed itself.
public struct AccountObject: Equatable, Sendable {
    public var name: String
    public var isFolder: Bool

    public init(name: String, isFolder: Bool) {
        self.name = name
        self.isFolder = isFolder
    }
}

/// The answer of the `delete-my-account` function. `message` is its `error` field, if any.
public struct AccountDeletionResponse: Equatable, Sendable {
    public var status: Int
    public var message: String

    public init(status: Int, message: String = "") {
        self.status = status
        self.message = message
    }
}

public enum AccountDeletionError: Error, Equatable {
    case offline
    case signInAgain
}

@MainActor
public protocol AccountDeletionBackend: AnyObject {
    /// `role` of the signed-in account's profile row. Nil when there is no row.
    func profileRole() async throws -> String?
    /// One page of the entries directly under `path` in the notebook bucket.
    func listObjects(path: String, limit: Int, offset: Int) async throws -> [AccountObject]
    func removeObjects(paths: [String]) async throws
    func requestDeletion() async throws -> AccountDeletionResponse
}

@MainActor
public protocol AccountDeletionSync: AnyObject {
    /// Saves and closes open notebooks and stops uploading. False when one could not be saved.
    func stop() async -> Bool
    /// The account was kept: sync as before.
    func resume() async
}

public enum AccountDeletionOutcome: Equatable, Sendable {
    case deleted
    /// Teachers and admins cannot delete themselves.
    case staff
    case noProfile(cloudFilesRemoved: Bool)
    case signInAgain(cloudFilesRemoved: Bool)
    case unreachable(cloudFilesRemoved: Bool)
    case failed(message: String, cloudFilesRemoved: Bool)
}

public let accountStaffMessage = "Staff accounts cannot be self-deleted. Contact support/admin."

/// Order: role check, stop sync, delete the account's cloud files, then the account.
///
/// The role is read first because the server refuses staff only after the files would be gone.
/// The files go before the account because Supabase cannot delete a user who still owns objects.
@MainActor
public struct AccountDeletion {
    private let userId: String
    private let backend: AccountDeletionBackend
    private let sync: AccountDeletionSync
    private let pageSize: Int
    private let batchSize: Int

    public init(
        userId: String,
        backend: AccountDeletionBackend,
        sync: AccountDeletionSync,
        pageSize: Int = 100,
        batchSize: Int = 100
    ) {
        self.userId = userId
        self.backend = backend
        self.sync = sync
        self.pageSize = pageSize
        self.batchSize = batchSize
    }

    /// On `.deleted` sync stays stopped; the caller signs out. Otherwise the account is kept.
    public func run() async -> AccountDeletionOutcome {
        var removed = false
        var stopped = false
        let outcome: AccountDeletionOutcome
        do {
            // Never list the bucket root: the prefix must be one account's folder.
            try assertObjectId(userId)
            guard let role = try await backend.profileRole() else {
                return .noProfile(cloudFilesRemoved: false)
            }
            let normalized = role.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if normalized == "teacher" || normalized == "admin" { return .staff }

            stopped = true
            guard await sync.stop() else {
                await sync.resume()
                return .failed(message: "An open notebook couldn't be saved on this iPad.", cloudFilesRemoved: false)
            }
            let paths = try await objectPaths(under: userId)
            var start = 0
            while start < paths.count {
                let end = min(start + batchSize, paths.count)
                removed = true
                try await backend.removeObjects(paths: Array(paths[start..<end]))
                start = end
            }
            // Storage reports no error for a file a policy kept, so look again.
            if !paths.isEmpty, try await !objectPaths(under: userId).isEmpty {
                throw CloudFailure(message: "Some cloud files couldn't be deleted.")
            }
            let response = try await backend.requestDeletion()
            switch response.status {
            case 200..<300:
                return .deleted
            case 401:
                outcome = .signInAgain(cloudFilesRemoved: removed)
            case 404:
                outcome = .noProfile(cloudFilesRemoved: removed)
            case 409:
                outcome = .staff
            default:
                let message = response.message.isEmpty
                    ? "The server answered \(response.status)."
                    : response.message
                outcome = .failed(message: message, cloudFilesRemoved: removed)
            }
        } catch AccountDeletionError.signInAgain {
            outcome = .signInAgain(cloudFilesRemoved: removed)
        } catch AccountDeletionError.offline {
            outcome = .unreachable(cloudFilesRemoved: removed)
        } catch is URLError {
            outcome = .unreachable(cloudFilesRemoved: removed)
        } catch let failure as CloudFailure {
            outcome = failure.transport
                ? .unreachable(cloudFilesRemoved: removed)
                : .failed(message: failure.message, cloudFilesRemoved: removed)
        } catch {
            // The underlying text can carry tokens or URLs: never show it.
            outcome = .failed(message: "The request failed.", cloudFilesRemoved: removed)
        }
        if stopped { await sync.resume() }
        return outcome
    }

    /// Every file below `root`, folder by folder, page by page. Nothing is removed while listing,
    /// so the offsets stay true.
    private func objectPaths(under root: String) async throws -> [String] {
        var folders = [root]
        var files: [String] = []
        while let folder = folders.popLast() {
            var offset = 0
            while true {
                let page = try await backend.listObjects(path: folder, limit: pageSize, offset: offset)
                for entry in page where !entry.name.isEmpty {
                    let path = "\(folder)/\(entry.name)"
                    if entry.isFolder {
                        folders.append(path)
                    } else {
                        files.append(path)
                    }
                }
                if page.count < pageSize { break }
                offset += page.count
            }
        }
        return files
    }
}

/// What the app says when the flow ends.
public struct AccountDeletionReport: Equatable, Sendable {
    public var title: String
    public var message: String
    public var canRetry: Bool

    public init(title: String, message: String, canRetry: Bool) {
        self.title = title
        self.message = message
        self.canRetry = canRetry
    }
}

public func accountDeletionReport(_ outcome: AccountDeletionOutcome, removedLocal: Bool = false) -> AccountDeletionReport {
    let notDeleted = "Account not deleted"
    func kept(_ reason: String, _ removed: Bool) -> String {
        let cloud = removed
            ? "Your account still exists, but some or all of its cloud notebooks have already been removed."
            : "Your account and cloud notebooks are unchanged."
        return "\(reason) \(cloud) Notebooks on this iPad are unchanged."
    }
    switch outcome {
    case .deleted:
        let local = removedLocal
            ? "This account's notebooks were removed from this iPad."
            : "Notebooks that were on this iPad are still here."
        return AccountDeletionReport(title: "Your account was deleted", message: local, canRetry: false)
    case .staff:
        return AccountDeletionReport(title: notDeleted, message: accountStaffMessage, canRetry: false)
    case .noProfile(let removed):
        return AccountDeletionReport(
            title: notDeleted,
            message: kept("No StudySzn profile was found. Contact support.", removed),
            canRetry: false
        )
    case .signInAgain(let removed):
        return AccountDeletionReport(
            title: notDeleted,
            message: kept("Your sign-in has expired. Sign out, sign in again, then delete the account.", removed),
            canRetry: false
        )
    case .unreachable(let removed):
        return AccountDeletionReport(
            title: notDeleted,
            message: kept("The server couldn't be reached. Check your connection and try again.", removed),
            canRetry: true
        )
    case .failed(let message, let removed):
        return AccountDeletionReport(title: notDeleted, message: kept(message, removed), canRetry: true)
    }
}

/// The text of the first confirmation step.
public func accountDeletionWarning(removeLocal: Bool) -> String {
    let local = removeLocal
        ? "This account's notebooks on this iPad are removed too."
        : "Notebooks on this iPad stay on this iPad."
    return "This deletes your StudySzn account (used by StudySzn, Fortify and Kallio Notes) and every notebook synced to the cloud. \(local) It cannot be undone."
}

extension LocalDirectory {
    /// After an account is deleted: its notebooks on this iPad become signed-out ("Local")
    /// notebooks with no cloud link. Returns how many could not be moved; those stay where they were.
    @discardableResult
    public func releaseSpaceToLocal(_ ownerId: String) -> Int {
        guard let source = accountSpace(ownerId) else { return 0 }
        return writer.sync {
            let fm = FileManager.default
            guard fm.fileExists(atPath: source.path) else { return 0 }
            let from = LocalDirectory(root: root, spaceId: ownerId)
            let to = LocalDirectory(root: root, spaceId: LibrarySpace.local)
            let local = root.appendingPathComponent(LibrarySpace.local, isDirectory: true)
            guard let notebooks = try? from.list() else { return 1 }
            var failed = 0
            for var meta in notebooks {
                let old = source.appendingPathComponent(meta.id, isDirectory: true)
                var id = meta.id
                while fm.fileExists(atPath: local.appendingPathComponent(id).path) {
                    id = LocalLayout.newNotebookId()
                }
                do {
                    try fm.createDirectory(at: local, withIntermediateDirectories: true)
                    try fm.moveItem(at: old, to: local.appendingPathComponent(id, isDirectory: true))
                    meta.id = id
                    meta.owner = nil
                    meta.cloudId = nil
                    meta.baseVersion = nil
                    meta.unsent = nil
                    meta.cloudPdfPath = nil
                    meta.coverUpdatedAt = nil
                    // Folders belonged to the account.
                    meta.folderId = nil
                    try to.writeMeta(meta)
                    to.clearPending(id: id)
                    // This is now the only copy: it must be in the iPad's backup.
                    to.setExcludedFromBackup(id: id, excluded: false)
                } catch {
                    failed += 1
                }
            }
            if failed == 0 { try? fm.removeItem(at: source) }
            return failed
        }
    }

    /// Removes one account's notebooks from this iPad. Never touches the Local space.
    public func removeSpace(_ ownerId: String) throws {
        guard let source = accountSpace(ownerId) else { return }
        try writer.sync {
            if FileManager.default.fileExists(atPath: source.path) {
                try FileManager.default.removeItem(at: source)
            }
        }
    }

    private func accountSpace(_ ownerId: String) -> URL? {
        guard LocalLayout.isSafeId(ownerId), ownerId != LibrarySpace.local else { return nil }
        return root.appendingPathComponent(ownerId, isDirectory: true)
    }
}

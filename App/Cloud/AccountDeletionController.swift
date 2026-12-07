import Foundation
import Supabase
import XoppSync

/// Runs `AccountDeletion` for the signed-in account and holds what the root view shows.
/// Global: the sheet that started it is gone by the time it ends.
@MainActor
@Observable
final class AccountDeletionController: AccountDeletionSync {
    static let shared = AccountDeletionController()

    private(set) var running = false
    var report: AccountDeletionReport?
    private var removeLocal = false

    private init() {}

    func delete(removeLocal: Bool) async {
        guard !running else { return }
        self.removeLocal = removeLocal
        report = nil
        let access = AccessStore.shared
        guard let userId = access.accountId, let backend = access.deletionBackend() else {
            report = accountDeletionReport(.signInAgain(cloudFilesRemoved: false))
            return
        }
        running = true
        defer { running = false }
        let outcome = await AccountDeletion(userId: userId, backend: backend, sync: self).run()
        if outcome == .deleted {
            report = await finish(userId: userId)
        } else {
            report = accountDeletionReport(outcome)
        }
    }

    func retry() async {
        await delete(removeLocal: removeLocal)
    }

    // MARK: - AccountDeletionSync

    func stop() async -> Bool {
        guard await AppModel.shared.flushBeforeSignOut() else { return false }
        await CloudSession.shared.suspendSync()
        return true
    }

    func resume() async {
        CloudSession.shared.resumeSync()
    }

    // MARK: - After the server deleted the account

    private func finish(userId: String) async -> AccountDeletionReport {
        var failed = false
        if removeLocal {
            do {
                try LocalStore.directory.removeSpace(userId)
            } catch {
                failed = true
            }
        } else {
            failed = LocalStore.directory.releaseSpaceToLocal(userId) > 0
        }
        // What search read from those notebooks goes too, whether they stay on this iPad or not.
        FindInkSession.deleteSpace(userId)
        FindScanSession.deleteAll()
        LocalStore.forgetAccount(userId)
        await AccessStore.shared.signOut()
        CloudSession.shared.prepare(ownerId: nil, preview: PreviewLibrary.isOn)
        CloudSession.shared.endSuspension()
        AppModel.shared.reloadAfterAccountRemoval()
        var result = accountDeletionReport(.deleted, removedLocal: removeLocal)
        if failed {
            result.message = removeLocal
                ? "Some notebooks couldn't be removed from this iPad. Deleting the app removes them."
                : "Some notebooks couldn't be moved on this iPad. Their files were not deleted."
        }
        return result
    }
}

/// The live backend: the profile row, the notebook bucket and the `delete-my-account` function.
@MainActor
final class SupabaseAccountDeletion: AccountDeletionBackend {
    private let client: SupabaseClient
    private let endpoint: SupabaseClientProvider.Endpoint
    private let userId: String

    init(client: SupabaseClient, endpoint: SupabaseClientProvider.Endpoint, userId: String) {
        self.client = client
        self.endpoint = endpoint
        self.userId = userId
    }

    private struct RoleRow: Decodable {
        let role: String?
    }

    func profileRole() async throws -> String? {
        _ = try await session()
        return try await guarded {
            let rows: [RoleRow] = try await self.client
                .from("users")
                .select("role")
                .eq("id", value: self.userId)
                .limit(1)
                .execute()
                .value
            return rows.first.map { $0.role ?? "" }
        }
    }

    func listObjects(path: String, limit: Int, offset: Int) async throws -> [AccountObject] {
        try await guarded {
            let files = try await self.client.storage
                .from(notebookBucket)
                .list(path: path, options: SearchOptions(limit: limit, offset: offset))
            // A folder has no object id.
            return files.map { AccountObject(name: $0.name, isFolder: $0.id == nil) }
        }
    }

    func removeObjects(paths: [String]) async throws {
        try await guarded {
            _ = try await self.client.storage.from(notebookBucket).remove(paths: paths)
        }
    }

    func requestDeletion() async throws -> AccountDeletionResponse {
        let session = try await session()
        var request = URLRequest(url: endpoint.url.appendingPathComponent("functions/v1/delete-my-account"))
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(endpoint.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["confirm": "permanent"])
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        var message = body?["error"] as? String ?? ""
        if message.count > 200 || message.contains("eyJ") || message.contains("sb_") { message = "" }
        return AccountDeletionResponse(status: status, message: message)
    }

    /// The token must belong to the account whose files are listed.
    private func session() async throws -> Session {
        let session: Session
        do {
            session = try await client.auth.session
        } catch let error as URLError {
            throw error
        } catch {
            throw AccountDeletionError.signInAgain
        }
        guard session.user.id.uuidString.lowercased() == userId else {
            throw AccountDeletionError.signInAgain
        }
        return session
    }

    /// Server text can carry tokens: pass on only the kind of failure.
    private func guarded<T>(_ work: () async throws -> T) async throws -> T {
        do {
            return try await work()
        } catch let error as URLError {
            throw error
        } catch {
            throw CloudFailure(message: "The cloud request failed.")
        }
    }
}

#if DEBUG
/// No network. `-xwFakeDeletion staff|offline` picks the answer; the default is success.
@MainActor
final class FakeAccountDeletion: AccountDeletionBackend {
    private var answer: String {
        let args = LaunchArgs.current
        guard let index = args.firstIndex(of: "-xwFakeDeletion"), args.indices.contains(index + 1) else { return "" }
        return args[index + 1]
    }

    func profileRole() async throws -> String? {
        if answer == "offline" { throw AccountDeletionError.offline }
        return answer == "staff" ? "teacher" : "student"
    }

    func listObjects(path: String, limit: Int, offset: Int) async throws -> [AccountObject] { [] }
    func removeObjects(paths: [String]) async throws {}

    func requestDeletion() async throws -> AccountDeletionResponse {
        AccountDeletionResponse(status: 200)
    }
}
#endif

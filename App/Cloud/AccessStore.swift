import Foundation
import Network
import Supabase
import XoppSync

/// Access states from `rpc("xournal_access_role")`. Airplane mode stays on the local library.
@MainActor
@Observable
final class AccessStore {
    static let shared = AccessStore()

    private(set) var state: AccessState
    private(set) var notice: String?
    let directory: SupabaseStore?

    private let configured: Bool
    private let client: SupabaseClient?
    private let auth = AuthController()
    private let allowsNetwork: Bool
    private var identity: AccessIdentity?
    private var monitor: NWPathMonitor?
    private var probeToken = 0

    /// Account folder for notebooks on this iPad. Set once we know who signed in,
    /// including when the role check cannot run because the network is down.
    var libraryOwnerId: String? {
        switch state {
        case .member(let userId, _, _):
            return userId
        case .unavailable, .checking:
            return identity?.userId
        case .local, .denied:
            return nil
        }
    }

    private init() {
        let args = ProcessInfo.processInfo.arguments
        let forcedOff = args.contains("-xwUnconfigured")
        allowsNetwork = !args.contains("-xwUITest")
        let endpoint = forcedOff ? nil : SupabaseClientProvider.endpoint()
        configured = endpoint != nil
        let signedIn: AccessIdentity?
        if let endpoint, allowsNetwork {
            let client = SupabaseClientProvider.client(endpoint)
            self.client = client
            directory = SupabaseStore(client: client, endpoint: endpoint)
            signedIn = client.auth.currentSession.flatMap(SupabaseClientProvider.identity(from:))
            identity = signedIn
        } else {
            client = nil
            directory = nil
            signedIn = nil
            identity = nil
        }
        // `state` has to be set before any later read of `self`. A local keeps the same rule.
        state = signedIn == nil ? .local(configured: configured) : .checking
        if allowsNetwork, configured {
            startAuthListener()
            startMonitor()
            if identity != nil {
                Task { await self.probeNow() }
            }
        }
    }

    /// Called when the scene becomes active, so a revoked session is noticed without a network change.
    func noteSceneActive() {
        guard allowsNetwork, identity != nil else { return }
        Task { await probeNow() }
    }

    func signIn() async {
        guard let client else {
            notice = "Cloud sign-in is not configured."
            return
        }
        notice = nil
        do {
            let session = try await auth.signIn(client)
            identity = SupabaseClientProvider.identity(from: session)
            await probeNow()
        } catch {
            if AuthController.isCancellation(error) { return }
            notice = "Could not start Google sign-in."
        }
    }

    func signOut() async {
        notice = nil
        if let client {
            try? await auth.signOut(client)
        }
        identity = nil
        probeToken += 1
        state = .local(configured: configured)
    }

    func retry() async {
        await probeNow()
    }

    private func startAuthListener() {
        guard let client else { return }
        Task { [weak self] in
            for await (event, session) in client.auth.authStateChanges {
                await self?.authChanged(event, session)
            }
        }
    }

    private func authChanged(_ event: AuthChangeEvent, _ session: Session?) async {
        switch event {
        case .signedOut, .userDeleted:
            identity = nil
            probeToken += 1
            state = .local(configured: configured)
        case .initialSession, .signedIn, .tokenRefreshed, .userUpdated:
            identity = session.flatMap(SupabaseClientProvider.identity(from:))
            await probeNow()
        default:
            break
        }
    }

    private func startMonitor() {
        let monitor = NWPathMonitor()
        self.monitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in
                self?.apply(online: online)
            }
        }
        monitor.start(queue: DispatchQueue(label: "xournal.access-path"))
    }

    private func probeNow() async {
        await probeNow(online: monitor?.currentPath.status == .satisfied)
    }

    private func apply(online: Bool) {
        Task { await self.probeNow(online: online) }
    }

    private func probeNow(online: Bool) async {
        probeToken += 1
        let token = probeToken
        guard configured, let identity else {
            state = .local(configured: configured)
            return
        }
        if !online {
            state = launchAccess(configured: true, identity: identity, online: false)
            return
        }
        state = nextWhileProbing(current: state, identity: identity)
        let probe = await fetchRole()
        guard token == probeToken else { return }
        state = resolveAccess(configured: true, identity: identity, probe: probe)
    }

    private func fetchRole() async -> AccessProbe {
        guard let client else { return .failed("Cloud sign-in is not configured.") }
        do {
            let response = try await client.rpc("xournal_access_role").execute()
            return .role(accessRole(fromJSON: response.data))
        } catch {
            return .failed(Self.safeMessage(error))
        }
    }

    /// Never include a token or the anon key in a message the UI can show.
    private static func safeMessage(_ error: Error) -> String {
        if error is CancellationError { return "Couldn't check access." }
        let text = error.localizedDescription
        if text.isEmpty || text.contains("eyJ") || text.contains("sb_") {
            return "Couldn't check access."
        }
        if text.count > 300 { return "Couldn't check access." }
        return text
    }
}

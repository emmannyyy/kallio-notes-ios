import Foundation
import Network
import XoppSync

/// Reconnect drain and the queue the cloud store is allowed to block.
/// `SupabaseStore` must run here, never on the main thread and never inside `Task {}`.
final class SyncEngine {
    static let shared = SyncEngine()

    let queue = DispatchQueue(label: "xournal.cloud-sync")
    private var monitor: NWPathMonitor?
    private let enabled: Bool

    private init() {
        enabled = !ProcessInfo.processInfo.arguments.contains("-xwUITest")
    }

    func start() {
        guard enabled, monitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            let online = path.status == .satisfied
            Task { @MainActor in
                CloudSession.shared.setOnline(online)
            }
        }
        monitor.start(queue: DispatchQueue(label: "xournal.sync-path"))
        self.monitor = monitor
    }
}

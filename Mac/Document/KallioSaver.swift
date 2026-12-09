import AppKit
import KallioKit
import QuartzCore
import XoppKallio

/// The one writer of a document's `.kallio` file (card 010 rules 5 and 6).
///
/// A serial queue does the disk work. A gate on the main thread keeps one job (plan, work,
/// record) together, so nothing is planned while a write, a compaction or a PDF extraction is
/// in flight (amendment G7). The bridge's main-thread calls stay on the main thread.
final class KallioSaver {
    /// A job starts on the main thread and calls `done`, on the main thread, exactly once.
    typealias Job = (_ done: @escaping () -> Void) -> Void

    /// Compactions still on a queue, so quitting can wait for them instead of leaving a half
    /// written temporary file beside the notebook.
    static let compactions = DispatchGroup()

    /// For example "Kallio Notes Mac 0.1.0 (1)".
    static let generator: String = {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "0"
        let build = info?["CFBundleVersion"] as? String ?? "0"
        return "Kallio Notes Mac \(version) (\(build))"
    }()

    let queue = DispatchQueue(label: "kallio.mac.writer", qos: .userInitiated)

    /// Main-thread seconds the last save spent planning, and then recording the result (T6a).
    private(set) var lastPlanSeconds = 0.0
    private(set) var lastRecordSeconds = 0.0
    /// Seconds the last compaction held the writer queue (T11).
    private(set) var lastCompactSeconds = 0.0

    private var running = false
    private var waiting: [Job] = []

    /// Main thread. Runs `job` now, or after the jobs already waiting.
    func enqueue(_ job: @escaping Job) {
        dispatchPrecondition(condition: .onQueue(.main))
        waiting.append(job)
        runNext()
    }

    /// Waits for what is on the writer queue now. Safe on the main thread: nothing on the
    /// queue waits for the main thread.
    func drain() {
        queue.sync {}
    }

    private func runNext() {
        guard !running, !waiting.isEmpty else { return }
        running = true
        let job = waiting.removeFirst()
        job { [self] in
            running = false
            runNext()
        }
    }

    // MARK: - Append save (rule 5)

    /// Plan on the main thread, append on the writer queue, record on the main thread.
    /// `recorded` gets false when there was nothing to write. It runs before the gate opens.
    /// Call from inside a job.
    func append(
        to notebook: KallioNotebook,
        input: KallioSaveInput,
        presenter: NSDocument,
        completion: @escaping (Result<Bool, Error>) -> Void
    ) {
        let started = CACurrentMediaTime()
        let plan: KallioSavePlan?
        do {
            plan = try notebook.planSave(input)
        } catch {
            completion(.failure(error))
            return
        }
        lastPlanSeconds = CACurrentMediaTime() - started
        guard let plan else {
            lastRecordSeconds = 0
            completion(.success(false))
            return
        }
        let url = notebook.archive.url
        queue.async { [self] in
            let result = Result {
                try Self.coordinatedWrite(url, options: [], presenter: presenter) { try plan.write() }
            }
            presenter.continueAsynchronousWorkOnMainThread { [self] in
                let started = CACurrentMediaTime()
                switch result {
                case .success(let saved):
                    notebook.didSave(saved, plan: plan)
                    completion(.success(true))
                case .failure(let error):
                    completion(.failure(error))
                }
                lastRecordSeconds = CACurrentMediaTime() - started
            }
        }
    }

    // MARK: - Compaction (rule 6)

    /// Main thread, from inside a job. `completion` gets true when the file was rewritten.
    /// A failed compaction leaves the file as it was, so it is only logged.
    func compact(
        _ notebook: KallioNotebook,
        force: Bool,
        presenter: NSDocument,
        completion: @escaping (Bool) -> Void
    ) {
        let url = notebook.archive.url
        // A file that was moved or deleted must not come back at its old place.
        guard FileManager.default.fileExists(atPath: url.path), let plan = notebook.planCompact(force: force) else {
            completion(false)
            return
        }
        Self.compactions.enter()
        queue.async { [self] in
            let started = CACurrentMediaTime()
            let result = Result {
                try Self.coordinatedWrite(url, options: .forReplacing, presenter: presenter) { try plan.run() }
            }
            let seconds = CACurrentMediaTime() - started
            Self.compactions.leave()
            presenter.continueAsynchronousWorkOnMainThread { [self] in
                lastCompactSeconds = seconds
                switch result {
                case .success(let archive):
                    notebook.didCompact(archive)
                    completion(true)
                case .failure(let error):
                    NSLog("kallio-compaction-failed %@", String(describing: error))
                    completion(false)
                }
            }
        }
    }

    /// Coordinates as the presenter (amendment G2): `NSFileCoordinator()` would ask the document
    /// itself to let go and deadlock.
    private static func coordinatedWrite<T>(
        _ url: URL,
        options: NSFileCoordinator.WritingOptions,
        presenter: NSFilePresenter,
        _ body: () throws -> T
    ) throws -> T {
        var coordinationError: NSError?
        var result: Result<T, Error>?
        NSFileCoordinator(filePresenter: presenter).coordinate(
            writingItemAt: url,
            options: options,
            error: &coordinationError
        ) { actual in
            result = Result {
                // The plan writes to the path it was made for; a file moved meanwhile fails the save.
                guard actual.resolvingSymlinksInPath().path == url.resolvingSymlinksInPath().path,
                      FileManager.default.fileExists(atPath: url.path) else {
                    throw CocoaError(.fileNoSuchFile)
                }
                return try body()
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileWriteUnknown) }
        return try result.get()
    }
}

/// The words of the `.kallio` spec (§5.3, §7, §8) and the errors that carry them.
enum KallioMessage {
    static let notKallio = "This file isn't a Kallio notebook."
    static let damaged = "This notebook is damaged and can't be opened."
    static let tooNew =
        "This notebook was made with a newer version of Kallio Notes. Update the app to open it."
    static let readOnly = "Made with a newer version of Kallio Notes; update to edit."
    static let recovered =
        "This notebook was recovered from an interrupted save. Your last few seconds of changes may be missing."
    static let severalPDFs =
        "This notebook draws on more than one PDF, and Kallio Notes for Mac can't save a copy of it yet."
    /// Spec §8: one page's entry failed its CRC or is missing; the rest of the file works.
    static let damagedPageTitle = "A page in this notebook is damaged."
    static let damagedPageBody = "The rest of the notebook can still be viewed and edited."

    static func openError(_ error: KallioOpenError) -> NSError {
        switch error {
        case .notKallio: return failure(NSFileReadCorruptFileError, notKallio)
        case .tooNew: return failure(NSFileReadCorruptFileError, tooNew)
        case .damaged, .invalid: return failure(NSFileReadCorruptFileError, damaged)
        }
    }

    static var readOnlyError: NSError { failure(NSFileWriteNoPermissionError, readOnly) }

    /// AppKit shows the description for a save and the failure reason for an open.
    static func failure(_ code: Int, _ message: String, underlying: Error? = nil) -> NSError {
        var info: [String: Any] = [
            NSLocalizedDescriptionKey: message,
            NSLocalizedFailureReasonErrorKey: message,
        ]
        if let underlying { info[NSUnderlyingErrorKey] = underlying as NSError }
        return NSError(domain: NSCocoaErrorDomain, code: code, userInfo: info)
    }

    /// A bridge or ZIP error as something AppKit can show.
    static func saveError(_ error: Error) -> Error {
        guard let zip = error as? KallioZipError else { return error }
        var detail = ""
        if case .io(let text) = zip { detail = " (\(text))" }
        return failure(NSFileWriteUnknownError, "The notebook could not be saved\(detail).", underlying: error)
    }
}

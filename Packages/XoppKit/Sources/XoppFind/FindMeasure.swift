import Foundation

/// A recogniser that counts the pages it has read and how long they took, for the debug HUD.
public final class MeasuredRecognizer: InkRecognizer, @unchecked Sendable {
    private let base: InkRecognizer
    private let lock = NSLock()
    private var pageCount = 0
    private var total = 0.0

    public init(_ base: InkRecognizer) {
        self.base = base
    }

    public var engine: String { base.engine }
    public var languages: [String] { base.languages }

    /// Pages read in this session (not those already in the cache) and the seconds they took.
    public var measured: (pages: Int, seconds: Double) {
        lock.lock()
        defer { lock.unlock() }
        return (pageCount, total)
    }

    public func recognize(_ raster: InkRaster) throws -> [InkLine] {
        let start = ProcessInfo.processInfo.systemUptime
        defer {
            let took = ProcessInfo.processInfo.systemUptime - start
            lock.lock()
            pageCount += 1
            total += took
            lock.unlock()
        }
        return try base.recognize(raster)
    }
}

/// The two "Find" lines of the debug HUD.
public enum FindHUD {
    public static func text(
        handwriting: (done: Int, total: Int),
        scanned: (done: Int, total: Int),
        allReadSeconds: Double?,
        millisecondsPerPage: Double?,
        lastSearchMilliseconds: Double?
    ) -> String {
        let all = allReadSeconds.map { String(format: "%.1f s", $0) } ?? "—"
        let page = millisecondsPerPage.map { String(format: "%.0f ms", $0) } ?? "—"
        let search = lastSearchMilliseconds.map { String(format: "%.0f ms", $0) } ?? "—"
        return "Find: handwriting \(handwriting.done)/\(handwriting.total), scanned \(scanned.done)/\(scanned.total)\n"
            + "all read in \(all), \(page) a page, search \(search)"
    }
}

import Foundation

/// `g_ascii_formatd(..., "%.8g", n)` — Xournal++'s coordinate and width format.
/// One `vsnprintf` call. `String(format:)` rounds twice and does not match
/// (`110.222815` must be `110.22281`).

public func formatXoppNumber(_ n: Double) -> String {
    if !n.isFinite || n == 0 { return "0" }
    return withUnsafeTemporaryAllocation(of: CChar.self, capacity: 32) { buffer in
        guard let base = buffer.baseAddress else { return "0" }
        let wrote = withVaList([n]) { args in
            vsnprintf(base, 32, "%.8g", args)
        }
        if wrote <= 0 { return "0" }
        return String(cString: base)
    }
}

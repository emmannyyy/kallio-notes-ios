import Darwin
import Foundation

/// Swift's Darwin overlay does not import `vsnprintf_l`. `nil` locale is the C locale.
/// `CVaListPointer` is passed in registers on arm64 and x86_64, which is what this
/// `@_silgen_name` declaration relies on. It is not a portable variadic C call.
@_silgen_name("vsnprintf_l")
private func vsnprintf_l(
    _ str: UnsafeMutablePointer<CChar>?,
    _ size: Int,
    _ loc: locale_t?,
    _ format: UnsafePointer<CChar>?,
    _ ap: CVaListPointer
) -> Int32

/// `g_ascii_formatd(..., "%.8g", n)` — Xournal++'s coordinate and width format.
/// One `vsnprintf_l` call in the C locale, so a process `setlocale` cannot
/// change the decimal point. `String(format:)` rounds twice and does not match
/// (`110.222815` must be `110.22281`).

public func formatXoppNumber(_ n: Double) -> String {
    if !n.isFinite || n == 0 { return "0" }
    return withUnsafeTemporaryAllocation(of: CChar.self, capacity: 32) { buffer in
        guard let base = buffer.baseAddress else { return "0" }
        let wrote = withVaList([n]) { args in
            vsnprintf_l(base, 32, nil, "%.8g", args)
        }
        if wrote <= 0 { return "0" }
        return String(cString: base)
    }
}

import Foundation

/// File names for everything the Share menu makes (`docs/SHARING.md`, section 4).
/// Mirrors `xournal-web/src/export/names.ts`.
public enum ExportNames {
    private static let forbidden: Set<Unicode.Scalar> = [
        "\\", "/", ":", "*", "?", "\"", "<", ">", "|",
    ]

    /// Replaces characters Windows, macOS, or a zip tool would refuse in a file name,
    /// strips leading/trailing dots and spaces, and falls back to `"Notebook"`.
    /// True for a single path component: not empty, not `.` or `..`, no `/`, `\\` or control characters.
    public static func isPlainFileName(_ name: String) -> Bool {
        if name.isEmpty || name == "." || name == ".." { return false }
        return !name.unicodeScalars.contains {
            $0 == "/" || $0 == "\\" || $0.properties.generalCategory == .control
        }
    }

    public static func safeFileName(_ name: String) -> String {
        var replaced = String.UnicodeScalarView()
        replaced.reserveCapacity(name.unicodeScalars.count)
        for scalar in name.unicodeScalars {
            if scalar.value < 0x20 || forbidden.contains(scalar) {
                replaced.append("_")
            } else {
                replaced.append(scalar)
            }
        }
        var cleaned = String(replaced)
        let trimSet = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "."))
        cleaned = cleaned.trimmingCharacters(in: trimSet)
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Notebook" : cleaned
    }

    /// Strips any path prefix and a trailing `.xopp`, `.xoj`, or `.pdf` extension,
    /// then sanitizes the stem.
    public static func exportBaseName(_ filename: String) -> String {
        let base = filename.split { $0 == "/" || $0 == "\\" }.last.map(String.init) ?? filename
        let lowered = base.lowercased()
        let stem: String
        if lowered.hasSuffix(".xopp") {
            stem = String(base.dropLast(5))
        } else if lowered.hasSuffix(".xoj") {
            stem = String(base.dropLast(4))
        } else if lowered.hasSuffix(".pdf") {
            stem = String(base.dropLast(4))
        } else {
            stem = base
        }
        return safeFileName(stem)
    }

    /// `"Lab report"` → `"Lab report (2026-11-24)"`, in local time.
    public static func datedName(
        _ base: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: now)
        let year = comps.year ?? 1980
        let month = comps.month ?? 1
        let day = comps.day ?? 1
        return String(format: "%@ (%04d-%02d-%02d)", locale: Locale(identifier: "en_US_POSIX"), base, year, month, day)
    }
}

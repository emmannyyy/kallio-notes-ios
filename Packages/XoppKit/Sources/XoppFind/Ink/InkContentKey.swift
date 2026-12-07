import CryptoKit
import Foundation
import XoppCore

/// Identifies one page's ink (spec §6.3): SHA-256 over the indexed strokes' tool, width and points,
/// in order. The same writing gives the same key on any page, so moving, duplicating or deleting
/// pages never forces a re-read, and undo back to an earlier state hits the cache.
///
/// Numbers are hashed at the precision the `.xopp` writer keeps (8 significant digits), so a key
/// does not change when the notebook is saved and opened again.
///
/// Safe off the main thread when given a snapshot; hash many pages there.
public enum InkContentKey {
    public static func key(for page: Page) -> String {
        key(for: InkPageSnapshot(page: page))
    }

    public static func key(for snapshot: InkPageSnapshot) -> String {
        var hasher = SHA256()
        var words: [Int64] = []
        for stroke in snapshot.strokes {
            hasher.update(data: Data(stroke.tool.utf8))
            words.removeAll(keepingCapacity: true)
            words.append(Int64(stroke.points.count))
            words.append(savedValue(stroke.width))
            for point in stroke.points {
                words.append(savedValue(point.x))
                words.append(savedValue(point.y))
            }
            // Pressure widths, as saved: only when the stroke has them, and never the last point's.
            if strokeHasPressure(stroke) {
                for point in stroke.points.dropLast() {
                    words.append(savedValue(point.z))
                }
            }
            words.withUnsafeBytes { hasher.update(bufferPointer: $0) }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// `value` to 8 significant digits, packed as digits and exponent. The same as printing it with
    /// `formatXoppNumber` and reading it back, without the cost of printing every coordinate.
    static func savedValue(_ value: Double) -> Int64 {
        let size = abs(value)
        // Zero, and sizes no page has (a damaged file), which the scaling below cannot take.
        guard size > 1e-30, size < 1e30 else {
            return size > 1 ? Int64(bitPattern: value.bitPattern) : 0
        }
        var exponent = log10(size).rounded(.down)
        var digits = (value * __exp10(7 - exponent)).rounded()
        if abs(digits) >= 1e8 {
            exponent += 1
            digits = (value * __exp10(7 - exponent)).rounded()
        }
        return Int64(digits) * 1000 + Int64(exponent) + 500
    }
}

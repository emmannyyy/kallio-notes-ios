import CoreGraphics
import XCTest
@testable import XoppRender

enum PixelCompare {
    /// Fraction of pixels inside `rect` whose channels differ by more than `channelThreshold`.
    static func mismatchFraction(
        _ a: BitmapContext,
        _ b: BitmapContext,
        in rect: CGRect,
        channelThreshold: Int
    ) -> Double {
        let x0 = max(0, Int(floor(rect.minX)))
        let y0 = max(0, Int(floor(rect.minY)))
        let x1 = min(a.width, b.width, Int(ceil(rect.maxX)))
        let y1 = min(a.height, b.height, Int(ceil(rect.maxY)))
        guard x1 > x0, y1 > y0 else { return 0 }
        var differ = 0
        let total = (x1 - x0) * (y1 - y0)
        for y in y0..<y1 {
            for x in x0..<x1 {
                let left = a.pixel(x: x, y: y)
                let right = b.pixel(x: x, y: y)
                if abs(Int(left.r) - Int(right.r)) > channelThreshold
                    || abs(Int(left.g) - Int(right.g)) > channelThreshold
                    || abs(Int(left.b) - Int(right.b)) > channelThreshold
                    || abs(Int(left.a) - Int(right.a)) > channelThreshold {
                    differ += 1
                }
            }
        }
        return Double(differ) / Double(total)
    }
}

func assertClose(
    _ fraction: Double,
    _ limit: Double,
    _ message: String,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    XCTAssertLessThan(fraction, limit, "\(message): \(fraction) >= \(limit)", file: file, line: line)
}

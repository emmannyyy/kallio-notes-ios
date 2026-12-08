import Foundation

/// Quantisation between points and the integer units stored in page entries (spec §4.2).
public enum KallioQuant {
    /// Largest absolute value an absolute coordinate may take, 2^30.
    static let limit: Int32 = 1_073_741_824

    /// `v × 100`, rounded half away from zero, clamped to `[-2^30, 2^30]`. NaN and
    /// infinity become 0.
    public static func centi(_ v: Double) -> Int32 {
        quantize(v, scale: 100)
    }

    /// `v × 1000`, rounded half away from zero, clamped to `[-2^30, 2^30]`. NaN and
    /// infinity become 0.
    public static func milli(_ v: Double) -> Int32 {
        quantize(v, scale: 1000)
    }

    public static func fromCenti(_ q: Int32) -> Double {
        Double(q) / 100
    }

    public static func fromMilli(_ q: Int32) -> Double {
        Double(q) / 1000
    }

    private static func quantize(_ v: Double, scale: Double) -> Int32 {
        let x = v * scale
        guard x.isFinite else { return 0 }
        let rounded = x.rounded()
        if rounded >= Double(limit) { return limit }
        if rounded <= -Double(limit) { return -limit }
        return Int32(rounded)
    }
}

// SPDX-License-Identifier: GPL-2.0-or-later
// Derived from Xournal++ src/core/model/StrokeStyle.cpp
// (https://github.com/xournalpp/xournalpp), Copyright (C) the Xournal++ authors.
// Ported to Swift for Kallio Notes, 2026. See NOTICE.md.

import Foundation

/// Stroke line styles (web issue #29): solid, dotted, dashed, dash-dot. Port of `ink/lineStyle.ts`.
///
/// Xournal++ saves a dash pattern in page points, independent of the stroke width:
/// `style="dot"` is `[0.5, 3]`, `"dash"` `[6, 3]`, `"dashdot"` `[6, 3, 0.5, 3]` (`StrokeStyle.cpp`).
/// With round caps each "on" part grows by the width, so on a thick pen the 3 pt gaps close up and
/// a dotted line looks solid. Up to `namedLineStyleUpTo` the exact named pattern is kept (the file
/// says `dot`, as Xournal++ writes it). Wider strokes get the pattern scaled with the width, saved
/// as `cust: …`, which Xournal++ reads and draws the same. Dots keep their 0.5 pt "on" part so
/// they stay round.
public enum LineStyle: String, CaseIterable, Hashable, Sendable {
    case solid
    case dot
    case dash
    case dashdot

    public var label: String {
        switch self {
        case .solid: return "Solid"
        case .dot: return "Dotted"
        case .dash: return "Dashed"
        case .dashdot: return "Dash-dot"
        }
    }

    /// Xournal++'s predefined pattern in page points. Empty for solid.
    public var namedDashes: [Double] {
        switch self {
        case .solid: return []
        case .dot: return [0.5, 3]
        case .dash: return [6, 3]
        case .dashdot: return [6, 3, 0.5, 3]
        }
    }
}

/// Widest stroke that still shows clear gaps with the unscaled Xournal++ pattern.
public let namedLineStyleUpTo = 1.5

/// Two decimals: what `cust:` keeps (`std::setprecision(2)`), so a save and reopen is exact.
private func round2(_ n: Double) -> Double { (n * 100).rounded() / 100 }

/// The dash pattern for a new stroke of `width` points. Solid is `[]`.
public func dashesFor(_ style: LineStyle, width: Double) -> [Double] {
    let named = style.namedDashes
    if named.isEmpty { return [] }
    if !(width > namedLineStyleUpTo) { return named }
    let k = width / namedLineStyleUpTo
    // The 0.5 pt "dot" parts stay small so a dot is a round cap, not a short dash.
    return named.map { $0 == 0.5 ? 0.5 : round2($0 * k) }
}

/// A stored preference value. Missing or unknown is solid.
public func storedLineStyle(_ raw: String) -> LineStyle {
    switch raw {
    case "dot": return .dot
    case "dash": return .dash
    case "dashdot": return .dashdot
    default: return .solid
    }
}

/// Which style a saved pattern is, for files made here or by Xournal++. Scaled patterns are
/// recognised by their ratios; anything else is `nil` (a custom pattern).
public func lineStyleOf(_ dashes: [Double]) -> LineStyle? {
    if dashes.isEmpty { return .solid }
    for style in [LineStyle.dot, .dash, .dashdot] {
        let named = style.namedDashes
        guard named.count == dashes.count else { continue }
        let raw = dashes[0] == 0.5 ? dashes[1] / named[1] : dashes[0] / named[0]
        let k = raw.isFinite ? raw : 0
        guard k > 0 else { continue }
        let same = zip(named, dashes).allSatisfy { n, d in
            let want = n == 0.5 ? 0.5 : n * k
            return abs(d - want) <= 0.011 * max(1, k)
        }
        if same { return style }
    }
    return nil
}

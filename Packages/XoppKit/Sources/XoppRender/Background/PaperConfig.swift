// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Clean-room implementation from the behaviour spec paper.md (see CLEANROOM.md).

import Foundation
import XoppCore

/// The parsed `config` attribute of a solid background.
struct PaperConfig {
    /// Widest accepted `lw` and `blw`.
    static let widestLine = 256.0
    /// A spacing below this draws no ruling.
    static let tightestSpacing = 0.25

    private let values: [String: String]

    init(_ raw: String) {
        var values: [String: String] = [:]
        for item in raw.split(separator: ",") {
            // The last "=" separates; an item without one, or without a key, is ignored.
            guard let equals = item.lastIndex(of: "="), equals != item.startIndex else { continue }
            values[String(item[..<equals])] = String(item[item.index(after: equals)...])
        }
        self.values = values
    }

    /// Absent or unreadable gives `fallback`; a blank value gives 0.
    func number(_ key: String, fallback: Double) -> Double {
        guard let raw = values[key] else { return fallback }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return 0 }
        guard let value = Double(text), value.isFinite else { return fallback }
        return value
    }

    /// A line width or dot diameter: only `0 < n ≤ 256` is used.
    func lineWidth(_ key: String, fallback: Double) -> Double {
        let value = number(key, fallback: fallback)
        return value > 0 && value <= Self.widestLine ? value : fallback
    }

    /// `r1`, or nil when it is too small to rule with.
    func spacing(fallback: Double) -> Double? {
        let value = number("r1", fallback: fallback)
        return value >= Self.tightestSpacing ? value : nil
    }

    /// `bli` truncated toward zero; 0 means no bold lines.
    var boldInterval: Int {
        let value = number("bli", fallback: 0).rounded(.towardZero)
        return max(Int(exactly: value) ?? 0, 0)
    }

    /// Six or eight hex digits, with or without "#". Anything else gives `fallback`.
    func color(_ key: String, fallback: Rgba) -> Rgba {
        guard let raw = values[key] else { return fallback }
        let digits = raw.hasPrefix("#") ? raw.dropFirst() : Substring(raw)
        let length = digits.unicodeScalars.count
        guard length == 6 || length == 8,
              digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return fallback }
        return parseColor("#" + digits, fallback: fallback)
    }
}

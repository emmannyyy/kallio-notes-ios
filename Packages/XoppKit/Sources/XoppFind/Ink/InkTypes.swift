import CoreGraphics
import Foundation

// Handwriting index types (spec: kallio-qa `specs/find-search.md` §6). All boxes are page points,
// origin at the top left, y down: the same space as stroke points.

/// A box in page points. Encoded as `[x, y, width, height]` to keep the sidecar small.
public struct InkBox: Equatable, Sendable, Codable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public init(_ rect: CGRect) {
        self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
    }

    public var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }

    public func padded(_ by: Double) -> InkBox {
        InkBox(x: x - by, y: y - by, width: width + by * 2, height: height + by * 2)
    }

    /// To 0.1 pt, which is what the sidecar keeps.
    public func rounded() -> InkBox {
        func r(_ v: Double) -> Double { (v * 10).rounded() / 10 }
        return InkBox(x: r(x), y: r(y), width: r(width), height: r(height))
    }

    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        let x = try c.decode(Double.self)
        let y = try c.decode(Double.self)
        let width = try c.decode(Double.self)
        let height = try c.decode(Double.self)
        self.init(x: x, y: y, width: width, height: height)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(x)
        try c.encode(y)
        try c.encode(width)
        try c.encode(height)
    }
}

/// One reading of a line, best first in `InkLine.candidates`.
public struct InkCandidate: Equatable, Sendable, Codable {
    public var text: String
    /// `0...1`.
    public var confidence: Double

    public init(text: String, confidence: Double) {
        self.text = text
        self.confidence = confidence
    }

    enum CodingKeys: String, CodingKey {
        case text = "t"
        case confidence = "c"
    }
}

/// One recognised line of handwriting.
public struct InkLine: Equatable, Sendable, Codable {
    public var box: InkBox
    /// Top 3 readings, best first.
    public var candidates: [InkCandidate]
    /// One box per word of the best reading (`InkLine.words(of: candidates[0].text)`), `nil` where
    /// the recogniser could not give one. Only the best reading has word boxes.
    public var wordBoxes: [InkBox?]

    public init(box: InkBox, candidates: [InkCandidate], wordBoxes: [InkBox?]) {
        self.box = box
        self.candidates = candidates
        self.wordBoxes = wordBoxes
    }

    /// How a reading is split into words, shared by the recogniser and the matcher.
    public static func words(of text: String) -> [Substring] {
        text.split(whereSeparator: \.isWhitespace)
    }

    enum CodingKeys: String, CodingKey {
        case box = "b"
        case candidates = "c"
        case wordBoxes = "w"
    }
}

/// What was read from one page's ink, stored under the page's content key.
public struct InkPageEntry: Equatable, Sendable, Codable {
    public var lines: [InkLine]
    /// Last-use stamp from `InkIndex.clock`, for pruning.
    public var used: Int

    public init(lines: [InkLine], used: Int = 0) {
        self.lines = lines
        self.used = used
    }

    enum CodingKeys: String, CodingKey {
        case lines = "l"
        case used = "u"
    }
}

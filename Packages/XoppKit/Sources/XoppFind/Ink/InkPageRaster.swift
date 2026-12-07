import CoreGraphics
import Foundation
import XoppCore
import XoppRender

/// The strokes of one page that handwriting recognition reads, copied off the live model.
/// `Page` and `Layer` are mutable, so build this on the thread that owns the document. `Stroke`
/// is immutable, so the copy is safe to read on a background queue.
public struct InkPageSnapshot: Sendable {
    public let width: Double
    public let height: Double
    public let strokes: [Stroke]

    /// Shapes snapped to a rectangle, ellipse or arrow are drawings, not writing (spec §6.1).
    static let shapeHints: Set<String> = ["poly", "ellipse", "arrow", "darrow"]
    /// Study Tape lives in a layer with this name (app `Tape.layerName`).
    static let tapeLayerName = "Tape"

    public init(width: Double, height: Double, strokes: [Stroke]) {
        self.width = width
        self.height = height
        self.strokes = strokes
    }

    /// Pen strokes on visible layers. No highlighter, eraser, tape, shapes, text or images.
    public init(page: Page) {
        var strokes: [Stroke] = []
        for layer in page.layers where layer.visible && layer.name != Self.tapeLayerName {
            for element in layer.elements {
                guard case .stroke(let stroke) = element, Self.isInk(stroke) else { continue }
                strokes.append(stroke)
            }
        }
        self.init(width: page.width, height: page.height, strokes: strokes)
    }

    public var isEmpty: Bool { strokes.isEmpty }

    static func isInk(_ stroke: Stroke) -> Bool {
        guard stroke.tool == "pen", !stroke.points.isEmpty else { return false }
        if let hint = stroke.kshape, shapeHints.contains(hint) { return false }
        return true
    }
}

/// Black ink on white, grayscale, plus the page area the pixels cover.
public struct InkRaster: @unchecked Sendable {
    public let image: CGImage
    /// Page points covered by the whole image (top-left origin).
    public let region: CGRect

    public init(image: CGImage, region: CGRect) {
        self.image = image
        self.region = region
    }
}

public enum InkPageRaster {
    /// Long side of the bitmap for a paper-sized page (A4 → about 1.9×).
    public static let longSidePixels = 1600.0
    /// Pages longer than this (just over A3) are whiteboards: draw the ink's bounds, not the page,
    /// so the writing does not shrink as the board grows.
    static let paperLongSide = 1200.0
    static let boardScale = longSidePixels / a4Height
    static let boardMaxPixels = 4096.0
    static let boardMargin = 20.0
    static let maxScale = 4.0

    /// `nil` when there is no ink (nothing to recognise) or the page size is unusable.
    public static func render(_ snapshot: InkPageSnapshot) -> InkRaster? {
        guard !snapshot.isEmpty else { return nil }
        let long = max(snapshot.width, snapshot.height)
        guard long.isFinite, snapshot.width > 0, snapshot.height > 0 else { return nil }

        var area = CGRect(x: 0, y: 0, width: snapshot.width, height: snapshot.height)
        var scale = min(maxScale, longSidePixels / long)
        if long > paperLongSide {
            guard let ink = inkBounds(snapshot.strokes) else { return nil }
            area = ink.insetBy(dx: -boardMargin, dy: -boardMargin)
            scale = min(boardScale, boardMaxPixels / Double(max(area.width, area.height)))
        }
        guard area.width.isFinite, area.height.isFinite, scale.isFinite, scale > 0 else { return nil }
        let width = max(1, Int((Double(area.width) * scale).rounded()))
        let height = max(1, Int((Double(area.height) * scale).rounded()))
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // Page points, y down, as `StrokePainter` expects.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: CGFloat(scale), y: CGFloat(-scale))
        context.translateBy(x: -area.minX, y: -area.minY)
        for stroke in snapshot.strokes {
            // Only tool, width and points: exactly what `InkContentKey` hashes.
            StrokePainter.draw(
                in: context,
                tool: "pen",
                color: black,
                width: stroke.width,
                points: stroke.points
            )
        }
        guard let image = context.makeImage() else { return nil }
        let covered = CGRect(
            x: area.minX,
            y: area.minY,
            width: Double(width) / scale,
            height: Double(height) / scale
        )
        return InkRaster(image: image, region: covered)
    }

    private static func inkBounds(_ strokes: [Stroke]) -> CGRect? {
        var union = CGRect.null
        for stroke in strokes {
            guard let b = stroke.bounds else { continue }
            let half = max(0, b.maxWidth) / 2
            union = union.union(CGRect(
                x: b.minX - half,
                y: b.minY - half,
                width: b.maxX - b.minX + half * 2,
                height: b.maxY - b.minY + half * 2
            ))
        }
        return union.isNull || union.isInfinite ? nil : union
    }
}

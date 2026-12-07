import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XoppCore

/// A formula raster. `pointWidth` / `pointHeight` are the page box; the same at every raster scale.
public struct LatexRaster: Sendable {
    public var png: Data
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var pointWidth: Double
    public var pointHeight: Double

    public init(png: Data, pixelWidth: Int, pixelHeight: Int, pointWidth: Double, pointHeight: Double) {
        self.png = png
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.pointWidth = pointWidth
        self.pointHeight = pointHeight
    }
}

/// SwiftMath display list → vectors or a PNG. A bad formula returns an error string and does not trap.
public enum LatexRenderResult {
    case image(LatexRaster)
    case failure(String)
}

public enum LatexRenderer {
    /// Pixels per page point. The web rasterises at 2×; the plan asks for 3× so a formula stays crisp at 400%.
    public static let renderScale = 3.0
    /// KaTeX in the web dialog is 1.21em of a 16px UI, about 19.4px. SwiftMath's size is that em.
    /// 20pt is the engine's own default, within a point of the web.
    public static let fontSize: CGFloat = 20

    /// SwiftMath has `\frac` and `\vec`, not the amsmath names students type.
    /// `\dfrac` and `\tfrac` become `\frac`. `\overrightarrow{x}` becomes `\vec{x}`.
    public static func prepare(_ source: String) -> String {
        var text = swapping(source, command: "\\dfrac", with: "\\frac")
        text = swapping(text, command: "\\tfrac", with: "\\frac")
        text = swapping(text, command: "\\overrightarrow", with: "\\vec")
        return text
    }

    /// The page box of a typeset formula: the SwiftMath box rounded up to whole pixels of the
    /// stored 3× PNG. It does not depend on the scale a raster is drawn at.
    public static func pageBox(_ layout: LatexLayout) -> (width: Double, height: Double) {
        (
            max(1, (layout.width * renderScale - 1e-6).rounded(.up)) / renderScale,
            max(1, (layout.height * renderScale - 1e-6).rounded(.up)) / renderScale
        )
    }

    /// The formula as vectors, for drawing straight into a context at any scale.
    public static func layout(_ source: String, color ink: Rgba = Rgba(r: 0, g: 0, b: 0)) -> LatexLayoutResult {
        if source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .failure("Type a formula")
        }
        return LatexTypesetter.typeset(prepared: prepare(source), ink: ink)
            ?? .failure("Could not render that formula")
    }

    public static func render(_ source: String, color ink: Rgba = Rgba(r: 0, g: 0, b: 0)) -> LatexRenderResult {
        render(source, color: ink, scale: renderScale)
    }

    /// A PNG with `scale` pixels per page point, drawn from the glyphs (nothing is upsampled).
    public static func render(_ source: String, color ink: Rgba, scale: Double) -> LatexRenderResult {
        let formula: LatexLayout
        switch layout(source, color: ink) {
        case .failure(let message):
            return .failure(message)
        case .layout(let typeset):
            formula = typeset
        }
        guard scale > 0, scale.isFinite else { return .failure("Could not render that formula") }
        let box = pageBox(formula)
        let wide = (box.width * scale - 1e-6).rounded(.up)
        let high = (box.height * scale - 1e-6).rounded(.up)
        // A runaway formula must not ask for gigabytes.
        guard wide >= 1, high >= 1, wide <= 16_000, high <= 16_000, wide * high <= 40_000_000 else {
            return .failure("That formula is too big to draw")
        }
        guard let cg = rasterise(formula, width: Int(wide), height: Int(high), scale: scale), hasInk(cg) else {
            return .failure("Could not render that formula")
        }
        guard let png = pngData(cg), png.count > 8, png[1] == 0x50 else {
            return .failure("Could not encode the formula")
        }
        return .image(LatexRaster(
            png: png,
            pixelWidth: cg.width,
            pixelHeight: cg.height,
            pointWidth: box.width,
            pointHeight: box.height
        ))
    }

    /// Replace a command name when the next character is not a letter, so `\dfrac` does not
    /// also rewrite a longer command that merely starts with those letters.
    private static func swapping(_ source: String, command: String, with replacement: String) -> String {
        var output = ""
        var index = source.startIndex
        while index < source.endIndex {
            if source[index...].hasPrefix(command) {
                let after = source.index(index, offsetBy: command.count)
                if after == source.endIndex || !source[after].isLetter {
                    output += replacement
                    index = after
                    continue
                }
            }
            output.append(source[index])
            index = source.index(after: index)
        }
        return output
    }

    private static func rasterise(_ formula: LatexLayout, width: Int, height: Int, scale: Double) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        // y-down, top-left aligned, `scale` pixels per point.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
        formula.draw(in: context)
        return context.makeImage()
    }

    private static func hasInk(_ image: CGImage) -> Bool {
        guard let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return false }
        let width = image.width
        let height = image.height
        let row = image.bytesPerRow
        var seen = 0
        let step = max(1, min(width, height) / 32)
        var y = 0
        while y < height {
            var x = 0
            while x < width {
                let index = y * row + x * 4
                if index + 3 < CFDataGetLength(data), bytes[index + 3] > 16 {
                    seen += 1
                    if seen > 8 { return true }
                }
                x += step
            }
            y += step
        }
        return false
    }

    private static func pngData(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, UTType.png.identifier as CFString, 1, nil
        ) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}

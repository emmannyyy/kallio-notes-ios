import CoreGraphics
import Foundation
import ImageIO
import SwiftMath
import UniformTypeIdentifiers
import XoppCore

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// A formula raster. `pointWidth` / `pointHeight` are the page box: pixel size ÷ `renderScale`.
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

/// SwiftMath display → a 3× PNG. A bad formula returns an error string and does not trap.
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

    public static func render(_ source: String, color ink: Rgba = Rgba(r: 0, g: 0, b: 0)) -> LatexRenderResult {
        if source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .failure("Type a formula")
        }
        let prepared = prepare(source)
        let color = MTColor(
            red: CGFloat(ink.r) / 255,
            green: CGFloat(ink.g) / 255,
            blue: CGFloat(ink.b) / 255,
            alpha: CGFloat(ink.a) / 255
        )
        let math = MTMathImage(
            latex: prepared,
            fontSize: fontSize,
            textColor: color,
            labelMode: .display,
            textAlignment: .left
        )
        let (error, image) = math.asImage()
        if let error {
            return .failure(error.localizedDescription)
        }
        guard let image else { return .failure("Could not render that formula") }
        let points = image.size
        if points.width < 1 || points.height < 1 {
            return .failure("Could not render that formula")
        }
        let pixelsW = max(1, Int((Double(points.width) * renderScale).rounded(.up)))
        let pixelsH = max(1, Int((Double(points.height) * renderScale).rounded(.up)))
        guard let cg = scale(image, width: pixelsW, height: pixelsH), hasInk(cg) else {
            return .failure("Could not render that formula")
        }
        guard let png = pngData(cg), png.count > 8, png[1] == 0x50 else {
            return .failure("Could not encode the formula")
        }
        return .image(LatexRaster(
            png: png,
            pixelWidth: cg.width,
            pixelHeight: cg.height,
            pointWidth: Double(cg.width) / renderScale,
            pointHeight: Double(cg.height) / renderScale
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

    private static func scale(_ image: MTImage, width: Int, height: Int) -> CGImage? {
        guard let source = platformImage(image) else { return nil }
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
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    private static func platformImage(_ image: MTImage) -> CGImage? {
        #if canImport(UIKit)
        return image.cgImage
        #else
        var rect = NSRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        #endif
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

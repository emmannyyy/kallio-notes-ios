import CoreGraphics
import ImageIO
import XCTest
import XoppCore
@testable import XoppLatex

/// TEX-02: the formula is drawn from glyphs at the asked scale, never upsampled.
final class LatexSharpnessTests: XCTestCase {
    private let sample = "\\int_0^1 x^2\\,dx = \\frac{1}{3}"

    func testPixelSizeFollowsScaleAndPointSizeDoesNot() throws {
        let base = try raster(sample, scale: 3)
        for scale in [1.0, 2.0, 4.0, 8.0] {
            let other = try raster(sample, scale: scale)
            XCTAssertEqual(other.pointWidth, base.pointWidth, "scale \(scale)")
            XCTAssertEqual(other.pointHeight, base.pointHeight, "scale \(scale)")
            XCTAssertEqual(Double(other.pixelWidth), base.pointWidth * scale, accuracy: 1, "scale \(scale)")
            XCTAssertEqual(Double(other.pixelHeight), base.pointHeight * scale, accuracy: 1, "scale \(scale)")
        }
    }

    func testDefaultRenderIsTheThreeTimesPng() throws {
        guard case .image(let plain) = LatexRenderer.render(sample) else { return XCTFail("no render") }
        let three = try raster(sample, scale: LatexRenderer.renderScale)
        XCTAssertEqual(plain.pixelWidth, three.pixelWidth)
        XCTAssertEqual(plain.pixelHeight, three.pixelHeight)
        XCTAssertEqual(Double(plain.pixelWidth), plain.pointWidth * 3, accuracy: 0.001)
    }

    /// A 3× render should look like a 9× render averaged down in 3 × 3 blocks. A 2× render stretched to 3×,
    /// which is what the app used to store, should not.
    func testThreeTimesRenderIsSharpAndTheOldUpsampledPathIsNot() throws {
        let three = try raster(sample, scale: 3)
        let width = three.pixelWidth
        let height = three.pixelHeight
        let nine = try raster(sample, scale: 9)
        XCTAssertEqual(nine.pixelWidth, width * 3)
        XCTAssertEqual(nine.pixelHeight, height * 3)
        let fine = try alpha(nine, as: 1, width: nine.pixelWidth, height: nine.pixelHeight)
        let reference = boxDownsample(fine, width: width, height: height, factor: 3)
        let sharp = try alpha(three, as: 1, width: width, height: height)
        let soft = try alpha(try raster(sample, scale: 2), as: 3.0 / 2.0, width: width, height: height)

        let sharpError = meanInkError(sharp, reference)
        let softError = meanInkError(soft, reference)
        print("sharpness: 3x error \(sharpError), upsampled error \(softError), grey \(greyShare(sharp)) vs \(greyShare(soft))")
        XCTAssertLessThan(sharpError, softError * 0.6, "sharp \(sharpError) soft \(softError)")
        // Upsampling smears every edge over more half-transparent pixels.
        XCTAssertGreaterThan(greyShare(soft), greyShare(sharp) * 1.15, "soft \(greyShare(soft)) sharp \(greyShare(sharp))")
    }

    /// Fraction and root bars are drawn by SwiftMath into the "current" context.
    func testFractionAndRootBarsAreDrawn() throws {
        for source in ["\\frac{aaaaaaaa}{b}", "\\sqrt{aaaaaaaa}", "\\overline{aaaaaaaa}"] {
            let image = try raster(source, scale: 4)
            let bytes = try alpha(image, as: 1, width: image.pixelWidth, height: image.pixelHeight)
            var longest = 0
            for y in 0..<image.pixelHeight {
                var run = 0
                for x in 0..<image.pixelWidth {
                    run = bytes[y * image.pixelWidth + x] > 96 ? run + 1 : 0
                    longest = max(longest, run)
                }
            }
            XCTAssertGreaterThan(longest, image.pixelWidth / 2, "\(source) has no bar")
        }
    }

    func testBadSourceStillFailsAtEveryScale() {
        for source in ["\\notacommand{x}", "\\frac{1", "", "   "] {
            for scale in [1.0, 3.0, 8.0] {
                if case .image = LatexRenderer.render(source, color: Rgba(r: 0, g: 0, b: 0), scale: scale) {
                    XCTFail("\(source) rendered at \(scale)")
                }
            }
        }
        for scale in [0.0, -1, .infinity, .nan, 100_000] {
            if case .image = LatexRenderer.render("x", color: Rgba(r: 0, g: 0, b: 0), scale: scale) {
                XCTFail("scale \(scale) rendered")
            }
        }
    }

    func testBackgroundThreadGetsTheSameLayout() {
        let done = expectation(description: "layout off the main thread")
        DispatchQueue.global().async {
            if case .failure(let message) = LatexRenderer.layout("\\sqrt{b^2 - 4ac} + 17") {
                XCTFail(message)
            }
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
    }

    private func raster(_ source: String, scale: Double) throws -> LatexRaster {
        switch LatexRenderer.render(source, color: Rgba(r: 0, g: 0, b: 0), scale: scale) {
        case .failure(let message):
            throw NSError(domain: message, code: 1)
        case .image(let raster):
            return raster
        }
    }

    /// The raster's alpha, resized by `factor` and placed top-left on a `width` × `height` canvas.
    private func alpha(_ raster: LatexRaster, as factor: Double, width: Int, height: Int) throws -> [UInt8] {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(raster.png as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        try bytes.withUnsafeMutableBytes { raw in
            let context = try XCTUnwrap(CGContext(
                data: raw.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.interpolationQuality = .high
            let drawnW = Double(image.width) * factor
            let drawnH = Double(image.height) * factor
            context.draw(image, in: CGRect(x: 0, y: Double(height) - drawnH, width: drawnW, height: drawnH))
        }
        return stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] }
    }

    private func boxDownsample(_ fine: [UInt8], width: Int, height: Int, factor: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                var sum = 0
                for dy in 0..<factor {
                    for dx in 0..<factor {
                        sum += Int(fine[(y * factor + dy) * width * factor + x * factor + dx])
                    }
                }
                out[y * width + x] = UInt8(sum / (factor * factor))
            }
        }
        return out
    }

    private func meanInkError(_ a: [UInt8], _ b: [UInt8]) -> Double {
        var sum = 0
        var n = 0
        for (x, y) in zip(a, b) where x > 0 || y > 0 {
            sum += abs(Int(x) - Int(y))
            n += 1
        }
        return n > 0 ? Double(sum) / Double(n) : 0
    }

    private func greyShare(_ a: [UInt8]) -> Double {
        let ink = a.filter { $0 > 16 }.count
        let grey = a.filter { $0 > 16 && $0 < 240 }.count
        return ink > 0 ? Double(grey) / Double(ink) : 0
    }
}

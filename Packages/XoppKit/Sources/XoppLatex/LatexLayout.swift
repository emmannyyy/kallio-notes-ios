import CoreGraphics
import Foundation
import SwiftMath
import XoppCore

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// A typeset formula that draws as vectors (glyphs and rules) at any scale.
/// `width` / `height` are the SwiftMath box in points, the same box `MTMathImage` used.
public final class LatexLayout: @unchecked Sendable {
    public let width: Double
    public let height: Double

    private let display: MTMathListDisplay
    private let lock = NSLock()

    fileprivate init(display: MTMathListDisplay, width: Double, height: Double) {
        self.display = display
        self.width = width
        self.height = height
    }

    /// Draws into a y-down context: the box's top-left corner is at (0, 0) and one unit is one point.
    /// Scale the context first to pick the size. Safe to call from any thread.
    public func draw(in context: CGContext) {
        lock.lock()
        defer { lock.unlock() }
        context.saveGState()
        // The text matrix is not part of the saved state.
        let textMatrix = context.textMatrix
        context.textMatrix = .identity
        // The display list is y-up with its origin at the bottom-left of the box.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.setShouldAntialias(true)
        context.setShouldSmoothFonts(false)
        context.setAllowsFontSubpixelPositioning(true)
        context.setShouldSubpixelPositionFonts(true)
        context.setAllowsFontSubpixelQuantization(false)
        context.setShouldSubpixelQuantizeFonts(false)
        // SwiftMath draws fraction and root bars with UIBezierPath / NSBezierPath,
        // which go to the "current" context, not the one passed in.
        withCurrentContext(context) {
            display.draw(context)
        }
        context.textMatrix = textMatrix
        context.restoreGState()
    }

    private func withCurrentContext(_ context: CGContext, _ body: () -> Void) {
        #if canImport(UIKit)
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        body()
        #else
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        body()
        #endif
    }
}

public enum LatexLayoutResult {
    case layout(LatexLayout)
    case failure(String)
}

/// Typesets and remembers formulas. SwiftMath only hands out its display list through
/// `MTMathUILabel`, a view, so the typesetting itself happens on the main thread. Drawing does not.
enum LatexTypesetter {
    static let capacity = 64
    /// How long a background render waits for the main thread before it gives up and the caller
    /// falls back to the stored image. A timeout, not a `sync`, so it can never deadlock.
    static let mainThreadWait: TimeInterval = 0.5

    private struct Key: Hashable {
        var source: String
        var r: UInt8
        var g: UInt8
        var b: UInt8
        var a: UInt8
    }

    private final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [Key: LatexLayoutResult] = [:]
        private var order: [Key] = []

        func value(for key: Key) -> LatexLayoutResult? {
            lock.lock()
            defer { lock.unlock() }
            guard let hit = values[key] else { return nil }
            if let index = order.firstIndex(of: key) {
                order.remove(at: index)
                order.append(key)
            }
            return hit
        }

        func store(_ value: LatexLayoutResult, for key: Key) {
            lock.lock()
            defer { lock.unlock() }
            if values[key] == nil { order.append(key) }
            values[key] = value
            while order.count > LatexTypesetter.capacity {
                values.removeValue(forKey: order.removeFirst())
            }
        }
    }

    private final class Pending: @unchecked Sendable {
        var result: LatexLayoutResult?
    }

    private static let cache = Cache()

    /// `prepared` has been through `LatexRenderer.prepare`. Nil only when a background caller
    /// could not reach the main thread in time.
    static func typeset(prepared: String, ink: Rgba) -> LatexLayoutResult? {
        let key = Key(source: prepared, r: ink.r, g: ink.g, b: ink.b, a: ink.a)
        if let hit = cache.value(for: key) { return hit }
        if Thread.isMainThread {
            let result = build(prepared, ink: ink)
            cache.store(result, for: key)
            return result
        }
        let pending = Pending()
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.main.async {
            let result = build(prepared, ink: ink)
            cache.store(result, for: key)
            pending.result = result
            done.signal()
        }
        if done.wait(timeout: .now() + mainThreadWait) == .timedOut { return nil }
        return pending.result
    }

    private static func build(_ latex: String, ink: Rgba) -> LatexLayoutResult {
        var error: NSError?
        let list = MTMathListBuilder.build(fromString: latex, error: &error)
        if let error { return .failure(error.localizedDescription) }
        guard let list else { return .failure("Could not render that formula") }

        let label = MTMathUILabel(frame: .zero)
        label.labelMode = .display
        label.textAlignment = .left
        label.fontSize = LatexRenderer.fontSize
        label.textColor = MTColor(
            red: CGFloat(ink.r) / 255,
            green: CGFloat(ink.g) / 255,
            blue: CGFloat(ink.b) / 255,
            alpha: CGFloat(ink.a) / 255
        )
        label.mathList = list
        // First pass measures; the second places the baseline for a box of exactly that size.
        layOut(label)
        guard let measured = label.displayList else { return .failure("Could not render that formula") }
        let width = measured.width
        let height = measured.ascent + measured.descent
        guard width >= 1, height >= 1, width.isFinite, height.isFinite else {
            return .failure("Could not render that formula")
        }
        label.frame = CGRect(x: 0, y: 0, width: width, height: height)
        layOut(label)
        guard let display = label.displayList else { return .failure("Could not render that formula") }
        return .layout(LatexLayout(display: display, width: Double(width), height: Double(height)))
    }

    private static func layOut(_ label: MTMathUILabel) {
        #if canImport(UIKit)
        label.layoutSubviews()
        #else
        label.layout()
        #endif
    }
}

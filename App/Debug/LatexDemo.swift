#if DEBUG || XW_TEST_HOOKS
import UIKit
import XoppCore
import XoppLatex

/// Screenshots of the formula editor and of formulas on the page, with `simctl` only:
/// `-xwUITest -xwHideDebugChrome -xwLatexDemo <dialog|error|edit|empty|page>`.
/// `-xwLatexZoom 4` zooms the page formulas, `-xwLatexOrient landscape` rotates and
/// `-xwLatexSplit 320` lays the app out as narrow as Split View. Debug builds only.
/// When the screen is ready it writes `Library/Caches/xw-latex-ready.txt`. The argument names
/// differ from `ShotHarness`'s on purpose, so that harness does not start too (its own `latex`
/// surface covers the empty editor on a blank notebook).
enum LatexDemo {
    static let sample = "\\int_0^1 x^2\\,dx = \\frac{1}{3}"

    private static let formulas: [(String, Double, Double, Rgba)] = [
        (sample, 70, 90, Rgba(r: 0, g: 0, b: 0)),
        ("\\frac{a}{b} = \\sqrt{x^2 + 1}", 70, 160, Rgba(r: 0x33, g: 0x33, b: 0xcc)),
        ("\\sum_{n=1}^{\\infty} \\frac{1}{n^2} = \\frac{\\pi^2}{6}", 70, 220, Rgba(r: 0xdc, g: 0x26, b: 0x26)),
    ]

    static var state: String? {
        value("-xwLatexDemo")
    }

    static func document() -> XoppDocument {
        let document = blankLinedDocument()
        let elements: [Element] = formulas.compactMap { source, x, y, colour in
            guard case .image(let raster) = LatexRenderer.render(source, color: colour) else { return nil }
            return createTexImage(
                latex: source, left: x, top: y,
                cssWidth: raster.pointWidth, cssHeight: raster.pointHeight,
                pngWidth: Double(raster.pixelWidth), pngHeight: Double(raster.pixelHeight),
                png: raster.png
            )
        }
        _ = try? insertElements(document, pageIndex: 0, elements: elements)
        return document
    }

    /// `open` shows the editor with a source; `updating` picks Insert or Update.
    static func start(_ canvas: CanvasViewController, open: @escaping (String, Bool) -> Void) {
        guard let state else { return }
        let ready = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("xw-latex-ready.txt")
        try? FileManager.default.removeItem(at: ready)
        after(1.0) {
            rotate(canvas)
            after(1.5) {
                narrow(canvas)
                after(0.8) {
                    show(state, canvas: canvas, open: open)
                    after(2.0) {
                        narrow(canvas)
                        let size = canvas.view.window?.bounds.size ?? .zero
                        let landscape = canvas.view.window?.windowScene?.interfaceOrientation.isLandscape == true
                        let line = "window=\(Int(size.width))x\(Int(size.height))\n"
                            + "orientation=\(landscape ? "landscape" : "portrait")\n"
                        try? line.write(to: ready, atomically: true, encoding: .utf8)
                    }
                }
            }
        }
    }

    private static func show(_ state: String, canvas: CanvasViewController, open: (String, Bool) -> Void) {
        switch state {
        case "dialog":
            open(sample, false)
        case "edit":
            open(sample, true)
        case "empty":
            open("", false)
        case "error":
            open(sample, false)
            // Type a mistake after the good formula, so the dimmed last preview shows too.
            after(0.5) {
                if let source = find(UITextView.self, "latex-source", in: canvas.view) {
                    source.text = sample + " + \\oops{x}"
                    source.delegate?.textViewDidChange?(source)
                }
            }
        default:
            let zoom = CGFloat(value("-xwLatexZoom").flatMap(Double.init) ?? 1)
            let scroll = canvas.scrollView
            scroll.maximumZoomScale = max(scroll.maximumZoomScale, zoom)
            scroll.minimumZoomScale = min(scroll.minimumZoomScale, zoom)
            scroll.setZoomScale(zoom, animated: false)
            scroll.contentSize = scroll.contentView.frame.size
            scroll.updateCentering()
            if let page = scroll.pageViews.first {
                let corner = page.convert(CGPoint(x: 60, y: 80), to: scroll)
                let top = canvas.view.safeAreaInsets.top + 120
                scroll.setContentOffset(
                    scroll.clampedContentOffset(CGPoint(x: corner.x - 16, y: corner.y - top)),
                    animated: false
                )
            }
            canvas.markFrameDirty()
            canvas.sync(.settled)
        }
    }

    private static func rotate(_ canvas: CanvasViewController) {
        guard let scene = canvas.view.window?.windowScene, let name = value("-xwLatexOrient") else { return }
        let landscape = name == "landscape"
        guard scene.interfaceOrientation.isLandscape != landscape else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: landscape ? .landscapeRight : .portrait))
        canvas.view.window?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    }

    /// The window narrowed at the leading edge, as in Split View (not real multitasking).
    private static func narrow(_ canvas: CanvasViewController) {
        guard let window = canvas.view.window, let scene = window.windowScene,
              let width = value("-xwLatexSplit").flatMap(Double.init) else { return }
        window.traitOverrides.horizontalSizeClass = .compact
        window.frame = CGRect(x: 0, y: 0, width: width, height: scene.coordinateSpace.bounds.height)
        window.clipsToBounds = true
        window.layoutIfNeeded()
    }

    private static func find<T: UIView>(_ type: T.Type, _ identifier: String, in view: UIView) -> T? {
        if let match = view as? T, match.accessibilityIdentifier == identifier { return match }
        for child in view.subviews {
            if let match = find(type, identifier, in: child) { return match }
        }
        return nil
    }

    private static func value(_ name: String) -> String? {
        let args = LaunchArgs.current
        guard let index = args.firstIndex(of: name), args.indices.contains(index + 1) else { return nil }
        return args[index + 1]
    }

    private static func after(_ seconds: Double, _ body: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: body)
    }
}
#endif

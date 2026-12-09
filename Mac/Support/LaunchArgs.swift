import AppKit
import QuartzCore

/// The launch arguments a build is checked with: `-kallioSmoke` opens one notebook and prints a
/// line, `-kallioShot` writes a PNG of the window, and `-kallioBench` runs the benchmark. All of
/// it is compiled in Debug and Release; nothing happens unless an argument is present.
enum LaunchArgs {
    static var smokePath: String? { value(after: "-kallioSmoke") }

    /// `-kallioShot <docPath> <out.png>`: open the notebook, write a PNG of its window, quit.
    static var shotDocument: String? { pair(after: "-kallioShot")?.document }
    static var shotOutput: String? { pair(after: "-kallioShot")?.output }

    /// `-kallioSize WxH`: the window's content size for the shot.
    static var shotSize: (width: Double, height: Double)? {
        guard let text = value(after: "-kallioSize") else { return nil }
        let parts = text.lowercased().split(separator: "x")
        guard parts.count == 2,
              let width = Double(parts[0]),
              let height = Double(parts[1]),
              width > 1, height > 1 else { return nil }
        return (width, height)
    }

    /// `-kallioAppearance light|dark`: forces the whole app's appearance for the shot.
    static var shotAppearance: String? { value(after: "-kallioAppearance") }

    /// `-kallioOpenPopover pen`: opens that tool's options popover before the shot.
    static var shotPopover: String? { value(after: "-kallioOpenPopover") }

    /// `-kallioPage 5`: the 1-based page the shot shows, for a notebook that is damaged elsewhere.
    static var shotPage: Int? {
        guard let text = value(after: "-kallioPage"), let page = Int(text), page > 0 else { return nil }
        return page
    }

    /// `-kallioShowPages`: shows the Pages sidebar for the shot (never saved).
    static var shotShowPages: Bool { ProcessInfo.processInfo.arguments.contains("-kallioShowPages") }

    /// `-kallioShowLayers`: opens the Layers panel for the shot.
    static var shotShowLayers: Bool { ProcessInfo.processInfo.arguments.contains("-kallioShowLayers") }

    /// `-kallioSidebarTab pages|contents|bookmarks`: which sidebar tab the shot shows.
    static var shotSidebarTab: PagesSidebarViewController.Tab? {
        guard let text = value(after: "-kallioSidebarTab") else { return nil }
        switch text.lowercased() {
        case "pages": return .pages
        case "contents": return .contents
        case "bookmarks": return .bookmarks
        default: return nil
        }
    }

    /// `-kallioBookmarkPages 1,2`: bookmarks those 1-based pages for the shot only, in memory.
    static var shotBookmarkPages: [Int]? {
        guard let text = value(after: "-kallioBookmarkPages") else { return nil }
        let pages = text
            .split(separator: ",")
            .compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            .map { $0 - 1 }
            .filter { $0 >= 0 }
        return pages.isEmpty ? nil : pages
    }

    /// `-kallioShotSettings <out.png>`: open the Settings window, write a PNG of it, quit.
    static var shotSettings: String? { value(after: "-kallioShotSettings") }

    /// `-kallioBench <out.json>`: run the benchmark (`Bench`) and quit.
    static var benchPath: String? { value(after: "-kallioBench") }

    /// `-kallioBenchScale <n>`: benchmark as if the display had `n` pixels per point.
    static var benchScale: Double? { value(after: "-kallioBenchScale").flatMap(Double.init) }

    /// `-kallioBenchCorpus <corpusDir> <out.json>`: the conformance corpus benchmark (`BenchCorpus`).
    static var benchCorpus: (directory: String, output: String)? {
        guard let pair = pair(after: "-kallioBenchCorpus") else { return nil }
        return (directory: pair.document, output: pair.output)
    }

    /// A test, a shot or a benchmark: no sheet may block the run (the damaged-page notice).
    static var isAutomatedRun: Bool {
        smokePath != nil
            || shotDocument != nil
            || shotSettings != nil
            || benchPath != nil
            || benchCorpus != nil
            || inkDemoPath != nil
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    /// `-kallioInkDemo <out.png>` (Debug): draw three strokes, write the window as a PNG, quit.
    static var inkDemoPath: String? {
        #if DEBUG
        return value(after: "-kallioInkDemo")
        #else
        return nil
        #endif
    }

    static func value(after flag: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: flag), index + 1 < args.count else { return nil }
        return args[index + 1]
    }

    private static func pair(after flag: String) -> (document: String, output: String)? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: flag), index + 2 < args.count else { return nil }
        return (args[index + 1], args[index + 2])
    }

    static func runSmokeIfRequested() {
        guard let path = smokePath else { return }
        let url = URL(fileURLWithPath: path)
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { document, _, error in
            if let error {
                print("KALLIO_SMOKE fail \(error)")
            } else {
                let notebook = document as? NotebookDocument
                let pages = notebook?.model.pages.count ?? 0
                let windows = NSApp.windows.filter(\.isVisible).count
                let title = notebook?.windowControllers.first?.window?.title ?? ""
                print("KALLIO_SMOKE ok pages=\(pages) windows=\(windows) title=\(title)")
            }
            fflush(stdout)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                // An edited PDF import would otherwise ask to save on close and hang the run.
                for document in NSDocumentController.shared.documents {
                    document.updateChangeCount(.changeCleared)
                    document.close()
                }
                NSApp.terminate(nil)
            }
        }
    }

    // MARK: - Shot

    /// Opens one notebook, sizes the window, forces the appearance, optionally opens a tool
    /// popover, then writes the window as a PNG and quits. It always quits, so a stalled run
    /// cannot hold the build queue.
    static func runShotIfRequested() {
        guard let documentPath = shotDocument, let outputPath = shotOutput else { return }
        let url = URL(fileURLWithPath: documentPath)
        let size = shotSize
        let appearance = shotAppearance
        let popover = shotPopover
        NSApp.setActivationPolicy(.regular)
        // A shot is one window: a stray untitled or restored document must not tab in with it.
        NSWindow.allowsAutomaticWindowTabbing = false
        // A run that stalls must not hold the build queue: a shot always quits, one way or another.
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 25) {
            print("KALLIO_SHOT watchdog")
            fflush(stdout)
            exit(1)
        }
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { document, _, error in
            guard error == nil, let document, let window = document.windowControllers.first?.window else {
                print("KALLIO_SHOT fail \(error.map { "\($0)" } ?? "no window")")
                fflush(stdout)
                terminateSoon()
                return
            }
            document.showWindows()
            // A shot is about the editor bar, so it gets the window's full width: the Notes panel
            // is not part of this card.
            (window.windowController as? EditorWindowController)?.notesItem.isCollapsed = true
            // AppKit may add an untitled document of its own; close it, or it shows up as a tab.
            closeOtherDocuments(than: document)
            // A shot must not use (or write back) the user's saved window frame.
            window.setFrameAutosaveName("")
            // After showing, so the size is not restored over: the content is exactly W×H.
            if let size {
                window.setContentSize(NSSize(width: size.width, height: size.height))
            }
            switch appearance {
            case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
            case "light": NSApp.appearance = NSAppearance(named: .aqua)
            default: break
            }
            window.makeKeyAndOrderFront(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                // Layout (and the saved frame) settle only after the window is on screen.
                if let size {
                    window.setContentSize(NSSize(width: size.width, height: size.height))
                    // A window cannot be taller than the display while it is titled, so a
                    // taller shot is taken from a borderless window of exactly the shot size.
                    if (window.contentView?.frame.height ?? 0) < size.height {
                        window.styleMask = [.borderless]
                        window.setContentSize(NSSize(width: size.width, height: size.height))
                        window.setFrameOrigin(NSPoint(x: 0, y: 0))
                        window.layoutIfNeeded()
                        window.contentView?.layoutSubtreeIfNeeded()
                        if let editor = (window.windowController as? EditorWindowController)?.editorViewController {
                            editor.canvasViewController.reloadLayout()
                            editor.canvasViewController.reveal(page: 0)
                        }
                    }
                }
                if let popover,
                   let editor = (window.windowController as? EditorWindowController)?.editorViewController,
                   let tool = EditorTool(rawValue: popover) {
                    editor.openToolPopover(tool)
                }
                if let editor = (window.windowController as? EditorWindowController)?.editorViewController {
                    if shotShowPages {
                        editor.showPagesSidebarForShot()
                    }
                    if let pages = shotBookmarkPages {
                        editor.seedBookmarksForShot(pages)
                    }
                    if let tab = shotSidebarTab {
                        editor.showSidebarTabForShot(tab)
                    }
                    if shotShowLayers {
                        editor.showLayersForShot()
                    }
                }
                if let page = shotPage,
                   let editor = (window.windowController as? EditorWindowController)?.editorViewController {
                    editor.goToPage(page - 1)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    closeOtherDocuments(than: document)
                    let written = capture(window: window, to: URL(fileURLWithPath: outputPath))
                    print("KALLIO_SHOT \(written ? "ok" : "fail") \(outputPath)")
                    fflush(stdout)
                    terminateSoon()
                }
            }
        }
    }

    /// `-kallioShotSettings <out.png>`: opens the Settings window, forces the appearance for the
    /// shot, writes the window as a PNG and quits. Like the notebook shot, it always quits.
    static func runSettingsShotIfRequested() {
        guard let outputPath = shotSettings else { return }
        NSApp.setActivationPolicy(.regular)
        // A run that stalls must not hold the build queue: a shot always quits, one way or another.
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 25) {
            print("KALLIO_SHOT watchdog")
            fflush(stdout)
            exit(1)
        }
        SettingsWindowController.shared.show()
        switch shotAppearance {
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        default: break
        }
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            guard let window = SettingsWindowController.shared.window else {
                print("KALLIO_SHOT fail no window")
                fflush(stdout)
                terminateSoon()
                return
            }
            let written = capture(window: window, to: URL(fileURLWithPath: outputPath))
            print("KALLIO_SHOT \(written ? "ok" : "fail") \(outputPath)")
            fflush(stdout)
            terminateSoon()
        }
    }

    private static func terminateSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            // An edited PDF import would otherwise ask to save on close and hang the run.
            for document in NSDocumentController.shared.documents {
                document.updateChangeCount(.changeCleared)
                document.close()
            }
            NSApp.terminate(nil)
        }
    }

    /// A shot is one document. AppKit can open an untitled document of its own at launch; this
    /// closes it (and any restored window) so it cannot join the shot window as a tab.
    private static func closeOtherDocuments(than document: NSDocument) {
        for other in NSDocumentController.shared.documents where other !== document {
            other.updateChangeCount(.changeCleared)
            other.close()
        }
    }

    /// The window as the screen shows it, title bar included. The window server composites it,
    /// so a popover's vibrancy material is right; drawing the layer tree instead leaves a
    /// material blank. A window that is not on screen (a shot taller than the display) has no
    /// screen image, so its layer tree is drawn.
    static func capture(window: NSWindow, to url: URL) -> Bool {
        // A window on screen is read from the window server. One that is not (a shot taller than
        // the display is ordered out) has no window image, so its layer tree is drawn.
        let image = window.isVisible
            ? (onScreenImage(of: window) ?? layerImage(of: window))
            : layerImage(of: window)
        guard let image else { return false }
        return write(image, scale: window.backingScaleFactor, to: url)
    }

    /// The window's own image, taken from the window server by window number. Capturing the
    /// window (rather than the screen region under it) needs no Screen Recording permission, so
    /// the shot is the same whatever is in front and on whichever display the window opened.
    /// Visible popovers are child windows; they are drawn over it at their own place.
    private static func onScreenImage(of window: NSWindow) -> CGImage? {
        guard window.windowNumber > 0 else { return nil }
        let children = (window.childWindows ?? []).filter(\.isVisible)
        var frame = window.frame
        // A popover hangs outside the window frame; the union holds both.
        for child in children {
            frame = frame.union(child.frame)
        }
        let scale = window.backingScaleFactor
        let width = Int((frame.width * scale).rounded())
        let height = Int((frame.height * scale).rounded())
        guard width > 0, height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        // The desk behind the window, so a piece the window server refuses is not a hole.
        context.setFillColor(CGColor(srgbRed: 0.84, green: 0.85, blue: 0.89, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        var captured = 0
        // (`CGWindowListCreateImage` is deprecated, but ScreenCaptureKit is asynchronous.)
        for piece in [window] + children {
            let id = CGWindowID(piece.windowNumber)
            guard let image = CGWindowListCreateImage(
                .null, .optionIncludingWindow, id, [.boundsIgnoreFraming, .bestResolution]
            ) else { continue }
            context.draw(image, in: CGRect(
                x: (piece.frame.minX - frame.minX) * scale,
                y: (piece.frame.minY - frame.minY) * scale,
                width: piece.frame.width * scale,
                height: piece.frame.height * scale
            ))
            captured += 1
        }
        guard captured > 0 else { return nil }
        return context.makeImage()
    }

    /// `cacheDisplay` misses layer-only content, so the layer tree is rendered instead. The
    /// layers go into their own bitmap and are drawn over the desk: rendering them straight
    /// into the output clears what was painted under them.
    private static func layerImage(of window: NSWindow) -> CGImage? {
        guard let content = window.contentView, let frame = content.superview else { return nil }
        frame.layoutSubtreeIfNeeded()
        frame.displayIfNeeded()
        CATransaction.flush()
        let scale = window.backingScaleFactor
        let width = Int((frame.bounds.width * scale).rounded())
        let height = Int((frame.bounds.height * scale).rounded())
        guard width > 0, height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        func context() -> CGContext? {
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        }
        guard let layers = context(), let output = context() else { return nil }
        layers.scaleBy(x: scale, y: scale)
        frame.layer?.render(in: layers)
        guard let contents = layers.makeImage() else { return nil }
        output.scaleBy(x: scale, y: scale)
        // The desk behind the page: nothing else paints it when the window never displayed.
        let desk = Palette.canvasDesk.usingColorSpace(.sRGB) ?? NSColor.windowBackgroundColor
        output.setFillColor(desk.cgColor)
        output.fill(frame.bounds)
        output.saveGState()
        output.translateBy(x: 0, y: frame.bounds.height)
        output.scaleBy(x: 1, y: -1)
        output.draw(contents, in: frame.bounds)
        output.restoreGState()
        return output.makeImage()
    }

    private static func write(_ image: CGImage, scale: CGFloat, to url: URL) -> Bool {
        let rep = NSBitmapImageRep(cgImage: image)
        // Points, so the PNG carries the right DPI.
        rep.size = NSSize(
            width: CGFloat(image.width) / max(scale, 1),
            height: CGFloat(image.height) / max(scale, 1)
        )
        guard let data = rep.representation(using: .png, properties: [:]) else { return false }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            try data.write(to: url)
            return true
        } catch {
            return false
        }
    }
}

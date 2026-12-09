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

    /// `-kallioShowPages`: shows the Pages sidebar for the shot (never saved).
    static var shotShowPages: Bool { ProcessInfo.processInfo.arguments.contains("-kallioShowPages") }

    /// `-kallioShotSettings <out.png>`: open the Settings window, write a PNG of it, quit.
    static var shotSettings: String? { value(after: "-kallioShotSettings") }

    /// `-kallioBench <out.json>`: run the benchmark (`Bench`) and quit.
    static var benchPath: String? { value(after: "-kallioBench") }

    /// `-kallioBenchScale <n>`: benchmark as if the display had `n` pixels per point.
    static var benchScale: Double? { value(after: "-kallioBenchScale").flatMap(Double.init) }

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
                    // A window cannot be taller than the screen's visible frame while it is on
                    // screen, so a taller shot is taken with the window ordered out: only the
                    // layer tree is drawn from it.
                    let framed = window.frame.height - (window.contentView?.frame.height ?? window.frame.height)
                    if (window.contentView?.frame.height ?? 0) < size.height {
                        window.orderOut(nil)
                        window.setFrame(
                            NSRect(x: 0, y: 0, width: size.width, height: size.height + framed),
                            display: true
                        )
                    }
                }
                if let popover,
                   let editor = (window.windowController as? EditorWindowController)?.editorViewController,
                   let tool = EditorTool(rawValue: popover) {
                    editor.openToolPopover(tool)
                }
                if shotShowPages,
                   let editor = (window.windowController as? EditorWindowController)?.editorViewController {
                    editor.showPagesSidebarForShot()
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
        guard let image = onScreenImage(of: window) ?? layerImage(of: window) else { return false }
        return write(image, scale: window.backingScaleFactor, to: url)
    }

    private static func onScreenImage(of window: NSWindow) -> CGImage? {
        guard window.isVisible else { return nil }
        var frame = window.frame
        // A popover hangs outside the window frame; the union holds both.
        for child in window.childWindows ?? [] where child.isVisible {
            frame = frame.union(child.frame)
        }
        let display = CGDisplayBounds(CGMainDisplayID())
        let onScreen = CGRect(
            x: frame.minX - display.minX,
            y: display.maxY - frame.maxY,
            width: frame.width,
            height: frame.height
        )
        guard display.contains(onScreen) else { return nil }
        // (`CGWindowListCreateImage` is deprecated, but ScreenCaptureKit is asynchronous.)
        return CGWindowListCreateImage(onScreen, .optionOnScreenOnly, kCGNullWindowID, [.bestResolution])
    }

    /// `cacheDisplay` misses layer-only content, so the layer tree is rendered instead.
    private static func layerImage(of window: NSWindow) -> CGImage? {
        guard let content = window.contentView, let frame = content.superview else { return nil }
        frame.layoutSubtreeIfNeeded()
        frame.displayIfNeeded()
        CATransaction.flush()
        let scale = window.backingScaleFactor
        let width = Int((frame.bounds.width * scale).rounded())
        let height = Int((frame.bounds.height * scale).rounded())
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
        context.scaleBy(x: scale, y: scale)
        frame.layer?.render(in: context)
        return context.makeImage()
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

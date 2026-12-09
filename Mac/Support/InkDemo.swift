#if DEBUG
import AppKit
import XoppCore

/// `-kallioInkDemo <out.png>`: a ballpoint stroke, a fountain-pen stroke with changing pressure
/// and a highlighter over a text box, drawn through `InkController.feed`. Writes the window while
/// the highlighter is still down (`<out>-wet.png`) and after it is committed (`<out.png>`), quits.
enum InkDemo {
    static func runIfRequested() {
        guard let path = LaunchArgs.inkDemoPath else { return }
        let output = URL(fileURLWithPath: path)
        let wetOutput = output.deletingPathExtension().path + "-wet.png"
        // A stalled run must not hold the build queue.
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 30) {
            print("KALLIO_INKDEMO watchdog")
            fflush(stdout)
            exit(1)
        }
        let notebook = NotebookDocument(model: blankLinedDocument())
        let controller = EditorWindowController()
        guard let window = controller.window else { exit(1) }
        window.setFrameAutosaveName("")
        window.tabbingMode = .disallowed
        controller.notesItem.isCollapsed = true
        NSDocumentController.shared.addDocument(notebook)
        notebook.addWindowController(controller)
        window.setContentSize(NSSize(width: 1000, height: 700))
        window.level = .floating
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)

        let editor = controller.editorViewController
        let canvas = editor.canvasViewController
        let state = editor.state
        // The demo's pen settings are not the user's: put theirs back before quitting.
        let saved = (type: state.penType, color: state.penColor, width: state.penWidth, highlight: state.highlighterWidth)
        state.penColor = Rgba(r: 0x33, g: 0x33, b: 0xcc)

        func after(_ seconds: Double, _ body: @escaping () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: body)
        }
        /// Feeds `count` samples of `path` (page 0 points); the last is a pen-up when `lift`.
        func draw(_ count: Int, pointer: InkPointer, lift: Bool = true, _ path: (Double) -> (CGPoint, Float)) {
            let frame = canvas.pageFrame(0)
            let start = ProcessInfo.processInfo.systemUptime
            for index in 0..<count {
                let (point, pressure) = path(Double(index) / Double(count - 1))
                let location = canvas.documentView.convert(
                    NSPoint(x: frame.minX + point.x, y: frame.minY + point.y), to: nil
                )
                canvas.ink?.feed(
                    locationInWindow: location,
                    timestamp: start + Double(index) / 240,
                    pointer: pointer,
                    pressure: pressure,
                    phase: index == 0 ? .down : (lift && index == count - 1 ? .up : .move)
                )
            }
        }
        func finish(_ ok: Bool) {
            state.tool = .pen
            state.penType = saved.type
            state.penColor = saved.color
            state.penWidth = saved.width
            state.highlighterWidth = saved.highlight
            print("KALLIO_INKDEMO \(ok ? "ok" : "fail") \(path)")
            fflush(stdout)
            notebook.updateChangeCount(.changeCleared)
            notebook.close()
            exit(ok ? 0 : 1)
        }

        after(1.2) {
            state.penType = .ball
            state.setInkWidth(2.26)
            draw(300, pointer: .mouse) { t in
                (CGPoint(x: 70 + 380 * t + 22 * sin(14 * .pi * t), y: 90 + 22 * cos(14 * .pi * t)), 1)
            }
            state.penType = .fountain
            state.setInkWidth(5)
            draw(300, pointer: .pen) { t in
                (CGPoint(x: 70 + 420 * t, y: 170 + 28 * sin(4 * .pi * t)), Float(0.05 + 0.95 * pow(sin(3 * .pi * t), 2)))
            }
            let box = TextBox(
                kind: .text,
                font: "Sans",
                size: 22,
                color: Rgba(r: 0, g: 0, b: 0),
                matrix: .translation(x: 80, y: 262),
                text: "Highlighter multiplies over text"
            )
            guard let edit = try? insertElements(notebook.model, pageIndex: 0, elements: [.text(box)]) else {
                return finish(false)
            }
            canvas.ink?.push([edit])
            after(0.8) {
                state.tool = .highlighter
                state.setInkWidth(19.84)
                let highlight: (Double) -> (CGPoint, Float) = { t in
                    (CGPoint(x: 74 + 360 * t, y: 276 + 3 * sin(2 * .pi * t)), 1)
                }
                draw(200, pointer: .mouse, lift: false, highlight)
                after(0.6) {
                    let wet = LaunchArgs.capture(window: window, to: URL(fileURLWithPath: wetOutput))
                    let frame = canvas.pageFrame(0)
                    let end = highlight(1).0
                    canvas.ink?.feed(
                        locationInWindow: canvas.documentView.convert(
                            NSPoint(x: frame.minX + end.x, y: frame.minY + end.y), to: nil
                        ),
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        pointer: .mouse,
                        pressure: 0,
                        phase: .up
                    )
                    after(1.2) {
                        let done = LaunchArgs.capture(window: window, to: output)
                        let strokes = editingLayer(notebook.model.pages[0]).layer.elements.compactMap(\.stroke).count
                        print("KALLIO_INKDEMO strokes=\(strokes)")
                        finish(wet && done && strokes == 3)
                    }
                }
            }
        }
    }
}
#endif

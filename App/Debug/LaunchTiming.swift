import Foundation
import QuartzCore
import SwiftUI

/// Time from process start to the first frame of the root view.
/// Cloud prepare waits for that frame. The library list and cover decode start on the next turn.
enum LaunchTiming {
    static let processStart = CACurrentMediaTime()
    private static let lock = NSLock()
    private static var frameSeconds: Double?
    private static var pending: [() -> Void] = []

    static var secondsToFirstFrame: Double? {
        lock.lock()
        defer { lock.unlock() }
        return frameSeconds
    }

    static func noteFirstFrame() {
        lock.lock()
        let first = frameSeconds == nil
        if first {
            frameSeconds = CACurrentMediaTime() - processStart
        }
        let work = pending
        pending.removeAll()
        lock.unlock()
        guard first else { return }
        #if DEBUG || XW_TEST_HOOKS
        print(String(format: "launch-to-first-frame %.3f s", secondsToFirstFrame ?? 0))
        #endif
        for item in work {
            item()
        }
    }

    /// Runs `body` on the main queue once the root view has been asked to draw.
    static func onFirstFrame(_ body: @escaping () -> Void) {
        lock.lock()
        if frameSeconds != nil {
            lock.unlock()
            DispatchQueue.main.async(execute: body)
            return
        }
        pending.append(body)
        lock.unlock()
    }
}

/// Zero-size view. Its window attachment is the first frame of the library (or the canvas).
struct FirstFrameProbe: UIViewRepresentable {
    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {}

    final class ProbeView: UIView {
        private var noted = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, !noted else { return }
            noted = true
            DispatchQueue.main.async {
                LaunchTiming.noteFirstFrame()
            }
        }
    }
}

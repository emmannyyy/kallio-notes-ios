import SwiftUI
import XoppCore
import XoppLatex
import XoppRender
import XoppSync

@main
struct XournalApp: App {
    init() {
        _ = XoppCoreInfo.module
        _ = XoppRenderInfo.module
        _ = XoppLatexInfo.module
        _ = XoppSyncInfo.module
        // A whiteboard is saved at its content size, which needs real text metrics.
        XoppWriter.boardTextMeasure = measureTextBox
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .background(FirstFrameProbe())
        }
    }
}

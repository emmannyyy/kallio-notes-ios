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
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .background(FirstFrameProbe())
        }
    }
}

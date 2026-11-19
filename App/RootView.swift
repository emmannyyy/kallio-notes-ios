import SwiftUI

struct RootView: View {
    var body: some View {
        CanvasHost()
            .ignoresSafeArea()
    }
}

private struct CanvasHost: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> CanvasViewController {
        CanvasViewController()
    }

    func updateUIViewController(_ controller: CanvasViewController, context: Context) {}
}

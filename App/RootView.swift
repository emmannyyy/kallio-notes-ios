import SwiftUI

struct RootView: View {
    @State private var model = AppModel.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            switch model.route {
            case .legacy:
                CanvasHost(session: nil)
                    .ignoresSafeArea()
            case .library:
                LocalLibraryScreen(model: model)
            case .editor(let fromLibrary):
                if let session = model.session {
                    ZStack(alignment: .top) {
                        CanvasHost(session: session)
                            .ignoresSafeArea()
                        if fromLibrary {
                            Button("Library") {
                                model.closeEditor()
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("back-to-library")
                            .padding(.top, 8)
                        }
                    }
                    .id(session.notebookId)
                } else {
                    Color(white: 0.93).ignoresSafeArea()
                }
            }
            if let openingText = model.openingText {
                ZStack {
                    Color.white.opacity(0.92).ignoresSafeArea()
                    Text(openingText)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("opening-progress")
                        .padding()
                }
            }
        }
        .alert(model.alertTitle, isPresented: alertIsPresented) {
            if model.alertKind == .saveFailed {
                Button("Try again") { model.retryFailedSave() }
                    .accessibilityIdentifier("save-try-again")
                Button("Share a copy") { model.shareRecoveryCopy() }
                    .accessibilityIdentifier("save-share-copy")
                Button("Discard changes", role: .destructive) { model.discardFailedEdits() }
                    .accessibilityIdentifier("save-discard")
            } else {
                Button("OK", role: .cancel) {}
            }
        } message: {
            Text(model.alertMessage ?? "")
        }
        .onOpenURL { url in
            model.importExternal(url)
        }
        .onDrop(of: [.fileURL, .pdf], isTargeted: nil) { providers in
            model.receiveDrop(providers)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .inactive || phase == .background {
                model.saveForBackground()
            }
        }
    }

    private var alertIsPresented: Binding<Bool> {
        Binding(
            get: { model.alertMessage != nil },
            set: { if !$0 { model.alertMessage = nil } }
        )
    }
}

private struct CanvasHost: UIViewControllerRepresentable {
    var session: DocumentSession?

    func makeUIViewController(context: Context) -> CanvasViewController {
        CanvasViewController(session: session)
    }

    func updateUIViewController(_ controller: CanvasViewController, context: Context) {}
}

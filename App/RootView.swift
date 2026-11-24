import SwiftUI
import XoppSync

struct RootView: View {
    @State private var model = AppModel.shared
    @State private var access = AccessStore.shared
    @State private var cloud = CloudSession.shared
    @State private var showSettings = false
    @State private var showTips = GestureTips.shouldAutoPresent()
    @State private var tipsAfterSettings = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            switch accessSurface(access.state) {
            case .checking:
                AccessGateView(checking: true, email: "", onSignOut: signOut)
            case .denied:
                AccessGateView(checking: false, email: deniedEmail, onSignOut: signOut)
            case .localLibrary:
                libraryOrEditor
            }
        }
        .onOpenURL { url in
            openIncoming(url)
        }
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
            guard let url = activity.webpageURL else { return }
            openIncoming(url)
        }
        .onDrop(of: [.fileURL, .pdf], isTargeted: nil) { providers in
            model.receiveDrop(providers)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .inactive {
                model.saveLocalForInactive()
            } else if phase == .background {
                model.saveForBackground()
            } else if phase == .active {
                access.noteSceneActive()
            }
        }
        .onAppear {
            model.linkSettled = accessSurface(access.state) != .checking
            model.applyAccount(access.libraryOwnerId)
        }
        .onChange(of: access.libraryOwnerId) { _, owner in
            model.applyAccount(owner)
        }
        .onChange(of: access.state) { _, state in
            model.linkSettled = accessSurface(state) != .checking
            model.openPendingLink()
        }
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-xwDark") ? .dark : nil)
        .sheet(isPresented: $showSettings, onDismiss: {
            if tipsAfterSettings {
                tipsAfterSettings = false
                showTips = true
            }
        }) {
            SettingsSheet(
                email: accountEmail,
                canSignIn: accessShowsSignIn(access.state),
                canSignOut: accessShowsSignOut(access.state),
                onSignIn: {
                    showSettings = false
                    Task { await access.signIn() }
                },
                onSignOut: {
                    showSettings = false
                    signOut()
                },
                onShowTips: {
                    tipsAfterSettings = true
                    showSettings = false
                }
            )
        }
        .sheet(isPresented: $showTips, onDismiss: { GestureTips.markSeen() }) {
            GestureTipsSheet { showTips = false }
        }
    }

    private var libraryOrEditor: some View {
        ZStack {
            switch model.route {
            case .legacy:
                CanvasHost(session: nil)
                    .ignoresSafeArea()
            case .library:
                LibraryScreen(model: model, cloudChrome: cloudChrome) { showSettings = true }
            case .editor(let fromLibrary):
                if let session = model.session {
                    ZStack(alignment: .top) {
                        CanvasHost(session: session)
                            .ignoresSafeArea()
                        HStack {
                            if fromLibrary {
                                Button("Library") {
                                    model.closeEditor()
                                }
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("back-to-library")
                            }
                            Spacer()
                            Button("Settings") { showSettings = true }
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("open-settings")
                            CloudStatusChip(
                                label: cloud.label,
                                title: cloud.title,
                                tappable: cloud.tappable
                            ) {
                                cloud.saveToCloud()
                            }
                        }
                        .padding(.top, 8)
                        .padding(.horizontal, 12)
                    }
                    .id(session.notebookId)
                } else {
                    Color(white: 0.93).ignoresSafeArea()
                }
            }
            if let samePdf = model.pendingSamePdf {
                SamePdfDialog(
                    existingTitle: samePdf.existingTitle,
                    onContinue: { model.continueExistingPdf() },
                    onFreshCopy: { model.startFreshPdfCopy() }
                )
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
        .alert(cloud.noticeIsError ? "Couldn’t save to the cloud" : "Saved on another device", isPresented: cloudNoticeIsPresented) {
            Button("OK", role: .cancel) { cloud.dismissNotice() }
        } message: {
            Text(cloud.notice ?? "")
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
    }

    private var accountEmail: String {
        switch access.state {
        case .member(_, let email, _):
            return email
        case .denied(let email):
            return email
        case .unavailable(let email, _):
            return email
        case .local, .checking:
            return ""
        }
    }

    private var deniedEmail: String {
        if case .denied(let email) = access.state { return email }
        return ""
    }

    private var cloudChrome: LibraryCloudChrome {
        let unavailable: String?
        if case .unavailable(let email, let message) = access.state {
            unavailable = accessUnavailableCopy(email: email) + " " + message
        } else {
            unavailable = nil
        }
        return LibraryCloudChrome(
            showSignIn: accessShowsSignIn(access.state),
            showSignOut: accessShowsSignOut(access.state),
            notice: access.notice,
            unavailable: unavailable,
            onSignIn: { Task { await access.signIn() } },
            onSignOut: signOut,
            onRetry: { Task { await access.retry() } }
        )
    }

    private func openIncoming(_ url: URL) {
        if let id = notebookDeepLink(url) {
            model.noteDeepLink(id)
            model.openPendingLink()
            return
        }
        let scheme = url.scheme?.lowercased()
        if scheme == "xournal" || scheme == "https" || scheme == "http" { return }
        model.importExternal(url)
    }

    private func signOut() {
        Task {
            await model.flushBeforeSignOut()
            await access.signOut()
        }
    }

    private var cloudNoticeIsPresented: Binding<Bool> {
        Binding(
            get: { cloud.notice != nil },
            set: { if !$0 { cloud.dismissNotice() } }
        )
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

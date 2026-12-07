import SwiftUI
import UIKit
import XoppSync

struct RootView: View {
    @State private var model = AppModel.shared
    @State private var access = AccessStore.shared
    @State private var cloud = CloudSession.shared
    @State private var deletion = AccountDeletionController.shared
    /// Set by Settings; the deletion starts once the sheet is gone.
    @State private var deleteAfterSettings: Bool?
    @State private var showSettings = false
    @State private var showBlankSheet = false
    @State private var showTips = GestureTips.shouldAutoPresent()
    @State private var tipsAfterSettings = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            switch accessSurface(access.state) {
            case .checking:
                AccessGateView(checking: true, email: "", onSignOut: signOut, onDeleteAccount: deleteAccount)
            case .denied:
                AccessGateView(checking: false, email: deniedEmail, onSignOut: signOut, onDeleteAccount: deleteAccount)
            case .localLibrary:
                libraryOrEditor
            }
            if deletion.running {
                ZStack {
                    Color.black.opacity(0.35).ignoresSafeArea()
                    ProgressView("Deleting your account…")
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                        .accessibilityIdentifier("account-delete-progress")
                }
            }
        }
        .alert(
            deletion.report?.title ?? "",
            isPresented: Binding(get: { deletion.report != nil }, set: { if !$0 { deletion.report = nil } }),
            presenting: deletion.report
        ) { report in
            if report.canRetry {
                Button("Try again") { Task { await deletion.retry() } }
                    .accessibilityIdentifier("account-delete-retry")
                Button("Cancel", role: .cancel) {}
            } else {
                Button("OK", role: .cancel) {}
            }
        } message: { report in
            Text(report.message)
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
                cloud.checkStale()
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
        .onAppear { AppAppearance.applyToWindows() }
        .onReceive(NotificationCenter.default.publisher(for: AppSettings.didChangeNotification)) { _ in
            AppAppearance.applyToWindows()
        }
        .onReceive(NotificationCenter.default.publisher(for: AppSettings.openNotification)) { _ in
            showSettings = true
        }
        .sheet(isPresented: $showSettings, onDismiss: {
            if let removeLocal = deleteAfterSettings {
                deleteAfterSettings = nil
                deleteAccount(removeLocal)
            }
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
                onDeleteAccount: { removeLocal in
                    deleteAfterSettings = removeLocal
                    showSettings = false
                },
                onShowTips: {
                    tipsAfterSettings = true
                    showSettings = false
                }
            )
        }
        .sheet(isPresented: $showBlankSheet) {
            BlankNotebookSheet(
                onCreate: { style, orientation in
                    showBlankSheet = false
                    model.newBlank(style: style, orientation: orientation)
                },
                onCancel: { showBlankSheet = false }
            )
        }
        .sheet(isPresented: $showTips, onDismiss: { GestureTips.markSeen() }) {
            GestureTipsSheet { showTips = false }
        }
        #if DEBUG
        // Screenshot harness: the two sheets that only this view's state can open.
        .onReceive(NotificationCenter.default.publisher(for: ShotHarness.sheetNotification)) { note in
            if note.object as? String == ShotHarness.Surface.tips.rawValue {
                showTips = true
            } else if note.object as? String == ShotHarness.Surface.blankSheet.rawValue {
                showBlankSheet = true
            }
        }
        #endif
    }

    private var libraryOrEditor: some View {
        ZStack {
            switch model.route {
            case .legacy:
                LegacyCanvasHost()
                    .ignoresSafeArea()
            case .library:
                LibraryScreen(model: model, cloudChrome: cloudChrome) { showSettings = true }
            case .editor(let fromLibrary):
                VStack(spacing: 0) {
                    TabBarView(
                        tabs: model.tabs,
                        activeId: model.activeTabId,
                        onSelectTab: { id in model.selectTab(id, fromLibrary: fromLibrary) },
                        onCloseTab: { id in model.closeTab(id) },
                        onMoveTab: { id, index in model.moveTab(id, to: index) },
                        onAddFromLibrary: { model.closeEditor() },
                        onAddBlank: { showBlankSheet = true },
                        onAddPDF: { model.newFromPDF() }
                    )
                    if model.session != nil, let activeId = model.activeTabId {
                        CanvasTabsHost(
                            model: model,
                            activeTabId: activeId,
                            revision: model.tabRenderRevision
                        )
                        .ignoresSafeArea(.container, edges: [.bottom, .horizontal])
                    } else {
                        Color(uiColor: BarChrome.desk)
                            .ignoresSafeArea(.container, edges: [.bottom, .horizontal])
                    }
                }
            }
            if case .editor = model.route, let stale = cloud.staleNotice, stale.id == model.activeTabId {
                VStack {
                    StaleBanner(
                        title: stale.title,
                        busy: cloud.staleBusy,
                        onKeepMine: { cloud.keepMineAsCopy() },
                        onLoadTheirs: { cloud.loadTheirs() }
                    )
                    .padding(.top, 112)
                    Spacer()
                }
                .transition(.opacity)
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

    private func deleteAccount(_ removeLocal: Bool) {
        Task { await deletion.delete(removeLocal: removeLocal) }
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

private struct LegacyCanvasHost: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> CanvasViewController {
        CanvasViewController(session: nil)
    }

    func updateUIViewController(_ controller: CanvasViewController, context: Context) {}
}

/// Hosts the active tab's `CanvasViewController` while keeping up to 2 recent tabs cached
/// in `AppModel` so switching between loaded tabs is instantaneous and keeps tiles/scroll/undo intact.
private struct CanvasTabsHost: UIViewControllerRepresentable {
    var model: AppModel
    var activeTabId: String
    var revision: Int

    func makeUIViewController(context: Context) -> CanvasTabsHostController {
        let host = CanvasTabsHostController()
        host.display(model.canvasController(for: activeTabId))
        return host
    }

    func updateUIViewController(_ host: CanvasTabsHostController, context: Context) {
        _ = revision
        host.display(model.canvasController(for: activeTabId))
    }
}

private final class CanvasTabsHostController: UIViewController {
    private var current: CanvasViewController?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(white: 0.93, alpha: 1)
    }

    func display(_ next: CanvasViewController?) {
        guard current !== next else { return }
        if let old = current {
            old.willDeactivateTab()
            old.willMove(toParent: nil)
            old.view.removeFromSuperview()
            old.removeFromParent()
        }
        current = next
        guard let next else { return }
        addChild(next)
        next.view.frame = view.bounds
        next.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(next.view)
        next.didMove(toParent: self)
        next.becomeActiveTab()
    }
}

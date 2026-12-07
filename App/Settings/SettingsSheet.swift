import SwiftUI
import XoppCore

/// Pen, appearance, drawing, account, gesture tips, and the version (UI_SPEC §8: every core pref in one place).
struct SettingsSheet: View {
    var email: String
    var canSignIn: Bool
    var canSignOut: Bool
    var onSignIn: () -> Void
    var onSignOut: () -> Void
    var onDeleteAccount: (_ removeLocal: Bool) -> Void
    var onShowTips: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var prefs = AppSettings.load()
    @State private var showDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Pen") {
                    Picker("Pen type", selection: $prefs.penType) {
                        Text("Ball pen").tag(PenType.ball)
                        Text("Fountain pen").tag(PenType.fountain)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("settings-pen-type")
                    .accessibilityValue(prefs.penType == .ball ? "Ball pen" : "Fountain pen")
                    Picker("Stabiliser", selection: $prefs.stabilizer) {
                        ForEach(stabilizerLevels, id: \.id) { choice in
                            Text(choice.label).tag(choice.id)
                        }
                    }
                    .accessibilityIdentifier("settings-stabiliser")
                }
                Section("Appearance") {
                    Picker("Appearance", selection: $prefs.appearance) {
                        ForEach(AppAppearance.allCases) { choice in
                            Text(choice.label).tag(choice)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("settings-appearance")
                }
                Section("Drawing") {
                    Toggle("Finger draws", isOn: $prefs.fingerDraws)
                        .accessibilityIdentifier("settings-finger-draws")
                    Toggle("Squiggle to erase", isOn: $prefs.squiggle)
                        .accessibilityIdentifier("settings-squiggle")
                    Toggle("Hold to snap shapes", isOn: $prefs.holdToSnap)
                        .accessibilityIdentifier("settings-hold-snap")
                    #if DEBUG
                    Toggle("Latency HUD", isOn: $prefs.latencyHUD)
                        .accessibilityIdentifier("settings-latency-hud")
                    #endif
                    Toggle("Hide toolbar", isOn: $prefs.hideToolbar)
                        .accessibilityIdentifier("settings-hide-toolbar")
                }
                Section("Account") {
                    Text(email.isEmpty ? "Not signed in" : email)
                        .accessibilityIdentifier("settings-account")
                    if canSignOut {
                        Button("Sign out", role: .destructive, action: onSignOut)
                            .accessibilityIdentifier("settings-sign-out")
                        Button("Delete account…", role: .destructive) { showDelete = true }
                            .accessibilityIdentifier("account-delete")
                            .id("account-section-end")
                    } else if canSignIn {
                        SignInButtons(
                            googleIdentifier: "settings-sign-in",
                            onGoogle: onSignIn,
                            onAppleFinished: { dismiss() }
                        )
                        .id("account-section-end")
                    }
                }
                Section("Gestures") {
                    Button("Gesture tips", action: onShowTips)
                        .accessibilityIdentifier("settings-gesture-tips")
                }
                Section("About") {
                    HStack(spacing: 12) {
                        Image("BrandMark")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 32, height: 32)
                            .accessibilityHidden(true)
                        Text("Kallio Notes")
                            .font(.headline)
                    }
                    LabeledContent("Version", value: AppSettings.versionLabel)
                        .accessibilityIdentifier("settings-version")
                    Text("Kallio Notes for iPad. The same notebooks open on xournal.studyszn.com.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    NavigationLink("Licences and source code") { AboutLicencesView() }
                        .accessibilityIdentifier("about-licences")
                }
            }
            .navigationTitle("Settings")
            .navigationDestination(isPresented: $showDelete) {
                AccountDeletionView(email: email, onDelete: onDeleteAccount)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("settings-done")
                }
            }
            #if DEBUG
            .modifier(ShowAccountForShots(showDelete: $showDelete))
            #endif
        }
        .accessibilityIdentifier("settings-sheet")
        .onChange(of: prefs.penType) { _, _ in prefs.savePenType() }
        .onChange(of: prefs.stabilizer) { _, _ in prefs.saveStabilizer() }
        .onChange(of: prefs.fingerDraws) { _, _ in prefs.saveFingerDraws() }
        .onChange(of: prefs.latencyHUD) { _, _ in prefs.saveLatency() }
        .onChange(of: prefs.hideToolbar) { _, _ in prefs.saveToolbar() }
        .onChange(of: prefs.squiggle) { _, _ in prefs.saveSquiggle() }
        .onChange(of: prefs.holdToSnap) { _, _ in prefs.saveHoldToSnap() }
        .onChange(of: prefs.appearance) { _, _ in
            prefs.saveAppearance()
            AppAppearance.applyToWindows()
        }
    }
}

#if DEBUG
/// Screenshot harness: bring the Account section into view, or open the next screen.
private struct ShowAccountForShots: ViewModifier {
    @Binding var showDelete: Bool

    func body(content: Content) -> some View {
        ScrollViewReader { scroll in
            content.task {
                guard let surface = ShotHarness.requested, surface.isAccountSettings else { return }
                try? await Task.sleep(nanoseconds: 500_000_000)
                scroll.scrollTo("account-section-end", anchor: .center)
                if surface == .accountDelete || surface == .accountDeleteConfirm { showDelete = true }
            }
        }
    }
}
#endif

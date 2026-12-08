import SwiftUI
import XoppCore

/// The Settings form (UI_SPEC §8): every preference the Mac has, in one place.
/// The same sections and labels as the iPad's `SettingsSheet`.
struct SettingsView: View {
    @Bindable var settings: MacSettings
    @State private var showTips = false

    var body: some View {
        Form {
            Section("Pen") {
                Picker("Pen type", selection: $settings.penType) {
                    Text("Ball pen").tag(PenType.ball)
                    Text("Fountain pen").tag(PenType.fountain)
                }
                Picker("Stabiliser", selection: $settings.stabilizer) {
                    Text("Off").tag(StabilizerLevel.off)
                    Text("Light").tag(StabilizerLevel.light)
                    Text("Strong").tag(StabilizerLevel.strong)
                }
            }

            Section("Appearance") {
                Picker("Appearance", selection: $settings.appearance) {
                    ForEach(AppAppearance.allCases) { choice in
                        Text(choice.label).tag(choice)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("Drawing") {
                Toggle("Squiggle to erase", isOn: $settings.squiggle)
                Toggle("Hold to snap shapes", isOn: $settings.holdToSnap)
                Toggle("Hide toolbar", isOn: $settings.hideToolbar)
            }

            Section("Tips") {
                Button("Mouse, trackpad and keyboard tips…") { showTips = true }
            }

            Section("About") {
                HStack(spacing: 12) {
                    if let icon = NSApp?.applicationIconImage {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 32, height: 32)
                    }
                    Text("Kallio Notes")
                        .font(.headline)
                }
                LabeledContent("Version", value: MacSettings.versionLabel)
                Text("Kallio Notes for Mac. The same notebooks open on the iPad and on xournal.studyszn.com.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .sheet(isPresented: $showTips) {
            TipsView()
        }
    }
}

import SwiftUI

/// SAV-06 (web `StaleBanner`, Round 13a): "Changed on another device". Shown when another
/// device saved the open notebook while this tab had unsaved changes. Nothing is written over
/// the newer version while it is up (the cloud upload waits); the student picks one of two
/// plain choices.
struct StaleBanner: View {
    let title: String
    let busy: Bool
    let onKeepMine: () -> Void
    let onLoadTheirs: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Changed on another device")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color(uiColor: BarChrome.ink))
                .accessibilityAddTraits(.isHeader)
            Text("“\(title)” was saved on another device while you were writing here. Your changes here are not saved yet. Keep yours as a new copy, or load the other device’s version (your changes here are then dropped).")
                .font(.system(size: 14))
                .foregroundStyle(Color(uiColor: BarChrome.muted))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Button("Load theirs", action: onLoadTheirs)
                    .buttonStyle(.bordered)
                    .tint(Color(uiColor: BarChrome.ink))
                    .accessibilityIdentifier("stale-load-theirs")
                Button("Keep mine as a copy", action: onKeepMine)
                    .buttonStyle(.borderedProminent)
                    .tint(Color(uiColor: BarChrome.accent))
                    .accessibilityIdentifier("stale-keep-mine")
            }
            .disabled(busy)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: 560)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(uiColor: BarChrome.pop))
                .shadow(color: Color(uiColor: BarChrome.shadow), radius: 14, y: 6)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color(uiColor: BarChrome.line), lineWidth: 1)
        )
        .padding(.horizontal, 16)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stale-banner")
    }
}

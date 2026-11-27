import SwiftUI
import UIKit
import XoppSync

/// Horizontal strip of open notebook tabs sitting directly above `EditorToolbar`.
/// Hosts the Library button, scrollable tabs with unsaved indicator + close ×,
/// a + button to open or create another notebook, and the cloud + settings controls.
struct TabBarView: View {
    static let height: CGFloat = 44

    var tabs: [TabRecord]
    var activeId: String?
    var showLibraryButton: Bool
    var cloudLabel: String
    var cloudTitle: String
    var cloudTappable: Bool
    var onLibrary: () -> Void
    var onSelectTab: (String) -> Void
    var onCloseTab: (String) -> Void
    var onAddFromLibrary: () -> Void
    var onAddBlank: () -> Void
    var onAddPDF: () -> Void
    var onSaveToCloud: () -> Void
    var onSettings: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let compact = width < 560
            let veryCompact = width < 440

            HStack(spacing: compact ? 4 : 6) {
                if showLibraryButton {
                    Button(action: onLibrary) {
                        HStack(spacing: 4) {
                            Image(systemName: "square.grid.2x2")
                                .font(.system(size: 13, weight: .semibold))
                            if !compact {
                                Text("Library")
                                    .font(.system(size: 13, weight: .semibold))
                                    .lineLimit(1)
                            }
                        }
                        .foregroundStyle(Color(uiColor: BarChrome.ink))
                        .padding(.horizontal, compact ? 8 : 10)
                        .frame(height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(uiColor: BarChrome.chip))
                        )
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel("Library")
                    .accessibilityIdentifier("back-to-library")
                }

                ScrollViewReader { scrollProxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(tabs) { tab in
                                TabItemView(
                                    tab: tab,
                                    isActive: tab.id == activeId,
                                    compact: compact,
                                    onSelect: { onSelectTab(tab.id) },
                                    onClose: { onCloseTab(tab.id) }
                                )
                                .id(tab.id)
                            }
                        }
                        .padding(.vertical, 5)
                    }
                    .accessibilityIdentifier("tab-scroll")
                    .frame(maxWidth: .infinity)
                    .onChange(of: activeId) { _, newId in
                        guard let newId else { return }
                        withAnimation(.easeOut(duration: 0.16)) {
                            scrollProxy.scrollTo(newId, anchor: .center)
                        }
                    }
                    .onChange(of: tabs.count) { _, _ in
                        guard let activeId else { return }
                        // After the new tab is laid out, or it is scrolled to its old place.
                        DispatchQueue.main.async {
                            scrollProxy.scrollTo(activeId, anchor: .trailing)
                        }
                    }
                    .onAppear {
                        // The bar is built when the editor appears (from the Library, an import or a
                        // relaunch): its active tab may already sit past the edge.
                        guard let activeId else { return }
                        DispatchQueue.main.async {
                            scrollProxy.scrollTo(activeId, anchor: .center)
                        }
                    }
                }

                Menu {
                    Button {
                        onAddFromLibrary()
                    } label: {
                        Label("Open from Library", systemImage: "square.grid.2x2")
                    }
                    .accessibilityIdentifier("tab-add-library")

                    Button {
                        onAddBlank()
                    } label: {
                        Label("Blank notebook", systemImage: "doc")
                    }
                    .accessibilityIdentifier("tab-add-blank")

                    Button {
                        onAddPDF()
                    } label: {
                        Label("Notebook from a PDF", systemImage: "doc.richtext")
                    }
                    .accessibilityIdentifier("tab-add-pdf")
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(uiColor: BarChrome.ink))
                        .frame(width: 32, height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(uiColor: BarChrome.chip))
                        )
                }
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("Open another notebook")
                .accessibilityIdentifier("tab-add")

                if !veryCompact {
                    cloudChip(compact: compact)
                        .fixedSize(horizontal: true, vertical: false)
                }

                Button(action: onSettings) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(uiColor: BarChrome.ink))
                        .frame(width: 32, height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(uiColor: BarChrome.chip))
                        )
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("Settings")
                .accessibilityIdentifier("open-settings")
            }
            .padding(.horizontal, compact ? 6 : 10)
            .frame(width: width, height: Self.height, alignment: .center)
            .background(stripBackground.ignoresSafeArea(.container, edges: .top))
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color(uiColor: BarChrome.line))
                    .frame(height: 1)
            }
        }
        .frame(height: Self.height)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tab-bar")
    }

    @ViewBuilder
    private func cloudChip(compact: Bool) -> some View {
        let content = HStack(spacing: 4) {
            Image(systemName: cloudTappable ? "icloud.and.arrow.up" : "icloud")
                .font(.system(size: 12, weight: .semibold))
            if !compact {
                Text(cloudLabel)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
            }
        }
        .foregroundStyle(cloudTappable ? Color(uiColor: BarChrome.accent) : Color(uiColor: BarChrome.muted))
        .padding(.horizontal, compact ? 7 : 9)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(uiColor: BarChrome.chip).opacity(cloudTappable ? 1 : 0.7))
        )

        if cloudTappable {
            Button(action: onSaveToCloud) {
                content
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("cloud-status")
            .accessibilityLabel(cloudTitle)
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("cloud-status")
                .accessibilityLabel(cloudTitle)
        }
    }

    private var stripBackground: Color {
        colorScheme == .dark
            ? Color(red: 0x16 / 255, green: 0x1a / 255, blue: 0x24 / 255)
            : Color(red: 0xeb / 255, green: 0xee / 255, blue: 0xf4 / 255)
    }
}

private struct TabItemView: View {
    var tab: TabRecord
    var isActive: Bool
    var compact: Bool
    var onSelect: () -> Void
    var onClose: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onSelect) {
                HStack(spacing: 5) {
                    if tab.hasUnsavedIndicator {
                        Circle()
                            .fill(Color(uiColor: BarChrome.accent))
                            .frame(width: 6, height: 6)
                            .accessibilityIdentifier("tab-dirty-\(tab.id)")
                    }
                    Text(tab.title)
                        .font(.system(size: 13, weight: isActive ? .semibold : .medium))
                        .foregroundStyle(isActive ? Color(uiColor: BarChrome.ink) : Color(uiColor: BarChrome.muted))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 10)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tab.title)
            .accessibilityValue(isActive ? "selected" : (tab.loaded ? "loaded" : "evicted"))
            .accessibilityIdentifier("tab-\(tab.id)")

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color(uiColor: BarChrome.muted))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, 4)
            .accessibilityLabel("Close \(tab.title)")
            .accessibilityIdentifier("tab-close-\(tab.id)")
        }
        .frame(minWidth: compact ? 92 : 116, maxWidth: compact ? 152 : 196, minHeight: 34, maxHeight: 34)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isActive ? Color(uiColor: BarChrome.bar) : Color(uiColor: BarChrome.bar).opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isActive ? Color(uiColor: BarChrome.line) : Color.clear,
                    lineWidth: 1
                )
        )
    }
}

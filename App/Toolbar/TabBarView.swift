import SwiftUI
import UIKit
import XoppSync

/// Horizontal strip of open notebook tabs sitting directly above `EditorToolbar` (UI_SPEC §6):
/// open tabs only, each with an unsaved dot and ×, then the + button. The Library lives on the
/// toolbar's Documents button, Settings in the File menu, and the cloud chip in the toolbar's right zone.
struct TabBarView: View {
    static let height: CGFloat = 44

    var tabs: [TabRecord]
    var activeId: String?
    var onSelectTab: (String) -> Void
    var onCloseTab: (String) -> Void
    var onAddFromLibrary: () -> Void
    var onAddBlank: () -> Void
    var onAddPDF: () -> Void

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let compact = width < 560

            HStack(spacing: 4) {
                ScrollViewReader { scrollProxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .bottom, spacing: 2) {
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
                            addMenu
                                .padding(.leading, 4)
                                .padding(.bottom, 3)
                        }
                        .frame(height: Self.height, alignment: .bottom)
                    }
                    .accessibilityIdentifier("tab-scroll")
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
            }
            .padding(.horizontal, compact ? 6 : 10)
            .frame(width: width, height: Self.height, alignment: .bottom)
            .background(Color(uiColor: BarChrome.bar).ignoresSafeArea(.container, edges: .top))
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

    private var addMenu: some View {
        Menu {
            Button(action: onAddFromLibrary) {
                Label { Text("Open from Library") } icon: { Image(uiImage: KallioIcon.docs.image(size: 18)) }
            }
            .accessibilityIdentifier("tab-add-library")

            Button(action: onAddBlank) {
                Label { Text("Blank notebook") } icon: { Image(uiImage: KallioIcon.page.image(size: 18)) }
            }
            .accessibilityIdentifier("tab-add-blank")

            Button(action: onAddPDF) {
                Label { Text("Notebook from a PDF") } icon: { Image(uiImage: KallioIcon.pdf.image(size: 18)) }
            }
            .accessibilityIdentifier("tab-add-pdf")
        } label: {
            KallioGlyph(icon: .plus, size: 18)
                .foregroundStyle(Color(uiColor: BarChrome.ink))
                .frame(width: 32, height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(uiColor: BarChrome.chip))
                )
                .frame(width: 44, height: 38)
                .contentShape(Rectangle())
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel("Open another notebook")
        .accessibilityIdentifier("tab-add")
    }
}

/// Top corners rounded 8 pt, bottom square (UI_SPEC §3 tab geometry).
private struct TopRoundedRect: Shape {
    var radius: CGFloat = 8

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addQuadCurve(to: CGPoint(x: rect.minX + radius, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + radius), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

private struct TabItemView: View {
    var tab: TabRecord
    var isActive: Bool
    var compact: Bool
    var onSelect: () -> Void
    var onClose: () -> Void

    var body: some View {
        HStack(spacing: 2) {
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
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.leading, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tab.title)
            .accessibilityValue(isActive ? "selected" : (tab.loaded ? "loaded" : "evicted"))
            .accessibilityIdentifier("tab-\(tab.id)")

            Button(action: onClose) {
                KallioGlyph(icon: .close, size: 14)
                    .foregroundStyle(Color(uiColor: BarChrome.muted))
                    .frame(width: 28, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, 2)
            .accessibilityLabel("Close \(tab.title)")
            .accessibilityIdentifier("tab-close-\(tab.id)")
        }
        .frame(minWidth: compact ? 92 : 116, maxWidth: compact ? 152 : 196, minHeight: 38, maxHeight: 38)
        .background(alignment: .top) {
            ZStack(alignment: .top) {
                TopRoundedRect()
                    .fill(isActive ? Color(uiColor: BarChrome.pop) : Color.clear)
                if isActive {
                    // 2 pt accent bar on the active tab's top edge (UI_SPEC §6).
                    Rectangle()
                        .fill(Color(uiColor: BarChrome.accent))
                        .frame(height: 2)
                }
            }
            .clipShape(TopRoundedRect())
        }
    }
}

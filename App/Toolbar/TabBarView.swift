import KallioEditor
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
    /// TAB-11: hold a tab, then drag it along the strip.
    var onMoveTab: (String, Int) -> Void = { _, _ in }
    var onAddFromLibrary: () -> Void
    var onAddBlank: () -> Void
    var onAddPDF: () -> Void
    @State private var tabFrames: [String: CGRect] = [:]
    /// Each tab's frame in the bar's own space, scrolled position included (TAB-12 middle click).
    @State private var barFrames: [String: CGRect] = [:]
    private static let barSpace = "tab-bar-root"
    @State private var dragging: String?
    @State private var dragOffset: CGFloat = 0

    /// Where a dragged tab lands: past every other tab whose centre its leading edge (dragging
    /// left) or trailing edge (dragging right) has crossed.
    private func dropIndex(for id: String, offset: CGFloat) -> Int? {
        guard let frame = tabFrames[id] else { return nil }
        let centre = offset < 0 ? frame.minX + offset : frame.maxX + offset
        let others = tabs.filter { $0.id != id }
        return others.filter { (tabFrames[$0.id]?.midX ?? .infinity) < centre }.count
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let compact = width < 560
            // iPadOS 26 window controls over this strip (#82): the tabs start after them.
            let controls = LibraryScreen.windowControls(proxy).width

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
                                .background(GeometryReader { geometry in
                                    Color.clear
                                        .preference(
                                            key: TabFramesKey.self,
                                            value: [tab.id: geometry.frame(in: .named("tab-strip"))]
                                        )
                                        .preference(
                                            key: TabBarFramesKey.self,
                                            value: [tab.id: geometry.frame(in: .named(Self.barSpace))]
                                        )
                                })
                                .offset(x: dragging == tab.id ? dragOffset : 0)
                                .zIndex(dragging == tab.id ? 1 : 0)
                                .opacity(dragging == tab.id ? 0.85 : 1)
                                // Simultaneous, so a plain tap still reaches the tab's buttons.
                                .simultaneousGesture(
                                    LongPressGesture(minimumDuration: 0.35)
                                        .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named("tab-strip")))
                                        .onChanged { value in
                                            guard case .second(true, let drag) = value else { return }
                                            dragging = tab.id
                                            dragOffset = drag?.translation.width ?? 0
                                        }
                                        .onEnded { value in
                                            defer {
                                                dragging = nil
                                                dragOffset = 0
                                            }
                                            guard case .second(true, let drag) = value, let drag,
                                                  abs(drag.translation.width) > 8,
                                                  let index = dropIndex(for: tab.id, offset: drag.translation.width) else { return }
                                            onMoveTab(tab.id, index)
                                        }
                                )
                                .id(tab.id)
                            }
                            addMenu
                                .padding(.leading, 4)
                                .padding(.bottom, 3)
                        }
                        .frame(height: Self.height, alignment: .bottom)
                        .coordinateSpace(name: "tab-strip")
                        .onPreferenceChange(TabFramesKey.self) { tabFrames = $0 }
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
            .padding(.leading, controls)
            .frame(width: width, height: Self.height, alignment: .bottom)
            .coordinateSpace(name: Self.barSpace)
            .onPreferenceChange(TabBarFramesKey.self) { barFrames = $0 }
            // TAB-12: a middle click on a tab closes it, by the same path as × (saves, or warns).
            .background(MiddleClickCatcher { point in
                guard let id = barFrames.first(where: { $0.value.contains(point) })?.key else { return }
                onCloseTab(id)
            })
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

/// TAB-12: a middle-button click (iPad with a mouse). Needs `UIApplicationSupportsIndirectInputEvents`
/// (Info.plist), without which iPadOS delivers only the primary button, as a touch.
enum TabMiddleClick {
    static func configure(_ recognizer: UITapGestureRecognizer) {
        recognizer.buttonMaskRequired = .button(3)
        recognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        recognizer.cancelsTouchesInView = false
        #if DEBUG || XW_TEST_HOOKS
        // XCUITest cannot press a middle button: `-xwMiddleClickAsDoubleTap` makes the same recognizer
        // answer a double tap, so a UI test still drives the real recognizer and close path.
        if LaunchArgs.current.contains("-xwMiddleClickAsDoubleTap") {
            recognizer.buttonMaskRequired = .primary
            recognizer.allowedTouchTypes = [
                NSNumber(value: UITouch.TouchType.direct.rawValue),
                NSNumber(value: UITouch.TouchType.indirectPointer.rawValue),
            ]
            recognizer.numberOfTapsRequired = 2
        }
        #endif
    }
}

/// Watches the window for a middle click and reports it in this view's space. The recognizer sits on
/// the window (not a view in the strip), so it never takes a touch from the tabs' own buttons.
private struct MiddleClickCatcher: UIViewRepresentable {
    var onClick: (CGPoint) -> Void

    func makeUIView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.onClick = onClick
        return view
    }

    func updateUIView(_ view: CatcherView, context: Context) {
        view.onClick = onClick
    }

    final class CatcherView: UIView, UIGestureRecognizerDelegate {
        var onClick: ((CGPoint) -> Void)?
        private let recognizer = UITapGestureRecognizer()

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
            TabMiddleClick.configure(recognizer)
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            recognizer.delegate = self
            recognizer.addTarget(self, action: #selector(clicked(_:)))
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            recognizer.view?.removeGestureRecognizer(recognizer)
            newWindow?.addGestureRecognizer(recognizer)
        }

        @objc private func clicked(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended else { return }
            let point = recognizer.location(in: self)
            guard bounds.contains(point) else { return }
            onClick?(point)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            bounds.contains(touch.location(in: self))
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}

private struct TabBarFramesKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

private struct TabFramesKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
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
                    // Drawn 28 pt wide, tappable at 40 × 48.
                    .contentShape(Rectangle().inset(by: -6))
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

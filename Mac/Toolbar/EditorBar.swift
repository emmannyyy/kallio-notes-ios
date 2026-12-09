import AppKit
import KallioEditor
import SwiftUI
import XoppCore

/// The Kallio editor bar (UI_SPEC §5): one 44 pt row of three zones, 32×32 buttons.
/// It is a view only: every action leaves through `send`, `goToPage`, `refocus` or the two
/// menu closures, which `EditorViewController` owns.
struct EditorBar: View {
    @Bindable var state: EditorState
    var viewport: ViewportState
    /// Sends an action selector up the responder chain.
    var send: (Selector) -> Void
    /// 0-based page index.
    var goToPage: (Int) -> Void
    /// Gives the keyboard back to the canvas after the page field is done.
    var refocus: () -> Void
    /// Pops the File / Share menu under the button that owns `NSView`.
    var showFileMenu: (NSView?) -> Void
    var showShareMenu: (NSView?) -> Void

    @Environment(\.colorScheme) private var scheme
    /// When the last popover was dismissed by a click outside, so the second half of that
    /// click does not reopen it (CACurrentMediaTime seconds).
    @State private var lastDismiss: CFTimeInterval = 0
    @State private var moreOpen = false
    @State private var zoomOpen = false
    @State private var zoomHover = false
    @State private var fileAnchor = MenuAnchorBox()
    @State private var shareAnchor = MenuAnchorBox()

    var body: some View {
        GeometryReader { proxy in
            let layout = BarLayout.fit(width: proxy.size.width)
            HStack(spacing: 0) {
                left
                Spacer(minLength: 8)
                centre(layout)
                Spacer(minLength: 8)
                right(layout)
            }
            .padding(.horizontal, 10)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .center)
        }
        .frame(height: 44)
    }

    private var colors: BarColors { BarColors(scheme) }

    // MARK: Left zone

    private var left: some View {
        HStack(spacing: 4) {
            BarButton(help: "Notes (⌥⌘1)", action: { send(#selector(KallioActions.toggleNotesPanel(_:))) }) {
                BarIcon(icon: .documents)
            }
            if !viewport.isWhiteboard {
                BarButton(help: "Pages (⌥⌘2)", action: { send(#selector(KallioActions.togglePagesSidebar(_:))) }) {
                    BarIcon(icon: .pages)
                }
            }
            BarButton(help: "File", action: { showFileMenu(fileAnchor.view) }) {
                BarIcon(icon: .menu)
            }
            .background { MenuAnchor(box: fileAnchor) }
        }
    }

    // MARK: Centre zone

    private func centre(_ layout: BarLayout) -> some View {
        HStack(spacing: 4) {
            tool(.pen, icon: .pen, help: "Pen")
            tool(.highlighter, icon: .highlighter, help: "Highlighter")
            tool(.eraser, icon: .eraser, help: "Eraser")
            tool(.shape, icon: .shapes, help: "Shapes")
            tool(.text, icon: .text, help: "Text")
            tool(.select, icon: .lasso, help: "Select")
            moreButton
            if layout.showFavourites {
                favourites
                    .padding(.leading, 4)
            }
            BarButton(enabled: state.canUndo, help: "Undo (⌘Z)", action: undo) {
                BarIcon(icon: .undo)
            }
            .padding(.leading, layout.showFavourites ? 4 : 0)
            BarButton(enabled: state.canRedo, help: "Redo (⇧⌘Z)", action: redo) {
                BarIcon(icon: .redo)
            }
        }
    }

    @ViewBuilder
    private func tool(_ tool: EditorTool, icon: KallioIcon, help: String) -> some View {
        switch tool {
        case .pen:
            toolButton(tool, icon: icon, help: help) { InkPopover(state: state, tool: .pen) }
        case .highlighter:
            toolButton(tool, icon: icon, help: help) { InkPopover(state: state, tool: .highlighter) }
        case .eraser:
            toolButton(tool, icon: icon, help: help) { EraserPopover(state: state) }
        case .shape:
            toolButton(tool, icon: icon, help: help) { ShapesPopover(state: state) }
        case .select:
            toolButton(tool, icon: icon, help: help) { SelectPopover(state: state) }
        case .text:
            toolButton(tool, icon: icon, help: help) { TextPopover(state: state) }
        case .latex, .laser:
            // The More tools popover owns these; the centre row never shows them.
            BarButton(active: state.tool == tool, help: help, action: { state.tool = tool }) {
                BarIcon(icon: icon)
            }
        }
    }

    private func toolButton<Content: View>(
        _ tool: EditorTool,
        icon: KallioIcon,
        help: String,
        @ViewBuilder popover: @escaping () -> Content
    ) -> some View {
        BarButton(active: state.tool == tool, help: help, action: { click(tool) }) {
            BarIcon(icon: icon)
        }
        .popover(isPresented: popoverBinding(tool), arrowEdge: .bottom) {
            popover()
        }
    }

    private var moreButton: some View {
        BarButton(active: moreActive, help: "More tools", action: { moreOpen = true }) {
            BarIcon(icon: moreIcon)
        }
        .popover(isPresented: $moreOpen, arrowEdge: .bottom) {
            MorePopover(state: state, close: { moreOpen = false })
        }
    }

    private var moreActive: Bool { state.tool == .latex || state.tool == .laser }

    /// When a tool inside More is active, its button takes that tool's icon (UI_SPEC §5.2).
    private var moreIcon: KallioIcon {
        switch state.tool {
        case .latex: return .latex
        case .laser: return .laser
        default: return .moreTools
        }
    }

    // MARK: Favourites

    /// Always laid out when there is room; only an ink tool makes it visible, so the row never shifts.
    private var favourites: some View {
        FavouritesStrip(state: state)
            .opacity(isInk ? 1 : 0)
            .allowsHitTesting(isInk)
    }

    private var isInk: Bool { state.tool == .pen || state.tool == .highlighter }

    // MARK: Right zone

    private func right(_ layout: BarLayout) -> some View {
        HStack(spacing: 4) {
            if viewport.isWhiteboard {
                BarButton(help: "Fit to content", action: { send(#selector(CanvasViewController.zoomFitWidth(_:))) }) {
                    BarIcon(icon: .fitContent)
                }
            } else if layout.showPageChip {
                PageChip(
                    currentPage: viewport.currentPage,
                    pageCount: viewport.pageCount,
                    goToPage: goToPage,
                    refocus: refocus
                )
            }
            zoomButton
            if layout.showFind {
                BarButton(help: "Find (⌘F)", action: { send(#selector(KallioActions.showFind(_:))) }) {
                    BarIcon(icon: .find)
                }
            }
            if layout.showShare {
                BarButton(help: "Share", action: { showShareMenu(shareAnchor.view) }) {
                    BarIcon(icon: .share)
                }
                .background { MenuAnchor(box: shareAnchor) }
            }
        }
    }

    private var zoomButton: some View {
        Button { zoomOpen = true } label: {
            Text("\(viewport.zoomPercent)%")
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(colors.ink)
                .frame(width: 52, height: 32)
                .contentShape(RoundedRectangle(cornerRadius: 8))
                .background(RoundedRectangle(cornerRadius: 8).fill(zoomHover ? colors.buttonHover : .clear))
        }
        .buttonStyle(.plain)
        .onHover { zoomHover = $0 }
        .help("Zoom")
        .popover(isPresented: $zoomOpen, arrowEdge: .bottom) {
            ZoomPopover(viewport: viewport, send: send, close: { zoomOpen = false })
        }
    }

    // MARK: Clicks

    /// First click selects the tool, a click on the active one toggles its popover (UI_SPEC §5.4).
    private func click(_ tool: EditorTool) {
        // A click that closed the popover by landing outside it must not reopen it.
        if state.tool == tool, CACurrentMediaTime() - lastDismiss < 0.2 { return }
        state.click(tool)
    }

    private func undo() {
        refocus()
        send(Selector(("undo:")))
    }

    private func redo() {
        refocus()
        send(Selector(("redo:")))
    }

    private func popoverBinding(_ tool: EditorTool) -> Binding<Bool> {
        Binding(
            get: { state.tool == tool && state.toolPopoverOpen },
            set: { shown in
                guard !shown, state.tool == tool else { return }
                state.toolPopoverOpen = false
                lastDismiss = CACurrentMediaTime()
            }
        )
    }
}

/// The inline favourites: the first three colours, a hairline, then the three sizes.
private struct FavouritesStrip: View {
    @Bindable var state: EditorState

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(state.inkPresets.colors.prefix(3).enumerated()), id: \.offset) { _, color in
                colourButton(color)
            }
            Rectangle()
                .fill(colors.line)
                .frame(width: 1, height: 18)
            ForEach(Array(state.inkPresets.sizes.prefix(3).enumerated()), id: \.offset) { _, size in
                sizeButton(size)
            }
        }
    }

    private var colors: BarColors { BarColors(scheme) }

    private func colourButton(_ color: Rgba) -> some View {
        Button {
            state.setInkColor(color)
        } label: {
            Circle()
                .fill(Color(rgba: color))
                .frame(width: 18, height: 18)
                .overlay {
                    if color.opaque == state.inkColor.opaque {
                        Circle().strokeBorder(colors.ring, lineWidth: 2)
                    } else {
                        Circle().strokeBorder(colors.line, lineWidth: 1)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(colorName(color))
    }

    private func sizeButton(_ size: Double) -> some View {
        let diameter = min(16, 4 + (state.tool == .highlighter ? 0.45 : 2.2) * size)
        return Button {
            state.setInkWidth(size)
        } label: {
            ZStack {
                if abs(size - state.inkWidth) <= 0.001 {
                    Circle().fill(colors.buttonHover).frame(width: 18, height: 18)
                }
                Circle().fill(colors.ink).frame(width: diameter, height: diameter)
            }
            .frame(width: 18, height: 18)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(String(format: "%.2f", size))
    }
}

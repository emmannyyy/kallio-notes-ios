import UIKit
import XoppCore

enum PageCommand {
    case insertBefore
    case insertAfter
    case duplicate
    case delete
    case moveUp
    case moveDown
    case layers
    case sidebar
    case addPage
    case paper
    case bookmark
    case appendPdf
}

/// File actions plus the pen menu the existing tests open from `tool-options`.
enum FileMenu {
    static var pageHandler: ((PageCommand) -> Void)?
    static var canDeletePage: () -> Bool = { false }
    static var canMoveUp: () -> Bool = { false }
    static var canMoveDown: () -> Bool = { false }
    static var isWhiteboard: () -> Bool = { false }
    static var canChangePaper: () -> Bool = { false }
    static var isCurrentBookmarked: () -> Bool = { false }
    static var onInsertPhotos: (() -> Void)?
    static var onInsertFiles: (() -> Void)?
    static var onPasteImage: (() -> Void)?
    static var onShortcuts: (() -> Void)?
    static var onFind: (() -> Void)?
    struct State {
        var penType: PenType
        var stabilizer: StabilizerLevel
        var fingerDraws: Bool
        var showLatency: Bool
    }

    /// Quick Appearance switch, mirrored from Settings (UI_SPEC §8).
    private static func appearanceMenu() -> UIMenu {
        let current = AppSettings.load().appearance
        let items = AppAppearance.allCases.map { choice in
            UIAction(title: choice.label, state: choice == current ? .on : .off) { _ in
                var settings = AppSettings.load()
                settings.appearance = choice
                settings.saveAppearance()
            }
        }
        return UIMenu(title: "Appearance", children: items)
    }

    static func menu(
        _ state: State,
        onPenType: @escaping (PenType) -> Void,
        onStabilizer: @escaping (StabilizerLevel) -> Void,
        onFingerDraws: @escaping (Bool) -> Void,
        onLatency: @escaping (Bool) -> Void,
        onLibrary: @escaping () -> Void,
        onHide: @escaping () -> Void
    ) -> UIMenu {
        // Share as PDF / Print / Save a copy live on the toolbar Share button only (UI_SPEC §8).
        let files = UIMenu(title: "", options: .displayInline, children: [
            UIAction(title: "Documents", handler: { _ in onLibrary() }),
            UIAction(title: "Hide toolbar", handler: { _ in onHide() }),
            UIAction(title: "Photos", handler: { _ in onInsertPhotos?() }),
            UIAction(title: "Files", handler: { _ in onInsertFiles?() }),
            UIAction(title: "Paste image", handler: { _ in onPasteImage?() }),
        ])
        let ball = UIAction(title: "Ball pen", state: state.penType == .ball ? .on : .off) { _ in
            onPenType(.ball)
        }
        let fountain = UIAction(title: "Fountain pen", state: state.penType == .fountain ? .on : .off) { _ in
            onPenType(.fountain)
        }
        let off = UIAction(title: "Stabiliser off", state: state.stabilizer == .off ? .on : .off) { _ in
            onStabilizer(.off)
        }
        let light = UIAction(title: "Stabiliser light", state: state.stabilizer == .light ? .on : .off) { _ in
            onStabilizer(.light)
        }
        let strong = UIAction(title: "Stabiliser strong", state: state.stabilizer == .strong ? .on : .off) { _ in
            onStabilizer(.strong)
        }
        let finger = UIAction(title: "Finger draws", state: state.fingerDraws ? .on : .off) { _ in
            onFingerDraws(!state.fingerDraws)
        }
        var penItems: [UIAction] = [ball, fountain, off, light, strong, finger]
        #if DEBUG
        let latency = UIAction(title: "Latency HUD", state: state.showLatency ? .on : .off) { _ in
            onLatency(!state.showLatency)
        }
        penItems.append(latency)
        #endif
        var children: [UIMenuElement] = [files]
        if !isWhiteboard() {
            children.append(pagesMenu())
        }
        children.append(UIAction(title: "Layers", handler: { _ in pageHandler?(.layers) }))
        children.append(UIMenu(title: "Pen", options: .displayInline, children: penItems))
        children.append(appearanceMenu())
        children.append(UIAction(title: "Find…", handler: { _ in onFind?() }))
        children.append(UIAction(title: "Keyboard shortcuts", handler: { _ in onShortcuts?() }))
        children.append(UIAction(title: "Settings", handler: { _ in
            NotificationCenter.default.post(name: AppSettings.openNotification, object: nil)
        }))
        return UIMenu(title: "File", children: children)
    }

    /// Rebuilt each time the menu opens, so Delete and Move follow the current page.
    private static func pagesMenu() -> UIMenu {
        UIMenu(title: "Pages", options: .displayInline, children: [
            UIDeferredMenuElement.uncached { completion in
                completion([
                    pageAction(isCurrentBookmarked() ? "Remove bookmark" : "Bookmark this page", .bookmark),
                    pageAction("Insert page before", .insertBefore),
                    pageAction("Insert page after", .insertAfter),
                    pageAction("Duplicate page", .duplicate),
                    pageAction("Page paper…", .paper, enabled: canChangePaper()),
                    pageAction("Delete page…", .delete, enabled: canDeletePage()),
                    pageAction("Move page up", .moveUp, enabled: canMoveUp()),
                    pageAction("Move page down", .moveDown, enabled: canMoveDown()),
                    pageAction("Add page…", .addPage),
                    pageAction("Append PDF pages…", .appendPdf),
                    pageAction("Page thumbnails", .sidebar),
                ])
            },
        ])
    }

    private static func pageAction(_ title: String, _ command: PageCommand, enabled: Bool = true) -> UIAction {
        UIAction(title: title, attributes: enabled ? [] : .disabled) { _ in
            pageHandler?(command)
        }
    }
}

import UIKit
import XoppCore

/// A floating Pencil palette: its 28–36 pt buttons take touches 44 pt wide.
private final class PaletteView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        snappingToControl(point, hit: super.hitTest(point, with: event))
    }
}

/// Pencil double-tap follows `UIPencilInteraction.preferredTapAction`.
/// A Pencil Pro squeeze shows the tool palette, unless the system action is ignore.
final class PencilInteractionController: NSObject, UIPencilInteractionDelegate {
    var onSwitchEraser: (() -> Void)?
    var onSwitchPrevious: (() -> Void)?
    var onColor: ((Rgba) -> Void)?
    /// The ink colour now, where the custom picker starts.
    var currentColor: (() -> Rgba)?
    var onTool: ((CanvasTool) -> Void)?
    var onSizeSlot: ((Int) -> Void)?
    var allowsActions: (() -> Bool)?

    private weak var host: UIView?
    private var colorPalette: UIView?
    private var inkPalette: UIView?
    private var toolPalette: UIView?

    func attach(to view: UIView) {
        host = view
        let interaction = UIPencilInteraction()
        interaction.delegate = self
        view.addInteraction(interaction)
    }

    func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        perform(UIPencilInteraction.preferredTapAction)
    }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        perform(UIPencilInteraction.preferredTapAction)
    }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        guard squeeze.phase == .ended else { return }
        guard UIPencilInteraction.preferredSqueezeAction != .ignore else { return }
        guard allowsActions?() ?? true else { return }
        toggleToolPalette()
    }

    private func perform(_ action: UIPencilPreferredAction) {
        guard allowsActions?() ?? true else { return }
        switch action {
        case .ignore:
            break
        case .switchEraser:
            onSwitchEraser?()
        case .switchPrevious:
            onSwitchPrevious?()
        case .showColorPalette:
            toggleColorPalette()
        case .showInkAttributes:
            toggleInkPalette()
        default:
            if #available(iOS 17.5, *), action == .showContextualPalette {
                toggleToolPalette()
            }
        }
    }

    private func toggleColorPalette() {
        hide(inkPalette)
        hide(toolPalette)
        colorPalette = toggle(colorPalette, identifier: "color-palette") { palette in
            let colors: [(String, Rgba)] = [
                ("color-blue", Rgba(r: 0x33, g: 0x33, b: 0xcc)),
                ("color-black", Rgba(r: 0, g: 0, b: 0)),
                ("color-red", Rgba(r: 255, g: 0, b: 0)),
                ("color-yellow", Rgba(r: 255, g: 255, b: 0)),
            ]
            for (index, item) in colors.enumerated() {
                let button = UIButton(type: .system)
                button.accessibilityIdentifier = "palette-\(item.0)"
                button.backgroundColor = UIColor(
                    red: CGFloat(item.1.r) / 255,
                    green: CGFloat(item.1.g) / 255,
                    blue: CGFloat(item.1.b) / 255,
                    alpha: 1
                )
                button.layer.cornerRadius = 8
                button.tag = index
                button.frame = CGRect(x: 12 + index * 48, y: 12, width: 36, height: 36)
                button.addAction(UIAction { [weak self] _ in
                    self?.onColor?(item.1)
                    self?.hide(self?.colorPalette)
                }, for: .touchUpInside)
                palette.addSubview(button)
            }
            addCustomColors(to: palette, after: colors.count)
        }
    }

    /// "Custom colour" after the quick colours, and the recent custom colours in a row below.
    private func addCustomColors(to palette: UIView, after count: Int) {
        let custom = CustomColorSwatch()
        custom.frame = CGRect(x: 12 + count * 48, y: 12, width: 36, height: 36)
        custom.addAction(UIAction { [weak self] _ in
            guard let self, let host = self.host else { return }
            self.hide(self.colorPalette)
            ColorPickerController.present(
                from: host,
                color: self.currentColor?() ?? black,
                onDone: { [weak self] color in self?.onColor?(color) }
            )
        }, for: .touchUpInside)
        palette.addSubview(custom)
        let recent = RecentColors.all
        for (index, color) in recent.enumerated() {
            let button = BarChrome.swatch(color, diameter: 28)
            button.frame = CGRect(x: 12 + index * 32, y: 56, width: 28, height: 28)
            button.accessibilityLabel = "Recent colour \(colorToHex(color))"
            button.accessibilityIdentifier = "color-recent-\(index)"
            button.addAction(UIAction { [weak self] _ in
                RecentColors.note(color)
                self?.onColor?(color)
                self?.hide(self?.colorPalette)
            }, for: .touchUpInside)
            palette.addSubview(button)
        }
        if !recent.isEmpty { palette.frame.size.height = 96 }
    }

    private func toggleInkPalette() {
        hide(colorPalette)
        hide(toolPalette)
        inkPalette = toggle(inkPalette, identifier: "ink-palette") { palette in
            let titles = ["Fine", "Med", "Thick"]
            for (index, title) in titles.enumerated() {
                let button = UIButton(type: .system)
                button.setTitle(title, for: .normal)
                button.accessibilityIdentifier = "ink-size-\(index)"
                button.frame = CGRect(x: 12 + index * 78, y: 12, width: 70, height: 36)
                button.addAction(UIAction { [weak self] _ in
                    self?.onSizeSlot?(index)
                    self?.hide(self?.inkPalette)
                }, for: .touchUpInside)
                palette.addSubview(button)
            }
        }
    }

    private func toggleToolPalette() {
        hide(colorPalette)
        hide(inkPalette)
        toolPalette = toggle(toolPalette, identifier: "tool-palette") { palette in
            let tools: [(String, CanvasTool)] = [("Pen", .pen), ("Highlighter", .highlighter), ("Eraser", .eraser)]
            for (index, item) in tools.enumerated() {
                let button = UIButton(type: .system)
                button.setTitle(item.0, for: .normal)
                button.accessibilityIdentifier = "palette-tool-\(item.1.rawValue)"
                button.frame = CGRect(x: 12 + index * 88, y: 12, width: 80, height: 36)
                button.addAction(UIAction { [weak self] _ in
                    self?.onTool?(item.1)
                    self?.hide(self?.toolPalette)
                }, for: .touchUpInside)
                palette.addSubview(button)
            }
        }
    }

    private func toggle(_ existing: UIView?, identifier: String, build: (UIView) -> Void) -> UIView? {
        if let existing {
            existing.removeFromSuperview()
            return nil
        }
        guard let host else { return nil }
        let palette = PaletteView(frame: CGRect(x: 24, y: host.safeAreaInsets.top + 56, width: 280, height: 60))
        palette.accessibilityIdentifier = identifier
        palette.backgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(0.96)
        palette.layer.cornerRadius = 12
        build(palette)
        host.addSubview(palette)
        return palette
    }

    private func hide(_ view: UIView?) {
        view?.removeFromSuperview()
        if view === colorPalette { colorPalette = nil }
        if view === inkPalette { inkPalette = nil }
        if view === toolPalette { toolPalette = nil }
    }

    #if DEBUG
    /// UI-test hook: invokes the real double-tap dispatch with an explicit action (`GES-08`).
    func debugTriggerTap(_ action: UIPencilPreferredAction) {
        perform(action)
    }

    /// UI-test hook: invokes the real Pencil Pro squeeze path (`GES-09`).
    func debugTriggerSqueeze(ignore: Bool = false) {
        guard !ignore else { return }
        guard allowsActions?() ?? true else { return }
        toggleToolPalette()
    }
    #endif
}

import Foundation
import Observation
import XoppCore

/// The editor's tools: the same set and raw values as the iPad's `CanvasTool`.
/// The ruler is not a tool: it is an on/off overlay (`EditorState.rulerOn`).
enum EditorTool: String, CaseIterable {
    case pen
    case highlighter
    case eraser
    case shape
    case text
    case select
    case latex
    case laser

    /// The six primary tools in toolbar order (UI_SPEC §5). The rest live under More tools.
    static let primary: [EditorTool] = [.pen, .highlighter, .eraser, .shape, .text, .select]
}

/// One window's tool state, shared by the editor bar, the canvas input and the menus.
/// Ink settings persist in the same UserDefaults keys as the iPad app (XoppCore `pref*` / `PrefKeys`).
@Observable
final class EditorState {
    var tool: EditorTool = .pen {
        didSet {
            guard tool != oldValue else { return }
            toolPopoverOpen = false
            for handler in toolChangeHandlers { handler(tool) }
        }
    }
    /// The options popover of the active tool (second click on the active tool toggles it).
    var toolPopoverOpen = false

    var penColor: Rgba { didSet { save() } }
    var penWidth: Double { didSet { save() } }
    var penStyle: LineStyle { didSet { save() } }
    var penType: PenType { didSet { save() } }
    var penPresets: ToolPresets { didSet { save() } }

    var highlighterColor: Rgba { didSet { save() } }
    var highlighterWidth: Double { didSet { save() } }
    var highlighterStyle: LineStyle { didSet { save() } }
    var highlighterPresets: ToolPresets { didSet { save() } }

    var eraserMode: EraserMode { didSet { save() } }
    var eraserHighlighterOnly = false
    var stabilizer: StabilizerLevel { didSet { save() } }

    /// Text tool preferences (card 013): the face, size and colour the next box uses, and the
    /// ones a reopened box restores.
    var textFont: String {
        didSet {
            guard textFont != oldValue else { return }
            save()
            if !loading { onTextStyleChange?() }
        }
    }
    var textSize: Double {
        didSet {
            guard textSize != oldValue else { return }
            save()
            if !loading { onTextStyleChange?() }
        }
    }
    var textColor: Rgba {
        didSet {
            guard textColor != oldValue else { return }
            save()
            if !loading { onTextStyleChange?() }
        }
    }

    var shapeKind: ShapeKind = .line
    /// Select: lasso (true, the default) or rectangle.
    var selectLasso = true
    /// Select: resizing keeps each stroke's width instead of scaling it.
    var selectKeepWidth = false
    var rulerOn = false

    /// Select popover restyle actions, wired by `CanvasViewController.attachInput`.
    @ObservationIgnored var onRestyleSelectionColor: ((Rgba) -> Void)?
    @ObservationIgnored var onRestyleSelectionWidth: ((Double) -> Void)?

    /// Whether the document can step back or forward. The canvas sets these once it records edits.
    var canUndo = false
    var canRedo = false
    /// The editor bar is hidden and the canvas has its 44 pt (`prefToolbarHidden`).
    var barHidden: Bool {
        didSet { save() }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var loading = true
    /// Settings changed from the Settings window (or its keyboard shortcuts).
    @ObservationIgnored private var settingsObserver: NSObjectProtocol?
    /// Synchronous tool hooks (card 013 K5): the canvas commits an open text box when the tool
    /// leaves Text, without waiting for an observation tick.
    @ObservationIgnored private var toolChangeHandlers: [(EditorTool) -> Void] = []
    /// Fired when the text face, size or colour changes, so an open box restyles in place.
    @ObservationIgnored var onTextStyleChange: (() -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func string(_ key: String) -> String { defaults.string(forKey: key) ?? "" }
        penColor = storedColor(string(prefPenColor), fallback: Rgba(r: 0x33, g: 0x33, b: 0xcc))
        penWidth = storedWidth(string(prefPenWidth), fallback: 0.85)
        penStyle = storedLineStyle(string(prefPenLineStyle))
        penType = storedPenType(defaults.string(forKey: PrefKeys.penType))
        penPresets = storedPresets(string(prefPenPresets), fallback: defaultPenPresets, range: penWidthRange)
        highlighterColor = storedColor(string(prefHighlighterColor), fallback: Rgba(r: 255, g: 255, b: 0))
        highlighterWidth = storedWidth(string(prefHighlighterWidth), fallback: 8.5)
        highlighterStyle = storedLineStyle(string(prefHighlighterLineStyle))
        highlighterPresets = storedPresets(string(prefHighlighterPresets), fallback: defaultHighlighterPresets, range: highlighterWidthRange)
        eraserMode = storedEraserMode(string(PrefKeys.eraserMode)) == "standard" ? .standard : .stroke
        stabilizer = storedStabilizer(string(PrefKeys.stabilizer))
        let storedFont = string(Self.textFontKey)
        textFont = storedFont.isEmpty ? TextFonts.default : storedFont
        let storedSize = Double(string(Self.textSizeKey)) ?? TextFonts.defaultSize
        textSize = min(max(storedSize, 8), 72)
        textColor = storedColor(string(Self.textColorKey), fallback: black)
        barHidden = string(prefToolbarHidden) == "1"
        loading = false
        settingsObserver = NotificationCenter.default.addObserver(
            forName: MacSettings.didChange,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.reloadSettings()
        }
    }

    deinit {
        if let settingsObserver {
            NotificationCenter.default.removeObserver(settingsObserver)
        }
    }

    /// Reads the three settings the Settings window owns from this window's defaults, without
    /// writing them back (which would post another change).
    private func reloadSettings() {
        loading = true
        defer { loading = false }
        penType = storedPenType(defaults.string(forKey: PrefKeys.penType))
        stabilizer = storedStabilizer(defaults.string(forKey: PrefKeys.stabilizer) ?? "")
        barHidden = defaults.string(forKey: prefToolbarHidden) == "1"
    }

    /// The colour, width and dashes the next stroke uses, for the pen or the highlighter.
    var inkColor: Rgba { tool == .highlighter ? highlighterColor : penColor }
    var inkWidth: Double { tool == .highlighter ? highlighterWidth : penWidth }
    var inkStyle: LineStyle { tool == .highlighter ? highlighterStyle : penStyle }
    var inkPresets: ToolPresets { tool == .highlighter ? highlighterPresets : penPresets }

    /// Sets the colour of the pen or highlighter, whichever `tool` is (pen when neither).
    func setInkColor(_ color: Rgba) {
        // Ink is always opaque, so a colour well value with alpha cannot make a see-through stroke.
        let ink = opaque(color)
        if tool == .highlighter { highlighterColor = ink } else { penColor = ink }
    }

    /// Sets the width of the pen or highlighter, clamped to its range.
    func setInkWidth(_ width: Double) {
        if tool == .highlighter {
            highlighterWidth = min(max(width, highlighterWidthRange.min), highlighterWidthRange.max)
        } else {
            penWidth = min(max(width, penWidthRange.min), penWidthRange.max)
        }
    }

    /// Sets the line style of the pen or highlighter, whichever `tool` is.
    func setInkStyle(_ style: LineStyle) {
        if tool == .highlighter { highlighterStyle = style } else { penStyle = style }
    }

    /// Replaces one favourites colour of the active tool ("Set to current" in its popover).
    func setInkPresetColor(at index: Int, _ color: Rgba) {
        let ink = opaque(color)
        if tool == .highlighter {
            guard highlighterPresets.colors.indices.contains(index) else { return }
            var presets = highlighterPresets
            presets.colors[index] = ink
            highlighterPresets = presets
        } else {
            guard penPresets.colors.indices.contains(index) else { return }
            var presets = penPresets
            presets.colors[index] = ink
            penPresets = presets
        }
    }

    /// Replaces one favourites size of the active tool, clamped to that tool's range.
    func setInkPresetSize(at index: Int, _ size: Double) {
        if tool == .highlighter {
            guard highlighterPresets.sizes.indices.contains(index) else { return }
            var presets = highlighterPresets
            presets.sizes[index] = min(max(size, highlighterWidthRange.min), highlighterWidthRange.max)
            highlighterPresets = presets
        } else {
            guard penPresets.sizes.indices.contains(index) else { return }
            var presets = penPresets
            presets.sizes[index] = min(max(size, penWidthRange.min), penWidthRange.max)
            penPresets = presets
        }
    }

    /// First click on another tool selects it; a click on the active tool toggles its popover (UI_SPEC §5.4).
    func click(_ clicked: EditorTool) {
        if clicked == tool {
            toolPopoverOpen.toggle()
        } else {
            tool = clicked
        }
    }

    // MARK: Text

    /// A synchronous hook fired after `tool` changes (card 013 K5).
    func onToolChange(_ handler: @escaping (EditorTool) -> Void) {
        toolChangeHandlers.append(handler)
    }

    /// Text is always opaque, as the web writes it.
    func setTextColor(_ color: Rgba) {
        textColor = opaque(color)
    }

    /// The text size in points, clamped to the range the popover offers.
    func setTextSize(_ size: Double) {
        textSize = min(max(size, 8), 72)
    }

    private static let textFontKey = "kallio.mac.textFont"
    private static let textSizeKey = "kallio.mac.textSize"
    private static let textColorKey = "kallio.mac.textColor"

    private func save() {
        guard !loading else { return }
        let prefs = UserDefaultsStore(defaults: defaults)
        writePref(prefs, prefPenColor, colorToHex(penColor))
        writePref(prefs, prefPenWidth, String(penWidth))
        writePref(prefs, prefPenLineStyle, penStyle.rawValue)
        writePref(prefs, PrefKeys.penType, penType.rawValue)
        writePref(prefs, prefPenPresets, presetsToPref(penPresets))
        writePref(prefs, prefHighlighterColor, colorToHex(highlighterColor))
        writePref(prefs, prefHighlighterWidth, String(highlighterWidth))
        writePref(prefs, prefHighlighterLineStyle, highlighterStyle.rawValue)
        writePref(prefs, prefHighlighterPresets, presetsToPref(highlighterPresets))
        writePref(prefs, PrefKeys.eraserMode, eraserMode.rawValue)
        writePref(prefs, PrefKeys.stabilizer, stabilizer.rawValue)
        writePref(prefs, prefToolbarHidden, barHidden ? "1" : "0")
        writePref(prefs, Self.textFontKey, textFont)
        writePref(prefs, Self.textSizeKey, String(textSize))
        writePref(prefs, Self.textColorKey, colorToHex(textColor))
    }
}

/// `PrefReading` over a chosen `UserDefaults` (tests pass a suite).
private struct UserDefaultsStore: PrefReading {
    let defaults: UserDefaults
    func read(_ key: String) throws -> String? { defaults.string(forKey: key) }
    func write(_ key: String, _ value: String) throws { defaults.set(value, forKey: key) }
}

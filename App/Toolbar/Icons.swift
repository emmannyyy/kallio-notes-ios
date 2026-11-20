import UIKit
import XoppCore

/// Close stand-ins for the web toolbar SVGs (`ui/icons.tsx`), drawn at 22 pt.
enum ToolbarIcon {
    static func image(_ name: String) -> UIImage? {
        let config = UIImage.SymbolConfiguration(pointSize: 20, weight: .regular)
        return UIImage(systemName: name, withConfiguration: config)
    }

    static let documents = image("square.grid.2x2")
    static let file = image("line.3.horizontal")
    static let pen = image("pencil.tip")
    static let highlighter = image("highlighter")
    static let eraser = image("eraser")
    static let shapes = image("square.on.circle")
    static let text = image("textformat")
    static let select = image("lasso")
    static let ruler = image("ruler")
    static let undo = image("arrow.uturn.backward")
    static let redo = image("arrow.uturn.forward")
    static let hide = image("chevron.down")
    static let show = image("chevron.up")
}

enum BarChrome {
    static let bar = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x1f / 255, green: 0x24 / 255, blue: 0x30 / 255, alpha: 1)
            : UIColor(red: 0xf7 / 255, green: 0xf8 / 255, blue: 0xfa / 255, alpha: 1)
    }
    static let ink = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0xf4 / 255, green: 0xf6 / 255, blue: 0xfb / 255, alpha: 1)
            : UIColor(red: 0x1b / 255, green: 0x1f / 255, blue: 0x2a / 255, alpha: 1)
    }
    static let muted = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0xc5 / 255, green: 0xca / 255, blue: 0xda / 255, alpha: 1)
            : UIColor(red: 0x4f / 255, green: 0x56 / 255, blue: 0x6a / 255, alpha: 1)
    }
    static let pop = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x2a / 255, green: 0x31 / 255, blue: 0x42 / 255, alpha: 1)
            : .white
    }
    static let line = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x34 / 255, green: 0x3b / 255, blue: 0x4c / 255, alpha: 1)
            : UIColor(red: 0xdf / 255, green: 0xe3 / 255, blue: 0xea / 255, alpha: 1)
    }
    static let accent = UIColor(red: 0x2f / 255, green: 0x62 / 255, blue: 0xe6 / 255, alpha: 1)
    static let pressed = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.16)
            : UIColor(red: 20 / 255, green: 24 / 255, blue: 40 / 255, alpha: 0.08)
    }

    static func uiColor(_ color: Rgba) -> UIColor {
        UIColor(red: CGFloat(color.r) / 255, green: CGFloat(color.g) / 255, blue: CGFloat(color.b) / 255, alpha: 1)
    }
}

func formatPointSize(_ value: Double) -> String {
    var text = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
    while text.contains("."), text.hasSuffix("0") || text.hasSuffix(".") {
        text.removeLast()
    }
    return text
}

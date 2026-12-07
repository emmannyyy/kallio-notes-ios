import CoreGraphics
import Foundation
import UIKit

/// The `xw-debug` accessibility element. UI tests read its label as JSON.
/// Added to the canvas only in a build with test hooks (`DEBUG` or `XW_TEST_HOOKS`); a Release build
/// neither adds the view nor builds the JSON. `-xwUITest` is what tells a test launch to draw with a finger later.
final class DebugBridge {
    let view = UILabel(frame: CGRect(x: 0, y: 0, width: 4, height: 4))
    let uiTest: Bool

    init() {
        uiTest = LaunchArgs.current.contains("-xwUITest")
        view.isAccessibilityElement = true
        view.accessibilityIdentifier = "xw-debug"
        view.accessibilityLabel = "{}"
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.text = " "
    }

    func publish(_ json: String) {
        view.accessibilityLabel = json
    }
}

enum PixelHash {
    /// FNV-1a of the image bytes. Two equal bitmaps share a hash.
    static func hex(_ image: CGImage) -> String {
        guard let data = image.dataProvider?.data else { return "0" }
        let length = CFDataGetLength(data)
        guard let bytes = CFDataGetBytePtr(data), length > 0 else { return "0" }
        var hash: UInt64 = 14_695_981_039_346_656_037
        for index in 0..<length {
            hash ^= UInt64(bytes[index])
            hash &*= 1_099_511_628_211
        }
        return String(hash, radix: 16)
    }

    /// FNV-1a of raw bytes (used for saved XML equality checks in UI tests).
    static func hex(_ data: Data) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in data {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return String(hash, radix: 16)
    }
}

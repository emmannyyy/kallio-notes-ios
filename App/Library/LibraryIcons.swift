import SwiftUI
import UIKit

/// Kallio Stroke-1.8 library and tab-bar glyphs (UI_SPEC §4), ported from `xournal-web/src/library/icons.tsx`.
/// They replace SF Symbols in the tab bar and Library chrome so iOS matches Web, Android and Desktop.
enum KallioIcon: String, CaseIterable {
    case docs, clock, star, starFilled, trash, plus, grid, list, sidebar, more, folder, folderFilled, settings, cloud, cloudUp, close, tabs, search, sort, page, pdf, select

    fileprivate var ops: [IconOp] {
        switch self {
        case .docs:
            return [.rounded(3, 3, 7.5, 7.5, 1.6), .rounded(13.5, 3, 7.5, 7.5, 1.6), .rounded(3, 13.5, 7.5, 7.5, 1.6), .rounded(13.5, 13.5, 7.5, 7.5, 1.6)]
        case .clock:
            return [.circle(12, 12, 8.5), .move(12, 7.5), .line(12, 12), .line(15, 14)]
        case .star, .starFilled:
            return starOps
        case .trash:
            return [
                .move(4, 7), .line(20, 7), .move(9.5, 7), .line(9.5, 4.5), .line(14.5, 4.5), .line(14.5, 7),
                .move(6.5, 7), .line(7.5, 20), .line(16.5, 20), .line(17.5, 7), .move(10, 11), .line(10, 17), .move(14, 11), .line(14, 17),
            ]
        case .plus:
            return [.move(12, 5), .line(12, 19), .move(5, 12), .line(19, 12)]
        case .grid:
            return [.rounded(4, 4, 6.5, 6.5, 1.2), .rounded(13.5, 4, 6.5, 6.5, 1.2), .rounded(4, 13.5, 6.5, 6.5, 1.2), .rounded(13.5, 13.5, 6.5, 6.5, 1.2)]
        case .list:
            return [.move(5, 7), .line(19, 7), .move(5, 12), .line(19, 12), .move(5, 17), .line(19, 17)]
        case .sidebar:
            return [.rounded(4, 4, 16, 16, 2), .move(10, 4), .line(10, 20)]
        case .more:
            return [.circle(6, 12, 0.6), .circle(12, 12, 0.6), .circle(18, 12, 0.6)]
        case .folder, .folderFilled:
            return [
                .move(3.5, 7.5), .line(3.5, 18), .line(20.5, 18), .line(20.5, 8.5), .line(11.5, 8.5), .line(9.5, 6), .line(3.5, 6), .close,
            ]
        case .settings:
            var ops: [IconOp] = [.circle(12, 12, 3), .circle(12, 12, 6.5)]
            for index in 0..<8 {
                let angle = CGFloat(index) * .pi / 4
                ops.append(.move(12 + cos(angle) * 6.5, 12 + sin(angle) * 6.5))
                ops.append(.line(12 + cos(angle) * 9, 12 + sin(angle) * 9))
            }
            return ops
        case .cloud:
            return cloudOps
        case .cloudUp:
            return cloudOps + [.move(12, 16.5), .line(12, 11), .move(9.8, 13.2), .line(12, 11), .line(14.2, 13.2)]
        case .close:
            return [.move(7, 7), .line(17, 17), .move(17, 7), .line(7, 17)]
        case .tabs:
            return [.rounded(4, 8, 16, 12, 2), .move(7, 5), .line(17, 5)]
        case .search:
            return [.circle(10.5, 10.5, 6), .move(15, 15), .line(20, 20)]
        case .page:
            return [.move(6.5, 3.5), .line(14, 3.5), .line(18.5, 8), .line(18.5, 20.5), .line(6.5, 20.5), .close, .move(14, 3.5), .line(14, 8), .line(18.5, 8)]
        case .pdf:
            return [.move(6.5, 3.5), .line(14, 3.5), .line(18.5, 8), .line(18.5, 20.5), .line(6.5, 20.5), .close, .move(9, 12.5), .line(16, 12.5), .move(9, 16), .line(14, 16)]
        case .sort:
            return [.move(5, 7), .line(19, 7), .move(7.5, 12), .line(16.5, 12), .move(10, 17), .line(14, 17)]
        case .select:
            return [.circle(12, 12, 8.5), .move(8.5, 12.3), .line(11, 14.8), .line(15.8, 9.6)]
        }
    }

    var filled: Bool { self == .starFilled || self == .folderFilled }

    /// A tintable template image, `size` points square.
    func image(size: CGFloat = 20) -> UIImage {
        let bounds = CGRect(x: 0, y: 0, width: size, height: size)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        let shape = IconShape(ops: ops)
        let image = UIGraphicsImageRenderer(size: bounds.size, format: format).image { _ in
            let path = UIBezierPath(cgPath: shape.path(in: bounds).cgPath)
            path.lineWidth = 1.8 * size / 24
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            UIColor.black.setStroke()
            UIColor.black.setFill()
            if filled { path.fill() }
            path.stroke()
        }
        return image.withRenderingMode(.alwaysTemplate)
    }
}

private let starOps: [IconOp] = [
    .move(12, 3.4), .line(14.35, 8.45), .line(19.9, 9.15), .line(15.8, 12.95), .line(16.9, 18.45),
    .line(12, 15.9), .line(7.1, 18.45), .line(8.2, 12.95), .line(4.1, 9.15), .line(9.65, 8.45), .close,
]

private let cloudOps: [IconOp] = [
    .move(7, 18.5),
    .arc(rx: 4, ry: 4, large: false, sweep: true, x: 7.4, y: 10.6, relative: false),
    .arc(rx: 5.5, ry: 5.5, large: false, sweep: true, x: 17.6, y: 10.2, relative: false),
    .arc(rx: 4.2, ry: 4.2, large: false, sweep: true, x: 17, y: 18.5, relative: false),
    .close,
]

/// SwiftUI view for a `KallioIcon`, tinted with the foreground style.
struct KallioGlyph: View {
    var icon: KallioIcon
    var size: CGFloat = 18

    var body: some View {
        Image(uiImage: icon.image(size: size))
            .renderingMode(.template)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

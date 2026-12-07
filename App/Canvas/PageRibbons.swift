import UIKit
import XoppCore

/// PDF-10: the one-tap bookmark ribbon on every page, drawn in screen space above the canvas and
/// below the chrome. Never part of the page, so it is not saved, exported, printed or thumbnailed.
///
/// The ribbons take no touches themselves: a tap recogniser on the canvas that only listens to
/// fingers and the pointer toggles them, so a pencil stroke starting on one draws as usual. Every
/// other finger or pointer recogniser asks `claims(_:)` and stands back.
final class PageRibbonController: NSObject, UIGestureRecognizerDelegate {
    /// Bookmark red. The paper stays white in dark mode, so it does not change with the appearance.
    static let red = UIColor(red: 0xc4 / 255, green: 0x37 / 255, blue: 0x37 / 255, alpha: 1)

    let layerView = UIView()
    private let tap = UITapGestureRecognizer()
    private weak var canvas: CanvasViewController?
    private var views: [Int: PageRibbonView] = [:]
    /// Hit targets on screen (canvas view coordinates), by page index.
    private(set) var targets: [Int: Box] = [:]
    private var began = CGPoint.zero

    func attach(_ canvas: CanvasViewController, above sibling: UIView) {
        self.canvas = canvas
        layerView.isUserInteractionEnabled = false
        layerView.frame = canvas.view.bounds
        layerView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        canvas.view.insertSubview(layerView, aboveSubview: sibling)
        tap.addTarget(self, action: #selector(tapped))
        tap.allowedTouchTypes = [
            NSNumber(value: UITouch.TouchType.direct.rawValue),
            NSNumber(value: UITouch.TouchType.indirectPointer.rawValue),
        ]
        tap.cancelsTouchesInView = false
        tap.delaysTouchesEnded = false
        tap.delegate = self
        canvas.view.addGestureRecognizer(tap)
    }

    /// Move the ribbons with their pages. Cheap: called on every scroll and zoom step.
    func update() {
        guard let canvas else { return }
        let scroll = canvas.scrollView
        var next: [Int: Box] = [:]
        if !canvas.document.isWhiteboard {
            let zoom = Double(scroll.zoomScale)
            let offset = scroll.contentOffset
            let origin = scroll.frame.origin
            let visible = canvas.view.bounds
            // The "show toolbar" button sits over the first page's corner while the toolbar is hidden.
            var avoid: [Box] = []
            let show = canvas.showToolbarButton
            if !show.isHidden { avoid.append(Self.box(show.frame)) }
            for (index, place) in scroll.placements.enumerated() where canvas.document.pages.indices.contains(index) {
                let minX = Double(origin.x - offset.x) + place.x * zoom
                let minY = Double(origin.y - offset.y) + place.y * zoom
                // Pages run downwards: nothing below the view needs a look.
                if minY > Double(visible.maxY) { break }
                if minY + Double(PageRibbon.targetSize + PageRibbon.inset) < 0 { continue }
                let frame = Box(minX: minX, minY: minY, maxX: minX + place.width * zoom, maxY: minY + place.height * zoom)
                if let target = PageRibbon.target(page: frame, avoiding: avoid) { next[index] = target }
            }
        }
        targets = next
        for (index, view) in views where next[index] == nil {
            view.removeFromSuperview()
            views[index] = nil
        }
        for (index, target) in next {
            let view = views[index] ?? makeView(index)
            view.frame = CGRect(x: target.minX, y: target.minY, width: target.maxX - target.minX, height: target.maxY - target.minY)
            view.show(page: index, marked: canvas.bookmarks.has(canvas.document.pages[index]))
        }
    }

    private func makeView(_ index: Int) -> PageRibbonView {
        let view = PageRibbonView()
        views[index] = view
        layerView.addSubview(view)
        view.onActivate = { [weak self] page in self?.toggle(page) }
        return view
    }

    /// The page whose ribbon this touch is for: never a pencil, never through chrome or a panel.
    func claims(_ touch: UITouch) -> Int? {
        guard let canvas else { return nil }
        let contact: PageRibbon.Contact
        switch touch.type {
        case .pencil: contact = .pencil
        case .indirectPointer, .indirect: contact = .pointer
        default: contact = .finger
        }
        return page(at: touch.location(in: canvas.view), contact: contact)
    }

    func page(at point: CGPoint, contact: PageRibbon.Contact) -> Int? {
        guard let canvas,
              let page = PageRibbon.hit(contact, at: Pt(x: Double(point.x), y: Double(point.y)), targets: targets)
        else { return nil }
        // Only when the canvas itself is under the point: a toolbar, popover, sidebar or panel wins.
        if let hit = canvas.view.hitTest(point, with: nil),
           hit !== canvas.view, !hit.isDescendant(of: canvas.scrollView) {
            return nil
        }
        return page
    }

    func toggle(_ page: Int) {
        guard let canvas else { return }
        let view = views[page]
        Haptics.fire(.bookmark, in: canvas.view, at: view?.center)
        canvas.toggleBookmark(page, announce: true)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let canvas, !canvas.penDown, claims(touch) != nil else { return false }
        // A finger that stops a fling is not a tap on the ribbon, and neither is a resting palm.
        if canvas.scrollView.isDecelerating { return false }
        if touch.type == .direct, canvas.palm.shouldReject(touch) { return false }
        began = touch.location(in: canvas.view)
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    @objc private func tapped() {
        guard let canvas, tap.state == .ended, !canvas.penDown else { return }
        let end = tap.location(in: canvas.view)
        guard PageRibbon.isTap(from: Pt(x: Double(began.x), y: Double(began.y)), to: Pt(x: Double(end.x), y: Double(end.y))),
              let page = page(at: began, contact: .finger) else { return }
        toggle(page)
    }

    private static func box(_ rect: CGRect) -> Box {
        Box(minX: Double(rect.minX), minY: Double(rect.minY), maxX: Double(rect.maxX), maxY: Double(rect.maxY))
    }
}

/// One ribbon: outlined and quiet, or filled red when its page is bookmarked.
final class PageRibbonView: UIView {
    var onActivate: ((Int) -> Void)?
    private let image = UIImageView()
    private var page = 0
    private var marked: Bool?

    /// `muted` of the light theme in both appearances: the paper under it is always light.
    private static let quiet = UIColor(red: 0x4f / 255, green: 0x56 / 255, blue: 0x6a / 255, alpha: 1)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        image.contentMode = .center
        // A faint white edge keeps the outline visible on a dark scan or PDF.
        image.layer.shadowColor = UIColor.white.cgColor
        image.layer.shadowOpacity = 0.9
        image.layer.shadowRadius = 1.5
        image.layer.shadowOffset = .zero
        addSubview(image)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(page: Int, marked: Bool) {
        // Called on every scroll step: nothing to do while the same page keeps the same state.
        guard marked != self.marked || page != self.page else { return }
        self.page = page
        self.marked = marked
        accessibilityIdentifier = "page-ribbon-\(page + 1)"
        accessibilityLabel = marked ? "Remove bookmark from page \(page + 1)" : "Bookmark page \(page + 1)"
        accessibilityValue = marked ? "on" : "off"
        image.image = marked ? ToolbarIcon.bookmarkFilled : ToolbarIcon.bookmark
        image.tintColor = marked ? PageRibbonController.red : Self.quiet
        image.alpha = marked ? 1 : 0.45
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        image.frame = bounds
    }

    override func accessibilityActivate() -> Bool {
        onActivate?(page)
        return true
    }
}

/// A short message at the bottom of the canvas ("Page 3 bookmarked") that leaves on its own.
final class BookmarkToast: UIView {
    private let label = UILabel()
    private var work: DispatchWorkItem?
    static let seconds = 1.5

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isHidden = true
        backgroundColor = BarChrome.ink
        layer.cornerRadius = 18
        layer.cornerCurve = .continuous
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = BarChrome.bar
        label.textAlignment = .center
        label.accessibilityIdentifier = "bookmark-toast"
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    var text: String { isHidden ? "" : label.text ?? "" }

    /// `hold`: keep it up (screenshots).
    func show(_ message: String, in view: UIView, bottom: CGFloat, hold: Bool = false) {
        label.text = message
        if superview !== view { view.addSubview(self) }
        view.bringSubviewToFront(self)
        let width = min(view.bounds.width - 32, ceil(label.intrinsicContentSize.width) + 36)
        frame = CGRect(x: (view.bounds.width - width) / 2, y: view.bounds.height - bottom - 36, width: width, height: 36)
        label.frame = CGRect(x: 12, y: 0, width: width - 24, height: 36)
        isHidden = false
        alpha = 1
        UIAccessibility.post(notification: .announcement, argument: message)
        work?.cancel()
        guard !hold else { return }
        let item = DispatchWorkItem { [weak self] in
            UIView.animate(withDuration: 0.2, animations: { self?.alpha = 0 }, completion: { finished in
                if finished { self?.isHidden = true }
            })
        }
        work = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.seconds, execute: item)
    }
}

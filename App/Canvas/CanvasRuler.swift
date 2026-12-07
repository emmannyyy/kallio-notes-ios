import UIKit
import XoppCore

// MARK: - Ruler (SHP-10)

extension CanvasViewController {
    /// The ruler sits above the page and wet ink and below all chrome. Nothing that rebuilds pages
    /// touches it. Called once, from `setupInk`, after the other recognisers exist.
    func setupRuler() {
        rulerController = RulerController()
        view.insertSubview(rulerController.view, aboveSubview: wetView)

        rulerGesture.isOnRuler = { [weak self] touch in self?.touchIsOnRuler(touch) ?? false }
        rulerGesture.canMove = { [weak self] touch in
            guard let self, !self.penDown else { return false }
            return touch.type != .direct || !self.palm.shouldReject(touch)
        }
        rulerGesture.pose = { [weak self] in self?.rulerController.model }
        rulerGesture.apply = { [weak self] ruler, turning in self?.rulerController.apply(ruler, turning: turning) }
        rulerGesture.onClaim = { [weak self] in self?.stopCanvasGesturesForRuler() }
        rulerGesture.onFinish = { [weak self] in
            self?.rulerController.endGesture()
            self?.publishDebug()
        }
        rulerGesture.neverPrevents = [strokeGesture]
        view.addGestureRecognizer(rulerGesture)

        let takenByRuler: (UITouch) -> Bool = { [weak self] touch in
            guard let self else { return false }
            return self.rulerGesture.isHolding || self.touchIsOnRuler(touch)
        }
        strokeGesture.ignoresTouch = takenByRuler
        touchCommands.ignoresTouch = takenByRuler
        let palmRejects = scrollView.rejectsTouch
        scrollView.rejectsTouch = { [weak self] gesture, touch in
            if self?.rulerGesture.isHolding == true, touch.type != .pencil { return true }
            return palmRejects?(gesture, touch) == true
        }
        scrollView.onZoomChange = { [weak self] in
            guard let self else { return }
            self.rulerController.setZoom(self.scrollView.zoomScale)
        }
        toolbar.onRuler = { [weak self] on in self?.setRuler(on) }

        rulerController.restore(key: session?.notebookId ?? "")
        toolbar.reflect(ruler: rulerController.isOn)
    }

    func setRuler(_ on: Bool) {
        rulerController.setZoom(scrollView.zoomScale)
        rulerController.setOn(on)
        toolbar.reflect(ruler: rulerController.isOn)
        publishDebug()
    }

    /// The ruler is the topmost thing under this touch.
    func touchIsOnRuler(_ touch: UITouch) -> Bool {
        guard rulerController?.isOn == true else { return false }
        return view.hitTest(touch.location(in: view), with: nil) === rulerController.view
    }

    /// Called from `viewDidLayoutSubviews`: first layout, rotation, Split View, toolbar shown or hidden.
    func layoutRuler(stripHeight: CGFloat) {
        let insets = view.safeAreaInsets
        let top = insets.top + (toolbar.isHidden ? 0 : EditorToolbar.barHeight) + stripHeight
        let usable = Box(
            minX: 0,
            minY: Double(top),
            maxX: Double(view.bounds.width),
            maxY: Double(max(top, view.bounds.height - insets.bottom))
        )
        rulerController.setZoom(scrollView.zoomScale)
        if rulerController.layout(viewSize: view.bounds.size, usable: usable) {
            publishDebug()
        }
    }

    /// The ruler in one page's points, as it lies over that page now.
    func rulerPageRuler(_ pageView: PageView) -> Ruler? {
        let zoom = scrollView.zoomScale
        let origin = CGPoint(
            x: pageView.frame.minX * zoom - scrollView.contentOffset.x,
            y: pageView.frame.minY * zoom - scrollView.contentOffset.y
        )
        return rulerController?.pageRuler(page: pageView.index, zoom: zoom, pageOriginOnScreen: origin)
    }

    private func stopCanvasGesturesForRuler() {
        for gesture in [scrollView.panGestureRecognizer, scrollView.pinchGestureRecognizer].compactMap({ $0 }) where gesture.isEnabled {
            gesture.isEnabled = false
            gesture.isEnabled = true
        }
        // A finger stroke that started before its partner landed on the ruler is dropped.
        if strokeGesture.isTrackingFinger, strokeGesture.isEnabled {
            strokeGesture.isEnabled = false
            strokeGesture.isEnabled = true
        }
    }

    /// UI tests: what is really on screen, not only what the model says.
    func rulerFacts() -> [String: Any] {
        let overlay = rulerController?.view
        let visible = overlay.map { item in
            item.window != nil && !item.isHidden && item.alpha > 0 && item.frame.intersects(view.bounds)
        } ?? false
        let model = rulerController?.model
        // `rulerX`/`rulerY` are the left end of the top edge in page-1 points.
        let onPage = scrollView.pageViews.first.flatMap { rulerPageRuler($0) }
        return [
            "rulerOn": rulerController?.isOn ?? false,
            "rulerVisible": visible && model != nil,
            "rulerCX": model?.cx ?? -1,
            "rulerCY": model?.cy ?? -1,
            // The number the ruler shows while turning (counter-clockwise is positive).
            "rulerAngle": model.map { -$0.angle * 180 / .pi } ?? 0,
            "rulerLength": model?.length ?? 0,
            "rulerX": onPage?.x ?? -1,
            "rulerY": onPage?.y ?? -1,
        ]
    }
}

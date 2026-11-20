import PhotosUI
import UIKit
import UniformTypeIdentifiers
import XoppCore

/// An axis-aligned `<image>`, the shape Xournal++ 1.2 writes. Port of `edit/objects.ts` `createImage`.
func createImage(
    left: Double,
    top: Double,
    width: Double,
    height: Double,
    naturalW: Double,
    naturalH: Double,
    bytes: Data
) -> Element {
    .image(ImageBox(
        kind: .image,
        matrix: nil,
        legacy: LegacyFrame(
            left: left,
            top: top,
            right: left + width,
            bottom: top + height,
            naturalWidth: naturalW,
            naturalHeight: naturalH
        ),
        payload: PayloadRef(XmlText(bytes.base64EncodedString()))
    ))
}

/// Photos, Files, or a pasted image. The picture is centred on the page in view, fitted to 80% of the page, then selected.
final class ImageInsertController: NSObject, PHPickerViewControllerDelegate, UIDocumentPickerDelegate {
    weak var canvas: CanvasViewController?
    private(set) var lastImageX = -1.0
    private(set) var lastImageY = -1.0
    private(set) var lastViewX = -1.0
    private(set) var lastViewY = -1.0

    func presentPhotos() {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        canvas?.present(picker, animated: true)
    }

    func presentFiles() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.image])
        picker.delegate = self
        canvas?.present(picker, animated: true)
    }

    func pasteFromSystem() {
        guard let image = ClipboardService.shared.externalImage() else { return }
        place(data: image.data, pixels: image.pixels)
    }

    func placeBundled(named name: String) {
        let url = Bundle.main.url(forResource: name, withExtension: "png")
            ?? Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Debug")
        guard let url, let data = try? Data(contentsOf: url) else { return }
        guard let image = UIImage(data: data), let cg = image.cgImage else { return }
        place(data: data, pixels: CGSize(width: cg.width, height: cg.height))
    }

    func place(data: Data, pixels: CGSize) {
        guard let canvas, pixels.width >= 1, pixels.height >= 1 else { return }
        let pageIndex = canvas.scrollView.pageNearestCenter
        guard canvas.document.pages.indices.contains(pageIndex) else { return }
        let page = canvas.document.pages[pageIndex]
        let centre = viewCentre(pageIndex: pageIndex)
        let scale = min(1, (page.width * 0.8) / Double(pixels.width), (page.height * 0.8) / Double(pixels.height))
        let width = Double(pixels.width) * scale
        let height = Double(pixels.height) * scale
        let element = createImage(
            left: centre.x - width / 2,
            top: centre.y - height / 2,
            width: width,
            height: height,
            naturalW: pixels.width,
            naturalH: pixels.height,
            bytes: data
        )
        do {
            let layer = editingLayer(page).index
            let edit = try insertElements(canvas.document, pageIndex: pageIndex, elements: [element], preferredLayer: layer)
            canvas.coordinator.push([edit])
            canvas.cachedStrokeCounts = nil
            if canvas.scrollView.pageViews.indices.contains(pageIndex) {
                let indexes = Array(canvas.scrollView.pageViews[pageIndex].tiles.records.keys)
                _ = canvas.renderTilesNow(pageIndex: pageIndex, indexes: indexes)
            }
            canvas.markFrameDirty()
            let inserted = edit.inserted.indices.map { edit.index + $0 }
            canvas.selection.show(Selection(pageIndex: pageIndex, layerIndex: edit.layerIndex, indexes: inserted))
            lastImageX = centre.x
            lastImageY = centre.y
            lastViewX = centre.x
            lastViewY = centre.y
            canvas.publishDebug()
        } catch {}
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider, provider.canLoadObject(ofClass: UIImage.self) else { return }
        provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
            guard let image = object as? UIImage, let cg = image.cgImage, let data = image.pngData() else { return }
            DispatchQueue.main.async {
                self?.place(data: data, pixels: CGSize(width: cg.width, height: cg.height))
            }
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), let image = UIImage(data: data), let cg = image.cgImage else { return }
        place(data: data, pixels: CGSize(width: cg.width, height: cg.height))
    }

    private func viewCentre(pageIndex: Int) -> (x: Double, y: Double) {
        guard let canvas, canvas.scrollView.pageViews.indices.contains(pageIndex) else { return (0, 0) }
        let pageView = canvas.scrollView.pageViews[pageIndex]
        let zoom = max(canvas.scrollView.zoomScale, 0.0001)
        let content = CGPoint(
            x: (canvas.scrollView.contentOffset.x + canvas.scrollView.bounds.width / 2) / zoom,
            y: (canvas.scrollView.contentOffset.y + canvas.scrollView.bounds.height / 2) / zoom
        )
        var x = Double(content.x - pageView.frame.minX)
        var y = Double(content.y - pageView.frame.minY)
        x = min(max(0, x), pageView.page.width)
        y = min(max(0, y), pageView.page.height)
        return (x, y)
    }
}

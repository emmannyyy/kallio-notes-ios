import KallioEditor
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
    private(set) var lastPixelW = 0
    private(set) var lastPixelH = 0
    private(set) var lastByteCount = 0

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
        placeImage(image)
    }

    /// Draw through a scale-1 renderer so EXIF orientation is baked in, then cap the long edge at 2400 px.
    func placeImage(_ image: UIImage) {
        guard let normalized = Self.normalizedPNG(image) else { return }
        place(data: normalized.data, pixels: normalized.pixels)
    }

    static func normalizedPNG(_ image: UIImage) -> (data: Data, pixels: CGSize)? {
        // `UIImage` reads only the header until it is drawn: refuse a pixel bomb before that.
        guard isDecodableImageSize(
            width: Double(image.size.width * image.scale),
            height: Double(image.size.height * image.scale)
        ) else { return nil }
        let orientedW = max(1, Int((image.size.width * image.scale).rounded()))
        let orientedH = max(1, Int((image.size.height * image.scale).rounded()))
        let capped = cappedImagePixels(width: orientedW, height: orientedH)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(
            size: CGSize(width: capped.width, height: capped.height),
            format: format
        )
        let drawn = renderer.image { _ in
            image.draw(in: CGRect(x: 0, y: 0, width: capped.width, height: capped.height))
        }
        guard let data = drawn.pngData() else { return nil }
        let pixels = CGSize(width: capped.width, height: capped.height)
        return (data, pixels)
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
        canvas.setEditorTool(.select)
        lastPixelW = Int(pixels.width.rounded())
        lastPixelH = Int(pixels.height.rounded())
        lastByteCount = data.count
        let pageIndex = canvas.scrollView.pageNearestCenter
        guard canvas.document.pages.indices.contains(pageIndex) else { return }
        let page = canvas.document.pages[pageIndex]
        let centre = viewCentre(pageIndex: pageIndex)
        // A whiteboard page is huge: size the image to the view instead.
        let visible = canvas.scrollView.visibleContentRect()
        let maxW = canvas.document.isWhiteboard ? min(page.width * 0.8, Double(visible.width) * 0.65) : page.width * 0.8
        let maxH = canvas.document.isWhiteboard ? min(page.height * 0.8, Double(visible.height) * 0.65) : page.height * 0.8
        let scale = min(1, max(1, maxW) / Double(pixels.width), max(1, maxH) / Double(pixels.height))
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
            guard let image = object as? UIImage else { return }
            let normalized = ImageInsertController.normalizedPNG(image)
            DispatchQueue.main.async {
                guard let normalized else { return }
                self?.place(data: normalized.data, pixels: normalized.pixels)
            }
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), let image = UIImage(data: data) else { return }
        placeImage(image)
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

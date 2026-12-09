import AppKit
import ImageIO
import UniformTypeIdentifiers
import XoppCore

/// IMG-01: Insert Image from disk. The panel's picture is read from its header first (a pixel bomb
/// is refused before any pixel is decoded), turned upright through EXIF, capped at 2400 px on its
/// long edge, re-encoded as PNG and handed to the select tool's insert for the page size.
final class ImageInsertController {
    static let maxEdge = 2400

    // MARK: - Normalisation

    static func normalizedImage(at url: URL) -> (data: Data, width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return normalizedImage(source: source)
    }

    static func normalizedImage(data: Data) -> (data: Data, width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return normalizedImage(source: source)
    }

    /// Header check, upright decode, cap and PNG encode, the same steps as a pasted picture.
    private static func normalizedImage(source: CGImageSource) -> (data: Data, width: Int, height: Int)? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let sourceWidth = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let sourceHeight = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              sourceWidth > 0, sourceHeight > 0 else { return nil }
        // Refuse a pixel bomb from the header before decoding anything.
        guard isDecodableImageSize(width: Double(sourceWidth), height: Double(sourceHeight)) else { return nil }
        let capped = cappedImagePixels(width: sourceWidth, height: sourceHeight, maxEdge: maxEdge)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(capped.width, capped.height),
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return nil }
        return (png, image.width, image.height)
    }

    // MARK: - Panel

    /// Main thread. The panel is a sheet on the editor's window, or a free panel without one.
    func presentOpenPanel(from editor: EditorViewController) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .heic, .gif, .bmp]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        let handle = { [weak self, weak editor, weak panel] (response: NSApplication.ModalResponse) in
            guard response == .OK, let self, let editor, let panel, let url = panel.url else { return }
            guard let image = Self.normalizedImage(at: url),
                  self.insert(
                      data: image.data, width: image.width, height: image.height,
                      into: editor.canvasViewController
                  ) else {
                NSSound.beep()
                return
            }
        }
        if let window = editor.view.window {
            panel.beginSheetModal(for: window, completionHandler: handle)
        } else {
            panel.begin(completionHandler: handle)
        }
    }

    // MARK: - Insert

    /// True when the picture went into the model and the canvas selected it.
    @discardableResult
    func insert(
        data: Data,
        width: Int,
        height: Int,
        into canvas: CanvasViewController,
        pageIndex: Int? = nil
    ) -> Bool {
        canvas.selection?.insertImage(
            data: data, width: width, height: height, pageIndex: pageIndex
        ) ?? false
    }
}

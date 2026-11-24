import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VisionKit
import XoppRender

/// Presents PhotosPicker (ordered multi-select) or VisionKit document camera to build a new notebook.
final class PhotoNotebookController: NSObject, PHPickerViewControllerDelegate, VNDocumentCameraViewControllerDelegate {
    var onImageData: (([Data], [String?], String) -> Void)?
    var onError: ((String) -> Void)?

    func presentPhotos(from controller: UIViewController) {
        if ProcessInfo.processInfo.arguments.contains("-xwUITest") {
            let fixtures = Self.uiTestFixtureImages()
            onImageData?(fixtures, fixtures.indices.map { "photo-\($0 + 1).jpg" }, "Photos")
            return
        }
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 0
        config.selection = .ordered
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        controller.present(picker, animated: true)
    }

    func presentScanner(from controller: UIViewController) {
        if ProcessInfo.processInfo.arguments.contains("-xwUITest") {
            let fixtures = Self.uiTestFixtureImages()
            onImageData?(fixtures, fixtures.indices.map { "scan-\($0 + 1).jpg" }, "Scan")
            return
        }
        guard VNDocumentCameraViewController.isSupported else {
            onError?("Camera scanning is not available on this device.")
            return
        }
        let scanner = VNDocumentCameraViewController()
        scanner.delegate = self
        controller.present(scanner, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard !results.isEmpty else { return }
        let firstSuggested = results.first?.itemProvider.suggestedName
        let title = PhotosPdfBuilder.notebookTitle(fromSuggestedName: firstSuggested)
        let names = results.map { $0.itemProvider.suggestedName }
        let group = DispatchGroup()
        var loaded = Array<Data?>(repeating: nil, count: results.count)
        var anyFailed = false
        let lock = NSLock()

        for (index, result) in results.enumerated() {
            let provider = result.itemProvider
            group.enter()
            Self.loadCompressedImageData(from: provider) { data in
                lock.lock()
                if let data, !data.isEmpty {
                    loaded[index] = data
                } else {
                    anyFailed = true
                }
                lock.unlock()
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            if anyFailed {
                self?.onError?("Could not make a notebook from those photos.")
                return
            }
            let ordered = loaded.compactMap { $0 }
            if ordered.count != results.count || ordered.isEmpty {
                self?.onError?("Could not make a notebook from those photos.")
            } else {
                self?.onImageData?(ordered, names, title)
            }
        }
    }

    /// Loads compressed image bytes (HEIC, JPEG, PNG, etc.) without keeping decoded bitmaps in memory.
    /// Falls back to `UIImage` compressed immediately to JPEG inside an autoreleasepool if no file representation exists.
    private static func loadCompressedImageData(
        from provider: NSItemProvider,
        completion: @escaping (Data?) -> Void
    ) {
        let imageType = UTType.image.identifier
        if provider.hasItemConformingToTypeIdentifier(imageType) {
            provider.loadFileRepresentation(forTypeIdentifier: imageType) { url, _ in
                if let url, let bytes = try? Data(contentsOf: url), !bytes.isEmpty {
                    completion(bytes)
                    return
                }
                Self.loadImageObjectAsJpeg(from: provider, completion: completion)
            }
            return
        }
        Self.loadImageObjectAsJpeg(from: provider, completion: completion)
    }

    private static func loadImageObjectAsJpeg(
        from provider: NSItemProvider,
        completion: @escaping (Data?) -> Void
    ) {
        guard provider.canLoadObject(ofClass: UIImage.self) else {
            completion(nil)
            return
        }
        provider.loadObject(ofClass: UIImage.self) { object, _ in
            let data: Data? = autoreleasepool {
                (object as? UIImage)?.jpegData(compressionQuality: 0.9)
            }
            completion(data)
        }
    }

    func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
        controller.dismiss(animated: true)
    }

    func documentCameraViewController(
        _ controller: VNDocumentCameraViewController,
        didFailWithError error: Error
    ) {
        controller.dismiss(animated: true)
        onError?("Could not complete the scan.")
    }

    func documentCameraViewController(
        _ controller: VNDocumentCameraViewController,
        didFinishWith scan: VNDocumentCameraScan
    ) {
        controller.dismiss(animated: true)
        var pages: [Data] = []
        pages.reserveCapacity(scan.pageCount)
        for index in 0..<scan.pageCount {
            let jpeg: Data? = autoreleasepool {
                scan.imageOfPage(at: index).jpegData(compressionQuality: 0.9)
            }
            if let jpeg, !jpeg.isEmpty {
                pages.append(jpeg)
            }
        }
        if pages.isEmpty {
            onError?("No pages were scanned.")
        } else if pages.count != scan.pageCount {
            // Never make a notebook with a page silently missing.
            onError?("Could not make a notebook from those photos.")
        } else {
            onImageData?(pages, pages.indices.map { "Scan \($0 + 1)" }, "Scan")
        }
    }

    /// Three deterministic synthetic fixture images (portrait, landscape, portrait) for UI tests.
    private static func uiTestFixtureImages() -> [Data] {
        let specs: [(width: Int, height: Int, color: UIColor)] = [
            (600, 800, UIColor(red: 0.90, green: 0.32, blue: 0.28, alpha: 1)),
            (800, 500, UIColor(red: 0.25, green: 0.62, blue: 0.88, alpha: 1)),
            (500, 750, UIColor(red: 0.28, green: 0.72, blue: 0.44, alpha: 1)),
        ]
        return specs.compactMap { spec in
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let image = UIGraphicsImageRenderer(
                size: CGSize(width: spec.width, height: spec.height),
                format: format
            ).image { ctx in
                UIColor.white.setFill()
                ctx.fill(CGRect(x: 0, y: 0, width: spec.width, height: spec.height))
                spec.color.setFill()
                ctx.fill(CGRect(x: 60, y: 60, width: spec.width - 120, height: spec.height - 120))
            }
            return image.jpegData(compressionQuality: 0.9)
        }
    }
}

/// Small modal dialog letting the student pick photos or scan pages with the camera.
struct FromPhotosSheet: View {
    var onChoosePhotos: () -> Void
    var onScanCamera: () -> Void
    var onCancel: () -> Void

    private var cameraAvailable: Bool {
        ProcessInfo.processInfo.arguments.contains("-xwUITest") || VNDocumentCameraViewController.isSupported
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.38).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                Text("From photos")
                    .font(.title3.weight(.semibold))
                Text("Each photo or scanned page becomes one page in your new notebook. You can reorder pages later in the page sidebar.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 10) {
                    Button(action: onChoosePhotos) {
                        HStack {
                            Label("Choose from Photos", systemImage: "photo.on.rectangle.angled")
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("choose-from-photos")

                    Button(action: onScanCamera) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Label("Scan with Camera", systemImage: "doc.viewfinder")
                                if !cameraAvailable {
                                    Text("Camera scanning is not available on this device.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!cameraAvailable)
                    .accessibilityIdentifier("scan-with-camera")
                }
                HStack {
                    Spacer()
                    Button("Cancel", action: onCancel)
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("cancel-from-photos")
                }
                .padding(.top, 4)
            }
            .padding(24)
            .frame(maxWidth: 440)
            .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.22), radius: 24, y: 8)
            .padding(24)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("from-photos-sheet")
    }
}

import PhotosUI
import SwiftUI
import UIKit
import VisionKit
import XoppRender

/// Presents PhotosPicker (ordered multi-select) or VisionKit document camera to build a new notebook.
final class PhotoNotebookController: NSObject, PHPickerViewControllerDelegate, VNDocumentCameraViewControllerDelegate {
    var onImageData: (([Data], String) -> Void)?
    var onScannedImages: (([CGImage], String) -> Void)?
    var onError: ((String) -> Void)?

    func presentPhotos(from controller: UIViewController) {
        if ProcessInfo.processInfo.arguments.contains("-xwUITest") {
            let fixtures = Self.uiTestFixtureImages()
            onImageData?(fixtures, "Photos")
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
            onImageData?(fixtures, "Scan")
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
        let group = DispatchGroup()
        var loaded = Array<Data?>(repeating: nil, count: results.count)
        let lock = NSLock()
        for (index, result) in results.enumerated() {
            let provider = result.itemProvider
            guard provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) else { continue }
            group.enter()
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                if let data {
                    lock.lock()
                    loaded[index] = data
                    lock.unlock()
                }
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            let ordered = loaded.compactMap { $0 }
            if ordered.isEmpty {
                self?.onError?("Could not make a notebook from those photos.")
            } else {
                self?.onImageData?(ordered, title)
            }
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
        var images: [CGImage] = []
        images.reserveCapacity(scan.pageCount)
        for index in 0..<scan.pageCount {
            let ui = scan.imageOfPage(at: index)
            if let upright = Self.uprightCGImage(ui) {
                images.append(upright)
            }
        }
        if images.isEmpty {
            onError?("No pages were scanned.")
        } else {
            onScannedImages?(images, "Scan")
        }
    }

    private static func uprightCGImage(_ image: UIImage) -> CGImage? {
        if image.imageOrientation == .up, let cg = image.cgImage {
            return cg
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(
            width: max(1, (image.size.width * image.scale).rounded()),
            height: max(1, (image.size.height * image.scale).rounded())
        )
        let drawn = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return drawn.cgImage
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

/// Small sheet letting the student pick photos or scan pages with the camera.
struct FromPhotosSheet: View {
    var onChoosePhotos: () -> Void
    var onScanCamera: () -> Void
    var onCancel: () -> Void

    private var cameraAvailable: Bool {
        ProcessInfo.processInfo.arguments.contains("-xwUITest") || VNDocumentCameraViewController.isSupported
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        onChoosePhotos()
                    } label: {
                        Label("Choose from Photos", systemImage: "photo.on.rectangle.angled")
                    }
                    .accessibilityIdentifier("choose-from-photos")

                    Button {
                        onScanCamera()
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("Scan with Camera", systemImage: "doc.viewfinder")
                            if !cameraAvailable {
                                Text("Camera scanning is not available on this device.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .disabled(!cameraAvailable)
                    .accessibilityIdentifier("scan-with-camera")
                } footer: {
                    Text("Each photo or scanned page becomes one page in your new notebook. You can reorder pages later in the page sidebar.")
                }
            }
            .navigationTitle("From photos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                        .accessibilityIdentifier("cancel-from-photos")
                }
            }
        }
        .accessibilityIdentifier("from-photos-sheet")
    }
}

import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VisionKit
import XoppRender

/// Presents PhotosPicker (ordered multi-select, at most `PhotoImportLimits.maxPhotos`) or the
/// VisionKit document camera to build a new notebook. Photos are copied to files one at a time
/// (iCloud photos download here, with "Adding photo i of n…"), so no photo is held decoded while
/// the next one loads. One import at a time: a second one is refused until the first has finished.
final class PhotoNotebookController: NSObject, PHPickerViewControllerDelegate, VNDocumentCameraViewControllerDelegate {
    /// Photo files in order, their names, the notebook title, and the folder to delete afterwards.
    var onImageFiles: (([URL], [String?], String, URL) -> Void)?
    var onProgress: ((String) -> Void)?
    var onError: ((String) -> Void)?
    private let gate = PhotoImportGate()

    var isBusy: Bool { gate.isBusy }

    /// Called by the builder when the notebook opened or failed. Frees the gate for the next import.
    func endImport() {
        gate.end()
    }

    func presentPhotos(from controller: UIViewController) {
        guard !gate.isBusy else { return }
        #if DEBUG || XW_TEST_HOOKS
        if LaunchArgs.current.contains("-xwUITest") {
            runUITestFixtures(names: { "photo-\($0 + 1).jpg" }, title: "Photos")
            return
        }
        #endif
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = PhotoImportLimits.maxPhotos
        config.selection = .ordered
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        controller.present(picker, animated: true)
    }

    func presentScanner(from controller: UIViewController) {
        guard !gate.isBusy else { return }
        #if DEBUG || XW_TEST_HOOKS
        if LaunchArgs.current.contains("-xwUITest") {
            runUITestFixtures(names: { "scan-\($0 + 1).jpg" }, title: "Scan")
            return
        }
        #endif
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
        if PhotoImportLimits.isTooMany(results.count) {
            onError?(PhotoImportLimits.tooManyMessage(count: results.count))
            return
        }
        let firstSuggested = results.first?.itemProvider.suggestedName
        let title = PhotosPdfBuilder.notebookTitle(fromSuggestedName: firstSuggested)
        let names = results.map { $0.itemProvider.suggestedName }
        let providers = results.map(\.itemProvider)
        load(count: providers.count, names: names, title: title) { index, folder, done in
            Self.copyImageFile(from: providers[index], index: index, into: folder, completion: done)
        }
    }

    /// Fetches every photo to `folder`, strictly one after another, then hands over the files.
    private func load(
        count: Int,
        names: [String?],
        title: String,
        fetch: @escaping (Int, URL, @escaping (URL?) -> Void) -> Void
    ) {
        guard gate.tryBegin() else { return }
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("photos-\(UUID().uuidString.lowercased())", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            gate.end()
            onError?("Could not make a notebook from those photos.")
            return
        }
        onProgress?(PhotoImportLimits.addingText(index: 1, count: count))
        SequentialPhotoLoader.run(count: count, load: { index, done in
            fetch(index, folder, done)
        }, progress: { [weak self] index, total in
            DispatchQueue.main.async {
                self?.onProgress?(PhotoImportLimits.addingText(index: index, count: total))
            }
        }, completion: { [weak self] outcome in
            DispatchQueue.main.async {
                guard let self else { return }
                switch outcome {
                case .loaded(let urls):
                    self.onImageFiles?(urls, names, title, folder)
                case .failed:
                    try? FileManager.default.removeItem(at: folder)
                    self.gate.end()
                    self.onError?("Could not make a notebook from those photos.")
                }
            }
        })
    }

    /// Copies the photo's file (HEIC, JPEG, PNG…) without decoding it. The provider's file is only
    /// valid inside the callback, so it is copied there. Falls back to a JPEG of the `UIImage`.
    private static func copyImageFile(
        from provider: NSItemProvider,
        index: Int,
        into folder: URL,
        completion: @escaping (URL?) -> Void
    ) {
        let imageType = UTType.image.identifier
        if provider.hasItemConformingToTypeIdentifier(imageType) {
            provider.loadFileRepresentation(forTypeIdentifier: imageType) { url, _ in
                if let url {
                    let ext = url.pathExtension.isEmpty ? "img" : url.pathExtension
                    let dest = folder.appendingPathComponent(String(format: "%03d.%@", index, ext))
                    if (try? FileManager.default.copyItem(at: url, to: dest)) != nil {
                        completion(dest)
                        return
                    }
                }
                Self.writeImageObjectAsJpeg(from: provider, index: index, into: folder, completion: completion)
            }
            return
        }
        Self.writeImageObjectAsJpeg(from: provider, index: index, into: folder, completion: completion)
    }

    private static func writeImageObjectAsJpeg(
        from provider: NSItemProvider,
        index: Int,
        into folder: URL,
        completion: @escaping (URL?) -> Void
    ) {
        guard provider.canLoadObject(ofClass: UIImage.self) else {
            completion(nil)
            return
        }
        provider.loadObject(ofClass: UIImage.self) { object, _ in
            let dest = folder.appendingPathComponent(String(format: "%03d.jpg", index))
            let ok: Bool = autoreleasepool {
                guard let data = (object as? UIImage)?.jpegData(compressionQuality: 0.9) else { return false }
                return (try? data.write(to: dest)) != nil
            }
            completion(ok ? dest : nil)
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
        guard scan.pageCount > 0 else {
            onError?("No pages were scanned.")
            return
        }
        if PhotoImportLimits.isTooMany(scan.pageCount) {
            onError?(PhotoImportLimits.tooManyMessage(count: scan.pageCount))
            return
        }
        let names: [String?] = (0..<scan.pageCount).map { "Scan \($0 + 1)" }
        // One scanned page decoded at a time; a page that cannot be written stops the import,
        // so a notebook never has a page silently missing.
        load(count: scan.pageCount, names: names, title: "Scan") { index, folder, done in
            // Off the main thread, so the progress line updates between pages.
            DispatchQueue.global(qos: .userInitiated).async {
                let dest = folder.appendingPathComponent(String(format: "%03d.jpg", index))
                let ok: Bool = autoreleasepool {
                    guard let jpeg = scan.imageOfPage(at: index).jpegData(compressionQuality: 0.9) else { return false }
                    return (try? jpeg.write(to: dest)) != nil
                }
                done(ok ? dest : nil)
            }
        }
    }

    #if DEBUG || XW_TEST_HOOKS
    /// UI tests: synthetic photos through the same one-at-a-time path. `-xwPhotoFixtureCount n`
    /// picks n photos (to hit the cap), `-xwPhotoLoadDelayMs ms` slows each one like an iCloud fetch.
    private func runUITestFixtures(names: @escaping (Int) -> String, title: String) {
        let args = LaunchArgs.current
        let count = Self.launchInt(args, "-xwPhotoFixtureCount") ?? 3
        let delay = Double(Self.launchInt(args, "-xwPhotoLoadDelayMs") ?? 0) / 1000
        if PhotoImportLimits.isTooMany(count) {
            onError?(PhotoImportLimits.tooManyMessage(count: count))
            return
        }
        load(count: count, names: (0..<count).map(names), title: title) { index, folder, done in
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay) {
                let dest = folder.appendingPathComponent(String(format: "%03d.jpg", index))
                let ok = (try? Self.uiTestFixtureImage(index).write(to: dest)) != nil
                done(ok ? dest : nil)
            }
        }
    }

    private static func launchInt(_ args: [String], _ flag: String) -> Int? {
        guard let index = args.firstIndex(of: flag), args.index(after: index) < args.endIndex else { return nil }
        return Int(args[args.index(after: index)])
    }

    /// Deterministic synthetic fixture photos for UI tests: portrait, landscape, portrait, repeating.
    private static func uiTestFixtureImage(_ index: Int) -> Data {
        let specs: [(width: Int, height: Int, color: UIColor)] = [
            (600, 800, UIColor(red: 0.90, green: 0.32, blue: 0.28, alpha: 1)),
            (800, 500, UIColor(red: 0.25, green: 0.62, blue: 0.88, alpha: 1)),
            (500, 750, UIColor(red: 0.28, green: 0.72, blue: 0.44, alpha: 1)),
        ]
        let spec = specs[index % specs.count]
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
        return image.jpegData(compressionQuality: 0.9) ?? Data()
    }
    #endif
}

/// Small modal dialog letting the student pick photos or scan pages with the camera.
struct FromPhotosSheet: View {
    var onChoosePhotos: () -> Void
    var onScanCamera: () -> Void
    var onCancel: () -> Void

    private var cameraAvailable: Bool {
        LaunchArgs.current.contains("-xwUITest") || VNDocumentCameraViewController.isSupported
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.38).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                Text("From photos")
                    .font(.title3.weight(.semibold))
                Text("Each photo or scanned page becomes one page in your new notebook. You can reorder pages later in the page sidebar. \(PhotoImportLimits.hint)")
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

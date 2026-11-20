import ImageIO
import SwiftUI
import UIKit

/// Page-1 cover. A missing file shows the notebook's initial.
/// Decodes off the main thread, downsampled, and kept in an `NSCache` keyed by id and file date.
struct CoverLoader: View {
    var id: String
    var title: String
    var refresh: Int
    var updatedAt: String?
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .accessibilityLabel("Cover")
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.white)
                    Text(String(title.prefix(1)))
                        .font(.title.weight(.semibold))
                        .foregroundStyle(Color(red: 0.45, green: 0.48, blue: 0.55))
                }
                .accessibilityLabel("No cover")
            }
        }
        .accessibilityIdentifier("cover-\(id)")
        .task(id: "\(id)|\(refresh)|\(updatedAt ?? "")") {
            await Task.yield()
            let loaded = await CoverMemory.image(id: id, updatedAt: updatedAt)
            if !Task.isCancelled { image = loaded }
        }
    }
}

enum CoverMemory {
    private static let cache = NSCache<NSString, UIImage>()
    private static let maxPixel: CGFloat = 400

    static func image(id: String, updatedAt: String?) async -> UIImage? {
        let local = LocalStore.thumbnailURL(id: id)
        let downloaded = file(id: id, updatedAt: updatedAt)
        let url = local ?? downloaded
        guard let url else { return nil }
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let key = "\(id)|\(updatedAt ?? "")|\(modified?.timeIntervalSince1970 ?? 0)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        return await Task.detached(priority: .utility) {
            guard let image = downsample(url, maxPixel: maxPixel) else { return nil }
            cache.setObject(image, forKey: key)
            return image
        }.value
    }

    static func storeDownloaded(_ data: Data, id: String, updatedAt: String) {
        guard let url = file(id: id, updatedAt: updatedAt) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    private static func file(id: String, updatedAt: String?) -> URL? {
        guard let updatedAt, !updatedAt.isEmpty else { return nil }
        let safe = updatedAt.replacingOccurrences(of: "[^A-Za-z0-9]", with: "-", options: .regularExpression)
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("xournal-covers", isDirectory: true)
        return base.appendingPathComponent("\(id)-\(safe).png")
    }

    private static func downsample(_ url: URL, maxPixel: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

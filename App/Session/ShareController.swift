import UIKit
import XoppSync

/// Shares a temporary copy of a notebook. The live store file is never handed to another app.
enum ShareController {
    static func cleanup() {
        ShareStaging.removeShareTree(tmp: FileManager.default.temporaryDirectory)
    }

    static func present(
        urls: [URL],
        from controller: UIViewController,
        source: UIView,
        folder: URL?,
        completion: ((Bool) -> Void)? = nil
    ) {
        let activity = UIActivityViewController(activityItems: urls, applicationActivities: nil)
        if let popover = activity.popoverPresentationController {
            popover.sourceView = source
            popover.sourceRect = source.bounds
        }
        activity.completionWithItemsHandler = { _, completed, _, _ in
            if let folder {
                try? FileManager.default.removeItem(at: folder)
            }
            completion?(completed)
        }
        controller.present(activity, animated: true)
    }
}

import UIKit

/// Shares the notebook's `.xopp` after it has been written.
enum ShareController {
    static func present(url: URL, from controller: UIViewController, source: UIView) {
        let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = activity.popoverPresentationController {
            popover.sourceView = source
            popover.sourceRect = source.bounds
        }
        controller.present(activity, animated: true)
    }
}

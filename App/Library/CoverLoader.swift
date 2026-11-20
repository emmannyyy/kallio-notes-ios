import SwiftUI
import UIKit

/// Page-1 cover. A missing file shows the notebook's initial.
struct CoverLoader: View {
    var id: String
    var title: String
    var refresh: Int

    var body: some View {
        let _ = refresh
        Group {
            if let url = LocalStore.thumbnailURL(id: id),
               let image = UIImage(contentsOfFile: url.path) {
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
    }
}

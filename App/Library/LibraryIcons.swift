import KallioEditor
import SwiftUI

/// SwiftUI view for a `KallioIcon`, tinted with the foreground style.
struct KallioGlyph: View {
    var icon: KallioIcon
    var size: CGFloat = 18

    var body: some View {
        Image(uiImage: icon.image(size: size))
            .renderingMode(.template)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

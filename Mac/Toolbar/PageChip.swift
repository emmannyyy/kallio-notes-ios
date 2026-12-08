import SwiftUI

/// The page field of the right zone: the current page, then a muted " / N".
/// Return jumps to a typed page; anything else puts the current number back.
struct PageChip: View {
    var currentPage: Int
    var pageCount: Int
    var goToPage: (Int) -> Void
    /// Called after a commit or a cancel, so the canvas has the keyboard again.
    var refocus: () -> Void

    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 3) {
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.center)
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(colors.ink)
                .frame(width: 36, height: 24)
                .background(RoundedRectangle(cornerRadius: 6).fill(colors.button))
                .focused($focused)
                .onSubmit(commit)
                .onChange(of: focused) { _, isFocused in
                    // Leaving the field without Return undoes a half-typed number.
                    if !isFocused { text = String(currentPage + 1) }
                }
            Text("/ \(pageCount)")
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(colors.muted)
        }
        .help("Go to page")
        .onAppear { text = String(currentPage + 1) }
        .onChange(of: currentPage) { _, page in
            if !focused { text = String(page + 1) }
        }
    }

    private var colors: BarColors { BarColors(scheme) }

    private func commit() {
        if let number = Int(text.trimmingCharacters(in: .whitespaces)), number >= 1, number <= pageCount {
            goToPage(number - 1)
        } else {
            text = String(currentPage + 1)
        }
        focused = false
        refocus()
    }
}

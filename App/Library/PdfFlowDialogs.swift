import SwiftUI
import UniformTypeIdentifiers

/// Modal dialogs matching `docs/NOTEBOOK_FLOWS.md`:
/// - Import from Xournal++ (asks for `.xopp` + PDF together)
/// - Re-opening the same PDF ("Continue your notes" vs "Start a fresh copy")
struct ImportXournalDialog: View {
    var onChoose: () -> Void
    var onCancel: () -> Void
    var onDropFiles: ([NSItemProvider]) -> Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.38).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                Text("Import from Xournal++")
                    .font(.title3.weight(.semibold))
                Text("Choose the .xopp file and the PDF it was written on. Select both at once. A notebook on plain paper needs no PDF.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    Spacer()
                    Button("Cancel", action: onCancel)
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("import-xopp-cancel")
                    Button("Choose files", action: onChoose)
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("import-xopp-choose")
                }
                .padding(.top, 6)
            }
            .padding(24)
            .frame(maxWidth: 460)
            .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.22), radius: 24, y: 8)
            .padding(24)
            .onDrop(
                of: [.fileURL, .pdf, UTType("com.studyszn.xopp") ?? .data],
                isTargeted: nil,
                perform: onDropFiles
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("import-xopp-dialog")
    }
}

struct SamePdfDialog: View {
    var existingTitle: String
    var onContinue: () -> Void
    var onFreshCopy: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.38).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                Text("You already have notes on this PDF")
                    .font(.title3.weight(.semibold))
                Text("“\(existingTitle)” was made from this same PDF. Continue writing there, or start again on a clean copy.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                // Side by side while both fit on one line; otherwise stacked, full width.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        Spacer()
                        freshCopyButton(stretched: false)
                        continueButton(stretched: false)
                    }
                    VStack(spacing: 10) {
                        continueButton(stretched: true)
                        freshCopyButton(stretched: true)
                    }
                }
                .padding(.top, 6)
            }
            .padding(24)
            .frame(maxWidth: 500)
            .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.22), radius: 24, y: 8)
            .padding(24)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("same-pdf-dialog")
    }

    private func freshCopyButton(stretched: Bool) -> some View {
        Button(action: onFreshCopy) {
            Text("Start a fresh copy").lineLimit(stretched ? nil : 1).frame(maxWidth: stretched ? .infinity : nil)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("same-pdf-fresh")
    }

    private func continueButton(stretched: Bool) -> some View {
        Button(action: onContinue) {
            Text("Continue your notes").lineLimit(stretched ? nil : 1).frame(maxWidth: stretched ? .infinity : nil)
        }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier("same-pdf-continue")
    }
}

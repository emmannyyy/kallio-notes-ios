import SwiftUI
import UIKit
import XoppCore
import XoppRender

/// Sheet for creating a blank notebook with plain, lined, grid, or dotted A4 paper
/// in portrait or landscape. Remembers the last choice in UserDefaults.
struct BlankNotebookSheet: View {
    var onCreate: (BlankPaperStyle, PageOrientation) -> Void
    var onCancel: () -> Void

    @State private var style: BlankPaperStyle
    @State private var orientation: PageOrientation
    @State private var created = false
    @Environment(\.colorScheme) private var scheme

    init(
        onCreate: @escaping (BlankPaperStyle, PageOrientation) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.onCreate = onCreate
        self.onCancel = onCancel
        let saved = Self.loadSaved()
        _style = State(initialValue: saved.style)
        _orientation = State(initialValue: saved.orientation)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Style")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(LibraryPalette.muted(scheme))
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(BlankPaperStyle.allCases, id: \.self) { choice in
                            paperCard(choice)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Orientation")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(LibraryPalette.muted(scheme))
                    HStack(spacing: 12) {
                        ForEach(PageOrientation.allCases, id: \.self) { choice in
                            orientationButton(choice)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(20)
            .background(LibraryPalette.background(scheme))
            // Short, so it is not cut between Cancel and Create on a narrow sheet.
            .navigationTitle("Paper")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                        .accessibilityIdentifier("cancel-blank-notebook")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        // A second tap while the sheet closes would make a second "Untitled".
                        guard !created else { return }
                        created = true
                        Self.save(style: style, orientation: orientation)
                        onCreate(style, orientation)
                    }
                    .disabled(created)
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("create-blank-notebook")
                }
            }
        }
        .accessibilityIdentifier("blank-notebook-sheet")
    }

    private func paperCard(_ choice: BlankPaperStyle) -> some View {
        let selected = style == choice
        return Button {
            style = choice
        } label: {
            VStack(spacing: 8) {
                PaperPreviewThumbnail(style: choice, orientation: orientation)
                    .frame(height: 92)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(LibraryPalette.line(scheme), lineWidth: 1)
                    )
                Text(choice.label)
                    .font(.subheadline.weight(selected ? .semibold : .medium))
                    .foregroundStyle(LibraryPalette.text(scheme))
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(LibraryPalette.card(scheme), in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(selected ? LibraryPalette.accent(scheme) : LibraryPalette.line(scheme), lineWidth: selected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("blank-paper-\(choice.rawValue)")
        .accessibilityLabel(choice.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func orientationButton(_ choice: PageOrientation) -> some View {
        let selected = orientation == choice
        return Button {
            orientation = choice
        } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2)
                    .stroke(selected ? LibraryPalette.accent(scheme) : LibraryPalette.muted(scheme), lineWidth: 1.5)
                    .frame(width: choice == .portrait ? 14 : 20, height: choice == .portrait ? 20 : 14)
                Text(choice.label)
                    .font(.subheadline.weight(selected ? .semibold : .medium))
                    .foregroundStyle(LibraryPalette.text(scheme))
                    // One line: shrink a little rather than break "Landscape" in two.
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(LibraryPalette.card(scheme), in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(selected ? LibraryPalette.accent(scheme) : LibraryPalette.line(scheme), lineWidth: selected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("blank-orientation-\(choice.rawValue)")
        .accessibilityLabel(choice.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    static func loadSaved() -> (style: BlankPaperStyle, orientation: PageOrientation) {
        let args = LaunchArgs.current
        if args.contains("-xwUITest"), !args.contains("-xwKeepPrefs") {
            return (.lined, .portrait)
        }
        return storedBlankPaper(raw: UserDefaults.standard.string(forKey: PrefKeys.newPaper))
    }

    static func save(style: BlankPaperStyle, orientation: PageOrientation) {
        UserDefaults.standard.set(encodeBlankPaper(style: style, orientation: orientation), forKey: PrefKeys.newPaper)
    }
}

/// Renders a miniature A4 page with the real `PageRenderer` so the sheet matches the canvas.
private struct PaperPreviewThumbnail: View {
    var style: BlankPaperStyle
    var orientation: PageOrientation

    var body: some View {
        let aspect: CGFloat = orientation == .portrait ? CGFloat(a4Width / a4Height) : CGFloat(a4Height / a4Width)
        Group {
            if let image = PaperPreviewCache.image(style: style, orientation: orientation) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                Color.white
            }
        }
        .aspectRatio(aspect, contentMode: .fit)
    }
}

private enum PaperPreviewCache {
    private static var cache: [String: UIImage] = [:]

    static func image(style: BlankPaperStyle, orientation: PageOrientation) -> UIImage? {
        let key = "\(style.rawValue)-\(orientation.rawValue)"
        if let hit = cache[key] { return hit }
        let doc = blankDocument(style: style, orientation: orientation)
        guard let page = doc.pages.first else { return nil }
        let snapshot = PageSnapshot(page: page)
        let targetWidth: Double = orientation == .portrait ? 180 : 250
        let scale = targetWidth / page.width
        let width = max(1, Int(ceil(page.width * scale)))
        let height = max(1, Int(ceil(page.height * scale)))
        guard let context = BitmapContext(width: width, height: height) else { return nil }
        PageRenderer.render(
            snapshot: snapshot,
            region: CGRect(x: 0, y: 0, width: page.width, height: page.height),
            scale: scale,
            into: context,
            cache: ImageCache(),
            assets: PdfAssetBag()
        )
        guard let cg = context.makeImage() else { return nil }
        let ui = UIImage(cgImage: cg)
        cache[key] = ui
        return ui
    }
}

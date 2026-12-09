import SwiftUI
import XoppCore

/// The "Page paper" sheet (card 007 rule 7): style, colour and size for the current page.
/// It only collects a choice; `EditorViewController` applies it through `PageActions`.
struct PaperPickerView: View {
    private static let customSize = "custom"

    let initialStyle: String
    let initialColor: String
    let initialSize: String?
    let onCancel: () -> Void
    let onApply: (String, String, (width: Double, height: Double)?) -> Void

    @State private var style: String
    @State private var color: String
    @State private var size: String

    init(
        initialStyle: String,
        initialColor: String,
        initialSize: String?,
        onCancel: @escaping () -> Void,
        onApply: @escaping (String, String, (width: Double, height: Double)?) -> Void
    ) {
        self.initialStyle = initialStyle
        self.initialColor = initialColor
        self.initialSize = initialSize
        self.onCancel = onCancel
        self.onApply = onApply
        _style = State(initialValue: initialStyle)
        _color = State(initialValue: initialColor)
        _size = State(initialValue: initialSize ?? Self.customSize)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Page paper")
                .font(.headline)
            row("Style") {
                Picker("Style", selection: $style) {
                    ForEach(templateStyles, id: \.self) { name in
                        Text(name.capitalized).tag(name)
                    }
                }
            }
            row("Colour") {
                Picker("Colour", selection: $color) {
                    ForEach(templateColors.indices, id: \.self) { index in
                        Text(templateColors[index].label).tag(templateColors[index].id)
                    }
                }
            }
            row("Size") {
                Picker("Size", selection: $size) {
                    ForEach(paperSizes.indices, id: \.self) { index in
                        Text(paperSizes[index].label).tag(paperSizes[index].id)
                    }
                    Text("Custom").tag(Self.customSize)
                }
            }
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Apply", action: apply)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 360)
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .frame(width: 64, alignment: .leading)
            content()
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func apply() {
        let picked: (width: Double, height: Double)? = size == Self.customSize
            ? nil
            : paperSizes.first { $0.id == size }.map { (width: $0.width, height: $0.height) }
        onApply(style, color, picked)
    }
}

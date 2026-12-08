import SwiftUI

/// A licence text bundled from `App/Resources/Licences/<resource>.txt`.
struct LicenceDocument: Identifiable, Hashable {
    var title: String
    var detail: String
    var resource: String

    var id: String { resource }

    var text: String {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return "This text is missing from the app. It is in the source code: \(AboutLicencesView.sourceURL.absoluteString)"
        }
        return text
    }

    static let gpl = LicenceDocument(title: "GNU General Public License", detail: "Version 2", resource: "licence-gpl-2.0")
    static let appStore = LicenceDocument(title: "App Store permission", detail: "From the copyright holders", resource: "licence-app-store")
    static let xournalpp = LicenceDocument(title: "Xournal++", detail: "File format and inspiration", resource: "licence-xournalpp")

    /// Every component in NOTICE.md that ships in the app. `scripts/check-licences.sh` checks the files exist.
    static let thirdParty: [LicenceDocument] = [
        LicenceDocument(title: "supabase-swift", detail: "MIT", resource: "licence-supabase-swift"),
        LicenceDocument(title: "SwiftMath", detail: "MIT", resource: "licence-swiftmath"),
        LicenceDocument(title: "Maths fonts (OFL)", detail: "SIL Open Font License 1.1", resource: "licence-fonts-ofl"),
        LicenceDocument(title: "Maths fonts (GUST)", detail: "GUST Font License", resource: "licence-fonts-gust"),
        LicenceDocument(title: "swift-crypto", detail: "Apache-2.0", resource: "licence-swift-crypto"),
        LicenceDocument(title: "swift-http-types", detail: "Apache-2.0", resource: "licence-swift-http-types"),
        LicenceDocument(title: "swift-clocks", detail: "MIT", resource: "licence-swift-clocks"),
        LicenceDocument(title: "swift-concurrency-extras", detail: "MIT", resource: "licence-swift-concurrency-extras"),
        LicenceDocument(title: "xctest-dynamic-overlay", detail: "MIT", resource: "licence-xctest-dynamic-overlay"),
        // The app as a whole links Apache-2.0 code, which GPL version 2 does not allow (NOTICE.md).
        LicenceDocument(title: "GNU General Public License 3", detail: "Applies with the Apache-2.0 libraries", resource: "licence-gpl-3.0"),
    ]
}

/// Settings → Licences and source code. Carries the GPL's start-up notice (GPL v2 section 2c).
struct AboutLicencesView: View {
    static let sourceURL = URL(string: "https://github.com/emmannyyy/kallio-notes-ios")!

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Kallio Notes \(AppSettings.versionLabel)")
                        .font(.headline)
                    Text("Copyright © 2026 The Kallio Notes authors")
                    Text("Licensed under the GNU GPL v2 or later. This program comes with ABSOLUTELY NO WARRANTY.")
                        .accessibilityIdentifier("about-warranty")
                    Text("It is free software, and you are welcome to redistribute it under the conditions of that licence.")
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
            Section("Source code") {
                Link(destination: Self.sourceURL) {
                    Label("Source code", systemImage: "arrow.up.right.square")
                }
                .accessibilityIdentifier("about-source-code")
                Text(verbatim: Self.sourceURL.absoluteString)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .contextMenu {
                        Button("Copy link") { UIPasteboard.general.url = Self.sourceURL }
                    }
                    .accessibilityIdentifier("about-source-url")
            }
            Section("Licences") {
                row(.gpl, identifier: "about-gpl")
                row(.appStore, identifier: "about-app-store")
                row(.xournalpp, identifier: "about-xournalpp")
                NavigationLink("Third-party licences") { ThirdPartyLicencesView() }
                    .accessibilityIdentifier("about-third-party")
            }
        }
        .navigationTitle("Licences")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ document: LicenceDocument, identifier: String) -> some View {
        NavigationLink(document.title) { LicenceTextView(document: document) }
            .accessibilityIdentifier(identifier)
    }
}

private struct ThirdPartyLicencesView: View {
    var body: some View {
        List(LicenceDocument.thirdParty) { document in
            NavigationLink {
                LicenceTextView(document: document)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(document.title)
                    Text(document.detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityIdentifier(document.resource)
        }
        .navigationTitle("Third-party licences")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Full licence text. One `Text` per paragraph in a lazy stack: a single very tall `Text` can draw blank.
private struct LicenceTextView: View {
    var document: LicenceDocument
    @State private var paragraphs: [String] = []

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(paragraphs.indices, id: \.self) { index in
                    Text(verbatim: paragraphs[index])
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .font(.system(.caption, design: .monospaced))
            .textSelection(.enabled)
            .padding()
        }
        .accessibilityIdentifier("about-licence-text")
        .navigationTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if paragraphs.isEmpty {
                paragraphs = document.text.replacingOccurrences(of: "\u{0C}", with: "")
                    .components(separatedBy: "\n\n")
                    .map { $0.trimmingCharacters(in: .newlines) }
                    .filter { !$0.isEmpty }
            }
        }
    }
}

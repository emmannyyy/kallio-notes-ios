import CoreGraphics
import Foundation
import Vision

/// Reads handwriting from a rendered page. Everything runs on this device: no network.
public protocol InkRecognizer: Sendable {
    /// Engine and revision, written to the sidecar. A change discards the stored index.
    var engine: String { get }
    var languages: [String] { get }
    /// Blocking. Call off the main thread. Boxes come back in page points.
    func recognize(_ raster: InkRaster) throws -> [InkLine]
}

/// Apple Vision (`VNRecognizeTextRequest`, `.accurate`, language correction), spec §6.2.
public struct VisionInkRecognizer: InkRecognizer {
    public let engine: String
    public let languages: [String]

    public init(preferredLanguages: [String] = Locale.preferredLanguages) {
        let request = Self.makeRequest()
        engine = "vision-\(request.revision)"
        let supported = (try? request.supportedRecognitionLanguages()) ?? []
        languages = Self.pickLanguages(preferred: preferredLanguages, supported: supported)
    }

    /// The preferred languages Vision supports, in the user's order, else `en-US`.
    static func pickLanguages(preferred: [String], supported: [String]) -> [String] {
        var picked: [String] = []
        for identifier in preferred {
            let wanted = Locale.Language(identifier: identifier)
            guard let code = wanted.languageCode?.identifier else { continue }
            let sameLanguage = supported.filter { Locale.Language(identifier: $0).languageCode?.identifier == code }
            let match = sameLanguage.first { $0 == identifier }
                ?? sameLanguage.first { Locale.Language(identifier: $0).script == wanted.script }
                ?? sameLanguage.first
            if let match, !picked.contains(match) { picked.append(match) }
        }
        return picked.isEmpty ? ["en-US"] : picked
    }

    private static func makeRequest() -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        return request
    }

    public func recognize(_ raster: InkRaster) throws -> [InkLine] {
        let request = Self.makeRequest()
        request.recognitionLanguages = languages
        try VNImageRequestHandler(cgImage: raster.image, options: [:]).perform([request])
        return (request.results ?? []).compactMap { line(from: $0, region: raster.region) }
    }

    private func line(from observation: VNRecognizedTextObservation, region: CGRect) -> InkLine? {
        let top = observation.topCandidates(3)
        guard let best = top.first else { return nil }
        let text = best.string
        let wordBoxes: [InkBox?] = InkLine.words(of: text).map { word in
            guard let rect = try? best.boundingBox(for: word.startIndex..<word.endIndex) else { return nil }
            return Self.pageBox(rect.boundingBox, region: region)
        }
        return InkLine(
            box: Self.pageBox(observation.boundingBox, region: region),
            candidates: top.map {
                InkCandidate(text: $0.string, confidence: (Double($0.confidence) * 100).rounded() / 100)
            },
            wordBoxes: wordBoxes
        )
    }

    /// Vision boxes are normalised to the image with the origin at the bottom left.
    static func pageBox(_ normalized: CGRect, region: CGRect) -> InkBox {
        InkBox(
            x: region.minX + normalized.minX * region.width,
            y: region.minY + (1 - normalized.maxY) * region.height,
            width: normalized.width * region.width,
            height: normalized.height * region.height
        ).rounded()
    }
}

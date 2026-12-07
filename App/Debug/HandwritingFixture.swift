#if DEBUG || XW_TEST_HOOKS
import Foundation
import XoppCore
import XoppFind

/// UI tests and screenshots (`-xwHandwriting <pages>`): the synthetic handwriting notebook from
/// the `XoppFindTests` fixtures, two pages, or copies of them for a long notebook. Each copy is
/// nudged a little so every page has its own content key. Never in a Release build.
enum HandwritingFixture {
    static func document(pages count: Int) -> XoppDocument? {
        guard let url = Bundle.main.url(forResource: "handwriting", withExtension: "xopp"),
              let data = try? Data(contentsOf: url),
              let document = try? readXopp(data) else { return nil }
        let source = document.pages.map { InkPageSnapshot(page: $0).strokes }
        guard !source.isEmpty else { return nil }
        for index in source.count..<max(source.count, count) {
            let dx = Double(index / source.count) * 0.4
            let dy = Double(index / source.count) * 0.3
            let strokes: [Element] = source[index % source.count].map { stroke in
                .stroke(Stroke(
                    tool: stroke.tool,
                    color: stroke.color,
                    width: stroke.width,
                    points: stroke.points.map { StrokePoint(x: $0.x + dx, y: $0.y + dy, z: $0.z) }
                ))
            }
            guard (try? insertBlankPage(document, index, like: 0)) != nil,
                  (try? insertElements(document, pageIndex: index, elements: strokes)) != nil else { return nil }
        }
        return document
    }
}
#endif

import XCTest
@testable import XoppCore

/// `documentFromPdf` against the web's `serializeXml` for the same sizes.
/// `creator` is `xournal-ios` here and `xournal-web` there (plan 4.3); everything else matches.
final class PdfDocumentTests: XCTestCase {
    func testDocumentFromPdfMatchesTheWebXml() {
        let document = documentFromPdf(
            filename: "notes & \"slides\".pdf",
            pages: [
                (width: 200, height: 100),
                (width: 595.275591, height: 841.889764),
                (width: 612, height: 792),
                (width: 841.889764, height: 595.275591),
            ]
        )
        let actual = String(decoding: serializeXml(document.xml), as: UTF8.self)
            .replacingOccurrences(of: "creator=\"xournal-ios\"", with: "creator=\"xournal-web\"")
        XCTAssertEqual(actual, webDocumentFromPdf)
    }
}

/// Produced by xournal-web `serializeXml(documentFromPdf(...))` for these sizes and this filename.
private let webDocumentFromPdf = """
<?xml version="1.0" standalone="no"?>
<xournal creator="xournal-web" fileversion="4">
<title>Xournal++ document - see https://xournalpp.github.io/</title>
<page width="200" height="100">
<background type="pdf" domain="absolute" filename="notes &amp; &quot;slides&quot;.pdf" pageno="1"/>
<layer/>
</page>
<page width="595.27559" height="841.88976">
<background type="pdf" domain="absolute" filename="notes &amp; &quot;slides&quot;.pdf" pageno="2"/>
<layer/>
</page>
<page width="612" height="792">
<background type="pdf" domain="absolute" filename="notes &amp; &quot;slides&quot;.pdf" pageno="3"/>
<layer/>
</page>
<page width="841.88976" height="595.27559">
<background type="pdf" domain="absolute" filename="notes &amp; &quot;slides&quot;.pdf" pageno="4"/>
<layer/>
</page>
</xournal>

"""

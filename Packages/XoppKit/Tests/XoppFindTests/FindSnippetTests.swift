import XCTest
@testable import XoppFind

final class FindSnippetTests: XCTestCase {
    private func marked(_ snippet: FindSnippet) -> String {
        (snippet.text as NSString).substring(with: snippet.highlight)
    }

    func testCleanCollapsesWhiteSpaceAndLineBreaks() {
        XCTAssertEqual(FindSnippets.clean("  one\n\n two\t three  "), "one two three")
    }

    func testShortTextIsKeptWhole() {
        let snippet = FindSnippets.make("Price\nElasticity of demand", query: "elasticity")
        XCTAssertEqual(snippet.text, "Price Elasticity of demand")
        XCTAssertEqual(marked(snippet), "Elasticity")
    }

    func testLongTextIsCutAroundTheMatch() {
        let text = String(repeating: "alpha beta ", count: 20) + "momentum " + String(repeating: "gamma delta ", count: 20)
        let snippet = FindSnippets.make(text, query: "momentum")
        XCTAssertEqual(marked(snippet), "momentum")
        XCTAssertTrue(snippet.text.hasPrefix("…"), snippet.text)
        XCTAssertTrue(snippet.text.hasSuffix("…"), snippet.text)
        XCTAssertLessThanOrEqual(snippet.text.count, FindSnippets.length + 2, snippet.text)
        XCTAssertGreaterThan(snippet.text.count, 35, snippet.text)
    }

    func testMatchAtEitherEnd() {
        let long = "momentum " + String(repeating: "word ", count: 40) + "impulse"
        let first = FindSnippets.make(long, query: "momentum")
        XCTAssertTrue(first.text.hasPrefix("momentum"), first.text)
        XCTAssertEqual(marked(first), "momentum")
        let last = FindSnippets.make(long, query: "impulse")
        XCTAssertTrue(last.text.hasSuffix("impulse"), last.text)
        XCTAssertEqual(marked(last), "impulse")
    }

    func testNearPicksTheRepeatedWord() {
        let snippet = FindSnippets.make("the cat and the dog", query: "the", near: 12)
        XCTAssertEqual(snippet.highlight.location, 12)
    }

    func testHighlightRangeCountsUtf16() {
        let snippet = FindSnippets.make("😀 momentum", query: "momentum")
        XCTAssertEqual(snippet.highlight.location, 3)
        XCTAssertEqual(marked(snippet), "momentum")
    }

    func testMatchLongerThanTheWindow() {
        let needle = String(repeating: "a", count: 80)
        let snippet = FindSnippets.make("x " + needle + " y", query: needle)
        XCTAssertEqual(marked(snippet), needle)
    }

    func testMissingQueryShowsTheStart() {
        let snippet = FindSnippets.make("some text", query: "zzz")
        XCTAssertEqual(snippet.text, "some text")
        XCTAssertEqual(snippet.highlight.length, 0)
    }
}

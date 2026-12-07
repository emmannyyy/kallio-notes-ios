import XCTest
@testable import XoppFind

final class InkMatcherTests: XCTestCase {
    private func find(_ query: String, _ lines: [InkLine]) -> [InkMatch] {
        InkMatcher.matches(query: query, key: "k", entry: InkPageEntry(lines: lines))
    }

    private func word(_ index: Int, y: Double = 100) -> InkBox {
        InkBox(x: 50 + Double(index) * 40 - 2, y: y - 2, width: 40, height: 24)
    }

    func testExactSubstringGivesTheWordsBoxPadded() {
        let found = find("elasticity", [inkLine(["price elasticity of demand"])])
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found[0].pageKey, "k")
        XCTAssertTrue(found[0].exact)
        XCTAssertEqual(found[0].boxes, [word(1)])
        XCTAssertEqual(found[0].snippet, "price elasticity of demand")
        XCTAssertEqual(found[0].snippetMatch, 6..<16)
        // Part of a word highlights the word.
        XCTAssertEqual(find("mand", [inkLine(["price elasticity of demand"])]).first?.boxes, [word(3)])
    }

    func testIgnoresCaseAccentsAndExtraSpace() {
        let lines = [inkLine(["Café Élasticité"])]
        XCTAssertEqual(find("cafe", lines).first?.boxes, [word(0)])
        XCTAssertEqual(find("ELASTICITE", lines).first?.boxes, [word(1)])
        XCTAssertEqual(find("  café   élasticité ", lines).first?.boxes, [word(0), word(1)])
    }

    func testMultiWordCoversEveryMatchedWord() {
        let found = find("brown fox", [inkLine(["the quick brown fox jumps over"])])
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found[0].boxes, [word(2), word(3)])
        XCTAssertEqual(found[0].snippetMatch, 10..<19)
    }

    func testOneMatchPerOccurrence() {
        let found = find("of", [inkLine(["cost of living of all"])])
        XCTAssertEqual(found.map(\.boxes), [[word(1)], [word(3)]])
    }

    func testOneTypoOnlyForFiveLettersOrMore() {
        let physics = [inkLine(["momentum is conserved"])]
        let near = find("mamentum", physics)
        XCTAssertEqual(near.count, 1)
        XCTAssertFalse(near[0].exact)
        XCTAssertEqual(near[0].boxes, [word(0)])
        // The other direction: the reading is wrong, the query right.
        XCTAssertEqual(find("momentum", [inkLine(["mamentum, is conserved"])]).count, 1)
        // Insertion, deletion, a lost space and two words.
        XCTAssertEqual(find("momentm", physics).count, 1)
        XCTAssertEqual(find("momenttum", physics).count, 1)
        XCTAssertEqual(find("brown fox", [inkLine(["quick brownfox"])]).count, 1)
        XCTAssertEqual(find("brawn fox", [inkLine(["quick brown fox"])]).first?.boxes, [word(1), word(2)])
        // Two edits: no.
        XCTAssertTrue(find("mamentun", physics).isEmpty)
        // Short words are matched exactly.
        XCTAssertTrue(find("cat", [inkLine(["a car"])]).isEmpty)
        XCTAssertTrue(find("kine", [inkLine(["a line"])]).isEmpty)
        // Letters, not characters, count.
        XCTAssertTrue(find("12345", [inkLine(["12346"])]).isEmpty)
    }

    func testShortQueriesFindNothing() {
        let lines = [inkLine(["a m v"])]
        XCTAssertTrue(find("a", lines).isEmpty)
        XCTAssertTrue(find("  ", lines).isEmpty)
        XCTAssertTrue(find("", lines).isEmpty)
        XCTAssertFalse(find("m v", lines).isEmpty)
    }

    func testLaterReadingMatchesAndBorrowsBoxesWhenWordsLineUp() {
        let sameCount = inkLine(["kinetie energy", "kinetic energy"])
        let borrowed = find("tic", [sameCount])
        XCTAssertEqual(borrowed.first?.boxes, [word(0)])
        XCTAssertEqual(borrowed.first?.snippet, "kinetic energy")

        let differentCount = inkLine(["kin etic energy", "kinetic energy"])
        let line = find("kinetic", [differentCount])
        XCTAssertEqual(line.first?.boxes, [differentCount.box.padded(2)])
        XCTAssertTrue(line.first?.exact ?? false)

        // Only the top three readings are stored, and one line is one hit however many agree.
        XCTAssertEqual(find("energy", [inkLine(["energy", "energy", "Energy"])]).count, 1)
    }

    func testMissingWordBoxFallsBackToTheLine() {
        let line = inkLine(["brown fox"], wordBoxes: [InkBox(x: 1, y: 1, width: 5, height: 5), nil])
        XCTAssertEqual(find("brown fox", [line]).first?.boxes, [line.box.padded(2)])
        XCTAssertEqual(find("brown", [line]).first?.boxes, [InkBox(x: -1, y: -1, width: 9, height: 9)])
    }

    func testExactFirstThenPageThenTopToBottom() {
        let first = InkPageEntry(lines: [inkLine(["demanb low"], y: 50), inkLine(["demand two"], y: 200), inkLine(["demand one"], y: 100)])
        let second = InkPageEntry(lines: [inkLine(["demand three"], y: 20)])
        let found = InkMatcher.matches(query: "demand", pages: [(key: "p1", entry: first), (key: "p2", entry: second)])
        XCTAssertEqual(found.map(\.snippet), ["demand one", "demand two", "demand three", "demanb low"])
        XCTAssertEqual(found.map(\.exact), [true, true, true, false])
        XCTAssertEqual(found.map(\.pageKey), ["p1", "p1", "p2", "p1"])
    }

    func testWithinOneEdit() {
        func near(_ a: String, _ b: String) -> Bool { InkMatcher.withinOneEdit(Array(a), Array(b)) }
        XCTAssertTrue(near("abc", "abc"))
        XCTAssertTrue(near("abc", "abd"))
        XCTAssertTrue(near("abc", "ab"))
        XCTAssertTrue(near("abc", "xabc"))
        XCTAssertTrue(near("abc", "abxc"))
        XCTAssertFalse(near("abc", "acb"))
        XCTAssertFalse(near("abc", "a"))
        XCTAssertFalse(near("abc", "xbd"))
        XCTAssertTrue(near("", "a"))
    }

    func testLanguagePick() {
        let supported = ["en-US", "fr-FR", "zh-Hans", "zh-Hant"]
        XCTAssertEqual(VisionInkRecognizer.pickLanguages(preferred: ["en-SG", "zh-Hans-SG"], supported: supported), ["en-US", "zh-Hans"])
        XCTAssertEqual(VisionInkRecognizer.pickLanguages(preferred: ["zh-Hant-TW", "fr-FR"], supported: supported), ["zh-Hant", "fr-FR"])
        XCTAssertEqual(VisionInkRecognizer.pickLanguages(preferred: ["ta-SG"], supported: supported), ["en-US"])
        XCTAssertEqual(VisionInkRecognizer.pickLanguages(preferred: ["en-GB", "en-US"], supported: supported), ["en-US"])
    }
}

import XCTest
@testable import XoppCore

private final class MemoryPrefs: PrefReading {
    var values: [String: String] = [:]
    var fails = false

    func read(_ key: String) throws -> String? {
        if fails { throw PrefError.denied }
        return values[key]
    }

    func write(_ key: String, _ value: String) throws {
        if fails { throw PrefError.denied }
        values[key] = value
    }
}

private enum PrefError: Error { case denied }

/// Port of `ui/prefs.test.ts`.
final class PrefsTests: XCTestCase {
    func testRoundTripsAValueAndFallsBackWhenTheKeyIsMissing() {
        let store = MemoryPrefs()
        XCTAssertEqual(readPref(store, prefToolbarHidden, fallback: "0"), "0")
        writePref(store, prefToolbarHidden, "1")
        XCTAssertEqual(readPref(store, prefToolbarHidden, fallback: "0"), "1")
    }

    func testDefaultsTheEraserToWholeStrokes() {
        XCTAssertEqual(storedEraserMode(""), "stroke")
        XCTAssertEqual(storedEraserMode("nope"), "stroke")
        XCTAssertEqual(storedEraserMode("standard"), "standard")
    }

    func testSwallowsStorageFailures() {
        let store = MemoryPrefs()
        store.fails = true
        XCTAssertEqual(readPref(store, "x", fallback: "fallback"), "fallback")
        writePref(store, "x", "1")
        XCTAssertNil(store.values["x"])
    }

    func testBallIsThePenUntilTheUserPicksOne() {
        XCTAssertEqual(defaultPenType, .ball)
        XCTAssertEqual(storedPenType(nil), .ball)
        XCTAssertEqual(storedPenType(""), .ball)
        XCTAssertEqual(storedPenType("brush"), .ball)
    }

    func testAChosenPenIsKept() {
        XCTAssertEqual(storedPenType("fountain"), .fountain)
        XCTAssertEqual(storedPenType("ball"), .ball)
    }

    func testPenPresetPrefsRoundTripSlotBySlot() {
        XCTAssertEqual(colorToHex(Rgba(r: 255, g: 0, b: 16)), "#ff0010")
        XCTAssertEqual(hexToColor("#ff0010"), Rgba(r: 255, g: 0, b: 16, a: 255))
        XCTAssertNil(hexToColor("red"))
        XCTAssertEqual(storedColor("", fallback: defaultPenPresets.colors[0]), defaultPenPresets.colors[0])
        var edited = defaultPenPresets
        edited.colors[1] = Rgba(r: 255, g: 0, b: 0, a: 255)
        edited.sizes[1] = 1.4
        XCTAssertEqual(storedPresets(presetsToPref(edited), fallback: defaultPenPresets, range: penWidthRange), edited)
        let broken = storedPresets(
            ##"{"colors":["#zzz","#00ff00"],"sizes":[99,2]}"##,
            fallback: defaultPenPresets,
            range: penWidthRange
        )
        XCTAssertEqual(broken.colors[0], defaultPenPresets.colors[0])
        XCTAssertEqual(broken.colors[1], Rgba(r: 0, g: 255, b: 0, a: 255))
        XCTAssertEqual(broken.sizes, [defaultPenPresets.sizes[0], 2, defaultPenPresets.sizes[2]])
        XCTAssertEqual(storedPresets("not json", fallback: defaultPenPresets, range: penWidthRange), defaultPenPresets)
    }

    func testStoredWidthKeepsAFiniteSizeAndRejectsTheRest() {
        XCTAssertEqual(storedWidth("0.85", fallback: 1), 0.85)
        XCTAssertEqual(storedWidth("19.84", fallback: 1), 19.84)
        XCTAssertEqual(storedWidth("", fallback: 8.5), 8.5)
        XCTAssertEqual(storedWidth("0", fallback: 8.5), 8.5)
        XCTAssertEqual(storedWidth("-2", fallback: 8.5), 8.5)
        XCTAssertEqual(storedWidth("100", fallback: 8.5), 8.5)
        XCTAssertEqual(storedWidth("nope", fallback: 8.5), 8.5)
    }
}

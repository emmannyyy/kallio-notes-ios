import Foundation
import XCTest
@testable import XoppCore

/// A `.xopp` from anywhere must not inflate without bound.
final class DecompressionLimitTests: XCTestCase {
    private let tooLarge = XoppFormatError(XoppLimits.tooLargeMessage)

    func testOutputOverTheCapIsRefused() throws {
        let packed = try encodeXopp(Data(repeating: 0, count: 300_000))
        XCTAssertThrowsError(try decodeXopp(packed, maxOutput: 100_000)) { error in
            XCTAssertEqual(error as? XoppFormatError, tooLarge)
        }
    }

    func testOutputExactlyAtTheCapIsAccepted() throws {
        let xml = Data(repeating: 65, count: 200_000)
        let packed = try encodeXopp(xml)
        XCTAssertEqual(try decodeXopp(packed, maxOutput: xml.count), xml)
        XCTAssertThrowsError(try decodeXopp(packed, maxOutput: xml.count - 1))
    }

    func testExtremeExpansionIsRefusedAboveTheRatioFloor() throws {
        // Zeros pack at about 1000:1, far past `maxExpansionRatio`.
        let packed = try encodeXopp(Data(repeating: 0, count: 4_000_000))
        XCTAssertLessThan(packed.count * XoppLimits.maxExpansionRatio, 4_000_000)
        XCTAssertThrowsError(try decodeXopp(packed, maxOutput: 100_000_000, ratioCheckFloor: 1_000_000)) { error in
            XCTAssertEqual(error as? XoppFormatError, tooLarge)
        }
        // Under the floor a very compressible notebook still opens.
        XCTAssertEqual(try decodeXopp(packed).count, 4_000_000)
    }

    func testReaderUsesTheSameMessageAndPublicLimits() {
        XCTAssertEqual(XoppLimits.maxDecompressedBytes, 1024 * 1024 * 1024)
        XCTAssertEqual(XoppLimits.tooLargeMessage, "That notebook is too large to open on this iPad.")
    }
}

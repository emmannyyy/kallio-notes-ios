import AppKit
import XCTest
@testable import KallioMac

final class InkEventMappingTests: XCTestCase {
    func testPointer() {
        XCTAssertEqual(InkEventMapping.pointer(subtype: .tabletPoint, proximityDevice: .pen), .pen)
        XCTAssertEqual(InkEventMapping.pointer(subtype: .tabletPoint, proximityDevice: .eraser), .eraser)
        XCTAssertEqual(InkEventMapping.pointer(subtype: .tabletPoint, proximityDevice: nil), .pen)
        XCTAssertEqual(InkEventMapping.pointer(subtype: .tabletPoint, proximityDevice: .cursor), .mouse)
        XCTAssertEqual(InkEventMapping.pointer(subtype: .mouseEvent, proximityDevice: nil), .mouse)
        // A mouse used while the pen's eraser end hovers over the tablet is still a mouse.
        XCTAssertEqual(InkEventMapping.pointer(subtype: .mouseEvent, proximityDevice: .eraser), .mouse)
    }

    func testPressure() {
        XCTAssertEqual(InkEventMapping.pressure(0.5, pointer: .pen), 0.5)
        XCTAssertNil(InkEventMapping.pressure(0.5, pointer: .mouse))
        XCTAssertNil(InkEventMapping.pressure(0.5, pointer: .eraser))
        XCTAssertEqual(InkEventMapping.pressure(-1, pointer: .pen), 0)
        XCTAssertEqual(InkEventMapping.pressure(2, pointer: .pen), 1)
        XCTAssertNil(InkEventMapping.pressure(.nan, pointer: .pen))
        XCTAssertNil(InkEventMapping.pressure(.infinity, pointer: .pen))
    }

    func testMilliseconds() {
        XCTAssertEqual(InkEventMapping.milliseconds(1.5), 1500)
    }
}

import CoreGraphics
import XCTest
@testable import XoppRender

final class BackdropStoreTests: XCTestCase {
    func testOneBitmapPerPinnedPageAndStaleEpochIsDropped() throws {
        let store = BackdropStore()
        let small = try XCTUnwrap(image(width: 4, height: 4))
        store.setPinnedPages([0])
        let epoch = store.epoch
        for scale in [10, 20, 30, 40, 50] {
            store.store(page: 0, scaleKey: scale, image: small, epoch: epoch)
        }
        XCTAssertEqual(store.count, 1)
        XCTAssertNotNil(store.image(page: 0, scaleKey: 10))
        XCTAssertNotNil(store.image(page: 0, scaleKey: 50))
        XCTAssertNil(store.image(page: 0, scaleKey: 60))

        store.removeAll()
        XCTAssertNotEqual(store.epoch, epoch)
        store.store(page: 0, scaleKey: 1, image: small, epoch: epoch)
        XCTAssertEqual(store.count, 0)
    }

    func testBudgetKeepsPinnedPagesAndDropsTheOldest() throws {
        let store = BackdropStore()
        let big = try XCTUnwrap(image(width: 2048, height: 4096))
        XCTAssertEqual(big.width * big.height * 4, 32 * 1024 * 1024)
        store.setPinnedPages([0, 1])
        let epoch = store.epoch
        for page in 0..<6 {
            store.store(page: page, scaleKey: 1, image: big, epoch: epoch)
        }
        XCTAssertLessThanOrEqual(store.totalBytes, BackdropStore.budgetBytes)
        XCTAssertTrue(store.contains(page: 0))
        XCTAssertTrue(store.contains(page: 1))
        XCTAssertFalse(store.contains(page: 2))
        XCTAssertTrue(store.contains(page: 5))
    }

    private func image(width: Int, height: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}

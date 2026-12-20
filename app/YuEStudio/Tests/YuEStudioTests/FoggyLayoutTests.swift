import XCTest
@testable import YuEStudio

final class FoggyLayoutTests: XCTestCase {
    private let window = CGSize(width: 1_000, height: 700)

    func testSizeIsClampedAndInvalidSizesUseTheDefault() {
        XCTAssertEqual(FoggyLayout.clampSize(FoggyLayout.defaultSize), FoggyLayout.defaultSize)
        XCTAssertEqual(FoggyLayout.clampSize(1), FoggyLayout.minimumSize)
        XCTAssertEqual(FoggyLayout.clampSize(10_000), FoggyLayout.maximumSize)
        XCTAssertEqual(FoggyLayout.clampSize(.nan), FoggyLayout.defaultSize)
        XCTAssertEqual(FoggyLayout.clampSize(.infinity), FoggyLayout.defaultSize)
    }

    func testStoredFractionsPlaceFoggyInsideTheWindow() {
        let leftTop = FoggyLayout.center(x: 0, y: 0, size: 100, in: window)
        XCTAssertEqual(leftTop.x, 50, accuracy: 0.001)
        XCTAssertEqual(leftTop.y, 50, accuracy: 0.001)

        let rightBottom = FoggyLayout.center(x: 1, y: 1, size: 100, in: window)
        XCTAssertEqual(rightBottom.x, 950, accuracy: 0.001)
        XCTAssertEqual(rightBottom.y, 650, accuracy: 0.001)

        // A missing (negative) fraction uses the default top-right spot.
        let unset = FoggyLayout.center(x: -1, y: -1, size: 100, in: window)
        XCTAssertEqual(unset.x, 50 + CGFloat(FoggyLayout.defaultCenterX) * 900, accuracy: 0.001)
        XCTAssertEqual(unset.y, 50 + CGFloat(FoggyLayout.defaultCenterY) * 600, accuracy: 0.001)
    }

    func testFractionsAreClampedAndRoundTrip() {
        let center = CGPoint(x: 200, y: 300)
        let normalized = FoggyLayout.normalizedCenter(for: center, size: 100, in: window)
        XCTAssertEqual(normalized?.x ?? -1, 150.0 / 900.0, accuracy: 0.0001)
        XCTAssertEqual(normalized?.y ?? -1, 250.0 / 600.0, accuracy: 0.0001)

        let restored = FoggyLayout.center(x: Double(normalized?.x ?? 0),
                                          y: Double(normalized?.y ?? 0),
                                          size: 100, in: window)
        XCTAssertEqual(restored.x, center.x, accuracy: 0.001)
        XCTAssertEqual(restored.y, center.y, accuracy: 0.001)

        let farOutside = FoggyLayout.normalizedCenter(for: CGPoint(x: -500, y: 9_000), size: 100, in: window)
        XCTAssertEqual(farOutside?.x, 0)
        XCTAssertEqual(farOutside?.y, 1)
    }

    func testInvalidContainersAndOversizedMascotAreHandled() {
        XCTAssertEqual(FoggyLayout.center(x: 0.5, y: 0.5, size: 100, in: .zero), .zero)
        XCTAssertNil(FoggyLayout.normalizedCenter(for: .zero, size: 100, in: .zero))

        // A mascot larger than the window is centered rather than pushed outside.
        let tiny = CGSize(width: 100, height: 80)
        let center = FoggyLayout.center(x: 1, y: 1, size: 200, in: tiny)
        XCTAssertEqual(center.x, 50, accuracy: 0.001)
        XCTAssertEqual(center.y, 40, accuracy: 0.001)
        XCTAssertEqual(FoggyLayout.normalizedCenter(for: center, size: 200, in: tiny)?.x, 0.5)
        XCTAssertEqual(FoggyLayout.normalizedCenter(for: center, size: 200, in: tiny)?.y, 0.5)
    }
}

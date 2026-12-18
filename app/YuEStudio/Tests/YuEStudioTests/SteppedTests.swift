import XCTest
import SwiftUI
@testable import YuEStudio

final class SteppedTests: XCTestCase {
    func testSnapRoundsToStepAndTidiesBinaryNoise() {
        XCTAssertEqual(snap(3.6, step: 1), 4)
        XCTAssertEqual(snap(3.4, step: 1), 3)
        XCTAssertEqual(snap(1.006, step: 0.01), 1.01)
        XCTAssertEqual(snap(1.23456789, step: 0.000001), 1.234568)
        XCTAssertEqual(snap(0.7, step: 0), 0.7)      // no step: unchanged
    }

    func testSteppedBindingWritesSnappedValue() {
        var value = 0.0
        let binding = Binding(get: { value }, set: { value = $0 })
        stepped(binding, 1).wrappedValue = 3.6
        XCTAssertEqual(value, 4)
    }

    func testSteppedBindingIgnoresSubStepChanges() {
        var value = 4.0
        let binding = Binding(get: { value }, set: { value = $0 })
        stepped(binding, 1).wrappedValue = 4.00001   // still snaps to 4
        XCTAssertEqual(value, 4)
    }

    func testSteppedReadsThrough() {
        var value = 12.0
        let binding = Binding(get: { value }, set: { value = $0 })
        XCTAssertEqual(stepped(binding, 1).wrappedValue, 12)
        value = 13
        XCTAssertEqual(stepped(binding, 1).wrappedValue, 13)
    }
}

import Carbon.HIToolbox
import XCTest
@testable import KachaCore

final class HotKeyTests: XCTestCase {
    func testDefaultHotKeyDisplayAndEquivalents() {
        let combo = HotKeyCombo.defaultCapture
        XCTAssertEqual(combo.displayString, "⇧⌘2")
        XCTAssertEqual(combo.keyEquivalentString, "2")
        XCTAssertTrue(combo.appKitModifiers.contains(.command))
        XCTAssertTrue(combo.appKitModifiers.contains(.shift))
    }
}

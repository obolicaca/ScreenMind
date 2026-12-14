import ScreenMindCore
import XCTest

final class ScreenMindCoreTests: XCTestCase {
    func testDefaultHotkeyActions() {
        XCTAssertEqual(HotkeyAction.allCases.count, 6)
        XCTAssertEqual(HotkeyAction.captureArea.defaultShortcutDescription, "⇧⌘A")
        XCTAssertEqual(HotkeyAction.askActiveWindow.defaultShortcutDescription, "⌥⌘A")
    }
}

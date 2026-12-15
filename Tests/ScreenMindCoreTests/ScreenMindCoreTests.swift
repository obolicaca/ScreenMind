import ScreenMindCore
import Testing

@Suite("ScreenMindCore Baseline")
struct ScreenMindCoreTests {
    @Test("Default hotkey actions match finalized 8 Carbon hotkeys")
    func defaultHotkeyActions() {
        #expect(HotkeyAction.allCases.count == 8)
        #expect(HotkeyAction.captureArea.defaultShortcutDescription == "⇧⌘A")
        #expect(HotkeyAction.askActiveWindow.defaultShortcutDescription == "⌥⌘A")
        #expect(HotkeyAction.togglePins.defaultShortcutDescription == "⌥⌘P")
        #expect(HotkeyAction.repeatLastCapture.defaultShortcutDescription == "⌃⇧⌘A")
        #expect(HotkeyAction.colorPicker.defaultShortcutDescription == "⌃⌘C")
    }
}

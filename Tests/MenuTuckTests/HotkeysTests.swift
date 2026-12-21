import Carbon.HIToolbox
import XCTest
@testable import MenuTuck

@MainActor final class HotkeysTests: XCTestCase {
    func testBindRebindAndUnbind() {
        let mods = UInt32(controlKey | optionKey | shiftKey | cmdKey)
        XCTAssertTrue(Hotkeys.set(99, keyCode: UInt32(kVK_F19), modifiers: mods))
        XCTAssertTrue(Hotkeys.set(99, keyCode: UInt32(kVK_F19), modifiers: mods), "same combo is a no-op")
        XCTAssertTrue(Hotkeys.set(99, keyCode: UInt32(kVK_F18), modifiers: mods), "rebinding releases the old combo")
        XCTAssertTrue(Hotkeys.set(98, keyCode: UInt32(kVK_F19), modifiers: mods), "the old combo is free again")
        XCTAssertTrue(Hotkeys.set(99, keyCode: nil))
        XCTAssertTrue(Hotkeys.set(98, keyCode: nil))
    }

    func testShortcutLabelAndPlistRoundTrip() {
        XCTAssertEqual(Shortcut.defaultToggle.label, "⌃⌥M")
        let all = Shortcut(keyCode: UInt32(kVK_F5), modifiers: UInt32(cmdKey | shiftKey | controlKey | optionKey), key: "F5")
        XCTAssertEqual(all.label, "⌃⌥⇧⌘F5")
        XCTAssertEqual(Shortcut(plist: all.plist), all)
        XCTAssertNil(Shortcut(plist: ["keyCode": 1]))
        XCTAssertNil(Shortcut(plist: ["keyCode": -1, "modifiers": 0, "key": "M"]))
        XCTAssertNil(Shortcut(plist: ["keyCode": 46, "modifiers": -5, "key": "M"]))
    }

    func testPauseAndResumeHotkeys() {
        let mods = UInt32(controlKey | optionKey | shiftKey | cmdKey)
        XCTAssertTrue(Hotkeys.set(97, keyCode: UInt32(kVK_F17), modifiers: mods))
        Hotkeys.setPaused(true)
        Hotkeys.setPaused(false)
        XCTAssertTrue(Hotkeys.set(97, keyCode: nil))
    }
}

import XCTest
@testable import MenuTuck

@MainActor final class LayoutFileTests: XCTestCase {
    func testParseKeepsKnownSectionsOnly() throws {
        let json = #"{"alwaysHiddenEnabled": true, "sections": {"a": "hidden", "b": "alwaysHidden", "c": "bogus"}}"#
        let layout = try Preferences.parseLayout(Data(json.utf8))
        XCTAssertEqual(layout, .init(sections: ["a": "hidden", "b": "alwaysHidden"], alwaysHiddenEnabled: true))
    }

    func testParseRejectsOtherJSON() {
        XCTAssertThrowsError(try Preferences.parseLayout(Data(#"{"foo": 1}"#.utf8)))
    }

    func testParseKeepsPinnedAndHandlesMissingPinned() throws {
        let legacy = try Preferences.parseLayout(Data(#"{"alwaysHiddenEnabled": false, "sections": {"a": "hidden"}}"#.utf8))
        XCTAssertNil(legacy.pinned)

        let withPinned = try Preferences.parseLayout(
            Data(#"{"alwaysHiddenEnabled": true, "sections": {"a": "hidden"}, "pinned": ["a", "", "b"]}"#.utf8)
        )
        XCTAssertEqual(withPinned.pinned, ["a", "b"])
    }
}

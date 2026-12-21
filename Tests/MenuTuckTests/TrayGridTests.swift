import XCTest
@testable import MenuTuck

@MainActor final class TrayGridTests: XCTestCase {
    private func item(_ name: String, _ section: MenuSection, detail: String = "", pid: pid_t = 1) -> MenuBarItem {
        MenuBarItem(id: name, pid: pid, childIndex: 0, appName: name, bundleID: nil, detail: detail,
                    frame: .zero, isFromAX: true, section: section)
    }

    func testNotRunningAppsComeLast() {
        let items = [item("Off", .hidden, pid: 0), item("AH", .alwaysHidden), item("On", .hidden)]
        XCTAssertEqual(TrayGrid.tiles(from: items, query: "").map(\.appName), ["On", "AH", "Off"])
    }

    func testMostOpenedComeFirstButRunningStillLeads() {
        let items = [item("A", .hidden), item("B", .alwaysHidden), item("C", .hidden), item("Off", .hidden, pid: 0)]
        let counts = ["B": 5, "C": 2, "Off": 9]
        XCTAssertEqual(TrayGrid.tiles(from: items, query: "", openCounts: counts).map(\.appName), ["B", "C", "A", "Off"])
    }

    func testPinnedLeadEvenWhenNotRunning() {
        let items = [item("A", .hidden), item("B", .hidden), item("Off", .hidden, pid: 0)]
        let tiles = TrayGrid.tiles(from: items, query: "", openCounts: ["A": 5], pinned: ["Off", "B"])
        XCTAssertEqual(tiles.map(\.appName), ["B", "Off", "A"])
    }

    func testTilesListHiddenThenAlwaysHiddenAndFilter() {
        let items = [item("A", .alwaysHidden), item("B", .visible), item("C", .hidden), item("D", .hidden, detail: "Battery 80%")]
        XCTAssertEqual(TrayGrid.tiles(from: items, query: "").map(\.appName), ["C", "D", "A"])
        XCTAssertEqual(TrayGrid.tiles(from: items, query: "battery").map(\.appName), ["D"])
        XCTAssertEqual(TrayGrid.tiles(from: items, query: "b"), TrayGrid.tiles(from: items, query: "battery"), "visible items never show")
    }

    func testUnderNotchFindsOnlyVisibleItemsInTheGap() {
        func at(_ name: String, _ x: CGFloat, _ section: MenuSection = .visible) -> MenuBarItem {
            MenuBarItem(id: name, pid: 1, childIndex: 0, appName: name, bundleID: nil, detail: "",
                        frame: CGRect(x: x, y: 0, width: 20, height: 24), isFromAX: true, section: section)
        }
        let items = [at("Left", 600), at("Covered", 760), at("TuckedCovered", 780, .hidden), at("Right", 900)]
        XCTAssertEqual(ItemsModel.underNotch(items, notch: 700...850).map(\.appName), ["Covered"])
    }

    func testUnderNotchIgnoresOtherDisplaysAndOffscreenItems() {
        func at(_ name: String, _ x: CGFloat, _ y: CGFloat) -> MenuBarItem {
            MenuBarItem(id: name, pid: 1, childIndex: 0, appName: name, bundleID: nil, detail: "",
                        frame: CGRect(x: x, y: y, width: 20, height: 24), isFromAX: true, section: .visible)
        }
        let items = [at("NotchBar", 760, 0), at("LowerDisplay", 760, 1080), at("Offscreen", 760, 1770)]
        XCTAssertEqual(ItemsModel.underNotch(items, notch: 700...850, barY: 0...38).map(\.appName), ["NotchBar"])
        XCTAssertEqual(ItemsModel.underNotch(items, notch: 700...850).map(\.appName), ["NotchBar"])
    }

    func testArrowsMoveInTheGridAndStopAtEdges() {
        XCTAssertEqual(TrayGrid.move(0, keyCode: 124, count: 7), 1)
        XCTAssertEqual(TrayGrid.move(0, keyCode: 123, count: 7), 0)
        XCTAssertEqual(TrayGrid.move(1, keyCode: 125, count: 7), 5, "7 tiles lay out 4 + 3")
        XCTAssertEqual(TrayGrid.move(3, keyCode: 125, count: 7), 3, "no tile below")
        XCTAssertEqual(TrayGrid.move(6, keyCode: 126, count: 7), 2)
        XCTAssertEqual(TrayGrid.move(7, keyCode: 123, count: 3), 1, "out-of-bounds selection clamps before moving")
        XCTAssertEqual(TrayGrid.move(5, keyCode: 124, count: 0), 0)
    }

    func testPrintableFilterInputRejectsControlAndFunctionKeys() {
        XCTAssertTrue(TrayGrid.isPrintableFilterInput("a"))
        XCTAssertTrue(TrayGrid.isPrintableFilterInput("1"))
        XCTAssertFalse(TrayGrid.isPrintableFilterInput(""))
        XCTAssertFalse(TrayGrid.isPrintableFilterInput("\u{001B}"))
        XCTAssertFalse(TrayGrid.isPrintableFilterInput("\u{F704}"))
        XCTAssertFalse(TrayGrid.isPrintableFilterInput("\u{F728}"))
        XCTAssertFalse(TrayGrid.isPrintableFilterInput("\u{F729}"))
    }

    func testColumnsFillOneRowThenBalance() {
        XCTAssertEqual([0, 1, 4, 6, 7, 12, 13, 19].map(TrayGrid.columns(for:)), [1, 1, 4, 6, 4, 6, 5, 5])
    }

    func testNeighborColumnStopsAtEdgesAndFoldsAlwaysHidden() {
        let three: [MenuSection] = [.alwaysHidden, .hidden, .visible]
        XCTAssertEqual(ItemsModel.neighbor(of: .hidden, step: -1, in: three), .alwaysHidden)
        XCTAssertEqual(ItemsModel.neighbor(of: .hidden, step: 1, in: three), .visible)
        XCTAssertNil(ItemsModel.neighbor(of: .visible, step: 1, in: three))
        XCTAssertNil(ItemsModel.neighbor(of: .alwaysHidden, step: -1, in: three))
        XCTAssertEqual(ItemsModel.neighbor(of: .alwaysHidden, step: 1, in: [.hidden, .visible]), .visible, "shows as Hidden")
    }

    func testOptionArrowsIgnoreNumericPadAndFunctionFlags() {
        let arrow: NSEvent.ModifierFlags = [.option, .numericPad, .function]
        XCTAssertEqual(ItemsModel.moveStep(keyCode: 123, flags: arrow), -1)
        XCTAssertEqual(ItemsModel.moveStep(keyCode: 124, flags: arrow), 1)
        XCTAssertEqual(ItemsModel.moveStep(keyCode: 124, flags: [.option, .shift, .function]), 0)
        XCTAssertEqual(ItemsModel.moveStep(keyCode: 125, flags: arrow), 0)
    }

    func testBadgeText() {
        XCTAssertEqual(["3", "99", "150", "!", "New!"].map(TrayGrid.badgeText), ["3", "99", "99+", "!", "New"])
    }
}

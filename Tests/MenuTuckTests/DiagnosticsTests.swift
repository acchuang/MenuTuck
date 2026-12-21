import XCTest
@testable import MenuTuck

@MainActor final class DiagnosticsTests: XCTestCase {
    private func report(os: OperatingSystemVersion, error: String? = nil) -> String {
        Diagnostics.report(
            appVersion: "1.0", os: os, osBuild: "Build X", hiderSupported: true, lacksCertificate: false,
            trusted: true, state: .collapsed, layout: nil, hiddenBundleIDs: ["b.app", "a.app"],
            lastActivationError: error
        )
    }

    func testVerifiedVersionIsMarked() {
        XCTAssertTrue(report(os: .init(majorVersion: 27, minorVersion: 2, patchVersion: 0)).contains("macOS 27.2 (Build X), verified"))
        XCTAssertTrue(report(os: .init(majorVersion: 27, minorVersion: 0, patchVersion: 1)).contains("27.0.1 (Build X), verified"))
    }

    func testUnknownVersionIsUntested() {
        XCTAssertTrue(report(os: .init(majorVersion: 27, minorVersion: 3, patchVersion: 0)).contains("untested"))
    }

    func testHiddenAppsSortedAndErrorShown() {
        let text = report(os: .init(majorVersion: 27, minorVersion: 2, patchVersion: 0), error: "boom")
        XCTAssertTrue(text.contains("Hidden apps (2): a.app, b.app"))
        XCTAssertTrue(text.contains("Last hide error: boom"))
    }
}

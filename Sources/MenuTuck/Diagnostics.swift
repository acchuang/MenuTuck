import AppKit

/// Plain-text state dump for bug reports. The private menu bar API can break on any macOS
/// update, and from the outside that only looks like "icons don't hide".
enum Diagnostics {
    /// macOS versions where hiding was checked by hand. Keep in sync with AGENTS.md.
    static let verifiedVersions: Set<String> = ["27.0.1", "27.2"]

    static func versionString(_ v: OperatingSystemVersion) -> String {
        v.patchVersion == 0 ? "\(v.majorVersion).\(v.minorVersion)" : "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    static func report(
        appVersion: String,
        os: OperatingSystemVersion,
        osBuild: String,
        hiderSupported: Bool,
        lacksCertificate: Bool,
        trusted: Bool,
        state: BarState,
        layout: DividerLayout?,
        hiddenBundleIDs: Set<String>,
        lastActivationError: String?
    ) -> String {
        let osVersion = versionString(os)
        let tested = verifiedVersions.contains(osVersion) ? "verified" : "untested"
        let layoutText = layout.map { l in
            "toggle \(NSStringFromRect(l.toggle))" + (l.alwaysHidden.map { ", ‖ \(NSStringFromRect($0))" } ?? "")
        } ?? "unavailable"
        return """
        MenuTuck \(appVersion)
        macOS \(osVersion) (\(osBuild)), \(tested)
        MenuBarClientCore: \(hiderSupported ? "available" : "missing")
        Signed with certificate: \(lacksCertificate ? "no" : "yes")
        Accessibility: \(trusted ? "granted" : "not granted")
        State: \(state.label)
        Dividers: \(layoutText)
        Hidden apps (\(hiddenBundleIDs.count)): \(hiddenBundleIDs.sorted().joined(separator: ", "))
        Last hide error: \(lastActivationError ?? "none")
        """
    }

    static func current(sections: SectionController, model: ItemsModel) -> String {
        let info = ProcessInfo.processInfo
        let build = info.operatingSystemVersionString.split(separator: "(").last.map { $0.dropLast() }.map(String.init) ?? "?"
        return report(
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev build",
            os: info.operatingSystemVersion,
            osBuild: build,
            hiderSupported: MenuBarHider.shared.isSupported,
            lacksCertificate: MenuBarHider.lacksCertificate,
            trusted: model.isTrusted,
            state: sections.state,
            layout: sections.layout(),
            hiddenBundleIDs: MenuBarHider.shared.currentlyHiddenBundleIDs,
            lastActivationError: MenuBarHider.shared.lastActivationError
        )
    }
}

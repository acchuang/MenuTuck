import AppKit
import Foundation
import os
import Security

@objc private protocol MBAssessmentModeConfigurationProtocol: NSObjectProtocol {
    init(allowedSystemItems: [NSNumber], allowedBundleIdentifiers: [String])
}

@objc private protocol MBAssessmentModeAssertionProtocol: NSObjectProtocol {
    init()
    func activate(withConfiguration config: AnyObject, completionHandler: @escaping (NSError?) -> Void)
    func invalidate()
}

/// Uses the private `MenuBarClientCore` visibility restriction assertion to hide and reveal
/// menu bar icons in place based on MenuTuck's divider sections. Tested on macOS 27.0.1 and 27.2 only.
final class MenuBarHider {
    static let shared = MenuBarHider()

    private static let log = Logger(subsystem: "com.acchuang.MenuTuck", category: "MenuBarHider")

    private let configType: MBAssessmentModeConfigurationProtocol.Type?
    private let assertionType: MBAssessmentModeAssertionProtocol.Type?
    private var activeAssertion: MBAssessmentModeAssertionProtocol?

    /// Bundle identifiers currently hidden by the active assertion.
    private(set) var currentlyHiddenBundleIDs = Set<String>()
    private var currentlyAllowedBundleIDs = Set<String>()
    /// The last `activate` failure, for Copy Diagnostics. Cleared on the next success.
    private(set) var lastActivationError: String?

    /// All `MBSystemItemIdentifier` raw values (0...15).
    private let allSystemItems: [NSNumber] = (0...15).map { NSNumber(value: $0) }

    var isSupported: Bool {
        configType != nil && assertionType != nil
    }

    /// MenuBarAgent resolves no bundle ID for an ad-hoc signed or unsigned app, so the allowlist
    /// misses MenuTuck and its own toggle and dividers draw blank while icons are hidden.
    static let lacksCertificate: Bool = {
        var code: SecCode?
        var staticCode: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return false }
        let status = SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
        if status == errSecCSUnsigned { return true }
        guard status == errSecSuccess, let dict = info as? [String: Any] else { return false }
        return (dict[kSecCodeInfoCertificates as String] as? [Any])?.isEmpty ?? true
    }()

    private init() {
        _ = dlopen("/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore", RTLD_NOW)
        // Private API: confirm every selector we call exists, so a changed signature
        // disables hiding instead of crashing on an unrecognized selector.
        let cfgClass: AnyClass? = NSClassFromString("MBAssessmentModeConfiguration")
        let assClass: AnyClass? = NSClassFromString("MBAssessmentModeAssertion")
        if let cfgClass, let assClass,
           class_respondsToSelector(cfgClass, NSSelectorFromString("initWithAllowedSystemItems:allowedBundleIdentifiers:")),
           class_respondsToSelector(assClass, #selector(MBAssessmentModeAssertionProtocol.activate(withConfiguration:completionHandler:))),
           class_respondsToSelector(assClass, #selector(MBAssessmentModeAssertionProtocol.invalidate)) {
            configType = unsafeBitCast(cfgClass, to: MBAssessmentModeConfigurationProtocol.Type.self)
            assertionType = unsafeBitCast(assClass, to: MBAssessmentModeAssertionProtocol.Type.self)
            if Self.lacksCertificate {
                Self.log.warning("Running ad-hoc signed or unsigned; MenuTuck's own menu bar items will be blank while icons are hidden. Sign with a certificate (scripts/build-app.sh).")
            }
        } else {
            Self.log.error("MenuBarClientCore unusable (configuration class: \(cfgClass != nil), assertion class: \(assClass != nil), or a selector changed); hiding disabled")
            configType = nil
            assertionType = nil
        }
    }

    /// Hides the given set of bundle identifiers from the menu bar while keeping all other running apps visible.
    func apply(hiddenBundleIDs: Set<String>, force: Bool = false, completion: ((Bool) -> Void)? = nil) {
        guard let configType, let assertionType else {
            completion?(false)
            return
        }

        let cleanHidden = hiddenBundleIDs.subtracting([
            Bundle.main.bundleIdentifier ?? "com.acchuang.MenuTuck",
            "com.acchuang.MenuTuck",
            "MenuTuck",
            "com.apple.MenuBarAgent",
            "com.apple.controlcenter",
            "com.apple.systemuiserver",
            "com.apple.screencaptureui",
        ])

        guard !cleanHidden.isEmpty else {
            showAll()
            completion?(true)
            return
        }

        var allowedBundles = Set(
            NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        )
        allowedBundles.insert(Bundle.main.bundleIdentifier ?? "com.acchuang.MenuTuck")
        allowedBundles.insert("com.acchuang.MenuTuck")
        allowedBundles.subtract(cleanHidden)

        if !force,
           activeAssertion != nil,
           cleanHidden == currentlyHiddenBundleIDs,
           allowedBundles == currentlyAllowedBundleIDs {
            completion?(true)
            return
        }

        currentlyHiddenBundleIDs = cleanHidden
        currentlyAllowedBundleIDs = allowedBundles

        // System item 4 is `keyboard` (com.apple.TextInputMenuAgent).
        let allowedSys: [NSNumber]
        if cleanHidden.contains("com.apple.TextInputMenuAgent") {
            allowedSys = allSystemItems.filter { $0.intValue != 4 }
        } else {
            allowedSys = allSystemItems
        }

        let config = configType.init(
            allowedSystemItems: allowedSys,
            allowedBundleIdentifiers: Array(allowedBundles)
        )

        // Always invalidate the previous assertion before activating a new one so MenuBarAgent
        // does not keep an older VisibilityRestrictionXPCServer session alive.
        let previousAssertion = activeAssertion
        activeAssertion = nil
        previousAssertion?.invalidate()

        let newAssertion = assertionType.init()
        activeAssertion = newAssertion
        newAssertion.activate(withConfiguration: config) { [weak self] error in
            DispatchQueue.main.async {
                if let error {
                    // A superseded assertion was invalidated on purpose; its error says nothing about current state.
                    guard let self, self.activeAssertion === newAssertion else {
                        completion?(false)
                        return
                    }
                    Self.log.error("MBAssessmentModeAssertion activate failed: \(error.localizedDescription, privacy: .public)")
                    self.lastActivationError = "\(error.domain) \(error.code): \(error.localizedDescription)"
                    // Forget the failed activation so the next apply() retries and callers don't treat these apps as hidden.
                    self.activeAssertion = nil
                    self.currentlyHiddenBundleIDs.removeAll()
                    self.currentlyAllowedBundleIDs.removeAll()
                    newAssertion.invalidate()
                    completion?(false)
                } else {
                    if self?.activeAssertion === newAssertion { self?.lastActivationError = nil }
                    completion?(true)
                }
            }
        }
    }

    /// Restores all hidden menu bar icons.
    func showAll() {
        currentlyHiddenBundleIDs.removeAll()
        currentlyAllowedBundleIDs.removeAll()
        let previousAssertion = activeAssertion
        activeAssertion = nil
        previousAssertion?.invalidate()
    }
}

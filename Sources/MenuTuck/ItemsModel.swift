import AppKit
import ApplicationServices

/// Data for the "Menu Bar Items" settings tab: scan, classify by dividers, move across dividers, and trigger.
final class ItemsModel: ObservableObject {
    @Published private(set) var items: [MenuBarItem] = []
    @Published private(set) var isBusy = false
    @Published private(set) var isTrusted = AXIsProcessTrusted()
    @Published var searchQuery = ""
    @Published var lastError: String?
    @Published private(set) var didJustSync = false

    private weak var controller: SectionController?
    private let prefs = Preferences.shared
    private var cachedByID: [String: MenuBarItem] = [:]
    private var syncFeedbackWorkItem: DispatchWorkItem?
    private var activeScans = 0
    private var fullScanGeneration: UInt64 = 0

    init(controller: SectionController) {
        self.controller = controller
    }

    func dismissError() {
        lastError = nil
    }

    func items(in section: MenuSection) -> [MenuBarItem] {
        items.filter { item in
            let effective = (item.section == .alwaysHidden && !prefs.alwaysHiddenEnabled) ? .hidden : item.section
            return effective == section && item.matches(searchQuery)
        }
    }

    /// Live items plus tucked apps that aren't running, which the Tray shows as grey tiles.
    var trayCandidates: [MenuBarItem] {
        let listed = Set(items.map(\.storageKey))
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let offline = prefs.bundleIDs(in: [.hidden, .alwaysHidden]).subtracting(listed).subtracting(running).sorted()
            .compactMap { id -> MenuBarItem? in
                guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
                return MenuBarItem(
                    id: "offline:\(id)", pid: 0, childIndex: 0,
                    appName: url.deletingPathExtension().lastPathComponent, bundleID: id,
                    detail: "Not running", frame: .zero, isFromAX: false,
                    section: prefs.sectionOverride(for: id) ?? .hidden
                )
            }
        return items + offline
    }

    /// Visible items macOS draws nowhere because the notch covers them.
    var underNotch: [MenuBarItem] {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        var seenIDs = Set<String>()
        var result: [MenuBarItem] = []
        for screen in NSScreen.screens where screen.safeAreaInsets.top > 0 {
            guard let left = screen.auxiliaryTopLeftArea,
                  let right = screen.auxiliaryTopRightArea,
                  left.maxX <= right.minX else { continue }
            let barTop = primaryHeight - screen.frame.maxY
            let barHeight = max(36, screen.frame.maxY - screen.visibleFrame.maxY)
            for item in Self.underNotch(items, notch: left.maxX...right.minX, barY: barTop...(barTop + barHeight)) {
                if seenIDs.insert(item.id).inserted {
                    result.append(item)
                }
            }
        }
        return result
    }

    static func underNotch(
        _ items: [MenuBarItem],
        notch: ClosedRange<CGFloat>,
        barY: ClosedRange<CGFloat>? = nil
    ) -> [MenuBarItem] {
        items.filter { item in
            guard item.section == .visible, item.isFromAX, item.frame.width > 0,
                  notch.contains(item.frame.midX) else { return false }
            if let barY { return barY.contains(item.frame.midY) }
            return item.frame.isOnMenuBar
        }
    }

    // MARK: - Permission

    func checkTrust() {
        isTrusted = AXIsProcessTrusted()
    }

    func requestTrust() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        isTrusted = AXIsProcessTrustedWithOptions(options)
        if !isTrusted,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Scan

    /// Synchronously scans live AX positions right before collapsing the menu bar so any `⌘`-drags
    /// performed while expanded take effect immediately before `MenuBarHider` hides the items.
    func syncBeforeCollapse() {
        guard AXIsProcessTrusted(), let layout = controller?.layout(), layout.toggle.width > 0 else { return }
        // Known item owners only: a full scan here stalls the main thread. New apps arrive via refresh().
        let knownPIDs = Set(cachedByID.values.map(\.pid))
        let found = MenuBarScanner.scan(onlyPIDs: knownPIDs.isEmpty ? nil : knownPIDs)
        let ahEnabled = prefs.alwaysHiddenEnabled
        var excluded = MenuBarHider.shared.currentlyHiddenBundleIDs
        if let temp = controller?.temporaryRevealBundleID {
            excluded.insert(temp)
        }

        for scanned in found where !excluded.contains(scanned.storageKey) && scanned.frame.isOnMenuBar {
            let key = scanned.storageKey
            let wasAlwaysHidden = prefs.sectionOverride(for: key) == .alwaysHidden
                || prefs.lastPhysicalSection(for: key) == .alwaysHidden
            let detected = Self.sectionFromFrame(
                scanned.frame, layout: layout, alwaysHiddenEnabled: ahEnabled, preserveAlwaysHidden: wasAlwaysHidden
            )
            if let section = reassign(key, detected: detected) {
                for idx in items.indices where items[idx].storageKey == key {
                    items[idx].section = section
                    cachedByID[items[idx].id]?.section = section
                }
            }
        }
    }

    /// Scans menu bar items and classifies them relative to MenuTuck's dividers.
    /// - Parameter syncFromDividers: When `true` (when clicking "Rescan Menu Bar"), forces all saved
    ///   section overrides to match the current physical divider positions.
    /// - Parameter onlyPIDs: Scans just these processes; everything else keeps its current entry.
    func refresh(syncFromDividers: Bool = false, onlyPIDs: Set<pid_t>? = nil) {
        checkTrust()
        let layout = controller?.layout()
        let currentlyHidden = MenuBarHider.shared.currentlyHiddenBundleIDs
        let ahEnabled = prefs.alwaysHiddenEnabled
        activeScans += 1
        isBusy = true
        if onlyPIDs == nil {
            fullScanGeneration += 1
        }
        let scanGen = fullScanGeneration

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = MenuBarScanner.scan(onlyPIDs: onlyPIDs)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                defer {
                    self.activeScans = max(0, self.activeScans - 1)
                    self.isBusy = self.activeScans > 0
                }
                if onlyPIDs == nil, scanGen != self.fullScanGeneration {
                    return
                }
                let runningPIDs = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
                self.cachedByID = self.cachedByID.filter { runningPIDs.contains($0.value.pid) }
                for item in found {
                    self.cachedByID[item.id] = item
                }
                let current = Dictionary(self.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                var excluded = currentlyHidden
                if let temp = self.controller?.temporaryRevealBundleID {
                    excluded.insert(temp)
                }

                let merged = Array(self.cachedByID.values).sorted { $0.frame.minX < $1.frame.minX }
                self.items = merged.map { item in
                    // Unscanned frames are stale; classifying them against moved dividers would misfile them.
                    if let onlyPIDs, !onlyPIDs.contains(item.pid), let existing = current[item.id] { return existing }
                    var item = item
                    let key = item.storageKey
                    let isHiddenByAssertion = excluded.contains(key)
                    let hasLiveFrame = item.isFromAX && !isHiddenByAssertion && item.frame.isOnMenuBar

                    if hasLiveFrame, let layout, layout.toggle.width > 0 {
                        let wasAlwaysHidden = self.prefs.sectionOverride(for: key) == .alwaysHidden
                            || self.prefs.lastPhysicalSection(for: key) == .alwaysHidden
                        let detected = Self.sectionFromFrame(
                            item.frame, layout: layout, alwaysHiddenEnabled: ahEnabled, preserveAlwaysHidden: wasAlwaysHidden
                        )
                        item.section = self.reassign(key, detected: detected, force: syncFromDividers)
                            ?? self.prefs.sectionOverride(for: key) ?? detected
                    } else if let saved = self.prefs.sectionOverride(for: key) {
                        item.section = saved
                    } else {
                        // No frame to classify (no Accessibility access, or off the bar). Saved, so that
                        // changing "New apps go to" later only affects apps that show up after the change.
                        item.section = self.prefs.newAppSection ?? .visible
                        self.prefs.setSectionOverride(item.section, for: key)
                    }
                    return item
                }
                if syncFromDividers {
                    self.syncFeedbackWorkItem?.cancel()
                    self.didJustSync = true
                    let work = DispatchWorkItem { [weak self] in
                        self?.didJustSync = false
                    }
                    self.syncFeedbackWorkItem = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
                }
                self.controller?.apply()
            }
        }
    }

    /// Records where an item physically sits and saves a new assignment if it needs one.
    /// Returns nil when the saved assignment stands.
    private func reassign(_ key: String, detected: MenuSection, force: Bool = false) -> MenuSection? {
        let section = Self.newAssignment(
            detected: detected,
            saved: prefs.sectionOverride(for: key),
            lastPhysical: prefs.lastPhysicalSection(for: key),
            newAppSection: prefs.newAppSection,
            force: force
        )
        prefs.setLastPhysicalSection(detected, for: key)
        if let section { prefs.setSectionOverride(section, for: key) }
        return section
    }

    /// An item is reassigned when the user asks for a full divider sync, when it is new, or when it
    /// crossed a divider since it was last seen this launch. A first sighting only sets the baseline:
    /// after a relaunch MenuBarAgent can put the dividers somewhere else, which is not a user drag.
    static func newAssignment(
        detected: MenuSection,
        saved: MenuSection?,
        lastPhysical: MenuSection?,
        newAppSection: MenuSection?,
        force: Bool
    ) -> MenuSection? {
        if force { return detected }
        guard let lastPhysical else { return saved == nil ? newAppSection ?? detected : nil }
        return lastPhysical != detected || saved == nil ? detected : nil
    }

    static func sectionFromFrame(
        _ frame: CGRect,
        layout: DividerLayout,
        alwaysHiddenEnabled: Bool,
        preserveAlwaysHidden: Bool = false
    ) -> MenuSection {
        if frame.midX >= layout.toggle.midX { return .visible }
        if alwaysHiddenEnabled {
            if let ah = layout.alwaysHidden, ah.width > 0, ah.midX < layout.toggle.minX {
                return frame.midX < ah.midX ? .alwaysHidden : .hidden
            }
            if preserveAlwaysHidden { return .alwaysHidden }
        }
        return .hidden
    }

    // MARK: - Trigger

    func trigger(_ item: MenuBarItem) {
        guard item.isRunning else { return launchAndOpen(item) }
        prefs.recordOpen(item.storageKey)
        checkTrust()
        guard isTrusted else {
            requestTrust()
            lastError = "Grant Accessibility access to remotely click menu bar icons."
            return
        }
        lastError = nil

        guard let controller else {
            pressWithRetry(item, delays: [0, 0.08])
            return
        }

        let isAlreadyVisible = item.section == .visible
            || controller.state == .showAll
            || (controller.state == .expanded && item.section == .hidden)

        if isAlreadyVisible {
            pressWithRetry(item, delays: [0, 0.08])
        } else if let bid = item.bundleID {
            controller.revealTemporarily(bundleID: bid, pid: item.pid) { [weak self] _ in
                self?.pressWithRetry(item, delays: [0.06, 0.12, 0.22])
            }
        } else {
            let targetState: BarState = (item.section == .alwaysHidden && prefs.alwaysHiddenEnabled) ? .showAll : .expanded
            controller.set(targetState)
            pressWithRetry(item, delays: [0.12, 0.20])
        }
    }

    private func pressWithRetry(_ item: MenuBarItem, delays: [TimeInterval]) {
        guard let delay = delays.first else {
            lastError = "Could not open \(item.appName) via Accessibility."
            return
        }
        let remaining = Array(delays.dropFirst())
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay) { [weak self] in
            if MenuBarScanner.press(item) {
                return
            }
            DispatchQueue.main.async {
                self?.pressWithRetry(item, delays: remaining)
            }
        }
    }

    private func launchAndOpen(_ item: MenuBarItem) {
        guard let url = item.appURL else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: config) { [weak self] app, error in
            DispatchQueue.main.async {
                if let error {
                    self?.lastError = "Could not launch \(item.appName): \(error.localizedDescription)"
                } else if let pid = app?.processIdentifier {
                    self?.openWhenListed(item.storageKey, pid: pid, tries: 10)
                }
            }
        }
    }

    /// A freshly launched app takes a moment to put up its status item. Scans only that app.
    private func openWhenListed(_ key: String, pid: pid_t, tries: Int) {
        if let live = items.first(where: { $0.storageKey == key && $0.pid == pid }) { return trigger(live) }
        guard tries > 0, NSRunningApplication(processIdentifier: pid) != nil else { return }
        refresh(onlyPIDs: [pid])
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.openWhenListed(key, pid: pid, tries: tries - 1)
        }
    }

    // MARK: - Move

    func move(_ item: MenuBarItem, to target: MenuSection) {
        move([item], to: target)
    }

    /// One `apply()` for the whole batch. Safe mid-scan: refresh() reads the saved override when it lands.
    func move(_ moving: [MenuBarItem], to target: MenuSection) {
        let keys = Set(moving.filter { $0.section != target }.map(\.storageKey))
        guard !keys.isEmpty else { return }
        lastError = nil
        prefs.setSectionOverrides(target, for: keys)

        for idx in items.indices where keys.contains(items[idx].storageKey) {
            items[idx].section = target
            cachedByID[items[idx].id]?.section = target
        }

        controller?.apply()
    }

    /// The column `step` places away from where `section` shows, or nil at the edge.
    /// Always Hidden shows under Hidden while that column is off.
    static func neighbor(of section: MenuSection, step: Int, in columns: [MenuSection]) -> MenuSection? {
        let shown = columns.contains(section) ? section : .hidden
        guard let index = columns.firstIndex(of: shown), columns.indices.contains(index + step) else { return nil }
        return columns[index + step]
    }

    /// ⌥← = -1, ⌥→ = 1, else 0. Arrow keys also carry .numericPad and .function, so only compare the real modifiers.
    static func moveStep(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> Int {
        guard flags.intersection([.command, .option, .control, .shift]) == .option else { return 0 }
        return keyCode == 123 ? -1 : keyCode == 124 ? 1 : 0
    }
}

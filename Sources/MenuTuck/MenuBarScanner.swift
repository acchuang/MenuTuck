import AppKit
import ApplicationServices

nonisolated extension CGRect {
    static func screenMenuBarBands(screens: [NSScreen] = NSScreen.screens) -> [CGRect] {
        guard let primaryHeight = screens.first?.frame.height else { return [] }
        return screens.map { screen in
            let barTop = primaryHeight - screen.frame.maxY
            let barHeight = max(40, screen.frame.maxY - screen.visibleFrame.maxY + 4)
            return CGRect(x: screen.frame.minX, y: barTop - 2, width: screen.frame.width, height: barHeight + 2)
        }
    }

    func isOnMenuBar(bands: [CGRect]) -> Bool {
        guard abs(minX) > 5 else { return false }
        return bands.contains { band in
            midX >= band.minX - 2 && midX <= band.maxX + 2
                && minY >= band.minY && minY < band.maxY
        }
    }

    /// True for frames materialized on the menu bar, not parked off-screen (e.g. y=1770) or
    /// unplaced at the origin. A display left of the primary has negative x, so test distance
    /// from 0 rather than a lower bound.
    var isOnMenuBar: Bool {
        guard abs(minX) > 5 else { return false }
        if minY >= -2 && minY < 40 { return true }
        return isOnMenuBar(bands: Self.screenMenuBarBands())
    }
}

/// One status item that belongs to another app.
nonisolated struct MenuBarItem: Identifiable, Hashable {
    let id: String
    let pid: pid_t
    let childIndex: Int
    let appName: String
    let bundleID: String?
    let detail: String
    /// Global CG coordinates (top-left origin).
    let frame: CGRect
    let isFromAX: Bool
    var section: MenuSection = .visible

    var storageKey: String {
        bundleID ?? appName
    }

    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty
            || appName.localizedCaseInsensitiveContains(query)
            || detail.localizedCaseInsensitiveContains(query)
    }

    /// False for a stand-in for a tucked app that isn't running (see `ItemsModel.notRunningTucked`).
    var isRunning: Bool { pid != 0 }

    var appURL: URL? {
        (pid > 0 ? NSRunningApplication(processIdentifier: pid)?.bundleURL : nil)
            ?? bundleID.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
    }

    /// Keyed by app, not PID: a relaunch brings a new PID but the same icon, so the number of apps bounds the cache.
    nonisolated(unsafe) private static var iconCache: [String: NSImage] = [:] // guarded by iconCacheLock
    private static let iconCacheLock = NSLock()

    private static func downsampled(_ image: NSImage, pixels: Int = 64, points: CGFloat = 32) -> NSImage {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixels,
            pixelsHigh: pixels,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return image
        }
        rep.size = NSSize(width: points, height: points)
        NSGraphicsContext.saveGraphicsState()
        if let context = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = context
            context.imageInterpolation = .high
            image.draw(
                in: NSRect(x: 0, y: 0, width: points, height: points),
                from: .zero,
                operation: .copy,
                fraction: 1
            )
        }
        NSGraphicsContext.restoreGraphicsState()
        let result = NSImage(size: NSSize(width: points, height: points))
        result.addRepresentation(rep)
        return result
    }

    var appIcon: NSImage {
        Self.iconCacheLock.lock()
        if let cached = Self.iconCache[storageKey] {
            Self.iconCacheLock.unlock()
            return cached
        }
        Self.iconCacheLock.unlock()

        guard let raw = (pid > 0 ? NSRunningApplication(processIdentifier: pid)?.icon : nil)
                ?? appURL.map({ NSWorkspace.shared.icon(forFile: $0.path) }) else {
            return NSImage(systemSymbolName: "app", accessibilityDescription: nil) ?? NSImage()
        }
        let scaled = Self.downsampled(raw)
        Self.iconCacheLock.lock()
        Self.iconCache[storageKey] = scaled
        Self.iconCacheLock.unlock()
        return scaled
    }
}

/// Discovers active menu bar items via `AXUIElement` (`kAXExtrasMenuBarAttribute`).
nonisolated enum MenuBarScanner {
    /// Max wait per app for AX calls.
    private static let perAppTimeout: Float = 0.25

    /// Protected macOS menu bar hosts whose items are managed by Control Center.
    private static let excludedBundles: Set<String> = [
        "com.apple.MenuBarAgent",
        "com.apple.controlcenter",
        "com.apple.systemuiserver",
        "com.apple.screencaptureui",
    ]

    private static let excludedNames: Set<String> = [
        "swift-frontend",
        "MenuTuck",
        "GamePolicyAgent",
    ]

    /// Blocking. Call from a background queue. `onlyPIDs` limits the scan to those processes.
    static func scan(onlyPIDs: Set<pid_t>? = nil) -> [MenuBarItem] {
        guard AXIsProcessTrusted() else { return [] }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter { app in
            guard app.processIdentifier != ownPID else { return false }
            // Background-only processes can't own a status item.
            guard app.activationPolicy != .prohibited else { return false }
            if let onlyPIDs, !onlyPIDs.contains(app.processIdentifier) { return false }
            if let bid = app.bundleIdentifier, excludedBundles.contains(bid) { return false }
            let name = app.localizedName ?? app.executableURL?.lastPathComponent ?? ""
            if excludedNames.contains(name) { return false }
            return true
        }

        nonisolated(unsafe) var results = [[MenuBarItem]](repeating: [], count: apps.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: apps.count) { index in
            let found = axItems(for: apps[index])
            lock.lock()
            results[index] = found
            lock.unlock()
        }

        var merged: [MenuBarItem] = []
        var seenBundles = Set<String>()

        for (index, app) in apps.enumerated() {
            let bid = app.bundleIdentifier
            let exe = app.executableURL?.lastPathComponent ?? ""
            if let bid, seenBundles.contains(bid) { continue }

            let axList = results[index]
            guard !axList.isEmpty else {
                continue
            }
            // Prefer on-screen items; pick the leftmost item for divider comparison.
            let onScreen = axList.filter { $0.frame.isOnMenuBar }
            let chosen = (onScreen.isEmpty ? axList : onScreen).min { $0.frame.minX < $1.frame.minX } ?? axList[0]
            let combinedDetail = axList.map(\.detail).first { !$0.isEmpty } ?? chosen.detail
            merged.append(
                MenuBarItem(
                    id: "\(bid ?? exe)-0",
                    pid: chosen.pid,
                    childIndex: chosen.childIndex,
                    appName: chosen.appName,
                    bundleID: bid,
                    detail: combinedDetail,
                    frame: chosen.frame,
                    isFromAX: true
                )
            )
            if let bid { seenBundles.insert(bid) }
        }

        return merged.sorted { $0.frame.minX < $1.frame.minX }
    }

    /// Triggers a status item via Accessibility `AXPress`, `AXShowMenu`, or a synthetic click fallback.
    @discardableResult
    static func press(_ item: MenuBarItem) -> Bool {
        let axApp = AXUIElementCreateApplication(item.pid)
        AXUIElementSetMessagingTimeout(axApp, perAppTimeout)
        guard let bar: AXUIElement = element(axApp, kAXExtrasMenuBarAttribute),
              let children: [AXUIElement] = array(bar, kAXChildrenAttribute),
              !children.isEmpty else { return false }
        let target: AXUIElement
        if children.indices.contains(item.childIndex) {
            target = children[item.childIndex]
        } else if children.count == 1 {
            target = children[0]
        } else {
            return false
        }

        var namesRef: CFArray?
        let actions = AXUIElementCopyActionNames(target, &namesRef) == .success ? (namesRef as? [String]) : nil
        if actions == nil || actions?.contains(kAXPressAction) == true {
            if AXUIElementPerformAction(target, kAXPressAction as CFString) == .success {
                return true
            }
        }
        if AXUIElementPerformAction(target, kAXShowMenuAction as CFString) == .success {
            return true
        }
        return syntheticClick(target)
    }

    private static func syntheticClick(_ target: AXUIElement) -> Bool {
        guard let origin = point(target, kAXPositionAttribute),
              let sz = size(target, kAXSizeAttribute),
              sz.width > 0, sz.height > 0,
              CGRect(origin: origin, size: sz).isOnMenuBar else { return false }
        let center = CGPoint(x: origin.x + sz.width / 2, y: origin.y + sz.height / 2)
        let savedCursor = CGEvent(source: nil)?.location
        guard let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: center, mouseButton: .left),
              let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: center, mouseButton: .left) else {
            return false
        }
        down.post(tap: .cgSessionEventTap)
        up.post(tap: .cgSessionEventTap)
        if let savedCursor {
            CGWarpMouseCursorPosition(savedCursor)
        }
        return true
    }

    private static func axItems(for app: NSRunningApplication) -> [MenuBarItem] {
        let pid = app.processIdentifier
        let axApp = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(axApp, perAppTimeout)

        guard let bar: AXUIElement = element(axApp, kAXExtrasMenuBarAttribute),
              let children: [AXUIElement] = array(bar, kAXChildrenAttribute) else { return [] }

        let appName = app.localizedName ?? app.bundleIdentifier ?? "PID \(pid)"
        let bid = app.bundleIdentifier
        return children.enumerated().compactMap { index, child in
            guard let origin = point(child, kAXPositionAttribute),
                  let size = size(child, kAXSizeAttribute),
                  size.width > 0 else { return nil }
            let detail = [string(child, kAXTitleAttribute), string(child, kAXDescriptionAttribute),
                          string(child, kAXHelpAttribute)]
                .compactMap { $0 }
                .first { !$0.isEmpty } ?? ""
            return MenuBarItem(
                id: "\(bid ?? "\(pid)")-\(index)",
                pid: pid,
                childIndex: index,
                appName: displayName(appName, bundleID: bid),
                bundleID: bid,
                detail: detail,
                frame: CGRect(origin: origin, size: size),
                isFromAX: true
            )
        }
    }

    private static func displayName(_ name: String, bundleID: String?) -> String {
        switch bundleID {
        case "com.apple.TextInputMenuAgent": return "Input Sources"
        case "com.apple.Passwords.MenuBarExtra": return "Passwords"
        default: return name
        }
    }

    // MARK: - AX helpers

    private static func copy(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    private static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let value = copy(element, attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func array(_ element: AXUIElement, _ attribute: String) -> [AXUIElement]? {
        copy(element, attribute) as? [AXUIElement]
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        copy(element, attribute) as? String
    }

    private static func point(_ element: AXUIElement, _ attribute: String) -> CGPoint? {
        guard let value = copy(element, attribute), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var result = CGPoint.zero
        return AXValueGetValue(value as! AXValue, .cgPoint, &result) ? result : nil
    }

    private static func size(_ element: AXUIElement, _ attribute: String) -> CGSize? {
        guard let value = copy(element, attribute), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var result = CGSize.zero
        return AXValueGetValue(value as! AXValue, .cgSize, &result) ? result : nil
    }
}

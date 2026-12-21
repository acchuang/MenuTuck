import AppKit
import ApplicationServices

extension SectionController {
    /// The bar's height varies (30 pt on an external display, 38 pt on a notched one); 36 is the
    /// floor for an auto-hiding bar, where `visibleFrame` reports none.
    static func pointerIsInMenuBar() -> Bool {
        let mouse = NSEvent.mouseLocation
        // The screen under the pointer, not NSScreen.main (the key-window screen).
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return true }
        return screen.frame.maxY - mouse.y <= max(36, screen.frame.maxY - screen.visibleFrame.maxY)
    }

    // MARK: - Layout (for the item scanner / mover)

    /// Frames of MenuTuck's own items in global CG coordinates (top-left origin).
    /// Queries our own process via `AXUIElementCreateApplication(getpid())`, which works
    /// on macOS 27 without Accessibility permission and returns true `MenuBarAgent` frames.
    func layout() -> DividerLayout? {
        let axFrames = Self.ownAXFrames()
        let toggle = axFrames[Self.toggleID] ?? Self.globalFrame(of: toggleItem)
        guard let toggle, toggle.width > 0 else { return nil }

        let ah: CGRect?
        if prefs.alwaysHiddenEnabled {
            ah = axFrames[Self.alwaysHiddenDividerID] ?? Self.globalFrame(of: alwaysHiddenDivider)
        } else {
            ah = nil
        }
        return DividerLayout(toggle: toggle, alwaysHidden: ah)
    }

    static func ownAXFrames() -> [String: CGRect] {
        var result: [String: CGRect] = [:]
        let axApp = AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)
        AXUIElementSetMessagingTimeout(axApp, 0.2)
        var barRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXExtrasMenuBarAttribute as CFString, &barRef) == .success,
              let bar = barRef,
              CFGetTypeID(bar) == AXUIElementGetTypeID() else { return result }
        var kidsRef: CFTypeRef?
        AXUIElementCopyAttributeValue(bar as! AXUIElement, kAXChildrenAttribute as CFString, &kidsRef)
        for child in (kidsRef as? [AXUIElement]) ?? [] {
            var idRef: CFTypeRef?
            var descRef: CFTypeRef?
            var posRef: CFTypeRef?
            var sizeRef: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXIdentifierAttribute as CFString, &idRef)
            AXUIElementCopyAttributeValue(child, kAXDescriptionAttribute as CFString, &descRef)
            AXUIElementCopyAttributeValue(child, kAXPositionAttribute as CFString, &posRef)
            AXUIElementCopyAttributeValue(child, kAXSizeAttribute as CFString, &sizeRef)
            guard let key = (idRef as? String) ?? (descRef as? String) else { continue }
            var pt = CGPoint.zero
            var sz = CGSize.zero
            if let posRef, CFGetTypeID(posRef) == AXValueGetTypeID() {
                AXValueGetValue(posRef as! AXValue, .cgPoint, &pt)
            }
            if let sizeRef, CFGetTypeID(sizeRef) == AXValueGetTypeID() {
                AXValueGetValue(sizeRef as! AXValue, .cgSize, &sz)
            }
            let frame = CGRect(origin: pt, size: sz)
            if frame.isOnMenuBar && sz.width > 0 {
                result[key] = frame
            }
        }
        return result
    }

    /// Fallback for older macOS where `NSStatusBarWindow.frame` has non-zero screen coordinates.
    private static func globalFrame(of item: NSStatusItem) -> CGRect? {
        guard let window = item.button?.window else { return nil }
        let f = window.frame
        guard abs(f.minX) > 5, f.height > 0 else { return nil }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height)
    }

    static func pointIsInWindow(of pid: pid_t) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let mouse = NSEvent.mouseLocation
        let point = CGPoint(x: mouse.x, y: primaryHeight - mouse.y)
        for info in list {
            guard (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else { continue }
            if bounds.contains(point) { return true }
        }
        return false
    }

    static func hasPopupWindow(for pid: pid_t) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        for info in list {
            guard (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue,
                  layer > 0,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else { continue }
            // Ignore a status item's own bar button frame; popups and menus extend below the bar.
            if bounds.height > 20 && bounds.maxY > 42 {
                return true
            }
        }
        return false
    }
}

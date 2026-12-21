import AppKit

extension SectionController {
    func configureButtons() {
        for item in [toggleItem, alwaysHiddenDivider] {
            item.button?.target = self
            item.button?.action = #selector(statusItemClicked(_:))
            item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        toggleItem.button?.setAccessibilityIdentifier(Self.toggleID)
        toggleItem.button?.setAccessibilityLabel("MenuTuck, show or hide menu bar icons")

        alwaysHiddenDivider.button?.setAccessibilityIdentifier(Self.alwaysHiddenDividerID)
        alwaysHiddenDivider.button?.setAccessibilityLabel("MenuTuck, Always Hidden divider")
        syncTooltips()
    }

    func syncTooltips() {
        let on = prefs.showTooltips
        toggleItem.button?.toolTip = on ? "Click: show/hide icons · ⌥-click: show all · ⌘-drag icons left of |› to hide · Right-click: menu" : nil
        alwaysHiddenDivider.button?.toolTip = on ? "Always-Hidden section divider (‖). Click to show all · ⌘-drag icons to the left to always hide." : nil
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showMenu()
        } else if event?.modifierFlags.contains(.option) == true {
            toggleShowAll()
        } else if sender === alwaysHiddenDivider.button {
            set(state == .showAll ? .expanded : .showAll)
        } else {
            reveal()
        }
    }

    private func showMenu() {
        tray?.close()
        let menu = NSMenu()
        let toggleTitle = usesTray ? "Open Tray" : state == .collapsed ? "Show Hidden Icons" : "Hide Icons"
        menu.addItem(withTitle: toggleTitle, action: #selector(menuToggle), keyEquivalent: "").target = self
        let showAll = menu.addItem(withTitle: "Show All Icons", action: #selector(menuShowAll), keyEquivalent: "")
        showAll.target = self
        showAll.isEnabled = state != .showAll
        menu.addItem(.separator())
        // Lists tucked icons by name so one stays reachable even when the notch leaves no room to show it.
        // The Tray already lists them.
        let tucked = usesTray ? [] : tuckedItems?() ?? []
        if !tucked.isEmpty {
            menu.addItem(.sectionHeader(title: "Hidden Icons"))
            let names = tucked.map(\.appName)
            for item in tucked {
                let shared = names.filter { $0 == item.appName }.count > 1 && !item.detail.isEmpty
                let entry = menu.addItem(
                    withTitle: shared ? "\(item.appName) — \(item.detail)" : item.appName,
                    action: #selector(menuOpenItem(_:)), keyEquivalent: ""
                )
                entry.target = self
                entry.representedObject = item
                let icon = item.appIcon.copy() as! NSImage
                icon.size = NSSize(width: 16, height: 16)
                entry.image = icon
            }
            menu.addItem(.separator())
        }
        menu.addItem(withTitle: "Settings…", action: #selector(menuSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Check for Updates…", action: #selector(menuCheckUpdates), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit MenuTuck", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        toggleItem.menu = menu
        toggleItem.button?.performClick(nil)
        toggleItem.menu = nil
    }

    @objc private func menuToggle() { reveal() }
    @objc private func menuShowAll() { set(.showAll) }
    @objc private func menuOpenItem(_ sender: NSMenuItem) {
        if let item = sender.representedObject as? MenuBarItem { onOpenItem?(item) }
    }
    @objc private func menuSettings() { onOpenSettings?() }
    @objc private func menuCheckUpdates() { UpdateChecker.run() }
}

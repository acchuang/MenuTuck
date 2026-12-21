import AppKit

extension SectionController {
    func syncHotkeys() {
        var refused = Set<UInt32>()
        func bind(_ id: UInt32, _ shortcut: Shortcut?, release: (() -> Void)? = nil, _ action: @escaping () -> Void) {
            if !Hotkeys.set(id, keyCode: shortcut?.keyCode, modifiers: shortcut?.modifiers ?? 0, action: action, release: release) {
                refused.insert(id)
            }
        }
        // Peek: tap the toggle shortcut to reveal; hold it and the release hides again.
        bind(Self.toggleHotkeyID, prefs.toggleShortcut, release: { [weak self] in self?.peekReleased() }) { [weak self] in self?.peekPressed() }
        bind(Self.showAllHotkeyID, prefs.showAllShortcut) { [weak self] in self?.toggleShowAll() }
        if refused != refusedHotkeys { refusedHotkeys = refused }
    }

    enum PeekTarget {
        case tray
        case bar
    }

    private func peekPressed() {
        guard peekStart == nil else { return } // key repeat
        if usesTray {
            peekTarget = (tray?.isOpen == true) ? nil : .tray
        } else {
            peekTarget = (state == .collapsed) ? .bar : nil
        }
        peekStart = Date()
        reveal()
    }

    private func peekReleased() {
        guard let start = peekStart else { return }
        let target = peekTarget
        peekStart = nil
        peekTarget = nil
        guard Date().timeIntervalSince(start) > Self.peekHold, let target else { return }
        switch target {
        case .tray:
            tray?.close()
        case .bar:
            if state != .collapsed {
                set(.collapsed)
            }
        }
    }

    static let peekHold: TimeInterval = 0.4

    func toggleShowAll() {
        set(state == .showAll ? .collapsed : .showAll)
    }
}

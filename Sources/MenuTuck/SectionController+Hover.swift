import AppKit

extension SectionController {
    func configureMonitors() {
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self else { return }
            // A click may have opened a hidden icon's menu; collapsing on pointer exit would close it.
            self.revealedByHover = false
            if let revealPID = self.temporaryRevealPID, self.temporaryRevealBundleID != nil,
               Date().timeIntervalSince(self.temporaryRevealAt) >= 0.35,
               !Self.pointerIsInMenuBar() {
                if Self.pointIsInWindow(of: revealPID) {
                    DispatchQueue.main.async { self.scheduleRehide() }
                } else {
                    self.temporaryRevealClearWork?.cancel()
                    let work = DispatchWorkItem { [weak self] in
                        self?.clearTemporaryReveal()
                    }
                    self.temporaryRevealClearWork = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
                }
            }
            guard self.prefs.autoHide, self.state != .collapsed else { return }
            if !Self.pointerIsInMenuBar() {
                DispatchQueue.main.async { self.set(.collapsed) }
            }
        }
    }

    /// Installs the global mouse monitor only while "reveal on hover" is on, so it costs nothing otherwise.
    /// The pointer is hit-tested against the toggle's AX frame: on macOS 27 the status item's own
    /// window frame is useless (see `layout()`), so a tracking area on the button cannot be trusted.
    func syncHoverMonitor() {
        let wantHover = prefs.hoverReveal
        if wantHover, hoverMonitor == nil {
            hoverMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
                self?.handleMouseMoved()
            }
        } else if !wantHover, let monitor = hoverMonitor {
            NSEvent.removeMonitor(monitor)
            hoverMonitor = nil
            hoverTimer?.invalidate()
            hoverTimer = nil
            revealedByHover = false
        }
    }

    private func handleMouseMoved() {
        guard state == .collapsed else {
            cancelHover()
            if revealedByHover, !Self.pointerIsInMenuBar() { set(.collapsed) }
            return
        }
        if usesTray && tray?.isOpen == true {
            cancelHover()
            return
        }
        // Cheap reject first: this runs for every mouse move on screen.
        guard Self.pointerIsInMenuBar() else { return cancelHover() }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let mouse = NSEvent.mouseLocation
        let point = CGPoint(x: mouse.x, y: primaryHeight - mouse.y)

        if Date().timeIntervalSince(hoverFrameAt) > 1 {
            hoverFrame = Self.ownAXFrames()[Self.toggleID]
            hoverFrameAt = Date()
        }
        guard let frame = hoverFrame, frame.insetBy(dx: -2, dy: 0).contains(point) else { return cancelHover() }
        guard hoverTimer == nil else { return }
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.hoverTimer = nil
                guard self.state == .collapsed else { return }
                if self.usesTray {
                    self.tray?.show(below: frame)
                } else {
                    self.set(.expanded)
                    self.revealedByHover = true
                }
            }
        }
    }

    private func cancelHover() {
        hoverTimer?.invalidate()
        hoverTimer = nil
    }
}

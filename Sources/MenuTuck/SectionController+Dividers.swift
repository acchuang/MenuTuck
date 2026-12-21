import AppKit

extension SectionController {
    /// Watches MenuTuck's own divider X coordinates via self-targeted `ownAXFrames()` (zero permissions).
    /// Because the macOS menu bar is right-aligned from Clock, any `⌘`-drag of an icon across `|›` or `‖`
    /// (or any `⌘`-drag of `|›` or `‖` itself) immediately shifts `toggle.minX` or `alwaysHidden.minX`.
    /// Polls every 0.35 s while `⌘` is down (plus a 1 s tail), else a 5 s heartbeat; see `DividerPollPolicy`.
    func startDividerPositionWatcher() {
        let onFlags: (NSEvent) -> Void = { [weak self] event in
            guard let self else { return }
            let held = event.modifierFlags.contains(.command)
            guard held != self.commandHeld else { return }
            self.commandHeld = held
            if !held { self.commandReleasedAt = Date() }
            self.scheduleDividerPoll()
        }
        globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: onFlags)
        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
            onFlags(event)
            return event
        }
        scheduleDividerPoll()
    }

    private func scheduleDividerPoll() {
        dividerPollTimer?.invalidate()
        let interval = DividerPollPolicy.interval(
            commandHeld: commandHeld,
            secondsSinceRelease: Date().timeIntervalSince(commandReleasedAt),
            trusted: AXIsProcessTrusted()
        )
        dividerPollTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkIfDividerPositionsShifted()
                self?.scheduleDividerPoll()
            }
        }
    }

    private func checkIfDividerPositionsShifted() {
        let frames = Self.ownAXFrames()
        guard let toggleFrame = frames[Self.toggleID], toggleFrame.width > 0 else { return }
        let ahX = frames[Self.alwaysHiddenDividerID]?.minX

        // While apply() is actively hiding/showing items, update baseline without triggering a re-scan.
        guard Date().timeIntervalSince(lastApplyTime) > 0.45 else {
            lastObservedToggleX = toggleFrame.minX
            lastObservedAlwaysHiddenX = ahX
            return
        }

        var shifted = false
        if let prevToggleX = lastObservedToggleX, abs(toggleFrame.minX - prevToggleX) > 1.5 {
            shifted = true
        }
        if state != .collapsed, let prevAHX = lastObservedAlwaysHiddenX, let ahX, abs(ahX - prevAHX) > 1.5 {
            shifted = true
        }

        lastObservedToggleX = toggleFrame.minX
        lastObservedAlwaysHiddenX = ahX

        if shifted {
            scheduleRehide()
            onLayoutChanged?()
        }
    }
}

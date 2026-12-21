import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Combine

/// Owns the MenuTuck status items (`|‹` / `|›` and `‖`) and drives native icon hiding.
final class SectionController: NSObject, ObservableObject {
    static let dividerLength: CGFloat = 14
    static let toggleLength: CGFloat = 24

    static let toggleID = "MenuTuckToggle"
    static let alwaysHiddenDividerID = "MenuTuckAlwaysHiddenDivider"

    let toggleItem: NSStatusItem
    let alwaysHiddenDivider: NSStatusItem

    private var alwaysHiddenConstraint: NSLayoutConstraint?

    static let toggleHotkeyID: UInt32 = 0
    static let showAllHotkeyID: UInt32 = 1

    @Published private(set) var state: BarState = .collapsed
    /// Hot key IDs the system refused to register, usually because another app holds the combo.
    @Published var refusedHotkeys: Set<UInt32> = []
    private var rehideTimer: Timer?
    var dividerPollTimer: Timer?
    var lastObservedToggleX: CGFloat?
    var lastObservedAlwaysHiddenX: CGFloat?
    var lastApplyTime: Date = .distantPast
    var commandHeld = false
    var commandReleasedAt: Date = .distantPast
    var globalFlagsMonitor: Any?
    var localFlagsMonitor: Any?
    var outsideClickMonitor: Any?
    var hoverMonitor: Any?
    var hoverTimer: Timer?
    var hoverFrame: CGRect?
    var hoverFrameAt: Date = .distantPast
    /// The current reveal came from hovering and nothing was clicked since, so it ends when the pointer leaves the bar.
    var revealedByHover = false
    var peekStart: Date?
    var peekTarget: PeekTarget?
    private(set) var temporaryRevealBundleID: String?
    var temporaryRevealPID: pid_t?
    var temporaryRevealAt: Date = .distantPast
    var temporaryRevealClearWork: DispatchWorkItem?
    private var cancellables = Set<AnyCancellable>()
    private var workspaceObservers: [NSObjectProtocol] = []
    private var appObservers: [NSObjectProtocol] = []
    let prefs = Preferences.shared
    private let hider = MenuBarHider.shared

    var onOpenSettings: (() -> Void)?
    var onLayoutChanged: (() -> Void)?
    var onWillCollapse: (() -> Void)?
    /// Items outside the Visible section, left to right, for the right-click menu.
    var tuckedItems: (() -> [MenuBarItem])?
    var onOpenItem: ((MenuBarItem) -> Void)?
    var tray: TrayController?

    override init() {
        // Ensure AppKit does not restore a stale `Visible = 0` / `VisibleCC = 0` from UserDefaults.
        let defaults = UserDefaults.standard
        for id in [Self.toggleID, Self.alwaysHiddenDividerID] {
            defaults.set(true, forKey: "NSStatusItem Visible \(id)")
            defaults.set(true, forKey: "NSStatusItem VisibleCC \(id)")
        }

        // Two status items divide the menu bar into 3 unambiguous sections:
        // [Always Hidden]   ‖   [Hidden]   |›   [Visible]
        let bar = NSStatusBar.system
        toggleItem = bar.statusItem(withLength: Self.toggleLength)
        toggleItem.autosaveName = Self.toggleID
        toggleItem.isVisible = true
        alwaysHiddenDivider = bar.statusItem(withLength: Self.dividerLength)
        alwaysHiddenDivider.autosaveName = Self.alwaysHiddenDividerID
        alwaysHiddenDivider.isVisible = true
        super.init()

        alwaysHiddenConstraint = Self.findWidthConstraint(for: alwaysHiddenDivider)

        configureButtons()
        configureMonitors()
        startDividerPositionWatcher()
        syncHoverMonitor()
        syncHotkeys()
        prefs.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.apply()
                    self?.syncHoverMonitor()
                    self?.syncHotkeys()
                    self?.syncTooltips()
                }
            }
            .store(in: &cancellables)

        let wsCenter = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(
            wsCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    // The allowlist is a snapshot of running apps; without this a new app stays blank until the next apply.
                    self?.apply()
                    self?.onLayoutChanged?()
                }
            }
        )
        workspaceObservers.append(
            wsCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onLayoutChanged?() }
            }
        )
        workspaceObservers.append(
            wsCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.hoverFrameAt = .distantPast
                    self.tray?.close()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                        self?.apply(force: true)
                        self?.onLayoutChanged?()
                    }
                }
            }
        )
        appObservers.append(
            NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.tray?.close()
                    self.hoverFrameAt = .distantPast
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                        self?.onLayoutChanged?()
                    }
                }
            }
        )

        // Start with the dividers visible so MenuBarAgent materializes both scenes before the initial scan.
        alwaysHiddenDivider.button?.image = Self.alwaysHiddenDividerImage
        toggleItem.button?.image = Self.toggleImage(collapsed: true, showDivider: prefs.showDividers)
    }

    isolated deinit {
        dividerPollTimer?.invalidate()
        rehideTimer?.invalidate()
        hoverTimer?.invalidate()
        temporaryRevealClearWork?.cancel()
        for monitor in [globalFlagsMonitor, localFlagsMonitor, outsideClickMonitor, hoverMonitor].compactMap({ $0 }) {
            NSEvent.removeMonitor(monitor)
        }
        let wsCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            wsCenter.removeObserver(observer)
        }
        for observer in appObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: - State

    static func effectiveHiddenBundleIDs(base: Set<String>, temporaryReveal: String?) -> Set<String> {
        guard let temporaryReveal else { return base }
        return base.subtracting([temporaryReveal])
    }

    func set(_ newState: BarState) {
        let wasExpanded = (state != .collapsed)
        revealedByHover = false
        temporaryRevealClearWork?.cancel()
        temporaryRevealClearWork = nil
        temporaryRevealBundleID = nil
        temporaryRevealPID = nil
        state = newState
        if newState == .collapsed, wasExpanded {
            onWillCollapse?()
        }
        apply()
    }

    func toggle() {
        set(state == .collapsed ? .expanded : .collapsed)
    }

    var usesTray: Bool { prefs.revealStyle == .tray && state == .collapsed && tray != nil }

    /// Click, hot key and menu: the Tray when it is the reveal style, else the bar.
    func reveal() {
        if usesTray {
            tray?.toggle(below: Self.ownAXFrames()[Self.toggleID])
        } else {
            toggle()
        }
    }

    /// Temporarily excludes a single tucked bundle ID from hiding so its menu can be opened without
    /// expanding the rest of the bar (and pushing items behind the notch).
    func revealTemporarily(bundleID: String, pid: pid_t, completion: ((Bool) -> Void)? = nil) {
        temporaryRevealClearWork?.cancel()
        temporaryRevealClearWork = nil
        temporaryRevealBundleID = bundleID
        temporaryRevealPID = pid
        temporaryRevealAt = Date()
        apply(completion: completion)
    }

    func clearTemporaryReveal() {
        temporaryRevealClearWork?.cancel()
        temporaryRevealClearWork = nil
        guard temporaryRevealBundleID != nil || temporaryRevealPID != nil else { return }
        temporaryRevealBundleID = nil
        temporaryRevealPID = nil
        apply()
    }

    func apply(force: Bool = false, completion: ((Bool) -> Void)? = nil) {
        lastApplyTime = Date()
        let ahEnabled = prefs.alwaysHiddenEnabled
        let showDivs = prefs.showDividers

        if hider.isSupported {
            switch state {
            case .collapsed:
                setDivider(alwaysHiddenDivider, constraint: &alwaysHiddenConstraint, visible: false, image: Self.alwaysHiddenDividerImage)
                let hidden = Self.effectiveHiddenBundleIDs(
                    base: prefs.bundleIDs(in: [.hidden, .alwaysHidden]),
                    temporaryReveal: temporaryRevealBundleID
                )
                hider.apply(hiddenBundleIDs: hidden, force: force, completion: completion)

            case .expanded:
                setDivider(alwaysHiddenDivider, constraint: &alwaysHiddenConstraint, visible: ahEnabled && showDivs, image: Self.alwaysHiddenDividerImage)
                let toHide: Set<MenuSection> = ahEnabled ? [.alwaysHidden] : []
                let hidden = Self.effectiveHiddenBundleIDs(
                    base: prefs.bundleIDs(in: toHide),
                    temporaryReveal: temporaryRevealBundleID
                )
                hider.apply(hiddenBundleIDs: hidden, force: force, completion: completion)

            case .showAll:
                setDivider(alwaysHiddenDivider, constraint: &alwaysHiddenConstraint, visible: ahEnabled && showDivs, image: Self.alwaysHiddenDividerImage)
                hider.showAll()
                completion?(true)
            }
        } else {
            completion?(false)
        }

        toggleItem.button?.image = Self.toggleImage(
            collapsed: state == .collapsed,
            showDivider: showDivs
        )

        scheduleRehide()
    }

    /// Toggles a divider between `14 pt` visible and `0 pt` invisible without setting
    /// `isVisible = false` (which would cause `MenuBarAgent` to forget its position).
    private func setDivider(
        _ item: NSStatusItem,
        constraint: inout NSLayoutConstraint?,
        visible: Bool,
        image: NSImage
    ) {
        if constraint == nil {
            constraint = Self.findWidthConstraint(for: item)
        }
        if visible {
            constraint?.isActive = true
            item.length = Self.dividerLength
            item.button?.image = image
            item.button?.isEnabled = true
            item.button?.appearsDisabled = false
            item.button?.alphaValue = 1
        } else {
            constraint?.isActive = false
            item.length = 0
            item.button?.image = nil
            item.button?.isEnabled = false
            item.button?.appearsDisabled = true
            item.button?.alphaValue = 0
            if let win = item.button?.window {
                win.setContentSize(NSSize(width: 1, height: win.frame.height))
            }
        }
    }

    private static func findWidthConstraint(for item: NSStatusItem) -> NSLayoutConstraint? {
        guard let button = item.button,
              let contentView = button.window?.contentView else { return nil }
        return contentView.constraintsAffectingLayout(for: .horizontal)
            .first { $0.secondItem === button.superview }
    }

    func scheduleRehide() {
        rehideTimer?.invalidate()
        rehideTimer = nil
        guard (state != .collapsed && prefs.autoHide) || temporaryRevealBundleID != nil else { return }
        let delay = prefs.autoHide ? prefs.autoHideDelay : 15.0
        rehideTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Don't pull icons out from under the pointer or while Settings or a revealed popup is in use; wait another round.
                if Self.pointerIsInMenuBar()
                    || NSApp.keyWindow != nil
                    || (self.temporaryRevealPID.map(Self.hasPopupWindow(for:)) == true) {
                    self.scheduleRehide()
                } else if self.state != .collapsed && self.prefs.autoHide {
                    self.set(.collapsed)
                } else if self.temporaryRevealBundleID != nil {
                    self.clearTemporaryReveal()
                }
            }
        }
    }
}

# AGENTS.md — `MenuTuck`

Native macOS menu bar icon manager (`AppKit` + `SwiftUI`, Swift 5.10+, macOS 27+).
Uses a **Hybrid Divider Architecture** (verified on macOS 27.0.1 and 27.2 only): physical draggable dividers (`‹`/`›`, `|`, `‖`) in the menu bar define section boundaries, while `MenuBarClientCore` (`MBAssessmentModeAssertion`) hides and reveals icons in place.

## Build & Run

```bash
# Build, sign, and install to /Applications/MenuTuck.app (default: release, ad-hoc signed)
./scripts/build-app.sh

# Debug build
./scripts/build-app.sh debug

# Sign with the local self-signed "MenuTuck Release" cert (login keychain).
# Its designated requirement is stable across rebuilds, so the Accessibility grant survives them.
SIGN_IDENTITY=BEAA9D39B2AF571B71D687B8F214FECE833AD432 ./scripts/build-app.sh

# Build without touching /Applications (keeps the installed app and its Accessibility grant)
SKIP_INSTALL=1 ./scripts/build-app.sh

# Build build/MenuTuck.dmg and build/MenuTuck-macOS.zip (never installs; prints SHA-256).
# Signs with the "MenuTuck Release" cert by default and refuses to package an ad-hoc build.
./scripts/package.sh

# Run the unit tests (isOnMenuBar and BarState/MenuSection label checks)
swift test

# Regenerate Resources/Assets.car, Resources/AppIcon.icns, and Resources/AppIcon-1024.png from Icon/AppIcon.icon
./scripts/make-icon.sh

# Launch from /Applications (required so sandboxed MenuBarAgent resolves CFBundleIdentifier)
open /Applications/MenuTuck.app
```

## Architecture

- [`Sources/MenuTuck/main.swift`](Sources/MenuTuck/main.swift) — Entry point (`NSApplication.ActivationPolicy.accessory`).
- [`Sources/MenuTuck/AppDelegate.swift`](Sources/MenuTuck/AppDelegate.swift) — App lifecycle and settings window routing.
- [`Sources/MenuTuck/SectionController.swift`](Sources/MenuTuck/SectionController.swift) — Owns the 2 boundary status items (`toggleItem` `|‹`/`|›` and `alwaysHiddenDivider` `‖`), collapses `‖` to `0 pt` via `NSStatusBarContentView` width-constraint deactivation so `MenuBarAgent` never loses its X position, resolves true macOS 27 screen coordinates via self-targeted `AXUIElementCreateApplication(getpid())`, and watches `ownAXFrames()` to detect `⌘`-drags across dividers (every `0.35s` while `⌘` is held plus a 1 s tail, else a 5 s heartbeat; see `DividerPollPolicy`). Also runs the opt-in hover-to-reveal monitor on `toggleItem`. `syncTooltips()` sets or clears both items' `toolTip` from `prefs.showTooltips` on every prefs change; Tray tiles (`TrayPanel.swift`) pass an empty `.help("")` when it is off. Extensions split by concern: `+Geometry` (AX frames, CG window hit-tests), `+Dividers` (drag watcher), `+Hover` (hover and outside-click monitors), `+Hotkeys` (hotkeys and peek), `+Menu` (buttons, tooltips, right-click menu). Members shared across these files are internal, not `private`.
- [`Sources/MenuTuck/MenuSection.swift`](Sources/MenuTuck/MenuSection.swift) — `MenuSection`, `BarState`, `DividerLayout`, `DividerPollPolicy`. [`StatusImages.swift`](Sources/MenuTuck/StatusImages.swift) holds the toggle/divider glyph builders; [`OnboardingView.swift`](Sources/MenuTuck/OnboardingView.swift) the Accessibility onboarding view.
- [`Sources/MenuTuck/MenuBarHider.swift`](Sources/MenuTuck/MenuBarHider.swift) — Drives the private `MenuBarClientCore` (`MBAssessmentModeAssertion` + `MBAssessmentModeConfiguration`) to hide and reveal third-party menu bar icons in place. `isSupported` is false unless every selector it calls exists; then `apply()` does nothing, the menu bar is left alone, and the app alerts once at launch. Always invalidates the previous assertion before activating a new one; a failed `activate` is logged and its state is cleared so the next `apply()` retries.
- [`Sources/MenuTuck/UpdateChecker.swift`](Sources/MenuTuck/UpdateChecker.swift) — Manual *Check for Updates…* (right-click menu). One GitHub `releases/latest` request per click, numeric tag compare, `NSAlert` result. No background check; the app's only network call.
- [`Sources/MenuTuck/Diagnostics.swift`](Sources/MenuTuck/Diagnostics.swift) — *Copy Diagnostics* (Settings → General): app/macOS version, whether that macOS is in `verifiedVersions`, hider support, signing, AX trust, divider frames, hidden bundle IDs, and `MenuBarHider.lastActivationError`. Add a macOS version to `verifiedVersions` only after checking hiding by hand on it.
- [`Sources/MenuTuck/MenuBarScanner.swift`](Sources/MenuTuck/MenuBarScanner.swift) — Parallel `AXUIElement` (`kAXExtrasMenuBarAttribute`) scanner.
- [`Sources/MenuTuck/ItemsModel.swift`](Sources/MenuTuck/ItemsModel.swift) — Observable state for scanning, classifying items relative to the `|›` and `‖` dividers, tracking `lastPhysicalSections` so Settings picker overrides and physical `⌘`-drags never overwrite each other, and triggering items.
- [`Sources/MenuTuck/Preferences.swift`](Sources/MenuTuck/Preferences.swift) — `UserDefaults`-backed observable preferences (incl. `showTooltips`, default on), `sectionOverrides`, and `lastPhysicalSections`.
- [`Sources/MenuTuck/SettingsWindowController.swift`](Sources/MenuTuck/SettingsWindowController.swift) & [`Sources/MenuTuck/SettingsView.swift`](Sources/MenuTuck/SettingsView.swift) — Settings window UI; tabs live in `ItemsTab.swift` and `GeneralTab.swift`. The General tab shows a warning when `MenuBarHider.isSupported` is false.
- [`Icon/AppIcon.icon`](Icon/AppIcon.icon) & [`scripts/make-icon.sh`](scripts/make-icon.sh) — Icon Composer Liquid Glass source (`bar.svg`, `pebble-left.svg`, `pebble-mid.svg`, `pebble-right.svg`) compiled with `actool` into `Resources/Assets.car`, `Resources/AppIcon.icns`, and `Resources/AppIcon-1024.png`. [`scripts/icon-review.sh`](scripts/icon-review.sh) renders all appearances via `ictool`.
- [`Tests/MenuTuckTests`](Tests/MenuTuckTests) — Unit tests (`isOnMenuBar`, `BarState`/`MenuSection` label separation, `DividerPollPolicy`, update-tag compare).

## Traps

- **Never read `~/Library/Group Containers/com.apple.MenuBar` from the app bundle**: `sandboxd`, `tccd`, and `cfprefsd` block standalone app bundles from reading `~/Library/Group Containers/com.apple.MenuBar/Library/Preferences/com.apple.MenuBar.plist` (`kTCCServiceSystemPolicyAppDataDetailed` / `CFPDContainerSource` rejection). Instead, detect `⌘`-drags by monitoring `SectionController.ownAXFrames()` (`getpid()`, zero TCC permissions): because the macOS menu bar is right-anchored at Clock, dragging any icon across `|›` or `‖` shifts `toggle.minX` or `alwaysHidden.minX` by the icon's width.
- **Ad-hoc `cdhash` changes on rebuild invalidate TCC Accessibility (`kTCCServiceAccessibility`)**: Recompiling an ad-hoc signed (`-`) binary changes its `cdhash`, causing `tccd` to log `Failed to match existing code requirement for subject com.acchuang.MenuTuck and service kTCCServiceAccessibility` even while System Settings still displays the toggle as ON. After an ad-hoc rebuild, remove and re-add `MenuTuck` in System Settings -> Privacy & Security -> Accessibility, or run `tccutil reset Accessibility com.acchuang.MenuTuck` (or launch `/Applications/MenuTuck.app/Contents/MacOS/MenuTuck` from a trusted terminal).

- **Always call `invalidate()` on `MBAssessmentModeAssertion` before re-activating**: Calling `activate(withConfiguration:)` a second time on an already-active `MBAssessmentModeAssertion` leaks the previous `VisibilityRestrictionXPCServer` session inside `MenuBarAgent`. Because `MenuBarAgent` takes the union of `allowedBundleIdentifiers` across active sessions, leaked sessions keep previously-visible apps permanently visible. Always call `previousAssertion?.invalidate()` and instantiate a new `MBAssessmentModeAssertion` when changing hidden bundle IDs.
- **macOS 27 `MenuBarAgent` swallows `.leftMouseUp` during `⌘`-drags**: `MenuBarAgent` grabs the pointer during `performDrag`, so `NSEvent` global monitors do not reliably receive `.leftMouseUp`. Instead, monitor `~/Library/Group Containers/com.apple.MenuBar/Library/Preferences` for `TrailingItemPreferredPositions` writes (`Persisting trailing item positions`) and sync before collapsing.
- **macOS 27 `NSStatusBarWindow.frame` is `(0, 0, width, 0)`**: Status items are hosted as FrontBoard scenes inside `MenuBarAgent` (`CGWindowID 7492`), so `item.button?.window?.frame` always returns `origin = (0, 0)`. Always read divider frames via `AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)` (`SectionController.ownAXFrames()`), which works without TCC Accessibility permission.
- **Never set `divider.isVisible = false` to collapse a divider**: On macOS 27, toggling `isVisible = false` -> `true` removes the status item from `MenuBarAgent` and re-inserts it at the far left of all icons, destroying the divider layout. Instead, deactivate the horizontal `NSLayoutConstraint` on `button.window?.contentView` and set `divider.length = 0`.
- **Launch from `/Applications/MenuTuck.app`**: `MenuBarAgent` is sandboxed and cannot read `Contents/Info.plist` inside `~/Project/...`. Installing to `/Applications/MenuTuck.app` (automated by `scripts/build-app.sh`) ensures `MenuBarAgent` resolves `CFBundleIdentifier = "com.acchuang.MenuTuck"` so `MBAssessmentModeAssertion` never hides MenuTuck's own status items.
- **`MenuBarHider` hardcodes `MBSystemItemIdentifier` `0...15` and `4 = keyboard`**: Any system item with an ID above 15 on a newer macOS is not in the allow list and gets hidden. The enum lives only in the dyld shared cache on macOS 27, so it was never read directly; the values are unverified beyond macOS 27.0.1.
- **`outsideClickMonitor` measures against the screen under the click**: `NSEvent.mouseLocation` is global but `NSScreen.main` is the key-window screen, so the monitor picks the screen whose frame contains the click and only falls back to `main`. The band below the bar is `max(36, frame.maxY - visibleFrame.maxY)` (30 pt external, 38 pt notched; the 36 floor covers auto-hide, where `visibleFrame` reports no bar). Verified live on the dev machine (30 pt external + 38 pt notched, aligned top edges): a click 37 pt down on the notched display keeps it expanded, 60 pt collapses. Staggered arrangements are untested.
- **Hover reveal hit-tests a global `.mouseMoved` monitor against `ownAXFrames()[toggle]`**: an `NSTrackingArea` on the toggle button is not usable because the status item window is `(0, 0, w, 0)` on macOS 27. The monitor exists only while `prefs.hoverReveal` is on; a 300 ms one-shot timer arms on entry and is cancelled on exit. Verified live on 27.2 (collapsed → expanded, icons appear); other macOS versions untested.
- **The fast divider poll depends on `.flagsChanged` monitors**: the global monitor needs Accessibility. Untrusted, `DividerPollPolicy` falls back to the 5 s heartbeat, so a `⌘`-drag is detected up to 5 s late.
- **`isOnMenuBar` must accept negative x**: a display left of the primary reports status items at negative x (seen: `‖` at x=-698 on the built-in). The filter only needs to reject parked frames (large y) and unplaced ones at the origin, so it tests `abs(minX) > 5`.
- **No spacer fallback, on purpose**: a `10,000 pt` status item (tried on `‖`, then on `toggleItem`) reported a 5002 pt AX frame on 27.2 and the neighbouring icons stayed drawn in place, so the fallback was deleted in v0.1.6. Don't re-add it without a macOS version where it is shown to hide icons.
- **Code Signing**: Never sign with a revoked Apple Development certificate in Keychain. `syspolicyd` / Gatekeeper treats binaries signed with a revoked certificate as malware (`GK evaluateScanResult: 2`) and moves the `.app` bundle to `~/.Trash`. `scripts/build-app.sh` defaults to ad-hoc signing (`-`); for local rebuilds that keep the Accessibility grant, pass `SIGN_IDENTITY` as shown under Build & Run. That cert exists only on the maintainer's machine; check `security find-identity -p codesigning` for it. Releases (from v0.1.6) are signed with it so users keep their Accessibility grant across updates; losing its key means every user re-grants once. Keep a passphrase-protected `.p12` export in a password manager.

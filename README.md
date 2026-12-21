# MenuTuck

<p align="center">
  <img src="Resources/AppIcon-1024.png" width="140" height="140" alt="MenuTuck App Icon" />
</p>

<p align="center">
  <strong>Native macOS Menu Bar Icon Manager</strong><br/>
  Tuck menu bar icons into <em>Hidden</em> and <em>Always Hidden</em> sections and reach them from a keyboard-first Tray, so nothing gets lost behind the notch. A small Swift app for macOS 27+, MIT-licensed, no Screen Recording permission.
</p>

<p align="center">
  <a href="https://github.com/acchuang/MenuTuck/releases/latest/download/MenuTuck.dmg"><strong>⬇ Download MenuTuck.dmg (v0.3.5)</strong></a> ·
  <a href="https://github.com/acchuang/MenuTuck/releases/latest/download/MenuTuck-macOS.zip"><strong>⬇ Download MenuTuck-macOS.zip</strong></a> ·
  <a href="https://github.com/acchuang/MenuTuck/releases"><strong>All Releases</strong></a>
</p>

---

## Download & Install

1. Download [**`MenuTuck.dmg`**](https://github.com/acchuang/MenuTuck/releases/latest/download/MenuTuck.dmg) (or [**`MenuTuck-macOS.zip`**](https://github.com/acchuang/MenuTuck/releases/latest/download/MenuTuck-macOS.zip)) from the [latest GitHub Release](https://github.com/acchuang/MenuTuck/releases/latest).
2. Drag **`MenuTuck.app`** into **`/Applications`**.
3. Clear the macOS quarantine attribute (the app is signed with a self-signed certificate and is not notarized) and launch:
   ```bash
   xattr -cr /Applications/MenuTuck.app
   open /Applications/MenuTuck.app
   ```
4. Grant **Accessibility** access when prompted (**System Settings → Privacy & Security → Accessibility**) so MenuTuck can detect live `⌘`-drags across dividers, list items in the Tray, and open their menus. The first-run guide walks you through it.

**Updating from v0.1.5 or earlier:** those builds were ad-hoc signed, so macOS sees v0.1.6 as a different app and the Accessibility grant silently stops working. One last time, remove **MenuTuck** from **System Settings → Privacy & Security → Accessibility** with **–**, then add it again (or run `tccutil reset Accessibility com.acchuang.MenuTuck` and relaunch). From v0.1.6 on, releases share one signing certificate and the grant survives updates. Right-click `|‹` / `|›` → **Check for Updates…** tells you when a newer release exists.

**Requires macOS 27.0 or later.** Verified on macOS 27.0.1 and 27.2. If a macOS update removes the private API MenuTuck relies on, it shows an alert at launch and leaves your menu bar untouched. See [Known limitations](#known-limitations).

---

## Features

- **Three Menu Bar Sections (`Visible`, `Hidden`, `Always Hidden`)**:
  - **`|‹` / `|›` (Hidden Divider & Toggle)**: Sits between the **Hidden** section (to its left) and the **Visible** section (to its right).
  - **`‖` (Always-Hidden Divider)**: Sits between the **Always Hidden** section (to its left) and the **Hidden** section (to its right).
- **Native In-Place Hiding (`MenuBarAgent`, tested on macOS 27.0.1 and 27.2)**:
  - Uses `MenuBarClientCore` (`MBAssessmentModeAssertion`) to hide and restore third-party menu bar icons in place, with no Screen Recording permission.
- **Two Ways to Organize Icons**:
  - **In the Menu Bar**: Hold `⌘` and drag any icon to the left of `|‹` / `|›` to hide it, or to the left of `‖` to always hide it.
  - **In Settings (`Menu Bar Items` tab)**: An Arrange board with three columns (**Always Hidden**, **Hidden**, **Visible**) in menu bar order. `⌘`-click to select several tiles, then drag between columns, right-click to move, or press `⌥←` / `⌥→`; double-click opens an item's menu. A banner offers to move icons the notch covers into Hidden.
- **Tray (default on notched Macs)**: Hidden and Always Hidden icons appear as tiles in a panel below the menu bar, so nothing lands behind the notch. No Screen Recording permission.
  - Each tile shows the app icon, the item's own text (title, description or tooltip), and the app's Dock badge count (which pulses when a badge appears or changes).
  - Pinned items stay first, followed by most-opened running items. Opening a tucked app reveals only that app's icon in place—without expanding the rest of the bar—and tucks it back away when you click outside its menu or popover. Tucked apps that aren't running show as grey tiles; clicking one launches the app.
  - Type to filter, arrows + Return or `1`–`9` to open, `Esc` to close.
  - Right-click a tile to pin it to the top, move it to another section, quit the app, or show it in Finder.
- **Quick Controls**:
  - **Left-click `|‹` / `|›`**: Open the Tray, or toggle Hidden icons in the menu bar (*General → Reveal*).
  - **Hover over `|‹` (optional)**: Reveal the Tray or expand Hidden icons after resting the pointer on `|‹` (*General → Reveal*).
  - **Tooltips (optional)**: Turn off the hover tooltips on `|‹`, `‖`, and Tray tiles if they get in the way (*General → Reveal → Show tooltips on hover*).
  - **Option-click (`⌥`-click) `|‹` / `|›` or click `‖`**: Show All icons in the menu bar (including Always Hidden).
  - **Right-click `|‹` / `|›`**: Open the quick menu (*Show/Hide Icons*, *Show All Icons*, a *Hidden Icons* list in menu-bar mode, *Settings…*, *Check for Updates…*, *Quit*).
  - **Global Shortcuts**: Toggle from anywhere (`⌃⌥M` by default); hold it to peek and release to hide again. An optional Show All shortcut too. Both are recordable in Settings.
- **Auto-Rehide, Backup & Launch at Login**:
  - Collapses hidden icons after `5`, `15` or `30 s` (or never), and when clicking outside the menu bar.
  - Export and import section assignments and pinned items as JSON in *General → Layout*.
  - Native `SMAppService` Launch at Login support.

---

## What's new in v0.3.5

- **Copy Diagnostics.** *General → Copy Diagnostics* copies the app and macOS version (flagged if that macOS hasn't been tested), hiding support, signing, Accessibility, divider positions, hidden apps, and the last hide error, ready to paste into a bug report.
- **Swift 6.** Built in Swift 6 language mode with main-actor isolation by default, so concurrency mistakes fail at compile time.
- **Internal cleanup.** The menu bar controller and Settings window are split into smaller files by concern. No behavior change.

## What's new in v0.3.4

- **Tooltips can be turned off.** *General → Reveal → Show tooltips on hover* (on by default) hides the hover tooltips on the `|‹` toggle, the `‖` divider, and Tray tiles so they no longer cover what you're looking at.

## What's new in v0.3.3

- **Liquid Glass app icon.** Replaced the CoreGraphics flat icon with a native Icon Composer document (`Icon/AppIcon.icon`) compiled into `Assets.car` and `AppIcon.icns`, supporting macOS Default, Dark, Tinted, and Clear appearances (Tucked Pebbles on Midnight Teal glass).

## What's new in v0.3.2

- **Surgical single-item reveal.** Opening a tucked app from the Tray or right-click menu now reveals only that app's icon instead of expanding the entire hidden section, avoiding notch overflow and visual flash, and re-tucks it when you click outside its menu or popover.
- **More reliable menu opening.** Triggering an icon retries briefly while the bar settles and falls back from `AXPress` to `AXShowMenu` and a cursor-restored click for apps that ignore `AXPress`.
- **Hover in Tray mode.** *Reveal while hovering over `|‹`* now works in Tray mode as well as in-menu-bar mode, and moves to *General → Reveal*.
- **Multi-monitor & wake resilience.** Menu bar item filtering and notch detection now handle vertically stacked displays and multiple notched screens, and MenuTuck re-applies its hiding state after wake and display configuration changes.
- **Memory & export polish.** Cached app icons are downsampled to `64×64` px, `openCounts` is cached in memory, idle Settings permission polling stops once trusted, and Tray `pinned` items are included in Layout JSON export/import.

## What's new in v0.3.1

- **Onboarding & Accessibility fixes.** First-run setup no longer skips Steps 2–3 after relaunching with Accessibility, and re-granting Accessibility after an update preserves saved sections instead of overwriting them. Onboarding copy adapts to menu-bar reveal mode.
- **Always Hidden & scan stability.** Collapsing or turning off dividers no longer demotes Always Hidden icons to Hidden; pre-collapse sync skips already-hidden apps; overlapping scans no longer clear the busy indicator early or overwrite newer results; notch detection checks the notched display's Y band.
- **Tray & hotkeys.** Keyboard selection clamps cleanly when tiles shrink, function keys no longer corrupt the filter query, *Grant Access…* and *Show in Finder* close the Tray, and Dock badge reads enforce Accessibility and a timeout. Recording shortcuts pauses MenuTuck's own hot keys, keeps only one recorder active, and avoids swallowing keys in save/open panels.
- **Hover & peek fixes.** Hover reveal honors the active reveal style and works across multi-display arrangements; releasing a Tray peek after opening an item no longer collapses the menu bar.
- **Updater & packaging.** Update checks ignore duplicate clicks, verify HTTP 200 and HTTPS release URLs, and `scripts/package.sh` avoids a `pipefail` SIGPIPE false-negative.

## What's new in v0.3.0

- **Pin to top.** Right-click a Tray item to pin it ahead of the smart order.
- **Badge pulse.** A Tray tile pulses when its Dock badge appears or changes.
- **Layout export/import.** *General* saves your sections to a JSON file and loads them back, e.g. on a new Mac.
- **Multi-select.** ⌘-click several tiles on the arrange board and move them together, by drag, right-click or `⌥←`/`⌥→`.
- **Faster Tray.** Opening the Tray rescans only tucked apps.
- **Fixes.** Relaunching no longer overwrites saved sections; newly launched apps stay visible while icons are hidden; a warning appears when MenuTuck isn't signed with a certificate.

## What's new in v0.2.0

- **Tray.** Clicking `|‹` opens a panel of hidden icons below the menu bar instead of sliding them in, so nothing is pushed behind the notch. Keyboard-first: type to filter, `1`–`9` or arrows + Return to open, `Esc` to close.
- **Live tile text.** Tiles show what the item itself reports (title, description or tooltip), falling back to the app name.
- **Tile menu.** Right-click a tile to move it to Visible, Hidden or Always Hidden, quit the app, or show it in Finder.
- **Reveal setting.** *General → Reveal* picks the Tray or the classic in-menu-bar reveal. Notched Macs default to the Tray.
- **Steadier toggle.** The `|‹` icon keeps a fixed width, so flipping it never nudges its neighbours.
- **Arrange board.** The Menu Bar Items tab is now three columns in menu bar order. Drag tiles between them, right-click to move, double-click to open a menu.
- **Notch rescue.** A banner lists visible icons hidden behind the notch and moves them to Hidden in one click.
- **Apps that aren't running.** Tucked apps that are closed show as grey tiles in the Tray. Clicking one launches the app.
- **Simpler General tab.** Auto-hide is one choice (Never / 5 / 15 / 30 s) and also covers clicking outside the menu bar. Menu-bar-only options appear only in that reveal style.
- **New onboarding.** Three steps: grant Accessibility, pick icons to tuck away, see them in the Tray.
- **Dock badge dots.** Tray tiles show the app's unread count from the Dock.
- **Peek.** Hold the toggle shortcut to show hidden icons; let go to hide them again.
- **Smart order.** The items you open most come first in the Tray.

## What's new in v0.1.7

- **Hidden icons in the right-click menu.** Each hidden item is listed with its icon and name; clicking one opens it, including items pushed under the notch.
- **Recordable shortcuts.** Toggle and Show All each take a shortcut you record in *General*. They are registered as system hot keys, so the keystroke no longer also reaches the front app.
- **New apps go to Visible or Hidden.** *General → New apps go to* decides where an app lands the first time MenuTuck sees it.
- **Auto-hide waits for you.** The timer no longer collapses while the pointer is in the menu bar or a MenuTuck window is open.
- **Hover reveal ends on exit.** A reveal that came from hovering collapses when the pointer leaves the menu bar, unless you clicked something first.
- **VoiceOver labels** on `|›` and `‖`, and the version plus *Check for Updates…* in *General*.

## What's new in v0.1.6

- **Accessibility grant survives updates.** Releases are now signed with one self-signed certificate instead of ad-hoc, so macOS keeps recognizing the app. **Upgrading from v0.1.5 needs one last remove-and-re-add of MenuTuck under Accessibility.** Still not notarized, so the `xattr -cr` step stays.
- **Check for Updates….** New item in the right-click menu. It makes one request to the GitHub Releases API when you click it, and offers to open the release page. Nothing is checked in the background.
- **macOS 27 only.** The minimum is now 27.0. The `10,000 pt` spacer fallback is deleted: it hid nothing on 27.2 and was never run elsewhere. If the private API is missing, MenuTuck shows an alert at launch and leaves your menu bar alone.

## What's new in v0.1.5

- **Optional hover-to-reveal.** *General → Auto-Hide → Reveal hidden icons when hovering over `|›`* (off by default) expands the Hidden section after a 300 ms dwell on the toggle. Collapse still uses auto-hide or an outside click. The mouse monitor is only installed while the setting is on.
- **Lower idle cost.** Divider positions are polled every `0.35 s` only while `⌘` is held (plus a 1 s tail), and every `5 s` otherwise; they used to be polled at `0.35 s` around the clock. The pre-collapse scan now rechecks only apps already known to own menu bar items, the full scan skips background-only apps, and the Settings window is released when closed.
- **Internal.** `SectionController` and `SettingsView` split into `MenuSection.swift`, `StatusImages.swift` and `OnboardingView.swift`. No behavior change.

## What's new in v0.1.4

- **Live menu bar layout & posture bar.** The *Menu Bar Items* tab now features a dedicated top posture bar showing a live left-to-right spatial diagram (`Always Hidden ‖ Hidden |› Visible`) that highlights active sections alongside an unambiguous `Collapsed` / `Expanded` / `Show All` state switcher.
- **Keep the menu bar expanded while organizing in Settings.** Moving an icon to *Hidden* or *Always Hidden* via the Settings picker now updates in place instead of forcibly collapsing the menu bar after each change, and preserves Settings picker overrides across scans unless an icon physically crosses a divider.
- **First-run & post-update Accessibility onboarding.** Before Accessibility is granted, *Menu Bar Items* displays a focused onboarding and permission view with a 3-step visual guide, live permission polling, and instructions for the `–` / `+` System Settings re-grant step after ad-hoc updates.
- **Refined controls, grouped General settings, and icon caching.** Renamed row and footer actions (*Open Menu*, *Rescan Menu Bar* with *"Synced"* confirmation), added spatial section badges (`Right of |›`, `Left of |›`, `Left of ‖`), split *General* into *Auto-Hide*, *Sections & Dividers*, and *Shortcuts & Startup*, made error banners dismissible, added an empty-search recovery state, and cached app icons by PID.

## What's new in v0.1.3

- **Refreshed app icon.** High-contrast tactile graphite and warm cream icon (`16×16` through `1024×1024`).
- **Outside-click re-hide uses the right screen.** It measures the menu bar on the screen you clicked, not the key-window screen, and sizes the bar from that screen's real height (30 pt external, 38 pt notched). Previously a fixed 36 pt band treated clicks on a notched bar as outside it.
- **Menu bar items on a display left of the primary are detected.** The on-menu-bar filter used to drop their negative x positions.
- **Settings warns when the private API is missing**, since the spacer fallback hides nothing on 27.2.
- **Scanner fix and cleanup.** A malformed bundle ID in the scanner's exclusion list is fixed, and the unused `ItemMover` is deleted.
- **Unit tests.** `swift test` covers the on-menu-bar filter.

## What's new in v0.1.2

- **No more repeated Accessibility windows.** Without the permission, MenuTuck used to open Settings and the system prompt on every menu bar layout change. It now does so once per launch.
- **Failed hiding retries.** If activating in-place hiding fails, MenuTuck clears its state so the next apply tries again instead of staying stuck.
- **`scripts/package.sh`** no longer overwrites the installed app.

## What's new in v0.1.1

- **Safer private-API use.** MenuTuck now checks that every private `MenuBarClientCore` selector it calls exists before enabling in-place hiding, and uses the spacer fallback if any is missing.
- **Activation errors are logged.** A failed `activate` call now shows up in the unified log (subsystem `com.acchuang.MenuTuck`, category `MenuBarHider`) instead of being dropped.
- **MIT `LICENSE`** added.
- **`scripts/package.sh`** builds the `.dmg` and `.zip` and prints their SHA-256.
- **README claims trimmed** to what was measured or checked: the unverified competitor numbers are gone.

## MenuTuck at a glance

Measured on macOS 27.2. Size and memory are from v0.2.0; idle CPU is from a build before v0.1.6 and hasn't been re-measured.

| Metric | MenuTuck |
| --- | --- |
| App bundle / binary size | `1.4 MB` / `1.1 MB` |
| Memory (`footprint`) | `~55 MB`, one reading shortly after launch; long-uptime growth not re-checked (v0.1.4 reached `~84 MB` over ~5 days) |
| Idle CPU (`top`) | `~0.05%` (v0.1.4 measured `~1.3%`) |
| Third-party dependencies | None (Apple frameworks only) |
| Screen Recording permission | Not requested |
| Network | None, except one GitHub request when you click *Check for Updates…* |
| License / cost | MIT, free |

## Alternatives

Other menu bar managers worth a look. Licenses as listed by each project; compare features yourself.

| App | License / cost |
| --- | --- |
| [Bartender](https://www.macbartender.com) | Proprietary, paid |
| [Ice](https://github.com/jordanbaird/Ice) | GPL-3.0, free |
| [Hidden Bar](https://github.com/dwarvesf/hidden) | MIT, free |

## Known limitations

- **Private API.** In-place hiding uses Apple's private `MenuBarClientCore` framework. A macOS update can change or remove it. MenuTuck checks that the expected selectors exist and, if not, shows an alert at launch and hides nothing, but that check can't catch every change.
- **macOS 27 only.** Only macOS 27.0.1 and 27.2 have been tried, and older versions won't launch the app. There is no fallback: a spacer-based one hid nothing on 27.2, so it was removed.
- **Hardcoded system items.** The hide list allows system menu bar items `0...15` and assumes `4` is the keyboard item. If a future macOS adds an item with a higher ID, MenuTuck may hide it.
- **Multiple displays.** "Re-hide on outside click" measures the menu bar against the screen you clicked on. The bar height comes from the screen itself (30 pt external, 38 pt notched), with a 36 pt floor for auto-hide. The scanner checks each connected screen's menu bar band (negative-x and vertically stacked bands are covered in unit tests) and notch detection checks all notched displays. Verified live on a 30 pt external plus a 38 pt notched display with aligned top edges; physical stacked arrangements are untested live.
- **Tray scans on open.** Each time the Tray opens, MenuTuck rescans menu bar items over Accessibility. Not measured with many apps running.
- **Dock badges** come from the Dock's accessibility tree, so apps that hide their Dock icon show no badge.
- **Crash loop.** If MenuTuck crashes at login after a macOS update, remove it from **System Settings → General → Login Items** and open an issue.
- **Not notarized.** Signed with a self-signed certificate (no paid Apple Developer ID), hence the `xattr -cr` step. Updates keep your Accessibility grant only while releases are signed with that same certificate; if its key is ever lost, everyone re-grants once.

## Bugs & feedback

Open an issue: [github.com/acchuang/MenuTuck/issues](https://github.com/acchuang/MenuTuck/issues). Include your macOS version.

---

## Architecture

| File | Responsibility |
| --- | --- |
| [`Sources/MenuTuck/main.swift`](Sources/MenuTuck/main.swift) | App entry point (`NSApplication.ActivationPolicy.accessory`). |
| [`Sources/MenuTuck/AppDelegate.swift`](Sources/MenuTuck/AppDelegate.swift) | App lifecycle, startup scan, and Settings window routing. |
| [`Sources/MenuTuck/SectionController.swift`](Sources/MenuTuck/SectionController.swift) | Manages the `|‹`/`|›` and `‖` status items, self-targeted `AXUIElement` frame tracking, Tray vs. in-menu-bar reveal, and auto-rehide timers. |
| [`Sources/MenuTuck/TrayPanel.swift`](Sources/MenuTuck/TrayPanel.swift) | The Tray: non-activating panel, SwiftUI tile grid, filter and keyboard navigation, tile menu, Dock badges. |
| [`Sources/MenuTuck/Hotkeys.swift`](Sources/MenuTuck/Hotkeys.swift) | Carbon global hot keys, including hold-to-peek release detection. |
| [`Sources/MenuTuck/MenuSection.swift`](Sources/MenuTuck/MenuSection.swift) & [`Sources/MenuTuck/StatusImages.swift`](Sources/MenuTuck/StatusImages.swift) | Section and bar-state types; fixed-width status item images. |
| [`Sources/MenuTuck/MenuBarHider.swift`](Sources/MenuTuck/MenuBarHider.swift) | Bridges `MenuBarClientCore` (`MBAssessmentModeAssertion` & `MBAssessmentModeConfiguration`) for native in-place icon hiding. |
| [`Sources/MenuTuck/MenuBarScanner.swift`](Sources/MenuTuck/MenuBarScanner.swift) | Parallel `AXUIElement` (`kAXExtrasMenuBarAttribute`) scanner and action dispatcher. |
| [`Sources/MenuTuck/UpdateChecker.swift`](Sources/MenuTuck/UpdateChecker.swift) | Manual *Check for Updates…*: one GitHub `releases/latest` request, numeric tag compare. |
| [`Sources/MenuTuck/ItemsModel.swift`](Sources/MenuTuck/ItemsModel.swift) | Classifies items relative to `|›` and `‖` and reconciles live `⌘`-drags with Settings overrides. |
| [`Sources/MenuTuck/Preferences.swift`](Sources/MenuTuck/Preferences.swift) | `UserDefaults`-backed observable settings and per-app section overrides. |
| [`Sources/MenuTuck/SettingsWindowController.swift`](Sources/MenuTuck/SettingsWindowController.swift) & [`Sources/MenuTuck/SettingsView.swift`](Sources/MenuTuck/SettingsView.swift) | Settings window and its SwiftUI interface. Tabs: *Menu Bar Items* Arrange board in `ItemsTab.swift`, *General* in `GeneralTab.swift`. |
| [`Sources/MenuTuck/OnboardingView.swift`](Sources/MenuTuck/OnboardingView.swift) | Three-step first-run guide (Accessibility, pick icons, Tray preview). |
| [`Icon/AppIcon.icon`](Icon/AppIcon.icon) & [`scripts/make-icon.sh`](scripts/make-icon.sh) | Liquid Glass Icon Composer source compiled via `actool` into [`Resources/Assets.car`](Resources/Assets.car), [`Resources/AppIcon.icns`](Resources/AppIcon.icns), and [`Resources/AppIcon-1024.png`](Resources/AppIcon-1024.png). |
| [`Tests/MenuTuckTests`](Tests/MenuTuckTests) | Unit tests (on-menu-bar filtering, notch detection, new-app assignment, hot key parsing, Tray grid order and navigation, update-tag compare). |

---

## Build from Source

Requirements: macOS 27.0+ and Xcode / Swift 6.2+.

```bash
git clone https://github.com/acchuang/MenuTuck.git
cd MenuTuck

# Build release app bundle and install to /Applications/MenuTuck.app
./scripts/build-app.sh release

# Build MenuTuck.dmg and MenuTuck-macOS.zip into build/ (prints SHA-256)
./scripts/package.sh

# Run the unit tests
swift test

# Optional: recompile Resources/Assets.car, Resources/AppIcon.icns, and Resources/AppIcon-1024.png
./scripts/make-icon.sh
```

## License

MIT © acchuang

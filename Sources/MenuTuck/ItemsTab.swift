import AppKit
import SwiftUI

struct ItemsTab: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var model: ItemsModel

    /// Left to right, the way they sit in the menu bar.
    private var columns: [MenuSection] {
        prefs.alwaysHiddenEnabled ? [.alwaysHidden, .hidden, .visible] : [.hidden, .visible]
    }

    @State private var onboardingDone = false
    /// Storage keys of the selected tiles.
    @State private var selected: Set<String> = []
    @State private var keyMonitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !model.isTrusted {
                OnboardingPermissionView(onRequestTrust: { model.requestTrust() })
            } else if !prefs.didOnboard {
                if onboardingDone {
                    OnboardingDoneView(model: model) { prefs.didOnboard = true }
                } else {
                    OnboardingPickView(model: model) { onboardingDone = true }
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Filter menu bar items…", text: $model.searchQuery)
                        .textFieldStyle(.plain)
                        .accessibilityLabel("Filter menu bar items")
                    if !model.searchQuery.isEmpty {
                        Button {
                            model.searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Clear filter")
                        .accessibilityLabel("Clear filter")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))

                NotchBanner(model: model)

                HStack(alignment: .top, spacing: 8) {
                    ForEach(columns) { section in
                        ArrangeColumn(model: model, section: section, targets: columns, selected: $selected)
                    }
                }
            }

            if let error = model.lastError {
                HStack(spacing: 8) {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                    Spacer()
                    Button {
                        model.dismissError()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Dismiss error")
                    .accessibilityLabel("Dismiss error")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
            }

            HStack(spacing: 8) {
                if model.isTrusted && prefs.didOnboard {
                    Text("⌘-click to select several. Drag, right-click or ⌥←/⌥→ to move. ⌘-dragging in the menu bar works too.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if model.isBusy {
                    ProgressView().controlSize(.small)
                } else if model.didJustSync {
                    Label("Synced", systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                // Settings rescans on open; this is only for after ⌘-dragging with Settings already up.
                Button { model.refresh(syncFromDividers: true) } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .disabled(model.isBusy || !model.isTrusted)
                    .help("Rescan the menu bar and sync sections from the current |› and ‖ divider positions")
                    .accessibilityLabel("Rescan Menu Bar")
            }
        }
        .padding()
        .task(id: model.isTrusted) {
            guard !model.isTrusted else { return }
            while !Task.isCancelled && !model.isTrusted {
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled else { break }
                model.checkTrust()
                if model.isTrusted {
                    model.refresh(syncFromDividers: false)
                    break
                }
            }
        }
        .onChange(of: model.searchQuery) { selected = [] }
        .onAppear(perform: startKeyMonitor)
        .onDisappear {
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            keyMonitor = nil
        }
    }

    /// ⌥← / ⌥→ moves the selected tiles one column over. Text fields keep the keys for word jumps.
    private func startKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let step = ItemsModel.moveStep(keyCode: event.keyCode, flags: event.modifierFlags)
            // Local monitors see every window of the app; leave the Tray and other windows alone.
            guard prefs.didOnboard, model.isTrusted, step != 0, !selected.isEmpty,
                  event.window?.contentViewController is NSHostingController<SettingsView>,
                  !(event.window?.firstResponder is NSText) else { return event }
            let picked = model.items.filter { selected.contains($0.storageKey) }
            guard !picked.isEmpty else { return event }
            let byTarget = Dictionary(grouping: picked) { ItemsModel.neighbor(of: $0.section, step: step, in: columns) }
            for (target, group) in byTarget {
                if let target { model.move(group, to: target) }
            }
            return nil
        }
    }
}

/// Visible icons the notch covers: macOS draws them nowhere, so offer to tuck them into the Tray.
private struct NotchBanner: View {
    @ObservedObject var model: ItemsModel

    var body: some View {
        let covered = model.underNotch
        if !covered.isEmpty {
            HStack(spacing: 8) {
                Label(
                    "\(covered.count == 1 ? "1 icon is" : "\(covered.count) icons are") under the notch: \(covered.map(\.appName).joined(separator: ", "))",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.callout)
                .foregroundStyle(.orange)
                .lineLimit(2)
                Spacer()
                Button("Move to Hidden") {
                    model.move(covered, to: .hidden)
                }
                .help("Hidden icons open from the Tray, which the notch never covers")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
        }
    }
}

private struct ArrangeColumn: View {
    @ObservedObject var model: ItemsModel
    let section: MenuSection
    let targets: [MenuSection]
    @Binding var selected: Set<String>
    @State private var isTargeted = false

    var body: some View {
        let items = model.items(in: section)
        let picked = model.items.filter { selected.contains($0.storageKey) }
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Label(section.title, systemImage: section.symbol)
                    .fontWeight(.semibold)
                Spacer()
                Text("\(items.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)

            ScrollView {
                LazyVStack(spacing: 2) {
                    if items.isEmpty {
                        Text(model.searchQuery.isEmpty ? "Drag icons here" : "No matches")
                            .font(.callout)
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, minHeight: 60)
                    }
                    ForEach(items) { item in
                        let isSelected = selected.contains(item.storageKey)
                        ArrangeTile(
                            item: item, targets: targets.filter { $0 != section }, model: model,
                            isSelected: isSelected,
                            // Acting on a selected tile acts on the whole selection.
                            group: isSelected ? picked : [item]
                        ) { additive in
                            if !additive { selected = [item.storageKey] }
                            else if isSelected { selected.remove(item.storageKey) }
                            else { selected.insert(item.storageKey) }
                        }
                    }
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(
            isTargeted ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.08),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .dropDestination(for: String.self) { payloads, _ in
            let keys = Set(payloads.flatMap { $0.split(separator: "\n").map(String.init) })
            let dropped = model.items.filter { keys.contains($0.storageKey) }
            model.move(dropped, to: section)
            return !dropped.isEmpty
        } isTargeted: { isTargeted = $0 }
    }
}

private struct ArrangeTile: View {
    let item: MenuBarItem
    let targets: [MenuSection]
    let model: ItemsModel
    let isSelected: Bool
    /// What a drag or a Move command carries: the selection if this tile is in it, else just this tile.
    let group: [MenuBarItem]
    /// Called on click; true when ⌘ is held.
    let onSelect: (Bool) -> Void

    private var moveTitle: String {
        group.count > 1 ? "Move \(group.count) Items to" : "Move to"
    }

    private var subtitle: String? {
        let trimmed = item.detail.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == "MenuBarExtra" || trimmed == item.appName ? nil : trimmed
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: item.appIcon)
                .resizable()
                .frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.appName)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            isSelected ? AnyShapeStyle(Color.accentColor.opacity(0.25)) : AnyShapeStyle(.background.opacity(0.6)),
            in: RoundedRectangle(cornerRadius: 6)
        )
        .contentShape(Rectangle())
        // Storage keys never hold newlines, so one string carries the whole group.
        .draggable(group.map(\.storageKey).joined(separator: "\n")) {
            Image(nsImage: item.appIcon).resizable().frame(width: 24, height: 24)
                .overlay(alignment: .topTrailing) {
                    if group.count > 1 {
                        Text("\(group.count)").font(.caption2.bold()).foregroundStyle(.white)
                            .padding(.horizontal, 4).background(.red, in: Capsule())
                    }
                }
        }
        .onTapGesture(count: 2) { model.trigger(item) }
        // Simultaneous, so selecting doesn't wait out the double-click interval.
        .simultaneousGesture(TapGesture().onEnded { onSelect(NSEvent.modifierFlags.contains(.command)) })
        .help("Double-click to open \(item.appName)’s menu. Drag to another column to move it.")
        .contextMenu {
            Button("Open Menu") { model.trigger(item) }
            Divider()
            ForEach(targets) { target in
                Button("\(moveTitle) \(target.title)") { model.move(group, to: target) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityAction(named: "Open Menu") { model.trigger(item) }
        .accessibilityActions {
            ForEach(targets) { target in
                Button("Move to \(target.title)") { model.move(item, to: target) }
            }
        }
    }
}


// MARK: - General

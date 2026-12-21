import AppKit
import ServiceManagement
import SwiftUI

struct GeneralTab: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var sections: SectionController
    let model: ItemsModel
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var layoutStatus: String?
    @State private var recordingHotkeyID: UInt32?

    var body: some View {
        Form {
            if !MenuBarHider.shared.isSupported {
                Section {
                    Label("This macOS doesn't provide the menu bar API MenuTuck needs. Icons won't be hidden.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            } else if MenuBarHider.lacksCertificate {
                Section {
                    Label("This build isn't signed with a certificate, so MenuTuck's own |‹ and ‖ go blank while icons are hidden. Rebuild with scripts/build-app.sh.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            }

            Section("Reveal") {
                Picker("Clicking |‹ shows hidden icons", selection: $prefs.revealStyle) {
                    Text("In a Tray below the menu bar").tag(Preferences.RevealStyle.tray)
                    Text("In the menu bar").tag(Preferences.RevealStyle.menuBar)
                }
                Text("The Tray keeps icons out from behind the notch. Type to filter, 1–9 or Return to open, right-click a tile to move it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Reveal while hovering over |‹", isOn: $prefs.hoverReveal)
                Toggle("Show tooltips on hover", isOn: $prefs.showTooltips)
            }

            Section {
                Picker("Hide again", selection: autoHideChoice) {
                    Text("Never").tag(0.0)
                    ForEach(Preferences.autoHideDelays, id: \.self) { Text("After \(Int($0)) s").tag($0) }
                }
                Text("Also hides when you click outside the menu bar.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("New apps go to", selection: $prefs.newAppSection) {
                    Text("Where their icon lands").tag(MenuSection?.none)
                    Text("Visible").tag(MenuSection?.some(.visible))
                    Text("Hidden").tag(MenuSection?.some(.hidden))
                }
                Toggle("Use an Always Hidden section", isOn: $prefs.alwaysHiddenEnabled)
            }

            if prefs.revealStyle == .menuBar {
                Section("In the Menu Bar") {
                    Toggle("Show dividers (|› and ‖) when expanded", isOn: $prefs.showDividers)
                }
            }

            Section {
                ShortcutRecorder(
                    id: SectionController.toggleHotkeyID,
                    title: "Toggle hidden icons", shortcut: $prefs.toggleShortcut, taken: prefs.showAllShortcut,
                    refused: sections.refusedHotkeys.contains(SectionController.toggleHotkeyID),
                    recordingID: $recordingHotkeyID
                )
                ShortcutRecorder(
                    id: SectionController.showAllHotkeyID,
                    title: "Show all icons", shortcut: $prefs.showAllShortcut, taken: prefs.toggleShortcut,
                    refused: sections.refusedHotkeys.contains(SectionController.showAllHotkeyID),
                    recordingID: $recordingHotkeyID
                )
                Toggle("Launch at login", isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            }

            Section {
                LabeledContent("Layout") {
                    HStack {
                        Button("Export…", action: exportLayout)
                        Button("Import…", action: importLayout)
                    }
                }
                Text(layoutStatus ?? "Saves which section each app goes in, to restore later or copy to another Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev build")
                Button("Check for Updates…") { UpdateChecker.run() }
                Button("Copy Diagnostics") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(Diagnostics.current(sections: sections, model: model), forType: .string)
                }
                .help("Copies app, macOS, and menu bar state for a bug report")
                DisclosureGroup("macOS 27 notes") {
                    Text("Control Center items (Wi-Fi, Battery, Clock) can't be hidden. Apps with several menu bar icons hide all of them together.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: recordingHotkeyID) { _, newValue in
            Hotkeys.setPaused(newValue != nil)
            if newValue == nil {
                sections.syncHotkeys()
            }
        }
        .onDisappear {
            recordingHotkeyID = nil
            Hotkeys.setPaused(false)
            sections.syncHotkeys()
        }
    }

    private func exportLayout() {
        recordingHotkeyID = nil
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "MenuTuck Layout.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try prefs.exportLayout().write(to: url)
            layoutStatus = "Exported \(prefs.sectionOverrides.count) apps."
        } catch {
            layoutStatus = "Couldn't export: \(error.localizedDescription)"
        }
    }

    private func importLayout() {
        recordingHotkeyID = nil
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            layoutStatus = "Couldn't read \(url.lastPathComponent): \(error.localizedDescription)"
            return
        }
        do {
            let count = try prefs.importLayout(data)
            model.refresh()
            layoutStatus = "Imported \(count) apps."
        } catch {
            layoutStatus = "Not a MenuTuck layout file."
        }
    }

    /// 0 means auto-hide is off; any other value is the delay.
    private var autoHideChoice: Binding<Double> {
        Binding(
            get: { prefs.autoHide ? prefs.autoHideDelay : 0 },
            set: { value in
                prefs.autoHide = value > 0
                if value > 0 { prefs.autoHideDelay = value }
            }
        )
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

/// A row that records a global shortcut: click, press the combo. Esc cancels, the × button clears.
private struct ShortcutRecorder: View {
    let id: UInt32
    let title: String
    @Binding var shortcut: Shortcut?
    /// The other row's combo, which this one may not reuse.
    let taken: Shortcut?
    let refused: Bool
    @Binding var recordingID: UInt32?
    @State private var monitor: Any?

    private var isRecording: Bool { recordingID == id }

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                if refused {
                    Label("In use by another app", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Button(isRecording ? "Press shortcut…" : shortcut?.label ?? "Record Shortcut") {
                    recordingID = isRecording ? nil : id
                }
                .frame(minWidth: 120)
                .accessibilityLabel("\(title) shortcut")
                .accessibilityValue(isRecording ? "Recording" : shortcut?.label ?? "None")
                if shortcut != nil {
                    Button {
                        shortcut = nil
                        if isRecording { recordingID = nil }
                    } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Clear \(title) shortcut")
                }
            }
        }
        .onChange(of: isRecording) { _, recording in
            recording ? start() : stop()
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.window?.contentViewController is NSHostingController<SettingsView> else { return event }
            if event.keyCode == 53 { // Esc
                recordingID = nil
            } else if let recorded = Shortcut(event: event), recorded != taken {
                shortcut = recorded
                recordingID = nil
            } else {
                NSSound.beep()
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

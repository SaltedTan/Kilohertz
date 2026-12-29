//
//  MenuView.swift
//  Created by Vincent Neo on 23/6/25.
//

import SwiftUI

struct MenuView: View {
    @ObservedObject var output: OutputDevices
    let checkTrack: () -> Void
    let readingChanged: () -> Void
    let showWelcome: () -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Preference.icon) private var icon = false
    @AppStorage(Preference.script) private var script = ""
    @State private var copied: Bool?
    @State private var checking = false

    var body: some View {
        let status = output.menuStatus
        VStack(spacing: 1) {
            ContentView(status: status, source: output.source, actual: output.actual, showDepth: output.switchDepth)
                .padding(.horizontal, 10)
                .padding(.top, 8)
                .padding(.bottom, 5)
            outputMenu
            Divider().padding(.vertical, 4)

            RowButton {
                checking = true
                checkTrack()
            } label: {
                MenuRow(trackActionTitle(status), symbol: status.action == .allowAccess ? "lock.open" : "arrow.clockwise",
                        shortcut: "⌘R")
            }
            .keyboardShortcut("r")
            .disabled(!output.canCheckCurrentTrack)
            .help(output.readMusicDirectly
                  ? "Read the current track from Music when the previous check has finished."
                  : "Play the next song to get a fresh playback report.")
            .onChange(of: output.status) { _, value in
                guard checking, value != .checkingMusic, value != .switching else { return }
                checking = false
                announce(output.menuStatus.title)
            }
            Toggle(isOn: $output.switchAutomatically) {
                MenuRow("Switch Automatically", symbol: "arrow.left.arrow.right")
                    .accessibilityHidden(true)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .padding(.trailing, 10)
            .accessibilityLabel("Switch Automatically")
            .keyboardAction { output.switchAutomatically.toggle() }
            .disabled(output.locked || output.conflict)
            .help("Turn off to monitor rates without changing the output or running scripts.")
            recoveryAction(status)
            if output.failedScript == script {
                RowButton(action: chooseScript) {
                    MenuRow("Script Failed · Choose Script…", symbol: "exclamationmark.triangle")
                }
            }

            Divider().padding(.vertical, 4)
            RowButton(action: copyDiagnostics) {
                switch copied {
                case true: MenuRow("Diagnostics Copied", symbol: "checkmark")
                case false: MenuRow("Copy Failed · Try Again", symbol: "exclamationmark.triangle")
                case nil: MenuRow("Copy Diagnostics", symbol: "doc.on.doc")
                }
            }
            .task(id: copied) {
                guard copied != nil else { return }
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                copied = nil
            }
            settingsMenu
            RowButton { NSApp.terminate(nil) } label: {
                MenuRow("Quit Kilohertz", symbol: "power", shortcut: "⌘Q")
            }
            .keyboardShortcut("q")
        }
        .buttonStyle(.plain)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .padding(8)
        .frame(width: 324)
        .onKeyPress(.downArrow) { NSApp.keyWindow?.selectNextKeyView(nil); return .handled }
        .onKeyPress(.upArrow) { NSApp.keyWindow?.selectPreviousKeyView(nil); return .handled }
        .onExitCommand { dismiss() }
        .onDisappear { checking = false }
    }

    private var outputMenu: some View {
        let name = output.deviceLabel
        let selection = output.selectionLabel
        let otherDefault = output.otherDefaultName.map { "Mac default output · \($0)" }
        return RowMenu {
            Picker("Match sample rate on", selection: $output.selectedUID) {
                Text("System Default").tag(String?.none)
                if let uid = output.selectedUID, output.device == nil {
                    Text(name).tag(Optional(uid))
                }
                ForEach(output.devices, id: \.id) { device in
                    Text(device.name).tag(Optional(device.uid))
                }
            }
            .pickerStyle(.inline)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("Match sample rate on")
                    Spacer()
                    Text(selection)
                }
                .font(.system(size: 12))
                .foregroundStyle(Color.menuDetail)
                HStack {
                    Text(name).fontWeight(.medium).truncationMode(.middle)
                    Spacer(minLength: 6)
                    Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold))
                }
                if let otherDefault {
                    Text(otherDefault).font(.system(size: 12)).foregroundStyle(Color.menuDetail)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .rowHighlight()
            .accessibilityElement(children: .combine)
        }
        .accessibilityLabel("Match sample rate on")
        .accessibilityValue([selection, name, otherDefault].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint("Chooses the device Kilohertz adjusts. The Mac’s sound output stays the same.")
        .help("\(name)\nChooses which device to adjust. To route audio, use Sound settings.")
    }

    private func trackActionTitle(_ status: MenuStatus) -> String {
        switch status.action {
        case .allowAccess: "Allow Music Access…"
        case .match: "Match Now"
        default: "Check Current Track"
        }
    }

    @ViewBuilder
    private func recoveryAction(_ status: MenuStatus) -> some View {
        switch status.action {
        case .automationSettings:
            RowButton { openSettings("com.apple.preference.security?Privacy_Automation") } label: {
                MenuRow("Open Automation Settings…", symbol: "arrow.up.forward.square")
            }
        case .soundSettings:
            RowButton { openSettings("com.apple.Sound-Settings.extension") } label: {
                MenuRow("Open Sound Settings…", symbol: "arrow.up.forward.square")
            }
        case .audioMIDISetup:
            RowButton {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.audio.AudioMIDISetup") {
                    NSWorkspace.shared.open(url)
                }
            } label: {
                MenuRow("Open Audio MIDI Setup", symbol: "arrow.up.forward.square")
            }
        case .match, .allowAccess, nil:
            EmptyView()
        }
    }

    private var settingsMenu: some View {
        RowMenu {
            Toggle("Show Icon Instead of Rate", isOn: $icon)
            Toggle("Read Current Track from Music", isOn: Binding(
                get: { output.readMusicDirectly },
                set: { output.readMusicDirectly = $0; readingChanged() }
            ))
            .disabled(output.locked)
            Toggle("Prefer Same Rate Family", isOn: $output.preferFamily)
            Toggle("Switch Bit Depth", isOn: $output.switchDepth)
            Divider()
            Menu("Run Script After Switching") {
                Text(script.isEmpty ? "No script selected" : URL(fileURLWithPath: script).lastPathComponent)
                Button("Choose Script…", action: chooseScript)
                Button("Clear Selection") { script = "" }.disabled(script.isEmpty)
            }
            Divider()
            if !output.locked {
                Button("Welcome to Kilohertz…") {
                    dismiss()
                    showWelcome()
                }
            }
            Menu("About Kilohertz") {
                Text("Kilohertz \(currentVersion) (\(currentBuild))")
                Text("Based on LosslessSwitcher by Vincent Neo")
                Text("GNU General Public License v3")
            }
        } label: {
            MenuRow("Settings", symbol: "slider.horizontal.3", submenu: true)
                .accessibilityElement(children: .combine)
        }
        .accessibilityLabel("Settings")
    }

    private func chooseScript() {
        let panel = NSOpenPanel()
        panel.message = "Choose a script to run after a verified output change."
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        NSApp.activate()
        panel.begin { response in
            if response == .OK, let path = panel.url?.path { script = path }
        }
    }

    private func openSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }

    private func copyDiagnostics() {
        let report = output.diagnostics(version: currentVersion, build: currentBuild)
        copied = Diagnostics.copy(report, to: .general)
        announce(copied == true ? "Diagnostics copied" : "Copy failed. Try again.")
        if copied == false { NSSound.beep() }
    }

    private func announce(_ message: String) {
        guard NSWorkspace.shared.isVoiceOverEnabled, let window = NSApp.keyWindow else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested,
                             userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }
}

// A window-style menu bar extra should remain operable even when the Mac’s
// Keyboard Navigation setting skips ordinary buttons.
private struct RowButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: action, label: label)
            .keyboardAction(action)
    }
}

private struct RowMenu<Content: View, Label: View>: View {
    @ViewBuilder let content: () -> Content
    @ViewBuilder let label: () -> Label
    @State private var frame = CGRect.zero

    var body: some View {
        // The extra focus stop receives Space itself. Present the same menu
        // contents at the row so AppKit handles selection and focus return.
        Menu(content: content, label: label)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            .keyboardAction(keys: [.space, .return, .rightArrow]) {
                guard let view = NSApp.keyWindow?.contentView else { return }
                let point = NSPoint(x: frame.minX, y: view.isFlipped ? frame.maxY : view.bounds.height - frame.maxY)
                NSHostingMenu(rootView: content()).popUp(positioning: nil, at: point, in: view)
            }
    }
}

private struct MenuRow: View {
    let title: String
    let symbol: String
    let shortcut: String?
    let submenu: Bool

    init(_ title: String, symbol: String, shortcut: String? = nil, submenu: Bool = false) {
        self.title = title
        self.symbol = symbol
        self.shortcut = shortcut
        self.submenu = submenu
    }

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .frame(width: 17)
                .accessibilityHidden(true)
            Text(title).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            if submenu {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.menuDetail)
                    .accessibilityHidden(true)
            } else if let shortcut {
                Text(shortcut).foregroundStyle(Color.menuDetail).accessibilityHidden(true)
            }
        }
        .font(.body)
        .padding(.horizontal, 10)
        .frame(minHeight: 30)
        .rowHighlight()
    }
}

private extension View {
    func keyboardAction(keys: Set<KeyEquivalent> = [.space, .return], _ action: @escaping () -> Void) -> some View {
        focusable()
            .onKeyPress(keys: keys, phases: .down) { press in
                guard press.modifiers.intersection([.command, .control, .option]).isEmpty else { return .ignored }
                action()
                return .handled
            }
    }

    func rowHighlight() -> some View { modifier(RowHighlight()) }
}

private struct RowHighlight: ViewModifier {
    @State private var hovered = false
    @Environment(\.isEnabled) var enabled

    func body(content: Content) -> some View {
        content.contentShape(Rectangle())
            .background(.primary.opacity(hovered && enabled ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 7))
            .onHover { hovered = $0 }
    }
}

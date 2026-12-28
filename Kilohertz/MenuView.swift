//
//  MenuView.swift
//  Created by Vincent Neo on 23/6/25.
//

import SwiftUI

struct MenuView: View {
    @ObservedObject var output: OutputDevices
    let refresh: () -> Void
    @AppStorage(Preference.icon) private var icon = false
    @AppStorage(Preference.script) private var script = ""

    var body: some View {
        ContentView(output: output)
        Divider()
        Button("Check Current Track", action: refresh).keyboardShortcut("r")
        Toggle("Monitor Only", isOn: $output.monitorOnly).disabled(output.locked)
        Picker("Output Device", selection: $output.selectedUID) {
            Text("System Default").tag(String?.none)
            if let uid = output.selectedUID, output.device == nil {
                Text("Disconnected").tag(Optional(uid))
            }
            ForEach(output.devices, id: \.id) { device in
                Text(device.name).tag(Optional(device.uid))
            }
        }.pickerStyle(.menu)
        Menu("Settings") {
            Toggle("Show Icon Instead of Rate", isOn: $icon)
            Toggle("Read Current Track from Music", isOn: $output.readMusicDirectly)
                .disabled(output.locked)
                .onChange(of: output.readMusicDirectly) { _, _ in refresh() }
            Toggle("Prefer Same Rate Family", isOn: $output.preferFamily)
            Toggle("Switch Bit Depth", isOn: $output.switchDepth)
            Divider()
            Menu("Run Script After Switching") {
                Text(script.isEmpty ? "No script selected" : URL(fileURLWithPath: script).lastPathComponent)
                Button("Choose Script…") {
                    let panel = NSOpenPanel()
                    panel.message = "Choose a script to run after a verified output change."
                    panel.canChooseDirectories = false
                    panel.allowsMultipleSelection = false
                    panel.begin { response in
                        if response == .OK, let path = panel.url?.path { script = path }
                    }
                }
                Button("Clear Selection") { script = "" }.disabled(script.isEmpty)
            }
        }
        Divider()
        Button("Copy Diagnostics") {
            let report = output.diagnostics(version: currentVersion, build: currentBuild)
            if !Diagnostics.copy(report, to: .general) { NSSound.beep() }
        }
        Menu("About Kilohertz") {
            Text("Kilohertz \(currentVersion) (\(currentBuild))")
            Text("Based on LosslessSwitcher by Vincent Neo")
            Text("GNU General Public License v3")
        }
        Button("Quit Kilohertz") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

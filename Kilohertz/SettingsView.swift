import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var output: OutputDevices
    let readingChanged: () -> Void
    let checkTrack: () -> Void
    let showWelcome: () -> Void

    @StateObject private var login = LoginItem(service: SMAppService.mainApp)
    @AppStorage(Preference.icon) private var icon = false
    @AppStorage(Preference.script) private var script = ""

    var body: some View {
        Form {
            Section {
                loginSetting
                LabeledContent("Menu Bar Display") {
                    Picker("Menu Bar Display", selection: $icon) {
                        Text("Output Rate").tag(false)
                        Image("MenuMark").accessibilityLabel("Wave Icon").tag(true)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
            } header: {
                sectionTitle("General", symbol: "gearshape")
            }

            Section {
                Toggle(isOn: $output.preferFamily) {
                    Text("Prefer Same Rate Family")
                    Text("If 88.2 kHz is unavailable, prefer 44.1 kHz over 96 kHz.")
                        .foregroundStyle(Color.menuDetail)
                }
                Toggle(isOn: $output.switchDepth) {
                    Text("Switch Bit Depth")
                    Text("Use the lowest supported bit depth that fits the song.")
                        .foregroundStyle(Color.menuDetail)
                }
            } header: {
                sectionTitle("Audio", symbol: "waveform")
            }

            Section {
                Toggle(isOn: Binding(
                    get: { output.readMusicDirectly },
                    set: { output.readMusicDirectly = $0; readingChanged() }
                )) {
                    Text("Read Current Track from Music")
                    Text("Read the sample rate when playback starts or resumes.")
                        .foregroundStyle(Color.menuDetail)
                }
                .disabled(output.locked)
                musicAccess
            } header: {
                sectionTitle("Music", symbol: "music.note")
            }

            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Run Script After Switching").font(.body)
                        Text(script.isEmpty ? "No script selected" : URL(fileURLWithPath: script).lastPathComponent)
                            .foregroundStyle(Color.menuDetail)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(script)
                    }
                    Spacer()
                    if !script.isEmpty {
                        Button("Clear") { script = "" }
                            .accessibilityLabel("Clear Script Selection")
                    }
                    Button("Choose Script…") { chooseScript($script, in: NSApp.keyWindow) }
                }
            } header: {
                sectionTitle("Advanced", symbol: "slider.horizontal.3")
            } footer: {
                Text("Only choose a trusted script. It runs after a verified output change.")
                    .foregroundStyle(Color.menuDetail)
            }
        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
        .controlSize(.small)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider()
                HStack {
                    Button("About Kilohertz", action: showAbout)
                    Spacer()
                    if !output.locked {
                        Button("Welcome to Kilohertz…", action: showWelcome)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }
            .background(.bar)
        }
        .frame(width: 504, height: 644)
        .navigationTitle("Kilohertz Settings")
        .onAppear { login.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            login.refresh()
        }
    }

    private func sectionTitle(_ title: String, symbol: String) -> some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol).foregroundStyle(Color.accentColor).frame(width: 16)
        }
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var loginSetting: some View {
        Toggle("Launch at Login", isOn: Binding(get: { login.isEnabled }, set: login.setEnabled))
            .disabled(output.locked || !login.canChange)
        if output.locked {
            Text("Login items and Music access are locked in this read-only session.")
                .foregroundStyle(Color.menuDetail)
        } else if let message = loginMessage {
            HStack {
                Text(message)
                Spacer()
                Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                    .fixedSize()
            }
        }
    }

    private var loginMessage: String? {
        switch login.status {
        case .enabled, .notRegistered, .notFound: login.errorMessage
        case .requiresApproval: "Allow Kilohertz in System Settings to open it at login."
        @unknown default: "Check Kilohertz in System Settings."
        }
    }

    @ViewBuilder
    private var musicAccess: some View {
        if output.readMusicDirectly {
            LabeledContent("Last Access Check") {
                switch output.musicAccess {
                case .allowed:
                    Label {
                        Text("Allowed")
                    } icon: {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                case .denied:
                    Text("Denied").foregroundStyle(Color.menuDetail)
                    Button("Open Automation Settings…", action: SystemSettings.automation.open)
                    retryAccess
                case .needsConsent:
                    Button("Allow Music Access…", action: checkTrack)
                        .disabled(!output.canCheckCurrentTrack)
                case .unavailable:
                    Text("Unavailable").foregroundStyle(Color.menuDetail)
                    retryAccess
                case .notChecked: Text(output.status == .checkingMusic ? "Checking…" : "Waiting for Music")
                }
            }
        } else {
            Text("Kilohertz waits for playback reports. Some songs may not report a rate.")
                .foregroundStyle(Color.menuDetail)
        }
    }

    private var retryAccess: some View {
        Button("Retry", action: checkTrack)
            .accessibilityLabel("Retry Music Access Check")
            .disabled(!output.canCheckCurrentTrack)
            .help(output.source == nil
                  ? "Check Music access and read the current track."
                  : "Play the next song to check again without losing this reading.")
    }

    private func showAbout() {
        let credits = NSAttributedString(string: "Based on LosslessSwitcher by Vincent Neo\nGNU General Public License v3")
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}

@MainActor
func chooseScript(_ selection: Binding<String>, in window: NSWindow? = nil) {
    let panel = NSOpenPanel()
    panel.message = "Choose a script to run after a verified output change."
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    let finish: (NSApplication.ModalResponse) -> Void = { response in
        if response == .OK, let path = panel.url?.path { selection.wrappedValue = path }
    }
    if let window {
        panel.beginSheetModal(for: window, completionHandler: finish)
    } else {
        NSApp.activate()
        panel.begin(completionHandler: finish)
    }
}

enum SystemSettings: String {
    case automation = "com.apple.preference.security?Privacy_Automation"
    case sound = "com.apple.Sound-Settings.extension"

    @MainActor
    func open() {
        if let url = URL(string: "x-apple.systempreferences:\(rawValue)") {
            NSWorkspace.shared.open(url)
        }
    }
}

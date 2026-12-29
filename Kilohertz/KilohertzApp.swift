//
//  KilohertzApp.swift
//  Based on QualityApp.swift by Vincent Neo.
//

import SwiftUI
import SimplyCoreAudio

@main
struct KilohertzApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage(Preference.icon) private var icon = false

    init() {
        if CommandLine.arguments.contains("--diagnose") {
            Self.diagnose()
            exit(EXIT_SUCCESS)
        }
    }

    var body: some Scene {
        MenuBarExtra {
            MenuView(output: delegate.output, checkTrack: { delegate.monitor?.checkCurrentTrack() })
        } label: {
            if icon {
                Image("MenuMark")
                    .renderingMode(.template)
                    .accessibilityLabel("Kilohertz")
            } else {
                SampleRateLabel(output: delegate.output)
            }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(output: delegate.output,
                         readingChanged: { delegate.monitor?.refresh(userInitiated: true) },
                         checkTrack: { delegate.monitor?.checkCurrentTrack() },
                         showWelcome: delegate.showWelcome)
        }
        .restorationBehavior(.disabled)
    }

    // Read-only troubleshooting. No Automation requests or output changes.
    private static func diagnose() {
        let audio = SimplyCoreAudio()
        guard let device = audio.defaultOutputDevice, let actual = CoreAudioOutput.read(device) else {
            print("No readable default output")
            return
        }
        print("Default output   \(device.name) · \(actual.label)")
        let rates = (device.nominalSampleRates ?? []).compactMap { Int(exactly: $0) }
        print("Supported Hz     \(rates)")
        guard let pid = MusicMonitor.musicPID else {
            print("Music is closed")
            return
        }
        do {
            let reports = try Console.reports(pid: pid, since: Date.now.addingTimeInterval(-1800))
            print("Music playback reports from the last 30 minutes (historical)")
            for report in reports {
                let time = report.date.formatted(date: .omitted, time: .standard)
                print("\(time)   \(report.format?.label ?? "Other format")")
            }
            if reports.isEmpty { print("No playback reports found") }
        } catch {
            print("Playback reports unavailable · \(error.localizedDescription)")
        }
    }
}

import AppKit
import CoreAudio

protocol PlaybackApplication {
    var isFinishedLaunching: Bool { get }
    var isTerminated: Bool { get }
}

extension NSRunningApplication: PlaybackApplication {}

struct SwitcherNotListed: Error, CustomStringConvertible {
    let description = "macOS could not find the original Kilohertz app. Retry with one copy running."
}

extension PlaybackApplication {
    // Launch Services lists a process while Gatekeeper is still holding it.
    func requireReady(_ name: String) throws {
        guard !isTerminated else { throw Failure("\(name) quit. Reopen it and retry.") }
        guard isFinishedLaunching else {
            throw Failure("\(name) hasn't finished launching. Check for a macOS security prompt and retry once the app is open.")
        }
    }
}

enum OutputTarget: String {
    case speakers, dac, reconnect

    init(mode: String, option: String?) throws {
        if mode == "reconnect" {
            self = .reconnect
        } else if let target = OutputTarget(rawValue: option ?? "speakers"), target != .reconnect {
            self = target
        } else {
            throw Failure("KILOHERTZ_OUTPUT must be speakers or dac.")
        }
    }

    func checkRates(_ fixture: Fixture, supported: [AudioValueRange]) throws {
        try fixture.validate()
        func supports(_ rate: Int) -> Bool {
            supported.contains { $0.mMinimum <= Double(rate) && Double(rate) <= $0.mMaximum }
        }
        for (source, output) in zip(fixture.rates, fixture.expected) {
            guard supports(output) else {
                throw Failure("The output does not support \(output) Hz. Check the test playlist and expected rates.")
            }
            if source != output, self != .dac || supports(source) {
                throw Failure("Only use a fallback for a Music rate the selected DAC does not support.")
            }
        }
    }
}

// Core Audio may recycle object IDs. Keep the UID private and pin both during timed tests.
struct OutputRoute: Equatable {
    let id: AudioDeviceID
    let uid: String
    let transport: UInt32

    var isDAC: Bool {
        [kAudioDeviceTransportTypeUSB, kAudioDeviceTransportTypeThunderbolt,
         kAudioDeviceTransportTypeFireWire].contains(transport)
    }

    func check(_ target: OutputTarget, selection: String?) throws {
        switch target {
        case .speakers:
            guard transport == kAudioDeviceTransportTypeBuiltIn, selection == nil else {
                throw Failure("Select built-in speakers in macOS and System Default in Kilohertz. For a wired DAC, set KILOHERTZ_OUTPUT=dac.")
            }
        case .dac:
            guard isDAC, selection == nil || selection == uid else {
                throw Failure("Choose a USB, Thunderbolt or FireWire DAC as the default output and select that DAC or System Default in Kilohertz.")
            }
        case .reconnect:
            guard transport == kAudioDeviceTransportTypeBuiltIn, let selection, !selection.isEmpty, selection != uid else {
                throw Failure("Choose built-in speakers in macOS and select the connected DAC by name in Kilohertz.")
            }
        }
    }

    static func identify(_ device: AudioHardwareDevice) throws -> OutputRoute {
        let uid = try device.uid
        guard try device.isAlive, !uid.isEmpty else { throw Failure("Audio output unavailable.") }
        return try OutputRoute(id: device.id, uid: uid, transport: device.transportType)
    }

    func verify(current: OutputRoute, selection: String?, originalSelection: String?) throws {
        guard current == self, selection == originalSelection else {
            throw Failure("The default audio output or Kilohertz selection changed during the run.")
        }
    }
}

// Read Core Audio independently of Kilohertz. Never set an output, format or volume here.
struct PlaybackOutput {
    private let route: OutputRoute
    private let music: NSRunningApplication
    private let app: NSRunningApplication
    private let prefs: UserDefaults
    private let selection: String?

    static func current() throws -> AudioHardwareDevice {
        guard let device = try AudioHardwareSystem.shared.defaultOutputDevice else {
            throw Failure("No default audio output.")
        }
        return device
    }

    static func selectSwitcher<App: PlaybackApplication & Equatable>(_ apps: [App], expected: App?) throws -> App {
        guard let app = apps.first else {
            guard let expected else { throw Failure("Start Kilohertz first.") }
            try expected.requireReady("Kilohertz")
            throw SwitcherNotListed()
        }
        guard apps.count == 1 else { throw Failure("Quit extra copies of Kilohertz and retry.") }
        if let expected, expected != app {
            throw Failure("Kilohertz restarted during the check.")
        }
        try app.requireReady("Kilohertz")
        return app
    }

    static func runningSwitcher(expected: NSRunningApplication? = nil) throws -> (NSRunningApplication, UserDefaults) {
        let apps = ["io.github.saltedtan.kilohertz", "local.kilohertz.player"].flatMap {
            NSRunningApplication.runningApplications(withBundleIdentifier: $0)
        }
        let app = try selectSwitcher(apps, expected: expected)
        guard let bundle = app.bundleIdentifier, let prefs = UserDefaults(suiteName: bundle) else {
            throw Failure("Could not read Kilohertz settings.")
        }
        guard (prefs.string(forKey: "ScriptPath") ?? "").isEmpty,
              NSRunningApplication.runningApplications(withBundleIdentifier: "com.vincent-neo.LosslessSwitcher").isEmpty else {
            throw Failure("Disable post-switch scripts and quit LosslessSwitcher.")
        }
        return (app, prefs)
    }

    init(target: OutputTarget) throws {
        let (app, prefs) = try Self.runningSwitcher()
        guard let music = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").first else {
            throw Failure("Start Music first.")
        }
        try music.requireReady("Music")
        guard !prefs.bool(forKey: "MonitorOnly") else { throw Failure("Disable Monitor Only before testing.") }
        self.music = music
        self.app = app
        self.prefs = prefs
        selection = prefs.string(forKey: "DeviceUID")
        route = try OutputRoute.identify(Self.current())
        try route.check(target, selection: selection)
        let build = app.bundleURL.flatMap(Bundle.init(url:))?.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        print("Kilohertz build \(build ?? "?"), testing \(target.rawValue)")
    }

    private func checkedDevice() throws -> AudioHardwareDevice {
        guard !music.isTerminated, !app.isTerminated, !prefs.bool(forKey: "MonitorOnly"),
              (prefs.string(forKey: "ScriptPath") ?? "").isEmpty else {
            throw Failure("Music, Kilohertz or switching settings changed during the run.")
        }
        let device = try Self.current()
        try route.verify(current: OutputRoute.identify(device), selection: prefs.string(forKey: "DeviceUID"),
                         originalSelection: selection)
        return device
    }

    func read() throws -> Int {
        guard let value = try Int(exactly: checkedDevice().nominalSampleRate), value > 0 else {
            throw Failure("Output rate unavailable.")
        }
        return value
    }

    func supportedRates() throws -> [AudioValueRange] {
        try checkedDevice().availableNominalSampleRates
    }

    func readDAC() throws -> DACReading {
        // The selected DAC may return with a new object ID. Never substitute the
        // default output or another DAC when the original UID is absent.
        guard let selection else { throw Failure("Select the DAC by name in Kilohertz.") }
        guard let dac = try AudioHardwareSystem.shared.device(forUID: selection) else { return .disconnected }
        guard let device = try? OutputRoute.identify(dac) else { return .starting }
        return try DACReading.connected(device, selectedUID: selection, rate: try? dac.nominalSampleRate)
    }
}

import AppKit
import CoreAudio

protocol PlaybackApplication {
    var isFinishedLaunching: Bool { get }
    var isTerminated: Bool { get }
}

extension NSRunningApplication: PlaybackApplication {}

extension PlaybackApplication {
    // Launch Services lists a process while Gatekeeper is still holding it.
    func requireReady(_ name: String) throws {
        guard !isTerminated else { throw Failure("\(name) quit. Reopen it and retry.") }
        guard isFinishedLaunching else {
            throw Failure("\(name) hasn't finished launching. Check for a macOS security prompt and retry once the app is open.")
        }
    }
}

// Observe the real default output independently of Kilohertz. Never write its rate.
struct Speakers {
    private let id: AudioDeviceID
    private let music: NSRunningApplication
    private let app: NSRunningApplication

    private static func property<T>(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                    _ zero: T) throws -> T {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value = zero
        var size = UInt32(MemoryLayout<T>.size)
        let result = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, $0)
        }
        guard result == noErr else { throw Failure("Core Audio read failed (\(result)).") }
        return value
    }

    private static func defaultID() throws -> AudioDeviceID {
        try property(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, UInt32(0))
    }

    private static func checkRates(_ expected: [Int], for device: AudioDeviceID) throws {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyAvailableNominalSampleRates,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let stride = MemoryLayout<AudioValueRange>.stride
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr,
              size > 0, Int(size).isMultiple(of: stride) else {
            throw Failure("Could not get the supported speaker rates.")
        }
        var ranges = [AudioValueRange](repeating: AudioValueRange(), count: Int(size) / stride)
        let result = ranges.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(device, &address, 0, nil, &size, $0.baseAddress!)
        }
        guard result == noErr else { throw Failure("Could not read the supported speaker rates (\(result)).") }
        for rate in expected {
            guard ranges.contains(where: { $0.mMinimum <= Double(rate) && Double(rate) <= $0.mMaximum }) else {
                throw Failure("The built-in output does not support \(rate) Hz. Check .kilohertz-test.json.")
            }
        }
    }

    init(rates: [Int]) throws {
        let apps = ["io.github.saltedtan.kilohertz", "local.kilohertz.player"].flatMap {
            NSRunningApplication.runningApplications(withBundleIdentifier: $0)
        }
        guard apps.count == 1, let app = apps.first, let bundle = app.bundleIdentifier,
              let music = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").first else {
            throw Failure("Start Music and exactly one copy of Kilohertz first.")
        }
        try app.requireReady("Kilohertz")
        try music.requireReady("Music")
        guard let prefs = UserDefaults(suiteName: bundle), !prefs.bool(forKey: "MonitorOnly"),
              prefs.string(forKey: "DeviceUID") == nil, (prefs.string(forKey: "ScriptPath") ?? "").isEmpty,
              NSRunningApplication.runningApplications(withBundleIdentifier: "com.vincent-neo.LosslessSwitcher").isEmpty else {
            throw Failure("Select System Default, disable Monitor Only and post-switch scripts, and quit LosslessSwitcher.")
        }
        self.music = music
        self.app = app
        id = try Self.defaultID()
        guard try Self.property(id, kAudioDevicePropertyTransportType, UInt32(0)) == kAudioDeviceTransportTypeBuiltIn else {
            throw Failure("Select the built-in speakers as the default output before testing.")
        }
        try Self.checkRates(rates, for: id)
        let build = app.bundleURL.flatMap(Bundle.init(url:))?.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        print("Kilohertz build \(build ?? "?") (PID \(app.processIdentifier)), Music PID \(music.processIdentifier)")
    }

    func read() throws -> Int {
        guard !music.isTerminated, !app.isTerminated, try Self.defaultID() == id else {
            throw Failure("Music, Kilohertz or the default audio output changed during the run.")
        }
        let rate = try Self.property(id, kAudioDevicePropertyNominalSampleRate, 0.0)
        guard let value = Int(exactly: rate), value > 0 else { throw Failure("Speaker rate unavailable.") }
        return value
    }
}

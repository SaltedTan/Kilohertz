//
//  OutputDevices.swift
//  Kilohertz
//
//  Created by Vincent Neo on 20/4/22.
//

import AppKit
import Combine
import CoreAudio
import SimplyCoreAudio

@MainActor
final class OutputDevices: ObservableObject {
    static let upstreamID = "com.vincent-neo.LosslessSwitcher"
    private let audio = SimplyCoreAudio()
    private var subscriptions = Set<AnyCancellable>()
    private var verification: Task<Void, Never>?
    private let defaults = UserDefaults.standard
    private let readOnly = CommandLine.arguments.contains("--monitor-only")

    @Published private(set) var devices: [AudioDevice] = []
    @Published private(set) var device: AudioDevice?
    @Published private(set) var actual: AudioFormat?
    @Published private(set) var source: AudioFormat?
    @Published private(set) var status: String? = "Waiting for Music"
    @Published private(set) var conflict = false

    @Published var selectedUID: String? {
        didSet {
            defaults.set(selectedUID, forKey: Preference.device)
            reloadDevices()
        }
    }
    @Published var monitorOnly: Bool {
        didSet {
            if !readOnly { defaults.set(monitorOnly, forKey: Preference.monitor) }
            apply()
        }
    }
    @Published var preferFamily: Bool {
        didSet {
            defaults.set(preferFamily, forKey: Preference.family)
            apply()
        }
    }
    @Published var switchDepth: Bool {
        didSet {
            defaults.set(switchDepth, forKey: Preference.depth)
            apply()
        }
    }
    @Published var readMusicDirectly: Bool {
        didSet {
            if !readOnly { defaults.set(readMusicDirectly, forKey: Preference.automation) }
        }
    }

    var locked: Bool { readOnly }
    var isMonitoring: Bool { readOnly || monitorOnly || conflict }

    init() {
        defaults.register(defaults: [Preference.automation: true])
        selectedUID = defaults.string(forKey: Preference.device)
        preferFamily = defaults.bool(forKey: Preference.family)
        switchDepth = defaults.bool(forKey: Preference.depth)
        monitorOnly = readOnly || defaults.bool(forKey: Preference.monitor)
        readMusicDirectly = !readOnly && defaults.bool(forKey: Preference.automation)
        checkForConflict()
        reloadDevices()

        for name in [Notification.Name.deviceListChanged, .defaultOutputDeviceChanged] {
            NotificationCenter.default.publisher(for: name)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.reloadDevices() }.store(in: &subscriptions)
        }
        for name in [Notification.Name.deviceNominalSampleRateDidChange, .streamPhysicalFormatDidChange] {
            NotificationCenter.default.publisher(for: name)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.readOutput() }.store(in: &subscriptions)
        }
    }

    func checkForConflict() {
        conflict = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.upstreamID).isEmpty
        if conflict { verification?.cancel() }
    }

    private func reloadDevices() {
        devices = audio.allOutputDevices
        if let selectedUID {
            // Wait for the selected DAC to reconnect.
            device = devices.first { $0.uid == selectedUID }
        } else {
            device = audio.defaultOutputDevice
        }
        apply()
    }

    static func read(_ device: AudioDevice) -> AudioFormat? {
        guard let rate = device.nominalSampleRate, let hz = Int(exactly: rate), hz > 0 else { return nil }
        let bits = device.streams(scope: .output)?.first?.physicalFormat?.mBitsPerChannel
        return AudioFormat(rate: hz, bits: bits.flatMap { $0 > 0 ? Int($0) : nil })
    }

    private func readOutput() {
        actual = device.flatMap(Self.read)
    }

    func updateSource(_ format: AudioFormat?, status: String?) {
        source = format
        self.status = status
        apply()
        if readOnly {
            let state = format?.label ?? status ?? "Unknown"
            print("Music   \(state)    Output   \(actual?.label ?? "—")    Monitor only")
            fflush(stdout)
        }
    }

    private func apply() {
        verification?.cancel()
        readOutput()
        guard let source else { return }
        status = nil
        guard let device, let actual else {
            status = "Output unavailable"
            return
        }
        checkForConflict()
        guard !isMonitoring else { return }

        let stream = device.streams(scope: .output)?.first
        let current = stream?.physicalFormat
        var formats: [AudioStreamBasicDescription] = []
        if switchDepth, source.bits != nil, let current {
            formats = (stream?.availablePhysicalFormats ?? []).map(\.mFormat).filter {
                $0.mFormatID == kAudioFormatLinearPCM &&
                $0.mFormatFlags & kAudioFormatFlagIsNonMixable == 0 &&
                $0.mChannelsPerFrame == current.mChannelsPerFrame &&
                Int(exactly: $0.mSampleRate) != nil
            }
        }
        let plan = OutputPlan.choose(
            source: source, output: actual,
            supported: (device.nominalSampleRates ?? []).compactMap { Int(exactly: $0) },
            preferFamily: preferFamily,
            physicalFormats: formats.map { AudioFormat(rate: Int($0.mSampleRate), bits: Int($0.mBitsPerChannel)) }
        )
        guard plan != .unchanged else { return }
        status = "Switching…"
        verification = Task { [weak self] in
            guard let self else { return }
            let result = await plan.execute {
                !self.isMonitoring && self.device?.id == device.id
            } write: { target in
                guard let bits = target.bits else {
                    return device.setNominalSampleRate(Double(target.rate))
                }
                guard let stream, let description = formats.first(where: {
                    $0.mSampleRate == Double(target.rate) && Int($0.mBitsPerChannel) == bits
                }) else { return false }
                stream.physicalFormat = description
                return true
            } read: {
                self.readOutput()
                return self.actual
            }
            guard !Task.isCancelled else { return }
            switch result {
            case .skipped: self.status = nil
            case .unsupported: self.status = "No supported output rate"
            case .rejected: self.status = "Output refused the requested format"
            case .unconfirmed: self.status = "Couldn’t confirm the output format"
            case .verified(let value):
                self.status = nil
                self.runUserScript(value)
            }
        }
    }

    private func runUserScript(_ format: AudioFormat) {
        guard let path = defaults.string(forKey: Preference.script), !path.isEmpty else { return }
        var arguments = [String(format.rate)]
        if let bits = format.bits { arguments.append(String(bits)) }
        Task {
            do {
                let task = try NSUserUnixTask(url: URL(fileURLWithPath: path))
                try await task.execute(withArguments: arguments)
            } catch {
                status = "Couldn’t run the selected script"
            }
        }
    }
}

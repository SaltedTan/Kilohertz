import AppKit
import Combine
import CoreAudio
import SimplyCoreAudio

@MainActor
final class CoreAudioOutput: OutputHardware {
    private let audio = SimplyCoreAudio()

    var outputs: [OutputDevice] {
        audio.allOutputDevices.compactMap { device in
            guard device.isAlive, let uid = device.uid else { return nil }
            return OutputDevice(id: device.id, uid: uid, name: device.name)
        }
    }

    var defaultOutputID: UInt32? { audio.defaultOutputDevice?.id }

    // A reconnected device can have a different object ID, and an old ID can be reused.
    private func resolve(_ output: OutputDevice) -> AudioDevice? {
        guard let device = AudioDevice.lookup(by: output.id), device.isAlive,
              device.uid == output.uid else { return nil }
        return device
    }

    static func read(_ device: AudioDevice) -> AudioFormat? {
        guard let rate = device.nominalSampleRate, let hz = Int(exactly: rate), hz > 0 else { return nil }
        let bits = device.streams(scope: .output)?.first?.physicalFormat?.mBitsPerChannel
        return AudioFormat(rate: hz, bits: bits.flatMap { $0 > 0 ? Int($0) : nil })
    }

    func read(_ output: OutputDevice) -> AudioFormat? {
        resolve(output).flatMap(Self.read)
    }

    func supportedRates(for output: OutputDevice) -> [Int] {
        (resolve(output)?.nominalSampleRates ?? []).compactMap { Int(exactly: $0) }
    }

    func details(for output: OutputDevice) -> OutputDetails? {
        guard let device = resolve(output) else { return nil }
        // The model is shared by devices of the same type. Never fall back to
        // the user-editable display name, model UID or individual device UID.
        let model = try? AudioHardwareObject(id: device.id).modelName
        return OutputDetails(model: model == output.uid ? nil : model, connection: device.transportType?.rawValue)
    }

    private func formats(for stream: AudioStream) -> [AudioStreamBasicDescription] {
        guard let current = stream.physicalFormat else { return [] }
        return (stream.availablePhysicalFormats ?? []).map(\.mFormat).filter {
            $0.mFormatID == kAudioFormatLinearPCM &&
            $0.mFormatFlags & kAudioFormatFlagIsNonMixable == 0 &&
            $0.mChannelsPerFrame == current.mChannelsPerFrame &&
            Int(exactly: $0.mSampleRate) != nil
        }
    }

    func physicalFormats(for output: OutputDevice) -> [AudioFormat] {
        guard let stream = resolve(output)?.streams(scope: .output)?.first else { return [] }
        return formats(for: stream).map { AudioFormat(rate: Int($0.mSampleRate), bits: Int($0.mBitsPerChannel)) }
    }

    func write(_ target: AudioFormat, to output: OutputDevice) -> Bool {
        guard let device = resolve(output) else { return false }
        guard let bits = target.bits else { return device.setNominalSampleRate(Double(target.rate)) }
        guard let stream = device.streams(scope: .output)?.first,
              let description = formats(for: stream).first(where: {
                  $0.mSampleRate == Double(target.rate) && Int($0.mBitsPerChannel) == bits
              }) else { return false }
        stream.physicalFormat = description
        return true
    }
}

extension OutputDevices {
    // The pre-beta builds use a different bundle ID, so macOS can run both.
    static let conflictingIDs = ["com.vincent-neo.LosslessSwitcher", "local.kilohertz.player"]

    convenience init() {
        self.init(hardware: CoreAudioOutput(), defaults: .standard,
                  readOnly: CommandLine.arguments.contains("--monitor-only"),
                  hasConflict: {
                      Self.conflictingIDs.contains {
                          !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty
                      }
                  })
        onVerified = { [weak self] format in self?.runUserScript(format) }

        for name in [Notification.Name.deviceListChanged, .defaultOutputDeviceChanged,
                     .deviceIsAliveDidChange, .deviceOwnedObjectsDidChange] {
            NotificationCenter.default.publisher(for: name)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.reloadDevices() }.store(in: &subscriptions)
        }
        NotificationCenter.default.publisher(for: .deviceAvailableNominalSampleRatesDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                if let device = note.object as? AudioDevice { self?.ratesChanged(for: device.id) }
            }.store(in: &subscriptions)
        for name in [Notification.Name.deviceNominalSampleRateDidChange, .streamPhysicalFormatDidChange] {
            NotificationCenter.default.publisher(for: name)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.outputFormatChanged() }.store(in: &subscriptions)
        }
    }
}

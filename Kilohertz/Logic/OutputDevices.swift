//
//  OutputDevices.swift
//  Kilohertz
//
//  Created by Vincent Neo on 20/4/22.
//

import Combine
import Foundation
import OSLog

private let outputLog = Logger(subsystem: "io.github.saltedtan.kilohertz", category: "Output")

struct OutputDevice: Equatable, Identifiable {
    let id: UInt32
    let uid: String
    let name: String
}

@MainActor
protocol OutputHardware {
    var outputs: [OutputDevice] { get }
    var defaultOutputID: UInt32? { get }
    func read(_ device: OutputDevice) -> AudioFormat?
    func supportedRates(for device: OutputDevice) -> [Int]
    func details(for device: OutputDevice) -> OutputDetails?
    func physicalFormats(for device: OutputDevice) -> [AudioFormat]
    func write(_ format: AudioFormat, to device: OutputDevice) -> Bool
}

// Keep the diagnostic descriptions independent of the popover's display text.
enum OutputStatus: String {
    case waitingForMusic = "Waiting for Music"
    case checkingMusic = "Checking Music…"
    case waitingForPlayback = "Waiting for playback"
    case rateUnavailable = "Rate unavailable"
    case waitingForReport = "Waiting for the next playback report"
    case outputUnavailable = "Output unavailable"
    case waitingForDevice = "Waiting for selected output"
    case waitingForFormat = "Waiting for output format"
    case switching = "Switching…"
    case unsupported = "No supported output rate"
    case rejected = "Output refused the requested format"
    case unconfirmed = "Couldn’t confirm the output format"
}

@MainActor
final class OutputDevices: ObservableObject {
    private let hardware: any OutputHardware
    private let defaults: UserDefaults
    private let readOnly: Bool
    private let hasConflict: () -> Bool
    private let recoveryDelays: [Duration]
    private(set) var isSleeping = false
    private var waitingForOutput = false
    // Cancelling a Swift task cannot retract a request already accepted by Core Audio.
    private var pendingWrite: (device: OutputDevice, target: AudioFormat, deadline: ContinuousClock.Instant)?
    private(set) var recovery: Task<Void, Never>?
    private(set) var verification: Task<Void, Never>?
    private let formatSignal = ChangeSignal()
    private let sourceSignal = ChangeSignal()
    var subscriptions = Set<AnyCancellable>()
    var onVerified: ((AudioFormat) -> Void)?

    @Published private(set) var devices: [OutputDevice] = []
    @Published private(set) var defaultOutput: OutputDevice?
    @Published private(set) var device: OutputDevice?
    private(set) var selectedName: String?
    @Published private(set) var actual: AudioFormat?
    @Published private(set) var source: AudioFormat?
    @Published private(set) var status: OutputStatus? = .waitingForMusic
    @Published private(set) var conflict = false
    @Published var musicAccess: MusicAccess = .notChecked
    @Published private(set) var retryingMusicAccess = false
    // The chosen format can be a fallback even when no write is needed.
    @Published private(set) var plannedFormat: AudioFormat?
    private(set) var detectionMS: Int?
    private(set) var requested: AudioFormat?
    private(set) var recentSwitches: [SwitchRecord] = []
    private var verifiedSwitch: SwitchRecord?
    @Published private(set) var failedScript: String?

    var statusText: String? {
        if status == .rateUnavailable, readMusicDirectly {
            switch musicAccess {
            case .denied: return "Rate unavailable · Music access denied"
            case .needsConsent: return "Rate unavailable · Music consent required"
            case .allowed: return "Music hasn’t reported a rate"
            case .unavailable: return "Couldn’t check Music access"
            case .notChecked: break
            }
        }
        if let status { return status.rawValue }
        guard let actual, let source else { return nil }
        return actual.rate == source.rate ? "Sample rates match" : "Sample rates differ"
    }

    func diagnostics(version: String, build: String) -> String {
        let details = device.flatMap(hardware.details)
        let rates = device.map(hardware.supportedRates) ?? []
        let scriptConfigured = !(defaults.string(forKey: Preference.script) ?? "").isEmpty
        return Diagnostics.report(version: version, build: build, output: self, details: details,
                                  rates: rates, scriptConfigured: scriptConfigured)
    }

    @Published var selectedUID: String? {
        didSet {
            if oldValue != selectedUID { selectedName = nil }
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
    var switchAutomatically: Bool {
        get { !isMonitoring }
        set {
            guard !locked, !conflict else { return }
            monitorOnly = !newValue
        }
    }

    // Manual snapshots have no playback boundary for a report lookup. Never
    // discard a report-only reading or interrupt a switch to start one.
    var canCheckCurrentTrack: Bool {
        readMusicDirectly && !isSleeping && status != .checkingMusic && verification == nil
            && (source == nil || (musicAccess != .denied && musicAccess != .unavailable))
    }

    // Settings Retry checks Automation non-destructively, so it stays available
    // while fallback report checks run or after a playback report arrives.
    var canRetryMusicAccess: Bool {
        readMusicDirectly && !isSleeping && verification == nil && !retryingMusicAccess
    }

    func setRetryingMusicAccess(_ retrying: Bool) {
        if retryingMusicAccess != retrying { retryingMusicAccess = retrying }
    }

    init(hardware: any OutputHardware, defaults: UserDefaults, readOnly: Bool = false,
         hasConflict: @escaping () -> Bool = { false },
         recoveryDelays: [Duration] = [.milliseconds(150), .milliseconds(350), .milliseconds(750),
                                       .milliseconds(1_500), .milliseconds(2_500)]) {
        self.hardware = hardware
        self.defaults = defaults
        self.readOnly = readOnly
        self.hasConflict = hasConflict
        self.recoveryDelays = recoveryDelays
        defaults.register(defaults: [Preference.automation: true])
        selectedUID = defaults.string(forKey: Preference.device)
        preferFamily = defaults.bool(forKey: Preference.family)
        switchDepth = defaults.bool(forKey: Preference.depth)
        monitorOnly = readOnly || defaults.bool(forKey: Preference.monitor)
        readMusicDirectly = !readOnly && defaults.bool(forKey: Preference.automation)
        checkForConflict()
        reloadDevices()
    }

    func checkForConflict() {
        conflict = hasConflict()
        if conflict {
            verification?.cancel()
            verification = nil
        }
    }

    // Discard the old source before any route notification can apply it to
    // a new device. A wake can also arrive without a preceding sleep event.
    func setSleeping(_ sleeping: Bool) {
        isSleeping = sleeping
        recovery?.cancel()
        recovery = nil
        pendingWrite = nil
        device = nil
        defaultOutput = nil
        updateSource(nil, status: sleeping ? .waitingForMusic : .checkingMusic)
        if !sleeping {
            checkForConflict()
            reloadDevices()
        }
    }

    func reloadDevices() {
        guard !isSleeping else { return }
        recovery?.cancel()
        recovery = nil
        scanDevices()
        if device == nil { recoverOutput() }
    }

    private func scanDevices() {
        devices = hardware.outputs
        let defaultID = hardware.defaultOutputID
        defaultOutput = devices.first { $0.id == defaultID }
        let next: OutputDevice?
        if let selectedUID {
            next = devices.first { $0.uid == selectedUID }
            if let next { selectedName = next.name }
        } else {
            next = defaultOutput
        }

        // One connection can produce several list, default and liveness events.
        // Preserve an in-flight write and its verification on the same output.
        if let next, next == device, !waitingForOutput {
            observeFormat()
            if actual != nil || verification != nil { return }
        }
        device = next
        apply()
    }

    // Core Audio may announce a device before its streams or rates are readable.
    // Re-enumerate each time. Never capture the track or a device across a delay.
    private func recoverOutput() {
        guard recovery == nil else { return }
        recovery = Task { [weak self, recoveryDelays] in
            for delay in recoveryDelays {
                do { try await Task.sleep(for: delay) } catch { return }
                guard !Task.isCancelled, let self else { return }
                self.scanDevices()
                if !self.waitingForOutput { break }
            }
            self?.recovery = nil
        }
    }

    func ratesChanged(for id: UInt32) {
        guard let device else { reloadDevices(); return }
        guard device.id == id, verification == nil else { return }
        apply()
    }

    func outputFormatChanged() {
        guard !isSleeping else { return }
        if waitingForOutput {
            scanDevices()
        } else {
            observeFormat()
            if actual == nil, verification == nil { reloadDevices() }
        }
        formatSignal.notify()
    }

    // A late match changes the live status only. The original request still
    // failed verification and must never trigger a script retroactively.
    private func observeFormat() {
        actual = device.flatMap(hardware.read)
        if status == .rejected || status == .unconfirmed, let device, isSelected(device),
           let actual, plannedFormat?.matches(actual) == true {
            status = nil
        }
    }

    private func isSelected(_ output: OutputDevice) -> Bool {
        guard device == output else { return false }
        if let selectedUID { return output.uid == selectedUID }
        return hardware.defaultOutputID == output.id
    }

    private func physicalFormats(for source: AudioFormat, on device: OutputDevice) -> [AudioFormat] {
        switchDepth && source.bits != nil ? hardware.physicalFormats(for: device) : []
    }

    // A pending write can also belong to a skipped song whose task was cancelled.
    // Only the original verification still owns a requested format.
    private var acceptedTarget: AudioFormat? {
        guard let pendingWrite, verification != nil, requested == pendingWrite.target,
              .now < pendingWrite.deadline, isSelected(pendingWrite.device),
              !isMonitoring, !hasConflict() else { return nil }
        return pendingWrite.target
    }

    func beginPlayingCheck() {
        // A scheduled probe can detect the next rate just before Playing arrives.
        // Clear the stale source but keep the accepted request and its record.
        guard acceptedTarget != nil, let device else {
            updateSource(nil, status: .checkingMusic)
            return
        }
        source = nil
        detectionMS = nil
        status = .checkingMusic
        actual = hardware.read(device)
    }

    func updateSource(_ format: AudioFormat?, status: OutputStatus?, detectionMS: Int? = nil) {
        guard !isSleeping || format == nil else { return }
        let awaitingSource = source == nil && verification != nil
        source = format
        sourceSignal.notify()
        self.status = status
        self.detectionMS = detectionMS
        if awaitingSource, let format, let device, let target = acceptedTarget,
           OutputPlan.target(for: format, supported: hardware.supportedRates(for: device),
                             preferFamily: preferFamily,
                             physicalFormats: physicalFormats(for: format, on: device)) == target {
            self.status = .switching
            return
        }
        apply()
        if readOnly {
            let state = format?.label ?? status?.rawValue ?? "Unknown"
            let line = "Music   \(state)    Output   \(actual?.label ?? "—")    Monitor only\n"
            FileHandle.standardOutput.write(Data(line.utf8))
        }
    }

    private func canVerify(_ device: OutputDevice) async -> Bool {
        // Never confirm or retry while we lack a fresh Music reading. New
        // notifications share the original write's deadline.
        while source == nil, let pendingWrite {
            guard .now < pendingWrite.deadline else { return false }
            let seen = sourceSignal.generation
            do { try await sourceSignal.wait(after: seen, until: pendingWrite.deadline) } catch { return false }
        }
        return source != nil && !isMonitoring && isSelected(device)
    }

    private func apply() {
        verification?.cancel()
        verification = nil
        verifiedSwitch = nil
        failedScript = nil
        requested = nil
        plannedFormat = nil
        if pendingWrite?.device != device { pendingWrite = nil }
        actual = device.flatMap(hardware.read)
        waitingForOutput = true
        guard let device else {
            if source != nil {
                status = selectedUID == nil ? .outputUnavailable : .waitingForDevice
                outputLog.info("Waiting for output device")
                // Music can resume after the wake-time scan has already ended.
                recoverOutput()
            }
            return
        }
        guard let actual else {
            if source != nil {
                status = .waitingForFormat
                outputLog.info("Waiting for output format")
            }
            recoverOutput()
            return
        }
        waitingForOutput = false
        guard let source else { return }
        status = nil
        checkForConflict()
        guard !isMonitoring else {
            outputLog.info("Monitoring only, conflict=\(self.conflict)")
            return
        }

        // A skip back can initially look like a match, then the skipped track's
        // write lands. Let that one request settle before deciding the new plan.
        if let pending = pendingWrite, !pending.target.matches(actual), .now < pending.deadline {
            status = .switching
            verification = Task { [weak self] in
                while ContinuousClock.now < pending.deadline {
                    guard let self, self.device == pending.device else { return }
                    let seen = self.formatSignal.generation
                    if let value = self.hardware.read(pending.device), pending.target.matches(value) { break }
                    let next = min(pending.deadline, ContinuousClock.now + .milliseconds(100))
                    do { try await self.formatSignal.wait(after: seen, until: next) } catch { return }
                }
                guard !Task.isCancelled else { return }
                self?.pendingWrite = nil
                self?.apply()
            }
            return
        }
        pendingWrite = nil

        let rates = hardware.supportedRates(for: device)
        guard !rates.isEmpty else {
            waitingForOutput = true
            status = .unsupported
            outputLog.info("Waiting for supported output rates")
            recoverOutput()
            return
        }
        let target = OutputPlan.target(
            for: source, supported: rates, preferFamily: preferFamily,
            physicalFormats: physicalFormats(for: source, on: device)
        )
        let plan = OutputPlan.choose(target: target, output: actual)
        plannedFormat = target
        outputLog.info("Source=\(source.rate) Hz, output=\(actual.rate) Hz, plan=\(String(describing: plan), privacy: .public)")
        guard plan != .unchanged else { return }
        status = .switching
        verification = Task { [weak self] in
            guard let self else { return }
            // Keep this task's record separate from any newer switch that cancels it.
            var record: SwitchRecord?
            var seenFormat = self.formatSignal.generation
            let result = await plan.execute(allowed: {
                await self.canVerify(device)
            }, write: { target in
                self.checkForConflict()
                guard !self.isMonitoring else { return false }
                if record == nil {
                    let entry = SwitchRecord(source: source, before: actual, target: target, detectionMS: self.detectionMS)
                    record = entry
                    self.requested = target
                    self.recentSwitches.insert(entry, at: 0)
                    if self.recentSwitches.count > 5 { self.recentSwitches.removeLast() }
                }
                seenFormat = self.formatSignal.generation
                let accepted = self.hardware.write(target, to: device)
                record?.requests.append(accepted)
                if accepted, self.device == device {
                    self.pendingWrite = (device, target, .now + .seconds(1))
                }
                outputLog.info("Requested \(target.rate) Hz, accepted=\(accepted)")
                return accepted
            }, read: {
                self.actual = self.hardware.read(device)
                record?.readback = self.actual
                outputLog.info("Readback=\(self.actual?.rate ?? 0) Hz")
                return self.actual
            }, retryDelay: .milliseconds(700), waitForChange: { duration in
                let before = seenFormat
                try await self.formatSignal.wait(after: before, until: .now + duration)
                let changed = self.formatSignal.generation != before
                seenFormat = self.formatSignal.generation
                return changed
            })
            record?.finish(result)
            outputLog.info("Switch result=\(String(describing: result), privacy: .public), cancelled=\(Task.isCancelled)")
            guard !Task.isCancelled else { return }
            self.verification = nil
            self.pendingWrite = nil
            switch result {
            case .skipped:
                self.requested = nil
                if self.source != nil { self.status = nil }
                self.reloadDevices()
            case .unsupported: self.status = .unsupported
            case .rejected: self.status = .rejected
            case .unconfirmed:
                self.status = .unconfirmed
                if self.actual == nil { self.reloadDevices() }
            case .verified(let value):
                self.status = nil
                self.verifiedSwitch = record
                self.onVerified?(value)
                // A DAC can expose additional rates while settling on a fallback.
                if value.rate != self.source?.rate, self.hardware.supportedRates(for: device) != rates {
                    self.apply()
                }
            }
        }
    }

    @discardableResult
    func runUserScript(_ format: AudioFormat) -> Task<Void, Never>? {
        guard let record = verifiedSwitch,
              let path = defaults.string(forKey: Preference.script), !path.isEmpty else { return nil }
        var arguments = [String(format.rate)]
        if let bits = format.bits { arguments.append(String(bits)) }
        return Task {
            do {
                let task = try NSUserUnixTask(url: URL(fileURLWithPath: path))
                try await task.execute(withArguments: arguments)
            } catch {
                record.scriptFailed = true
                if verifiedSwitch === record, defaults.string(forKey: Preference.script) == path {
                    failedScript = path
                }
            }
        }
    }
}

import XCTest
@testable import Switching

@MainActor
final class SimulatedHardware: OutputHardware {
    let speakers = OutputDevice(id: 1, uid: "built-in", name: "Speakers")
    let dac = OutputDevice(id: 2, uid: "usb", name: "USB DAC")
    let reconnected = OutputDevice(id: 3, uid: "usb", name: "USB DAC")
    var outputs: [OutputDevice] = []
    var defaultOutputID: UInt32? = 1
    var formats: [UInt32: AudioFormat] = [1: .init(rate: 48_000), 2: .init(rate: 48_000)]
    var rates = [44_100, 48_000]
    var containers: [AudioFormat] = []
    var rateReads = 0
    var deviceDetails: OutputDetails?
    var writes: [(OutputDevice, AudioFormat)] = []
    var acceptsWrites = true
    var onWrite: (() -> Void)?

    func read(_ device: OutputDevice) -> AudioFormat? {
        guard outputs.contains(device) else { return nil }
        return formats[device.id]
    }

    func supportedRates(for device: OutputDevice) -> [Int] {
        rateReads += 1
        return rates
    }
    func physicalFormats(for device: OutputDevice) -> [AudioFormat] { containers }
    func details(for device: OutputDevice) -> OutputDetails? { deviceDetails }

    func write(_ format: AudioFormat, to device: OutputDevice) -> Bool {
        writes.append((device, format))
        guard acceptsWrites else { return false }
        formats[device.id] = format
        onWrite?()
        return true
    }
}

@MainActor
final class ReconnectionTests: XCTestCase {
    func testAnotherSwitcherBlocksWritesUntilItQuits() async {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.speakers]
        let suite = "KilohertzTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var otherAppRunning = true
        let output = OutputDevices(hardware: hardware, defaults: defaults, hasConflict: { otherAppRunning })
        var verified = [Int]()
        output.onVerified = { verified.append($0.rate) }

        output.updateSource(.init(rate: 44_100), status: nil)
        await output.verification?.value
        XCTAssertTrue(output.isMonitoring)
        XCTAssertTrue(hardware.writes.isEmpty)
        XCTAssertTrue(verified.isEmpty)

        otherAppRunning = false
        output.checkForConflict()
        output.updateSource(.init(rate: 44_100), status: nil)
        await output.verification?.value
        XCTAssertFalse(output.isMonitoring)
        XCTAssertEqual(hardware.writes.map(\.1.rate), [44_100])
        XCTAssertEqual(verified, [44_100])
    }

    private func makeOutput(_ hardware: SimulatedHardware) -> OutputDevices {
        let suite = "KilohertzTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        defaults.set(hardware.dac.uid, forKey: Preference.device)
        return OutputDevices(hardware: hardware, defaults: defaults, recoveryDelays: [.zero, .zero])
    }

    private func beginDelayedSpeakerSwitch(switchDepth: Bool = false) async -> (SimulatedHardware, OutputDevices) {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.speakers]
        hardware.rates = [44_100, 48_000, 96_000]
        let output = makeOutput(hardware)
        output.selectedUID = nil
        output.switchDepth = switchDepth
        let accepted = AsyncStream<Void>.makeStream()
        hardware.onWrite = { [weak hardware] in
            guard let hardware else { return }
            hardware.onWrite = nil
            // Core Audio accepted 96 kHz, but the hardware still reads 48 kHz.
            hardware.formats[hardware.speakers.id] = .init(rate: 48_000)
            accepted.continuation.finish()
        }
        output.updateSource(.init(rate: 96_000), status: nil)
        let timeout = Task {
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            XCTFail("The initial speaker change was never requested")
            accepted.continuation.finish()
        }
        for await _ in accepted.stream {}
        timeout.cancel()
        return (hardware, output)
    }

    func testPlayingConfirmsAcceptedSwitchBeforeOrAfterHardwareSettles() async throws {
        for musicFirst in [false, true] {
            let (hardware, output) = await beginDelayedSpeakerSwitch()
            let original = try XCTUnwrap(output.verification)
            let record = try XCTUnwrap(output.recentSwitches.first)
            let actual = AudioFormat(rate: 96_000, bits: 32)
            var verified = [AudioFormat]()
            output.onVerified = { verified.append($0) }

            // A scheduled probe saw the new rate just before Music sent Playing.
            output.beginPlayingCheck()
            XCTAssertNil(output.source)
            if musicFirst { output.updateSource(.init(rate: 96_000), status: nil) }
            hardware.formats[hardware.speakers.id] = actual
            output.outputFormatChanged()
            XCTAssertTrue(verified.isEmpty)
            if !musicFirst { output.updateSource(.init(rate: 96_000), status: nil) }
            await original.value
            await output.verification?.value

            XCTAssertEqual(hardware.writes.map(\.1.rate), [96_000])
            XCTAssertEqual(verified, [actual])
            XCTAssertEqual(output.recentSwitches.count, 1)
            XCTAssertTrue(output.recentSwitches.first === record)
            XCTAssertEqual(record.readback, actual)
            XCTAssertTrue(record.summary.contains("verified after "))
            XCTAssertNil(output.status)
            XCTAssertEqual(output.actual, actual)
        }
    }

    func testPlayingWithoutFreshRateCannotVerifyOrRetry() async throws {
        let (hardware, output) = await beginDelayedSpeakerSwitch()
        let original = try XCTUnwrap(output.verification)
        output.onVerified = { _ in XCTFail("Verified without a fresh source") }
        output.beginPlayingCheck()
        hardware.formats[hardware.speakers.id] = .init(rate: 96_000)
        output.outputFormatChanged()
        await original.value
        XCTAssertNil(output.verification)
        XCTAssertNil(output.requested)
        XCTAssertEqual(output.status, .checkingMusic)
        XCTAssertTrue(output.recentSwitches[0].summary.contains("verification stopped"))

        // A later matching song must not claim the expired request.
        output.updateSource(.init(rate: 96_000), status: nil)
        await output.verification?.value
        XCTAssertEqual(hardware.writes.count, 1)
    }

    func testPlayingKeepsMatchingFallbackButReplansDifferentDepth() async {
        for switchDepth in [false, true] {
            let (hardware, output) = await beginDelayedSpeakerSwitch(switchDepth: switchDepth)
            let physical = AudioFormat(rate: 96_000, bits: 24)
            let landed = AudioFormat(rate: 96_000, bits: 32)
            var verified = [AudioFormat]()
            output.onVerified = { verified.append($0) }
            output.beginPlayingCheck()
            hardware.containers = [physical, landed]
            hardware.formats[hardware.speakers.id] = landed
            output.updateSource(.init(rate: 192_000, bits: 24), status: nil)
            await output.verification?.value
            XCTAssertEqual(verified, [switchDepth ? physical : landed])
            XCTAssertEqual(hardware.writes.count, switchDepth ? 2 : 1)
        }
    }

    func testPlayingCannotVerifyAfterDefaultChangesBeforeNotification() async throws {
        let (hardware, output) = await beginDelayedSpeakerSwitch()
        let original = try XCTUnwrap(output.verification)
        output.onVerified = { _ in XCTFail("Verified the old default output") }
        output.beginPlayingCheck()
        output.updateSource(.init(rate: 96_000), status: nil)
        hardware.outputs.append(hardware.dac)
        hardware.formats = [1: .init(rate: 96_000), 2: .init(rate: 96_000)]
        hardware.defaultOutputID = hardware.dac.id
        await original.value
        XCTAssertEqual(output.device, hardware.dac)
        XCTAssertEqual(hardware.writes.count, 1)
    }

    func testSkipBackWhilePreviousSpeakerWriteIsStillSettling() async {
        let (hardware, output) = await beginDelayedSpeakerSwitch()
        var verified = [Int]()
        output.onVerified = { verified.append($0.rate) }
        output.beginPlayingCheck()
        output.updateSource(.init(rate: 48_000), status: nil)
        XCTAssertEqual(hardware.writes.count, 1)

        // The skipped song's write completes after the new track already matched.
        hardware.formats[hardware.speakers.id] = .init(rate: 96_000)
        output.outputFormatChanged()
        await output.verification?.value
        await output.verification?.value
        XCTAssertEqual(hardware.writes.map(\.1.rate), [96_000, 48_000])
        XCTAssertEqual(verified, [48_000])
        XCTAssertEqual(output.actual?.rate, 48_000)
        XCTAssertNil(output.status)

        // An unrelated adjustment after the transition is the user's to keep.
        hardware.formats[hardware.speakers.id] = .init(rate: 44_100)
        output.outputFormatChanged()
        await output.verification?.value
        XCTAssertEqual(hardware.writes.count, 2)
        XCTAssertEqual(output.actual?.rate, 44_100)
    }

    func testCopyDuringVerificationDoesNotRestartOrCompleteTheSwitch() async {
        let (hardware, output) = await beginDelayedSpeakerSwitch()
        let pending = output.verification
        let report = output.diagnostics(version: "test", build: "1")
        XCTAssertTrue(report.contains("Requested: 96000 Hz"))
        XCTAssertTrue(report.contains("accepted | readback unavailable | pending"))
        XCTAssertEqual(hardware.writes.count, 1)
        XCTAssertFalse(pending?.isCancelled ?? true)

        output.monitorOnly = true
        await pending?.value
        let cancelled = output.diagnostics(version: "test", build: "1")
        XCTAssertTrue(cancelled.contains("Requested: none"))
        XCTAssertTrue(cancelled.contains("verification stopped after "))
        XCTAssertFalse(cancelled.contains("verified after "))
        XCTAssertEqual(hardware.writes.count, 1)
    }

    func testPauseAndMonitorOnlyCancelCorrectionAfterRapidSkip() async {
        for pause in [true, false] {
            let (hardware, output) = await beginDelayedSpeakerSwitch()
            output.updateSource(.init(rate: 48_000), status: nil)
            let settling = output.verification
            if pause {
                output.updateSource(nil, status: .waitingForPlayback)
            } else {
                output.monitorOnly = true
            }
            hardware.formats[hardware.speakers.id] = .init(rate: 96_000)
            output.outputFormatChanged()
            await settling?.value
            await output.verification?.value
            XCTAssertEqual(hardware.writes.map(\.1.rate), [96_000])
            XCTAssertEqual(output.actual?.rate, 96_000)
        }
    }

    func testTwentyQueuedRateChangesAndResume() async {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.speakers]
        hardware.rates = [44_100, 48_000, 96_000]
        let output = makeOutput(hardware)
        output.selectedUID = nil
        var verified = [Int]()
        output.onVerified = { verified.append($0.rate) }
        let sequence = (0..<20).map { [96_000, 44_100, 48_000, 44_100, 96_000, 48_000][$0 % 6] }
        for rate in sequence {
            output.updateSource(nil, status: .checkingMusic)
            var elapsed = Duration.zero
            await Playback.observe(
                since: .now, switchDepth: false,
                currentTrack: { .playing(rate) }, latestReport: { _ in nil },
                waitUntil: { elapsed = $0 },
                publish: {
                    guard case .format(let format) = $0 else { return XCTFail("Missing queued track") }
                    XCTAssertEqual(elapsed, .zero)
                    output.updateSource(format, status: nil)
                }
            )
            await output.verification?.value
            XCTAssertEqual(output.actual?.rate, rate)
            output.updateSource(nil, status: .waitingForPlayback)
            output.updateSource(.init(rate: rate), status: nil)
            await output.verification?.value
        }
        XCTAssertEqual(hardware.writes.map(\.1.rate), sequence)
        XCTAssertEqual(verified, sequence)
        XCTAssertEqual(output.recentSwitches.map(\.target.rate), Array(sequence.suffix(5).reversed()))
    }

    func testBufferedTracksSwitchBuiltInSpeakersOncePerChange() async {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.speakers]
        hardware.formats[hardware.speakers.id] = .init(rate: 44_100)
        hardware.rates = [44_100, 48_000, 96_000]
        let output = makeOutput(hardware)
        output.selectedUID = nil
        var verified = [Int]()
        output.onVerified = { verified.append($0.rate) }

        // The last track starts at 48 kHz and upgrades in place. Both changes
        // should be verified without a second player event or manual refresh.
        for (initial, next, ready) in [(44_100, 96_000, 5_500), (96_000, 44_100, 1_200),
                                      (48_000, 96_000, 8_949)] {
            var elapsed = Duration.zero
            output.updateSource(nil, status: .checkingMusic)
            await Playback.observe(
                since: .now, switchDepth: false,
                currentTrack: { .playing(elapsed < .milliseconds(ready) ? initial : next) },
                latestReport: { _ in nil },
                waitUntil: { offset in
                    await output.verification?.value
                    elapsed = offset
                },
                publish: {
                    guard case .format(let format) = $0 else { return XCTFail("Expected a playing track") }
                    output.updateSource(format, status: nil)
                }
            )
            await output.verification?.value
            XCTAssertEqual(output.actual?.rate, next)
            XCTAssertEqual(output.source?.rate, next)
            XCTAssertNil(output.status)
        }
        XCTAssertEqual(hardware.writes.map(\.1.rate), [96_000, 44_100, 48_000, 96_000])
        XCTAssertEqual(verified, [96_000, 44_100, 48_000, 96_000])
    }

    func testReportFirstSwitchIsVerifiedBeforeDirectUpgrade() async {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.speakers]
        hardware.formats[hardware.speakers.id] = .init(rate: 44_100)
        hardware.rates = [44_100, 48_000, 96_000]
        let output = makeOutput(hardware)
        output.selectedUID = nil
        var verified = [Int]()
        output.onVerified = { verified.append($0.rate) }

        var elapsed = Duration.zero
        await Playback.observe(
            since: .now, switchDepth: false,
            currentTrack: {
                guard output.source != nil else { return .playing(nil) }
                return .playing(elapsed < .milliseconds(8_949) ? 48_000 : 96_000)
            },
            latestReport: { date in
                PlaybackReport(date: date, message:
                    "fpfs_ReportAudioPlaybackThroughFigLog: [Rendition Lossless] [SampleRate 48000] [BitDepth 24]")
            },
            waitUntil: { offset in
                if offset >= .seconds(8) { await output.verification?.value }
                elapsed = offset
            },
            publish: {
                guard case .format(let format) = $0 else { return XCTFail("Expected a playing track") }
                output.updateSource(format, status: nil)
            }
        )
        await output.verification?.value
        XCTAssertEqual(hardware.writes.map(\.1.rate), [48_000, 96_000])
        XCTAssertEqual(verified, [48_000, 96_000])
        XCTAssertEqual(output.actual?.rate, 96_000)
        XCTAssertNil(output.status)
    }

    func testAutomaticCheckRecoversWhenSpeakersIgnoreTheFirstWrite() async {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.speakers]
        hardware.formats[hardware.speakers.id] = .init(rate: 96_000)
        hardware.rates = [44_100, 48_000, 96_000]
        let output = makeOutput(hardware)
        output.selectedUID = nil
        var verified = [Int]()
        output.onVerified = { verified.append($0.rate) }
        hardware.onWrite = { [weak hardware] in
            guard let hardware else { return }
            hardware.onWrite = nil
            hardware.formats[hardware.speakers.id] = .init(rate: 96_000)
        }
        // Music already has the right answer. No second player event or manual refresh.
        output.updateSource(.init(rate: 44_100), status: nil)
        await output.verification?.value
        XCTAssertEqual(hardware.writes.map(\.1.rate), [44_100, 44_100])
        let report = output.diagnostics(version: "test", build: "1")
        XCTAssertTrue(report.contains("accepted, retry accepted | readback 44100 Hz | verified after "))
        XCTAssertEqual(output.recentSwitches.count, 1)
        XCTAssertEqual(output.actual?.rate, 44_100)
        XCTAssertEqual(verified, [44_100])
        XCTAssertNil(output.status)
    }

    func testSelectedDACReturnsWithNewIDAndMatchesTrackStartedWhileDisconnected() async {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.speakers, hardware.dac]
        let output = makeOutput(hardware)
        var verified: [AudioFormat] = []
        output.onVerified = { verified.append($0) }
        output.updateSource(.init(rate: 48_000), status: nil)
        XCTAssertEqual(output.actual?.rate, 48_000)

        hardware.outputs = [hardware.speakers]
        output.reloadDevices()
        output.updateSource(.init(rate: 44_100), status: nil)
        XCTAssertNil(output.device)
        XCTAssertNil(output.actual)
        XCTAssertEqual(output.selectedUID, hardware.dac.uid)
        XCTAssertTrue(hardware.writes.isEmpty)

        // Enumeration can precede the first readable rate. No further notification arrives.
        hardware.outputs.append(hardware.reconnected)
        output.reloadDevices()
        XCTAssertNil(output.actual)
        hardware.formats[hardware.reconnected.id] = .init(rate: 48_000)
        await output.recovery?.value
        await output.verification?.value

        XCTAssertEqual(output.device, hardware.reconnected)
        XCTAssertEqual(hardware.writes.map(\.0), [hardware.reconnected])
        XCTAssertEqual(hardware.writes.map(\.1.rate), [44_100])
        XCTAssertEqual(hardware.formats[hardware.speakers.id]?.rate, 48_000)
        XCTAssertEqual(output.actual?.rate, 44_100)
        XCTAssertEqual(verified, [.init(rate: 44_100)])
        XCTAssertNil(output.status)
    }

    func testRetriesStopAndLateRateListUsesLatestTrack() async {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.dac]
        hardware.rates = []
        let output = makeOutput(hardware)
        output.updateSource(.init(rate: 48_000), status: nil)
        output.updateSource(.init(rate: 44_100), status: nil)
        let initialReads = hardware.rateReads
        await output.recovery?.value
        XCTAssertEqual(hardware.rateReads, initialReads + 2)
        XCTAssertNil(output.recovery)
        XCTAssertTrue(hardware.writes.isEmpty)

        hardware.rates = [44_100, 48_000]
        output.reloadDevices()
        await output.verification?.value
        XCTAssertEqual(hardware.writes.map(\.1.rate), [44_100])
        XCTAssertEqual(output.actual?.rate, 44_100)
    }

    func testAdditionalRatesBecomeAvailableOnSameConnection() async {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.dac]
        hardware.rates = [48_000]
        let output = makeOutput(hardware)
        output.updateSource(.init(rate: 44_100), status: nil)
        XCTAssertTrue(hardware.writes.isEmpty)
        hardware.rates.append(44_100)
        output.ratesChanged(for: hardware.dac.id)
        await output.verification?.value
        XCTAssertEqual(hardware.writes.map(\.1.rate), [44_100])
        XCTAssertEqual(output.actual?.rate, 44_100)
    }

    func testExactRateAdvertisedDuringFallbackVerification() async {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.dac]
        hardware.formats[hardware.dac.id] = .init(rate: 44_100)
        let output = makeOutput(hardware)
        hardware.onWrite = { [weak hardware, weak output] in
            guard let hardware else { return }
            hardware.onWrite = nil
            hardware.rates.append(96_000)
            output?.ratesChanged(for: hardware.dac.id)
        }
        output.updateSource(.init(rate: 96_000), status: nil)
        await output.verification?.value
        await output.verification?.value
        XCTAssertEqual(hardware.writes.map(\.1.rate), [48_000, 96_000])
        XCTAssertEqual(output.actual?.rate, 96_000)
    }

    func testDuplicateDeviceNotificationsPreserveVerification() async {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.dac]
        let output = makeOutput(hardware)
        var verified: [AudioFormat] = []
        output.onVerified = { verified.append($0) }
        let id = hardware.dac.id
        hardware.onWrite = { [weak output] in
            output?.reloadDevices()
            output?.outputFormatChanged()
            output?.ratesChanged(for: id)
            output?.reloadDevices()
            XCTAssertTrue(verified.isEmpty)
        }
        output.updateSource(.init(rate: 44_100), status: nil)
        await output.verification?.value
        XCTAssertEqual(verified, [.init(rate: 44_100)])
        XCTAssertEqual(hardware.writes.count, 1)
    }

    func testPauseAndMonitorOnlyPreventWritesDuringRecovery() async {
        for pause in [true, false] {
            let hardware = SimulatedHardware()
            hardware.outputs = [hardware.speakers]
            let output = makeOutput(hardware)
            output.updateSource(.init(rate: 44_100), status: nil)
            if pause {
                output.updateSource(nil, status: .waitingForPlayback)
            } else {
                output.monitorOnly = true
            }
            hardware.outputs.append(hardware.dac)
            await output.recovery?.value
            await output.verification?.value
            XCTAssertEqual(output.actual?.rate, 48_000)
            XCTAssertTrue(hardware.writes.isEmpty)
            if pause { XCTAssertEqual(output.status, .waitingForPlayback) }
        }
    }

    func testDisconnectDuringVerificationRejectsReplacementWithReusedID() async {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.dac]
        let output = makeOutput(hardware)
        output.onVerified = { _ in XCTFail("A disconnected device was verified") }
        let other = OutputDevice(id: hardware.dac.id, uid: "other", name: hardware.dac.name)
        hardware.onWrite = { [weak output, weak hardware] in
            hardware?.outputs = [other]
            output?.reloadDevices()
        }
        output.updateSource(.init(rate: 44_100), status: nil)
        await output.verification?.value
        await output.recovery?.value
        XCTAssertEqual(hardware.writes.map(\.0), [hardware.dac])
        XCTAssertNil(output.device)
        XCTAssertNil(output.actual)
    }

    func testSelectingSystemDefaultCancelsPendingRecovery() async {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.speakers]
        let output = makeOutput(hardware)
        output.updateSource(.init(rate: 44_100), status: nil)
        let pending = output.recovery
        output.selectedUID = nil
        hardware.outputs.append(hardware.dac)
        await pending?.value
        await output.verification?.value
        output.reloadDevices()
        XCTAssertEqual(output.device, hardware.speakers)
        XCTAssertEqual(hardware.writes.map(\.0), [hardware.speakers])
        XCTAssertEqual(output.actual?.rate, 44_100)
    }

    func testDefaultChangesBeforeQueuedWrite() async {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.speakers, hardware.dac]
        let output = makeOutput(hardware)
        output.selectedUID = nil
        output.updateSource(.init(rate: 44_100), status: nil)
        // The hardware can switch routes before the default-change notification arrives.
        hardware.defaultOutputID = hardware.dac.id
        await output.verification?.value
        await output.verification?.value
        XCTAssertEqual(hardware.writes.map(\.0), [hardware.dac])
        XCTAssertEqual(output.actual?.rate, 44_100)
    }

    func testFormatNotificationVerifiesSwitchWithoutWaitingForFallbackTimer() async throws {
        let (hardware, output) = await beginDelayedSpeakerSwitch()
        let verification = try XCTUnwrap(output.verification)
        let actual = AudioFormat(rate: 96_000, bits: 32)
        var verified = [AudioFormat]()
        output.onVerified = { verified.append($0) }

        let start = ContinuousClock.now
        hardware.formats[hardware.speakers.id] = actual
        output.outputFormatChanged()
        await verification.value

        XCTAssertLessThan(start.duration(to: .now), .milliseconds(80))
        XCTAssertEqual(hardware.writes.count, 1)
        XCTAssertEqual(verified, [actual])
        XCTAssertNil(output.status)
    }

    func testLatePlayingNotificationWakesVerificationWhenSourceArrives() async throws {
        let (hardware, output) = await beginDelayedSpeakerSwitch()
        let verification = try XCTUnwrap(output.verification)
        let actual = AudioFormat(rate: 96_000, bits: 32)
        var verified = [AudioFormat]()
        output.onVerified = { verified.append($0) }

        output.beginPlayingCheck()
        hardware.formats[hardware.speakers.id] = actual
        output.outputFormatChanged()
        try? await Task.sleep(for: .milliseconds(15))
        XCTAssertTrue(verified.isEmpty)

        let start = ContinuousClock.now
        output.updateSource(.init(rate: 96_000), status: nil)
        await verification.value

        XCTAssertLessThan(start.duration(to: .now), .milliseconds(40))
        XCTAssertEqual(verified, [actual])
        XCTAssertNil(output.status)
    }
}

import XCTest
@testable import Switching

@MainActor
final class WakeRecoveryTests: XCTestCase {
    private func makeOutput(_ hardware: SimulatedHardware) -> OutputDevices {
        let suite = "KilohertzTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return OutputDevices(hardware: hardware, defaults: defaults, recoveryDelays: [.zero, .zero])
    }

    func testSleepCancelsVerificationAndIgnoresRouteChangesUntilWake() async {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.speakers, hardware.dac]
        let output = makeOutput(hardware)
        output.onVerified = { _ in XCTFail("A pre-sleep switch ran its script") }
        hardware.onWrite = { [weak output] in output?.setSleeping(true) }
        output.updateSource(.init(rate: 44_100), status: nil)
        await output.verification?.value
        XCTAssertTrue(output.isSleeping)
        XCTAssertNil(output.source)
        XCTAssertNil(output.requested)
        XCTAssertNil(output.verification)

        hardware.defaultOutputID = hardware.dac.id
        output.reloadDevices()
        output.outputFormatChanged()
        output.ratesChanged(for: hardware.dac.id)
        output.updateSource(.init(rate: 44_100), status: nil)
        XCTAssertNil(output.device)
        XCTAssertNil(output.source)
        XCTAssertNil(output.recovery)

        output.setSleeping(false)
        XCTAssertEqual(output.device, hardware.dac)
        XCTAssertEqual(output.actual?.rate, 48_000)
        XCTAssertNil(output.source)
        XCTAssertNil(output.verification)
        XCTAssertEqual(hardware.writes.map(\.0), [hardware.speakers])
    }

    func testWakeWithoutSleepNotificationDropsOldRateBeforeScanningNewDefault() async {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.speakers, hardware.dac]
        let output = makeOutput(hardware)
        output.updateSource(.init(rate: 48_000), status: nil)
        hardware.defaultOutputID = hardware.dac.id
        hardware.formats[hardware.dac.id] = .init(rate: 44_100)

        output.setSleeping(false)
        await output.verification?.value
        XCTAssertEqual(output.device, hardware.dac)
        XCTAssertEqual(output.actual?.rate, 44_100)
        XCTAssertNil(output.source)
        XCTAssertTrue(hardware.writes.isEmpty)
    }

    func testMusicReturnsBeforeSelectedDACWithNewID() async {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.speakers, hardware.dac]
        let output = makeOutput(hardware)
        output.selectedUID = hardware.dac.uid
        output.updateSource(.init(rate: 48_000), status: nil)
        output.setSleeping(true)
        hardware.outputs = [hardware.speakers]
        output.setSleeping(false)
        XCTAssertNil(output.device)
        output.updateSource(.init(rate: 44_100), status: nil)
        XCTAssertEqual(output.status, .waitingForDevice)
        hardware.outputs.append(hardware.reconnected)
        hardware.formats[hardware.reconnected.id] = .init(rate: 48_000)
        await output.recovery?.value
        await output.verification?.value
        XCTAssertEqual(output.selectedUID, hardware.dac.uid)
        XCTAssertEqual(hardware.writes.map(\.0), [hardware.reconnected])
        XCTAssertEqual(output.actual?.rate, 44_100)
    }

    func testNextSongCanFindDeviceAfterWakeRetriesEnd() async {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.speakers]
        let output = makeOutput(hardware)
        output.setSleeping(true)
        hardware.defaultOutputID = nil
        output.setSleeping(false)
        await output.recovery?.value
        XCTAssertNil(output.device)
        XCTAssertNil(output.recovery)

        // The default becomes readable without a route notification.
        hardware.defaultOutputID = hardware.speakers.id
        output.updateSource(.init(rate: 44_100), status: nil)
        await output.recovery?.value
        await output.verification?.value
        XCTAssertEqual(hardware.writes.map(\.0), [hardware.speakers])
        XCTAssertEqual(output.actual?.rate, 44_100)
    }

    func testSleepStopsOutstandingDeviceRetries() async {
        let hardware = SimulatedHardware()
        let output = makeOutput(hardware)
        output.updateSource(.init(rate: 44_100), status: nil)
        let pending = output.recovery
        output.setSleeping(true)
        hardware.outputs = [hardware.speakers]
        await pending?.value
        XCTAssertEqual(pending?.isCancelled, true)
        XCTAssertNil(output.recovery)
        XCTAssertNil(output.device)
        XCTAssertTrue(hardware.writes.isEmpty)
    }

    func testWakeRetriesTransientAccessAndPlaybackUntilFreshRate() async {
        let hardware = SimulatedHardware()
        hardware.rates.append(96_000)
        hardware.outputs = [hardware.speakers]
        let output = makeOutput(hardware)
        output.setSleeping(true)
        hardware.formats[hardware.speakers.id] = .init(rate: 96_000)
        output.setSleeping(false)
        var checks = 0
        var replies = [MusicReply.unavailable, .idle, .playing(nil), .playing(44_100)]
        var waits = [Duration]()
        await Playback.observeAfterWake(
            checkAccess: { checks += 1; return checks == 1 ? .unavailable : .allowed },
            currentTrack: { replies.removeFirst() }, isCurrent: { true },
            wait: { delay in
                XCTAssertNil(output.source)
                XCTAssertTrue(hardware.writes.isEmpty)
                waits.append(delay)
            },
            publish: {
                guard case .format(let format) = $0 else { return XCTFail("Expected playback") }
                output.updateSource(format, status: nil)
            }
        )
        await output.verification?.value
        XCTAssertEqual(checks, 2)
        XCTAssertEqual(waits.reduce(.zero, +), .milliseconds(5_600))
        XCTAssertEqual(hardware.writes.map(\.1.rate), [44_100])
        XCTAssertEqual(output.actual?.rate, 44_100)
    }

    func testWakeDoesNotSwitchForBufferingPlaceholderOrMonitorOnly() async {
        for monitorOnly in [false, true] {
            let hardware = SimulatedHardware()
            hardware.outputs = [hardware.speakers]
            hardware.rates.append(96_000)
            hardware.formats[hardware.speakers.id] = .init(rate: 96_000)
            let output = makeOutput(hardware)
            output.monitorOnly = monitorOnly
            output.setSleeping(false)
            var replies: [MusicReply] = monitorOnly ? [.playing(44_100)] : [.provisional(44_100), .playing(96_000)]
            await Playback.observeAfterWake(
                checkAccess: { .allowed }, currentTrack: { replies.removeFirst() },
                isCurrent: { true }, wait: { _ in },
                publish: {
                    guard case .format(let format) = $0 else { return XCTFail("Expected playback") }
                    output.updateSource(format, status: nil)
                }
            )
            await output.verification?.value
            XCTAssertEqual(output.source?.rate, monitorOnly ? 44_100 : 96_000)
            XCTAssertTrue(hardware.writes.isEmpty)
        }
    }

    func testIdleOrUnavailableWakeStopsAfterBoundedChecks() async {
        for reply in [MusicReply.idle, .unavailable, .playing(nil)] {
            var probes = 0
            var results = [Playback.Observation]()
            await Playback.observeAfterWake(
                checkAccess: { .allowed }, currentTrack: { probes += 1; return reply },
                isCurrent: { true }, wait: { _ in }, publish: { results.append($0) }
            )
            XCTAssertEqual(probes, 5)
            XCTAssertEqual(results, reply == .idle ? [.idle] : [.unavailable])
        }
    }

    func testDisabledOrDeniedAccessStopsWithoutQueryingMusic() async {
        for access in [MusicAccess.notChecked, .denied, .needsConsent] {
            var checks = 0
            var results = [Playback.Observation]()
            await Playback.observeAfterWake(
                checkAccess: { checks += 1; return access },
                currentTrack: { XCTFail("Unexpected Music query"); return .unavailable },
                isCurrent: { true }, wait: { _ in }, publish: { results.append($0) }
            )
            XCTAssertEqual(checks, 1)
            XCTAssertEqual(results, [.unavailable])
        }
    }

    func testCancellationOrMusicQuitDiscardsInFlightWakeReply() async {
        for quit in [true, false] {
            let task = Task { @MainActor in
                var running = true
                await Playback.observeAfterWake(
                    checkAccess: { .allowed },
                    currentTrack: {
                        if quit { running = false } else { withUnsafeCurrentTask { $0?.cancel() } }
                        return .playing(96_000)
                    },
                    isCurrent: { running }, wait: { _ in },
                    publish: { _ in XCTFail("Stale wake result") }
                )
            }
            await task.value
        }
    }
}

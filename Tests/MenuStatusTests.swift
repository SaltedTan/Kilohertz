import Combine
import XCTest
@testable import Switching

@MainActor
final class MenuStatusTests: XCTestCase {
    private func makeOutput(_ hardware: SimulatedHardware, conflict: Bool = false) -> OutputDevices {
        hardware.outputs = [hardware.speakers]
        let suite = "KilohertzTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return OutputDevices(hardware: hardware, defaults: defaults, hasConflict: { conflict }, recoveryDelays: [])
    }

    func testMenuBarIgnoresTrackChecksAndRepeatedOutputReadings() async {
        let hardware = SimulatedHardware()
        let output = makeOutput(hardware)
        let reading = MenuBarReading(output: output)
        var readings = [AudioFormat?]()
        let subscription = reading.$format.sink { readings.append($0) }
        defer { subscription.cancel() }

        output.beginPlayingCheck()
        output.musicAccess = .allowed
        output.updateSource(.init(rate: 48_000), status: nil)
        output.outputFormatChanged()
        output.beginPlayingCheck()
        output.musicAccess = .allowed
        output.updateSource(.init(rate: 44_100), status: nil)
        XCTAssertEqual(output.menuStatus.kind, .switching)
        XCTAssertEqual(readings, [.init(rate: 48_000)])

        await output.verification?.value
        output.outputFormatChanged()
        XCTAssertEqual(readings, [.init(rate: 48_000), .init(rate: 44_100)])
        XCTAssertEqual(output.menuStatus.kind, .matched)
    }

    func testMenuBarTracksVisibleDepthAndUnavailableOutput() {
        let hardware = SimulatedHardware()
        hardware.formats[1] = .init(rate: 48_000, bits: 24)
        let output = makeOutput(hardware)
        let reading = MenuBarReading(output: output)
        var readings = [AudioFormat?]()
        let subscription = reading.$format.sink { readings.append($0) }
        defer { subscription.cancel() }

        hardware.formats[1] = .init(rate: 48_000, bits: 32)
        output.outputFormatChanged()
        output.switchDepth = true
        hardware.formats[1] = .init(rate: 48_000, bits: 24)
        output.outputFormatChanged()
        output.switchDepth = false
        output.setSleeping(true)
        output.setSleeping(false)
        XCTAssertEqual(readings, [
            .init(rate: 48_000), .init(rate: 48_000, bits: 32), .init(rate: 48_000, bits: 24),
            .init(rate: 48_000), nil, .init(rate: 48_000)
        ])
        XCTAssertTrue(hardware.writes.isEmpty)
    }

    func testNoWriteFallbackIsDifferentFromManualOutputChange() {
        let hardware = SimulatedHardware()
        let output = makeOutput(hardware)
        output.updateSource(.init(rate: 96_000), status: nil)
        let reads = hardware.rateReads
        XCTAssertNil(output.requested)
        XCTAssertEqual(output.menuStatus.kind, .fallback)
        XCTAssertTrue(output.menuStatus.title.contains("48 kHz"))
        XCTAssertTrue(output.menuStatus.detail.contains("96 kHz"))

        hardware.formats[1] = .init(rate: 44_100)
        output.outputFormatChanged()
        XCTAssertEqual(output.menuStatus.kind, .warning)
        XCTAssertEqual(output.menuStatus.action, .match)
        XCTAssertEqual(hardware.rateReads, reads)
        XCTAssertTrue(hardware.writes.isEmpty)
    }

    func testShowsPlannedFallbackUntilVerifiedThenHandlesRateUpgrade() async {
        let hardware = SimulatedHardware()
        hardware.formats[1] = .init(rate: 44_100)
        let output = makeOutput(hardware)
        output.updateSource(.init(rate: 96_000), status: nil)
        XCTAssertEqual(output.menuStatus.kind, .switching)
        XCTAssertTrue(output.menuStatus.title.contains("48 kHz"))
        await output.verification?.value
        XCTAssertEqual(output.menuStatus.kind, .fallback)
        hardware.rates.append(96_000)
        output.ratesChanged(for: hardware.speakers.id)
        XCTAssertEqual(output.menuStatus.kind, .switching)
        await output.verification?.value
        XCTAssertEqual(output.menuStatus.kind, .matched)
        XCTAssertEqual(hardware.writes.map(\.1.rate), [48_000, 96_000])
    }

    func testMatchingHardwareNotificationStillWaitsForVerification() async {
        let hardware = SimulatedHardware()
        let output = makeOutput(hardware)
        hardware.onWrite = { [weak output] in
            output?.outputFormatChanged()
            XCTAssertEqual(output?.actual?.rate, 44_100)
            XCTAssertEqual(output?.menuStatus.kind, .switching)
            XCTAssertTrue(output?.menuStatus.title.hasPrefix("Verifying") == true)
        }
        output.updateSource(.init(rate: 44_100), status: nil)
        await output.verification?.value
        XCTAssertEqual(output.menuStatus.kind, .matched)
        XCTAssertEqual(hardware.writes.count, 1)
    }

    func testMonitoringAndConflictExplainIntentionalMismatch() {
        let hardware = SimulatedHardware()
        let output = makeOutput(hardware)
        output.monitorOnly = true
        output.updateSource(.init(rate: 96_000), status: nil)
        XCTAssertEqual(output.menuStatus.kind, .monitoring)
        XCTAssertEqual(output.menuStatus.title, "Monitor Only")
        output.updateSource(.init(rate: 48_000), status: nil)
        XCTAssertEqual(output.menuStatus.kind, .monitoring)

        let blocked = makeOutput(hardware, conflict: true)
        blocked.updateSource(.init(rate: 96_000), status: nil)
        XCTAssertEqual(blocked.menuStatus.kind, .monitoring)
        XCTAssertTrue(blocked.menuStatus.title.contains("switcher"))
        XCTAssertTrue(hardware.writes.isEmpty)
        XCTAssertEqual(hardware.rateReads, 0)
    }

    func testOnlyConfirmedDenialOffersAutomationSettings() {
        let output = makeOutput(SimulatedHardware())
        output.updateSource(nil, status: .rateUnavailable)
        for access in [MusicAccess.notChecked, .allowed, .unavailable, .needsConsent] {
            output.musicAccess = access
            XCTAssertEqual(output.menuStatus.kind, .waiting)
        }
        XCTAssertEqual(output.menuStatus.action, .allowAccess)
        XCTAssertTrue(output.canCheckCurrentTrack)
        XCTAssertTrue(output.statusText?.contains("consent required") == true)
        output.musicAccess = .allowed
        XCTAssertNil(output.menuStatus.action)
        XCTAssertEqual(output.statusText, output.menuStatus.title)
        output.musicAccess = .denied
        XCTAssertEqual(output.menuStatus.kind, .accessDenied)
        XCTAssertEqual(output.menuStatus.action, .automationSettings)
        XCTAssertTrue(output.canCheckCurrentTrack)
        XCTAssertTrue(output.statusText?.contains("denied") == true)
        // Playback reports can still supply a valid format without Automation.
        output.updateSource(.init(rate: 48_000), status: nil)
        XCTAssertEqual(output.menuStatus.kind, .matched)
        XCTAssertFalse(output.canCheckCurrentTrack)
        output.musicAccess = .unavailable
        XCTAssertFalse(output.canCheckCurrentTrack)
        output.musicAccess = .allowed
        XCTAssertTrue(output.canCheckCurrentTrack)
        output.readMusicDirectly = false
        output.updateSource(nil, status: .waitingForReport)
        XCTAssertEqual(output.menuStatus.kind, .waiting)
        XCTAssertTrue(output.menuStatus.detail.contains("Read Current Track from Music"))
        XCTAssertFalse(output.canCheckCurrentTrack)
    }

    func testUnavailableAccessCanRetryWithoutDiscardingAPlaybackReport() {
        let hardware = SimulatedHardware()
        let output = makeOutput(hardware)
        output.musicAccess = .unavailable
        output.updateSource(nil, status: .rateUnavailable)
        XCTAssertEqual(output.menuStatus.title, "Couldn’t check Music access")
        XCTAssertEqual(output.statusText, output.menuStatus.title)
        XCTAssertNil(output.menuStatus.action)
        XCTAssertTrue(output.canCheckCurrentTrack)

        output.updateSource(nil, status: .checkingMusic)
        XCTAssertFalse(output.canCheckCurrentTrack)
        output.updateSource(.init(rate: 48_000), status: nil)
        XCTAssertEqual(output.menuStatus.kind, .matched)
        XCTAssertFalse(output.canCheckCurrentTrack)
        XCTAssertTrue(hardware.writes.isEmpty)
    }

    func testDisconnectedSelectionAndDefaultHaveDifferentGuidance() {
        let hardware = SimulatedHardware()
        let output = makeOutput(hardware)
        output.selectedUID = hardware.dac.uid
        output.updateSource(.init(rate: 48_000), status: nil)
        let disconnected = output.menuStatus
        XCTAssertEqual(disconnected.kind, .disconnected)
        XCTAssertNil(output.actual)
        hardware.outputs = []
        output.selectedUID = nil
        XCTAssertEqual(output.menuStatus.kind, .disconnected)
        XCTAssertNotEqual(output.menuStatus.detail, disconnected.detail)
        XCTAssertEqual(output.menuStatus.action, .soundSettings)
        hardware.outputs = [hardware.speakers]
        output.reloadDevices()
        XCTAssertEqual(output.menuStatus.kind, .matched)
        XCTAssertTrue(hardware.writes.isEmpty)
    }

    func testWaitingAndErrorsNeverClaimAMatchOrFallback() {
        let output = makeOutput(SimulatedHardware())
        for status in [OutputStatus.waitingForPlayback, .waitingForMusic, .checkingMusic, .waitingForFormat] {
            output.updateSource(nil, status: status)
            XCTAssertEqual(output.menuStatus.kind, .waiting)
        }
        for status in [OutputStatus.rejected, .unconfirmed, .unsupported] {
            output.updateSource(nil, status: status)
            XCTAssertEqual(output.menuStatus.kind, .warning)
        }
    }

    func testManualCheckDoesNotInterruptVerificationOrClearReportOnlyReadings() async {
        let hardware = SimulatedHardware()
        let output = makeOutput(hardware)
        var callbacks = 0
        output.onVerified = { _ in callbacks += 1 }
        output.updateSource(nil, status: .checkingMusic)
        XCTAssertFalse(output.canCheckCurrentTrack)
        hardware.onWrite = { [weak output] in
            XCTAssertEqual(output?.canCheckCurrentTrack, false)
        }
        output.updateSource(.init(rate: 44_100), status: nil)
        await output.verification?.value
        XCTAssertEqual(callbacks, 1)
        XCTAssertTrue(output.canCheckCurrentTrack)
        output.readMusicDirectly = false
        output.updateSource(.init(rate: 44_100), status: nil)
        XCTAssertFalse(output.canCheckCurrentTrack)
        XCTAssertEqual(output.source?.rate, 44_100)
        output.readMusicDirectly = true
        output.setSleeping(true)
        XCTAssertFalse(output.canCheckCurrentTrack)
    }

    func testSelectedDeviceIsIndependentOfDefaultAndRetainsNameWhileOffline() async {
        let hardware = SimulatedHardware()
        let output = makeOutput(hardware)
        hardware.outputs.append(hardware.dac)
        output.selectedUID = hardware.dac.uid
        output.updateSource(.init(rate: 44_100), status: nil)
        await output.verification?.value
        XCTAssertEqual(output.menuStatus.kind, .matched)
        XCTAssertEqual(output.deviceLabel, hardware.dac.name)
        XCTAssertEqual(output.selectionLabel, "Selected device")
        XCTAssertEqual(output.otherDefaultName, hardware.speakers.name)
        XCTAssertEqual(output.menuStatus.title, "Selected device matches")
        XCTAssertEqual(hardware.writes.map(\.0), [hardware.dac])

        hardware.defaultOutputID = hardware.dac.id
        output.reloadDevices()
        XCTAssertNil(output.otherDefaultName)
        XCTAssertEqual(output.menuStatus.title, "Sample rates match")
        hardware.defaultOutputID = hardware.speakers.id
        hardware.outputs = [hardware.speakers]
        output.reloadDevices()
        XCTAssertEqual(output.otherDefaultName, hardware.speakers.name)
        XCTAssertTrue(output.deviceLabel.contains(hardware.dac.name))
        XCTAssertNil(output.device)
        XCTAssertEqual(hardware.writes.count, 1)

        output.updateSource(nil, status: .waitingForMusic)
        output.selectedUID = nil
        XCTAssertEqual(output.selectionLabel, "System Default")
        XCTAssertEqual(output.deviceLabel, hardware.speakers.name)
        XCTAssertNil(output.otherDefaultName)
    }

    func testTemporaryOverridesDoNotChangeSavedSwitchingPreference() {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.speakers]
        let suite = "KilohertzTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var conflict = false
        let output = OutputDevices(hardware: hardware, defaults: defaults, hasConflict: { conflict })
        output.switchAutomatically = false
        XCTAssertTrue(defaults.bool(forKey: Preference.monitor))
        output.switchAutomatically = true
        XCTAssertFalse(defaults.bool(forKey: Preference.monitor))

        conflict = true
        output.checkForConflict()
        XCTAssertFalse(output.switchAutomatically)
        output.switchAutomatically = false
        XCTAssertFalse(output.monitorOnly)
        conflict = false
        output.checkForConflict()
        XCTAssertTrue(output.switchAutomatically)

        let locked = OutputDevices(hardware: hardware, defaults: defaults, readOnly: true)
        locked.switchAutomatically = true
        XCTAssertFalse(locked.switchAutomatically)
        XCTAssertFalse(locked.canCheckCurrentTrack)
        XCTAssertFalse(defaults.bool(forKey: Preference.monitor))
    }

    func testRejectedChangeCanMatchLaterWithoutVerifyingOrIgnoringDepth() async {
        let hardware = SimulatedHardware()
        let target = AudioFormat(rate: 44_100, bits: 24)
        hardware.containers = [target]
        hardware.acceptsWrites = false
        let output = makeOutput(hardware)
        output.switchDepth = true
        output.onVerified = { _ in XCTFail("Late notification verified a rejected change") }
        output.updateSource(target, status: nil)
        await output.verification?.value
        XCTAssertEqual(output.status, .rejected)
        XCTAssertEqual(output.menuStatus.action, .audioMIDISetup)
        hardware.formats[1] = .init(rate: target.rate, bits: 32)
        output.outputFormatChanged()
        XCTAssertEqual(output.status, .rejected)
        hardware.formats[1] = target
        output.outputFormatChanged()
        XCTAssertNil(output.status)
        XCTAssertEqual(output.menuStatus.kind, .matched)
        XCTAssertTrue(output.recentSwitches[0].summary.contains("rejected after"))
        XCTAssertEqual(hardware.writes.count, 2)

        hardware.formats[1] = .init(rate: target.rate, bits: 32)
        output.outputFormatChanged()
        XCTAssertEqual(output.menuStatus.kind, .warning)
        XCTAssertEqual(output.menuStatus.action, .audioMIDISetup)
    }

    func testLateFallbackAfterUnconfirmedWriteKeepsOriginalRecord() async {
        let hardware = SimulatedHardware()
        hardware.formats[1] = .init(rate: 44_100)
        hardware.onWrite = { [weak hardware] in hardware?.formats[1] = .init(rate: 44_100) }
        let output = makeOutput(hardware)
        output.onVerified = { _ in XCTFail("Device scan verified an expired request") }
        output.updateSource(.init(rate: 96_000), status: nil)
        await output.verification?.value
        XCTAssertEqual(output.status, .unconfirmed)
        hardware.formats[1] = .init(rate: 48_000)
        output.reloadDevices()
        XCTAssertNil(output.status)
        XCTAssertEqual(output.menuStatus.kind, .fallback)
        XCTAssertTrue(output.recentSwitches[0].summary.contains("unconfirmed after"))
        XCTAssertEqual(hardware.writes.count, 2)
    }

    func testScriptFailureBelongsOnlyToItsSwitch() async throws {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.speakers]
        let suite = "KilohertzTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let missing = "/nonexistent/\(UUID())"
        defaults.set(missing, forKey: Preference.script)
        let output = OutputDevices(hardware: hardware, defaults: defaults)
        for advance in [true, false] {
            let target = AudioFormat(rate: advance ? 44_100 : 48_000)
            output.updateSource(target, status: nil)
            await output.verification?.value
            let script = try XCTUnwrap(output.runUserScript(target))
            if advance { output.updateSource(nil, status: .waitingForPlayback) }
            await script.value
            XCTAssertEqual(output.failedScript, advance ? nil : missing)
            XCTAssertEqual(output.menuStatus.kind, advance ? .waiting : .matched)
            let report = output.diagnostics(version: "test", build: "1")
            XCTAssertTrue(report.contains("script failed"))
            XCTAssertFalse(report.contains(missing))
        }
        output.updateSource(nil, status: .waitingForPlayback)
        XCTAssertNil(output.failedScript)
    }

    func testRetryMusicAccessStaysEnabledWithFallbackReportOrCheckingStatus() async {
        let hardware = SimulatedHardware()
        let output = makeOutput(hardware)
        output.musicAccess = .denied

        // Enabled while waiting on fallback reports after denial.
        output.updateSource(nil, status: .checkingMusic)
        XCTAssertFalse(output.canCheckCurrentTrack)
        XCTAssertTrue(output.canRetryMusicAccess)

        // Still enabled once a fallback playback report populates source.
        output.updateSource(.init(rate: 48_000), status: nil)
        XCTAssertFalse(output.canCheckCurrentTrack)
        XCTAssertTrue(output.canRetryMusicAccess)

        // Disabled while a retry is already in flight.
        output.setRetryingMusicAccess(true)
        XCTAssertFalse(output.canRetryMusicAccess)
        output.setRetryingMusicAccess(false)
        XCTAssertTrue(output.canRetryMusicAccess)

        // Disabled during hardware switch verification.
        hardware.onWrite = { [weak output] in
            XCTAssertEqual(output?.canRetryMusicAccess, false)
        }
        output.updateSource(.init(rate: 44_100), status: nil)
        await output.verification?.value
        XCTAssertTrue(output.canRetryMusicAccess)

        // Disabled when direct reading is off, sleeping, or locked read-only.
        output.readMusicDirectly = false
        XCTAssertFalse(output.canRetryMusicAccess)
        output.readMusicDirectly = true
        output.setSleeping(true)
        XCTAssertFalse(output.canRetryMusicAccess)
        output.setSleeping(false)
        XCTAssertTrue(output.canRetryMusicAccess)

        let suite = "KilohertzTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let locked = OutputDevices(hardware: hardware, defaults: defaults, readOnly: true)
        XCTAssertFalse(locked.canRetryMusicAccess)
    }
}

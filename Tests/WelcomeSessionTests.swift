import XCTest
@testable import Switching

@MainActor
final class WelcomeSessionTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let suite = "KilohertzTests.\(UUID())"
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return UserDefaults(suiteName: suite)!
    }

    func testOnlyFirstNormalLaunchShowsWelcomeAndPreservesPreferences() {
        let defaults = makeDefaults()
        defaults.set(true, forKey: Preference.monitor)
        defaults.set(false, forKey: Preference.automation)
        defaults.set("usb", forKey: Preference.device)

        XCTAssertFalse(WelcomeSession(defaults: defaults, readOnly: true).isFirstLaunch)
        XCTAssertNil(defaults.object(forKey: Preference.welcome))
        XCTAssertTrue(WelcomeSession(defaults: defaults, readOnly: false).isFirstLaunch)
        XCTAssertFalse(WelcomeSession(defaults: defaults, readOnly: false).isFirstLaunch)
        XCTAssertTrue(defaults.bool(forKey: Preference.monitor))
        XCTAssertFalse(defaults.bool(forKey: Preference.automation))
        XCTAssertEqual(defaults.string(forKey: Preference.device), "usb")
    }

    func testCloseSkipsImmediatePromptAndReopeningIsInformational() {
        let defaults = makeDefaults()
        let welcome = WelcomeSession(defaults: defaults, readOnly: false)
        let output = OutputDevices(hardware: SimulatedHardware(), defaults: defaults, recoveryDelays: [])
        output.musicAccess = .needsConsent

        XCTAssertFalse(welcome.mayPrompt(onWake: false, userInitiated: false))
        XCTAssertTrue(welcome.mayPrompt(onWake: false, userInitiated: true))
        XCTAssertFalse(welcome.mayPrompt(onWake: true, userInitiated: false))
        XCTAssertFalse(welcome.finish(continued: false, output: output))
        XCTAssertTrue(welcome.mayPrompt(onWake: false, userInitiated: false))
        XCTAssertFalse(welcome.mayPrompt(onWake: true, userInitiated: false))
        XCTAssertFalse(welcome.finish(continued: true, output: output))
    }

    func testContinueCanRetryOnceBeforeOrAfterSilentCheck() {
        for access in [MusicAccess.notChecked, .needsConsent, .allowed, .denied, .unavailable] {
            let defaults = makeDefaults()
            let welcome = WelcomeSession(defaults: defaults, readOnly: false)
            let output = OutputDevices(hardware: SimulatedHardware(), defaults: defaults, recoveryDelays: [])
            output.musicAccess = access
            XCTAssertEqual(welcome.finish(continued: true, output: output),
                           access == .notChecked || access == .needsConsent, access.rawValue)
            XCTAssertFalse(welcome.finish(continued: true, output: output))
        }
    }

    func testContinueRespectsDisabledReadingAndSleep() {
        for sleeping in [false, true] {
            let defaults = makeDefaults()
            let welcome = WelcomeSession(defaults: defaults, readOnly: false)
            let output = OutputDevices(hardware: SimulatedHardware(), defaults: defaults, recoveryDelays: [])
            if sleeping { output.setSleeping(true) } else { output.readMusicDirectly = false }
            XCTAssertFalse(welcome.finish(continued: true, output: output))
        }
    }

    func testContinuePreservesFreshReport() {
        let defaults = makeDefaults()
        let welcome = WelcomeSession(defaults: defaults, readOnly: false)
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.speakers]
        let output = OutputDevices(hardware: hardware, defaults: defaults)
        output.musicAccess = .needsConsent
        output.updateSource(.init(rate: 48_000), status: nil)

        XCTAssertFalse(welcome.finish(continued: true, output: output))
        XCTAssertTrue(hardware.writes.isEmpty)
    }

    func testContinueDoesNotInterruptVerificationWaitingForNextReading() async throws {
        let defaults = makeDefaults()
        let welcome = WelcomeSession(defaults: defaults, readOnly: false)
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.speakers]
        let output = OutputDevices(hardware: hardware, defaults: defaults)
        output.musicAccess = .needsConsent
        let write = AsyncStream<Void>.makeStream()
        hardware.onWrite = { write.continuation.finish() }
        output.updateSource(.init(rate: 44_100), status: nil)
        let verification = try XCTUnwrap(output.verification)
        Task {
            await verification.value
            write.continuation.finish()
        }
        for await _ in write.stream {}
        output.beginPlayingCheck()
        XCTAssertNil(output.source)
        XCTAssertNotNil(output.verification)
        XCTAssertFalse(welcome.finish(continued: true, output: output))
        output.updateSource(.init(rate: 44_100), status: nil)
        await verification.value
        XCTAssertEqual(hardware.writes.map(\.1.rate), [44_100])
    }
}

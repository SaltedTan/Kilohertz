import AppKit
import XCTest
@testable import Switching

@MainActor
final class DiagnosticsTests: XCTestCase {
    private func preferences() -> UserDefaults {
        let suite = "KilohertzTests.\(UUID())"
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return UserDefaults(suiteName: suite)!
    }

    func testCopiesOnlyShareableFieldsToAnIsolatedPasteboard() {
        let hardware = SimulatedHardware()
        let device = OutputDevice(id: 2, uid: "private-serial", name: "Ana’s Office DAC")
        hardware.outputs = [hardware.speakers, device]
        hardware.deviceDetails = OutputDetails(model: "DAC 2+", connection: "USB")
        hardware.rates = [96_000, 0, 44_100, 48_000, 48_000]
        hardware.formats[2] = AudioFormat(rate: 48_000, bits: 24)
        let defaults = preferences()
        defaults.set(device.uid, forKey: Preference.device)
        defaults.set("/Users/ana/private-script", forKey: Preference.script)
        defaults.set(true, forKey: Preference.monitor)
        let output = OutputDevices(hardware: hardware, defaults: defaults)
        output.musicAccess = .denied
        output.updateSource(.init(rate: 96_000), status: nil, detectionMS: 235)
        let report = output.diagnostics(version: "0.3.0", build: "12")

        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        XCTAssertTrue(Diagnostics.copy(report, to: board))
        XCTAssertEqual(board.string(forType: .string), report)
        for field in ["Kilohertz 0.3.0 (12) · macOS", "Selected device (connected)", "Model: DAC 2+",
                      "Connection: USB", "Supported rates (Hz): 44100, 48000, 96000", "Music: 96000 Hz",
                      "Output: 48000 Hz (24-bit)", "Requested: none", "Status: Sample rates differ",
                      "Music detection: 235 ms", "Monitor Only: on", "Music Automation (last check): denied",
                      "Post-switch script: configured", "None this session"] {
            XCTAssertTrue(report.contains(field), "Missing \(field)")
        }
        for secret in [device.uid, device.name, "Ana", "/Users", "private-script"] {
            XCTAssertFalse(report.contains(secret))
        }
        XCTAssertTrue(hardware.writes.isEmpty)
        XCTAssertNil(output.verification)
    }

    func testUnsafeModelDoesNotLeakIntoReport() {
        for model in ["", "USB DAC\nmore text", "Sam’s AirPods", "S/N 1234", "DAC Serial ABC",
                      "/Users/sam", "abc:ab:cd:ef", "987654321", "DAC ZYZ123AXVB", "AB-01-23-45-67-89",
                      "deadbeef-abcd-abcd-abcd-abcdefabcdef"] {
            XCTAssertNil(OutputDetails(model: model, connection: "USB").model, model)
        }
    }

    func testDisconnectedDeviceDoesNotReportDefaultOrRequestAccess() async {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.speakers]
        let defaults = preferences()
        defaults.set("missing-uid", forKey: Preference.device)
        let output = OutputDevices(hardware: hardware, defaults: defaults, readOnly: true, recoveryDelays: [])
        await output.recovery?.value
        let report = output.diagnostics(version: "test", build: "1")
        XCTAssertTrue(report.contains("Selected device (disconnected)"))
        XCTAssertTrue(report.contains("Supported rates (Hz): unavailable"))
        XCTAssertTrue(report.contains("Music: unavailable\nOutput: unavailable"))
        XCTAssertTrue(report.contains("Read Current Track from Music: off"))
        XCTAssertTrue(report.contains("Music Automation (last check): not checked"))
        XCTAssertFalse(report.contains("missing-uid"))
        XCTAssertEqual(hardware.rateReads, 0)
        XCTAssertTrue(hardware.writes.isEmpty)
    }

    func testFallbackRequestIsDistinctFromSourceAndClearsOnPause() async {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.speakers]
        hardware.formats[1] = .init(rate: 44_100)
        let output = OutputDevices(hardware: hardware, defaults: preferences())
        output.musicAccess = .allowed
        output.updateSource(.init(rate: 96_000), status: nil, detectionMS: 43)
        await output.verification?.value
        let report = output.diagnostics(version: "test", build: "1")
        XCTAssertTrue(report.contains("System Default (connected)"))
        XCTAssertTrue(report.contains("Music: 96000 Hz\nOutput: 48000 Hz\nRequested: 48000 Hz"))
        XCTAssertTrue(report.contains("Music 96000 Hz (detected in 43 ms) | output 44100 Hz → 48000 Hz"))
        XCTAssertTrue(report.contains("accepted | readback 48000 Hz | verified after "))

        output.updateSource(nil, status: .waitingForPlayback)
        let paused = output.diagnostics(version: "test", build: "1")
        XCTAssertTrue(paused.contains("Requested: none\nStatus: Waiting for playback"))
        XCTAssertTrue(paused.contains("verified after "))
        XCTAssertEqual(hardware.writes.count, 1)
    }

    func testRejectedSwitchShowsBothRequestsAndLastObservedFormat() async {
        let hardware = SimulatedHardware()
        hardware.outputs = [hardware.speakers]
        hardware.acceptsWrites = false
        let output = OutputDevices(hardware: hardware, defaults: preferences())
        output.updateSource(.init(rate: 44_100), status: nil)
        await output.verification?.value
        let report = output.diagnostics(version: "test", build: "1")
        XCTAssertTrue(report.contains("Output: 48000 Hz\nRequested: 44100 Hz"))
        XCTAssertTrue(report.contains("Status: Output refused the requested format"))
        XCTAssertTrue(report.contains("refused, retry refused | readback 48000 Hz | rejected after "))
        XCTAssertEqual(hardware.writes.count, 2)
    }
}

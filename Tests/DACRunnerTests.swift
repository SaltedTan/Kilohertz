import CoreAudio
import XCTest
@testable import PlaybackTest

@MainActor
final class DACRunnerTests: XCTestCase {
    private let speakers = OutputRoute(id: 1, uid: "internal", transport: kAudioDeviceTransportTypeBuiltIn)
    private let dac = OutputRoute(id: 2, uid: "external", transport: kAudioDeviceTransportTypeUSB)
    private let supported = [AudioValueRange(mMinimum: 44_100, mMaximum: 44_100),
                             AudioValueRange(mMinimum: 48_000, mMaximum: 48_000)]

    func testWiredDACRequiresExplicitOptInAndMatchingSelection() throws {
        for mode in ["live", "skip", "stress", "preflight", "wake"] {
            XCTAssertEqual(try OutputTarget(mode: mode, option: nil), .speakers)
            XCTAssertEqual(try OutputTarget(mode: mode, option: "dac"), .dac)
            XCTAssertThrowsError(try OutputTarget(mode: mode, option: "reconnect"))
            XCTAssertThrowsError(try OutputTarget(mode: mode, option: "typo"))
        }
        try speakers.check(.speakers, selection: nil)
        XCTAssertThrowsError(try speakers.check(.speakers, selection: speakers.uid))
        XCTAssertThrowsError(try dac.check(.speakers, selection: nil))
        XCTAssertThrowsError(try speakers.check(.dac, selection: nil))
        XCTAssertThrowsError(try dac.check(.dac, selection: "other"))
        for transport in [kAudioDeviceTransportTypeUSB, kAudioDeviceTransportTypeThunderbolt,
                          kAudioDeviceTransportTypeFireWire] {
            let output = OutputRoute(id: 2, uid: dac.uid, transport: transport)
            try output.check(.dac, selection: nil)
            try output.check(.dac, selection: dac.uid)
        }
        for transport in [kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate,
                          kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeAirPlay] {
            let output = OutputRoute(id: 2, uid: "other", transport: transport)
            XCTAssertThrowsError(try output.check(.dac, selection: nil))
        }
    }

    func testTimedRunsRejectRouteOrSelectionChangesEvenWithReusedIDs() throws {
        try dac.verify(current: dac, selection: nil, originalSelection: nil)
        XCTAssertThrowsError(try dac.verify(current: dac, selection: nil, originalSelection: dac.uid))
        for replacement in [speakers, OutputRoute(id: 2, uid: "replacement", transport: dac.transport),
                            OutputRoute(id: 3, uid: dac.uid, transport: dac.transport)] {
            XCTAssertThrowsError(try dac.verify(current: replacement, selection: nil, originalSelection: nil))
        }
    }

    func testUnsupportedRatesNeedExplicitSupportedFallbacks() throws {
        let rates = [44_100, 96_000]
        let exact = Fixture(playlist: "test", rates: rates)
        XCTAssertThrowsError(try OutputTarget.dac.checkRates(exact, supported: supported))
        XCTAssertThrowsError(try OutputTarget.dac.checkRates(exact, supported: []))
        let continuous = [AudioValueRange(mMinimum: 44_100, mMaximum: 96_000)]
        try OutputTarget.dac.checkRates(exact, supported: continuous)
        let fallback = Fixture(playlist: "test", rates: rates, outputRates: [44_100, 48_000])
        try OutputTarget.dac.checkRates(fallback, supported: supported)
        XCTAssertThrowsError(try OutputTarget.speakers.checkRates(fallback, supported: supported))
        XCTAssertThrowsError(try OutputTarget.dac.checkRates(fallback, supported: continuous))
        for invalid in [[44_100], [44_100, 0], [44_100, 88_200], [48_000, 48_000]] {
            let fixture = Fixture(playlist: "test", rates: rates, outputRates: invalid)
            XCTAssertThrowsError(try OutputTarget.dac.checkRates(fixture, supported: supported))
        }
    }

    func testFallbackInPreflightTransitionsAndStressRestoresOriginalRate() throws {
        for mode in ["preflight", "live", "skip", "stress"] {
            let player = SimulatedPlayer()
            player.outputRates = [44_100, 48_000, 48_000]
            let fixture = Fixture(playlist: "test", rates: player.rates, outputRates: player.outputRates)
            var log = [String]()
            try Session(fixture: fixture, io: player, log: { log.append($0) }).run(mode, count: 4)
            if mode == "preflight" { XCTAssertEqual(player.commands, ["state", "can-restore", "fixture"]) }
            if mode == "live" || mode == "skip" {
                XCTAssertTrue(log.contains { $0.contains("Music 96000 Hz  output 44100 → 48000 Hz") })
                XCTAssertTrue(log.contains { $0.contains("48000 Hz unchanged") })
            }
            XCTAssertEqual(player.output, 44_100)
            XCTAssertEqual(player.volume, 57)
            XCTAssertFalse(player.playing)
        }
    }

    func testFixedRateDACDoesNotInventSwitchTimings() throws {
        let player = SimulatedPlayer()
        player.outputRates = [44_100, 44_100, 44_100]
        let fixture = Fixture(playlist: "test", rates: player.rates, outputRates: player.outputRates)
        var log = [String]()
        try Session(fixture: fixture, io: player, log: { log.append($0) }).run("live", count: 2)
        XCTAssertTrue(log.contains { $0.contains("No switch timings") })
        XCTAssertFalse(log.contains { $0.contains("median") })
    }

    func testOnlyScoredFallbacksCountWhenTheRateStaysPut() throws {
        let player = SimulatedPlayer()
        let data = Data(#"{"playlist":"test","rates":[44100,44100,96000],"outputRates":[44100,44100,44100]}"#.utf8)
        let fixture = try JSONDecoder().decode(Fixture.self, from: data)
        try OutputTarget.dac.checkRates(fixture, supported: supported)
        player.rates = fixture.rates
        player.outputRates = fixture.outputRates
        let session = Session(fixture: fixture, io: player, log: { _ in })
        XCTAssertThrowsError(try session.run("skip", count: 1)) {
            XCTAssertEqual(String(describing: $0), "No rate changes were exercised.")
        }
        try session.run("skip", count: 2)
    }

    func testFallbackMustMatchBothMusicAndOutput() {
        for wrongSource in [false, true] {
            let player = SimulatedPlayer()
            let fixture = Fixture(playlist: "test", rates: player.rates, outputRates: [44_100, 48_000, 48_000])
            if wrongSource { player.rates[1] = 48_000 }
            XCTAssertThrowsError(try Session(fixture: fixture, io: player, log: { _ in }).run("skip", count: 1))
            XCTAssertEqual(player.output, 44_100)
            XCTAssertEqual(player.volume, 57)
            XCTAssertFalse(player.playing)
        }
    }

    func testDisconnectStillPausesAndRestoresVolumeWithoutPlayingOnReplacement() {
        let player = SimulatedPlayer()
        player.disconnectOnSeek = true
        let fixture = Fixture(playlist: "test", rates: player.rates)
        XCTAssertThrowsError(try Session(fixture: fixture, io: player, log: { _ in }).run("live", count: 1))
        XCTAssertEqual(player.commands.last, "finish")
        XCTAssertFalse(player.commands.contains("restore") || player.commands.contains("recover"))
        XCTAssertFalse(player.playing)
        XCTAssertEqual(player.volume, 57)
    }

    func testReconnectRequiresPinnedDACAndAllowsNewObjectID() throws {
        let mode = try OutputTarget(mode: "reconnect", option: nil)
        try speakers.check(mode, selection: dac.uid)
        XCTAssertThrowsError(try speakers.check(mode, selection: nil))
        XCTAssertThrowsError(try dac.check(mode, selection: dac.uid))
        let returned = OutputRoute(id: 77, uid: dac.uid, transport: dac.transport)
        XCTAssertEqual(try DACReading.connected(returned, selectedUID: dac.uid, rate: nil), .starting)
        XCTAssertEqual(try DACReading.connected(returned, selectedUID: dac.uid, rate: 96_000), .ready(96_000))
        XCTAssertThrowsError(try DACReading.connected(dac, selectedUID: "different", rate: 96_000))
        XCTAssertThrowsError(try DACReading.connected(speakers, selectedUID: speakers.uid, rate: 96_000))
    }

    func testGuidedReconnectWaitsForAStableRateWithoutControllingMusic() throws {
        let player = SimulatedPlayer()
        player.playing = true
        var readings: [DACReading] = [.ready(44_100), .ready(44_100), .disconnected,
                                     .disconnected, .starting, .ready(96_000), .ready(44_100)]
        var log = [String]()
        try checkReconnection(io: player, readDAC: {
            if readings.count == 5 { player.track = 1 }
            return readings.isEmpty ? .ready(96_000) : readings.removeFirst()
        }, log: { log.append($0) })
        XCTAssertTrue(log.last?.contains("PASS DAC 44100 → 96000 Hz") == true)
        XCTAssertGreaterThanOrEqual(player.now, 2.2)
        XCTAssertEqual(Set(player.commands), ["state"])
    }

    func testGuidedReconnectRejectsWrongOutputEarlyReturnAndTimeout() {
        for fault in ["speakers", "early", "missing", "stuck", "track"] {
            let player = SimulatedPlayer()
            player.playing = true
            var reads = 0
            XCTAssertThrowsError(try checkReconnection(io: player, readDAC: {
                reads += 1
                if reads <= 2 { return .ready(44_100) }
                if fault == "speakers" { player.trace.sample(48_000, at: player.now) }
                player.track = fault == "track" && reads >= 5 ? 2 : 1
                if reads == 3 || (reads == 4 && fault != "early") || fault == "missing" { return .disconnected }
                return fault == "stuck" ? .ready(44_100) : .ready(96_000)
            }, log: { _ in }))
            XCTAssertEqual(Set(player.commands), ["state"])
        }
    }
}

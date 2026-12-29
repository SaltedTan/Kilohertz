import AppKit
import CoreAudio
import XCTest
@testable import PlaybackTest

private struct SimulatedSwitcher: PlaybackApplication, Equatable {
    var id = 1
    var isFinishedLaunching = true
    var isTerminated = false
}

@MainActor
private final class SimulatedWake: WakeIO {
    let workspace = NotificationCenter()
    let events = NotificationCenter()
    var now = 0.0
    var monitorOnly = false
    var musicOpen = true
    var state = "playing"
    var stalled = false
    var track = "private-track"
    var musicRate = 96_000
    var output: Int? = 96_000
    var supported = true
    var queries = 0
    var queryDelay = 0
    var log = [String]()
    var prompts = [Double]()
    var tick = 0
    var postSleep = true
    var postWake = true
    var step: ((SimulatedWake) throws -> Void)?
    var invalid = false
    var original = SimulatedSwitcher()
    var listed = [SimulatedSwitcher()]

    func rate() -> Int? { output }
    func supports(_ rate: Int) -> Bool { supported }

    func validate() throws {
        _ = try PlaybackOutput.selectSwitcher(listed, expected: original)
        if invalid { throw Failure("Setup changed.") }
    }

    func player(pump: () throws -> Void) throws -> Player? {
        queries += 1
        XCTAssertTrue(musicOpen)
        if queries > 1 {
            for _ in 0..<queryDelay { try pump() }
        }
        let position = state == "playing" && !stalled ? now : 5.0
        return try Player("\(state)\t\(track)\t\(musicRate)\t\(position)\tfalse\t42\tprivate-playlist")
    }

    func pump() throws {
        tick += 1
        now = Double(tick) / 20
        if tick == 10 && postSleep { workspace.post(name: NSWorkspace.willSleepNotification, object: nil) }
        if tick == 20 && postWake { workspace.post(name: NSWorkspace.didWakeNotification, object: nil) }
        try step?(self)
    }

    func notifyPlaying() {
        events.post(name: .init("com.apple.Music.playerInfo"), object: nil, userInfo: ["Player State": "Playing"])
    }

    func run() throws {
        try checkWake(io: self, workspace: workspace, playerEvents: events) { message in
            self.log.append(message)
            if message.contains("Press Play") { self.prompts.append(self.now) }
        }
    }
}

@MainActor
final class WakeRunnerTests: XCTestCase {
    func testEmptyAppListRecoversDuringWakeAndAtFinalManualCheck() throws {
        let io = SimulatedWake()
        io.monitorOnly = true
        io.output = 44_100
        io.step = { sim in
            if sim.now == 1 { sim.state = "paused" }
            if sim.now == 15 {
                sim.state = "playing"
                sim.notifyPlaying()
            }
            // The speaker run lost the app for one lookup. The same process
            // was listed again about 104 ms later. Include the final check.
            if sim.now == 1.15 || sim.now == 27 { sim.listed = [] }
            if sim.now == 1.3 || sim.now == 27.15 { sim.listed = [sim.original] }
            // A change after the measurement window is outside the check.
            if sim.now == 27.05 { sim.output = 48_000 }
        }
        try io.run()
        XCTAssertEqual(io.prompts, [13])
        XCTAssertEqual(io.now, 27.15, accuracy: 0.01)
        XCTAssertTrue(io.log.last?.contains("PASS Monitor Only") == true)
    }

    func testMissingAppMustBeConfirmedAndOnlyRetriedAfterWake() {
        XCTAssertThrowsError(try PlaybackOutput.selectSwitcher([SimulatedSwitcher](), expected: nil)) {
            XCTAssertTrue($0 is Failure)
        }
        for afterWake in [false, true] {
            let io = SimulatedWake()
            if !afterWake { io.listed = [] }
            io.step = { sim in if sim.now == 1 { sim.listed = [] } }
            XCTAssertThrowsError(try io.run()) { XCTAssertTrue($0 is SwitcherNotListed) }
            XCTAssertEqual(io.now, afterWake ? 1.4 : 0, accuracy: 0.01)
            XCTAssertEqual(io.queries, afterWake ? 1 : 0)
        }
    }

    func testAppRetryNeverAcceptsChangedSetupOrDropsOutputSamples() {
        for fault in ["quit", "launching", "restart", "duplicate", "settings", "output"] {
            let io = SimulatedWake()
            io.monitorOnly = true
            io.step = { sim in
                if sim.now == 1.15 { sim.listed = [] }
                if sim.now == 1.2 {
                    switch fault {
                    case "quit": sim.original.isTerminated = true
                    case "launching": sim.original.isFinishedLaunching = false
                    case "restart": sim.listed = [SimulatedSwitcher(id: 2)]
                    case "duplicate": sim.listed = [sim.original, SimulatedSwitcher(id: 2)]
                    case "settings": sim.listed = [sim.original]; sim.invalid = true
                    default: sim.output = 44_100
                    }
                }
                if sim.now == 1.25 { sim.output = 96_000; sim.listed = [sim.original] }
            }
            XCTAssertThrowsError(try io.run(), fault) { XCTAssertTrue($0 is Failure, fault) }
            XCTAssertEqual(io.now, 1.2, accuracy: 0.01, fault)
        }
    }

    func testPlayingRecoversAfterDelayedDeviceAndMusic() throws {
        let io = SimulatedWake()
        io.step = { sim in
            switch sim.tick {
            case 20: sim.output = nil; sim.state = "paused"
            case 40: sim.output = 48_000
            case 60: sim.state = "playing"
            case 90: sim.output = 96_000
            default: break
            }
        }
        try io.run()
        XCTAssertTrue(io.log.last?.contains("PASS playing") == true)
        XCTAssertTrue(io.log.last?.contains("automatic resume") == true)
        XCTAssertTrue(io.prompts.isEmpty)
        XCTAssertTrue(io.log.contains { $0.contains("48000 Hz") })
        XCTAssertFalse(io.log.joined().contains("private-"))
        XCTAssertGreaterThanOrEqual(io.now, 13)
    }

    func testAlreadyMatchedOutputDoesNotClaimASwitch() throws {
        let io = SimulatedWake()
        try io.run()
        XCTAssertTrue(io.log.last?.contains("no observed rate changes") == true)
    }

    func testClosedMusicIsNeverQueried() throws {
        let io = SimulatedWake()
        io.musicOpen = false
        try io.run()
        XCTAssertEqual(io.queries, 0)
        XCTAssertTrue(io.prompts.isEmpty)
        XCTAssertTrue(io.log.last?.contains("PASS closed") == true)
    }

    func testClosedMusicRejectsPlayingEventWithoutAutomation() {
        let io = SimulatedWake()
        io.musicOpen = false
        io.step = { sim in if sim.tick == 27 { sim.notifyPlaying() } }
        XCTAssertThrowsError(try io.run())
        XCTAssertEqual(io.queries, 0)
    }

    func testPausedAndMonitorOnlyLeaveDifferentOutputAlone() throws {
        for monitor in [false, true] {
            let io = SimulatedWake()
            io.monitorOnly = monitor
            io.state = monitor ? "playing" : "paused"
            io.output = 44_100
            try io.run()
            XCTAssertTrue(io.prompts.isEmpty)
            XCTAssertTrue(io.log.last?.contains(monitor ? "PASS Monitor Only" : "PASS paused") == true)
        }
    }

    func testManualResumeChecksTheSameSongWithSwitchingAndMonitorOnly() throws {
        // The MacBook Pro paused a 96 kHz song during sleep in both modes.
        // The speakers were at 44.1 kHz when the listener pressed Play.
        for monitor in [false, true] {
            let io = SimulatedWake()
            io.monitorOnly = monitor
            io.output = 44_100
            io.step = { sim in
                if sim.tick == 20 { sim.state = "paused" }
                if sim.now == 43 {
                    sim.state = "playing"
                    if !monitor { sim.notifyPlaying() }
                }
                if !monitor && sim.now == 44 { sim.output = 96_000 }
            }
            try io.run()
            XCTAssertEqual(io.prompts, [13])
            XCTAssertEqual(io.now, 55, accuracy: monitor ? 0.6 : 0.05)
            let result = try XCTUnwrap(io.log.last)
            XCTAssertTrue(result.hasPrefix(monitor ? "PASS Monitor Only" : "PASS playing"))
            XCTAssertTrue(result.contains("manual resume"))
            XCTAssertTrue(result.contains(monitor ? "44100 Hz" : "96000 Hz"))
            XCTAssertTrue(result.contains(monitor ? "no observed rate changes" : "one observed rate change"))
            XCTAssertFalse(io.log.joined().contains("private-"))
        }
    }

    func testManualResumeUsesFirstPlayingEventEvenDuringASlowQuery() {
        let io = SimulatedWake()
        io.queryDelay = 40
        io.output = 44_100
        io.step = { sim in
            if sim.tick == 20 { sim.state = "paused" }
            if sim.now == 14 {
                sim.state = "playing"
                sim.notifyPlaying()
            }
            if sim.now == 16 { sim.notifyPlaying() }
            // The rate settles too late for the window that started at 14 s.
            if sim.now == 25.5 { sim.output = 96_000 }
        }
        XCTAssertThrowsError(try io.run()) { error in
            XCTAssertTrue(String(describing: error).contains("Expected a stable 96000 Hz output"))
        }
        XCTAssertEqual(io.prompts, [13])
        XCTAssertEqual(io.now, 26, accuracy: 0.05)
    }

    func testManualResumeWaitIsBoundedAndIgnoresOldPlayingNotifications() {
        let io = SimulatedWake()
        io.queryDelay = 40
        io.step = { sim in
            if sim.tick == 5 { sim.notifyPlaying() }
            if sim.tick == 20 { sim.state = "paused" }
        }
        XCTAssertThrowsError(try io.run()) { error in
            XCTAssertTrue(error is InconclusiveWake)
            XCTAssertTrue(String(describing: error).contains("60 seconds"))
        }
        XCTAssertEqual(io.prompts, [13])
        XCTAssertEqual(io.now, 73, accuracy: 0.05)
    }

    func testManualResumeKeepsCheckingTheSetupTrackAndOutput() {
        for fault in ["settings", "track", "monitor", "sleep", "newSong", "source", "output", "stalled", "pausedAgain"] {
            let io = SimulatedWake()
            io.monitorOnly = fault == "monitor"
            io.output = 44_100
            io.step = { sim in
                if sim.tick == 20 { sim.state = "paused" }
                if sim.now == 15 {
                    switch fault {
                    case "settings": sim.invalid = true
                    case "track": sim.track = "other"
                    case "monitor": sim.output = 96_000
                    case "sleep": sim.workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
                    default: break
                    }
                }
                if sim.now == 15.05 { sim.output = 44_100 }
                if sim.now == 17 {
                    sim.state = "playing"
                    sim.stalled = fault == "stalled"
                    if fault == "newSong" { sim.track = "other" }
                    if fault == "source" { sim.musicRate = 48_000 }
                    if fault != "output" && !sim.monitorOnly { sim.output = 96_000 }
                }
                if sim.now == 21 && fault == "pausedAgain" { sim.state = "paused" }
            }
            XCTAssertThrowsError(try io.run(), fault) { error in
                if fault == "stalled" || fault == "pausedAgain" { XCTAssertTrue(error is InconclusiveWake) }
                else { XCTAssertTrue(error is Failure, fault) }
            }
            XCTAssertEqual(io.prompts, [13], fault)
            XCTAssertFalse(io.log.contains { $0.hasPrefix("PASS") })
        }
    }

    func testTransientSwitchFailsEvenIfRateReturns() {
        for scenario in ["paused", "closed", "monitor"] {
            let io = SimulatedWake()
            io.musicOpen = scenario != "closed"
            io.monitorOnly = scenario == "monitor"
            io.state = io.monitorOnly ? "playing" : "paused"
            io.step = { sim in sim.output = sim.tick == 105 ? 48_000 : 96_000 }
            XCTAssertThrowsError(try io.run()) { error in
                XCTAssertTrue(String(describing: error).contains("Output changed"))
            }
            XCTAssertFalse(io.log.contains { $0.hasPrefix("PASS") })
        }
    }

    func testOutputIsStillSampledWhileWaitingForMusic() {
        let io = SimulatedWake()
        io.state = "paused"
        io.queryDelay = 12
        io.step = { sim in sim.output = sim.tick == 27 ? 44_100 : 96_000 }
        XCTAssertThrowsError(try io.run()) { error in
            XCTAssertTrue(String(describing: error).contains("Output changed"))
        }
        XCTAssertEqual(io.queries, 2)
    }

    func testSlowMusicReplyCannotExtendTheOutputDeadline() {
        let io = SimulatedWake()
        io.queryDelay = 84
        io.step = { sim in
            // Wake at 1 s. The output recovers just after the 12-second
            // window, while the third Music query is still in flight.
            if sim.tick == 20 { sim.output = 48_000 }
            if sim.tick == 261 { sim.output = 96_000 }
        }
        XCTAssertThrowsError(try io.run()) { error in
            XCTAssertTrue(String(describing: error).contains("Expected a stable 96000 Hz output"))
        }
        XCTAssertEqual(io.tick, 260)
    }

    func testNoSleepWakeOnlySleepOnlyAndSecondSleepCannotPass() {
        for fault in ["none", "wake", "sleep", "second"] {
            let io = SimulatedWake()
            io.postWake = fault == "wake" || fault == "second"
            io.postSleep = fault == "sleep" || fault == "second"
            if fault == "second" {
                io.step = { sim in
                    if sim.tick == 80 { sim.workspace.post(name: NSWorkspace.willSleepNotification, object: nil) }
                }
            }
            XCTAssertThrowsError(try io.run())
            XCTAssertLessThanOrEqual(io.now, 121)
        }
    }

    func testPlayingNeedsResumedTrackAndStableRate() {
        for fault in ["pausedAgain", "unknownTrack", "stopped", "stalled", "different", "missing", "wrong", "late", "settings"] {
            let io = SimulatedWake()
            io.step = { sim in
                guard sim.tick >= 20 else { return }
                switch fault {
                case "pausedAgain": if sim.now == 4 { sim.state = "paused" }
                case "unknownTrack": sim.state = "paused"; sim.track = "-"
                case "stopped": sim.state = "stopped"
                case "stalled": sim.stalled = true
                case "different": sim.track = "other"
                case "missing": sim.output = nil
                case "wrong": sim.output = 48_000
                case "late": sim.output = sim.tick > 255 ? 96_000 : 48_000
                default: sim.invalid = true
                }
            }
            XCTAssertThrowsError(try io.run()) { error in
                if fault == "pausedAgain" || fault == "stalled" {
                    XCTAssertTrue(error is InconclusiveWake)
                }
            }
            XCTAssertTrue(io.prompts.isEmpty, fault)
            XCTAssertLessThanOrEqual(io.now, 13.05, fault)
        }
    }

    func testPlayingNotificationWhilePausedFailsBetweenPolls() {
        let io = SimulatedWake()
        io.state = "paused"
        io.step = { sim in if sim.tick == 22 { sim.notifyPlaying() } }
        XCTAssertThrowsError(try io.run())
    }

    func testInvalidSetupDoesNotWaitForSleep() {
        for fault in ["stopped", "missing", "monitor", "unknown", "unsupported", "device"] {
            let io = SimulatedWake()
            switch fault {
            case "stopped": io.state = "stopped"
            case "missing": io.track = "-"
            case "monitor": io.monitorOnly = true; io.state = "paused"
            case "unknown": io.musicRate = 0
            case "unsupported": io.supported = false
            default: io.output = nil
            }
            XCTAssertThrowsError(try io.run())
            XCTAssertEqual(io.tick, 0)
        }
    }

    func testOutputMayReturnWithNewIDButNotNewIdentity() throws {
        let route = OutputRoute(id: 1, uid: "internal", transport: kAudioDeviceTransportTypeBuiltIn)
        try route.verifyAfterWake(.init(id: 2, uid: route.uid, transport: route.transport))
        XCTAssertThrowsError(try route.verifyAfterWake(.init(id: 1, uid: "other", transport: route.transport)))
        XCTAssertThrowsError(try route.verifyAfterWake(.init(id: 1, uid: route.uid, transport: kAudioDeviceTransportTypeUSB)))
    }
}

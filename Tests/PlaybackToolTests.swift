import XCTest
@testable import PlaybackTest

@MainActor
final class SimulatedPlayer: PlaybackIO {
    var rates = [44_100, 96_000, 48_000]
    var outputRates: [Int]?
    var now = 0.0
    var trace = Trace(initial: 44_100)
    var restoring = false
    var playing = false
    var muted = false
    var volume = 57
    var position = 18.5
    var track = 0
    var playlist = "Original"
    var firstTrack = 1
    var output = 44_100
    var commands = [String]()
    var missedSwitch = false
    var failRestore = false
    var skipDuringRestore = false
    var failSeek = false
    var wrongTrack = false
    var disconnectOnSeek = false
    var incompleteReplies = 0
    private var pending: Double?

    func read() throws -> Int {
        if disconnectOnSeek, commands.contains("seek") { throw Failure("Output disconnected.") }
        return output
    }

    func pump() {
        now += 0.02
        if let pending, now >= pending {
            self.pending = nil
            output = (outputRates ?? rates)[track]
            trace.sample(output, at: now)
        }
    }

    func music(_ args: String...) throws -> String {
        commands.append(args[0])
        switch args[0] {
        case "state":
            if incompleteReplies > 0 {
                incompleteReplies -= 1
                return "paused\tT0"
            }
            return "\(playing ? "playing" : "paused")\tT\(track)\t\(rates[track])\t\(position)\t\(muted)\t\(volume)\t\(playlist)"
        case "fixture":
            XCTAssertEqual(args[3], String(firstTrack))
            return "P\tT0\tT1\tT2"
        case "can-restore": return "T0"
        case "mute": if !muted { volume = 0 }
        case "start", "burst":
            XCTAssertTrue(muted || volume == 0)
            playlist = args[1]
            track = Int(args[2])! - firstTrack
            XCTAssertEqual(args[3], "T\(track)")
            playing = args[0] == "start"
            position = 0
            trace.event(at: now)
            pending = now + 0.4
        case "seek":
            XCTAssertEqual(args[1], "T\(track)")
            if failSeek { throw Failure("Interrupted.") }
            now += 3
            trace.event(at: now)
            if !wrongTrack { track += 1 }
            if !missedSwitch { pending = now + 0.4 }
        case "resume":
            XCTAssertFalse(playing)
            playing = true
            trace.event(at: now)
        case "restore", "recover":
            if failRestore { throw Failure("Original track unavailable.") }
            XCTAssertTrue(muted || volume == 0)
            if skipDuringRestore && args[0] == "restore" { throw Failure("Queue advanced.") }
            playlist = args[2]
            track = 0
            playing = true
            pending = now + 0.4
        case "finish":
            playing = false
            muted = Bool(args[4])!
            position = Double(args[2])!
            volume = Int(args[3])!
        default: XCTFail("Unexpected command")
        }
        return "ok"
    }
}

@MainActor
final class PlaybackToolTests: XCTestCase {
    func testPreflightRejectsAnAppWaitingForGatekeeper() throws {
        struct App: PlaybackApplication {
            var isFinishedLaunching = false
            var isTerminated = false
        }
        var app = App()
        for name in ["Kilohertz", "Music"] {
            XCTAssertThrowsError(try app.requireReady(name)) { error in
                let message = String(describing: error)
                XCTAssertTrue(message.contains(name))
                XCTAssertTrue(message.contains("security prompt"))
            }
        }
        app.isFinishedLaunching = true
        try app.requireReady("Kilohertz")
        app.isTerminated = true
        XCTAssertThrowsError(try app.requireReady("Kilohertz"))
    }

    private func run(_ player: SimulatedPlayer, _ mode: String, _ count: Int = 1) throws {
        try Session(fixture: .init(playlist: "test", rates: player.rates), io: player, log: { _ in }).run(mode, count: count)
    }

    func testReadOnlyPreflightAndPlayingGuard() throws {
        let player = SimulatedPlayer()
        try run(player, "preflight")
        XCTAssertEqual(player.commands, ["state", "can-restore", "fixture"])
        player.playing = true
        XCTAssertThrowsError(try run(player, "live"))
        XCTAssertFalse(player.commands.contains("mute"))
    }

    func testIncompleteSnapshotsAreRetriedWithoutRepeatingCommands() throws {
        let player = SimulatedPlayer()
        player.incompleteReplies = 2
        try run(player, "preflight")
        XCTAssertEqual(player.commands, ["state", "state", "state", "can-restore", "fixture"])
        player.incompleteReplies = 3
        XCTAssertThrowsError(try run(player, "live"))
        XCTAssertFalse(player.commands.contains("mute"))
    }

    func testShortPlaylistRestartsOnlyBetweenScoredChanges() throws {
        let player = SimulatedPlayer()
        try run(player, "live", 20)
        XCTAssertEqual(player.commands.filter { $0 == "start" }.count, 10)
        XCTAssertEqual(player.commands.filter { $0 == "seek" }.count, 20)
        XCTAssertEqual(player.output, 44_100)
        XCTAssertEqual(player.position, 18.5)
        XCTAssertFalse(player.playing || player.muted)
    }

    func testStartingPartwayThroughAPlaylist() throws {
        for mode in ["skip", "stress"] {
            let player = SimulatedPlayer()
            player.firstTrack = 63
            let fixture = Fixture(playlist: "test", rates: player.rates, firstTrack: 63)
            try fixture.validate()
            XCTAssertThrowsError(try Session(fixture: fixture, io: player).run("live", count: 1))
            XCTAssertTrue(player.commands.isEmpty)
            try Session(fixture: fixture, io: player, log: { _ in }).run(mode, count: 3)
            XCTAssertFalse(player.commands.contains("seek"))
            if mode == "skip" { XCTAssertEqual(player.commands.filter { $0 == "start" }.count, 5) }
        }
        XCTAssertThrowsError(try Fixture(playlist: "test", rates: [44_100, 96_000], firstTrack: 0).validate())
    }

    func testBurstAndPauseResume() throws {
        let player = SimulatedPlayer()
        try run(player, "stress", 5)
        XCTAssertEqual(player.commands.filter { $0 == "burst" }.count, 5)
        XCTAssertEqual(player.commands.filter { $0 == "resume" }.count, 5)
        XCTAssertEqual(player.commands.last, "state")
        XCTAssertFalse(player.playing || player.muted)
        XCTAssertEqual(player.volume, 57)
    }

    func testZeroVolumeWithoutMuteAndAlreadyMutedSessions() throws {
        for muted in [false, true] {
            let player = SimulatedPlayer()
            player.muted = muted
            player.volume = muted ? 57 : 0
            try run(player, "live")
            XCTAssertEqual(player.muted, muted)
            XCTAssertEqual(player.volume, muted ? 57 : 0)
        }
    }

    func testSameSongInAnotherPlaylistRestoresOriginalSelection() throws {
        let player = SimulatedPlayer()
        try run(player, "stress")
        XCTAssertEqual(player.track, 0)
        XCTAssertEqual(player.playlist, "Original")
        XCTAssertEqual(player.commands.filter { $0 == "restore" }.count, 1)
    }

    func testInvalidFixtureAndPlaybackData() throws {
        XCTAssertThrowsError(try Fixture(playlist: " ", rates: [44_100, 96_000]).validate())
        XCTAssertThrowsError(try Fixture(playlist: "test", rates: [44_100, 44_100]).validate())
        XCTAssertThrowsError(try Fixture(playlist: "test", rates: [44_100, 0]).validate())
        XCTAssertThrowsError(try Player("paused\tT0\t0"))
        let saved = try Player("paused\tT0\t44100\t18,5\ttrue\t57\tP")
        XCTAssertEqual(saved.position, 18.5)
        XCTAssertThrowsError(try saved.checkOriginal(output: 48_000))
    }

    func testTimeoutWrongTrackAndInterruptionRestorePlayback() {
        for fault in [\SimulatedPlayer.missedSwitch, \.wrongTrack, \.failSeek] {
            let player = SimulatedPlayer()
            player[keyPath: fault] = true
            XCTAssertThrowsError(try run(player, "live"))
            XCTAssertTrue(player.commands.contains("finish"))
            XCTAssertFalse(player.playing || player.muted)
            XCTAssertEqual(player.position, 18.5)
        }
    }

    func testRestoreErrorStillPausesAndRestoresVolume() {
        let player = SimulatedPlayer()
        player.failRestore = true
        XCTAssertThrowsError(try run(player, "live"))
        XCTAssertEqual(player.commands.last, "finish")
        XCTAssertFalse(player.playing || player.muted)
        XCTAssertEqual(player.volume, 57)
    }

    func testSingleSongRecoveryPreservesOriginalFailure() {
        let player = SimulatedPlayer()
        player.failSeek = true
        player.skipDuringRestore = true
        XCTAssertThrowsError(try run(player, "live")) { error in
            XCTAssertEqual(String(describing: error), "Interrupted.")
        }
        XCTAssertEqual(player.commands.filter { $0 == "recover" }.count, 1)
        XCTAssertEqual(player.playlist, "Original")
        XCTAssertEqual(player.position, 18.5)
        XCTAssertFalse(player.playing)
    }

    func testObservedSwitchTimingAndUnexpectedChanges() throws {
        var trace = Trace(initial: 44_100)
        trace.event(at: 4.927)
        trace.sample(44_100, at: 5.05)
        trace.sample(96_000, at: 5.359)
        XCTAssertEqual(try trace.check(to: 96_000), 432)
        trace.sample(44_100, at: 5.5)
        XCTAssertThrowsError(try trace.check(to: 44_100))
        trace.sample(96_000, at: 5.6)
        XCTAssertThrowsError(try trace.check(to: 96_000))
        XCTAssertEqual(median([432, 441, 390, 391]), 411.5)
    }

    func testMissingEventAndSameRate() throws {
        var trace = Trace(initial: 48_000)
        XCTAssertThrowsError(try trace.check(to: 48_000))
        trace.event(at: 0)
        XCTAssertNil(try trace.check(to: 48_000))
        XCTAssertThrowsError(try trace.check(to: 96_000))
    }
}

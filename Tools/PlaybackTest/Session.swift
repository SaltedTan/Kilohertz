import Foundation

@MainActor
protocol PlaybackIO: AnyObject {
    var now: Double { get }
    var trace: Trace { get set }
    var restoring: Bool { get set }
    func read() throws -> Int
    func pump() throws
    func music(_ arguments: String...) throws -> String
}

@MainActor
final class Session {
    private let io: any PlaybackIO
    private let fixture: Fixture
    private let log: (String) -> Void
    private var list = ""
    private var tracks: [String] = []

    init(fixture: Fixture, io: any PlaybackIO, log: @escaping (String) -> Void = { print($0) }) {
        self.log = log
        self.io = io
        self.fixture = fixture
    }

    private func player() throws -> Player {
        // Music can briefly return incomplete track properties while buffering.
        // Retry parsing fresh snapshots only. Never retry a playback command.
        for _ in 0..<2 {
            let reply = try io.music("state")
            if let state = try? Player(reply) { return state }
            let next = io.now + 0.08
            while io.now < next { try io.pump() }
        }
        return try Player(io.music("state"))
    }

    private func settle(track: String, rate: Int, timeout: Double = 28) throws {
        let deadline = io.now + timeout
        var matched: Double?
        var last: Player?
        while io.now < deadline {
            let state = try player()
            if io.restoring, last?.track == track, state.track != track {
                throw Failure("Music advanced during restoration.")
            }
            last = state
            guard state.silent else { throw Failure("Music was no longer silent during the test.") }
            let output = try io.read()
            if state.state == "playing", state.track == track, state.rate == rate, output == rate {
                let since = max(matched ?? io.now, io.trace.changes.last?.time ?? 0)
                if io.now - since >= 0.8 { return }
                matched = since
            } else {
                matched = nil
            }
            let next = io.now + 0.2
            while io.now < next { try io.pump() }
        }
        throw Failure("Expected \(rate) Hz. Music reported \(last?.rate ?? 0) Hz, correct track: \(last?.track == track), output: \(try io.read()) Hz.")
    }

    private func start(_ i: Int) throws {
        _ = try io.music("start", list, String(fixture.start + i), tracks[i])
    }

    private func select(_ i: Int) throws {
        try start(i)
        try settle(track: tracks[i], rate: fixture.rates[i])
    }

    private func transitions(_ count: Int, natural: Bool) throws {
        var times = [Int]()
        var index = 0
        try select(index)
        for step in 1...count {
            if index == tracks.count - 1 {
                index = 0
                try select(index) // Rearming a short playlist isn't a scored transition.
            }
            let from = fixture.rates[index]
            io.trace = Trace(initial: try io.read())
            guard io.trace.initial == from else { throw Failure("Output drifted before transition \(step).") }
            if natural {
                _ = try io.music("seek", tracks[index])
            } else {
                try start(index + 1)
            }
            index += 1
            let to = fixture.rates[index]
            try settle(track: tracks[index], rate: to, timeout: 33)
            if let ms = try io.trace.check(to: to) {
                times.append(ms)
                log("PASS \(step)/\(count)  \(from) → \(to) Hz  \(ms) ms")
            } else {
                log("PASS \(step)/\(count)  \(to) Hz unchanged")
            }
        }
        guard let value = median(times), let shortest = times.min(), let longest = times.max() else {
            throw Failure("No rate changes were exercised.")
        }
        log("\(times.count) rate changes, median \(value) ms, range \(shortest)–\(longest) ms")
    }

    private func stress(_ count: Int) throws {
        for step in 1...count {
            let start = ((step - 1) / 2) % (tracks.count - 1)
            try select(start)
            // Alternate returning to the first track with skipping ahead.
            let final = step.isMultiple(of: 2) ? min(start + 2, tracks.count - 1) : start
            io.trace = Trace(initial: try io.read())
            _ = try io.music("burst", list, String(fixture.start + final), tracks[final])
            let paused = try player()
            guard paused.silent, paused.state == "paused" else { throw Failure("Music didn't pause after the skip.") }
            let resume = io.now + 0.5
            while io.now < resume { try io.pump() }
            let eventsBeforeResume = io.trace.playing.count
            _ = try io.music("resume")
            try settle(track: tracks[final], rate: fixture.rates[final])
            guard io.trace.playing.count > eventsBeforeResume else { throw Failure("No playing notification after the burst.") }
            log("PASS \(step)/\(count)  rapid skip, pause and resume → \(io.trace.rate) Hz")
        }
    }

    private func restore(_ saved: Player) throws {
        io.restoring = true
        var failure: Error?
        do {
            let state = try player()
            let output = try io.read()
            if !state.sameSelection(as: saved) || output != saved.rate {
                _ = try io.music("mute")
                do {
                    _ = try io.music("restore", saved.track, saved.playlist)
                    try settle(track: saved.track, rate: saved.rate, timeout: 15)
                } catch {
                    // A stalled stream can cause Music to skip through its queue.
                    // Stop that queue and select just the saved song once.
                    _ = try io.read()
                    log("Retrying restoration with a single song. \(error)")
                    _ = try io.music("recover", saved.track, saved.playlist)
                }
            }
        } catch { failure = error }
        // Still pause and restore volume if the original stream or device disappeared.
        _ = try io.music("finish", saved.track, String(saved.position), String(saved.volume), String(saved.muted))
        if let failure { throw failure }
        // A seek on a paused stream can take a moment to appear in player position.
        let deadline = io.now + 4
        while io.now < deadline {
            let next = io.now + 0.25
            while io.now < next { try io.pump() }
            if try player().restored(saved), try io.read() == saved.rate {
                log("Restored the paused song, position, volume and \(saved.rate) Hz output.")
                return
            }
        }
        throw Failure("Check the original song, position, volume and speaker rate.")
    }

    func run(_ mode: String, count: Int) throws {
        if mode == "live" && fixture.start != 1 {
            throw Failure("Natural playback needs a playlist starting at track 1. Use test-skip for another starting track.")
        }
        let saved = try player()
        try saved.checkOriginal(output: io.read())
        guard try io.music("can-restore", saved.track, saved.playlist) == saved.track else {
            throw Failure("The paused song cannot be restored from your library.")
        }
        let fixtureInfo = try io.music("fixture", fixture.playlist, String(fixture.rates.count),
                                       String(fixture.start)).components(separatedBy: "\t")
        list = fixtureInfo[0]
        tracks = Array(fixtureInfo.dropFirst())
        guard !list.isEmpty, list != "-", tracks.count == fixture.rates.count, !tracks.contains(""), !tracks.contains("-"),
              zip(tracks, tracks.dropFirst()).allSatisfy({ $0 != $1 }) else {
            throw Failure("Use different library songs for consecutive test tracks.")
        }
        log("Preflight passed. \(tracks.count) playlist entries, output \(io.trace.rate) Hz.")
        if mode == "preflight" { return }
        guard try player().restored(saved), try io.read() == saved.rate else {
            throw Failure("Music or the output changed while preparing the test.")
        }
        var failure: Error?
        do {
            _ = try io.music("mute")
            guard try player().silent else { throw Failure("Music did not confirm mute or zero volume.") }
            if mode == "stress" { try stress(count) } else { try transitions(count, natural: mode == "live") }
        } catch {
            failure = error
            log("Check failed. \(error)")
        }
        do { try restore(saved) } catch {
            throw Failure("Restoration failed. \(error)")
        }
        if let failure { throw failure }
        log("PASS \(count)/\(count) \(mode) checks.")
    }
}

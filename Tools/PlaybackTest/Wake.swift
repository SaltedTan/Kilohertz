import AppKit
import CoreAudio

// This path has no playback, power or device controls. In particular, the
// closed-Music check must never invoke osascript, even to read player state.
@MainActor
protocol WakeIO: Sendable {
    var now: Double { get }
    var monitorOnly: Bool { get }
    var musicOpen: Bool { get }
    func validate() throws
    func rate() throws -> Int?
    func supports(_ rate: Int) throws -> Bool
    func player(pump: () throws -> Void) throws -> Player?
    func pump() throws
}

@MainActor
struct MacWake: WakeIO {
    private let app: NSRunningApplication
    private let music: NSRunningApplication?
    private let route: OutputRoute
    private let selection: String?
    let monitorOnly: Bool
    var musicOpen: Bool { music != nil }
    var now: Double { ProcessInfo.processInfo.systemUptime }

    private static var runningMusic: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music")
            .first { !$0.isTerminated }
    }

    init(target: OutputTarget) throws {
        let (app, prefs) = try PlaybackOutput.runningSwitcher()
        self.app = app
        music = Self.runningMusic
        try music?.requireReady("Music")
        monitorOnly = prefs.bool(forKey: "MonitorOnly")
        selection = prefs.string(forKey: "DeviceUID")
        route = try OutputRoute.identify(PlaybackOutput.current())
        try route.check(target, selection: selection)
    }

    func validate() throws {
        let (_, prefs) = try PlaybackOutput.runningSwitcher(expected: app)
        guard prefs.string(forKey: "DeviceUID") == selection,
              prefs.bool(forKey: "MonitorOnly") == monitorOnly else {
            throw Failure("The output selection or Monitor Only changed during the check.")
        }
        if let music {
            try music.requireReady("Music")
            if prefs.object(forKey: "ReadMusicDirectly") as? Bool == false {
                throw Failure("Enable Read Current Track from Music for the wake check.")
            }
        } else if Self.runningMusic != nil {
            throw Failure("Music opened during the closed-Music check.")
        }
    }

    func rate() throws -> Int? {
        guard let device = try? PlaybackOutput.current(), let current = try? OutputRoute.identify(device) else {
            return nil
        }
        try route.verifyAfterWake(current)
        guard let value = try? device.nominalSampleRate, let hz = Int(exactly: value), hz > 0 else { return nil }
        return hz
    }

    func supports(_ rate: Int) throws -> Bool {
        let device = try PlaybackOutput.current()
        try route.verifyAfterWake(OutputRoute.identify(device))
        return try device.availableNominalSampleRates.contains {
            $0.mMinimum <= Double(rate) && Double(rate) <= $0.mMaximum
        }
    }

    func player(pump: () throws -> Void) throws -> Player? {
        guard let music else { throw Failure("Cannot query closed Music.") }
        try music.requireReady("Music")
        return try MacPlayback.wakeSnapshot(pump: pump)
    }

    func pump() {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
    }
}

extension OutputRoute {
    func verifyAfterWake(_ current: OutputRoute) throws {
        // The same hardware may get a new Core Audio object ID after sleep.
        guard uid == current.uid, transport == current.transport else {
            throw Failure("The default output changed. Repeat with the same device selected.")
        }
    }
}

@MainActor
private final class WakeEvents {
    var slept = false
    var wokeAt: Double?
    var playingAt: Double?
    var failure: Failure?

    func observe(io: any WakeIO, workspace: NotificationCenter, player: NotificationCenter,
                 run: () throws -> Void) rethrows {
        let sleep = workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                if self.slept { self.failure = Failure("More than one sleep cycle observed.") }
                self.slept = true
            }
        }
        let wake = workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                if !self.slept || self.wokeAt != nil { self.failure = Failure("Unexpected wake notification.") }
                self.wokeAt = io.now
            }
        }
        let launch = workspace.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == "com.apple.Music" else { return }
            MainActor.assumeIsolated { self.failure = Failure("Music launched during the check.") }
        }
        let playing = player.addObserver(forName: .init("com.apple.Music.playerInfo"), object: nil, queue: .main) { note in
            guard note.userInfo?["Player State"] as? String == "Playing" else { return }
            MainActor.assumeIsolated {
                if self.playingAt == nil { self.playingAt = io.now }
            }
        }
        defer {
            for token in [sleep, wake, launch] { workspace.removeObserver(token) }
            player.removeObserver(playing)
        }
        try run()
    }
}

struct InconclusiveWake: Error, CustomStringConvertible {
    let description: String
    init(_ reason: String) { description = "Inconclusive. \(reason)" }
}

private enum WakeScenario: String {
    case playing, paused, closed, monitor = "Monitor Only"

    var requiresPlayback: Bool { self == .playing || self == .monitor }

    init(original: Player?, musicOpen: Bool, monitorOnly: Bool) throws {
        if !musicOpen {
            guard !monitorOnly else { throw Failure("Turn off Monitor Only to test closed Music.") }
            self = .closed
        } else if let original, !original.track.isEmpty, original.track != "-" {
            if original.state == "playing", (8_000...768_000).contains(original.rate) {
                self = monitorOnly ? .monitor : .playing
            } else if original.state == "paused", !monitorOnly {
                self = .paused
            } else {
                throw Failure("Play a track with a known rate, or turn off Monitor Only and pause Music.")
            }
        } else {
            throw Failure("Play or pause a known Music track before the check.")
        }
    }
}

private struct WakePlayback {
    var last: Player?
    var sawPlaying = false
    var matchedSince: Double?
    var advanced = false

    mutating func observe(_ player: Player?, original: Player, at time: Double) throws {
        defer { last = player }
        if let player, player.track != "-", !player.track.isEmpty, player.track != original.track {
            throw Failure("The song changed. Retry with more time remaining on the same track.")
        }
        if player?.state == "playing" {
            if original.state == "paused" { throw Failure("Paused Music started playback.") }
            sawPlaying = true
        }
        guard let player, player.state == original.state, player.track == original.track,
              player.state == "paused" || player.rate == original.rate else {
            matchedSince = nil
            advanced = false
            return
        }
        if matchedSince == nil {
            matchedSince = time
        } else if let last, player.position > last.position {
            advanced = true
        }
    }
}

private struct WakeWindowEnded: Error {}

@MainActor
func checkWake(io: any WakeIO, workspace: NotificationCenter = NSWorkspace.shared.notificationCenter,
               playerEvents: NotificationCenter = DistributedNotificationCenter.default(),
               log: (String) -> Void = { FileHandle.standardOutput.write(Data("\($0)\n".utf8)) }) throws {
    try io.validate()
    let original = io.musicOpen ? try io.player(pump: io.pump) : nil
    let scenario = try WakeScenario(original: original, musicOpen: io.musicOpen, monitorOnly: io.monitorOnly)
    guard let initial = try io.rate() else { throw Failure("The default output is unreadable.") }
    let expected: Int
    if scenario == .playing, let original {
        guard try io.supports(original.rate) else {
            throw Failure("Use a song at a rate the output supports directly. Music reports \(original.rate) Hz.")
        }
        expected = original.rate
    } else {
        expected = initial
    }
    let events = WakeEvents()
    let start = io.now
    var trace = Trace(initial: initial)
    var stableSince: Double?
    var lastRate: Int?
    var playback = WakePlayback()

    func sample(until deadline: Double = .infinity) throws {
        if let failure = events.failure { throw failure }
        if !scenario.requiresPlayback && events.playingAt != nil {
            throw Failure("Music started playing during the \(scenario.rawValue) check.")
        }
        guard io.now <= deadline else { return }
        if events.slept && events.wokeAt == nil { return }
        let rate = try io.rate()
        if let rate {
            trace.sample(rate, at: io.now)
            if rate != initial && (scenario != .playing || events.wokeAt == nil) {
                throw Failure("Output changed from \(initial) to \(rate) Hz during the \(scenario.rawValue) check.")
            }
        }
        if let wake = events.wokeAt {
            if rate != lastRate {
                let reading = rate.map { "\($0) Hz" } ?? "unavailable"
                log("Wake +\(Int((io.now - wake) * 1000)) ms  output \(reading)")
            }
            lastRate = rate
            stableSince = rate == expected ? (stableSince ?? io.now) : nil
        }
    }

    func pump() throws {
        try io.pump()
        try sample()
    }

    // After wake, Launch Services briefly returned no matches for a live
    // Kilohertz process. Require the same single app to reappear, even on
    // the final check, without crediting output readings past the deadline.
    func validateAfterWake(until deadline: Double) throws {
        let retryUntil = io.now + 0.25
        while true {
            do {
                return try io.validate()
            } catch let missing as SwitcherNotListed {
                try io.pump()
                try sample(until: deadline)
                guard io.now < retryUntil else { throw missing }
            }
        }
    }

    func observe(from start: Double, until deadline: Double, waitingForPlay: Bool = false) throws {
        func finished() -> Bool {
            io.now >= deadline || (waitingForPlay && events.playingAt != nil)
        }

        var nextCheck = start + 0.15
        while !finished() {
            guard io.now >= nextCheck else {
                try pump()
                continue
            }
            try validateAfterWake(until: deadline)
            if finished() { return }
            if let original {
                // Stop an in-flight Apple Event at the cutoff or as soon
                // as Play starts a new measurement window.
                do {
                    let current = try io.player {
                        try pump()
                        if finished() { throw WakeWindowEnded() }
                    }
                    try playback.observe(current, original: original, at: io.now)
                    if waitingForPlay && current?.state == "playing" {
                        // Music can resume without a distributed notification.
                        events.playingAt = io.now
                        break
                    }
                } catch is WakeWindowEnded {
                    break
                }
            }
            nextCheck = io.now + 0.4
        }
        try sample()
        try validateAfterWake(until: deadline)
    }

    try events.observe(io: io, workspace: workspace, player: playerEvents) {
        let before = original.map { "\($0.state) \($0.rate) Hz" } ?? "closed"
        log("Before sleep  Music \(before)  output \(initial) Hz  check \(scenario.rawValue)")
        log("Choose Apple menu → Sleep within two minutes, then wake the Mac. Leave playback and settings alone unless prompted.")
        var nextCheck = start
        while events.wokeAt == nil && io.now - start < 120 {
            if !events.slept, io.now >= nextCheck {
                try io.validate()
                nextCheck = io.now + 0.5
            }
            try pump()
        }
        guard let wake = events.wokeAt else { throw Failure("No complete Mac sleep and wake cycle observed.") }
        log("Checking Music and the output for 12 seconds after wake.")
        var deadline = wake + 12
        var resume = scenario.requiresPlayback ? "  automatic resume" : ""
        try observe(from: wake, until: deadline)
        if let original {
            if scenario.requiresPlayback, !playback.sawPlaying,
               playback.last?.state == "paused", playback.last?.track == original.track {
                events.playingAt = nil
                log("Automatic resume unconfirmed. Press Play in Music on the same song within 60 seconds if still paused.")
                let prompt = io.now
                let cutoff = prompt + 60
                try observe(from: prompt, until: cutoff, waitingForPlay: true)
                guard let play = events.playingAt, play < cutoff else {
                    throw InconclusiveWake("No playback detected within 60 seconds of the prompt.")
                }

                // Keep the entire output trace, but score playback and stability
                // only from the first sign of playback after the prompt.
                playback = WakePlayback()
                stableSince = nil
                resume = "  manual resume"
                deadline = play + 12
                log("Checking Music and the output for 12 seconds after Play.")
                try observe(from: play, until: deadline)
            }
            let after = playback.last.map { "\($0.state) \($0.rate) Hz" } ?? "unavailable"
            log("After wake  Music \(after)")
            if scenario.requiresPlayback, !playback.advanced,
               playback.last?.state == "paused" || playback.matchedSince != nil {
                throw InconclusiveWake("Music did not sustain playback on the same song.")
            }
            guard let playerSince = playback.matchedSince, deadline - playerSince >= 0.8 else {
                throw Failure("Music did not settle on the same \(original.state) track after wake.")
            }
        }
        guard let stableSince, deadline - stableSince >= 0.8 else {
            throw Failure("Expected a stable \(expected) Hz output after wake. Last reading \(lastRate.map(String.init) ?? "unavailable") Hz.")
        }
        let result: String
        switch trace.changes.count {
        case 0: result = "no observed rate changes"
        case 1: result = "one observed rate change"
        default: result = "\(trace.changes.count) observed rate changes"
        }
        log("PASS \(scenario.rawValue)\(resume)  output \(expected) Hz  \(result)")
    }
}

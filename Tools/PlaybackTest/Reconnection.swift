enum DACReading: Equatable {
    case disconnected, starting, ready(Int)

    static func connected(_ route: OutputRoute, selectedUID: String, rate: Double?) throws -> Self {
        guard route.uid == selectedUID, route.isDAC else {
            throw Failure("The selected device is not the expected wired DAC.")
        }
        guard let rate, let hz = Int(exactly: rate), hz > 0 else { return .starting }
        return .ready(hz)
    }
}

// The listener controls playback and the cable. Only read Music's state and
// observe the selected DAC while the normal sampler guards the built-in output.
@MainActor
func checkReconnection(io: any PlaybackIO, readDAC: () throws -> DACReading,
                       log: (String) -> Void = { print($0) }) throws {
    func sample() throws -> (Player, DACReading) {
        let next = io.now + 0.2
        while io.now < next { try io.pump() }
        let player = try io.player()
        let dac = try readDAC()
        guard try io.read() == io.trace.initial, io.trace.changes.isEmpty else {
            throw Failure("The built-in output rate changed during the DAC test.")
        }
        return (player, dac)
    }

    guard case .ready = try readDAC() else {
        throw Failure("Connect the DAC selected in Kilohertz before starting the check.")
    }
    log("Play a known track. Leave the built-in speakers selected in macOS.")
    var deadline = io.now + 60
    var (first, dac) = try sample()
    while !first.hasKnownTrack || dac != .ready(first.rate) {
        guard io.now < deadline else { throw Failure("Music and the selected DAC never matched.") }
        (first, dac) = try sample()
    }

    log("Matched \(first.rate) Hz. Disconnect the DAC and wait for the next prompt.")
    deadline = io.now + 60
    while true {
        let (song, device) = try sample()
        if device == .disconnected { break }
        guard song.track == first.track, song.rate == first.rate else {
            throw Failure("The first track changed before the DAC disconnected. Retry with a longer track.")
        }
        guard io.now < deadline else { throw Failure("No DAC disconnect observed.") }
    }

    log("With the DAC disconnected, play another song at a different rate supported by the DAC.")
    deadline = io.now + 60
    let next: Player
    while true {
        let (song, device) = try sample()
        guard device == .disconnected else { throw Failure("The DAC reconnected before the new track.") }
        if song.hasKnownTrack, song.track != first.track, song.rate != first.rate {
            next = song
            break
        }
        guard io.now < deadline else { throw Failure("No new song at a different rate observed.") }
    }

    log("Music reports \(next.rate) Hz. Reconnect the same DAC now. Leave the track playing.")
    deadline = io.now + 60
    var attached = false
    var matched: Double?
    while io.now < deadline {
        let (song, device) = try sample()
        guard song.state == "playing", song.track == next.track, song.rate == next.rate else {
            throw Failure("Keep the second song playing at the same rate until the DAC settles.")
        }
        if device != .disconnected, !attached {
            attached = true
            deadline = io.now + 10
        }
        if device == .ready(next.rate) {
            let since = matched ?? io.now
            if io.now - since >= 0.8 {
                log("PASS DAC \(first.rate) → \(next.rate) Hz after reconnection. Built-in output stayed at \(io.trace.initial) Hz.")
                return
            }
            matched = since
        } else {
            matched = nil
        }
    }
    throw Failure(attached ? "The DAC did not settle at \(next.rate) Hz." : "The selected DAC did not return.")
}

private extension Player {
    var hasKnownTrack: Bool {
        state == "playing" && !track.isEmpty && track != "-" && rate > 0
    }
}

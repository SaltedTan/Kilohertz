import Foundation

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ reason: String) { description = reason }
}

struct Fixture: Decodable {
    let playlist: String
    let rates: [Int]
    var firstTrack: Int? = nil
    var outputRates: [Int]? = nil
    var expected: [Int] { outputRates ?? rates }
    var start: Int { firstTrack ?? 1 }

    static func load(from url: URL) throws -> Fixture {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return Fixture(playlist: "Kilohertz Test", rates: [44_100, 96_000, 48_000])
        }
        return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
    }

    func validate() throws {
        guard start > 0, start <= Int(Int32.max) - rates.count else {
            throw Failure("firstTrack must be a positive, one-based Music track index.")
        }
        guard !playlist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, (2...100).contains(rates.count),
              rates.allSatisfy({ (8_000...768_000).contains($0) }), Set(rates).count > 1 else {
            throw Failure("Specify a playlist and 2–100 track rates in Hz, including at least two different rates.")
        }
        guard expected.count == rates.count, expected.allSatisfy({ (8_000...768_000).contains($0) }) else {
            throw Failure("Provide one outputRates value in Hz for each track.")
        }
    }
}

struct Player {
    let state: String
    let track: String
    let rate: Int
    let position: Double
    let muted: Bool
    let volume: Int
    let playlist: String
    var silent: Bool { muted || volume == 0 }

    init(_ reply: String) throws {
        let fields = reply.components(separatedBy: "\t")
        guard fields.count == 7, let hz = Int(fields[2]),
              let seconds = Double(fields[3].replacingOccurrences(of: ",", with: ".")),
              seconds.isFinite, seconds >= 0, let mute = Bool(fields[4]),
              let level = Int(fields[5]), (0...100).contains(level) else {
            throw Failure("Music returned an incomplete playback snapshot.")
        }
        state = fields[0]
        track = fields[1]
        rate = hz
        position = seconds
        muted = mute
        volume = level
        playlist = fields[6]
    }

    func checkOriginal(output: Int) throws {
        guard state == "paused", track != "-", !track.isEmpty, rate == output, rate > 0 else {
            throw Failure("Pause a library song with a known rate matching the test output before testing.")
        }
    }

    func sameSelection(as saved: Player) -> Bool {
        track == saved.track && (saved.playlist == "-" || playlist == saved.playlist)
    }

    func restored(_ saved: Player) -> Bool {
        state == "paused" && sameSelection(as: saved) && rate == saved.rate && abs(position - saved.position) < 1 &&
        muted == saved.muted && volume == saved.volume
    }
}

// All times are monotonic seconds. Never infer a switch from a Kilohertz request.
struct Trace {
    let initial: Int
    private(set) var changes: [(time: Double, rate: Int)] = []
    private(set) var playing: [Double] = []
    var rate: Int { changes.last?.rate ?? initial }

    mutating func event(at time: Double) { playing.append(time) }
    mutating func sample(_ hz: Int, at time: Double) {
        if hz != rate { changes.append((time, hz)) }
    }

    func check(to expected: Int) throws -> Int? {
        guard !playing.isEmpty else { throw Failure("No Music playing notification during the transition.") }
        guard rate == expected else { throw Failure("Expected \(expected) Hz, output stayed at \(rate) Hz.") }
        guard changes.count == (initial == expected ? 0 : 1) else {
            throw Failure("Unexpected output changes: \(changes.map(\.rate)) Hz.")
        }
        guard let change = changes.first else { return nil }
        guard let event = playing.last(where: { $0 <= change.time }) else {
            throw Failure("The output changed before the playback notification.")
        }
        return Int(((change.time - event) * 1000).rounded())
    }
}

func median(_ samples: [Int]) -> Double? {
    guard !samples.isEmpty else { return nil }
    let sorted = samples.sorted()
    return Double(sorted[(samples.count - 1) / 2] + sorted[samples.count / 2]) / 2
}

import Foundation

struct AudioFormat: Equatable {
    let rate: Int
    let bits: Int?

    init(rate: Int, bits: Int? = nil) {
        self.rate = rate
        self.bits = bits
    }

    var rateLabel: String {
        let kHz = Double(rate) / 1000
        return kHz.formatted(.number.precision(.fractionLength(0...3))) + " kHz"
    }

    var label: String {
        guard let bits else { return rateLabel }
        return "\(rateLabel) · \(bits)-bit"
    }
}

enum MusicReply: Equatable {
    case idle
    case playing(Int?)
    case unavailable

    var hasRate: Bool {
        if case .playing(.some) = self { return true }
        return false
    }

    init(_ reply: String) {
        switch reply.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "idle": self = .idle
        case "unknown", "0": self = .playing(nil)
        case let value:
            guard let rate = Int(value), (8_000...768_000).contains(rate) else {
                self = .unavailable
                return
            }
            self = .playing(rate)
        }
    }
}

struct PlaybackReport {
    static let marker = "fpfs_ReportAudioPlaybackThroughFigLog:"
    let date: Date
    let format: AudioFormat?

    // A non-lossless report invalidates prior evidence. Queue creation, preloads
    // and generic mediaFormatinfo messages never count as playback reports.
    init?(date: Date, message: String) {
        guard message.contains(Self.marker) else { return nil }
        self.date = date
        func field(_ name: String) -> String? {
            guard let start = message.range(of: "[\(name) ")?.upperBound,
                  let end = message[start...].firstIndex(of: "]") else { return nil }
            return String(message[start..<end])
        }
        guard field("Rendition")?.lowercased().contains("lossless") == true,
              field("Immersive rendering") != "yes",
              let rate = field("SampleRate").flatMap(Int.init),
              (8_000...768_000).contains(rate) else {
            format = nil
            return
        }
        let bits = field("BitDepth").flatMap(Int.init)
        format = AudioFormat(rate: rate, bits: bits.flatMap { [16, 20, 24, 32].contains($0) ? $0 : nil })
    }
}

enum Playback {
    static func resolve(_ reply: MusicReply, report: PlaybackReport?, since: Date?) -> AudioFormat? {
        // A snapshot taken at startup has no known track boundary. Never replay a historical rate.
        let fresh = report.flatMap { item in
            since.map { item.date >= $0 } == true ? item.format : nil
        }
        switch reply {
        case .idle: return nil
        case .playing(let rate?):
            return AudioFormat(rate: rate, bits: fresh?.rate == rate ? fresh?.bits : nil)
        case .playing(nil), .unavailable: return fresh
        }
    }
}

enum OutputPlan: Equatable {
    case unsupported
    case unchanged
    case nominal(Int)
    case physical(AudioFormat)

    static func choose(source: AudioFormat, output: AudioFormat, supported: [Int],
                       preferFamily: Bool, physicalFormats: [AudioFormat] = []) -> OutputPlan {
        let rates = supported.filter { $0 > 0 }
        guard var rate = rates.min(by: { abs($0 - source.rate) < abs($1 - source.rate) }) else {
            return .unsupported
        }
        if preferFamily, rate != source.rate,
           let base = [44_100, 48_000].first(where: { source.rate.isMultiple(of: $0) }),
           let inFamily = rates.filter({ $0 < source.rate && $0.isMultiple(of: base) }).max() {
            rate = inFamily
        }
        // Only use a PCM container at the selected rate that fits the known source depth.
        if let bits = source.bits,
           let depth = physicalFormats.filter({ $0.rate == rate }).compactMap(\.bits)
            .filter({ $0 >= bits }).min() {
            let target = AudioFormat(rate: rate, bits: depth)
            return target == output ? .unchanged : .physical(target)
        }
        return rate == output.rate ? .unchanged : .nominal(rate)
    }
}

extension OutputPlan {
    enum Result: Equatable {
        case skipped
        case unsupported
        case rejected
        case unconfirmed
        case verified(AudioFormat)
    }

    // Device writes may return before the hardware settles. Verify independently,
    // and stop immediately if the track, selected output or mode changes.
    @MainActor
    func execute(
        allowed: () -> Bool, write: (AudioFormat) -> Bool, read: () -> AudioFormat?,
        delays: [Duration] = [.milliseconds(100), .milliseconds(300), .milliseconds(600)]
    ) async -> Result {
        guard !Task.isCancelled, allowed() else { return .skipped }
        let target: AudioFormat
        switch self {
        case .unchanged: return .skipped
        case .unsupported: return .unsupported
        case .nominal(let hz): target = AudioFormat(rate: hz)
        case .physical(let format): target = format
        }
        guard write(target) else { return .rejected }
        for delay in delays {
            do { try await Task.sleep(for: delay) } catch { return .skipped }
            guard !Task.isCancelled, allowed() else { return .skipped }
            if let actual = read(), actual.rate == target.rate,
               target.bits == nil || target.bits == actual.bits {
                return .verified(actual)
            }
        }
        return .unconfirmed
    }
}

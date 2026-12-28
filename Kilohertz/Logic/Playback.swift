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
    enum Observation: Equatable {
        case format(AudioFormat)
        case idle
        case unavailable
    }

    // Music can announce Playing while a stream is buffering and still return
    // the previous track's valid rate. Publish promptly, then watch for a change.
    @MainActor
    static func observe(
        since: Date?, switchDepth: Bool,
        currentTrack: () async -> MusicReply,
        latestReport: (Date) async -> PlaybackReport?,
        isCurrent: () -> Bool = { true },
        waitUntil: (Duration) async throws -> Void,
        publish: (Observation) -> Void
    ) async {
        let offsets = since == nil ? [150, 600, 1_600] : [150, 600, 1_600, 2_800, 4_200, 5_900, 8_000]
        var published: AudioFormat?
        var report: PlaybackReport?
        for offset in offsets {
            do { try await waitUntil(.milliseconds(offset)) } catch { return }
            guard !Task.isCancelled, isCurrent() else { return }
            let reply = await currentTrack()
            guard !Task.isCancelled, isCurrent() else { return }
            if reply == .idle {
                if since != nil, published == nil, offset != offsets.last { continue }
                publish(.idle)
                return
            }
            if let since, !reply.hasRate || switchDepth {
                report = await latestReport(since)
                guard !Task.isCancelled, isCurrent() else { return }
            }
            if let format = resolve(reply, report: report, since: since) {
                if format != published {
                    published = format
                    publish(.format(format))
                }
                // A playback report is emitted by the running stream itself.
                if since == nil || !reply.hasRate { return }
            } else if since == nil && reply == .unavailable {
                break
            }
        }
        if published == nil { publish(.unavailable) }
    }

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
        delays: [Duration] = [.milliseconds(100), .milliseconds(300), .milliseconds(600)],
        retryDelay: Duration? = nil
    ) async -> Result {
        guard !Task.isCancelled, allowed() else { return .skipped }
        let target: AudioFormat
        switch self {
        case .unchanged: return .skipped
        case .unsupported: return .unsupported
        case .nominal(let hz): target = AudioFormat(rate: hz)
        case .physical(let format): target = format
        }
        func matches(_ actual: AudioFormat) -> Bool {
            actual.rate == target.rate && (target.bits == nil || target.bits == actual.bits)
        }
        let accepted = write(target)
        if accepted {
            for delay in delays {
                do { try await Task.sleep(for: delay) } catch { return .skipped }
                guard !Task.isCancelled, allowed() else { return .skipped }
                if let actual = read(), matches(actual) { return .verified(actual) }
            }
        }
        // A route can be busy while Music starts its stream. Before a single
        // retry, let any delayed change settle and revalidate the live output.
        let failure: Result = accepted ? .unconfirmed : .rejected
        guard let retryDelay else { return failure }
        do { try await Task.sleep(for: retryDelay) } catch { return .skipped }
        guard !Task.isCancelled, allowed() else { return .skipped }
        guard let actual = read() else { return failure }
        if matches(actual) { return accepted ? .verified(actual) : .skipped }
        return await execute(allowed: allowed, write: write, read: read, delays: delays, retryDelay: nil)
    }
}

import Foundation

struct AudioFormat: Equatable {
    let rate: Int
    let bits: Int?

    init(rate: Int, bits: Int? = nil) {
        self.rate = rate
        self.bits = bits
    }

    func matches(_ actual: AudioFormat) -> Bool {
        rate == actual.rate && (bits == nil || bits == actual.bits)
    }

    var kilohertz: String {
        let kHz = Double(rate) / 1000
        return kHz.formatted(.number.precision(.fractionLength(0...3)))
    }

    var rateLabel: String { kilohertz + " kHz" }

    var label: String {
        guard let bits else { return rateLabel }
        return "\(rateLabel) · \(bits)-bit"
    }
}

enum MusicReply: Equatable {
    case idle
    case playing(Int?)
    case provisional(Int) // A valid rate at position zero that may be a buffering placeholder.
    case nearEnd(Int) // A downshift reported in the last three seconds of a high-resolution song.
    case unavailable

    var isProvisional: Bool {
        if case .provisional = self { return true }
        return false
    }

    var hasRate: Bool {
        switch self {
        case .playing(.some), .provisional, .nearEnd: return true
        case .playing(nil), .idle, .unavailable: return false
        }
    }

    init(sampleRate: Int) {
        switch sampleRate {
        case 0: self = .playing(nil)
        case 8_000...768_000: self = .playing(sampleRate)
        default: self = .unavailable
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

// Launch Services can return an empty list at a track boundary even while the
// existing Music instance is alive. Keep its identity, not just a reusable PID.
@MainActor
final class MusicApplicationLookup<Application: AnyObject> {
    var current: Application?

    func resolve(retryIfMissing: Bool, isRunning: (Application) -> Bool,
                 find: () -> Application?, wait: (Duration) async throws -> Void) async -> Application? {
        guard !Task.isCancelled else { return nil }
        if let current, isRunning(current) { return current }
        current = nil
        let delays = retryIfMissing ? [0, 100, 300, 800, 1_600] : [0]
        for delay in delays {
            if delay > 0 {
                do { try await wait(.milliseconds(delay)) } catch { return nil }
            }
            guard !Task.isCancelled else { return nil }
            if let app = find(), isRunning(app) {
                current = app
                return app
            }
        }
        return nil
    }
}

enum Playback {
    enum Observation: Equatable {
        case format(AudioFormat)
        case idle
        case unavailable
    }

    private enum Check {
        case readMusic(Int)
        case report(PlaybackReport?)
        case cancelled
    }

    // Wake has no track boundary. Only a fresh, direct player reading can
    // establish a source, even if bit depth or log fallback is enabled.
    @MainActor
    static func observeAfterWake(
        checkAccess: () async -> MusicAccess,
        currentTrack: () async -> MusicReply,
        isCurrent: () -> Bool,
        wait: (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        publish: (Observation) -> Void
    ) async {
        var access = MusicAccess.notChecked
        var reply = MusicReply.unavailable
        // Space attempts relative to the previous reply. A slow Apple Event
        // should never cause a burst of overdue probes.
        for delay in [150, 450, 1_000, 1_500, 2_500] {
            do { try await wait(.milliseconds(delay)) } catch { return }
            guard !Task.isCancelled, isCurrent() else { return }
            if access != .allowed {
                access = await checkAccess()
                guard !Task.isCancelled, isCurrent() else { return }
                if access == .unavailable { continue }
                guard access == .allowed else { break }
            }
            reply = await currentTrack()
            guard !Task.isCancelled, isCurrent() else { return }
            if case .playing(let rate?) = reply {
                publish(.format(AudioFormat(rate: rate)))
                return
            }
        }
        publish(reply == .idle ? .idle : .unavailable)
    }

    // Re-check Music Automation access from Settings without discarding an active
    // playback-report reading or cancelling an in-flight fallback check if access
    // is still denied or Music is unavailable.
    @MainActor
    static func retryAccess(
        preservingExistingState: Bool,
        checkAccess: () async -> MusicAccess,
        currentTrack: () async -> MusicReply,
        isCurrent: () -> Bool = { true },
        publish: (Observation) -> Void
    ) async {
        guard !Task.isCancelled, isCurrent() else { return }
        let access = await checkAccess()
        guard !Task.isCancelled, isCurrent() else { return }
        guard access == .allowed else {
            if !preservingExistingState { publish(.unavailable) }
            return
        }
        let reply = await currentTrack()
        guard !Task.isCancelled, isCurrent() else { return }
        switch reply {
        case .playing(let rate?):
            publish(.format(AudioFormat(rate: rate)))
        case .idle:
            publish(.idle)
        case .playing(nil), .provisional, .nearEnd, .unavailable:
            if !preservingExistingState { publish(.unavailable) }
        }
    }

    // Music can announce Playing while a stream is buffering and still return
    // the previous track's valid rate. Publish promptly, then watch for a change.
    @MainActor
    static func observe(
        since: Date?, switchDepth: Bool,
        requestAccess: () async -> Bool = { true },
        currentTrack: () async -> MusicReply,
        latestReport: @escaping @MainActor (Date) async -> PlaybackReport?,
        isCurrent: () -> Bool = { true },
        waitUntil: (@MainActor (Duration) async throws -> Void)? = nil,
        publish: (Observation) -> Void
    ) async {
        // Start the probe schedule after consent. A slow first response must
        // neither exhaust the observation window nor trigger a burst of reads.
        guard !Task.isCancelled, isCurrent() else { return }
        let canRead = await requestAccess()
        guard !Task.isCancelled, isCurrent() else { return }
        let start = ContinuousClock.now
        let wait: @MainActor (Duration) async throws -> Void = waitUntil ?? { offset in
            try await Task.sleep(until: start + offset, clock: .continuous)
        }

        // Music can start in stereo and upgrade to lossless without another
        // player event. Space out the later probes, even after a valid rate.
        let initialWindow = 8_000
        let confirmationProbe = 1_600
        // A queued track is often ready at the notification. Start its direct
        // query immediately, keeping the startup grace period for app launches.
        let offsets = since == nil ? [150, 600, 1_600] :
            [0, 600, 850, confirmationProbe, 2_800, 4_200, 5_900, initialWindow,
             9_500, 12_000, 15_000, 19_000, 24_000]
        let bufferingChecks = since == nil ? [] : [350, 1_150]
        // A stream that still reports position zero at 850 ms often starts
        // around one second. Check more closely only until that reading settles.
        let provisionalChecks = since == nil ? [] : [950, 1_050, 1_350, 1_450]
        // A fast reply can still describe the previous stream. Recheck valid
        // rates early and cover the gap where buffered hi-res tracks settle.
        let rateChecks = since == nil ? [] : [150, 1_250]
        await withTaskGroup(of: Check.self) { group in
            defer { group.cancelAll() }
            var remaining = (offsets + bufferingChecks + provisionalChecks + rateChecks).sorted()[...]
            var deferredAt: Date?
            var published: AudioFormat?
            var pendingReply: MusicReply?
            var finalReply: MusicReply?
            var lastReportDate = Date.distantPast

            func startSearch(since boundary: Date, for reply: MusicReply) {
                pendingReply = reply
                group.addTask { .report(await latestReport(boundary)) }
            }

            func schedule(at offset: Int) {
                group.addTask {
                    do { try await wait(.milliseconds(offset)) } catch { return .cancelled }
                    return .readMusic(offset)
                }
            }

            // Keep one timer and at most one log search in flight per transition.
            func scheduleNext(after reply: MusicReply) {
                while let offset = remaining.popFirst() {
                    if bufferingChecks.contains(offset), reply != .playing(nil), reply != .idle, !reply.isProvisional { continue }
                    if provisionalChecks.contains(offset), !reply.isProvisional { continue }
                    if rateChecks.contains(offset), !reply.hasRate { continue }
                    schedule(at: offset)
                    return
                }
            }

            scheduleNext(after: .idle)
            while let check = await group.next() {
                guard !Task.isCancelled, isCurrent() else { return }
                let reply: MusicReply
                let report: PlaybackReport?
                switch check {
                case .cancelled: return
                case .readMusic(let offset):
                    let reading = canRead ? await currentTrack() : .unavailable
                    guard !Task.isCancelled, isCurrent() else { return }
                    if case .nearEnd(let rate) = reading {
                        // The next player event cancels this observation. If it
                        // never arrives, take one fresh reading after the song
                        // should have ended, even beyond the last regular probe.
                        if since != nil, deferredAt == nil, let published, published.rate > 48_000 {
                            deferredAt = Date()
                            let elapsed = Int(start.duration(to: .now) / .milliseconds(1))
                            let next = max(offset, elapsed) + 3_500
                            remaining = remaining.drop(while: { $0 <= next })
                            if pendingReply != nil { pendingReply = reading }
                            schedule(at: next)
                            continue
                        }
                        reply = .playing(rate)
                    } else if case .provisional(let rate) = reading, since == nil || offset >= confirmationProbe {
                        // Only accept a fresh rate at the buffering deadline.
                        reply = .playing(rate)
                    } else {
                        reply = reading
                    }
                    if reply == .idle, since == nil || published != nil || offset >= initialWindow {
                        publish(.idle)
                        return
                    }
                    // A definitive answer supersedes an older search, even if
                    // a later probe temporarily returns an unknown rate.
                    if pendingReply != nil, reply.hasRate || reply == .idle { pendingReply = reply }
                    let isLastProbe = remaining.isEmpty
                    if since != nil || reply == .playing(nil) { scheduleNext(after: reply) }
                    if reply == .idle { continue }
                    if reply.isProvisional { continue }
                    let needsDepth = switchDepth && (published?.bits == nil || reply != .playing(published?.rate))
                    if let since, !reply.hasRate || needsDepth {
                        // Depth switching needs one combined rate and depth decision.
                        if pendingReply == nil {
                            startSearch(since: since, for: reply)
                        } else if isLastProbe {
                            finalReply = reply
                        }
                        continue
                    }
                    report = nil
                case .report(let result):
                    guard let pending = pendingReply else { continue }
                    pendingReply = nil
                    // A search started before the last probe can miss an upgrade.
                    if let last = finalReply, let since {
                        finalReply = nil
                        startSearch(since: since, for: last)
                    }
                    // Searches cover the same track boundary. Consume each report
                    // once so a gap in direct readings can't resurrect an old rate.
                    if let result, result.date > lastReportDate {
                        lastReportDate = result.date
                    } else if !pending.hasRate {
                        continue
                    }
                    guard !pending.hasRate || switchDepth else { continue }
                    reply = pending
                    report = result
                }
                // A failed recheck must not resurrect a pre-deferral log entry.
                if let format = resolve(reply, report: report, since: deferredAt ?? since) {
                    // Direct replies omit bit depth. Confirming the same rate must
                    // not cancel verification of a switch started by a report.
                    let depthChanged = switchDepth && format.bits != nil && format.bits != published?.bits
                    if format.rate != published?.rate || depthChanged {
                        published = format
                        publish(.format(format))
                    }
                    if since == nil { return }
                }
            }
            if published == nil { publish(.unavailable) }
        }
    }

    static func resolve(_ reply: MusicReply, report: PlaybackReport?, since: Date?) -> AudioFormat? {
        // A snapshot taken at startup has no known track boundary. Never replay a historical rate.
        let fresh = report.flatMap { item in
            since.map { item.date >= $0 } == true ? item.format : nil
        }
        switch reply {
        case .idle, .provisional, .nearEnd: return nil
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
        choose(target: target(for: source, supported: supported, preferFamily: preferFamily,
                              physicalFormats: physicalFormats), output: output)
    }

    static func choose(target: AudioFormat?, output: AudioFormat) -> OutputPlan {
        guard let target else { return .unsupported }
        if target.matches(output) { return .unchanged }
        return target.bits == nil ? .nominal(target.rate) : .physical(target)
    }

    // The target is also needed when a previous request has already landed.
    static func target(for source: AudioFormat, supported: [Int], preferFamily: Bool,
                       physicalFormats: [AudioFormat]) -> AudioFormat? {
        let rates = supported.filter { $0 > 0 }
        guard var rate = rates.min(by: { abs($0 - source.rate) < abs($1 - source.rate) }) else {
            return nil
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
            return AudioFormat(rate: rate, bits: depth)
        }
        return AudioFormat(rate: rate)
    }
}

@MainActor
final class ChangeSignal {
    private(set) var generation: UInt64 = 0
    private var waiters: [UUID: CheckedContinuation<Void, Never>] = [:]

    func notify() {
        generation &+= 1
        let pending = waiters.values
        waiters.removeAll()
        for continuation in pending { continuation.resume() }
    }

    func wait(after seen: UInt64, until deadline: ContinuousClock.Instant) async throws {
        guard !Task.isCancelled else { throw CancellationError() }
        if generation != seen { return }
        guard ContinuousClock.now < deadline else { return }
        let id = UUID()
        let timeout = Task { @MainActor [weak self] in
            do { try await Task.sleep(until: deadline, tolerance: .milliseconds(5), clock: .continuous) } catch { return }
            self?.resume(id)
        }
        defer { timeout.cancel() }
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled || generation != seen {
                    continuation.resume()
                } else {
                    waiters[id] = continuation
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.resume(id) }
        }
        if Task.isCancelled { throw CancellationError() }
    }

    private func resume(_ id: UUID) {
        waiters.removeValue(forKey: id)?.resume()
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
    // waking early on hardware format notifications when available, and stop
    // immediately if the track, selected output or mode changes.
    @MainActor
    func execute(
        allowed: @MainActor () async -> Bool, write: (AudioFormat) -> Bool, read: () -> AudioFormat?,
        delays: [Duration] = [.milliseconds(100), .milliseconds(300), .milliseconds(600)],
        retryDelay: Duration? = nil,
        waitForChange: (@MainActor (Duration) async throws -> Bool)? = nil
    ) async -> Result {
        guard await allowed(), !Task.isCancelled else { return .skipped }
        let target: AudioFormat
        switch self {
        case .unchanged: return .skipped
        case .unsupported: return .unsupported
        case .nominal(let hz): target = AudioFormat(rate: hz)
        case .physical(let format): target = format
        }
        let accepted = write(target)
        if accepted {
            let start = ContinuousClock.now
            var elapsed = Duration.zero
            for delay in delays {
                elapsed += delay
                let checkpoint = start + elapsed
                while true {
                    let wokeEarly: Bool
                    if let waitForChange {
                        let remaining = max(.zero, ContinuousClock.now.duration(to: checkpoint))
                        do { wokeEarly = try await waitForChange(remaining) } catch { return .skipped }
                    } else {
                        do { try await Task.sleep(for: delay) } catch { return .skipped }
                        wokeEarly = false
                    }
                    guard await allowed(), !Task.isCancelled else { return .skipped }
                    if let actual = read(), target.matches(actual) { return .verified(actual) }
                    if !wokeEarly || ContinuousClock.now >= checkpoint { break }
                }
            }
        }
        // A route can be busy while Music starts its stream. Before a single
        // retry, let any delayed change settle and revalidate the live output.
        let failure: Result = accepted ? .unconfirmed : .rejected
        guard let retryDelay else { return failure }
        let retryDeadline = ContinuousClock.now + retryDelay
        var latest: AudioFormat?
        while true {
            let wokeEarly: Bool
            if let waitForChange {
                let remaining = max(.zero, ContinuousClock.now.duration(to: retryDeadline))
                do { wokeEarly = try await waitForChange(remaining) } catch { return .skipped }
            } else {
                do { try await Task.sleep(for: retryDelay) } catch { return .skipped }
                wokeEarly = false
            }
            guard await allowed(), !Task.isCancelled else { return .skipped }
            latest = read()
            if let latest, target.matches(latest) { return accepted ? .verified(latest) : .skipped }
            if !wokeEarly || ContinuousClock.now >= retryDeadline { break }
        }
        guard latest != nil else { return failure }
        return await execute(allowed: allowed, write: write, read: read, delays: delays,
                             retryDelay: nil, waitForChange: waitForChange)
    }
}

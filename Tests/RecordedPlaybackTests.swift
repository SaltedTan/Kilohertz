import XCTest
@testable import PlaybackTest
@testable import Switching

@MainActor
final class RecordedPlaybackTests: XCTestCase {
    // Build 9, two runs on built-in speakers. The first direct Music reply and
    // starting rate came from the app log. A separate Core Audio observer timed
    // the Playing notification and speaker change in seconds on the same clock.
    private let records: [(music: Int, initial: Int, playing: Double, changed: Double?, output: Int)] = [
        (96000, 44100, 2704.927, 2705.359, 96000),
        (44100, 96000, 2713.042, 2713.483, 44100),
        (96000, 44100, 2720.596, 2720.986, 96000),
        (44100, 96000, 2727.153, 2727.544, 44100),
        (96000, 44100, 2734.362, 2734.763, 96000),
        (44100, 96000, 2739.855, 2740.263, 44100),
        (96000, 44100, 2761.465, 2761.928, 96000),
        (44100, 96000, 2767.871, 2768.325, 44100),
        (96000, 44100, 2774.178, 2774.583, 96000),
        (44100, 96000, 2779.988, 2780.442, 44100),
        (96000, 44100, 2785.410, 2785.805, 96000),
        (44100, 96000, 2791.292, 2791.686, 44100),
        (96000, 44100, 2797.309, 2797.825, 96000),
        (44100, 96000, 2802.514, 2802.922, 44100),
        (96000, 44100, 2807.783, 2808.226, 96000),
        (44100, 96000, 2813.621, 2814.025, 44100),
        (96000, 44100, 2838.684, 2839.082, 96000),
        (44100, 96000, 2844.265, 2844.706, 44100),
        (96000, 44100, 2851.559, 2852.005, 96000),
        (44100, 96000, 2858.396, 2858.782, 44100),
        (44100, 48000, 2975.175, 2975.585, 44100),
        (44100, 44100, 3161.131, nil, 44100),
        (96000, 44100, 3170.501, 3170.923, 96000),
        (48000, 96000, 3176.825, 3177.228, 48000),
        (96000, 48000, 3183.394, 3183.789, 96000),
        (48000, 96000, 3190.914, 3191.308, 48000),
        (44100, 48000, 3197.188, 3197.621, 44100),
        (48000, 44100, 3204.360, 3204.804, 48000)
    ]

    func testImmediateDecisionsAndSpeakerTimings() async throws {
        var timings = [Int]()
        for record in records {
            // Only the first probe is in the recording. A delayed first probe
            // would miss the window, even if a later retry found the right rate.
            var plans = [OutputPlan]()
            await Playback.observe(
                since: Date(timeIntervalSince1970: record.playing), switchDepth: false,
                currentTrack: { MusicReply(sampleRate: record.music) },
                latestReport: { _ in XCTFail("The first direct reply had a rate."); return nil },
                waitUntil: { if $0 > .zero { throw CancellationError() } },
                publish: { event in
                    guard case .format(let source) = event else { return XCTFail("Missing format.") }
                    plans.append(OutputPlan.choose(source: source, output: .init(rate: record.initial),
                                                   supported: [44_100, 48_000, 96_000], preferFamily: false))
                }
            )
            XCTAssertEqual(plans, [record.changed == nil ? .unchanged : .nominal(record.output)],
                           "Playing at \(record.playing) s")
            var trace = Trace(initial: record.initial)
            trace.event(at: record.playing)
            if let changed = record.changed { trace.sample(record.output, at: changed) }
            if let elapsed = try trace.check(to: record.music) { timings.append(elapsed) }
        }
        XCTAssertEqual(records.count, 28)
        XCTAssertEqual(timings.count, 27)
        XCTAssertEqual(median(timings), 408)
        print("Build 9 recording, \(records.count) transitions, \(timings.count) changes, median \(try XCTUnwrap(median(timings))) ms")
    }

    func testBufferedHiResTrackKeepsSpeakersAt96kHz() async {
        // Build 13 saw 44.1 at the first four probes and 96 at 1.25 s.
        // A repeat run also stayed at position zero through the 1.25 s probe.
        for (ready, expected) in [(1_087, 1_150), (1_250, 1_250), (1_600, 1_600)] {
            let hardware = SimulatedHardware()
            hardware.outputs = [hardware.speakers]
            hardware.rates = [44_100, 48_000, 96_000]
            hardware.formats[hardware.speakers.id] = .init(rate: 96_000)
            let suite = "KilohertzTests.\(UUID())"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let output = OutputDevices(hardware: hardware, defaults: defaults)
            var elapsed = Duration.zero
            var decisions = [Duration]()
            await Playback.observe(
                since: Date(), switchDepth: false,
                currentTrack: { elapsed < .milliseconds(ready) ? .provisional(44_100) : .playing(96_000) },
                latestReport: { _ in XCTFail("Direct rate was available"); return nil },
                waitUntil: { elapsed = $0 },
                publish: { event in
                    guard case .format(let format) = event else { return XCTFail("Missing format") }
                    decisions.append(elapsed)
                    output.updateSource(format, status: nil)
                }
            )
            await output.verification?.value
            XCTAssertEqual(decisions, [.milliseconds(expected)])
            XCTAssertEqual(output.source?.rate, 96_000)
            XCTAssertEqual(output.actual?.rate, 96_000)
            XCTAssertTrue(hardware.writes.isEmpty)
            XCTAssertTrue(output.recentSwitches.isEmpty)
        }
    }

    func testLateDownshiftBeforeTransitionNine() async {
        // After a seek to the last three seconds, probes at 2.8 and 4.2 s
        // returned 44.1. The next notification arrived at 5.097 s. The rates
        // were recorded, but the remaining time for those probes is simulated.
        for incoming in [96_000, 44_100] {
            var output = AudioFormat(rate: 96_000)
            var requests = [Int]()
            for outgoing in [true, false] {
                var elapsed = Duration.zero
                var reads = [Duration]()
                await Playback.observe(
                    since: Date(), switchDepth: false,
                    currentTrack: {
                        reads.append(elapsed)
                        if !outgoing { return .playing(incoming) }
                        return elapsed < .milliseconds(2_800) ? .playing(96_000) : .nearEnd(44_100)
                    },
                    latestReport: { _ in XCTFail("Unexpected fallback"); return nil },
                    waitUntil: { offset in
                        if outgoing && offset >= .milliseconds(5_097) { throw CancellationError() }
                        elapsed = offset
                    },
                    publish: { event in
                        guard case .format(let source) = event else { return XCTFail("Missing format") }
                        XCTAssertEqual(elapsed, .zero)
                        let plan = OutputPlan.choose(source: source, output: output,
                                                     supported: [44_100, 48_000, 96_000], preferFamily: false)
                        if case .nominal(let rate) = plan {
                            requests.append(rate)
                            output = AudioFormat(rate: rate)
                        }
                    }
                )
                if outgoing {
                    XCTAssertEqual(reads.last, .milliseconds(2_800))
                    XCTAssertTrue(requests.isEmpty)
                }
            }
            XCTAssertEqual(requests, incoming == 96_000 ? [] : [44_100])
            XCTAssertEqual(output.rate, incoming)
        }
    }
}

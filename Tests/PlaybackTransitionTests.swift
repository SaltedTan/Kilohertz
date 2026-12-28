import XCTest
@testable import Switching

@MainActor
final class PlaybackTransitionTests: XCTestCase {
    private let boundary = Date(timeIntervalSince1970: 100)

    func testStreamBecomesReadyFiveAndAHalfSecondsAfterPlayerEvent() async {
        for (previous, next, ready) in [(44_100, 96_000, 5_500), (96_000, 44_100, 1_200), (44_100, 48_000, 700)] {
            var elapsed = Duration.zero
            var events = [Playback.Observation]()
            await Playback.observe(
                since: boundary, switchDepth: false,
                currentTrack: { .playing(elapsed < .milliseconds(ready) ? previous : next) },
                latestReport: { _ in XCTFail("Direct rate was available"); return nil },
                waitUntil: { elapsed = $0 },
                publish: { events.append($0) }
            )
            XCTAssertEqual(events, [.format(.init(rate: previous)), .format(.init(rate: next))])
            XCTAssertLessThanOrEqual(elapsed, .seconds(8))
        }
    }

    func testSameRateIsPublishedOnceAndImmediately() async {
        var elapsed = Duration.zero
        var events = [Playback.Observation]()
        await Playback.observe(
            since: boundary, switchDepth: false,
            currentTrack: { .playing(48_000) }, latestReport: { _ in nil },
            waitUntil: { elapsed = $0 },
            publish: {
                XCTAssertEqual(elapsed, .milliseconds(150))
                events.append($0)
            }
        )
        XCTAssertEqual(events, [.format(.init(rate: 48_000))])
    }

    func testNewEventInvalidatesInFlightRecheck() async {
        var events = [Playback.Observation]()
        var current = true
        await Playback.observe(
            since: boundary, switchDepth: false,
            currentTrack: {
                if events.isEmpty { return .playing(44_100) }
                current = false
                return .playing(96_000)
            },
            latestReport: { _ in nil },
            isCurrent: { current }, waitUntil: { _ in },
            publish: { events.append($0) }
        )
        XCTAssertFalse(current)
        XCTAssertEqual(events, [.format(.init(rate: 44_100))])
    }

    func testLatePlaybackReportWhenMusicHasNoRate() async {
        var elapsed = Duration.zero
        var events = [Playback.Observation]()
        let report = PlaybackReport(date: boundary.addingTimeInterval(5.5), message:
            "fpfs_ReportAudioPlaybackThroughFigLog: [Rendition Lossless] [SampleRate 96000] [BitDepth 24]")
        await Playback.observe(
            since: boundary, switchDepth: false,
            currentTrack: { .playing(nil) },
            latestReport: { _ in elapsed >= .milliseconds(5_500) ? report : nil },
            waitUntil: { elapsed = $0 }, publish: { events.append($0) }
        )
        XCTAssertEqual(events, [.format(.init(rate: 96_000, bits: 24))])
    }

    func testPauseClearsSourceAndEndsRechecks() async {
        var events = [Playback.Observation]()
        await Playback.observe(
            since: boundary, switchDepth: false,
            currentTrack: { events.isEmpty ? .playing(44_100) : .idle },
            latestReport: { _ in nil },
            waitUntil: { _ in }, publish: { events.append($0) }
        )
        XCTAssertEqual(events, [.format(.init(rate: 44_100)), .idle])
    }

    func testLaunchCannotUsePlaybackHistory() async {
        var events = [Playback.Observation]()
        await Playback.observe(
            since: nil, switchDepth: false, currentTrack: { .unavailable },
            latestReport: { _ in XCTFail("No track boundary at launch"); return nil },
            waitUntil: { _ in }, publish: { events.append($0) }
        )
        XCTAssertEqual(events, [.unavailable])
    }
}

import XCTest
@testable import Switching

@MainActor
final class PlaybackTransitionTests: XCTestCase {
    private let boundary = Date(timeIntervalSince1970: 100)

    func testSlowConsentPrecedesTrackTimeoutAndAllProbes() async {
        var requests = 0
        var allowed = false
        var offsets = [Duration]()
        var events = [Playback.Observation]()
        await Playback.observe(
            since: boundary, switchDepth: false,
            requestAccess: {
                requests += 1
                // Build 11 timed out the permission dialog after two seconds.
                try? await Task.sleep(for: .milliseconds(2_100))
                allowed = true
                return true
            },
            currentTrack: {
                XCTAssertTrue(allowed)
                return .playing(48_000)
            },
            latestReport: { _ in XCTFail("Unexpected fallback"); return nil },
            waitUntil: {
                XCTAssertTrue(allowed)
                offsets.append($0)
            }, publish: { events.append($0) }
        )
        XCTAssertEqual(requests, 1)
        XCTAssertEqual(offsets.first, .zero)
        XCTAssertEqual(offsets.last, .seconds(24))
        XCTAssertEqual(events, [.format(.init(rate: 48_000))])
    }

    func testDeniedAccessSkipsDirectChecksAndAllowsFreshReports() async {
        var requests = 0
        var events = [Playback.Observation]()
        await Playback.observe(
            since: boundary, switchDepth: false,
            requestAccess: { requests += 1; return false },
            currentTrack: { XCTFail("Music access denied"); return .unavailable },
            latestReport: { date in
                PlaybackReport(date: date, message:
                    "fpfs_ReportAudioPlaybackThroughFigLog: [Rendition Lossless] [SampleRate 44100]")
            },
            waitUntil: { offset in
                XCTAssertFalse([.milliseconds(150), .milliseconds(1_250)].contains(offset))
            }, publish: { events.append($0) }
        )
        XCTAssertEqual(requests, 1)
        XCTAssertEqual(events, [.format(.init(rate: 44_100))])
    }

    func testPauseOrMusicQuitDuringConsentDiscardsTheResult() async {
        for quit in [false, true] {
            let task = Task { @MainActor in
                var running = true
                await Playback.observe(
                    since: boundary, switchDepth: false,
                    requestAccess: {
                        if quit { running = false } else { withUnsafeCurrentTask { $0?.cancel() } }
                        return true
                    },
                    currentTrack: { XCTFail("Obsolete query"); return .unavailable },
                    latestReport: { _ in XCTFail("Obsolete search"); return nil },
                    isCurrent: { running }, waitUntil: { _ in XCTFail("Obsolete timer") },
                    publish: { _ in XCTFail("Obsolete observation") }
                )
            }
            await task.value
        }
    }

    func testDirectRateWinsWhileConflictingReportIsStillInFlight() async {
        let started = AsyncStream<Void>.makeStream()
        let release = AsyncStream<Void>.makeStream()
        // Bound the failure case if a regression makes the direct check wait on the report.
        let timeout = Task {
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            XCTFail("The direct Music check was blocked by the report lookup")
            started.continuation.finish()
            release.continuation.finish()
        }
        defer { timeout.cancel() }
        var elapsed = Duration.zero
        var lookups = 0
        var events = [Playback.Observation]()
        await Playback.observe(
            since: boundary, switchDepth: false,
            currentTrack: { .playing(elapsed < .milliseconds(800) ? nil : 96_000) },
            latestReport: { date in
                lookups += 1
                started.continuation.finish()
                for await _ in release.stream {}
                return PlaybackReport(date: date, message:
                    "fpfs_ReportAudioPlaybackThroughFigLog: [Rendition Lossless] [SampleRate 44100]")
            },
            waitUntil: { offset in
                if offset > .zero { for await _ in started.stream {} }
                elapsed = offset
            },
            publish: {
                XCTAssertLessThan(elapsed, .seconds(1))
                events.append($0)
                release.continuation.finish()
            }
        )
        XCTAssertEqual(lookups, 1)
        XCTAssertEqual(events, [.format(.init(rate: 96_000))])
    }

    func testReportPublishesImmediatelyAndKeepsWatchingForUpgrade() async {
        for direct in [true, false] {
            let firstDecision = AsyncStream<Void>.makeStream()
            let timeout = Task {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                XCTFail("A fresh playback report should resolve the rate before the next probe")
                firstDecision.continuation.finish()
            }
            defer { timeout.cancel() }
            var elapsed = Duration.zero
            var events = [Playback.Observation]()
            await Playback.observe(
                since: boundary, switchDepth: false,
                currentTrack: {
                    guard direct else { return .unavailable }
                    if elapsed < .seconds(2) { return .playing(nil) }
                    if elapsed < .milliseconds(8_949) { return .playing(48_000) }
                    // A temporary gap after the upgrade must not replay the old report.
                    return elapsed < .seconds(12) ? .playing(96_000) : .playing(nil)
                },
                latestReport: { date in
                    let upgraded = !direct && elapsed >= .milliseconds(8_949)
                    let rate = upgraded ? 96_000 : 48_000
                    return PlaybackReport(date: date.addingTimeInterval(upgraded ? 8.949 : 0.1), message:
                        "fpfs_ReportAudioPlaybackThroughFigLog: [Rendition Lossless] [SampleRate \(rate)] [BitDepth 24]")
                },
                waitUntil: { offset in
                    if offset > .zero { for await _ in firstDecision.stream {} }
                    elapsed = offset
                },
                publish: {
                    if events.isEmpty { XCTAssertEqual(elapsed, .zero) }
                    events.append($0)
                    firstDecision.continuation.finish()
                }
            )
            XCTAssertEqual(events, [.format(.init(rate: 48_000, bits: 24)),
                                    .format(.init(rate: 96_000, bits: direct ? nil : 24))])
            XCTAssertEqual(elapsed, .seconds(24))
        }
    }

    func testCancellationDiscardsInFlightReportAndTimer() async {
        let started = AsyncStream<Void>.makeStream()
        var events = [Playback.Observation]()
        var probes = 0
        let observation = Task {
            defer { started.continuation.finish() }
            await Playback.observe(
                since: boundary, switchDepth: false,
                currentTrack: {
                    probes += 1
                    return .playing(nil)
                },
                latestReport: { date in
                    started.continuation.finish()
                    try? await Task.sleep(for: .seconds(2))
                    XCTAssertTrue(Task.isCancelled)
                    return PlaybackReport(date: date, message:
                        "fpfs_ReportAudioPlaybackThroughFigLog: [Rendition Lossless] [SampleRate 96000]")
                },
                waitUntil: { offset in
                    if offset > .zero { try await Task.sleep(for: .seconds(2)) }
                },
                publish: { events.append($0) }
            )
        }
        for await _ in started.stream {}
        observation.cancel()
        await observation.value
        XCTAssertEqual(probes, 1)
        XCTAssertTrue(events.isEmpty)
    }

    func testDepthModePublishesOneDecisionUsingOnlyMatchingDepth() async {
        for rate in [44_100, 96_000] {
            var events = [Playback.Observation]()
            await Playback.observe(
                since: boundary, switchDepth: true, currentTrack: { .playing(96_000) },
                latestReport: { date in
                    PlaybackReport(date: date, message:
                        "fpfs_ReportAudioPlaybackThroughFigLog: [Rendition Lossless] [SampleRate \(rate)] [BitDepth 24]")
                },
                waitUntil: { _ in }, publish: { events.append($0) }
            )
            XCTAssertEqual(events, [.format(.init(rate: 96_000, bits: rate == 96_000 ? 24 : nil))])
        }
    }

    func testStereoUpgradesToHiResWithoutAnotherPlayerEvent() async {
        // Observed in Music: stereo at 1.467 s, then 24-bit lossless at 8.949 s.
        var elapsed = Duration.zero
        var events = [Playback.Observation]()
        var decisions = [Duration]()
        await Playback.observe(
            since: boundary, switchDepth: false,
            currentTrack: {
                if elapsed < .milliseconds(1_467) { return .playing(nil) }
                return .playing(elapsed < .milliseconds(8_949) ? 48_000 : 96_000)
            },
            latestReport: { _ in nil },
            waitUntil: { elapsed = $0 },
            publish: {
                events.append($0)
                decisions.append(elapsed)
            }
        )
        XCTAssertEqual(events, [.format(.init(rate: 48_000)), .format(.init(rate: 96_000))])
        XCTAssertEqual(decisions, [.milliseconds(1_600), .milliseconds(9_500)])
    }

    func testStreamBecomesReadyAfterPlayerEvent() async {
        for (previous, next, ready) in [(44_100, 96_000, 5_500), (96_000, 44_100, 1_200),
                                       (44_100, 48_000, 700), (48_000, 96_000, 18_000)] {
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
            XCTAssertLessThanOrEqual(elapsed, .seconds(24))
        }
    }

    func testFastFirstReplyCanStillBeThePreviousRate() async {
        for (ready, expected) in [(100, 150), (1_100, 1_250)] {
            var elapsed = Duration.zero
            var decisions = [Duration]()
            var events = [Playback.Observation]()
            await Playback.observe(
                since: boundary, switchDepth: false,
                currentTrack: { .playing(elapsed < .milliseconds(ready) ? 44_100 : 96_000) },
                latestReport: { _ in XCTFail("Direct rate was available"); return nil },
                waitUntil: { elapsed = $0 },
                publish: {
                    decisions.append(elapsed)
                    events.append($0)
                }
            )
            XCTAssertEqual(decisions, [.zero, .milliseconds(expected)])
            XCTAssertEqual(events, [.format(.init(rate: 44_100)), .format(.init(rate: 96_000))])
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
                XCTAssertEqual(elapsed, .zero)
                events.append($0)
            }
        )
        XCTAssertEqual(events, [.format(.init(rate: 48_000))])
    }

    func testDownshiftAtZeroWaitsForMovementOrTheBoundedProbe() async {
        for (movingAt, expected) in [(0, 0), (90, 150), (325, 350), (810, 850), (925, 950),
                                     (993, 1_050), (1_090, 1_150), (1_320, 1_350), (1_420, 1_450),
                                     (3_000, 1_600)] {
            var elapsed = Duration.zero
            var decisions = [Duration]()
            await Playback.observe(
                since: boundary, switchDepth: false,
                currentTrack: { elapsed < .milliseconds(movingAt) ? .provisional(44_100) : .playing(44_100) },
                latestReport: { _ in XCTFail("Unexpected fallback"); return nil },
                waitUntil: { elapsed = $0 },
                publish: {
                    XCTAssertEqual($0, .format(.init(rate: 44_100)))
                    decisions.append(elapsed)
                }
            )
            XCTAssertEqual(decisions, [.milliseconds(expected)])
        }
    }

    func testExtraChecksStopWhenTheRateSettles() async {
        for provisional in [true, false] {
            var elapsed = Duration.zero
            var extra = [Duration]()
            await Playback.observe(
                since: boundary, switchDepth: false,
                currentTrack: {
                    if provisional && elapsed < .seconds(1) { return .provisional(44_100) }
                    return .playing(44_100)
                },
                latestReport: { _ in XCTFail("Unexpected fallback"); return nil },
                waitUntil: { offset in
                    elapsed = offset
                    if [.milliseconds(350), .milliseconds(950), .milliseconds(1_050), .milliseconds(1_150),
                        .milliseconds(1_350), .milliseconds(1_450)].contains(offset) {
                        extra.append(offset)
                    }
                },
                publish: { _ in }
            )
            XCTAssertEqual(extra, provisional ? [.milliseconds(350), .milliseconds(950), .milliseconds(1_050)] : [])
        }
    }

    func testProvisionalRateCannotOutliveTheTrackOrReplaceAMissingReading() async {
        for skipped in [true, false] {
            var elapsed = Duration.zero
            var events = [Playback.Observation]()
            await Playback.observe(
                since: boundary, switchDepth: false,
                currentTrack: { elapsed < .milliseconds(1_600) ? .provisional(44_100) : .unavailable },
                latestReport: { _ in nil },
                isCurrent: { !skipped || elapsed < .milliseconds(1_600) },
                waitUntil: { elapsed = $0 },
                publish: { events.append($0) }
            )
            XCTAssertEqual(events, skipped ? [] : [.unavailable])
        }
    }

    func testDepthSwitchingWaitsForTheSettledRate() async {
        let placeholder = PlaybackReport(date: boundary, message:
            "fpfs_ReportAudioPlaybackThroughFigLog: [Rendition Lossless] [SampleRate 44100] [BitDepth 16]")
        XCTAssertNil(Playback.resolve(.provisional(44_100), report: placeholder, since: boundary))

        var elapsed = Duration.zero
        var events = [Playback.Observation]()
        await Playback.observe(
            since: boundary, switchDepth: true,
            currentTrack: { elapsed < .milliseconds(1_250) ? .provisional(44_100) : .playing(96_000) },
            latestReport: { date in
                XCTAssertGreaterThanOrEqual(elapsed, .milliseconds(1_250))
                return PlaybackReport(date: date.addingTimeInterval(1.25), message:
                    "fpfs_ReportAudioPlaybackThroughFigLog: [Rendition Lossless] [SampleRate 96000] [BitDepth 24]")
            },
            waitUntil: { elapsed = $0 },
            publish: { events.append($0) }
        )
        XCTAssertEqual(events, [.format(.init(rate: 96_000, bits: 24))])
    }

    func testEndOfSongWaitIsBoundedEvenAtTheLastProbe() async {
        for start in [2_800, 24_000] {
            let deadline = Duration.milliseconds(start + 3_500)
            var elapsed = Duration.zero
            var decisions = [Duration]()
            await Playback.observe(
                since: boundary, switchDepth: false,
                currentTrack: {
                    if elapsed < .milliseconds(start) { return .playing(96_000) }
                    return .nearEnd(44_100)
                },
                latestReport: { _ in XCTFail("Unexpected fallback"); return nil },
                waitUntil: { offset in
                    XCTAssertGreaterThanOrEqual(offset, elapsed)
                    if elapsed == .milliseconds(start) { XCTAssertEqual(offset, deadline) }
                    elapsed = offset
                },
                publish: {
                    XCTAssertEqual($0, .format(.init(rate: decisions.isEmpty ? 96_000 : 44_100)))
                    decisions.append(elapsed)
                }
            )
            XCTAssertEqual(decisions, [.zero, deadline])
        }
    }

    func testEndOfSongWaitUsesOnlyFreshEvidence() async {
        let old = PlaybackReport(date: boundary, message:
            "fpfs_ReportAudioPlaybackThroughFigLog: [Rendition Lossless] [SampleRate 44100] [BitDepth 16]")
        XCTAssertNil(Playback.resolve(.nearEnd(44_100), report: old, since: boundary))
        for fresh in [MusicReply.playing(96_000), .playing(48_000), .unavailable, .idle] {
            var elapsed = Duration.zero
            var events = [Playback.Observation]()
            await Playback.observe(
                since: boundary, switchDepth: false,
                currentTrack: {
                    if elapsed < .milliseconds(2_800) { return .playing(96_000) }
                    if elapsed == .milliseconds(2_800) { return .nearEnd(44_100) }
                    return fresh
                },
                latestReport: { _ in old },
                waitUntil: { elapsed = $0 }, publish: { events.append($0) }
            )
            var expected = [Playback.Observation.format(.init(rate: 96_000))]
            if fresh == .playing(48_000) { expected.append(.format(.init(rate: 48_000))) }
            if fresh == .idle { expected.append(.idle) }
            XCTAssertEqual(events, expected)
        }
    }

    func testEndOfSongWaitIsScopedToTheCurrentHighResolutionSong() async {
        for first in [Int?.none, 48_000] {
            var elapsed = Duration.zero
            var decisions = [Duration]()
            await Playback.observe(
                since: boundary, switchDepth: false,
                currentTrack: {
                    if let first, elapsed == .zero { return .playing(first) }
                    return .nearEnd(44_100)
                },
                latestReport: { _ in XCTFail("Unexpected fallback"); return nil },
                waitUntil: { elapsed = $0 },
                publish: { if $0 == .format(.init(rate: 44_100)) { decisions.append(elapsed) } }
            )
            XCTAssertEqual(decisions, [first == nil ? .zero : .milliseconds(150)])
        }
    }

    func testEndOfSongWaitDiscardsOldDepthReport() async {
        let firstDecision = AsyncStream<Void>.makeStream()
        let recheck = AsyncStream<Void>.makeStream()
        let timeout = Task {
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            XCTFail("The end-of-song check waited on a log search")
            firstDecision.continuation.finish()
            recheck.continuation.finish()
        }
        defer { timeout.cancel() }
        var elapsed = Duration.zero
        var events = [Playback.Observation]()
        await Playback.observe(
            since: boundary, switchDepth: true,
            currentTrack: {
                if elapsed == .zero { return .playing(96_000) }
                if elapsed == .milliseconds(150) { return .playing(nil) }
                return .nearEnd(44_100)
            },
            latestReport: { date in
                if events.isEmpty {
                    return PlaybackReport(date: date, message:
                        "fpfs_ReportAudioPlaybackThroughFigLog: [Rendition Lossless] [SampleRate 96000] [BitDepth 24]")
                }
                // This search can finish while the end-of-song timer is pending.
                for await _ in recheck.stream {}
                return PlaybackReport(date: date.addingTimeInterval(0.15), message:
                    "fpfs_ReportAudioPlaybackThroughFigLog: [Rendition Lossless] [SampleRate 44100] [BitDepth 16]")
            },
            waitUntil: { offset in
                if offset == .milliseconds(150) { for await _ in firstDecision.stream {} }
                elapsed = offset
                if offset == .milliseconds(3_850) { recheck.continuation.finish() }
            },
            publish: {
                events.append($0)
                firstDecision.continuation.finish()
            }
        )
        XCTAssertEqual(events, [.format(.init(rate: 96_000, bits: 24)), .format(.init(rate: 44_100))])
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

    func testPauseOrSkipDuringLateUpgradeStopsFurtherChecks() async {
        for paused in [true, false] {
            var elapsed = Duration.zero
            var current = true
            var events = [Playback.Observation]()
            await Playback.observe(
                since: boundary, switchDepth: false,
                currentTrack: {
                    if elapsed <= .seconds(8) { return .playing(48_000) }
                    if paused { return .idle }
                    current = false
                    return .playing(96_000)
                },
                latestReport: { _ in nil }, isCurrent: { current },
                waitUntil: { elapsed = $0 }, publish: { events.append($0) }
            )
            XCTAssertEqual(elapsed, .milliseconds(9_500))
            let initial = Playback.Observation.format(.init(rate: 48_000))
            XCTAssertEqual(events, paused ? [initial, .idle] : [initial])
        }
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

    func testEmptySearchOverlappingFinalCheckStillLooksForLatePlayback() async {
        let lastCheck = AsyncStream<Void>.makeStream()
        let timeout = Task {
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            XCTFail("Never reached the final Music check")
            lastCheck.continuation.finish()
        }
        defer { timeout.cancel() }
        var elapsed = Duration.zero
        var searches = 0
        var events = [Playback.Observation]()
        await Playback.observe(
            since: boundary, switchDepth: false,
            currentTrack: {
                if elapsed == .seconds(24) { lastCheck.continuation.finish() }
                return .unavailable
            },
            latestReport: { date in
                searches += 1
                if searches == 1 {
                    for await _ in lastCheck.stream {}
                    return nil
                }
                XCTAssertEqual(elapsed, .seconds(24))
                return PlaybackReport(date: date.addingTimeInterval(23.9), message:
                    "fpfs_ReportAudioPlaybackThroughFigLog: [Rendition Lossless] [SampleRate 44100]")
            },
            waitUntil: { elapsed = $0 }, publish: { events.append($0) }
        )
        XCTAssertEqual(searches, 2)
        XCTAssertEqual(events, [.format(.init(rate: 44_100))])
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

    func testDepthModeSkipsRedundantReportSearchesOnceRateAndDepthAreConfirmed() async {
        // 1. Steady 96 kHz / 24-bit track: searches once instead of on every recheck probe.
        var steadySearches = 0
        var steadyEvents = [Playback.Observation]()
        let steadyConfirmed = AsyncStream<Void>.makeStream()
        await Playback.observe(
            since: boundary, switchDepth: true,
            currentTrack: { .playing(96_000) },
            latestReport: { date in
                steadySearches += 1
                return PlaybackReport(date: date, message:
                    "fpfs_ReportAudioPlaybackThroughFigLog: [Rendition Lossless] [SampleRate 96000] [BitDepth 24]")
            },
            waitUntil: { offset in
                if offset > .zero { for await _ in steadyConfirmed.stream {} }
            },
            publish: {
                steadyEvents.append($0)
                steadyConfirmed.continuation.finish()
            }
        )
        XCTAssertEqual(steadySearches, 1)
        XCTAssertEqual(steadyEvents, [.format(.init(rate: 96_000, bits: 24))])

        // 2. Rate upgrade from 48 kHz / 16-bit to 96 kHz / 24-bit searches again for the new rate.
        var elapsed = Duration.zero
        var upgradeSearches = 0
        var upgradeEvents = [Playback.Observation]()
        let firstConfirmed = AsyncStream<Void>.makeStream()
        let secondConfirmed = AsyncStream<Void>.makeStream()
        await Playback.observe(
            since: boundary, switchDepth: true,
            currentTrack: { .playing(elapsed < .milliseconds(9_500) ? 48_000 : 96_000) },
            latestReport: { date in
                upgradeSearches += 1
                let upgraded = elapsed >= .milliseconds(9_500)
                let rate = upgraded ? 96_000 : 48_000
                let bits = upgraded ? 24 : 16
                return PlaybackReport(date: date.addingTimeInterval(upgraded ? 9.5 : 0.05), message:
                    "fpfs_ReportAudioPlaybackThroughFigLog: [Rendition Lossless] [SampleRate \(rate)] [BitDepth \(bits)]")
            },
            waitUntil: { offset in
                if offset > .zero { for await _ in firstConfirmed.stream {} }
                if offset > .milliseconds(9_500) { for await _ in secondConfirmed.stream {} }
                elapsed = offset
            },
            publish: {
                upgradeEvents.append($0)
                if upgradeEvents.count == 1 { firstConfirmed.continuation.finish() }
                if upgradeEvents.count == 2 { secondConfirmed.continuation.finish() }
            }
        )
        XCTAssertEqual(upgradeSearches, 2)
        XCTAssertEqual(upgradeEvents, [.format(.init(rate: 48_000, bits: 16)),
                                       .format(.init(rate: 96_000, bits: 24))])

        // 3. Stereo (no report) upgrading to lossless at the same rate keeps searching until depth arrives, then stops.
        var stereoElapsed = Duration.zero
        var stereoSearchTimes = [Duration]()
        var stereoEvents = [Playback.Observation]()
        let stereoUpgraded = AsyncStream<Void>.makeStream()
        await Playback.observe(
            since: boundary, switchDepth: true,
            currentTrack: { .playing(48_000) },
            latestReport: { date in
                stereoSearchTimes.append(stereoElapsed)
                guard stereoElapsed >= .milliseconds(5_900) else { return nil }
                return PlaybackReport(date: date.addingTimeInterval(5.9), message:
                    "fpfs_ReportAudioPlaybackThroughFigLog: [Rendition Lossless] [SampleRate 48000] [BitDepth 24]")
            },
            waitUntil: { offset in
                if offset > .milliseconds(5_900) { for await _ in stereoUpgraded.stream {} }
                stereoElapsed = offset
            },
            publish: {
                stereoEvents.append($0)
                if case .format(let format) = $0, format.bits != nil {
                    stereoUpgraded.continuation.finish()
                }
            }
        )
        XCTAssertEqual(stereoEvents, [.format(.init(rate: 48_000)),
                                      .format(.init(rate: 48_000, bits: 24))])
        XCTAssertTrue(stereoSearchTimes.contains(.milliseconds(5_900)))
        XCTAssertTrue(stereoSearchTimes.allSatisfy { $0 <= .milliseconds(5_900) })
    }

    func testRetryAccessPreservesExistingStateWhenStillDeniedAndPublishesWhenAllowed() async {
        // Still denied with an active fallback report: never queries track or wipes source.
        var deniedEvents = [Playback.Observation]()
        await Playback.retryAccess(
            preservingExistingState: true,
            checkAccess: { .denied },
            currentTrack: { XCTFail("Should not read track while denied"); return .unavailable },
            publish: { deniedEvents.append($0) }
        )
        XCTAssertTrue(deniedEvents.isEmpty)

        // Allowed after re-enabling Music: immediately publishes live direct rate.
        var allowedEvents = [Playback.Observation]()
        await Playback.retryAccess(
            preservingExistingState: true,
            checkAccess: { .allowed },
            currentTrack: { .playing(96_000) },
            publish: { allowedEvents.append($0) }
        )
        XCTAssertEqual(allowedEvents, [.format(.init(rate: 96_000))])

        // Allowed while Music is paused: publishes idle.
        var idleEvents = [Playback.Observation]()
        await Playback.retryAccess(
            preservingExistingState: true,
            checkAccess: { .allowed },
            currentTrack: { .idle },
            publish: { idleEvents.append($0) }
        )
        XCTAssertEqual(idleEvents, [.idle])

        // Allowed but track temporarily has no rate: preserves active fallback reading.
        for reply in [MusicReply.playing(nil), .unavailable, .provisional(44_100)] {
            var events = [Playback.Observation]()
            await Playback.retryAccess(
                preservingExistingState: true,
                checkAccess: { .allowed },
                currentTrack: { reply },
                publish: { events.append($0) }
            )
            XCTAssertTrue(events.isEmpty)
        }

        // Without an existing reading, denial still publishes unavailable.
        var noFallbackEvents = [Playback.Observation]()
        await Playback.retryAccess(
            preservingExistingState: false,
            checkAccess: { .denied },
            currentTrack: { XCTFail("Should not read track while denied"); return .unavailable },
            publish: { noFallbackEvents.append($0) }
        )
        XCTAssertEqual(noFallbackEvents, [.unavailable])

        // Music quitting during the permission check discards the result.
        var running = true
        var quitEvents = [Playback.Observation]()
        await Playback.retryAccess(
            preservingExistingState: true,
            checkAccess: { running = false; return .allowed },
            currentTrack: { XCTFail("Should not read terminated Music"); return .playing(48_000) },
            isCurrent: { running },
            publish: { quitEvents.append($0) }
        )
        XCTAssertTrue(quitEvents.isEmpty)
    }
}

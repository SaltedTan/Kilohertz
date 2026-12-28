import XCTest
@testable import Switching

final class SwitchingTests: XCTestCase {
    private let boundary = Date(timeIntervalSince1970: 10)
    private let headphones = [44_100, 48_000, 88_200, 96_000]

    private func report(_ hz: Int, bits: Int = 24, delay: TimeInterval = 0) -> PlaybackReport? {
        PlaybackReport(date: boundary.addingTimeInterval(delay), message:
            "<<<< FigStreamPlayer >>>> fpfs_ReportAudioPlaybackThroughFigLog: [QE Critical] " +
            "[AudioFormat qlac is  decodable] [Rendition Lossless] [SampleRate \(hz)] " +
            "[BitDepth \(bits)] [Immersive rendering no]")
    }

    private func plan(_ hz: Int, from output: Int, supported: [Int]? = nil,
                      preferFamily: Bool = true) -> OutputPlan {
        OutputPlan.choose(source: .init(rate: hz), output: .init(rate: output),
                          supported: supported ?? headphones, preferFamily: preferFamily)
    }

    func testSingleAlbumAndReplay() throws {
        var deviceRate = 44_100
        for hz in [48_000, 44_100, 44_100, 48_000] {
            // Music reports real playback without an sdFormatID, sdBitDepth or title.
            let source = try XCTUnwrap(Playback.resolve(.playing(nil), report: report(hz), since: boundary))
            XCTAssertEqual(source, AudioFormat(rate: hz, bits: 24))
            let action = plan(source.rate, from: deviceRate)
            XCTAssertEqual(action, hz == deviceRate ? .unchanged : .nominal(hz))
            if case .nominal(let rate) = action { deviceRate = rate }
            XCTAssertEqual(deviceRate, hz)
        }
    }

    func testPlayerWinsOverConflictingLogAndDoesNotInheritDepth() {
        let result = Playback.resolve(.playing(48_000), report: report(44_100), since: boundary)
        XCTAssertEqual(result, AudioFormat(rate: 48_000))
    }

    func testSkipOrResumeCannotReuseEarlierFormat() {
        let earlier = report(48_000, delay: -0.01)
        XCTAssertNil(Playback.resolve(.unavailable, report: earlier, since: boundary))
        XCTAssertNil(Playback.resolve(.playing(nil), report: earlier, since: nil))
        XCTAssertEqual(Playback.resolve(.playing(44_100), report: earlier, since: boundary),
                       AudioFormat(rate: 44_100))
    }

    func testStoppedPlayerWinsOverRecentPlayback() {
        XCTAssertNil(Playback.resolve(.idle, report: report(48_000), since: boundary))
    }

    func testInactiveSourcesAndPreloadsNeverChooseRate() {
        for message in [
            "play> cm>> mediaFormatinfo '<private>' , asbdFormatID = qlac, lossless, asbdSampleRate = 44.1 kHz",
            "ACAppleLosslessDecoder.cpp: Input format: 2 ch, 48000 Hz, alac",
            "fpfs_StartTrackPlaying: [AudioGroup audio-alac-stereo-96000-24]",
            "fpfs_ReportAudioPlaybackThroughFigLog: [Rendition Stereo] [SampleRate 48000] [BitDepth 0]",
            "fpfs_ReportAudioPlaybackThroughFigLog: [Rendition Lossless] [SampleRate 48000] [Immersive rendering yes]",
            "fpfs_ReportAudioPlaybackThroughFigLog: [Rendition Lossless] [SampleRate -1]"
        ] {
            let entry = PlaybackReport(date: boundary, message: message)
            XCTAssertNil(Playback.resolve(.unavailable, report: entry, since: boundary), message)
        }
    }

    func testScriptReplyValidation() {
        XCTAssertEqual(MusicReply("44100\n"), .playing(44_100))
        XCTAssertEqual(MusicReply("idle"), .idle)
        XCTAssertEqual(MusicReply("unknown"), .playing(nil))
        XCTAssertEqual(MusicReply("0"), .playing(nil))
        for bad in ["", "NaN", "-44100", "44.1", "2000000", "denied"] {
            XCTAssertEqual(MusicReply(bad), .unavailable)
        }
    }

    func testMissingDepthDoesNotBlockMatching() {
        XCTAssertEqual(report(96_000, bits: 0)?.format, .init(rate: 96_000))
        XCTAssertEqual(Playback.resolve(.playing(96_000), report: nil, since: nil),
                       AudioFormat(rate: 96_000))
    }

    func testRateFamilyAndUnsupportedOutput() {
        XCTAssertEqual(plan(176_400, from: 48_000, supported: [44_100, 48_000, 96_000]), .nominal(44_100))
        XCTAssertEqual(plan(176_400, from: 48_000, preferFamily: false), .nominal(96_000))
        XCTAssertEqual(plan(192_000, from: 44_100), .nominal(96_000))
        XCTAssertEqual(plan(44_100, from: 48_000, supported: [48_000]), .unchanged)
        XCTAssertEqual(plan(48_000, from: 44_100, supported: []), .unsupported)
    }

    func testDepthChoiceRespectsTargetRateAndContainerSize() {
        let source = AudioFormat(rate: 48_000, bits: 24)
        let output = AudioFormat(rate: 44_100, bits: 24)
        let formats = [output, AudioFormat(rate: 48_000, bits: 16), AudioFormat(rate: 48_000, bits: 32)]
        XCTAssertEqual(OutputPlan.choose(source: source, output: output, supported: headphones,
                                        preferFamily: false, physicalFormats: formats), .physical(formats[2]))
        XCTAssertEqual(OutputPlan.choose(source: source, output: formats[2], supported: headphones,
                                        preferFamily: false, physicalFormats: formats), .unchanged)
        XCTAssertEqual(OutputPlan.choose(source: source, output: output, supported: headphones,
                                        preferFamily: false), .nominal(48_000))
    }
}

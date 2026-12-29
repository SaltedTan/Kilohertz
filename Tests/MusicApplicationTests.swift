import XCTest
@testable import Switching

@MainActor
final class MusicApplicationTests: XCTestCase {
    @MainActor private final class App {
        var running = true
    }

    func testEmptyApplicationListDuringTrackChangeKeepsLiveInstance() async {
        // Build 9 saw a Playing notification but an empty application list.
        // The previous track's NSRunningApplication was still alive.
        let lookup = MusicApplicationLookup<App>()
        let music = App()
        _ = await lookup.resolve(retryIfMissing: false, isRunning: { $0.running }, find: { music },
                                 wait: { _ in XCTFail("Unexpected startup retry") })
        let result = await lookup.resolve(
            retryIfMissing: true, isRunning: { $0.running },
            find: { XCTFail("A known, running instance needs no new lookup"); return nil },
            wait: { _ in XCTFail("A queued song should be checked immediately") }
        )
        XCTAssertTrue(result === music)
    }

    func testTerminatedInstanceIsDiscardedAndLookupRetries() async {
        let lookup = MusicApplicationLookup<App>()
        let old = App()
        old.running = false
        lookup.current = old
        let new = App()
        var delays = [Duration]()
        let result = await lookup.resolve(
            retryIfMissing: true, isRunning: { $0.running },
            find: { delays.isEmpty ? old : (delays.count == 1 ? nil : new) },
            wait: { delays.append($0) }
        )
        XCTAssertEqual(delays, [.milliseconds(100), .milliseconds(300)])
        XCTAssertTrue(result === new)
        XCTAssertTrue(lookup.current === new)
    }

    func testCancelledRetryCannotOverwriteNewLaunch() async {
        let lookup = MusicApplicationLookup<App>()
        let new = App()
        var attempts = 0
        let task = Task { @MainActor in
            await lookup.resolve(
                retryIfMissing: true, isRunning: { $0.running },
                find: { attempts += 1; return attempts == 1 ? nil : App() },
                wait: { _ in
                    lookup.current = new
                    withUnsafeCurrentTask { $0?.cancel() }
                }
            )
        }
        let result = await task.value
        XCTAssertNil(result)
        XCTAssertEqual(attempts, 1)
        XCTAssertTrue(lookup.current === new)
    }

    func testMissingAppRetriesForPlaybackAndWakeButNotStartup() async {
        let lookup = MusicApplicationLookup<App>()
        for retry in [false, true] {
            var attempts = 0
            var elapsed = Duration.zero
            let result = await lookup.resolve(
                retryIfMissing: retry, isRunning: { $0.running },
                find: { attempts += 1; return nil },
                wait: { elapsed += $0 }
            )
            XCTAssertNil(result)
            XCTAssertEqual(attempts, retry ? 5 : 1)
            XCTAssertEqual(elapsed, retry ? .milliseconds(2_800) : .zero)
        }
    }
}

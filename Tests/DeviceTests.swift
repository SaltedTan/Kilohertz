import XCTest
@testable import Switching

final class DeviceTests: XCTestCase {
    @MainActor
    func testWaitsForHardwareAndReadsBackActualBitDepth() async {
        var writes = [AudioFormat]()
        var responses = [AudioFormat(rate: 48_000), AudioFormat(rate: 44_100, bits: 32)]
        let outcome = await OutputPlan.nominal(44_100).execute(
            allowed: { true },
            write: { writes.append($0); return true },
            read: { responses.removeFirst() },
            delays: [.zero, .zero]
        )
        XCTAssertEqual(writes, [AudioFormat(rate: 44_100)])
        XCTAssertEqual(outcome, .verified(AudioFormat(rate: 44_100, bits: 32)))
    }

    @MainActor
    func testMonitorOnlyAndUnchangedHaveNoSideEffects() async {
        for plan in [OutputPlan.nominal(48_000), .unchanged] {
            let outcome = await plan.execute(
                allowed: { plan == .unchanged },
                write: { _ in XCTFail("Unexpected write"); return false },
                read: { XCTFail("Unexpected verification"); return nil }
            )
            XCTAssertEqual(outcome, .skipped)
        }
    }

    @MainActor
    func testFailedOrUnconfirmedChangesNeverReportSuccess() async {
        let rejected = await OutputPlan.nominal(48_000).execute(
            allowed: { true }, write: { _ in false }, read: { nil }
        )
        XCTAssertEqual(rejected, .rejected)
        let wrongDepth = await OutputPlan.physical(.init(rate: 48_000, bits: 24)).execute(
            allowed: { true }, write: { _ in true }, read: { .init(rate: 48_000, bits: 16) },
            delays: [.zero]
        )
        XCTAssertEqual(wrongDepth, .unconfirmed)
    }

    @MainActor
    func testCancelledTransitionCannotWriteToDevice() async {
        let task = Task { @MainActor in
            await OutputPlan.nominal(48_000).execute(
                allowed: { true },
                write: { _ in XCTFail("Stale operation wrote to the device"); return false },
                read: { nil }
            )
        }
        task.cancel()
        let result = await task.value
        XCTAssertEqual(result, .skipped)
    }

    @MainActor
    func testDisconnectDuringSwitchInvalidatesReadback() async {
        var connected = true
        let result = await OutputPlan.nominal(48_000).execute(
            allowed: { connected },
            write: { _ in connected = false; return true },
            read: { XCTFail("Reading a different output"); return nil },
            delays: [.zero]
        )
        XCTAssertEqual(result, .skipped)
    }
}

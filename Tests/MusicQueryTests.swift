import CoreServices
import XCTest
@testable import Switching

final class MusicQueryTests: XCTestCase {
    private typealias Descriptor = NSAppleEventDescriptor
    private let playing = Descriptor(enumCode: 0x6B505350) // kPSP

    private func reply(_ value: Descriptor? = nil, error: Int32? = nil) -> Descriptor {
        let event = Descriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEAnswer),
                               targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
                               transactionID: AETransactionID(kAnyTransactionID))
        if let value { event.setParam(value, forKeyword: AEKeyword(keyDirectObject)) }
        if let error { event.setParam(.init(int32: error), forKeyword: AEKeyword(keyErrorNumber)) }
        return event
    }

    func testReadsStateThenSampleRateOfCurrentTrackOnSameProcess() {
        let pid: pid_t = 1234
        let address = Descriptor(processIdentifier: pid)
        var timeouts = [TimeInterval]()
        func send(_ event: Descriptor, timeout: TimeInterval) throws -> Descriptor {
            XCTAssertEqual(event.eventClass, AEEventClass(kAECoreSuite))
            XCTAssertEqual(event.eventID, AEEventID(kAEGetData))
            let target = event.attributeDescriptor(forKeyword: AEKeyword(keyAddressAttr))
            XCTAssertEqual(target?.descriptorType, address.descriptorType)
            XCTAssertEqual(target?.data, address.data)
            let spec = try XCTUnwrap(event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject)))
            XCTAssertEqual(spec.descriptorType, DescType(typeObjectSpecifier))
            let key = spec.forKeyword(AEKeyword(keyAEKeyData))?.typeCodeValue
            let container = try XCTUnwrap(spec.forKeyword(AEKeyword(keyAEContainer)))
            timeouts.append(timeout)
            if timeouts.count == 1 {
                XCTAssertEqual(key, 0x70506C53) // pPlS
                XCTAssertEqual(container.descriptorType, DescType(typeNull))
                return reply(playing)
            }
            XCTAssertEqual(key, 0x70535274) // pSRt
            XCTAssertEqual(container.forKeyword(AEKeyword(keyAEKeyData))?.typeCodeValue,
                           0x7054726B) // pTrk
            return reply(.init(int32: 96_000))
        }
        XCTAssertEqual(MusicQuery.currentTrack(pid: pid, send: send), .playing(96_000))
        XCTAssertEqual(timeouts.count, 2)
        XCTAssertTrue(timeouts.allSatisfy { $0 > 0 && $0 <= 2 })
        XCTAssertEqual(timeouts, timeouts.sorted(by: >))
    }

    func testPausedAndStoppedNeverReadTheSelectedTracksRate() {
        for state: OSType in [0x6B505370, 0x6B505353] { // kPSp, kPSS
            var requests = 0
            let result = MusicQuery.currentTrack(pid: 1234) { _, _ in
                requests += 1
                return reply(.init(enumCode: state))
            }
            XCTAssertEqual(result, .idle)
            XCTAssertEqual(requests, 1)
        }
    }

    func testOnlyChecksPositionForPotentialHighResolutionDownshift() {
        let cases: [(Int?, Int32)] = [(nil, 44_100), (44_100, 44_100), (48_000, 44_100),
                                     (44_100, 48_000), (96_000, 48_000), (96_000, 96_000)]
        for (output, rate) in cases {
            var calls = 0
            let result = MusicQuery.currentTrack(pid: 1234, switchingFrom: output) { _, _ in
                calls += 1
                return calls == 1 ? reply(playing) : reply(.init(int32: rate))
            }
            XCTAssertEqual(result, .playing(Int(rate)))
            XCTAssertEqual(calls, 2)
        }
    }

    func testOnlyAnExplicitZeroPositionMakesTheDownshiftProvisional() {
        func read(_ position: Descriptor) -> MusicReply {
            var calls = 0
            let result = MusicQuery.currentTrack(pid: 1234, switchingFrom: 96_000) { event, _ in
                calls += 1
                if calls == 1 { return reply(playing) }
                if calls == 2 { return reply(.init(int32: 44_100)) }
                let spec = try XCTUnwrap(event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject)))
                XCTAssertEqual(spec.forKeyword(AEKeyword(keyAEKeyData))?.typeCodeValue, 0x70506F73) // pPos
                XCTAssertEqual(spec.forKeyword(AEKeyword(keyAEContainer))?.descriptorType, DescType(typeNull))
                return position
            }
            XCTAssertEqual(calls, 3)
            return result
        }
        // Music 1.7.3 returns a single-precision position.
        let start = Descriptor(descriptorType: typeIEEE32BitFloatingPoint, data: Data(count: 4))
        XCTAssertEqual(read(reply(start)), .provisional(44_100))
        XCTAssertEqual(read(reply(.init(double: 0))), .provisional(44_100))
        XCTAssertEqual(read(reply(.init(double: -1))), .playing(44_100))
        XCTAssertEqual(read(reply(.init(string: "0"))), .playing(44_100))
        XCTAssertEqual(read(reply(.init(descriptorType: typeIEEE32BitFloatingPoint, data: Data()))), .playing(44_100))
        XCTAssertEqual(read(reply(error: -1712)), .playing(44_100))
    }

    func testPositionAdvanceUsesANewRateReadWithinTheSameDeadline() {
        func read(_ confirmation: Descriptor) -> MusicReply {
            var timeouts = [TimeInterval]()
            let result = MusicQuery.currentTrack(pid: 1234, switchingFrom: 96_000) { event, timeout in
                timeouts.append(timeout)
                switch timeouts.count {
                case 1: return reply(playing)
                case 2: return reply(.init(int32: 44_100))
                case 3: return reply(.init(double: 0.026))
                default:
                    let spec = try XCTUnwrap(event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject)))
                    XCTAssertEqual(spec.forKeyword(AEKeyword(keyAEKeyData))?.typeCodeValue, 0x70535274) // pSRt
                    return confirmation
                }
            }
            XCTAssertEqual(timeouts.count, 4)
            XCTAssertEqual(timeouts, timeouts.sorted(by: >))
            return result
        }
        XCTAssertEqual(read(reply(.init(int32: 44_100))), .playing(44_100))
        XCTAssertEqual(read(reply(.init(int32: 96_000))), .playing(96_000))
        XCTAssertEqual(read(reply(error: -1712)), .unavailable)
    }

    func testDurationOnlyMattersForAnEstablishedHighResolutionDownshift() {
        func read(_ position: Double, duration: Descriptor? = nil, source: Int? = 96_000,
                  confirmation: Int32 = 44_100) -> MusicReply {
            var timeouts = [TimeInterval]()
            let result = MusicQuery.currentTrack(pid: 1234, switchingFrom: 96_000, confirmedRate: source) { event, timeout in
                timeouts.append(timeout)
                switch timeouts.count {
                case 1: return reply(playing)
                case 2: return reply(.init(int32: 44_100))
                case 3: return reply(.init(double: position))
                case 4: return reply(.init(int32: confirmation))
                default:
                    let spec = try XCTUnwrap(event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject)))
                    XCTAssertEqual(spec.forKeyword(AEKeyword(keyAEKeyData))?.typeCodeValue, 0x70447572) // pDur
                    let track = try XCTUnwrap(spec.forKeyword(AEKeyword(keyAEContainer)))
                    XCTAssertEqual(track.forKeyword(AEKeyword(keyAEKeyData))?.typeCodeValue, 0x7054726B) // pTrk
                    return try XCTUnwrap(duration)
                }
            }
            XCTAssertEqual(timeouts.count, duration != nil ? 5 : (position == 0 ? 3 : 4))
            XCTAssertEqual(timeouts, timeouts.sorted(by: >))
            return result
        }

        // Music 1.7.3 returns the track duration as a single-precision real.
        let data = withUnsafeBytes(of: Float(120)) { Data($0) }
        let duration = reply(.init(descriptorType: typeIEEE32BitFloatingPoint, data: data))
        XCTAssertEqual(read(117, duration: duration), .nearEnd(44_100))
        XCTAssertEqual(read(120, duration: reply(.init(double: 120))), .nearEnd(44_100))
        XCTAssertEqual(read(116.99, duration: duration), .playing(44_100))
        XCTAssertEqual(read(121, duration: duration), .playing(44_100))
        XCTAssertEqual(read(119, duration: reply(.init(double: .nan))), .playing(44_100))
        XCTAssertEqual(read(119, duration: reply(.init(string: "120"))), .playing(44_100))
        XCTAssertEqual(read(119, duration: reply(error: -1712)), .playing(44_100))
        XCTAssertEqual(read(119, source: nil), .playing(44_100))
        XCTAssertEqual(read(119, source: 48_000), .playing(44_100))
        XCTAssertEqual(read(119, confirmation: 96_000), .playing(96_000))
        XCTAssertEqual(read(0), .provisional(44_100))
    }

    func testMissingRateIsDistinctFromAnInvalidOrFailedRead() {
        func read(_ response: Descriptor) -> MusicReply {
            var calls = 0
            return MusicQuery.currentTrack(pid: 1234) { _, _ in
                calls += 1
                return calls == 1 ? reply(playing) : response
            }
        }
        XCTAssertEqual(read(reply(.init(int32: 0))), .playing(nil))
        XCTAssertEqual(read(reply(.init(typeCode: 0x6D736E67))), .playing(nil)) // msng
        XCTAssertEqual(read(reply(.init(int32: 48_000), error: 0)), .playing(48_000))
        XCTAssertEqual(read(reply(.init(int32: 48_000), error: -1743)), .unavailable)
        XCTAssertEqual(read(reply(.init(string: "44100"))), .unavailable)
        XCTAssertEqual(read(reply(.init(descriptorType: DescType(typeSInt32), data: Data([1])))), .unavailable)
        XCTAssertEqual(read(reply(.init(int32: -1))), .unavailable)
        XCTAssertEqual(read(reply()), .unavailable)
    }

    func testNoTargetOrFailedStateReadCannotSupplyARate() {
        XCTAssertEqual(MusicQuery.currentTrack(pid: 0) { _, _ in
            XCTFail("No running Music process")
            return reply()
        }, .unavailable)
        XCTAssertEqual(MusicQuery.currentTrack(pid: 1234) { _, _ in
            throw NSError(domain: NSOSStatusErrorDomain, code: -1712)
        }, .unavailable)
        XCTAssertEqual(MusicQuery.currentTrack(pid: 1234) { _, _ in
            reply(.init(int32: 44_100))
        }, .unavailable)
    }

    @MainActor
    func testCancellationDuringStateReadSkipsRateRead() async {
        let task = Task {
            var calls = 0
            let result = MusicQuery.currentTrack(pid: 1234) { _, _ in
                calls += 1
                withUnsafeCurrentTask { $0?.cancel() }
                return self.reply(self.playing)
            }
            XCTAssertEqual(calls, 1)
            XCTAssertEqual(result, .unavailable)
        }
        await task.value
    }
}

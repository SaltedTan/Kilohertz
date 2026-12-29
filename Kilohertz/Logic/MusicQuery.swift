import CoreServices
import Foundation
#if KILOHERTZ_TIMING
import OSLog
#endif

// Opt-in traces share a monotonic clock with the playback runner. A task
// identifier separates overlapping checks without recording song information.
enum MusicTiming {
    #if KILOHERTZ_TIMING
    private static let log = Logger(subsystem: "io.github.saltedtan.kilohertz", category: "MusicTiming")
    #endif

    static func mark(_ stage: StaticString, _ property: String = "") {
        #if KILOHERTZ_TIMING
        let tick = DispatchTime.now().uptimeNanoseconds
        let task = withUnsafeCurrentTask { $0?.hashValue ?? 0 }
        let name = String(describing: stage) + property
        log.info("Timing \(tick) \(task) \(name, privacy: .public)")
        #endif
    }
}

// Use Music's scripting dictionary directly. Target the same running process
// as the permission check so a query cannot launch Music or follow a relaunch.
enum MusicQuery {
    typealias Descriptor = NSAppleEventDescriptor

    private static func code(_ name: String) -> OSType {
        name.utf8.reduce(0) { ($0 << 8) | OSType($1) }
    }

    private static func property(_ name: String, of container: Descriptor = .null()) -> Descriptor? {
        let spec = Descriptor.record()
        spec.setDescriptor(.init(typeCode: OSType(typeProperty)), forKeyword: AEKeyword(keyAEDesiredClass))
        spec.setDescriptor(.init(enumCode: OSType(formPropertyID)), forKeyword: AEKeyword(keyAEKeyForm))
        spec.setDescriptor(.init(typeCode: code(name)), forKeyword: AEKeyword(keyAEKeyData))
        spec.setDescriptor(container, forKeyword: AEKeyword(keyAEContainer))
        return spec.coerce(toDescriptorType: DescType(typeObjectSpecifier))
    }

    static func currentTrack(
        pid: pid_t,
        switchingFrom outputRate: Int? = nil,
        confirmedRate: Int? = nil,
        send: (Descriptor, TimeInterval) throws -> Descriptor = { event, timeout in
            try event.sendEvent(options: [.waitForReply, .neverInteract], timeout: timeout)
        }
    ) -> MusicReply {
        guard pid > 0, !Task.isCancelled else { return .unavailable }
        let target = Descriptor(processIdentifier: pid)
        let deadline = ContinuousClock.now + .seconds(2)

        func read(_ property: Descriptor, _ key: String) -> Descriptor? {
            let remaining = ContinuousClock.now.duration(to: deadline) / .seconds(1)
            guard !Task.isCancelled, remaining > 0 else { return nil }
            let event = Descriptor(eventClass: AEEventClass(kAECoreSuite), eventID: AEEventID(kAEGetData),
                                   targetDescriptor: target, returnID: AEReturnID(kAutoGenerateReturnID),
                                   transactionID: AETransactionID(kAnyTransactionID))
            event.setParam(property, forKeyword: AEKeyword(keyDirectObject))
            MusicTiming.mark("send-", key)
            defer { MusicTiming.mark("recv-", key) }
            guard let reply = try? send(event, remaining), !Task.isCancelled,
                  ContinuousClock.now < deadline else { return nil }
            if let error = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber)),
               error.int32Value != noErr { return nil }
            return reply.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))
        }

        // A paused track can still expose its sample rate. Check player state first.
        guard let playerState = property("pPlS"), let state = read(playerState, "state"),
              state.descriptorType == typeEnumerated, state.data.count == MemoryLayout<OSType>.size
        else { return .unavailable }
        guard state.enumCodeValue == code("kPSP") else { return .idle }
        guard let track = property("pTrk"), let sampleRate = property("pSRt", of: track) else { return .unavailable }
        func readRate() -> MusicReply {
            guard let value = read(sampleRate, "rate") else { return .unavailable }
            if value.descriptorType == typeType, value.typeCodeValue == code("msng") { return .playing(nil) }
            guard value.descriptorType == typeSInt32, value.data.count == MemoryLayout<Int32>.size
            else { return .unavailable }
            return MusicReply(sampleRate: Int(value.int32Value))
        }

        func seconds(_ key: String, of container: Descriptor = .null()) -> Double? {
            guard let spec = property(key, of: container), let value = read(spec, key),
                  (value.descriptorType == typeIEEE32BitFloatingPoint && value.data.count == MemoryLayout<Float>.size ||
                   value.descriptorType == typeIEEE64BitFloatingPoint && value.data.count == MemoryLayout<Double>.size)
            else { return nil }
            let seconds = value.doubleValue
            return seconds.isFinite && seconds >= 0 ? seconds : nil
        }

        let first = readRate()
        // Music can report 44.1 kHz for a high-resolution stream before playback
        // starts. Only ask for the position on that potential downshift.
        guard let outputRate, outputRate > 48_000, first == .playing(44_100),
              let position = seconds("pPos") else { return first }
        if position == 0 { return .provisional(44_100) }
        // Playback may have started between the two reads. Confirm the rate
        // after observing progress, still within the original query deadline.
        let afterProgress = readRate()
        // A new player event clears the previous source. Only a recheck of an
        // established high-resolution stream needs the track's duration.
        guard afterProgress == first, let confirmedRate, confirmedRate > 48_000,
              let duration = seconds("pDur", of: track), (0...3).contains(duration - position)
        else { return afterProgress }
        return .nearEnd(44_100)
    }
}

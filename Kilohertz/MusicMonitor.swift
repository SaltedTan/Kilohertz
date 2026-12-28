import AppKit
import Combine
import CoreServices
import OSLog

private let log = Logger(subsystem: "io.github.saltedtan.kilohertz", category: "Playback")

// Query the player outside the UI thread. Serializing lookups also prevents
// concurrent Automation prompts during a burst of track notifications.
private actor MusicReader {
    // macOS can wait indefinitely for the user. Keep that wait off the main
    // thread and outside the short timeout for actual Music queries.
    func requestAccess(to pid: pid_t) -> MusicAccess {
        guard !Task.isCancelled else { return .notChecked }
        let target = NSAppleEventDescriptor(processIdentifier: pid)
        let status = AEDeterminePermissionToAutomateTarget(
            target.aeDesc, AEEventClass(kAECoreSuite), AEEventID(kAEGetData), true
        )
        log.info("Music Automation status=\(status)")
        switch status {
        case noErr: return .allowed
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(errAEEventWouldRequireUserConsent): return .needsConsent
        default: return .unavailable
        }
    }

    func currentTrack() -> MusicReply {
        guard !Task.isCancelled else { return .unavailable }
        let script = """
        if application id "com.apple.Music" is not running then return "idle"
        with timeout of 2 seconds
            tell application id "com.apple.Music"
                if player state is not playing then return "idle"
                set hz to sample rate of current track
                if hz is missing value then return "unknown"
                return hz as string
            end tell
        end timeout
        """
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return .unavailable }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return MusicReply(String(decoding: data, as: UTF8.self))
        } catch {
            return .unavailable
        }
    }

}

// A slow log query for a cancelled transition must not hold up direct Music reads.
private actor ReportReader {
    func latestReport(pid: pid_t, since: Date) -> PlaybackReport? {
        guard !Task.isCancelled else { return nil }
        return try? Console.reports(pid: pid, since: since).last
    }
}

@MainActor
final class MusicMonitor {
    private let reader = MusicReader()
    private let reports = ReportReader()
    private let applications = MusicApplicationLookup<NSRunningApplication>()
    private let output: OutputDevices
    private var subscriptions = Set<AnyCancellable>()
    private var pending: Task<Void, Never>?
    private var lastEvent: Date?

    private static var musicApplication: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music")
            .first { !$0.isTerminated }
    }

    static var musicPID: pid_t? { musicApplication?.processIdentifier }

    init(output: OutputDevices) {
        self.output = output
        DistributedNotificationCenter.default().publisher(for: .init("com.apple.Music.playerInfo"))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                self?.playerEvent(playing: note.userInfo?["Player State"] as? String == "Playing")
            }.store(in: &subscriptions)

        let workspace = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspace.publisher(for: event).receive(on: DispatchQueue.main)
                .sink { [weak self] note in
                    let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                    if let app, app.bundleIdentifier == "com.apple.Music" {
                        if event == NSWorkspace.didTerminateApplicationNotification {
                            if let current = self?.applications.current, current != app, !current.isTerminated { return }
                            self?.applications.current = nil
                            self?.playerEvent(playing: false)
                        } else {
                            self?.applications.current = app
                            self?.refresh()
                        }
                    } else if let id = app?.bundleIdentifier, OutputDevices.conflictingIDs.contains(id) {
                        self?.output.checkForConflict()
                        self?.refresh()
                    }
                }.store(in: &subscriptions)
        }
        workspace.publisher(for: NSWorkspace.didWakeNotification).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }.store(in: &subscriptions)
        refresh()
    }

    private func playerEvent(playing: Bool) {
        log.info("Player event, playing=\(playing)")
        let now = Date()
        let previous = lastEvent
        lastEvent = now
        guard playing else {
            pending?.cancel()
            output.updateSource(nil, status: .waitingForMusic)
            return
        }
        // Core Media can report playback just before the player notification.
        // Don't reach across a rapid skip to borrow an earlier format.
        let start = now.addingTimeInterval(-1.0)
        refresh(since: max(previous ?? start, start))
    }

    func refresh(since: Date? = nil) {
        let start = ContinuousClock.now
        pending?.cancel()
        output.updateSource(nil, status: .checkingMusic)
        pending = Task { [applications, output, reader, reports] in
            let instance = await applications.resolve(
                playing: since != nil, isRunning: { !$0.isTerminated },
                find: { Self.musicApplication },
                wait: { delay in
                    log.info("Music lookup missed during playback, retrying")
                    try await Task.sleep(for: delay)
                }
            )
            guard !Task.isCancelled else { return }
            guard let music = instance, !music.isTerminated else {
                log.info("No running Music application")
                output.updateSource(nil, status: .waitingForMusic)
                return
            }
            let pid = music.processIdentifier
            // Keep the short, timed checks responsive even when the menu is closed.
            let activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: "Match Music playback to the selected output"
            )
            defer { ProcessInfo.processInfo.endActivity(activity) }
            log.info("Starting Music checks, player event=\(since != nil)")
            await Playback.observe(
                since: since, switchDepth: output.switchDepth,
                requestAccess: {
                    guard output.readMusicDirectly else { return false }
                    let access = await reader.requestAccess(to: pid)
                    guard !Task.isCancelled, !music.isTerminated else { return false }
                    output.musicAccess = access
                    return access == .allowed
                },
                currentTrack: {
                    guard output.readMusicDirectly else { return .unavailable }
                    let reply = await reader.currentTrack()
                    log.info("Music reply \(String(describing: reply), privacy: .public), output=\(output.actual?.rate ?? 0) Hz")
                    return reply
                },
                latestReport: { boundary in
                    let report = await reports.latestReport(pid: pid, since: boundary)
                    log.info("Playback report=\(report?.format?.rate ?? 0) Hz")
                    return report
                },
                // Track this instance for the whole transition. A new launch or
                // player event cancels the task, even if a PID is reused.
                isCurrent: { !music.isTerminated }
            ) { observation in
                switch observation {
                case .format(let format):
                    let elapsed = Int(start.duration(to: .now) / .milliseconds(1))
                    log.info("Applying Music rate=\(format.rate) Hz after \(elapsed) ms")
                    output.updateSource(format, status: nil, detectionMS: elapsed)
                case .idle: output.updateSource(nil, status: .waitingForPlayback)
                case .unavailable:
                    output.updateSource(nil, status: output.readMusicDirectly ? .rateUnavailable : .waitingForReport)
                }
            }
            log.info("Finished Music checks, cancelled=\(Task.isCancelled), terminated=\(music.isTerminated)")
        }
    }
}

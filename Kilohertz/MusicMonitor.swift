import AppKit
import Combine

// Query the player outside the UI thread. Serializing lookups also prevents
// concurrent Automation prompts during a burst of track notifications.
private actor MusicReader {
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

    func latestReport(pid: pid_t, since: Date) -> PlaybackReport? {
        guard !Task.isCancelled else { return nil }
        return try? Console.reports(pid: pid, since: since).last
    }
}

@MainActor
final class MusicMonitor {
    private let reader = MusicReader()
    private let output: OutputDevices
    private var subscriptions = Set<AnyCancellable>()
    private var pending: Task<Void, Never>?
    private var lastEvent: Date?

    static var musicPID: pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music")
            .first?.processIdentifier
    }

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
                    if app?.bundleIdentifier == "com.apple.Music" {
                        if event == NSWorkspace.didTerminateApplicationNotification {
                            self?.playerEvent(playing: false)
                        } else {
                            self?.refresh()
                        }
                    } else if app?.bundleIdentifier == OutputDevices.upstreamID {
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
        let now = Date()
        let previous = lastEvent
        lastEvent = now
        guard playing else {
            pending?.cancel()
            output.updateSource(nil, status: "Waiting for Music")
            return
        }
        // Core Media can report playback just before the player notification.
        // Don't reach across a rapid skip to borrow an earlier format.
        let start = now.addingTimeInterval(-1.0)
        refresh(since: max(previous ?? start, start))
    }

    func refresh(since: Date? = nil) {
        pending?.cancel()
        guard let pid = Self.musicPID else {
            output.updateSource(nil, status: "Waiting for Music")
            return
        }
        output.updateSource(nil, status: "Checking Music…")
        pending = Task { [output, reader] in
            let delays = [150, 450, 1_000]
            for delay in delays {
                do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
                let reply = output.readMusicDirectly ? await reader.currentTrack() : .unavailable
                guard !Task.isCancelled, Self.musicPID == pid else { return }
                if reply == .idle {
                    if since != nil && delay != delays.last { continue }
                    output.updateSource(nil, status: "Waiting for playback")
                    return
                }
                var report: PlaybackReport?
                if let since, output.switchDepth || !reply.hasRate {
                    report = await reader.latestReport(pid: pid, since: since)
                }
                guard !Task.isCancelled, Self.musicPID == pid else { return }
                if let format = Playback.resolve(reply, report: report, since: since) {
                    output.updateSource(format, status: nil)
                    return
                }
                if reply == .unavailable && since == nil { break }
            }
            let message = output.readMusicDirectly
                ? "Rate unavailable · Check Music Automation access"
                : "Waiting for the next playback report"
            output.updateSource(nil, status: message)
        }
    }
}

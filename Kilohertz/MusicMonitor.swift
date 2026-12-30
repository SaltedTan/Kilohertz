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
    func requestAccess(to pid: pid_t, prompt: Bool) -> MusicAccess {
        guard !Task.isCancelled else { return .notChecked }
        MusicTiming.mark("auth-begin")
        let target = NSAppleEventDescriptor(processIdentifier: pid)
        let status = AEDeterminePermissionToAutomateTarget(
            target.aeDesc, AEEventClass(kAECoreSuite), AEEventID(kAEGetData), prompt
        )
        MusicTiming.mark("auth-done")
        log.info("Music Automation status=\(status)")
        switch status {
        case noErr: return .allowed
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(errAEEventWouldRequireUserConsent): return .needsConsent
        default: return .unavailable
        }
    }

    func currentTrack(pid: pid_t, switchingFrom outputRate: Int?, confirmedRate: Int?) -> MusicReply {
        MusicTiming.mark("actor")
        defer { MusicTiming.mark("done") }
        return MusicQuery.currentTrack(pid: pid, switchingFrom: outputRate, confirmedRate: confirmedRate)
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
    private enum Trigger: Equatable {
        case snapshot
        case wake
        case playing(since: Date)

        var boundary: Date? {
            if case .playing(let since) = self { return since }
            return nil
        }
    }

    private let reader = MusicReader()
    private let reports = ReportReader()
    private let applications = MusicApplicationLookup<NSRunningApplication>()
    private let output: OutputDevices
    private let welcome: WelcomeSession
    private var subscriptions = Set<AnyCancellable>()
    private var pending: Task<Void, Never>?
    private var accessRetry: Task<Void, Never>?
    private var pendingBoundary: Date?
    private var lastEvent: Date?

    private static var musicApplication: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music")
            .first { !$0.isTerminated }
    }

    static var musicPID: pid_t? { musicApplication?.processIdentifier }

    init(output: OutputDevices, welcome: WelcomeSession) {
        self.output = output
        self.welcome = welcome
        DistributedNotificationCenter.default().publisher(for: .init("com.apple.Music.playerInfo"))
            #if KILOHERTZ_TIMING
            .handleEvents(receiveOutput: { _ in MusicTiming.mark("receive") })
            #endif
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                MusicTiming.mark("delivered")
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
        // Finish cancelling work before the sleep notification returns. An
        // asynchronous dispatch could leave overdue timers queued ahead of it.
        for event in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification] {
            let token = workspace.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    if event == NSWorkspace.willSleepNotification {
                        self?.pending?.cancel()
                        self?.accessRetry?.cancel()
                        self?.output.setSleeping(true)
                    } else {
                        self?.check(.wake)
                    }
                }
            }
            AnyCancellable { workspace.removeObserver(token) }.store(in: &subscriptions)
        }
        refresh()
    }

    private func playerEvent(playing: Bool) {
        guard !output.isSleeping else { return }
        log.info("Player event, playing=\(playing)")
        let now = Date()
        let previous = lastEvent
        lastEvent = now
        guard playing else {
            pending?.cancel()
            accessRetry?.cancel()
            output.updateSource(nil, status: .waitingForMusic)
            return
        }
        // Core Media can report playback just before the player notification.
        // Don't reach across a rapid skip to borrow an earlier format.
        let start = now.addingTimeInterval(-1.0)
        check(.playing(since: max(previous ?? start, start)))
    }

    func refresh(userInitiated: Bool = false) {
        check(.snapshot, userInitiated: userInitiated)
    }

    func finishWelcome(continued: Bool) {
        guard welcome.finish(continued: continued, output: output) else { return }
        // If Music just started playing, keep the same report lookup and
        // buffering window available even if the user declines access.
        if output.status == .checkingMusic, let pendingBoundary {
            check(.playing(since: pendingBoundary), userInitiated: true)
        } else {
            refresh(userInitiated: true)
        }
    }

    func checkCurrentTrack() {
        guard output.canCheckCurrentTrack else { return }
        refresh(userInitiated: true)
    }

    func retryMusicAccess() {
        guard output.canRetryMusicAccess else { return }
        if output.source == nil && output.status != .checkingMusic {
            refresh(userInitiated: true)
            return
        }
        accessRetry?.cancel()
        output.setRetryingMusicAccess(true)
        let prompt = welcome.mayPrompt(onWake: false, userInitiated: true)
        let start = ContinuousClock.now
        accessRetry = Task { [applications, output, reader] in
            defer { output.setRetryingMusicAccess(false) }
            let instance = await applications.resolve(
                retryIfMissing: false, isRunning: { !$0.isTerminated },
                find: { Self.musicApplication }, wait: { _ in }
            )
            guard !Task.isCancelled else { return }
            guard let music = instance, !music.isTerminated else {
                if output.source == nil {
                    output.updateSource(nil, status: .waitingForMusic)
                }
                return
            }
            let pid = music.processIdentifier
            let activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: "Recheck Music Automation access"
            )
            defer { ProcessInfo.processInfo.endActivity(activity) }
            let preserving = output.source != nil || output.status == .checkingMusic
            var published = false
            await Playback.retryAccess(
                preservingExistingState: preserving,
                checkAccess: {
                    guard output.readMusicDirectly else { return .notChecked }
                    let access = await reader.requestAccess(to: pid, prompt: prompt)
                    guard !Task.isCancelled, !music.isTerminated else { return .notChecked }
                    if output.musicAccess != access { output.musicAccess = access }
                    return access
                },
                currentTrack: {
                    guard output.readMusicDirectly else { return .unavailable }
                    let reply = await reader.currentTrack(pid: pid, switchingFrom: nil,
                                                          confirmedRate: output.source?.rate)
                    log.info("Music reply \(String(describing: reply), privacy: .public), output=\(output.actual?.rate ?? 0) Hz")
                    return reply
                },
                isCurrent: { !music.isTerminated },
                publish: { observation in
                    published = true
                    self.pending?.cancel()
                    switch observation {
                    case .format(let format):
                        let elapsed = Int(start.duration(to: .now) / .milliseconds(1))
                        log.info("Applying Music rate=\(format.rate) Hz after \(elapsed) ms")
                        output.updateSource(format, status: nil, detectionMS: elapsed)
                    case .idle:
                        output.updateSource(nil, status: .waitingForPlayback)
                    case .unavailable:
                        output.updateSource(nil, status: output.readMusicDirectly ? .rateUnavailable : .waitingForReport)
                    }
                }
            )
            if !Task.isCancelled, !published, output.musicAccess == .allowed, output.source == nil {
                self.refresh(userInitiated: true)
            }
        }
    }

    private func check(_ trigger: Trigger, userInitiated: Bool = false) {
        guard trigger == .wake || !output.isSleeping else { return }
        let prompt = welcome.mayPrompt(onWake: trigger == .wake, userInitiated: userInitiated)
        let start = ContinuousClock.now
        pending?.cancel()
        accessRetry?.cancel()
        pendingBoundary = trigger.boundary
        if trigger == .wake {
            // Clamp the next player event's one-second lookback to this wake.
            lastEvent = Date()
            output.setSleeping(false)
        } else if case .playing = trigger {
            output.beginPlayingCheck()
        } else {
            output.updateSource(nil, status: .checkingMusic)
        }
        MusicTiming.mark("queued")
        pending = Task { [applications, output, reader, reports] in
            MusicTiming.mark("task")
            let instance = await applications.resolve(
                retryIfMissing: trigger != .snapshot, isRunning: { !$0.isTerminated },
                find: { Self.musicApplication },
                wait: { delay in
                    log.info("Music lookup missed, retrying")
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
            log.info("Starting Music checks, player event=\(trigger.boundary != nil), wake=\(trigger == .wake)")
            @MainActor func checkAccess() async -> MusicAccess {
                guard output.readMusicDirectly else { return .notChecked }
                MusicTiming.mark("permission")
                let access = await reader.requestAccess(to: pid, prompt: prompt)
                guard !Task.isCancelled, !music.isTerminated else { return .notChecked }
                MusicTiming.mark("auth-main")
                if output.musicAccess != access { output.musicAccess = access }
                MusicTiming.mark("auth-published")
                return access
            }
            @MainActor func currentTrack() async -> MusicReply {
                guard output.readMusicDirectly else { return .unavailable }
                let outputRate = trigger != .snapshot && !output.isMonitoring ? output.actual?.rate : nil
                MusicTiming.mark("query")
                let reply = await reader.currentTrack(pid: pid, switchingFrom: outputRate,
                                                      confirmedRate: output.source?.rate)
                MusicTiming.mark("reply")
                log.info("Music reply \(String(describing: reply), privacy: .public), output=\(output.actual?.rate ?? 0) Hz")
                return reply
            }
            @MainActor func publish(_ observation: Playback.Observation) {
                switch observation {
                case .format(let format):
                    if trigger == .wake { output.reloadDevices() }
                    MusicTiming.mark("decision")
                    let elapsed = Int(start.duration(to: .now) / .milliseconds(1))
                    log.info("Applying Music rate=\(format.rate) Hz after \(elapsed) ms")
                    output.updateSource(format, status: nil, detectionMS: elapsed)
                    MusicTiming.mark("published")
                case .idle: output.updateSource(nil, status: .waitingForPlayback)
                case .unavailable:
                    output.updateSource(nil, status: output.readMusicDirectly ? .rateUnavailable : .waitingForReport)
                }
            }
            // Track this instance for the whole transition. A new launch or
            // player event cancels the task, even if a PID is reused.
            if trigger == .wake {
                await Playback.observeAfterWake(
                    checkAccess: checkAccess, currentTrack: currentTrack,
                    isCurrent: { !music.isTerminated }, publish: publish
                )
            } else {
                await Playback.observe(
                    since: trigger.boundary, switchDepth: output.switchDepth,
                    requestAccess: { await checkAccess() == .allowed },
                    currentTrack: currentTrack,
                    latestReport: { boundary in
                        let report = await reports.latestReport(pid: pid, since: boundary)
                        log.info("Playback report=\(report?.format?.rate ?? 0) Hz")
                        return report
                    },
                    isCurrent: { !music.isTerminated }, publish: publish
                )
            }
            log.info("Finished Music checks, cancelled=\(Task.isCancelled), terminated=\(music.isTerminated)")
        }
    }
}

import AppKit

@MainActor
final class MacPlayback: PlaybackIO {
    let output: PlaybackOutput
    var trace: Trace
    private var interrupted = false
    var restoring = false
    var now: Double { ProcessInfo.processInfo.systemUptime }

    init(target: OutputTarget) throws {
        output = try PlaybackOutput(target: target)
        trace = Trace(initial: try output.read())
    }

    func read() throws -> Int { try output.read() }

    func pump() throws {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        if interrupted && !restoring { throw Failure("Interrupted.") }
        if !restoring { trace.sample(try read(), at: now) }
    }

    // Pump the main run loop while osascript works so hardware changes and
    // distributed player notifications are timestamped even during a slow query.
    func music(_ arguments: String...) throws -> String {
        // Don't start another song on a replacement device, even during cleanup.
        // Always allow the final pause and volume restoration.
        if arguments.first != "finish" { _ = try read() }
        guard let script = Bundle.module.url(forResource: "Music", withExtension: "applescript") else {
            throw Failure("Missing Music automation script.")
        }
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = [script.path] + arguments
        process.standardOutput = output
        process.standardError = output
        try process.run()
        defer { if process.isRunning { process.terminate() } }
        let deadline = now + 15
        while process.isRunning {
            guard now < deadline else { throw Failure("Timed out waiting for Music Automation access.") }
            try pump()
        }
        let reply = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .newlines)
        guard process.terminationStatus == 0 else {
            if reply.contains("-1712") || reply.contains("-1743") {
                throw Failure("Music did not respond. Check the launching app’s Music permission under Privacy & Security → Automation.")
            }
            throw Failure("Music \(arguments[0]) failed. \(reply)")
        }
        return reply
    }

    func monitor(_ run: () throws -> Void) rethrows {
        let signals = [SIGINT, SIGTERM, SIGHUP].map { number in
            signal(number, SIG_IGN)
            let handler = DispatchSource.makeSignalSource(signal: number, queue: .main)
            handler.setEventHandler { self.interrupted = true }
            handler.resume()
            return handler
        }
        defer { signals.forEach { $0.cancel() } }
        let center = DistributedNotificationCenter.default()
        let token = center.addObserver(forName: .init("com.apple.Music.playerInfo"), object: nil, queue: .main) { note in
            guard note.userInfo?["Player State"] as? String == "Playing" else { return }
            MainActor.assumeIsolated { self.trace.event(at: self.now) }
        }
        defer { center.removeObserver(token) }

        try run()
    }
}

@main
struct PlaybackTestCommand {
    @MainActor static func main() {
        do {
            guard CommandLine.arguments.count == 2, ["live", "skip", "stress", "preflight", "reconnect"].contains(CommandLine.arguments[1]) else {
                throw Failure("Usage: PlaybackTest live|skip|stress|preflight|reconnect")
            }
            let mode = CommandLine.arguments[1]
            let target = try OutputTarget(mode: mode, option: ProcessInfo.processInfo.environment["KILOHERTZ_OUTPUT"])
            if target == .reconnect {
                let driver = try MacPlayback(target: target)
                try driver.monitor {
                    try checkReconnection(io: driver, readDAC: driver.output.readDAC)
                }
                return
            }
            let fallback = mode == "live" ? 20 : 5
            guard let count = Int(ProcessInfo.processInfo.environment["KILOHERTZ_RUNS"] ?? String(fallback)),
                  (1...100).contains(count) else { throw Failure("KILOHERTZ_RUNS must be 1–100.") }
            let skipFile = ".kilohertz-test-skip.json"
            let useSkipFile = mode == "skip" && FileManager.default.fileExists(atPath: skipFile)
            let fixture = try Fixture.load(from: URL(fileURLWithPath: useSkipFile ? skipFile : ".kilohertz-test.json"))
            let driver = try MacPlayback(target: target)
            try target.checkRates(fixture, supported: driver.output.supportedRates())
            try driver.monitor {
                try Session(fixture: fixture, io: driver).run(mode, count: count)
            }
        } catch {
            FileHandle.standardError.write(Data("Playback test failed. \(error)\n".utf8))
            exit(1)
        }
    }
}

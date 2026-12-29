import AppKit

enum MusicAccess: String {
    case notChecked = "not checked"
    case allowed, denied, unavailable
    case needsConsent = "consent required"
}

struct OutputDetails {
    let model: String?
    let connection: String?

    // Drivers supply the model. Drop fields with paths, extra lines, serial
    // labels, long codes, UUIDs or hardware addresses.
    init(model: String?, connection: String?) {
        self.connection = connection
        let name = model?.trimmingCharacters(in: .whitespaces) ?? ""
        let unsafe = [
            #"[^\p{L}\p{N} ._()+-]"#,
            #"\b(serial|uid|sn)\b|\d{6}|[a-f0-9]{12}|([a-f0-9]{2}-){5}"#,
            #"(?=[a-z0-9]{10})[a-z0-9]*\d"#
        ]
        let safe = (1...80).contains(name.count) && !unsafe.contains {
            name.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil
        }
        self.model = safe ? name : nil
    }
}

// One entry per switch, including any retry. No device IDs, names or wall-clock times.
@MainActor
final class SwitchRecord {
    let source: AudioFormat
    let before: AudioFormat
    let target: AudioFormat
    let detectionMS: Int?
    var requests: [Bool] = []
    var readback: AudioFormat?
    var scriptFailed = false
    private let start = ContinuousClock.now
    private var outcome = "pending"

    init(source: AudioFormat, before: AudioFormat, target: AudioFormat, detectionMS: Int?) {
        self.source = source
        self.before = before
        self.target = target
        self.detectionMS = detectionMS
    }

    func finish(_ result: OutputPlan.Result) {
        let elapsed = Int(start.duration(to: .now) / .milliseconds(1))
        switch result {
        case .verified: outcome = "verified"
        case .rejected: outcome = "rejected"
        case .unconfirmed: outcome = "unconfirmed"
        case .skipped: outcome = "verification stopped"
        case .unsupported: outcome = "unsupported"
        }
        outcome += " after \(elapsed) ms"
    }

    var summary: String {
        let detection = detectionMS.map { " (detected in \($0) ms)" } ?? ""
        let writes = requests.map { $0 ? "accepted" : "refused" }.joined(separator: ", retry ")
        return "Music \(source.diagnosticLabel)\(detection) | output \(before.diagnosticLabel) → \(target.diagnosticLabel)"
            + " | \(writes) | readback \(readback?.diagnosticLabel ?? "unavailable") | \(outcome)"
            + (scriptFailed ? " | script failed" : "")
    }
}

private extension AudioFormat {
    var diagnosticLabel: String {
        "\(rate) Hz" + (bits.map { " (\($0)-bit)" } ?? "")
    }
}

@MainActor
enum Diagnostics {
    static func copy(_ report: String, to pasteboard: NSPasteboard) -> Bool {
        pasteboard.prepareForNewContents(with: .currentHostOnly)
        return pasteboard.setString(report, forType: .string)
    }

    static func report(version: String, build: String, output: OutputDevices, details: OutputDetails?,
                       rates: [Int], scriptConfigured: Bool) -> String {
        #if arch(arm64)
        let architecture = "arm64"
        #elseif arch(x86_64)
        let architecture = "x86_64"
        #else
        let architecture = "unknown"
        #endif
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let selection = output.selectedUID == nil ? "System Default" : "Selected device"
        let supported = Set(rates.filter { $0 > 0 }).sorted().map(String.init).joined(separator: ", ")
        let detection = output.detectionMS.map { "\($0) ms" } ?? "unavailable"
        let recent = output.recentSwitches.map(\.summary).joined(separator: "\n")
        func flag(_ enabled: Bool) -> String { enabled ? "on" : "off" }

        return """
        Kilohertz \(version) (\(build)) · macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion) · \(architecture)

        Output device: \(selection) (\(output.device == nil ? "disconnected" : "connected"))
        Model: \(details?.model ?? "unavailable")
        Connection: \(details?.connection ?? "unavailable")
        Supported rates (Hz): \(supported.isEmpty ? "unavailable" : supported)
        Music: \(output.source?.diagnosticLabel ?? "unavailable")
        Output: \(output.actual?.diagnosticLabel ?? "unavailable")
        Requested: \(output.requested?.diagnosticLabel ?? "none")
        Status: \(output.statusText ?? "unavailable")
        Music detection: \(detection)

        Monitor Only: \(flag(output.monitorOnly))
        Another switcher running: \(output.conflict ? "yes" : "no")
        Read Current Track from Music: \(flag(output.readMusicDirectly))
        Music Automation (last check): \(output.musicAccess.rawValue)
        Prefer Same Rate Family: \(flag(output.preferFamily))
        Switch Bit Depth: \(flag(output.switchDepth))
        Post-switch script: \(scriptConfigured ? "configured" : "none")

        Recent switches (all outputs, newest first)
        \(recent.isEmpty ? "None this session" : recent)
        """
    }
}

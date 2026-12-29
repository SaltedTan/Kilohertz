import Combine
import Foundation

// The menu bar stays live with the popover closed. Redrawing its label for
// unrelated playback changes delays the next Music query on the main actor.
@MainActor
final class MenuBarReading: ObservableObject {
    @Published private(set) var format: AudioFormat?

    init(output: OutputDevices) {
        output.$actual.combineLatest(output.$switchDepth)
            .map { actual, showDepth in
                actual.map { showDepth ? $0 : AudioFormat(rate: $0.rate) }
            }
            .removeDuplicates()
            .assign(to: &$format)
    }
}

struct MenuStatus: Equatable {
    enum Kind {
        case matched, monitoring, switching, fallback, waiting, disconnected, accessDenied, warning
    }

    enum Action {
        case allowAccess, automationSettings, soundSettings, audioMIDISetup, match
    }

    let kind: Kind
    let title: String
    let detail: String
    let action: Action?

    init(_ kind: Kind, _ title: String, _ detail: String, action: Action? = nil) {
        self.kind = kind
        self.title = title
        self.detail = detail
        self.action = action
    }
}

extension OutputDevices {
    var selectionLabel: String { selectedUID == nil ? "System Default" : "Selected device" }

    var deviceLabel: String {
        if let device { return device.name }
        if let selectedName { return "\(selectedName) (offline)" }
        return selectedUID == nil ? "No output available" : "Selected device offline"
    }

    var otherDefaultName: String? {
        guard let selectedUID, let defaultOutput, defaultOutput.uid != selectedUID else { return nil }
        return defaultOutput.name
    }

    // Rendering the popover must never probe Music or Core Audio. In particular,
    // a mismatch alone doesn't tell us that the device lacks the song's rate.
    var menuStatus: MenuStatus {
        if conflict {
            return MenuStatus(.monitoring, "Another switcher is running",
                              "Quit LosslessSwitcher or the other copy of Kilohertz to restore your setting.")
        }
        guard device != nil else {
            return selectedUID == nil
                ? MenuStatus(.disconnected, "No output available", "Choose an output in Sound settings.", action: .soundSettings)
                : MenuStatus(.disconnected, "Selected output is offline", "Reconnect it or choose another output.")
        }

        switch status {
        case .waitingForMusic, .waitingForPlayback:
            return MenuStatus(.waiting, "Waiting for playback", "Play a song in Music to see its rate.")
        case .checkingMusic:
            return MenuStatus(.waiting, "Checking Music…", "Reading the current track’s sample rate.")
        case .rateUnavailable:
            if readMusicDirectly && musicAccess == .denied {
                return MenuStatus(.accessDenied, "Music access denied", "Allow Music under Kilohertz in Automation, then check the track again.",
                                  action: .automationSettings)
            }
            if readMusicDirectly && musicAccess == .unavailable {
                return MenuStatus(.waiting, "Couldn’t check Music access", "Make sure Music is open, then check the track again.")
            }
            if readMusicDirectly && musicAccess == .needsConsent {
                return MenuStatus(.waiting, "Music access needed", "Allow Kilohertz to read the current track.",
                                  action: .allowAccess)
            }
            return MenuStatus(.waiting, "Music hasn’t reported a rate", "Try again or play another track.")
        case .waitingForReport:
            return MenuStatus(.waiting, "Waiting for a playback report", locked
                              ? "Play the next song in Music."
                              : "Play the next song or turn on Read Current Track from Music in Settings.")
        case .outputUnavailable, .waitingForDevice, .waitingForFormat:
            return MenuStatus(.waiting, "Waiting for output", "The device hasn’t reported its format yet.")
        case .switching:
            guard let plannedFormat else {
                return MenuStatus(.switching, "Waiting for output", "The previous change is still in progress.")
            }
            if let actual, plannedFormat.matches(actual) {
                return MenuStatus(.switching, "Verifying \(plannedFormat.label)…", "Confirming the output format.")
            }
            return MenuStatus(.switching, "Switching to \(plannedFormat.label)…", "Waiting for the output to confirm.")
        case .unsupported:
            return MenuStatus(.warning, "Output rates unavailable", "Check the device in Audio MIDI Setup.",
                              action: .audioMIDISetup)
        case .rejected, .unconfirmed:
            return MenuStatus(.warning, status == .rejected ? "Output refused the change" : "Couldn’t confirm the switch",
                              "Check the format in Audio MIDI Setup.", action: .audioMIDISetup)
        case nil:
            break
        }

        if isMonitoring {
            return MenuStatus(.monitoring, "Monitor Only", locked
                              ? "This session is read-only." : "Automatic switching is off.")
        }
        guard let source, let actual else {
            return MenuStatus(.waiting, "Waiting for a reading", "Check the current track and output.")
        }
        if let plannedFormat, plannedFormat.rate == actual.rate, !plannedFormat.matches(actual) {
            return MenuStatus(.warning, "Output bit depth changed", "Check the format in Audio MIDI Setup.",
                              action: .audioMIDISetup)
        }
        if actual.rate == source.rate {
            if otherDefaultName != nil {
                return MenuStatus(.matched, "Selected device matches", "Your Mac has a different default output.")
            }
            return MenuStatus(.matched, "Sample rates match", selectedUID == nil
                              ? "Following the Mac’s default output." : "Matching the selected device.")
        }
        if plannedFormat?.rate == actual.rate {
            return MenuStatus(.fallback, "Using \(actual.rateLabel)", "This output doesn’t support \(source.rateLabel).")
        }
        if canCheckCurrentTrack {
            return MenuStatus(.warning, "Sample rates differ", "Match the output to the current track.", action: .match)
        }
        return MenuStatus(.warning, "Sample rates differ", "Play the next song to check again.")
    }
}

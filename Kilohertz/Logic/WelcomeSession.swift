import Foundation

// Only the first automatic presentation can defer a permission prompt.
// Reopening the guide is informational and never restarts a Music check.
@MainActor
final class WelcomeSession {
    private(set) var isFirstLaunch: Bool

    init(defaults: UserDefaults, readOnly: Bool) {
        isFirstLaunch = !readOnly && !defaults.bool(forKey: Preference.welcome)
        if isFirstLaunch { defaults.set(true, forKey: Preference.welcome) }
    }

    func mayPrompt(onWake: Bool, userInitiated: Bool) -> Bool {
        !onWake && (!isFirstLaunch || userInitiated)
    }

    // Continue can arrive before the initial silent permission check returns.
    // Preserve any fresh playback report, in-flight write or existing grant.
    func finish(continued: Bool, output: OutputDevices) -> Bool {
        guard isFirstLaunch else { return false }
        isFirstLaunch = false
        return continued && output.readMusicDirectly && !output.isSleeping
            && output.source == nil && output.verification == nil
            && (output.musicAccess == .notChecked || output.musicAccess == .needsConsent)
    }
}

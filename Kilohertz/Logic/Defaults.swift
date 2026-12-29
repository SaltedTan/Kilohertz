import Foundation

// The app has its own bundle identifier. It never imports the original app's
// device, script, or permission settings.
enum Preference {
    static let icon = "ShowIcon"
    static let depth = "SwitchBitDepth"
    static let family = "PreferSampleRateMultiples"
    static let device = "DeviceUID"
    static let script = "ScriptPath"
    static let monitor = "MonitorOnly"
    static let automation = "ReadMusicDirectly"
    static let welcome = "HasSeenWelcome"
}

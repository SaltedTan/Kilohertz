<p align="center">
  <img src="Kilohertz/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x-256.png" width="120" alt="Kilohertz app icon">
</p>

# Kilohertz

Kilohertz is a macOS menu bar app that matches your audio output’s sample rate to the track playing in Apple Music. Open the menu to compare **Music** with **Output**. The menu bar shows the rate that Core Audio reports for the selected device.

This English-language fork of [LosslessSwitcher](https://github.com/vincentneo/LosslessSwitcher) is an early local build for macOS 15 and later. Changing an output’s rate affects all apps using that device and may briefly interrupt audio. Matching rates alone does not guarantee bit-perfect playback.

## Try it

1. Open Kilohertz with Music running. Allow macOS Automation access to Music when prompted. Kilohertz reads the playback state and current track’s sample rate.
2. Leave **Output Device → System Default** selected, or choose a specific output. If a selected DAC disconnects, Kilohertz waits for it to return.
3. Check the source and output in the menu. **Monitor Only** prevents hardware changes and script execution. Kilohertz automatically suspends writes while the original LosslessSwitcher is running. Quit the original app to let Kilohertz switch, or turn on Monitor Only before quitting it to continue observing.
4. Play a 48 kHz track, a 44.1 kHz track, then the first track again. Check the Lossless badge for the playing track and compare the format in **Audio MIDI Setup → Window → Show Audio Devices**. Try both skipping and a natural transition.

If the rate is missing, open **System Settings → Privacy & Security → Automation**, check Music access for Kilohertz, then choose **Check Current Track**. To avoid requesting Automation entirely, start with `make monitor` as described below.

## How it works

A Music player notification starts a short series of checks. Each new event cancels the previous lookup. Kilohertz asks Music for the current track’s rate and ignores decoder setup and preloading messages.

When Music returns no rate or bit depth is requested, Kilohertz looks for a recent Core Media playback report from the running Music process. Reports can arrive just before the track-change notification. Kilohertz limits the search to the current transition and never replays old reports on launch. An unavailable rate leaves the output unchanged. This fallback depends on macOS logging access and undocumented report fields that can change between releases. It requires no private logging profile. Kilohertz does not store track names.

- **Read Current Track from Music** enables the direct query. With it off, detection waits for a new playback report and can miss local files or resumed tracks.
- **Prefer Same Rate Family** falls back to a lower supported multiple of 44.1 or 48 kHz when the exact rate is unavailable. Otherwise Kilohertz picks the nearest supported rate.
- **Switch Bit Depth** is off by default. When the source depth is known, Kilohertz looks for a compatible PCM container at the chosen rate. A 24-bit track can use a 32-bit output container.
- **Run Script After Switching** invokes a chosen executable only after the hardware confirms a change. Arguments are the observed rate in Hz and, if available, the output bit depth.
- AppleScript clients can use `tell application "Kilohertz" to get latest sample rate` to read the selected output in Hz.

## Build and test

Use Xcode 16 or later with the macOS SDK. Open `Kilohertz.xcodeproj` and select the Kilohertz scheme, or use these commands from the project root.

| Command | Result |
| --- | --- |
| `make test` | Run the Swift tests using simulated devices and playback events. |
| `make build` | Build and verify a locally signed app in `dist/Kilohertz.app`. |
| `make diagnose` | Print the default output, supported rates and up to 30 minutes of historical Music playback reports. No audio changes. |
| `make monitor` | Start a read-only menu bar session and print observations as tracks change. This mode skips Automation and locks out device writes. Quit Kilohertz to end the session. |

The app uses [SimplyCoreAudio](https://github.com/rnine/SimplyCoreAudio) and its Swift Atomics dependency. SwiftPM tests exercise the same code in [Playback.swift](Kilohertz/Logic/Playback.swift) that Xcode builds into the app. See the [icon design notes](DESIGN.md) for the editable Icon Composer layers, menu bar mark and PNG export instructions.

For distribution, replace the local bundle identifier and configure your own signing team and notarization. Rebuilding an ad hoc signed app may cause macOS to request Automation access again.

## Credits and license

Based on Vincent Neo’s [LosslessSwitcher](https://github.com/vincentneo/LosslessSwitcher/commit/d35aeed60291e04c6ac0aea1c3b1e21168c59c44). Kilohertz replaces the original detection and device-selection logic, removes the private MediaRemote dependencies, and adds independent hardware verification, diagnostics, tests and a new icon. Distributed under the [GNU General Public License v3](LICENSE).

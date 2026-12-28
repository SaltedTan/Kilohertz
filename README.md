<p align="center">
  <img src="Kilohertz/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x-256.png" width="104" alt="">
</p>
<h1 align="center">Kilohertz</h1>
<p align="center">
  Match your Mac’s audio output to the sample rate of the song playing in Apple Music.
</p>
<p align="center">
  <strong>macOS 15+</strong> · Apple silicon and Intel · <a href="CHANGELOG.md">0.3.0 beta preview</a> · <a href="LICENSE">GPLv3</a>
</p>

<p align="center">
  <img src="docs/Kilohertz.png" width="640" alt="Two Kilohertz menus with example readings. On the left Music and the speakers match at 96 kHz. On the right Monitor Only keeps the speakers at 48 kHz while Music reports 96 kHz.">
</p>

When a 96 kHz album gives way to a 44.1 kHz single, Kilohertz asks Core Audio to change the output rate and reads it back. The number in the menu bar is the rate the device actually reports. Open the menu to compare it with **Music** or turn on **Monitor Only** to watch without switching.

**Changing the output rate affects every app using that device.** You may hear a short interruption. A matching rate alone cannot guarantee gapless or bit-perfect playback.

## Install from source

The beta is in preparation. You can build it locally with Xcode 26 or later. The first build downloads two pinned Swift dependencies.

1. Download and unpack the source or clone this repository. Open Terminal in the project directory.
2. Quit any running copy of Kilohertz, then run `make build`.
3. In Finder, drag `dist/Kilohertz.app` to **Applications**. Open it there so macOS can associate permissions with the installed copy.

The app lives in the menu bar. It has no Dock icon or main window. The development build uses a local signature. Rebuilding can cause macOS to request permission again.

## First listen

1. Quit LosslessSwitcher or older copies of Kilohertz. Open Music and enable **Lossless Audio** under **Music → Settings → Playback** for Apple Music streams.
2. Open Kilohertz and allow access to Music when prompted. The app reads playback state and sample rate. It leaves playback and the queue under your control.
3. Leave **Output Device → System Default** selected to follow macOS. For a specific DAC, select it by name after routing audio to it in macOS. Kilohertz waits if that device disconnects.
4. Play two tracks with different rates. Compare **Music** and **Output** in the menu. You can also verify the device’s **Format** in **Audio MIDI Setup → Window → Show Audio Devices**.

The screenshots use simulated device readings to illustrate a match and a mismatch. If you prefer a quieter menu bar, choose **Settings → Show Icon Instead of Rate**.

## If the rates differ

| What you see | What to check |
| --- | --- |
| **Monitoring only** | Turn off **Monitor Only** when you want switching. Kilohertz also suspends changes while LosslessSwitcher or an earlier local build is running. |
| **Rate unavailable** | Check **System Settings → Privacy & Security → Automation → Kilohertz → Music**, then choose **Check Current Track**. |
| **Device disconnected** | Reconnect the selected device or choose **System Default**. Choosing an output here leaves macOS audio routing unchanged. |
| A different rate during buffering | Music can start at a lower rate and upgrade later. Kilohertz checks again for up to 24 seconds. |
| A different rate after buffering | Check the formats your output supports. Kilohertz uses the nearest supported rate. **Prefer Same Rate Family** can select a lower multiple in the same family. |

## What changed from LosslessSwitcher?

Kilohertz is an independent English-language fork of Vincent Neo’s [LosslessSwitcher](https://github.com/vincentneo/LosslessSwitcher). Both apps aim to match the output to Music and support selecting a device, rate-family preferences and optional bit-depth switching.

| Behavior | [Upstream at the fork point](https://github.com/vincentneo/LosslessSwitcher/tree/d35aeed60291e04c6ac0aea1c3b1e21168c59c44) | Kilohertz |
| --- | --- | --- |
| Finding a track’s rate | Primarily reads playback logs | Queries Music directly, follows stream upgrades and uses recent playback reports as a fallback |
| Confirming a switch | Updates the displayed rate from the chosen format | Reads back the device rate, retries once if needed and shows Music and output separately |
| Watching playback | Automatic switching | Includes a monitor-only mode that suppresses writes and scripts |

## Testing and feedback

Built-in speakers have been tested at 44.1, 48 and 96 kHz. **External DAC reports are especially welcome.** Include your macOS version, the model and connection type, the two rates and whether you skipped or let the track end. Omit song names, device serial numbers and unrelated logs.

Run `make test` for the offline suite. The optional playback tests control Music and can replace Playing Next. Read the [testing guide](docs/Testing.md) before running them.

[Switching, privacy and diagnostics](docs/Switching.md) · [Release notes](CHANGELOG.md) · [Building a release](docs/Release.md) · [Icon design](DESIGN.md)

## Credits and license

Based on [LosslessSwitcher by Vincent Neo](https://github.com/vincentneo/LosslessSwitcher/commit/d35aeed60291e04c6ac0aea1c3b1e21168c59c44). The fork replaces its playback detection and device-selection logic, removes the private MediaRemote dependency and adds independent output verification, diagnostics, tests and the Ribbon icon.

Kilohertz is distributed under the [GNU General Public License v3](LICENSE). It uses [SimplyCoreAudio](https://github.com/rnine/SimplyCoreAudio) and [Swift Atomics](https://github.com/apple/swift-atomics). Their [license notices](THIRD-PARTY-NOTICES.txt) are included in the app.

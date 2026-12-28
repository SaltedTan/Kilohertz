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
4. With the Mac’s speakers selected, alternate between two supported rates, such as 44.1 and 96 kHz. Let each song play for ten seconds. Check the Lossless badge for the playing track and compare the format in **Audio MIDI Setup → Window → Show Audio Devices**. Try both skipping and a natural transition.

If the rate is missing, open **System Settings → Privacy & Security → Automation**, check Music access for Kilohertz, then choose **Check Current Track**. To avoid requesting Automation entirely, start with `make monitor` as described below.

## Check automatic transitions

1. Start with a known 44.1 kHz song. In Music’s Playing Next queue, alternate songs at different supported rates for 20 changes. Include 48 and 96 kHz when available. Leave AutoMix and crossfade off for this check.
2. Let Music advance by itself. To shorten the run, seek near the end of each song and let the last few seconds play. Compare the playing song’s Lossless badge with the built-in speakers in Audio MIDI Setup after each change.
3. A pass means the speakers reach the correct rate on every transition without **Check Current Track**. The log should show one verified switch per rate change. A pause and resume at the same rate should cause no extra write.
4. Separately, skip twice in quick succession and pause during a switch. Resume and confirm the speakers follow the final track even if an earlier change was still in progress.

### Automate playback on the built-in speakers

For a quick offline check, run `make test-replay`. It uses 28 recorded transitions from build 9 to check the current app’s first rate decision and the runner’s timing calculations. The 408 ms median comes from that recording. This check needs no running apps or permissions and is also part of `make test`.

The optional live tests use Music’s AppleScript interface and read the default output directly from Core Audio. They use the running Kilohertz app and require no UI automation.

**These tests play real songs.** The runner sets Music’s volume to zero unless Music is already muted. Kilohertz changes the system output rate, which can interrupt other apps. Music can update listening history and replace Playing Next. Save any custom queue first. The runner never creates or edits playlists.

1. Open Music and one normal copy of Kilohertz. Quit LosslessSwitcher. Choose the Mac’s speakers as the system output and **System Default** in Kilohertz. Turn off **Monitor Only** and **Run Script After Switching**.
2. Turn off shuffle, repeat-one, AutoMix and crossfade. Pause a library song whose rate matches the speakers. Leave Music and the audio output alone during the run.
3. Use an existing playlist named `Kilohertz Test` starting with 44.1, 96 and 48 kHz songs in that order. To use another playlist, put its unique name and the rates of its first 2–100 songs in Hz in `.kilohertz-test.json` at the project root.

```json
{"playlist":"My test playlist","rates":[48000,44100]}
```

Use songs at least ten seconds long, different adjacent tracks and at least two rates supported by the speakers. Verify streaming rates during playback. Music can show a different rate before the lossless stream starts.

Run these commands from the project root. When prompted, allow the app running the command to control Music. This permission is separate from Kilohertz’s own access and appears in **System Settings → Privacy & Security → Automation**.

| Command | What it checks |
| --- | --- |
| `make test-preflight` | Checks the running apps, supported output rates, paused song and playlist without changing playback. Each live run repeats these checks. |
| `make test-live` | Seeks to three seconds before each song ends and lets Music advance naturally 20 times. Returning to the start of a short playlist is excluded from the count. |
| `make test-skip` | Selects the next specified song directly five times. Checks and times each transition. |
| `make test-stress` | Runs five rapid skip, pause and resume sequences and checks that the speakers settle at the final track’s rate. |

Natural playback starts at track 1 because selecting a single song can leave an unrelated song queued next. To exercise another pair anywhere in a playlist, give `make test-skip` its own optional `.kilohertz-test-skip.json`. Git ignores both configuration files. This example selects tracks 4 and 5 in playlist order.

```json
{"playlist":"Another playlist","firstTrack":4,"rates":[96000,44100]}
```

Use `KILOHERTZ_RUNS=1 make test-live` for a quick check. All three playback commands accept 1–100 runs. Timed transitions require the expected song and rate, a Music playing notification, and one observed output change when rates differ or none when they match. The runner samples the output about every 20 ms and reports the time from the last playing notification before each rate change to its first observation. It cannot detect writes that leave the rate unchanged.

On completion, failure or Ctrl-C, the runner tries to restore the paused song, position, Music volume, mute setting and original speaker rate. It relies on Kilohertz to switch back. It cannot reconstruct a custom Playing Next queue. If cleanup fails or you force quit, check Music and the output manually.

## Check DAC reconnection

1. Choose your DAC by name under **Output Device**. Play a 48 kHz track and confirm the DAC reads 48 kHz in Audio MIDI Setup. Note the built-in speakers’ rate too.
2. Disconnect the DAC and play a 44.1 kHz track. Kilohertz should show the new Music rate and a disconnected output. The speakers’ rate should stay unchanged.
3. Reconnect the DAC while the track plays. If it supports 44.1 kHz, both Kilohertz and Audio MIDI Setup should show that rate without another skip or manual refresh.

Kilohertz remembers the selected device by its Core Audio unique identifier. If the DAC takes time to report its format or supported rates, Kilohertz retries for about five seconds and continues listening for device changes. **System Default** follows the macOS output instead. Choosing a DAC in Kilohertz controls which device gets rate changes. It leaves playback routing to macOS and Music.

## How it works

Kilohertz remembers the running Music instance across track changes. macOS can temporarily omit Music from the list of open apps during a transition. If there is no known live instance when playback starts, Kilohertz retries the lookup four times over 2.8 seconds. A pause, a newer player event or Music quitting cancels those retries.

Kilohertz queries Music as soon as it receives a playback notification. Music can still report the previous song’s rate while the next stream buffers. It can also start in stereo and switch to lossless several seconds later without another notification. Kilohertz checks frequently during the first second, then less often for up to 24 seconds. Identical readings leave ongoing hardware verification alone. Each new player event cancels the previous checks. Decoder setup and preloading messages are ignored.

If Core Audio rejects a request or the new format does not take effect, Kilohertz waits 700 ms and reads the output again. It retries once if the same device still needs the change. Pausing, changing tracks, selecting another output or enabling Monitor Only cancels pending work.

Core Audio can finish a change it already accepted after you skip a track. Kilohertz allows up to one second from that request for the hardware to settle, then checks the latest track against the actual output again. It leaves unrelated manual changes alone.

For troubleshooting, the macOS unified log records player events, rate decisions, Core Audio requests and readbacks. The time on each `Applying Music rate` line measures detection from the start of the check. The later `Switch result` line shows when hardware verification finished. To inspect recent checks without launching another copy, run `/usr/bin/log show --last 5m --info --style compact --predicate 'process == "Kilohertz" AND subsystem == "local.kilohertz.player"'`. A zero rate in the log means the reading was unavailable.

When Music returns no rate or bit depth is requested, Kilohertz looks for a recent Core Media playback report from the running Music process. Direct checks continue while the search runs. If a report supplies the first rate, Kilohertz applies it immediately and keeps checking for changes. A later direct reading or a newer report can update the rate without another track notification. Repeated reports cannot undo a newer switch. With **Switch Bit Depth** enabled, Kilohertz waits for the report to choose the rate and depth together.

Reports can arrive just before the track-change notification. Kilohertz limits the search to the current transition and never replays old reports on launch. An unavailable rate leaves the output unchanged. This fallback depends on macOS logging access and undocumented report fields that can change between releases. It requires no private logging profile. Kilohertz does not store track names.

- **Read Current Track from Music** enables the direct query. With it off, detection waits for a new playback report and can miss local files or resumed tracks.
- **Prefer Same Rate Family** falls back to a lower supported multiple of 44.1 or 48 kHz when the exact rate is unavailable. Otherwise Kilohertz picks the nearest supported rate.
- **Switch Bit Depth** is off by default. When the source depth is known, Kilohertz looks for a compatible PCM container at the chosen rate. A 24-bit track can use a 32-bit output container.
- **Run Script After Switching** invokes a chosen executable only after the hardware confirms a change. Arguments are the observed rate in Hz and, if available, the output bit depth.
- AppleScript clients can use `tell application "Kilohertz" to get latest sample rate` to read the selected output in Hz.

## Build and test

Use Xcode 16 or later with the macOS SDK. Open `Kilohertz.xcodeproj` and select the Kilohertz scheme, or use these commands from the project root.

| Command | Result |
| --- | --- |
| `make test` | Run the Swift tests using simulated devices, playback events and recorded measurements. |
| `make test-replay` | Replay just the recorded switching decisions and speaker timings offline. |
| `make build` | Build and verify a locally signed app in `dist/Kilohertz.app`. |
| `make build DIST=dist/preview` | Build a separate copy in `dist/preview/Kilohertz.app` while the usual copy is running. Quit the running app before opening the new one. |
| `make diagnose` | Print the default output, supported rates and up to 30 minutes of historical Music playback reports. No audio changes. |
| `make monitor` | Start a read-only menu bar session and print observations as tracks change. This mode skips Automation and locks out device writes. Quit Kilohertz to end the session. |

The app uses [SimplyCoreAudio](https://github.com/rnine/SimplyCoreAudio) and its Swift Atomics dependency. SwiftPM tests exercise the app’s [playback decisions](Kilohertz/Logic/Playback.swift) and [output controller](Kilohertz/Logic/OutputDevices.swift) with simulated hardware in place of [Core Audio](Kilohertz/CoreAudioOutput.swift). See the [icon design notes](DESIGN.md) for the editable Icon Composer layers, menu bar mark and PNG export instructions.

For distribution, replace the local bundle identifier and configure your own signing team and notarization. Rebuilding an ad hoc signed app may cause macOS to request Automation access again.

## Credits and license

Based on Vincent Neo’s [LosslessSwitcher](https://github.com/vincentneo/LosslessSwitcher/commit/d35aeed60291e04c6ac0aea1c3b1e21168c59c44). Kilohertz replaces the original detection and device-selection logic, removes the private MediaRemote dependencies, and adds independent hardware verification, diagnostics, tests and a new icon. Distributed under the [GNU General Public License v3](LICENSE).

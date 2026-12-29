# Building and testing Kilohertz

## Build from source

1. Install Xcode 26 or later and open it once to finish setup.
2. Clone this repository or unpack the source ZIP. Open Terminal in the folder containing `Kilohertz.xcodeproj` and the `Makefile`.
3. Quit any running copy of Kilohertz and run `make build`. The first build downloads the two pinned Swift dependencies.
4. In Finder, drag `dist/Kilohertz.app` to **Applications** and open it there. Follow [Getting started](../README.md#getting-started) to check your first song.

The build uses a local ad hoc signature. You don’t need a paid Apple Developer account. After a rebuild, macOS may ask for Music access again.

## Build and test

Open `Kilohertz.xcodeproj` and select the Kilohertz scheme, or use these commands from the project root.

| Command | Result |
| --- | --- |
| `make test` | Run the Swift tests using simulated devices, playback events and recorded measurements. |
| `make test-dac` | Exercise the DAC test runner offline with simulated devices and Music. No DAC, playlist, running apps or permissions needed. |
| `make test-replay` | Replay just the recorded switching decisions and speaker timings offline. |
| `make build` | Build and verify a locally signed app in `dist/Kilohertz.app`. |
| `make build DIST=dist/preview` | Build a separate copy in `dist/preview/Kilohertz.app` while the usual copy is running. Quit the running app before opening the new one. |
| `make package` | Build a universal app and a local ZIP with a SHA-256 checksum. Verify the unpacked copy. |
| `make diagnose` | Print the default output, supported rates and up to 30 minutes of historical Music playback reports. No audio changes. |
| `make monitor` | Start a read-only menu bar session and print observations as tracks change. This mode skips Automation and locks out device writes. Quit Kilohertz to end the session. |

The app uses [SimplyCoreAudio](https://github.com/rnine/SimplyCoreAudio) and its Swift Atomics dependency. SwiftPM tests exercise the app’s [playback decisions](../Kilohertz/Logic/Playback.swift) and [output controller](../Kilohertz/Logic/OutputDevices.swift) with simulated hardware in place of [Core Audio](../Kilohertz/CoreAudioOutput.swift). See the [icon design notes](../DESIGN.md) for the editable Icon Composer layers, menu bar mark and PNG export instructions.

The offline suite and the app build can run without Music. The first app build needs the two dependencies pinned in [Package.resolved](../Kilohertz.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved). GitHub Actions runs the offline suite, compiles the test script and checks the package. It never starts playback or uploads a release.

## Check the first Music permission prompt

Use a Mac or account where Kilohertz has yet to request Music access. Open Music, then launch Kilohertz. Leave the Automation prompt open for at least five seconds. It should stay visible without repeating. Choose **Allow** and play a track. The menu should show the current rate without a manual refresh. On a separate first launch, choose **Don’t Allow** and verify that Kilohertz does not keep asking. Enable Music under **System Settings → Privacy & Security → Automation → Kilohertz**, then choose **Check Current Track** to retry.

## Check automatic transitions

1. Start with a known 44.1 kHz song. In Music’s Playing Next queue, alternate songs at different supported rates for 20 changes. Include 48 and 96 kHz when available. Leave AutoMix and crossfade off for this check.
2. Let Music advance by itself. To shorten the run, seek near the end of each song and let the last few seconds play. Compare the playing song’s Lossless badge with the built-in speakers in Audio MIDI Setup after each change.
3. A pass means the speakers reach the correct rate on every transition without **Check Current Track**. The log should show one verified switch per rate change. A pause and resume at the same rate should cause no extra write.
4. Separately, skip twice in quick succession and pause during a switch. Resume and confirm the speakers follow the final track even if an earlier change was still in progress.

## Check sleep and wake recovery

Run `swift test --filter WakeRecoveryTests` for the offline checks. They simulate delays in Music and Core Audio, a changed default output, and a selected DAC returning with a new device number. They leave the Mac awake.

For a real sleep test, use the development build on a Mac you can put to sleep. Quit other copies first. Disable post-switch scripts and use **System Default** with **Read Current Track from Music** on.

1. Play a known track and confirm the output rate in Audio MIDI Setup. Choose **Apple menu → Sleep**, then wake the Mac. If Music resumes, the output should match the playing track without **Check Current Track**. An output that already matches should get no new request in **Copy Diagnostics**.
2. Repeat with Music paused, then with Music closed. Kilohertz should leave playback and the output alone. Start a song at a different supported rate and confirm that switching resumes.
3. Repeat in **Monitor Only**. The menu should show the current output and leave its rate unchanged.
4. If you have a DAC, select it by name, sleep the Mac and disconnect the DAC. Wake the Mac and resume playback with **Monitor Only** off. The speakers should stay at their existing rate. Reconnect the DAC and check that only the DAC follows the playing track.

## Automate playback on the built-in speakers

For a quick offline check, run `make test-replay`. It uses 28 recorded transitions from build 9 to check the first rate decision and the runner’s timing calculations. The 408 ms median comes from that recording. Two more tests cover temporary 44.1 kHz readings during buffering and near the end of a 96 kHz song. The latter uses the rate sequence from transition 9 of a 100-transition speaker test and simulates the remaining playback time, which wasn’t recorded. All replays run as part of `make test` and need no running apps or permissions.

The optional live tests use Music’s AppleScript interface and read the default output directly from Core Audio. They use the running Kilohertz app and require no UI automation.

**These tests play real songs.** The runner sets Music’s volume to zero unless Music is already muted. Kilohertz changes the system output rate, which can interrupt other apps. Music can update listening history and replace Playing Next. Save any custom queue first. The runner never creates or edits playlists.

1. Open Music and one normal copy of Kilohertz. Quit LosslessSwitcher. Choose the Mac’s speakers as the system output and **System Default** in Kilohertz. Turn off **Monitor Only** and **Run Script After Switching**.
2. Turn off shuffle, repeat-one, AutoMix and crossfade. Pause a library song whose rate matches the speakers. Leave Music and the audio output alone during the run.
3. Use an existing playlist named `Kilohertz Test` starting with 44.1, 96 and 48 kHz songs in that order. To use another playlist, put its unique name and the rates of its first 2–100 songs in Hz in `.kilohertz-test.json` at the project root.

```json
{"playlist":"My test playlist","rates":[48000,44100]}
```

Use songs at least ten seconds long, different adjacent tracks and at least two rates supported by the speakers. Verify streaming rates during playback. Music can show a different rate before the lossless stream starts.

To check buffering, use two different 96 kHz songs followed by a 44.1 kHz song. Set `rates` to `[96000,96000,44100]` and run `KILOHERTZ_RUNS=2 make test-skip`. Expect the output to stay at 96 kHz through the first skip and change once on the second. Check [the app log](Switching.md#detailed-logs) for `provisional(44100)` to confirm Music actually reported a temporary rate at position zero. If the first skip has no such reading, the test covered a steady rate without reproducing the buffering case.

To check song endings, put those three songs first in the playlist and run `KILOHERTZ_RUNS=2 make test-live`. Expect the same output changes. Look for `nearEnd(44100)` before the next playing notification. The output should stay at 96 kHz during the wait. A clean run without that reading doesn’t exercise the end-of-song guard.

Run these commands from the project root. When prompted, allow the app running the command to control Music. This permission is separate from Kilohertz’s own access and appears in **System Settings → Privacy & Security → Automation**.

| Command | What it checks |
| --- | --- |
| `make test-preflight` | Checks that Kilohertz and Music have finished launching, then checks supported output rates, the paused song and the playlist without changing playback. Each live run repeats these checks. |
| `make test-live` | Seeks to three seconds before each song ends and lets Music advance naturally 20 times. Returning to the start of a short playlist is excluded from the count. |
| `make test-skip` | Selects the next specified song directly five times. Checks and times each transition. |
| `make test-stress` | Runs five rapid skip, pause and resume sequences and checks that the speakers settle at the final track’s rate. |

If preflight says an app hasn't finished launching, check for a macOS security prompt. Wait until the Kilohertz menu and Music are available, then retry. A process can appear in Activity Monitor while Gatekeeper is still waiting.

Natural playback starts at track 1 because selecting a single song can leave an unrelated song queued next. To exercise another pair anywhere in a playlist, give `make test-skip` its own optional `.kilohertz-test-skip.json`. Git ignores both configuration files. This example selects tracks 4 and 5 in playlist order.

```json
{"playlist":"Another playlist","firstTrack":4,"rates":[96000,44100]}
```

Use `KILOHERTZ_RUNS=1 make test-live` for a quick check. All three playback commands accept 1–100 runs. Timed transitions require the expected song and rate, a Music playing notification, and one observed output change when rates differ or none when they match. The runner samples the output about every 20 ms and reports the time from the last playing notification before each rate change to its first observation. It cannot detect writes that leave the rate unchanged.

On completion, failure or Ctrl-C, the runner tries to restore the paused song, position, Music volume, mute setting and original output rate. It relies on Kilohertz to switch back. It cannot reconstruct a custom Playing Next queue. If cleanup fails or you force quit, check Music and the output manually.

## Test a wired DAC

**Start with `make test-dac` for an offline run.** It simulates device selection, unsupported rates, playback, cleanup and reconnection. It never contacts Music or changes the audio output.

For a live test, connect a USB, Thunderbolt or FireWire DAC and select it as the macOS default output. In Kilohertz, choose **System Default** or select that same DAC by name. Follow the [speaker test setup](#automate-playback-on-the-built-in-speakers) using the DAC for playback. Start with a paused library song whose rate matches the DAC exactly.

```sh
KILOHERTZ_OUTPUT=dac make test-preflight
KILOHERTZ_OUTPUT=dac KILOHERTZ_RUNS=1 make test-skip
```

Preflight reads the setup. **The second command controls Music and can replace Playing Next.** The same opt-in works with `make test-live` and `make test-stress`. Without it, these commands still require built-in speakers and System Default. Keep the output connected and selected throughout the run. If it changes, the runner stops and tries to pause Music and restore its volume. It avoids starting the saved song on a different output.

### Check a fallback rate

By default every Music rate must be supported. To test a fallback, add `outputRates` to the playlist file with one expected output per song, in Hz. For example, on a DAC that supports only 44.1 and 48 kHz, the second song below should play at 48 kHz. The third should leave the output unchanged.

```json
{"playlist":"Kilohertz Test","rates":[44100,96000,48000],"outputRates":[44100,48000,48000]}
```

Choose the expected fallback for your **Prefer Same Rate Family** setting. Preflight rejects unsupported outputs and substitutions for rates the DAC supports directly. The runner checks Music against `rates` and Core Audio against `outputRates` independently. If all songs map to one output rate, the runner verifies that it stays steady and reports no switch timings.

## Check DAC reconnection

For a guided check, select the built-in speakers as the macOS default and the connected wired DAC **by name** in Kilohertz. Turn off Monitor Only and post-switch scripts. Run `make test-reconnect` and follow the prompts. You control Music and the cable. The runner only reads Music and Core Audio, so playback can be audible. No test playlist is needed.

Play a song until the DAC matches, unplug it when prompted, then play a different song at another rate the DAC supports. Reconnect the same DAC when prompted. Allow up to 60 seconds for each step. The runner checks that the DAC settles at the new rate for at least 0.8 seconds within 10 seconds of returning. It fails if the default output, speaker rate or Kilohertz selection changes. This check measures the observed rate and cannot distinguish a hardware reset to that rate from a Kilohertz switch.

For a manual check without the runner, follow these steps.

1. Choose your DAC by name under **Output Device**. Play a 48 kHz track and confirm the DAC reads 48 kHz in Audio MIDI Setup. Note the built-in speakers’ rate too.
2. Disconnect the DAC and play a 44.1 kHz track. Kilohertz should show the new Music rate and a disconnected output. The speakers’ rate should stay unchanged.
3. Reconnect the DAC while the track plays. If it supports 44.1 kHz, both Kilohertz and Audio MIDI Setup should show that rate without another skip or manual refresh.

Kilohertz remembers the selected device by its Core Audio unique identifier. If the DAC takes time to report its format or supported rates, Kilohertz retries for about five seconds and continues listening for device changes. **System Default** follows the macOS output instead. Choosing a DAC in Kilohertz controls which device gets rate changes. It leaves playback routing to macOS and Music.

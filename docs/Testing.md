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
| `make test-wake` | Guide one real sleep and wake cycle. You control sleep, Music and the output. No playlist required. |
| `make build` | Build and verify a locally signed app in `dist/Kilohertz.app`. |
| `make build DIST=dist/preview` | Build a separate copy in `dist/preview/Kilohertz.app` while the usual copy is running. Quit the running app before opening the new one. |
| `make package` | Build a universal app and a local ZIP with a SHA-256 checksum. Verify the unpacked copy. |
| `make diagnose` | Print the default output, supported rates and up to 30 minutes of historical Music playback reports. No audio changes. |
| `make monitor` | Start a read-only menu bar session and print observations as tracks change. This mode skips Automation and locks out device writes. Quit Kilohertz to end the session. |

The app uses [SimplyCoreAudio](https://github.com/rnine/SimplyCoreAudio) and its Swift Atomics dependency. SwiftPM tests exercise the app’s [playback decisions](../Kilohertz/Logic/Playback.swift) and [output controller](../Kilohertz/Logic/OutputDevices.swift) with simulated hardware in place of [Core Audio](../Kilohertz/CoreAudioOutput.swift). See the [icon design notes](../DESIGN.md) for the editable Icon Composer layers, menu bar mark and PNG export instructions.

The offline suite and the app build can run without Music. The first app build needs the two dependencies pinned in [Package.resolved](../Kilohertz.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved).

## Continuous integration

On pull requests and pushes to `main`, [GitHub Actions](../.github/workflows/ci.yml) runs `make test-docs` on Linux. To run it locally, install [lychee](https://lychee.cli.rs/) 0.25.0, Node.js and yamllint. It checks local links, heading anchors, website assets, JavaScript syntax and issue form YAML. Check external links and the interactive demo manually.

Changes confined to root Markdown files, `docs/`, issue form YAML and the pull request template skip the Mac build. All other changes run the offline suite, compile the Music test script and verify the universal ZIP with Xcode 26.6. CI never starts playback or uploads a release.

## Check the menu bar popover

Run `swift test --filter MenuStatusTests` for offline checks with simulated devices. For a visual check, quit any installed copy before opening the preview build. Try light and dark appearance, Increase Contrast and Reduce Transparency.

1. Open the popover with Music paused. Start a song. Check the heading and both rates. Try ⌘R during a switch and after it settles. The first press should leave verification alone. With direct reading off, both the button and ⌘R should leave playback reports intact.
2. Under **Match sample rate on**, select a device by name, then return to **System Default**. Check the selection mark and confirm the Mac’s sound output stays unchanged. Long names should leave the arrows visible.
3. Turn off **Switch Automatically** to enter **Monitor Only**. Play a song at another rate. The readings can differ and the output should stay unchanged. Turn switching back on and check the result.
4. Try Tab, Shift-Tab, Up and Down with macOS Keyboard Navigation both on and off. Use Space to open each menu and operate the switch. Check focus after closing a menu with Escape. Escape again should dismiss the popover.
5. With VoiceOver, check the heading, both rates, one device picker with its current value and the switch state. Choose **Copy Diagnostics** and check its brief confirmation and announcement. Check that automatic track changes don’t interrupt speech.
6. Choose **Settings…**, then close the window with ⌘W. Reopen the popover and press ⌘, to open the same window. Check that ⌘Q quits Kilohertz.

## Check Settings and Launch at Login

Run `swift test --filter LoginItemTests` to simulate registration, removal, approval, failures and external changes without modifying login items. For live checks, use a test account and a single copy of Kilohertz in Applications.

1. Open Settings twice. Expect one window and no Music permission prompt from opening it. Switch **Menu Bar Display** between the rate and wave icon. Check the menu bar immediately and after relaunching.
2. With automatic switching off, change both Audio settings and verify they persist. Turn direct reading off and back on. Check **Last Access Check** against the most recent Music access result. Cancel **Choose Script…** and confirm the previous selection stays intact. Check **About Kilohertz** and **Welcome to Kilohertz…**.
3. Note the original login item state. Turn on **Launch at Login** and verify the entry in **System Settings → General → Login Items & Extensions**. If macOS needs approval, follow **Open Login Items…**. Change the entry in System Settings and return to Kilohertz. The switch should reflect the system’s choice.
4. After enabling the item, quit Kilohertz before signing out so macOS window restoration can’t account for a relaunch. Sign in and expect one menu bar item with Settings closed. Turn the option off, quit, then sign out and in again. Verify Kilohertz stays closed. Restore the original setting.
5. With the normal copy closed, run `make monitor`. Check that **Launch at Login** and **Read Current Track from Music** are disabled and the session makes no registration changes.

## Check the welcome window and Music access

Run `swift test --filter WelcomeSessionTests` for offline checks. For a first launch, use a separate Mac account where Kilohertz hasn’t requested Music access. Quit any running copy before opening the preview.

1. Run `make diagnose`, then `make monitor`. Neither should show the welcome window or request access. Quit the read-only session. Open Music with playback paused, then launch Kilohertz normally.
2. Check that the welcome window shows the same output rate as the menu bar and that no Automation alert covers it. Press Return for **Continue**. Leave the system prompt open for at least five seconds. It should stay visible without repeating. Choose **Allow** and play a track. The menu should show the current rate without a manual refresh.
3. Quit and reopen Kilohertz. The guide should stay closed. Choose **Settings → Welcome to Kilohertz…** twice. Check that there’s one window and that **Done** leaves playback and permission state alone. Try both appearances, the icon setting and Monitor Only. With VoiceOver, check the heading, both tips and the default button.
4. On a separate first launch, use Escape, ⌘W or the red close button. Kilohertz should stay in the menu bar without immediately requesting access. Choose **Allow Music Access…** when available. Choose **Don’t Allow** and verify that Kilohertz does not keep asking. In Kilohertz Settings, choose **Open Automation Settings…**, enable Music under Kilohertz and return. Choose **Retry** and verify that **Last Access Check** changes to **Allowed**. Retry should stay available even if a fallback playback report is already displayed (preserving that reading if access is still denied or unavailable), while remaining disabled during a hardware switch or an in-flight retry.
5. With Music closed, **Continue** should leave it closed. On an upgrade from Beta 4, check that the guide appears once and keeps your selected output and switching preferences.

## Check automatic transitions

1. Start with a known 44.1 kHz song. In Music’s Playing Next queue, alternate songs at different supported rates for 20 changes. Include 48 and 96 kHz when available. Leave AutoMix and crossfade off for this check.
2. Let Music advance by itself. To shorten the run, seek near the end of each song and let the last few seconds play. Compare the playing song’s Lossless badge with the built-in speakers in Audio MIDI Setup after each change.
3. A pass means the speakers reach the correct rate on every transition without **Check Current Track**. The log should show one verified switch per rate change. A pause and resume at the same rate should cause no extra write.
4. Separately, skip twice in quick succession and pause during a switch. Resume and confirm the speakers follow the final track even if an earlier change was still in progress.

## Profile Music detection

Build a separate copy with timing enabled. Quit the running copy, open `dist/profile/Kilohertz.app` and start the log stream before playing a song.

```sh
make build MUSIC_TIMING=1 DIST=dist/profile
log stream --level info --style compact --predicate 'subsystem == "io.github.saltedtan.kilohertz" AND category == "MusicTiming"'
```

Each timing message gives uptime in nanoseconds, a task identifier and a stage. Subtract the timestamps and divide by 1,000,000 for milliseconds. Follow one task identifier from `task` onward. Notification and label updates can run outside a task. For automatic transitions, use the first query after the Playing event with direct reading on and bit depth switching off.

| Interval | What it measures |
| --- | --- |
| `receive` to `delivered` | Notification delivery to the main queue |
| `queued` to `task` | Main actor scheduling |
| `auth-begin` to `auth-done`, then `auth-main` | Automation permission check, then the return to the main actor |
| `auth-published` to `query` | Scheduling the first probe, including any intervening menu bar updates |
| `query` to `actor`, then `send-` to `recv-` | Reader queue, then each Music request for state, rate, position (`pPos`) or duration (`pDur`) |
| `done` to `reply`, then `decision` | Return to the main actor, then selection of a rate |

`view-SampleRateLabel` marks a menu bar label evaluation. The timing trace omits song and device identifiers. Normal builds omit the trace. Use a normal build for final playback benchmarks.

## Check sleep and wake recovery

Run `swift test --filter Wake` to exercise the app and runner offline. These tests simulate power notifications, Music and Core Audio. The Mac stays awake.

For a real cycle, use 0.3.0 Beta 4 or later. To keep your installed copy while testing a local build, run `make build DIST=dist/preview`, quit the installed app, then open `dist/preview/Kilohertz.app`. Quit LosslessSwitcher. Choose the built-in speakers in macOS and **System Default** in Kilohertz. Enable **Read Current Track from Music** and disable post-switch scripts.

Set up one row below and run `make test-wake`. The runner chooses the check from your current settings and playback state. It never puts the Mac to sleep, changes playback or writes to the output. Playback may be audible. When Music is open, Terminal may ask for permission to read it.

| Starting state | Expected result after wake |
| --- | --- |
| Play a song at a supported rate such as 96 kHz with Monitor Only off. | Playback advances on the same song and the output matches its rate. |
| Pause a song with Monitor Only off. | The same song stays paused and the output rate stays unchanged. |
| Quit Music with Monitor Only off. | Music stays closed. The runner skips all Music queries and checks that the output rate stays unchanged. |
| Enable Monitor Only and play a song, ideally at a different rate from the output. | Playback advances on the same song and the output keeps its original rate. |

1. Check the printed starting state, then choose **Apple menu → Sleep** within two minutes. A screen lock or display sleep alone cannot pass.
2. Wake the Mac and leave playback, settings and the output alone for 12 seconds. Watch Terminal for the result or a prompt.
3. **Only if prompted**, press **Play** once in Music on the same song within 60 seconds. The runner detects playback and checks Music and the output for another 12 seconds. You don’t need to press Return. Runs that start paused or closed skip this step.
4. Repeat the command for each row. Quit the preview before reopening your usual copy.

For both playing checks, `automatic resume` means playback advanced during the initial check. If the same song stayed paused, the runner offers the manual step. A `manual resume` pass covers playback after the prompt and leaves automatic recovery unverified. The runner can’t tell what started playback. If it sees no playback within 60 seconds of the prompt or the song never advances, it reports an inconclusive result and exits unsuccessfully.

Keep one copy of Kilohertz running throughout the check. If macOS briefly omits it from the app list after wake, the runner retries for up to 250 ms without extending the playback check. It must find the same copy again. Quitting, restarting or opening a second copy fails the check.

The runner prints the observed rates and the timing of output readings after wake. It allows the same device to take time to return and requires the expected readings to settle for at least 0.8 seconds. A brief observed rate change fails a check that requires an unchanged output, including while waiting for Play. An unchanged output that already matched demonstrates that it stayed steady. The runner cannot detect a same-rate write or identify which process changed a rate. Use **Copy Diagnostics** to check Kilohertz’s recent requests.

For a wired DAC, choose it as the system output and use `KILOHERTZ_OUTPUT=dac make test-wake`. Select **System Default** or that same DAC in Kilohertz and use a rate the DAC supports directly. Keep it connected throughout the test.

To check disconnection manually, select a DAC by name, sleep the Mac and disconnect the DAC. Wake the Mac and resume playback with **Monitor Only** off. The speakers should stay at their existing rate. Reconnect the DAC and check that only the DAC follows the playing track.

## Automate playback on the built-in speakers

For a quick offline check, run `make test-replay`. It uses 28 recorded transitions from build 9 to check the first rate decision and the runner’s timing calculations. The 408 ms median comes from that recording. Two more tests cover temporary 44.1 kHz readings during buffering and near the end of a 96 kHz song. The latter uses the rate sequence from transition 9 of a 100-transition speaker test and simulates the remaining playback time, which wasn’t recorded. All replays run as part of `make test` and need no running apps or permissions.

The optional live tests use Music’s AppleScript interface and read the default output directly from Core Audio. They use the running Kilohertz app and require no UI automation.

**These tests play real songs.** The runner sets Music’s volume to zero unless Music is already muted. Kilohertz changes the system output rate, which can interrupt other apps. Music can update listening history and replace Playing Next. Save any custom queue first. The runner never creates or edits playlists.

1. Open Music and one normal copy of Kilohertz. Quit LosslessSwitcher. Choose the Mac’s speakers as the system output and **System Default** in Kilohertz. Turn on **Switch Automatically**. If a script is selected under **Settings → Run Script After Switching**, note its location so you can restore it later, then click **Clear**.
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

If the runner reports `correct track: false`, Music didn’t have the expected song selected at the last check. Compare the reported Music and output rates before diagnosing a missed switch. See the [rapid skip results on the Scarlett 2i2](DeviceReports.md#rapid-skips-on-the-scarlett-2i2) for an example.

### Check a fallback rate

By default every Music rate must be supported. To test a fallback, add `outputRates` to the playlist file with one expected output per song, in Hz. For example, on a DAC that supports only 44.1 and 48 kHz, the second song below should play at 48 kHz. The third should leave the output unchanged.

```json
{"playlist":"Kilohertz Test","rates":[44100,96000,48000],"outputRates":[44100,48000,48000]}
```

Choose the expected fallback for your **Prefer Same Rate Family** setting. Preflight rejects unsupported outputs and substitutions for rates the DAC supports directly. The runner checks Music against `rates` and Core Audio against `outputRates` independently. If all songs map to one output rate, the runner verifies that it stays steady and reports no switch timings.

## Check DAC reconnection

For a guided check, select the built-in speakers as the macOS default and the connected wired DAC **by name** in Kilohertz. Turn on **Switch Automatically** and clear any script under **Settings → Run Script After Switching**. Run `make test-reconnect` and follow the prompts. You control Music and the cable. The runner only reads Music and Core Audio, so playback can be audible. No test playlist is needed.

Play a song until the DAC matches, unplug it when prompted, then play a different song at another rate the DAC supports. Reconnect the same DAC when prompted. Allow up to 60 seconds for each step. The runner checks that the DAC settles at the new rate for at least 0.8 seconds within 10 seconds of returning. It fails if the default output, speaker rate or Kilohertz selection changes. This check measures the observed rate and cannot distinguish a hardware reset to that rate from a Kilohertz switch.

For a manual check without the runner, follow these steps.

1. Under **Match sample rate on**, choose your DAC. Play a 48 kHz track and confirm the DAC reads 48 kHz in Audio MIDI Setup. Note the built-in speakers’ rate too.
2. Disconnect the DAC and play a 44.1 kHz track. Kilohertz should show the new Music rate and a disconnected output. The speakers’ rate should stay unchanged.
3. Reconnect the DAC while the track plays. If it supports 44.1 kHz, both Kilohertz and Audio MIDI Setup should show that rate without another skip or manual refresh.

Kilohertz remembers the selected device by its Core Audio unique identifier. If the DAC takes time to report its format or supported rates, Kilohertz retries for about five seconds and continues listening for device changes. **System Default** follows the macOS output instead. Choosing a DAC in Kilohertz controls which device gets rate changes. It leaves playback routing to macOS and Music.

# Release notes

## [0.3.0 Beta 6](https://github.com/SaltedTan/Kilohertz/releases/tag/v0.3.0-beta.6) · Build 17 · 30 December 2026

- Switch verification now wakes immediately on Core Audio format-change notifications instead of waiting for fixed polling timers, cutting median `write → verified` time on built-in speakers from 523 ms to 333 ms while preserving fallback deadlines and retry safeguards.
- **Settings… → Last Access Check → Retry** now stays clickable during fallback report checks and after a fallback reading arrives, re-checking Music Automation without discarding an active playback-report reading if access is still denied or unavailable.
- **Switch Bit Depth** skips redundant `OSLogStore` playback-report scans once both sample rate and bit depth are confirmed for the current rate, and aborts cancelled log queries before scanning entries.
- Updated the [installation instructions](README.md#installation) to match the exact macOS Gatekeeper dialogs seen during a quarantined browser install.

Quit the previous version before upgrading. Settings carry over from earlier 0.3.0 betas. See the [installation instructions](README.md#installation) for this locally signed, unnotarized beta.

## [0.3.0 Beta 5](https://github.com/SaltedTan/Kilohertz/releases/tag/v0.3.0-beta.5) · Build 16 · 29 December 2026

- The [menu bar popover](docs/Switching.md#reading-the-popover) shows **Music** and **Output** together, explains rate differences and offers **Match Now** when a manual check can help.
- Kilohertz starts checking the next track sooner by skipping menu bar redraws when the displayed rate and bit depth stay the same.
- **Match sample rate on** shows which device Kilohertz adjusts and flags a different macOS default. Turn off **Switch Automatically** for Monitor Only. Your previous choice carries over.
- A one-time welcome guide introduces the menu bar item and Music access. You can reopen it from **Settings…** (⌘,).
- The new [Settings window](docs/Switching.md#settings-and-scripting) adds optional **Launch at Login** and a **Retry** button for denied or unavailable Music access. It also groups display, audio and script preferences.
- The popover distinguishes script errors from switching failures and updates if the output reaches the requested rate after verification ends.

Quit the previous version before upgrading. See the [installation instructions](README.md#installation) for this locally signed, unnotarized beta.

## [0.3.0 Beta 4](https://github.com/SaltedTan/Kilohertz/releases/tag/v0.3.0-beta.4) · Build 15 · 29 December 2026

- On wake, Kilohertz checks the selected output and waits for a fresh sample rate from Music before switching. It discards the rate from before sleep. If Music stays paused, press **Play** when you’re ready.
- If a DAC you selected by name takes time to reconnect, Kilohertz keeps it selected and leaves the speakers alone. See [sleep and wake](docs/Switching.md#sleep-and-wake).
- Fixed a timing issue that could leave a successful switch marked “verification stopped” in **Copy Diagnostics** and skip the post-switch script.
- In [100 automatic transitions on MacBook Pro speakers](docs/releases/v0.3.0-beta.4.md#automatic-track-changes), Kilohertz verified all 66 rate changes without repeating a request. The output stayed steady for all 34 transitions between 96 kHz songs.
- Contributors can run [`make test-wake`](docs/Testing.md#check-sleep-and-wake-recovery) to check a real sleep cycle. The runner reports automatic and manual resumption separately.

Quit the previous version before upgrading. Settings carry over from earlier 0.3.0 betas. See the [installation instructions](README.md#installation) for this locally signed, unnotarized beta.

## [0.3.0 Beta 3](https://github.com/SaltedTan/Kilohertz/releases/tag/v0.3.0-beta.3) · Build 14 · 29 December 2026

- Kilohertz now rechecks a 44.1 kHz reading while Music buffers at position zero and the output is above 48 kHz. This helps keep the output steady between two high-resolution songs.
- If Music reports the same drop in the final three seconds of a confirmed high-resolution song, Kilohertz waits for the next playback event. If the event never arrives, it checks again after 3.5 seconds. A genuine drop to 44.1 kHz can take longer in either case. See [how switching works](docs/Switching.md).
- In [100 automatic transitions on MacBook Pro speakers](docs/releases/v0.3.0-beta.3.md#playback-tests), all 34 transitions between 96 kHz songs kept the output steady. Each of the 66 rate changes took one verified switch.

Quit the previous version before upgrading. Beta 1 and Beta 2 settings carry over. See the [installation instructions](README.md#installation) for this locally signed, unnotarized beta.

## [0.3.0 Beta 2](https://github.com/SaltedTan/Kilohertz/releases/tag/v0.3.0-beta.2) · Build 13 · 29 December 2026

- Kilohertz now reads playback state and sample rate directly from the running Music app using Apple Events. In [100 automatic transitions on MacBook Pro speakers](docs/releases/v0.3.0-beta.2.md#switching-speed), median switching time fell by 142 ms from 48 to 44.1 kHz and 110 ms in the reverse direction.
- Extra checks at 150 ms and 1.25 seconds help catch streams that briefly report the previous track’s rate.
- Choose **Copy Diagnostics** before refreshing a missed switch. The [local report](docs/Switching.md#diagnostics) includes device capabilities, Music access, the current decision and up to five recent switches. Review the text before sharing it.
- The [playback test runner](docs/Testing.md#test-a-wired-dac) can now check wired DACs, fallback rates and reconnection. [Share your results](https://github.com/SaltedTan/Kilohertz/issues/new?template=device.yml) even if every switch worked.
- Updated SimplyCoreAudio to 4.1.1 and Swift Atomics to 1.3.1.

Quit Beta 1 before upgrading. Your settings carry over. The [installation instructions](README.md#installation) cover the macOS warning for this locally signed, unnotarized beta.

## [0.3.0 Beta 1](https://github.com/SaltedTan/Kilohertz/releases/tag/v0.3.0-beta.1) · Build 12 · 28 December 2026

Kilohertz is a macOS menu bar app for listeners who switch between Apple Music tracks recorded at different sample rates. This first public beta supports macOS 15 or later on Apple silicon and Intel. It uses a local signature without Apple notarization. See the [installation notes](README.md#installation) for the first launch.

### What to try

- On first launch, take your time with the Music permission dialog. Kilohertz now waits for macOS to finish asking before starting the two-second track query.
- Play a lossless track, then switch to another rate. Compare **Music** and **Output** in the menu. Kilohertz reads the device back after a switch and retries once if needed.
- Leave a playlist running. Kilohertz follows delayed stream upgrades and keeps track of the running Music process across brief gaps in macOS app listings.
- Choose a specific DAC, disconnect it and reconnect it during playback. Kilohertz waits for that device and leaves other outputs alone.
- Enable **Monitor Only** to compare rates with device changes and scripts disabled.

### Upgrading from a local build

Quit the older copy first. The 0.3.0 beta uses a new bundle identifier. Settings, saved device selections, scripts and Automation permission are separate from 0.2.x. Check your output and approve Music access again if prompted. The beta suspends switching while it detects the old local app or LosslessSwitcher.

### Known limitations

- Changing a shared output can briefly interrupt other audio. Matching rates does not guarantee bit-perfect or gapless playback.
- Music can report a temporary rate during buffering. The fallback relies on macOS log fields that can change or be unavailable.
- A device can reject a rate or expose only a limited set of formats. Bit-depth switching is optional and off by default.
- The development baseline was exercised with built-in speakers. External DAC compatibility needs hardware reports. See the [reconnection test](docs/Testing.md#check-dac-reconnection).

### Project history

Kilohertz contributors modified [Vincent Neo’s LosslessSwitcher](https://github.com/vincentneo/LosslessSwitcher/commit/d35aeed60291e04c6ac0aea1c3b1e21168c59c44) on 28 December 2026. The fork adds direct Music checks, verified device switching, a new menu, the Ribbon icon and automated tests. See the [license](LICENSE) and [third-party notices](THIRD-PARTY-NOTICES.txt).

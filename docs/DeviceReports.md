# Audio device test reports

See [tested audio outputs](Compatibility.md) for a summary of playback rates and reconnection results.

## Focusrite Scarlett 2i2 (4th Gen)

On 30–31 December 2026, we tested Kilohertz 0.3.0 Beta 6 (build 17) on an M4 MacBook Pro with macOS 27.3.1 and Music 1.7.3. For the timed checks, the Scarlett was the Mac’s default output over USB. Kilohertz used **System Default** with **Switch Automatically** on and **Switch Bit Depth** off.

| Playback check | Result | Median switch time |
| --- | --- | ---: |
| Let Music advance from 48 to 44.1 kHz | 10 of 10 passed | 248.5 ms |
| Skip directly from 96 to 44.1 kHz | 5 of 5 passed | 1,103 ms |

The [playback runner](Testing.md#test-a-wired-dac) observed one output change per transition. It timed each change from Music’s Playing notification to the first matching Core Audio reading with Music’s volume at zero.

In a separate headphone check, we let Music advance from 48 to 44.1 kHz, then skipped to 96 and back to 44.1 kHz. The Scarlett matched each rate. The listener heard brief gaps followed by clean playback. We didn’t time the gaps.

### Rapid skips on the Scarlett 2i2

The rapid skip, pause and resume test failed on the third sequence in both 48 kHz runs and on the first sequence in the 96 kHz run. Each time, the runner expected Music to return to the first song. Music reported a different song at 44.1 kHz and the Scarlett matched that rate.

### USB reconnection

We selected the Scarlett by name in Kilohertz and kept the MacBook Pro speakers as the macOS default. We unplugged the Scarlett at 44.1 kHz, changed songs while it was disconnected and reconnected it during playback. The speakers stayed at 44.1 kHz.

The [reconnection check](Testing.md#check-dac-reconnection) passed at 96 kHz. Kilohertz’s log confirmed a switch from 44.1 to 96 kHz. In an earlier run, the Scarlett returned just after the runner’s 60-second timeout. The log confirmed a switch from 44.1 to 48 kHz on that occasion. Neither switch needed a manual refresh.

### Sleep and wake

With the Scarlett still selected by name, we made it the Mac’s default output and put the Mac to sleep during a 96 kHz song. The [wake check](Testing.md#check-sleep-and-wake-recovery) first read 96 kHz 79 ms after wake and observed no rate changes. Music stayed paused for 12 seconds. We sent Play once through Music’s scripting interface and confirmed the same song advanced at 96 kHz. This passed the manual resume check. Automatic resumption remains unverified.

### Bit depth

With **System Default** selected and **Switch Bit Depth** on, the Scarlett matched 48 and 96 kHz at 24 bits. Core Audio exposed only 24-bit PCM on this output, so we couldn’t test a change between bit depths.

### Higher rates with Music paused

We ran [Kilohertz’s output controller](../Kilohertz/Logic/OutputDevices.swift) against the Scarlett using simulated song rates. Core Audio confirmed 44.1 → 88.2 → 176.4 → 192 → 44.1 kHz. Each new rate held for one second. Music playback at 88.2, 176.4 and 192 kHz remains untested.

## MacBook Pro speakers

The 0.3.0 release notes record these checks on built-in speakers. Each link gives the setup and results for that build.

| Kilohertz | Rates matched during playback | MacBook Pro |
| --- | --- | --- |
| [Beta 6](releases/v0.3.0-beta.6.md#what-we-tested) | 44.1 and 48 kHz | Apple silicon |
| [Beta 5](releases/v0.3.0-beta.5.md#what-we-tested) | 44.1 and 96 kHz | Apple silicon |
| [Beta 4](releases/v0.3.0-beta.4.md#automatic-track-changes) | 44.1 and 96 kHz | M4 |
| [Beta 3](releases/v0.3.0-beta.3.md#playback-tests) | 44.1, 48 and 96 kHz | M4 |
| [Beta 2](releases/v0.3.0-beta.2.md#switching-speed) | 44.1 and 48 kHz | M4 |

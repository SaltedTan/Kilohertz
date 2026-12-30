# Audio device test reports

See [tested audio outputs](Compatibility.md) for a summary of playback rates and reconnection results.

## Focusrite Scarlett 2i2 (4th Gen)

On 30 December 2026, we tested Kilohertz 0.3.0 Beta 6 (build 17) on an M4 MacBook Pro with macOS 27.3.1 and Music 1.7.3. The Scarlett was the Mac’s default output over USB. Kilohertz used **System Default** with **Switch Automatically** on and **Switch Bit Depth** off.

| Playback check | Result | Median switch time |
| --- | --- | ---: |
| Let Music advance from 48 to 44.1 kHz | 10 of 10 passed | 248.5 ms |
| Skip directly from 96 to 44.1 kHz | 5 of 5 passed | 1,103 ms |

The [playback runner](Testing.md#test-a-wired-dac) observed one output change per transition. It timed each change from Music’s Playing notification to the first matching Core Audio reading. Music’s volume was zero, so we didn’t measure audible gaps.

### Rapid skips on the Scarlett 2i2

The rapid skip, pause and resume test failed on the third sequence in both 48 kHz runs and on the first sequence in the 96 kHz run. Each time, the runner expected Music to return to the first song. Music reported a different song at 44.1 kHz and the Scarlett matched that rate.

### Higher rates with Music paused

We ran [Kilohertz’s output controller](../Kilohertz/Logic/OutputDevices.swift) against the Scarlett using simulated song rates. Core Audio confirmed 44.1 → 88.2 → 176.4 → 192 → 44.1 kHz. Each new rate held for one second. We haven’t tested Music playback at 88.2, 176.4 or 192 kHz, bit depth switching, sleep or reconnection on this device.

## MacBook Pro speakers

The 0.3.0 release notes record these checks on built-in speakers. Each link gives the setup and results for that build.

| Kilohertz | Rates matched during playback | MacBook Pro |
| --- | --- | --- |
| [Beta 6](releases/v0.3.0-beta.6.md#what-we-tested) | 44.1 and 48 kHz | Apple silicon |
| [Beta 5](releases/v0.3.0-beta.5.md#what-we-tested) | 44.1 and 96 kHz | Apple silicon |
| [Beta 4](releases/v0.3.0-beta.4.md#automatic-track-changes) | 44.1 and 96 kHz | M4 |
| [Beta 3](releases/v0.3.0-beta.3.md#playback-tests) | 44.1, 48 and 96 kHz | M4 |
| [Beta 2](releases/v0.3.0-beta.2.md#switching-speed) | 44.1 and 48 kHz | M4 |

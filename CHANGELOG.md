# Release notes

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

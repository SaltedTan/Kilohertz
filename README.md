<p align="center">
  <img src="Kilohertz/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x-256.png" width="104" alt="">
</p>
<h1 align="center">Kilohertz</h1>
<p align="center">
  Automatically match your Mac’s audio output to the sample rate of each song in Apple Music.
</p>
<p align="center">
  <strong>macOS 15+</strong> · Apple silicon and Intel
</p>
<p align="center">
  <strong><a href="https://github.com/SaltedTan/Kilohertz/releases/download/v0.3.0-beta.5/Kilohertz-0.3.0-beta.5-macOS.zip">Download Kilohertz 0.3.0 Beta 5</a></strong> · <a href="https://github.com/SaltedTan/Kilohertz/releases/tag/v0.3.0-beta.5">Release notes</a>
</p>

<p align="center">
  <img src="docs/Kilohertz.png" width="744" alt="Two example popovers. On the left, Music and the speakers match at 96 kHz. On the right, Monitor Only leaves the speakers at 48 kHz while Music plays at 96 kHz.">
  <br>
  <em>Simulated readings with Switch Automatically on at left and off at right.</em>
</p>

## Why Kilohertz?

When your playlist goes from a 96 kHz track to a 44.1 kHz track, your Mac’s output can stay at 96 kHz. Kilohertz makes the switch for you, so you can leave Audio MIDI Setup closed.

## Features

- **Switch automatically** when a new song starts or Music upgrades to lossless during playback.
- **Resume matching after sleep** when Music starts playing again, even if your output takes a moment to reconnect.
- [**Avoid extra switches**](docs/Switching.md#how-kilohertz-follows-music) when Music briefly reports 44.1 kHz while a high-resolution song loads or ends.
- **Compare Music and Output** in the menu bar popover. If the rates differ, Kilohertz explains why and suggests what to do next.
- **Choose which device Kilohertz adjusts** or follow your Mac’s default output. Music and macOS still control where sound plays.
- Turn off **Switch Automatically** to watch both rates in **Monitor Only** without changing the output or running scripts.
- Turn on **Launch at Login** to have Kilohertz ready when you sign in.
- Use **Copy Diagnostics** to see what happened during the last five switches. The report stays on your Mac until you share it.

## Installation

[Download Kilohertz for macOS](https://github.com/SaltedTan/Kilohertz/releases/download/v0.3.0-beta.5/Kilohertz-0.3.0-beta.5-macOS.zip) (ZIP). The same download includes Apple silicon and Intel builds. Settings carry over from earlier 0.3.0 betas.

<details>
<summary>Verify the download (optional)</summary>

Download the [SHA-256 checksum](https://github.com/SaltedTan/Kilohertz/releases/download/v0.3.0-beta.5/Kilohertz-0.3.0-beta.5-macOS.zip.sha256). Before unzipping, open Terminal, type `shasum -a 256`, add a space, drag in the ZIP and press Return. Compare the first 64 characters with the checksum in the file. If they differ, discard the ZIP.

</details>

1. Quit LosslessSwitcher and any running copy of Kilohertz.
2. Unzip the download and drag **Kilohertz** to **Applications**.
3. Open **Kilohertz** from **Applications**.

This beta is signed locally and Apple hasn’t notarized it. On first launch, macOS shows **“Kilohertz” Not Opened** (*Apple could not verify “Kilohertz” is free of malware…*). Click **Done** (not **Move to Trash**). If you trust the download, open **System Settings → Privacy & Security**, scroll to **Security**, click **Open Anyway** next to Kilohertz, click **Open Anyway** again in the confirmation dialog, and authenticate with Touch ID or an administrator password. [Apple’s guide](https://support.apple.com/en-us/102445) explains the warning.

If macOS instead reports that the app is damaged or will damage your computer, discard that copy.

## Getting started

Kilohertz lives in the menu bar and has no Dock icon. The welcome window shows you which rate or wave icon to look for. You’ll see it once, even if you’re upgrading from Beta 4.

1. Choose **Continue** or press Escape to skip the guide. If macOS asks whether Kilohertz can control Music, click **Allow** so Kilohertz can read the song’s sample rate.
2. For Apple Music streaming, turn on **Lossless Audio** in **Music → Settings → Playback**.
3. Play a song and click Kilohertz in the menu bar. Compare **Music** (the song) with **Output** (your device). Look for **Sample rates match**.

Choose **Settings…** (⌘,) in the popover to revisit the guide, change the menu bar display or turn on [**Launch at Login**](docs/Switching.md#settings-and-scripting).

## Frequently asked questions

**Do I need an external DAC?**

No. We’ve tested MacBook Pro speakers at 44.1, 48 and 96 kHz. If you use a DAC, select it in macOS and leave **Match sample rate on** set to **System Default** in Kilohertz.

**Why don’t the rates match?**

Give Music a few seconds to finish buffering. Check that **Switch Automatically** is on and quit any other copy of Kilohertz or LosslessSwitcher. Choose **Match Now** if it appears. If the device can’t match the song, the [popover](docs/Switching.md#reading-the-popover) shows the supported rate Kilohertz chose.

**What if Kilohertz can’t read Music’s rate?**

Start playback and choose **Check Current Track** or **Allow Music Access…**. If access was denied, open Kilohertz **Settings…** and choose **Open Automation Settings…**. Enable Music under Kilohertz, then return to **Last Access Check** and choose **Retry**. If Retry is disabled, play the next song.

**What if Music stays paused after my Mac wakes?**

Press **Play** in Music and Kilohertz will [check the song and output again](docs/Switching.md#sleep-and-wake). Kilohertz never starts playback for you.

**Why did the audio briefly cut out?**

Changing the rate can briefly interrupt every app using that device. Matching rates alone doesn’t guarantee gapless or bit-perfect playback.

## Feedback

If Kilohertz misses a switch, choose [**Copy Diagnostics**](docs/Switching.md#diagnostics) before refreshing the track. Review the text before pasting it into a [switching report](https://github.com/SaltedTan/Kilohertz/issues/new?template=switching.yml). Please omit song names, personal paths and serial numbers.

Using an external DAC? [Share a device report](https://github.com/SaltedTan/Kilohertz/issues/new?template=device.yml) with the model, connection, rates tested and what happened when you reconnected it. Successful tests help too.

See [Contributing](CONTRIBUTING.md) to suggest a feature, share a device test or open a pull request. Please [report security vulnerabilities privately](SECURITY.md).

## Credits and license

Kilohertz is an independent fork of [Vincent Neo’s LosslessSwitcher](https://github.com/vincentneo/LosslessSwitcher). It adds direct Music checks, verifies each switch and lets you monitor rates without changing them.

[GPLv3](LICENSE) · [Third-party notices](THIRD-PARTY-NOTICES.txt) · [Privacy and settings](docs/Switching.md#privacy-and-permissions) · [Changelog](CHANGELOG.md) · [Developer guide](docs/Testing.md)

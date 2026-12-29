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
  <strong><a href="https://github.com/SaltedTan/Kilohertz/releases/download/v0.3.0-beta.4/Kilohertz-0.3.0-beta.4-macOS.zip">Download Kilohertz 0.3.0 Beta 4</a></strong> · <a href="https://github.com/SaltedTan/Kilohertz/releases/tag/v0.3.0-beta.4">Release notes</a>
</p>

<p align="center">
  <img src="docs/Kilohertz.png" width="744" alt="Two example popovers. On the left, Music and the speakers match at 96 kHz. On the right, Monitor Only leaves the speakers at 48 kHz while Music plays at 96 kHz.">
  <br>
  <em>Development preview with simulated readings. Switch Automatically is on at left and off at right. Beta 4 uses the previous menu.</em>
</p>

## Why Kilohertz?

When your playlist goes from a 96 kHz track to a 44.1 kHz track, your Mac’s output can stay at 96 kHz. Kilohertz makes the switch for you, so you can leave Audio MIDI Setup closed.

## Features

- **Switch automatically** when a new song starts or Music upgrades to lossless during playback.
- **Resume matching after sleep** when Music starts playing again, even if your output takes a moment to reconnect.
- **Avoid extra switches** when Music briefly reports 44.1 kHz while a high-resolution song loads or ends.
- **Check the actual output rate** in the menu bar and compare it with the song’s rate.
- **Choose which device Kilohertz adjusts** or follow your Mac’s default output. Choose where sound plays in macOS.
- Use **Monitor Only** to watch both rates without changing your audio settings.
- Use **Copy Diagnostics** to see what happened during the last five switches. The report stays on your Mac until you share it.

## Installation

[Download Kilohertz for macOS](https://github.com/SaltedTan/Kilohertz/releases/download/v0.3.0-beta.4/Kilohertz-0.3.0-beta.4-macOS.zip) (ZIP). The same download works on Apple silicon and Intel Macs. Settings carry over from earlier 0.3.0 betas.

<details>
<summary>Verify the download (optional)</summary>

Download the [SHA-256 checksum](https://github.com/SaltedTan/Kilohertz/releases/download/v0.3.0-beta.4/Kilohertz-0.3.0-beta.4-macOS.zip.sha256). Before unzipping, open Terminal, type `shasum -a 256`, add a space, drag in the ZIP and press Return. Compare the first 64 characters with the checksum in the file. If they differ, discard the ZIP.

</details>

1. Quit LosslessSwitcher and any running copy of Kilohertz.
2. Unzip the download and drag **Kilohertz** to **Applications**.
3. Open **Kilohertz** from **Applications**.

Apple hasn’t notarized this beta. If macOS can’t verify Kilohertz, dismiss the alert. If you trust the download, go to **System Settings → Privacy & Security**, click **Open Anyway** next to Kilohertz and confirm. [Apple’s guide](https://support.apple.com/en-us/102445) explains the warning.

If macOS reports malware or a damaged app, discard that copy.

## Getting started

Kilohertz lives in the menu bar. It has no Dock icon or main window.

In the development build, a welcome window shows you which menu bar item to look for. Choose **Continue** or press Escape to skip it. Open the popover and choose **Settings…** (⌘,) to revisit the guide, change the menu bar display or turn on [**Launch at Login**](docs/Switching.md#settings-and-scripting).

1. In **Music → Settings → Playback**, turn on **Lossless Audio** for Apple Music streaming.
2. When macOS asks whether Kilohertz can control Music, click **Allow**. Kilohertz reads the song’s sample rate without changing your queue.
3. Play a song. Click the rate in the menu bar to see **Music** (the song) and **Output** (your device). Look for **Sample rates match**.

## Frequently asked questions

**Do I need an external DAC?**

No. We’ve tested MacBook Pro speakers at 44.1, 48 and 96 kHz. If you use a DAC, select it in macOS and leave Kilohertz on **System Default**. In Beta 4, open **Output Device**. In the development preview, click **Match sample rate on**.

**Why don’t the rates match?**

Give Music a few seconds to finish buffering. [Kilohertz briefly rechecks a drop to 44.1 kHz](docs/Switching.md#how-kilohertz-follows-music) if a high-resolution song is loading or about to end. Quit other copies of Kilohertz or LosslessSwitcher. In Beta 4, turn off **Monitor Only**. In the [development popover](docs/Switching.md#reading-the-popover), turn on **Switch Automatically**. If the device can’t match the song, Kilohertz chooses a supported rate.

**What if I see “Rate unavailable”?**

Start playback and choose **Check Current Track**. If Kilohertz needs permission, enable Music under **System Settings → Privacy & Security → Automation → Kilohertz**, then check again.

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

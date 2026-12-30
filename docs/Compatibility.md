# Tested audio outputs

The table lists rates where the output matched the song playing in Apple Music. Follow the version links to see which rates we tested on each build. Other Core Audio devices and rates may work too.

| Device | Connection | Playback rates (kHz) | Reconnection | Kilohertz version |
| --- | --- | --- | --- | --- |
| Focusrite Scarlett 2i2 (4th Gen) | USB | Verified at 44.1, 48 and 96 | [Verified when selected by name](DeviceReports.md#usb-reconnection) | [0.3.0 Beta 6](DeviceReports.md#focusrite-scarlett-2i2-4th-gen) |
| MacBook Pro speakers (Apple silicon) | Built-in | Verified at 44.1, 48 and 96 | N/A | [0.3.0 Betas 2–6](DeviceReports.md#macbook-pro-speakers) |

The **Scarlett 2i2** passed automatic track changes and direct skips. A listener reported brief gaps followed by clean playback on headphones. During [rapid skips with pause and resume](DeviceReports.md#rapid-skips-on-the-scarlett-2i2), Music sometimes played a different song than requested. The Scarlett matched the song that played.

## How to read the results

- **Verified** means the check passed on hardware we tested.
- **Community-reported** means a user shared a result we haven’t independently confirmed.
- **Partially working** means the check passed only in some cases. The linked report describes the limitation.
- **Untested** means we have no result for that check. **N/A** means the check doesn’t apply.

## Check your output

Choose your device in macOS. In Kilohertz, select **System Default** and turn on **Switch Automatically**. Play two songs at different rates your device supports. After each change, compare **Music** and **Output** in the [popover](Switching.md#reading-the-popover) with Audio MIDI Setup or your DAC’s display.

[Share a device report](https://github.com/SaltedTan/Kilohertz/issues/new?template=device.yml) even if every switch worked. Please omit song titles, personal paths, device IDs and serial numbers.

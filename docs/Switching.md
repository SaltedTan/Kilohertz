# How Kilohertz follows Music

Kilohertz remembers the running Music instance across track changes. macOS can temporarily omit Music from the list of open apps during a transition. If there is no known live instance when playback starts, Kilohertz retries the lookup four times over 2.8 seconds. A pause, a newer player event or Music quitting cancels those retries.

Kilohertz queries Music as soon as it receives a playback notification. Music can still report the previous song’s rate while the next stream buffers. It can also start in stereo and switch to lossless several seconds later without another notification. Kilohertz checks frequently during the first second, then less often for up to 24 seconds. Identical readings leave ongoing hardware verification alone. Each new player event cancels the previous checks. Decoder setup and preloading messages are ignored.

Starting with 0.3.0 Beta 2, Kilohertz sends Apple Events directly to the running Music process. It checks player state first and requests the current track’s sample rate only while Music is playing. The reads share a two-second timeout that begins after the Automation permission check. Even a valid rate can belong to the previous stream, so Kilohertz rechecks at 150 ms and 1.25 seconds in addition to its regular checks.

Starting with Beta 3, Kilohertz checks playback position when Music reports 44.1 kHz and the output is above 48 kHz. Music can report 44.1 kHz at position zero while a second 96 kHz song loads. Kilohertz leaves the output alone while that reading is uncertain.

If Music still reports 44.1 kHz at position zero after 850 ms, Kilohertz checks every 100 ms through 1.45 seconds. As soon as playback advances, it reads the rate again in case Music changed formats between queries. A different rate ends the wait immediately. At the scheduled 1.6-second check, Kilohertz accepts a fresh rate even if the position is still zero. A genuine drop to 44.1 kHz can take longer in this case, and streams that buffer longer can still cause an extra switch.

Music can also report 44.1 kHz just before a high-resolution song ends. If Kilohertz has already confirmed a rate above 48 kHz for this playback event and the output is also above 48 kHz, it checks the song’s duration when it sees that drop. In the final three seconds, Kilohertz keeps the output steady until the next player event. The next song gets an immediate check.

If no notification arrives, Kilohertz asks Music again after 3.5 seconds, even if the normal 24-second observation window has ended. It waits at most once per playback event and never applies a saved rate from the previous song. This can delay a genuine drop in the last few seconds.

Missing or invalid timing information skips the corresponding check. **Check Current Track**, **Monitor Only** and changes between 44.1 and 48 kHz skip both timing checks.

If Core Audio rejects a request or the new format does not take effect, Kilohertz waits 700 ms and reads the output again. It retries once if the same device still needs the change. Pausing, selecting another output or enabling Monitor Only cancels pending work.

Sometimes a scheduled check detects the next song’s rate just before Music announces the song. If Core Audio has already accepted the change, Kilohertz gives Music up to one second from that request to confirm the target. It postpones both verification and retries while it waits. If the fresh reading calls for the same output format on the same device, Kilohertz continues the original check. A matching hardware readback completes one entry in **Copy Diagnostics** and runs the optional post-switch script once.

If the new song needs a different format, Kilohertz stops the old verification. Core Audio can still finish a change it already accepted. Kilohertz allows the hardware the remainder of that same second to settle, then checks the latest track against the actual output again. It leaves unrelated manual changes alone.

## Reading the popover

In the development build, **Music** shows the song’s sample rate and **Output** shows the last rate read from the device. A dash means the reading is unavailable. Turn on **Settings → Switch Bit Depth** to show known bit depths.

**Match sample rate on** chooses the device Kilohertz adjusts. **System Default** follows changes to your Mac’s default output. Choose a device by name to keep adjusting it even when the default changes. The popover then lists the Mac’s default separately if it differs. To change where sound plays, use Sound settings or Music’s own output controls.

Turn off **Switch Automatically** to enter **Monitor Only**. This uses the same preference as the Monitor Only switch in Beta 4. A second switcher temporarily disables automatic changes without overwriting your choice.

- **Switching** shows the requested format. The output can briefly show the new rate while Kilohertz verifies it.
- **Sample rates match** compares the two rates. The bit depths can differ. **Selected device matches** means the rates match on the chosen device while the Mac has a different default.
- **Using 48 kHz**, for example, means the output can’t match the song and Kilohertz chose a supported alternative. No action is needed.
- **Match Now** checks Music again before adjusting an output that changed independently. If a change failed, **Open Audio MIDI Setup** lets you inspect the device. If the device catches up later, the heading updates. The original attempt stays in diagnostics and no script runs for a late match.
- **Allow Music Access…** asks macOS for permission. If access was denied, choose **Open Automation Settings…**, allow Music under Kilohertz and use **Check Current Track** to retry. If access is allowed and Music hasn’t reported a rate, try another song.
- A script failure appears separately from the rate comparison. Choose another script or clear it in **Settings → Run Script After Switching**.

**Check Current Track** (⌘R) waits until the current check or switch has finished before becoming available. It needs direct Music access. With direct reading off, play the next song or turn on **Settings → Read Current Track from Music**. If access failed and a playback report supplied a rate, the button stays disabled to preserve that reading.

## Sleep and wake

Starting with Beta 4, Kilohertz cancels pending checks, retries and verification when the Mac goes to sleep. On wake it forgets the previous song’s rate and looks up the current system default or the device you selected. A disconnected DAC stays selected even if it returns with a different Core Audio device number. Kilohertz leaves the speakers alone while it waits for that DAC.

Kilohertz looks for a running copy of Music for up to 2.8 seconds. It never launches Music or asks for new Automation permission on wake. If Music takes time to resume, Kilohertz makes up to five direct checks with 5.6 seconds of waiting in total. A pause, a new track, quitting Music or another sleep cancels the checks.

Only a fresh rate from a playing track can trigger a switch on wake. Kilohertz ignores playback reports from before sleep. With **Read Current Track from Music** off, it waits for a new playback event. If the output takes longer to return, a new song can start another device search.

## Privacy and permissions

The development build shows a welcome window once per Mac user account, including on the first launch after upgrading from Beta 4. Your settings carry over. To see the guide again, choose **Settings → Welcome to Kilohertz…** in the menu bar.

While the first welcome window is open, automatic checks can use existing Music access and fresh playback reports. They won’t bring up a permission alert. **Continue** lets Kilohertz ask macOS for access if Music is open and a direct reading is needed. Closing the window skips that request. A later playback event, app launch or manual check can still prompt you. To use playback reports alone, turn off **Settings → Read Current Track from Music**.

Kilohertz uses macOS Automation to read Music’s playback state and sample rate. When checking for a temporary rate, it can also read the playback position and track duration without storing either value. It listens for track changes and can read recent Core Media reports from the local unified log. It does not send telemetry or keep a listening history. Settings stored on this Mac include the selected device identifier and the path of any script you choose.

**Monitor Only** suppresses writes and post-switch scripts. It can still query Music. To skip Automation as well, quit Kilohertz and run `make monitor` from a source checkout. The separate [playback test tool](Testing.md) takes control of Music only when you run a live test.

Only choose scripts you trust. They run with your user permissions and can independently read files or use the network.

## Diagnostics

In 0.3.0 Beta 2 or later, choose **Copy Diagnostics** from the menu before refreshing the track or restarting Kilohertz. Paste the text into a note to review it before sharing. Kilohertz puts the report on this Mac’s clipboard and sends nothing.

The report includes the app and macOS versions, app architecture, selected output’s connection and model when available, supported rates, relevant settings and the last Music Automation result. Copying never requests permission, queries Music or changes the output. The report omits track names, device display names, unique identifiers and script paths. Check the model supplied by your audio driver for personal information.

**Requested** shows the format Kilohertz asked the device to use for the current decision. It can differ from **Music** when the device needs a fallback. **None** means Kilohertz made no request for that decision. The last five switches across all outputs stay in memory until you quit. Each entry groups retries with the original request. Detection time starts when Kilohertz begins checking Music. Verification time starts at the first hardware request and includes any retry.

### Detailed logs

The macOS unified log records player events, rate decisions, Core Audio requests and readbacks. To inspect the last five minutes without launching another copy, run this command in Terminal.

```sh
/usr/bin/log show --last 5m --info --style compact \
  --predicate 'process == "Kilohertz" AND subsystem == "io.github.saltedtan.kilohertz"'
```

The time on each `Applying Music rate` line measures detection from the start of the check. The later `Switch result` line shows when hardware verification finished. A zero rate means the reading was unavailable. When reporting a problem, share only the relevant lines after removing any personal information.

## Playback reports

When Music returns no rate or bit depth is requested, Kilohertz looks for a recent Core Media playback report from the running Music process. Direct checks continue while the search runs. If a report supplies the first rate, Kilohertz applies it immediately and keeps checking for changes. A later direct reading or a newer report can update the rate without another track notification. Repeated reports cannot undo a newer switch. With **Switch Bit Depth** enabled, Kilohertz waits for the report to choose the rate and depth together.

Reports can arrive just before the track-change notification. Kilohertz limits the search to the current transition and never replays old reports on launch. An unavailable rate leaves the output unchanged. This fallback depends on macOS logging access and undocumented report fields that can change between releases. It requires no private logging profile. Kilohertz does not store track names.

## Settings and scripting

In the development build, click the menu bar rate or wave icon and choose **Settings…** (⌘,). Changes take effect immediately. Use the popover for **Switch Automatically** and output selection.

- **Launch at Login** opens Kilohertz in the menu bar when you sign in to your Mac. It’s opt-in. Kilohertz reads the current setting from macOS. If approval is needed, choose **Open Login Items…**, allow Kilohertz in System Settings and return to Kilohertz. Turning it off leaves the current session running.
- **Menu Bar Display** shows either the output rate or the wave icon. Your choice carries over from **Show Icon Instead of Rate**.
- **Read Current Track from Music** enables the direct query. With it off, detection waits for a new playback report and can miss local files or resumed tracks.
- **Last Access Check** shows the most recent Music permission result. Opening Settings doesn’t ask for access. If access was denied, choose **Open Automation Settings…**, allow Music under Kilohertz and click **Retry** in Kilohertz Settings. If the result is **Unavailable**, open Music and choose **Retry**. This uses the same safeguards as **Check Current Track** in the popover.
- **Prefer Same Rate Family** falls back to a lower supported multiple of 44.1 or 48 kHz when the exact rate is unavailable. Otherwise Kilohertz picks the nearest supported rate.
- **Switch Bit Depth** is off by default. When the source depth is known, Kilohertz looks for a compatible PCM container at the chosen rate. A 24-bit track can use a 32-bit output container.
- **Run Script After Switching** invokes a chosen executable only after the hardware confirms a change. Arguments are the observed rate in Hz and, if available, the output bit depth.
- AppleScript clients can use `tell application "Kilohertz" to get latest sample rate` to read the selected output in Hz.

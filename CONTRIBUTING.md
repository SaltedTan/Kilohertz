# Contributing to Kilohertz

You can help by reporting a missed switch, sharing a DAC test, improving the documentation or proposing a change. Please follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## Report a problem or suggest a feature

[Search existing issues](https://github.com/SaltedTan/Kilohertz/issues) first. If you find a match, add any new details there. Otherwise, [choose an issue form](https://github.com/SaltedTan/Kilohertz/issues/new/choose).

- For a missed switch, include the Music and Output rates and what happened just before the change. If available, use [Copy Diagnostics](docs/Switching.md#diagnostics) before refreshing the track.
- For a [device report](https://github.com/SaltedTan/Kilohertz/issues/new?template=device.yml), share the model, connection, rates tested and whether you selected the device by name or used System Default. Successful tests help too.
- For a feature request, describe what you’re trying to do and how you’d like Kilohertz to behave.

Review text and screenshots for song titles, personal paths, device IDs and serial numbers before posting. Report possible vulnerabilities [privately](SECURITY.md).

## Update the compatibility table

Add the device and connection to [tested audio outputs](docs/Compatibility.md). Link the tested version to a [test report](docs/DeviceReports.md), release notes or a public device issue. Include the Mac chip, macOS version, Kilohertz build and output selection in the linked results.

List only rates that matched during Music playback. Keep advertised rates, simulated checks and timings in the report. Use the [result labels](docs/Compatibility.md#how-to-read-the-results) for playback and reconnection separately. If a check only partly worked, describe what failed.

## Make a change

1. Fork [SaltedTan/Kilohertz](https://github.com/SaltedTan/Kilohertz) and create a branch from its current `main`.
2. Use macOS 15 or later with Xcode 26 or later for code changes. See the [developer guide](docs/Testing.md) for setup and build instructions.
3. Keep the change focused. When fixing a bug, add a regression test that reproduces it where practical.
4. Open a pull request against `SaltedTan/Kilohertz` on `main`. Explain the change, link related issues and describe what you tested and any remaining gaps.

## Choose the right checks

| Change | Suggested checks |
| --- | --- |
| Documentation | Check the rendered text and links. You can skip app tests. |
| Website | Open [docs/index.html](docs/index.html) directly in a browser. Try both switching modes on desktop and mobile, check reduced motion and verify the release links. |
| Playback or switching logic | Run `make test`. It works offline without Music or a DAC. |
| DAC test runner | Run `make test-dac` for the focused simulations. |
| App or menu | Run `make build DIST=dist/preview` and quit any running copy before opening the new one. |

Live playback tests are optional. They can interrupt other audio and replace the Playing Next queue. Read the [playback instructions](docs/Testing.md#automate-playback-on-the-built-in-speakers) first. Keep local playlist files and signing material out of commits.

GitHub Actions runs [documentation and website checks](docs/Testing.md#continuous-integration) on every pull request and push to `main`. Changes outside the documentation, website and issue or pull request templates also require the offline tests and a verified universal macOS package. Pull requests must be up to date with `main` and pass the `check` job before a squash merge.

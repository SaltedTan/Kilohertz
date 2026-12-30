# Contributing to Kilohertz

You can help by reporting a missed switch, sharing a DAC test, improving the documentation or proposing a change. Please follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## Report a problem or suggest a feature

[Search existing issues](https://github.com/SaltedTan/Kilohertz/issues) first. If you find a match, add any new details there. Otherwise, [choose an issue form](https://github.com/SaltedTan/Kilohertz/issues/new/choose).

- For a missed switch, include the Music and Output rates and what happened just before the change. If available, use [Copy Diagnostics](docs/Switching.md#diagnostics) before refreshing the track.
- For a device report, share the model, connection, rates tested and whether you selected the device by name or used System Default. Successful tests help too.
- For a feature request, describe what you’re trying to do and how you’d like Kilohertz to behave.

Review text and screenshots for song titles, personal paths, device IDs and serial numbers before posting. Report possible vulnerabilities [privately](SECURITY.md).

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

GitHub Actions runs the offline tests and verifies a universal macOS package. Pull requests must be up to date with `main` and pass the `check` job before a squash merge.

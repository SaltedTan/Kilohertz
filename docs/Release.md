# Preparing a Kilohertz beta

The 0.3.0 betas use an ad hoc signature. Expect Gatekeeper to ask for approval on a downloaded copy. The Makefile, [preparation script](../Tools/PrepareBeta.sh) and [CI workflow](../.github/workflows/ci.yml) build and verify the archives without creating a tag, publishing a release or submitting an app to Apple.

## Verify a build

Use Xcode 26 or later. Check the marketing version, build number and bundle ID in both Xcode configurations. Keep the ID `io.github.saltedtan.kilohertz` stable across upgrades.

For a new build, use a clean checkout and an empty output directory. Keep any previously tested archive intact. Rebuilding can change the signature and checksum.

```sh
make test
make package DIST=dist/candidate
```

The package target verifies the extracted app’s signature, architectures, Automation entitlement and bundled licenses. It also checks for local user paths. Record the source commit and keep the resulting ZIP and its checksum together.

- Check the [changelog](../CHANGELOG.md), [README](../README.md), screenshot, issue forms, dependency pins and licenses. Update the notices when dependencies change.
- Review the public files and commit metadata. Exclude private playlist configurations, logs, credentials and signing material. Scan with `gitleaks git --redact` if available.
- Test the actual ZIP on a Mac with Gatekeeper enabled. Follow the [installation steps](../README.md#installation), including **Open Anyway** if prompted. Stop if macOS reports malware or damage.
- Run the [first-launch and playback checks](Testing.md). Verify consent, denial, recovery, relaunch and the version under **About Kilohertz**. Record the hardware, macOS version and SHA-256 of the ZIP you tested.

## Assemble the free beta

From the repository root, use the tested ZIP, its original build commit and the source revision intended for the release. Write the release notes in `docs/releases/<tag>.md` before exporting the source tree.

| Release | Build | Build commit | macOS ZIP SHA-256 |
| --- | --- | --- | --- |
| [0.3.0 Beta 6](releases/v0.3.0-beta.6.md) | 17 | `214d7c6` | `c38b0c11edb44e80a2f54810a4862ba24637b8cb4ce27f825c01608cd0ec183d` |
| [0.3.0 Beta 5](releases/v0.3.0-beta.5.md) | 16 | `02f3a75` | `d11a3efcff945d99bf985ef0668610b7c729e8db5fe690e811dd77ab0c7d489d` |
| [0.3.0 Beta 4](releases/v0.3.0-beta.4.md) | 15 | `40a6145` | `f83d5c2f09f8e48cbf66c7b9ba29b8338266435764e5285d16ea0d6cbeaaa791` |
| [0.3.0 Beta 3](releases/v0.3.0-beta.3.md) | 14 | `51c4d27` | `ace7c546592c1572192f42bab1531c6ab4592772086a6380ba70b801d240c9e8` |
| [0.3.0 Beta 2](releases/v0.3.0-beta.2.md) | 13 | `e608724` | `1d1c0695f51d2364f882e03c718448826762a51fae5befedf3596562219aba66` |
| [0.3.0 Beta 1](releases/v0.3.0-beta.1.md) | 12 | `fe89151` | `93578dc3c667589ac4a58630825b5b2697dd67563b4fe7a2e8e935b2934c64aa` |

```sh
Tools/PrepareBeta.sh v0.3.0-beta.6 \
  dist/0.3.0-17/Kilohertz-0.3.0-17-local.zip 214d7c6 HEAD
(cd dist/v0.3.0-beta.6/assets && shasum -a 256 -c *.sha256)
```

The final argument defaults to `HEAD`. Local edits are included only if the supplied Git tree contains them. The script rejects changes to the app inputs since the tested build. It copies the verified app ZIP unchanged, exports the project from the requested tree and includes both libraries’ sources and licenses from the pinned Xcode checkouts in `.build/xcode/SourcePackages/checkouts`. Those checkouts are populated by the app build. The source ZIP’s `Dependencies` folder is for reference. Xcode resolves the original pins when rebuilding.

The script refuses to overwrite an existing candidate. Set `DIST` to a fresh output directory to repeat preparation. Check the app commit and SHA-256 above when comparing candidates with the same version and build.

- **assets/** contains the universal macOS ZIP, the source ZIP and their individual SHA-256 files. Keep the four files together.
- **RELEASE_NOTES.md** contains the GitHub release text. Check its asset names and installation steps.
- **MANIFEST.txt** records the proposed tag, app build, original app commit and project source tree. Keep this record locally.

## Before publishing

1. Confirm the intended release commit’s tree (`git rev-parse 'HEAD^{tree}'`) matches the source tree in the manifest. Extract the source ZIP and run the build and offline tests from it.
2. Confirm that `origin/main` points to [SaltedTan/Kilohertz](https://github.com/SaltedTan/Kilohertz) and contains the tested changes. The `losslessswitcher` remote is for fetching upstream history only. Preserve the original history, attribution and GPLv3 license.
3. Once publication is authorized, use the matching commit for the proposed tag and mark the GitHub release as a **prerelease**. Use the prepared notes and attach all four assets, including the corresponding source and build instructions. Confirm CI passes.
4. Verify the downloads and checksums. Check that the README and changelog link to the published release and both download buttons on the [website](index.html) point to the tested ZIP.

## Optional Developer ID distribution

A future notarized release needs a Developer ID Application certificate and an Apple notarization account. Keep credentials in Keychain. Use Xcode Organizer to archive the exact release commit for **Any Mac** and, when authorized, distribute via the Developer ID flow. Preserve hardened runtime, the Automation entitlement and a secure timestamp.

Check the exported, stapled app before making a new ZIP. Repeat installation tests and generate fresh checksums for those bytes. Update the signing guidance in the README and release notes.

```sh
codesign --verify --strict --all-architectures --verbose=2 Kilohertz.app
codesign -dv --verbose=4 Kilohertz.app
codesign -d --entitlements - Kilohertz.app
lipo -archs Kilohertz.app/Contents/MacOS/Kilohertz
xcrun stapler validate Kilohertz.app
spctl --assess --type execute --verbose=4 Kilohertz.app
```

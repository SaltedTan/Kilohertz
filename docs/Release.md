# Preparing a Kilohertz beta

This guide separates local verification from public distribution. Neither the Makefile nor the [CI workflow](../.github/workflows/ci.yml) publishes a release or sends an app to Apple.

## Local verification

Use a clean source checkout and Xcode 26 or newer. Confirm the marketing version, build number and bundle identifier in both Xcode configurations. For 0.3.0 (12) the identifier is `io.github.saltedtan.kilohertz`. Keep the identifier stable across releases so settings and permissions continue to work.

```sh
make test
make package DIST=dist/0.3.0-12
(cd dist/0.3.0-12 && shasum -a 256 -c Kilohertz-0.3.0-12-local.zip.sha256)
```

The package target builds an ad hoc signed app and unpacks its ZIP. It checks the signature, both architectures, the Automation entitlement and the bundled license files. It also rejects executables containing local user paths. The `-local.zip` is for development only. Its checksum applies only to those exact bytes.

- Check the [release notes](../CHANGELOG.md), [README](../README.md), screenshot, issue forms, dependency pins and license texts. Update the notices if a dependency changes.
- Review the files and commit metadata intended for public view. Inspect the history with `gitleaks git --redact` if available. Exclude local test configurations, paths, logs, signing material and personal data.
- When preparing a new repository, push only the intended branch and its release tag. The fork inherits upstream tags and history. Preserve the original copyright, license and attribution.
- Run the [live checks](Testing.md) separately on a test Mac. Check the version under **About Kilohertz**, first launch with Music closed, consent and denial, monitoring, ordinary playlist transitions, rapid skips and quitting. Record what hardware and OS versions were actually tested.

## Distribution signing

For a downloadable beta, use a **Developer ID Application** certificate and a configured Apple notarization account. Confirm ownership of the identifier before the first public build. Keep signing keys and notarization credentials in Keychain. Never put them in the repository, workflow or release ZIP.

1. From the exact candidate commit, select the Kilohertz scheme in Xcode, choose **Any Mac** and use **Product → Archive**. Verify the archived version, build and team in Organizer.
2. When authorized to send the build to Apple, use Organizer’s **Distribute App → Developer ID** flow for direct distribution with notarization. Retain hardened runtime, the Music Automation entitlement and a secure timestamp. Export the accepted, stapled app into an empty directory.
3. Check the exported app with the commands below. Use the final signed app for installation tests. Running `make package` again would generate a new ad hoc build.

```sh
codesign --verify --strict --all-architectures --verbose=2 Kilohertz.app
codesign -dv --verbose=4 Kilohertz.app
codesign -d --entitlements - Kilohertz.app
lipo -archs Kilohertz.app/Contents/MacOS/Kilohertz
if LC_ALL=C grep -aFq '/Users/' Kilohertz.app/Contents/MacOS/Kilohertz; then echo "Check for local paths before distribution"; fi
xcrun stapler validate Kilohertz.app
spctl --assess --type execute --verbose=4 Kilohertz.app
```

Expect a Developer ID Application authority, the intended team and bundle ID, hardened runtime, a timestamp, Apple Events permission, both `arm64` and `x86_64`, a valid ticket and a successful Gatekeeper assessment.

## Final archive and GitHub prerelease

From the export directory, create the ZIP and its checksum after signing and stapling.

```sh
ditto -c -k --sequesterRsrc --keepParent Kilohertz.app Kilohertz-0.3.0-macOS.zip
shasum -a 256 Kilohertz-0.3.0-macOS.zip > Kilohertz-0.3.0-macOS.zip.sha256
shasum -a 256 -c Kilohertz-0.3.0-macOS.zip.sha256
```

- Expand the final ZIP on a clean Mac, repeat the signature and Gatekeeper checks and test the copy in **Applications**. Check the Automation prompt and settings after relaunch.
- Prepare a GitHub prerelease for the exact source commit. Include the signed archive, its checksum, installation steps, known limitations and a link to the matching complete source and build instructions under GPLv3. Retain access to the pinned dependency sources. Verify the source archive actually builds.
- Confirm the release tag, source links and asset names before updating the README with a download link. Keep the beta marked as a prerelease until stable.

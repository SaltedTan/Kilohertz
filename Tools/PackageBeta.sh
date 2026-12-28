#!/bin/bash
# Package a local test build. No credentials, network access or release upload.
set -euo pipefail

app=${1:?Expected the path to Kilohertz.app}
out=${2:?Expected the output directory}
plist="$app/Contents/Info.plist"
read_plist() { /usr/bin/plutil -extract "$1" raw "$plist"; }
fail() { echo "Packaging failed. $*" >&2; exit 1; }

version=$(read_plist CFBundleShortVersionString)
build=$(read_plist CFBundleVersion)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && $build =~ ^[0-9]+$ ]] || fail "Invalid app version."
[[ $(read_plist CFBundleIdentifier) == io.github.saltedtan.kilohertz ]] || fail "Unexpected bundle ID."
[[ $(read_plist LSUIElement) == true && $(read_plist LSMinimumSystemVersion) == 15.0 ]] || fail "Check the target and menu bar settings."
[[ -n $(read_plist NSAppleEventsUsageDescription) ]] || fail "Missing Music permission description."
[[ $(read_plist OSAScriptingDefinition) == Kilohertz.sdef ]] || fail "Missing scripting dictionary."

name="Kilohertz-$version-$build-local.zip"
mkdir -p "$out"
work=$(mktemp -d "$out/.package.XXXXXX")
trap 'rm -rf "$work"' EXIT

/usr/bin/ditto -c -k --norsrc --keepParent "$app" "$work/$name"
/usr/bin/ditto -x -k "$work/$name" "$work/check"
copy="$work/check/Kilohertz.app"
/usr/bin/codesign --verify --strict --all-architectures "$copy"
if LC_ALL=C /usr/bin/grep -aFq '/Users/' "$copy/Contents/MacOS/Kilohertz"; then
    fail "The executable contains a local user path. Check Release symbol stripping."
fi
for arch in arm64 x86_64; do
    /usr/bin/lipo "$copy/Contents/MacOS/Kilohertz" -verify_arch "$arch" || fail "Missing $arch executable."
done
/usr/bin/codesign -d --entitlements - --xml "$copy" > "$work/entitlements.plist"
[[ $(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.automation.apple-events' "$work/entitlements.plist") == true ]] || fail "Missing Automation entitlement."
for resource in AppIcon.icns Assets.car Kilohertz.sdef; do
    [[ -s "$copy/Contents/Resources/$resource" ]] || fail "Missing $resource."
done
for notice in LICENSE THIRD-PARTY-NOTICES.txt; do
    cmp "$notice" "$copy/Contents/Resources/$notice" || fail "Check $notice in the app bundle."
done
(
    cd "$work"
    /usr/bin/shasum -a 256 "$name" > "$name.sha256"
    /usr/bin/shasum -a 256 -c "$name.sha256"
)
mv "$work/$name" "$work/$name.sha256" "$out/"
echo "Local test archive $out/$name"

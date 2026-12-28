#!/bin/bash
# Assemble local prerelease files from an already tested ZIP. No GitHub or Apple services.
set -euo pipefail

fail() { echo "Beta preparation failed. $*" >&2; exit 1; }
[[ $# -ge 3 && $# -le 4 ]] || fail "Usage: $0 vX.Y.Z-beta.N tested.zip build-commit [source-ref]"
tag=$1
archive=$2
build_commit=$(git rev-parse --verify "$3^{commit}")
tree=$(git rev-parse --verify "${4:-HEAD}^{tree}")
[[ $tag =~ ^v([0-9]+\.[0-9]+\.[0-9]+)-beta\.[1-9][0-9]*$ ]] || fail "Invalid beta tag."
version=${BASH_REMATCH[1]}
name="Kilohertz-${tag#v}"
out="${DIST:-dist}/$tag"
[[ ! -e $out ]] || fail "$out already exists. Choose a separate DIST directory."
git diff --quiet "$build_commit" "$tree" -- Kilohertz Kilohertz.xcodeproj Makefile LICENSE THIRD-PARTY-NOTICES.txt ||
    fail "App inputs changed since the tested build. Build and test a new ZIP."

mkdir -p "$(dirname "$out")"
work=$(mktemp -d "$(dirname "$out")/.beta.XXXXXX")
trap 'rm -rf "$work"' EXIT
assets="$work/release/assets"
src="$work/$name"
mkdir -p "$src" "$assets"
git archive "$tree" | tar -xf - -C "$src"
cp "$src/docs/releases/$tag.md" "$work/release/RELEASE_NOTES.md"

# Preserve the tested download byte for byte, including its original signature.
app_zip="$name-macOS.zip"
cp "$archive" "$assets/$app_zip"
expected=$(awk 'NR == 1 {print $1}' "$archive.sha256")
[[ $expected =~ ^[0-9a-f]{64}$ ]] || fail "Missing or invalid app checksum."
(cd "$assets"; printf '%s  %s\n' "$expected" "$app_zip" | shasum -a 256 -c -)
ditto -x -k "$assets/$app_zip" "$work/check"
app="$work/check/Kilohertz.app"
info="$app/Contents/Info.plist"
[[ $(plutil -extract CFBundleIdentifier raw "$info") == io.github.saltedtan.kilohertz ]] || fail "Unexpected app."
[[ $(plutil -extract CFBundleShortVersionString raw "$info") == "$version" ]] || fail "Version mismatch."
build=$(plutil -extract CFBundleVersion raw "$info")
notes="$work/release/RELEASE_NOTES.md"
[[ $build =~ ^[0-9]+$ ]] && grep -Eq "Build $build([^0-9]|$)" "$notes" || fail "Check the release notes build number."
grep -Fq "$app_zip" "$notes" && grep -Fq "$name-source.zip" "$notes" || fail "Check the release notes asset names."
codesign --verify --strict --all-architectures "$app"
codesign -d --entitlements - --xml "$app" > "$work/entitlements.plist"
[[ $(plutil -extract 'com\.apple\.security\.automation\.apple-events' raw "$work/entitlements.plist") == true ]] || fail "Missing Music Automation entitlement."
for arch in arm64 x86_64; do
    lipo "$app/Contents/MacOS/Kilohertz" -verify_arch "$arch"
done
for notice in LICENSE THIRD-PARTY-NOTICES.txt; do
    cmp "$src/$notice" "$app/Contents/Resources/$notice"
done

# Include the source for both statically linked libraries at their resolved revisions.
pins="$src/Kilohertz.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
deps="$src/Dependencies"
mkdir "$deps"
i=0
while identity=$(plutil -extract "pins.$i.identity" raw "$pins" 2>/dev/null); do
    revision=$(plutil -extract "pins.$i.state.revision" raw "$pins")
    [[ $revision =~ ^[0-9a-f]{40}$ ]] || fail "Invalid pin for $identity."
    case "$identity" in
        simplycoreaudio) repo=SimplyCoreAudio; files=(Package.swift Sources LICENSE.md) ;;
        swift-atomics) repo=swift-atomics; files=(Package.swift Sources LICENSE.txt Utilities generate-sources) ;;
        *) fail "Review source and licensing for new dependency $identity." ;;
    esac
    git -C ".build/xcode/SourcePackages/checkouts/$repo" archive --prefix="$repo/" "$revision" "${files[@]}" |
        tar -xf - -C "$deps"
    printf '%s %s\n' "$repo" "$revision" >> "$deps/REVISIONS.txt"
    i=$((i + 1))
done
[[ -d $deps/SimplyCoreAudio/Sources && -d $deps/swift-atomics/Sources ]] || fail "Missing dependency sources."
(cd "$work"; zip -Xqr "release/assets/$name-source.zip" "$name")
(
    cd "$assets"
    for zipfile in "$app_zip" "$name-source.zip"; do
        unzip -tq "$zipfile"
        shasum -a 256 "$zipfile" > "$zipfile.sha256"
        shasum -a 256 -c "$zipfile.sha256"
    done
)
printf 'Proposed tag %s\nApp build %s\nApp commit %s\nSource tree %s\n' \
    "$tag" "$build" "$build_commit" "$tree" > "$work/release/MANIFEST.txt"
mv "$work/release" "$out"
echo "Local beta prepared at $out"

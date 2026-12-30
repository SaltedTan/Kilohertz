PROJECT = Kilohertz.xcodeproj
BUILD = .build/xcode
APP = $(BUILD)/Build/Products/Release/Kilohertz.app
DIST ?= dist

.PHONY: build package test test-docs test-replay test-dac test-live test-skip test-stress test-preflight test-reconnect test-wake diagnose monitor

build:
	xcodebuild -project $(PROJECT) -scheme Kilohertz -destination 'generic/platform=macOS' \
		-configuration Release -derivedDataPath "$(CURDIR)/$(BUILD)" \
		-onlyUsePackageVersionsFromResolvedFile -skipPackageUpdates \
		$(if $(filter 1,$(MUSIC_TIMING)),SWIFT_ACTIVE_COMPILATION_CONDITIONS=KILOHERTZ_TIMING) \
		CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO build
	ditto "$(APP)" "$(DIST)/Kilohertz.app"
	codesign --verify --strict "$(DIST)/Kilohertz.app"

package: build
	Tools/PackageBeta.sh "$(DIST)/Kilohertz.app" "$(DIST)"

test:
	swift test

test-docs:
	lychee --offline --include-fragments --no-progress '*.md' '.github/pull_request_template.md' 'docs/**/*.md' 'docs/index.html' 'docs/site/*.css'
	for script in docs/site/*.js; do node --check "$$script" || exit 1; done
	yamllint -d '{extends: relaxed, rules: {line-length: disable}}' .github/ISSUE_TEMPLATE

test-replay:
	swift test --filter RecordedPlaybackTests

test-dac:
	swift test --filter DACRunnerTests

test-live test-skip test-stress test-preflight test-reconnect test-wake:
	swift run PlaybackTest $(patsubst test-%,%,$@)

diagnose: build
	"$(DIST)/Kilohertz.app/Contents/MacOS/Kilohertz" --diagnose

monitor: build
	"$(DIST)/Kilohertz.app/Contents/MacOS/Kilohertz" --monitor-only

PROJECT = Kilohertz.xcodeproj
BUILD = .build/xcode
APP = $(BUILD)/Build/Products/Release/Kilohertz.app
DIST ?= dist

.PHONY: build test diagnose monitor

build:
	xcodebuild -project $(PROJECT) -scheme Kilohertz -destination 'generic/platform=macOS' \
		-configuration Release -derivedDataPath "$(CURDIR)/$(BUILD)" \
		CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO build
	ditto "$(APP)" "$(DIST)/Kilohertz.app"
	codesign --verify --strict "$(DIST)/Kilohertz.app"

test:
	swift test

diagnose: build
	"$(DIST)/Kilohertz.app/Contents/MacOS/Kilohertz" --diagnose

monitor: build
	"$(DIST)/Kilohertz.app/Contents/MacOS/Kilohertz" --monitor-only

SHELL := /bin/bash
.DELETE_ON_ERROR:

APP       := VitalsBar
BUNDLE_ID := com.imnotbink.VitalsBar
VERSION   := $(shell cat VERSION)
BUILD_NO  := $(shell awk -F. '{print $$1*10000+$$2*100+$$3}' VERSION)
BUILD     := build

# Signed outside the project folder: Finder and iCloud add attributes to files
# in Downloads and Documents, and codesign rejects those.
STAGE     := $(shell getconf DARWIN_USER_TEMP_DIR)$(BUNDLE_ID)-build
BUNDLE    := $(STAGE)/$(APP).app
SWIFTC    := swiftc -swift-version 6 -target arm64-apple-macos13.0 -parse-as-library

CORE      := $(wildcard Sources/Core/*.swift)
SOURCES   := $(CORE) $(wildcard Sources/Sampling/*.swift Sources/App/*.swift)

.PHONY: app test report run dmg clean check-version

app: check-version
	rm -rf "$(STAGE)" "$(BUILD)/$(APP).app"
	mkdir -p "$(BUNDLE)/Contents/MacOS" "$(BUNDLE)/Contents/Resources" "$(BUILD)"
	cp Resources/Info.plist "$(BUNDLE)/Contents/Info.plist"
	plutil -replace CFBundleShortVersionString -string "$(VERSION)" "$(BUNDLE)/Contents/Info.plist"
	plutil -replace CFBundleVersion -string "$(BUILD_NO)" "$(BUNDLE)/Contents/Info.plist"
	plutil -replace CFBundleIdentifier -string "$(BUNDLE_ID)" "$(BUNDLE)/Contents/Info.plist"
	cp Resources/AppIcon.icns "$(BUNDLE)/Contents/Resources/AppIcon.icns"
	$(SWIFTC) -O -whole-module-optimization $(SWIFT_EXTRA) $(SOURCES) -o "$(BUNDLE)/Contents/MacOS/$(APP)"
	strip -rSTx "$(BUNDLE)/Contents/MacOS/$(APP)"
	codesign --force --sign - --options runtime "$(BUNDLE)"
	codesign --verify --strict "$(BUNDLE)"
	ditto --noextattr --noqtn "$(BUNDLE)" "$(BUILD)/$(APP).app"
	@echo "Built $(BUILD)/$(APP).app $(VERSION) ($(BUILD_NO))"

test:
	mkdir -p "$(BUILD)"
	$(SWIFTC) $(CORE) Tests/TestRunner.swift -o "$(BUILD)/$(APP)Tests"
	"$(BUILD)/$(APP)Tests"

# Prints one real measurement, to compare with Activity Monitor.
report: app
	"$(BUILD)/$(APP).app/Contents/MacOS/$(APP)" --report

# Replaces a copy started by an earlier `make run`, not the installed one.
run: app
	pkill -f "$$PWD/$(BUILD)/$(APP).app/Contents/MacOS/$(APP)" || true
	open -n "$(BUILD)/$(APP).app"

dmg: app
	Scripts/make-dmg.sh "$(BUNDLE)" "$(BUILD)/$(APP).dmg"
	cd "$(BUILD)" && shasum -a 256 "$(APP).dmg" > "$(APP).dmg.sha256" && cat "$(APP).dmg.sha256"

clean:
	rm -rf "$(BUILD)" "$(STAGE)"

check-version:
	@[[ "$(VERSION)" =~ ^[0-9]+\.[0-9]+\.[0-9]+$$ ]] || { echo "VERSION must look like 1.2.3, not '$(VERSION)'"; exit 1; }
	@grep -q "^## $(VERSION) " CHANGELOG.md || { echo "CHANGELOG.md has no entry for $(VERSION)"; exit 1; }

APP_NAME := VitalsBar
HELPER_NAME := VitalsBarGPUHelper
BUILD_DIR := build
APP_BUNDLE := $(BUILD_DIR)/$(APP_NAME).app
APP_ZIP := $(BUILD_DIR)/$(APP_NAME).app.zip
APP_CONTENTS := $(APP_BUNDLE)/Contents
APP_MACOS := $(APP_CONTENTS)/MacOS
APP_DAEMONS := $(APP_CONTENTS)/Library/LaunchDaemons
STAGING_DIR := /tmp/vitalsbar-build
STAGING_APP_BUNDLE := $(STAGING_DIR)/$(APP_NAME).app
STAGING_CONTENTS := $(STAGING_APP_BUNDLE)/Contents
STAGING_MACOS := $(STAGING_CONTENTS)/MacOS
STAGING_DAEMONS := $(STAGING_CONTENTS)/Library/LaunchDaemons
SWIFTC := swiftc
SWIFT_FLAGS := -target arm64-apple-macos13.0

CORE_SOURCES := $(wildcard Sources/Core/*.swift)
APP_SOURCES := $(CORE_SOURCES) $(wildcard Sources/App/*.swift)
HELPER_SOURCES := $(CORE_SOURCES) $(wildcard Sources/GPUHelper/*.swift)
TEST_SOURCES := $(CORE_SOURCES) $(wildcard Tests/*.swift)

APP_DMG := $(BUILD_DIR)/$(APP_NAME).dmg
DMG_STAGING := $(STAGING_DIR)/dmg

.PHONY: all app test clean run dmg

all: app test

app:
	rm -rf "$(STAGING_DIR)" "$(APP_BUNDLE)"
	mkdir -p "$(STAGING_MACOS)" "$(STAGING_DAEMONS)" "$(STAGING_CONTENTS)/Resources" "$(BUILD_DIR)"
	cp Resources/Info.plist "$(STAGING_CONTENTS)/Info.plist"
	cp Resources/AppIcon.icns "$(STAGING_CONTENTS)/Resources/AppIcon.icns"
	cp Resources/com.imnotbink.VitalsBar.GPUHelper.plist "$(STAGING_DAEMONS)/com.imnotbink.VitalsBar.GPUHelper.plist"
	$(SWIFTC) $(SWIFT_FLAGS) -O -parse-as-library $(APP_SOURCES) -o "$(STAGING_MACOS)/$(APP_NAME)"
	$(SWIFTC) $(SWIFT_FLAGS) -O -parse-as-library $(HELPER_SOURCES) -o "$(STAGING_DAEMONS)/$(HELPER_NAME)"
	chmod +x "$(STAGING_MACOS)/$(APP_NAME)" "$(STAGING_DAEMONS)/$(HELPER_NAME)"
	codesign --force --sign - --deep "$(STAGING_APP_BUNDLE)"
	(cd "$(STAGING_DIR)" && zip -qry "$(CURDIR)/$(APP_ZIP)" "$(APP_NAME).app")
	ditto --noextattr --noqtn "$(STAGING_APP_BUNDLE)" "$(APP_BUNDLE)"
	@ok=0; verify_log="$(BUILD_DIR)/codesign-verify.log"; \
	for i in 1 2 3 4 5 6 7 8 9 10; do \
		SetFile -a b "$(APP_BUNDLE)" 2>/dev/null || true; \
		xattr -d com.apple.FinderInfo "$(APP_BUNDLE)" 2>/dev/null || true; \
		xattr -d 'com.apple.fileprovider.fpfs#P' "$(APP_BUNDLE)" 2>/dev/null || true; \
		if codesign --verify --deep --strict --verbose=2 "$(APP_BUNDLE)" > "$$verify_log" 2>&1; then ok=1; break; fi; \
		sleep 0.2; \
	done; \
	if test $$ok -eq 1; then cat "$$verify_log"; rm -f "$$verify_log"; else cat "$$verify_log"; exit 1; fi

test:
	mkdir -p "$(BUILD_DIR)"
	$(SWIFTC) $(SWIFT_FLAGS) -Onone -DTESTING -parse-as-library $(TEST_SOURCES) -o "$(BUILD_DIR)/VitalsBarTests"
	"$(BUILD_DIR)/VitalsBarTests"

run: app
	open "$(APP_BUNDLE)"

dmg: app
	mkdir -p "$(BUILD_DIR)"
	swift Scripts/GenerateDMGBackground.swift "$(BUILD_DIR)/dmg-background.png" 1
	swift Scripts/GenerateDMGBackground.swift "$(BUILD_DIR)/dmg-background@2x.png" 2
	chmod +x Scripts/make-dmg.sh
	Scripts/make-dmg.sh "$(APP_BUNDLE)" "$(APP_DMG)" \
		"$(BUILD_DIR)/dmg-background.png" "$(BUILD_DIR)/dmg-background@2x.png"

clean:
	rm -rf "$(BUILD_DIR)"
	rm -rf "$(STAGING_DIR)"

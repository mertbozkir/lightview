APP_NAME   := Lightview
BUILD_DIR  := build
APP        := $(BUILD_DIR)/$(APP_NAME).app
INSTALL_DIR ?= $(HOME)/Applications
ARCHS      ?= --arch arm64 --arch x86_64
BIN        := $(shell swift build -c release $(ARCHS) --show-bin-path 2>/dev/null)/$(APP_NAME)
LSREGISTER := /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

.PHONY: build test install uninstall clean samples measure icon

build:
	swift build -c release $(ARCHS)
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp $(BIN) $(APP)/Contents/MacOS/$(APP_NAME)
	strip -rSTx $(APP)/Contents/MacOS/$(APP_NAME)
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	cp Resources/Lightview.icns $(APP)/Contents/Resources/Lightview.icns
	printf 'APPL????' > $(APP)/Contents/PkgInfo
	codesign --force --sign - --options runtime --entitlements Resources/Lightview.entitlements $(APP)
	@du -sh $(APP)

test:
	swift test

install: build
	rm -rf "$(INSTALL_DIR)/$(APP_NAME).app"
	mkdir -p "$(INSTALL_DIR)"
	cp -R $(APP) "$(INSTALL_DIR)/"
	$(LSREGISTER) -f "$(INSTALL_DIR)/$(APP_NAME).app"
	@echo "Installed $(INSTALL_DIR)/$(APP_NAME).app"

uninstall:
	rm -rf "$(INSTALL_DIR)/$(APP_NAME).app"

samples:
	scripts/make-samples.sh

measure:
	swiftc -O scripts/measure.swift -o $(BUILD_DIR)/measure
	$(BUILD_DIR)/measure "$(INSTALL_DIR)/$(APP_NAME).app" $(or $(FILE),samples/sample.pdf)

# Redraws Resources/Lightview.icns from scripts/make-icon.swift.
icon:
	swift scripts/make-icon.swift $(BUILD_DIR)/Lightview.iconset
	iconutil -c icns $(BUILD_DIR)/Lightview.iconset -o Resources/Lightview.icns

clean:
	rm -rf $(BUILD_DIR) .build

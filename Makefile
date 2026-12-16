SHELL := /bin/bash
OBS_APP ?= /Applications/OBS.app
FRAMEWORKS := $(OBS_APP)/Contents/Frameworks
OBS := .deps/obs-studio/libobs
PLUGIN := build/pinned-desktop.plugin
BINARY := $(PLUGIN)/Contents/MacOS/pinned-desktop
INSTALL_DIR := $(HOME)/Library/Application Support/obs-studio/plugins
COMMON := -fobjc-arc -mmacosx-version-min=15.0 -O2 -Wall -Wextra -Wno-unused-parameter -ISources
HEADERS := -isystem $(OBS) -isystem .deps/simde -Ibuild
MAC := -framework AppKit -framework CoreGraphics -framework CoreImage -framework CoreMedia -framework CoreVideo -framework ScreenCaptureKit
LIBOBS := -F"$(FRAMEWORKS)" -framework libobs
CORE := Sources/Pin.m Sources/Layout.m Sources/Targets.m

.PHONY: all deps verify install test
all: verify

deps:
	./scripts/dependencies.sh

build/obsconfig.h: scripts/dependencies.sh
	@mkdir -p build
	@printf '%s\n' '#define OBS_RELEASE_CANDIDATE 0' '#define OBS_BETA 0' > $@

$(BINARY): $(CORE) Sources/Pin.h Sources/Plugin.m Sources/Info.plist build/obsconfig.h Makefile | deps
	mkdir -p "$(PLUGIN)/Contents/MacOS" "$(PLUGIN)/Contents/Resources"
	cp Sources/Info.plist "$(PLUGIN)/Contents/Info.plist"
	cp .deps/obs-studio/COPYING "$(PLUGIN)/Contents/Resources/COPYING"
	clang $(COMMON) $(HEADERS) -bundle $(CORE) Sources/Plugin.m $(MAC) $(LIBOBS) \
		-Wl,-rpath,@executable_path/../Frameworks -o "$@"
	codesign --force --sign - "$(PLUGIN)"

verify: $(BINARY)
	plutil -lint "$(PLUGIN)/Contents/Info.plist"
	codesign --verify --strict "$(PLUGIN)"

install: verify
	@mkdir -p "$(INSTALL_DIR)"
	@if [[ -e "$(INSTALL_DIR)/pinned-desktop.plugin" ]] && \
	   [[ "$$(plutil -extract CFBundleIdentifier raw "$(INSTALL_DIR)/pinned-desktop.plugin/Contents/Info.plist")" != "local.obs-screens.pinned-desktop" ]]; then \
		echo "An unrelated plugin already exists. Leaving it unchanged." >&2; exit 1; fi
	ditto "$(PLUGIN)" "$(INSTALL_DIR)/pinned-desktop.plugin"
	codesign --verify --strict "$(INSTALL_DIR)/pinned-desktop.plugin"

build/layout-test: Sources/Pin.h Sources/Layout.m Tests/Layout.m Makefile
	@mkdir -p build
	clang $(COMMON) Sources/Layout.m Tests/Layout.m $(MAC) -o $@

build/obs-smoke: Tests/Smoke.m build/obsconfig.h Makefile | deps
	clang $(COMMON) $(HEADERS) Tests/Smoke.m $(MAC) $(LIBOBS) -Wl,-rpath,"$(FRAMEWORKS)" -o $@

test: verify build/layout-test build/obs-smoke
	./build/layout-test
	./build/obs-smoke

build/window-test: Tests/Live.m $(CORE) Sources/Pin.h Makefile
	@mkdir -p build
	clang $(COMMON) -DPD_LIVE_TEST $(CORE) Tests/Live.m $(MAC) -o $@

.PHONY: live-test
live-test: build/window-test
	./build/window-test --space
	./build/window-test --fullscreen

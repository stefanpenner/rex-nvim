PREFIX ?= $(HOME)/Applications
APP_NAME := RexNvim.app
APP_BUNDLE := dist/$(APP_NAME)
INSTALL_APP := $(PREFIX)/$(APP_NAME)
BIN_DIR ?= $(HOME)/.local/bin
LSREGISTER := /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

.PHONY: all build test install register status restore uninstall clean

all: build

build:
	swift build -c release
	@rm -rf "$(APP_BUNDLE)"
	@mkdir -p "$(APP_BUNDLE)/Contents/MacOS" "$(APP_BUNDLE)/Contents/Resources"
	@cp .build/release/RexNvim "$(APP_BUNDLE)/Contents/MacOS/RexNvim"
	@cp .build/release/rex-nvim-register "$(APP_BUNDLE)/Contents/MacOS/rex-nvim-register"
	@cp Resources/Info.plist "$(APP_BUNDLE)/Contents/Info.plist"
	@codesign --force --deep --sign - "$(APP_BUNDLE)"
	@echo "Built $(APP_BUNDLE)"

test:
	swift test

install: build
	@mkdir -p "$(PREFIX)"
	@rm -rf "$(INSTALL_APP)"
	@cp -R "$(APP_BUNDLE)" "$(INSTALL_APP)"
	@codesign --force --deep --sign - "$(INSTALL_APP)"
	@"$(LSREGISTER)" -f "$(INSTALL_APP)"
	@if [ -d "$(BIN_DIR)" ]; then \
		ln -sf "$(INSTALL_APP)/Contents/MacOS/rex-nvim-register" "$(BIN_DIR)/rex-nvim-register"; \
	fi
	@echo "Installed $(INSTALL_APP)"
	@"$(INSTALL_APP)/Contents/MacOS/rex-nvim-register" apply --app "$(INSTALL_APP)"

register:
	@"$(INSTALL_APP)/Contents/MacOS/rex-nvim-register" apply --app "$(INSTALL_APP)"

status:
	@"$(INSTALL_APP)/Contents/MacOS/rex-nvim-register" status

restore:
	@"$(INSTALL_APP)/Contents/MacOS/rex-nvim-register" restore

uninstall:
	@if [ -x "$(INSTALL_APP)/Contents/MacOS/rex-nvim-register" ]; then \
		"$(INSTALL_APP)/Contents/MacOS/rex-nvim-register" restore || true; \
	fi
	@rm -rf "$(INSTALL_APP)"
	@if [ -L "$(BIN_DIR)/rex-nvim-register" ]; then rm -f "$(BIN_DIR)/rex-nvim-register"; fi
	@echo "Uninstalled $(INSTALL_APP)"

clean:
	rm -rf .build dist

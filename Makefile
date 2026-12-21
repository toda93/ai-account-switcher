# AntigravitySwitcher Makefile

APP_NAME = AntigravitySwitcher
APP_BUNDLE = $(APP_NAME).app
PLIST_PATH = $(HOME)/Library/LaunchAgents/com.tongdang.AntigravitySwitcher.plist

.PHONY: all build run install update release dev autostart autostart-remove clean

all: build

build:
	@chmod +x build.sh
	@./build.sh

run: build
	@echo "Opening $(APP_BUNDLE)..."
	@open $(APP_BUNDLE)

install: build
	@echo "Installing $(APP_BUNDLE) to /Applications..."
	@pkill -x $(APP_NAME) 2>/dev/null || true
	@rm -rf "/Applications/$(APP_BUNDLE)"
	@cp -R "$(APP_BUNDLE)" "/Applications/"
	@echo "✅ Installed to /Applications/$(APP_BUNDLE)"
	@$(MAKE) autostart
	@echo "🚀 Opening AntigravitySwitcher..."
	@open "/Applications/$(APP_BUNDLE)"
	@echo "👉 AntigravitySwitcher is now running on your macOS Menu Bar!"

autostart:
	@echo "🚀 Setting up autostart on boot..."
	@mkdir -p $(HOME)/Library/LaunchAgents 2>/dev/null || true
	@printf '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0">\n<dict>\n    <key>Label</key>\n    <string>com.tongdang.AntigravitySwitcher</string>\n    <key>ProgramArguments</key>\n    <array>\n        <string>/usr/bin/open</string>\n        <string>-a</string>\n        <string>/Applications/AntigravitySwitcher.app</string>\n    </array>\n    <key>RunAtLoad</key>\n    <true/>\n</dict>\n</plist>\n' > $(PLIST_PATH) 2>/dev/null || true
	@echo "✅ Autostart ready."

autostart-remove:
	@rm -f $(PLIST_PATH) 2>/dev/null || true
	@echo "✅ Autostart disabled."

update:
	@echo "🔄 Updating $(APP_NAME)..."
	@pkill -x $(APP_NAME) 2>/dev/null || true
	@chmod +x build.sh
	@./build.sh
	@rm -rf "/Applications/$(APP_BUNDLE)"
	@cp -R "$(APP_BUNDLE)" "/Applications/"
	@open "/Applications/$(APP_BUNDLE)"
	@echo "✅ $(APP_NAME) updated and restarted!"

release: build
	@rm -f $(APP_NAME).zip
	@ditto -c -k --keepParent "$(APP_BUNDLE)" "$(APP_NAME).zip"
	@echo "📦 Created $(APP_NAME).zip — upload this file to GitHub Releases!"

dev:
	@echo "🛠 Launching in Dev Mode (Hot-Reload for Web UI)..."
	@pkill -x $(APP_NAME) 2>/dev/null || true
	@chmod +x build.sh
	@./build.sh --dev
	@open $(APP_BUNDLE)
	@echo "✅ Running in Dev Mode!"

clean:
	@rm -rf "$(APP_BUNDLE)"
	@echo "Cleaned build artifacts."

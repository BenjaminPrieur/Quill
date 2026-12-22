APP_NAME = Quill
SCHEME = $(APP_NAME)
PROJECT = $(APP_NAME).xcodeproj
INSTALL_DIR = /Applications
BUILD_DIR = build
CONFIG = Debug

APP_PATH = $(BUILD_DIR)/Build/Products/$(CONFIG)/$(APP_NAME).app
INSTALLED_APP = $(INSTALL_DIR)/$(APP_NAME).app

.PHONY: generate build install run clean uninstall

# Generate Xcode project from project.yml
generate:
	xcodegen generate

# Build the app
build: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) \
		-configuration $(CONFIG) \
		-derivedDataPath $(BUILD_DIR) \
		-destination 'platform=macOS' \
		build

# Install to /Applications
install: build
	@echo "Installing $(APP_NAME) to $(INSTALL_DIR)..."
	@# Quit the running copy, or "open" would only bring the old version forward
	@pkill -x "$(APP_NAME)" && sleep 1 || true
	@rm -rf "$(INSTALLED_APP)"
	@cp -R "$(APP_PATH)" "$(INSTALLED_APP)"
	@xattr -cr "$(INSTALLED_APP)"
	@echo "Done. Launch from /Applications or run: make run"

# Build, install, and launch
run: install
	@echo "Launching $(APP_NAME)..."
	@open "$(INSTALLED_APP)"

# Clean build artifacts
clean:
	@rm -rf $(BUILD_DIR)
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) clean 2>/dev/null || true

# Remove from /Applications
uninstall:
	@rm -rf "$(INSTALLED_APP)"
	@echo "$(APP_NAME) removed from $(INSTALL_DIR)"

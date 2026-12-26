.PHONY: build run rerun clean format format-check lint check test icon build-app install uninstall dev all help

help:
	@echo "vox - macOS Menu Bar Transcription App"
	@echo ""
	@echo "Available commands:"
	@echo "  make build        - Build debug binary"
	@echo "  make run          - Build and run from source"
	@echo "  make rerun        - Kill any running vox, then build and run"
	@echo "  make dev          - Build and run with verbose output"
	@echo "  make test         - Run unit tests"
	@echo "  make icon         - Redraw the app icon from the Black Hole shader"
	@echo "  make build-app    - Build and sign vox.app"
	@echo "  make install      - Build and install to ~/Applications"
	@echo "  make uninstall    - Remove vox.app from Applications"
	@echo "  make clean        - Clean build artifacts"
	@echo "  make format       - Format Swift code"
	@echo "  make format-check - Check formatting without modifying"
	@echo "  make lint         - Lint Swift code"
	@echo "  make check        - Run lint (the enforced gate; format-check is advisory)"
	@echo "  make all          - Full pipeline: check, build, test"
	@echo "  make help         - Show this help message"

build:
	@echo "Building vox..."
	@swift build

run: build
	@echo "Running vox..."
	@./.build/debug/vox

rerun: build
	@pkill -x vox 2>/dev/null || true
	@echo "Running vox..."
	@./.build/debug/vox

icon:
	@rm -rf .build/AppIcon.iconset
	@VOX_ICON_DIR=.build/AppIcon.iconset swift test --filter IconTests
	@iconutil -c icns .build/AppIcon.iconset -o resources/AppIcon.icns
	@echo "✅ resources/AppIcon.icns"

build-app:
	@./scripts/build-app.sh

# The running vox has to quit before its bundle is replaced. It gets up to 5 seconds,
# because it first saves a recording in progress.
install: build-app
	@echo "Installing vox.app to ~/Applications..."
	@mkdir -p ~/Applications
	@pkill -x vox 2>/dev/null || true
	@for i in $$(seq 50); do pgrep -x vox >/dev/null || break; sleep 0.1; done
	@if pgrep -x vox >/dev/null; then echo "vox is still running. Quit it and try again."; exit 1; fi
	@rm -rf ~/Applications/vox.app
	@ditto vox.app ~/Applications/vox.app
	@# macOS can refuse to open an app whose old copy quit a moment ago.
	@for i in 1 2 3 4 5; do open ~/Applications/vox.app && break; sleep 1; done; \
	  sleep 1; pgrep -x vox >/dev/null || { echo "vox is installed but didn't start. Open it from ~/Applications."; exit 1; }
	@echo "✅ vox is installed in ~/Applications and running"

uninstall:
	@echo "Uninstalling vox..."
	@rm -rf ~/Applications/vox.app
	@rm -rf /Applications/vox.app
	@echo "✅ vox uninstalled"

clean:
	@echo "Cleaning build artifacts..."
	@swift package clean
	@rm -rf .build vox.app

format:
	@echo "Formatting Swift code..."
	@if command -v swift-format >/dev/null 2>&1; then \
		swift-format -i -r vox/; \
		echo "Code formatted successfully"; \
	else \
		echo "swift-format not installed. Install with: brew install swift-format"; \
	fi

lint:
	@echo "Linting Swift code..."
	@if command -v swiftlint >/dev/null 2>&1; then \
		swiftlint vox/; \
	else \
		echo "swiftlint not installed. Install with: brew install swiftlint"; \
	fi

test:
	@echo "Running unit tests..."
	@swift test

dev:
	@echo "Building vox (verbose)..."
	@swift build 2>&1
	@echo ""
	@echo "Running vox..."
	@./.build/debug/vox

format-check:
	@echo "Checking Swift formatting..."
	@if command -v swift-format >/dev/null 2>&1; then \
		if swift-format lint -r vox/ 2>&1 | grep -q "warning\|error"; then \
			swift-format lint -r vox/; \
			exit 1; \
		else \
			echo "✓ Formatting looks good"; \
		fi \
	else \
		echo "⚠ swift-format not installed. Install with: brew install swift-format"; \
	fi

# swift-format's whitespace engine can't encode this repo's continuation style
# (see .swift-format and the per-file ignore directives in the animation files),
# so format-check is advisory; the enforced gate is SwiftLint.
check: lint
	@echo ""
	@echo "✓ All checks passed"

all: check build test
	@echo ""
	@echo "✓ Full pipeline complete"

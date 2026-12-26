#!/bin/bash
# Builds vox.app in the repo root and signs it.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_DIR="vox.app"
CONTENTS_DIR="$APP_DIR/Contents"

echo "🔨 Building vox.app..."
swift build -c release

rm -rf "$APP_DIR"
mkdir -p "$CONTENTS_DIR/MacOS" "$CONTENTS_DIR/Resources"
cp .build/release/vox "$CONTENTS_DIR/MacOS/vox"
cp resources/AppIcon.icns "$CONTENTS_DIR/Resources/AppIcon.icns"

# Mirrors vox/vox/Info.plist. Change both.
cat > "$CONTENTS_DIR/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleExecutable</key>
	<string>vox</string>
	<key>CFBundleIdentifier</key>
	<string>com.vox.app</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>CFBundleName</key>
	<string>vox</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>2.0.0</string>
	<key>CFBundleVersion</key>
	<string>2</string>
	<key>LSMinimumSystemVersion</key>
	<string>13.0</string>
	<key>LSUIElement</key>
	<true/>
	<key>NSMicrophoneUsageDescription</key>
	<string>vox records your voice while you dictate and turns it into text.</string>
	<key>NSHumanReadableCopyright</key>
	<string>Copyright © 2025–2026. All rights reserved.</string>
</dict>
</plist>
EOF

# macOS ties the microphone permission and the Keychain item to the signature. An
# ad-hoc signature is new with every build, so every build would ask for both
# again. A development certificate, if this Mac has one, stays the same.
# VOX_SIGN_IDENTITY picks a certificate by name or hash; "-" means ad hoc.
IDENTITY="${VOX_SIGN_IDENTITY:-$(security find-identity -v -p codesigning \
  | awk '/"(Developer ID Application|Apple Development):/ && !found { print $2; found = 1 }')}"
if [ -z "$IDENTITY" ] || [ "$IDENTITY" = "-" ]; then
  IDENTITY="-"
  echo "  → No signing certificate. macOS will ask for the microphone after every build."
fi
codesign --force --sign "$IDENTITY" --timestamp=none "$APP_DIR"
codesign --verify --strict "$APP_DIR"

echo "✅ $(pwd)/$APP_DIR"

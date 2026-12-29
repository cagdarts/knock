#!/bin/zsh
# Builds build/Knock.app from the SPM release binary. No Xcode project.
#   UNIVERSAL=1                          build arm64 + x86_64 (for releases)
#   SIGN_IDENTITY="Developer ID ..."     sign with hardened runtime (notarizable); ad-hoc otherwise
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="1.0.4"
BUILD_NUMBER="13"
APP="build/Knock.app"

if [[ -n "${UNIVERSAL:-}" ]]; then
    swift build -c release --product Knock --arch arm64 --arch x86_64
    BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Knock"
else
    swift build -c release --product Knock
    BIN="$(swift build -c release --show-bin-path)/Knock"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Knock"
# Icon: redraw with `swift scripts/make-icon.swift` after changing the drawing.
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Knock</string>
    <key>CFBundleDisplayName</key><string>Knock</string>
    <key>CFBundleIdentifier</key><string>com.cagdasagirtas.Knock</string>
    <key>CFBundleExecutable</key><string>Knock</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key><string>14.4</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
    <key>NSHumanReadableCopyright</key><string>© 2026 Çağdaş Ağırtaş. MIT License.</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSAppleEventsUsageDescription</key><string>To bring the terminal tab of the session you click to the front.</string>
</dict>
</plist>
PLIST

# The entitlement lets the hardened app ask iTerm and Terminal to select a tab.
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    codesign --force --options runtime --timestamp --entitlements scripts/Knock.entitlements --sign "$SIGN_IDENTITY" "$APP"
else
    codesign --force --sign - "$APP"
fi
echo "Architectures: $(lipo -archs "$APP/Contents/MacOS/Knock")"
echo "Built $APP ($VERSION)"

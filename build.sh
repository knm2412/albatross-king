#!/bin/sh
# Builds "build/Albatross King.app". Needs only the Xcode Command Line Tools.
set -e
cd "$(dirname "$0")"
swift build -c release --product PinHigh
BIN="$(swift build -c release --show-bin-path)/PinHigh"
APP="build/Albatross King.app"
rm -rf "$APP" build/PinHigh.iconset; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/PinHigh"
cp -R Sources/PinHigh/Resources/Shaders.metal Sources/PinHigh/Resources/cards Sources/PinHigh/Resources/air Sources/PinHigh/Resources/clubs Sources/GolfCore/Resources/courses "$APP/Contents/Resources/"
"$BIN" --icon build/PinHigh.iconset
iconutil -c icns build/PinHigh.iconset -o "$APP/Contents/Resources/PinHigh.icns"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Albatross King</string>
<key>CFBundleExecutable</key><string>PinHigh</string>
<key>CFBundleIdentifier</key><string>local.pinhigh.lab</string>
<key>CFBundleIconFile</key><string>PinHigh</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.10.1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.sports-games</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>Albatross King finds friends near you so you can play golf together.</string>
<key>NSBonjourServices</key><array><string>_pinhigh._tcp</string></array>
</dict></plist>
P
codesign --force -s - "$APP"
echo "Built $APP"

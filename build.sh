#!/bin/bash
# Builds Tweakaroo.app into ./build (this folder only). Needs only Apple's developer tools; downloads nothing.
#   ./build.sh        build the app
#   ./build.sh run    build and open it
#   ./build.sh check  build, then run the off-screen checks (changes no settings, shows nothing)
set -euo pipefail
cd "$(dirname "$0")"

# If Xcode is installed but its license hasn't been accepted yet, build with the Command Line Tools.
if ! xcodebuild -license check >/dev/null 2>&1 && [ -d /Library/Developer/CommandLineTools ]; then
    export DEVELOPER_DIR=/Library/Developer/CommandLineTools
fi

swift build -c release --scratch-path .build
BIN="$(swift build -c release --scratch-path .build --show-bin-path)/Tweakaroo"

if [ "${1:-}" = "check" ]; then
    OUT="$(mktemp -d -t tweakaroo-check)"
    "$BIN" --selftest
    "$BIN" --render-fx "$OUT/fx"
    "$BIN" --snapshot "$OUT/panel"
    echo "Check images are in $OUT"
    exit 0
fi

APP="build/Tweakaroo.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Tweakaroo"
# The shipped copy drops local debug symbols (the build folder keeps them): smaller, loads faster.
strip -x "$APP/Contents/MacOS/Tweakaroo"
# Some toolchains add a library search path inside the builder's home folder. The app doesn't need it
# (its libraries come with macOS) and it would carry the builder's user name, so it is taken out.
otool -l "$APP/Contents/MacOS/Tweakaroo" | sed -n 's/^ *path \(.*\) (offset [0-9]*)$/\1/p' | { grep -F -- "$HOME/" || true; } | while IFS= read -r p; do
    install_name_tool -delete_rpath "$p" "$APP/Contents/MacOS/Tweakaroo" 2>/dev/null
done

# App icon, drawn by the app itself.
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
"$BIN" --icon build/icon-1024.png
for size in 16 32 128 256 512; do
    sips -z $size $size build/icon-1024.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z $double $double build/icon-1024.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Tweakaroo</string>
    <key>CFBundleDisplayName</key><string>Tweakaroo (Alpha)</string>
    <key>CFBundleIdentifier</key><string>local.tweakaroo.app</string>
    <key>CFBundleExecutable</key><string>Tweakaroo</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>2.0-alpha</string>
    <key>CFBundleVersion</key><string>2</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSCameraUsageDescription</key><string>Tweakaroo shows your camera on screen when you switch on Studio › Camera. Nothing is uploaded.</string>
    <key>NSMicrophoneUsageDescription</key><string>Tweakaroo records your microphone into screen recordings when you switch it on in Studio. Your microphone is processed on this Mac only and never uploaded.</string>
    <key>NSAppTransportSecurity</key><dict><key>NSAllowsArbitraryLoads</key><true/></dict>
    <key>NSAppleEventsUsageDescription</key><string>Tweakaroo asks System Events to switch Dark Mode on or off when you flip that switch. It controls nothing else.</string>
</dict>
</plist>
PLIST

# Personal app: signed for this Mac only (ad hoc), unless you name a code-signing certificate from your
# own keychain:   TWEAKAROO_SIGN_ID="Your Certificate Name" ./build.sh
# With a named certificate macOS keeps the microphone and camera permissions across rebuilds.
SIGN_ID="${TWEAKAROO_SIGN_ID:--}"
if [ "$SIGN_ID" != "-" ] && ! security find-identity -p codesigning 2>/dev/null | grep -qF "\"$SIGN_ID\""; then
    echo "Certificate \"$SIGN_ID\" is not in the keychain; signing ad hoc instead."
    SIGN_ID="-"
fi
codesign --force --sign "$SIGN_ID" "$APP" >/dev/null 2>&1
echo "Built $APP"

if [ "${1:-}" = "run" ]; then
    pkill -f "/Tweakaroo.app/Contents/MacOS/Tweakaroo" 2>/dev/null || true
    sleep 0.5
    open "$APP"
fi

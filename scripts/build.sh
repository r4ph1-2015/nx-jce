#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
APP_NAME="NX-JCE.app"
BUILD_DIR="$ROOT/build"
APP_DIR="$BUILD_DIR/$APP_NAME"

echo "==> Building frontend"
cd Frontend
if [[ ! -d node_modules ]]; then npm install --no-audit --no-fund; fi
npm run typecheck
npm run build
cd "$ROOT"

echo "==> Running Swift test runner"
swift run -c release NXJCETestRunner

echo "==> Building Swift backend"
swift build -c release --arch arm64
BIN="$(swift build -c release --show-bin-path)/NXJCE"

echo "==> Assembling $APP_NAME"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources/Web"
cp "$BIN" "$APP_DIR/Contents/MacOS/NXJCE"
cp -R Frontend/dist/. "$APP_DIR/Contents/Resources/Web/"
cat > "$APP_DIR/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>NX-JCE</string>
<key>CFBundleDisplayName</key><string>NX-JCE</string>
<key>CFBundleIdentifier</key><string>com.r4ph1.nx-jce</string>
<key>CFBundleExecutable</key><string>NXJCE</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>0.1.0</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>LSUIElement</key><true/>
<key>NSBluetoothAlwaysUsageDescription</key><string>NX-JCE reads the local Bluetooth adapter status for controller emulation diagnostics.</string>
<key>NSAppleEventsUsageDescription</key><string>NX-JCE uses local input monitoring when the user enables capture.</string>
</dict></plist>
PLIST

echo "==> Ad-hoc signing"
codesign --force --deep --sign - "$APP_DIR"
codesign --verify --deep --strict --verbose=2 "$APP_DIR"
echo "Built $APP_DIR (ad-hoc signed; not notarized)"

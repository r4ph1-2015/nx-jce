#!/bin/zsh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
"$ROOT/scripts/build.sh"
rm -rf dist
mkdir -p dist/dmg-staging
cp -R build/NX-JCE.app dist/dmg-staging/
ln -s /Applications dist/dmg-staging/Applications
cat > dist/dmg-staging/INSTALL.txt <<'TXT'
NX-JCE 0.1.0

Drag NX-JCE.app into Applications, open it, then use the local dashboard.
This build is ad-hoc signed and NOT notarized. macOS may show a Gatekeeper warning.
TXT
hdiutil create -volname "NX-JCE 0.1.0" -srcfolder dist/dmg-staging -ov -format UDZO "dist/NX-JCE-0.1.0-macos-arm64.dmg"
hdiutil attach "dist/NX-JCE-0.1.0-macos-arm64.dmg" -nobrowse -readonly
MOUNT="/Volumes/NX-JCE 0.1.0"
if [[ -z "$MOUNT" ]]; then echo "Unable to find mounted DMG" >&2; exit 1; fi
test -d "$MOUNT/NX-JCE.app"
hdiutil detach "$MOUNT" >/dev/null
rm -rf dist/dmg-staging
echo "Created dist/NX-JCE-0.1.0-macos-arm64.dmg (not notarized)"

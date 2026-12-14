#!/bin/zsh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/NX-JCE.app"
if [[ ! -d "$APP" ]]; then "$ROOT/scripts/build.sh"; fi
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/NX-JCE.app"
ditto "$APP" "$HOME/Applications/NX-JCE.app"
echo "Installed $HOME/Applications/NX-JCE.app"

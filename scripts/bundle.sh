#!/bin/zsh
# Builds Knock.app for this Mac, installs it to ~/Applications and starts it.
set -euo pipefail
cd "$(dirname "$0")/.."

DEST="$HOME/Applications"
./scripts/make-app.sh
pkill -x Knock && sleep 1 || true
mkdir -p "$DEST"
rm -rf "$DEST/Knock.app"
# Move, so Spotlight lists only the installed app.
mv build/Knock.app "$DEST/"
open "$DEST/Knock.app"
echo "Installed: $DEST/Knock.app"

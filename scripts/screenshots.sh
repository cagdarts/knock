#!/bin/zsh
# Retakes docs/list.png with made-up sessions. Look at it before committing.
set -euo pipefail
cd "$(dirname "$0")/.."

WALLPAPER="${WALLPAPER:-/System/Library/Desktop Pictures/Sonoma.heic}"
swift build --product Knock
APP="$(swift build --show-bin-path)/Knock"
mkdir -p build docs
clang -fobjc-arc -dynamiclib -framework AppKit -o build/capture.dylib scripts/capture.m

SHOT=docs/list.png DYLD_INSERT_LIBRARIES=build/capture.dylib "$APP" --demo --show --backdrop "$WALLPAPER" -AppleLocale en_US -AppleLanguages "(en)"
echo docs/list.png

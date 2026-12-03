#!/bin/bash
# Builds TeXDesk.app into ./build and opens it.
# Everything (including errors) is written to build.log next to this script.
cd "$(dirname "$0")" || exit 1
LOG="$PWD/build.log"

{
  echo "== $(date)"
  sw_vers
  echo "xcode-select: $(xcode-select -p 2>&1)"
  swift --version 2>&1
  echo "latexmk:   $(PATH=/Library/TeX/texbin:$PATH command -v latexmk)"
  echo "synctex:   $(PATH=/Library/TeX/texbin:$PATH command -v synctex)"
  echo "kpsewhich: $(PATH=/Library/TeX/texbin:$PATH command -v kpsewhich)"
  echo "biber:     $(PATH=/Library/TeX/texbin:$PATH command -v biber)"
  echo "== swift build"
} > "$LOG" 2>&1

if ! command -v swift >/dev/null 2>&1; then
  echo "Swift is not installed. Run:  xcode-select --install   then run this script again." | tee -a "$LOG"
  exit 1
fi

# Keep build intermediates out of Documents (which may be synced by iCloud).
SCRATCH="$HOME/Library/Caches/TeXDesk-build"

if ! swift build -c release --scratch-path "$SCRATCH" >> "$LOG" 2>&1; then
  echo "BUILD FAILED - details are in build.log"
  grep -E "error:" "$LOG" | head -20
  exit 1
fi

APP="build/TeXDesk.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
BIN="$(swift build -c release --scratch-path "$SCRATCH" --show-bin-path)"
cp "$BIN/TeXDesk" "$APP/Contents/MacOS/TeXDesk"
cp Info.plist "$APP/Contents/Info.plist"
cp Icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP" >> "$LOG" 2>&1
touch "$APP"   # nudges Finder and the Dock to pick up the new icon

echo "== built $APP" >> "$LOG"
echo "Built $APP"
open "$APP"

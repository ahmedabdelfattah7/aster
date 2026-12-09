#!/bin/zsh
# Builds Aster.app from the Swift package.
#
#   ./scripts/build-app.sh            # build → build/Aster.app
#   ./scripts/build-app.sh --install  # …and move it to ~/Applications
#   ./scripts/build-app.sh --run      # …and launch it
#
# Signing: ad-hoc by default. macOS ties privacy permissions (Automation,
# Accessibility) to the code signature, and ad-hoc signatures change on every
# build — so you'd be re-asked after each rebuild. To avoid that, sign with
# your own identity:
#   ASTER_SIGN_IDENTITY="Apple Development: You (TEAMID)" ./scripts/build-app.sh
set -euo pipefail

ROOT="${0:A:h:h}"
cd "$ROOT"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

INSTALL=0
RUN=0
for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=1 ;;
    --run) RUN=1 ;;
    *) echo "unknown option: $arg" >&2; exit 1 ;;
  esac
done

echo "▸ Compiling (release)…"
swift build -c release --product Aster
BIN="$(swift build -c release --show-bin-path)/Aster"

APP="$ROOT/build/Aster.app"
echo "▸ Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Aster"
cp "$ROOT/Support/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT"/Support/defaults/*.json "$APP/Contents/Resources/"   # first-run alerts.json & phrases.json

echo "▸ Drawing the app icon"
ICONSET="$ROOT/build/AppIcon.iconset"
rm -rf "$ICONSET"
"$APP/Contents/MacOS/Aster" --render-iconset "$ICONSET" >/dev/null
iconutil -c icns -o "$APP/Contents/Resources/AppIcon.icns" "$ICONSET"
rm -rf "$ICONSET"

IDENTITY="${ASTER_SIGN_IDENTITY:--}"
echo "▸ Signing (${IDENTITY})"
codesign --force --sign "$IDENTITY" --timestamp=none "$APP"
codesign --verify --strict "$APP"

if (( INSTALL )); then
  DEST="$HOME/Applications/Aster.app"
  echo "▸ Installing to $DEST"
  mkdir -p "$HOME/Applications"
  if pgrep -xq Aster; then osascript -e 'quit app id "dev.aster.companion"' 2>/dev/null || pkill -x Aster || true; sleep 1; fi
  rm -rf "$DEST"
  # Move, don't copy: a second Aster.app left in build/ shows up in Spotlight
  # and Launchpad as a duplicate.
  "$LSREGISTER" -u "$APP" 2>/dev/null || true
  mv "$APP" "$DEST"
  APP="$DEST"
fi

# Register the aster:// URL scheme with Launch Services.
"$LSREGISTER" -f "$APP" || true

if (( RUN )); then
  if pgrep -xq Aster; then pkill -x Aster || true; sleep 1; fi
  echo "▸ Launching"
  open "$APP"
fi

echo "✓ Done: $APP"

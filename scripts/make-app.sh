#!/bin/bash
# Fabrique build/SpeedToolbox.app (compilation release, signature locale).
#   scripts/make-app.sh             construit l'app
#   scripts/make-app.sh --install   la copie aussi dans ~/Applications
#
# Signature : si une identité de signature de code nommée « Speed Toolbox Local »
# existe dans le trousseau, elle est utilisée ; la permission Accessibilité reste
# alors valable d'une version à l'autre. Sinon, signature ad hoc : macOS redemande
# la permission après chaque nouvelle compilation.
set -euo pipefail
cd "$(dirname "$0")/.."

NAME="SpeedToolbox"
BUNDLE_ID="local.speedtoolbox"
VERSION="$( (grep -m1 '^## ' CHANGELOG.md 2>/dev/null || true) | sed 's/[^0-9.]//g')"
VERSION="${VERSION:-0.5.0}"

swift build -c release --product speed-toolbox
BIN="$(swift build -c release --show-bin-path)/speed-toolbox"

APP="build/$NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/speed-toolbox"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Speed Toolbox</string>
  <key>CFBundleDisplayName</key><string>Speed Toolbox</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleExecutable</key><string>speed-toolbox</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

if security find-identity -v -p codesigning 2>/dev/null | grep -q "Speed Toolbox Local"; then
  codesign --force --sign "Speed Toolbox Local" --identifier "$BUNDLE_ID" "$APP"
  echo "Signé avec « Speed Toolbox Local »."
else
  codesign --force --sign - --identifier "$BUNDLE_ID" "$APP"
  echo "Signature ad hoc (la permission Accessibilité sera redemandée après chaque compilation)."
fi

if [ "${1:-}" = "--install" ]; then
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/$NAME.app"
  cp -R "$APP" "$HOME/Applications/$NAME.app"
  # Une seule copie visible (Launchpad, Spotlight) : on retire celle de build/.
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$APP" >/dev/null 2>&1 || true
  rm -rf "$APP"
  echo "Installé : $HOME/Applications/$NAME.app"
else
  echo "Construit : $APP"
fi

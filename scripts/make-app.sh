#!/bin/bash
# Builds build/SpeedToolbox.app (release build, local signature).
#   scripts/make-app.sh             builds the app
#   scripts/make-app.sh --install   also copies it to ~/Applications
#
# Signing: if a code-signing identity named "Speed Toolbox Local"
# exists in the keychain, it is used; the Accessibility permission then stays
# valid from one version to the next. Otherwise, ad hoc signature: macOS asks again for
# the permission after every new build.
set -euo pipefail
cd "$(dirname "$0")/.."

NAME="SpeedToolbox"
BUNDLE_ID="local.speedtoolbox"
VERSION="$( (grep -m1 '^## [0-9]' CHANGELOG.md 2>/dev/null || true) | awk '{print $2}')"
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

# Stable identity: "Speed Toolbox Local", otherwise an "Apple Development" certificate from the keychain.
xattr -cr "$APP"
IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null)"
if echo "$IDENTITIES" | grep -q "Speed Toolbox Local"; then
  SIGN="Speed Toolbox Local"
else
  SIGN="$(echo "$IDENTITIES" | sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' | head -1)"
fi
if [ -n "$SIGN" ]; then
  for try in 1 2 3; do
    xattr -cr "$APP"
    codesign --force --sign "$SIGN" --identifier "$BUNDLE_ID" "$APP" && break
    sleep 1
  done
    echo "Signed with \"$SIGN\" (the Accessibility permission survives rebuilds)."
else
  codesign --force --sign - --identifier "$BUNDLE_ID" "$APP"
    echo "Ad hoc signature (the Accessibility permission will be asked again after every build)."
fi

if [ "${1:-}" = "--install" ]; then
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/$NAME.app"
  cp -R "$APP" "$HOME/Applications/$NAME.app"
  # Only one visible copy (Launchpad, Spotlight): remove the one in build/.
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$APP" >/dev/null 2>&1 || true
  rm -rf "$APP"
    echo "Installed: $HOME/Applications/$NAME.app"
else
    echo "Built: $APP"
fi

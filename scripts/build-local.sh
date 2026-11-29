#!/bin/bash
# Build Jitouch locally (native arm64 + x86_64) without the upstream Developer ID certificate,
# and optionally install it for the current user.
#
#   scripts/build-local.sh            # build only -> build/local/Jitouch.prefPane
#   scripts/build-local.sh --install  # build, then replace the installed Jitouch
#
# SIGN_IDENTITY defaults to "-" (ad-hoc). With ad-hoc signing, macOS asks for Accessibility
# permission again after every rebuild. For a stable permission, create a free
# "Apple Development" certificate in Xcode > Settings > Accounts and run:
#   SIGN_IDENTITY="Apple Development" scripts/build-local.sh --install

set -Eeuo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"

: "${DEVELOPER_DIR:=/Applications/Xcode.app/Contents/Developer}"
export DEVELOPER_DIR
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
CONFIGURATION="${CONFIGURATION:-Release}"
BUILD_DIR="$ROOT/build/local"
SYMROOT="$BUILD_DIR/sym"
OBJROOT="$BUILD_DIR/obj"

SIGN_ARGS=(
  CODE_SIGN_IDENTITY="$SIGN_IDENTITY"
  CODE_SIGN_STYLE=Manual
  DEVELOPMENT_TEAM=
  PROVISIONING_PROFILE_SPECIFIER=
  OTHER_CODE_SIGN_FLAGS=
  # Current Xcode no longer accepts the project's 10.x deployment targets.
  MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-12.0}"
)

echo "==> Building Jitouch.app ($CONFIGURATION, signing: $SIGN_IDENTITY)"
xcodebuild -project jitouch/Jitouch/Jitouch.xcodeproj -scheme Jitouch -configuration "$CONFIGURATION" \
  SYMROOT="$SYMROOT" OBJROOT="$OBJROOT" ONLY_ACTIVE_ARCH=NO "${SIGN_ARGS[@]}" build

# The prefPane project embeds prefpane/Jitouch.app as a resource.
rm -rf prefpane/Jitouch.app
ditto "$SYMROOT/$CONFIGURATION/Jitouch.app" prefpane/Jitouch.app

echo "==> Building Jitouch.prefPane"
xcodebuild -project prefpane/Jitouch.xcodeproj -configuration "$CONFIGURATION" \
  SYMROOT="$SYMROOT" OBJROOT="$OBJROOT" ONLY_ACTIVE_ARCH=NO "${SIGN_ARGS[@]}" build

PREFPANE="$SYMROOT/$CONFIGURATION/Jitouch.prefPane"
rm -rf "$BUILD_DIR/Jitouch.prefPane"
ditto "$PREFPANE" "$BUILD_DIR/Jitouch.prefPane"
PREFPANE="$BUILD_DIR/Jitouch.prefPane"

echo "==> Built $PREFPANE"
lipo -info "$PREFPANE/Contents/MacOS/Jitouch"
lipo -info "$PREFPANE/Contents/Resources/Jitouch.app/Contents/MacOS/Jitouch"
codesign --verify --deep --strict "$PREFPANE" && echo "Signature OK"

[[ "${1:-}" == "--install" ]] || exit 0

DEST="$HOME/Library/PreferencePanes/Jitouch.prefPane"
AGENT="$HOME/Library/LaunchAgents/com.jitouch.Jitouch.plist"

echo "==> Stopping the running Jitouch"
osascript -e 'quit application "System Settings"' 2>/dev/null || true
launchctl bootout "gui/$(id -u)/com.jitouch.Jitouch.agent" 2>/dev/null || true
killall Jitouch 2>/dev/null || true
# The pref pane rewrites the LaunchAgent with the correct path when it is opened.
rm -f "$AGENT"

echo "==> Installing to $DEST"
if [[ -d "/Library/PreferencePanes/Jitouch.prefPane" ]]; then
  echo "Note: a system-wide copy exists at /Library/PreferencePanes/Jitouch.prefPane; remove it with:"
  echo "  sudo rm -rf /Library/PreferencePanes/Jitouch.prefPane"
fi
rm -rf "$DEST"
ditto "$PREFPANE" "$DEST"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true

echo "==> Resetting the stale Accessibility entry for Jitouch"
tccutil reset Accessibility com.jitouch.Jitouch || true

echo "==> Opening the Jitouch pane; grant Accessibility to Jitouch when asked"
open "$DEST"

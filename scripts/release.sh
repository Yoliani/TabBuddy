#!/usr/bin/env bash
# release.sh — Build, sign, and prepare a TabBuddy release for GitHub
#
# Usage:
#   ./scripts/release.sh [version]
#
# Example:
#   ./scripts/release.sh 0.0.8
#
# Prerequisites:
#   - Xcode command-line tools installed
#   - Sparkle private key in macOS Keychain (generated with generate_keys)
#   - A Developer ID Application certificate for notarization
#
# After running this script:
#   1. Upload TabBuddy.zip to the GitHub release
#   2. Copy the signature printed by sign_update into appcast.xml
#   3. Commit and push appcast.xml to main
#   4. Publish the GitHub release

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
PROJECT="$REPO_ROOT/TabBuddy.xcodeproj"
SCHEME="TabBuddy"
DIST_DIR="$REPO_ROOT/dist"

VERSION="${1:-}"
if [[ -z "$VERSION" ]]; then
    echo "Usage: $0 <version>  (e.g. 0.0.8)"
    exit 1
fi

ARCHIVE_PATH="$DIST_DIR/$VERSION/TabBuddy.xcarchive"
APP_PATH="$DIST_DIR/$VERSION/TabBuddy.app"
ZIP_PATH="$DIST_DIR/$VERSION/TabBuddy.zip"
DMG_PATH="$DIST_DIR/$VERSION/TabBuddy.dmg"

mkdir -p "$DIST_DIR/$VERSION"

echo "==> Building archive for v$VERSION..."
xcodebuild archive \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration Release \
    -archivePath "$ARCHIVE_PATH" \
    | xcpretty 2>/dev/null || true

echo "==> Exporting .app..."
xcodebuild -exportArchive \
    -archivePath "$ARCHIVE_PATH" \
    -exportPath "$DIST_DIR/$VERSION" \
    -exportOptionsPlist "$REPO_ROOT/ExportOptions.plist"

echo "==> Zipping for notarization..."
cd "$DIST_DIR/$VERSION"
ditto -c -k --keepParent "TabBuddy.app" "TabBuddy.zip"
cd "$REPO_ROOT"

echo "==> Notarizing (this can take a few minutes)..."
xcrun notarytool submit "$ZIP_PATH" \
    --keychain-profile "TabBuddy-Notarization" \
    --wait

echo "==> Stapling ticket to .app..."
xcrun stapler staple "$APP_PATH"

echo "==> Re-zipping with staple ticket..."
rm "$ZIP_PATH"
cd "$DIST_DIR/$VERSION"
ditto -c -k --keepParent "TabBuddy.app" "TabBuddy.zip"
cd "$REPO_ROOT"

echo "==> Creating DMG..."
if command -v create-dmg &>/dev/null; then
    create-dmg \
        --volname "TabBuddy" \
        --window-size 600 400 \
        --icon-size 120 \
        --icon "TabBuddy.app" 175 190 \
        --app-drop-link 425 190 \
        "$DMG_PATH" \
        "$APP_PATH"
else
    echo "WARNING: create-dmg not found. Install with: brew install create-dmg"
    echo "Skipping DMG creation."
fi

# Find sign_update from Sparkle in DerivedData (any build)
SIGN_UPDATE=$(find ~/Library/Developer/Xcode/DerivedData -name "sign_update" -path "*/Sparkle/bin/sign_update" 2>/dev/null | head -1)
if [[ -z "$SIGN_UPDATE" ]]; then
    # Fallback to the path used in this project
    SIGN_UPDATE=$(find /Volumes/kingston/Extra/DerivedData -name "sign_update" -path "*/Sparkle/bin/sign_update" 2>/dev/null | head -1)
fi

if [[ -z "$SIGN_UPDATE" ]]; then
    echo ""
    echo "WARNING: Could not find Sparkle sign_update tool."
    echo "Build Sparkle via the Xcode project first, then re-run this script."
    echo ""
else
    echo ""
    echo "==> Signing update (copy this into appcast.xml):"
    echo ""
    "$SIGN_UPDATE" "$ZIP_PATH"
    echo ""
fi

ZIP_SIZE=$(stat -f%z "$ZIP_PATH")
echo "==> Zip size: $ZIP_SIZE bytes"
echo ""
echo "==> Done! Next steps:"
echo "    1. Create a GitHub release tagged v$VERSION"
echo "    2. Upload $ZIP_PATH (for Sparkle auto-update)"
if [[ -f "$DMG_PATH" ]]; then
echo "    3. Upload $DMG_PATH (for manual installs)"
echo "    4. Copy the edSignature above into appcast.xml"
echo "    5. Set length=\"$ZIP_SIZE\" in appcast.xml"
echo "    6. Commit and push appcast.xml to main"
echo "    7. Publish the GitHub release"
else
echo "    3. Copy the edSignature above into appcast.xml"
echo "    4. Set length=\"$ZIP_SIZE\" in appcast.xml"
echo "    5. Commit and push appcast.xml to main"
echo "    6. Publish the GitHub release"
fi

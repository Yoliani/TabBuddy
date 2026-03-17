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
        "$APP_PATH" || echo "WARNING: create-dmg exited with an error (DMG may already exist). Continuing."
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
    "$SIGN_UPDATE" "$ZIP_PATH" || true
    echo ""
fi

ZIP_SIZE=$(stat -f%z "$ZIP_PATH")
echo "==> Zip size: $ZIP_SIZE bytes"

# ── Auto-update appcast.xml ───────────────────────────────────────────────────
if [[ -n "$SIGN_UPDATE" ]]; then
    echo ""
    echo "==> Updating appcast.xml..."

    SIGN_OUTPUT=$("$SIGN_UPDATE" "$ZIP_PATH" 2>&1)
    echo "    sign_update output: $SIGN_OUTPUT"
    # Try XML attribute format first (sparkle:edSignature="..."), then raw format
    ED_SIG=$(echo "$SIGN_OUTPUT" | grep -o 'edSignature="[^"]*"' | cut -d'"' -f2 || true)
    if [[ -z "$ED_SIG" ]]; then
        # Newer Sparkle: sign_update outputs just the base64 signature string
        ED_SIG=$(echo "$SIGN_OUTPUT" | grep -v '^$' | head -1 || true)
    fi
    if [[ -z "$ED_SIG" ]]; then
        echo "WARNING: Could not parse edSignature — appcast.xml not updated."
    else
        PUB_DATE=$(date -u "+%a, %d %b %Y %T +0000")
        APPCAST="$REPO_ROOT/appcast.xml"

        # Replace placeholder or existing values in the single <enclosure> block
        sed -i '' \
            -e "s|sparkle:edSignature=\"[^\"]*\"|sparkle:edSignature=\"$ED_SIG\"|" \
            -e "s|length=\"[^\"]*\"|length=\"$ZIP_SIZE\"|" \
            -e "s|url=\"https://github.com/Yoliani/TabBuddy/releases/download/[^\"]*\"|url=\"https://github.com/Yoliani/TabBuddy/releases/download/v$VERSION/TabBuddy.zip\"|" \
            -e "s|<sparkle:shortVersionString>[^<]*</sparkle:shortVersionString>|<sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>|" \
            -e "s|<title>TabBuddy [^<]*</title>|<title>TabBuddy $VERSION</title>|" \
            -e "s|<pubDate>[^<]*</pubDate>|<pubDate>$PUB_DATE</pubDate>|" \
            "$APPCAST"

        echo "    ✓ appcast.xml updated (signature, length, url, version, date)"
    fi
fi

# ── Create GitHub release ─────────────────────────────────────────────────────
if ! command -v gh &>/dev/null; then
    echo ""
    echo "WARNING: 'gh' CLI not found. Install with: brew install gh"
    echo "Skipping GitHub release creation."
else
    echo ""
    echo "==> Creating GitHub release v$VERSION..."

    # Commit & push updated appcast.xml first
    cd "$REPO_ROOT"
    if [[ -n "$(git status --porcelain appcast.xml)" ]]; then
        git add appcast.xml
        git commit -m "chore: update appcast.xml for v$VERSION"
        git push origin main
        echo "    ✓ appcast.xml committed and pushed"
    fi

    RELEASE_NOTES="TabBuddy v$VERSION"

    UPLOAD_ASSETS=("$ZIP_PATH")
    [[ -f "$DMG_PATH" ]] && UPLOAD_ASSETS+=("$DMG_PATH")

    gh release create "v$VERSION" \
        --title "TabBuddy v$VERSION" \
        --notes "$RELEASE_NOTES" \
        "${UPLOAD_ASSETS[@]}"

    echo "    ✓ GitHub release v$VERSION created and assets uploaded"
    echo ""
    echo "==> Done! Release is live:"
    echo "    https://github.com/Yoliani/TabBuddy/releases/tag/v$VERSION"
fi

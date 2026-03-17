#!/usr/bin/env bash
# Reset macOS TCC permissions for TabBuddy.
# Run this when testing permission flows from scratch.
# Requires sudo for kTCCServiceScreenCapture.

BUNDLE_ID="dev.yoliani.TabBuddy"

echo "Resetting TCC permissions for $BUNDLE_ID..."

tccutil reset Accessibility   "$BUNDLE_ID" && echo "  ✓ Accessibility reset"
tccutil reset AppleEvents     "$BUNDLE_ID" && echo "  ✓ Apple Events reset"
sudo tccutil reset ScreenCapture "$BUNDLE_ID" && echo "  ✓ Screen Recording reset"

echo "Done. Restart TabBuddy to trigger permission prompts again."

#!/usr/bin/env bash
# Registers the reversed iOS OAuth client ID as a URL scheme (iOS + macOS),
# which Google Sign-In needs to return to the app after login.
set -euo pipefail
cd "$(dirname "$0")/.."
# The ID may be on the line after `_appleClientId =` (dart format).
id=$(tr -d '\n' < lib/data/gdrive/gdrive_config.dart |
  sed -n "s/.*_appleClientId = *'\([^']*\)';.*/\1/p")
[ -n "$id" ] || { echo "Set _appleClientId in lib/data/gdrive/gdrive_config.dart first"; exit 1; }
prefix=${id%.apps.googleusercontent.com}
scheme="com.googleusercontent.apps.${prefix}"
for plist in ios/Runner/Info.plist macos/Runner/Info.plist; do
  /usr/libexec/PlistBuddy -c "Delete :CFBundleURLTypes" "$plist" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes array" \
    -c "Add :CFBundleURLTypes:0 dict" \
    -c "Add :CFBundleURLTypes:0:CFBundleURLSchemes array" \
    -c "Add :CFBundleURLTypes:0:CFBundleURLSchemes:0 string $scheme" "$plist"
  /usr/libexec/PlistBuddy -c "Delete :GIDClientID" "$plist" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :GIDClientID string $id" "$plist"
  echo "Updated $plist"
done

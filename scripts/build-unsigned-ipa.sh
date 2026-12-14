#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED="$ROOT/build/DerivedData"
OUT="$ROOT/build/unsigned"
APP="$DERIVED/Build/Products/Release-iphoneos/Ledger.app"
IPA="$ROOT/build/Ledger-unsigned.ipa"

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "ERROR: Install Xcode and the iOS SDK on this Mac first." >&2
  exit 1
fi

xcodebuild \
  -project "$ROOT/LedgerIOS.xcodeproj" \
  -scheme LedgerIOS \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$DERIVED" \
  CODE_SIGNING_ALLOWED=NO \
  clean build

if [[ ! -d "$APP" ]]; then
  echo "ERROR: Xcode build succeeded but Ledger.app was not found: $APP" >&2
  exit 1
fi

/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist" >/dev/null
if [[ ! -f "$APP/WebApp/index.html" && ! -f "$APP/Resources/index.html" && ! -f "$APP/index.html" ]]; then
  echo "ERROR: Web resources were not copied into Ledger.app. Check the WebApp folder reference in Xcode." >&2
  find "$APP" -maxdepth 3 -type f | sed "s#^#$APP file: #" >&2
  exit 1
fi

rm -rf "$OUT"
mkdir -p "$OUT/Payload"
cp -R "$APP" "$OUT/Payload/Ledger.app"
rm -f "$IPA"
(cd "$OUT" && /usr/bin/zip -qry "$IPA" Payload)
/usr/bin/unzip -t "$IPA" >/dev/null

echo
echo "Unsigned IPA created: $IPA"
echo "Import this IPA into Feather and sign it with your certificate/profile."
echo "Bundle ID: $(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")"

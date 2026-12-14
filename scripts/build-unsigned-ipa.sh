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

# A top-level Resources/ folder causes Apple CFBundle to ignore root Info.plist on iOS!
if [[ -e "$APP/Resources" ]]; then
  echo "ERROR: Top-level Resources directory exists in Ledger.app, which breaks CFBundle/Feather parsing." >&2
  exit 1
fi

if [[ ! -f "$APP/WebApp/index.html" ]]; then
  echo "ERROR: Web resources were not copied into Ledger.app/WebApp." >&2
  find "$APP" -maxdepth 3 -type f | sed "s#^#$APP file: #" >&2
  exit 1
fi

rm -rf "$OUT"
mkdir -p "$OUT/Payload"
cp -R "$APP" "$OUT/Payload/Ledger.app"
chmod 755 "$OUT/Payload/Ledger.app/Ledger"

# Add ad-hoc code signature (LC_CODE_SIGNATURE + _CodeSignature) so zsign/Feather can resign cleanly
/usr/bin/codesign --force --deep --sign - "$OUT/Payload/Ledger.app"

# Verify Apple Foundation.Bundle parses Info.plist, identifier, executable, version, and icons cleanly
swift -e '
import Foundation
let url = URL(fileURLWithPath: CommandLine.arguments[1])
guard let b = Bundle(url: url),
      let id = b.bundleIdentifier, !id.isEmpty,
      let name = b.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, !name.isEmpty,
      let exec = b.object(forInfoDictionaryKey: "CFBundleExecutable") as? String, !exec.isEmpty,
      let ver = b.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String, !ver.isEmpty,
      let icons = b.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any], !icons.isEmpty else {
    fputs("ERROR: Foundation.Bundle failed to parse Ledger.app Info.plist!\n", stderr)
    exit(1)
}
print("Bundle verified: \(name) (\(id)) v\(ver), exec=\(exec)")
' "$OUT/Payload/Ledger.app"

rm -f "$IPA"
(cd "$OUT" && /usr/bin/zip -qry "$IPA" Payload)
/usr/bin/unzip -t "$IPA" >/dev/null

echo
echo "Unsigned/ad-hoc IPA created: $IPA"
echo "Import this IPA into Feather and sign it with your certificate/profile."
echo "Bundle ID: $(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$OUT/Payload/Ledger.app/Info.plist")"

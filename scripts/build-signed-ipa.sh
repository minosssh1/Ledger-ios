#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SIGN_DIR="$ROOT/signing"
DERIVED="$ROOT/build/DerivedData"
RAW_APP="$DERIVED/Build/Products/Release-iphoneos/Ledger.app"
SIGNED_OUT="$ROOT/build/signed"
SIGNED_APP="$SIGNED_OUT/Payload/Ledger.app"
SIGNED_IPA="$ROOT/build/Ledger-signed.ipa"
ENTITLEMENTS="$ROOT/build/entitlements.plist"
TMPKC="/tmp/ledger_sign_$$.keychain-db"

for req in "$SIGN_DIR/cert.p12" "$SIGN_DIR/profile.mobileprovision" "$SIGN_DIR/AppleWWDRCAG3.cer" "$SIGN_DIR/AppleRootCA.cer" "$SIGN_DIR/signing.env"; do
  if [[ ! -f "$req" ]]; then
    echo "ERROR: Missing required signing file: $req" >&2
    exit 1
  fi
done

# shellcheck disable=SC1091
source "$SIGN_DIR/signing.env"

# 1. Build clean Release Ledger.app & Ledger-unsigned.ipa
"$ROOT/scripts/build-unsigned-ipa.sh"

# 2. Extract Team ID and profile application-identifier from provisioning profile while keeping com.ledger.personal
APP_BUNDLE_ID="com.ledger.personal"
read -r TEAM_ID ENTITLEMENT_APP_ID < <(python3 - "$SIGN_DIR/profile.mobileprovision" "$ENTITLEMENTS" "$APP_BUNDLE_ID" <<'PY'
import plistlib, subprocess, sys
prov_path, ent_out, target_bundle = sys.argv[1], sys.argv[2], sys.argv[3]
xml_bytes = subprocess.check_output(["security", "cms", "-D", "-i", prov_path])
prov = plistlib.loads(xml_bytes)
ent = prov["Entitlements"]
app_id_full = ent["application-identifier"]
team_id = ent.get("com.apple.developer.team-identifier") or prov["TeamIdentifier"][0]
prefix = f"{team_id}."
suffix = app_id_full[len(prefix):] if app_id_full.startswith(prefix) else app_id_full
final_app_id = f"{team_id}.{target_bundle}" if suffix == "*" else app_id_full

clean_ent = {
    "application-identifier": final_app_id,
    "com.apple.developer.team-identifier": team_id,
    "get-task-allow": bool(ent.get("get-task-allow", False)),
    "keychain-access-groups": [f"{team_id}.*"],
}
with open(ent_out, "wb") as f:
    plistlib.dump(clean_ent, f)
print(team_id, final_app_id)
PY
)

echo "Signing Bundle ID: $APP_BUNDLE_ID (Team: $TEAM_ID, entitlement application-identifier: $ENTITLEMENT_APP_ID)"

# 3. Prepare Payload/Ledger.app with embedded provisioning profile and com.ledger.personal CFBundleIdentifier
rm -rf "$SIGNED_OUT"
mkdir -p "$SIGNED_OUT/Payload"
cp -R "$RAW_APP" "$SIGNED_APP"
chmod 755 "$SIGNED_APP/Ledger"

/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $APP_BUNDLE_ID" "$SIGNED_APP/Info.plist"
cp "$SIGN_DIR/profile.mobileprovision" "$SIGNED_APP/embedded.mobileprovision"
chmod 644 "$SIGNED_APP/embedded.mobileprovision"
xattr -cr "$SIGNED_APP"

# 4. Sign inside a completely isolated temporary keychain and always restore user's original keychain list
ORIG_KEYCHAINS=()
while IFS= read -r line; do
  kc="$(echo "$line" | sed -E 's/^[[:space:]]*"([^"]+)".*/\1/')"
  if [[ -n "$kc" ]]; then
    ORIG_KEYCHAINS+=("$kc")
  fi
done < <(security list-keychains -d user)

cleanup() {
  if [[ ${#ORIG_KEYCHAINS[@]} -gt 0 ]]; then
    security list-keychains -d user -s "${ORIG_KEYCHAINS[@]}" >/dev/null 2>&1 || true
  fi
  security delete-keychain "$TMPKC" >/dev/null 2>&1 || rm -f "$TMPKC"
}
trap cleanup EXIT

KC_PASS="ledger_tmp_$(date +%s)"
rm -f "$TMPKC"
security create-keychain -p "$KC_PASS" "$TMPKC"
security set-keychain-settings -lut 1200 "$TMPKC"
security unlock-keychain -p "$KC_PASS" "$TMPKC"

security import "$SIGN_DIR/AppleWWDRCAG3.cer" -k "$TMPKC" -T /usr/bin/codesign >/dev/null 2>&1 || true
security import "$SIGN_DIR/cert.p12" -k "$TMPKC" -P "$P12_PASSWORD" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KC_PASS" "$TMPKC" >/dev/null
security list-keychains -d user -s "$TMPKC" "${ORIG_KEYCHAINS[@]}"

IDENTITY_HASH="$(security find-identity -v -p codesigning "$TMPKC" | awk '/1\)/ {print $2; exit}')"
if [[ -z "$IDENTITY_HASH" ]]; then
  echo "ERROR: No valid signing identity found in temporary keychain." >&2
  security find-identity -p codesigning "$TMPKC" >&2
  exit 1
fi

/usr/bin/codesign --force --keychain "$TMPKC" --sign "$IDENTITY_HASH" --entitlements "$ENTITLEMENTS" --timestamp=none "$SIGNED_APP"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$SIGNED_APP"

# Verify Foundation.Bundle parses the signed app cleanly with com.ledger.personal
swift -e '
import Foundation
let url = URL(fileURLWithPath: CommandLine.arguments[1])
guard let b = Bundle(url: url),
      let id = b.bundleIdentifier, id == "com.ledger.personal",
      let name = b.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, !name.isEmpty,
      let ver = b.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String, !ver.isEmpty else {
    fputs("ERROR: Foundation.Bundle failed to parse signed Ledger.app or unexpected bundle ID!\n", stderr)
    exit(1)
}
print("Signed bundle verified: \(name) (\(id)) v\(ver)")
' "$SIGNED_APP"

rm -f "$SIGNED_IPA"
(cd "$SIGNED_OUT" && /usr/bin/zip -qry "$SIGNED_IPA" Payload)
/usr/bin/unzip -t "$SIGNED_IPA" >/dev/null

echo
echo "Signed IPA created: $SIGNED_IPA"
echo "Signed Bundle ID: $APP_BUNDLE_ID"

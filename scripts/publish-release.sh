#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

DEFAULT_VER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/LedgerIOS/Info.plist")"
TAG="${1:-v$DEFAULT_VER}"
NOTES="Ledger ${TAG}: привязка аккаунта (Google / Discord / Email), облачная синхронизация Supabase, системный OTA (itms-services://) и 120Hz ProMotion"

chmod +x scripts/build-unsigned-ipa.sh scripts/build-signed-ipa.sh
./scripts/build-signed-ipa.sh

SRC_ZIP="build/Ledger-iOS-source-${TAG}.zip"
git archive --format=zip --prefix=Ledger-iOS/ -o "$SRC_ZIP" HEAD
unzip -t "$SRC_ZIP" >/dev/null
if unzip -l "$SRC_ZIP" | grep -E "signing/|\.p12|\.mobileprovision" >/dev/null; then
  echo "ERROR: Signing credentials detected in source archive!" >&2
  exit 1
fi

git tag -f "$TAG"
git push origin main
git push -f origin "$TAG"

STAGING="$ROOT/build/release-staging"
rm -rf "$STAGING"
mkdir -p "$STAGING/.github/workflows"

cp "$ROOT/build/Ledger-signed.ipa" "$STAGING/Ledger-signed.ipa"
cp "$ROOT/build/Ledger-unsigned.ipa" "$STAGING/Ledger-unsigned.ipa"
cp "$ROOT/$SRC_ZIP" "$STAGING/Ledger-iOS-source-${TAG}.zip"
cp "$ROOT/.github/workflows/publish-release.yml" "$STAGING/.github/workflows/publish-release.yml"

python3 - "$STAGING/release-meta.json" "$TAG" "$NOTES" <<'PY'
import json, sys
out_path, tag, notes = sys.argv[1], sys.argv[2], sys.argv[3]
with open(out_path, "w", encoding="utf-8") as f:
    json.dump({"tag": tag, "notes": notes}, f, ensure_ascii=False, indent=2)
PY

OBJ_FORMAT="$(git rev-parse --show-object-format)"
ORIGIN_URL="$(git remote get-url origin)"

(
  cd "$STAGING"
  git init --object-format="$OBJ_FORMAT" -b release-staging
  git config user.name "$(git -C "$ROOT" config user.name)"
  git config user.email "$(git -C "$ROOT" config user.email)"
  git add .
  git commit -m "Stage release $TAG (signed IPA + unsigned IPA + sources)"
  git remote add origin "$ORIGIN_URL"
  git push --force origin release-staging
)

echo "Release $TAG staged to branch release-staging; GitHub Actions will publish the Release shortly."

#!/usr/bin/env python3
import argparse
import datetime
import json
import os
import plistlib
import shutil
import urllib.parse
import urllib.request
from pathlib import Path

OWNER = os.environ.get("GITHUB_REPOSITORY_OWNER", "minosssh1")
REPO = os.environ.get("GITHUB_REPOSITORY", f"{OWNER}/Ledger-ios").split("/")[-1]
RAW_BASE = f"https://raw.githubusercontent.com/{OWNER}/{REPO}/ota"
SIGNED_BUNDLE_ID = "app.dusk7322.coral744"


def fetch_latest_release_assets(owner: str, repo: str):
    url = f"https://api.github.com/repos/{owner}/{repo}/releases/latest"
    req = urllib.request.Request(url, headers={"Accept": "application/vnd.github+json", "User-Agent": "LedgerOTA"})
    token = os.environ.get("GITHUB_TOKEN")
    if token:
        req.add_header("Authorization", f"Bearer {token}")
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            rel = json.loads(resp.read().decode("utf-8"))
        signed_asset = None
        unsigned_asset = None
        for asset in rel.get("assets", []):
            name = asset.get("name", "")
            if name == "Ledger-signed.ipa":
                signed_asset = asset
            elif name == "Ledger-unsigned.ipa" or (name.endswith(".ipa") and unsigned_asset is None):
                unsigned_asset = asset
        if signed_asset or unsigned_asset:
            return {
                "version": str(rel.get("tag_name", "")).lstrip("v") or "2.0.2",
                "date": rel.get("published_at") or datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d"),
                "notes": rel.get("body") or "Нативный SwiftUI релиз Ledger iOS",
                "signed": signed_asset,
                "unsigned": unsigned_asset,
            }
    except Exception:
        return None
    return None


def main():
    parser = argparse.ArgumentParser(description="Generate Ledger iOS OTA install.plist, manifest.json, and Feather apps.json")
    parser.add_argument("--out", default="site", help="Output directory for ota branch")
    args = parser.parse_args()

    root = Path(__file__).resolve().parent.parent
    plist_path = root / "LedgerIOS" / "Info.plist"
    out_dir = (root / args.out).resolve()

    with plist_path.open("rb") as f:
        plist = plistlib.load(f)
    version = str(plist.get("CFBundleShortVersionString", "2.0.2")).strip()
    notes = "Ledger v2.0.2: настоящий системный OTA (itms-services://), 120Hz ProMotion, деликатный 3D-наклон карты и плавный Telegram-док"

    if out_dir.exists():
        shutil.rmtree(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    # Copy icons for install.plist
    icon120_src = root / "LedgerIOS" / "AppIcon60x60@2x.png"
    icon180_src = root / "LedgerIOS" / "AppIcon60x60@3x.png"
    if icon120_src.is_file():
        shutil.copy2(icon120_src, out_dir / "icon-120.png")
    if icon180_src.is_file():
        shutil.copy2(icon180_src, out_dir / "icon-180.png")

    now_iso = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    latest = fetch_latest_release_assets(OWNER, REPO)

    rel_version = latest["version"] if latest else version
    signed_url = (
        latest["signed"]["browser_download_url"]
        if latest and latest.get("signed")
        else f"https://github.com/{OWNER}/{REPO}/releases/download/v{rel_version}/Ledger-signed.ipa"
    )
    unsigned_url = (
        latest["unsigned"]["browser_download_url"]
        if latest and latest.get("unsigned")
        else f"https://github.com/{OWNER}/{REPO}/releases/download/v{rel_version}/Ledger-unsigned.ipa"
    )
    feather_ipa = latest["unsigned"] if (latest and latest.get("unsigned")) else (latest["signed"] if latest else None)

    # Generate Apple OTA install.plist (for itms-services:// direct install popup)
    install_plist = {
        "items": [
            {
                "assets": [
                    {"kind": "software-package", "url": signed_url},
                    {"kind": "display-image", "url": f"{RAW_BASE}/icon-120.png"},
                    {"kind": "full-size-image", "url": f"{RAW_BASE}/icon-180.png"},
                ],
                "metadata": {
                    "bundle-identifier": SIGNED_BUNDLE_ID,
                    "bundle-version": rel_version,
                    "kind": "software",
                    "title": "Ledger",
                },
            }
        ]
    }
    with (out_dir / "install.plist").open("wb") as f:
        plistlib.dump(install_plist, f, fmt=plistlib.FMT_XML)

    install_plist_url = f"{RAW_BASE}/install.plist"
    encoded_plist = urllib.parse.quote(f"{install_plist_url}?v={rel_version}", safe="")
    itms_url = f"itms-services://?action=download-manifest&url={encoded_plist}"

    manifest = {
        "version": rel_version,
        "minAppVersion": rel_version,
        "nativeOnly": True,
        "bundleId": SIGNED_BUNDLE_ID,
        "notes": latest["notes"] if latest else notes,
        "publishedAt": now_iso,
        "installPlistUrl": install_plist_url,
        "itmsInstallUrl": itms_url,
        "signedIpaUrl": signed_url,
        "unsignedIpaUrl": unsigned_url,
        "releaseUrl": f"https://github.com/{OWNER}/{REPO}/releases/latest",
        "appsSourceUrl": f"{RAW_BASE}/apps.json",
    }
    (out_dir / "manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    versions_list = []
    if latest and feather_ipa:
        versions_list.append({
            "version": rel_version,
            "date": latest["date"],
            "localizedDescription": latest["notes"],
            "downloadURL": feather_ipa["browser_download_url"],
            "size": feather_ipa.get("size", 0),
            "minOSVersion": "16.0",
        })

    apps_source = {
        "name": "Ledger iOS",
        "identifier": "com.ledger.personal.source",
        "subtitle": "Нативный учёт личных финансов (SwiftUI + CoreMotion)",
        "sourceURL": f"{RAW_BASE}/apps.json",
        "apps": [
            {
                "name": "Ledger",
                "bundleIdentifier": "com.ledger.personal",
                "developerName": OWNER,
                "subtitle": "Монохромные финансы Carbon Mono",
                "localizedDescription": notes,
                "versions": versions_list,
            }
        ],
    }
    (out_dir / "apps.json").write_text(
        json.dumps(apps_source, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    landing = f"""<!doctype html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Ledger iOS — Direct OTA Install &amp; Releases</title>
<style>
  body {{ margin:0; padding:32px 20px; background:#050506; color:#f4f4f5; font-family:-apple-system,BlinkMacSystemFont,sans-serif; }}
  .wrap {{ max-width:680px; margin:0 auto; }}
  .card {{ background:#111215; border:1px solid rgba(255,255,255,0.09); border-radius:20px; padding:22px; margin-top:16px; }}
  h1 {{ margin:0 0 8px; font-size:28px; }}
  p, small {{ color:#8b8f99; line-height:1.5; }}
  code {{ background:#181a1f; padding:2px 6px; border-radius:6px; color:#f4f5f7; font-size:13px; }}
  a {{ color:#f4f5f7; }}
  .btn {{ display:inline-block; margin-top:10px; padding:12px 18px; border-radius:999px; background:#f4f5f7; color:#050506; font-weight:700; text-decoration:none; }}
</style>
</head>
<body>
  <div class="wrap">
    <h1>Ledger iOS · v{rel_version}</h1>
    <p>Нативное SwiftUI-приложение в стиле Carbon Mono.</p>
    <div class="card">
      <strong>Прямая установка на iPhone (OTA)</strong><br>
      <a class="btn" href="{itms_url}">Установить Ledger v{rel_version}</a>
      <p>Install Manifest: <a href="{install_plist_url}"><code>{install_plist_url}</code></a></p>
      <p>Feather / AltStore Source: <a href="{RAW_BASE}/apps.json"><code>{RAW_BASE}/apps.json</code></a></p>
      <p>GitHub Releases (IPA + исходники): <a href="https://github.com/{OWNER}/{REPO}/releases"><code>github.com/{OWNER}/{REPO}/releases</code></a></p>
      <small>Обновлено: {now_iso}</small>
    </div>
  </div>
</body>
</html>
"""
    (out_dir / "index.html").write_text(landing, encoding="utf-8")
    (out_dir / ".nojekyll").write_text("", encoding="utf-8")
    print(f"Generated OTA install.plist + manifest.json + apps.json at {out_dir} for v{rel_version}")


if __name__ == "__main__":
    main()

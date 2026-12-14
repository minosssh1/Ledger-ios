#!/usr/bin/env python3
import argparse
import datetime
import json
import os
import plistlib
import shutil
import urllib.request
from pathlib import Path

OWNER = os.environ.get("GITHUB_REPOSITORY_OWNER", "minosssh1")
REPO = os.environ.get("GITHUB_REPOSITORY", f"{OWNER}/Ledger-ios").split("/")[-1]
RAW_BASE = f"https://raw.githubusercontent.com/{OWNER}/{REPO}/ota"
PAGES_BASE = f"https://{OWNER}.github.io/{REPO}"


def fetch_latest_ipa_release(owner: str, repo: str):
    url = f"https://api.github.com/repos/{owner}/{repo}/releases/latest"
    req = urllib.request.Request(url, headers={"Accept": "application/vnd.github+json", "User-Agent": "LedgerOTA"})
    token = os.environ.get("GITHUB_TOKEN")
    if token:
        req.add_header("Authorization", f"Bearer {token}")
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            rel = json.loads(resp.read().decode("utf-8"))
        for asset in rel.get("assets", []):
            if asset.get("name", "").endswith(".ipa"):
                return {
                    "version": str(rel.get("tag_name", "")).lstrip("v") or "2.0.0",
                    "date": rel.get("published_at") or datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d"),
                    "downloadURL": asset["browser_download_url"],
                    "size": asset.get("size", 0),
                    "notes": rel.get("body") or "Нативный SwiftUI релиз Ledger iOS",
                }
    except Exception:
        return None
    return None


def main():
    parser = argparse.ArgumentParser(description="Generate Ledger native Feather source and release metadata")
    parser.add_argument("--out", default="site", help="Output directory for ota branch")
    args = parser.parse_args()

    root = Path(__file__).resolve().parent.parent
    plist_path = root / "LedgerIOS" / "Info.plist"
    out_dir = (root / args.out).resolve()

    with plist_path.open("rb") as f:
        plist = plistlib.load(f)
    version = str(plist.get("CFBundleShortVersionString", "2.0.0")).strip()
    notes = "Нативное SwiftUI-приложение Carbon Mono: карта с акселерометром, ввод текущего баланса, каталог подписок и Telegram Liquid Glass док"

    if out_dir.exists():
        shutil.rmtree(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    now_iso = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    latest_ipa = fetch_latest_ipa_release(OWNER, REPO)

    versions_list = []
    if latest_ipa:
        versions_list.append({
            "version": latest_ipa["version"],
            "date": latest_ipa["date"],
            "localizedDescription": latest_ipa["notes"],
            "downloadURL": latest_ipa["downloadURL"],
            "size": latest_ipa["size"],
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

    manifest = {
        "version": version,
        "minAppVersion": version,
        "nativeOnly": True,
        "notes": notes,
        "publishedAt": now_iso,
        "releaseUrl": f"https://github.com/{OWNER}/{REPO}/releases/latest",
        "appsSourceUrl": f"{RAW_BASE}/apps.json",
    }
    (out_dir / "manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    landing = f"""<!doctype html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Ledger iOS — Native Releases &amp; Feather Source</title>
<style>
  body {{ margin:0; padding:32px 20px; background:#050506; color:#f4f4f5; font-family:-apple-system,BlinkMacSystemFont,sans-serif; }}
  .wrap {{ max-width:680px; margin:0 auto; }}
  .card {{ background:#111215; border:1px solid rgba(255,255,255,0.09); border-radius:20px; padding:22px; margin-top:16px; }}
  h1 {{ margin:0 0 8px; font-size:28px; }}
  p, small {{ color:#8b8f99; line-height:1.5; }}
  code {{ background:#181a1f; padding:2px 6px; border-radius:6px; color:#f4f5f7; font-size:13px; }}
  a {{ color:#f4f5f7; }}
</style>
</head>
<body>
  <div class="wrap">
    <h1>Ledger iOS · v{version}</h1>
    <p>Нативное SwiftUI-приложение в стиле Carbon Mono.</p>
    <div class="card">
      <strong>Обновления и Feather Source</strong>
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
    print(f"Generated Feather/OTA metadata at {out_dir} for native v{version}")


if __name__ == "__main__":
    main()

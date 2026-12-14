#!/usr/bin/env python3
import argparse
import datetime
import hashlib
import json
import os
import shutil
import urllib.request
from pathlib import Path

OWNER = os.environ.get("GITHUB_REPOSITORY_OWNER", "minosssh1")
REPO = os.environ.get("GITHUB_REPOSITORY", f"{OWNER}/Ledger-ios").split("/")[-1]
PAGES_BASE = f"https://{OWNER}.github.io/{REPO}"
OTA_FILES = ["index.html", "style.css", "app.js"]


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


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
                    "version": str(rel.get("tag_name", "")).lstrip("v") or "1.0.2",
                    "date": rel.get("published_at") or datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d"),
                    "downloadURL": asset["browser_download_url"],
                    "size": asset.get("size", 0),
                    "notes": rel.get("body") or "Автоматическая сборка Ledger iOS",
                }
    except Exception:
        return None
    return None


def main():
    parser = argparse.ArgumentParser(description="Generate Ledger OTA manifest and Feather source")
    parser.add_argument("--out", default="site", help="Output directory for GitHub Pages")
    args = parser.parse_args()

    root = Path(__file__).resolve().parent.parent
    res_dir = root / "LedgerIOS" / "Resources"
    out_dir = (root / args.out).resolve()
    ota_files_dir = out_dir / "ota" / "files"

    if out_dir.exists():
        shutil.rmtree(out_dir)
    ota_files_dir.mkdir(parents=True, exist_ok=True)

    meta = json.loads((res_dir / "web-version.json").read_text(encoding="utf-8"))
    version = str(meta["version"]).strip()
    min_app_version = str(meta.get("minAppVersion", "1.0.2")).strip()
    notes = str(meta.get("notes", "")).strip()

    manifest_files = []
    for rel_path in OTA_FILES:
        src = res_dir / rel_path
        if not src.is_file():
            raise FileNotFoundError(f"Missing required OTA file: {src}")
        dst = ota_files_dir / rel_path
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dst)
        manifest_files.append({
            "path": rel_path,
            "sha256": sha256_file(dst),
            "size": dst.stat().st_size,
        })

    # Copy web-version.json as well for reference
    shutil.copy2(res_dir / "web-version.json", ota_files_dir / "web-version.json")

    now_iso = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    manifest = {
        "version": version,
        "minAppVersion": min_app_version,
        "notes": notes,
        "publishedAt": now_iso,
        "baseUrl": f"{PAGES_BASE}/ota/files",
        "releaseUrl": f"https://github.com/{OWNER}/{REPO}/releases/latest",
        "files": manifest_files,
    }
    (out_dir / "ota" / "manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    # Generate AltStore/Feather compatible source (apps.json)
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
        "subtitle": "Автономный учёт личных финансов",
        "sourceURL": f"{PAGES_BASE}/apps.json",
        "apps": [
            {
                "name": "Ledger",
                "bundleIdentifier": "com.ledger.personal",
                "developerName": OWNER,
                "subtitle": "Личные финансы на устройстве с OTA-обновлениями",
                "localizedDescription": notes or "Автономное iOS-приложение для учёта доходов, расходов, подписок и целей.",
                "versions": versions_list,
            }
        ],
    }
    (out_dir / "apps.json").write_text(
        json.dumps(apps_source, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    # Write status landing page
    rows = "\n".join(
        f"<tr><td><code>{f['path']}</code></td><td>{f['size']} B</td><td><code>{f['sha256'][:16]}…</code></td></tr>"
        for f in manifest_files
    )
    landing = f"""<!doctype html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Ledger iOS — OTA Server</title>
<style>
  body {{ margin:0; padding:32px 20px; background:#101114; color:#f4f4f5; font-family:-apple-system,BlinkMacSystemFont,sans-serif; }}
  .wrap {{ max-width:680px; margin:0 auto; }}
  .card {{ background:#191a1e; border:1px solid #34353b; border-radius:18px; padding:22px; margin-top:16px; }}
  h1 {{ margin:0 0 8px; font-size:28px; }}
  p, small {{ color:#a3a4aa; line-height:1.5; }}
  code {{ background:#25262c; padding:2px 6px; border-radius:6px; color:#e4e5ea; font-size:13px; }}
  a {{ color:#d8d9de; }}
  table {{ width:100%; border-collapse:collapse; margin-top:12px; font-size:13px; }}
  th, td {{ text-align:left; padding:8px 6px; border-bottom:1px solid #2b2c32; }}
</style>
</head>
<body>
  <div class="wrap">
    <h1>Ledger iOS · OTA</h1>
    <p>Текущая веб-версия: <code>v{version}</code> (мин. версия приложения: <code>v{min_app_version}</code>)</p>
    <div class="card">
      <strong>Эндпоинты обновлений</strong>
      <p>Web OTA Manifest: <a href="ota/manifest.json"><code>{PAGES_BASE}/ota/manifest.json</code></a></p>
      <p>Feather / AltStore Source: <a href="apps.json"><code>{PAGES_BASE}/apps.json</code></a></p>
      <p>GitHub Releases (IPA): <a href="https://github.com/{OWNER}/{REPO}/releases"><code>github.com/{OWNER}/{REPO}/releases</code></a></p>
      <small>Обновлено: {now_iso}</small>
    </div>
    <div class="card">
      <strong>Файлы бандла и SHA-256</strong>
      <table>
        <thead><tr><th>Файл</th><th>Размер</th><th>SHA-256</th></tr></thead>
        <tbody>{rows}</tbody>
      </table>
    </div>
  </div>
</body>
</html>
"""
    (out_dir / "index.html").write_text(landing, encoding="utf-8")
    (out_dir / ".nojekyll").write_text("", encoding="utf-8")
    print(f"Generated OTA site at {out_dir} for version v{version}")


if __name__ == "__main__":
    main()

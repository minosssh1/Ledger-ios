import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const OWNER = "minosssh1";
const REPO = "Ledger-ios";
const BUNDLE_ID = "app.dusk7322.coral744";
const SELF_BASE = "https://ckpfmihffwhwwtuciikh.supabase.co/functions/v1/ota-install";

const CACHE_TTL_MS = 5 * 60 * 1000;
const MAX_IPA_CACHE = 2;
const MAX_ICON_CACHE = 2;

interface CacheEntry {
  bytes: Uint8Array;
  fetchedAt: number;
}

const ipaCache = new Map<string, CacheEntry>();
const iconCache = new Map<string, CacheEntry>();

const SEMVER_RE = /^v?(\d+\.\d+\.\d+)$/;
const TAG_RE = /^v\d+\.\d+\.\d+$/;

function baseCorsHeaders(): Record<string, string> {
  return {
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Methods": "GET, HEAD, OPTIONS",
    "Access-Control-Allow-Headers": "Range, Content-Type, Cache-Control",
  };
}

function getCached(cache: Map<string, CacheEntry>, key: string): Uint8Array | null {
  const entry = cache.get(key);
  if (!entry) return null;
  if (Date.now() - entry.fetchedAt > CACHE_TTL_MS) {
    cache.delete(key);
    return null;
  }
  return entry.bytes;
}

function setCached(cache: Map<string, CacheEntry>, key: string, bytes: Uint8Array, maxEntries: number) {
  if (cache.has(key)) {
    cache.delete(key);
  }
  while (cache.size >= maxEntries) {
    const oldestKey = cache.keys().next().value;
    if (oldestKey === undefined) break;
    cache.delete(oldestKey);
  }
  cache.set(key, { bytes, fetchedAt: Date.now() });
}

function escapeXml(value: string): string {
  return value
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&apos;");
}

async function resolveLatestVersion(): Promise<string> {
  try {
    const resp = await fetch(
      `https://raw.githubusercontent.com/${OWNER}/${REPO}/ota/manifest.json?t=${Date.now()}`,
      { headers: { "User-Agent": "LedgerOTAEdge/1.0", "Cache-Control": "no-cache" } },
    );
    if (resp.ok) {
      const json = await resp.json();
      const raw = typeof json?.version === "string" ? json.version.trim() : "";
      const m = raw.match(SEMVER_RE);
      if (m) return m[1];
    }
  } catch {
    // Fallback below
  }

  try {
    const resp = await fetch(
      `https://api.github.com/repos/${OWNER}/${REPO}/releases/latest`,
      {
        headers: {
          "Accept": "application/vnd.github+json",
          "User-Agent": "LedgerOTAEdge/1.0",
        },
      },
    );
    if (resp.ok) {
      const json = await resp.json();
      const raw = typeof json?.tag_name === "string" ? json.tag_name.trim() : "";
      const m = raw.match(SEMVER_RE);
      if (m) return m[1];
    }
  } catch {
    // Fallback below
  }

  return "2.1.1";
}

function buildInstallPlist(version: string): string {
  const safeVersion = escapeXml(version);
  const ipaUrl = escapeXml(`${SELF_BASE}/ipa/v${version}/Ledger-signed.ipa`);
  const iconSmallUrl = escapeXml(`${SELF_BASE}/icon-57.png`);
  const iconLargeUrl = escapeXml(`${SELF_BASE}/icon-512.png`);
  const bundleId = escapeXml(BUNDLE_ID);

  return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
\t<key>items</key>
\t<array>
\t\t<dict>
\t\t\t<key>assets</key>
\t\t\t<array>
\t\t\t\t<dict>
\t\t\t\t\t<key>kind</key>
\t\t\t\t\t<string>software-package</string>
\t\t\t\t\t<key>url</key>
\t\t\t\t\t<string>${ipaUrl}</string>
\t\t\t\t</dict>
\t\t\t\t<dict>
\t\t\t\t\t<key>kind</key>
\t\t\t\t\t<string>display-image</string>
\t\t\t\t\t<key>needs-shine</key>
\t\t\t\t\t<false/>
\t\t\t\t\t<key>url</key>
\t\t\t\t\t<string>${iconSmallUrl}</string>
\t\t\t\t</dict>
\t\t\t\t<dict>
\t\t\t\t\t<key>kind</key>
\t\t\t\t\t<string>full-size-image</string>
\t\t\t\t\t<key>needs-shine</key>
\t\t\t\t\t<false/>
\t\t\t\t\t<key>url</key>
\t\t\t\t\t<string>${iconLargeUrl}</string>
\t\t\t\t</dict>
\t\t\t</array>
\t\t\t<key>metadata</key>
\t\t\t<dict>
\t\t\t\t<key>bundle-identifier</key>
\t\t\t\t<string>${bundleId}</string>
\t\t\t\t<key>bundle-version</key>
\t\t\t\t<string>${safeVersion}</string>
\t\t\t\t<key>kind</key>
\t\t\t\t<string>software</string>
\t\t\t\t<key>title</key>
\t\t\t\t<string>Ledger</string>
\t\t\t</dict>
\t\t</dict>
\t</array>
</dict>
</plist>
`;
}

async function loadIpaBytes(tag: string): Promise<Uint8Array> {
  const cached = getCached(ipaCache, tag);
  if (cached) return cached;

  const url = `https://github.com/${OWNER}/${REPO}/releases/download/${tag}/Ledger-signed.ipa`;
  const resp = await fetch(url, {
    redirect: "follow",
    headers: { "User-Agent": "LedgerOTAEdge/1.0" },
  });
  if (!resp.ok) {
    throw new Error(`Failed to fetch IPA (${resp.status})`);
  }

  const buf = await resp.arrayBuffer();
  const bytes = new Uint8Array(buf);
  if (
    bytes.byteLength <= 10000 ||
    bytes[0] !== 0x50 ||
    bytes[1] !== 0x4B ||
    bytes[2] !== 0x03 ||
    bytes[3] !== 0x04
  ) {
    throw new Error("Invalid IPA archive payload");
  }

  setCached(ipaCache, tag, bytes, MAX_IPA_CACHE);
  return bytes;
}

async function loadIconBytes(primaryFile: string, fallbackFile: string): Promise<Uint8Array> {
  const cached = getCached(iconCache, primaryFile);
  if (cached) return cached;

  for (const name of [primaryFile, fallbackFile]) {
    const url = `https://raw.githubusercontent.com/${OWNER}/${REPO}/ota/${name}?t=${Date.now()}`;
    const resp = await fetch(url, {
      redirect: "follow",
      headers: { "User-Agent": "LedgerOTAEdge/1.0" },
    });
    if (resp.ok) {
      const bytes = new Uint8Array(await resp.arrayBuffer());
      if (bytes.byteLength > 100) {
        setCached(iconCache, primaryFile, bytes, MAX_ICON_CACHE);
        return bytes;
      }
    }
  }

  throw new Error(`Icon not found: ${primaryFile}`);
}

type ByteRangeResult =
  | { kind: "full" }
  | { kind: "partial"; start: number; end: number }
  | { kind: "invalid" };

function parseRangeHeader(rangeHeader: string, total: number): ByteRangeResult {
  const match = rangeHeader.trim().match(/^bytes=(\d*)-(\d*)$/i);
  if (!match) return { kind: "invalid" };

  const startStr = match[1];
  const endStr = match[2];

  if (startStr === "" && endStr === "") {
    return { kind: "invalid" };
  }

  if (startStr === "") {
    const suffixLen = Number(endStr);
    if (!Number.isFinite(suffixLen) || suffixLen <= 0) {
      return { kind: "invalid" };
    }
    const start = Math.max(0, total - suffixLen);
    const end = total - 1;
    return { kind: "partial", start, end };
  }

  const start = Number(startStr);
  if (!Number.isFinite(start) || start < 0 || start >= total) {
    return { kind: "invalid" };
  }

  let end = endStr === "" ? total - 1 : Number(endStr);
  if (!Number.isFinite(end) || end < start) {
    return { kind: "invalid" };
  }
  end = Math.min(end, total - 1);

  return { kind: "partial", start, end };
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: baseCorsHeaders() });
  }

  if (req.method !== "GET" && req.method !== "HEAD") {
    return new Response("Method Not Allowed", {
      status: 405,
      headers: { ...baseCorsHeaders(), "Allow": "GET, HEAD, OPTIONS" },
    });
  }

  const isHead = req.method === "HEAD";
  const url = new URL(req.url);
  const path = url.pathname;

  // 1. */install.plist or */vX.Y.Z/install.plist
  if (path.endsWith("/install.plist")) {
    let resolvedVersion: string | null = null;

    const pathMatch = path.match(/\/(v?\d+\.\d+\.\d+)\/install\.plist$/);
    if (pathMatch) {
      const m = pathMatch[1].match(SEMVER_RE);
      if (m) resolvedVersion = m[1];
    }

    if (!resolvedVersion) {
      const qv = url.searchParams.get("v")?.trim() ?? "";
      const m = qv.match(SEMVER_RE);
      if (m) resolvedVersion = m[1];
    }

    if (!resolvedVersion) {
      resolvedVersion = await resolveLatestVersion();
    }

    const xml = buildInstallPlist(resolvedVersion);
    const bodyBytes = new TextEncoder().encode(xml);
    const headers: Record<string, string> = {
      ...baseCorsHeaders(),
      "Content-Type": "application/xml; charset=utf-8",
      "Content-Length": String(bodyBytes.byteLength),
      "Cache-Control": "no-store, max-age=0",
    };

    return new Response(isHead ? null : bodyBytes, { status: 200, headers });
  }

  // 2. */ipa/:tag/Ledger-signed.ipa
  const ipaMatch = path.match(/\/ipa\/([^/]+)\/Ledger-signed\.ipa$/);
  if (ipaMatch) {
    const tag = ipaMatch[1];
    if (!TAG_RE.test(tag)) {
      return new Response("Invalid release tag", { status: 400, headers: baseCorsHeaders() });
    }

    let bytes: Uint8Array;
    try {
      bytes = await loadIpaBytes(tag);
    } catch (err) {
      const msg = err instanceof Error ? err.message : "Unable to load IPA";
      return new Response(msg, { status: 502, headers: baseCorsHeaders() });
    }

    const total = bytes.byteLength;
    const commonHeaders: Record<string, string> = {
      ...baseCorsHeaders(),
      "Content-Type": "application/octet-stream",
      "Accept-Ranges": "bytes",
      "Cache-Control": "public, max-age=300",
    };

    if (isHead) {
      return new Response(null, {
        status: 200,
        headers: {
          ...commonHeaders,
          "Content-Length": String(total),
        },
      });
    }

    const rangeHeader = req.headers.get("range");
    if (rangeHeader) {
      const parsed = parseRangeHeader(rangeHeader, total);
      if (parsed.kind === "invalid") {
        return new Response(null, {
          status: 416,
          headers: {
            ...baseCorsHeaders(),
            "Content-Range": `bytes */${total}`,
          },
        });
      }
      if (parsed.kind === "partial") {
        const slice = bytes.subarray(parsed.start, parsed.end + 1);
        return new Response(slice, {
          status: 206,
          headers: {
            ...commonHeaders,
            "Content-Range": `bytes ${parsed.start}-${parsed.end}/${total}`,
            "Content-Length": String(slice.byteLength),
          },
        });
      }
    }

    return new Response(bytes, {
      status: 200,
      headers: {
        ...commonHeaders,
        "Content-Length": String(total),
      },
    });
  }

  // 3. */icon-57.png and */icon-512.png
  if (path.endsWith("/icon-57.png") || path.endsWith("/icon-512.png")) {
    const isSmall = path.endsWith("/icon-57.png");
    const primary = isSmall ? "icon-57.png" : "icon-512.png";
    const fallback = isSmall ? "icon-120.png" : "icon-180.png";

    try {
      const bytes = await loadIconBytes(primary, fallback);
      const headers: Record<string, string> = {
        ...baseCorsHeaders(),
        "Content-Type": "image/png",
        "Content-Length": String(bytes.byteLength),
        "Cache-Control": "public, max-age=3600",
      };
      return new Response(isHead ? null : bytes, { status: 200, headers });
    } catch {
      return new Response("Icon not found", { status: 404, headers: baseCorsHeaders() });
    }
  }

  return new Response("Not Found", { status: 404, headers: baseCorsHeaders() });
});

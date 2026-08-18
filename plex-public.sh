#!/usr/bin/env bash
# Find a direct public URL and an X-Plex-Token for a Plex server you have
# access to via your Plex account. Plex Relay cannot be used for downloads.
#
# Usage:
#   ./plex-public.sh --plextv-token YOUR_PLEXTV_TOKEN
#
# Where to get the PLEXtv token (this one, NOT the server token):
#   1. Sign in at https://id.plex.tv/authenticate?clientID=... — easiest is:
#      browser DevTools on https://app.plex.tv -> Network -> any request to
#      plex.tv -> request header X-Plex-Token (or "Plex Account" token).
#   2. Or https://my.plex.com (Account -> Settings) if a token is shown.

set -euo pipefail

plextv_token=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --plextv-token)
      [[ $# -ge 2 ]] || { echo "Missing token after $1" >&2; exit 2; }
      plextv_token="$2"; shift 2 ;;
    -h|--help)
      grep '^# ' "$0" | sed 's/^# \{0,1\}//'
      exit 0 ;;
    *)
      echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

[[ -n "$plextv_token" ]] || { echo "Missing --plextv-token" >&2; exit 2; }
command -v python3 >/dev/null || { echo "python3 is required." >&2; exit 2; }

python3 - "$plextv_token" <<'PY'
import json
import sys
import urllib.request

token = sys.argv[1]
client_id = "plex-public-token-fetch"

def call(url, extra=None):
    headers = {
        "X-Plex-Client-Identifier": client_id,
        "X-Plex-Product": "Plex for macOS",
        "X-Plex-Device-Id": "plex-public-token-fetch",
        "X-Plex-Version": "1.0",
    }
    if extra:
        headers.update(extra)
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=30) as resp:
        body = resp.read().decode("utf-8", "replace")
        return resp.headers, body

# 1. Log the client identifier in against plex.tv with the user's account token.
try:
    call("https://plex.tv/api/v2/identity",
         {"Authorization": f"Bearer {token}", "X-Plex-Token": token})
except Exception as e:
    sys.exit(f"plex.tv auth failed ({e}). Check that the PLEXtv token is valid and not expired.")

# 2. Ask plex.tv for the direct public address of each server the account can see.
try:
    _, body = call("https://plex.tv/api/v2/servers?includeHttps=1")
except Exception as e:
    sys.exit(f"plex.tv servers list failed: {e}")

servers = json.loads(body).get("servers") or []
if not servers:
    sys.exit("plex.tv reports no servers for this account. "
             "If the server belongs to someone else, ask them to share it with you "
             "via 'Share' (not just a shared library), or to port-forward/publish the server.")

for s in servers:
    host = (s.get("host") or "").strip()
    port = s.get("port") or 32400
    uuid = s.get("X-PM-UUID")
    name = s.get("name") or s.get("title") or "?"
    ip = s.get("ipaddress") or ""
    if not host or not uuid:
        print(f"- {name}: plex.tv has no direct public address for this server. "
              f"The owner must enable Remote Access or port-forward 32400; "
              f"Plex Relay cannot be used for downloads.")
        continue
    server_url = f"https://{host}:{port}"

    # 3. Use the direct public address to obtain a server token for this client.
    try:
        headers, _ = call(f"{server_url}/status/sessions", {
            "X-Plex-Client-Identifier": client_id,
            "X-Plex-Device-Id": "plex-public-token-fetch",
            "X-PM-UUID": uuid,
            "X-Plex-Distributed-Client-Id": client_id,
            "Authorization": f"Bearer {token}",
        })
    except Exception as e:
        print(f"- {name}: {server_url}  (reachable? but token request failed: {e})")
        continue
    stoken = headers.get("X-Plex-Token")
    shost = headers.get("X-Plex-Host") or ""
    print(f"- {name}")
    print(f"    server: {server_url}")
    if ip:
        print(f"    direct IP: http://{ip}:{port}  (may be private/unreachable)")
    if stoken:
        print(f"    token:  {stoken}")
        if shost:
            print(f"    (Plex reported relay host: {shost}; downloads require the direct server URL above)")
        print(f"\n    Then: ./download-plex.sh --server {host}:{port} "
              f"--token {stoken} --list")
    else:
        print("    token:  NOT ISSUED — the owner likely restricts third-party "
              "clients. Ask them for an X-Plex-Token, or for the file directly.")
PY

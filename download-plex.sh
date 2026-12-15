#!/usr/bin/env bash
# Download a video from a Plex server you own or are authorized to access.
#
# Usage:
#   ./download-plex.sh --server 192.168.1.10:32400 --token MYTOKEN --file '/Movies/Example/Example.mkv'

set -euo pipefail

usage() {
  cat <<'EOF'
Usage: download-plex.sh --server HOST:PORT --token TOKEN --file PATH [options]

Downloads the ORIGINAL source file (no re-encoding) from a Plex server to the
output directory. The server owner must allow downloads for your account.

Required:
  --server HOST:PORT   Plex Media Server address, e.g. 192.168.1.10:32400
                       (a full http:// or https:// prefix is also accepted)
  --token TOKEN        Your X-Plex-Token (browser DevTools -> Network -> any
                       request to your server -> X-Plex-Token header)
  --file PATH          Path of the file inside the Plex library, e.g.
                       '/Movies/Example/Example.mkv'. A matching suffix is
                       enough, e.g. '/Example/Example.mkv'. A title (or part
                       of a title) also works, e.g. 'Brand New Day'.

Options:
  --list               List items in the library(ies) instead of downloading.
                       Combine with --file to filter to matching items.
  -o, --output DIRECTORY   Directory to save into (default: current directory)
  -h, --help               Show this help

Examples:
  ./download-plex.sh --server 192.168.1.10:32400 --token abc123 \
    --file '/Movies/Example/Example.mkv'
  ./download-plex.sh -o ~/Videos --server 192.168.1.10:32400 --token abc123 \
    --file '/Example/Example.mkv'
  ./download-plex.sh --server 192.168.1.10:32400 --token abc123 --list
  ./download-plex.sh --server 192.168.1.10:32400 --token abc123 --list \
    --file '/Example'

Notes:
  - This requests the matching media part from Plex, so the source file is
    saved without re-encoding.
  - If a download is interrupted (network drop, timeout, Ctrl-C, ...), the
    partially-downloaded file is kept as '<file>.part'. Re-run the same
    command to resume from where it stopped (requires the server to support
    HTTP Range requests, which Plex does).
  - Only download content you own or are licensed to save.
EOF
}

server=""
token=""
file_path=""
list_mode=false
output_dir="$(pwd)"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --server)
      [[ $# -ge 2 ]] || { echo "Missing address after $1" >&2; exit 2; }
      server="$2"; shift 2 ;;
    --token)
      [[ $# -ge 2 ]] || { echo "Missing token after $1" >&2; exit 2; }
      token="$2"; shift 2 ;;
    --file)
      [[ $# -ge 2 ]] || { echo "Missing path after $1" >&2; exit 2; }
      file_path="$2"; shift 2 ;;
    --list)
      list_mode=true; shift ;;
    -o|--output)
      [[ $# -ge 2 ]] || { echo "Missing directory after $1" >&2; exit 2; }
      output_dir="$2"; shift 2 ;;
    -h|--help)
      usage; exit 0 ;;
    *)
      echo "Unknown option or value: $1" >&2
      usage >&2
      exit 2 ;;
  esac
done

[[ -n "$server" ]] || { echo "Missing --server" >&2; usage >&2; exit 2; }
[[ -n "$token"  ]] || { echo "Missing --token"  >&2; usage >&2; exit 2; }
if [[ "$list_mode" != true ]]; then
  [[ -n "$file_path" ]] || { echo "Missing --file (or use --list to browse)" >&2; usage >&2; exit 2; }
fi
command -v python3 >/dev/null || { echo "python3 is required but was not found." >&2; exit 2; }
command -v curl    >/dev/null || { echo "curl is required but was not found."    >&2; exit 2; }

# Normalize the server address to a base URL.
if [[ "$server" =~ ^https?:// ]]; then
  base="$server"
else
  base="http://$server"
fi
base="${base%/}"

if [[ "$list_mode" == true ]]; then
  python3 - "$base" "$token" "$file_path" <<'PY'
import sys
import urllib.request
import xml.etree.ElementTree as ET
from urllib.error import HTTPError, URLError

base, token, wanted = sys.argv[1], sys.argv[2], sys.argv[3].strip().strip("/")

def get(url):
    req = urllib.request.Request(url, headers={"X-Plex-Token": token})
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            return ET.parse(resp).getroot()
    except HTTPError as error:
        if error.code == 401:
            sys.exit("Plex authentication failed (HTTP 401). Check that --token is a fresh X-Plex-Token from the account that can access this server.")
        if error.code == 403:
            sys.exit("Plex access was denied (HTTP 403). Check this account's library permissions.")
        sys.exit(f"Plex request failed (HTTP {error.code}: {error.reason}).")
    except URLError as error:
        sys.exit(f"Plex connection failed: {error.reason}")

# NOTE: some servers (e.g. via plex.direct relays) treat limit=0 as
# "almost nothing", so always request explicit pages and stop on a short
# page.
def all_videos(sid):
    vids, offset, page = [], 0, 500
    while True:
        root = get(f"{base}/library/sections/{sid}/all?limit={page}&offset={offset}")
        chunk = list(root.iter("Video"))
        vids.extend(chunk)
        if len(chunk) < page:
            break
        offset += page
    return vids

def matches(part_file, title):
    if not wanted:
        return True
    f = (part_file or "").strip().strip("/")
    if f and (f == wanted or f.endswith("/" + wanted) or wanted.endswith("/" + f)):
        return True
    w, t = wanted.strip().lower(), (title or "").strip().lower()
    return bool(t) and (t == w or w in t)

found = 0
sections = get(base + "/library/sections")
for section in sections.findall("Directory"):
    sid = section.get("key")
    videos = all_videos(sid)
    if not videos:
        continue
    print(f"\n{section.get('title') or sid} ({len(videos)} items)")
    for video in videos:
        matched_parts = [
            (media, part)
            for media in video.findall("./Media")
            for part in media.findall("./Part")
            if matches(part.get("file"), video.get("title"))
        ]
        if not matched_parts:
            continue
        found += 1
        year = video.get("year")
        print(f"  {video.get('key')}\t{video.get('title') or '?'}"
              + (f" ({year})" if year else ""))
        for media, part in matched_parts:
            src_file = part.get("file") or ""
            print(f"      file: {src_file or '(not shown)'}")
            print(f"      {media.get('videoResolution') or media.get('VideoResolution') or '?'}"
                  f"  video: {media.get('videoCodec') or '?'}"
                  f"  audio: {media.get('audioCodec') or '?'}"
                  f"  container: {media.get('container') or '?'}")
if found == 0:
    print("No items matched." if wanted else "No video items found in the library.")
    if wanted:
        print(f"Hint: try a shorter suffix, e.g. --file '/{wanted.split('/')[-1]}'")
    sys.exit(3)
PY
  exit 0
fi

echo "Searching $base for: $file_path"

# Walk every library section and match the item whose source file path
# contains the requested path (or vice versa). Prints:
#   part_key  source_file  title
if match="$(python3 - "$base" "$token" "$file_path" <<'PY'
import sys
import urllib.request
import xml.etree.ElementTree as ET
from urllib.error import HTTPError, URLError

base, token, wanted = sys.argv[1], sys.argv[2], sys.argv[3].strip().strip("/")

def get(url):
    req = urllib.request.Request(url, headers={"X-Plex-Token": token})
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            return ET.parse(resp).getroot()
    except HTTPError as error:
        if error.code == 401:
            sys.exit("Plex authentication failed (HTTP 401). Check that --token is a fresh X-Plex-Token from the account that can access this server.")
        if error.code == 403:
            sys.exit("Plex access was denied (HTTP 403). Check this account's library permissions.")
        sys.exit(f"Plex request failed (HTTP {error.code}: {error.reason}).")
    except URLError as error:
        sys.exit(f"Plex connection failed: {error.reason}")

def all_videos(sid):
    vids, offset, page = [], 0, 500
    while True:
        root = get(f"{base}/library/sections/{sid}/all?limit={page}&offset={offset}")
        chunk = list(root.iter("Video"))
        vids.extend(chunk)
        if len(chunk) < page:
            break
        offset += page
    return vids

def score(part_file, title):
    f = (part_file or "").strip().strip("/")
    if f and wanted:
        if f == wanted:
            return 100000 + len(f)
        if f.endswith("/" + wanted):
            return 100000 + len(f)
        if wanted.endswith("/" + f):
            return 50000 + len(f)
    w, t = wanted.strip().lower(), (title or "").strip().lower()
    if t == w:
        return 90000 + len(t)
    if w in t:
        return 80000 + len(t)
    return -1

best = None  # (score, line)
sections = get(base + "/library/sections")
for section in sections.findall("Directory"):
    sid = section.get("key")
    for video in all_videos(sid):
        for media in video.findall("./Media"):
            for part in media.findall("./Part"):
                part_key = part.get("key")
                if not part_key:
                    continue
                s = score(part.get("file"), video.get("title"))
                if s > 0 and (best is None or s > best[0]):
                    best = (s, "\t".join([
                        part_key,
                        part.get("file") or "",
                        video.get("title") or "video",
                    ]))

if best is None:
    sys.exit(3)
print(best[1])
PY
)"; then
  :
else
  match_status=$?
  if [[ "$match_status" -ne 3 ]]; then
    exit "$match_status"
  fi
  echo "No item in your Plex libraries matched '$file_path'." >&2
  echo "Hint: browse with --list, e.g." >&2
  echo "  ./download-plex.sh --server $server --token \$TOKEN --list" >&2
  exit 1
fi

IFS=$'\t' read -r part_key source_file title <<< "$match"

filename="${source_file##*/}"
filename="${filename%/}"
[[ -n "$filename" ]] || filename="${title//\//_}"

mkdir -p "$output_dir"
destination="$output_dir/$filename"

if [[ "$part_key" == *\?* ]]; then
  download_url="$base$part_key&download=1"
else
  download_url="$base$part_key?download=1"
fi

echo "Matched: $title"
echo "  source: $source_file"
echo "  mode: original file (no re-encode)"
echo "Saving to: $destination"

# Download into a stable ".part" file so that re-running the same command
# resumes from where a previous (interrupted) attempt left off, via curl's
# --continue-at (-C -), instead of re-downloading from scratch.
partial_destination="${destination}.part"

file_size() {
  # Portable file size in bytes (BSD/macOS `stat` or GNU/Linux `stat`).
  local f="$1" sz
  if sz=$(stat -f%z "$f" 2>/dev/null); then printf '%s\n' "$sz"; return; fi
  if sz=$(stat -c%s "$f" 2>/dev/null); then printf '%s\n' "$sz"; return; fi
  wc -c < "$f" 2>/dev/null | tr -d '[:space:]'
}

if [[ -f "$partial_destination" ]] && (( $(file_size "$partial_destination") > 0 )); then
  echo "Resuming: already have $(file_size "$partial_destination") bytes of '$partial_destination'."
fi

download_status=0
curl --fail --location --progress-bar -C - \
  -H "X-Plex-Token: $token" \
  "$download_url" \
  --output "$partial_destination" || download_status=$?

# Server didn't honor the Range request (curl exit 33): resume isn't
# possible, fall back to a plain full re-download.
if (( download_status == 33 )); then
  echo "Server doesn't support resuming (HTTP Range); restarting from scratch." >&2
  rm -f "$partial_destination"
  download_status=0
  curl --fail --location --progress-bar \
    -H "X-Plex-Token: $token" \
    "$download_url" \
    --output "$partial_destination" || download_status=$?
fi

if (( download_status != 0 )); then
  case "$download_status" in
    22) # HTTP 4xx/5xx (curl --fail), e.g. 401/403/404
         # (also covers 416 "range not satisfiable" if the server-side file
         # changed size since the previous attempt - deleting the partial
         # means the next run re-downloads cleanly from scratch)
      rm -f "$partial_destination"
      echo "Download failed (curl exit 22, HTTP error)." >&2
      echo "If curl reported HTTP 403, the server owner must enable downloads for your account." >&2
      exit 1
      ;;
    23) # Local write error (most often the destination disk ran out of space,
         # or a transient I/O error) - the bytes already written are still good
         # and resumable, so keep the partial file rather than discarding it.
      echo "Download failed: could not write to $partial_destination (curl exit 23)." >&2
      echo "This is usually caused by running out of disk space (check with df -h)." >&2
      echo "Free up some space, then re-run the same command to resume from where it stopped." >&2
      saved=$(file_size "$partial_destination")
      echo "Saved $saved bytes so far to: $partial_destination" >&2
      exit 1
      ;;
    *)  # Network drop, timeout, connection reset, partial transfer, etc.
        # Keep the partial file so the user can simply re-run this command
        # to resume from where it stopped.
      echo "Download interrupted (curl exit $download_status)." >&2
      echo "Saved $(file_size "$partial_destination") bytes so far to: $partial_destination" >&2
      echo "Re-run the same command to resume from where it stopped." >&2
      exit 1
      ;;
  esac
fi

mv -f "$partial_destination" "$destination"
echo "Done: $destination"

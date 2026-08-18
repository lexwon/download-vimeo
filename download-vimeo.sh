#!/usr/bin/env bash
# Download a Vimeo video you own or are authorized to save.
#
# Usage:
#   ./download-vimeo.sh 'https://vimeo.com/123456789'
#   ./download-vimeo.sh --cookies-from-browser chrome 'https://vimeo.com/123456789'

set -euo pipefail

usage() {
  cat <<'EOF'
Usage: download-vimeo.sh [options] VIMEO_URL

Downloads the best available version to the current directory.

Options:
  -o, --output DIRECTORY             Directory to save into (default: current directory)
  -F, --list-formats                 Show available format IDs, then exit
  -f, --format SELECTOR              Download a format ID or selection expression
      --cookies FILE                 Netscape-format cookies.txt for an authorized account
      --cookies-from-browser BROWSER Import cookies from chrome, firefox, safari, edge, etc.
  -h, --help                         Show this help

Examples:
  ./download-vimeo.sh https://vimeo.com/123456789
  ./download-vimeo.sh -o ~/Movies https://vimeo.com/123456789
  ./download-vimeo.sh -F https://vimeo.com/123456789
  ./download-vimeo.sh -f 'hls-1080p' https://vimeo.com/123456789
  ./download-vimeo.sh --cookies-from-browser chrome https://vimeo.com/123456789

The script refreshes its Vimeo-compatible yt-dlp build before each download.
Only download material you own or are authorized to download. This script does
not bypass Vimeo access controls, DRM, passwords, or purchase requirements.
EOF
}

output_dir="$(pwd)"
cookies_file=""
cookies_browser=""
format_selector=""
list_formats=false
url=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    -o|--output)
      [[ $# -ge 2 ]] || { echo "Missing directory after $1" >&2; exit 2; }
      output_dir="$2"
      shift 2
      ;;
    -F|--list-formats)
      list_formats=true
      shift
      ;;
    -f|--format)
      [[ $# -ge 2 ]] || { echo "Missing selector after $1" >&2; exit 2; }
      format_selector="$2"
      shift 2
      ;;
    --cookies)
      [[ $# -ge 2 ]] || { echo "Missing file after --cookies" >&2; exit 2; }
      cookies_file="$2"
      shift 2
      ;;
    --cookies-from-browser)
      [[ $# -ge 2 ]] || { echo "Missing browser after --cookies-from-browser" >&2; exit 2; }
      cookies_browser="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    -*)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
    *)
      [[ -z "$url" ]] || { echo "Provide one Vimeo URL at a time." >&2; exit 2; }
      url="$1"
      shift
      ;;
  esac
done

[[ -n "$url" ]] || { usage >&2; exit 2; }
[[ "$url" =~ ^https?://([^/]+\.)?vimeo\.com/ ]] || {
  echo "That does not look like a Vimeo URL: $url" >&2
  exit 2
}

mkdir -p "$output_dir"

# Vimeo changes its player/API clients often. The stable yt-dlp build is
# currently missing Vimeo's replacement macOS client, so use the official
# yt-dlp nightly build and refresh it each time. This intentionally leaves any
# separately installed `yt-dlp` command untouched.
install_dir="$HOME/.local/bin"
ytdlp="$install_dir/vimeo-yt-dlp"
temporary_ytdlp="$install_dir/.vimeo-yt-dlp.$$"

echo "Refreshing the Vimeo-compatible downloader..."
mkdir -p "$install_dir"
trap 'rm -f "$temporary_ytdlp"' EXIT
curl --fail --location --progress-bar \
  https://github.com/yt-dlp/yt-dlp-nightly-builds/releases/latest/download/yt-dlp_macos \
  --output "$temporary_ytdlp"
chmod 755 "$temporary_ytdlp"
mv -f "$temporary_ytdlp" "$ytdlp"
trap - EXIT

args=(
  --no-playlist
  --paths "$output_dir"
  --output '%(title)s [%(id)s] [%(format_id)s].%(ext)s'
)

[[ -n "$cookies_file" ]] && args+=(--cookies "$cookies_file")
[[ -n "$cookies_browser" ]] && args+=(--cookies-from-browser "$cookies_browser")
[[ -n "$format_selector" ]] && args+=(--format "$format_selector")

if [[ "$list_formats" == true ]]; then
  "$ytdlp" "${args[@]}" --list-formats "$url"
  exit 0
fi

echo "Saving to: $output_dir"
"$ytdlp" "${args[@]}" "$url"

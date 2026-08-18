# Video downloader (Vimeo & Plex)

- `download-vimeo.sh` — download a Vimeo video you own or are authorized to save.
- `download-plex.sh` — download the original source file from a Plex server you
  have access to.
- `plex-public.sh` — for remote/shared servers: look up a direct public URL
  and an X-Plex-Token via plex.tv.

## Vimeo downloader

`download-vimeo.sh` downloads a Vimeo video you own or are authorized to save.
It is designed to run directly from macOS Terminal and automatically refreshes
the official `yt-dlp` nightly macOS executable before each download. This is
intentional: Vimeo recently changed its API and the current stable downloader
can fail with a macOS OAuth 401 error.

```bash
chmod +x download-vimeo.sh
./download-vimeo.sh 'https://vimeo.com/123456789'
```

The file is saved in the directory where you run the script. To select another
location:

```bash
./download-vimeo.sh -o ~/Movies 'https://vimeo.com/123456789'
```

For a video your signed-in Vimeo account may download, supply browser cookies:

```bash
./download-vimeo.sh --cookies-from-browser chrome 'https://vimeo.com/123456789'
```

You may use `firefox`, `safari`, or another browser supported by yt-dlp instead
of `chrome`. The script cannot bypass DRM, passwords, purchases, or Vimeo access
controls.

### Choosing a format

First list the format IDs Vimeo exposes for the video:

```bash
./download-vimeo.sh -F --cookies-from-browser chrome 'https://vimeo.com/123456789'
```

Then pass one of the displayed IDs with `-f`. For example:

```bash
./download-vimeo.sh -o ~/Downloads --cookies-from-browser chrome -f 'hls-1080p' 'https://vimeo.com/123456789'
```

Omit `-f` to let yt-dlp choose its normal best-quality option. If you select a
video-only format and an audio-only format together (for example,
`-f 'video-ID+audio-ID'`), installing FFmpeg is required to combine them into a
single playable file:

```bash
brew install ffmpeg
```

---

## Plex downloader

`download-plex.sh` downloads the **original source file** from a Plex server
(no re-encoding). It finds the matching media part in your libraries and asks
Plex to download that exact source file.

```bash
chmod +x download-plex.sh
./download-plex.sh \
  --server 192.168.1.10:32400 \
  --token YOUR_X_PLEX_TOKEN \
  --file '/Movies/Example/Example.mkv'
```

Parameters:

| Parameter        | Meaning                                                                                         |
| ---------------- | ----------------------------------------------------------------------------------------------- |
| `--server`       | Plex Media Server address, e.g. `192.168.1.10:32400` (a full `http://`/`https://` prefix works) |
| `--token`        | Your `X-Plex-Token`                                                                              |
| `--file`         | Path of the file inside the Plex library; a matching suffix is enough, e.g. `'/Example/Example.mkv'` |
| `--list`         | List items instead of downloading (combine with `--file` to filter)                              |
| `-o`, `--output` | Directory to save into (default: current directory)                                              |

## Getting your X-Plex-Token

- In Plex Web, open a library item from the server you want to use. In Browser
  DevTools → Network, select a request to that server URL (for example, its
  `plex.direct` address) and copy only the `X-Plex-Token` request-header value.
- A `401` response means the token is invalid, expired, or belongs to an
  account that cannot access that server. Get a fresh token while signed into
  the account that has the shared-library access.

## Browsing the library first

```bash
# list everything in all video libraries
./download-plex.sh --server 192.168.1.10:32400 --token abc123 --list

# filter to one item
./download-plex.sh --server 192.168.1.10:32400 --token abc123 --list --file '/Example'
```

Each entry shows the item key, title, source file path, resolution, and
codecs — use the path with `--file` to download it. The Plex server owner must
also enable **Allow Downloads** for your account; streaming permission alone is
not enough. Plex's Downloads feature normally also requires an active
[Plex Pass](https://support.plex.tv/articles/downloads-overview/) on the
downloading account.

## Notes

- Requires `python3` and `curl` (python3 needs the Xcode Command Line Tools:
  `xcode-select --install`).
- Quick token sanity check (use the same full URL passed to `--server`):

  ```bash
  server_url='https://HOST:PORT'
  read -rs PLEX_TOKEN; echo
  curl --silent --show-error --output /dev/null --write-out 'HTTP %{http_code}\n' \
    -H "X-Plex-Token: $PLEX_TOKEN" "$server_url/library/sections"
  unset PLEX_TOKEN
  ```

  This should print `HTTP 200`.
- If the file is easier to reach from a shared drive (SMB/NFS) or via SSH,
  copying it directly is equivalent and skips the API entirely.
- Only download content you own or are licensed to save.

## Remote / shared servers (direct remote access required)

`download-plex.sh` needs a direct URL it can reach. Plex's Relay connection is
not suitable for downloads; the server owner must enable Remote Access or
provide another direct route. [Plex's Relay documentation](https://support.plex.tv/articles/216766168-accessing-a-server-through-relay/)
confirms that Downloads cannot be performed over Relay.

1. Get your **PLEXtv (account) token** from a request made while signed into
   the account that has access to the server.
2. Optionally discover a direct public address and token:

   ```bash
   ./plex-public.sh --plextv-token YOUR_PLEXTV_TOKEN
   ```

   It prints any direct `https://host:port` address Plex reports and, if the
   server issues one, an `X-Plex-Token` plus a ready-to-paste list command.
3. Run the list command first. A successful `--list` confirms the URL and
   token; then run `download-plex.sh` without `--list` to save a file.

Things that can block this, in order of likelihood:

- **Token is rejected (`401`)** → get a fresh `X-Plex-Token` from the Plex
  account with library access, then run the sanity check above.
- **No direct route** → the owner must enable Remote Access or port-forward
  TCP 32400. A Relay-only connection cannot download media files.
- **Downloads are forbidden (`403`)** → the owner must enable **Allow
  Downloads** for your account, and your account normally needs Plex Pass.
- **The library is not shared with your account** → the owner must grant your
  Plex account access to the relevant library.

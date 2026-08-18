#!/usr/bin/env python3
"""CLI regression test for downloading a Plex media part."""

from __future__ import annotations

import http.server
import subprocess
import tempfile
import threading
import unittest
from pathlib import Path
from urllib.parse import parse_qs, urlparse


REPO = Path(__file__).resolve().parents[1]
VIDEO_BYTES = b"fixture-original-video\n"
PART_KEY = "/library/parts/7/123/file.mkv"


class FakePlex(http.server.BaseHTTPRequestHandler):
    def do_GET(self):  # noqa: N802 - HTTP handler API
        request = urlparse(self.path)
        if request.path == "/library/sections":
            self.xml('<MediaContainer><Directory key="1" title="Movies"/></MediaContainer>')
        elif request.path == "/library/sections/1/all":
            self.xml(
                '<MediaContainer><Video key="/library/metadata/42" title="Brand New Day">'
                '<Media><Part id="7" file="/media/Brand New Day.mkv" '
                f'key="{PART_KEY}"/></Media></Video></MediaContainer>'
            )
        elif request.path == PART_KEY and parse_qs(request.query).get("download") == ["1"]:
            self.send_response(200)
            self.send_header("Content-Type", "video/x-matroska")
            self.send_header("Content-Length", str(len(VIDEO_BYTES)))
            self.end_headers()
            self.wfile.write(VIDEO_BYTES)
        else:
            self.send_error(404)

    def xml(self, body):
        encoded = body.encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/xml")
        self.send_header("Content-Length", str(len(encoded)))
        self.end_headers()
        self.wfile.write(encoded)

    def log_message(self, *_):
        pass


class UnauthorizedPlex(FakePlex):
    def do_GET(self):  # noqa: N802 - HTTP handler API
        if urlparse(self.path).path == "/library/sections":
            self.send_error(401)
            return
        super().do_GET()


class DownloadPlexCliTest(unittest.TestCase):
    def run_cli(self, handler, output):
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        return subprocess.run(
            [
                str(REPO / "download-plex.sh"),
                "--server", f"127.0.0.1:{server.server_port}",
                "--token", "test-token",
                "--file", "Brand New Day",
                "--output", output,
            ],
            text=True,
            capture_output=True,
        )

    def test_downloads_the_matched_part_with_its_original_filename(self):
        with tempfile.TemporaryDirectory() as output:
            result = self.run_cli(FakePlex, output)

            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(
                (Path(output) / "Brand New Day.mkv").read_bytes(), VIDEO_BYTES
            )

    def test_reports_an_actionable_error_when_plex_rejects_the_token(self):
        with tempfile.TemporaryDirectory() as output:
            result = self.run_cli(UnauthorizedPlex, output)

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Plex authentication failed (HTTP 401)", result.stderr)
        self.assertNotIn("Traceback", result.stderr)


if __name__ == "__main__":
    unittest.main(verbosity=2)

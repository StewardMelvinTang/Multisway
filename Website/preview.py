#!/usr/bin/env python3
"""Serves this folder for a local preview, with byte ranges.

`python3 -m http.server` ignores Range requests. Without them a browser can play the trailer but
cannot jump to another point in it, so the scrubber would do nothing. A real web host answers
Range requests; this stands in for one on your own Mac. It uses only the standard library.

    python3 Website/preview.py          # http://localhost:8765
    python3 Website/preview.py 9000     # another port
"""

import os
import re
import sys
from functools import partial
from http import HTTPStatus
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer


class Handler(SimpleHTTPRequestHandler):
    span = None  # (first byte, last byte) of the range being sent, if any

    def send_head(self):
        self.span = None
        asked = re.fullmatch(r"bytes=(\d*)-(\d*)", self.headers.get("Range", "").strip())
        path = self.translate_path(self.path)
        if not asked or not any(asked.groups()) or not os.path.isfile(path):
            return super().send_head()

        size = os.path.getsize(path)
        first, last = asked.groups()
        if first:
            start, end = int(first), min(int(last) if last else size - 1, size - 1)
        else:  # "bytes=-500" is the last 500 bytes
            start, end = max(0, size - int(last)), size - 1
        if start > end or start >= size:
            self.send_response(HTTPStatus.REQUESTED_RANGE_NOT_SATISFIABLE)
            self.send_header("Content-Range", f"bytes */{size}")
            self.end_headers()
            return None

        file = open(path, "rb")
        file.seek(start)
        self.span = (start, end)
        self.send_response(HTTPStatus.PARTIAL_CONTENT)
        self.send_header("Content-Type", self.guess_type(path))
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        self.send_header("Content-Length", str(end - start + 1))
        self.send_header("Last-Modified", self.date_time_string(os.path.getmtime(path)))
        self.end_headers()
        return file

    def do_GET(self):
        # Stands in for /api/stars in worker.js, which asks GitHub on Cloudflare. The count is
        # made up: STARS=1280 python3 Website/preview.py shows the buttons with a number (the page
        # hides counts under 10); the default shows them without one, as on the site today.
        if self.path == "/api/stars":
            body = ('{"stars": %d}' % int(os.environ.get("STARS", "1"))).encode()
            self.send_response(HTTPStatus.OK)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        super().do_GET()

    def do_POST(self):
        # Stands in for functions/api/waitlist.js, which only runs on Cloudflare. Nothing is saved
        # or sent: every address is answered as if it had joined.
        if self.path != "/api/waitlist":
            self.send_error(HTTPStatus.NOT_FOUND)
            return
        self.rfile.read(int(self.headers.get("Content-Length") or 0))
        body = '{"ok": true, "message": "You’re on the list. (Local preview: nothing was saved or sent.)"}'.encode()
        self.send_response(HTTPStatus.OK)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def end_headers(self):
        # Always ask again, so a reload shows the file as it is now.
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()

    def copyfile(self, source, outputfile):
        try:
            if not self.span:
                super().copyfile(source, outputfile)
                return
            left = self.span[1] - self.span[0] + 1
            while left > 0:
                chunk = source.read(min(64 * 1024, left))
                if not chunk:
                    break
                outputfile.write(chunk)
                left -= len(chunk)
        except (BrokenPipeError, ConnectionResetError):
            pass  # The browser stopped reading, as it does when a video seeks.


class Server(ThreadingHTTPServer):
    # A page asks for many files at once and each is a new connection. The default queue of 5
    # waiting connections can overflow, and the ones turned away show up as failed requests.
    request_queue_size = 128


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
    root = os.path.dirname(os.path.abspath(__file__))
    server = Server(("127.0.0.1", port), partial(Handler, directory=root))
    print(f"Serving {root} at http://localhost:{port}")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass

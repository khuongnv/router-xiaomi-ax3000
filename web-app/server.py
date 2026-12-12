"""Local Web App for testing Xiaomi AX3000 (RA80) router features before porting them to the mobile app.

Usage:
    python server.py                    # http://127.0.0.1:8088
    python server.py --port 9000
    python server.py --bind 0.0.0.0     # expose to LAN (not recommended)

Configuration: see .env.example (ROUTER_HOST, ROUTER_USER, ROUTER_PASSWORD).
"""
from __future__ import annotations

import argparse
import json
import mimetypes
import os
import re
import sys
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from router_client import BASE_DIR, RouterClient, RouterError

STATIC_DIR = os.path.join(BASE_DIR, "static")
API_RE = re.compile(r"/api/([a-z_]+/[A-Za-z0-9_]+)")
MAX_BODY = 64 * 1024
mimetypes.add_type("application/manifest+json", ".webmanifest")

client: RouterClient | None = None


class Handler(BaseHTTPRequestHandler):
    server_version = "MiRouterWebApp/1.0"

    def _send(self, code: int, payload: str | bytes, ctype: str = "application/json") -> None:
        body = payload.encode("utf-8") if isinstance(payload, str) else payload
        self.send_response(code)
        header_ct = ctype if ctype.startswith(("image/", "application/octet-stream")) else f"{ctype}; charset=utf-8"
        self.send_header("Content-Type", header_ct)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "public, max-age=86400" if ctype.startswith("image/") else "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _static(self, rel: str) -> None:
        rel = rel.lstrip("/") or "index.html"
        path = os.path.normpath(os.path.join(STATIC_DIR, rel))
        if os.path.commonpath([path, STATIC_DIR]) != STATIC_DIR or not os.path.isfile(path):
            return self._send(404, '{"code":404,"msg":"not found"}')
        ctype = mimetypes.guess_type(path)[0] or "application/octet-stream"
        with open(path, "rb") as f:
            self._send(200, f.read(), ctype)

    def _route(self, body: bytes | None = None) -> None:
        url = urllib.parse.urlsplit(self.path)
        m = API_RE.fullmatch(url.path)
        if not m:
            if url.path.startswith("/api/"):
                return self._send(404, '{"code":404,"msg":"invalid endpoint"}')
            return self._static(url.path)
        try:
            self._send(*client.call_raw(m.group(1), url.query, body))  # type: ignore[union-attr]
        except Exception as e:  # network errors, login failure, ...
            self._send(502, json.dumps({"code": -1, "msg": str(e)}, ensure_ascii=False))

    def do_GET(self) -> None:  # noqa: N802
        self._route()

    def do_POST(self) -> None:  # noqa: N802
        n = int(self.headers.get("Content-Length") or 0)
        if n > MAX_BODY:
            return self._send(413, '{"code":413,"msg":"body too large"}')
        self._route(self.rfile.read(n) if n else b"")

    def log_message(self, fmt: str, *args) -> None:
        if os.environ.get("WEBAPP_VERBOSE"):
            sys.stderr.write("%s - %s\n" % (self.address_string(), fmt % args))


def main() -> None:
    global client
    ap = argparse.ArgumentParser(description="Mi Router AX3000 local web app")
    ap.add_argument("--bind", default=os.environ.get("WEBAPP_BIND", "127.0.0.1"))
    ap.add_argument("--port", type=int, default=int(os.environ.get("WEBAPP_PORT", "8088")))
    args = ap.parse_args()
    try:
        client = RouterClient.from_env()
    except RouterError as e:
        sys.exit(f"[!] {e}")
    print(f"Router : {client.host}")
    print(f"Open   : http://{args.bind}:{args.port}")
    ThreadingHTTPServer((args.bind, args.port), Handler).serve_forever()


if __name__ == "__main__":
    main()

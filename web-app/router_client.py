"""Thin client for the Xiaomi router LuCI API (tested on AX3000 / RA80).

Shared by ``server.py`` and the scripts in ``tools/``. Standard library only.

Configuration is read from environment variables, optionally loaded from
``web-app/.env`` (see ``.env.example``):

    ROUTER_HOST      Router base URL           (default: http://192.168.31.1)
    ROUTER_USER      Admin username            (default: admin)
    ROUTER_PASSWORD  Admin password            (required, never commit it)
"""
from __future__ import annotations

import hashlib
import json
import os
import random
import re
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
DEFAULT_HOST = "http://192.168.31.1"


def load_env(path: str | None = None) -> None:
    """Load KEY=VALUE pairs from a .env file without overriding real env vars."""
    path = path or os.path.join(BASE_DIR, ".env")
    if not os.path.exists(path):
        return
    with open(path, encoding="utf-8") as f:
        for raw in f:
            line = raw.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, val = line.split("=", 1)
            os.environ.setdefault(key.strip(), val.strip().strip('"').strip("'"))


class RouterError(RuntimeError):
    pass


class RouterClient:
    """Handles login (SHA1 / SHA256 nonce scheme), token caching and API calls."""

    def __init__(self, host: str, password: str, username: str = "admin", timeout: float = 15):
        self.host = host.rstrip("/")
        if not self.host.startswith(("http://", "https://")):
            self.host = "http://" + self.host
        self.password = password
        self.username = username
        self.timeout = timeout
        self.token: str | None = None
        self._lock = threading.Lock()

    @classmethod
    def from_env(cls) -> "RouterClient":
        load_env()
        pwd = os.environ.get("ROUTER_PASSWORD", "")
        if not pwd:
            raise RouterError(
                "Chưa cấu hình ROUTER_PASSWORD. Sao chép web-app/.env.example thành web-app/.env "
                "hoặc đặt biến môi trường ROUTER_PASSWORD."
            )
        return cls(os.environ.get("ROUTER_HOST", DEFAULT_HOST), pwd, os.environ.get("ROUTER_USER", "admin"))

    # ------------------------------------------------------------------ http
    def _open(self, url: str, data: bytes | None = None) -> str:
        with urllib.request.urlopen(url, data, timeout=self.timeout) as resp:
            return resp.read().decode("utf-8", errors="replace")

    # ----------------------------------------------------------------- login
    def login(self) -> str:
        page = self._open(self.host + "/cgi-bin/luci/web")
        m = re.search(r"key:\s*'([^']+)'", page)
        if not m:
            raise RouterError(f"Không tìm thấy trang đăng nhập Xiaomi tại {self.host}")
        key = m.group(1)
        dev = re.search(r"deviceId\s*=\s*'([^']*)'", page)
        mac = dev.group(1) if dev else ""

        hasher = hashlib.sha1
        try:
            init = json.loads(self._open(self.host + "/cgi-bin/luci/api/xqsystem/init_info"))
            if init.get("newEncryptMode"):
                hasher = hashlib.sha256
        except (urllib.error.URLError, ValueError):
            pass

        def h(s: str) -> str:
            return hasher(s.encode()).hexdigest()

        last: dict = {}
        # Official web UI puts the device MAC into the nonce; older code used an empty MAC.
        for mac_part in dict.fromkeys([mac, ""]):
            nonce = f"0_{mac_part}_{int(time.time())}_{random.randint(0, 9999)}"
            body = urllib.parse.urlencode({
                "username": self.username,
                "password": h(nonce + h(self.password + key)),
                "logtype": 2,
                "nonce": nonce,
            }).encode()
            last = json.loads(self._open(self.host + "/cgi-bin/luci/api/xqsystem/login", body))
            if last.get("code") == 0 and last.get("token"):
                self.token = last["token"]
                return self.token
        raise RouterError(f"Đăng nhập thất bại (sai mật khẩu?): code={last.get('code')}")

    def _ensure_token(self) -> str:
        with self._lock:
            if not self.token:
                self.login()
            return self.token  # type: ignore[return-value]

    def _invalidate(self, tok: str) -> None:
        with self._lock:
            if self.token == tok:
                self.token = None

    # ------------------------------------------------------------------ call
    def call_raw(self, endpoint: str, query: str = "", body: bytes | None = None, retry: bool = True) -> tuple[int, str]:
        """Call ``/api/<endpoint>`` and return (http_status, response_text)."""
        tok = self._ensure_token()
        url = f"{self.host}/cgi-bin/luci/;stok={tok}/api/{endpoint}" + (f"?{query}" if query else "")
        try:
            txt = self._open(url, body)
        except urllib.error.HTTPError as e:
            if e.code in (401, 403) and retry:
                self._invalidate(tok)
                return self.call_raw(endpoint, query, body, False)
            return e.code, json.dumps({"code": e.code, "msg": str(e)})
        if retry and '"code":401' in txt.replace(" ", ""):
            self._invalidate(tok)
            return self.call_raw(endpoint, query, body, False)
        return 200, txt

    def call(self, endpoint: str, params: dict | None = None, post: bool = False) -> dict:
        """Convenience wrapper returning decoded JSON."""
        q = urllib.parse.urlencode(params or {})
        status, txt = self.call_raw(endpoint, "" if post else q, q.encode() if post else None)
        try:
            return json.loads(txt)
        except ValueError:
            return {"code": status, "msg": "non-json", "raw": txt[:200]}

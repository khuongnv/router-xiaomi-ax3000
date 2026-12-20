"""Xiaomi Router AX3000 (RA80) LuCI API client (synchronized with web-app/router_client.py)."""
from __future__ import annotations

import hashlib
import http.client
import json
import random
import re
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from typing import Any


class RouterError(RuntimeError):
    """Raised when communicating with or authenticating against Xiaomi Router fails."""

    def __init__(
        self,
        message: str,
        *,
        code: int | None = None,
        endpoint: str | None = None,
        transient: bool = False,
    ) -> None:
        super().__init__(message)
        self.code = code
        self.endpoint = endpoint
        self.transient = transient


class RouterClient:
    """Thread-safe, serialized LuCI client supporting SHA1/SHA256 newEncryptMode, nonce, stok caching & retry."""

    def __init__(
        self,
        host: str,
        password: str,
        username: str = "admin",
        timeout: float = 15.0,
    ) -> None:
        normalized = host.strip().rstrip("/")
        if not normalized.startswith(("http://", "https://")):
            normalized = "http://" + normalized
        self.host = normalized
        self.password = password
        self.username = username
        self.timeout = timeout
        self.token: str | None = None
        # Single re-entrant I/O lock ensures concurrent threads never race on stok refresh or Xiaomi LuCI/UCI
        self._lock = threading.RLock()

    @property
    def configured(self) -> bool:
        return bool(self.password and not self.password.startswith("CHANGE_ME"))

    def _open(self, url: str, data: bytes | None = None, timeout: float | None = None) -> str:
        req = urllib.request.Request(url, data=data)
        if data is not None:
            req.add_header("Content-Type", "application/x-www-form-urlencoded")
        with urllib.request.urlopen(req, timeout=timeout or self.timeout) as resp:
            return resp.read().decode("utf-8", errors="replace")

    def login(self) -> str:
        if not self.password:
            raise RouterError("Chưa cấu hình ROUTER_PASSWORD trong backend/.env")
        try:
            page = self._open(self.host + "/cgi-bin/luci/web", timeout=min(8.0, self.timeout))
        except Exception as e:
            raise RouterError(f"Không kết nối được router tại {self.host}: {e}") from e

        m = re.search(r"key:\s*'([^']+)'", page)
        if not m:
            raise RouterError(f"Không tìm thấy trang đăng nhập Xiaomi tại {self.host}")
        key = m.group(1)
        dev = re.search(r"deviceId\s*=\s*'([^']*)'", page)
        mac = dev.group(1) if dev else ""

        hasher = hashlib.sha1
        try:
            init = json.loads(self._open(self.host + "/cgi-bin/luci/api/xqsystem/init_info", timeout=8.0))
            if init.get("newEncryptMode"):
                hasher = hashlib.sha256
        except (urllib.error.URLError, ValueError, OSError):
            pass

        def h(s: str) -> str:
            return hasher(s.encode("utf-8")).hexdigest()

        last: dict[str, Any] = {}
        for mac_part in dict.fromkeys([mac, ""]):
            nonce = f"0_{mac_part}_{int(time.time())}_{random.randint(0, 9999)}"
            body = urllib.parse.urlencode(
                {
                    "username": self.username,
                    "password": h(nonce + h(self.password + key)),
                    "logtype": 2,
                    "nonce": nonce,
                }
            ).encode("utf-8")
            try:
                raw = self._open(self.host + "/cgi-bin/luci/api/xqsystem/login", body, timeout=8.0)
                last = json.loads(raw)
            except Exception as e:
                raise RouterError(f"Lỗi gọi API đăng nhập router: {e}") from e
            if last.get("code") == 0 and last.get("token"):
                self.token = str(last["token"])
                return self.token

        raise RouterError(f"Đăng nhập router thất bại (sai mật khẩu?): code={last.get('code')}")

    def _ensure_token(self) -> str:
        with self._lock:
            if not self.token:
                self.login()
            return self.token  # type: ignore[return-value]

    def _invalidate(self, tok: str) -> None:
        with self._lock:
            if self.token == tok:
                self.token = None

    def call_raw(
        self,
        endpoint: str,
        query: str = "",
        body: bytes | None = None,
        retry: bool = True,
        retry_transient_get: bool = True,
    ) -> tuple[int, str]:
        with self._lock:
            tok = self._ensure_token()
            url = f"{self.host}/cgi-bin/luci/;stok={tok}/api/{endpoint}" + (f"?{query}" if query else "")
            try:
                txt = self._open(url, body)
            except urllib.error.HTTPError as e:
                if e.code in (401, 403) and retry:
                    self._invalidate(tok)
                    return self.call_raw(endpoint, query, body, False, retry_transient_get)
                if e.code in (500, 502, 503, 504) and body is None and retry_transient_get:
                    time.sleep(0.3)
                    return self.call_raw(endpoint, query, body, retry, False)
                return e.code, json.dumps({"code": e.code, "msg": str(e)})
            except (
                urllib.error.URLError,
                http.client.HTTPException,
                TimeoutError,
                ConnectionError,
                OSError,
            ) as e:
                if body is None and retry_transient_get:
                    time.sleep(0.3)
                    return self.call_raw(endpoint, query, body, retry, False)
                raise RouterError(
                    f"Lỗi kết nối router ({endpoint}): {e}",
                    endpoint=endpoint,
                    transient=True,
                ) from e
            except Exception as e:
                raise RouterError(
                    f"Lỗi kết nối router ({endpoint}): {e}",
                    endpoint=endpoint,
                    transient=True,
                ) from e

            if retry and '"code":401' in txt.replace(" ", ""):
                self._invalidate(tok)
                return self.call_raw(endpoint, query, body, False, retry_transient_get)
            return 200, txt

    def call(
        self,
        endpoint: str,
        params: dict[str, Any] | None = None,
        post: bool = False,
    ) -> dict[str, Any]:
        clean_params = {k: str(v) for k, v in (params or {}).items() if v is not None}
        encoded = urllib.parse.urlencode(clean_params)
        status, txt = self.call_raw(
            endpoint,
            "" if post else encoded,
            encoded.encode("utf-8") if post else None,
        )
        try:
            parsed = json.loads(txt)
            return parsed if isinstance(parsed, dict) else {"code": status, "data": parsed}
        except ValueError:
            return {"code": status if status != 200 else -2, "msg": "non-json", "raw": txt[:200]}

    def call_checked(
        self,
        endpoint: str,
        params: dict[str, Any] | None = None,
        post: bool = False,
    ) -> dict[str, Any]:
        """Call router endpoint and enforce a valid JSON dict with code == 0."""
        res = self.call(endpoint, params=params, post=post)
        if not isinstance(res, dict):
            raise RouterError(
                f"Phản hồi router không hợp lệ ({endpoint})",
                code=-2,
                endpoint=endpoint,
                transient=True,
            )
        code = res.get("code")
        if code != 0:
            msg = str(res.get("msg") or f"code={code}")
            transient = code in (-2, -1, 401, 403, 500, 502, 503, 504) or msg == "non-json"
            raise RouterError(
                f"Router trả lỗi tại {endpoint} (code={code}): {msg}",
                code=code if isinstance(code, int) else -1,
                endpoint=endpoint,
                transient=transient,
            )
        return res

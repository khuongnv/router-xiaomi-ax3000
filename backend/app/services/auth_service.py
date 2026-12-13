"""Username/Password authentication with PBKDF2-SHA256 + JWT Access/Refresh tokens."""
from __future__ import annotations

import base64
import hashlib
import hmac
import secrets
import threading
import time
from collections import defaultdict
from datetime import datetime, timedelta, timezone
from typing import Any

import jwt

from app.config import Settings
from app.db.repositories import UserRepository

PBKDF2_ITERATIONS = 260_000


class AuthError(Exception):
    def __init__(self, message: str, status_code: int = 401) -> None:
        super().__init__(message)
        self.message = message
        self.status_code = status_code


def hash_password(password: str) -> str:
    salt = secrets.token_bytes(16)
    dk = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, PBKDF2_ITERATIONS)
    return f"pbkdf2_sha256${PBKDF2_ITERATIONS}${base64.b64encode(salt).decode()}${base64.b64encode(dk).decode()}"


def verify_password(password: str, stored_hash: str) -> bool:
    try:
        scheme, iter_s, salt_b64, dk_b64 = stored_hash.split("$", 3)
        if scheme != "pbkdf2_sha256":
            return False
        iterations = int(iter_s)
        salt = base64.b64decode(salt_b64)
        expected = base64.b64decode(dk_b64)
        actual = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, iterations)
        return hmac.compare_digest(actual, expected)
    except Exception:
        return False


def hash_token(token: str) -> str:
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


class AuthService:
    """Manages user bootstrap, login rate limiting, JWT issuance, refresh rotation, and logout."""

    def __init__(self, users: UserRepository, settings: Settings) -> None:
        self.users = users
        self.settings = settings
        self.jwt_secret = settings.ensure_jwt_secret()
        self._rate_lock = threading.Lock()
        self._failed_attempts: dict[str, list[float]] = defaultdict(list)

    def ensure_default_admin(self) -> None:
        if self.users.count() == 0:
            self.users.create(
                username=self.settings.admin_username.strip() or "admin",
                password_hash=hash_password(self.settings.admin_password),
                role="admin",
            )

    def _check_rate_limit(self, key: str) -> None:
        now = time.monotonic()
        with self._rate_lock:
            recent = [t for t in self._failed_attempts[key] if now - t < 60.0]
            self._failed_attempts[key] = recent
            if len(recent) >= 8:
                raise AuthError("Quá nhiều lần đăng nhập thất bại. Vui lòng thử lại sau 1 phút.", status_code=429)

    def _record_failure(self, key: str) -> None:
        with self._rate_lock:
            self._failed_attempts[key].append(time.monotonic())

    def _clear_failures(self, key: str) -> None:
        with self._rate_lock:
            self._failed_attempts.pop(key, None)

    def _issue_pair(self, user: dict[str, Any], client_info: str = "") -> dict[str, Any]:
        now = datetime.now(timezone.utc)
        access_exp = now + timedelta(minutes=self.settings.jwt_access_expire_minutes)
        refresh_exp = now + timedelta(days=self.settings.jwt_refresh_expire_days)

        access_payload = {
            "sub": str(user["id"]),
            "username": user["username"],
            "role": user["role"],
            "type": "access",
            "iat": int(now.timestamp()),
            "exp": int(access_exp.timestamp()),
        }
        access_token = jwt.encode(access_payload, self.jwt_secret, algorithm=self.settings.jwt_algorithm)

        refresh_raw = f"rt_{secrets.token_urlsafe(48)}"
        self.users.store_refresh_token(
            user_id=int(user["id"]),
            token_hash=hash_token(refresh_raw),
            expires_at=refresh_exp.isoformat(),
            client_info=client_info,
        )

        return {
            "access_token": access_token,
            "refresh_token": refresh_raw,
            "token_type": "bearer",
            "expires_in": self.settings.jwt_access_expire_minutes * 60,
            "user": {
                "id": user["id"],
                "username": user["username"],
                "role": user["role"],
            },
        }

    def login(self, username: str, password: str, client_key: str = "global", client_info: str = "") -> dict[str, Any]:
        self._check_rate_limit(client_key)
        user = self.users.get_by_username(username.strip())
        if not user or not verify_password(password, user["password_hash"]):
            self._record_failure(client_key)
            raise AuthError("Sai tên đăng nhập hoặc mật khẩu.", status_code=401)
        self._clear_failures(client_key)
        return self._issue_pair(user, client_info=client_info)

    def verify_access_token(self, token: str) -> dict[str, Any]:
        try:
            payload = jwt.decode(token, self.jwt_secret, algorithms=[self.settings.jwt_algorithm])
        except jwt.ExpiredSignatureError as e:
            raise AuthError("Phiên đăng nhập đã hết hạn.", status_code=401) from e
        except jwt.InvalidTokenError as e:
            raise AuthError("Token không hợp lệ.", status_code=401) from e

        if payload.get("type") != "access":
            raise AuthError("Loại token không hợp lệ.", status_code=401)

        user_id = int(payload["sub"])
        user = self.users.get_by_id(user_id)
        if not user:
            raise AuthError("Tài khoản không tồn tại.", status_code=401)
        return {"id": user["id"], "username": user["username"], "role": user["role"]}

    def refresh(self, refresh_token: str, client_info: str = "") -> dict[str, Any]:
        token_h = hash_token(refresh_token.strip())
        stored = self.users.get_valid_refresh_token(token_h)
        if not stored:
            raise AuthError("Refresh token không hợp lệ hoặc đã hết hạn.", status_code=401)
        user = self.users.get_by_id(int(stored["user_id"]))
        if not user:
            raise AuthError("Tài khoản không tồn tại.", status_code=401)
        # Rotate refresh token
        self.users.revoke_refresh_token(token_h)
        return self._issue_pair(user, client_info=client_info)

    def logout(self, refresh_token: str | None) -> None:
        if refresh_token:
            self.users.revoke_refresh_token(hash_token(refresh_token.strip()))

    def change_password(self, user_id: int, current_password: str, new_password: str) -> None:
        if len(new_password) < 6:
            raise AuthError("Mật khẩu mới phải có ít nhất 6 ký tự.", status_code=400)
        user = self.users.get_by_id(user_id)
        if not user or not verify_password(current_password, user["password_hash"]):
            raise AuthError("Mật khẩu hiện tại không đúng.", status_code=400)
        self.users.update_password(user_id, hash_password(new_password))
        self.users.revoke_all_for_user(user_id)

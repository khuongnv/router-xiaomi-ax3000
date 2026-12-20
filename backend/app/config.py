"""Application configuration loaded from backend/.env and environment variables."""
from __future__ import annotations

import os
import secrets
from functools import lru_cache
from pathlib import Path

from pydantic_settings import BaseSettings, SettingsConfigDict

BACKEND_ROOT = Path(__file__).resolve().parent.parent


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=str(BACKEND_ROOT / ".env"),
        env_file_encoding="utf-8",
        extra="ignore",
    )

    # Router Xiaomi AX3000 (LAN)
    router_host: str = "http://192.168.31.1"
    router_user: str = "admin"
    router_password: str = ""
    router_timeout_seconds: float = 15.0

    # Server & storage
    app_host: str = "0.0.0.0"
    app_port: int = 8088
    db_path: str = "data/router.db"
    frontend_dist: str = "../frontend/dist"

    # Auth & JWT
    jwt_secret_key: str = ""
    jwt_algorithm: str = "HS256"
    jwt_access_expire_minutes: int = 30
    jwt_refresh_expire_days: int = 30
    admin_username: str = "admin"
    admin_password: str = "admin123"

    # Background Poller, Pairing & Sync Hardening
    poll_interval_seconds: int = 15
    event_retention_days: int = 60
    pairing_duration_seconds: int = 300
    enable_poller: bool = True
    sync_min_interval_seconds: float = 3.0
    write_sync_grace_seconds: float = 5.0
    write_pacing_seconds: float = 0.25
    auto_reconcile_enabled: bool = True
    auto_reconcile_min_streak: int = 2
    auto_reconcile_cooldown_seconds: int = 60
    auto_reconcile_max_ratio: float = 0.5

    # CORS origins (comma separated)
    cors_origins: str = "http://localhost:5173,http://127.0.0.1:5173"

    @property
    def resolved_db_path(self) -> Path:
        p = Path(self.db_path)
        return p if p.is_absolute() else (BACKEND_ROOT / p).resolve()

    @property
    def resolved_frontend_dist(self) -> Path:
        p = Path(self.frontend_dist)
        return p if p.is_absolute() else (BACKEND_ROOT / p).resolve()

    @property
    def cors_origin_list(self) -> list[str]:
        return [o.strip() for o in self.cors_origins.split(",") if o.strip()]

    def ensure_jwt_secret(self) -> str:
        """Return configured secret or persist a generated one in data/.jwt_secret."""
        if self.jwt_secret_key and not self.jwt_secret_key.startswith("CHANGE_ME"):
            return self.jwt_secret_key
        secret_file = self.resolved_db_path.parent / ".jwt_secret"
        secret_file.parent.mkdir(parents=True, exist_ok=True)
        if secret_file.exists():
            stored = secret_file.read_text(encoding="utf-8").strip()
            if stored:
                return stored
        generated = secrets.token_urlsafe(48)
        secret_file.write_text(generated, encoding="utf-8")
        try:
            os.chmod(secret_file, 0o600)
        except OSError:
            pass
        return generated


@lru_cache(maxsize=1)
def get_settings() -> Settings:
    return Settings()

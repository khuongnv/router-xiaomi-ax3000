"""Thread-safe SQLite database manager with WAL mode and idempotent migrations."""
from __future__ import annotations

import sqlite3
import threading
from contextlib import contextmanager
from pathlib import Path
from typing import Iterator

SCHEMA_SQL = """
CREATE TABLE IF NOT EXISTS users (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    username TEXT NOT NULL UNIQUE,
    password_hash TEXT NOT NULL,
    role TEXT NOT NULL DEFAULT 'admin',
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS refresh_tokens (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL,
    token_hash TEXT NOT NULL UNIQUE,
    client_info TEXT NOT NULL DEFAULT '',
    expires_at TEXT NOT NULL,
    revoked_at TEXT,
    created_at TEXT NOT NULL,
    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_refresh_tokens_user ON refresh_tokens(user_id);
CREATE INDEX IF NOT EXISTS idx_refresh_tokens_expires ON refresh_tokens(expires_at);

CREATE TABLE IF NOT EXISTS devices (
    mac TEXT PRIMARY KEY,
    custom_name TEXT NOT NULL DEFAULT '',
    router_name TEXT NOT NULL DEFAULT '',
    origin_name TEXT NOT NULL DEFAULT '',
    last_ip TEXT NOT NULL DEFAULT '',
    wifi_band TEXT,
    last_signal INTEGER,
    is_online INTEGER NOT NULL DEFAULT 0,
    is_lan INTEGER NOT NULL DEFAULT 0,
    is_randomized_mac INTEGER NOT NULL DEFAULT 0,
    session_seconds INTEGER NOT NULL DEFAULT 0,
    first_seen_at TEXT NOT NULL,
    last_seen_at TEXT,
    last_offline_at TEXT,
    total_online_seconds INTEGER NOT NULL DEFAULT 0,
    is_hidden INTEGER NOT NULL DEFAULT 0,
    management_status TEXT NOT NULL DEFAULT 'pending',
    managed_at TEXT,
    desired_allowed INTEGER NOT NULL DEFAULT 0,
    access_expires_at TEXT,
    router_whitelisted INTEGER NOT NULL DEFAULT 0,
    router_blocked INTEGER NOT NULL DEFAULT 0,
    router_wan_blocked INTEGER NOT NULL DEFAULT 0,
    sync_status TEXT NOT NULL DEFAULT 'synced',
    sync_error TEXT NOT NULL DEFAULT '',
    last_policy_updated_at TEXT,
    drift_streak INTEGER NOT NULL DEFAULT 0,
    notes TEXT NOT NULL DEFAULT '',
    updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_devices_online ON devices(is_online);
CREATE INDEX IF NOT EXISTS idx_devices_last_seen ON devices(last_seen_at);

CREATE TABLE IF NOT EXISTS device_events (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    mac TEXT NOT NULL,
    event_type TEXT NOT NULL,
    detail_json TEXT NOT NULL DEFAULT '{}',
    actor TEXT NOT NULL DEFAULT 'poller',
    created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_device_events_mac_time ON device_events(mac, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_device_events_time ON device_events(created_at DESC);

CREATE TABLE IF NOT EXISTS operation_logs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    action TEXT NOT NULL,
    target_mac TEXT NOT NULL DEFAULT '',
    target_name TEXT NOT NULL DEFAULT '',
    actor TEXT NOT NULL DEFAULT 'admin',
    summary TEXT NOT NULL,
    detail_json TEXT NOT NULL DEFAULT '{}',
    status TEXT NOT NULL DEFAULT 'ok',
    created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_operation_logs_time ON operation_logs(created_at DESC, id DESC);
CREATE INDEX IF NOT EXISTS idx_operation_logs_mac ON operation_logs(target_mac, created_at DESC);

CREATE TABLE IF NOT EXISTS app_state (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL,
    updated_at TEXT NOT NULL
);
"""

DEVICE_MIGRATIONS: list[tuple[str, str]] = [
    ("management_status", "ALTER TABLE devices ADD COLUMN management_status TEXT NOT NULL DEFAULT 'pending'"),
    ("managed_at", "ALTER TABLE devices ADD COLUMN managed_at TEXT"),
    ("access_expires_at", "ALTER TABLE devices ADD COLUMN access_expires_at TEXT"),
    ("notes", "ALTER TABLE devices ADD COLUMN notes TEXT NOT NULL DEFAULT ''"),
    ("session_seconds", "ALTER TABLE devices ADD COLUMN session_seconds INTEGER NOT NULL DEFAULT 0"),
    ("desired_allowed", "ALTER TABLE devices ADD COLUMN desired_allowed INTEGER NOT NULL DEFAULT 0"),
    ("router_whitelisted", "ALTER TABLE devices ADD COLUMN router_whitelisted INTEGER NOT NULL DEFAULT 0"),
    ("router_blocked", "ALTER TABLE devices ADD COLUMN router_blocked INTEGER NOT NULL DEFAULT 0"),
    ("router_wan_blocked", "ALTER TABLE devices ADD COLUMN router_wan_blocked INTEGER NOT NULL DEFAULT 0"),
    ("sync_status", "ALTER TABLE devices ADD COLUMN sync_status TEXT NOT NULL DEFAULT 'synced'"),
    ("sync_error", "ALTER TABLE devices ADD COLUMN sync_error TEXT NOT NULL DEFAULT ''"),
    ("last_policy_updated_at", "ALTER TABLE devices ADD COLUMN last_policy_updated_at TEXT"),
    ("drift_streak", "ALTER TABLE devices ADD COLUMN drift_streak INTEGER NOT NULL DEFAULT 0"),
]


class Database:
    """Simple, rock-solid SQLite wrapper using WAL + write lock."""

    def __init__(self, db_path: Path | str) -> None:
        self.db_path = Path(db_path)
        self.db_path.parent.mkdir(parents=True, exist_ok=True)
        self._write_lock = threading.Lock()
        self.init_schema()

    def _connect(self) -> sqlite3.Connection:
        conn = sqlite3.connect(str(self.db_path), timeout=30.0, check_same_thread=False)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA journal_mode=WAL;")
        conn.execute("PRAGMA synchronous=NORMAL;")
        conn.execute("PRAGMA foreign_keys=ON;")
        return conn

    def init_schema(self) -> None:
        with self.write() as conn:
            conn.executescript(SCHEMA_SQL)
            existing_cols = {
                row["name"] for row in conn.execute("PRAGMA table_info(devices)").fetchall()
            }
            for col_name, ddl in DEVICE_MIGRATIONS:
                if col_name not in existing_cols:
                    conn.execute(ddl)
            conn.execute("CREATE INDEX IF NOT EXISTS idx_devices_mgmt ON devices(management_status)")
            conn.execute("CREATE INDEX IF NOT EXISTS idx_devices_expires ON devices(access_expires_at)")

    @contextmanager
    def read(self) -> Iterator[sqlite3.Connection]:
        conn = self._connect()
        try:
            yield conn
        finally:
            conn.close()

    @contextmanager
    def write(self) -> Iterator[sqlite3.Connection]:
        with self._write_lock:
            conn = self._connect()
            try:
                yield conn
                conn.commit()
            except Exception:
                conn.rollback()
                raise
            finally:
                conn.close()

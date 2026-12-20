"""Repository helpers for users, refresh tokens, devices, device events, operation logs, and app state."""
from __future__ import annotations

import json
from datetime import datetime, timedelta, timezone
from typing import Any

from app.db.database import Database

_UNSET = object()


def utc_now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()


class UserRepository:
    def __init__(self, db: Database) -> None:
        self.db = db

    def count(self) -> int:
        with self.db.read() as conn:
            row = conn.execute("SELECT COUNT(*) AS cnt FROM users").fetchone()
            return int(row["cnt"]) if row else 0

    def get_by_username(self, username: str) -> dict[str, Any] | None:
        with self.db.read() as conn:
            row = conn.execute("SELECT * FROM users WHERE username = ?", (username,)).fetchone()
            return dict(row) if row else None

    def get_by_id(self, user_id: int) -> dict[str, Any] | None:
        with self.db.read() as conn:
            row = conn.execute("SELECT * FROM users WHERE id = ?", (user_id,)).fetchone()
            return dict(row) if row else None

    def create(self, username: str, password_hash: str, role: str = "admin") -> dict[str, Any]:
        now = utc_now_iso()
        with self.db.write() as conn:
            cur = conn.execute(
                "INSERT INTO users (username, password_hash, role, created_at, updated_at) VALUES (?, ?, ?, ?, ?)",
                (username, password_hash, role, now, now),
            )
            user_id = cur.lastrowid
        return self.get_by_id(int(user_id))  # type: ignore[return-value]

    def update_password(self, user_id: int, password_hash: str) -> None:
        now = utc_now_iso()
        with self.db.write() as conn:
            conn.execute(
                "UPDATE users SET password_hash = ?, updated_at = ? WHERE id = ?",
                (password_hash, now, user_id),
            )

    def store_refresh_token(self, user_id: int, token_hash: str, expires_at: str, client_info: str = "") -> None:
        now = utc_now_iso()
        with self.db.write() as conn:
            conn.execute(
                """
                INSERT INTO refresh_tokens (user_id, token_hash, client_info, expires_at, created_at)
                VALUES (?, ?, ?, ?, ?)
                """,
                (user_id, token_hash, client_info[:180], expires_at, now),
            )

    def get_valid_refresh_token(self, token_hash: str) -> dict[str, Any] | None:
        now = utc_now_iso()
        with self.db.read() as conn:
            row = conn.execute(
                """
                SELECT * FROM refresh_tokens
                WHERE token_hash = ? AND revoked_at IS NULL AND expires_at > ?
                """,
                (token_hash, now),
            ).fetchone()
            return dict(row) if row else None

    def revoke_refresh_token(self, token_hash: str) -> None:
        now = utc_now_iso()
        with self.db.write() as conn:
            conn.execute(
                "UPDATE refresh_tokens SET revoked_at = ? WHERE token_hash = ? AND revoked_at IS NULL",
                (now, token_hash),
            )

    def revoke_all_for_user(self, user_id: int) -> None:
        now = utc_now_iso()
        with self.db.write() as conn:
            conn.execute(
                "UPDATE refresh_tokens SET revoked_at = ? WHERE user_id = ? AND revoked_at IS NULL",
                (now, user_id),
            )


class DeviceRepository:
    def __init__(self, db: Database) -> None:
        self.db = db

    # ---- App State (cached router diagnostics & migration flags) ----
    def get_state(self, key: str) -> str | None:
        with self.db.read() as conn:
            row = conn.execute("SELECT value FROM app_state WHERE key = ?", (key,)).fetchone()
            return str(row["value"]) if row else None

    def set_state(self, key: str, value: str) -> None:
        now = utc_now_iso()
        with self.db.write() as conn:
            conn.execute(
                """
                INSERT INTO app_state (key, value, updated_at) VALUES (?, ?, ?)
                ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at
                """,
                (key, value, now),
            )

    def get_json_state(self, key: str) -> dict[str, Any] | None:
        raw = self.get_state(key)
        if not raw:
            return None
        try:
            parsed = json.loads(raw)
            return parsed if isinstance(parsed, dict) else None
        except ValueError:
            return None

    def set_json_state(self, key: str, data: dict[str, Any]) -> None:
        self.set_state(key, json.dumps(data, ensure_ascii=False))

    def delete_state(self, key: str) -> None:
        with self.db.write() as conn:
            conn.execute("DELETE FROM app_state WHERE key = ?", (key,))

    # ---- Devices ----
    def list_all(self) -> dict[str, dict[str, Any]]:
        with self.db.read() as conn:
            rows = conn.execute("SELECT * FROM devices").fetchall()
            return {r["mac"]: dict(r) for r in rows}

    def get(self, mac: str) -> dict[str, Any] | None:
        with self.db.read() as conn:
            row = conn.execute("SELECT * FROM devices WHERE mac = ?", (mac.strip().upper(),)).fetchone()
            return dict(row) if row else None

    def bootstrap_allowed_devices_to_managed(self, allowed_macs: set[str]) -> int:
        """One-time DB-first bootstrap: promote all currently router-allowed MACs to managed + desired_allowed=1."""
        if self.get_state("db_first_bootstrap_v2") == "1":
            return 0
        now = utc_now_iso()
        promoted = 0
        with self.db.write() as conn:
            if allowed_macs:
                upper = [m.strip().upper() for m in allowed_macs if m.strip()]
                placeholders = ",".join("?" for _ in upper)
                cur = conn.execute(
                    f"""
                    UPDATE devices
                    SET management_status = 'managed',
                        managed_at = COALESCE(managed_at, ?),
                        desired_allowed = 1,
                        router_whitelisted = 1,
                        updated_at = ?
                    WHERE mac IN ({placeholders})
                    """,
                    [now, now, *upper],
                )
                promoted = int(cur.rowcount)
            conn.execute(
                """
                INSERT INTO app_state (key, value, updated_at) VALUES ('db_first_bootstrap_v2', '1', ?)
                ON CONFLICT(key) DO UPDATE SET value = '1', updated_at = excluded.updated_at
                """,
                (now,),
            )
        return promoted

    def sync_poll_snapshot(
        self,
        observed_devices: list[dict[str, Any]],
        poll_interval_seconds: int,
        now_iso: str | None = None,
        auto_manage_whitelisted: bool = False,
    ) -> dict[str, Any]:
        """Update cached router observations in SQLite WITHOUT clobbering DB desired_allowed/management_status."""
        now = now_iso or utc_now_iso()
        emitted: list[dict[str, Any]] = []
        newly_pending_macs: list[str] = []

        with self.db.write() as conn:
            existing_rows = {
                r["mac"]: dict(r) for r in conn.execute("SELECT * FROM devices").fetchall()
            }
            observed_macs: set[str] = set()

            for d in observed_devices:
                mac = str(d["mac"]).strip().upper()
                if not mac:
                    continue
                observed_macs.add(mac)
                online = 1 if d.get("online") else 0
                is_lan = 1 if d.get("is_lan") else 0
                is_rand = 1 if d.get("is_randomized_mac") else 0
                router_name = str(d.get("router_name") or d.get("name") or "").strip()
                origin_name = str(d.get("origin_name") or "").strip()
                ips = d.get("ips") or []
                last_ip = str(ips[0]) if ips else ""
                wifi_band = d.get("wifi_band")
                signal = d.get("signal")
                session_sec = int(d.get("session_seconds") or 0)
                router_last_seen = d.get("router_last_seen_at")
                r_wl = 1 if d.get("router_whitelisted", d.get("whitelisted")) else 0
                r_blk = 1 if d.get("router_blocked", d.get("wifi_blocked")) else 0
                r_wan_blk = 1 if d.get("router_wan_blocked", d.get("wan_blocked")) else 0

                prev = existing_rows.get(mac)
                if prev is None:
                    promote = auto_manage_whitelisted and r_wl == 1
                    initial_status = "managed" if promote else "pending"
                    desired_allowed = 1 if promote else 0
                    managed_at = now if promote else None
                    last_seen = now if online else router_last_seen
                    last_offline = None if online else now
                    conn.execute(
                        """
                        INSERT INTO devices (
                            mac, custom_name, router_name, origin_name, last_ip,
                            wifi_band, last_signal, is_online, is_lan, is_randomized_mac,
                            session_seconds, first_seen_at, last_seen_at, last_offline_at,
                            total_online_seconds, is_hidden, management_status, managed_at,
                            desired_allowed, access_expires_at, router_whitelisted, router_blocked,
                            router_wan_blocked, notes, updated_at
                        ) VALUES (?, '', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, NULL, ?, ?, ?, '', ?)
                        """,
                        (
                            mac,
                            router_name,
                            origin_name,
                            last_ip,
                            wifi_band,
                            signal,
                            online,
                            is_lan,
                            is_rand,
                            session_sec,
                            now,
                            last_seen,
                            last_offline,
                            poll_interval_seconds if online else 0,
                            initial_status,
                            managed_at,
                            desired_allowed,
                            r_wl,
                            r_blk,
                            r_wan_blk,
                            now,
                        ),
                    )
                    if initial_status == "pending":
                        newly_pending_macs.append(mac)
                    ev = self._insert_event(
                        conn,
                        mac,
                        "new_device",
                        {
                            "name": router_name or origin_name or mac,
                            "ip": last_ip,
                            "band": wifi_band,
                            "status": initial_status,
                        },
                        "poller",
                        now,
                    )
                    emitted.append(ev)
                else:
                    was_online = int(prev["is_online"]) == 1
                    total_sec = int(prev["total_online_seconds"] or 0)
                    if online and poll_interval_seconds > 0:
                        total_sec += poll_interval_seconds
                    last_seen = now if online else (prev["last_seen_at"] or router_last_seen)
                    last_offline = prev["last_offline_at"]
                    if was_online and not online:
                        last_offline = now
                    is_hidden = 0 if online else int(prev["is_hidden"] or 0)
                    keep_ip = last_ip or prev["last_ip"] or ""
                    keep_band = wifi_band if online else prev["wifi_band"]
                    keep_signal = signal if online else prev["last_signal"]

                    next_mgmt = prev.get("management_status") or "pending"
                    if next_mgmt == "deleted" and online == 1:
                        next_mgmt = "pending"
                        newly_pending_macs.append(mac)

                    conn.execute(
                        """
                        UPDATE devices SET
                            router_name = ?,
                            origin_name = CASE WHEN ? != '' THEN ? ELSE origin_name END,
                            last_ip = ?,
                            wifi_band = ?,
                            last_signal = ?,
                            is_online = ?,
                            is_lan = ?,
                            is_randomized_mac = ?,
                            session_seconds = ?,
                            last_seen_at = ?,
                            last_offline_at = ?,
                            total_online_seconds = ?,
                            is_hidden = ?,
                            management_status = ?,
                            router_whitelisted = ?,
                            router_blocked = ?,
                            router_wan_blocked = ?,
                            updated_at = ?
                        WHERE mac = ?
                        """,
                        (
                            router_name or prev["router_name"],
                            origin_name,
                            origin_name,
                            keep_ip,
                            keep_band,
                            keep_signal,
                            online,
                            is_lan,
                            is_rand,
                            session_sec if online else 0,
                            last_seen,
                            last_offline,
                            total_sec,
                            is_hidden,
                            next_mgmt,
                            r_wl,
                            r_blk,
                            r_wan_blk,
                            now,
                            mac,
                        ),
                    )
                    if not was_online and online:
                        emitted.append(
                            self._insert_event(
                                conn,
                                mac,
                                "online",
                                {"ip": keep_ip, "band": wifi_band, "signal": signal},
                                "poller",
                                now,
                            )
                        )
                    elif was_online and not online:
                        emitted.append(
                            self._insert_event(
                                conn,
                                mac,
                                "offline",
                                {"last_ip": keep_ip},
                                "poller",
                                now,
                            )
                        )

            # Devices in DB not seen in latest router snapshot -> mark offline & router_whitelisted=0
            for mac, prev in existing_rows.items():
                if mac not in observed_macs:
                    was_online = int(prev["is_online"]) == 1
                    conn.execute(
                        """
                        UPDATE devices
                        SET is_online = 0,
                            session_seconds = 0,
                            router_whitelisted = 0,
                            router_blocked = 0,
                            router_wan_blocked = 0,
                            last_offline_at = CASE WHEN ? = 1 THEN ? ELSE last_offline_at END,
                            updated_at = ?
                        WHERE mac = ?
                        """,
                        (1 if was_online else 0, now, now, mac),
                    )
                    if was_online:
                        emitted.append(
                            self._insert_event(
                                conn,
                                mac,
                                "offline",
                                {"last_ip": prev.get("last_ip", "")},
                                "poller",
                                now,
                            )
                        )

        return {"events": emitted, "newly_pending_macs": newly_pending_macs}

    def upsert_managed_device(
        self,
        mac: str,
        management_status: str,
        custom_name: str | None = None,
        notes: str | None = None,
        desired_allowed: Any = _UNSET,
        access_expires_at: Any = _UNSET,
        router_whitelisted: Any = _UNSET,
        router_blocked: Any = _UNSET,
        sync_status: Any = _UNSET,
        sync_error: Any = _UNSET,
        last_policy_updated_at: Any = _UNSET,
        drift_streak: Any = _UNSET,
    ) -> dict[str, Any]:
        now = utc_now_iso()
        m = mac.strip().upper()
        with self.db.write() as conn:
            existing = conn.execute("SELECT * FROM devices WHERE mac = ?", (m,)).fetchone()
            if existing is None:
                exp = None if access_expires_at is _UNSET else access_expires_at
                d_allow = 0 if desired_allowed is _UNSET else (1 if desired_allowed else 0)
                r_wl = 0 if router_whitelisted is _UNSET else (1 if router_whitelisted else 0)
                r_blk = 0 if router_blocked is _UNSET else (1 if router_blocked else 0)
                s_status = "synced" if sync_status is _UNSET else str(sync_status)
                s_err = "" if sync_error is _UNSET else str(sync_error)
                p_upd = now if (last_policy_updated_at is _UNSET and desired_allowed is not _UNSET) else (
                    None if last_policy_updated_at is _UNSET else last_policy_updated_at
                )
                d_streak = 0 if drift_streak is _UNSET else max(0, int(drift_streak))
                cname = (custom_name or "").strip()
                conn.execute(
                    """
                    INSERT INTO devices (
                        mac, custom_name, router_name, origin_name, last_ip,
                        is_online, is_lan, is_randomized_mac, session_seconds, first_seen_at,
                        is_hidden, management_status, managed_at, desired_allowed,
                        access_expires_at, router_whitelisted, router_blocked, router_wan_blocked,
                        sync_status, sync_error, last_policy_updated_at, drift_streak,
                        notes, updated_at
                    ) VALUES (?, ?, ?, '', '', 0, 0, 0, 0, ?, 0, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?)
                    """,
                    (
                        m,
                        cname,
                        cname,
                        now,
                        management_status,
                        now if management_status == "managed" else None,
                        d_allow,
                        exp,
                        r_wl,
                        r_blk,
                        s_status,
                        s_err,
                        p_upd,
                        d_streak,
                        (notes or "").strip(),
                        now,
                    ),
                )
            else:
                prev = dict(existing)
                cname = prev["custom_name"] if custom_name is None else custom_name.strip()
                rname = prev["router_name"] if custom_name is None else (custom_name.strip() or prev["router_name"])
                next_notes = prev.get("notes", "") if notes is None else notes.strip()
                next_exp = prev.get("access_expires_at") if access_expires_at is _UNSET else access_expires_at
                next_allow = int(prev.get("desired_allowed") or 0) if desired_allowed is _UNSET else (1 if desired_allowed else 0)
                next_rwl = int(prev.get("router_whitelisted") or 0) if router_whitelisted is _UNSET else (1 if router_whitelisted else 0)
                next_rblk = int(prev.get("router_blocked") or 0) if router_blocked is _UNSET else (1 if router_blocked else 0)
                next_s_status = prev.get("sync_status") or "synced" if sync_status is _UNSET else str(sync_status)
                next_s_err = prev.get("sync_error") or "" if sync_error is _UNSET else str(sync_error)
                if last_policy_updated_at is _UNSET:
                    next_p_upd = now if desired_allowed is not _UNSET else prev.get("last_policy_updated_at")
                else:
                    next_p_upd = last_policy_updated_at
                if drift_streak is _UNSET:
                    next_streak = 0 if next_s_status == "synced" else int(prev.get("drift_streak") or 0)
                else:
                    next_streak = max(0, int(drift_streak))
                managed_at = prev.get("managed_at")
                if management_status == "managed" and not managed_at:
                    managed_at = now
                elif management_status != "managed":
                    managed_at = None
                conn.execute(
                    """
                    UPDATE devices SET
                        custom_name = ?,
                        router_name = ?,
                        notes = ?,
                        management_status = ?,
                        managed_at = ?,
                        desired_allowed = ?,
                        access_expires_at = ?,
                        router_whitelisted = ?,
                        router_blocked = ?,
                        sync_status = ?,
                        sync_error = ?,
                        last_policy_updated_at = ?,
                        drift_streak = ?,
                        is_hidden = 0,
                        updated_at = ?
                    WHERE mac = ?
                    """,
                    (
                        cname,
                        rname,
                        next_notes,
                        management_status,
                        managed_at,
                        next_allow,
                        next_exp,
                        next_rwl,
                        next_rblk,
                        next_s_status,
                        next_s_err,
                        next_p_upd,
                        next_streak,
                        now,
                        m,
                    ),
                )
        return self.get(m)  # type: ignore[return-value]

    def set_sync_status(self, mac: str, sync_status: str, sync_error: str = "") -> None:
        now = utc_now_iso()
        m = mac.strip().upper()
        with self.db.write() as conn:
            conn.execute(
                """
                UPDATE devices
                SET sync_status = ?,
                    sync_error = ?,
                    drift_streak = CASE WHEN ? = 'synced' THEN 0 ELSE drift_streak END,
                    updated_at = ?
                WHERE mac = ?
                """,
                (sync_status, sync_error, sync_status, now, m),
            )

    def update_drift_streaks(
        self,
        drifting_macs: set[str],
        grace_macs: set[str] | None = None,
    ) -> dict[str, int]:
        """Increment drift_streak for persistently drifting MACs and reset synced ones."""
        now = utc_now_iso()
        grace = grace_macs or set()
        streaks: dict[str, int] = {}
        with self.db.write() as conn:
            rows = conn.execute("SELECT mac, drift_streak, sync_status FROM devices").fetchall()
            for row in rows:
                mac = str(row["mac"]).upper()
                prev_streak = int(row["drift_streak"] or 0)
                if mac in drifting_macs:
                    if mac in grace:
                        next_streak = prev_streak
                    else:
                        next_streak = prev_streak + 1
                    if next_streak != prev_streak:
                        conn.execute(
                            "UPDATE devices SET drift_streak = ?, updated_at = ? WHERE mac = ?",
                            (next_streak, now, mac),
                        )
                    streaks[mac] = next_streak
                else:
                    if prev_streak != 0 or row["sync_status"] != "synced":
                        conn.execute(
                            """
                            UPDATE devices
                            SET drift_streak = 0,
                                sync_status = 'synced',
                                sync_error = '',
                                updated_at = ?
                            WHERE mac = ?
                            """,
                            (now, mac),
                        )
                    streaks[mac] = 0
        return streaks

    def set_access_expiration(self, mac: str, expires_at_iso: str | None) -> None:
        now = utc_now_iso()
        m = mac.strip().upper()
        with self.db.write() as conn:
            conn.execute(
                "UPDATE devices SET access_expires_at = ?, updated_at = ? WHERE mac = ?",
                (expires_at_iso, now, m),
            )

    def list_expired_timed_devices(self, now_iso: str | None = None) -> list[dict[str, Any]]:
        cutoff = now_iso or utc_now_iso()
        with self.db.read() as conn:
            rows = conn.execute(
                """
                SELECT * FROM devices
                WHERE access_expires_at IS NOT NULL AND access_expires_at != '' AND access_expires_at <= ?
                """,
                (cutoff,),
            ).fetchall()
            return [dict(r) for r in rows]

    def set_custom_name(self, mac: str, name: str, notes: str | None = None) -> None:
        now = utc_now_iso()
        m = mac.strip().upper()
        with self.db.write() as conn:
            if notes is not None:
                cur = conn.execute(
                    "UPDATE devices SET custom_name = ?, router_name = ?, notes = ?, updated_at = ? WHERE mac = ?",
                    (name, name, notes.strip(), now, m),
                )
            else:
                cur = conn.execute(
                    "UPDATE devices SET custom_name = ?, router_name = ?, updated_at = ? WHERE mac = ?",
                    (name, name, now, m),
                )
            if cur.rowcount == 0:
                conn.execute(
                    """
                    INSERT INTO devices (
                        mac, custom_name, router_name, origin_name, last_ip,
                        is_online, is_lan, is_randomized_mac, session_seconds, first_seen_at,
                        management_status, desired_allowed, notes, updated_at
                    ) VALUES (?, ?, ?, '', '', 0, 0, 0, 0, ?, 'pending', 0, ?, ?)
                    """,
                    (m, name, name, now, (notes or "").strip(), now),
                )

    def hide_macs(self, macs: list[str]) -> int:
        if not macs:
            return 0
        now = utc_now_iso()
        upper = [m.strip().upper() for m in macs if m.strip()]
        with self.db.write() as conn:
            placeholders = ",".join("?" for _ in upper)
            cur = conn.execute(
                f"UPDATE devices SET is_hidden = 1, updated_at = ? WHERE mac IN ({placeholders})",
                [now, *upper],
            )
            return int(cur.rowcount)

    def unhide_macs(self, macs: list[str] | set[str]) -> None:
        upper = [m.strip().upper() for m in macs if m.strip()]
        if not upper:
            return
        now = utc_now_iso()
        with self.db.write() as conn:
            placeholders = ",".join("?" for _ in upper)
            conn.execute(
                f"UPDATE devices SET is_hidden = 0, updated_at = ? WHERE mac IN ({placeholders}) AND is_hidden = 1",
                [now, *upper],
            )

    def restore_all_hidden(self) -> int:
        now = utc_now_iso()
        with self.db.write() as conn:
            cur = conn.execute("UPDATE devices SET is_hidden = 0, updated_at = ? WHERE is_hidden = 1", (now,))
            return int(cur.rowcount)

    def restore_all_deleted(self) -> int:
        now = utc_now_iso()
        with self.db.write() as conn:
            cur = conn.execute(
                "UPDATE devices SET management_status = 'pending', is_hidden = 0, updated_at = ? WHERE management_status = 'deleted'",
                (now,),
            )
            return int(cur.rowcount)

    # ---- Device Events (24/7 connectivity timeline) ----
    def _insert_event(
        self,
        conn: Any,
        mac: str,
        event_type: str,
        detail: dict[str, Any],
        actor: str,
        created_at: str,
    ) -> dict[str, Any]:
        payload = json.dumps(detail, ensure_ascii=False)
        cur = conn.execute(
            """
            INSERT INTO device_events (mac, event_type, detail_json, actor, created_at)
            VALUES (?, ?, ?, ?, ?)
            """,
            (mac.upper(), event_type, payload, actor, created_at),
        )
        return {
            "id": cur.lastrowid,
            "mac": mac.upper(),
            "event_type": event_type,
            "detail": detail,
            "actor": actor,
            "created_at": created_at,
        }

    def record_event(
        self,
        mac: str,
        event_type: str,
        detail: dict[str, Any] | None = None,
        actor: str = "admin",
    ) -> dict[str, Any]:
        now = utc_now_iso()
        with self.db.write() as conn:
            return self._insert_event(conn, mac, event_type, detail or {}, actor, now)

    def list_events(self, mac: str | None = None, limit: int = 50) -> list[dict[str, Any]]:
        safe_limit = max(1, min(limit, 500))
        with self.db.read() as conn:
            if mac:
                rows = conn.execute(
                    """
                    SELECT id, mac, event_type, detail_json, actor, created_at
                    FROM device_events
                    WHERE mac = ?
                    ORDER BY created_at DESC, id DESC
                    LIMIT ?
                    """,
                    (mac.strip().upper(), safe_limit),
                ).fetchall()
            else:
                rows = conn.execute(
                    """
                    SELECT id, mac, event_type, detail_json, actor, created_at
                    FROM device_events
                    ORDER BY created_at DESC, id DESC
                    LIMIT ?
                    """,
                    (safe_limit,),
                ).fetchall()
        out: list[dict[str, Any]] = []
        for r in rows:
            try:
                detail = json.loads(r["detail_json"] or "{}")
            except ValueError:
                detail = {}
            out.append(
                {
                    "id": r["id"],
                    "mac": r["mac"],
                    "event_type": r["event_type"],
                    "detail": detail,
                    "actor": r["actor"],
                    "created_at": r["created_at"],
                }
            )
        return out

    # ---- Operation Logs (Dedicated Admin & Automated Policy Audit Trail) ----
    def record_operation(
        self,
        action: str,
        summary: str,
        target_mac: str = "",
        target_name: str = "",
        actor: str = "admin",
        detail: dict[str, Any] | None = None,
        status: str = "ok",
    ) -> dict[str, Any]:
        now = utc_now_iso()
        mac_clean = target_mac.strip().upper()
        payload = json.dumps(detail or {}, ensure_ascii=False)
        with self.db.write() as conn:
            cur = conn.execute(
                """
                INSERT INTO operation_logs (action, target_mac, target_name, actor, summary, detail_json, status, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (action, mac_clean, target_name.strip(), actor, summary, payload, status, now),
            )
            log_id = cur.lastrowid
        return {
            "id": log_id,
            "action": action,
            "target_mac": mac_clean,
            "target_name": target_name.strip(),
            "actor": actor,
            "summary": summary,
            "detail": detail or {},
            "status": status,
            "created_at": now,
        }

    def list_operations(
        self,
        limit: int = 100,
        mac: str | None = None,
        action: str | None = None,
    ) -> list[dict[str, Any]]:
        safe_limit = max(1, min(limit, 500))
        clauses: list[str] = []
        params: list[Any] = []
        if mac:
            clauses.append("target_mac = ?")
            params.append(mac.strip().upper())
        if action:
            clauses.append("action = ?")
            params.append(action.strip())
        where_sql = f"WHERE {' AND '.join(clauses)}" if clauses else ""
        params.append(safe_limit)
        with self.db.read() as conn:
            rows = conn.execute(
                f"""
                SELECT id, action, target_mac, target_name, actor, summary, detail_json, status, created_at
                FROM operation_logs
                {where_sql}
                ORDER BY created_at DESC, id DESC
                LIMIT ?
                """,
                params,
            ).fetchall()
        out: list[dict[str, Any]] = []
        for r in rows:
            try:
                detail = json.loads(r["detail_json"] or "{}")
            except ValueError:
                detail = {}
            out.append(
                {
                    "id": r["id"],
                    "action": r["action"],
                    "target_mac": r["target_mac"],
                    "target_name": r["target_name"],
                    "actor": r["actor"],
                    "summary": r["summary"],
                    "detail": detail,
                    "status": r["status"],
                    "created_at": r["created_at"],
                }
            )
        return out

    def prune_old_events(self, retention_days: int) -> int:
        cutoff = (datetime.now(timezone.utc) - timedelta(days=max(1, retention_days))).isoformat()
        with self.db.write() as conn:
            cur = conn.execute("DELETE FROM device_events WHERE created_at < ?", (cutoff,))
            return int(cur.rowcount)

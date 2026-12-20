"""SQLite DB-First Xiaomi AX3000 device controller with serialized Router gate, verified writes, crash-safe pairing & safe auto-reconcile."""
from __future__ import annotations

import asyncio
import logging
import re
import threading
import time
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
from typing import Any, Iterator

from app.db.repositories import DeviceRepository
from app.services.router_client import RouterClient, RouterError

logger = logging.getLogger("mirouter.devices")
HEX_NON_RE = re.compile(r"[^0-9a-fA-F]")
ROUTER_DIAG_KEY = "router_diagnostics_cache_v2"
PAIRING_STATE_KEY = "pairing_state_v1"
DESIRED_FILTER_MODE_KEY = "desired_filter_mode_v1"


def normalize_mac(raw: Any) -> str:
    return str(raw or "").strip().upper()


def parse_and_format_mac(raw: str) -> str | None:
    hex_only = HEX_NON_RE.sub("", raw or "").upper()
    if len(hex_only) != 12:
        return None
    return ":".join(hex_only[i : i + 2] for i in range(0, 12, 2))


def is_locally_administered_mac(mac: str) -> bool:
    m = normalize_mac(mac)
    if len(m) < 2:
        return False
    try:
        first_byte = int(m[:2], 16)
    except ValueError:
        return False
    return (first_byte & 0x02) != 0 and (first_byte & 0x01) == 0


def extract_mac_set(raw_list: Any) -> set[str]:
    out: set[str] = set()
    if not isinstance(raw_list, list):
        return out
    for item in raw_list:
        if isinstance(item, str):
            m = normalize_mac(item)
            if m:
                out.add(m)
        elif isinstance(item, dict) and item.get("mac"):
            m = normalize_mac(item["mac"])
            if m:
                out.add(m)
    return out


def _extract_session_sec(x: dict[str, Any], status_by_mac: dict[str, dict[str, Any]]) -> int:
    sec = 0
    ips = x.get("ip") if isinstance(x.get("ip"), list) else []
    for entry in ips:
        if isinstance(entry, dict) and entry.get("active") == 1:
            try:
                v = int(entry.get("online") or 0)
            except (ValueError, TypeError):
                v = 0
            if v > 0:
                return v
    for entry in ips:
        if isinstance(entry, dict):
            try:
                v = int(entry.get("online") or 0)
            except (ValueError, TypeError):
                v = 0
            if v > sec:
                sec = v
    if sec > 0:
        return sec
    stats = x.get("statistics")
    if isinstance(stats, dict):
        try:
            sec = int(stats.get("online") or 0)
        except (ValueError, TypeError):
            sec = 0
        if sec > 0:
            return sec
    st = status_by_mac.get(normalize_mac(x.get("mac")))
    if st:
        try:
            sec = int(st.get("online") or 0)
        except (ValueError, TypeError):
            sec = 0
    return sec


def _extract_router_last_seen_iso(x: dict[str, Any]) -> str | None:
    for key in ("last_online", "lastOnline", "last_seen", "lastSeen", "utime"):
        raw = x.get(key)
        try:
            v = int(raw) if raw is not None else 0
        except (ValueError, TypeError):
            continue
        if v > 1_000_000_000_000:
            return datetime.fromtimestamp(v / 1000.0, tz=timezone.utc).isoformat()
        if v > 1_000_000_000:
            return datetime.fromtimestamp(v, tz=timezone.utc).isoformat()
    return None


def _compute_remaining_seconds(expires_at_iso: str | None, ref_now: datetime) -> int | None:
    if not expires_at_iso:
        return None
    try:
        dt = datetime.fromisoformat(expires_at_iso)
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=timezone.utc)
        return max(0, int((dt - ref_now).total_seconds()))
    except ValueError:
        return None


def _parse_iso_utc(raw: str | None) -> datetime | None:
    if not raw:
        return None
    try:
        dt = datetime.fromisoformat(raw)
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=timezone.utc)
        return dt.astimezone(timezone.utc)
    except ValueError:
        return None


class DeviceService:
    """DB-first device manager with global Router lock, verified writes, crash-safe pairing & safe auto-reconcile."""

    def __init__(
        self,
        router: RouterClient,
        repo: DeviceRepository,
        pairing_duration_seconds: int = 300,
        *,
        sync_min_interval_seconds: float = 3.0,
        write_sync_grace_seconds: float = 5.0,
        write_pacing_seconds: float = 0.25,
        auto_reconcile_enabled: bool = True,
        auto_reconcile_min_streak: int = 2,
        auto_reconcile_cooldown_seconds: int = 60,
        auto_reconcile_max_ratio: float = 0.5,
    ) -> None:
        self.router = router
        self.repo = repo
        self.pairing_duration_seconds = pairing_duration_seconds
        self.sync_min_interval_seconds = max(0.0, float(sync_min_interval_seconds))
        self.write_sync_grace_seconds = max(0.0, float(write_sync_grace_seconds))
        self.write_pacing_seconds = max(0.0, float(write_pacing_seconds))
        self.auto_reconcile_enabled = bool(auto_reconcile_enabled)
        self.auto_reconcile_min_streak = max(1, int(auto_reconcile_min_streak))
        self.auto_reconcile_cooldown_seconds = max(0, int(auto_reconcile_cooldown_seconds))
        self.auto_reconcile_max_ratio = max(0.1, min(1.0, float(auto_reconcile_max_ratio)))

        # Single re-entrant Router Gate: prevents Poller/Sync from clobbering concurrent mutations or UCI writes
        self._router_lock = threading.RLock()
        self._pairing_lock = threading.RLock()
        self._pairing_active = False
        self._pairing_restore_pending = False
        self._pairing_expires_at: datetime | None = None
        self._pairing_baseline_macs: set[str] = set()
        self._pairing_timer: threading.Timer | None = None
        self._pairing_scan_lock = threading.Lock()
        self._pairing_candidates_cache: list[dict[str, Any]] = []
        self._pairing_candidates_ts: float = 0.0

        self._last_sync_success_mono: float = 0.0
        self._last_write_mono: float = 0.0
        self._last_auto_reconcile_mono: float = 0.0
        self._mode_drift_streak: int = 0
        self._auto_reconcile_consecutive_failures: int = 0

    @contextmanager
    def router_exclusive(self, *, mark_write: bool = False) -> Iterator[None]:
        """Acquire exclusive access to Xiaomi Router LuCI/UCI (shared with Wi-Fi routes)."""
        with self._router_lock:
            try:
                yield
            finally:
                if mark_write:
                    self._last_write_mono = time.monotonic()

    def _pace(self, multiplier: float = 1.0) -> None:
        delay = self.write_pacing_seconds * multiplier
        if delay > 0:
            time.sleep(delay)

    def _call_checked(
        self,
        endpoint: str,
        params: dict[str, Any] | None = None,
        post: bool = False,
    ) -> dict[str, Any]:
        """Call router and enforce dict response with code == 0 (works with both RouterClient & test fakes)."""
        call_checked_fn = getattr(self.router, "call_checked", None)
        if callable(call_checked_fn):
            return call_checked_fn(endpoint, params=params, post=post)
        res = self.router.call(endpoint, params=params, post=post)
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

    def _safe_call(self, ep: str, params: dict[str, Any] | None = None) -> dict[str, Any]:
        try:
            res = self.router.call(ep, params=params)
            return res if isinstance(res, dict) else {"code": -1}
        except Exception:
            return {"code": -1}

    def _get_desired_filter_mode(self) -> str:
        val = self.repo.get_state(DESIRED_FILTER_MODE_KEY)
        return "blacklist" if val == "blacklist" else "whitelist"

    def _set_desired_filter_mode(self, mode: str) -> None:
        self.repo.set_state(DESIRED_FILTER_MODE_KEY, "blacklist" if mode == "blacklist" else "whitelist")

    def _in_write_grace_period(self) -> bool:
        if self.write_sync_grace_seconds <= 0 or self._last_write_mono <= 0:
            return False
        return (time.monotonic() - self._last_write_mono) < self.write_sync_grace_seconds

    def _read_whitelist_macs_checked(self) -> set[str]:
        wl_info = self._call_checked("xqnetwork/wifi_macfilter_info", params={"model": "1"})
        raw_list = wl_info.get("macfilter")
        if raw_list is not None and not isinstance(raw_list, list):
            raise RouterError(
                "Dữ liệu macfilter từ Router không hợp lệ",
                code=-2,
                endpoint="xqnetwork/wifi_macfilter_info",
                transient=True,
            )
        return extract_mac_set(raw_list or [])

    def _apply_whitelist_membership(
        self,
        mac: str,
        allow: bool,
        name: str | None = None,
        *,
        remove_blacklist_if_blocked: bool = False,
    ) -> dict[str, Any]:
        """Apply Whitelist add/remove on Xiaomi AX3000 with pacing, read-after-write verification & timeout recovery."""
        with self._router_lock:
            m = normalize_mac(mac)
            if not allow:
                current_wl = self._read_whitelist_macs_checked()
                if m not in current_wl:
                    return {"ok": True, "verified_whitelisted": False, "already_in_state": True}
                if len(current_wl) <= 1:
                    return {
                        "ok": False,
                        "code": -1,
                        "msg": "Không thể gỡ thiết bị cuối cùng trong Whitelist. Hãy cấp phép thêm thiết bị khác trước.",
                        "verified_whitelisted": True,
                    }

            params: dict[str, Any] = {
                "mac": m,
                "model": "1",
                "option": "0" if allow else "1",
            }
            if allow and name:
                params["name"] = name

            def _send_once() -> bool:
                try:
                    self._call_checked("xqnetwork/edit_device", params=params)
                    return True
                except RouterError as err:
                    if not err.transient:
                        raise
                    # Ambiguous timeout / connection reset during hostapd reload: check actual router state!
                    logger.warning(
                        "Transient error calling edit_device(mac=%s, allow=%s): %s — verifying actual state",
                        m,
                        allow,
                        err,
                    )
                    self._pace(3.0)
                    actual = self._read_whitelist_macs_checked()
                    if (m in actual) == allow:
                        logger.info("Recovered from ambiguous timeout: router already reflects mac=%s allow=%s", m, allow)
                        return True
                    raise

            _send_once()
            self._last_write_mono = time.monotonic()

            # Read-After-Write Verification (with short pacing & 1 automatic retry if UCI dropped it)
            self._pace(1.0)
            actual_wl = self._read_whitelist_macs_checked()
            if (m in actual_wl) != allow:
                self._pace(2.0)
                actual_wl = self._read_whitelist_macs_checked()
            if (m in actual_wl) != allow:
                logger.warning(
                    "Read-after-write mismatch for %s (expected allow=%s); retrying edit_device once",
                    m,
                    allow,
                )
                _send_once()
                self._last_write_mono = time.monotonic()
                self._pace(1.5)
                actual_wl = self._read_whitelist_macs_checked()

            verified = m in actual_wl
            if verified != allow:
                return {
                    "ok": False,
                    "code": -1,
                    "msg": "Router trả code=0 nhưng xác minh lại không khớp danh sách Whitelist.",
                    "verified_whitelisted": verified,
                }

            # Only remove from Blacklist if this MAC was actually blocked in Blacklist (avoid redundant UCI reload)
            if allow and remove_blacklist_if_blocked:
                self._pace(1.0)
                try:
                    self._call_checked("xqnetwork/edit_device", params={"mac": m, "model": "0", "option": "1"})
                    self._last_write_mono = time.monotonic()
                except RouterError as e:
                    logger.warning("Failed to clear legacy blacklist entry for %s: %s", m, e)

            return {"ok": True, "verified_whitelisted": verified}

    def fetch_raw_router_state(self) -> tuple[dict[str, Any], dict[str, Any], dict[str, Any], dict[str, Any], dict[str, Any]]:
        dl = self._call_checked("misystem/devicelist")
        wf = self._call_checked("xqnetwork/wifi_macfilter_info")
        wc = self._safe_call("xqnetwork/wifi_connect_devices")
        ns = self._safe_call("misystem/newstatus")
        st = self._safe_call("misystem/status")
        return dl, wf, wc, ns, st

    # ---------------- Timed Whitelist Auto-Expiration (24/7) ----------------
    def enforce_expired_access(self, now: datetime | None = None) -> list[str]:
        """Automatically revoke Wi-Fi access for any device whose timed allowance has reached 0."""
        ref_now = now or datetime.now(timezone.utc)
        now_iso = ref_now.isoformat()
        revoked: list[str] = []

        with self._router_lock:
            expired_rows = self.repo.list_expired_timed_devices(now_iso)
            if not expired_rows:
                return revoked

            try:
                wf = self._call_checked("xqnetwork/wifi_macfilter_info")
                wf_model = int(wf.get("model", 1))
                wf_enable = str(wf.get("enable", 0)) == "1" or wf.get("enable") is True
                wl_macs = (
                    extract_mac_set(wf.get("macfilter"))
                    if (wf_model == 1 and isinstance(wf.get("macfilter"), list))
                    else self._read_whitelist_macs_checked()
                )
            except Exception as e:
                logger.warning("Cannot enforce timed expiration right now (router unreachable): %s", e)
                return revoked

            desired_mode = self._get_desired_filter_mode()

            for row in expired_rows:
                mac = str(row["mac"]).upper()
                name = row.get("custom_name") or row.get("router_name") or row.get("origin_name") or mac
                prev_sync_err = str(row.get("sync_error") or "")
                try:
                    router_wl_after = mac in wl_macs
                    router_blk_after = int(row.get("router_blocked") or 0) == 1

                    if desired_mode == "whitelist" or wf_model == 1:
                        if mac in wl_macs:
                            apply_res = self._apply_whitelist_membership(mac, allow=False)
                            if not apply_res.get("ok"):
                                err_msg = str(apply_res.get("msg") or "Không tự gỡ được khỏi Whitelist.")
                                self.repo.set_sync_status(mac, "push_failed", err_msg)
                                if prev_sync_err != err_msg:
                                    self.repo.record_operation(
                                        action="auto_expire_block",
                                        summary=f"Chưa thể tự chặn {name} khi hết giờ: {err_msg}",
                                        target_mac=mac,
                                        target_name=name,
                                        actor="timer_24x7",
                                        detail={"expired_at": row.get("access_expires_at"), "error": err_msg},
                                        status="error",
                                    )
                                continue
                            wl_macs.discard(mac)
                            router_wl_after = False
                    else:
                        if not wf_enable:
                            self._call_checked("xqnetwork/set_wifi_macfilter", params={"enable": "1", "model": "0"})
                            wf_enable = True
                        self._call_checked(
                            "xqnetwork/edit_device",
                            params={"mac": mac, "model": "0", "option": "0", "name": name},
                        )
                        self._last_write_mono = time.monotonic()
                        router_blk_after = True

                    self.repo.upsert_managed_device(
                        mac,
                        management_status=row.get("management_status") or "managed",
                        desired_allowed=False,
                        access_expires_at=None,
                        router_whitelisted=router_wl_after,
                        router_blocked=router_blk_after,
                        sync_status="synced",
                        sync_error="",
                        drift_streak=0,
                    )
                    self.repo.record_event(
                        mac,
                        "timed_access_expired",
                        {"name": name, "expired_at": row.get("access_expires_at")},
                        actor="timer_24x7",
                    )
                    self.repo.record_operation(
                        action="auto_expire_block",
                        summary=f"Hết giờ cấp phép — tự động chặn {name}",
                        target_mac=mac,
                        target_name=name,
                        actor="timer_24x7",
                        detail={"expired_at": row.get("access_expires_at")},
                    )
                    revoked.append(mac)
                except Exception as e:
                    err_msg = str(e)
                    logger.warning("Failed to revoke expired MAC %s (will retry next cycle): %s", mac, err_msg)
                    self.repo.set_sync_status(mac, "push_failed", err_msg)

        return revoked

    # ---------------- DB-First Snapshot & Drift Detection ----------------
    def _compute_discrepancies(
        self,
        db_devices: dict[str, dict[str, Any]],
        diag: dict[str, Any],
    ) -> list[dict[str, Any]]:
        """Compare SQLite desired policy against last-observed Router state."""
        discrepancies: list[dict[str, Any]] = []
        has_synced = bool(diag.get("last_synced_at"))
        if not has_synced:
            return discrepancies

        desired_mode = self._get_desired_filter_mode()
        is_wl = bool(diag.get("is_whitelist_mode"))
        if desired_mode == "whitelist" and (not is_wl) and (not self.is_pairing_active):
            discrepancies.append(
                {
                    "id": "ROUTER:filter_mode_mismatch",
                    "type": "filter_mode_mismatch",
                    "mac": "ROUTER",
                    "display_name": "Router Xiaomi AX3000",
                    "db_state": "Whitelist (Bật)",
                    "router_state": "Tắt bộ lọc" if not diag.get("wifi_filter_enabled") else "Blacklist",
                    "message": "Router hiện không ở chế độ Whitelist (khác với cơ chế quản lý trong DB).",
                }
            )

        for mac, row in db_devices.items():
            mgmt = row.get("management_status") or "pending"
            desired_allowed = int(row.get("desired_allowed") or 0) == 1
            r_wl = int(row.get("router_whitelisted") or 0) == 1
            display = row.get("custom_name") or row.get("router_name") or row.get("origin_name") or mac

            if mgmt == "managed":
                if desired_allowed and not r_wl:
                    discrepancies.append(
                        {
                            "id": f"{mac}:missing_on_router",
                            "type": "missing_on_router",
                            "mac": mac,
                            "display_name": display,
                            "db_state": "Cho phép (Quản lý)",
                            "router_state": "Chưa có trong Whitelist",
                            "message": f"{display}: DB đang Cho phép nhưng Router chưa cấp phép trong Whitelist.",
                        }
                    )
                elif (not desired_allowed) and r_wl:
                    discrepancies.append(
                        {
                            "id": f"{mac}:unexpected_on_router",
                            "type": "unexpected_on_router",
                            "mac": mac,
                            "display_name": display,
                            "db_state": "Đang chặn (Quản lý)",
                            "router_state": "Đang có trong Whitelist",
                            "message": f"{display}: DB đang Chặn nhưng trên Router vẫn đang nằm trong Whitelist.",
                        }
                    )
            elif r_wl:
                discrepancies.append(
                    {
                        "id": f"{mac}:unmanaged_whitelisted",
                        "type": "unmanaged_whitelisted",
                        "mac": mac,
                        "display_name": display,
                        "db_state": "Hàng chờ" if mgmt == "pending" else "Đã xóa",
                        "router_state": "Đang được phép trên Router",
                        "message": f"{display}: Đang có trong Whitelist trên Router nhưng chưa nằm ở Đang quản lý.",
                    }
                )

        return discrepancies

    def get_db_snapshot(
        self,
        include_hidden: bool = False,
        include_deleted: bool = False,
        auto_sync_if_empty: bool = True,
        now: datetime | None = None,
    ) -> dict[str, Any]:
        """Instant DB-first read from SQLite (<5ms) with cached router state and drift report."""
        diag_cache = self.repo.get_json_state(ROUTER_DIAG_KEY)
        db_devices = self.repo.list_all()

        # First-ever run with empty DB -> pull initial state from Router once
        if auto_sync_if_empty and not diag_cache and not db_devices and self.router.configured:
            try:
                return self.sync_from_router(
                    poll_interval_seconds=0,
                    include_hidden=include_hidden,
                    include_deleted=include_deleted,
                    force=True,
                )["snapshot"]
            except Exception as e:
                logger.warning("Initial router sync failed, serving empty DB snapshot: %s", e)

        ref_now = now or datetime.now(timezone.utc)
        now_iso = ref_now.isoformat()

        diag = {
            "is_ap_mode": bool((diag_cache or {}).get("is_ap_mode", False)),
            "wifi_filter_enabled": bool((diag_cache or {}).get("wifi_filter_enabled", True)),
            "wifi_filter_mode": int((diag_cache or {}).get("wifi_filter_mode", 1)),
            "is_whitelist_mode": bool((diag_cache or {}).get("is_whitelist_mode", True)) or self.is_pairing_active,
            "active_rule_count": int((diag_cache or {}).get("active_rule_count", 0)),
            "last_synced_at": (diag_cache or {}).get("last_synced_at"),
            "last_sync_error": (diag_cache or {}).get("last_sync_error"),
            "router_reachable": bool((diag_cache or {}).get("router_reachable", True)),
            "consecutive_sync_errors": int((diag_cache or {}).get("consecutive_sync_errors", 0)),
            "last_auto_reconcile_at": (diag_cache or {}).get("last_auto_reconcile_at"),
            "auto_reconcile_enabled": self.auto_reconcile_enabled,
            "pairing": self.get_pairing_status(),
            "warnings": [],
        }

        discrepancies = self._compute_discrepancies(db_devices, diag)
        discrepancy_by_mac = {d["mac"]: d for d in discrepancies if d["mac"] != "ROUTER"}

        devices: list[dict[str, Any]] = []
        hidden_count = 0
        deleted_count = 0

        for mac, row in db_devices.items():
            mgmt = row.get("management_status") or "pending"
            online = int(row.get("is_online") or 0) == 1
            if mgmt == "deleted" and online:
                mgmt = "pending"

            if mgmt == "deleted" and not include_deleted:
                deleted_count += 1
                continue

            desired_allowed = int(row.get("desired_allowed") or 0) == 1
            r_wl = int(row.get("router_whitelisted") or 0) == 1
            r_blk = int(row.get("router_blocked") or 0) == 1
            r_wan_blk = int(row.get("router_wan_blocked") or 0) == 1
            is_blocked = r_blk or r_wan_blk or (mgmt == "managed" and not desired_allowed)
            is_cleanable = (not online) and (not r_wl) and (not desired_allowed) and (not r_blk) and (not r_wan_blk)

            if is_cleanable and int(row.get("is_hidden") or 0) == 1 and not include_hidden:
                hidden_count += 1
                continue

            custom_name = str(row.get("custom_name") or "").strip()
            router_name = str(row.get("router_name") or "").strip()
            origin_name = str(row.get("origin_name") or "").strip()
            effective_name = custom_name or router_name
            display_name = effective_name or origin_name or mac
            last_ip = str(row.get("last_ip") or "").strip()
            expires_at = row.get("access_expires_at")
            rem_sec = _compute_remaining_seconds(expires_at, ref_now) if (expires_at and desired_allowed) else None
            drift = discrepancy_by_mac.get(mac)

            devices.append(
                {
                    "mac": mac,
                    "name": effective_name,
                    "origin_name": origin_name,
                    "display_name": display_name,
                    "notes": str(row.get("notes") or ""),
                    "ips": [last_ip] if last_ip else [],
                    "online": online,
                    "is_lan": int(row.get("is_lan") or 0) == 1,
                    "wan_blocked": r_wan_blk,
                    "wifi_blocked": r_blk,
                    "is_blocked": is_blocked,
                    "whitelisted": desired_allowed if mgmt == "managed" else r_wl,
                    "desired_allowed": desired_allowed,
                    "router_whitelisted": r_wl,
                    "has_discrepancy": drift is not None,
                    "discrepancy_type": drift["type"] if drift else None,
                    "discrepancy_message": drift["message"] if drift else None,
                    "sync_status": str(row.get("sync_status") or "synced"),
                    "sync_error": str(row.get("sync_error") or ""),
                    "drift_streak": int(row.get("drift_streak") or 0),
                    "is_cleanable": is_cleanable,
                    "is_randomized_mac": int(row.get("is_randomized_mac") or 0) == 1,
                    "wifi_band": row.get("wifi_band"),
                    "signal": row.get("last_signal"),
                    "session_seconds": int(row.get("session_seconds") or 0),
                    "first_seen_at": row.get("first_seen_at"),
                    "last_seen_at": row.get("last_seen_at"),
                    "last_offline_at": row.get("last_offline_at"),
                    "total_online_seconds": int(row.get("total_online_seconds") or 0),
                    "management_status": mgmt,
                    "managed_at": row.get("managed_at"),
                    "access_expires_at": expires_at,
                    "access_remaining_seconds": rem_sec,
                }
            )

        devices.sort(
            key=lambda d: (
                0 if d["has_discrepancy"] else 1,
                0 if d["online"] else 1,
                0 if d.get("access_expires_at") else 1,
                -(datetime.fromisoformat(d["last_seen_at"]).timestamp() if d.get("last_seen_at") else 0),
                d["display_name"].lower(),
            )
        )

        managed_count = sum(1 for d in devices if d["management_status"] == "managed")
        pending_count = sum(1 for d in devices if d["management_status"] == "pending")
        timed_count = sum(1 for d in devices if d.get("access_expires_at") and d["desired_allowed"])

        return {
            "source": "sqlite",
            "devices": devices,
            "diagnostics": diag,
            "discrepancies": discrepancies,
            "discrepancy_count": len(discrepancies),
            "hidden_count": hidden_count,
            "deleted_count": deleted_count,
            "managed_count": managed_count,
            "pending_count": pending_count,
            "timed_count": timed_count,
            "synced_at": diag.get("last_synced_at") or now_iso,
        }

    def _record_sync_failure_diag(self, error_message: str) -> None:
        prev = self.repo.get_json_state(ROUTER_DIAG_KEY) or {}
        prev["router_reachable"] = False
        prev["last_sync_error"] = error_message
        prev["last_sync_error_at"] = datetime.now(timezone.utc).isoformat()
        prev["consecutive_sync_errors"] = int(prev.get("consecutive_sync_errors") or 0) + 1
        self.repo.set_json_state(ROUTER_DIAG_KEY, prev)

    # ---------------- Router Sync -> SQLite Cache + Safe Auto-Reconcile ----------------
    def sync_from_router(
        self,
        poll_interval_seconds: int = 15,
        include_hidden: bool = False,
        include_deleted: bool = False,
        force: bool = False,
        allow_auto_reconcile: bool = True,
    ) -> dict[str, Any]:
        """Pull fresh live state from Xiaomi AX3000, update SQLite cache, enforce expired timers & self-heal drift."""
        with self._router_lock:
            # Coalesce rapid client /sync storms when a clean sync just finished seconds ago
            if (
                not force
                and poll_interval_seconds == 0
                and self.sync_min_interval_seconds > 0
                and self._last_sync_success_mono > 0
                and (time.monotonic() - self._last_sync_success_mono) < self.sync_min_interval_seconds
            ):
                snap = self.get_db_snapshot(
                    include_hidden=include_hidden,
                    include_deleted=include_deleted,
                    auto_sync_if_empty=False,
                )
                return {
                    "ok": True,
                    "coalesced": True,
                    "new_pending_count": 0,
                    "new_pending_macs": [],
                    "expired_revoked": [],
                    "auto_reconciled_count": 0,
                    "discrepancy_count": snap["discrepancy_count"],
                    "snapshot": snap,
                }

            # Ensure expired/pending Pairing windows are closed before syncing
            self._check_pairing_recovery_locked()

            revoked = self.enforce_expired_access()

            now = datetime.now(timezone.utc)
            now_iso = now.isoformat()
            try:
                dl, wf, wc, ns, st = self.fetch_raw_router_state()
                wf_enable = str(wf.get("enable", 0)) == "1" or wf.get("enable") is True
                try:
                    wf_model = int(wf.get("model", 0))
                except (ValueError, TypeError):
                    wf_model = 0
                raw_wf_list = wf.get("macfilter")
                if raw_wf_list is not None and not isinstance(raw_wf_list, list):
                    raise RouterError(
                        "Danh sách macfilter trả về không hợp lệ",
                        code=-2,
                        endpoint="xqnetwork/wifi_macfilter_info",
                        transient=True,
                    )
                wf_macs = extract_mac_set(raw_wf_list or [])

                # Strictly validate Whitelist membership (never silently swallow errors into empty set!)
                if wf_model == 1 and wf_enable and isinstance(raw_wf_list, list):
                    wl_macs = wf_macs
                else:
                    wl_macs = self._read_whitelist_macs_checked()
            except Exception as e:
                self._record_sync_failure_diag(str(e))
                raise

            netmode = ns.get("netmode")
            is_ap_mode = netmode is not None and str(netmode) not in ("", "0")

            sig_by_mac = {
                normalize_mac(x.get("mac")): x
                for x in (wc.get("list") or [])
                if isinstance(x, dict) and normalize_mac(x.get("mac"))
            }
            status_by_mac = {
                normalize_mac(x.get("mac")): x
                for x in (st.get("dev") or [])
                if isinstance(x, dict) and normalize_mac(x.get("mac"))
            }

            raw_by_mac: dict[str, dict[str, Any]] = {}
            for x in dl.get("list") or []:
                if isinstance(x, dict):
                    m = normalize_mac(x.get("mac"))
                    if m:
                        raw_by_mac[m] = {**x, "mac": m}

            for x in wf.get("flist") or []:
                if isinstance(x, dict):
                    m = normalize_mac(x.get("mac"))
                    if m and m not in raw_by_mac:
                        raw_by_mac[m] = {
                            "mac": m,
                            "name": x.get("name") or x.get("origin_name") or "",
                            "oname": x.get("origin_name") or "",
                            "online": 0,
                            "authority": x.get("authority") or {},
                            "ip": [],
                            **({"statistics": x["statistics"]} if isinstance(x.get("statistics"), dict) else {}),
                        }

            for m in wf_macs | wl_macs:
                raw_by_mac.setdefault(m, {"mac": m, "name": m, "online": 0, "authority": {}, "ip": []})

            observed: list[dict[str, Any]] = []
            for x in raw_by_mac.values():
                mac = str(x["mac"])
                online = x.get("online") in (1, "1", True)
                sig = sig_by_mac.get(mac)
                auth = x.get("authority")
                wan_blocked = isinstance(auth, dict) and auth.get("wan") == 0
                wifi_blocked = wf_enable and wf_model == 0 and mac in wf_macs
                whitelisted = mac in wl_macs

                ips = [
                    str(e.get("ip"))
                    for e in (x.get("ip") if isinstance(x.get("ip"), list) else [])
                    if isinstance(e, dict) and e.get("ip")
                ]
                wifi_band: str | None = None
                signal: int | None = None
                if sig:
                    widx = sig.get("wifiIndex")
                    wifi_band = "2.4G" if widx == 1 else ("5G" if widx == 2 else None)
                    try:
                        signal = int(sig["signal"]) if sig.get("signal") is not None else None
                    except (ValueError, TypeError):
                        signal = None

                observed.append(
                    {
                        "mac": mac,
                        "router_name": str(x.get("name") or "").strip(),
                        "origin_name": str(x.get("oname") or "").strip(),
                        "ips": ips,
                        "online": online,
                        "is_lan": x.get("type") == 0,
                        "is_randomized_mac": is_locally_administered_mac(mac),
                        "wifi_band": wifi_band,
                        "signal": signal,
                        "session_seconds": _extract_session_sec(x, status_by_mac),
                        "router_last_seen_at": _extract_router_last_seen_iso(x),
                        "router_whitelisted": whitelisted,
                        "router_blocked": wifi_blocked,
                        "router_wan_blocked": wan_blocked,
                    }
                )

            first_bootstrap = self.repo.get_state("db_first_bootstrap_v2") != "1"
            sync_info = self.repo.sync_poll_snapshot(
                observed,
                poll_interval_seconds=poll_interval_seconds,
                now_iso=now_iso,
                auto_manage_whitelisted=first_bootstrap,
            )
            if first_bootstrap:
                promoted = self.repo.bootstrap_allowed_devices_to_managed(wl_macs)
                if self.repo.get_state(DESIRED_FILTER_MODE_KEY) is None:
                    self._set_desired_filter_mode("whitelist" if (wf_enable and wf_model == 1) else "whitelist")
                if promoted > 0 or wl_macs:
                    self.repo.record_operation(
                        action="bootstrap_managed",
                        summary=f"Khởi tạo DB: đưa {len(wl_macs)} thiết bị đang cho phép trên Router vào Đang quản lý",
                        actor="system",
                        detail={"whitelisted_count": len(wl_macs)},
                    )

            online_macs = {d["mac"] for d in observed if d["online"]}
            self.repo.unhide_macs(online_macs | wf_macs | wl_macs)

            prev_diag = self.repo.get_json_state(ROUTER_DIAG_KEY) or {}
            self.repo.set_json_state(
                ROUTER_DIAG_KEY,
                {
                    "is_ap_mode": is_ap_mode,
                    "wifi_filter_enabled": wf_enable,
                    "wifi_filter_mode": wf_model,
                    "is_whitelist_mode": (wf_enable and wf_model == 1),
                    "active_rule_count": len(wf_macs),
                    "last_synced_at": now_iso,
                    "last_sync_error": None,
                    "router_reachable": True,
                    "consecutive_sync_errors": 0,
                    "last_auto_reconcile_at": prev_diag.get("last_auto_reconcile_at"),
                },
            )
            self._last_sync_success_mono = time.monotonic()

            snap = self.get_db_snapshot(
                include_hidden=include_hidden,
                include_deleted=include_deleted,
                auto_sync_if_empty=False,
                now=now,
            )

            # Update per-device & mode drift streaks (respecting post-write grace period)
            in_grace = self._in_write_grace_period()
            drifting_macs = {d["mac"] for d in snap["discrepancies"] if d["mac"] != "ROUTER"}
            grace_macs = set(drifting_macs) if in_grace else set()
            streaks = self.repo.update_drift_streaks(drifting_macs, grace_macs=grace_macs)

            has_mode_drift = any(d["type"] == "filter_mode_mismatch" for d in snap["discrepancies"])
            if has_mode_drift:
                if not in_grace:
                    self._mode_drift_streak += 1
            else:
                self._mode_drift_streak = 0

            auto_reconciled = 0
            if allow_auto_reconcile and self.auto_reconcile_enabled and snap["discrepancies"]:
                auto_reconciled = self._auto_reconcile_if_needed(
                    snap=snap,
                    streaks=streaks,
                    include_hidden=include_hidden,
                    include_deleted=include_deleted,
                )
                if auto_reconciled > 0:
                    snap = self.get_db_snapshot(
                        include_hidden=include_hidden,
                        include_deleted=include_deleted,
                        auto_sync_if_empty=False,
                    )

            return {
                "ok": True,
                "coalesced": False,
                "new_pending_count": len(sync_info["newly_pending_macs"]),
                "new_pending_macs": sync_info["newly_pending_macs"],
                "expired_revoked": revoked,
                "auto_reconciled_count": auto_reconciled,
                "discrepancy_count": snap["discrepancy_count"],
                "snapshot": snap,
            }

    def _auto_reconcile_if_needed(
        self,
        *,
        snap: dict[str, Any],
        streaks: dict[str, int],
        include_hidden: bool,
        include_deleted: bool,
    ) -> int:
        """Self-heal persistent DB -> Router drift with strict safety guards & circuit breaker."""
        if self.is_pairing_active or self._pairing_restore_pending or self._in_write_grace_period():
            return 0
        if self._auto_reconcile_consecutive_failures >= 3:
            return 0
        if (
            self.auto_reconcile_cooldown_seconds > 0
            and self._last_auto_reconcile_mono > 0
            and (time.monotonic() - self._last_auto_reconcile_mono) < self.auto_reconcile_cooldown_seconds
        ):
            return 0

        db_devices = self.repo.list_all()
        discrepancies = snap["discrepancies"]

        # Circuit breaker: abort auto-push if too many managed devices drifted simultaneously (e.g. factory reset)
        managed_count = sum(1 for r in db_devices.values() if (r.get("management_status") or "pending") == "managed")
        managed_drifts = sum(
            1 for d in discrepancies if d["type"] in ("missing_on_router", "unexpected_on_router")
        )
        if managed_count >= 4 and (managed_drifts / managed_count) > self.auto_reconcile_max_ratio:
            self._last_auto_reconcile_mono = time.monotonic()
            self.repo.record_operation(
                action="auto_reconcile",
                summary=(
                    f"Ngắt mạch tự đồng bộ: {managed_drifts}/{managed_count} thiết bị quản lý bị lệch cùng lúc "
                    "— vui lòng kiểm tra và xác nhận thủ công"
                ),
                target_mac="ROUTER",
                actor="reconciler_24x7",
                detail={"managed_drifts": managed_drifts, "managed_count": managed_count, "circuit_breaker": True},
                status="error",
            )
            return 0

        eligible_add: list[dict[str, Any]] = []
        eligible_remove: list[dict[str, Any]] = []
        fix_mode = False

        for d in discrepancies:
            dtype = d["type"]
            mac = d["mac"]
            if dtype == "filter_mode_mismatch":
                if self._get_desired_filter_mode() == "whitelist" and self._mode_drift_streak >= self.auto_reconcile_min_streak:
                    fix_mode = True
                continue

            row = db_devices.get(mac)
            if not row:
                continue
            streak = streaks.get(mac, int(row.get("drift_streak") or 0))
            sync_st = str(row.get("sync_status") or "synced")
            ready = (streak >= self.auto_reconcile_min_streak) or (sync_st in ("pending_push", "push_failed"))
            if not ready:
                continue

            if dtype == "missing_on_router":
                eligible_add.append(d)
            elif dtype == "unexpected_on_router":
                eligible_remove.append(d)
            elif dtype == "unmanaged_whitelisted" and (row.get("management_status") == "deleted"):
                # Safe to clean up MACs explicitly deleted in DB; leave 'pending' MACs for Admin confirmation
                eligible_remove.append(d)

        if not eligible_add and not eligible_remove and not fix_mode:
            return 0

        self._last_auto_reconcile_mono = time.monotonic()
        resolved = 0
        errors: list[str] = []

        # 1. Add missing allowed MACs first so Whitelist is never emptied
        for d in eligible_add:
            m = d["mac"]
            try:
                res = self._apply_whitelist_membership(m, allow=True, name=d["display_name"])
                if res.get("ok"):
                    self.repo.upsert_managed_device(
                        m,
                        management_status="managed",
                        desired_allowed=True,
                        router_whitelisted=True,
                        sync_status="synced",
                        sync_error="",
                        drift_streak=0,
                    )
                    resolved += 1
                else:
                    msg = str(res.get("msg") or "lỗi tự cấp phép")
                    self.repo.set_sync_status(m, "push_failed", msg)
                    errors.append(f"{m}: {msg}")
            except Exception as e:
                self.repo.set_sync_status(m, "push_failed", str(e))
                errors.append(f"{m}: {e}")

        # 2. Remove unexpected / deleted MACs safely
        for d in eligible_remove:
            m = d["mac"]
            row = db_devices.get(m)
            mgmt = (row.get("management_status") if row else "managed") or "managed"
            try:
                res = self._apply_whitelist_membership(m, allow=False)
                if res.get("ok"):
                    self.repo.upsert_managed_device(
                        m,
                        management_status=mgmt,
                        router_whitelisted=False,
                        sync_status="synced",
                        sync_error="",
                        drift_streak=0,
                    )
                    resolved += 1
                else:
                    msg = str(res.get("msg") or "lỗi tự gỡ Whitelist")
                    self.repo.set_sync_status(m, "push_failed", msg)
                    errors.append(f"{m}: {msg}")
            except Exception as e:
                self.repo.set_sync_status(m, "push_failed", str(e))
                errors.append(f"{m}: {e}")

        # 3. Restore Whitelist filter mode if router drifted off Whitelist (only when >= 1 MAC is whitelisted)
        if fix_mode:
            try:
                current_wl = self._read_whitelist_macs_checked()
                if current_wl:
                    self._call_checked("xqnetwork/set_wifi_macfilter", params={"enable": "1", "model": "1"})
                    self._last_write_mono = time.monotonic()
                    self._pace(1.0)
                    wf_check = self._call_checked("xqnetwork/wifi_macfilter_info")
                    wf_en = str(wf_check.get("enable", 0)) == "1" or wf_check.get("enable") is True
                    wf_m = int(wf_check.get("model", 0))
                    if wf_en and wf_m == 1:
                        diag = self.repo.get_json_state(ROUTER_DIAG_KEY) or {}
                        diag["wifi_filter_enabled"] = True
                        diag["wifi_filter_mode"] = 1
                        diag["is_whitelist_mode"] = True
                        self.repo.set_json_state(ROUTER_DIAG_KEY, diag)
                        self._mode_drift_streak = 0
                        resolved += 1
                    else:
                        errors.append("ROUTER: xác minh bật lại Whitelist chưa khớp")
            except Exception as e:
                errors.append(f"ROUTER: {e}")

        if errors:
            self._auto_reconcile_consecutive_failures += 1
        else:
            self._auto_reconcile_consecutive_failures = 0

        if resolved > 0 or errors:
            now_iso = datetime.now(timezone.utc).isoformat()
            diag = self.repo.get_json_state(ROUTER_DIAG_KEY) or {}
            diag["last_auto_reconcile_at"] = now_iso
            self.repo.set_json_state(ROUTER_DIAG_KEY, diag)
            self.repo.record_operation(
                action="auto_reconcile",
                summary=f"Tự động đồng bộ DB → Router: xử lý {resolved} sai lệch"
                + (f" ({len(errors)} lỗi)" if errors else ""),
                target_mac="ROUTER",
                actor="reconciler_24x7",
                detail={"resolved": resolved, "errors": errors},
                status="error" if errors else "ok",
            )

        return resolved

    async def get_db_snapshot_async(self, **kwargs: Any) -> dict[str, Any]:
        return await asyncio.to_thread(self.get_db_snapshot, **kwargs)

    async def sync_from_router_async(self, **kwargs: Any) -> dict[str, Any]:
        return await asyncio.to_thread(self.sync_from_router, **kwargs)

    # Backward-compatible alias for BackgroundPoller
    async def load_snapshot_async(self, sync_db: bool = True, poll_interval_seconds: int = 15, **kwargs: Any) -> dict[str, Any]:
        if sync_db:
            res = await self.sync_from_router_async(poll_interval_seconds=poll_interval_seconds, **kwargs)
            return res["snapshot"]
        return await self.get_db_snapshot_async(**kwargs)

    # ---------------- Rescan & Reconcile Discrepancies ----------------
    def rescan_router(self, actor: str = "admin") -> dict[str, Any]:
        res = self.sync_from_router(poll_interval_seconds=0, force=True)
        snap = res["snapshot"]
        self.repo.record_operation(
            action="rescan",
            summary=f"Quét lại Router: {len(snap['devices'])} thiết bị ({res['new_pending_count']} MAC mới, {snap['discrepancy_count']} sai lệch)",
            actor=actor,
            detail={
                "total": len(snap["devices"]),
                "new_pending": res["new_pending_count"],
                "discrepancies": snap["discrepancy_count"],
            },
        )
        return res

    def reconcile_discrepancies(
        self,
        strategy: str,
        mac: str | None = None,
        actor: str = "admin",
    ) -> dict[str, Any]:
        """Resolve drift between SQLite DB and Router AX3000 in either direction (serialized under Router lock)."""
        target_mac = parse_and_format_mac(mac) if mac else None
        if mac and not target_mac:
            return {"ok": False, "msg": "Địa chỉ MAC không hợp lệ."}

        with self._router_lock:
            snap = self.get_db_snapshot(auto_sync_if_empty=False)
            discrepancies = snap["discrepancies"]
            if target_mac:
                discrepancies = [d for d in discrepancies if d["mac"] == target_mac]

            if not discrepancies:
                return {"ok": True, "resolved_count": 0, "message": "DB và Router đã đồng bộ khớp 100%.", "snapshot": snap}

            resolved = 0
            errors: list[str] = []

            if strategy == "push_db_to_router":
                # 1. Push missing allowed devices FIRST so Whitelist is never emptied
                for d in discrepancies:
                    if d["type"] == "missing_on_router":
                        m = d["mac"]
                        try:
                            r = self._apply_whitelist_membership(m, allow=True, name=d["display_name"])
                            if r.get("ok"):
                                self.repo.upsert_managed_device(
                                    m,
                                    management_status="managed",
                                    desired_allowed=True,
                                    router_whitelisted=True,
                                    sync_status="synced",
                                    sync_error="",
                                    drift_streak=0,
                                )
                                resolved += 1
                            else:
                                err = str(r.get("msg") or "lỗi thêm Whitelist")
                                self.repo.set_sync_status(m, "push_failed", err)
                                errors.append(f"{m}: {err}")
                        except Exception as e:
                            self.repo.set_sync_status(m, "push_failed", str(e))
                            errors.append(f"{m}: {e}")

                # 2. Remove unexpected / unmanaged whitelisted MACs from Router Whitelist safely
                for d in discrepancies:
                    if d["type"] in ("unexpected_on_router", "unmanaged_whitelisted"):
                        m = d["mac"]
                        try:
                            r = self._apply_whitelist_membership(m, allow=False)
                            if r.get("ok"):
                                row = self.repo.get(m)
                                self.repo.upsert_managed_device(
                                    m,
                                    management_status=(row.get("management_status") if row else "pending") or "pending",
                                    router_whitelisted=False,
                                    sync_status="synced",
                                    sync_error="",
                                    drift_streak=0,
                                )
                                resolved += 1
                            else:
                                err = str(r.get("msg") or "lỗi gỡ Whitelist")
                                self.repo.set_sync_status(m, "push_failed", err)
                                errors.append(f"{m}: {err}")
                        except Exception as e:
                            self.repo.set_sync_status(m, "push_failed", str(e))
                            errors.append(f"{m}: {e}")

                # 3. Enable Whitelist mode if router had drifted off Whitelist
                if any(d["type"] == "filter_mode_mismatch" for d in discrepancies):
                    try:
                        current_wl = self._read_whitelist_macs_checked()
                        if current_wl:
                            self._call_checked("xqnetwork/set_wifi_macfilter", params={"enable": "1", "model": "1"})
                            self._last_write_mono = time.monotonic()
                            self._mode_drift_streak = 0
                            resolved += 1
                        else:
                            errors.append("Không bật lại được Whitelist vì danh sách Whitelist đang rỗng")
                    except Exception as e:
                        errors.append(f"Không bật lại được chế độ Whitelist trên Router: {e}")

                self._auto_reconcile_consecutive_failures = 0
                self.repo.record_operation(
                    action="reconcile_push_db",
                    summary=f"Đẩy cấu hình DB → Router: xử lý {resolved} sai lệch"
                    + (f" ({len(errors)} lỗi)" if errors else ""),
                    target_mac=target_mac or "ROUTER",
                    actor=actor,
                    detail={"resolved": resolved, "errors": errors},
                    status="error" if errors else "ok",
                )
            elif strategy == "pull_router_to_db":
                for d in discrepancies:
                    m = d["mac"]
                    if d["type"] == "unmanaged_whitelisted":
                        self.repo.upsert_managed_device(
                            m,
                            management_status="managed",
                            desired_allowed=True,
                            router_whitelisted=True,
                            sync_status="synced",
                            sync_error="",
                            drift_streak=0,
                        )
                        resolved += 1
                    elif d["type"] == "unexpected_on_router":
                        self.repo.upsert_managed_device(
                            m,
                            management_status="managed",
                            desired_allowed=True,
                            router_whitelisted=True,
                            access_expires_at=None,
                            sync_status="synced",
                            sync_error="",
                            drift_streak=0,
                        )
                        resolved += 1
                    elif d["type"] == "missing_on_router":
                        self.repo.upsert_managed_device(
                            m,
                            management_status="managed",
                            desired_allowed=False,
                            router_whitelisted=False,
                            access_expires_at=None,
                            sync_status="synced",
                            sync_error="",
                            drift_streak=0,
                        )
                        resolved += 1
                    elif d["type"] == "filter_mode_mismatch":
                        diag = self.repo.get_json_state(ROUTER_DIAG_KEY) or {}
                        self._set_desired_filter_mode("whitelist" if diag.get("is_whitelist_mode") else "blacklist")
                        self._mode_drift_streak = 0
                        resolved += 1

                self._auto_reconcile_consecutive_failures = 0
                self.repo.record_operation(
                    action="reconcile_pull_router",
                    summary=f"Cập nhật DB ← Router: đồng bộ {resolved} thiết bị theo trạng thái Router",
                    target_mac=target_mac or "ROUTER",
                    actor=actor,
                    detail={"resolved": resolved},
                )
            else:
                return {"ok": False, "msg": "Chiến lược đồng bộ không hợp lệ."}

            fresh = self.sync_from_router(poll_interval_seconds=0, force=True, allow_auto_reconcile=False)
            return {
                "ok": len(errors) == 0,
                "resolved_count": resolved,
                "errors": errors,
                "message": (
                    f"Đã đồng bộ xử lý {resolved} mục sai lệch."
                    if not errors
                    else f"Đã xử lý {resolved} mục, còn lỗi: {'; '.join(errors)}"
                ),
                "snapshot": fresh["snapshot"],
            }

    # ---------------- Managed & Pending Operations ----------------
    def _sync_router_name_if_changed(self, mac: str, effective_name: str, existing: dict[str, Any] | None) -> None:
        if not effective_name or effective_name == mac:
            return
        prev_rname = str(existing.get("router_name") or "").strip() if existing else ""
        if prev_rname == effective_name:
            return
        self._pace(0.8)
        try:
            self.router.call("xqnetwork/edit_device", params={"mac": mac, "name": effective_name}, post=True)
            self._last_write_mono = time.monotonic()
        except Exception as e:
            logger.warning("Optional router rename for %s skipped: %s", mac, e)

    def manage_device(
        self,
        mac: str,
        name: str | None = None,
        allow_mode: str = "permanent",
        duration_minutes: int | None = None,
        notes: str | None = None,
        actor: str = "admin",
    ) -> dict[str, Any]:
        m = parse_and_format_mac(mac)
        if not m:
            return {"ok": False, "code": -1, "msg": "Địa chỉ MAC không hợp lệ (cần đúng 12 ký tự hex)."}

        with self._router_lock:
            existing = self.repo.get(m)
            effective_name = (name or "").strip() or (
                (existing.get("custom_name") or existing.get("router_name") or existing.get("origin_name"))
                if existing
                else ""
            ) or m
            was_blacklisted = bool(existing and int(existing.get("router_blocked") or 0) == 1)

            if allow_mode == "timed":
                mins = max(1, int(duration_minutes or 120))
                expires_at = (datetime.now(timezone.utc) + timedelta(minutes=mins)).isoformat()
                res = self._apply_whitelist_membership(
                    m,
                    allow=True,
                    name=effective_name,
                    remove_blacklist_if_blocked=was_blacklisted,
                )
                if not res.get("ok"):
                    return {"ok": False, "code": res.get("code", -1), "msg": str(res.get("msg") or "Lỗi cấp phép router.")}
                self.repo.upsert_managed_device(
                    m,
                    management_status="managed",
                    custom_name=effective_name,
                    notes=notes,
                    desired_allowed=True,
                    access_expires_at=expires_at,
                    router_whitelisted=True,
                    router_blocked=False,
                    sync_status="synced",
                    sync_error="",
                    drift_streak=0,
                )
                if name and name.strip():
                    self._sync_router_name_if_changed(m, effective_name, existing)
                self.repo.record_event(
                    m,
                    "timed_whitelist_granted",
                    {"name": effective_name, "duration_minutes": mins, "expires_at": expires_at},
                    actor=actor,
                )
                with self._pairing_lock:
                    self._pairing_baseline_macs.add(m)
                    self._pairing_candidates_cache = [c for c in self._pairing_candidates_cache if c["mac"] != m]
                self.repo.record_operation(
                    action="approve_managed",
                    summary=f"Thêm vào quản lý & cấp phép {mins} phút: {effective_name}",
                    target_mac=m,
                    target_name=effective_name,
                    actor=actor,
                    detail={"allow_mode": "timed", "duration_minutes": mins, "expires_at": expires_at},
                )
                return {
                    "ok": True,
                    "mac": m,
                    "management_status": "managed",
                    "access_expires_at": expires_at,
                    "message": f"Đã thêm {effective_name} vào quản lý (cho phép {mins} phút).",
                }

            if allow_mode == "permanent":
                res = self._apply_whitelist_membership(
                    m,
                    allow=True,
                    name=effective_name,
                    remove_blacklist_if_blocked=was_blacklisted,
                )
                if not res.get("ok"):
                    return {"ok": False, "code": res.get("code", -1), "msg": str(res.get("msg") or "Lỗi cấp phép router.")}
                self.repo.upsert_managed_device(
                    m,
                    management_status="managed",
                    custom_name=effective_name,
                    notes=notes,
                    desired_allowed=True,
                    access_expires_at=None,
                    router_whitelisted=True,
                    router_blocked=False,
                    sync_status="synced",
                    sync_error="",
                    drift_streak=0,
                )
                if name and name.strip():
                    self._sync_router_name_if_changed(m, effective_name, existing)
                self.repo.record_event(m, "managed_approved", {"name": effective_name, "mode": "permanent"}, actor=actor)
                with self._pairing_lock:
                    self._pairing_baseline_macs.add(m)
                    self._pairing_candidates_cache = [c for c in self._pairing_candidates_cache if c["mac"] != m]
                self.repo.record_operation(
                    action="approve_managed",
                    summary=f"Thêm vào quản lý (cho phép vĩnh viễn): {effective_name}",
                    target_mac=m,
                    target_name=effective_name,
                    actor=actor,
                    detail={"allow_mode": "permanent"},
                )
                return {
                    "ok": True,
                    "mac": m,
                    "management_status": "managed",
                    "access_expires_at": None,
                    "message": f"Đã thêm {effective_name} vào quản lý (cho phép vĩnh viễn).",
                }

            revoke_res = self._revoke_router_access(m, effective_name)
            if not revoke_res["ok"]:
                return revoke_res
            self.repo.upsert_managed_device(
                m,
                management_status="managed",
                custom_name=effective_name,
                notes=notes,
                desired_allowed=False,
                access_expires_at=None,
                router_whitelisted=bool(revoke_res.get("verified_whitelisted", False)),
                router_blocked=bool(revoke_res.get("router_blocked", False)),
                sync_status="synced",
                sync_error="",
                drift_streak=0,
            )
            if name and name.strip():
                self._sync_router_name_if_changed(m, effective_name, existing)
            self.repo.record_event(m, "managed_approved", {"name": effective_name, "mode": "blocked"}, actor=actor)
            self.repo.record_operation(
                action="approve_managed",
                summary=f"Thêm vào quản lý (trạng thái chặn): {effective_name}",
                target_mac=m,
                target_name=effective_name,
                actor=actor,
                detail={"allow_mode": "blocked"},
            )
            return {
                "ok": True,
                "mac": m,
                "management_status": "managed",
                "access_expires_at": None,
                "message": f"Đã đưa {effective_name} vào quản lý (trạng thái chặn).",
            }

    def _revoke_router_access(self, mac: str, display_name: str) -> dict[str, Any]:
        with self._router_lock:
            wf = self._call_checked("xqnetwork/wifi_macfilter_info")
            raw_model = wf.get("model")
            if raw_model is None or not str(raw_model).isdigit():
                raise RouterError(
                    "Không đọc được chế độ bộ lọc MAC của Router",
                    code=-2,
                    endpoint="xqnetwork/wifi_macfilter_info",
                    transient=True,
                )
            wf_model = int(raw_model)
            wf_enable = str(wf.get("enable", 0)) == "1" or wf.get("enable") is True

            # Never silently switch Router from Whitelist to Blacklist!
            if wf_model == 1:
                wl_res = self._apply_whitelist_membership(mac, allow=False)
                if not wl_res.get("ok"):
                    return wl_res
                return {"ok": True, "router_blocked": False, "verified_whitelisted": False}

            # Router is genuinely in Blacklist mode (model == 0): also ensure MAC is not left in Whitelist
            if not wf_enable:
                self._call_checked("xqnetwork/set_wifi_macfilter", params={"enable": "1", "model": "0"})
                self._pace(1.0)
            self._call_checked(
                "xqnetwork/edit_device",
                params={"mac": mac, "model": "0", "option": "0", "name": display_name},
            )
            self._last_write_mono = time.monotonic()
            # Ensure Whitelist does not retain the blocked MAC either (safe if >1 entry)
            wl_after = False
            try:
                wl_macs = self._read_whitelist_macs_checked()
                if mac in wl_macs and len(wl_macs) > 1:
                    self._pace(0.8)
                    wl_res = self._apply_whitelist_membership(mac, allow=False)
                    wl_after = bool(wl_res.get("verified_whitelisted", False))
                else:
                    wl_after = mac in wl_macs
            except Exception:
                pass
            return {"ok": True, "router_blocked": True, "verified_whitelisted": wl_after}

    def set_access_policy(
        self,
        mac: str,
        mode: str,
        duration_minutes: int | None = None,
        extend: bool = False,
        actor: str = "admin",
    ) -> dict[str, Any]:
        m = parse_and_format_mac(mac)
        if not m:
            return {"ok": False, "code": -1, "msg": "Địa chỉ MAC không hợp lệ."}

        with self._router_lock:
            existing = self.repo.get(m)
            display_name = (
                (existing.get("custom_name") or existing.get("router_name") or existing.get("origin_name"))
                if existing
                else ""
            ) or m
            was_blacklisted = bool(existing and int(existing.get("router_blocked") or 0) == 1)

            if mode == "timed":
                mins = max(1, int(duration_minutes or 120))
                base = datetime.now(timezone.utc)
                if extend and existing and existing.get("access_expires_at"):
                    prev_exp = _parse_iso_utc(str(existing["access_expires_at"]))
                    if prev_exp and prev_exp > base:
                        base = prev_exp
                expires_at = (base + timedelta(minutes=mins)).isoformat()
                res = self._apply_whitelist_membership(
                    m,
                    allow=True,
                    name=display_name,
                    remove_blacklist_if_blocked=was_blacklisted,
                )
                if not res.get("ok"):
                    return {"ok": False, "code": res.get("code", -1), "msg": str(res.get("msg") or "Lỗi cấp phép trên router.")}
                self.repo.upsert_managed_device(
                    m,
                    management_status="managed",
                    desired_allowed=True,
                    access_expires_at=expires_at,
                    router_whitelisted=True,
                    router_blocked=False,
                    sync_status="synced",
                    sync_error="",
                    drift_streak=0,
                )
                ev = "timed_whitelist_extended" if extend else "timed_whitelist_granted"
                self.repo.record_event(
                    m,
                    ev,
                    {"name": display_name, "duration_minutes": mins, "expires_at": expires_at},
                    actor=actor,
                )
                self.repo.record_operation(
                    action="extend_access_timed" if extend else "set_access_timed",
                    summary=f"{'Gia hạn thêm' if extend else 'Cấp phép hẹn giờ'} {mins} phút cho {display_name}",
                    target_mac=m,
                    target_name=display_name,
                    actor=actor,
                    detail={"duration_minutes": mins, "expires_at": expires_at, "extend": extend},
                )
                return {
                    "ok": True,
                    "mac": m,
                    "mode": "timed",
                    "access_expires_at": expires_at,
                    "message": f"Đã {'gia hạn thêm' if extend else 'cấp phép'} {mins} phút cho {display_name}.",
                }

            if mode == "permanent":
                res = self._apply_whitelist_membership(
                    m,
                    allow=True,
                    name=display_name,
                    remove_blacklist_if_blocked=was_blacklisted,
                )
                if not res.get("ok"):
                    return {"ok": False, "code": res.get("code", -1), "msg": str(res.get("msg") or "Lỗi cấp phép trên router.")}
                self.repo.upsert_managed_device(
                    m,
                    management_status="managed",
                    desired_allowed=True,
                    access_expires_at=None,
                    router_whitelisted=True,
                    router_blocked=False,
                    sync_status="synced",
                    sync_error="",
                    drift_streak=0,
                )
                self.repo.record_event(m, "whitelisted", {"name": display_name, "mode": "permanent"}, actor=actor)
                self.repo.record_operation(
                    action="set_access_permanent",
                    summary=f"Cấp phép vĩnh viễn (Whitelist): {display_name}",
                    target_mac=m,
                    target_name=display_name,
                    actor=actor,
                )
                return {
                    "ok": True,
                    "mac": m,
                    "mode": "permanent",
                    "access_expires_at": None,
                    "message": f"Đã cho phép vĩnh viễn {display_name}.",
                }

            revoke_res = self._revoke_router_access(m, display_name)
            if not revoke_res["ok"]:
                return revoke_res
            self.repo.upsert_managed_device(
                m,
                management_status="managed",
                desired_allowed=False,
                access_expires_at=None,
                router_whitelisted=bool(revoke_res.get("verified_whitelisted", False)),
                router_blocked=bool(revoke_res.get("router_blocked", False)),
                sync_status="synced",
                sync_error="",
                drift_streak=0,
            )
            self.repo.record_event(m, "blocked", {"name": display_name}, actor=actor)
            self.repo.record_operation(
                action="block_device",
                summary=f"Chặn truy cập Wi-Fi: {display_name}",
                target_mac=m,
                target_name=display_name,
                actor=actor,
            )
            return {
                "ok": True,
                "mac": m,
                "mode": "blocked",
                "access_expires_at": None,
                "message": f"Đã chặn Wi-Fi của {display_name}.",
            }

    def delete_device(self, mac: str, actor: str = "admin") -> dict[str, Any]:
        m = parse_and_format_mac(mac) or normalize_mac(mac)
        with self._router_lock:
            existing = self.repo.get(m)
            display_name = (
                (existing.get("custom_name") or existing.get("router_name") or existing.get("origin_name"))
                if existing
                else ""
            ) or m

            wl_macs = self._read_whitelist_macs_checked()
            if m in wl_macs:
                if len(wl_macs) <= 1:
                    return {
                        "ok": False,
                        "code": -1,
                        "msg": "Không thể xóa thiết bị cuối cùng đang được cấp phép trong Whitelist.",
                    }
                res = self._apply_whitelist_membership(m, allow=False)
                if not res.get("ok"):
                    return {
                        "ok": False,
                        "code": res.get("code", -1),
                        "msg": str(res.get("msg") or "Không gỡ được khỏi Whitelist."),
                    }

            self.repo.upsert_managed_device(
                m,
                management_status="deleted",
                desired_allowed=False,
                access_expires_at=None,
                router_whitelisted=False,
                sync_status="synced",
                sync_error="",
                drift_streak=0,
            )
            self.repo.record_event(m, "device_deleted", {"name": display_name}, actor=actor)
            self.repo.record_operation(
                action="delete_device",
                summary=f"Xóa thiết bị khỏi danh sách: {display_name}",
                target_mac=m,
                target_name=display_name,
                actor=actor,
            )
            return {"ok": True, "mac": m, "message": f"Đã xóa {display_name} khỏi danh sách."}

    def restore_deleted(self, actor: str = "admin") -> dict[str, Any]:
        count = self.repo.restore_all_deleted()
        if count > 0:
            self.repo.record_operation(
                action="restore_deleted",
                summary=f"Khôi phục {count} thiết bị đã xóa về Hàng chờ",
                actor=actor,
                detail={"count": count},
            )
        return {"ok": True, "restored_count": count}

    # ---------------- Legacy / Mobile Compatible Methods ----------------
    def block_device(self, mac: str, blocked: bool, actor: str = "admin") -> dict[str, Any]:
        m = parse_and_format_mac(mac) or normalize_mac(mac)
        with self._router_lock:
            existing = self.repo.get(m)
            display_name = (
                (existing.get("custom_name") or existing.get("router_name") or existing.get("origin_name"))
                if existing
                else ""
            ) or m
            diag = self.repo.get_json_state(ROUTER_DIAG_KEY) or {}

            if blocked:
                if not diag.get("wifi_filter_enabled"):
                    self._call_checked("xqnetwork/set_wifi_macfilter", params={"enable": "1", "model": "0"})
                    self._pace(1.0)
                res = self._call_checked(
                    "xqnetwork/edit_device",
                    params={"mac": m, "model": "0", "option": "0", "name": display_name},
                )
                self._last_write_mono = time.monotonic()
                self.repo.upsert_managed_device(
                    m,
                    management_status=(existing.get("management_status") if existing else "managed") or "managed",
                    desired_allowed=False,
                    access_expires_at=None,
                    router_blocked=True,
                    sync_status="synced",
                    sync_error="",
                    drift_streak=0,
                )
                self.repo.record_event(m, "blocked", {"name": display_name}, actor=actor)
                self.repo.record_operation(
                    action="block_device",
                    summary=f"Chặn thiết bị: {display_name}",
                    target_mac=m,
                    target_name=display_name,
                    actor=actor,
                )
                return res

            res = self._call_checked("xqnetwork/edit_device", params={"mac": m, "model": "0", "option": "1"})
            self._last_write_mono = time.monotonic()
            if existing and int(existing.get("router_wan_blocked") or 0) == 1:
                self._pace(0.8)
                self._safe_call("xqsystem/set_mac_filter", params={"mac": m, "wan": "1"})
            self.repo.upsert_managed_device(
                m,
                management_status=(existing.get("management_status") if existing else "managed") or "managed",
                desired_allowed=True,
                router_blocked=False,
                sync_status="synced",
                sync_error="",
                drift_streak=0,
            )
            self.repo.record_event(m, "unblocked", {"name": display_name}, actor=actor)
            self.repo.record_operation(
                action="unblock_device",
                summary=f"Bỏ chặn thiết bị: {display_name}",
                target_mac=m,
                target_name=display_name,
                actor=actor,
            )
            return res

    def set_whitelist(self, mac: str, allowed: bool, name: str | None = None, actor: str = "admin") -> dict[str, Any]:
        m = parse_and_format_mac(mac)
        if not m:
            return {"code": -1, "msg": "Địa chỉ MAC không hợp lệ (cần đúng 12 ký tự hex)."}
        with self._router_lock:
            db_row = self.repo.get(m)
            display = (name or "").strip() or (
                (db_row.get("custom_name") or db_row.get("router_name") or db_row.get("origin_name")) if db_row else ""
            ) or m
            if allowed:
                res = self._apply_whitelist_membership(m, allow=True, name=display)
                if res.get("ok"):
                    self.repo.upsert_managed_device(
                        m,
                        management_status="managed",
                        custom_name=name.strip() if name and name.strip() else None,
                        desired_allowed=True,
                        access_expires_at=None,
                        router_whitelisted=True,
                        sync_status="synced",
                        sync_error="",
                        drift_streak=0,
                    )
                    self.repo.record_event(m, "whitelisted", {"name": display}, actor=actor)
                    self.repo.record_operation(
                        action="set_access_permanent",
                        summary=f"Cấp phép Whitelist: {display}",
                        target_mac=m,
                        target_name=display,
                        actor=actor,
                    )
                    return {"code": 0}
                return {"code": res.get("code", -1), "msg": res.get("msg", "Lỗi cấp phép Whitelist")}

            res = self._apply_whitelist_membership(m, allow=False)
            if res.get("ok"):
                self.repo.upsert_managed_device(
                    m,
                    management_status=(db_row.get("management_status") if db_row else "managed") or "managed",
                    desired_allowed=False,
                    access_expires_at=None,
                    router_whitelisted=False,
                    sync_status="synced",
                    sync_error="",
                    drift_streak=0,
                )
                self.repo.record_event(m, "unwhitelisted", {}, actor=actor)
                self.repo.record_operation(
                    action="block_device",
                    summary=f"Gỡ khỏi Whitelist: {display}",
                    target_mac=m,
                    target_name=display,
                    actor=actor,
                )
                return {"code": 0}
            return {"code": res.get("code", -1), "msg": res.get("msg", "Lỗi gỡ khỏi Whitelist")}

    def switch_filter_mode(self, mode: str, actor: str = "admin") -> dict[str, Any]:
        with self._router_lock:
            if mode == "blacklist":
                self.stop_pairing(restore_whitelist=False)
                res = self.router.call("xqnetwork/set_wifi_macfilter", params={"enable": "1", "model": "0"})
                if res.get("code") == 0:
                    self._last_write_mono = time.monotonic()
                    self._set_desired_filter_mode("blacklist")
                    self._mode_drift_streak = 0
                    self.repo.record_operation(
                        action="switch_filter_mode",
                        summary="Chuyển chế độ Router sang Blacklist",
                        target_mac="ROUTER",
                        actor=actor,
                        detail={"mode": "blacklist"},
                    )
                    self.sync_from_router(poll_interval_seconds=0, force=True, allow_auto_reconcile=False)
                return {
                    "ok": res.get("code") == 0,
                    "added_count": 0,
                    "message": "Đã chuyển sang chế độ Blacklist." if res.get("code") == 0 else str(res.get("msg") or "Lỗi chuyển chế độ"),
                }

            if mode != "whitelist":
                return {"ok": False, "added_count": 0, "message": "Chế độ không hợp lệ (chỉ chấp nhận blacklist hoặc whitelist)."}

            snap = self.sync_from_router(poll_interval_seconds=0, force=True, allow_auto_reconcile=False)["snapshot"]
            online = [d for d in snap["devices"] if d["online"]]
            existing = self._read_whitelist_macs_checked()
            to_add = [d for d in online if d["mac"] not in existing]

            if not existing and not to_add:
                return {
                    "ok": False,
                    "added_count": 0,
                    "message": "Không có thiết bị nào đang online hoặc trong Whitelist — đã hủy để tránh khóa mạng.",
                }

            for d in to_add:
                apply_res = self._apply_whitelist_membership(d["mac"], allow=True, name=d["display_name"])
                if apply_res.get("ok"):
                    self.repo.upsert_managed_device(
                        d["mac"],
                        management_status="managed",
                        desired_allowed=True,
                        router_whitelisted=True,
                        sync_status="synced",
                        sync_error="",
                        drift_streak=0,
                    )

            if not self._read_whitelist_macs_checked():
                return {
                    "ok": False,
                    "added_count": 0,
                    "message": "Không xác minh được danh sách Whitelist — đã hủy kích hoạt để đảm bảo an toàn.",
                }

            res = self.router.call("xqnetwork/set_wifi_macfilter", params={"enable": "1", "model": "1"})
            ok = res.get("code") == 0
            if ok:
                self._last_write_mono = time.monotonic()
                self._set_desired_filter_mode("whitelist")
                self._mode_drift_streak = 0
                self.repo.record_operation(
                    action="switch_filter_mode",
                    summary=f"Bật chế độ Whitelist (tự động thêm {len(to_add)} thiết bị online)",
                    target_mac="ROUTER",
                    actor=actor,
                    detail={"mode": "whitelist", "auto_added": len(to_add)},
                )
                self.sync_from_router(poll_interval_seconds=0, force=True, allow_auto_reconcile=False)
            return {
                "ok": ok,
                "added_count": len(to_add),
                "message": f"Đã bật Whitelist (tự động thêm {len(to_add)} thiết bị đang online)." if ok else str(res.get("msg") or "Lỗi bật Whitelist"),
            }

    def rename_device(self, mac: str, new_name: str, notes: str | None = None, actor: str = "admin") -> dict[str, Any]:
        m = parse_and_format_mac(mac) or normalize_mac(mac)
        clean = new_name.strip()
        if not clean:
            return {"code": -1, "msg": "Tên thiết bị không được để trống."}
        with self._router_lock:
            prev = self.repo.get(m)
            old_name = (prev.get("custom_name") or prev.get("router_name") or m) if prev else m
            res = self.router.call("xqnetwork/edit_device", params={"mac": m, "name": clean}, post=True)
            self._last_write_mono = time.monotonic()
            self.repo.set_custom_name(m, clean, notes=notes)
            self.repo.record_event(m, "renamed", {"old_name": old_name, "new_name": clean}, actor=actor)
            self.repo.record_operation(
                action="rename_device",
                summary=f"Đổi tên thiết bị: {old_name} → {clean}",
                target_mac=m,
                target_name=clean,
                actor=actor,
                detail={"old_name": old_name, "new_name": clean, "notes": notes},
            )
            return {"code": 0, "router_result": res}

    def unblock_all(self, actor: str = "admin") -> dict[str, Any]:
        snap = self.get_db_snapshot(auto_sync_if_empty=False)
        blocked = [d for d in snap["devices"] if d["wifi_blocked"] or d["wan_blocked"]]
        for d in blocked:
            self.block_device(d["mac"], blocked=False, actor=actor)
        return {"code": 0, "unblocked_count": len(blocked)}

    def clean_offline(self) -> dict[str, Any]:
        snap = self.get_db_snapshot(auto_sync_if_empty=False)
        to_hide = [d["mac"] for d in snap["devices"] if d["is_cleanable"]]
        count = self.repo.hide_macs(to_hide)
        return {"code": 0, "hidden_count": count}

    def restore_hidden(self) -> dict[str, Any]:
        count = self.repo.restore_all_hidden()
        return {"code": 0, "restored_count": count}

    # ---------------- Crash-Safe Server-side Pairing Mode ----------------
    def _persist_pairing_state(
        self,
        *,
        active: bool,
        expires_at: datetime | None,
        baseline: set[str],
        restore_pending: bool = False,
    ) -> None:
        if not active and not restore_pending:
            self.repo.delete_state(PAIRING_STATE_KEY)
            return
        self.repo.set_json_state(
            PAIRING_STATE_KEY,
            {
                "active": active,
                "expires_at": expires_at.isoformat() if expires_at else None,
                "baseline_macs": sorted(baseline),
                "restore_pending": restore_pending,
            },
        )

    def _schedule_pairing_timer_locked(self, delay_seconds: float) -> None:
        if self._pairing_timer:
            self._pairing_timer.cancel()
        safe_delay = max(1.0, float(delay_seconds))
        self._pairing_timer = threading.Timer(safe_delay, self._auto_close_pairing)
        self._pairing_timer.daemon = True
        self._pairing_timer.start()

    def cancel_pairing_timer(self) -> None:
        """Cancel in-memory timer on graceful shutdown WITHOUT erasing SQLite pairing_state_v1."""
        with self._pairing_lock:
            if self._pairing_timer:
                self._pairing_timer.cancel()
                self._pairing_timer = None

    def recover_pairing_on_startup(self) -> dict[str, Any]:
        """Recover persisted Pairing window after server restart/crash so Router is never left unlocked."""
        with self._router_lock:
            saved = self.repo.get_json_state(PAIRING_STATE_KEY)
            if not saved:
                return {"recovered": False}

            active = bool(saved.get("active"))
            restore_pending = bool(saved.get("restore_pending"))
            exp_dt = _parse_iso_utc(saved.get("expires_at"))
            baseline = extract_mac_set(saved.get("baseline_macs") or [])

            if not active and not restore_pending:
                self.repo.delete_state(PAIRING_STATE_KEY)
                return {"recovered": False}

            now = datetime.now(timezone.utc)
            if restore_pending or exp_dt is None or now >= exp_dt:
                with self._pairing_lock:
                    self._pairing_active = True
                    self._pairing_restore_pending = True
                    self._pairing_expires_at = exp_dt
                    self._pairing_baseline_macs = baseline
                logger.warning("Persisted Pairing Mode expired/pending during restart — re-locking Whitelist")
                res = self.stop_pairing(restore_whitelist=True, actor="startup_recovery")
                return {"recovered": True, "action": "relocked", "result": res}

            remaining = (exp_dt - now).total_seconds()
            with self._pairing_lock:
                self._pairing_active = True
                self._pairing_restore_pending = False
                self._pairing_expires_at = exp_dt
                self._pairing_baseline_macs = baseline
                self._schedule_pairing_timer_locked(remaining)
            logger.info("Restored active Pairing Mode from SQLite (%ds remaining)", int(remaining))
            return {"recovered": True, "action": "resumed", "remaining_seconds": int(remaining)}

    def _check_pairing_recovery_locked(self) -> None:
        """If Pairing expired or failed to lock earlier, retry closing it cleanly."""
        should_close = False
        with self._pairing_lock:
            if self._pairing_restore_pending:
                should_close = True
            elif self._pairing_active and self._pairing_expires_at and datetime.now(timezone.utc) >= self._pairing_expires_at:
                should_close = True
        if should_close:
            try:
                self.stop_pairing(restore_whitelist=True, actor="timer_24x7")
            except Exception as e:
                logger.warning("Retry closing Pairing Mode failed (will retry next cycle): %s", e)

    @property
    def is_pairing_active(self) -> bool:
        with self._pairing_lock:
            if self._pairing_restore_pending:
                return True
            if not self._pairing_active:
                return False
            if self._pairing_expires_at and datetime.now(timezone.utc) >= self._pairing_expires_at:
                return False
            return True

    def needs_pairing_close(self) -> bool:
        with self._pairing_lock:
            if self._pairing_restore_pending:
                return True
            return bool(
                self._pairing_active
                and self._pairing_expires_at
                and datetime.now(timezone.utc) >= self._pairing_expires_at
            )

    def get_pairing_status(self) -> dict[str, Any]:
        with self._pairing_lock:
            if not self._pairing_active or not self._pairing_expires_at:
                return {"active": False, "remaining_seconds": 0, "expires_at": None, "candidates": []}
            remaining = max(0, int((self._pairing_expires_at - datetime.now(timezone.utc)).total_seconds()))
            return {
                "active": remaining > 0,
                "remaining_seconds": remaining,
                "expires_at": self._pairing_expires_at.isoformat(),
            }

    def start_pairing(self, duration_seconds: int | None = None, actor: str = "admin") -> dict[str, Any]:
        dur = max(30, min(int(duration_seconds or self.pairing_duration_seconds), 900))
        with self._router_lock:
            baseline = self._read_whitelist_macs_checked()
            expires_at = datetime.now(timezone.utc) + timedelta(seconds=dur)

            # Set active state & persist BEFORE opening filter on Router so no gap exists for Poller
            with self._pairing_lock:
                self._pairing_active = True
                self._pairing_restore_pending = False
                self._pairing_baseline_macs = baseline
                self._pairing_candidates_cache = []
                self._pairing_candidates_ts = 0.0
                self._pairing_expires_at = expires_at
                self._persist_pairing_state(active=True, expires_at=expires_at, baseline=baseline, restore_pending=False)

            try:
                self._call_checked("xqnetwork/set_wifi_macfilter", params={"enable": "0", "model": "1"})
                self._last_write_mono = time.monotonic()
            except Exception as e:
                # Roll back pairing state cleanly if router call failed
                with self._pairing_lock:
                    self._pairing_active = False
                    self._pairing_restore_pending = False
                    self._pairing_expires_at = None
                    self._persist_pairing_state(active=False, expires_at=None, baseline=set())
                return {"ok": False, "msg": str(e) or "Không mở được chế độ ghép nối."}

            with self._pairing_lock:
                self._schedule_pairing_timer_locked(dur)

            self.repo.record_operation(
                action="pairing_start",
                summary=f"Mở cửa ghép nối thiết bị mới ({dur // 60} phút)",
                target_mac="ROUTER",
                actor=actor,
                detail={"duration_seconds": dur},
            )
            return {"ok": True, **self.get_pairing_status()}

    def _auto_close_pairing(self) -> None:
        try:
            res = self.stop_pairing(restore_whitelist=True, actor="timer_24x7")
            if not res.get("ok"):
                logger.warning("Auto-close Pairing did not confirm lock yet; Poller will keep retrying: %s", res.get("msg"))
        except Exception as e:
            logger.warning("Auto-close Pairing exception (Poller will retry): %s", e)

    def stop_pairing(self, restore_whitelist: bool = True, actor: str = "admin") -> dict[str, Any]:
        with self._router_lock:
            with self._pairing_lock:
                was_active = self._pairing_active or self._pairing_restore_pending
                baseline = set(self._pairing_baseline_macs)
                exp_dt = self._pairing_expires_at
                if self._pairing_timer:
                    self._pairing_timer.cancel()
                    self._pairing_timer = None

            if restore_whitelist and was_active:
                try:
                    self._call_checked("xqnetwork/set_wifi_macfilter", params={"enable": "1", "model": "1"})
                    self._last_write_mono = time.monotonic()
                    self._pace(1.0)
                    wf = self._call_checked("xqnetwork/wifi_macfilter_info")
                    wf_en = str(wf.get("enable", 0)) == "1" or wf.get("enable") is True
                    wf_model = int(wf.get("model", 0))
                    if not (wf_en and wf_model == 1):
                        raise RouterError(
                            "Xác minh khóa lại Whitelist chưa khớp (enable/model)",
                            code=-1,
                            endpoint="xqnetwork/wifi_macfilter_info",
                            transient=True,
                        )
                except Exception as e:
                    # Keep restore_pending=True in RAM & SQLite so Poller retries until locked!
                    with self._pairing_lock:
                        self._pairing_active = True
                        self._pairing_restore_pending = True
                        self._persist_pairing_state(
                            active=True,
                            expires_at=exp_dt,
                            baseline=baseline,
                            restore_pending=True,
                        )
                    logger.warning("Failed to re-lock Whitelist when stopping Pairing: %s", e)
                    return {
                        "ok": False,
                        "active": True,
                        "restore_pending": True,
                        "remaining_seconds": 0,
                        "msg": f"Chưa khóa lại được Whitelist trên Router (hệ thống sẽ tự thử lại): {e}",
                    }

                diag = self.repo.get_json_state(ROUTER_DIAG_KEY) or {}
                diag["wifi_filter_enabled"] = True
                diag["wifi_filter_mode"] = 1
                diag["is_whitelist_mode"] = True
                self.repo.set_json_state(ROUTER_DIAG_KEY, diag)
                self._mode_drift_streak = 0
                op_action = "startup_recovery" if actor == "startup_recovery" else "pairing_stop"
                op_summary = (
                    "Tự động khóa lại Whitelist sau khi khởi động lại (Pairing hết hạn)"
                    if actor == "startup_recovery"
                    else "Đóng cửa ghép nối — khóa lại Whitelist"
                )
                self.repo.record_operation(
                    action=op_action,
                    summary=op_summary,
                    target_mac="ROUTER",
                    actor=actor,
                )

            # Clear pairing state ONLY AFTER Router Whitelist lock is verified (or restore_whitelist=False)
            with self._pairing_lock:
                self._pairing_active = False
                self._pairing_restore_pending = False
                self._pairing_expires_at = None
                self._pairing_candidates_cache = []
                self._pairing_candidates_ts = 0.0
                self._persist_pairing_state(active=False, expires_at=None, baseline=set())

            return {"ok": True, "active": False, "remaining_seconds": 0}

    def pairing_candidates(self, force: bool = False) -> list[dict[str, Any]]:
        """Throttled single-call candidate scanner (1 router call / 4s max) to avoid overloading AX3000 LuCI."""
        now_mono = time.monotonic()
        if not force and (now_mono - self._pairing_candidates_ts) < 4.0:
            return list(self._pairing_candidates_cache)

        if not self._pairing_scan_lock.acquire(blocking=False):
            return list(self._pairing_candidates_cache)

        try:
            with self._pairing_lock:
                existing = set(self._pairing_baseline_macs)
            with self._router_lock:
                dl = self._call_checked("misystem/devicelist")
            out: list[dict[str, Any]] = []
            for raw in dl.get("list") or []:
                if not isinstance(raw, dict):
                    continue
                if raw.get("online") not in (1, "1", True):
                    continue
                mac = normalize_mac(raw.get("mac"))
                if not mac or mac in existing:
                    continue
                ips = [str(ip.get("ip")) for ip in (raw.get("ip") or []) if isinstance(ip, dict) and ip.get("ip")]
                name = str(raw.get("name") or "").strip()
                oname = str(raw.get("oname") or "").strip()
                out.append(
                    {
                        "mac": mac,
                        "name": name,
                        "origin_name": oname,
                        "display_name": name or oname or mac,
                        "ips": ips,
                        "is_randomized_mac": is_locally_administered_mac(mac),
                    }
                )
            with self._pairing_lock:
                self._pairing_candidates_cache = out
                self._pairing_candidates_ts = time.monotonic()
            return list(out)
        finally:
            self._pairing_scan_lock.release()

"""SQLite DB-First Xiaomi AX3000 device controller with background Router sync, drift detection & operation logs."""
from __future__ import annotations

import asyncio
import logging
import re
import threading
from datetime import datetime, timedelta, timezone
from typing import Any

from app.db.repositories import DeviceRepository
from app.services.router_client import RouterClient

logger = logging.getLogger("mirouter.devices")
HEX_NON_RE = re.compile(r"[^0-9a-fA-F]")
ROUTER_DIAG_KEY = "router_diagnostics_cache_v2"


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


class DeviceService:
    """DB-first device manager: instant SQLite reads, background Router sync, drift detection & audit logs."""

    def __init__(
        self,
        router: RouterClient,
        repo: DeviceRepository,
        pairing_duration_seconds: int = 300,
    ) -> None:
        self.router = router
        self.repo = repo
        self.pairing_duration_seconds = pairing_duration_seconds

        self._pairing_lock = threading.Lock()
        self._pairing_active = False
        self._pairing_expires_at: datetime | None = None
        self._pairing_baseline_macs: set[str] = set()
        self._pairing_timer: threading.Timer | None = None
        self._pairing_scan_lock = threading.Lock()
        self._pairing_candidates_cache: list[dict[str, Any]] = []
        self._pairing_candidates_ts: float = 0.0
        self._expire_lock = threading.Lock()
        self._sync_lock = threading.Lock()

    def _safe_call(self, ep: str, params: dict[str, Any] | None = None) -> dict[str, Any]:
        try:
            return self.router.call(ep, params=params)
        except Exception:
            return {"code": -1}

    def fetch_raw_router_state(self) -> tuple[dict[str, Any], dict[str, Any], dict[str, Any], dict[str, Any], dict[str, Any]]:
        dl = self.router.call("misystem/devicelist")
        wf = self.router.call("xqnetwork/wifi_macfilter_info")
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

        with self._expire_lock:
            expired_rows = self.repo.list_expired_timed_devices(now_iso)
            if not expired_rows:
                return revoked

            try:
                wf = self.router.call("xqnetwork/wifi_macfilter_info")
                wf_model = int(wf.get("model", 0))
                wf_enable = str(wf.get("enable", 0)) == "1" or wf.get("enable") is True
                wl_info = self.router.call("xqnetwork/wifi_macfilter_info", params={"model": "1"})
                wl_macs = extract_mac_set(wl_info.get("macfilter"))
            except Exception as e:
                logger.warning("Cannot enforce timed expiration right now (router unreachable): %s", e)
                return revoked

            for row in expired_rows:
                mac = str(row["mac"]).upper()
                name = row.get("custom_name") or row.get("router_name") or row.get("origin_name") or mac
                try:
                    router_wl_after = 1 if mac in wl_macs else 0
                    router_blk_after = int(row.get("router_blocked") or 0)
                    if mac in wl_macs and len(wl_macs) > 1:
                        self.router.call("xqnetwork/edit_device", params={"mac": mac, "model": "1", "option": "1"})
                        wl_macs.discard(mac)
                        router_wl_after = 0
                    elif wf_model == 0:
                        if not wf_enable:
                            self.router.call("xqnetwork/set_wifi_macfilter", params={"enable": "1", "model": "0"})
                            wf_enable = True
                        self.router.call(
                            "xqnetwork/edit_device",
                            params={"mac": mac, "model": "0", "option": "0", "name": name},
                        )
                        router_blk_after = 1

                    self.repo.upsert_managed_device(
                        mac,
                        management_status=row.get("management_status") or "managed",
                        desired_allowed=False,
                        access_expires_at=None,
                        router_whitelisted=bool(router_wl_after),
                        router_blocked=bool(router_blk_after),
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
                    logger.warning("Failed to revoke expired MAC %s: %s", mac, e)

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

        is_wl = bool(diag.get("is_whitelist_mode"))
        if not is_wl and not self.is_pairing_active:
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
                # Pending or Deleted in DB, yet currently whitelisted on Router!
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
                return self.sync_from_router(poll_interval_seconds=0, include_hidden=include_hidden, include_deleted=include_deleted)["snapshot"]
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

    # ---------------- Router Sync -> SQLite Cache ----------------
    def sync_from_router(
        self,
        poll_interval_seconds: int = 15,
        include_hidden: bool = False,
        include_deleted: bool = False,
    ) -> dict[str, Any]:
        """Pull fresh live state from Xiaomi AX3000, update SQLite cache, enforce expired timers & detect drift."""
        with self._sync_lock:
            revoked = self.enforce_expired_access()

            now = datetime.now(timezone.utc)
            now_iso = now.isoformat()
            dl, wf, wc, ns, st = self.fetch_raw_router_state()

            wf_enable = str(wf.get("enable", 0)) == "1" or wf.get("enable") is True
            try:
                wf_model = int(wf.get("model", 0))
            except (ValueError, TypeError):
                wf_model = 0
            wf_macs = extract_mac_set(wf.get("macfilter"))

            # Also read Whitelist MACs explicitly when router is in Blacklist so we know exact whitelist membership
            if wf_model == 1:
                wl_macs = wf_macs
            else:
                wl_info = self._safe_call("xqnetwork/wifi_macfilter_info", params={"model": "1"})
                wl_macs = extract_mac_set(wl_info.get("macfilter"))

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
                if promoted > 0 or wl_macs:
                    self.repo.record_operation(
                        action="bootstrap_managed",
                        summary=f"Khởi tạo DB: đưa {len(wl_macs)} thiết bị đang cho phép trên Router vào Đang quản lý",
                        actor="system",
                        detail={"whitelisted_count": len(wl_macs)},
                    )

            online_macs = {d["mac"] for d in observed if d["online"]}
            self.repo.unhide_macs(online_macs | wf_macs | wl_macs)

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
                },
            )

            snap = self.get_db_snapshot(
                include_hidden=include_hidden,
                include_deleted=include_deleted,
                auto_sync_if_empty=False,
                now=now,
            )
            return {
                "ok": True,
                "new_pending_count": len(sync_info["newly_pending_macs"]),
                "new_pending_macs": sync_info["newly_pending_macs"],
                "expired_revoked": revoked,
                "discrepancy_count": snap["discrepancy_count"],
                "snapshot": snap,
            }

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
        res = self.sync_from_router(poll_interval_seconds=0)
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
        """Resolve drift between SQLite DB and Router AX3000 in either direction."""
        target_mac = parse_and_format_mac(mac) if mac else None
        if mac and not target_mac:
            return {"ok": False, "msg": "Địa chỉ MAC không hợp lệ."}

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
                    r = self.router.call(
                        "xqnetwork/edit_device",
                        params={"mac": m, "model": "1", "option": "0", "name": d["display_name"]},
                    )
                    if r.get("code") == 0:
                        self.repo.upsert_managed_device(m, management_status="managed", desired_allowed=True, router_whitelisted=True)
                        resolved += 1
                    else:
                        errors.append(f"{m}: {r.get('msg') or 'lỗi thêm Whitelist'}")

            # 2. Remove unexpected / unmanaged whitelisted MACs from Router Whitelist safely
            wl_info = self.router.call("xqnetwork/wifi_macfilter_info", params={"model": "1"})
            current_wl = extract_mac_set(wl_info.get("macfilter"))
            for d in discrepancies:
                if d["type"] in ("unexpected_on_router", "unmanaged_whitelisted"):
                    m = d["mac"]
                    if m in current_wl:
                        if len(current_wl) <= 1:
                            errors.append(f"{m}: không thể gỡ thiết bị cuối cùng khỏi Whitelist")
                            continue
                        r = self.router.call("xqnetwork/edit_device", params={"mac": m, "model": "1", "option": "1"})
                        if r.get("code") == 0:
                            current_wl.discard(m)
                            row = self.repo.get(m)
                            self.repo.upsert_managed_device(
                                m,
                                management_status=(row.get("management_status") if row else "pending") or "pending",
                                router_whitelisted=False,
                            )
                            resolved += 1
                        else:
                            errors.append(f"{m}: {r.get('msg') or 'lỗi gỡ Whitelist'}")

            # 3. Enable Whitelist mode if router had drifted off Whitelist
            if any(d["type"] == "filter_mode_mismatch" for d in discrepancies) and current_wl:
                r = self.router.call("xqnetwork/set_wifi_macfilter", params={"enable": "1", "model": "1"})
                if r.get("code") == 0:
                    resolved += 1
                else:
                    errors.append("Không bật lại được chế độ Whitelist trên Router")

            self.repo.record_operation(
                action="reconcile_push_db",
                summary=f"Đẩy cấu hình DB → Router: xử lý {resolved} sai lệch" + (f" ({len(errors)} lỗi)" if errors else ""),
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
                    )
                    resolved += 1
                elif d["type"] == "unexpected_on_router":
                    self.repo.upsert_managed_device(
                        m,
                        management_status="managed",
                        desired_allowed=True,
                        router_whitelisted=True,
                        access_expires_at=None,
                    )
                    resolved += 1
                elif d["type"] == "missing_on_router":
                    self.repo.upsert_managed_device(
                        m,
                        management_status="managed",
                        desired_allowed=False,
                        router_whitelisted=False,
                        access_expires_at=None,
                    )
                    resolved += 1

            self.repo.record_operation(
                action="reconcile_pull_router",
                summary=f"Cập nhật DB ← Router: đồng bộ {resolved} thiết bị theo trạng thái Router",
                target_mac=target_mac or "ROUTER",
                actor=actor,
                detail={"resolved": resolved},
            )
        else:
            return {"ok": False, "msg": "Chiến lược đồng bộ không hợp lệ."}

        # Re-sync from router so cached state & drift list are 100% fresh
        fresh = self.sync_from_router(poll_interval_seconds=0)
        return {
            "ok": len(errors) == 0,
            "resolved_count": resolved,
            "errors": errors,
            "message": f"Đã đồng bộ xử lý {resolved} mục sai lệch." if not errors else f"Đã xử lý {resolved} mục, còn lỗi: {'; '.join(errors)}",
            "snapshot": fresh["snapshot"],
        }

    # ---------------- Managed & Pending Operations ----------------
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

        existing = self.repo.get(m)
        effective_name = (name or "").strip() or (
            (existing.get("custom_name") or existing.get("router_name") or existing.get("origin_name"))
            if existing
            else ""
        ) or m

        if allow_mode == "timed":
            mins = max(1, int(duration_minutes or 120))
            expires_at = (datetime.now(timezone.utc) + timedelta(minutes=mins)).isoformat()
            res = self.router.call(
                "xqnetwork/edit_device",
                params={"mac": m, "model": "1", "option": "0", "name": effective_name},
            )
            if res.get("code") != 0:
                return {"ok": False, "code": res.get("code", -1), "msg": str(res.get("msg") or "Lỗi cấp phép router.")}
            self.router.call("xqnetwork/edit_device", params={"mac": m, "model": "0", "option": "1"})
            self.repo.upsert_managed_device(
                m,
                management_status="managed",
                custom_name=effective_name,
                notes=notes,
                desired_allowed=True,
                access_expires_at=expires_at,
                router_whitelisted=True,
                router_blocked=False,
            )
            if name and name.strip():
                self.router.call("xqnetwork/edit_device", params={"mac": m, "name": effective_name}, post=True)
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
            res = self.router.call(
                "xqnetwork/edit_device",
                params={"mac": m, "model": "1", "option": "0", "name": effective_name},
            )
            if res.get("code") != 0:
                return {"ok": False, "code": res.get("code", -1), "msg": str(res.get("msg") or "Lỗi cấp phép router.")}
            self.router.call("xqnetwork/edit_device", params={"mac": m, "model": "0", "option": "1"})
            self.repo.upsert_managed_device(
                m,
                management_status="managed",
                custom_name=effective_name,
                notes=notes,
                desired_allowed=True,
                access_expires_at=None,
                router_whitelisted=True,
                router_blocked=False,
            )
            if name and name.strip():
                self.router.call("xqnetwork/edit_device", params={"mac": m, "name": effective_name}, post=True)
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
            router_whitelisted=False,
            router_blocked=revoke_res.get("router_blocked", False),
        )
        if name and name.strip():
            self.router.call("xqnetwork/edit_device", params={"mac": m, "name": effective_name}, post=True)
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
        wf = self.router.call("xqnetwork/wifi_macfilter_info")
        wf_model = int(wf.get("model", 0)) if str(wf.get("model", "")).isdigit() else 0
        wf_enable = str(wf.get("enable", 0)) == "1" or wf.get("enable") is True

        if wf_model == 1:
            wl_info = self.router.call("xqnetwork/wifi_macfilter_info", params={"model": "1"})
            current = extract_mac_set(wl_info.get("macfilter"))
            if mac in current:
                if len(current) <= 1:
                    return {
                        "ok": False,
                        "code": -1,
                        "msg": "Không thể gỡ thiết bị cuối cùng trong Whitelist. Hãy cấp phép thêm thiết bị khác trước.",
                    }
                res = self.router.call("xqnetwork/edit_device", params={"mac": mac, "model": "1", "option": "1"})
                if res.get("code") != 0:
                    return {"ok": False, "code": res.get("code", -1), "msg": str(res.get("msg") or "Không gỡ được khỏi Whitelist.")}
            return {"ok": True, "router_blocked": False}

        if not wf_enable:
            self.router.call("xqnetwork/set_wifi_macfilter", params={"enable": "1", "model": "0"})
        res = self.router.call(
            "xqnetwork/edit_device",
            params={"mac": mac, "model": "0", "option": "0", "name": display_name},
        )
        if res.get("code") != 0:
            return {"ok": False, "code": res.get("code", -1), "msg": str(res.get("msg") or "Không chặn được thiết bị.")}
        return {"ok": True, "router_blocked": True}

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
        existing = self.repo.get(m)
        display_name = (
            (existing.get("custom_name") or existing.get("router_name") or existing.get("origin_name"))
            if existing
            else ""
        ) or m

        if mode == "timed":
            mins = max(1, int(duration_minutes or 120))
            base = datetime.now(timezone.utc)
            if extend and existing and existing.get("access_expires_at"):
                try:
                    prev_exp = datetime.fromisoformat(str(existing["access_expires_at"]))
                    if prev_exp.tzinfo is None:
                        prev_exp = prev_exp.replace(tzinfo=timezone.utc)
                    if prev_exp > base:
                        base = prev_exp
                except ValueError:
                    pass
            expires_at = (base + timedelta(minutes=mins)).isoformat()
            res = self.router.call(
                "xqnetwork/edit_device",
                params={"mac": m, "model": "1", "option": "0", "name": display_name},
            )
            if res.get("code") != 0:
                return {"ok": False, "code": res.get("code", -1), "msg": str(res.get("msg") or "Lỗi cấp phép trên router.")}
            self.router.call("xqnetwork/edit_device", params={"mac": m, "model": "0", "option": "1"})
            self.repo.upsert_managed_device(
                m,
                management_status="managed",
                desired_allowed=True,
                access_expires_at=expires_at,
                router_whitelisted=True,
                router_blocked=False,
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
            res = self.router.call(
                "xqnetwork/edit_device",
                params={"mac": m, "model": "1", "option": "0", "name": display_name},
            )
            if res.get("code") != 0:
                return {"ok": False, "code": res.get("code", -1), "msg": str(res.get("msg") or "Lỗi cấp phép trên router.")}
            self.router.call("xqnetwork/edit_device", params={"mac": m, "model": "0", "option": "1"})
            self.repo.upsert_managed_device(
                m,
                management_status="managed",
                desired_allowed=True,
                access_expires_at=None,
                router_whitelisted=True,
                router_blocked=False,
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
            router_whitelisted=False,
            router_blocked=revoke_res.get("router_blocked", False),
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
        existing = self.repo.get(m)
        display_name = (
            (existing.get("custom_name") or existing.get("router_name") or existing.get("origin_name"))
            if existing
            else ""
        ) or m

        wl_info = self.router.call("xqnetwork/wifi_macfilter_info", params={"model": "1"})
        wl_macs = extract_mac_set(wl_info.get("macfilter"))
        if m in wl_macs:
            if len(wl_macs) <= 1:
                return {
                    "ok": False,
                    "code": -1,
                    "msg": "Không thể xóa thiết bị cuối cùng đang được cấp phép trong Whitelist.",
                }
            res = self.router.call("xqnetwork/edit_device", params={"mac": m, "model": "1", "option": "1"})
            if res.get("code") != 0:
                return {"ok": False, "code": res.get("code", -1), "msg": str(res.get("msg") or "Không gỡ được khỏi Whitelist.")}

        self.repo.upsert_managed_device(
            m,
            management_status="deleted",
            desired_allowed=False,
            access_expires_at=None,
            router_whitelisted=False,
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
        existing = self.repo.get(m)
        display_name = (
            (existing.get("custom_name") or existing.get("router_name") or existing.get("origin_name"))
            if existing
            else ""
        ) or m
        diag = self.repo.get_json_state(ROUTER_DIAG_KEY) or {}

        if blocked:
            if not diag.get("wifi_filter_enabled"):
                self.router.call("xqnetwork/set_wifi_macfilter", params={"enable": "1", "model": "0"})
            res = self.router.call(
                "xqnetwork/edit_device",
                params={"mac": m, "model": "0", "option": "0", "name": display_name},
            )
            if res.get("code") == 0:
                self.repo.upsert_managed_device(
                    m,
                    management_status=(existing.get("management_status") if existing else "managed") or "managed",
                    desired_allowed=False,
                    access_expires_at=None,
                    router_blocked=True,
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

        res = self.router.call("xqnetwork/edit_device", params={"mac": m, "model": "0", "option": "1"})
        if existing and int(existing.get("router_wan_blocked") or 0) == 1:
            self.router.call("xqsystem/set_mac_filter", params={"mac": m, "wan": "1"})
        if res.get("code") == 0:
            self.repo.upsert_managed_device(
                m,
                management_status=(existing.get("management_status") if existing else "managed") or "managed",
                desired_allowed=True,
                router_blocked=False,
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
        if allowed:
            db_row = self.repo.get(m)
            display = (name or "").strip() or (
                (db_row.get("custom_name") or db_row.get("router_name") or db_row.get("origin_name")) if db_row else ""
            ) or m
            res = self.router.call(
                "xqnetwork/edit_device",
                params={"mac": m, "model": "1", "option": "0", "name": display},
            )
            if res.get("code") == 0:
                self.repo.upsert_managed_device(
                    m,
                    management_status="managed",
                    custom_name=name.strip() if name and name.strip() else None,
                    desired_allowed=True,
                    access_expires_at=None,
                    router_whitelisted=True,
                )
                self.repo.record_event(m, "whitelisted", {"name": display}, actor=actor)
                self.repo.record_operation(
                    action="set_access_permanent",
                    summary=f"Cấp phép Whitelist: {display}",
                    target_mac=m,
                    target_name=display,
                    actor=actor,
                )
            return res

        wl_info = self.router.call("xqnetwork/wifi_macfilter_info", params={"model": "1"})
        current = extract_mac_set(wl_info.get("macfilter"))
        if len(current) <= 1 and m in current:
            return {
                "code": -1,
                "msg": "Không thể gỡ thiết bị cuối cùng trong Whitelist. Hãy chuyển sang Blacklist trước.",
            }
        res = self.router.call("xqnetwork/edit_device", params={"mac": m, "model": "1", "option": "1"})
        if res.get("code") == 0:
            db_row = self.repo.get(m)
            display = (db_row.get("custom_name") or db_row.get("router_name") or m) if db_row else m
            self.repo.upsert_managed_device(
                m,
                management_status=(db_row.get("management_status") if db_row else "managed") or "managed",
                desired_allowed=False,
                access_expires_at=None,
                router_whitelisted=False,
            )
            self.repo.record_event(m, "unwhitelisted", {}, actor=actor)
            self.repo.record_operation(
                action="block_device",
                summary=f"Gỡ khỏi Whitelist: {display}",
                target_mac=m,
                target_name=display,
                actor=actor,
            )
        return res

    def switch_filter_mode(self, mode: str, actor: str = "admin") -> dict[str, Any]:
        if mode == "blacklist":
            self.stop_pairing(restore_whitelist=False)
            res = self.router.call("xqnetwork/set_wifi_macfilter", params={"enable": "1", "model": "0"})
            if res.get("code") == 0:
                self.repo.record_operation(
                    action="switch_filter_mode",
                    summary="Chuyển chế độ Router sang Blacklist",
                    target_mac="ROUTER",
                    actor=actor,
                    detail={"mode": "blacklist"},
                )
                self.sync_from_router(poll_interval_seconds=0)
            return {
                "ok": res.get("code") == 0,
                "added_count": 0,
                "message": "Đã chuyển sang chế độ Blacklist." if res.get("code") == 0 else str(res.get("msg") or "Lỗi chuyển chế độ"),
            }

        if mode != "whitelist":
            return {"ok": False, "added_count": 0, "message": "Chế độ không hợp lệ (chỉ chấp nhận blacklist hoặc whitelist)."}

        snap = self.sync_from_router(poll_interval_seconds=0)["snapshot"]
        online = [d for d in snap["devices"] if d["online"]]
        wl_info = self.router.call("xqnetwork/wifi_macfilter_info", params={"model": "1"})
        existing = extract_mac_set(wl_info.get("macfilter"))
        to_add = [d for d in online if d["mac"] not in existing]

        if not existing and not to_add:
            return {
                "ok": False,
                "added_count": 0,
                "message": "Không có thiết bị nào đang online hoặc trong Whitelist — đã hủy để tránh khóa mạng.",
            }

        for d in to_add:
            self.router.call(
                "xqnetwork/edit_device",
                params={"mac": d["mac"], "model": "1", "option": "0", "name": d["display_name"]},
            )
            self.repo.upsert_managed_device(
                d["mac"],
                management_status="managed",
                desired_allowed=True,
                router_whitelisted=True,
            )

        verify = self.router.call("xqnetwork/wifi_macfilter_info", params={"model": "1"})
        if not extract_mac_set(verify.get("macfilter")):
            return {
                "ok": False,
                "added_count": 0,
                "message": "Không xác minh được danh sách Whitelist — đã hủy kích hoạt để đảm bảo an toàn.",
            }

        res = self.router.call("xqnetwork/set_wifi_macfilter", params={"enable": "1", "model": "1"})
        ok = res.get("code") == 0
        if ok:
            self.repo.record_operation(
                action="switch_filter_mode",
                summary=f"Bật chế độ Whitelist (tự động thêm {len(to_add)} thiết bị online)",
                target_mac="ROUTER",
                actor=actor,
                detail={"mode": "whitelist", "auto_added": len(to_add)},
            )
            self.sync_from_router(poll_interval_seconds=0)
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
        prev = self.repo.get(m)
        old_name = (prev.get("custom_name") or prev.get("router_name") or m) if prev else m
        res = self.router.call("xqnetwork/edit_device", params={"mac": m, "name": clean}, post=True)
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

    # ---------------- Server-side Pairing Mode ----------------
    @property
    def is_pairing_active(self) -> bool:
        with self._pairing_lock:
            if not self._pairing_active:
                return False
            if self._pairing_expires_at and datetime.now(timezone.utc) >= self._pairing_expires_at:
                return False
            return True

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
        wl_info = self.router.call("xqnetwork/wifi_macfilter_info", params={"model": "1"})
        baseline = extract_mac_set(wl_info.get("macfilter"))
        res = self.router.call("xqnetwork/set_wifi_macfilter", params={"enable": "0", "model": "1"})
        if res.get("code") != 0:
            return {"ok": False, "msg": res.get("msg") or "Không mở được chế độ ghép nối."}

        with self._pairing_lock:
            if self._pairing_timer:
                self._pairing_timer.cancel()
            self._pairing_active = True
            self._pairing_baseline_macs = baseline
            self._pairing_candidates_cache = []
            self._pairing_candidates_ts = 0.0
            self._pairing_expires_at = datetime.now(timezone.utc) + timedelta(seconds=dur)
            self._pairing_timer = threading.Timer(dur, self._auto_close_pairing)
            self._pairing_timer.daemon = True
            self._pairing_timer.start()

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
            self.stop_pairing(restore_whitelist=True, actor="timer_24x7")
        except Exception:
            pass

    def stop_pairing(self, restore_whitelist: bool = True, actor: str = "admin") -> dict[str, Any]:
        was_active = False
        with self._pairing_lock:
            was_active = self._pairing_active
            self._pairing_active = False
            self._pairing_expires_at = None
            self._pairing_candidates_cache = []
            self._pairing_candidates_ts = 0.0
            if self._pairing_timer:
                self._pairing_timer.cancel()
                self._pairing_timer = None
        if restore_whitelist and was_active:
            self.router.call("xqnetwork/set_wifi_macfilter", params={"enable": "1", "model": "1"})
            diag = self.repo.get_json_state(ROUTER_DIAG_KEY) or {}
            diag["wifi_filter_enabled"] = True
            diag["wifi_filter_mode"] = 1
            diag["is_whitelist_mode"] = True
            self.repo.set_json_state(ROUTER_DIAG_KEY, diag)
            self.repo.record_operation(
                action="pairing_stop",
                summary="Đóng cửa ghép nối — khóa lại Whitelist",
                target_mac="ROUTER",
                actor=actor,
            )
        return {"ok": True, "active": False, "remaining_seconds": 0}

    def pairing_candidates(self, force: bool = False) -> list[dict[str, Any]]:
        """Throttled single-call candidate scanner (1 router call / 4s max) to avoid overloading AX3000 LuCI."""
        import time as _time

        now_mono = _time.monotonic()
        if not force and (now_mono - self._pairing_candidates_ts) < 4.0:
            return list(self._pairing_candidates_cache)

        # If another request is already scanning the router, return latest cache immediately!
        if not self._pairing_scan_lock.acquire(blocking=False):
            return list(self._pairing_candidates_cache)

        try:
            with self._pairing_lock:
                existing = set(self._pairing_baseline_macs)
            dl = self.router.call("misystem/devicelist")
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
                self._pairing_candidates_ts = _time.monotonic()
            return list(out)
        finally:
            self._pairing_scan_lock.release()

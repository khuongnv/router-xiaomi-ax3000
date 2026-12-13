"""Unit and integration tests for Mi Router AX3000 FastAPI Backend."""
from __future__ import annotations

from pathlib import Path
from typing import Any

import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app


class FakeRouterClient:
    """In-memory Xiaomi AX3000 LuCI simulator for deterministic tests."""

    def __init__(self) -> None:
        self.host = "http://192.168.31.1"
        self.configured = True
        self.wf_enable = 1
        self.wf_model = 0  # 0=Blacklist, 1=Whitelist
        self.blacklist: set[str] = set()
        self.whitelist: set[str] = {"AA:BB:CC:11:22:33"}
        self.devices: list[dict[str, Any]] = [
            {
                "mac": "AA:BB:CC:11:22:33",
                "name": "iPhone Khuong",
                "oname": "iPhone",
                "online": 1,
                "type": 1,
                "ip": [{"ip": "192.168.31.101", "active": 1, "online": 3600}],
                "authority": {"wan": 1},
            },
            {
                "mac": "02:11:22:33:44:55",
                "name": "Guest Phone",
                "oname": "Android",
                "online": 1,
                "type": 1,
                "ip": [{"ip": "192.168.31.102", "active": 1, "online": 120}],
                "authority": {"wan": 1},
            },
            {
                "mac": "DD:EE:FF:00:11:22",
                "name": "Old Tablet",
                "oname": "iPad",
                "online": 0,
                "type": 1,
                "ip": [{"ip": "192.168.31.150", "active": 0, "online": 0}],
                "authority": {"wan": 1},
            },
        ]
        self.calls: list[tuple[str, dict[str, Any] | None, bool]] = []

    def call(self, endpoint: str, params: dict[str, Any] | None = None, post: bool = False) -> dict[str, Any]:
        self.calls.append((endpoint, params, post))
        p = params or {}
        if endpoint == "misystem/devicelist":
            return {"code": 0, "list": self.devices}
        if endpoint == "xqnetwork/wifi_macfilter_info":
            model = int(p.get("model", self.wf_model))
            macs = self.whitelist if model == 1 else self.blacklist
            return {
                "code": 0,
                "enable": self.wf_enable,
                "model": self.wf_model,
                "macfilter": [{"mac": m} for m in sorted(macs)],
                "flist": [],
            }
        if endpoint == "xqnetwork/wifi_connect_devices":
            return {
                "code": 0,
                "list": [
                    {"mac": "AA:BB:CC:11:22:33", "wifiIndex": 2, "signal": 88},
                    {"mac": "02:11:22:33:44:55", "wifiIndex": 1, "signal": 62},
                ],
            }
        if endpoint == "misystem/newstatus":
            return {"code": 0, "netmode": 0, "hardware": {"platform": "RA80", "version": "1.0.47"}}
        if endpoint == "misystem/status":
            return {
                "code": 0,
                "cpu": {"core": 2, "load": 0.15},
                "mem": {"usage": 0.42, "total": "256MB"},
                "count": {"online": 2, "all": 3},
                "upTime": "86400",
                "dev": [{"mac": "AA:BB:CC:11:22:33", "downspeed": 125000, "upspeed": 32000, "online": 3600}],
            }
        if endpoint == "xqnetwork/wan_statistics":
            return {
                "code": 0,
                "statistics": {
                    "downspeed": 250000,
                    "upspeed": 45000,
                    "maxdownloadspeed": 900000,
                    "maxuploadspeed": 300000,
                    "download": 99999999,
                    "upload": 12345678,
                    "uptime": 86400,
                },
            }
        if endpoint == "xqnetwork/set_wifi_macfilter":
            self.wf_enable = int(p.get("enable", self.wf_enable))
            self.wf_model = int(p.get("model", self.wf_model))
            return {"code": 0}
        if endpoint == "xqnetwork/edit_device":
            mac = str(p.get("mac", "")).upper()
            if "model" in p and "option" in p:
                target = self.whitelist if str(p["model"]) == "1" else self.blacklist
                if str(p["option"]) == "0":
                    target.add(mac)
                else:
                    target.discard(mac)
            elif "name" in p:
                for d in self.devices:
                    if d["mac"] == mac:
                        d["name"] = p["name"]
            return {"code": 0}
        if endpoint == "xqnetwork/wifi_detail_all":
            return {
                "code": 0,
                "bsd": 0,
                "info": [
                    {"ifname": "wl1", "ssid": "Home_2.4G", "status": "1", "txpwr": "max"},
                    {"ifname": "wl0", "ssid": "Home_5G", "status": "1", "txpwr": "max"},
                ],
            }
        if endpoint in ("xqnetwork/set_wifi", "xqsystem/set_router_name", "xqsystem/reboot"):
            return {"code": 0}
        return {"code": 0}

    def call_raw(self, endpoint: str, query: str = "", body: bytes | None = None, retry: bool = True) -> tuple[int, str]:
        import json

        return 200, json.dumps(self.call(endpoint))


@pytest.fixture()
def client_and_router(tmp_path: Path):
    fake_router = FakeRouterClient()
    settings = Settings(
        db_path=str(tmp_path / "test_router.db"),
        frontend_dist=str(tmp_path / "no_dist"),
        jwt_secret_key="test-secret-key-for-unit-tests-at-least-32-chars",
        admin_username="admin",
        admin_password="secret123",
        enable_poller=False,
    )
    app = create_app(settings=settings, router_client=fake_router)  # type: ignore[arg-type]
    with TestClient(app) as tc:
        yield tc, fake_router


def _login(tc: TestClient, password: str = "secret123") -> dict[str, Any]:
    r = tc.post("/api/v1/auth/login", json={"username": "admin", "password": password})
    assert r.status_code == 200, r.text
    return r.json()


def test_auth_login_refresh_logout_and_change_password(client_and_router):
    tc, _ = client_and_router

    # Unauthenticated request rejected
    assert tc.get("/api/v1/devices").status_code == 401

    # Wrong password rejected
    assert tc.post("/api/v1/auth/login", json={"username": "admin", "password": "wrong"}).status_code == 401

    # Login succeeds
    tokens = _login(tc)
    headers = {"Authorization": f"Bearer {tokens['access_token']}"}
    me = tc.get("/api/v1/auth/me", headers=headers)
    assert me.status_code == 200
    assert me.json()["user"]["username"] == "admin"

    # Refresh token rotation
    refreshed = tc.post("/api/v1/auth/refresh", json={"refresh_token": tokens["refresh_token"]})
    assert refreshed.status_code == 200
    new_tokens = refreshed.json()
    assert new_tokens["refresh_token"] != tokens["refresh_token"]
    # Old refresh token must now fail
    assert tc.post("/api/v1/auth/refresh", json={"refresh_token": tokens["refresh_token"]}).status_code == 401

    # Change password
    cp = tc.post(
        "/api/v1/auth/change-password",
        headers=headers,
        json={"current_password": "secret123", "new_password": "newpassword456"},
    )
    assert cp.status_code == 200
    # Old refresh token revoked
    assert tc.post("/api/v1/auth/refresh", json={"refresh_token": new_tokens["refresh_token"]}).status_code == 401
    # Login with new password works
    _login(tc, password="newpassword456")


def test_devices_blocking_whitelist_history_and_pairing(client_and_router):
    tc, fake = client_and_router
    tokens = _login(tc)
    headers = {"Authorization": f"Bearer {tokens['access_token']}"}

    # Initial snapshot syncs devices into SQLite
    snap = tc.get("/api/v1/devices", headers=headers)
    assert snap.status_code == 200
    body = snap.json()
    assert len(body["devices"]) == 3
    guest = next(d for d in body["devices"] if d["mac"] == "02:11:22:33:44:55")
    assert guest["is_randomized_mac"] is True
    assert guest["wifi_band"] == "2.4G"
    assert guest["last_seen_at"] is not None

    # Block guest device
    r_blk = tc.post("/api/v1/devices/02:11:22:33:44:55/block", headers=headers, json={"blocked": True})
    assert r_blk.status_code == 200
    assert "02:11:22:33:44:55" in fake.blacklist

    # Rename device
    r_ren = tc.patch("/api/v1/devices/02:11:22:33:44:55", headers=headers, json={"name": "Khach Phong Khach"})
    assert r_ren.status_code == 200

    # History contains new_device, blocked, renamed events in SQLite
    hist = tc.get("/api/v1/devices/02:11:22:33:44:55/history", headers=headers)
    assert hist.status_code == 200
    ev_types = [e["event_type"] for e in hist.json()["events"]]
    assert "blocked" in ev_types
    assert "renamed" in ev_types

    # Switch to Whitelist auto-adds online devices safely
    r_wl = tc.post("/api/v1/devices/filter-mode", headers=headers, json={"mode": "whitelist"})
    assert r_wl.status_code == 200
    assert r_wl.json()["ok"] is True
    assert fake.wf_model == 1
    assert "02:11:22:33:44:55" in fake.whitelist

    # Manual MAC addition validates format
    assert tc.post("/api/v1/devices/manual", headers=headers, json={"mac": "invalid-mac"}).status_code == 400
    r_man = tc.post(
        "/api/v1/devices/manual",
        headers=headers,
        json={"mac": "aa-bb-cc-dd-ee-ff", "name": "Laptop Moi"},
    )
    assert r_man.status_code == 200
    assert r_man.json()["mac"] == "AA:BB:CC:DD:EE:FF"
    assert "AA:BB:CC:DD:EE:FF" in fake.whitelist

    # Pairing window opens & closes cleanly
    r_pstart = tc.post("/api/v1/devices/pairing/start", headers=headers, json={"duration_seconds": 60})
    assert r_pstart.status_code == 200
    assert r_pstart.json()["active"] is True
    assert fake.wf_enable == 0

    r_pstop = tc.post("/api/v1/devices/pairing/stop", headers=headers)
    assert r_pstop.status_code == 200
    assert fake.wf_enable == 1

    # Clean offline hides Old Tablet, restore brings it back
    r_clean = tc.post("/api/v1/devices/clean-offline", headers=headers)
    assert r_clean.status_code == 200
    assert r_clean.json()["hidden_count"] == 1
    assert len(tc.get("/api/v1/devices", headers=headers).json()["devices"]) == 3  # AA:BB:CC:DD:EE:FF is whitelisted

    r_restore = tc.post("/api/v1/devices/restore-hidden", headers=headers)
    assert r_restore.status_code == 200
    assert r_restore.json()["restored_count"] == 1


def test_dashboard_wifi_system_and_health(client_and_router):
    tc, _ = client_and_router
    assert tc.get("/api/v1/health").status_code == 200

    tokens = _login(tc)
    headers = {"Authorization": f"Bearer {tokens['access_token']}"}

    dash = tc.get("/api/v1/dashboard", headers=headers)
    assert dash.status_code == 200
    assert dash.json()["wan"]["downspeed"] == 250000

    wifi = tc.get("/api/v1/wifi", headers=headers)
    assert wifi.status_code == 200
    assert len(wifi.json()["bands"]) == 2

    sys_resp = tc.get("/api/v1/system", headers=headers)
    assert sys_resp.status_code == 200
    assert sys_resp.json()["newstatus"]["hardware"]["platform"] == "RA80"

    proxy = tc.get("/api/v1/system/proxy/misystem/newstatus", headers=headers)
    assert proxy.status_code == 200
    assert proxy.json()["data"]["code"] == 0


def test_managed_pending_rescan_delete_and_timed_whitelist_expiration(client_and_router):
    from datetime import datetime, timedelta, timezone

    tc, fake = client_and_router
    fake.wf_enable = 1
    fake.wf_model = 1  # Whitelist mode
    tokens = _login(tc)
    headers = {"Authorization": f"Bearer {tokens['access_token']}"}

    # Initial load bootstraps already-whitelisted device into 'managed', others into 'pending'
    snap = tc.get("/api/v1/devices", headers=headers).json()
    by_mac = {d["mac"]: d for d in snap["devices"]}
    assert by_mac["AA:BB:CC:11:22:33"]["management_status"] == "managed"
    assert by_mac["02:11:22:33:44:55"]["management_status"] == "pending"
    assert by_mac["DD:EE:FF:00:11:22"]["management_status"] == "pending"

    # Simulate a brand-new MAC connecting to router and trigger Rescan
    fake.devices.append(
        {
            "mac": "11:22:33:44:55:66",
            "name": "Kid iPad",
            "oname": "iPad-Mini",
            "online": 1,
            "type": 1,
            "ip": [{"ip": "192.168.31.188", "active": 1, "online": 15}],
            "authority": {"wan": 1},
        }
    )
    rescan = tc.post("/api/v1/devices/rescan", headers=headers)
    assert rescan.status_code == 200
    assert rescan.json()["new_pending_count"] == 1
    assert "11:22:33:44:55:66" in rescan.json()["new_pending_macs"]

    # Approve Kid iPad from Pending into Managed with 2-hour (120m) timed whitelist + custom name
    r_mgr = tc.post(
        "/api/v1/devices/11:22:33:44:55:66/manage",
        headers=headers,
        json={"name": "iPad Bé Bi", "allow_mode": "timed", "duration_minutes": 120, "notes": "Học bài tối"},
    )
    assert r_mgr.status_code == 200
    assert "11:22:33:44:55:66" in fake.whitelist
    assert r_mgr.json()["access_expires_at"] is not None

    # Extend by +30 minutes
    r_ext = tc.post(
        "/api/v1/devices/11:22:33:44:55:66/access",
        headers=headers,
        json={"mode": "timed", "duration_minutes": 30, "extend": True},
    )
    assert r_ext.status_code == 200

    # Verify snapshot exposes countdown remaining_seconds (> 140 minutes)
    snap2 = tc.get("/api/v1/devices", headers=headers).json()
    kid = next(d for d in snap2["devices"] if d["mac"] == "11:22:33:44:55:66")
    assert kid["management_status"] == "managed"
    assert kid["display_name"] == "iPad Bé Bi"
    assert kid["notes"] == "Học bài tối"
    assert kid["access_remaining_seconds"] is not None
    assert kid["access_remaining_seconds"] > 140 * 60

    # Simulate time passing past expiration -> 24/7 enforcer automatically removes from Whitelist!
    svc = tc.app.state.device_service  # type: ignore[attr-defined]
    future_now = datetime.now(timezone.utc) + timedelta(hours=4)
    revoked = svc.enforce_expired_access(now=future_now)
    assert "11:22:33:44:55:66" in revoked
    assert "11:22:33:44:55:66" not in fake.whitelist

    # Verify history recorded timed_access_expired
    hist = tc.get("/api/v1/devices/11:22:33:44:55:66/history", headers=headers).json()
    ev_types = [e["event_type"] for e in hist["events"]]
    assert "timed_whitelist_granted" in ev_types
    assert "timed_access_expired" in ev_types

    # Delete an offline pending device, verify deleted_count increments, then restore
    r_del = tc.delete("/api/v1/devices/DD:EE:FF:00:11:22", headers=headers)
    assert r_del.status_code == 200
    snap3 = tc.get("/api/v1/devices", headers=headers).json()
    assert snap3["deleted_count"] == 1
    assert all(d["mac"] != "DD:EE:FF:00:11:22" for d in snap3["devices"])

    r_rest = tc.post("/api/v1/devices/restore-deleted", headers=headers)
    assert r_rest.status_code == 200
    assert r_rest.json()["restored_count"] == 1


def test_db_first_zero_router_calls_drift_reconcile_and_operation_logs(client_and_router):
    tc, fake = client_and_router
    fake.wf_enable = 1
    fake.wf_model = 1
    tokens = _login(tc)
    headers = {"Authorization": f"Bearer {tokens['access_token']}"}

    # First GET bootstraps empty DB from router
    first = tc.get("/api/v1/devices", headers=headers).json()
    assert first["source"] == "sqlite"
    assert first["managed_count"] == 1
    assert first["discrepancy_count"] == 0

    # Subsequent GET reads 100% from SQLite (0 router calls!)
    calls_before = len(fake.calls)
    second = tc.get("/api/v1/devices", headers=headers).json()
    assert len(fake.calls) == calls_before
    assert second["managed_count"] == 1

    # Simulate external router drift:
    # 1) Someone added pending MAC 02:11:22:33:44:55 directly on router Whitelist
    # 2) Someone removed managed MAC AA:BB:CC:11:22:33 from router Whitelist
    fake.whitelist.add("02:11:22:33:44:55")
    fake.whitelist.discard("AA:BB:CC:11:22:33")

    sync_res = tc.post("/api/v1/devices/sync", headers=headers).json()
    assert sync_res["discrepancy_count"] == 2
    types = {d["type"] for d in sync_res["snapshot"]["discrepancies"]}
    assert types == {"missing_on_router", "unmanaged_whitelisted"}

    # Reconcile push_db_to_router restores router to match SQLite DB
    rec_push = tc.post(
        "/api/v1/devices/reconcile",
        headers=headers,
        json={"strategy": "push_db_to_router"},
    ).json()
    assert rec_push["ok"] is True
    assert rec_push["snapshot"]["discrepancy_count"] == 0
    assert "AA:BB:CC:11:22:33" in fake.whitelist
    assert "02:11:22:33:44:55" not in fake.whitelist

    # Simulate another drift: pending MAC added on router -> pull_router_to_db promotes it to managed in DB
    fake.whitelist.add("02:11:22:33:44:55")
    tc.post("/api/v1/devices/sync", headers=headers)
    rec_pull = tc.post(
        "/api/v1/devices/reconcile",
        headers=headers,
        json={"strategy": "pull_router_to_db"},
    ).json()
    assert rec_pull["ok"] is True
    assert rec_pull["snapshot"]["discrepancy_count"] == 0
    assert rec_pull["snapshot"]["managed_count"] == 2

    # Operation logs table captures audit trail cleanly
    ops = tc.get("/api/v1/devices/operations?limit=20", headers=headers).json()["operations"]
    actions = [o["action"] for o in ops]
    assert "bootstrap_managed" in actions
    assert "reconcile_push_db" in actions
    assert "reconcile_pull_router" in actions

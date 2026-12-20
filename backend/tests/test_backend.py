"""Unit and integration tests for Mi Wi-Fi Guard FastAPI Backend (hardened API surface)."""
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
        if endpoint == "xqnetwork/set_wifi":
            return {"code": 0}
        return {"code": 0}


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
        sync_min_interval_seconds=0.0,
        write_sync_grace_seconds=0.0,
        write_pacing_seconds=0.0,
        auto_reconcile_enabled=False,
    )
    app = create_app(settings=settings, router_client=fake_router)  # type: ignore[arg-type]
    with TestClient(app) as tc:
        yield tc, fake_router


def _login(tc: TestClient, password: str = "secret123") -> dict[str, Any]:
    r = tc.post("/api/v1/auth/login", json={"username": "admin", "password": password})
    assert r.status_code == 200, r.text
    return r.json()


def test_auth_login_refresh_and_logout(client_and_router):
    tc, _ = client_and_router

    # Unauthenticated request rejected
    assert tc.get("/api/v1/devices").status_code == 401

    # Wrong password rejected
    assert tc.post("/api/v1/auth/login", json={"username": "admin", "password": "wrong"}).status_code == 401

    # Login succeeds
    tokens = _login(tc)
    assert tokens["user"]["username"] == "admin"

    # Refresh token rotation
    refreshed = tc.post("/api/v1/auth/refresh", json={"refresh_token": tokens["refresh_token"]})
    assert refreshed.status_code == 200
    new_tokens = refreshed.json()
    assert new_tokens["refresh_token"] != tokens["refresh_token"]
    # Old refresh token must now fail
    assert tc.post("/api/v1/auth/refresh", json={"refresh_token": tokens["refresh_token"]}).status_code == 401

    # Logout revokes current refresh token
    lo = tc.post("/api/v1/auth/logout", json={"refresh_token": new_tokens["refresh_token"]})
    assert lo.status_code == 200
    assert tc.post("/api/v1/auth/refresh", json={"refresh_token": new_tokens["refresh_token"]}).status_code == 401


def test_unused_and_dangerous_endpoints_are_disabled(client_and_router):
    tc, _ = client_and_router
    tokens = _login(tc)
    headers = {"Authorization": f"Bearer {tokens['access_token']}"}

    # Public health endpoint leaks zero internal metadata
    health = tc.get("/api/v1/health")
    assert health.status_code == 200
    assert health.json() == {"status": "ok"}

    # OpenAPI / Swagger UI disabled
    assert tc.get("/api/docs").status_code == 404
    assert tc.get("/openapi.json").status_code == 404
    assert tc.get("/docs").status_code == 404

    # Removed auth / system / dashboard / legacy device endpoints must return 404
    assert tc.post("/api/v1/auth/change-password", headers=headers, json={"current_password": "secret123", "new_password": "newpassword456"}).status_code == 404
    assert tc.get("/api/v1/auth/me", headers=headers).status_code == 404
    assert tc.get("/api/v1/dashboard", headers=headers).status_code == 404
    assert tc.get("/api/v1/system", headers=headers).status_code == 404
    assert tc.post("/api/v1/system/reboot", headers=headers).status_code == 404
    assert tc.post("/api/v1/system/rename", headers=headers, json={"name": "Test"}).status_code == 404
    assert tc.get("/api/v1/system/proxy/misystem/newstatus", headers=headers).status_code == 404
    assert tc.get("/api/v1/devices/events", headers=headers).status_code == 404
    assert tc.post("/api/v1/devices/unblock-all", headers=headers).status_code == 404
    assert tc.post("/api/v1/devices/clean-offline", headers=headers).status_code == 404
    assert tc.post("/api/v1/devices/restore-hidden", headers=headers).status_code == 404
    assert tc.post("/api/v1/devices/02:11:22:33:44:55/block", headers=headers, json={"blocked": True}).status_code == 404
    assert tc.post("/api/v1/devices/02:11:22:33:44:55/whitelist", headers=headers, json={"allowed": True}).status_code == 404


def test_devices_access_rename_manual_pairing_and_wifi(client_and_router):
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

    # Block guest device via unified /access endpoint
    r_blk = tc.post("/api/v1/devices/02:11:22:33:44:55/access", headers=headers, json={"mode": "blocked"})
    assert r_blk.status_code == 200

    # Rename device
    r_ren = tc.patch("/api/v1/devices/02:11:22:33:44:55", headers=headers, json={"name": "Khach Phong Khach"})
    assert r_ren.status_code == 200

    # History contains renamed event in SQLite
    hist = tc.get("/api/v1/devices/02:11:22:33:44:55/history", headers=headers)
    assert hist.status_code == 200
    ev_types = [e["event_type"] for e in hist.json()["events"]]
    assert "renamed" in ev_types

    # Switch to Whitelist auto-adds online devices safely
    r_wl = tc.post("/api/v1/devices/filter-mode", headers=headers, json={"mode": "whitelist"})
    assert r_wl.status_code == 200
    assert r_wl.json()["ok"] is True
    assert fake.wf_model == 1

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

    # Wi-Fi GET & PUT work cleanly without leaking raw router blob
    wifi = tc.get("/api/v1/wifi", headers=headers)
    assert wifi.status_code == 200
    assert len(wifi.json()["bands"]) == 2
    assert "raw" not in wifi.json()
    upd = tc.put("/api/v1/wifi", headers=headers, json={"wifi_index": 2, "on": True, "ssid": "Home_5G"})
    assert upd.status_code == 200


def test_managed_pending_rescan_delete_and_timed_whitelist_expiration(client_and_router):
    from datetime import datetime, timedelta, timezone

    tc, fake = client_and_router
    fake.wf_enable = 1
    fake.wf_model = 1  # Whitelist mode
    tokens = _login(tc)
    headers = {"Authorization": f"Bearer {tokens['access_token']}"}

    snap = tc.get("/api/v1/devices", headers=headers).json()
    by_mac = {d["mac"]: d for d in snap["devices"]}
    assert by_mac["AA:BB:CC:11:22:33"]["management_status"] == "managed"
    assert by_mac["02:11:22:33:44:55"]["management_status"] == "pending"
    assert by_mac["DD:EE:FF:00:11:22"]["management_status"] == "pending"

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

    r_mgr = tc.post(
        "/api/v1/devices/11:22:33:44:55:66/manage",
        headers=headers,
        json={"name": "iPad Bé Bi", "allow_mode": "timed", "duration_minutes": 120, "notes": "Học bài tối"},
    )
    assert r_mgr.status_code == 200
    assert "11:22:33:44:55:66" in fake.whitelist

    r_ext = tc.post(
        "/api/v1/devices/11:22:33:44:55:66/access",
        headers=headers,
        json={"mode": "timed", "duration_minutes": 30, "extend": True},
    )
    assert r_ext.status_code == 200

    snap2 = tc.get("/api/v1/devices", headers=headers).json()
    kid = next(d for d in snap2["devices"] if d["mac"] == "11:22:33:44:55:66")
    assert kid["access_remaining_seconds"] is not None
    assert kid["access_remaining_seconds"] > 140 * 60

    svc = tc.app.state.device_service  # type: ignore[attr-defined]
    revoked = svc.enforce_expired_access(now=datetime.now(timezone.utc) + timedelta(hours=4))
    assert "11:22:33:44:55:66" in revoked
    assert "11:22:33:44:55:66" not in fake.whitelist

    r_del = tc.delete("/api/v1/devices/DD:EE:FF:00:11:22", headers=headers)
    assert r_del.status_code == 200
    r_rest = tc.post("/api/v1/devices/restore-deleted", headers=headers)
    assert r_rest.status_code == 200
    assert r_rest.json()["restored_count"] == 1


def test_db_first_zero_router_calls_drift_reconcile_and_operation_logs(client_and_router):
    tc, fake = client_and_router
    fake.wf_enable = 1
    fake.wf_model = 1
    tokens = _login(tc)
    headers = {"Authorization": f"Bearer {tokens['access_token']}"}

    first = tc.get("/api/v1/devices", headers=headers).json()
    assert first["source"] == "sqlite"
    assert first["managed_count"] == 1

    calls_before = len(fake.calls)
    second = tc.get("/api/v1/devices", headers=headers).json()
    assert len(fake.calls) == calls_before
    assert second["managed_count"] == 1

    fake.whitelist.add("02:11:22:33:44:55")
    fake.whitelist.discard("AA:BB:CC:11:22:33")
    sync_res = tc.post("/api/v1/devices/sync", headers=headers).json()
    assert sync_res["discrepancy_count"] == 2

    rec_push = tc.post(
        "/api/v1/devices/reconcile",
        headers=headers,
        json={"strategy": "push_db_to_router"},
    ).json()
    assert rec_push["ok"] is True
    assert rec_push["snapshot"]["discrepancy_count"] == 0

    ops = tc.get("/api/v1/devices/operations?limit=20", headers=headers).json()["operations"]
    actions = [o["action"] for o in ops]
    assert "bootstrap_managed" in actions
    assert "reconcile_push_db" in actions


def test_race_condition_sync_does_not_clobber_concurrent_mutation(client_and_router):
    import threading
    import time

    tc, fake = client_and_router
    fake.wf_enable = 1
    fake.wf_model = 1
    tokens = _login(tc)
    headers = {"Authorization": f"Bearer {tokens['access_token']}"}

    # Bootstrap DB
    assert tc.get("/api/v1/devices", headers=headers).status_code == 200
    svc = tc.app.state.device_service  # type: ignore[attr-defined]

    orig_call = fake.call
    sync_started = threading.Event()

    def slow_call(endpoint: str, params: dict[str, Any] | None = None, post: bool = False) -> dict[str, Any]:
        if endpoint == "misystem/devicelist":
            sync_started.set()
            time.sleep(0.15)
        return orig_call(endpoint, params, post)

    fake.call = slow_call  # type: ignore[method-assign]

    errors: list[Exception] = []

    def run_sync() -> None:
        try:
            svc.sync_from_router(poll_interval_seconds=0, force=True)
        except Exception as e:
            errors.append(e)

    def run_mutation() -> None:
        assert sync_started.wait(timeout=2.0)
        try:
            res = svc.set_access_policy("02:11:22:33:44:55", mode="permanent")
            assert res["ok"] is True
        except Exception as e:
            errors.append(e)

    t1 = threading.Thread(target=run_sync)
    t2 = threading.Thread(target=run_mutation)
    t1.start()
    t2.start()
    t1.join(timeout=5.0)
    t2.join(timeout=5.0)
    fake.call = orig_call  # type: ignore[method-assign]

    assert not errors
    snap = svc.get_db_snapshot(auto_sync_if_empty=False)
    assert snap["discrepancy_count"] == 0
    guest = next(d for d in snap["devices"] if d["mac"] == "02:11:22:33:44:55")
    assert guest["desired_allowed"] is True
    assert guest["router_whitelisted"] is True


def test_transient_router_error_401_500_does_not_wipe_db_whitelist(client_and_router):
    tc, fake = client_and_router
    fake.wf_enable = 1
    fake.wf_model = 1
    tokens = _login(tc)
    headers = {"Authorization": f"Bearer {tokens['access_token']}"}

    first = tc.get("/api/v1/devices", headers=headers).json()
    assert first["discrepancy_count"] == 0

    orig_call = fake.call
    error_code = 401

    def flaky_call(endpoint: str, params: dict[str, Any] | None = None, post: bool = False) -> dict[str, Any]:
        if endpoint == "xqnetwork/wifi_macfilter_info":
            return {"code": error_code, "msg": "token expired / busy"}
        return orig_call(endpoint, params, post)

    fake.call = flaky_call  # type: ignore[method-assign]
    r1 = tc.post("/api/v1/devices/sync", headers=headers)
    assert r1.status_code == 502

    error_code = 500
    r2 = tc.post("/api/v1/devices/sync", headers=headers)
    assert r2.status_code == 502

    # DB state MUST NOT be wiped by failed router reads!
    snap = tc.get("/api/v1/devices?source=db", headers=headers).json()
    assert snap["discrepancy_count"] == 0
    assert snap["diagnostics"]["router_reachable"] is False
    assert snap["diagnostics"]["consecutive_sync_errors"] == 2
    primary = next(d for d in snap["devices"] if d["mac"] == "AA:BB:CC:11:22:33")
    assert primary["router_whitelisted"] is True

    # Recover router -> diagnostics return to healthy
    fake.call = orig_call  # type: ignore[method-assign]
    r3 = tc.post("/api/v1/devices/sync", headers=headers)
    assert r3.status_code == 200
    assert r3.json()["snapshot"]["diagnostics"]["router_reachable"] is True
    assert r3.json()["snapshot"]["diagnostics"]["consecutive_sync_errors"] == 0


def test_revoke_and_expire_do_not_switch_to_blacklist_or_lie_on_failure(client_and_router):
    from datetime import datetime, timedelta, timezone

    tc, fake = client_and_router
    fake.wf_enable = 1
    fake.wf_model = 1
    tokens = _login(tc)
    headers = {"Authorization": f"Bearer {tokens['access_token']}"}

    assert tc.get("/api/v1/devices", headers=headers).status_code == 200
    # Grant timed access to guest
    r_mgr = tc.post(
        "/api/v1/devices/02:11:22:33:44:55/manage",
        headers=headers,
        json={"name": "Guest Phone", "allow_mode": "timed", "duration_minutes": 30},
    )
    assert r_mgr.status_code == 200

    orig_call = fake.call

    # 1) Simulate router error on wifi_macfilter_info during block -> MUST NOT flip Router to Blacklist!
    def fail_wf(endpoint: str, params: dict[str, Any] | None = None, post: bool = False) -> dict[str, Any]:
        if endpoint == "xqnetwork/wifi_macfilter_info":
            return {"code": 500, "msg": "busy"}
        return orig_call(endpoint, params, post)

    fake.call = fail_wf  # type: ignore[method-assign]
    r_blk = tc.post("/api/v1/devices/02:11:22:33:44:55/access", headers=headers, json={"mode": "blocked"})
    assert r_blk.status_code == 502
    assert fake.wf_model == 1  # Still Whitelist!

    # 2) Simulate edit_device failure during enforce_expired_access -> DB must NOT lie that it was blocked
    def fail_remove(endpoint: str, params: dict[str, Any] | None = None, post: bool = False) -> dict[str, Any]:
        if endpoint == "xqnetwork/edit_device" and (params or {}).get("option") == "1":
            return {"code": -1, "msg": "uci busy"}
        return orig_call(endpoint, params, post)

    fake.call = fail_remove  # type: ignore[method-assign]
    svc = tc.app.state.device_service  # type: ignore[attr-defined]
    future = datetime.now(timezone.utc) + timedelta(hours=2)
    revoked = svc.enforce_expired_access(now=future)
    assert revoked == []
    guest_row = svc.repo.get("02:11:22:33:44:55")
    assert guest_row is not None
    assert int(guest_row["desired_allowed"]) == 1
    assert guest_row["access_expires_at"] is not None
    assert guest_row["sync_status"] == "push_failed"

    # 3) Router recovers -> next expire check succeeds cleanly
    fake.call = orig_call  # type: ignore[method-assign]
    revoked2 = svc.enforce_expired_access(now=future)
    assert "02:11:22:33:44:55" in revoked2
    guest_row2 = svc.repo.get("02:11:22:33:44:55")
    assert guest_row2 is not None
    assert int(guest_row2["desired_allowed"]) == 0
    assert guest_row2["sync_status"] == "synced"


def test_read_after_write_verify_and_ambiguous_timeout_recovery(client_and_router):
    from app.services.router_client import RouterError

    tc, fake = client_and_router
    fake.wf_enable = 1
    fake.wf_model = 1
    tokens = _login(tc)
    headers = {"Authorization": f"Bearer {tokens['access_token']}"}
    assert tc.get("/api/v1/devices", headers=headers).status_code == 200

    orig_call = fake.call

    # Case A: Ambiguous timeout — Router applies edit_device THEN drops connection
    def timeout_after_apply(endpoint: str, params: dict[str, Any] | None = None, post: bool = False) -> dict[str, Any]:
        if endpoint == "xqnetwork/edit_device" and (params or {}).get("mac") == "02:11:22:33:44:55":
            orig_call(endpoint, params, post)
            raise RouterError("ReadTimeout during hostapd reload", endpoint=endpoint, transient=True)
        return orig_call(endpoint, params, post)

    fake.call = timeout_after_apply  # type: ignore[method-assign]
    r_ok = tc.post("/api/v1/devices/02:11:22:33:44:55/access", headers=headers, json={"mode": "permanent"})
    assert r_ok.status_code == 200
    assert "02:11:22:33:44:55" in fake.whitelist

    # Case B: Silent UCI drop — 1st edit_device returns code=0 without applying, 2nd retry applies
    dropped_once = {"done": False}

    def silent_drop_once(endpoint: str, params: dict[str, Any] | None = None, post: bool = False) -> dict[str, Any]:
        if (
            endpoint == "xqnetwork/edit_device"
            and (params or {}).get("mac") == "DD:EE:FF:00:11:22"
            and not dropped_once["done"]
        ):
            dropped_once["done"] = True
            return {"code": 0}  # Lies! Did not mutate fake.whitelist
        return orig_call(endpoint, params, post)

    fake.call = silent_drop_once  # type: ignore[method-assign]
    r_retry = tc.post("/api/v1/devices/DD:EE:FF:00:11:22/access", headers=headers, json={"mode": "permanent"})
    assert r_retry.status_code == 200
    assert "DD:EE:FF:00:11:22" in fake.whitelist
    fake.call = orig_call  # type: ignore[method-assign]


def test_pairing_persists_across_restart_and_auto_recovers(tmp_path: Path):
    from datetime import datetime, timedelta, timezone

    from app.services.device_service import PAIRING_STATE_KEY

    db_file = tmp_path / "persist_pairing.db"
    fake = FakeRouterClient()
    fake.wf_enable = 1
    fake.wf_model = 1

    def make_settings() -> Settings:
        return Settings(
            db_path=str(db_file),
            frontend_dist=str(tmp_path / "no_dist"),
            jwt_secret_key="test-secret-key-for-unit-tests-at-least-32-chars",
            admin_username="admin",
            admin_password="secret123",
            enable_poller=False,
            sync_min_interval_seconds=0.0,
            write_sync_grace_seconds=0.0,
            write_pacing_seconds=0.0,
        )

    # Boot #1: open Pairing Mode (Router filter becomes enable=0), then shutdown without stopping pairing
    app1 = create_app(settings=make_settings(), router_client=fake)  # type: ignore[arg-type]
    with TestClient(app1) as tc1:
        tokens = _login(tc1)
        headers = {"Authorization": f"Bearer {tokens['access_token']}"}
        assert tc1.post("/api/v1/devices/pairing/start", headers=headers, json={"duration_seconds": 60}).status_code == 200
        assert fake.wf_enable == 0
        # Backdate persisted expires_at to simulate downtime exceeding pairing window
        svc1 = tc1.app.state.device_service  # type: ignore[attr-defined]
        saved = svc1.repo.get_json_state(PAIRING_STATE_KEY)
        assert saved is not None and saved["active"] is True
        saved["expires_at"] = (datetime.now(timezone.utc) - timedelta(minutes=5)).isoformat()
        svc1.repo.set_json_state(PAIRING_STATE_KEY, saved)

    # Router is still unlocked after abrupt shutdown
    assert fake.wf_enable == 0

    # Boot #2: startup recovery MUST automatically re-lock Whitelist!
    app2 = create_app(settings=make_settings(), router_client=fake)  # type: ignore[arg-type]
    with TestClient(app2) as tc2:
        assert fake.wf_enable == 1
        assert fake.wf_model == 1
        tokens2 = _login(tc2)
        headers2 = {"Authorization": f"Bearer {tokens2['access_token']}"}
        ops = tc2.get("/api/v1/devices/operations?limit=10", headers=headers2).json()["operations"]
        assert any(o["action"] == "startup_recovery" for o in ops)


def test_safe_auto_reconcile_and_circuit_breaker(tmp_path: Path):
    fake = FakeRouterClient()
    fake.wf_enable = 1
    fake.wf_model = 1
    fake.whitelist = {
        "AA:BB:CC:11:22:33",
        "02:11:22:33:44:55",
        "DD:EE:FF:00:11:22",
        "11:22:33:44:55:66",
    }
    fake.devices.append(
        {
            "mac": "11:22:33:44:55:66",
            "name": "MacBook Pro",
            "oname": "MacBook",
            "online": 1,
            "type": 1,
            "ip": [{"ip": "192.168.31.199", "active": 1, "online": 500}],
            "authority": {"wan": 1},
        }
    )

    settings = Settings(
        db_path=str(tmp_path / "auto_reconcile.db"),
        frontend_dist=str(tmp_path / "no_dist"),
        jwt_secret_key="test-secret-key-for-unit-tests-at-least-32-chars",
        admin_username="admin",
        admin_password="secret123",
        enable_poller=False,
        sync_min_interval_seconds=0.0,
        write_sync_grace_seconds=0.0,
        write_pacing_seconds=0.0,
        auto_reconcile_enabled=True,
        auto_reconcile_min_streak=2,
        auto_reconcile_cooldown_seconds=0,
        auto_reconcile_max_ratio=0.5,
    )
    app = create_app(settings=settings, router_client=fake)  # type: ignore[arg-type]
    with TestClient(app) as tc:
        tokens = _login(tc)
        headers = {"Authorization": f"Bearer {tokens['access_token']}"}
        # Bootstrap 4 managed devices
        snap0 = tc.get("/api/v1/devices", headers=headers).json()
        assert snap0["managed_count"] == 4
        assert snap0["discrepancy_count"] == 0

        # Part 1: 1 of 4 MACs disappears from router (25% <= 50%)
        fake.whitelist.discard("11:22:33:44:55:66")
        # Poll #1 -> streak=1 (debounce: do not auto-push on single glitch)
        r1 = tc.post("/api/v1/devices/sync", headers=headers).json()
        assert r1["auto_reconciled_count"] == 0
        assert r1["discrepancy_count"] == 1
        # Poll #2 -> streak=2 -> auto-reconcile restores MAC automatically!
        r2 = tc.post("/api/v1/devices/sync", headers=headers).json()
        assert r2["auto_reconciled_count"] == 1
        assert r2["discrepancy_count"] == 0
        assert "11:22:33:44:55:66" in fake.whitelist

        # Part 2: Circuit breaker — 3 of 4 MACs disappear simultaneously (75% > 50%) -> MUST NOT auto-push
        fake.whitelist = {"AA:BB:CC:11:22:33"}
        tc.post("/api/v1/devices/sync", headers=headers)
        r_cb = tc.post("/api/v1/devices/sync", headers=headers).json()
        assert r_cb["auto_reconciled_count"] == 0
        assert r_cb["discrepancy_count"] == 3
        ops = tc.get("/api/v1/devices/operations?limit=15", headers=headers).json()["operations"]
        assert any(o["action"] == "auto_reconcile" and o["status"] == "ok" for o in ops)
        assert any(o["action"] == "auto_reconcile" and o["status"] == "error" for o in ops)

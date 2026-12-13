"""Device management routes (/api/v1/devices/*) — DB-First with background Router sync & operation logs."""
from __future__ import annotations

import asyncio
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Query

from app.routers.deps import get_current_user, get_device_service
from app.schemas.models import (
    BlockDeviceRequest,
    DeviceAccessPolicyRequest,
    FilterModeRequest,
    ManageDeviceRequest,
    ManualDeviceRequest,
    PairingStartRequest,
    ReconcileRequest,
    RenameDeviceRequest,
    WhitelistDeviceRequest,
)
from app.services.device_service import DeviceService, parse_and_format_mac
from app.services.router_client import RouterError

router = APIRouter(prefix="/api/v1/devices", tags=["devices"])


def _handle_router_error(e: Exception) -> HTTPException:
    if isinstance(e, RouterError):
        return HTTPException(status_code=502, detail=str(e))
    return HTTPException(status_code=500, detail=f"Lỗi xử lý thiết bị: {e}")


@router.get("")
async def list_devices(
    source: str = Query(default="db", pattern="^(db|router)$"),
    include_hidden: bool = Query(default=False),
    include_deleted: bool = Query(default=False),
    _: dict[str, Any] = Depends(get_current_user),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    """DB-first endpoint: returns SQLite state instantly (<5ms); pass source=router to force live sync."""
    try:
        if source == "router":
            res = await svc.sync_from_router_async(
                poll_interval_seconds=0,
                include_hidden=include_hidden,
                include_deleted=include_deleted,
            )
            return res["snapshot"]
        return await svc.get_db_snapshot_async(
            include_hidden=include_hidden,
            include_deleted=include_deleted,
        )
    except Exception as e:
        raise _handle_router_error(e) from e


@router.post("/sync")
async def sync_devices(
    _: dict[str, Any] = Depends(get_current_user),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    """Background sync between Router and SQLite: updates live cache & reports any discrepancies."""
    try:
        return await svc.sync_from_router_async(poll_interval_seconds=0)
    except Exception as e:
        raise _handle_router_error(e) from e


@router.post("/rescan")
async def rescan_devices(
    user: dict[str, Any] = Depends(get_current_user),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    try:
        return await asyncio.to_thread(svc.rescan_router, user["username"])
    except Exception as e:
        raise _handle_router_error(e) from e


@router.post("/reconcile")
async def reconcile_devices(
    payload: ReconcileRequest,
    user: dict[str, Any] = Depends(get_current_user),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    try:
        res = await asyncio.to_thread(svc.reconcile_discrepancies, payload.strategy, payload.mac, user["username"])
        if not res.get("ok") and not res.get("resolved_count"):
            raise HTTPException(status_code=400, detail=str(res.get("msg") or res.get("message") or "Đồng bộ thất bại."))
        return res
    except HTTPException:
        raise
    except Exception as e:
        raise _handle_router_error(e) from e


@router.get("/operations")
async def list_operations(
    limit: int = Query(default=100, ge=1, le=500),
    mac: str | None = Query(default=None),
    action: str | None = Query(default=None),
    _: dict[str, Any] = Depends(get_current_user),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    logs = await asyncio.to_thread(svc.repo.list_operations, limit, mac, action)
    return {"operations": logs}


@router.post("/restore-deleted")
async def restore_deleted(
    user: dict[str, Any] = Depends(get_current_user),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    return await asyncio.to_thread(svc.restore_deleted, user["username"])


@router.get("/events")
async def recent_events(
    limit: int = Query(default=100, ge=1, le=500),
    _: dict[str, Any] = Depends(get_current_user),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    events = await asyncio.to_thread(svc.repo.list_events, None, limit)
    return {"events": events}


@router.get("/pairing/status")
async def pairing_status(
    force: bool = Query(default=False),
    _: dict[str, Any] = Depends(get_current_user),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    status = svc.get_pairing_status()
    candidates: list[dict[str, Any]] = []
    if status["active"]:
        try:
            candidates = await asyncio.to_thread(svc.pairing_candidates, force)
        except Exception:
            candidates = []
    return {**status, "candidates": candidates}


@router.post("/pairing/start")
async def pairing_start(
    payload: PairingStartRequest | None = None,
    user: dict[str, Any] = Depends(get_current_user),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    try:
        dur = payload.duration_seconds if payload else None
        return await asyncio.to_thread(svc.start_pairing, dur, user["username"])
    except Exception as e:
        raise _handle_router_error(e) from e


@router.post("/pairing/stop")
async def pairing_stop(
    user: dict[str, Any] = Depends(get_current_user),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    try:
        return await asyncio.to_thread(svc.stop_pairing, True, user["username"])
    except Exception as e:
        raise _handle_router_error(e) from e


@router.post("/filter-mode")
async def switch_filter_mode(
    payload: FilterModeRequest,
    user: dict[str, Any] = Depends(get_current_user),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    try:
        return await asyncio.to_thread(svc.switch_filter_mode, payload.mode, user["username"])
    except Exception as e:
        raise _handle_router_error(e) from e


@router.post("/manual")
async def add_manual_mac(
    payload: ManualDeviceRequest,
    user: dict[str, Any] = Depends(get_current_user),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    try:
        res = await asyncio.to_thread(
            svc.manage_device,
            payload.mac,
            payload.name or None,
            payload.allow_mode,
            payload.duration_minutes,
            payload.notes or None,
            user["username"],
        )
        if not res.get("ok"):
            raise HTTPException(status_code=400, detail=str(res.get("msg") or "Không thêm được địa chỉ MAC."))
        return res
    except HTTPException:
        raise
    except Exception as e:
        raise _handle_router_error(e) from e


@router.post("/unblock-all")
async def unblock_all(
    user: dict[str, Any] = Depends(get_current_user),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    try:
        return await asyncio.to_thread(svc.unblock_all, user["username"])
    except Exception as e:
        raise _handle_router_error(e) from e


@router.post("/clean-offline")
async def clean_offline(
    _: dict[str, Any] = Depends(get_current_user),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    try:
        return await asyncio.to_thread(svc.clean_offline)
    except Exception as e:
        raise _handle_router_error(e) from e


@router.post("/restore-hidden")
async def restore_hidden(
    _: dict[str, Any] = Depends(get_current_user),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    return await asyncio.to_thread(svc.restore_hidden)


@router.get("/{mac}/history")
async def device_history(
    mac: str,
    limit: int = Query(default=60, ge=1, le=300),
    _: dict[str, Any] = Depends(get_current_user),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    norm = parse_and_format_mac(mac) or mac.strip().upper()
    device = await asyncio.to_thread(svc.repo.get, norm)
    events = await asyncio.to_thread(svc.repo.list_events, norm, limit)
    operations = await asyncio.to_thread(svc.repo.list_operations, limit, norm, None)
    return {"mac": norm, "device": device, "events": events, "operations": operations}


@router.post("/{mac}/manage")
async def manage_device(
    mac: str,
    payload: ManageDeviceRequest,
    user: dict[str, Any] = Depends(get_current_user),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    try:
        res = await asyncio.to_thread(
            svc.manage_device,
            mac,
            payload.name,
            payload.allow_mode,
            payload.duration_minutes,
            payload.notes,
            user["username"],
        )
        if not res.get("ok"):
            raise HTTPException(status_code=400, detail=str(res.get("msg") or "Không thêm vào quản lý được."))
        return res
    except HTTPException:
        raise
    except Exception as e:
        raise _handle_router_error(e) from e


@router.post("/{mac}/access")
async def set_device_access(
    mac: str,
    payload: DeviceAccessPolicyRequest,
    user: dict[str, Any] = Depends(get_current_user),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    try:
        res = await asyncio.to_thread(
            svc.set_access_policy,
            mac,
            payload.mode,
            payload.duration_minutes,
            payload.extend,
            user["username"],
        )
        if not res.get("ok"):
            raise HTTPException(status_code=400, detail=str(res.get("msg") or "Không cập nhật được quyền truy cập."))
        return res
    except HTTPException:
        raise
    except Exception as e:
        raise _handle_router_error(e) from e


@router.delete("/{mac}")
async def delete_device(
    mac: str,
    user: dict[str, Any] = Depends(get_current_user),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    try:
        res = await asyncio.to_thread(svc.delete_device, mac, user["username"])
        if not res.get("ok"):
            raise HTTPException(status_code=400, detail=str(res.get("msg") or "Không xóa được thiết bị."))
        return res
    except HTTPException:
        raise
    except Exception as e:
        raise _handle_router_error(e) from e


@router.post("/{mac}/block")
async def block_device(
    mac: str,
    payload: BlockDeviceRequest,
    user: dict[str, Any] = Depends(get_current_user),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    try:
        res = await asyncio.to_thread(svc.block_device, mac, payload.blocked, user["username"])
        if res.get("code") != 0:
            raise HTTPException(status_code=400, detail=str(res.get("msg") or f"Lỗi router (code={res.get('code')})"))
        return {"ok": True, "result": res}
    except HTTPException:
        raise
    except Exception as e:
        raise _handle_router_error(e) from e


@router.post("/{mac}/whitelist")
async def whitelist_device(
    mac: str,
    payload: WhitelistDeviceRequest,
    user: dict[str, Any] = Depends(get_current_user),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    try:
        res = await asyncio.to_thread(svc.set_whitelist, mac, payload.allowed, payload.name, user["username"])
        if res.get("code") != 0:
            raise HTTPException(status_code=400, detail=str(res.get("msg") or f"Lỗi router (code={res.get('code')})"))
        return {"ok": True, "result": res}
    except HTTPException:
        raise
    except Exception as e:
        raise _handle_router_error(e) from e


@router.patch("/{mac}")
async def rename_device(
    mac: str,
    payload: RenameDeviceRequest,
    user: dict[str, Any] = Depends(get_current_user),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    try:
        res = await asyncio.to_thread(svc.rename_device, mac, payload.name, payload.notes, user["username"])
        if res.get("code") != 0:
            raise HTTPException(status_code=400, detail=str(res.get("msg") or f"Lỗi router (code={res.get('code')})"))
        return {"ok": True, "result": res}
    except HTTPException:
        raise
    except Exception as e:
        raise _handle_router_error(e) from e

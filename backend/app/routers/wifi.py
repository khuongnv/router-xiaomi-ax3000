"""Wi-Fi configuration routes (/api/v1/wifi) for Web Admin."""
from __future__ import annotations

import asyncio
from typing import Any

from fastapi import APIRouter, Depends, HTTPException

from app.routers.deps import get_current_user, get_device_service, get_router_client
from app.schemas.models import WifiUpdateRequest
from app.services.device_service import DeviceService
from app.services.router_client import RouterClient, RouterError

router = APIRouter(prefix="/api/v1/wifi", tags=["wifi"])


@router.get("")
async def get_wifi(
    _: dict[str, Any] = Depends(get_current_user),
    client: RouterClient = Depends(get_router_client),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    def _fetch() -> dict[str, Any]:
        with svc.router_exclusive():
            return client.call("xqnetwork/wifi_detail_all")

    try:
        res = await asyncio.to_thread(_fetch)
    except RouterError as e:
        raise HTTPException(status_code=502, detail=str(e)) from e
    return {
        "bsd": res.get("bsd") in (1, "1", True),
        "bands": res.get("info") or [],
    }


@router.put("")
async def update_wifi(
    payload: WifiUpdateRequest,
    _: dict[str, Any] = Depends(get_current_user),
    client: RouterClient = Depends(get_router_client),
    svc: DeviceService = Depends(get_device_service),
) -> dict[str, Any]:
    params: dict[str, Any] = {
        "wifiIndex": str(payload.wifi_index),
        "on": "1" if payload.on else "0",
    }
    if payload.on:
        if payload.ssid is not None:
            params["ssid"] = payload.ssid
        if payload.pwd is not None:
            params["pwd"] = payload.pwd
        if payload.encryption is not None:
            params["encryption"] = payload.encryption
        if payload.channel is not None:
            params["channel"] = payload.channel
        if payload.bandwidth is not None:
            params["bandwidth"] = payload.bandwidth
        if payload.txpwr is not None:
            params["txpwr"] = payload.txpwr
        if payload.hidden is not None:
            params["hidden"] = "1" if payload.hidden else "0"

    def _apply() -> dict[str, Any]:
        with svc.router_exclusive(mark_write=True):
            return client.call("xqnetwork/set_wifi", params, True)

    try:
        res = await asyncio.to_thread(_apply)
    except RouterError as e:
        raise HTTPException(status_code=502, detail=str(e)) from e
    if res.get("code") != 0:
        raise HTTPException(status_code=400, detail=str(res.get("msg") or f"Lỗi cập nhật Wi-Fi (code={res.get('code')})"))
    return {"ok": True, "result": res}

"""Router system, network info, reboot & admin LuCI API Console proxy (/api/v1/system)."""
from __future__ import annotations

import asyncio
import json
import re
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Request

from app.routers.deps import get_current_user, get_poller, get_router_client
from app.schemas.models import RouterRenameRequest
from app.services.poller import BackgroundPoller
from app.services.router_client import RouterClient, RouterError

router = APIRouter(prefix="/api/v1/system", tags=["system"])
ENDPOINT_RE = re.compile(r"^[a-z_]+/[A-Za-z0-9_]+$")


def _fetch_system_info(client: RouterClient) -> dict[str, Any]:
    def safe(ep: str) -> dict[str, Any]:
        try:
            return client.call(ep)
        except Exception:
            return {"code": -1}

    return {
        "newstatus": client.call("misystem/newstatus"),
        "rom_update": safe("xqsystem/check_rom_update"),
        "wan_info": safe("xqnetwork/wan_info"),
        "pppoe_status": safe("xqnetwork/pppoe_status"),
        "lan_info": safe("xqnetwork/lan_info"),
        "lan_dhcp": safe("xqnetwork/lan_dhcp"),
        "router_name": safe("misystem/router_name"),
    }


@router.get("")
async def get_system(
    _: dict[str, Any] = Depends(get_current_user),
    client: RouterClient = Depends(get_router_client),
    poller: BackgroundPoller = Depends(get_poller),
) -> dict[str, Any]:
    try:
        info = await asyncio.to_thread(_fetch_system_info, client)
    except RouterError as e:
        raise HTTPException(status_code=502, detail=str(e)) from e
    return {
        **info,
        "router_host": client.host,
        "poller": poller.status(),
    }


@router.post("/rename")
async def rename_router(
    payload: RouterRenameRequest,
    _: dict[str, Any] = Depends(get_current_user),
    client: RouterClient = Depends(get_router_client),
) -> dict[str, Any]:
    try:
        res = await asyncio.to_thread(
            client.call,
            "xqsystem/set_router_name",
            {"name": payload.name.strip(), "locale": payload.locale.strip() or "Home"},
            True,
        )
    except RouterError as e:
        raise HTTPException(status_code=502, detail=str(e)) from e
    if res.get("code") != 0:
        raise HTTPException(status_code=400, detail=str(res.get("msg") or "Đổi tên router thất bại."))
    return {"ok": True, "result": res}


@router.post("/reboot")
async def reboot_router(
    _: dict[str, Any] = Depends(get_current_user),
    client: RouterClient = Depends(get_router_client),
) -> dict[str, Any]:
    try:
        res = await asyncio.to_thread(client.call, "xqsystem/reboot", {"client": "web"}, False)
    except RouterError as e:
        raise HTTPException(status_code=502, detail=str(e)) from e
    return {"ok": res.get("code") == 0, "result": res}


@router.api_route("/proxy/{module}/{action}", methods=["GET", "POST"])
async def luci_proxy(
    module: str,
    action: str,
    request: Request,
    _: dict[str, Any] = Depends(get_current_user),
    client: RouterClient = Depends(get_router_client),
) -> dict[str, Any]:
    endpoint = f"{module}/{action}"
    if not ENDPOINT_RE.fullmatch(endpoint):
        raise HTTPException(status_code=400, detail="Endpoint LuCI không hợp lệ.")
    body = await request.body()
    if len(body) > 64 * 1024:
        raise HTTPException(status_code=413, detail="Body vượt quá giới hạn 64KB.")
    query = request.url.query
    try:
        status, txt = await asyncio.to_thread(
            client.call_raw,
            endpoint,
            query,
            body if request.method == "POST" else None,
        )
    except RouterError as e:
        raise HTTPException(status_code=502, detail=str(e)) from e
    try:
        data = json.loads(txt)
    except ValueError:
        data = {"raw": txt[:1000]}
    return {"status": status, "endpoint": endpoint, "data": data}

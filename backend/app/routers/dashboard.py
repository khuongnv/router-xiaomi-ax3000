"""Dashboard realtime metrics routes (/api/v1/dashboard)."""
from __future__ import annotations

import asyncio
from typing import Any

from fastapi import APIRouter, Depends, HTTPException

from app.routers.deps import get_current_user, get_poller, get_router_client
from app.services.poller import BackgroundPoller
from app.services.router_client import RouterClient, RouterError

router = APIRouter(prefix="/api/v1/dashboard", tags=["dashboard"])


def _fetch_dashboard(client: RouterClient) -> dict[str, Any]:
    status = client.call("misystem/status")
    wan_stats = client.call("xqnetwork/wan_statistics")
    new_status = client.call("misystem/newstatus")
    return {"status": status, "wan_statistics": wan_stats, "newstatus": new_status}


@router.get("")
async def get_dashboard(
    _: dict[str, Any] = Depends(get_current_user),
    client: RouterClient = Depends(get_router_client),
    poller: BackgroundPoller = Depends(get_poller),
) -> dict[str, Any]:
    try:
        data = await asyncio.to_thread(_fetch_dashboard, client)
    except RouterError as e:
        raise HTTPException(status_code=502, detail=str(e)) from e

    status = data["status"]
    wan = data["wan_statistics"].get("statistics") if isinstance(data["wan_statistics"].get("statistics"), dict) else {}
    hw = data["newstatus"].get("hardware") if isinstance(data["newstatus"].get("hardware"), dict) else {}
    count = status.get("count") if isinstance(status.get("count"), dict) else {}
    devs = list(status.get("dev") or [])
    devs.sort(key=lambda d: int(d.get("downspeed") or 0) if isinstance(d, dict) else 0, reverse=True)

    return {
        "hardware": hw,
        "cpu": status.get("cpu") or {},
        "mem": status.get("mem") or {},
        "wan": {
            "downspeed": int(float(wan.get("downspeed") or 0)),
            "upspeed": int(float(wan.get("upspeed") or 0)),
            "maxdownloadspeed": int(float(wan.get("maxdownloadspeed") or 0)),
            "maxuploadspeed": int(float(wan.get("maxuploadspeed") or 0)),
            "download": int(float(wan.get("download") or 0)),
            "upload": int(float(wan.get("upload") or 0)),
            "uptime": int(float(wan.get("uptime") or status.get("upTime") or 0)),
        },
        "online_count": int(count.get("online") or len(devs)),
        "all_count": int(count.get("all") or len(devs)),
        "top_devices": devs[:12],
        "poller": poller.status(),
    }

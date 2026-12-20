"""FastAPI application factory & static SPA serving for Mi Router AX3000 (24/7 Mac M1 Pro)."""
from __future__ import annotations

import logging
import mimetypes
import os
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Any

mimetypes.add_type("application/manifest+json", ".webmanifest")

from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse

from app.config import Settings, get_settings
from app.db.database import Database
from app.db.repositories import DeviceRepository, UserRepository
from app.routers import auth, devices, wifi
from app.services.auth_service import AuthService
from app.services.device_service import DeviceService
from app.services.poller import BackgroundPoller
from app.services.router_client import RouterClient

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(name)s: %(message)s",
)


def create_app(
    settings: Settings | None = None,
    router_client: RouterClient | None = None,
) -> FastAPI:
    cfg = settings or get_settings()

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        db = Database(cfg.resolved_db_path)
        user_repo = UserRepository(db)
        device_repo = DeviceRepository(db)

        auth_service = AuthService(user_repo, cfg)
        auth_service.ensure_default_admin()

        rc = router_client or RouterClient(
            host=cfg.router_host,
            password=cfg.router_password,
            username=cfg.router_user,
            timeout=cfg.router_timeout_seconds,
        )
        device_service = DeviceService(
            router=rc,
            repo=device_repo,
            pairing_duration_seconds=cfg.pairing_duration_seconds,
            sync_min_interval_seconds=cfg.sync_min_interval_seconds,
            write_sync_grace_seconds=cfg.write_sync_grace_seconds,
            write_pacing_seconds=cfg.write_pacing_seconds,
            auto_reconcile_enabled=cfg.auto_reconcile_enabled,
            auto_reconcile_min_streak=cfg.auto_reconcile_min_streak,
            auto_reconcile_cooldown_seconds=cfg.auto_reconcile_cooldown_seconds,
            auto_reconcile_max_ratio=cfg.auto_reconcile_max_ratio,
        )
        poller = BackgroundPoller(
            device_service=device_service,
            repo=device_repo,
            interval_seconds=cfg.poll_interval_seconds,
            retention_days=cfg.event_retention_days,
        )

        app.state.settings = cfg
        app.state.db = db
        app.state.auth_service = auth_service
        app.state.router_client = rc
        app.state.device_service = device_service
        app.state.poller = poller

        if rc.configured:
            try:
                device_service.recover_pairing_on_startup()
            except Exception as e:
                logging.getLogger("mirouter.main").warning("Startup pairing recovery deferred: %s", e)

        if cfg.enable_poller and rc.configured:
            poller.start()

        try:
            yield
        finally:
            await poller.stop()
            # Preserve persisted pairing_state_v1 in SQLite so next startup safely re-locks if expired
            device_service.cancel_pairing_timer()

    # Disable public OpenAPI/Swagger endpoints to prevent API enumeration on public HTTPS
    app = FastAPI(
        title="Mi Wi-Fi Guard API",
        version="2.0.1",
        docs_url=None,
        redoc_url=None,
        openapi_url=None,
        lifespan=lifespan,
    )

    if cfg.cors_origin_list:
        app.add_middleware(
            CORSMiddleware,
            allow_origins=cfg.cors_origin_list,
            allow_credentials=True,
            allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE"],
            allow_headers=["Authorization", "Content-Type", "Accept"],
        )

    @app.get("/api/v1/health", tags=["health"])
    def health() -> dict[str, Any]:
        # Minimal liveness check — do not leak internal LAN IP, router host, or version info
        return {"status": "ok"}

    app.include_router(auth.router)
    app.include_router(devices.router)
    app.include_router(wifi.router)

    @app.api_route(
        "/api/{rest:path}",
        methods=["GET", "POST", "PUT", "PATCH", "DELETE"],
        include_in_schema=False,
    )
    def api_not_found(rest: str):
        raise HTTPException(status_code=404, detail="Không tìm thấy tài nguyên.")

    # Serve built React SPA from frontend/dist when present (Single Origin)
    dist_dir = cfg.resolved_frontend_dist

    @app.get("/{full_path:path}", include_in_schema=False)
    def serve_spa(full_path: str):
        if full_path.startswith("api/") or full_path in ("openapi.json", "docs", "redoc"):
            raise HTTPException(status_code=404, detail="Không tìm thấy tài nguyên.")
        if not dist_dir.is_dir():
            raise HTTPException(status_code=404, detail="Không tìm thấy giao diện Web.")
        rel = full_path.lstrip("/") or "index.html"
        candidate = Path(os.path.normpath(dist_dir / rel)).resolve()
        dist_resolved = dist_dir.resolve()
        if dist_resolved in candidate.parents and candidate.is_file():
            return FileResponse(candidate)
        index_html = dist_resolved / "index.html"
        if index_html.is_file():
            return FileResponse(index_html)
        raise HTTPException(status_code=404, detail="Không tìm thấy giao diện Web.")

    return app


app = create_app()

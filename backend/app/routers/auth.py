"""Authentication routes (/api/v1/auth/*) — hardened minimal surface."""
from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Request

from app.routers.deps import get_auth_service
from app.schemas.models import (
    LoginRequest,
    LogoutRequest,
    RefreshRequest,
)
from app.services.auth_service import AuthError, AuthService

router = APIRouter(prefix="/api/v1/auth", tags=["auth"])


@router.post("/login")
def login(
    payload: LoginRequest,
    request: Request,
    auth: AuthService = Depends(get_auth_service),
) -> dict[str, Any]:
    client_ip = request.client.host if request.client else "unknown"
    client_info = payload.client_info or request.headers.get("user-agent", "")[:180]
    try:
        return auth.login(
            username=payload.username,
            password=payload.password,
            client_key=client_ip,
            client_info=client_info,
        )
    except AuthError as e:
        raise HTTPException(status_code=e.status_code, detail=e.message) from e


@router.post("/refresh")
def refresh(
    payload: RefreshRequest,
    request: Request,
    auth: AuthService = Depends(get_auth_service),
) -> dict[str, Any]:
    client_info = payload.client_info or request.headers.get("user-agent", "")[:180]
    try:
        return auth.refresh(payload.refresh_token, client_info=client_info)
    except AuthError as e:
        raise HTTPException(status_code=e.status_code, detail=e.message) from e


@router.post("/logout")
def logout(
    payload: LogoutRequest,
    auth: AuthService = Depends(get_auth_service),
) -> dict[str, Any]:
    auth.logout(payload.refresh_token)
    return {"ok": True, "message": "Đã đăng xuất."}

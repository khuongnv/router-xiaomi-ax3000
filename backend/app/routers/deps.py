"""Shared FastAPI dependencies and container accessors."""
from __future__ import annotations

from typing import Any

from fastapi import Depends, HTTPException, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from app.services.auth_service import AuthError, AuthService
from app.services.device_service import DeviceService
from app.services.poller import BackgroundPoller
from app.services.router_client import RouterClient

bearer_scheme = HTTPBearer(auto_error=False)


def get_auth_service(request: Request) -> AuthService:
    return request.app.state.auth_service


def get_router_client(request: Request) -> RouterClient:
    return request.app.state.router_client


def get_device_service(request: Request) -> DeviceService:
    return request.app.state.device_service


def get_poller(request: Request) -> BackgroundPoller:
    return request.app.state.poller


def get_current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),
    auth_service: AuthService = Depends(get_auth_service),
) -> dict[str, Any]:
    if credentials is None or not credentials.credentials:
        raise HTTPException(status_code=401, detail="Vui lòng đăng nhập để tiếp tục.")
    try:
        return auth_service.verify_access_token(credentials.credentials)
    except AuthError as e:
        raise HTTPException(status_code=e.status_code, detail=e.message) from e

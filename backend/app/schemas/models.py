"""Request & response models for Mi Router AX3000 Backend API."""
from __future__ import annotations

from pydantic import BaseModel, Field


class LoginRequest(BaseModel):
    username: str = Field(..., min_length=1, max_length=64)
    password: str = Field(..., min_length=1, max_length=128)
    client_info: str = Field(default="", max_length=180)


class RefreshRequest(BaseModel):
    refresh_token: str = Field(..., min_length=10)
    client_info: str = Field(default="", max_length=180)


class LogoutRequest(BaseModel):
    refresh_token: str | None = None


class ChangePasswordRequest(BaseModel):
    current_password: str = Field(..., min_length=1)
    new_password: str = Field(..., min_length=6, max_length=128)


class BlockDeviceRequest(BaseModel):
    blocked: bool


class WhitelistDeviceRequest(BaseModel):
    allowed: bool
    name: str | None = Field(default=None, max_length=80)


class ManualDeviceRequest(BaseModel):
    mac: str = Field(..., min_length=1, max_length=32)
    name: str = Field(default="", max_length=80)
    allow_mode: str = Field(default="permanent", pattern="^(permanent|timed|blocked)$")
    duration_minutes: int | None = Field(default=None, ge=1, le=10080)
    notes: str = Field(default="", max_length=200)


class RenameDeviceRequest(BaseModel):
    name: str = Field(..., min_length=1, max_length=80)
    notes: str | None = Field(default=None, max_length=200)


class ManageDeviceRequest(BaseModel):
    name: str | None = Field(default=None, max_length=80)
    allow_mode: str = Field(default="permanent", pattern="^(permanent|timed|blocked)$")
    duration_minutes: int | None = Field(default=None, ge=1, le=10080)
    notes: str | None = Field(default=None, max_length=200)


class DeviceAccessPolicyRequest(BaseModel):
    mode: str = Field(..., pattern="^(permanent|timed|blocked)$")
    duration_minutes: int | None = Field(default=None, ge=1, le=10080)
    extend: bool = False


class ReconcileRequest(BaseModel):
    strategy: str = Field(..., pattern="^(push_db_to_router|pull_router_to_db)$")
    mac: str | None = Field(default=None, max_length=32)


class FilterModeRequest(BaseModel):
    mode: str = Field(..., pattern="^(blacklist|whitelist)$")


class PairingStartRequest(BaseModel):
    duration_seconds: int | None = Field(default=None, ge=30, le=900)


class WifiUpdateRequest(BaseModel):
    wifi_index: int = Field(..., ge=1, le=2)
    on: bool = True
    ssid: str | None = Field(default=None, max_length=64)
    pwd: str | None = Field(default=None, max_length=64)
    encryption: str | None = Field(default=None, max_length=32)
    channel: str | None = Field(default=None, max_length=16)
    bandwidth: str | None = Field(default=None, max_length=16)
    txpwr: str | None = Field(default=None, max_length=16)
    hidden: bool | None = None


class RouterRenameRequest(BaseModel):
    name: str = Field(..., min_length=1, max_length=64)
    locale: str = Field(default="Home", max_length=64)

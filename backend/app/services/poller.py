"""24/7 Background Poller syncing Xiaomi AX3000 device state & history into SQLite."""
from __future__ import annotations

import asyncio
import logging
from datetime import datetime, timezone
from typing import Any

from app.db.repositories import DeviceRepository
from app.services.device_service import DeviceService

logger = logging.getLogger("mirouter.poller")


class BackgroundPoller:
    def __init__(
        self,
        device_service: DeviceService,
        repo: DeviceRepository,
        interval_seconds: int = 15,
        retention_days: int = 60,
    ) -> None:
        self.device_service = device_service
        self.repo = repo
        self.interval_seconds = max(5, interval_seconds)
        self.retention_days = retention_days
        self._task: asyncio.Task[None] | None = None
        self._stop_event = asyncio.Event()
        self.last_poll_at: str | None = None
        self.last_error: str | None = None
        self.poll_count: int = 0
        self.started_at: str = datetime.now(timezone.utc).isoformat()
        self._cycles_since_prune = 0

    def status(self) -> dict[str, Any]:
        return {
            "running": self._task is not None and not self._task.done(),
            "interval_seconds": self.interval_seconds,
            "poll_count": self.poll_count,
            "last_poll_at": self.last_poll_at,
            "last_error": self.last_error,
            "started_at": self.started_at,
        }

    def start(self) -> None:
        if self._task is None or self._task.done():
            self._stop_event.clear()
            self._task = asyncio.create_task(self._run_loop(), name="mirouter-poller")

    async def stop(self) -> None:
        self._stop_event.set()
        if self._task:
            try:
                await asyncio.wait_for(self._task, timeout=5.0)
            except asyncio.TimeoutError:
                self._task.cancel()
            self._task = None

    async def poll_once(self) -> None:
        # If Pairing expired or previously failed to re-lock, retry locking Whitelist right away
        if self.device_service.needs_pairing_close():
            try:
                await asyncio.to_thread(self.device_service.stop_pairing, True, "timer_24x7")
            except Exception as e:
                self.last_error = str(e)
                logger.warning("Retry closing expired Pairing Mode failed: %s", e)
                return

        # Pause heavy 5-call router poll while Pairing Mode is actively scanning so AX3000 LuCI stays snappy
        if self.device_service.is_pairing_active:
            return
        try:
            await self.device_service.load_snapshot_async(
                sync_db=True,
                poll_interval_seconds=self.interval_seconds,
            )
            self.last_poll_at = datetime.now(timezone.utc).isoformat()
            self.last_error = None
            self.poll_count += 1

            self._cycles_since_prune += 1
            # Prune expired events roughly once every 6 hours
            if self._cycles_since_prune >= max(1, (6 * 3600) // self.interval_seconds):
                self._cycles_since_prune = 0
                await asyncio.to_thread(self.repo.prune_old_events, self.retention_days)
        except Exception as e:
            self.last_error = str(e)
            logger.warning("Router poll failed: %s", e)

    async def _run_loop(self) -> None:
        logger.info("Background poller started (interval=%ss)", self.interval_seconds)
        while not self._stop_event.is_set():
            await self.poll_once()
            try:
                await asyncio.wait_for(self._stop_event.wait(), timeout=self.interval_seconds)
            except asyncio.TimeoutError:
                continue
        logger.info("Background poller stopped")

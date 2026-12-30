import asyncio
import time
from collections import deque
from dataclasses import dataclass
from typing import Any
from uuid import uuid4


@dataclass
class _PendingAction:
    action_id: str
    kind: str
    arguments: dict[str, Any]
    future: asyncio.Future
    expires_at: float
    dispatched: bool = False


class ComputerActionBroker:
    """One-shot bridge from approved backend tools to the native macOS app."""

    def __init__(self, timeout_seconds: float = 45):
        self.timeout_seconds = timeout_seconds
        self._actions: dict[str, _PendingAction] = {}
        self._queue: deque[str] = deque()
        self._lock = asyncio.Lock()

    async def submit(self, kind: str, arguments: dict[str, Any]) -> dict[str, Any]:
        loop = asyncio.get_running_loop()
        action_id = str(uuid4())
        pending = _PendingAction(
            action_id=action_id,
            kind=kind,
            arguments=dict(arguments),
            future=loop.create_future(),
            expires_at=time.time() + self.timeout_seconds,
        )
        async with self._lock:
            self._actions[action_id] = pending
            self._queue.append(action_id)

        try:
            result = await asyncio.wait_for(
                asyncio.shield(pending.future),
                timeout=self.timeout_seconds,
            )
            return result
        except asyncio.TimeoutError:
            return {
                "success": False,
                "error": "JARVIS did not receive a response from the Mac app in time.",
            }
        finally:
            async with self._lock:
                self._actions.pop(action_id, None)
                try:
                    self._queue.remove(action_id)
                except ValueError:
                    pass

    async def next_action(self) -> dict[str, Any] | None:
        async with self._lock:
            while self._queue:
                action_id = self._queue.popleft()
                pending = self._actions.get(action_id)
                if pending is None or pending.dispatched:
                    continue
                pending.dispatched = True
                return {
                    "id": pending.action_id,
                    "kind": pending.kind,
                    "arguments": pending.arguments,
                    "expires_at": pending.expires_at,
                }
        return None

    async def complete(
        self,
        action_id: str,
        *,
        success: bool,
        message: str,
    ) -> bool:
        async with self._lock:
            pending = self._actions.get(action_id)
            if pending is None or pending.future.done():
                return False
            pending.future.set_result({
                "success": bool(success),
                "message": message[:1_000],
            })
            return True


computer_action_broker = ComputerActionBroker()

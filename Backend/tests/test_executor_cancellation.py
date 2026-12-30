import asyncio
import unittest
from types import SimpleNamespace
from unittest.mock import patch

from tools.executor import ToolExecutor


class ApprovedToolCancellationTests(unittest.IsolatedAsyncioTestCase):
    async def test_cancelled_approved_tool_is_marked_terminal(self):
        started = asyncio.Event()

        async def wait_for_cancellation():
            started.set()
            await asyncio.Event().wait()

        tool = SimpleNamespace(
            name="slow_write",
            permission="write",
            parameters={"type": "object", "properties": {}, "required": []},
            function=wait_for_cancellation,
        )
        claimed = {
            "success": True,
            "conversation_id": "conversation-1",
            "tool_call_id": "call-1",
            "tool_name": "slow_write",
            "arguments": {},
            "assistant_message": {"role": "assistant", "tool_calls": []},
            "agent_state": [],
            "permission": "write",
        }
        executor = ToolExecutor()

        with (
            patch("tools.executor.approval_manager.claim_execution", return_value=claimed),
            patch("tools.executor.approval_manager.complete_execution") as complete,
            patch("tools.executor.registry.get", return_value=tool),
        ):
            task = asyncio.create_task(executor.execute_approved("approval-1"))
            await asyncio.wait_for(started.wait(), timeout=1)
            task.cancel()
            with self.assertRaises(asyncio.CancelledError):
                await task

        complete.assert_called_once_with("approval-1", success=False)


if __name__ == "__main__":
    unittest.main()

import asyncio
import unittest
from unittest.mock import patch

from computer.broker import ComputerActionBroker
from tools.executor import ToolExecutor
from tools.registry import Tool


class ComputerActionBrokerTests(unittest.IsolatedAsyncioTestCase):
    async def test_action_waits_for_single_native_completion(self):
        broker = ComputerActionBroker(timeout_seconds=1)
        task = asyncio.create_task(
            broker.submit("click", {"x": 20, "y": 30, "target": "Save button"})
        )
        await asyncio.sleep(0)
        action = await broker.next_action()
        self.assertIsNotNone(action)
        self.assertEqual(action["kind"], "click")
        self.assertIsNone(await broker.next_action())
        self.assertTrue(await broker.complete(action["id"], success=True, message="Clicked."))
        self.assertFalse(await broker.complete(action["id"], success=True, message="Duplicate."))
        self.assertEqual(await task, {"success": True, "message": "Clicked."})

    async def test_unavailable_native_app_times_out_without_execution(self):
        broker = ComputerActionBroker(timeout_seconds=0.01)
        result = await broker.submit("press_key", {"key": "Return", "target": "Submit"})
        self.assertFalse(result["success"])
        self.assertIn("did not receive a response", result["error"])


class ExplicitComputerApprovalTests(unittest.IsolatedAsyncioTestCase):
    async def test_computer_action_requires_approval_even_in_always_allow_mode(self):
        tool = Tool(
            name="computer_click_test",
            description="Approved click test.",
            parameters={
                "type": "object",
                "properties": {},
                "required": [],
                "additionalProperties": False,
            },
            function=lambda: {"clicked": True},
            permission="sensitive",
            always_require_approval=True,
        )
        approval = {"id": "approval-explicit-computer"}
        executor = ToolExecutor()
        with (
            patch("tools.executor.registry.get", return_value=tool),
            patch("tools.executor.permission_manager.requires_approval", return_value=False),
            patch("tools.executor.approval_manager.create", return_value=approval) as create,
        ):
            result = await executor.execute(
                name=tool.name,
                arguments={},
                conversation_id="computer-test",
                tool_call_id="call-computer-test",
                assistant_message={"role": "assistant", "tool_calls": []},
                agent_state=[{"role": "user", "content": "click"}],
            )

        self.assertTrue(result["approval_required"])
        self.assertEqual(result["approval"], approval)
        create.assert_called_once()


if __name__ == "__main__":
    unittest.main()

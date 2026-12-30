import asyncio
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from computer.broker import ComputerActionBroker
from computer.broker import computer_action_broker
from approvals.manager import approval_manager
from memory import store
from memory.store import initialize_memory
from tools.builtin import computer_control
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

    async def test_approved_computer_tool_reaches_native_bridge_once(self):
        executor = ToolExecutor()
        arguments = {
            "x": 42,
            "y": 73,
            "target": "Save button",
            "application": "TextEdit",
        }

        with tempfile.TemporaryDirectory() as directory:
            with (
                patch.object(store, "DB_PATH", Path(directory) / "memory.sqlite3"),
                patch.object(computer_control, "computer_action_broker", computer_action_broker),
                patch("tools.executor.permission_manager.requires_approval", return_value=False),
            ):
                initialize_memory()
                approval = await executor.execute(
                    name="computer_click",
                    arguments=arguments,
                    conversation_id="computer-e2e",
                    tool_call_id="computer-click-1",
                    assistant_message={"role": "assistant", "tool_calls": []},
                    agent_state=[{
                        "role": "user",
                        "content": [
                            {"type": "text", "text": "click save"},
                            {"type": "image_url", "image_url": {"url": "data:image/jpeg;base64,test"}},
                        ],
                    }],
                )
                self.assertTrue(approval["approval_required"])
                approval_id = approval["approval"]["id"]
                self.assertIsNone(await computer_action_broker.next_action())

                self.assertTrue(
                    approval_manager.decide(approval_id, approved=True)["success"]
                )
                execution = asyncio.create_task(executor.execute_approved(approval_id))
                for _ in range(20):
                    action = await computer_action_broker.next_action()
                    if action is not None:
                        break
                    await asyncio.sleep(0)
                else:
                    self.fail("Approved computer action was not dispatched.")

                self.assertEqual(action["kind"], "click")
                self.assertEqual(action["arguments"], arguments)
                self.assertTrue(
                    await computer_action_broker.complete(
                        action["id"],
                        success=True,
                        message="Clicked approved target.",
                    )
                )
                result = await execution

        self.assertTrue(result["success"])
        self.assertEqual(result["result"]["message"], "Clicked approved target.")

    async def test_click_without_screen_image_is_blocked_before_approval(self):
        executor = ToolExecutor()
        result = await executor.execute(
            name="computer_click",
            arguments={
                "x": 100,
                "y": 200,
                "target": "New Note button",
                "application": "Notes",
            },
            conversation_id="no-screen-click",
            tool_call_id="no-screen-click-1",
            assistant_message={"role": "assistant", "tool_calls": []},
            agent_state=[{"role": "user", "content": "create a note"}],
        )

        self.assertFalse(result["success"])
        self.assertIn("fresh screenshot is required", result["error"])
        self.assertFalse(result.get("approval_required", False))

    async def test_approved_app_launch_reaches_native_bridge_once(self):
        executor = ToolExecutor()
        arguments = {
            "application": "Safari",
            "bundle_id": "com.apple.Safari",
        }

        with tempfile.TemporaryDirectory() as directory:
            with (
                patch.object(store, "DB_PATH", Path(directory) / "memory.sqlite3"),
                patch.object(computer_control, "computer_action_broker", computer_action_broker),
                patch("tools.executor.permission_manager.requires_approval", return_value=False),
            ):
                initialize_memory()
                approval = await executor.execute(
                    name="computer_open_app",
                    arguments=arguments,
                    conversation_id="computer-open-app-e2e",
                    tool_call_id="computer-open-app-1",
                    assistant_message={"role": "assistant", "tool_calls": []},
                    agent_state=[{"role": "user", "content": "open Safari"}],
                )
                self.assertTrue(approval["approval_required"])
                approval_id = approval["approval"]["id"]
                self.assertIsNone(await computer_action_broker.next_action())

                self.assertTrue(approval_manager.decide(approval_id, approved=True)["success"])
                execution = asyncio.create_task(executor.execute_approved(approval_id))
                for _ in range(20):
                    action = await computer_action_broker.next_action()
                    if action is not None:
                        break
                    await asyncio.sleep(0)
                else:
                    self.fail("Approved app launch was not dispatched.")

                self.assertEqual(action["kind"], "open_app")
                self.assertEqual(action["arguments"], arguments)
                self.assertTrue(
                    await computer_action_broker.complete(
                        action["id"],
                        success=True,
                        message="Opened the approved application.",
                    )
                )
                result = await execution

        self.assertTrue(result["success"])
        self.assertEqual(result["result"]["message"], "Opened the approved application.")

    async def test_approved_shortcut_reaches_native_bridge_once(self):
        executor = ToolExecutor()
        arguments = {
            "shortcut": "Command+S",
            "target": "current document",
            "application": "TextEdit",
        }

        with tempfile.TemporaryDirectory() as directory:
            with (
                patch.object(store, "DB_PATH", Path(directory) / "memory.sqlite3"),
                patch.object(computer_control, "computer_action_broker", computer_action_broker),
                patch("tools.executor.permission_manager.requires_approval", return_value=False),
            ):
                initialize_memory()
                approval = await executor.execute(
                    name="computer_press_shortcut",
                    arguments=arguments,
                    conversation_id="computer-shortcut-e2e",
                    tool_call_id="computer-shortcut-1",
                    assistant_message={"role": "assistant", "tool_calls": []},
                    agent_state=[{"role": "user", "content": "save this document"}],
                )
                self.assertTrue(approval["approval_required"])
                approval_id = approval["approval"]["id"]
                self.assertIsNone(await computer_action_broker.next_action())

                self.assertTrue(approval_manager.decide(approval_id, approved=True)["success"])
                execution = asyncio.create_task(executor.execute_approved(approval_id))
                for _ in range(20):
                    action = await computer_action_broker.next_action()
                    if action is not None:
                        break
                    await asyncio.sleep(0)
                else:
                    self.fail("Approved shortcut was not dispatched.")

                self.assertEqual(action["kind"], "press_shortcut")
                self.assertEqual(action["arguments"], arguments)
                self.assertTrue(
                    await computer_action_broker.complete(
                        action["id"],
                        success=True,
                        message="Pressed the approved shortcut.",
                    )
                )
                result = await execution

        self.assertTrue(result["success"])
        self.assertEqual(result["result"]["message"], "Pressed the approved shortcut.")


if __name__ == "__main__":
    unittest.main()

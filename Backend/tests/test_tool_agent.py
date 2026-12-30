import json
import unittest
from unittest.mock import AsyncMock, patch

from agents import tool_agent
from agents.orchestrator import PendingApprovalError, SYSTEM_PROMPT
from api import routes
from tools.executor import ToolExecutor


def tool_call(call_id: str, name: str) -> dict:
    return {
        "id": call_id,
        "type": "function",
        "function": {"name": name, "arguments": "{}"},
    }


class ToolAgentApprovalTests(unittest.IsolatedAsyncioTestCase):
    async def test_system_prompt_routes_mac_requests_to_computer_tools(self):
        self.assertIn("Use the provided computer tools", SYSTEM_PROMPT)
        self.assertIn("Do not use get_system_info as a substitute", SYSTEM_PROMPT)
        self.assertIn("Apple Notes is com.apple.Notes", SYSTEM_PROMPT)
        self.assertIn("Use computer_click only when a current screenshot is attached", SYSTEM_PROMPT)
        self.assertIn("For a new Apple Notes note without a screenshot", SYSTEM_PROMPT)
        self.assertIn("Wait for each result", SYSTEM_PROMPT)

    async def test_non_streaming_endpoint_returns_conflict_for_pending_approval(self):
        with patch.object(
            routes,
            "process_message",
            new=AsyncMock(side_effect=PendingApprovalError("Resolve approval first.")),
        ):
            with self.assertRaises(routes.HTTPException) as raised:
                await routes.chat_endpoint(routes.ChatRequest(
                    message="new message",
                    conversation_id="conversation-1",
                ))

        self.assertEqual(raised.exception.status_code, 409)
        self.assertEqual(raised.exception.detail, "Resolve approval first.")

    async def test_streaming_endpoint_surfaces_pending_approval_conflict(self):
        async def blocked_stream(**kwargs):
            raise PendingApprovalError("Resolve approval first.")
            yield {}

        with patch.object(routes, "stream_message", new=blocked_stream):
            response = await routes.chat_stream_endpoint(routes.ChatRequest(
                message="new message",
                conversation_id="conversation-1",
            ))
            chunks = [chunk async for chunk in response.body_iterator]

        payload = json.loads(chunks[0].removeprefix("data: ").strip())
        self.assertEqual(payload["error"]["message"], "Resolve approval first.")

    async def test_conversation_endpoint_returns_saved_history(self):
        history = [
            {"role": "user", "content": "remember this"},
            {"role": "assistant", "content": "I have it."},
        ]
        with patch.object(routes, "get_history", return_value=history) as get_history:
            response = await routes.get_conversation("conversation-1")

        self.assertEqual(response["conversation_id"], "conversation-1")
        self.assertEqual(response["messages"], history)
        get_history.assert_called_once_with("conversation-1", limit=100)

    async def test_executor_enforces_nested_types_and_constraints(self):
        tool = type("StubTool", (), {
            "name": "bounded_write",
            "parameters": {
                "type": "object",
                "properties": {
                    "count": {"type": "integer", "minimum": 1, "maximum": 3},
                    "label": {"type": "string", "minLength": 2},
                },
                "required": ["count", "label"],
                "additionalProperties": False,
            },
        })()
        executor = ToolExecutor()
        with patch("tools.executor.registry.get", return_value=tool):
            valid, valid_error = executor._validate(
                "bounded_write", {"count": 2, "label": "ok"}
            )
            _, invalid_error = executor._validate(
                "bounded_write", {"count": True, "label": "x"}
            )

        self.assertIs(valid, tool)
        self.assertIsNone(valid_error)
        self.assertEqual(invalid_error["error"], "arguments.count must be integer.")

    async def test_non_streaming_endpoint_returns_pending_approval_payload(self):
        approval = {"id": "approval-1", "tool_name": "write_file"}
        with patch.object(
            routes,
            "process_message",
            new=AsyncMock(return_value={
                "approval_required": True,
                "approval": approval,
            }),
        ):
            response = await routes.chat_endpoint(routes.ChatRequest(
                message="write a file",
                conversation_id="conversation-1",
            ))

        self.assertTrue(response["approval_required"])
        self.assertEqual(response["approval"], approval)
        self.assertEqual(response["conversation_id"], "conversation-1")

    async def test_chat_endpoint_rejects_invalid_screen_image(self):
        with patch.object(routes, "process_message", new=AsyncMock()) as process:
            with self.assertRaises(routes.HTTPException) as raised:
                await routes.chat_endpoint(routes.ChatRequest(
                    message="Inspect this",
                    conversation_id="conversation-1",
                    image_base64="bm90LWEtanBlZw==",
                ))

        self.assertEqual(raised.exception.status_code, 415)
        process.assert_not_awaited()

    async def test_non_streaming_agent_returns_approval_context(self):
        assistant = {"role": "assistant", "tool_calls": [tool_call("write-1", "write_file")]}
        approval = {"id": "approval-1", "tool_name": "write_file"}

        with (
            patch.object(tool_agent, "chat_completion", new=AsyncMock(return_value=assistant)),
            patch.object(
                tool_agent.executor,
                "execute",
                new=AsyncMock(return_value={"approval_required": True, "approval": approval}),
            ) as execute,
        ):
            messages = [{"role": "user", "content": "write it"}]
            result = await tool_agent.run_agent(
                messages,
                conversation_id="conversation-1",
            )

        self.assertEqual(result, {"approval_required": True, "approval": approval})
        self.assertEqual(execute.await_args.kwargs["conversation_id"], "conversation-1")
        self.assertEqual(execute.await_args.kwargs["agent_state"], messages)

    async def test_mixed_calls_resume_in_order_without_repeating_completed_calls(self):
        assistant = {
            "role": "assistant",
            "tool_calls": [
                tool_call("read-1", "read_status"),
                tool_call("write-1", "write_first"),
                tool_call("write-2", "write_second"),
            ],
        }
        messages = [assistant]
        execute_calls = []

        async def execute(**kwargs):
            execute_calls.append(kwargs["tool_call_id"])
            if kwargs["tool_call_id"] == "read-1":
                return {"success": True, "result": "ready"}
            return {
                "approval_required": True,
                "approval": {"id": "approval-2", "tool_name": kwargs["name"]},
            }

        with patch.object(tool_agent.executor, "execute", new=AsyncMock(side_effect=execute)):
            first_pause = await tool_agent._execute_unfinished_tool_calls(
                messages,
                assistant,
                "conversation-1",
            )

        self.assertEqual(first_pause["approval"]["id"], "approval-2")
        self.assertEqual(execute_calls, ["read-1", "write-1"])
        self.assertEqual(messages[1]["tool_call_id"], "read-1")

        approval_context = {
            "conversation_id": "conversation-1",
            "tool_call_id": "write-1",
            "assistant_message": assistant,
            "agent_state": messages,
        }
        decision = {"success": True, **approval_context}

        with (
            patch.object(tool_agent.approval_manager, "decide", return_value=decision),
            patch.object(
                tool_agent.executor,
                "execute_approved",
                new=AsyncMock(return_value={
                    "success": True,
                    "result": "written",
                    "approval_context": approval_context,
                }),
            ),
            patch.object(
                tool_agent.executor,
                "execute",
                new=AsyncMock(return_value={
                    "approval_required": True,
                    "approval": {"id": "approval-3", "tool_name": "write_second"},
                }),
            ) as execute_remaining,
        ):
            events = [event async for event in tool_agent.resume_agent("approval-2", True)]

        self.assertEqual(events, [{
            "type": "approval_required",
            "approval": {"id": "approval-3", "tool_name": "write_second"},
        }])
        self.assertEqual(execute_calls, ["read-1", "write-1"])
        self.assertEqual(execute_remaining.await_args.kwargs["tool_call_id"], "write-2")
        tool_results = [m["tool_call_id"] for m in messages if m.get("role") == "tool"]
        self.assertEqual(tool_results, ["read-1", "write-1"])

    async def test_malformed_arguments_become_tool_error(self):
        assistant = {
            "role": "assistant",
            "tool_calls": [{
                "id": "bad-1",
                "function": {"name": "read_status", "arguments": "[]"},
            }],
        }
        messages = [assistant]

        result = await tool_agent._execute_unfinished_tool_calls(
            messages,
            assistant,
            "conversation-1",
        )

        self.assertIsNone(result)
        stored = json.loads(messages[-1]["content"])
        self.assertFalse(stored["success"])
        self.assertIn("JSON object", stored["error"])


if __name__ == "__main__":
    unittest.main()

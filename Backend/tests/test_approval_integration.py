import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import AsyncMock, patch

from fastapi.testclient import TestClient

from agents import tool_agent
from api.auth import require_api_token
from main import app
from memory import store
from tools.registry import Tool, registry


class ApprovalAPIIntegrationTests(unittest.TestCase):
    def test_non_streaming_approval_resume_executes_once(self):
        tool_name = "test_approval_integration_write"
        executions = []

        def write_probe(value: str):
            executions.append(value)
            return {"written": value}

        tool = Tool(
            name=tool_name,
            description="Test-only write tool for approval integration.",
            parameters={
                "type": "object",
                "properties": {"value": {"type": "string"}},
                "required": ["value"],
                "additionalProperties": False,
            },
            function=write_probe,
            permission="write",
        )
        registry.register(tool)
        app.dependency_overrides[require_api_token] = lambda: "test-token"

        first_completion = {
            "role": "assistant",
            "tool_calls": [{
                "id": "integration-call-1",
                "type": "function",
                "function": {
                    "name": tool_name,
                    "arguments": json.dumps({"value": "approved payload"}),
                },
            }],
        }
        final_completion = {"role": "assistant", "content": "The write completed."}

        async def stream_reply(*, messages, model):
            yield "The write completed."

        try:
            with tempfile.TemporaryDirectory() as directory:
                with patch.object(store, "DB_PATH", Path(directory) / "memory.sqlite3"):
                    with (
                        patch.object(
                            tool_agent,
                            "chat_completion",
                            new=AsyncMock(side_effect=[first_completion, final_completion]),
                        ),
                        patch("services.llm.stream_chat", new=stream_reply),
                        TestClient(app) as client,
                    ):
                        response = client.post(
                            "/chat",
                            headers={"X-JARVIS-Token": "test-token"},
                            json={
                                "message": "write the probe",
                                "conversation_id": "integration-conversation",
                            },
                        )
                        self.assertEqual(response.status_code, 200)
                        body = response.json()
                        self.assertTrue(body["approval_required"])

                        approval_id = body["approval"]["id"]
                        resumed = client.post(
                            f"/approvals/{approval_id}/decision",
                            headers={"X-JARVIS-Token": "test-token"},
                            json={"approved": True},
                        )
                        self.assertEqual(resumed.status_code, 200)
                        self.assertIn("The write completed.", resumed.text)

                        duplicate = client.post(
                            f"/approvals/{approval_id}/decision",
                            headers={"X-JARVIS-Token": "test-token"},
                            json={"approved": True},
                        )
                        self.assertEqual(duplicate.status_code, 200)
                        self.assertIn("already completed", duplicate.text)

                        history = client.get(
                            "/conversations/integration-conversation",
                            headers={"X-JARVIS-Token": "test-token"},
                        )
                        self.assertEqual(history.status_code, 200)
                        self.assertEqual(
                            [item["role"] for item in history.json()["messages"]],
                            ["user", "assistant"],
                        )
        finally:
            registry._tools.pop(tool_name, None)
            app.dependency_overrides.pop(require_api_token, None)

        self.assertEqual(executions, ["approved payload"])


if __name__ == "__main__":
    unittest.main()

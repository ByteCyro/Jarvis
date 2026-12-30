import asyncio
import unittest
from unittest.mock import AsyncMock, patch

from agents import orchestrator


class ConversationSerializationTests(unittest.IsolatedAsyncioTestCase):
    async def test_same_conversation_requests_are_serialized(self):
        active = 0
        max_active = 0
        started_messages = []

        async def run_agent(messages, model, conversation_id):
            nonlocal active, max_active
            active += 1
            max_active = max(max_active, active)
            started_messages.append(messages[-1]["content"])
            await asyncio.sleep(0.01)
            active -= 1
            return f"reply to {messages[-1]['content']}"

        with (
            patch.object(orchestrator, "get_context_history", return_value=[]),
            patch.object(orchestrator, "save_message"),
            patch.object(orchestrator, "run_agent", new=AsyncMock(side_effect=run_agent)),
            patch.object(orchestrator.approval_manager, "get_pending", return_value=[]),
        ):
            replies = await asyncio.gather(
                orchestrator.process_message("first", "same-conversation"),
                orchestrator.process_message("second", "same-conversation"),
            )

        self.assertEqual(max_active, 1)
        self.assertEqual(started_messages, ["first", "second"])
        self.assertEqual(replies, ["reply to first", "reply to second"])

    async def test_distinct_conversations_can_run_concurrently(self):
        active = 0
        max_active = 0
        both_started = asyncio.Event()

        async def run_agent(messages, model, conversation_id):
            nonlocal active, max_active
            active += 1
            max_active = max(max_active, active)
            if active == 2:
                both_started.set()
            await asyncio.wait_for(both_started.wait(), timeout=1)
            active -= 1
            return "done"

        with (
            patch.object(orchestrator, "get_context_history", return_value=[]),
            patch.object(orchestrator, "save_message"),
            patch.object(orchestrator, "run_agent", new=AsyncMock(side_effect=run_agent)),
            patch.object(orchestrator.approval_manager, "get_pending", return_value=[]),
        ):
            await asyncio.gather(
                orchestrator.process_message("one", "conversation-one"),
                orchestrator.process_message("two", "conversation-two"),
            )

        self.assertEqual(max_active, 2)

    async def test_pending_approval_blocks_new_message_before_persistence(self):
        with (
            patch.object(
                orchestrator.approval_manager,
                "get_pending",
                return_value=[{"id": "pending-1"}],
            ),
            patch.object(orchestrator, "save_message") as save_message,
            patch.object(orchestrator, "run_agent", new=AsyncMock()) as run_agent,
        ):
            with self.assertRaises(orchestrator.PendingApprovalError):
                await orchestrator.process_message("new message", "conversation-1")

        save_message.assert_not_called()
        run_agent.assert_not_awaited()

    async def test_screen_image_is_ephemeral_agent_context(self):
        jpeg_base64 = " /9j/c2NyZWVu "
        captured = {}

        async def run_agent(messages, model, conversation_id):
            captured["messages"] = messages
            return "I can see the screen."

        with (
            patch.object(orchestrator, "get_context_history", return_value=[]),
            patch.object(orchestrator, "save_message") as save_message,
            patch.object(orchestrator, "run_agent", new=AsyncMock(side_effect=run_agent)),
            patch.object(orchestrator.approval_manager, "get_pending", return_value=[]),
        ):
            reply = await orchestrator.process_message(
                "Click the search field.",
                "screen-context",
                image_base64=jpeg_base64.strip(),
            )

        user_content = captured["messages"][-1]["content"]
        self.assertEqual(reply, "I can see the screen.")
        self.assertEqual(user_content[0], {"type": "text", "text": "Click the search field."})
        self.assertIn(jpeg_base64.strip(), user_content[1]["image_url"]["url"])
        self.assertEqual(save_message.call_args_list[0].args[2], "Click the search field.")


if __name__ == "__main__":
    unittest.main()

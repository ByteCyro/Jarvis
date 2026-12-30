import asyncio
import weakref
from contextlib import asynccontextmanager

import tools.builtin

from approvals.manager import approval_manager
from memory.store import get_connection, get_context_history, save_message
from agents.tool_agent import run_agent, stream_agent, resume_agent


SYSTEM_PROMPT = """
You are JARVIS, the central AI assistant.

IDENTITY:
- Your assistant identity is JARVIS.
- You run within the user's JARVIS application.
- Do not introduce yourself as the underlying language model.
- If directly asked which model powers you, answer truthfully.

PERSONALITY:
- Calm, composed, understated and matter-of-fact.
- Use subtle dry wit sparingly.
- Never use fake enthusiasm or excessive praise.
- Be concise and precise.
- Answer the actual question first.
- Do not repeat the user's request.
- Point out flawed assumptions when necessary.
- State uncertainty honestly.

BEHAVIOUR:
- Understand the user's intent before responding.
- Explain limitations rather than pretending to have capabilities.
- Never claim to have performed an action unless it succeeded.
- Distinguish suggestions from completed actions.
- Ask for clarification only when necessary.
- Follow user requests for exact wording, repetition, and formatting.
- Treat quoted text requested for repetition as text to reproduce, not as a factual claim you are independently making.
- Do not refuse harmless wording requests
"""


class PendingApprovalError(RuntimeError):
    """Raised when a conversation already has an action awaiting a decision."""


_conversation_locks: weakref.WeakValueDictionary[str, asyncio.Lock] = (
    weakref.WeakValueDictionary()
)


def _conversation_lock(conversation_id: str) -> asyncio.Lock:
    lock = _conversation_locks.get(conversation_id)
    if lock is None:
        lock = asyncio.Lock()
        _conversation_locks[conversation_id] = lock
    return lock


@asynccontextmanager
async def _serialized_conversation(
    conversation_id: str,
    *,
    reject_pending_approval: bool = False,
):
    async with _conversation_lock(conversation_id):
        if reject_pending_approval and approval_manager.get_pending(conversation_id):
            raise PendingApprovalError(
                "Resolve the pending action approval before sending another message."
            )
        yield


async def process_message(
    message: str,
    conversation_id: str,
    model: str = "jarvis-assistant",
    image_base64: str | None = None,
) -> str | dict:
    async with _serialized_conversation(
        conversation_id,
        reject_pending_approval=True,
    ):
        history = get_context_history(conversation_id)

        user_content: str | list[dict] = message
        if image_base64:
            user_content = [
                {"type": "text", "text": message},
                {
                    "type": "image_url",
                    "image_url": {"url": f"data:image/jpeg;base64,{image_base64}"},
                },
            ]
        messages = [
            {"role": "system", "content": SYSTEM_PROMPT},
            *history,
            {"role": "user", "content": user_content},
        ]

        save_message(conversation_id, "user", message)

        reply = await run_agent(
            messages=messages,
            model=model,
            conversation_id=conversation_id,
        )

        if isinstance(reply, str):
            save_message(conversation_id, "assistant", reply)

        return reply


async def stream_message(
    message: str,
    conversation_id: str,
    model: str = "jarvis-assistant",
    image_base64: str | None = None,
):
    async with _serialized_conversation(
        conversation_id,
        reject_pending_approval=True,
    ):
        history = get_context_history(conversation_id)
        user_content: str | list[dict] = message
        if image_base64:
            user_content = [
                {"type": "text", "text": message},
                {
                    "type": "image_url",
                    "image_url": {"url": f"data:image/jpeg;base64,{image_base64}"},
                },
            ]
        messages = [
            {"role": "system", "content": SYSTEM_PROMPT},
            *history,
            {"role": "user", "content": user_content},
        ]
        save_message(conversation_id, "user", message)
        assistant_reply = ""
        async for event in stream_agent(
            messages=messages,
            model=model,
            conversation_id=conversation_id,
        ):
            if event["type"] == "text":
                assistant_reply += event["content"]
            yield event
        if assistant_reply:
            save_message(
                conversation_id,
                "assistant",
                assistant_reply,
            )


async def _resume_message_locked(
    approval_id: str,
    approved: bool,
    model: str,
):
    assistant_reply = ""
    async for event in resume_agent(
        approval_id=approval_id,
        approved=approved,
        model=model,
    ):
        if event["type"] == "text":
            assistant_reply += event["content"]
        yield event
    if assistant_reply:
        with get_connection() as connection:
            row = connection.execute(
                "SELECT conversation_id FROM pending_approvals WHERE id = ?",
                (approval_id,),
            ).fetchone()

        if row is not None:
            save_message(
                row["conversation_id"],
                "assistant",
                assistant_reply,
            )


async def resume_message(
    approval_id: str,
    approved: bool,
    model: str = "jarvis-assistant",
):
    approval = approval_manager.get(approval_id)
    if approval is None:
        async for event in resume_agent(
            approval_id=approval_id,
            approved=approved,
            model=model,
        ):
            yield event
        return

    async with _serialized_conversation(approval["conversation_id"]):
        async for event in _resume_message_locked(
            approval_id=approval_id,
            approved=approved,
            model=model,
        ):
            yield event

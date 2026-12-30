import json
from typing import Any

from approvals.manager import approval_manager
from services.llm import chat_completion
from tools.registry import registry
from tools.executor import executor


MAX_TOOL_ROUNDS = 5


def _parse_arguments(raw_arguments: Any) -> dict:
    if isinstance(raw_arguments, dict):
        return raw_arguments
    if raw_arguments is None:
        return {}
    if not isinstance(raw_arguments, str):
        raise TypeError("Tool arguments must be a JSON object.")
    arguments = json.loads(raw_arguments or "{}")
    if not isinstance(arguments, dict):
        raise TypeError("Tool arguments must be a JSON object.")
    return arguments


def _completed_tool_call_ids(messages: list[dict]) -> set[str]:
    return {
        message["tool_call_id"]
        for message in messages
        if message.get("role") == "tool"
        and isinstance(message.get("tool_call_id"), str)
    }


async def _execute_unfinished_tool_calls(
    messages: list[dict],
    assistant_message: dict,
    conversation_id: str | None,
) -> dict | None:
    """Execute a model response's calls in order, stopping at approval.

    Tool results are appended immediately. If a later call needs approval,
    the saved agent state therefore contains all earlier results. On resume,
    calls with an existing result are skipped and the remaining calls continue.
    """
    completed_ids = _completed_tool_call_ids(messages)

    for tool_call in assistant_message.get("tool_calls", []):
        if not isinstance(tool_call, dict):
            continue

        tool_call_id = tool_call.get("id")
        if not isinstance(tool_call_id, str) or not tool_call_id:
            continue
        if tool_call_id in completed_ids:
            continue

        function = tool_call.get("function") or {}
        tool_name = function.get("name")
        if not isinstance(tool_name, str) or not tool_name:
            result = {
                "success": False,
                "error": "Tool request is missing a function name.",
            }
        else:
            try:
                arguments = _parse_arguments(function.get("arguments", "{}"))
                result = await executor.execute(
                    name=tool_name,
                    arguments=arguments,
                    conversation_id=conversation_id,
                    tool_call_id=tool_call_id,
                    assistant_message=assistant_message,
                    agent_state=messages,
                )
            except (ValueError, TypeError, KeyError) as error:
                result = {
                    "success": False,
                    "error": f"Invalid tool request: {error}",
                }

        if result.get("approval_required"):
            return result

        messages.append({
            "role": "tool",
            "tool_call_id": tool_call_id,
            "content": json.dumps(result),
        })
        completed_ids.add(tool_call_id)

    return None


async def run_agent(
    messages: list[dict],
    model: str = "jarvis-assistant",
    conversation_id: str | None = None,
) -> str | dict:
    tool_definitions = registry.get_model_definitions()

    for _ in range(MAX_TOOL_ROUNDS):
        assistant_message = await chat_completion(
            messages=messages,
            model=model,
            tools=tool_definitions,
        )
        tool_calls = assistant_message.get("tool_calls", [])

        if not tool_calls:
            return assistant_message.get("content") or ""

        messages.append(assistant_message)
        approval = await _execute_unfinished_tool_calls(
            messages,
            assistant_message,
            conversation_id,
        )
        if approval is not None:
            return {
                "approval_required": True,
                "approval": approval["approval"],
            }

    return "I reached the maximum number of tool execution rounds."


async def stream_agent(
    messages: list[dict],
    model: str = "jarvis-assistant",
    conversation_id: str | None = None,
):
    from services.llm import stream_chat

    tool_definitions = registry.get_model_definitions()

    for _ in range(MAX_TOOL_ROUNDS):
        assistant_message = await chat_completion(
            messages=messages,
            model=model,
            tools=tool_definitions,
        )
        tool_calls = assistant_message.get("tool_calls", [])

        if not tool_calls:
            break

        messages.append(assistant_message)
        approval = await _execute_unfinished_tool_calls(
            messages,
            assistant_message,
            conversation_id,
        )
        if approval is not None:
            yield {
                "type": "approval_required",
                "approval": approval["approval"],
            }
            return
    else:
        yield {
            "type": "text",
            "content": "I reached the maximum number of tool execution rounds.",
        }
        return

    async for chunk in stream_chat(messages=messages, model=model):
        yield {"type": "text", "content": chunk}


async def resume_agent(
    approval_id: str,
    approved: bool,
    model: str = "jarvis-assistant",
):
    decision = approval_manager.decide(
        approval_id=approval_id,
        approved=approved,
    )
    if not decision["success"]:
        yield {"type": "error", "message": decision["error"]}
        return

    if approved:
        result = await executor.execute_approved(approval_id)
        if "approval_context" not in result:
            yield {
                "type": "error",
                "message": result.get("error", "Tool execution failed."),
            }
            return
        approval_context = result.pop("approval_context")
    else:
        approval_context = decision
        result = {
            "success": False,
            "error": "Tool execution was rejected by the user.",
        }

    messages = approval_context.get("agent_state")
    if not isinstance(messages, list):
        yield {"type": "error", "message": "Approval context is unavailable."}
        return

    tool_result = {key: value for key, value in result.items() if key != "approval_context"}
    messages.append({
        "role": "tool",
        "tool_call_id": approval_context["tool_call_id"],
        "content": json.dumps(tool_result),
    })

    assistant_message = approval_context.get("assistant_message")
    if isinstance(assistant_message, dict):
        approval = await _execute_unfinished_tool_calls(
            messages,
            assistant_message,
            approval_context.get("conversation_id"),
        )
        if approval is not None:
            yield {
                "type": "approval_required",
                "approval": approval["approval"],
            }
            return

    async for event in stream_agent(
        messages=messages,
        model=model,
        conversation_id=approval_context.get("conversation_id"),
    ):
        yield event

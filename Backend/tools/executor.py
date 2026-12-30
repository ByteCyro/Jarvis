import inspect
from typing import Any

from tools.registry import registry
from permissions.manager import permission_manager
from approvals.manager import approval_manager


def _matches_json_type(value: Any, expected: str) -> bool:
    if expected == "object":
        return isinstance(value, dict)
    if expected == "array":
        return isinstance(value, list)
    if expected == "string":
        return isinstance(value, str)
    if expected == "boolean":
        return isinstance(value, bool)
    if expected == "integer":
        return isinstance(value, int) and not isinstance(value, bool)
    if expected == "number":
        return isinstance(value, (int, float)) and not isinstance(value, bool)
    if expected == "null":
        return value is None
    return True


def _validate_value(value: Any, schema: dict, path: str) -> str | None:
    expected = schema.get("type")
    if isinstance(expected, str) and not _matches_json_type(value, expected):
        return f"{path} must be {expected}."
    if isinstance(expected, list) and not any(
        _matches_json_type(value, item) for item in expected
    ):
        return f"{path} has an invalid type."

    if "enum" in schema and value not in schema["enum"]:
        return f"{path} must be one of the allowed values."

    if isinstance(value, str):
        if len(value) < schema.get("minLength", 0):
            return f"{path} is shorter than allowed."
        if "maxLength" in schema and len(value) > schema["maxLength"]:
            return f"{path} is longer than allowed."

    if isinstance(value, (int, float)) and not isinstance(value, bool):
        if "minimum" in schema and value < schema["minimum"]:
            return f"{path} is below the allowed minimum."
        if "maximum" in schema and value > schema["maximum"]:
            return f"{path} is above the allowed maximum."

    if isinstance(value, list):
        if len(value) < schema.get("minItems", 0):
            return f"{path} has too few items."
        if "maxItems" in schema and len(value) > schema["maxItems"]:
            return f"{path} has too many items."
        item_schema = schema.get("items")
        if isinstance(item_schema, dict):
            for index, item in enumerate(value):
                error = _validate_value(item, item_schema, f"{path}[{index}]")
                if error:
                    return error

    if isinstance(value, dict):
        properties = schema.get("properties", {})
        required = schema.get("required", [])
        missing = [key for key in required if key not in value]
        if missing:
            return f"{path} is missing required properties: {missing}."
        if schema.get("additionalProperties") is False:
            unexpected = [key for key in value if key not in properties]
            if unexpected:
                return f"{path} has unexpected properties: {unexpected}."
        for key, item in value.items():
            item_schema = properties.get(key)
            if isinstance(item_schema, dict):
                error = _validate_value(item, item_schema, f"{path}.{key}")
                if error:
                    return error

    return None


class ToolExecutor:

    def _validate(
        self,
        name: str,
        arguments: dict[str, Any],
    ):
        tool = registry.get(name)

        if tool is None:
            return None, {"success": False, "error": f"Unknown tool: {name}"}

        if not isinstance(arguments, dict):
            return None, {
                "success": False,
                "error": "Tool arguments must be an object.",
            }

        schema_error = _validate_value(arguments, tool.parameters, "arguments")
        if schema_error:
            return None, {
                "success": False,
                "error": schema_error,
            }

        return tool, None

    async def _run_tool(self, tool, arguments: dict) -> dict:
        try:
            result = tool.function(**arguments)

            if inspect.isawaitable(result):
                result = await result

            return {
                "success": True,
                "tool": tool.name,
                "result": result,
            }

        except Exception:
            return {
                "success": False,
                "tool": tool.name,
                "error": "Tool execution failed.",
            }

    async def execute(
        self,
        name: str,
        arguments: dict[str, Any],
        conversation_id: str | None = None,
        tool_call_id: str | None = None,
        assistant_message: dict | None = None,
        agent_state: list[dict] | None = None,
    ) -> dict:
        tool, error = self._validate(name, arguments)
        if error:
            return error
        if name == "computer_click" and not _has_screen_image(agent_state):
            return {
                "success": False,
                "tool": name,
                "error": "A fresh screenshot is required to ground a click. Share the screen, then retry.",
            }
        if (
            tool.always_require_approval
            or permission_manager.requires_approval(tool.permission)
        ):
            if not all([
                conversation_id,
                tool_call_id,
                assistant_message,
                agent_state,
            ]):
                return {
                    "success": False,
                    "error": "Approval context is missing.",
                }

            approval = approval_manager.create(
                conversation_id=conversation_id,
                tool_call_id=tool_call_id,
                tool_name=name,
                arguments=arguments,
                permission=tool.permission,
                assistant_message=assistant_message,
                agent_state=agent_state,
            )
            return {
                "success": False,
                "approval_required": True,
                "approval": approval,
            }
        return await self._run_tool(tool, arguments)

    async def execute_approved(self, approval_id: str) -> dict:
        claimed = approval_manager.claim_execution(approval_id)
        if not claimed["success"]:
            return claimed

        approval_context = {
            "conversation_id": claimed["conversation_id"],
            "tool_call_id": claimed["tool_call_id"],
            "tool_name": claimed["tool_name"],
            "arguments": claimed["arguments"],
            "assistant_message": claimed["assistant_message"],
            "agent_state": claimed["agent_state"],
            "permission": claimed["permission"],
        }

        tool, error = self._validate(
            claimed["tool_name"],
            claimed["arguments"],
        )

        if error:
            approval_manager.complete_execution(
                approval_id,
                success=False,
            )
            error["approval_context"] = approval_context
            return error

        if tool.permission != claimed["permission"]:
            approval_manager.complete_execution(
                approval_id,
                success=False,
            )
            return {
                "success": False,
                "error": "Tool permissions changed after approval.",
                "approval_context": approval_context,
            }

        try:
            result = await self._run_tool(
                tool,
                claimed["arguments"],
            )
        except BaseException:
            # The tool may have crossed its side-effect boundary before
            # cancellation. Mark it terminal and never make it claimable again.
            approval_manager.complete_execution(
                approval_id,
                success=False,
            )
            raise

        approval_manager.complete_execution(
            approval_id,
            success=result["success"],
        )

        result["approval_context"] = approval_context
        return result


executor = ToolExecutor()


def _has_screen_image(messages: list[dict] | None) -> bool:
    if not isinstance(messages, list):
        return False
    return any(
        isinstance(part, dict) and part.get("type") == "image_url"
        for message in messages
        if isinstance(message, dict) and isinstance(message.get("content"), list)
        for part in message["content"]
    )

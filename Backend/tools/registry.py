
from dataclasses import dataclass
from typing import Any, Callable, Literal


PermissionLevel = Literal["read", "write", "sensitive"]


@dataclass
class Tool:
    name: str
    description: str
    parameters: dict
    function: Callable
    permission: PermissionLevel = "read"
    requires_approval: bool = False
    always_require_approval: bool = False

    def __post_init__(self):
        allowed_permissions = {"read", "write", "sensitive"}

        if self.permission not in allowed_permissions:
            raise ValueError(
                f"Invalid permission level: {self.permission}"
            )

        if self.permission in {"write", "sensitive"}:
            self.requires_approval = True


class ToolRegistry:
    def __init__(self):
        self._tools: dict[str, Tool] = {}

    def register(self, tool: Tool):
        if tool.name in self._tools:
            raise ValueError(f"Tool already registered: {tool.name}")

        self._tools[tool.name] = tool

    def get(self, name: str) -> Tool | None:
        return self._tools.get(name)

    def list_tools(self) -> list[Tool]:
        return list(self._tools.values())

    def get_model_definitions(self) -> list[dict[str, Any]]:
        return [
            {
                "type": "function",
                "function": {
                    "name": tool.name,
                    "description": tool.description,
                    "parameters": tool.parameters,
                },
            }
            for tool in self._tools.values()
        ]


registry = ToolRegistry()

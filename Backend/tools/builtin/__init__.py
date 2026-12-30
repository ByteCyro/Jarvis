from tools.registry import Tool, registry
from tools.builtin.system_info import get_system_info
from tools.builtin.computer_control import (
    click_screen,
    open_application,
    press_key,
    press_shortcut,
    type_text,
)


registry.register(
    Tool(
        name="get_system_info",
        description="Get basic information about the system running the JARVIS backend.",
        parameters={
            "type": "object",
            "properties": {},
            "required": [],
            "additionalProperties": False,
        },
        function=get_system_info,
        requires_approval=False,
    )
)

_TARGET_DESCRIPTION = {
    "type": "string",
    "minLength": 3,
    "maxLength": 120,
    "description": "Briefly identify the visible UI target for the action.",
}
_APPLICATION_DESCRIPTION = {
    "type": "string",
    "minLength": 2,
    "maxLength": 80,
    "description": "The frontmost macOS app name expected when this action runs.",
}

registry.register(
    Tool(
        name="computer_open_app",
        description=(
            "Open or bring an installed macOS application to the front using its exact bundle identifier. "
            "Ask the user before launching and explain which app will open. The user must approve every "
            "launch, even when other tools are set to Always Allow."
        ),
        parameters={
            "type": "object",
            "properties": {
                "application": _APPLICATION_DESCRIPTION,
                "bundle_id": {
                    "type": "string",
                    "minLength": 3,
                    "maxLength": 180,
                    "description": "Exact macOS bundle identifier for the requested installed application.",
                },
            },
            "required": ["application", "bundle_id"],
            "additionalProperties": False,
        },
        function=open_application,
        permission="sensitive",
        always_require_approval=True,
    )
)

registry.register(
    Tool(
        name="computer_click",
        description=(
            "Click a visible on-screen target at point coordinates. Explain what will be clicked. "
            "The user must approve every click, even when other tools are set to Always Allow."
        ),
        parameters={
            "type": "object",
            "properties": {
                "x": {"type": "integer", "minimum": 0, "maximum": 10000},
                "y": {"type": "integer", "minimum": 0, "maximum": 10000},
                "target": _TARGET_DESCRIPTION,
                "application": _APPLICATION_DESCRIPTION,
            },
            "required": ["x", "y", "target", "application"],
            "additionalProperties": False,
        },
        function=click_screen,
        permission="sensitive",
        always_require_approval=True,
    )
)

registry.register(
    Tool(
        name="computer_type_text",
        description=(
            "Type the exact supplied text into the named visible UI target. "
            "The user must approve every typed string, even when other tools are set to Always Allow."
        ),
        parameters={
            "type": "object",
            "properties": {
                "text": {"type": "string", "minLength": 1, "maxLength": 300},
                "target": _TARGET_DESCRIPTION,
                "application": _APPLICATION_DESCRIPTION,
            },
            "required": ["text", "target", "application"],
            "additionalProperties": False,
        },
        function=type_text,
        permission="sensitive",
        always_require_approval=True,
    )
)

registry.register(
    Tool(
        name="computer_press_key",
        description=(
            "Press one basic key in the named visible UI target. Supported keys: Return, Tab, Escape, "
            "Space, Backspace, and the four arrow keys. Modifier shortcuts are not supported. "
            "The user must approve every key press, even when other tools are set to Always Allow."
        ),
        parameters={
            "type": "object",
            "properties": {
                "key": {
                    "type": "string",
                    "enum": ["Return", "Tab", "Escape", "Space", "Backspace", "Up", "Down", "Left", "Right"],
                },
                "target": _TARGET_DESCRIPTION,
                "application": _APPLICATION_DESCRIPTION,
            },
            "required": ["key", "target", "application"],
            "additionalProperties": False,
        },
        function=press_key,
        permission="sensitive",
        always_require_approval=True,
    )
)

registry.register(
    Tool(
        name="computer_press_shortcut",
        description=(
            "Press one supported keyboard shortcut in the named visible UI target. Supported shortcuts: "
            "Command+A, Command+C, Command+F, Command+L, Command+N, Command+O, Command+P, Command+R, "
            "Command+S, Command+T, Command+V, Command+W, Command+X, Command+Z, and Command+Shift+Z. "
            "State the exact shortcut and its purpose before it runs. The user must approve every shortcut."
        ),
        parameters={
            "type": "object",
            "properties": {
                "shortcut": {
                    "type": "string",
                    "enum": [
                        "Command+A", "Command+C", "Command+F", "Command+L", "Command+N",
                        "Command+O", "Command+P", "Command+R", "Command+S", "Command+T",
                        "Command+V", "Command+W", "Command+X", "Command+Z", "Command+Shift+Z",
                    ],
                },
                "target": _TARGET_DESCRIPTION,
                "application": _APPLICATION_DESCRIPTION,
            },
            "required": ["shortcut", "target", "application"],
            "additionalProperties": False,
        },
        function=press_shortcut,
        permission="sensitive",
        always_require_approval=True,
    )
)


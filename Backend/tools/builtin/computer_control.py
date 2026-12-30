from computer.broker import computer_action_broker


async def open_application(application: str, bundle_id: str) -> dict:
    return await computer_action_broker.submit(
        "open_app",
        {"application": application, "bundle_id": bundle_id},
    )


async def click_screen(x: int, y: int, target: str, application: str) -> dict:
    return await computer_action_broker.submit(
        "click",
        {"x": x, "y": y, "target": target, "application": application},
    )


async def type_text(text: str, target: str, application: str) -> dict:
    return await computer_action_broker.submit(
        "type_text",
        {"text": text, "target": target, "application": application},
    )


async def press_key(key: str, target: str, application: str) -> dict:
    return await computer_action_broker.submit(
        "press_key",
        {"key": key, "target": target, "application": application},
    )


async def press_shortcut(shortcut: str, target: str, application: str) -> dict:
    return await computer_action_broker.submit(
        "press_shortcut",
        {"shortcut": shortcut, "target": target, "application": application},
    )

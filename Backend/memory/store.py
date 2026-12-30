import sqlite3
from pathlib import Path
from datetime import datetime, timezone

PROJECT_ROOT = Path(__file__).resolve().parents[2]
DB_PATH = PROJECT_ROOT / "Data" / "jarvis_memory.db"
DEFAULT_CONTEXT_CHAR_BUDGET = 24_000


def get_connection():
    DB_PATH.parent.mkdir(parents=True, exist_ok=True)

    connection = sqlite3.connect(DB_PATH)
    connection.row_factory = sqlite3.Row
    return connection


def initialize_memory():
    with get_connection() as connection:
        connection.execute("""
            CREATE TABLE IF NOT EXISTS messages (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                conversation_id TEXT NOT NULL,
                role TEXT NOT NULL,
                content TEXT NOT NULL,
                created_at TEXT NOT NULL
            )
        """)

        connection.execute("""
            CREATE TABLE IF NOT EXISTS permission_settings (
                id INTEGER PRIMARY KEY CHECK (id = 1),
                mode TEXT NOT NULL,
                custom_allowed TEXT NOT NULL
            )
        """)

        connection.execute("""
            CREATE TABLE IF NOT EXISTS pending_approvals (
                id TEXT PRIMARY KEY,
                conversation_id TEXT NOT NULL,
                tool_call_id TEXT NOT NULL,
                tool_name TEXT NOT NULL,
                arguments_json TEXT NOT NULL,
                permission TEXT NOT NULL,
                status TEXT NOT NULL DEFAULT 'pending',
                created_at TEXT NOT NULL,
                expires_at TEXT NOT NULL,
                decided_at TEXT
            )
        """)

        columns = {
            row["name"]
            for row in connection.execute(
                "PRAGMA table_info(pending_approvals)"
            ).fetchall()
        }
        if "assistant_message_json" not in columns:
            connection.execute("""
                ALTER TABLE pending_approvals
                ADD COLUMN assistant_message_json TEXT
            """)

        if "agent_state_json" not in columns:
            connection.execute("""
                ALTER TABLE pending_approvals
                ADD COLUMN agent_state_json TEXT
            """)

        connection.execute("""
            CREATE INDEX IF NOT EXISTS idx_pending_approvals
            ON pending_approvals(conversation_id, status)
        """)

        connection.execute("""
            CREATE INDEX IF NOT EXISTS idx_conversation
            ON messages(conversation_id, id)
        """)


def save_message(conversation_id: str, role: str, content: str):
    with get_connection() as connection:
        connection.execute(
            """
            INSERT INTO messages
            (conversation_id, role, content, created_at)
            VALUES (?, ?, ?, ?)
            """,
            (
                conversation_id,
                role,
                content,
                datetime.now(timezone.utc).isoformat(),
            ),
        )


def get_history(conversation_id: str, limit: int = 30):
    with get_connection() as connection:
        rows = connection.execute(
            """
            SELECT role, content
            FROM messages
            WHERE conversation_id = ?
            ORDER BY id DESC
            LIMIT ?
            """,
            (conversation_id, limit),
        ).fetchall()

    return [
        {"role": row["role"], "content": row["content"]}
        for row in reversed(rows)
    ]


def get_context_history(
    conversation_id: str,
    limit: int = 30,
    max_chars: int = DEFAULT_CONTEXT_CHAR_BUDGET,
):
    """Return recent conversation context within a character budget.

    Complete user turns are selected newest-first, then restored to
    chronological order. If the latest turn is larger than the budget, its
    user message is preserved and assistant text is clipped to the remaining
    space. An assistant message without a preceding user turn is ignored.
    """
    if limit <= 0 or max_chars <= 0:
        return []

    history = get_history(conversation_id, limit=limit)
    turns = []
    current_turn = []
    for message in history:
        if message["role"] == "user":
            if current_turn:
                turns.append(current_turn)
            current_turn = [message]
        elif message["role"] == "assistant" and current_turn:
            current_turn.append(message)
    if current_turn:
        turns.append(current_turn)

    selected_reversed = []
    used_chars = 0
    for turn in reversed(turns):
        turn_chars = sum(len(message["content"]) for message in turn)
        if used_chars + turn_chars <= max_chars:
            selected_reversed.append(turn)
            used_chars += turn_chars
            continue

        if not selected_reversed:
            user_message = turn[0]
            if len(user_message["content"]) >= max_chars:
                selected_reversed.append([{
                    "role": "user",
                    "content": user_message["content"][:max_chars],
                }])
            else:
                partial_turn = [user_message]
                remaining = max_chars - len(user_message["content"])
                for assistant_message in turn[1:]:
                    if remaining <= 0:
                        break
                    partial_turn.append({
                        "role": "assistant",
                        "content": assistant_message["content"][:remaining],
                    })
                    remaining -= min(
                        remaining,
                        len(assistant_message["content"]),
                    )
                selected_reversed.append(partial_turn)
        break

    return [
        message
        for turn in reversed(selected_reversed)
        for message in turn
    ]

import json
import uuid

from datetime import datetime, timedelta, timezone

from memory.store import get_connection


APPROVAL_TTL_MINUTES = 5


class ApprovalManager:

    def get(self, approval_id: str) -> dict | None:
        with get_connection() as connection:
            row = connection.execute(
                """
                SELECT id, conversation_id, status
                FROM pending_approvals
                WHERE id = ?
                """,
                (approval_id,),
            ).fetchone()

        if row is None:
            return None
        return {
            "id": row["id"],
            "conversation_id": row["conversation_id"],
            "status": row["status"],
        }

    def create(
        self,
        conversation_id: str,
        tool_call_id: str,
        tool_name: str,
        arguments: dict,
        permission: str,
        assistant_message: dict,
        agent_state: list[dict],
    ) -> dict:

        approval_id = str(uuid.uuid4())
        safe_agent_state = _without_inline_images(agent_state)

        now = datetime.now(timezone.utc)
        expires_at = now + timedelta(
            minutes=APPROVAL_TTL_MINUTES
        )

        with get_connection() as connection:
            connection.execute(
                """
                INSERT INTO pending_approvals (
                    id,
                    conversation_id,
                    tool_call_id,
                    tool_name,
                    arguments_json,
                    permission,
                    status,
                    created_at,
                    expires_at,
                    assistant_message_json,
                    agent_state_json
                )
                VALUES (?, ?, ?, ?, ?, ?, 'pending', ?, ?, ?, ?)
                """,
                (
                    approval_id,
                    conversation_id,
                    tool_call_id,
                    tool_name,
                    json.dumps(arguments),
                    permission,
                    now.isoformat(),
                    expires_at.isoformat(),
                    json.dumps(assistant_message),
                    json.dumps(safe_agent_state),
                ),
            )

        return {
            "id": approval_id,
            "conversation_id": conversation_id,
            "tool_name": tool_name,
            "permission": permission,
            "arguments": arguments,
            "status": "pending",
            "expires_at": expires_at.isoformat(),
        }

    def get_pending(self, conversation_id: str | None = None):

        now = datetime.now(timezone.utc).isoformat()

        with get_connection() as connection:

            connection.execute(
                """
                UPDATE pending_approvals
                SET status = 'expired'
                WHERE status = 'pending'
                AND expires_at <= ?
                """,
                (now,),
            )

            if conversation_id:
                rows = connection.execute(
                    """
                    SELECT *
                    FROM pending_approvals
                    WHERE status = 'pending'
                    AND conversation_id = ?
                    ORDER BY created_at
                    """,
                    (conversation_id,),
                ).fetchall()
            else:
                rows = connection.execute(
                    """
                    SELECT *
                    FROM pending_approvals
                    WHERE status = 'pending'
                    ORDER BY created_at
                    """
                ).fetchall()

        return [
            {
                "id": row["id"],
                "conversation_id": row["conversation_id"],
                "tool_call_id": row["tool_call_id"],
                "tool_name": row["tool_name"],
                "arguments": json.loads(row["arguments_json"]),
                "assistant_message": (
                    json.loads(row["assistant_message_json"])
                    if row["assistant_message_json"]
                    else None
                ),
                "agent_state": (
                    json.loads(row["agent_state_json"])
                    if row["agent_state_json"]
                    else None
                ),
                "permission": row["permission"],
                "status": row["status"],
                "expires_at": row["expires_at"],
            }
            for row in rows
        ]

    def decide(self, approval_id: str, approved: bool) -> dict:
        now = datetime.now(timezone.utc).isoformat()

        with get_connection() as connection:
            connection.execute("BEGIN IMMEDIATE")
            row = connection.execute(
                """
                SELECT *
                FROM pending_approvals
                WHERE id = ?
                """,
                (approval_id,),
            ).fetchone()

            if row is None:
                return {"success": False, "error": "Approval not found."}

            if row["status"] != "pending":
                return {
                    "success": False,
                    "error": f"Approval is already {row['status']}.",
                }

            if row["expires_at"] <= now:
                connection.execute(
                    """
                    UPDATE pending_approvals
                    SET status = 'expired'
                    WHERE id = ? AND status = 'pending'
                    """,
                    (approval_id,),
                )
                return {"success": False, "error": "Approval expired."}

            status = "approved" if approved else "rejected"
            connection.execute(
                """
                UPDATE pending_approvals
                SET status = ?, decided_at = ?
                WHERE id = ? AND status = 'pending'
                """,
                (status, now, approval_id),
            )
            return {
                "success": True,
                "approval_id": approval_id,
                "status": status,
                "conversation_id": row["conversation_id"],
                "tool_call_id": row["tool_call_id"],
                "tool_name": row["tool_name"],
                "arguments": json.loads(row["arguments_json"]),
                "assistant_message": (
                    json.loads(row["assistant_message_json"])
                    if row["assistant_message_json"]
                    else None
                ),
                "agent_state": (
                    json.loads(row["agent_state_json"])
                    if row["agent_state_json"]
                    else None
                ),
                "permission": row["permission"],
            }

    def claim_execution(self, approval_id: str) -> dict:
        with get_connection() as connection:
            connection.execute("BEGIN IMMEDIATE")
            cursor = connection.execute(
                """
                UPDATE pending_approvals
                SET status = 'executing'
                WHERE id = ?
                AND status = 'approved'
                AND expires_at > ?
                """,
                (
                    approval_id,
                    datetime.now(timezone.utc).isoformat(),
                ),
            )
            if cursor.rowcount != 1:
                return {
                    "success": False,
                    "error": "Approval is unavailable or already claimed.",
                }

            row = connection.execute(
                """
                SELECT *
                FROM pending_approvals
                WHERE id = ?
                """,
                (approval_id,),
            ).fetchone()

            return {
                "success": True,
                "approval_id": approval_id,
                "status": "executing",
                "conversation_id": row["conversation_id"],
                "tool_call_id": row["tool_call_id"],
                "tool_name": row["tool_name"],
                "arguments": json.loads(row["arguments_json"]),
                "assistant_message": (
                    json.loads(row["assistant_message_json"])
                    if row["assistant_message_json"]
                    else None
                ),
                "agent_state": (
                    json.loads(row["agent_state_json"])
                    if row["agent_state_json"]
                    else None
                ),
                "permission": row["permission"],
            }

    def complete_execution(
        self,
        approval_id: str,
        success: bool,
    ) -> dict:
        if not isinstance(success, bool):
            raise ValueError("Success must be a boolean.")

        status = "completed" if success else "failed"
        with get_connection() as connection:
            cursor = connection.execute(
                """
                UPDATE pending_approvals
                SET status = ?
                WHERE id = ?
                AND status = 'executing'
                """,
                (status, approval_id),
            )
            if cursor.rowcount != 1:
                return {
                    "success": False,
                    "error": "Approval is not in the executing state.",
                }

        return {
            "success": True,
            "approval_id": approval_id,
            "status": status,
        }


approval_manager = ApprovalManager()


def _without_inline_images(messages: list[dict]) -> list[dict]:
    """Remove screen pixels from approval state persisted across app restarts."""
    sanitized = []
    for message in messages:
        item = dict(message)
        content = item.get("content")
        if isinstance(content, list):
            item["content"] = [
                part if part.get("type") != "image_url"
                else {"type": "text", "text": "[Screen image omitted after action planning.]"}
                for part in content
                if isinstance(part, dict)
            ]
        sanitized.append(item)
    return sanitized

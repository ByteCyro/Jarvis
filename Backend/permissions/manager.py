
import json
from enum import Enum

from memory.store import get_connection


class PermissionMode(str, Enum):
    PROTECTED = "protected"
    ALWAYS_ALLOW = "always_allow"
    CUSTOM = "custom"


class PermissionManager:

    def __init__(self):
        self.mode = PermissionMode.PROTECTED

        self.custom_allowed = {
            "read": True,
            "write": False,
            "sensitive": False,
        }

    def load_settings(self):
        with get_connection() as connection:
            row = connection.execute(
                """
                SELECT mode, custom_allowed
                FROM permission_settings
                WHERE id = 1
                """
            ).fetchone()

        if row is None:
            self.save_settings()
            return

        try:
            self.mode = PermissionMode(row["mode"])

            saved = json.loads(row["custom_allowed"])

            for permission in self.custom_allowed:
                if isinstance(saved.get(permission), bool):
                    self.custom_allowed[permission] = saved[permission]

        except (ValueError, TypeError, json.JSONDecodeError):
            self.mode = PermissionMode.PROTECTED
            self.custom_allowed = {
                "read": True,
                "write": False,
                "sensitive": False,
            }
            self.save_settings()

    def save_settings(self):
        with get_connection() as connection:
            connection.execute(
                """
                INSERT INTO permission_settings
                (id, mode, custom_allowed)
                VALUES (1, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    mode = excluded.mode,
                    custom_allowed = excluded.custom_allowed
                """,
                (
                    self.mode.value,
                    json.dumps(self.custom_allowed),
                ),
            )

    def requires_approval(self, permission: str) -> bool:
        if self.mode == PermissionMode.ALWAYS_ALLOW:
            return False

        if self.mode == PermissionMode.PROTECTED:
            return permission != "read"

        if self.mode == PermissionMode.CUSTOM:
            return not self.custom_allowed.get(permission, False)

        return True

    def set_mode(self, mode: str):
        self.mode = PermissionMode(mode)
        self.save_settings()

    def set_custom_permission(
        self,
        permission: str,
        allowed: bool,
    ):
        if permission not in self.custom_allowed:
            raise ValueError("Invalid permission category.")

        if not isinstance(allowed, bool):
            raise TypeError("Permission setting must be a boolean.")

        self.custom_allowed[permission] = allowed
        self.save_settings()


permission_manager = PermissionManager()

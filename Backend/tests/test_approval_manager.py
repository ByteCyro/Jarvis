import sqlite3
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from approvals.manager import ApprovalManager
from memory import store


class ApprovalManagerTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.database = Path(self.temp_dir.name) / "approvals.sqlite3"
        self.db_patch = patch.object(store, "DB_PATH", self.database)
        self.db_patch.start()
        store.initialize_memory()
        self.manager = ApprovalManager()

    def tearDown(self):
        self.db_patch.stop()
        self.temp_dir.cleanup()

    def create_approval(self):
        return self.manager.create(
            conversation_id="conversation-1",
            tool_call_id="call-1",
            tool_name="write_probe",
            arguments={"value": "safe"},
            permission="write",
            assistant_message={"role": "assistant", "tool_calls": []},
            agent_state=[{"role": "user", "content": "write"}],
        )

    def expire(self, approval_id):
        with sqlite3.connect(self.database) as connection:
            connection.execute(
                "UPDATE pending_approvals SET expires_at = ? WHERE id = ?",
                ("2000-01-01T00:00:00+00:00", approval_id),
            )

    def test_rejection_is_terminal_and_cannot_be_claimed(self):
        approval = self.create_approval()

        decision = self.manager.decide(approval["id"], approved=False)
        repeated = self.manager.decide(approval["id"], approved=True)
        claim = self.manager.claim_execution(approval["id"])

        self.assertTrue(decision["success"])
        self.assertEqual(decision["status"], "rejected")
        self.assertFalse(repeated["success"])
        self.assertFalse(claim["success"])

    def test_expired_approval_cannot_be_decided_or_claimed(self):
        approval = self.create_approval()
        self.expire(approval["id"])

        decision = self.manager.decide(approval["id"], approved=True)
        claim = self.manager.claim_execution(approval["id"])

        self.assertFalse(decision["success"])
        self.assertEqual(decision["error"], "Approval expired.")
        self.assertFalse(claim["success"])
        self.assertEqual(self.manager.get_pending(), [])

    def test_execution_approval_can_be_claimed_only_once(self):
        approval = self.create_approval()
        decision = self.manager.decide(approval["id"], approved=True)

        first_claim = self.manager.claim_execution(approval["id"])
        second_claim = self.manager.claim_execution(approval["id"])

        self.assertTrue(decision["success"])
        self.assertTrue(first_claim["success"])
        self.assertEqual(first_claim["status"], "executing")
        self.assertFalse(second_claim["success"])

    def test_screen_image_is_removed_from_persisted_approval_context(self):
        approval = self.manager.create(
            conversation_id="conversation-1",
            tool_call_id="call-screen",
            tool_name="computer_click",
            arguments={"x": 1, "y": 2},
            permission="sensitive",
            assistant_message={"role": "assistant", "tool_calls": []},
            agent_state=[{
                "role": "user",
                "content": [
                    {"type": "text", "text": "Click the search field."},
                    {"type": "image_url", "image_url": {
                        "url": "data:image/jpeg;base64,private-screen-pixels"
                    }},
                ],
            }],
        )

        persisted = self.manager.get_pending("conversation-1")[0]["agent_state"]
        serialized = str(persisted)
        self.assertNotIn("private-screen-pixels", serialized)
        self.assertIn("Screen image omitted", serialized)


if __name__ == "__main__":
    unittest.main()

import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from memory import store


class ConversationMemoryTests(unittest.TestCase):
    def test_history_is_scoped_ordered_and_limited(self):
        with tempfile.TemporaryDirectory() as directory:
            database = Path(directory) / "jarvis-test.sqlite3"
            with patch.object(store, "DB_PATH", database):
                store.initialize_memory()
                store.save_message("conversation-a", "user", "first")
                store.save_message("conversation-b", "user", "other")
                store.save_message("conversation-a", "assistant", "second")
                store.save_message("conversation-a", "user", "third")

                history = store.get_history("conversation-a", limit=2)
                other = store.get_history("conversation-b")

        self.assertEqual(history, [
            {"role": "assistant", "content": "second"},
            {"role": "user", "content": "third"},
        ])
        self.assertEqual(other, [{"role": "user", "content": "other"}])

    def test_context_budget_keeps_recent_complete_turns(self):
        with tempfile.TemporaryDirectory() as directory:
            database = Path(directory) / "context.sqlite3"
            with patch.object(store, "DB_PATH", database):
                store.initialize_memory()
                store.save_message("context", "user", "old request")
                store.save_message("context", "assistant", "old answer")
                store.save_message("context", "user", "latest request")
                store.save_message("context", "assistant", "latest answer")

                recent_pair = store.get_context_history("context", max_chars=27)
                clipped_turn = store.get_context_history("context", max_chars=20)

        self.assertEqual(recent_pair, [
            {"role": "user", "content": "latest request"},
            {"role": "assistant", "content": "latest answer"},
        ])
        self.assertEqual(clipped_turn, [
            {"role": "user", "content": "latest request"},
            {"role": "assistant", "content": "latest"},
        ])

    def test_context_history_honors_message_limit_and_empty_budget(self):
        with tempfile.TemporaryDirectory() as directory:
            database = Path(directory) / "context-limit.sqlite3"
            with patch.object(store, "DB_PATH", database):
                store.initialize_memory()
                store.save_message("context", "user", "one")
                store.save_message("context", "assistant", "two")
                store.save_message("context", "user", "three")

                limited = store.get_context_history("context", limit=2)
                empty = store.get_context_history("context", max_chars=0)

        self.assertEqual(limited, [{"role": "user", "content": "three"}])
        self.assertEqual(empty, [])


if __name__ == "__main__":
    unittest.main()

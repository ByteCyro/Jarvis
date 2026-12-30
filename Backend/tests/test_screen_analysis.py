import base64
import unittest
from unittest.mock import AsyncMock, patch

from fastapi.testclient import TestClient

from api.auth import require_api_token
from main import app


class ScreenAnalysisTests(unittest.TestCase):
    def setUp(self):
        app.dependency_overrides[require_api_token] = lambda: "test-token"

    def tearDown(self):
        app.dependency_overrides.pop(require_api_token, None)

    def test_screenshot_is_sent_to_local_model_and_reply_returned(self):
        jpeg = b"\xff\xd8\xfftest-jpeg-data\xff\xd9"
        with (
            patch("api.routes.llm_chat", new=AsyncMock(return_value="A browser is open.")) as model,
            TestClient(app) as client,
        ):
            response = client.post(
                "/screen/describe",
                headers={"X-JARVIS-Token": "test-token"},
                json={
                    "image_base64": base64.b64encode(jpeg).decode("ascii"),
                    "question": "What is open?",
                },
            )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), {"reply": "A browser is open."})
        model.assert_awaited_once()
        content = model.await_args.kwargs["messages"][0]["content"]
        self.assertEqual(content[0]["text"], "What is open?")
        self.assertIn(base64.b64encode(jpeg).decode("ascii"), content[1]["image_url"]["url"])

    def test_invalid_screenshot_is_rejected_before_model_call(self):
        with (
            patch("api.routes.llm_chat", new=AsyncMock()) as model,
            TestClient(app) as client,
        ):
            response = client.post(
                "/screen/describe",
                headers={"X-JARVIS-Token": "test-token"},
                json={"image_base64": base64.b64encode(b"not a jpeg").decode("ascii")},
            )

        self.assertEqual(response.status_code, 415)
        model.assert_not_awaited()


if __name__ == "__main__":
    unittest.main()

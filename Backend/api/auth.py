import hmac
from pathlib import Path

from fastapi import HTTPException, Security
from fastapi.security import APIKeyHeader


TOKEN_FILE = Path.home() / ".config" / "jarvis" / "api-token"

api_key_header = APIKeyHeader(
    name="X-JARVIS-Token",
    auto_error=False,
)


def load_api_token() -> str:
    try:
        token = TOKEN_FILE.read_text().strip()
    except OSError:
        raise RuntimeError("JARVIS API token file is unavailable.")

    if not token:
        raise RuntimeError("JARVIS API token is empty.")

    return token


async def require_api_token(
    supplied_token: str | None = Security(api_key_header),
):
    expected_token = load_api_token()

    if (
        supplied_token is None
        or not hmac.compare_digest(supplied_token, expected_token)
    ):
        raise HTTPException(
            status_code=401,
            detail="Invalid or missing JARVIS API token.",
        )
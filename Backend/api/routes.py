import base64
import binascii
import json

from fastapi import APIRouter, HTTPException, Depends
from fastapi.responses import StreamingResponse
from pydantic import BaseModel, Field
from agents.orchestrator import (
    process_message,
    stream_message,
    resume_message,
    PendingApprovalError,
)
from approvals.manager import approval_manager
from memory.store import get_history
from permissions.manager import permission_manager
from api.auth import require_api_token
from services.llm import chat as llm_chat
from computer.broker import computer_action_broker

router = APIRouter()


def _validated_jpeg_base64(encoded: str | None) -> str | None:
    if encoded is None:
        return None
    if encoded.startswith("data:"):
        encoded = encoded.partition(",")[2]
    if len(encoded) > 16_000_000:
        raise HTTPException(status_code=413, detail="Screenshot is too large.")
    try:
        image_bytes = base64.b64decode(encoded, validate=True)
    except (binascii.Error, ValueError):
        raise HTTPException(status_code=400, detail="Screenshot data is invalid.")
    if not image_bytes or len(image_bytes) > 12_000_000:
        raise HTTPException(status_code=413, detail="Screenshot is empty or too large.")
    if not image_bytes.startswith(b"\xff\xd8\xff"):
        raise HTTPException(status_code=415, detail="Screenshot must be a JPEG image.")
    return encoded


class ChatRequest(BaseModel):
    message: str
    conversation_id: str
    model: str = "jarvis-assistant"
    image_base64: str | None = None


class ScreenDescriptionRequest(BaseModel):
    image_base64: str
    question: str = "Describe what is visible on my screen and help with the current task."
    model: str = "jarvis-assistant"


class ComputerActionResultRequest(BaseModel):
    success: bool
    message: str = Field(default="", max_length=1_000)


@router.get("/computer/actions/next", dependencies=[Depends(require_api_token)])
async def next_computer_action():
    return {"action": await computer_action_broker.next_action()}


@router.post(
    "/computer/actions/{action_id}/result",
    dependencies=[Depends(require_api_token)],
)
async def complete_computer_action(
    action_id: str,
    request: ComputerActionResultRequest,
):
    completed = await computer_action_broker.complete(
        action_id,
        success=request.success,
        message=request.message,
    )
    if not completed:
        raise HTTPException(status_code=404, detail="Computer action is no longer pending.")
    return {"success": True}


@router.post("/screen/describe", dependencies=[Depends(require_api_token)])
async def describe_screen(request: ScreenDescriptionRequest):
    """Analyze one user-submitted screenshot without persisting its pixels."""
    encoded = _validated_jpeg_base64(request.image_base64)
    assert encoded is not None

    question = request.question.strip()[:2_000]
    if not question:
        question = "Describe what is visible on my screen."
    messages = [{
        "role": "user",
        "content": [
            {"type": "text", "text": question},
            {
                "type": "image_url",
                "image_url": {"url": f"data:image/jpeg;base64,{encoded}"},
            },
        ],
    }]
    try:
        reply = await llm_chat(messages=messages, model=request.model)
    except Exception:
        raise HTTPException(
            status_code=502,
            detail="JARVIS could not analyze the screenshot with the local model.",
        )
    return {"reply": reply}


class PermissionModeRequest(BaseModel):
    mode: str


class CustomPermissionRequest(BaseModel):
    permission: str
    allowed: bool


class ApprovalDecisionRequest(BaseModel):
    approved: bool


@router.get("/permissions", dependencies=[Depends(require_api_token)])
async def get_permissions():
    return {
        "mode": permission_manager.mode.value,
        "custom_allowed": permission_manager.custom_allowed,
    }


@router.get(
    "/approvals",
    dependencies=[Depends(require_api_token)],
)
async def get_pending_approvals():
    approvals = approval_manager.get_pending()
    return {
        "approvals": [
            {
                "id": item["id"],
                "conversation_id": item["conversation_id"],
                "tool_name": item["tool_name"],
                "arguments": item["arguments"],
                "permission": item["permission"],
                "status": item["status"],
                "expires_at": item["expires_at"],
            }
            for item in approvals
        ]
    }


@router.get(
    "/conversations/{conversation_id}",
    dependencies=[Depends(require_api_token)],
)
async def get_conversation(conversation_id: str):
    return {
        "conversation_id": conversation_id,
        "messages": get_history(conversation_id, limit=100),
    }


@router.put("/permissions/mode", dependencies=[Depends(require_api_token)])
async def update_permission_mode(request: PermissionModeRequest):
    try:
        permission_manager.set_mode(request.mode)
        return {
            "success": True,
            "mode": permission_manager.mode.value,
        }
    except ValueError:
        raise HTTPException(
            status_code=400,
            detail="Invalid permission mode.",
        )


@router.put("/permissions/custom", dependencies=[Depends(require_api_token)])
async def update_custom_permission(request: CustomPermissionRequest):
    try:
        permission_manager.set_custom_permission(
            request.permission,
            request.allowed,
        )
        return {
            "success": True,
            "permission": request.permission,
            "allowed": request.allowed,
        }
    except (ValueError, TypeError):
        raise HTTPException(
            status_code=400,
            detail="Invalid permission setting.",
        )


@router.get("/health")
async def health():
    return {
        "status": "ok",
        "service": "JARVIS API"
    }


@router.post("/chat", dependencies=[Depends(require_api_token)])
async def chat_endpoint(request: ChatRequest):
    image_base64 = _validated_jpeg_base64(request.image_base64)
    try:
        result = await process_message(
            message=request.message,
            conversation_id=request.conversation_id,
            model=request.model,
            image_base64=image_base64,
        )

        if isinstance(result, dict) and result.get("approval_required"):
            return {
                "approval_required": True,
                "approval": result["approval"],
                "model": request.model,
                "conversation_id": request.conversation_id,
            }

        return {
            "reply": result,
            "model": request.model,
            "conversation_id": request.conversation_id
        }

    except PendingApprovalError as error:
        raise HTTPException(status_code=409, detail=str(error))
    except Exception:
        raise HTTPException(
            status_code=502,
            detail="JARVIS could not complete the model request."
        )


@router.post("/chat/stream", dependencies=[Depends(require_api_token)])
async def chat_stream_endpoint(request: ChatRequest):
    image_base64 = _validated_jpeg_base64(request.image_base64)

    async def generate():
        try:
            async for event in stream_message(
                message=request.message,
                conversation_id=request.conversation_id,
                model=request.model,
                image_base64=image_base64,
            ):
                if event["type"] == "text":
                    data = {
                        "choices": [
                            {
                                "delta": {
                                    "content": event["content"]
                                }
                            }
                        ]
                    }
                elif event["type"] == "approval_required":
                    data = {
                        "type": "approval_required",
                        "approval": event["approval"],
                    }
                else:
                    continue

                yield f"data: {json.dumps(data)}\n\n"

            yield "data: [DONE]\n\n"

        except PendingApprovalError as error:
            yield f"data: {json.dumps({'error': {'message': str(error)}})}\n\n"
        except Exception:
            error = {
                "error": {
                    "message": "JARVIS could not complete the model request."
                }
            }

            yield f"data: {json.dumps(error)}\n\n"

    return StreamingResponse(
        generate(),
        media_type="text/event-stream",
        headers={
            "Cache-Control": "no-cache",
            "X-Accel-Buffering": "no",
        },
    )


@router.post(
    "/approvals/{approval_id}/decision",
    dependencies=[Depends(require_api_token)],
)
async def approval_decision_endpoint(
    approval_id: str,
    request: ApprovalDecisionRequest,
):
    async def generate():
        try:
            async for event in resume_message(
                approval_id=approval_id,
                approved=request.approved,
            ):
                if event["type"] == "text":
                    data = {
                        "choices": [
                            {
                                "delta": {
                                    "content": event["content"]
                                }
                            }
                        ]
                    }
                elif event["type"] == "approval_required":
                    data = {
                        "type": "approval_required",
                        "approval": event["approval"],
                    }
                elif event["type"] == "error":
                    data = {
                        "error": {
                            "message": event["message"]
                        }
                    }
                else:
                    continue
                yield f"data: {json.dumps(data)}\n\n"

            yield "data: [DONE]\n\n"
        except Exception:
            error = {
                "error": {
                    "message": "JARVIS could not complete the model request."
                }
            }
            yield f"data: {json.dumps(error)}\n\n"

    return StreamingResponse(
        generate(),
        media_type="text/event-stream",
        headers={
            "Cache-Control": "no-cache",
            "X-Accel-Buffering": "no",
        },
    )

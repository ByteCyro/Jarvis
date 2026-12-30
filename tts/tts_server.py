import io
from pathlib import Path

import numpy as np
import soundfile as sf
from fastapi import FastAPI, HTTPException
from fastapi.responses import Response
from pydantic import BaseModel, Field
from kokoro_onnx import Kokoro

BASE_DIR = Path(__file__).resolve().parent

MODEL_PATH = BASE_DIR / "kokoro-v1.0.onnx"
VOICE_DB_PATH = BASE_DIR / "voices-v1.0.bin"
CUSTOM_VOICE_PATH = BASE_DIR / "jarvis_custom_voice.npy"

app = FastAPI(title="JARVIS Neural Speech Service")

tts = None
custom_voice = None


@app.on_event("startup")
def load_tts():
    global tts, custom_voice

    print("Loading Kokoro model...")

    tts = Kokoro(
        str(MODEL_PATH),
        str(VOICE_DB_PATH)
    )

    custom_voice = np.load(
        CUSTOM_VOICE_PATH
    ).astype(np.float32)

    print("JARVIS neural voice loaded.")


class SpeechRequest(BaseModel):
    text: str = Field(min_length=1, max_length=3000)
    speed: float = Field(default=1.0, ge=0.8, le=1.2)


@app.get("/health")
def health():
    return {
        "status": "ready" if tts is not None else "loading",
        "engine": "Kokoro ONNX",
        "voice": "JARVIS Custom British Blend"
    }


@app.post("/speak")
def speak(request: SpeechRequest):
    if tts is None or custom_voice is None:
        raise HTTPException(
            status_code=503,
            detail="TTS engine is not ready."
        )

    text = request.text.strip()

    if not text:
        raise HTTPException(
            status_code=400,
            detail="Speech text cannot be empty."
        )

    try:
        samples, sample_rate = tts.create(
            text,
            voice=custom_voice,
            speed=request.speed,
            lang="en-gb",
            sentence_pause=0.25,
            clause_pause=0.10
        )

        audio_buffer = io.BytesIO()

        sf.write(
            audio_buffer,
            samples,
            sample_rate,
            format="WAV"
        )

        return Response(
            content=audio_buffer.getvalue(),
            media_type="audio/wav",
            headers={
                "Content-Disposition": "inline; filename=jarvis.wav"
            }
        )

    except Exception as error:
        raise HTTPException(
            status_code=500,
            detail=str(error)
        )


if __name__ == "__main__":
    import uvicorn

    uvicorn.run(
        app,
        host="127.0.0.1",
        port=8765
    )

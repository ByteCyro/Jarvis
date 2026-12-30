import numpy as np
import soundfile as sf
from kokoro_onnx import Kokoro

tts = Kokoro("kokoro-v1.0.onnx", "voices-v1.0.bin")

weights = {
    "bm_daniel": 0.55,
    "bm_george": 0.35,
    "am_onyx": 0.10,
}

voice = sum(
    tts.get_voice_style(name) * weight
    for name, weight in weights.items()
).astype(np.float32)

text = """
I'm online.

I've checked the system status, and everything is running normally.

Your development environment is ready.
I can help you write code, investigate problems,
research information, and manage your projects.

What would you like me to work on?
"""

samples, sample_rate = tts.create(
    text,
    voice=voice,
    speed=1.0,
    lang="en-gb",
    sentence_pause=0.35,
    clause_pause=0.12,
)

np.save("jarvis_custom_voice.npy", voice)
sf.write("jarvis_agent_voice.wav", samples, sample_rate)

print("JARVIS agent voice generated.")

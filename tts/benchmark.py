import time
import json
import urllib.request

url = "http://127.0.0.1:8765/speak"

payload = {
    "text": "I have received your request. I am analysing the information now. Here is the result.",
    "speed": 1.0
}

data = json.dumps(payload).encode("utf-8")

request = urllib.request.Request(
    url,
    data=data,
    headers={"Content-Type": "application/json"},
    method="POST"
)

start = time.perf_counter()

try:
    with urllib.request.urlopen(request, timeout=120) as response:
        audio = response.read()
        print("HTTP:", response.status)

    elapsed = time.perf_counter() - start

    print(f"Time: {elapsed:.3f} seconds")
    print("Audio bytes:", len(audio))

    with open("/tmp/jarvis_latency_test.wav", "wb") as file:
        file.write(audio)

    print("WAV saved successfully.")

except Exception as error:
    print("Error:", error)

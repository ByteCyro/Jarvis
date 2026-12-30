import json
import urllib.request
import time

URL = "http://" + "127.0.0.1:4000" + "/v1/chat/completions"
API_KEY = "sk-jarvis-local-dev"

SYSTEM = """
You are JARVIS, a capable personal AI assistant.
Be natural, intelligent, concise and conversational.
Understand informal language and context.
Never unnecessarily describe your AI capabilities.
Avoid generic chatbot phrases and excessive explanations.
Answer simple questions directly.
"""

tests = [
    [
        {"role": "user", "content": "Hey, how are you doing?"}
    ],
    [
        {"role": "user", "content": "Hey, how are you doing?"},
        {"role": "assistant", "content": "I'm running smoothly. What's up?"},
        {"role": "user", "content": "hmm"}
    ],
    [
        {"role": "user", "content": "What is 2 + 2? Explain briefly."}
    ]
]

models = ["jarvis-assistant", "jarvis-developer"]

for model in models:
    print("\n" + "=" * 55)
    print("MODEL:", model)
    print("=" * 55)

    for i, conversation in enumerate(tests, 1):
        messages = [{"role": "system", "content": SYSTEM}] + conversation

        payload = {
            "model": model,
            "messages": messages,
            "stream": False,
            "temperature": 0.7
        }

        request = urllib.request.Request(
            URL,
            data=json.dumps(payload).encode(),
            headers={
                "Content-Type": "application/json",
                "Authorization": "Bearer " + API_KEY
            },
            method="POST"
        )

        try:
            start = time.perf_counter()

            with urllib.request.urlopen(request, timeout=120) as response:
                result = json.loads(response.read())

            elapsed = time.perf_counter() - start
            answer = result["choices"][0]["message"]["content"]

            print(f"\nTEST {i} ({elapsed:.2f}s)")
            print("JARVIS:", answer)

        except Exception as error:
            print(f"\nTEST {i} FAILED:", error)


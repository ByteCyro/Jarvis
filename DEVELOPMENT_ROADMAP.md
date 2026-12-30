# JARVIS development status

Last updated: 2026-12-30

## Shipped

- SwiftUI chat with persistent conversation history and approval cards.
- FastAPI agent orchestration, local LiteLLM/Ollama chat, bounded conversation context, and serialized requests per conversation.
- Approval lifecycle covers reject, expiry, one-time execution, resume, cancellation, and duplicate decisions.
- One-shot screen capture is attached to requests that explicitly ask JARVIS to inspect the screen, as well as when the screen button is used. Image bytes are omitted from conversation history and persisted approval context.
- The agent prompt directs macOS requests to the registered computer tools. Click requests without an attached screenshot are rejected before approval; common Notes workflows use the app launch and approved keyboard tools.
- Permission failures now report the running bundle ID, signing identifier, team, and designated requirement. Screen Recording is requested at most once per app process; subsequent captures use the non-prompting preflight check.
- Computer action bridge for one left click, exact text entry (up to 300 characters), a small set of basic keys and standard Command shortcuts, and opening an installed app by bundle identifier. Every action requires the approval card, including in Always Allow mode. App launching validates the installed app identity; input actions check Accessibility trust. Actions expire after 45 seconds.
- Xcode project discovery, macOS build, unit tests, and UI tests. The chat UI test checks that the screen-share control is present.
- Git repository initialized and pushed to [ByteCyro/Jarvis](https://github.com/ByteCyro/Jarvis). Local author is configured as ByteCyro. Build output, local databases, virtual environments, model weights, and voice samples are ignored.

## Current limits

- Screen analysis captures one still image when requested; continuous screen sharing is not implemented.
- Computer input is gated by approval and macOS Accessibility permission. Backend dispatch is covered by tests and the native target builds, but live action execution has not been verified because Computer Use access to JARVIS was denied in this session.
- Screen context is a one-shot attachment and is not kept current during a multi-step task. Continuous screen sharing and refreshed target checks are not implemented.
- File and image upload is not implemented.
- macOS permissions must be granted by the user under System Settings → Privacy & Security → Screen Recording and Accessibility.
- TCC continuity across rebuilds remains blocked until JARVIS is signed with a stable Apple Development or Developer ID identity. This machine has no valid code-signing identities; current ad-hoc builds use version-specific designated requirements.

## Next work

1. Add explicit start/stop screen sharing and keep capture inactive when sharing is off.
2. Add file and image attachment UI and local model ingestion with clear per-file limits.
3. Ground computer plans in the active screen, verify target app and visible target, and show action status through completion.
4. Test approve, reject, timeout, app switching, and permission-denied cases in the running macOS app.
5. Continue voice streaming, website generation, interface polish, and security review.

## Verification

- Backend: `Backend/.venv/bin/python -m unittest discover -s Backend/tests -v` (32 tests passed on 2026-12-30).
- macOS: `xcodebuild -project JARVIS/JARVIS.xcodeproj -scheme JARVIS -configuration Debug -destination 'platform=macOS' -derivedDataPath .xcode-derived CODE_SIGNING_ALLOWED=NO test` (2 UI tests and 1 unit test passed on 2026-12-30).
- Live local-model check: Qwen 3.5 identified a synthetic screenshot through `/chat/stream`, selected `computer_open_app` for a Notes request, and the API emitted a real approval payload. That launch approval was rejected, so native app launch and typing still need an in-app approved run.

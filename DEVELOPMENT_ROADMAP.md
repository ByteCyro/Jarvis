# JARVIS Development Roadmap

Updated: 2026-12-30

## Completed

- [x] SwiftUI approval card in the conversation view, wired to approval decisions.
- [x] Approval API errors from SSE are surfaced in the chat UI.
- [x] Non-streaming `/chat` now carries conversation context and returns pending approval details without falsely saving an empty assistant reply.
- [x] Streaming and non-streaming agents share ordered tool-call execution and preserve completed results when approval pauses a multi-tool response.
- [x] Resuming an approved or rejected call continues remaining calls from the same assistant tool-call response.
- [x] Pending approvals can be restored for the persisted active conversation after reopening the chat.
- [x] Local backend tests cover non-streaming approval response, mixed multi-tool pauses/resumption, and malformed tool arguments.
- [x] Executor validates JSON argument types, nested required fields, bounds, enum values, and additional-property rules before execution and again after approval.
- [x] Authenticated conversation history endpoint and Swift client restoration use the persisted active conversation ID.
- [x] SQLite history tests verify conversation isolation, chronological ordering, and context limits.
- [x] API integration test exercises non-streaming approval, approved execution, streamed resume, history persistence, and duplicate-decision protection with a real registered test tool.
- [x] Local FastAPI → LiteLLM → Ollama chat round trip returned a response from `jarvis-assistant` (`qwen3.5:4b`). Test conversation rows were removed afterward.
- [x] Xcode macOS build, unit test target, and UI test target pass. The UI test verifies switching to Developer mode.
- [x] LiteLLM startup script now resolves its backend directory relative to the script, matching the repository's actual `Backend` directory.
- [x] Approval manager tests cover rejection, expiry, one-time execution claiming, and duplicate decisions.
- [x] Live local `jarvis_approval_test` API flows returned the approval request, handled Reject and Approve, and streamed a final assistant response; all temporary test conversation rows were removed.
- [x] User verified the approval card in the macOS app through Reject and Approve; temporary tool code and its remaining approval records were removed afterward.
- [x] Same-conversation requests are serialized; new streaming and non-streaming chat requests are rejected while that conversation has a pending approval.
- [x] Approved tool execution interrupted during its async side-effect path is marked failed and cannot be claimed or retried again.
- [x] Concurrency tests verify same-conversation ordering, parallel work across separate conversations, pending-approval blocking, SSE conflict reporting, and cancellation terminalization.
- [x] Model context now selects recent conversation turns within a 24,000-character budget, preserves the newest user request when clipping a large turn, and drops orphaned assistant responses.
- [x] Context-selection tests cover complete turns, clipping, message limits, and empty budgets.
- [x] Added a user-triggered macOS one-shot display capture using ScreenCaptureKit with an app permission purpose string.
- [x] Added authenticated `/screen/describe` analysis with JPEG validation and size limits; screenshot pixels are passed directly to the local model and not stored in conversation memory.
- [x] Added a screen-share button to chat; an optional typed question accompanies the screenshot, and the returned local model answer appears in the conversation.
- [x] Backend screen-analysis tests cover a successful request and invalid image rejection before model invocation.
- [x] Live FastAPI → LiteLLM → Ollama vision request against `qwen3.5:4b` correctly identified a synthetic red image as red.
- [x] All app Swift sources typecheck against the installed macOS SDK, including ScreenCaptureKit capture APIs.
- [x] Restored the correct Xcode CLI invocation: pass `JARVIS/JARVIS.xcodeproj`, whose modern `project.xcproj` manifest is valid; the workspace has no Git metadata to inspect for earlier file moves.
- [x] Screen capture now calls `CGPreflightScreenCaptureAccess` and `CGRequestScreenCaptureAccess` after the user presses the one-shot capture button, and reports the exact System Settings location after a denial.
- [x] Added native app execution for bounded screen click, exact text entry, and a limited set of basic keys. The app checks macOS Accessibility trust before posting any event and never requests or bypasses that trust silently.
- [x] Added a local backend-to-app action broker. Computer tools are registered as sensitive and always require the existing approval card, including when other tools use Always Allow.
- [x] Computer-action tests verify one-time dispatch/completion, timeout when the app is unavailable, and mandatory approval despite Always Allow mode.
- [x] Fixed the UI test's multi-window selector and verified the dashboard mode switch test passes.
- [x] Added a UI test that opens chat and verifies the screen-share control is present without invoking capture.
- [x] Updated chat UI tests to skip backend restoration/polling in their isolated `-ui-testing` process.
- [x] Computer tools name the expected frontmost app; after approval, JARVIS activates that already-running app and refuses to send input if it cannot be activated.
- [x] Native computer actions expire after 45 seconds and are ignored by the app if delivered after expiry.
- [x] Chat status now reports planning, approval wait, approved computer execution, and final response stages.

## In progress

- [ ] Validate approval decisions, rejection, expiry, restoration, and repeated decision attempts in the running macOS app.
- [ ] Review interrupted and concurrent request behavior across app restarts and multiple windows.
- [ ] Verify actual screen capture and an approved computer action in the running macOS app; Computer Use denied access to JARVIS in this session.
- [ ] User must enable JARVIS in System Settings > Privacy & Security > Screen Recording to capture the display, and in Accessibility to allow approved clicks and key presses.
- [x] Exercise the approval card in the macOS app against a live pending action, including Reject and Approve.
- [x] Remove the temporary approval test tool after verification.

## Next milestones

1. Add computer interaction behind explicit consequential-action confirmation, building on one-shot screen context.
2. Complete voice capture, transcription lifecycle, streamed speech, and interruption behavior.
3. Integrate the creative website workflow with the central agent and preview UI.
4. Polish the floating orb, helmet experience, settings, and system status.
5. Run a full integration and security review.

## Environment notes

- No Xcode-specific MCP tool was present in the available tool inventory. `xcodebuild` works with the `.xcodeproj` bundle path; passing the inner `.xcproj` file directly was the earlier invocation error.
- Computer Use denied access to the JARVIS app (`Computer Use was not approved to use JARVIS`); the user completed the requested app interaction manually.

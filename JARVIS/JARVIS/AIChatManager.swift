
import Foundation
import Combine

struct ChatEntry: Identifiable {
    let id: UUID
    let role: String
    var content: String

    init(
        id: UUID = UUID(),
        role: String,
        content: String
    ) {
        self.id = id
        self.role = role
        self.content = content
    }
}

@MainActor
final class AIChatManager: ObservableObject {

    @Published var messages: [ChatEntry] = []
    @Published var response = ""
    @Published var isLoading = false
    @Published var operationStatus: String?
    @Published var errorMessage: String?
    @Published var pendingApproval: ApprovalPayload?

    var speechManager: JarvisSpeechManager?

    private let endpoint = URL(
        string: "http://127.0.0.1:8000/chat/stream"
    )!

    private let conversationID = AIChatManager.loadOrCreateConversationID()

    private var generationTask: Task<Void, Never>?
    private var activeRequestID: UUID?
    private var hasRestoredConversation = false

    private static func loadOrCreateConversationID() -> String {
        let key = "jarvis.active_conversation_id"
        if let existing = UserDefaults.standard.string(forKey: key),
           !existing.isEmpty {
            return existing
        }
        let created = UUID().uuidString
        UserDefaults.standard.set(created, forKey: key)
        return created
    }

    func restoreConversation() async {
        guard !hasRestoredConversation else {
            return
        }
        if !messages.isEmpty {
            hasRestoredConversation = true
            await restorePendingApproval()
            return
        }

        do {
            guard let token = KeychainManager.retrieve() else {
                throw AIChatError.missingToken
            }

            var request = URLRequest(
                url: URL(string: "http://127.0.0.1:8000/conversations/\(conversationID)")!
            )
            request.httpMethod = "GET"
            request.setValue(token, forHTTPHeaderField: "X-JARVIS-Token")

            let (data, urlResponse) = try await URLSession.shared.data(for: request)
            guard let httpResponse = urlResponse as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                throw AIChatError.serverError
            }

            let result = try JSONDecoder().decode(
                ConversationHistoryResponse.self,
                from: data
            )
            if messages.isEmpty {
                messages = result.messages.map {
                    ChatEntry(role: $0.role, content: $0.content)
                }
            }
            hasRestoredConversation = true
            await restorePendingApproval()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func restorePendingApproval() async {
        guard pendingApproval == nil else {
            return
        }

        do {
            guard let token = KeychainManager.retrieve() else {
                throw AIChatError.missingToken
            }

            var request = URLRequest(
                url: URL(string: "http://127.0.0.1:8000/approvals")!
            )
            request.httpMethod = "GET"
            request.setValue(token, forHTTPHeaderField: "X-JARVIS-Token")

            let (data, urlResponse) = try await URLSession.shared.data(for: request)
            guard let httpResponse = urlResponse as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                throw AIChatError.serverError
            }

            let result = try JSONDecoder().decode(
                PendingApprovalsResponse.self,
                from: data
            )
            guard let approval = result.approvals.first(
                where: { $0.conversation_id == conversationID }
            ) else {
                return
            }

            pendingApproval = approval
            if !messages.contains(where: { $0.role == "assistant" && $0.content.isEmpty }) {
                messages.append(ChatEntry(role: "assistant", content: ""))
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func send(message: String, model: String) async {

        let cleanMessage = message.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        guard !cleanMessage.isEmpty else {
            return
        }

        let command = cleanMessage
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .trimmingCharacters(in: .punctuationCharacters)

        let stopCommands: Set<String> = [
            "stop",
            "shut up",
            "be quiet",
            "silence",
            "cancel"
        ]

        if stopCommands.contains(command) {
            generationTask?.cancel()
            generationTask = nil
            activeRequestID = nil

            speechManager?.stop()

            isLoading = false
            return
        }

        guard pendingApproval == nil else {
            errorMessage = "Resolve the pending action approval before sending another message."
            return
        }

        let codingKeywords = [
            "code", "coding", "program", "programming",
            "website", "web app", "webpage", "html",
            "css", "javascript", "python", "swift",
            "build me", "create me", "develop",
            "debug", "fix this code", "generate code",
            "write a script", "make an app", "make me a"
        ]

        let isCodingRequest = codingKeywords.contains {
            cleanMessage.lowercased().contains($0)
        }

        // Stop previous response and speech.
        speechManager?.stop()
        generationTask?.cancel()

        // Coding tasks get a short spoken acknowledgement.
        if isCodingRequest {
            speechManager?.receive(
                "Understood. I'll work on that."
            )
            speechManager?.finishResponse()
        }

        let requestID = UUID()
        activeRequestID = requestID

        isLoading = true
        operationStatus = "Planning the request…"
        errorMessage = nil
        pendingApproval = nil
        response = ""

        // Add the new user message.
        messages.append(
            ChatEntry(role: "user", content: cleanMessage)
        )

        // Add a new assistant response placeholder.
        let assistantID = UUID()
        messages.append(
            ChatEntry(
                id: assistantID,
                role: "assistant",
                content: ""
            )
        )

        let task = Task {
            await streamResponse(
                message: cleanMessage,
                model: model,
                isCodingRequest: isCodingRequest,
                requestID: requestID,
                assistantID: assistantID
            )
        }

        generationTask = task
        await task.value
    }

    func askAboutScreen(image: Data, question: String, model: String) async {
        guard pendingApproval == nil else {
            errorMessage = "Resolve the pending action approval before sending another message."
            return
        }
        guard !isLoading else { return }

        let prompt = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let visiblePrompt = prompt.isEmpty
            ? "What is on my screen?"
            : prompt
        guard let token = KeychainManager.retrieve() else {
            errorMessage = AIChatError.missingToken.localizedDescription
            return
        }

        speechManager?.stop()
        response = ""
        errorMessage = nil
        isLoading = true
        messages.append(ChatEntry(role: "user", content: "[Screen shared] " + visiblePrompt))
        let assistantID = UUID()
        messages.append(ChatEntry(id: assistantID, role: "assistant", content: ""))

        defer { isLoading = false }
        do {
            var request = URLRequest(url: URL(string: "http://127.0.0.1:8000/screen/describe")!)
            request.httpMethod = "POST"
            request.setValue(token, forHTTPHeaderField: "X-JARVIS-Token")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(
                ScreenDescriptionRequest(
                    image_base64: image.base64EncodedString(),
                    question: visiblePrompt,
                    model: model
                )
            )

            let (data, urlResponse) = try await URLSession.shared.data(for: request)
            guard let httpResponse = urlResponse as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                throw AIChatError.serverError
            }
            let result = try JSONDecoder().decode(ScreenDescriptionResponse.self, from: data)
            response = result.reply
            if let index = messages.firstIndex(where: { $0.id == assistantID }) {
                messages[index].content = result.reply
            }
            speechManager?.receive(result.reply)
            speechManager?.finishResponse()
        } catch {
            errorMessage = error.localizedDescription
            if let index = messages.firstIndex(where: { $0.id == assistantID }) {
                messages.remove(at: index)
            }
        }
    }

    func pollComputerActions() async {
        let computer = ComputerActionManager()
        while !Task.isCancelled {
            do {
                guard let token = KeychainManager.retrieve() else {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    continue
                }
                var nextRequest = URLRequest(
                    url: URL(string: "http://127.0.0.1:8000/computer/actions/next")!
                )
                nextRequest.setValue(token, forHTTPHeaderField: "X-JARVIS-Token")
                let (nextData, nextResponse) = try await URLSession.shared.data(for: nextRequest)
                guard let nextHTTP = nextResponse as? HTTPURLResponse,
                      (200...299).contains(nextHTTP.statusCode) else {
                    throw AIChatError.serverError
                }
                let envelope = try JSONDecoder().decode(
                    ComputerActionEnvelope.self,
                    from: nextData
                )
                if let action = envelope.action {
                    let result = await computer.execute(action)
                    var resultRequest = URLRequest(
                        url: URL(string: "http://127.0.0.1:8000/computer/actions/\(action.id)/result")!
                    )
                    resultRequest.httpMethod = "POST"
                    resultRequest.setValue(token, forHTTPHeaderField: "X-JARVIS-Token")
                    resultRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    resultRequest.httpBody = try JSONEncoder().encode(result)
                    _ = try await URLSession.shared.data(for: resultRequest)
                }
            } catch {
                // Keep the poller alive while the local backend restarts.
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
    }

    private func streamResponse(
        message: String,
        model: String,
        isCodingRequest: Bool,
        requestID: UUID,
        assistantID: UUID
    ) async {

        defer {
            if activeRequestID == requestID {
                isLoading = false
                generationTask = nil
                if pendingApproval == nil {
                    operationStatus = nil
                }
            }
        }

        do {
            var request = URLRequest(url: endpoint)
            request.httpMethod = "POST"

            guard let token = KeychainManager.retrieve() else {
                throw AIChatError.missingToken
            }

            request.setValue(
                token,
                forHTTPHeaderField: "X-JARVIS-Token"
            )

            request.setValue(
                "application/json",
                forHTTPHeaderField: "Content-Type"
            )

            request.setValue(
                "text/event-stream",
                forHTTPHeaderField: "Accept"
            )

            let body = ChatRequest(
                message: message,
                conversation_id: conversationID,
                model: model
            )

            request.httpBody = try JSONEncoder().encode(body)

            let (bytes, urlResponse) = try await URLSession.shared.bytes(
                for: request
            )

            guard let httpResponse = urlResponse as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                throw AIChatError.serverError
            }

            for try await line in bytes.lines {

                // Ignore data from an interrupted request.
                guard !Task.isCancelled,
                      activeRequestID == requestID else {
                    return
                }

                guard line.hasPrefix("data: ") else {
                    continue
                }

                let payload = String(line.dropFirst(6))

                if payload == "[DONE]" {
                    break
                }

                guard let data = payload.data(using: .utf8) else {
                    continue
                }

                let chunk = try JSONDecoder().decode(
                    StreamChunk.self,
                    from: data
                )

                if let message = chunk.error?.message {
                    throw AIChatError.remote(message)
                }

                if chunk.type == "approval_required",
                   let approval = chunk.approval {
                    pendingApproval = approval
                    operationStatus = "Waiting for approval: \(approval.tool_name)"
                    speechManager?.stop()
                    continue
                }

                if let text = chunk.choices?.first?.delta.content {
                    operationStatus = "JARVIS is responding…"
                    response += text

                    if !isCodingRequest {
                        speechManager?.receive(text)
                    }

                    if let index = messages.firstIndex(
                        where: { $0.id == assistantID }
                    ) {
                        messages[index].content += text
                    }
                }
            }

            guard activeRequestID == requestID else {
                return
            }

            if pendingApproval == nil,
               let assistant = messages.first(
                   where: { $0.id == assistantID }
               ),
               assistant.content.isEmpty {
                throw AIChatError.emptyResponse
            }

            if !isCodingRequest {
                speechManager?.finishResponse()
            }

        } catch {
            // Cancellation is intentional, not an error to show.
            guard !Task.isCancelled,
                  activeRequestID == requestID else {
                return
            }

            errorMessage = error.localizedDescription
        }
    }

    func decideApproval(
        approved: Bool,
        model: String
    ) async {
        guard let approval = pendingApproval else {
            return
        }

        generationTask?.cancel()
        speechManager?.stop()

        isLoading = true
        operationStatus = approved
            ? (approval.tool_name.hasPrefix("computer_")
                ? "Executing the approved computer action…"
                : "Executing the approved action…")
            : "Recording the rejected action…"
        errorMessage = nil

        defer {
            isLoading = false
            operationStatus = nil
        }

        do {
            guard let token = KeychainManager.retrieve() else {
                throw AIChatError.missingToken
            }

            let url = URL(
                string: "http://127.0.0.1:8000/approvals/\(approval.id)/decision"
            )!

            var request = URLRequest(url: url)
            request.httpMethod = "POST"

            request.setValue(
                token,
                forHTTPHeaderField: "X-JARVIS-Token"
            )

            request.setValue(
                "application/json",
                forHTTPHeaderField: "Content-Type"
            )

            request.setValue(
                "text/event-stream",
                forHTTPHeaderField: "Accept"
            )

            request.httpBody = try JSONEncoder().encode(
                ApprovalDecisionRequest(approved: approved)
            )

            let (bytes, urlResponse) = try await URLSession.shared.bytes(
                for: request
            )

            guard let httpResponse = urlResponse as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                throw AIChatError.serverError
            }

            pendingApproval = nil

            for try await line in bytes.lines {
                guard line.hasPrefix("data: ") else {
                    continue
                }

                let payload = String(line.dropFirst(6))

                if payload == "[DONE]" {
                    break
                }

                guard let data = payload.data(using: .utf8) else {
                    continue
                }

                let chunk = try JSONDecoder().decode(
                    StreamChunk.self,
                    from: data
                )

                if let message = chunk.error?.message {
                    throw AIChatError.remote(message)
                }

                if chunk.type == "approval_required",
                   let nextApproval = chunk.approval {
                    pendingApproval = nextApproval
                    operationStatus = "Waiting for approval: \(nextApproval.tool_name)"
                    continue
                }

                if let text = chunk.choices?.first?.delta.content {
                    operationStatus = "JARVIS is responding…"
                    response += text
                    speechManager?.receive(text)

                    if let index = messages.lastIndex(
                        where: { $0.role == "assistant" }
                    ) {
                        messages[index].content += text
                    }
                }
            }

            speechManager?.finishResponse()

        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct ChatRequest: Encodable {
    let message: String
    let conversation_id: String
    let model: String
}

private struct ScreenDescriptionRequest: Encodable {
    let image_base64: String
    let question: String
    let model: String
}

private struct ScreenDescriptionResponse: Decodable {
    let reply: String
}

private struct ComputerActionEnvelope: Decodable {
    let action: ComputerActionPayload?
}

private struct ApprovalDecisionRequest: Encodable {
    let approved: Bool
}

private struct PendingApprovalsResponse: Decodable {
    let approvals: [ApprovalPayload]
}

private struct ConversationHistoryResponse: Decodable {
    let conversation_id: String
    let messages: [ConversationMessage]

    struct ConversationMessage: Decodable {
        let role: String
        let content: String
    }
}

private struct StreamChunk: Decodable {
    let type: String?
    let approval: ApprovalPayload?
    let choices: [Choice]?
    let error: StreamError?

    struct StreamError: Decodable {
        let message: String
    }

    struct Choice: Decodable {
        let delta: Delta
    }

    struct Delta: Decodable {
        let content: String?
    }
}

struct ApprovalPayload: Decodable, Identifiable {
    let id: String
    let conversation_id: String
    let tool_name: String
    let arguments: [String: JSONValue]
    let permission: String
    let status: String
    let expires_at: String
}

enum JSONValue: Decodable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    var stringValue: String? {
        guard case .string(let value) = self else { return nil }
        return value
    }

    var integerValue: Int? {
        guard case .number(let value) = self,
              value.isFinite,
              value.rounded(.towardZero) == value else { return nil }
        return Int(exactly: value)
    }

    var foundationValue: Any {
        switch self {
        case .string(let value): return value
        case .number(let value): return value
        case .bool(let value): return value
        case .object(let value): return value.mapValues(\.foundationValue)
        case .array(let value): return value.map(\.foundationValue)
        case .null: return NSNull()
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()

        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported JSON value."
            )
        }
    }
}

private enum AIChatError: LocalizedError {
    case emptyResponse
    case serverError
    case missingToken
    case remote(String)

    var errorDescription: String? {
        switch self {
        case .emptyResponse:
            return "JARVIS received an empty response."
        case .serverError:
            return "JARVIS AI server returned an unsuccessful response."
        case .missingToken:
            return "JARVIS API token is missing from Keychain."
        case .remote(let message):
            return message
        }
    }
}


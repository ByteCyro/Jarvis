import Foundation
import AVFoundation
import Combine

@MainActor
final class JarvisSpeechManager: NSObject, ObservableObject {

    @Published var isSpeaking = false
    @Published var isEnabled = true

    private let ttsEndpoint = URL(
        string: "http://127.0.0.1:8765/speak"
    )!

    private let player = AVQueuePlayer()

    private var pendingText = ""
    private var sentenceQueue: [String] = []
    private var generationTask: Task<Void, Never>?

    private var requestID = UUID()
    private var audioFiles: Set<URL> = []

    override init() {
        super.init()
        player.actionAtItemEnd = .advance
    }

    // MARK: - Receive streamed text

    func receive(_ text: String) {
        guard isEnabled else { return }

        // Buffer the complete response.
        // Do not send incomplete Markdown to TTS.
        pendingText += text
    }

    func finishResponse() {
        guard isEnabled else {
            pendingText = ""
            return
        }

        let completeResponse = pendingText
        pendingText = ""

        let speechText = cleanForSpeech(completeResponse)

        guard !speechText.isEmpty else { return }

        let sentences = speechText
            .components(separatedBy: CharacterSet(charactersIn: ".!?"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        for sentence in sentences {
            enqueue(sentence)
        }
    }

    // MARK: - Queue speech

    private func cleanForSpeech(_ text: String) -> String {
        var result = text

        // Remove fenced code blocks.
        result = result.replacingOccurrences(
            of: #"(?s)```.*?```"#,
            with: " "
        )

        // Remove inline code markers, preserving their text.
        result = result.replacingOccurrences(
            of: #"`([^`]*)`"#,
            with: "$1",
            options: .regularExpression
        )

        // Convert Markdown links to their visible labels.
        result = result.replacingOccurrences(
            of: #"\[([^\]]+)\]\([^)]+\)"#,
            with: "$1",
            options: .regularExpression
        )

        // Remove Markdown headings, emphasis and strike-through markers.
        result = result.replacingOccurrences(
            of: #"(?m)^\s{0,3}#{1,6}\s*"#,
            with: "",
            options: .regularExpression
        )

        result = result.replacingOccurrences(
            of: #"(\*\*|__|\*|_|~~)"#,
            with: "",
            options: .regularExpression
        )

        // Remove blockquote and list decoration.
        result = result.replacingOccurrences(
            of: #"(?m)^\s*>\s*"#,
            with: "",
            options: .regularExpression
        )

        result = result.replacingOccurrences(
            of: #"(?m)^\s*[-+]\s+"#,
            with: "",
            options: .regularExpression
        )

        result = result.replacingOccurrences(
            of: #"(?m)^\s*\d+\.\s+"#,
            with: "",
            options: .regularExpression
        )

        // Normalize whitespace.
        result = result.replacingOccurrences(
            of: #"\s+"#,
            with: " ",
            options: .regularExpression
        )

        return result.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
    }

    private func enqueue(_ sentence: String) {
        guard isEnabled, !sentence.isEmpty else { return }

        sentenceQueue.append(sentence)

        if generationTask == nil {
            let currentID = requestID

            generationTask = Task {
                await processQueue(requestID: currentID)
            }
        }
    }

    private func processQueue(requestID currentID: UUID) async {
        while !sentenceQueue.isEmpty {
            guard !Task.isCancelled,
                  requestID == currentID,
                  isEnabled else {
                break
            }

            let sentence = sentenceQueue.removeFirst()

            do {
                let speechText = cleanForSpeech(sentence)

                guard !speechText.isEmpty else {
                    continue
                }

                let audioData = try await generateAudio(
                    for: speechText
                )

                guard !Task.isCancelled,
                      requestID == currentID,
                      isEnabled else {
                    break
                }

                playAudio(audioData)

            } catch {
                guard !Task.isCancelled,
                      requestID == currentID else {
                    break
                }

                print("JARVIS TTS error: \(error.localizedDescription)")
            }
        }

        if requestID == currentID {
            generationTask = nil
        }
    }

    // MARK: - Kokoro API

    private func generateAudio(for text: String) async throws -> Data {

        var request = URLRequest(url: ttsEndpoint)
        request.httpMethod = "POST"

        request.setValue(
            "application/json",
            forHTTPHeaderField: "Content-Type"
        )

        let body = SpeechRequest(
            text: text,
            speed: 1.0
        )

        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await URLSession.shared.data(
            for: request
        )

        guard let httpResponse = response as? HTTPURLResponse,
              (200...299).contains(httpResponse.statusCode) else {
            throw SpeechError.serverError
        }

        return data
    }

    // MARK: - Audio playback

    private func playAudio(_ data: Data) {

        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("wav")

        do {
            try data.write(to: fileURL)
            audioFiles.insert(fileURL)

            let item = AVPlayerItem(url: fileURL)

            NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] _ in

                Task { @MainActor in
                    guard let self else { return }

                    try? FileManager.default.removeItem(at: fileURL)
                    self.audioFiles.remove(fileURL)

                    if self.player.currentItem == nil {
                        self.isSpeaking = false
                    }
                }
            }

            player.insert(item, after: nil)
            player.play()

            isSpeaking = true

        } catch {
            print("JARVIS audio playback error: \(error)")
        }
    }

    // MARK: - Stop and mute

    func stop() {
        requestID = UUID()

        generationTask?.cancel()
        generationTask = nil

        sentenceQueue.removeAll()
        pendingText = ""

        player.pause()
        player.removeAllItems()

        for file in audioFiles {
            try? FileManager.default.removeItem(at: file)
        }

        audioFiles.removeAll()
        isSpeaking = false
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled

        if !enabled {
            stop()
        }
    }
}

// MARK: - Request model

private struct SpeechRequest: Encodable {
    let text: String
    let speed: Double
}

private enum SpeechError: LocalizedError {
    case serverError

    var errorDescription: String? {
        "JARVIS Kokoro speech service returned an error."
    }
}

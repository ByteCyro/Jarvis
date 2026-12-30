
import Foundation
import Combine
import WhisperKit


@MainActor
final class WhisperTranscriptionManager: ObservableObject {

    @Published var isLoading = false
    @Published var isReady = false
    @Published var status = "WhisperKit not initialized"
    @Published var errorMessage: String?
    @Published var transcript = ""
    @Published var isTranscribing = false

    private var whisperKit: WhisperKit?

    func loadModel() async {
        guard !isLoading, !isReady else { return }

        isLoading = true
        errorMessage = nil
        status = "Loading WhisperKit model..."

        defer {
            isLoading = false
        }

        do {
            let config = WhisperKitConfig(model: "tiny")

            let engine = try await WhisperKit(config)

            whisperKit = engine
            isReady = true
            status = "WhisperKit ready"

            print("JARVIS: WhisperKit initialized successfully.")

        } catch {
            isReady = false
            status = "Model loading failed"
            errorMessage = error.localizedDescription

            print("JARVIS WhisperKit error: \(error)")
        }
    }
    func transcribe(audioURL: URL) async {
        guard let whisperKit, !isTranscribing else { return }

        isTranscribing = true
        errorMessage = nil
        status = "Transcribing..."

        defer {
            isTranscribing = false
        }

        do {
            let results = try await whisperKit.transcribe(
                audioPath: audioURL.path
            )

            transcript = results
                .map { $0.text }
                .joined(separator: " ")

            status = "Transcription complete"

            print("JARVIS transcript: \(transcript)")

        } catch {
            errorMessage = error.localizedDescription
            status = "Transcription failed"
        }
    }
}


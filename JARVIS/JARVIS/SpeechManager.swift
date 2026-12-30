
import Foundation
import Speech
import AVFoundation
import Combine

@MainActor
final class SpeechManager: ObservableObject {

    @Published var transcript = ""
    @Published var isListening = false
    @Published var errorMessage: String?

    private let audioEngine = AVAudioEngine()
    private let speechRecognizer = SFSpeechRecognizer(
        locale: Locale(identifier: "en-IN")
    )

    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    private var sessionID = UUID()
    private var isStopping = false

    func startListening() {
        guard !isListening, !isStopping else { return }

        errorMessage = nil
        transcript = ""

        guard let speechRecognizer, speechRecognizer.isAvailable else {
            errorMessage = "Speech recognition is unavailable."
            return
        }

        let currentSession = UUID()
        sessionID = currentSession

        AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
            Task { @MainActor [weak self] in
                guard let self, self.sessionID == currentSession else { return }

                guard granted else {
                    self.errorMessage = "Microphone permission was denied."
                    return
                }

                SFSpeechRecognizer.requestAuthorization { [weak self] status in
                    Task { @MainActor [weak self] in
                        guard let self, self.sessionID == currentSession else { return }

                        guard status == .authorized else {
                            self.errorMessage = "Speech recognition permission was denied."
                            return
                        }

                        self.beginRecognition(session: currentSession)
                    }
                }
            }
        }
    }

    private func beginRecognition(session: UUID) {
        guard sessionID == session else { return }

        do {
            cleanupAudio()

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true

            recognitionRequest = request

            let inputNode = audioEngine.inputNode

            // Let Core Audio choose the microphone's native format.
            inputNode.installTap(
                onBus: 0,
                bufferSize: 2048,
                format: nil
            ) { buffer, _ in
                request.append(buffer)
            }

            audioEngine.prepare()
            try audioEngine.start()

            isListening = true

            recognitionTask = speechRecognizer?.recognitionTask(
                with: request
            ) { [weak self] result, error in

                Task { @MainActor [weak self] in
                    guard let self, self.sessionID == session else { return }

                    if let result {
                        self.transcript =
                            result.bestTranscription.formattedString
                    }

                    if let error {
                        self.errorMessage =
                            "Speech recognition error: \(error.localizedDescription)"
                        self.finishSession()
                    } else if result?.isFinal == true {
                        self.finishSession()
                    }
                }
            }

        } catch {
            errorMessage = "Could not start microphone: \(error.localizedDescription)"
            finishSession()
        }
    }

    func stopListening() {
        guard isListening, !isStopping else { return }

        isStopping = true
        isListening = false

        // Stop microphone input but allow recognition to finish.
        if audioEngine.isRunning {
            audioEngine.stop()
        }

        audioEngine.inputNode.removeTap(onBus: 0)

        recognitionRequest?.endAudio()
    }

    private func finishSession() {
        guard !isStopping else {
            cleanupAudio()
            return
        }

        isStopping = true
        isListening = false

        cleanupAudio()
    }

    private func cleanupAudio() {
        if audioEngine.isRunning {
            audioEngine.stop()
        }

        audioEngine.inputNode.removeTap(onBus: 0)

        recognitionRequest?.endAudio()
        recognitionRequest = nil

        recognitionTask?.cancel()
        recognitionTask = nil

        isStopping = false
    }
}


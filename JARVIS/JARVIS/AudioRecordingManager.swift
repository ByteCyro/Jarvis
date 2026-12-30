//
//  AudioRecordingManager.swift
//  JARVIS
//
//  Created by Arnav Verma on 19/12/26.
//


import Foundation
import AVFoundation
import Combine

@MainActor
final class AudioRecordingManager: ObservableObject {

    @Published var isRecording = false
    @Published var status = "Microphone standby"
    @Published var errorMessage: String?

    private var recorder: AVAudioRecorder?

    func startRecording() async {
        guard !isRecording else { return }

        errorMessage = nil

        let granted = await withCheckedContinuation {
            (continuation: CheckedContinuation<Bool, Never>) in

            AVCaptureDevice.requestAccess(for: .audio) { allowed in
                continuation.resume(returning: allowed)
            }
        }

        guard granted else {
            errorMessage = "Microphone permission denied."
            status = "Microphone unavailable"
            return
        }

        do {
            let fileURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("jarvis-recording.wav")

            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 16000,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsFloatKey: false
            ]

            let audioRecorder = try AVAudioRecorder(
                url: fileURL,
                settings: settings
            )

            audioRecorder.prepareToRecord()

            guard audioRecorder.record() else {
                throw NSError(
                    domain: "JARVIS.Audio",
                    code: 1,
                    userInfo: [
                        NSLocalizedDescriptionKey:
                            "Could not start audio recording."
                    ]
                )
            }

            recorder = audioRecorder
            isRecording = true
            status = "Recording..."

        } catch {
            errorMessage = error.localizedDescription
            status = "Recording failed"
        }
    }

    func stopRecording() -> URL? {
        guard let recorder, isRecording else { return nil }

        recorder.stop()
        let duration = recorder.currentTime
        recorder.stop()

        print("JARVIS recording file:", recorder.url.path)
        print("JARVIS recording duration:", duration)
        let fileURL = recorder.url

        self.recorder = nil
        isRecording = false
        status = "Recording complete"

        return fileURL
    }
}

import AppKit
import CoreGraphics
import ScreenCaptureKit

@MainActor
final class ScreenCaptureManager {
    nonisolated static func requestNeedsScreenshot(_ request: String) -> Bool {
        let normalized = request.lowercased()
        let explicitScreenPhrases = [
            "current screen", "my screen", "on screen", "visible on", "what's visible",
            "what is visible", "what do you see", "inspect the screen", "inspect my screen",
            "look at my screen", "which apps are open", "what applications are open",
            "applications are visible", "apps are visible",
        ]
        return explicitScreenPhrases.contains { normalized.contains($0) }
    }

    func captureJPEG() async throws -> Data {
        guard CGPreflightScreenCaptureAccess()
            || CGRequestScreenCaptureAccess() else {
            throw ScreenCaptureError.permissionDenied
        }

        let content = try await SCShareableContent.current
        guard let display = content.displays.first else {
            throw ScreenCaptureError.noDisplay
        }

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let configuration = SCStreamConfiguration()
        let scale = min(
            1,
            min(1920.0 / Double(display.width), 1200.0 / Double(display.height))
        )
        configuration.width = Int(Double(display.width) * scale)
        configuration.height = Int(Double(display.height) * scale)
        configuration.scalesToFit = true

        let image = try await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: configuration
        )
        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let jpeg = bitmap.representation(
            using: .jpeg,
            properties: [.compressionFactor: 0.72]
        ) else {
            throw ScreenCaptureError.encodingFailed
        }
        return jpeg
    }
}

private enum ScreenCaptureError: LocalizedError {
    case permissionDenied
    case noDisplay
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Allow JARVIS in System Settings > Privacy & Security > Screen Recording, then try again."
        case .noDisplay:
            return "JARVIS could not find a display to capture."
        case .encodingFailed:
            return "JARVIS could not encode the screenshot."
        }
    }
}

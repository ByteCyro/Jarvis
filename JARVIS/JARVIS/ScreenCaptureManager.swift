import AppKit
import CoreGraphics
import Security
import ScreenCaptureKit

@MainActor
final class ScreenCaptureManager {
    private static var didRequestScreenCaptureAccess = false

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
        if !CGPreflightScreenCaptureAccess() {
            if !Self.didRequestScreenCaptureAccess {
                Self.didRequestScreenCaptureAccess = true
                _ = CGRequestScreenCaptureAccess()
            }
            guard CGPreflightScreenCaptureAccess() else {
                throw ScreenCaptureError.permissionDenied
            }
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

enum TCCCodeIdentity {
    static var diagnostic: String {
        let bundleIdentifier = Bundle.main.bundleIdentifier ?? "unavailable"
        guard let signingDetails else {
            return "bundle ID \(bundleIdentifier); code-signing details unavailable"
        }
        return "bundle ID \(bundleIdentifier); signing identifier \(signingDetails.identifier); "
            + "team \(signingDetails.teamIdentifier); designated requirement \(signingDetails.requirement)"
    }

    private static var signingDetails: (identifier: String, teamIdentifier: String, requirement: String)? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &code) == errSecSuccess,
              let code else {
            return nil
        }

        var information: CFDictionary?
        guard SecCodeCopySigningInformation(
            code,
            SecCSFlags(rawValue: kSecCSSigningInformation),
            &information
        ) == errSecSuccess,
              let values = information as? [String: Any],
              let identifier = values[kSecCodeInfoIdentifier as String] as? String else {
            return nil
        }
        let teamIdentifier = values[kSecCodeInfoTeamIdentifier as String] as? String ?? "none"

        var designatedRequirement: SecRequirement?
        var requirementText: CFString?
        guard SecCodeCopyDesignatedRequirement(code, [], &designatedRequirement) == errSecSuccess,
              let designatedRequirement,
              SecRequirementCopyString(designatedRequirement, [], &requirementText) == errSecSuccess,
              let requirementText else {
            return (identifier, teamIdentifier, "unavailable")
        }
        return (identifier, teamIdentifier, requirementText as String)
    }
}

private enum ScreenCaptureError: LocalizedError {
    case permissionDenied
    case noDisplay
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "macOS did not authorize screen capture for this running JARVIS build. No screenshot was taken. \(TCCCodeIdentity.diagnostic)"
        case .noDisplay:
            return "JARVIS could not find a display to capture."
        case .encodingFailed:
            return "JARVIS could not encode the screenshot."
        }
    }
}

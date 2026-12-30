import AppKit
import ApplicationServices
import CoreGraphics

struct ComputerActionPayload: Decodable {
    let id: String
    let kind: String
    let arguments: [String: JSONValue]
    let expires_at: Double
}

struct ComputerActionResult: Encodable {
    let success: Bool
    let message: String
}

@MainActor
final class ComputerActionManager {
    func execute(_ action: ComputerActionPayload) async -> ComputerActionResult {
        guard Date().timeIntervalSince1970 < action.expires_at else {
            return ComputerActionResult(success: false, message: "The approved action expired before it ran.")
        }
        if action.kind == "open_app" {
            do {
                try await openApplication(action.arguments)
                return ComputerActionResult(success: true, message: "Opened the approved application.")
            } catch {
                return ComputerActionResult(success: false, message: error.localizedDescription)
            }
        }
        guard AXIsProcessTrusted() else {
            return ComputerActionResult(
                success: false,
                message: "macOS did not authorize Accessibility for this running JARVIS build. No input was sent. \(TCCCodeIdentity.diagnostic)"
            )
        }

        do {
            try await activateTargetApplication(action.arguments)
            switch action.kind {
            case "click":
                try click(action.arguments)
                return ComputerActionResult(success: true, message: "Clicked the approved screen location.")
            case "type_text":
                try typeText(action.arguments)
                return ComputerActionResult(success: true, message: "Typed the approved text.")
            case "press_key":
                try pressKey(action.arguments)
                return ComputerActionResult(success: true, message: "Pressed the approved key.")
            case "press_shortcut":
                try pressShortcut(action.arguments)
                return ComputerActionResult(success: true, message: "Pressed the approved shortcut.")
            default:
                return ComputerActionResult(success: false, message: "Unsupported computer action.")
            }
        } catch {
            return ComputerActionResult(success: false, message: error.localizedDescription)
        }
    }

    private func openApplication(_ arguments: [String: JSONValue]) async throws {
        guard let expectedBundleID = arguments["bundle_id"]?.stringValue,
              !expectedBundleID.isEmpty,
              let expectedName = arguments["application"]?.stringValue,
              !expectedName.isEmpty else {
            throw ComputerActionError.invalidArguments
        }
        guard let applicationURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: expectedBundleID) else {
            throw ComputerActionError.applicationNotInstalled
        }
        let bundle = Bundle(url: applicationURL)
        let installedName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
        guard installedName?.localizedCaseInsensitiveCompare(expectedName) == .orderedSame else {
            throw ComputerActionError.applicationIdentityMismatch
        }
        let runningApplication = try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<NSRunningApplication, Error>) in
            NSWorkspace.shared.openApplication(
                at: applicationURL,
                configuration: NSWorkspace.OpenConfiguration()
            ) { application, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let application {
                    continuation.resume(returning: application)
                } else {
                    continuation.resume(throwing: ComputerActionError.applicationLaunchFailed)
                }
            }
        }
        guard runningApplication.bundleIdentifier == expectedBundleID else {
            throw ComputerActionError.applicationLaunchFailed
        }
    }

    private func activateTargetApplication(_ arguments: [String: JSONValue]) async throws {
        guard let expected = arguments["application"]?.stringValue else {
            throw ComputerActionError.invalidArguments
        }
        guard let target = NSWorkspace.shared.runningApplications.first(where: {
            $0.localizedName?.localizedCaseInsensitiveCompare(expected) == .orderedSame
                && $0.activationPolicy != .prohibited
        }) else {
            throw ComputerActionError.applicationNotRunning
        }
        guard target.activate(options: [.activateAllWindows]) else {
            throw ComputerActionError.applicationActivationFailed
        }
        try await Task.sleep(nanoseconds: 250_000_000)
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier else {
            throw ComputerActionError.applicationActivationFailed
        }
    }

    private func click(_ arguments: [String: JSONValue]) throws {
        guard let x = arguments["x"]?.integerValue,
              let y = arguments["y"]?.integerValue,
              NSScreen.screens.first != nil else {
            throw ComputerActionError.invalidArguments
        }
        let point = CGPoint(x: x, y: y)
        let displayBounds = CGDisplayBounds(CGMainDisplayID())
        guard displayBounds.contains(point) else {
            throw ComputerActionError.locationOutOfBounds
        }
        guard let down = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseDown,
            mouseCursorPosition: point,
            mouseButton: .left
        ), let up = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseUp,
            mouseCursorPosition: point,
            mouseButton: .left
        ) else {
            throw ComputerActionError.eventCreationFailed
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private func typeText(_ arguments: [String: JSONValue]) throws {
        guard let text = arguments["text"]?.stringValue,
              !text.isEmpty,
              text.count <= 300 else {
            throw ComputerActionError.invalidArguments
        }
        let codeUnits = Array(text.utf16)
        for isKeyDown in [true, false] {
            guard let event = CGEvent(
                keyboardEventSource: nil,
                virtualKey: 0,
                keyDown: isKeyDown
            ) else {
                throw ComputerActionError.eventCreationFailed
            }
            codeUnits.withUnsafeBufferPointer { buffer in
                if let baseAddress = buffer.baseAddress {
                    event.keyboardSetUnicodeString(
                        stringLength: buffer.count,
                        unicodeString: baseAddress
                    )
                }
            }
            event.post(tap: .cghidEventTap)
        }
    }

    private func pressKey(_ arguments: [String: JSONValue]) throws {
        guard let key = arguments["key"]?.stringValue,
              let keyCode = Self.keyCodes[key] else {
            throw ComputerActionError.invalidArguments
        }
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false) else {
            throw ComputerActionError.eventCreationFailed
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private func pressShortcut(_ arguments: [String: JSONValue]) throws {
        guard let shortcut = arguments["shortcut"]?.stringValue,
              let (keyCode, flags) = Self.shortcuts[shortcut],
              let down = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false) else {
            throw ComputerActionError.invalidArguments
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private static let keyCodes: [String: CGKeyCode] = [
        "Return": 36,
        "Tab": 48,
        "Escape": 53,
        "Space": 49,
        "Backspace": 51,
        "Up": 126,
        "Down": 125,
        "Left": 123,
        "Right": 124,
    ]

    private static let shortcuts: [String: (CGKeyCode, CGEventFlags)] = [
        "Command+A": (0, .maskCommand),
        "Command+C": (8, .maskCommand),
        "Command+F": (3, .maskCommand),
        "Command+L": (37, .maskCommand),
        "Command+N": (45, .maskCommand),
        "Command+O": (31, .maskCommand),
        "Command+P": (35, .maskCommand),
        "Command+R": (15, .maskCommand),
        "Command+S": (1, .maskCommand),
        "Command+T": (17, .maskCommand),
        "Command+V": (9, .maskCommand),
        "Command+W": (13, .maskCommand),
        "Command+X": (7, .maskCommand),
        "Command+Z": (6, .maskCommand),
        "Command+Shift+Z": (6, [.maskCommand, .maskShift]),
    ]
}

private enum ComputerActionError: LocalizedError {
    case invalidArguments
    case locationOutOfBounds
    case eventCreationFailed
    case applicationNotRunning
    case applicationNotInstalled
    case applicationLaunchFailed
    case applicationIdentityMismatch
    case applicationActivationFailed

    var errorDescription: String? {
        switch self {
        case .invalidArguments:
            return "The approved computer action has invalid arguments."
        case .locationOutOfBounds:
            return "The approved click is outside the main display."
        case .eventCreationFailed:
            return "macOS could not create the approved input event."
        case .applicationNotRunning:
            return "The approved target app is not already running. Open it first, then ask JARVIS to retry."
        case .applicationNotInstalled:
            return "macOS could not find an installed app with the approved bundle identifier."
        case .applicationLaunchFailed:
            return "macOS could not confirm that the approved application launched."
        case .applicationIdentityMismatch:
            return "The approved app name does not match the installed app for that bundle identifier."
        case .applicationActivationFailed:
            return "macOS could not activate the approved target app. No input was sent."
        }
    }
}

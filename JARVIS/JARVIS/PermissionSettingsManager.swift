
import Foundation
import Combine

struct PermissionSettings: Codable {
    var mode: String
    var custom_allowed: [String: Bool]
}

@MainActor
final class PermissionSettingsManager: ObservableObject {

    @Published var settings: PermissionSettings?
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let baseURL = URL(
        string: "http://127.0.0.1:8000"
    )!

    private func makeRequest(
        path: String,
        method: String = "GET",
        body: Data? = nil
    ) throws -> URLRequest {

        guard let token = KeychainManager.retrieve() else {
            throw PermissionError.missingToken
        }

        let url = baseURL.appendingPathComponent(path)
        var request = URLRequest(url: url)

        request.httpMethod = method
        request.httpBody = body

        request.setValue(
            token,
            forHTTPHeaderField: "X-JARVIS-Token"
        )

        request.setValue(
            "application/json",
            forHTTPHeaderField: "Content-Type"
        )

        return request
    }

    func loadSettings() async {
        isLoading = true
        errorMessage = nil

        defer { isLoading = false }

        do {
            let request = try makeRequest(path: "permissions")

            let (data, response) = try await URLSession.shared.data(
                for: request
            )

            guard let http = response as? HTTPURLResponse,
                  http.statusCode == 200 else {
                throw PermissionError.serverError
            }

            settings = try JSONDecoder().decode(
                PermissionSettings.self,
                from: data
            )

        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updateMode(_ mode: String) async {
        do {
            let body = try JSONEncoder().encode(
                ["mode": mode]
            )

            let request = try makeRequest(
                path: "permissions/mode",
                method: "PUT",
                body: body
            )

            let (_, response) = try await URLSession.shared.data(
                for: request
            )

            guard let http = response as? HTTPURLResponse,
                  http.statusCode == 200 else {
                throw PermissionError.serverError
            }

            await loadSettings()

        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updatePermission(
        _ permission: String,
        allowed: Bool
    ) async {
        do {
            let body = try JSONEncoder().encode(
                PermissionUpdateRequest(
                    permission: permission,
                    allowed: allowed
                )
            )

            let request = try makeRequest(
                path: "permissions/custom",
                method: "PUT",
                body: body
            )

            let (_, response) = try await URLSession.shared.data(
                for: request
            )

            guard let http = response as? HTTPURLResponse,
                  http.statusCode == 200 else {
                throw PermissionError.serverError
            }

            await loadSettings()

        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
private struct PermissionUpdateRequest: Encodable {
    let permission: String
    let allowed: Bool
}
private enum PermissionError: LocalizedError {
    case missingToken
    case serverError

    var errorDescription: String? {
        switch self {
        case .missingToken:
            return "JARVIS API token is missing from Keychain."
        case .serverError:
            return "Could not update JARVIS permissions."
        }
    }
}

